import AgentHooks
import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

/// The desk is the mode (`TurnMode`): every turn starts as chat, Boop off
/// its desk leaning in to your Mac, and turns to work at its first call
/// that makes or runs something, or a minute in once it has made a call,
/// never back. Only work sits at the desk, names its thread and earns XP.
final class TurnModeTests: XCTestCase {
    /// The facts of the last turn's finish in `fx`.
    func finish(_ fx: Fx) -> [String: JSONValue]? { events(fx).last { $0.name == "turn end" }?.facts }

    /// A call that starts and ends at once.
    @discardableResult
    func call(_ rig: CoreRig, _ tool: String, topic: String? = nil, session: String = "s1", id: String) -> Fx {
        rig.send(.activity, session: session, tool: tool, topic: topic, id: id)
        return rig.send(.activity, session: session, tool: tool, topic: topic, id: id, done: true)
    }

    /// Pins what makes or runs something: an edit, a command that doesn't
    /// only look, a helper. Nothing else does by itself.
    func testWhatMakesOrRunsSomething() {
        let work: [(String, String?)] = [("Edit", nil), ("Write", nil), ("NotebookEdit", nil), ("apply_patch", nil), ("Bash", nil),
                                         ("Bash", "tests"), ("Bash", "build"), ("shell", nil), ("Task", nil), ("Agent", nil)]
        let chat: [(String, String?)] = [("Bash", "inspect"), ("Read", nil), ("Grep", nil), ("Glob", nil), ("WebSearch", nil),
                                         ("WebFetch", nil), ("TodoWrite", nil), ("ExitPlanMode", nil), ("ToolSearch", nil),
                                         ("Skill", nil), ("mcp__hearthbot__reply", nil), ("mcp__boop-cards__result", nil)]
        for (tool, topic) in work { XCTAssertTrue(TurnMode.works(tool: tool, topic: topic), "\(tool) \(topic ?? "")") }
        for (tool, topic) in chat { XCTAssertFalse(TurnMode.works(tool: tool, topic: topic), "\(tool) \(topic ?? "")") }
        XCTAssertEqual(TurnMode.workAfterMs, 60_000)
    }

    /// A turn that only replies through a connector's tools is chat: Boop
    /// leans in, off the desk, and its finish is a look up at you that
    /// names nothing and earns nothing.
    func testAReplyToolOnlyTurnIsChat() throws {
        let rig = CoreRig()
        rig.send(.turnStart)
        XCTAssertEqual(rig.act, "chat_lean", "every turn starts as chat")
        XCTAssertEqual(rig.state.doing, "working")
        call(rig, "ToolSearch", id: "t")
        call(rig, "mcp__hearthbot__reply", id: "r")
        call(rig, "mcp__boop-cards__result", id: "c")
        XCTAssertEqual(rig.act, "chat_lean")
        rig.wait(5000)
        let facts = try XCTUnwrap(finish(rig.send(.turnEnd)))
        XCTAssertEqual(facts["mode"], "chat")
        XCTAssertEqual(MomentRule.move(rig.event(.turnEnd), facts: facts), "nod", "a short turn: one small nod")
        XCTAssertFalse(MomentRule.namesTurn(facts), "no thread named")
        XCTAssertNil(Growth.source(of: rig.event(.turnEnd), facts: facts), "no XP")
        XCTAssertEqual(facts["wins_in_a_row"], .int(0), "no quick win")
    }

    /// Reads, searches and a command that only looks leave a turn chat,
    /// however many: the strip names them, the body keeps leaning in.
    func testAReadOnlyTurnIsChat() throws {
        let rig = CoreRig()
        rig.send(.turnStart)
        for (n, (tool, topic)) in [("Read", nil), ("Grep", nil), ("Bash", "inspect"), ("WebSearch", nil)].enumerated() {
            rig.send(.activity, tool: tool, topic: topic, id: "c\(n)")
            XCTAssertEqual(rig.act, "chat_lean", tool)
            rig.send(.activity, tool: tool, topic: topic, id: "c\(n)", done: true)
        }
        rig.wait(20_000)
        XCTAssertEqual(finish(rig.send(.turnEnd))?["mode"], "chat")
    }

    /// An edit puts the turn to work at once: the desk, the activity, and a
    /// finish that's a win.
    func testAnEditIsWorkAtOnce() throws {
        let rig = CoreRig()
        rig.send(.turnStart)
        rig.send(.activity, tool: "Read", id: "r")
        XCTAssertEqual(rig.act, "chat_lean")
        rig.send(.activity, tool: "Edit", id: "e")
        XCTAssertEqual(rig.act, "analyzing", "at the desk at once, the read still running")
        rig.send(.activity, tool: "Read", id: "r", done: true)
        rig.send(.activity, tool: "Edit", id: "e", done: true)
        let facts = try XCTUnwrap(finish(rig.send(.turnEnd)))
        XCTAssertEqual(facts["mode"], "work")
        XCTAssertEqual(MomentRule.move(rig.event(.turnEnd), facts: facts), "success")
        XCTAssertTrue(MomentRule.namesTurn(facts))
        XCTAssertEqual(Growth.source(of: rig.event(.turnEnd), facts: facts), .turns)
    }

