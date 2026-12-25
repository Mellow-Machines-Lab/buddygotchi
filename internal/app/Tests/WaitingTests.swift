import AgentHooks
import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

/// A request that waits on you, from a call to your answer, and the news of
/// the threads you aren't looking at.
final class WaitingTests: XCTestCase {
    let minute: Int64 = 60_000

    /// A rig that can speak and ring.
    func rig() -> CoreRig {
        let rig = CoreRig(isRunning: { _ in true })
        rig.core.nudgeTalk = { .normal }
        rig.core.canRing = { true }
        rig.core.lastInputAt = rig.now
        return rig
    }

    /// A hook from a session whose agent's process runs on.
    @discardableResult
    func send(_ rig: CoreRig, _ kind: Hook, session: String = "s1", project: String = "landing", tool: String? = nil,
              failed: Bool? = nil, id: String? = nil) -> Fx {
        var e = rig.event(kind, session: session, project: project, tool: tool, failed: failed, id: id)
        e.data["process"] = .object(["pid": 4242, "started": 1])
        return rig.send(e)
    }

    func ask(_ rig: CoreRig, session: String = "s1", project: String = "landing", id: String = "b") {
        send(rig, .turnStart, session: session, project: project)
        send(rig, .activity, session: session, project: project, tool: "Bash", id: id)
        send(rig, .needsYou, session: session, project: project, tool: "Bash")
    }

    func reminders(_ fx: Fx) -> [Moment] {
        fx.effects.compactMap { if case .reaction(let m) = $0, m.request != nil { m } else { nil } }
    }

    func tick(_ rig: CoreRig, _ ms: Int64) -> [Moment] {
        (0..<(ms / 1000)).flatMap { _ in reminders(rig.tick(after: 1000)) }
    }

    // MARK: The rounds

    func testACallOrYourVoiceHoldsTheRoundsAndTheyRingAfter() {
        for voice in [false, true] {
            let rig = rig()
            if voice { rig.core.along.speaking = true } else { rig.core.along.onCall = true }
            ask(rig)
            XCTAssertTrue(tick(rig, 4 * minute).isEmpty, "nothing over you")
            rig.core.along.speaking = false
            rig.core.along.onCall = false
            let after = tick(rig, 10_000)
            XCTAssertEqual(after.first?.ring, true, "one ring as it's over")
            XCTAssertGreaterThan(after.count, 1, "and its call")
            XCTAssertLessThan(rig.core.nudges.round, 3, "none was spent unheard")
        }
    }

    func testAShortPauseDoesntBringTheNextRingForward() {
        let rig = rig()
        ask(rig)
        _ = tick(rig, 10_000)
        rig.core.along.speaking = true
        _ = tick(rig, 3000)
        rig.core.along.speaking = false
        XCTAssertTrue(tick(rig, 11_000).filter(\.ring).isEmpty, "its own time, 26 s or more after the first")
        XCTAssertEqual(tick(rig, 10_000).filter(\.ring).count, 1)
    }

    func testYourReturnGetsOneFreshRound() {
        let rig = rig()
        ask(rig)
        _ = tick(rig, 5 * minute)
        XCTAssertTrue(tick(rig, 15 * minute).isEmpty, "three rounds, then silence")
        rig.core.lastInputAt = rig.now
        let back = tick(rig, 10_000)
        XCTAssertEqual(back.filter(\.ring).count, 1)
        XCTAssertGreaterThan(back.count, 1)
        XCTAssertTrue(tick(rig, 5 * minute).isEmpty, "one, and quiet again")
        rig.core.lastInputAt = rig.now
        XCTAssertTrue(tick(rig, minute).isEmpty, "five minutes of reading is no return")
    }

