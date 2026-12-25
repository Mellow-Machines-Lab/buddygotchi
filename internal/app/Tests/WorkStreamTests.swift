import AgentHooks
import Foundation
import LinkKit
import MellowHarness
import XCTest
@testable import BoopKit

/// The work stream: each call's word in its lane, and which calls come
/// forward to hit Boop, one at a time.
final class WorkStreamTests: XCTestCase {
    /// A call's start or end, with what agent-hooks adds to it: its
    /// program and an edit's lines.
    func call(_ rig: CoreRig, _ id: String, tool: String = "Bash", topic: String? = nil, program: String? = nil,
              glimpse: String? = nil, added: Int? = nil, removed: Int? = nil, failed: Bool? = nil, error: String? = nil,
              session: String = "s1") -> Event {
        var e = rig.event(.activity, session: session, tool: tool, topic: topic, failed: failed, id: id, error: error)
        if let program { e.data["program"] = .string(program) }
        if let glimpse { e.data["glimpse"] = .string(glimpse) }
        if let added { e.data["lines_added"] = .int(Int64(added)) }
        if let removed { e.data["lines_removed"] = .int(Int64(removed)) }
        return e
    }

    /// The `call`s sent, as `word as`.
    func calls(_ fx: Fx) -> [String] {
        fx.effects.compactMap {
            guard case .call(let args) = $0 else { return nil }
            return "\(args["w"]?.string ?? "") \(args["as"]?.string ?? "")"
        }
    }

    /// One whole call: its start, then its end `ms` later; the calls both
    /// sent.
    @discardableResult
    func run(_ rig: CoreRig, _ id: String, ms: Int64 = 200, tool: String = "Bash", topic: String? = nil,
             program: String? = nil, added: Int? = nil, removed: Int? = nil, failed: Bool? = false,
             error: String? = nil, session: String = "s1") -> [String] {
        var sent = calls(rig.send(call(rig, id, tool: tool, topic: topic, program: program, added: added, removed: removed,
                                       session: session)))
        rig.now += ms
        sent += calls(rig.send(call(rig, id, tool: tool, topic: topic, program: program, added: added, removed: removed,
                                    failed: failed, error: error, session: session)))
        return sent
    }

    /// A word that comes forward says what the screen says, cut to 14
    /// bytes at a word; a big edit lands as its file and lines.
    func testEachCallsWord() {
        let rig = CoreRig(workStream: true)
        func word(_ e: Event) -> String { AgentEvent(e).map { WorkStream.word($0, program: e["program"]?.string) } ?? "?" }
        func shown(_ e: Event) -> String {
            AgentEvent(e).map { WorkStream.shown($0, word: WorkStream.word($0, program: e["program"]?.string)) } ?? "?"
        }
        XCTAssertEqual(WorkStream.maxWordBytes, 14)
        XCTAssertEqual(word(call(rig, "1", program: "git log")), "reading git", "cut at a word")
        XCTAssertEqual(word(call(rig, "1", topic: "tests", program: "make")), "tests")
        XCTAssertEqual(word(call(rig, "1", tool: "Grep", glimpse: "TODO app")), "searching TODO")
        XCTAssertEqual(word(call(rig, "1", tool: "Agent")), "helper at work")
        XCTAssertEqual(shown(call(rig, "1", tool: "Edit", glimpse: "Core.swift", added: 120)), "Core +120")
        XCTAssertEqual(shown(call(rig, "1", tool: "Read", glimpse: "Core.swift")), word(call(rig, "1", tool: "Read", glimpse: "Core.swift")))
        for e in [call(rig, "1", tool: "Grep"), call(rig, "1", tool: "Read"), call(rig, "1"), call(rig, "1", tool: "WebFetch")] {
            XCTAssertFalse(["grep", "read", "bash", "web"].contains(word(e)), "never a bare tool's name: \(word(e))")
        }
    }

