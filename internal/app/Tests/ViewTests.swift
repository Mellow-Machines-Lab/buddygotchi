import AgentHooks
import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

/// The view: raw events folded into what the brain hears.
final class ViewTests: XCTestCase {
    /// A pipeline whose transcript is kept in `dir`, on `time`, as a launch
    /// makes it: one before a restart and one after share `dir`.
    /// `running`: every agent's process still runs.
    func pipeline(_ dir: URL, time: LocalTime, running: Bool = false) -> Pipeline {
        let core = running ? Core(config: .init(time: time), isRunning: { _ in true }) : Core(config: .init(time: time))
        return Pipeline(core: core, view: TranscriptView(), transcript: Transcript.log(folder: dir, time: time))
    }

    /// A turn that finishes while another agent's request shows wakes
    /// nothing then, as nothing does but talk; once nothing needs you, the
    /// request's clearing brings it back: the brain hears the finish, its
    /// own thread's (so a tap opens it), with a note saying why it's late.
    /// A newer turn of its own makes it old news.
    func testAFinishWhileSomethingNeedsYouComesBackOnceItClears() throws {
        let rig = CoreRig()
        rig.send(.turnStart, session: "main")
        rig.send(.activity, session: "main", tool: "Bash", id: "b")
        rig.send(.needsYou, session: "main", tool: "Bash")
        rig.send(.turnStart, session: "readme")
        rig.now += 20_000
        XCTAssertEqual(woke(rig.send(.turnEnd, session: "readme")), [], "held while main needs you")
        rig.now += 5000
        let answered = rig.send(.activity, session: "main", tool: "Bash", failed: false, id: "b")
        let back = try XCTUnwrap(events(answered).first { $0.wakesBrain })
        XCTAssertEqual(back.line, #"claude finished turn 1 on "landing": done, a short turn, no tool calls."#)
        XCTAssertEqual(back.notes.last, EventLine.finishedWhileYouWereBusy)
        XCTAssertEqual(back.about, "claude/readme", "the finish's own thread")

        // Old news once its session starts again.
        rig.send(.activity, session: "main", tool: "Bash", id: "c")
        rig.send(.needsYou, session: "main", tool: "Bash")
        rig.send(.turnEnd, session: "readme")
        rig.send(.turnStart, session: "readme")
        let later = rig.send(.activity, session: "main", tool: "Bash", failed: false, id: "c")
        XCTAssertFalse(events(later).contains { $0.notes.contains(EventLine.finishedWhileYouWereBusy) })
    }


    func testAHeldWorkResultSurvivesLaterChatAndQuestions() throws {
        let rig = CoreRig()
        rig.send(.turnStart, session: "main")
        rig.send(.activity, session: "main", tool: "Bash", id: "b")
        rig.send(.needsYou, session: "main", tool: "Bash")
        rig.send(.turnStart, .codex, session: "build")
        rig.send(.activity, .codex, session: "build", tool: "apply_patch", id: "edit")
        rig.now += 23_000
        let end = rig.send(.turnEnd, .codex, session: "build", message: "All green now.")
        XCTAssertEqual(events(end).map(\.name), ["last_message"])
        XCTAssertTrue(woke(end).isEmpty)
        rig.send(.turnStart, session: "chat")
        rig.send(.turnEnd, session: "chat")
        rig.send(.turnStart, session: "ask")
        rig.send(.activity, session: "ask", tool: "Edit", id: "edit")
        rig.send(.turnEnd, session: "ask", message: "Which one?")
        let answered = rig.send(.activity, session: "main", tool: "Bash", failed: false, id: "b")
        let back = try XCTUnwrap(events(answered).first { $0.wakesBrain })
        XCTAssertEqual(back.about, "codex/build")
        XCTAssertEqual(back.facts[TranscriptView.missedFact], true)
        let clear = try XCTUnwrap(rig.pipeline.transcript.event(back.seq))
        XCTAssertEqual(RulesDecision.read(clear, facts: back.facts).slot, .doneShort)
    }

    func testOnlyNewWorkOrClosingSupersedesAHeldFinish() throws {
        for next in [Hook.activity, .sessionEnd, .turnStopped] {
            let rig = CoreRig()
            rig.send(.turnStart, session: "main")
            rig.send(.activity, session: "main", tool: "Bash", id: "b")
            rig.send(.needsYou, session: "main", tool: "Bash")
            rig.send(.turnStart, .codex, session: "readme")
            rig.send(.activity, .codex, session: "readme", tool: "apply_patch", id: "edit")
            rig.now += 2000
            rig.send(.turnEnd, .codex, session: "readme")
            XCTAssertNotNil(rig.view.fold.missed)
            rig.now += 1000
            rig.send(next, .codex, session: "readme", tool: next == .activity ? "apply_patch" : nil, id: "next")
            let answered = rig.send(.activity, session: "main", tool: "Bash", failed: false, id: "b")
            let restored = events(answered).filter { $0.facts[TranscriptView.missedFact] == true }
            XCTAssertEqual(restored.map(\.about), next == .turnStopped ? ["codex/readme"] : [])
            XCTAssertNil(rig.view.fold.missed)
        }
    }

    func testRelaunchKeepsARequestWithoutReplayingAnOldFinish() throws {
        let dir = tempDir("boop-held")
        defer { try? FileManager.default.removeItem(at: dir) }
        let rig = CoreRig()
        let first = pipeline(dir, time: rig.time)
        first.agent(rig.event(.turnStart))
        first.agent(rig.event(.activity, tool: "Bash", id: "b"))
        first.agent(rig.event(.needsYou, tool: "Bash"))
        first.agent(rig.event(.turnStart, session: "other"))
        first.agent(rig.event(.activity, session: "other", tool: "Edit", id: "edit"))
        rig.now += 2000
        first.agent(rig.event(.turnEnd, session: "other"))
        XCTAssertNotNil(first.view.fold.missed)
        let second = pipeline(dir, time: rig.time)
        second.readBack(now: rig.now)
        XCTAssertTrue(second.core.needsYouShowing)
        let answer = second.agent(rig.event(.activity, tool: "Bash", id: "b", done: true))
        XCTAssertFalse(second.core.needsYouShowing)
        XCTAssertFalse(answer.views.contains { $0.facts[TranscriptView.missedFact] == true })
    }

    /// The other order: the turn finishes first, and another agent's
    /// request cuts its finish on the board (or blocks it while the brain
    /// still thinks). That finish comes back too once the request clears;
    /// one that played doesn't.
    func testAFinishARequestCutComesBackOnceItClears() throws {
        func finishThenRequest(_ rig: CoreRig, failed why: String?) throws -> [ViewEvent] {
            rig.send(.turnStart, session: "main")
            rig.send(.turnStart, session: "readme")
            rig.now += 20_000
            let finish = try XCTUnwrap(events(rig.send(.turnEnd, session: "readme")).first { $0.wakesBrain }, "nothing needs you yet")
            let h = rig.pipeline.harness
            let did = h.emit(Event.did("Boop had a happy moment.", for: finish.seq, action: MomentOutput.outputName, by: "brain", open: true, at: rig.now))
            rig.now += 1000
            rig.send(.activity, session: "main", tool: "Bash", id: "b")
            rig.send(.needsYou, session: "main", tool: "Bash")
            h.emit(Event.ended(did.seq, action: MomentOutput.outputName, by: "brain", failed: why, at: rig.now))
            rig.now += 5000
            return events(rig.send(.activity, session: "main", tool: "Bash", failed: false, id: "b"))
        }
        let back = try XCTUnwrap(finishThenRequest(CoreRig(), failed: "cut short: something needed you").first { $0.wakesBrain })
        XCTAssertEqual(back.notes.last, EventLine.finishedWhileYouWereBusy)
        XCTAssertEqual(back.about, "claude/readme", "the finish's own thread")
        let played = try finishThenRequest(CoreRig(), failed: nil)
        XCTAssertFalse(played.contains { $0.notes.contains(EventLine.finishedWhileYouWereBusy) }, "it played before the request: not again")
    }

    var rig = CoreRig()

    @discardableResult
    func hook(_ kind: Hook, agent: Agent = .claude, session: String = "s1", workspace: String? = "fix-nav",
              tool: String? = nil, topic: String? = nil, failed: Bool? = nil, done: Bool = false,
              id: String? = nil, error: String? = nil, message: String? = nil, prompt: String? = nil) -> [ViewEvent] {
        events(rig.send(kind, agent, session: session, workspace: workspace, tool: tool, topic: topic, failed: failed,
                        id: id, done: done, error: error, message: message, prompt: prompt))
    }

    /// One test run: its `PreToolUse`, `ms` later its result.
    @discardableResult
    func tests(failed: Bool, after ms: Int64 = 40_000, id: String) -> [ViewEvent] {
        hook(.activity, tool: "Bash", topic: "tests", id: id)
        rig.wait(ms)
        return hook(.activity, tool: "Bash", topic: "tests", failed: failed, done: true, id: id, error: failed ? "exit_code" : nil)
    }

    /// The tests-fail-then-pass turn, line by line, with the
    /// thread named after its workspace and its project. A repeat failure
    /// says it's again, and how many in a row: the brain can't count them
    /// back in HISTORY.
    func testATurnOfFailuresAndAComeback() throws {
        let start = hook(.turnStart, prompt: "fix the nav\nplease")
        XCTAssertEqual(start.map(\.line), [#"claude started turn 1 on "fix-nav" (landing)."#,
                                           #"You asked claude on "fix-nav" (landing) in a few words, politely."#])
        XCTAssertEqual(start.map(\.name), ["turn start", "prompt"])
        XCTAssertEqual(start.map(\.wakesBrain), [false, true], "the prompt's reading wakes the brain, not the turn start")

        XCTAssertEqual(tests(failed: true, id: "t1").map(\.line), [#"claude's tests failed on "fix-nav" (landing)."#])
        XCTAssertEqual(tests(failed: true, id: "t2").map(\.line),
                       [#"claude's tests failed on "fix-nav" (landing), the 2nd in a row."#])
        let third = try XCTUnwrap(tests(failed: true, id: "t3").first)
        XCTAssertEqual(third.name, "tool end")
        XCTAssertEqual(third.line, #"claude's tests failed on "fix-nav" (landing), the 3rd in a row."#)
        XCTAssertEqual(third.facts["failed_before"], .int(2))
        XCTAssertEqual(third.facts["took"], "short", "40 s is short")
        XCTAssertEqual(third.facts["took_ms"], .int(40_000))
        XCTAssertEqual(third.about, "claude/s1")

        XCTAssertEqual(tests(failed: false, id: "t4").map(\.line),
                       [#"claude's tests passed on "fix-nav" (landing) after failing."#])
        XCTAssertEqual(tests(failed: false, id: "t5"), [], "a pass with no failures before isn't notable")

        rig.wait(60_000)
        let finish = hook(.turnEnd, message: "All green now.")
        XCTAssertEqual(finish.map(\.name), ["last_message"], "the turn end waits for it with no line of its own")
        XCTAssertEqual(finish.map(\.wakesBrain), [true], "the message's reading wakes the brain, not the turn end")
        let end = try XCTUnwrap(finish.last)
        XCTAssertEqual(end.line,
                       #"claude finished turn 1 on "fix-nav" (landing): done, a long turn, 5 tool calls, after 3 failed checks, saying it's done."#,
                       "the finish's line, saying what its message said: 4 min is long; failed calls count the same; it finally worked")
        XCTAssertEqual(end.notes, [], "a claim is no phrase")
        XCTAssertTrue(rig.pipeline.done(about: end.id).isEmpty, "no rule cheers")
        XCTAssertEqual(end.facts["comeback"], "tests", "the facts keep what the line leaves out")
        XCTAssertEqual(end.facts["tools_failed"], .int(3))
        XCTAssertEqual(end.facts["outcome"], "done")
        XCTAssertEqual(end.facts["message"], .object(["length": "words", "kind": "done"]), "its reading, never its words")
    }

    /// A failed turn says how many checks failed on the way, so a failure
    /// after others reads as bigger than the first; so does a done one, a
    /// finish that finally worked; a stopped one doesn't; and the next turn
    /// starts counting again.
    func testAFailedFinishCountsItsFailedChecks() throws {
        hook(.turnStart)
        tests(failed: true, id: "t1")
        tests(failed: true, id: "t2")
        let failed = try XCTUnwrap(hook(.turnFailed, error: "other").first)
        XCTAssertEqual(failed.line, #"claude finished turn 1 on "fix-nav" (landing): failed, a long turn, 2 tool calls, after 2 failed checks."#)
        XCTAssertEqual(failed.facts["checks_failed"], .int(2))

        hook(.turnStart)
        tests(failed: true, id: "t3")
        XCTAssertEqual(hook(.turnFailed, error: "other").map(\.line),
                       [#"claude finished turn 2 on "fix-nav" (landing): failed, a short turn, 1 tool call, after a failed check."#])

        hook(.turnStart)
        XCTAssertEqual(hook(.turnFailed, error: "other").map(\.line),
                       [#"claude finished turn 3 on "fix-nav" (landing): failed, a very short turn, no tool calls."#],
                       "a turn counts only its own failed checks")
        XCTAssertEqual(EventLine.turnEnd(agent: "claude", turn: 1, thread: "\"x\"", outcome: "done", lengthMs: 0, tools: 2, failedChecks: 2),
                       #"claude finished turn 1 on "x": done, a very short turn, 2 tool calls, after 2 failed checks."#,
                       "a done finish counts its failed checks: it finally worked")
        XCTAssertEqual(EventLine.turnEnd(agent: "claude", turn: 1, thread: "\"x\"", outcome: "stopped", lengthMs: 0, tools: 2, failedChecks: 2),
                       #"claude finished turn 1 on "x": stopped, a very short turn, 2 tool calls."#, "a stopped one doesn't")
    }

    /// The same for a push that went out, by its own name.
    func testAFinishJustAfterAPushItReactedToSaysSo() throws {
        hook(.turnStart)
        let key = try XCTUnwrap(rig.core.sessions.keys.first)
        let push = rig.pipeline.harness.emit(Event(at: rig.now, source: .claude, type: .act, phase: .end,
                                                            row: ActRow(specificType: "push", session: key, words: "git push", passed: true)))
        rig.pipeline.harness.emit(Event.did("Boop had a proud moment.", for: push.seq, action: MomentOutput.outputName, by: "brain", open: true, at: rig.now))
        rig.wait(20_000)
        let just = try XCTUnwrap(hook(.turnEnd).first)
        XCTAssertTrue(just.line.hasSuffix("just after the push Boop already reacted to."), just.line)
        XCTAssertEqual(just.facts["reacted_to_push"], .bool(true))
        XCTAssertEqual(just.facts["reacted_to_fix"], .bool(false))
    }

    /// Pins `TranscriptView.cheeredJustNowMs`: a finish within the minute of a
    /// fix says the fix was reacted to, as that win was the reaction's. A
    /// reaction that never played, no reaction, a minute gone, or a failed
    /// finish says nothing: then the finish carries the win or the failure.
    func testAFinishJustAfterAFixItReactedToSaysSo() throws {
        func fixed(_ turn: Int, reaction: (Int) -> Void) throws {
            hook(.turnStart)
            tests(failed: true, id: "t\(turn)a")
            let fix = try XCTUnwrap(tests(failed: false, id: "t\(turn)b").first)
            reaction(fix.seq)
        }
        let harness = rig.pipeline.harness
        func react(_ seq: Int) -> Event {
            harness.emit(Event.did("Boop had a proud moment.", for: seq, action: MomentOutput.outputName, by: "brain", open: true, at: rig.now))
        }

        try fixed(1) { _ = react($0) }
        rig.wait(20_000)
        let just = try XCTUnwrap(hook(.turnEnd).first)
        XCTAssertTrue(just.line.hasSuffix(#"after a failed check, just after the fix Boop already reacted to."#), just.line)
        XCTAssertEqual(just.facts["reacted_to_fix"], .bool(true))

        try fixed(2) { _ = react($0) }
        rig.wait(60_000)
        try XCTAssertFalse(XCTUnwrap(hook(.turnEnd).first).line.contains("just after"), "a minute on, it's the finish's own win")

        try fixed(3) { harness.emit(Event.ended(react($0).seq, action: MomentOutput.outputName, by: "brain", failed: "waited too long", at: rig.now)) }
        rig.wait(20_000)
        try XCTAssertFalse(XCTUnwrap(hook(.turnEnd).first).line.contains("just after"), "a reaction that never played is no reaction")

        try fixed(4) { _ in }
        rig.wait(20_000)
        try XCTAssertFalse(XCTUnwrap(hook(.turnEnd).first).line.contains("just after"), "nor is none")

        try fixed(5) { _ = react($0) }
        rig.wait(20_000)
        try XCTAssertFalse(XCTUnwrap(hook(.turnFailed, error: "other").first).line.contains("just after"), "a failed finish is news")
    }

    /// Pins `EventLine.bigDeletion`: a turn whose edits removed 500 lines
    /// or more, net, says how many are gone; fewer, or as many added back,
    /// says nothing.
    func testABigDeletionSaysHowManyLinesAreGone() {
        func line(_ gone: Int) -> String {
            EventLine.turnEnd(agent: "claude", turn: 1, thread: "\"x\"", outcome: "done", lengthMs: 0, tools: 3, linesGone: gone)
        }
        XCTAssertEqual(line(1200), #"claude finished turn 1 on "x": done, a very short turn, 3 tool calls, 1,200 lines gone."#)
        XCTAssertEqual(line(500), #"claude finished turn 1 on "x": done, a very short turn, 3 tool calls, 500 lines gone."#)
        XCTAssertEqual(line(499), #"claude finished turn 1 on "x": done, a very short turn, 3 tool calls."#)
        XCTAssertEqual(line(-800), line(0))
    }

    /// What you said, long, is cut, on one line.
    func testLongWordsAreCut() {
        let long = String(repeating: "word ", count: 200)
        let note = EventLine.said(long, to: "Boop")!
        XCTAssertEqual(note.count, "You said to Boop: \"\"".count + EventLine.messageMax)
        XCTAssertTrue(note.hasSuffix("…\""))
        XCTAssertEqual(EventLine.turnEnd(agent: "claude", turn: 1, thread: "\"x\"", outcome: "done", lengthMs: 0, tools: 1),
                       #"claude finished turn 1 on "x": done, a very short turn, 1 tool call."#)
        XCTAssertEqual(EventLine.turnEnd(agent: "claude", turn: 1, thread: "\"x\"", outcome: "done", lengthMs: 0, tools: 0),
                       #"claude finished turn 1 on "x": done, a very short turn, no tool calls."#)
    }

    /// Which view events are kept. By default a tool call's
    /// start is read but not kept, its wait on you is, and its end only
    /// when notable; sessions and subagents are never kept.
    func testTheKeepRule() {
        func keeps(_ type: Event.Kind, _ phase: Event.Phase?, notable: Bool) -> Bool {
            TranscriptView.keeps(type, phase, notable: notable)
        }
        XCTAssertTrue(keeps(.turn, .start, notable: false))
        XCTAssertFalse(keeps(.tool, .start, notable: true))
        XCTAssertTrue(keeps(.tool, .wait, notable: false))
        XCTAssertFalse(keeps(.tool, .end, notable: false))
        XCTAssertTrue(keeps(.tool, .end, notable: true))
        XCTAssertFalse(keeps(.session, .start, notable: true), "only a compaction's start has a line")
        XCTAssertTrue(keeps(.needsYou, .end, notable: false), "answering a request has a line")
        XCTAssertFalse(keeps(.subagent, .start, notable: true))
        XCTAssertFalse(keeps(.subagent, .end, notable: true))
        XCTAssertTrue(keeps(.poke, nil, notable: false))

        hook(.sessionStart)
        hook(.turnStart)
        XCTAssertEqual(hook(.activity, tool: "Bash", topic: "tests", id: "t"), [], "a start isn't kept")
    }

    /// A helper starting (`SubagentStart`), like one ending,
    /// makes no view event and isn't the thread's turn: the turn it came in
    /// ends as its own.
    func testASubagentsStartIsNoViewEvent() {
        hook(.turnStart)
        XCTAssertEqual(events(rig.send(.subagentStart, subagent: "a1")), [])
        rig.wait(1000)
        XCTAssertEqual(hook(.turnEnd).map(\.line), [#"claude finished turn 1 on "fix-nav" (landing): done, a very short turn, no tool calls."#])
    }

    /// Routine tool uses are only counted.
    func testRoutineToolUsesAreCounted() {
        hook(.turnStart)
        XCTAssertEqual(hook(.activity, tool: "Edit", done: true), [])
        XCTAssertEqual(hook(.activity, tool: "mcp__x__y", failed: true, done: true, error: "other"), [])
        XCTAssertEqual(hook(.turnEnd).first!.facts["tools_failed"], .int(1), "counted in the facts")
    }

    /// Codex says nothing about failures, so its tool uses are `unknown`
    /// and never notable.
    func testCodexToolUsesAreUnknown() {
        hook(.turnStart, agent: .codex, session: "c1")
        XCTAssertEqual(hook(.activity, agent: .codex, session: "c1", tool: "shell", topic: "tests", done: true), [])
        XCTAssertEqual(hook(.turnEnd, agent: .codex, session: "c1").first?.facts["tools"], .int(1), "counted")
    }

    /// A failed check's error is in its facts, not its line.
    func testAToolErrorIsLeftOutOfTheLine() {
        hook(.turnStart)
        hook(.activity, tool: "Bash", topic: "build", id: "b")
        let failed = hook(.activity, tool: "Bash", topic: "build", failed: true, done: true, id: "b", error: "timeout")
        XCTAssertEqual(failed.map(\.line), [#"claude's build failed on "fix-nav" (landing)."#])
        XCTAssertEqual(failed.first?.facts["error"], "timeout")
    }

    /// A failed turn, a stopped one, and a very long one; turn starts say
    /// nothing of the gap; a thread with no workspace is named by its
    /// project.
    func testTurnEnds() {
        hook(.turnStart, workspace: nil)
        rig.wait(5000)
        let failed = hook(.turnFailed, workspace: nil, error: "rate_limit").first
        XCTAssertEqual(failed?.line, #"claude finished turn 1 on "landing": stopped, a very short turn, no tool calls."#, "a limit cut it off: it didn't fail")
        XCTAssertEqual(failed?.facts["error"], "rate_limit")
        XCTAssertEqual(TranscriptView.wakes[failed!.name.replacingOccurrences(of: " ", with: "_")], 1,
                       "a finish keeps its pass while it waits")
        rig.wait(30_000)
        let start = hook(.turnStart, workspace: nil).first
        XCTAssertEqual(start?.line, #"claude started turn 2 on "landing"."#)
        XCTAssertNil(TranscriptView.wakes[start!.name.replacingOccurrences(of: " ", with: "_")], "a turn's start never wakes a pass")
        rig.wait(90_000)
        let stopped = hook(.turnStopped, workspace: nil, tool: "Bash")
        XCTAssertEqual(stopped.first?.line, #"claude finished turn 2 on "landing": stopped, a long turn, no tool calls."#)
        rig.wait(20 * 60_000)
        XCTAssertEqual(hook(.turnStart, workspace: nil).first?.line, #"claude started turn 3 on "landing"."#)
        rig.wait(6 * 60_000)
        XCTAssertEqual(hook(.turnEnd, workspace: nil).first?.line,
                       #"claude finished turn 3 on "landing": done, a very long turn, no tool calls."#)
    }

    /// The view lets late hooks go as the
    /// core does (`SessionFold`). Claude's idle notice within 30 s of a
    /// prompt ends no turn; a call's result that lands after its turn
    /// stopped opens none, so no working check-in comes; and a session
    /// that ended isn't back until it starts again.
    func testLateHooksAreLetGoAsTheCoreLetsThemGo() {
        XCTAssertEqual(SessionFold.idleNoticeMinMs, 30_000)
        rig = CoreRig(seed: 7, rules: .often)
        hook(.turnStart)
        rig.wait(10_000)
        XCTAssertEqual(events(rig.send(.turnStopped, workspace: "fix-nav", notice: true)), [], "a stale idle notice")
        hook(.activity, tool: "Bash", id: "t1")
        rig.wait(1000)
        XCTAssertEqual(hook(.turnStopped, tool: "Bash").map(\.name), ["turn end"])
        hook(.activity, tool: "Bash", done: true, id: "t1")
        XCTAssertEqual(workCheckIns(rig.wait(10 * 60_000)), [], "the late result opened no turn")
        hook(.sessionEnd)
        hook(.activity, tool: "Bash", id: "t2")
        XCTAssertEqual(workCheckIns(rig.wait(10 * 60_000)), [], "a call from before the end")
        XCTAssertEqual(hook(.turnStart).first?.line, #"claude started turn 1 on "fix-nav" (landing)."#, "back, from turn 1")
    }

    /// The view's sessions are agent-hooks' `SessionTracker`, as the core's
    /// are, so the working check-in comes only while the core shows the
    /// session working. Here a request waits, a subagent's call goes on
    /// beside it, and then the safety net's 10 silent minutes expire the
    /// request: the session is idle, and no working check-in says
    /// otherwise. Before, the view kept a fold of its own, which counted
    /// the safety net from the request only, and so worked on for the
    /// hour.
    func testTheViewWorksOnlyWhenTheCoreDoes() {
        rig = CoreRig(seed: 7, rules: .often)
        hook(.turnStart)
        hook(.activity, tool: "Bash", id: "t1")
        hook(.needsYou, tool: "Bash")
        rig.wait(1000)
        rig.send(.activity, subagent: "a1", tool: "Read", id: "r1")
        XCTAssertNotNil(rig.state.attn, "the subagent's call doesn't answer the request")
        rig.wait(SessionFold.safetyNetMs)
        XCTAssertEqual(rig.state.doing, "idle")
        XCTAssertEqual(workCheckIns(rig.wait(20 * 60_000)), [], "no working check-in")
        XCTAssertFalse(rig.view.isWorking(at: rig.now, rig.pipeline.transcript.view(now: rig.now)))
    }

    /// Nothing but what you say wakes the brain while
    /// something needs you, a poke included (the tap opens the thread),
    /// and nothing with no brain; the view events still come.
    /// "Needs you" is kept as the tool call's wait, from the core's action.
    func testGates() {
        hook(.turnStart)
        let asked = hook(.needsYou, tool: "Bash")
        XCTAssertEqual(asked.map(\.line), [#"claude needs you on "fix-nav" (landing)."#])
        XCTAssertEqual(asked.map(\.name), ["tool wait"])
        XCTAssertFalse(asked[0].wakesBrain)
        XCTAssertEqual(rig.ruleActions, ["needs_you start"])
        XCTAssertFalse(hook(.turnEnd, session: "s2").contains(where: \.wakesBrain), "something needs you")
        XCTAssertFalse(events(rig.poke()).first!.wakesBrain, "a poke opens the thread instead")
        hook(.activity, tool: "Bash")
        XCTAssertEqual(rig.ruleActions, ["needs_you start", "open_thread", "needs_you end"], "answered")
        XCTAssertFalse(hook(.turnStart, session: "s3").first!.wakesBrain, "a turn's start never does")
        rig.wait(3000)
        XCTAssertTrue(events(rig.poke()).first!.wakesBrain)
        rig.pipeline.brain = false
        rig.wait(3000)
        XCTAssertFalse(events(rig.poke()).first!.wakesBrain, "no key, not even a poke")
    }

    /// A thread silent for a day is let go at any session's next event, as
    /// the core lets its session go, not only at its own: a session killed
    /// without its `SessionEnd` doesn't stay in the view for good. One that
    /// comes back starts again from turn 0.
    func testASilentThreadIsLetGo() {
        hook(.turnStart)
        hook(.turnEnd)
        rig.now += SessionFold.forgetMs
        hook(.turnStart, session: "s2")
        XCTAssertNil(rig.pipeline.threads["claude/s1"])
        XCTAssertNil(rig.core.sessions["claude/s1"])
        XCTAssertEqual(hook(.turnStart).map(\.line), [#"claude started turn 1 on "fix-nav" (landing)."#])
    }

    /// Pokes: every one wakes the brain,
    /// counted in a row, and its wiggle goes under it.
    func testPokes() {
        XCTAssertEqual(TranscriptView.inARowMs, 3000)
        hook(.sessionStart)  // awake: a poke with no session open finds Boop asleep
        let one = events(rig.poke())
        XCTAssertEqual(one.map(\.line), ["You poked \(creature)."])
        XCTAssertEqual(one.map(\.name), ["poke"])
        XCTAssertTrue(one[0].wakesBrain)
        XCTAssertEqual(rig.pipeline.done(about: one[0].id).map(\.message), ["\(creature) wiggled on its own."])
        XCTAssertEqual(rig.pipeline.done(about: one[0].id).map(\.by), ["rule"])
        var last: [ViewEvent] = []
        for _ in 0..<3 { rig.wait(1000); last = events(rig.poke()) }
        XCTAssertEqual(last.map(\.line), ["You poked \(creature), the 4th in a row."])
        XCTAssertEqual(last[0].facts["in_a_row"], .int(4))
        XCTAssertTrue(last[0].wakesBrain, "no limit")
        rig.wait(3000)
        XCTAssertEqual(events(rig.poke()).map(\.line), ["You poked \(creature)."], "3 s apart starts a new run")
        // While something needs you there's no wiggle: the tap opens the
        // thread, and doesn't wake the brain.
        hook(.turnStart)
        hook(.needsYou, tool: "Bash")
        let seen = events(rig.poke())
        XCTAssertEqual(rig.pipeline.done(about: seen[0].id).map(\.message), ["\(creature) opened the thread that needs you on the Mac."])
        XCTAssertFalse(seen[0].wakesBrain)
    }

    /// What you say to Boop: one line, quoted and cut to
    /// 300 characters like your prompt, that always wakes the brain, even
    /// while something needs you. The raw event keeps 2,000 characters, and
    /// words that are only space make no view event.
    func testWhatYouSay() throws {
        let said = events(rig.said("are the tests\npassing yet?"))
        XCTAssertEqual(said.map(\.line), [#"You said to \#(creature): "are the tests passing yet?""#])
        XCTAssertEqual(said.map(\.name), ["talk"])
        XCTAssertTrue(said[0].wakesBrain)
        XCTAssertEqual(TranscriptView.wakes[said[0].name], 2, "it goes ahead of a finish waiting")
        XCTAssertNil(said[0].about)
        XCTAssertEqual(said[0].facts["words"], "are the tests\npassing yet?")
        XCTAssertEqual(said[0].facts["by"], "device")
        let raw = try XCTUnwrap(rig.pipeline.transcript.events.last)
        XCTAssertEqual(raw.from, .mic)
        XCTAssertEqual(raw.type, .said)
        XCTAssertEqual(raw.specificType, "device")

        let long = try XCTUnwrap(events(rig.said(String(repeating: "a", count: 2500), by: .app)).first)
        XCTAssertEqual(long.line.count, #"You said to \#(creature): """#.count + EventLine.messageMax)
        XCTAssertTrue(long.line.hasSuffix(#"…""#))
        XCTAssertEqual(rig.pipeline.transcript.events.last?["words"]?.string?.count, 2000)
        XCTAssertEqual(long.facts["by"], "app")

        XCTAssertEqual(events(rig.said(" \n ")), [])

        hook(.turnStart)
        hook(.needsYou, tool: "Bash")
        XCTAssertEqual(events(rig.said("ok")).map(\.wakesBrain), [true], "even while something needs you")
    }

    /// A reaction a tap cut short stays in
    /// progress while the pokes go on (3 s apart at most), so the barrage
    /// gets it once: `Reactions` holds it, and ends it as done once
    /// an event stops the pokes: anything but another poke of the run,
    /// "needs you", or MellowHarness's own events.
    func testWhatStopsThePokes() {
        func stops(_ e: Event) -> Bool { TranscriptView.stopsThePokes(e, rig.pipeline.transcript.view(before: e)) }
        func last(_ type: Event.Kind) -> Event { rig.pipeline.transcript.events.last { $0.type == type }! }
        rig.poke()
        XCTAssertTrue(stops(last(.poke)), "the first poke starts a run")
        rig.wait(2900)
        rig.poke()
        XCTAssertFalse(stops(last(.poke)), "the pokes go on")
        rig.wait(3000)
        rig.poke()
        XCTAssertTrue(stops(last(.poke)), "3 s apart is a new run")
        hook(.turnStart)
        XCTAssertTrue(stops(last(.turn)), "something else happened")
        hook(.needsYou, tool: "Bash")
        XCTAssertFalse(stops(last(.needsYou)), "\"needs you\" is the rules', not something happening")
        let did = rig.pipeline.transcript.events.last { $0.kind == Event.did }!
        XCTAssertFalse(stops(did), "nor are MellowHarness's own events")
    }

    /// A poke doesn't wake the brain while the brain's
    /// reaction to its run's pokes in a row, from the third
    /// (`answersRunFrom`), is in progress, a tap-cut one included, unless
    /// the mood changed since it started. The first two pokes' reactions
    /// don't count, and a new run (3 s apart) wakes it.
    func testAPokeWaitsWhileItsRunIsBeingAnswered() {
        XCTAssertEqual(TranscriptView.answersRunFrom, 3)
        func react(to poke: ViewEvent, _ name: String = "react", started: Bool = true) -> Int {
            rig.pipeline.record(Event.action(at: rig.now, phase: started ? .start : nil,
                                      name: name, data: ["for": .int(Int64(poke.seq)), "by": "brain", "ok": true,
                                                                 "message": "Boop did it."])).seq
        }
        func end(_ seq: Int, _ why: String? = nil) {
            rig.pipeline.record(Event.action(at: rig.now, phase: .end, name: "react",
                                      data: ["for": .int(Int64(seq)), "by": "brain", "outcome": why == nil ? "done" : "failed",
                                             "why": why.map { .string($0) } ?? .null]))
        }
        let answering = "\(creature) is answering these pokes"
        // A reaction a tap cut short stays open while the pokes go on
        // (`Reactions`).
        let single = events(rig.poke())[0]
        XCTAssertTrue(single.wakesBrain)
        _ = react(to: single)
        rig.wait(500)
        let second = events(rig.poke())[0]
        XCTAssertTrue(second.wakesBrain, "a single poke's reaction doesn't answer the run")
        _ = react(to: second)
        rig.wait(500)
        let third = events(rig.poke())[0]
        XCTAssertEqual(third.facts["in_a_row"], .int(3))
        XCTAssertTrue(third.wakesBrain, "nor does two pokes' reaction")
        let happy = react(to: third)
        rig.wait(500)
        var next = events(rig.poke())[0]
        XCTAssertFalse(next.wakesBrain, "three pokes' reaction is playing")
        XCTAssertEqual(rig.pipeline.whyNotWake(rig.pipeline.transcript.event(next.seq)!), answering)
        _ = happy  // a tap cuts it short: it stays in progress while the pokes go on
        rig.wait(500)
        next = events(rig.poke())[0]
        XCTAssertFalse(next.wakesBrain, "cut short by a tap, it's still in progress")

        _ = react(to: next, MoodOutput.outputName, started: false)
        rig.wait(500)
        next = events(rig.poke())[0]
        XCTAssertTrue(next.wakesBrain, "the mood changed since")
        let grumpy = react(to: next)
        rig.wait(500)
        XCTAssertFalse(events(rig.poke())[0].wakesBrain, "the new reaction answers the run")
        end(grumpy)
        rig.wait(500)
        XCTAssertTrue(events(rig.poke())[0].wakesBrain, "it played out")

        let last = events(rig.poke())[0]
        _ = react(to: last)  // cut short by a tap
        rig.wait(2900)
        XCTAssertFalse(events(rig.poke())[0].wakesBrain, "within 3 s, the same run")
        rig.wait(3000)
        XCTAssertTrue(events(rig.poke())[0].wakesBrain, "3 s apart is a new run")
    }

    /// A shake's line counts the shakes in a row, each within 4 s of the
    /// last (`InARow.Kind.shakes`), so Boop can go from whoa to cross;
    /// every shake wakes the brain, even while Boop reacts to one. The
    /// board's `startle`, a thump on the desk, is none.
    func testShakesInARow() {
        XCTAssertEqual(InARow.Kind.shakes.gapMs, 4000)
        let shake = "dizzy"
        var shakes: [ViewEvent] = []
        for _ in 0..<5 {
            let e = events(rig.gesture(shake))[0]
            XCTAssertTrue(e.wakesBrain, "every shake wakes the brain")
            shakes.append(e)
            if shakes.count == 3 {
                rig.pipeline.record(Event.action(at: rig.now, phase: .start, name: "react",
                                                 data: ["for": .int(Int64(e.seq)), "by": "brain", "ok": true,
                                                        "message": "Boop did it."]))
            }
            rig.wait(1600)
        }
        XCTAssertEqual(shakes.map(\.line), ["You shook \(creature).", "You shook \(creature), the 2nd in a row.",
                                            "You shook \(creature), the 3rd in a row.", "You shook \(creature), the 4th in a row.",
                                            "You shook \(creature), the 5th in a row."])
        XCTAssertEqual(shakes[2].facts["in_a_row"], .int(3))
        rig.wait(4000)
        XCTAssertEqual(events(rig.gesture("startle"))[0].line, "Something thumped the desk by \(creature).")
        XCTAssertEqual(events(rig.gesture(shake))[0].line, "You shook \(creature).", "4 s apart is a new run")
        XCTAssertEqual(events(rig.gesture("stroke"))[0].line, "You stroked \(creature).", "other gestures aren't counted")
    }

    /// While a thread works, the working check-in comes. With nothing
    /// happening and no personality's idle pace, none comes at all: moods
    /// fade by the clock, so nothing asks the brain through a quiet day.
    func testCheckIns() {
        hook(.turnStart)
        rig.wait(50 * 60_000)
        let working = rig.views.filter { $0.type == .checkIn }
        XCTAssertGreaterThan(working.count, 10, "the working check-in")
        XCTAssertTrue(working.allSatisfy { $0.line.hasPrefix(#"claude is still working on "fix-nav" (landing), a "#) && !$0.wakesBrain },
                      "each a line the rules answer, never a pass")
        XCTAssertEqual(working.last?.line, #"claude is still working on "fix-nav" (landing), a very long turn."#)
        hook(.turnEnd)
        XCTAssertEqual(events(rig.wait(5 * 60 * 60_000)).filter { $0.type == .checkIn }, [], "no check-in by the hour")
    }

    /// Quick wins in a row on a thread are counted on the finish of a work
    /// turn; a failure, a stop, a turn of 5 minutes or more, or 10 minutes
    /// between wins starts again. A chat turn neither counts nor ends a run.
    func testTheFinishCountsQuickWinsInARow() {
        XCTAssertEqual(TranscriptView.quickWinMs, 5 * 60_000)
        XCTAssertEqual(InARow.Kind.quickWins.gapMs, 10 * 60_000)
        func edit() {
            hook(.activity, tool: "Edit", id: "e")
            hook(.activity, tool: "Edit", done: true, id: "e")
        }
        for i in 1...7 {
            hook(.turnStart)
            edit()
            rig.wait(30_000)
            let run = i < 2 ? "" : ", the \(EventLine.nth(i)) quick win in a row"
            XCTAssertEqual(hook(.turnEnd).map(\.line), [#"claude finished turn \#(i) on "fix-nav" (landing): done, a short turn, 1 tool call\#(run)."#])
            rig.wait(60_000)
        }
        func win(after ms: Int64 = 30_000, work: Bool = true) -> JSONValue? {
            hook(.turnStart)
            if work { edit() }
            rig.wait(ms)
            return hook(.turnEnd).first?.facts["wins_in_a_row"]
        }
        XCTAssertEqual(win(work: false), .int(7), "a chat turn is no win, and ends no run")
        hook(.turnStart)
        edit()
        hook(.turnFailed, error: "other")
        XCTAssertEqual(win(), .int(1), "a failure ends the run, which the facts count whole")
        XCTAssertEqual(win(), .int(2))
        XCTAssertEqual(win(after: 5 * 60_000), .int(0), "a very long turn is no quick win, and ends the run")
        XCTAssertEqual(win(), .int(1))
        rig.wait(10 * 60_000)
        XCTAssertEqual(win(), .int(1), "10 minutes after the last win starts again")
    }

    /// A turn whose last message gives up is no quick win, though it ended
    /// "done": its finish counts no run, and the run starts again after it
    /// (lane 10's K2 side finding; eval 27).
    func testAGiveUpIsNoQuickWin() {
        func turn(_ message: String? = nil) -> [ViewEvent] {
            hook(.turnStart)
            hook(.activity, tool: "Edit", topic: "docs", id: "e")
            hook(.activity, tool: "Edit", topic: "docs", done: true, id: "e")
            rig.wait(30_000)
            let end = hook(.turnEnd, message: message)
            rig.wait(60_000)
            return end
        }
        turn()
        turn()
        let gaveUp = turn("The login tests are still failing. I couldn't get them to pass.")
        let finish = gaveUp.first { $0.type == .lastMessage }
        XCTAssertEqual(finish?.facts["message"]?.object?["kind"], "stuck", "\(gaveUp.map(\.line))")
        XCTAssertFalse(finish?.line.contains("quick win") ?? true, finish?.line ?? "no finish")
        XCTAssertEqual(finish?.facts["wins_in_a_row"], .int(0))
        XCTAssertEqual(turn().first?.facts["wins_in_a_row"], .int(1), "the run starts again")
        XCTAssertEqual(turn("I fixed the layout, but the login test still fails.").first { $0.type == .lastMessage }?.facts["wins_in_a_row"], .int(0),
                       "part of it isn't working: no win either")
    }

    /// Each working check-in on a turn is counted in its facts, for the
    /// rule's Moment (rounds of 4), and says what the turn's latest command
    /// was about; the next turn starts counting again.
    func testCheckInsAreNumberedAndSayTheTopic() {
        hook(.turnStart)
        hook(.activity, tool: "Bash", topic: "tests", id: "t")
        rig.wait(20 * 60_000)
        let beats = rig.views.filter { $0.type == .checkIn }
        XCTAssertGreaterThan(beats.count, 5)
        XCTAssertTrue(beats.allSatisfy { $0.line.hasSuffix(" turn, running tests.") }, beats.map(\.line).joined(separator: "\n"))
        XCTAssertEqual(EventLine.round, 4)
        XCTAssertEqual(beats.prefix(6).map(\.facts["check_in"]), (1...6).map { .int($0) })
        XCTAssertEqual(beats.prefix(6).map { EventLine.rung(Int($0.facts["check_in"]?.int ?? 0), of: EventLine.round) }, [1, 2, 3, 4, 1, 2],
                       "and round again")
        XCTAssertEqual(beats.last?.facts["check_in"], .int(Int64(beats.count)))
        hook(.turnEnd)
        hook(.turnStart)
        let before = rig.views.count
        rig.wait(4 * 60_000)
        let next = rig.views.dropFirst(before).filter { $0.type == .checkIn }
        XCTAssertEqual(next.first?.notes, [], "a new turn's first check-in")
        XCTAssertTrue(next.first?.line.hasSuffix(" turn.") ?? false, "and no topic yet: \(next.first?.line ?? "none")")
        XCTAssertEqual(EventLine.working(agent: "codex", thread: "\"x\"", ms: 0, topic: "inspect"), #"codex is still working on "x", a very short turn."#)
    }

    /// No session's start is a line, the agent's context compacting
    /// mid-turn included: nothing Boop reacts to.
    func testASessionsStartIsNoLine() {
        hook(.turnStart)
        XCTAssertEqual(events(rig.send(.sessionStart, workspace: "fix-nav", source: "compact")), [], "a compaction")
        XCTAssertNil(TranscriptView.wakes["session_start"])
        XCTAssertEqual(events(rig.send(.sessionStart, session: "s2", workspace: "fix-nav", source: "startup")), [], "a fresh session isn't")
        XCTAssertEqual(events(rig.send(.sessionStart, session: "s3", workspace: "fix-nav", source: "resume")), [], "nor a resumed one")
    }

    /// Answering a request (allowing or denying it) is a line that wakes
    /// the brain once "needs you" clears; one forgotten after 10 minutes
    /// isn't.
    func testAnsweringARequestIsALine() throws {
        hook(.turnStart)
        hook(.needsYou, tool: "Bash")
        rig.wait(30_000)
        let answered = hook(.activity, tool: "Bash", failed: false, done: true).filter { $0.type == .needsYou }
        XCTAssertEqual(answered.map(\.line), [#"You answered claude on "fix-nav" (landing)."#])
        XCTAssertEqual(answered.map(\.name), ["needs_you end"])
        XCTAssertEqual(answered.first?.facts[TranscriptView.answerKindFact], "approve")
        XCTAssertTrue(answered.allSatisfy(\.wakesBrain))

        hook(.needsYou, tool: "Bash")
        let forgotten = events(rig.wait(11 * 60_000)).filter { $0.type == .needsYou }
        XCTAssertEqual(forgotten, [], "the safety net cleared it: nobody answered")
    }

    func testAnswersRememberEachRequestAndOnlyTheLastWakesBoop() throws {
        hook(.turnStart, session: "question")
        hook(.turnStart, session: "plan")
        hook(.needsYou, session: "question", tool: "AskUserQuestion")
        hook(.needsYou, session: "plan", tool: "ExitPlanMode")
        let question = try XCTUnwrap(hook(.activity, session: "question", tool: "AskUserQuestion", done: true)
            .first { $0.type == .needsYou })
        XCTAssertEqual(question.facts[TranscriptView.answerKindFact], "question")
        XCTAssertFalse(question.wakesBrain, "the plan still needs a review")
        let plan = try XCTUnwrap(hook(.activity, session: "plan", tool: "ExitPlanMode", done: true)
            .first { $0.type == .needsYou })
        XCTAssertEqual(plan.facts[TranscriptView.answerKindFact], "plan")
        XCTAssertTrue(plan.wakesBrain)
    }

    func testAnswerFollowsTheLastAskerWithinOneSession() throws {
        rig.send(.turnStart)
        rig.send(.needsYou, tool: "Bash")
        rig.send(.needsYou, subagent: "helper", tool: "AskUserQuestion")
        XCTAssertTrue(hook(.activity, tool: "Bash", done: true).allSatisfy { $0.type != .needsYou })
        let last = events(rig.send(.activity, subagent: "helper", tool: "AskUserQuestion", done: true))
        XCTAssertEqual(last.first { $0.type == .needsYou }?.facts[TranscriptView.answerKindFact], "question")
    }

    /// A poke with no session open says Boop was asleep.
    func testAPokeSaysWhetherBoopSlept() {
        XCTAssertEqual(events(rig.poke()).map(\.line), ["You poked Boop while it slept."])
        rig.wait(1000)
        XCTAssertEqual(events(rig.poke()).map(\.line), ["You poked Boop, the 2nd in a row."], "the first poke woke it")
        rig.wait(3 * 60_000)
        hook(.sessionStart)
        rig.wait(10_000)
        for _ in 0..<3 { rig.poke() }
        rig.wait(60_000)
        let fresh = events(rig.poke())
        XCTAssertEqual(fresh.map(\.line), ["You poked Boop."], "a fresh run")
        XCTAssertEqual(fresh.first?.facts["asleep"], .bool(false))
    }

    /// The idle check-ins go by your hands too: at the Mac all day with no
    /// agent, they come all day; none while it's locked, or 2 hours after you last touched it.
    func testIdleCheckInsLastAsLongAsYouDo() {
        rig = CoreRig(rules: Personality.Rules(frontMatter: "idle_heartbeat: 900-1800"))
        rig.poke()
        rig.view.lastInputAt = { [unowned self] in rig.now }
        let checks = { (views: [ViewEvent]) in views.filter { $0.type == .checkIn }.count }
        let day = checks(events(rig.wait(8 * 60 * 60_000)))
        XCTAssertGreaterThanOrEqual(day, 16)
        XCTAssertLessThanOrEqual(day, 32)
        let last = rig.now
        rig.view.lastInputAt = { last }
        XCTAssertGreaterThan(checks(events(rig.wait(2 * 60 * 60_000))), 0)
        XCTAssertEqual(checks(events(rig.wait(4 * 60 * 60_000))), 0, "you left it alone")
        rig.view.lastInputAt = { [unowned self] in rig.now }
        rig.note(Fx(rig.pipeline.lock(PresenceDetector.lockEvent(at: rig.now))))
        XCTAssertEqual(checks(events(rig.wait(2 * 60 * 60_000))), 0, "nobody sees a locked Mac")
    }

    /// With a personality's `idle_heartbeat`, the idle check-in comes at
    /// that pace for 2 hours after the last activity while a session is
    /// open, as a check-in naming the thread last active; then none.
    /// Never while you're away.
    func testIdleCheckIns() {
        XCTAssertEqual(TranscriptView.idleWindowMs, 2 * 60 * 60_000)
        rig = CoreRig(rules: Personality.Rules(frontMatter: "idle_heartbeat: 900-1800"))
        XCTAssertEqual(rig.view.rules.idleCheckInMs, 900_000...1_800_000)
        hook(.turnStart)
        hook(.turnEnd)
        let idle = { (views: [ViewEvent]) in views.filter { $0.type == .checkIn } }
        let beats = idle(events(rig.wait(3 * 60 * 60_000)))
        let checkIns = beats.filter { $0.facts["idle_minutes"] != nil }
        XCTAssertGreaterThanOrEqual(checkIns.count, 4, beats.map(\.line).joined(separator: "\n"))
        XCTAssertLessThanOrEqual(checkIns.count, 8)
        XCTAssertTrue(checkIns.allSatisfy { $0.line.hasPrefix("Nothing has happened for ") && $0.line.hasSuffix(#" min; claude sits idle on "fix-nav" (landing)."#) && $0.wakesBrain })
        let minutes = checkIns.compactMap { $0.facts["idle_minutes"]?.int }
        XCTAssertTrue(zip(minutes, minutes.dropFirst()).allSatisfy { $1 - $0 >= 15 && $1 - $0 <= 30 }, "\(minutes)")
        XCTAssertLessThan(minutes.last ?? 0, 120, "only within 2 hours of the last activity")
        XCTAssertEqual(beats.count, checkIns.count, "and no other kind, by the hour")

        // Away from the Mac: none.
        rig.poke()
        rig.pipeline.presence(PresenceDetector.awayEvent(why: "locked", since: rig.now, at: rig.now))
        XCTAssertEqual(idle(events(rig.wait(59 * 60_000))), [], "no check-in while you're away")

    }

    /// With no session open an idle check-in still comes, you at the Mac and
    /// recent activity needed, at the same gap, then none.
    func testIdleCheckInsComeWithNoSessionOpen() {
        let quiet = CoreRig(rules: Personality.Rules(frontMatter: "idle_heartbeat: 900-1800"))
        XCTAssertEqual(events(quiet.wait(60 * 60_000)).filter { $0.type == .checkIn }, [], "no activity, no check-in")

        let here = CoreRig(rules: Personality.Rules(frontMatter: "idle_heartbeat: 900-1800"))
        here.poke()
        let beats = events(here.wait(4 * 60 * 60_000)).filter { $0.type == .checkIn }
        let idle = beats.filter { $0.facts["idle_minutes"] != nil }
        XCTAssertFalse(idle.isEmpty, beats.map(\.line).joined(separator: "\n"))
        XCTAssertTrue(idle.allSatisfy { $0.line.hasPrefix("Nothing has happened for ") && $0.line.hasSuffix(" min; no agents are open.") && $0.wakesBrain })
        let minutes = idle.compactMap { $0.facts["idle_minutes"]?.int }
        XCTAssertGreaterThanOrEqual(minutes[0], 15)
        XCTAssertLessThanOrEqual(minutes[0], 30)
        XCTAssertTrue(zip(minutes, minutes.dropFirst()).allSatisfy { $1 - $0 >= 15 && $1 - $0 <= 30 }, "\(minutes)")
        XCTAssertLessThan(minutes.last ?? 0, 120, "only within 2 hours of the last activity")
        XCTAssertEqual(beats.count, idle.count, "and none by the hour after")

        let away = CoreRig(rules: Personality.Rules(frontMatter: "idle_heartbeat: 900-1800"))
        away.poke()
        away.pipeline.presence(PresenceDetector.awayEvent(why: "locked", since: away.now, at: away.now))
        XCTAssertEqual(events(away.wait(59 * 60_000)).filter { $0.type == .checkIn }, [], "never while you're away")
    }

    /// The length band, at its edges: very short under 7 s, short under a
    /// minute, long under 5, very long from 5, as the moods read it.
    func testBands() {
        XCTAssertEqual(Band.length(ms: 6999), "very short")
        XCTAssertEqual(Band.length(ms: 7000), "short")
        XCTAssertEqual(Band.length(ms: 59_999), "short")
        XCTAssertEqual(Band.length(ms: 60_000), "long")
        XCTAssertEqual(Band.length(ms: 299_999), "long")
        XCTAssertEqual(Band.length(ms: 300_000), "very long")
    }

    /// The transcript keeps a file a day, reads the last two
    /// back, and a fresh view folded from them says what the old one did:
    /// turn numbers go on across a restart. An action left in progress is
    /// ended as failed; older files are deleted.
    func testTheTranscriptPersistsAndReplays() throws {
        let dir = tempDir("boop-tr")
        defer { try? FileManager.default.removeItem(at: dir) }
        let time = rig.time
        let first = pipeline(dir, time: time)
        rig = CoreRig()
        first.agent(rig.event(.turnStart))
        let start = first.record(Event.action(at: rig.now, phase: .start, name: "react",
                                       data: ["for": 1, "by": "brain", "ok": true, "message": "Boop smiled."]))
        XCTAssertEqual(start.seq, 2)
        first.agent(rig.event(.turnEnd))
        let old = dir.appendingPathComponent("2026-09-01.jsonl")
        try "{}\n".write(to: old, atomically: true, encoding: .utf8)

        let file = dir.appendingPathComponent(time.day(rig.now) + ".jsonl")
        let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
        XCTAssertEqual(lines.count, 3)
        XCTAssertTrue(lines[0].hasPrefix(#"{"seq":1,"at":"#), String(lines[0]))
        try (String(contentsOf: file, encoding: .utf8) + #"{"seq":4,"at":"#).write(to: file, atomically: true, encoding: .utf8)

        let second = pipeline(dir, time: time)
        var recorded: [Event] = []
        second.onRecord = { recorded.append($0) }
        XCTAssertEqual(second.readBack(now: rig.now), 3, "the torn line is skipped")
        XCTAssertFalse(FileManager.default.fileExists(atPath: old.path), "past 14 days")
        let restarted = try XCTUnwrap(recorded.last)
        XCTAssertEqual(restarted.data["why"], .string(Harness.restarted))
        XCTAssertEqual(restarted.seq, 4, "seq goes on")
        XCTAssertEqual(second.transcript.lastSeq, 4)
        XCTAssertEqual(second.transcript.events.map(\.seq), [1, 2, 3, 4], "the last day stays in memory, the end included")
        XCTAssertTrue(second.done(about: 1).isEmpty, "a reaction that can't end now isn't shown")
        rig.now += 5 * 60_000
        let next = second.agent(rig.event(.turnStart)).views
        XCTAssertEqual(next.map(\.line), [#"claude started turn 2 on "landing"."#])
        let third = pipeline(dir, time: time)
        XCTAssertEqual(third.readBack(now: rig.now), 5, "the torn line was ended, so the next launch's aren't glued to it")
    }

    /// The owner's board on 2026-11-25: laid face down at 18:15, its end
    /// lost with the link, then two reconnects, the app restarting (its
    /// transcript replayed), a pick-up and pokes. A new link forgets face
    /// down in the fold itself, so the replay ends where the run did, and
    /// the pokes react as ever: annoyed at the second in a row, past
    /// grumpy by the fourth.
    func testFaceDownLostWithTheLinkDoesntOutliveIt() async throws {
        let dir = tempDir("boop-fd")
        defer { try? FileManager.default.removeItem(at: dir) }
        let time = rig.time
        func at(_ hms: String) -> Int64 { Int64(ISO8601DateFormatter().date(from: "2026-11-25T\(hms)Z")!.timeIntervalSince1970 * 1000) }
        final class Clock: @unchecked Sendable { var now: Int64 = 0 }
        let clock = Clock()
        var played = 0
        func launch() -> (pipeline: Pipeline, harness: Harness, mood: Choice, home: DispatchQueue) {
            let home = DispatchQueue(label: "boop.test.facedown")
            let pipeline = Pipeline(core: Core(config: .init(time: time), isRunning: { _ in true }, archive: { _ in .open }),
                                    view: TranscriptView(), transcript: Transcript.log(folder: dir, time: time), time: time,
                                    clock: Harness.Clock(now: { clock.now }), queue: home, loop: false)
            let (harness, mood) = Runtime.harness(pipeline: pipeline, steering: RuntimeTests.steering, queue: { _, pending in
                played += 1
                pending.finish(.done)
            })
            let brain = RulesDecision(seed: 1, facts: { [weak harness] in harness?.line($0)?.facts },
                                   mood: { log, now in (MoodOutput.value(mood, log), MoodOutput.level(mood, log, before: now)) })
            home.sync { harness.use(brain) }
            return (pipeline, harness, mood, home)
        }
        var app = launch()
        func input(_ hms: String, _ body: (Pipeline) -> Pipeline.Step) -> Pipeline.Step {
            clock.now = at(hms)
            rig.now = clock.now
            return app.home.sync { body(app.pipeline) }
        }

        _ = input("18:00:00") { $0.agent(self.rig.event(.sessionStart)) }
        _ = input("18:00:01") { $0.link(up: true, at: clock.now) }
        _ = input("18:00:02") { $0.hello(at: clock.now) }
        _ = input("18:15:45") { $0.gesture("facedown", at: clock.now) }
        XCTAssertEqual(input("20:00:00") { $0.gesture("dizzy", at: clock.now) }.waking, [], "really face down: held")
        for (drop, up) in [("21:18:30", "21:19:00"), ("22:32:10", "22:33:00")] {
            _ = input(drop) { $0.link(up: false, at: clock.now) }
            _ = input(up) { $0.link(up: true, at: clock.now) }
            _ = input(up) { $0.hello(at: clock.now) }
        }

        // The app restarts: the transcript is read back and folded again.
        clock.now = at("22:40:00")
        app = launch()
        app.home.sync {
            app.pipeline.readBack(now: clock.now)
            app.pipeline.view.catchUp(app.pipeline.transcript.view(now: clock.now))
            XCTAssertNil(app.pipeline.view.fold.faceDownSince, "the replay ends where the run did")
        }
        _ = input("22:40:05") { $0.link(up: true, at: clock.now) }
        _ = input("22:40:06") { $0.hello(at: clock.now) }
        _ = input("22:53:00") { $0.gesture("pickup", at: clock.now) }
        _ = input("22:53:04") { $0.gesture("putdown", at: clock.now) }

        var faces: [String] = [], woke: [Bool] = []
        for s in 0..<4 {
            let step = input("23:00:0\(s)") { $0.poke(at: clock.now) }
            let poke = try XCTUnwrap(step.views.first { $0.type == .poke })
            woke.append(poke.wakesBrain)
            if poke.wakesBrain, let e = app.home.sync(execute: { app.harness.log.event(poke.seq) }) {
                _ = await app.harness.respond(to: e)
            }
            faces.append(app.home.sync { MoodOutput.face(app.mood, app.harness.log.view(now: clock.now)) })
        }
        XCTAssertEqual(Array(woke.prefix(2)), [true, true], "the pokes wake the brain")
        XCTAssertGreaterThan(played, 0, "and Boop reacts")
        XCTAssertEqual(faces, ["calm", "calm", "calm", "annoyed"], "two are a habit, a rested Boop takes the third as play, and the fourth is the first it means")
    }

    /// A write a full disk cut short inside a multi-byte
    /// character loses only its own line. The rest of the day is read,
    /// `seq` goes on from it, and the torn line is ended.
    func testATearInsideACharacterLosesOnlyItsLine() throws {
        let dir = tempDir("boop-tr")
        defer { try? FileManager.default.removeItem(at: dir) }
        let written = Transcript.log(folder: dir, time: rig.time)
        written.append(rig.event(.turnStart, prompt: "a café"), now: rig.now)
        written.append(rig.event(.turnEnd), now: rig.now)
        var torn = rig.event(.turnStart, prompt: "un café")
        torn.seq = 3
        let whole = Data(torn.jsonLine.utf8)
        let cut = try XCTUnwrap(whole.firstIndex(of: 0xC3), "é is two bytes")
        let file = try XCTUnwrap(written.file(for: rig.now))
        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd()
        try handle.write(contentsOf: whole[...cut])
        try handle.close()

        let read = Transcript.log(folder: dir, time: rig.time)
        XCTAssertEqual(read.load(now: rig.now).map(\.seq), [1, 2])
        XCTAssertEqual(read.lastSeq, 2, "seq goes on from the day's file")
        try XCTAssertEqual(try Data(contentsOf: file).last, 0x0A, "the torn line is ended")
        XCTAssertEqual(read.append(rig.event(.turnEnd), now: rig.now).seq, 3)
        XCTAssertEqual(Transcript.log(folder: dir, time: rig.time).load(now: rig.now).count, 3)
    }

    /// A relaunch folds the transcript into the core too: a request still
    /// waiting shows again, and isn't recorded as
    /// starting twice; its end is recorded, so the view hears it, and so
    /// is that of a Codex request a tick let through its grace; a turn
    /// still going works, so Boop doesn't sleep while the brain hears
    /// it's working.
    func testARelaunchPicksTheSessionsUp() throws {
        let dir = tempDir("boop-tr")
        defer { try? FileManager.default.removeItem(at: dir) }
        let time = rig.time
        rig = CoreRig()
        func needs(_ step: Pipeline.Step) -> [Event] { step.recorded.filter { $0.specificType == Core.needsYou } }
        let first = pipeline(dir, time: time)
        first.agent(rig.event(.turnStart, session: "s2"))
        first.agent(rig.event(.turnStart, .codex, session: "c1"))
        first.agent(rig.event(.needsYou, .codex, session: "c1", tool: "shell"))
        rig.now += 1000
        first.agent(rig.event(.turnStart))
        first.agent(rig.event(.activity, tool: "Bash", id: "t1"))
        first.agent(rig.event(.needsYou, tool: "Bash"))
        rig.now += 2000
        XCTAssertEqual(needs(first.tick(at: rig.now)).map(\.phase), [.start], "Codex's, past its grace")
        XCTAssertEqual(first.core.snapshot(at: rig.now).attn?.more, 1)

        // Codex's request has had 10 silent minutes, and Claude's not quite.
        rig.now += SessionFold.safetyNetMs - 2500
        let second = pipeline(dir, time: time)
        second.readBack(now: rig.now)
        let relaunched = needs(second.tick(at: rig.now))
        XCTAssertEqual(relaunched.map(\.phase), [.end], "Codex's request ends, and no request starts again")
        XCTAssertEqual(relaunched.first?.data["why"], "nothing for 10 minutes")
        XCTAssertNil(second.threads["codex/c1"]?.needsSince, "the view's sessions agree")
        let shown = second.core.snapshot(at: rig.now)
        XCTAssertEqual(shown.attn?.agent, "claude", "its request still waits")
        XCTAssertEqual(shown.working, 1, "s2 still works")
        let answered = second.agent(rig.event(.activity, tool: "Bash", id: "t1", done: true))
        XCTAssertEqual(needs(answered).map(\.phase), [.end])
        XCTAssertNil(second.threads["claude/s1"]?.needsSince, "the view folds the answer too")
        XCTAssertEqual(second.core.snapshot(at: rig.now).working, 2, "s1 works again")
        XCTAssertTrue(second.view.isWorking(at: rig.now, second.transcript.view(now: rig.now)))
    }

    /// A relaunch takes which requests were shown from the transcript's
    /// `needs_you` records, not from folding the sessions again with this
    /// launch's rules (`replay`): where the two disagree, the
    /// first publish records what's missing, so the transcript says what
    /// the sessions do. Here a launch whose core started empty, as every
    /// launch's did before 2026-09-29, never recorded the end of a request
    /// answered after it. The view folds the sessions itself, so it never
    /// waited on that end.
    func testARelaunchTakesTheRequestsShownFromTheTranscript() throws {
        let dir = tempDir("boop-tr")
        defer { try? FileManager.default.removeItem(at: dir) }
        let time = rig.time
        rig = CoreRig()
        func needs(_ step: Pipeline.Step) -> [Event] { step.recorded.filter { $0.specificType == Core.needsYou } }
        let first = pipeline(dir, time: time)
        first.agent(rig.event(.turnStart))
        first.agent(rig.event(.activity, tool: "Bash", id: "t1"))
        XCTAssertEqual(needs(first.agent(rig.event(.needsYou, tool: "Bash"))).map(\.phase), [.start])
        rig.now += 1000
        let emptyCore = pipeline(dir, time: time)  // the log read back, but not into the core or the view
        emptyCore.transcript.load(now: rig.now)
        XCTAssertEqual(needs(emptyCore.agent(rig.event(.activity, tool: "Bash", id: "t1", done: true))), [])
        rig.now += 1000
        let third = pipeline(dir, time: time)
        third.readBack(now: rig.now)
        XCTAssertNil(third.threads["claude/s1"]?.needsSince, "the view folds the answer, with no end in the transcript")
        let ended = needs(third.tick(at: rig.now))
        XCTAssertEqual(ended.map(\.phase), [.end])
        XCTAssertEqual(ended.first?.data["outcome"], "done")
        XCTAssertNil(third.core.snapshot(at: rig.now).attn)
    }

    /// A request you dismissed stays dismissed across a relaunch while its
    /// agent still waits on it: the read-back takes it from the request's
    /// `needs_you` end, since this launch numbers requests afresh, and
    /// the session rests from when that end says you dismissed it. The
    /// session's next request shows, then and after another relaunch.
    func testADismissedRequestStaysDismissedAfterARelaunch() throws {
        let dir = tempDir("boop-tr")
        defer { try? FileManager.default.removeItem(at: dir) }
        let time = rig.time
        rig = CoreRig()
        func needs(_ step: Pipeline.Step) -> [Event] { step.recorded.filter { $0.specificType == Core.needsYou } }
        let first = pipeline(dir, time: time)
        first.agent(rig.event(.turnStart))
        first.agent(rig.event(.activity, tool: "Bash", id: "t1"))
        first.agent(rig.event(.needsYou, tool: "Bash"))
        rig.now += 1000
        let card = try XCTUnwrap(first.core.snapshot(at: rig.now).attn?.id)
        XCTAssertEqual(needs(first.dismiss(SessionFold.key(.claude, "s1"), request: card, at: rig.now)).map { $0["why"]?.string },
                       [Core.Why.dismissed.rawValue])
        rig.now += 60_000
        let second = pipeline(dir, time: time)
        second.readBack(now: rig.now)
        XCTAssertEqual(needs(second.tick(at: rig.now)), [], "nothing missing to record")
        XCTAssertNil(second.core.snapshot(at: rig.now).attn, "still dismissed")
        XCTAssertEqual(second.core.snapshot(at: rig.now).idle, 1)
        XCTAssertTrue(second.core.snapshot(at: rig.now).when.contains("tier1"), "resting since the dismissal, a minute ago")
        XCTAssertEqual(second.core.line(at: rig.now).map(\.id), ["s1"], "and in BOOT's line")
        second.agent(rig.event(.activity, tool: "Bash", id: "t1", done: true))
        second.agent(rig.event(.activity, tool: "Bash", id: "t2"))
        XCTAssertEqual(needs(second.agent(rig.event(.needsYou, tool: "Bash"))).map(\.phase), [.start], "its next request shows")
        rig.now += 1000
        let third = pipeline(dir, time: time)
        third.readBack(now: rig.now)
        XCTAssertEqual(needs(third.tick(at: rig.now)), [])
        XCTAssertNotNil(third.core.snapshot(at: rig.now).attn, "and shows after another relaunch")
    }

    /// A request the read-back
    /// clears, which the transcript never ended, is ended by the first
    /// publish with why it cleared. Here the safety net, at another
    /// session's event that a launch whose core started empty recorded
    /// 10 minutes on. Before, the read-back let go of why, and the end
    /// said the request was answered: `done`.
    func testARequestTheReadBackClearsEndsWithWhy() throws {
        let dir = tempDir("boop-tr")
        defer { try? FileManager.default.removeItem(at: dir) }
        let time = rig.time
        rig = CoreRig()
        func needs(_ step: Pipeline.Step) -> [Event] { step.recorded.filter { $0.specificType == Core.needsYou } }
        let first = pipeline(dir, time: time)
        first.agent(rig.event(.turnStart))
        first.agent(rig.event(.activity, tool: "Bash", id: "t1"))
        XCTAssertEqual(needs(first.agent(rig.event(.needsYou, tool: "Bash"))).map(\.phase), [.start])
        rig.now += SessionFold.safetyNetMs + 1000
        let emptyCore = pipeline(dir, time: time)  // the log read back, but not into the core or the view
        emptyCore.transcript.load(now: rig.now)
        XCTAssertEqual(needs(emptyCore.agent(rig.event(.turnStart, session: "s2"))), [])
        rig.now += 1000
        let third = pipeline(dir, time: time)
        third.readBack(now: rig.now)
        let ended = needs(third.tick(at: rig.now))
        XCTAssertEqual(ended.map(\.phase), [.end])
        XCTAssertEqual(ended.first?.data["outcome"], "failed")
        XCTAssertEqual(ended.first?.data["why"], "nothing for 10 minutes")
        XCTAssertNil(third.threads["claude/s1"]?.needsSince, "the view's sessions agree")
    }

    /// A session's first event each day carries its
    /// name, app, app session and mode again, so a relaunch, which reads
    /// back only the last day, still finds them. Here a long
    /// thread in the Claude app that sent them first two days ago, and has
    /// worked on since with gaps under a day, asks for you, and Boop
    /// relaunches: a tap still opens the thread in its app. Before, every
    /// line since the first left them out, so the relaunched core had
    /// none, and the tap opened nowhere until the thread's next hook.
    func testARelaunchDaysLaterStillKnowsWhereAThreadIs() throws {
        let dir = tempDir("boop-tr")
        defer { try? FileManager.default.removeItem(at: dir) }
        let time = rig.time
        rig = CoreRig()
        let first = pipeline(dir, time: time)
        func hook(_ kind: Hook, tool: String? = nil, done: Bool? = nil) {
            var e = rig.event(kind, tool: tool, done: done, mode: "default", app: "com.anthropic.claudefordesktop",
                              appSession: "local_s1")
            e.data["name"] = "Fix the nav"
            first.agent(e)
        }
        hook(.turnStart)  // day D, 14:00
        for _ in 0..<2 {  // D+1, 02:00 and 14:00
            rig.now += 12 * 3600 * 1000
            hook(.activity, tool: "Bash", done: true)
        }
        rig.now += 12 * 3600 * 1000
        hook(.needsYou, tool: "Bash")  // D+2, 02:00
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertEqual(files.count, 3, "three days' files")
        rig.now += 60_000
        let second = pipeline(dir, time: time)
        second.readBack(now: rig.now)
        XCTAssertEqual(second.core.sessions["claude/s1"]?.name, "Fix the nav")
        XCTAssertEqual(opened(Fx(second.poke(at: rig.now))),
                       [ThreadRef(agent: "claude", session: "s1", app: "com.anthropic.claudefordesktop", appSession: "local_s1")])
    }

    /// A request carries everything its session has, so a relaunch that
    /// reads back only the request (the day's first event, which carried
    /// them too, is over a day old) knows the waiting agent's process,
    /// and the request waits on past the 10 minutes that would clear one
    /// with no process to check, and where the thread opens.
    func testARelaunchKnowsAWaitingAgentFromItsRequestAlone() throws {
        let dir = tempDir("boop-tr")
        defer { try? FileManager.default.removeItem(at: dir) }
        let time = rig.time
        rig = CoreRig()
        let first = pipeline(dir, time: time, running: true)
        func hook(_ kind: Hook, tool: String? = nil) {
            var e = rig.event(kind, tool: tool, app: "com.mitchellh.ghostty")
            e.data["process"] = .object(["pid": 4242, "started": 1])
            e.data["terminal"] = .object(["program": "ghostty", "tty": "/dev/ttys003"])
            first.agent(e)
        }
        hook(.turnStart)  // 14:00, the day's first
        rig.now += 6 * 3600 * 1000
        hook(.activity, tool: "Bash")
        hook(.needsYou, tool: "Bash")  // 20:00
        rig.now += 18 * 3600 * 1000 + 60_000  // 14:01 the next day: the turn's start is over a day old
        let second = pipeline(dir, time: time, running: true)
        second.readBack(now: rig.now)
        second.tick(at: rig.now)
        XCTAssertNotNil(second.core.snapshot(at: rig.now).attn, "its agent's process is known: it waits")
        XCTAssertEqual(second.core.sessions["claude/s1"]?.terminal?.tty, "/dev/ttys003")
        XCTAssertEqual(opened(Fx(second.poke(at: rig.now))).first?.app, "com.mitchellh.ghostty")
    }

    /// A request waits as long as its agent does, up to a silent day, when
    /// the core forgets it, saying so; a launch reads back only that day,
    /// so before it the relaunched Boop shows the request, and after it,
    /// as the running one, doesn't.
    func testARequestSilentADayGoesBothBeforeAndAfterARelaunch() throws {
        let dir = tempDir("boop-tr")
        defer { try? FileManager.default.removeItem(at: dir) }
        let time = rig.time
        rig = CoreRig()
        func needs(_ step: Pipeline.Step) -> [Event] { step.recorded.filter { $0.specificType == Core.needsYou } }
        let first = pipeline(dir, time: time, running: true)
        for var e in [rig.event(.turnStart), rig.event(.needsYou, tool: "Bash")] {
            e.data["process"] = .object(["pid": 4242, "started": 1])
            first.agent(e)
        }
        let asked = rig.now
        rig.now = asked + SessionFold.forgetMs - 60_000
        XCTAssertEqual(needs(first.tick(at: rig.now)), [])
        XCTAssertNotNil(first.core.snapshot(at: rig.now).attn, "a day less a minute")
        let before = pipeline(dir, time: time, running: true)
        before.readBack(now: rig.now)
        XCTAssertEqual(needs(before.tick(at: rig.now)), [])
        XCTAssertNotNil(before.core.snapshot(at: rig.now).attn, "a relaunch then shows it too")
        rig.now = asked + SessionFold.forgetMs
        XCTAssertEqual(needs(first.tick(at: rig.now)).map { $0["why"]?.string }, [Core.Why.forgotten.rawValue])
        XCTAssertNil(first.core.snapshot(at: rig.now).attn)
        rig.now += 60_000
        let after = pipeline(dir, time: time, running: true)
        after.readBack(now: rig.now)
        XCTAssertEqual(needs(after.tick(at: rig.now)), [])
        XCTAssertNil(after.core.snapshot(at: rig.now).attn, "nor a relaunch after")
        XCTAssertTrue(after.core.sessions.isEmpty)
    }
}