    func testOpeningTheThreadMovesTheNextRingOutOnce() {
        let rig = rig()
        ask(rig)
        _ = tick(rig, 3000)
        rig.core.poke(at: rig.now)
        XCTAssertTrue(tick(rig, 140_000).isEmpty, "you're on it")
        XCTAssertEqual(tick(rig, 20_000).filter(\.ring).count, 1, "then it asks once more")
        rig.core.onIt(at: rig.now)
        XCTAssertEqual(tick(rig, 2 * minute).filter(\.ring).count, 1, "once a request")
    }

    func testPuttingItOffInWordsLeavesYouTimeToo() {
        let rig = rig()
        ask(rig)
        _ = tick(rig, 3000)
        rig.said("not now")
        XCTAssertTrue(tick(rig, 140_000).isEmpty, "as opening its thread does")
        XCTAssertEqual(tick(rig, 20_000).filter(\.ring).count, 1, "then it asks once more")
        let asked = self.rig()
        ask(asked)
        _ = tick(asked, 3000)
        asked.said("who needs me?")
        XCTAssertFalse(tick(asked, 60_000).filter(\.ring).isEmpty, "a question puts nothing off")
    }

    /// A request that comes under a "shh" spends no round on it: it rings
    /// once as the quiet ends, and no more.
    func testARequestUnderAHushRingsOnceAsItEnds() {
        let rig = rig()
        rig.core.quiet(at: rig.now)
        ask(rig)
        XCTAssertTrue(tick(rig, Core.quietForMs - minute).isEmpty, "amber alone, as asked")
        XCTAssertNotNil(rig.state.attn)
        XCTAssertEqual(tick(rig, 2 * minute).filter(\.ring).count, 1)
        XCTAssertTrue(tick(rig, 20 * minute).isEmpty, "one, not three")
    }

    // MARK: Put off

    /// Holds the request that shows off the screen, as a finger does.
    private func putOff(_ rig: CoreRig) {
        rig.note(Fx(rig.pipeline.gesture(Core.dismissGesture, request: rig.state.attn?.id, at: rig.now)))
    }

    /// Put off, a request comes back once, a good while on, with one round;
    /// put off again it only waits.
    func testARequestYouPutOffComesBackOnce() {
        let rig = rig()
        ask(rig)
        _ = tick(rig, 3000)
        putOff(rig)
        XCTAssertNil(rig.state.attn)
        XCTAssertTrue(tick(rig, Core.putOffMs - 1000).isEmpty)
        XCTAssertNil(rig.state.attn, "it leaves you alone till then")
        XCTAssertLessThanOrEqual(tick(rig, 10_000).count, 2, "the board dings as it shows; its call, and no more")
        XCTAssertNotNil(rig.state.attn)
        XCTAssertTrue(tick(rig, 20 * minute).isEmpty, "no second round")
        putOff(rig)
        XCTAssertTrue(tick(rig, 3 * Core.putOffMs).isEmpty)
        XCTAssertNil(rig.state.attn, "once")
        XCTAssertEqual(rig.state.pips.map(\.kind), ["l"], "and waits still")
        XCTAssertEqual(rig.state.doing, "idle", "never asleep over it")
    }

    /// Sooner when you come back to the Mac after a while, never to a
    /// locked Mac, on a call or under a "shh", nor over another request.
    func testARequestYouPutOffComesBackAsYouDo() {
        let rig = rig()
        ask(rig)
        putOff(rig)
        rig.core.lock(true, at: rig.now)
        XCTAssertTrue(tick(rig, 2 * Core.putOffMs).isEmpty)
        XCTAssertNil(rig.state.attn, "no one is here")
        rig.core.along.onCall = true
        rig.core.lock(false, at: rig.now)
        _ = tick(rig, 2000)
        XCTAssertNil(rig.state.attn, "not over a call")
        ask(rig, session: "s2", project: "docs", id: "c")
        rig.core.along.onCall = false
        _ = tick(rig, 2000)
        XCTAssertEqual(rig.state.attn?.project, "docs", "one at a time")
        XCTAssertEqual(rig.state.attn?.more, 0)
        send(rig, .activity, session: "s2", project: "docs", tool: "Bash", failed: false, id: "c")
        _ = tick(rig, 1000)
        XCTAssertEqual(rig.state.attn?.project, "landing")

        let back = self.rig()
        ask(back)
        putOff(back)
        _ = tick(back, 12 * minute)
        XCTAssertNil(back.state.attn)
        back.core.lastInputAt = back.now
        _ = tick(back, 1000)
        XCTAssertNotNil(back.state.attn, "you're back after 12 minutes")
    }