    /// What each call's lane says its agent is doing: always a verb and
    /// what it's done to, in plain words, cut to `maxDoingBytes`
    /// (documentation/design/screen-guide.md, "The strip's words").
    func testEachCallsDoing() {
        let rig = CoreRig(workStream: true)
        func doing(_ tool: String = "Bash", topic: String? = nil, program: String? = nil, glimpse: String? = nil,
                   added: Int? = nil) -> String {
            let e = call(rig, "1", tool: tool, topic: topic, program: program, glimpse: glimpse, added: added)
            return AgentEvent(e).map { WorkStream.doing($0, program: e["program"]?.string) } ?? "?"
        }
        XCTAssertEqual(WorkStream.maxDoingBytes, 24)
        XCTAssertEqual(doing("Grep", glimpse: "TODO app"), "searching TODO", "the pattern, not the tool")
        XCTAssertEqual(doing("Grep"), "searching")
        XCTAssertEqual(doing(topic: "inspect", program: "rg", glimpse: "maxWordBytes app"), "searching maxWordBytes")
        XCTAssertEqual(doing("Read", glimpse: "Core.swift"), "reading Core.swift")
        XCTAssertEqual(doing("Edit", glimpse: "Core.swift", added: 12), "editing Core.swift +12")
        XCTAssertEqual(doing("Edit", glimpse: "TranscriptView.swift", added: 12), "editing TranscriptVi +12",
                       "too long: the extension goes, then it's cut")
        XCTAssertEqual(doing("Edit", glimpse: "Core.swift"), "editing Core.swift")
        XCTAssertEqual(doing(topic: "tests", program: "make"), "running the tests")
        XCTAssertEqual(doing(topic: "tests", program: "make fw-test"), "running the tests", "never the command line")
        XCTAssertEqual(doing(topic: "build", program: "swift build"), "building")
        XCTAssertEqual(doing(program: "git commit"), "committing")
        XCTAssertEqual(doing(program: "git push"), "pushing")
        XCTAssertEqual(doing(program: "npm install"), "installing packages")
        XCTAssertEqual(doing(program: "swiftc", glimpse: "Core.swift"), "compiling Core.swift")
        XCTAssertEqual(doing(program: "python3", glimpse: "tools/gen.py --all"), "running gen.py")
        XCTAssertEqual(doing(program: "python3"), "running python3")
        XCTAssertEqual(doing(program: "ffmpeg", glimpse: "-i in.mov"), "running ffmpeg", "no flags or paths")
        XCTAssertEqual(doing(program: "unittest discover", glimpse: "tests"), "running unittest",
                       "a program's words cut at a word's end, never mid-word")
        XCTAssertEqual(doing(), "running a command", "an older agent-hook names no program")
        XCTAssertEqual(doing(topic: "inspect", program: "cat", glimpse: "README.md"), "reading README.md")
        XCTAssertEqual(doing(topic: "inspect", program: "stat", glimpse: "README.md"), "looking at README.md")
        XCTAssertEqual(doing("WebFetch", glimpse: "swift.org"), "reading swift.org")
        XCTAssertEqual(doing("WebSearch", glimpse: "hooks"), "searching hooks")
        XCTAssertEqual(doing("Agent"), "helper at work")
        XCTAssertEqual(doing("mcp__linear__create_issue"), "using linear")
        XCTAssertEqual(doing("SendMessage"), "using send message", "a tool Boop doesn't know")
        XCTAssertEqual(doing("Read", glimpse: "AVeryLongFileNameIndeed.swift"), "reading AVeryLongFileNam",
                       "too long: its extension goes, then it's cut")
    }

    /// A phrase holds the strip at least `holdMs`, so it never flickers; a
    /// call running `longCallMs` says how long; no call for `thinkingMs`
    /// is "thinking".
    func testTheStripsWordsHoldAndTellTime() {
        XCTAssertEqual(WorkStream.holdMs, 1000)
        XCTAssertEqual(WorkStream.longCallMs, 60_000)
        XCTAssertEqual(WorkStream.thinkingMs, 4000)
        let rig = CoreRig(workStream: true)
        rig.send(.turnStart)
        rig.now += 1000
        func word() -> String? { rig.core.stream.calls(Set(rig.core.stream.lanes.keys), at: rig.now).first?.word }
        rig.send(call(rig, "1", tool: "Read", glimpse: "Core.swift"))
        XCTAssertEqual(word(), "reading Core.swift", "the first shows at once")
        rig.now += 300
        rig.send(call(rig, "2", tool: "Grep", glimpse: "TODO"))
        XCTAssertEqual(word(), "reading Core.swift", "the next waits")
        rig.now += 700
        XCTAssertEqual(word(), "searching TODO", "then shows")
        rig.send(call(rig, "1", tool: "Read", glimpse: "Core.swift", failed: false))
        rig.send(call(rig, "2", tool: "Grep", glimpse: "TODO", failed: false))
        rig.now += 4000
        XCTAssertEqual(word(), "thinking")
        rig.send(call(rig, "3", topic: "build", program: "swift build"))
        XCTAssertEqual(word(), "building")
        rig.now += 130_000
        XCTAssertEqual(word(), "building · 2 min")
    }

    /// Nothing of another agent's work comes forward on the front agent's
    /// stage: no word, no "+/-" count, no turn's falling "done". Its own do.
    func testAnotherAgentsWordsStayOffTheStage() {
        let rig = CoreRig(workStream: true)
        rig.send(.turnStart, session: "a", project: "a")
        rig.wait(1000)
        rig.send(.turnStart, session: "b", project: "b")
        XCTAssertEqual(rig.core.watched(at: rig.now), rig.core.sessions.values.first { $0.id == "b" }?.key)
        rig.wait(5000)
        XCTAssertEqual(run(rig, "a1", tool: "Bash", failed: true, session: "a"), [], "a's failed call")
        rig.wait(5000)
        XCTAssertEqual(run(rig, "a2", tool: "Edit", removed: 140, session: "a"), [], "a's big edit")
        rig.wait(5000)
        XCTAssertFalse(run(rig, "b1", tool: "Edit", removed: 140, session: "b").isEmpty, "b's own comes forward")
        rig.wait(5000)
        XCTAssertEqual(calls(rig.send(.turnEnd, session: "a", project: "a")), [], "a's turn ends with no falling word")
        rig.wait(5000)
        XCTAssertEqual(calls(rig.send(.turnEnd, session: "b", project: "b")), ["done gather"])
    }