    /// A turn that has made a call turns to work a minute after it started;
    /// one with no call stays chat however long it runs.
    func testToolsAndAMinuteIsWork() throws {
        let rig = CoreRig()
        rig.send(.turnStart)
        call(rig, "Read", id: "r")
        rig.wait(59_000)
        XCTAssertEqual(rig.act, "chat_bored")
        rig.wait(1000)
        XCTAssertNil(rig.act, "a minute in: at the desk, plain working")
        XCTAssertEqual(rig.state.visual, "working")
        XCTAssertEqual(finish(rig.send(.turnEnd))?["mode"], "work")

        rig.send(.turnStart)
        rig.wait(3 * 60_000)
        XCTAssertEqual(rig.act, "chat_bored", "no call: still chat")
        XCTAssertEqual(finish(rig.send(.turnEnd))?["mode"], "chat")
    }

    /// Work holds until the turn ends: the reads after an edit are work's
    /// looking, and the next turn starts as chat again.
    func testThereIsNoWayBack() throws {
        let rig = CoreRig()
        rig.send(.turnStart)
        call(rig, "Edit", id: "e")
        rig.wait(5000)
        rig.send(.activity, tool: "Read", id: "r")
        XCTAssertEqual(rig.act, "analyzing")
        rig.send(.activity, tool: "Read", id: "r", done: true)
        rig.wait(40_000)
        XCTAssertNil(rig.act, "at the desk, quiet")
        XCTAssertEqual(finish(rig.send(.turnEnd))?["mode"], "work")
        rig.send(.turnStart)
        XCTAssertEqual(rig.act, "chat_lean")
    }

    /// The chat's stage by how long its session has been quiet: leaning in
    /// under 3 s, wondering to 10 s, waiting to 30 s, then bored; a call
    /// starts it again, and while you're locked away Boop rests: no chat's
    /// stage, no desk, back when you come.
    func testTheChatStagesGoByTheQuiet() {
        XCTAssertEqual(TurnMode.Stage.allCases.map(\.rawValue), ["chat_lean", "chat_wondering", "chat_waiting", "chat_bored"])
        XCTAssertEqual([0, 2999, 3000, 9999, 10_000, 29_999, 30_000, 600_000].map { TurnMode.Stage.after(quietMs: $0) },
                       [.lean, .lean, .wondering, .wondering, .waiting, .waiting, .bored, .bored])
        let rig = CoreRig()
        rig.send(.turnStart)
        var seen: [String?] = [rig.act]
        for _ in 0..<35 {
            rig.tick(after: 1000)
            if rig.act != seen.last { seen.append(rig.act) }
        }
        XCTAssertEqual(seen, ["chat_lean", "chat_wondering", "chat_waiting", "chat_bored"])
        rig.send(.activity, tool: "Read", id: "r")
        XCTAssertEqual(rig.act, "chat_lean", "a read starts the clock again")
        rig.wait(12_000)
        XCTAssertEqual(rig.act, "chat_waiting")
        rig.note(Fx(rig.pipeline.lock(PresenceDetector.lockEvent(at: rig.now))))
        rig.tick(after: 1000)
        XCTAssertNil(rig.act, "nobody to show it to")
        XCTAssertEqual(rig.state.doing, "idle", "it rests, not working")
        XCTAssertEqual(rig.state.calls, [])
        rig.note(Fx(rig.pipeline.lock(PresenceDetector.unlockEvent(since: rig.now - 1000, at: rig.now))))
        rig.tick(after: 1000)
        XCTAssertEqual(rig.state.doing, "working")
        XCTAssertEqual(rig.act, "chat_waiting", "back: the stage the quiet says")
        // Work goes on for nobody, as it always has.
        rig.send(.activity, tool: "Edit", id: "e")
        rig.note(Fx(rig.pipeline.lock(PresenceDetector.lockEvent(at: rig.now))))
        rig.tick(after: 1000)
        XCTAssertEqual(rig.state.doing, "working")
        XCTAssertEqual(rig.act, "analyzing", "at the desk, its read still running")
    }