    /// The writer's page names each that waits, what it wants and how many,
    /// one you put off too.
    func testThePageKnowsWhoWaitsAndForWhat() {
        let rig = rig()
        XCTAssertNil(rig.core.waiting)
        ask(rig, session: "a", project: "api")
        XCTAssertEqual(rig.core.waiting, #"claude on "api" for an OK"#)
        rig.wait(1000)
        send(rig, .turnStart, session: "b", project: "blog")
        send(rig, .needsYou, session: "b", project: "blog", tool: "AskUserQuestion")
        XCTAssertEqual(rig.core.waiting, #"claude on "api" for an OK, claude on "blog" with a question (2 in all)"#)
        putOff(rig)
        XCTAssertEqual(rig.core.waiting, #"claude on "api" for an OK, put off for later, claude on "blog" with a question (2 in all)"#)
    }

    // MARK: Your answer

    /// Your coming back to a request plays its hello once you've answered,
    /// before anything that finished meanwhile.
    func testAHelloHeldByARequestComesWithYourAnswer() throws {
        let rig = rig()
        send(rig, .turnStart, session: "other", project: "docs")
        ask(rig)
        rig.note(Fx(rig.pipeline.presence(PresenceDetector.awayEvent(why: "locked", since: rig.now, at: rig.now))))
        rig.wait(20 * minute)
        send(rig, .activity, session: "other", project: "docs", tool: "Edit", id: "e")
        send(rig, .turnEnd, session: "other", project: "docs")
        rig.wait(70 * minute)
        rig.note(Fx(rig.pipeline.presence(PresenceDetector.backEvent(why: "input", at: rig.now))))
        rig.wait(20_000)
        let answered = send(rig, .activity, tool: "Bash", failed: false, id: "b")
        let view = try XCTUnwrap(events(answered).first { $0.wakesBrain })
        let end = try XCTUnwrap(rig.pipeline.transcript.event(view.seq))
        XCTAssertEqual(RulesDecision.read(end, facts: view.facts).slot, .back)
        XCTAssertEqual(MomentRule.hello(end, facts: view.facts, mood: "calm", manners: .init())?.move, "wake up")
        XCTAssertEqual(Narration.of(end, line: Line(view.line, facts: view.facts))?.cause, "You came back after 1 hour away.")
        XCTAssertNil(rig.view.fold.missed)
    }

    func testAnInstantAnswerSaysSo() throws {
        for (ms, instant) in [(300, true), (4000, nil)] as [(Int64, Bool?)] {
            let rig = rig()
            ask(rig)
            rig.wait(ms)
            let view = try XCTUnwrap(events(send(rig, .activity, tool: "Bash", failed: false, id: "b")).first { $0.wakesBrain })
            XCTAssertEqual(view.facts[TranscriptView.instantFact]?.bool, instant)
            XCTAssertEqual(view.facts["quick"]?.bool, true)
        }
    }

    /// The pack's: words the first time, the nod alone for a while, nothing
    /// for a rule's answer.
    func testThanksInWordsOnceInAWhile() throws {
        let manners = RuntimeTests.steering.manners
        for (on, way) in [(["bright"], "lively"), ([], "gentle"), (["again", "bright"], "nod"), (["instant", "again"], "nothing")] {
            XCTAssertEqual(manners.way(.thanks, on, mood: "calm"), way)
        }
        XCTAssertEqual(manners.way(.thanks, ["again"], mood: "cross"), "nod")
        var played: [Moment] = []
        var facts: [String: JSONValue] = ["quick": true]
        let react = MomentOutput(queue: { m, _ in played.append(m) }, blocked: { nil }, manners: manners, line: { _ in Line("answered", facts: facts) })
        func answer(at: Int64) -> Moment? {
            played = []
            let e = Event(seq: Int(at / 1000) + 1, at: at, source: .boop, type: .needsYou, phase: .end, specificType: "needs_you", data: ["outcome": "done"])
            _ = react.run([MomentOutput.emotionKey: Answer(choice: "happy")], now: e, log: Transcript.log().view(now: at))
            return played.first
        }
        XCTAssertNotNil(answer(at: 1000)?.say?.takes.first, "a warm word")
        let next = try XCTUnwrap(answer(at: 60_000))
        XCTAssertNotNil(next.clip, "the nod")
        XCTAssertEqual(next.say?.takes, [])
        XCTAssertNotNil(answer(at: 12 * minute)?.say?.takes.first)
        facts[TranscriptView.instantFact] = true
        XCTAssertNil(answer(at: 30 * minute))
    }

    // MARK: Finishes

    func testAHeldFailureIsKeptOverAWinAndOldNewsIsDropped() throws {
        for wait in [2, 15] as [Int64] {
            let rig = rig()
            ask(rig)
            for (session, end) in [("mobile", Hook.turnFailed), ("mail", .turnEnd)] {
                send(rig, .turnStart, session: session, project: session)
                send(rig, .activity, session: session, project: session, tool: "Edit", id: session)
                rig.wait(20_000)
                send(rig, end, session: session, project: session)
            }
            rig.wait(wait * minute)
            let view = try XCTUnwrap(events(send(rig, .activity, tool: "Bash", failed: false, id: "b")).first { $0.wakesBrain })
            XCTAssertEqual(view.about, wait == 2 ? "claude/mobile" : "claude/s1")
            XCTAssertEqual(view.facts[TranscriptView.missedFact]?.bool, wait == 2 ? true : nil)
        }
    }

    func testWaitingOnYouIsNoWork() throws {
        let rig = rig()
        ask(rig)
        rig.wait(22 * minute)
        send(rig, .activity, tool: "Bash", failed: false, id: "b")
        rig.wait(10_000)
        let end = try XCTUnwrap(events(send(rig, .turnEnd)).first)
        XCTAssertEqual(end.facts["length_ms"]?.int, 10_000)
        XCTAssertEqual(end.facts["length"]?.string, Band.length(ms: 10_000))
    }

    // MARK: Threads you aren't looking at

    func testAnotherAgentsFinishMovesNoMoodUnlessItTakesTheStage() {
        let turn = Event(at: 0, source: .claude, type: .turn, phase: .end, specificType: "Stop")
        func cues(_ facts: [String: JSONValue]) -> Set<MoodRules.Cue> {
            RulesDecision.read(turn, facts: ["mode": "work", Core.elsewhere: true].merging(facts) { $1 }).cues
        }
        XCTAssertEqual(cues(["outcome": "done", "length": "short", "length_ms": 60_000]), [])
        XCTAssertEqual(cues(["outcome": "failed", "length": "short", "length_ms": 60_000]), [])
        XCTAssertEqual(cues(["outcome": "done", "length": "very long", "length_ms": 1_800_000]), [.turnDone, .longDone, .veryLongDone])
        XCTAssertEqual(cues(["outcome": "failed", "length": "short", TranscriptView.failsInARowFact: 3]), [.turnFailed])
        XCTAssertNil(MoodOutput.provocation(turn, facts: ["outcome": "failed", Core.elsewhere: true]))
        // Of its checks, the third failure in a row, once.
        let tool = Event(at: 0, source: .claude, type: .tool, phase: .end, specificType: "PostToolUse")
        for (before, stage) in [(0, false), (1, false), (2, true), (3, false)] as [(Int64, Bool)] {
            let facts: [String: JSONValue] = ["topic": "tests", "result": "failed", "failed_before": .int(before), Core.elsewhere: true]
            XCTAssertEqual(Feelings.Speaking.takesStage(tool, facts: facts), stage, "\(before)")
            XCTAssertEqual(RulesDecision.read(tool, facts: facts).cues.isEmpty, !stage)
        }
    }

    /// Another agent's turn that ended by asking you: named as it tilts and
    /// as it taps, and BOOT's first after those that need you.
    func testAnotherAgentsQuestionSaysWhoseItIs() throws {
        let rig = rig()
        for s in ["docs", "charts", "mail"] { send(rig, .turnStart, session: s, project: s) }
        send(rig, .activity, session: "charts", project: "charts", tool: "Edit", id: "e")
        rig.wait(20_000)
        send(rig, .turnEnd, session: "docs", project: "docs")
        rig.core.asked("claude/docs", at: rig.now)
        send(rig, .turnEnd, session: "mail", project: "mail")
        XCTAssertEqual(rig.core.watched(at: rig.now), "claude/charts")
        XCTAssertEqual(rig.core.line(at: rig.now).map(\.project), ["docs", "mail"], "the one that asked, before the newest")
        let taps = (0..<62).flatMap { _ in rig.tick(after: 1000).effects.compactMap { fx -> Moment? in
            if case .reaction(let m) = fx, m.reply == Core.tapReply { m } else { nil }
        } }
        XCTAssertEqual(taps.map(\.who?.thread), ["docs"])
        XCTAssertEqual(rig.core.line(at: rig.now).first?.project, "docs", "still after the tap")
        send(rig, .turnStart, session: "docs", project: "docs")
        XCTAssertNil(rig.core.asking["claude/docs"])

        // The tilt as it ends, and the pack's say on the rest.
        let manners = RuntimeTests.steering.manners
        func way(_ tags: String...) -> String? { manners.way(.card, tags + ["other"], mood: "calm") }
        XCTAssertEqual([way("question"), way("chat", "question"), way("chat"), way("chat", "loss"), way("win"), way("loss")],
                       ["sign", "sign", "nothing", "sign", "row", "sign"])
    }

    func testTheWorkingCaptionIsTheFrontAgents() throws {
        let rig = rig()
        send(rig, .turnStart, session: "billing", project: "billing")
        send(rig, .activity, session: "billing", project: "billing", tool: "Edit", id: "e")
        rig.wait(10 * minute)
        send(rig, .turnStart, session: "charts", project: "charts")
        send(rig, .activity, session: "charts", project: "charts", tool: "Edit", id: "e2")
        rig.core.watchAgent(id: try XCTUnwrap(rig.core.rows["claude/charts"]), at: rig.now)
        rig.now += 3 * minute
        let e = Event(at: rig.now, source: .clock, type: .checkIn, row: CheckInRow(specificType: .working))
        XCTAssertEqual(rig.view.checkIn(e)?.facts["working_ms"]?.int, 3 * minute)
    }

    // MARK: A poke in a burst

    /// Only a finish that plays now holds a touch's answer: queued behind
    /// nods, it plays after your hand's.
    func testAPokesAnswerGoesBeforeQueuedFinishes() {
        let reactions = Reactions()
        reactions.sent(1, finish: false, atOnce: false)
        reactions.sent(2, finish: true, atOnce: false)
        XCTAssertFalse(reactions.holdsTouch, "a nod plays, the finish waits")
        reactions.sent(3, finish: false, atOnce: true)
        reactions.ended(1)
        XCTAssertFalse(reactions.holdsTouch, "the last poke's answer plays")
        reactions.ended(3)
        XCTAssertTrue(reactions.holdsTouch, "the finish plays")
        reactions.ended(2)
        XCTAssertFalse(reactions.holdsTouch)
    }
}