    /// Pins R3A-1: the state's top-line facts are the front agent's alone:
    /// another agent's call words (its lane), its monitor (`activity`) and
    /// its to-do list never go to the board under the front agent's name.
    func testAnotherAgentsCallTodoAndMonitorStayOffTheTopLine() {
        let rig = CoreRig(workStream: true)
        rig.send(.turnStart, session: "a", project: "a")
        rig.wait(1000)
        rig.send(.turnStart, session: "b", project: "b")
        let b = rig.core.sessions.values.first { $0.id == "b" }?.key
        XCTAssertEqual(rig.core.watched(at: rig.now), b)
        rig.wait(2000)
        rig.send(call(rig, "a1", topic: "tests", program: "npm test", session: "a"))
        var list = rig.event(.activity, session: "a", tool: "TodoWrite")
        list.data["todos_done"] = 3
        list.data["todos_total"] = 7
        rig.send(list)
        rig.wait(500)
        rig.send(call(rig, "a2", tool: "Edit", added: 4, session: "a"))
        rig.wait(500)
        let state = rig.state
        XCTAssertNil(state.todo, "a's list")
        XCTAssertNotEqual(state.activity, "terminal", "a's command")
        XCTAssertNotEqual(state.activity, "tool_use", "a's edit")
        XCTAssertFalse(state.calls.contains { $0.word.contains("running") || $0.word.contains("editing") }, "\(state.calls)")
        XCTAssertEqual(rig.core.watched(at: rig.now), b, "the front stays b")
    }

    /// A work act's call ending ends its lane's call too: once its result
    /// has shown, the top line no longer says "running the tests", nor how
    /// long a call that ended has run, and the next call's age is its own.
    /// Both ways a call's end comes: the act ended and recorded first
    /// (`Core.actEnd`, as the pipeline does), or with the call.
    func testAnActsEndEndsItsCall() {
        for first in [false, true] {
            let rig = CoreRig(workStream: true)
            rig.send(.turnStart)
            func word() -> String? { rig.core.stream.calls(Set(rig.core.stream.lanes.keys), at: rig.now).first?.word }
            rig.send(call(rig, "1", topic: "tests", program: "npm test"))
            XCTAssertEqual(word(), "running the tests")
            rig.now += 2000
            let end = call(rig, "1", topic: "tests", program: "npm test", failed: false)
            if first {
                rig.send(end)  // the pipeline ends the act first
            } else {
                rig.coreAlone = true
                rig.core.handle(end)  // the core ends it with the call
            }
            rig.now += WorkStream.thinkingMs
            XCTAssertEqual(word(), "thinking", "first \(first): the tests ended")
            rig.send(call(rig, "2", tool: "TodoWrite"))
            rig.now += 10 * 60_000
            XCTAssertEqual(word(), "planning · 10 min", "first \(first): its own age")
        }
    }

    /// The call that played out a check never says its words again once
    /// the check's result has gone: "tests passed", then "thinking" at once,
    /// not "running the tests" for the 1 to 2 s until a call's usual 4 s.
    func testAChecksCallIsOverWithItsResult() {
        for first in [false, true] {
            let rig = CoreRig(workStream: true)
            rig.send(.turnStart)
            func word() -> String? { rig.core.stream.calls(Set(rig.core.stream.lanes.keys), at: rig.now).first?.word }
            rig.send(call(rig, "1", topic: "tests", program: "npm test"))
            rig.now += 2000
            let end = call(rig, "1", topic: "tests", program: "npm test", failed: false)
            if first { rig.send(end) } else { rig.core.handle(end) }
            let until = try? XCTUnwrap(rig.core.stream.act?.until)
            rig.now = (until ?? rig.now) - 1
            XCTAssertEqual(rig.state.workAct?.result, "p", "first \(first): the result shows")
            rig.now += 1
            XCTAssertEqual(word(), "thinking", "first \(first): the result gone, the call's words too")
        }
    }

    /// A long call's age goes after its doing: a doing too long for both
    /// loses its "running the", else it's cut at a word with "…", never
    /// mid-phrase with no mark ("running the · 4 min").
    func testALongCallsAgeKeepsItsWords() {
        let rig = CoreRig(workStream: true)
        rig.send(.turnStart)
        func word() -> String { rig.core.stream.calls(Set(rig.core.stream.lanes.keys), at: rig.now).first?.word ?? "" }
        rig.send(call(rig, "1", topic: "tests", program: "npm test"))
        rig.now += 4 * 60_000
        XCTAssertEqual(word(), "tests · 4 min")
        rig.send(call(rig, "1", topic: "tests", program: "npm test", failed: false))
        rig.now += 5000
        rig.send(call(rig, "2", tool: "Read", glimpse: "PaymentsQueueAdapter.swift"))
        rig.now += 12 * 60_000
        XCTAssertEqual(word(), "reading… · 12 min")
        XCTAssertLessThanOrEqual(word().utf8.count, WorkStream.maxDoingBytes)
    }

    /// Almost every call is only its word, falling: nothing comes forward.
    func testAnOrdinaryCallIsOnlyItsWord() {
        let rig = CoreRig(workStream: true)
        rig.send(.turnStart)
        for (i, program) in ["grep", "python", "git commit", "curl", "rm"].enumerated() {
            rig.now += 9000
            XCTAssertEqual(run(rig, "\(i)", program: program), [], program)
        }
        rig.now += 9000
        XCTAssertEqual(run(rig, "r", tool: "Read"), [])
        XCTAssertEqual(rig.core.stream.calls(Set(rig.core.stream.lanes.keys), at: rig.now).first?.count, 6, "each counts for its word")
    }