    /// A turn that ends asking you something: a minute on, unanswered, with
    /// you at the Mac, Boop taps the glass once, softly, a rule's Moment;
    /// your next prompt answers it first, and locked or away nothing waits.
    func testAnUnansweredQuestionGetsOneTap() throws {
        func ask(_ rig: CoreRig, session: String = "s1") throws {
            rig.send(.turnStart, session: session)
            let (end, text) = PromptIntake.split(rig.event(.turnEnd, session: session, message: "Which year do you mean?"))
            let ended = try XCTUnwrap(rig.pipeline.agent(end).recorded.first)
            rig.pipeline.read(PromptIntake.heard(try XCTUnwrap(text), names: []), about: ended, at: rig.now)
        }
        func taps(_ fx: Fx) -> [Moment] {
            fx.effects.compactMap { if case .reaction(let m) = $0, m.reply == Core.tapReply { m } else { nil } }
        }
        XCTAssertEqual(Core.tapAfterMs, 60_000)
        let rig = CoreRig()
        try ask(rig)
        XCTAssertEqual(taps(rig.tick(after: 59_000)), [])
        let tap = try XCTUnwrap(taps(rig.tick(after: 1000)).first)
        XCTAssertEqual(tap.loops, 1)
        XCTAssertNil(tap.sign)
        XCTAssertNil(tap.say)
        XCTAssertEqual(taps(rig.tick(after: 5 * 60_000)), [], "once")
        // Answered first: no tap.
        try ask(rig)
        rig.wait(30_000)
        rig.send(.turnStart)
        XCTAssertEqual(taps(rig.tick(after: 60_000)), [])
        // Locked at the minute: none, and none on your return.
        let locked = CoreRig()
        try ask(locked)
        locked.note(Fx(locked.pipeline.lock(PresenceDetector.lockEvent(at: locked.now))))
        XCTAssertEqual(taps(locked.tick(after: 61_000)), [])
        locked.note(Fx(locked.pipeline.lock(PresenceDetector.unlockEvent(since: locked.now - 61_000, at: locked.now))))
        XCTAssertEqual(taps(locked.tick(after: 5000)), [])
    }

    /// Any agent at work wins the look: the desk. Chat shows only with
    /// none at work, for the one the screen follows, else the latest heard.
    func testAWorkAgentBeatsAChatAgent() {
        let rig = CoreRig()
        rig.send(.turnStart, session: "a")
        rig.send(.turnStart, session: "b")
        rig.send(.activity, session: "b", tool: "Edit", id: "e")
        rig.wait(2000)
        rig.send(.activity, session: "a", tool: "Read", id: "r")
        XCTAssertEqual(rig.act, "tool_use", "a was heard last, but b works")
        rig.send(.activity, session: "b", tool: "Edit", id: "e", done: true)
        rig.send(.turnEnd, session: "b")
        XCTAssertEqual(rig.act, "chat_lean", "with none at work, a's chat")
        rig.send(.turnStart, session: "c")
        rig.wait(15_000)
        rig.send(.activity, session: "c", tool: "Read", id: "cr")
        XCTAssertEqual(rig.act, "chat_lean", "c, heard last")
        rig.send(.activity, session: "c", tool: "Read", id: "cr", done: true)
        rig.wait(4000)
        XCTAssertEqual(rig.act, "chat_wondering", "c's quiet, not a's")
    }

    /// A question back after work is no win: a look up at you, no pill, no XP.
    func testAQuestionAfterWorkHasNoPill() throws {
        let rig = CoreRig()
        rig.send(.turnStart)
        call(rig, "Edit", id: "e")
        // The finish waits for its last message's reading, which carries it.
        let (end, text) = PromptIntake.split(rig.event(.turnEnd, message: "Which year do you mean?"))
        let ended = try XCTUnwrap(rig.pipeline.agent(end).recorded.first)
        let read = try XCTUnwrap(rig.pipeline.read(PromptIntake.heard(try XCTUnwrap(text), names: []), about: ended, at: rig.now))
        let facts = try XCTUnwrap(read.views.last?.facts)
        XCTAssertEqual(facts["mode"], "work")
        XCTAssertEqual(facts["message"]?.object?["kind"], "question")
        XCTAssertEqual(MomentRule.move(rig.event(.turnEnd), facts: facts), "tilt")
        XCTAssertFalse(MomentRule.namesTurn(facts), "no pill")
        XCTAssertNil(Growth.source(of: rig.event(.turnEnd), facts: facts), "no XP")
    }

    /// A chat turn that ends while you're locked or away plays nothing and
    /// leaves nothing for your return; work's finish still reaches Boop,
    /// and waits for you as before.
    func testAChatFinishWithNobodyThereIsNothing() {
        let rig = CoreRig()
        rig.note(Fx(rig.pipeline.lock(PresenceDetector.lockEvent(at: rig.now))))
        rig.send(.turnStart)
        call(rig, "Read", id: "r")
        let chat = rig.send(.turnEnd)
        XCTAssertEqual(events(chat).first { $0.name == "turn end" }?.facts["mode"], "chat")
        XCTAssertEqual(finished(chat), [], "nothing plays")
        XCTAssertEqual(rig.pipeline.whyNotWake(rig.sent.last!), "nobody's at the Mac for a chat turn's finish")
        rig.send(.turnStart)
        call(rig, "Edit", id: "e")
        XCTAssertEqual(finished(rig.send(.turnEnd)), ["done"], "work's finish reaches Boop")

        let away = CoreRig()
        let left = away.now
        away.note(Fx(away.pipeline.presence(PresenceDetector.awayEvent(why: "idle", since: left, at: left))))
        away.send(.turnStart)
        XCTAssertEqual(finished(away.send(.turnEnd)), [], "away: nothing plays")
        away.now += 20 * 60_000
        let back = events(away.note(Fx(away.pipeline.presence(PresenceDetector.backEvent(why: "active", at: away.now)))))
        XCTAssertNil(back.first?.facts[TranscriptView.noticedFact], "and nothing waited for you")
    }
}