    /// A failure always comes forward. One session's failures within 2 minutes climb the ladder
    /// (`ladderMs`): a bonk, a harder one, a third with more stars, then thrown back.
    func testFailuresClimbTheLadder() {
        XCTAssertEqual(WorkStream.ladderMs, 120_000)
        let rig = CoreRig(workStream: true)
        rig.send(.turnStart)
        run(rig, "0", program: "ls")
        rig.now += 9000
        XCTAssertEqual(run(rig, "2", program: "make", failed: true, error: "exit_code"), ["make bonk"])
        rig.now += 10_000
        XCTAssertEqual(run(rig, "3", program: "make", failed: true, error: "exit_code"), ["make bonk2"])
        rig.now += 10_000
        XCTAssertEqual(run(rig, "4", program: "swift", failed: true, error: "exit_code"), ["swift bonk3"])
        rig.now += 10_000
        XCTAssertEqual(run(rig, "5", program: "swift", failed: true, error: "exit_code"), ["swift throw"])
        rig.now += 10_000
        XCTAssertEqual(run(rig, "6", program: "swift", failed: true, error: "exit_code"), ["swift throw"], "the top rung")
        rig.now += 121_000
        XCTAssertEqual(run(rig, "7", program: "swift", failed: true, error: "exit_code"), ["swift bonk"], "2 minutes on")
    }

    /// A session that ended takes its failures in a row and its turn's
    /// work with it: a launch that runs for days keeps none of the
    /// sessions gone.
    func testAGoneSessionLeavesNothingBehind() throws {
        let rig = CoreRig(workStream: true)
        rig.send(.turnStart)
        let key = try XCTUnwrap(rig.core.sessions.keys.first)
        rig.now += 9000
        run(rig, "1", program: "make", failed: true, error: "exit_code")
        XCTAssertNotNil(rig.core.stream.failures[key])
        XCTAssertNotNil(rig.core.turnWork[key])
        rig.send(.sessionEnd)
        XCTAssertNil(rig.core.sessions[key])
        XCTAssertNil(rig.core.stream.failures[key])
        XCTAssertNil(rig.core.turnWork[key])
    }

    /// A lookup that exits 1 found nothing: a shrug. A timeout, a request
    /// you denied, a check: each its own.
    func testEachFailuresStyle() {
        let rig = CoreRig(workStream: true)
        rig.send(.turnStart)
        run(rig, "0", program: "ls")
        for (i, (topic, program, error, expected)) in [
            ("inspect", "grep", "exit_code", "searching shrug"), (nil, "curl", "timeout", "timeout timeout"),
            (nil, "rm", "denied", "NO no"),
                    ].enumerated() {
            rig.now += 3000
            XCTAssertEqual(run(rig, "\(i + 1)", ms: 4000, topic: topic, program: program, failed: true, error: error).last, expected)
        }
    }

    /// A notable call waits up to 1.5 s for the board (`waitMs`), and is
    /// dropped past that.
    func testANotableCallWaitsBriefly() {
        XCTAssertEqual(WorkStream.waitMs, 1500)
        var s = WorkStream()
        let notable = WorkStream.Forward(slot: 0, word: "x", style: "land", priority: .notable)
        XCTAssertNotNil(s.offer(notable, at: 0))
        XCTAssertNil(s.offer(notable, at: 500), "2 s left of the 2.5 s")
        XCTAssertNotNil(s.offer(notable, at: 1000), "free in 1.5 s")
        XCTAssertEqual(s.heldUntil, 5000, "it plays when the board frees")
        XCTAssertNotNil(s.offer(WorkStream.Forward(slot: 0, word: "z", style: "bonk", priority: .always), at: 3000),
                        "a sure one cuts a notable one")
        XCTAssertNil(s.offer(WorkStream.Forward(slot: 0, word: "z", style: "bonk", priority: .always), at: 3200),
                     "and waits only 1.5 s behind another sure one")
    }

    /// An edit of 100 lines or more is notable: a deletion shatters.
    func testABigEdit() {
        XCTAssertEqual(WorkStream.bigEdit, 100)
        let rig = CoreRig(workStream: true)
        rig.send(.turnStart)
        run(rig, "0", program: "ls")
        rig.now += 3000
        XCTAssertEqual(run(rig, "1", tool: "Edit", added: 2, removed: 400), ["-400 shatter"])
        rig.now += 3000
        XCTAssertEqual(run(rig, "2", tool: "Write", added: 120), ["editing +120 land"])
        rig.now += 3000
        XCTAssertEqual(run(rig, "3", tool: "Edit", added: 3), [], "a small edit is ambient, 3 s after the last")
    }

    /// Each working session has a lane, but only the front agent's goes in
    /// `state`, `[slot, calls, word]` (R3A-1: the top line names it), no
    /// project's name, while nothing needs you; a new word alone waits 250 ms
    /// after the last `state` (`sendEveryMs`). The lane goes when its turn
    /// ends.
    func testTheLanesInTheState() throws {
        XCTAssertEqual(WorkStream.sendEveryMs, 250)
        let rig = CoreRig(workStream: true)
        rig.send(.turnStart, session: "s2")
        rig.send(.turnStart)
        rig.now += 1000
        let first = states(rig.send(call(rig, "1", program: "grep")))
        XCTAssertEqual(first.last?.calls, [BoardState.Call(slot: 1, count: 1, word: "searching")])
        XCTAssertTrue(first.last!.jsonLine.contains(#""calls":[[1,1,"searching"]]"#), first.last!.jsonLine)
        XCTAssertFalse(first.last!.calls.contains { $0.word.contains("landing") }, "no project's name in a lane")
        XCTAssertEqual(first.last!.watchName, "landing", "the agent the screen follows has its name, on the strip's chip")
        rig.now += 100
        XCTAssertEqual(states(rig.send(call(rig, "2", program: "sed", session: "s2"))), [], "100 ms after the last state")
        rig.now += 200
        let both = states(rig.send(call(rig, "3", program: "rg")))
        XCTAssertEqual(both.last?.calls.map { [$0.slot, $0.count] }, [[1, 2]], "s2's lane is not the front's")
        XCTAssertEqual(both.last?.calls.map(\.word), ["searching"])
        rig.send(.turnEnd)
        XCTAssertEqual(rig.state.calls, [], "s1 rests; its finish holds the front, and s2's lane is not the front's")
        rig.send(.needsYou, session: "s2", tool: "Bash")
        XCTAssertEqual(rig.state.calls, [], "the needs-you screen clears the stream")
    }

    /// The popover's list waits as the board's `state` does: a session's
    /// new word alone asks for no new status within `sendEveryMs` of the
    /// last, so twenty calls in a burst build one, not twenty.
    func testABurstOfCallsAsksForOneStatus() {
        let rig = CoreRig(workStream: true)
        rig.send(.turnStart)
        rig.now += 1000
        var pushes = 0
        for n in 1...20 {
            let fx = rig.send(call(rig, "\(n)", program: n % 2 == 0 ? "grep" : "sed"))
            pushes += fx.effects.filter { if case .state = $0 { true } else if case .sessions = $0 { true } else { false } }.count
            rig.now += 10
        }
        XCTAssertEqual(pushes, 1, "the first call's; the rest wait")
        rig.now += 250
        let next = rig.send(call(rig, "21", program: "rg"))
        XCTAssertEqual(next.effects.filter { if case .state = $0 { true } else if case .sessions = $0 { true } else { false } }.count, 1)
        XCTAssertEqual(rig.core.sessionList(at: rig.now).first?.word, "running sed", "the first holds its second")
        rig.now += WorkStream.holdMs
        XCTAssertEqual(rig.core.sessionList(at: rig.now).first?.word, "searching")
    }

    /// Four lanes at most (`WorkStream.maxLanes`), each its own slot: a
    /// fifth session at work gets none, and no other's slot, until one
    /// frees, when its next call takes it.
    func testAFifthSessionWaitsForALane() {
        let rig = CoreRig(workStream: true)
        for n in 1...5 {
            rig.send(.turnStart, session: "s\(n)")
            rig.now += 300
            rig.send(call(rig, "\(n)", program: "rg", session: "s\(n)"))
            rig.now += 300
        }
        // Every lane, not only the front agent's that `state` sends (R3A-1).
        func lanes() -> [BoardState.Call] { rig.core.stream.calls(Set(rig.core.stream.lanes.keys), at: rig.now) }
        XCTAssertEqual(lanes().map(\.slot), [0, 1, 2, 3], "four lanes, no slot twice")
        rig.send(.turnEnd, session: "s2")
        rig.now += 300
        rig.send(call(rig, "6", program: "sed", session: "s5"))
        XCTAssertEqual(lanes().map(\.slot), [0, 2, 3, 4], "the fifth takes the freed lane, in its own colour")
        XCTAssertEqual(lanes().first { $0.slot == 4 }?.word, "running sed")
    }

    /// The `state` with four lanes of the longest words, and
    /// many tags, fits the board's 512 bytes with room to spare.
    func testAFullStateFitsTheBoard() {
        let lanes = (0..<WorkStream.maxLanes).map {
            BoardState.Call(slot: $0, count: 999, word: String(repeating: "w", count: WorkStream.maxDoingBytes))
        }
        let s = BoardState(doing: "working", activity: "analyzing", mood: "determined", attn: nil, working: 12, idle: 9,
                              helpers: 20, vol: 10, when: ["evening", "friday", "halloween", "tier3", "pal", "legend", "reading"],
                              todo: .init(done: 99, total: 99), calls: lanes)
        XCTAssertLessThan(s.jsonLine.utf8.count, 440, s.jsonLine)
    }

    /// No call wakes the brain, and none is a line: a word that came
    /// forward is a `did` with no message. The moments that hit Boop are
    /// a note on the next working check-in, then the finish says only
    /// those since.
    func testTheBrainHearsOnlyTheHitsAtAPassItHasAnyway() throws {
        let rig = CoreRig(workStream: true)
        rig.send(.turnStart)
        let before = rig.views.filter(\.wakesBrain).count
        run(rig, "0", program: "ls")
        rig.now += 3000
        run(rig, "1", program: "make", failed: true, error: "exit_code")
        rig.now += 3000
        run(rig, "2", program: "make", failed: true, error: "exit_code")
        XCTAssertEqual(rig.views.filter(\.wakesBrain).count, before, "no call woke the brain")
        let dids = rig.pipeline.transcript.events.filter { $0.kind == Event.did && $0.action == WorkStream.action }
        XCTAssertEqual(dids.map { $0["as"]?.string }, ["bonk", "bonk2"])
        XCTAssertTrue(dids.allSatisfy { $0["message"] == nil }, "HISTORY doesn't list them")

        let beat = rig.wait(200_000).views.first { $0.type == .checkIn }
        XCTAssertEqual(beat?.notes.last, "Failed commands hit Boop in the face twice.", "\(String(describing: beat))")
        rig.now += 1000
        run(rig, "3", program: "curl", failed: true, error: "timeout")
        let finish = try XCTUnwrap(rig.send(.turnEnd).views.first { $0.type == .turn && $0.phase == .end })
        XCTAssertEqual(finish.notes.last, "A command timed out and landed on Boop's head.", "only what's new since")
    }

    /// A glimpse is for the board alone: no line or note the brain reads
    /// says any piece of it, a failure's and a finish's included.
    func testTheBrainNeverHearsAGlimpse() {
        let rig = CoreRig(workStream: true)
        rig.send(.turnStart)
        var shown: [String] = []
        for id in 0..<6 {
            rig.now += 3000
            rig.send(call(rig, "\(id)", topic: "inspect", program: "sed", glimpse: "PlanB.swift acmeSecret"))
            shown += rig.core.stream.lanes.values.map(\.word)
            rig.now += 200
            rig.send(call(rig, "\(id)", topic: "inspect", program: "sed", glimpse: "PlanB.swift acmeSecret", failed: id > 2,
                          error: id > 2 ? "exit_code" : nil))
        }
        rig.wait(200_000)
        rig.send(.turnEnd)
        let heard = rig.views.flatMap { [$0.line] + $0.notes }.joined(separator: "\n")
        XCTAssertFalse(heard.contains("PlanB") || heard.contains("acmeSecret"), heard)
        XCTAssertTrue(shown.contains("looking at PlanB.swift"), "the board does show it: \(shown)")
    }

    /// The third and fourth failures within the ladder's two minutes
    /// (`TranscriptView.wakingRungs`, 3...4), the third bonk and the throw,
    /// are a line that wakes the brain while the turn goes on. The first
    /// two and any past the fourth are only bonks, and a denial or a
    /// timeout doesn't climb.
    func testTheLaddersTopRungsWakeTheBrain() {
        XCTAssertEqual(TranscriptView.wakingRungs, 3...4)
        let rig = CoreRig(workStream: true)
        rig.send(.turnStart)
        func fail(_ id: String, error: String = "exit_code") -> [String] {
            rig.now += 3000
            let before = rig.views.count
            run(rig, id, program: "make", failed: true, error: error)
            return rig.views[before...].filter(\.wakesBrain).map(\.line)
        }
        XCTAssertEqual(fail("1"), [])
        XCTAssertEqual(fail("2", error: "denied"), [], "you said no")
        XCTAssertEqual(fail("3", error: "timeout"), [])
        XCTAssertEqual(fail("4"), [])
        XCTAssertEqual(fail("5"), [#"claude's commands keep failing on "landing", the 3rd in a row, each one hitting Boop in the face. The turn goes on."#])
        XCTAssertEqual(fail("6").count, 1, "the throw")
        XCTAssertEqual(fail("7"), [], "past the top rung")
        rig.now += WorkStream.ladderMs
        XCTAssertEqual(fail("8"), [], "a new climb")
    }

    /// A deploy plays a push's act, and every word calls it a deploy.
    func testADeployIsCalledADeploy() {
        let pack = CharacterPack.active
        XCTAssertEqual(EventLine.actEnded(agent: "claude", kind: "deploy", thread: "\"api\"", passed: false, name: "Boop", pack: pack),
                       "claude's deploy failed on \"api\". Boop flinches: the screen says deploy failed.")
        XCTAssertEqual(Narration.actEnded("deploy", passed: true, on: " on api", name: "Boop").cause, "The deploy on api went out.")
        XCTAssertEqual(Narration.act("deploy", agent: "claude", on: "", name: "Boop").cause, "claude is deploying.")
        XCTAssertEqual(WorkStream.actNamed(Event(at: 0, source: .boop, type: .act, row: ActRow(specificType: "push", session: "claude/a", words: "deploy"))), "deploy")
        XCTAssertEqual(WorkStream.actNamed(Event(at: 0, source: .boop, type: .act, row: ActRow(specificType: "push", session: "claude/a", words: "git push"))), "push")
    }

    /// The act a shell call plays out, by its topic and program; a pull
    /// request only when it creates or merges one.
    func testWhichCallsAreActs() {
        let rig = CoreRig(workStream: true)
        func act(_ topic: String? = nil, program: String? = nil, glimpse: String? = nil) -> String? {
            guard let e = AgentEvent(call(rig, "1", topic: topic, program: program, glimpse: glimpse)) else { return nil }
            return WorkStream.actFor(e, program: program).map { "\($0.kind) \($0.words)" }
        }
        XCTAssertEqual(act(program: "git push"), "push git push")
        XCTAssertEqual(act("tests", program: "make test"), "tests running tests")
        XCTAssertEqual(act("build", program: "make"), "build building")
        XCTAssertEqual(act("deploy", program: "vercel"), "push deploy")
        XCTAssertEqual(act(program: "gh pr", glimpse: "create landing"), "push pull request")
        XCTAssertEqual(act(program: "gh pr", glimpse: "merge"), "push pull request")
        XCTAssertNil(act(program: "gh pr", glimpse: "view"))
        XCTAssertNil(act(program: "git log"))
    }

    /// An act is in `state` while it runs, and comes to its result there,
    /// held for the lead's rest and the result's time (`leadMs`, `resultMs`,
    /// the board's `kActLeadMs`, `kActResultMs`). No word forward either way.
    func testAnActInTheState() throws {
        XCTAssertEqual(WorkStream.leadMs, 900)
        XCTAssertEqual(WorkStream.resultMs, 2600)
        let rig = CoreRig(workStream: true)
        rig.send(.turnStart)
        run(rig, "0", program: "ls")
        rig.now += 3000
        XCTAssertEqual(calls(rig.send(call(rig, "1", program: "git push"))), [])
        var act = try XCTUnwrap(rig.core.snapshot(at: rig.now).fields["wact"])
        XCTAssertEqual(act, .array([.string("push"), .string("git push")]))
        rig.now += 500
        XCTAssertEqual(calls(rig.send(call(rig, "1", program: "git push", failed: false))), [])
        act = try XCTUnwrap(rig.core.snapshot(at: rig.now).fields["wact"])
        XCTAssertEqual(act, .array([.string("push"), .string("git push"), .string("p")]), "the board says the result in its own words")
        rig.tick(after: 400 + 2600 - 1)
        XCTAssertNotNil(rig.core.snapshot(at: rig.now).fields["wact"], "its lead's rest, then its result")
        rig.tick(after: 1)
        XCTAssertNil(rig.core.snapshot(at: rig.now).fields["wact"])
    }

    /// What Boop says over an act is the brain's, at a push's result alone: a
    /// start only shows its sign, and a check's result has its own line when
    /// it matters.
    func testOnlyAPushsResultWakesTheBrain() {
        let rig = CoreRig(workStream: true)
        rig.send(.turnStart)
        func woke(_ id: String, topic: String? = nil, program: String, failed: Bool? = nil) -> [String] {
            rig.now += 5000
            let before = rig.views.count
            rig.send(call(rig, id, topic: topic, program: program, failed: failed))
            return rig.views[before...].filter(\.wakesBrain).map(\.line)
        }
        XCTAssertEqual(woke("1", program: "git push"), [], "the start")
        XCTAssertEqual(woke("1", program: "git push", failed: false), [#"claude's push went through on "landing", and the turn goes on. Boop hops: the screen says push passed."#])
        XCTAssertEqual(woke("2", program: "git push"), [])
        XCTAssertEqual(woke("2", program: "git push", failed: true), [#"claude's push failed on "landing". Boop flinches: the screen says push failed."#])
        XCTAssertEqual(woke("3", topic: "tests", program: "make test"), [])
        XCTAssertEqual(woke("3", topic: "tests", program: "make test", failed: false), [], "a check passing is no news")
    }

    /// One act at a time; a command with no end heard ends with its turn; a
    /// needs-you or listening holds it out of `state`, and it comes back.
    func testAnActsEdges() {
        let rig = CoreRig(workStream: true)
        rig.send(.turnStart)
        rig.send(.turnStart, session: "s2")
        rig.send(call(rig, "1", program: "git push"))
        rig.send(call(rig, "2", program: "git push", session: "s2"))
        XCTAssertEqual(rig.core.stream.act?.callID, "1", "the other agent's is only its word")
        rig.send(.needsYou, session: "s2")
        XCTAssertNil(rig.core.snapshot(at: rig.now).fields["wact"], "needs you holds the screen")
        rig.send(.turnEnd, session: "s2")
        XCTAssertNil(rig.core.snapshot(at: rig.now).fields["wact"], "s2's finish holds the screen: it's s1's act")
        rig.wait(Core.finishHoldMs)
        XCTAssertNotNil(rig.core.snapshot(at: rig.now).fields["wact"], "and it comes back with s1 in front")
        rig.send(.turnEnd)
        XCTAssertNil(rig.core.snapshot(at: rig.now).fields["wact"], "no end heard: it ends with the turn")
    }

    /// An act's own session asking for approval, a push asked for most of
    /// all, doesn't end it: needs you holds the screen, then it comes back
    /// where it got to and ends by its result. Dismissed, it goes on too. Its
    /// session's turn ending is what ends an act with no end heard.
    func testAnActComesBackAfterItsOwnNeedsYou() throws {
        let rig = CoreRig(workStream: true)
        rig.send(.turnStart)
        rig.send(call(rig, "1", program: "git push"))
        rig.send(.needsYou, tool: "Bash")
        XCTAssertNil(rig.core.snapshot(at: rig.now).fields["wact"], "needs you holds the screen")
        XCTAssertNotNil(rig.core.stream.act, "and the act waits behind it")
        rig.now += 1000
        rig.send(call(rig, "1", program: "git push", failed: false))
        XCTAssertEqual(rig.core.stream.act?.passed, true, "and has its end")
        XCTAssertNotNil(rig.core.snapshot(at: rig.now).fields["wact"], "it comes back")

        let dismissed = CoreRig(workStream: true)
        dismissed.send(.turnStart)
        dismissed.send(call(dismissed, "1", program: "git push"))
        dismissed.send(.needsYou, tool: "Bash")
        let attn = try XCTUnwrap(dismissed.state.attn)
        dismissed.note(Fx(dismissed.pipeline.gesture(Core.dismissGesture, request: attn.id, at: dismissed.now)))
        XCTAssertNotNil(dismissed.core.snapshot(at: dismissed.now).fields["wact"], "dismissed, it shows again")
        dismissed.send(.turnEnd)
        XCTAssertNil(dismissed.core.stream.act, "and its turn ending ends it")
    }

    /// A new turn in an act's session means its end was lost: the act goes,
    /// and it doesn't hold the screen or stop the next one starting. Another
    /// session's new turn leaves it.
    func testANewTurnClearsAnActWithALostEnd() {
        let rig = CoreRig(workStream: true)
        rig.send(.turnStart)
        rig.send(call(rig, "1", program: "git push"))
        rig.send(.turnStart, session: "other")
        XCTAssertNotNil(rig.core.stream.act, "another session's turn")
        rig.send(.turnStart)
        XCTAssertNil(rig.core.stream.act, "its own")
        rig.send(call(rig, "2", topic: "tests", program: "make test"))
        XCTAssertEqual(rig.core.stream.act?.callID, "2")
    }

    /// A timeout or a request you denied isn't a result: the act stops, and
    /// its word says what happened.
    func testAnActWithNoResultStops() {
        let rig = CoreRig(workStream: true)
        rig.send(.turnStart)
        rig.send(call(rig, "1", program: "git push"))
        rig.now += 1000
        let sent = calls(rig.send(call(rig, "1", program: "git push", failed: true, error: "denied")))
        XCTAssertNil(rig.core.stream.act)
        XCTAssertEqual(sent, ["NO no"])
    }

    /// A word that comes forward waits on the board at most 1.5 s
    /// (`BoopDevice.callTTL`): it was news only just now.
    func testAWordForwardWaitsOnlyBriefly() {
        XCTAssertEqual(BoopDevice.callTTL, 1500)
    }

    /// A turn's end comes forward by how it went, if the turn called a
    /// tool: done gathers its words; a failure, or you stopping it, drops
    /// them, under a word for why. A compaction brings nothing forward, and
    /// neither does a turn with no call.
    func testTheWholeTurnsMoments() {
        let rig = CoreRig(workStream: true)
        func turn(_ end: () -> Fx) -> [String] {
            rig.now += 10_000
            rig.send(.turnStart)
            run(rig, "c\(rig.now)", program: "ls")
            rig.now += 3000
            return calls(end())
        }
        XCTAssertEqual(turn { rig.send(.turnEnd) }, ["done gather"])
        XCTAssertEqual(turn { rig.send(.turnFailed, error: "context_limit") }, ["context full drop"])
        XCTAssertEqual(turn { rig.send(.turnFailed, error: "rate_limit") }, ["rate limit drop"])
        XCTAssertEqual(turn { rig.send(.turnFailed, error: "overloaded") }, ["overloaded drop"])
        XCTAssertEqual(turn { rig.send(.turnFailed, error: "other") }, ["failed drop"])
        for error in ["api_error", "network", "timeout"] {
            XCTAssertEqual(turn { rig.send(.turnFailed, error: error) }, ["stopped drop"], "cut off, not failed")
        }
        XCTAssertEqual(turn { rig.send(.turnStopped) }, ["stopped drop"])
        rig.now += 10_000
        rig.send(.turnStart)
        XCTAssertEqual(calls(rig.send(.turnEnd)), [], "no call this turn")
        rig.now += 10_000
        rig.send(.turnStart)
        run(rig, "x", program: "ls")
        rig.now += 3000
        XCTAssertEqual(calls(rig.send(.sessionStart, source: Mapping.compacted)), [], "a compaction")
    }

    /// Turned off, the stream sends nothing.
    func testTurnedOff() {
        let rig = CoreRig(workStream: false)
        rig.send(.turnStart)
        XCTAssertEqual(run(rig, "1", program: "grep"), [])
        XCTAssertEqual(rig.state.calls, [])
    }

    /// characters/CHARACTER.md §4: what Boop does at an act is the pack's to
    /// say. Boop's says it, and a pack that says nothing is told only what
    /// the agent did.
    func testAnActsSceneIsThePacks() throws {
        XCTAssertEqual(EventLine.actStarted(agent: "claude", kind: "build", thread: "\"api\"", name: "Mo", pack: .active),
                       "claude is building on \"api\". Mo is watching the build run.")
        let silent = try CharacterPack(json: ["id": "t", "name": "T", "version": "1", "default_mood": "calm",
                                              "moods": [["id": "calm", "face": "Calm."]], "lasting": [["id": "calm", "meaning": "Settled."]]],
                                       from: "t.json")
        XCTAssertEqual(EventLine.actStarted(agent: "claude", kind: "push", thread: "\"api\"", pack: silent), "claude is pushing on \"api\".")
        XCTAssertEqual(EventLine.actEnded(agent: "claude", kind: "tests", thread: "\"api\"", passed: false, pack: silent), "claude's tests failed on \"api\".")
    }
}
