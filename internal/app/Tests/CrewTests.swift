import AgentHooks
import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

final class CrewTests: XCTestCase {
    func testWorkSoundsFollowTalkHushAndMuteEvenWithoutDeskChanges() throws {
        let rig = CoreRig()
        func snapshot(_ talk: Talk = .normal) -> CrewSnapshot {
            var desks = rig.core.crew(at: rig.now)
            desks.workSoundsAllowed = rig.core.allowsWorkSounds(for: desks, talk: talk, at: rig.now)
            return desks
        }
        XCTAssertFalse(snapshot().workSoundsAllowed)
        rig.send(.turnStart)
        let normal = snapshot()
        XCTAssertTrue(normal.workSoundsAllowed)
        XCTAssertFalse(snapshot(.quiet).workSoundsAllowed)
        let data = try JSONEncoder().encode(normal)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["workSoundsAllowed"] as? Bool, true)
        rig.core.quiet(forMs: 500, at: rig.now)
        XCTAssertEqual(snapshot().rows, normal.rows)
        XCTAssertNotEqual(snapshot(), normal)
        rig.wait(499)
        XCTAssertFalse(snapshot().workSoundsAllowed)
        rig.wait(1)
        XCTAssertTrue(snapshot().workSoundsAllowed)
        _ = rig.core.setVolume(0, at: rig.now)
        XCTAssertFalse(snapshot().workSoundsAllowed)
        _ = rig.core.setVolume(1, at: rig.now)
        XCTAssertTrue(snapshot().workSoundsAllowed)
    }

    func testWorkSoundsPauseForCallsListeningAttentionAndANapButNotAbsence() {
        let rig = CoreRig()
        func allowed() -> Bool {
            rig.core.allowsWorkSounds(for: rig.core.crew(at: rig.now), talk: .normal, at: rig.now)
        }
        rig.send(.turnStart)
        rig.send(.turnStart, session: "other")
        XCTAssertTrue(allowed())
        rig.core.along.onCall = true
        XCTAssertFalse(allowed())
        rig.core.along.onCall = false
        rig.core.along.speaking = true
        XCTAssertFalse(allowed())
        rig.core.along.speaking = false
        rig.core.screenLocked = true
        XCTAssertTrue(allowed(), "a locked Mac changes nothing")
        rig.core.screenLocked = false
        rig.core.lastInputAt = rig.now - 600_000
        XCTAssertTrue(allowed(), "nor does a long idle")
        rig.core.lastInputAt = rig.now
        rig.core.presence(away: true, at: rig.now)
        XCTAssertTrue(allowed(), "nor being away")
        rig.core.presence(away: false, at: rig.now)
        rig.core.napping = true
        XCTAssertFalse(allowed(), "asleep for the night, it keeps quiet")
        rig.core.napping = false
        rig.talk(true)
        XCTAssertFalse(allowed())
        rig.talk(false)
        XCTAssertFalse(allowed(), "Keep quiet while Boop waits for the reply")
        rig.wait(Core.replyWaitMs)
        XCTAssertTrue(allowed())
        rig.send(.needsYou, session: "other", tool: "AskUserQuestion")
        XCTAssertFalse(allowed(), "A second working desk should never compete with an alert")
    }

    func testWorkKindsFollowTheirOwnDeskThroughQuietToolsAndResetEachTurn() throws {
        let rig = CoreRig()
        func kinds() -> [String] { rig.core.crew(at: rig.now).rows.map(\.workKind) }
        rig.send(.turnStart, .claude)
        rig.send(.turnStart, .codex)
        XCTAssertEqual(kinds(), ["chat", "chat"])
        rig.send(.activity, .claude, tool: "Write", topic: "docs", id: "w")
        rig.send(.activity, .codex, tool: "apply_patch", id: "e")
        XCTAssertEqual(kinds(), ["writing", "coding"])
        rig.send(.activity, .claude, tool: "Write", id: "w", done: true)
        rig.send(.activity, .codex, tool: "apply_patch", id: "e", done: true)
        rig.send(.activity, .claude, tool: "Read", id: "r")
        rig.send(.activity, .codex, tool: "exec_command", topic: "tests", id: "t")
        rig.tick(after: Core.waitingMs + 1)
        XCTAssertEqual(kinds(), ["writing", "testing"])
        rig.send(.activity, .codex, tool: "exec_command", id: "t", done: true)
        XCTAssertEqual(kinds(), ["writing", "coding"])
        rig.send(.turnEnd, .claude)
        rig.send(.needsYou, .codex, tool: "exec_command")
        XCTAssertEqual(kinds(), ["", ""])
        rig.tick(after: SessionTracker.codexGraceMs)
        XCTAssertEqual(kinds(), ["", ""])
        rig.send(.turnStart, .claude)
        rig.send(.activity, .claude, tool: "Bash")
        XCTAssertEqual(kinds(), ["", "working"])
    }

    func testWorkKindNeedsWorkModeAndHonorsTaggedCallsBeforeHints() throws {
        let rig = CoreRig()
        func kind() -> String? { rig.core.crew(at: rig.now).rows.first?.workKind }
        var start = rig.event(.turnStart, prompt: "private prompt")
        start.data["name"] = "美术设计"
        rig.send(start)
        rig.send(.activity, tool: "Read", id: "r")
        XCTAssertEqual(kind(), "chat")
        rig.tick(after: TurnMode.workAfterMs)
        XCTAssertEqual(kind(), "designing")
        rig.core.card(Card(kind: .status, text: "Analyzing sales"), process: nil, at: rig.now)
        XCTAssertEqual(kind(), "analyzing")
        for (topic, expected) in [("build", "building"), ("deploy", "deploying")] {
            rig.send(.activity, tool: "Bash", topic: topic, id: topic)
            XCTAssertEqual(kind(), expected)
            rig.send(.activity, tool: "Bash", id: topic, done: true)
            XCTAssertEqual(kind(), "analyzing")
        }
        let json = String(decoding: try JSONEncoder().encode(rig.core.crew(at: rig.now)), as: UTF8.self)
        XCTAssertTrue(json.contains(#""workKind":"analyzing""#))
        XCTAssertFalse(json.contains("sales"))
        XCTAssertFalse(json.contains("private prompt"))
    }

    func testBriefToolsInformLongRunningWorkEvenAfterTheyEnd() {
        let cases: [(Agent, String, String)] = [
            (.claude, "WebSearch", "researching"), (.codex, "web_search", "researching"),
            (.codex, "update_plan", "planning"), (.claude, "Read", "reading"),
            (.codex, "mcp__figma__design", "designing"), (.claude, "mcp__other__tool", "working")
        ]
        for (agent, tool, expected) in cases {
            let rig = CoreRig()
            rig.send(.turnStart, agent)
            rig.send(.activity, agent, tool: tool, id: "a")
            rig.send(.activity, agent, tool: tool, id: "a", done: true)
            rig.tick(after: TurnMode.workAfterMs)
            XCTAssertEqual(rig.core.crew(at: rig.now).rows.first?.workKind, expected, tool)
        }
    }

    func testTheWatchedRowIsTheFrontAgentAndCarriesNoSessionName() throws {
        let rig = CoreRig()
        let shared = "private-session"
        rig.send(.turnStart, .codex, session: shared)
        rig.wait(500)
        rig.send(.turnStart, .claude, session: shared)
        let codex = try XCTUnwrap(rig.core.rows[SessionFold.key(.codex, shared)])
        let claude = try XCTUnwrap(rig.core.rows[SessionFold.key(.claude, shared)])
        let initial = rig.core.crew(at: rig.now)
        XCTAssertEqual(Set(initial.rows.map(\.id)), [codex, claude])
        XCTAssertEqual(initial.watched, claude)
        rig.wait(500)
        XCTAssertEqual(rig.core.crew(at: rig.now), initial)
        let data = try JSONEncoder().encode(initial)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains(shared))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["watched"] as? Int, claude)

        rig.core.swipeAgent(by: 1, at: rig.now)
        XCTAssertEqual(rig.core.crew(at: rig.now).watched, codex)
        rig.send(.turnEnd, .codex, session: shared)
        rig.wait(Core.crewFinishMs)
        XCTAssertNil(rig.core.crew(at: rig.now).watched, "an idle front agent has no row: no keys for it")
    }

    func testVerifiedCodexWaitStartsAfterGraceEvenIfTheTickIsLate() throws {
        let rig = CoreRig()
        rig.send(.turnStart, .codex)
        // Only this rig's verified input can reach the grace period.
        rig.send(.needsYou, .codex, tool: "shell")
        let pending = try XCTUnwrap(rig.core.crew(at: rig.now).rows.first)
        XCTAssertEqual(pending.status, .working)
        XCTAssertEqual(pending.request, 0)
        rig.tick(after: SessionTracker.codexGraceMs + 750)
        let shown = try XCTUnwrap(rig.core.crew(at: rig.now).rows.first)
        XCTAssertEqual(shown.status, .waiting)
        XCTAssertEqual(shown.request, rig.state.attn?.id)
    }

    func testEachSessionKeepsItsDrawerNumberAsRequestsOverlap() throws {
        let rig = CoreRig(workStream: true)
        for i in 1...10 {
            rig.send(.turnStart, session: "s\(i)", project: "p\(i)")
        }
        rig.send(.sessionStart, session: "idle")
        rig.send(.subagentStart, session: "s1", subagent: "helper")
        let start = rig.core.crew(at: rig.now)
        XCTAssertEqual(start.rows.count, 10)
        XCTAssertEqual(start.working, 10)
        XCTAssertEqual(Set(start.rows.map(\.id)).count, 10)
        XCTAssertFalse(start.rows.contains { $0.id == 0 })
        rig.send(.needsYou, session: "s10", tool: "AskUserQuestion")
        rig.send(.needsYou, session: "s2", tool: "ExitPlanMode")
        let asking = rig.core.crew(at: rig.now)
        XCTAssertEqual([asking.waiting, asking.working, asking.rows.count], [2, 8, 10])
        XCTAssertEqual(asking.rows.prefix(2).map(\.id), [start.rows[9].id, start.rows[1].id])
        XCTAssertEqual(asking.rows.first?.request, rig.state.attn?.id)
        XCTAssertEqual(rig.state.attn?.more, 1)
        XCTAssertEqual(rig.state.pips.map(\.kind).filter { "qp".contains($0) }.sorted(), ["p", "q"], "the requests' pips are among the six")
        XCTAssertEqual(rig.state.pipIds, rig.state.pipIds.sorted(), "in the order Boop first saw them")
        let request = asking.rows[1]
        rig.send(.activity, session: "s10", tool: "AskUserQuestion", failed: false)
        XCTAssertEqual(rig.core.crew(at: rig.now).rows.first, request)
        rig.pipeline.drawer(open: true, at: rig.now)
        XCTAssertEqual(rig.state.list?.first?.id, request.id)
        _ = rig.core.dismiss(request: request.request, at: rig.now)
        XCTAssertFalse(rig.core.crew(at: rig.now).rows.contains { $0.id == request.id })
    }

    func testTwoAskersShareOneDeskAndTheSecondGetsANewRequest() throws {
        let rig = CoreRig()
        rig.send(.turnStart)
        rig.send(.needsYou, subagent: "a", tool: "Bash")
        rig.wait(1000)
        rig.send(.needsYou, subagent: "b", tool: "Edit")
        let before = rig.core.crew(at: rig.now)
        XCTAssertEqual(before.rows.count, 1)
        let first = try XCTUnwrap(before.rows.first)
        rig.send(.activity, subagent: "a", tool: "Bash", failed: false)
        let next = try XCTUnwrap(rig.core.crew(at: rig.now).rows.first)
        XCTAssertEqual(next.status, .waiting)
        XCTAssertEqual(next.id, first.id)
        XCTAssertNotEqual(next.request, first.request)
        XCTAssertEqual(next.request, rig.state.attn?.id)
    }

    func testFinishesKeepTheirOwnOutcomeAndExpireIndependently() {
        let rig = CoreRig()
        for id in ["a", "b", "c", "d"] { rig.send(.turnStart, session: id) }
        let original = rig.core.crew(at: rig.now)
        rig.send(.turnEnd, session: "a")
        rig.wait(500)
        rig.send(.turnFailed, session: "b")
        rig.send(.turnStopped, session: "c")
        rig.send(.needsYou, session: "d", tool: "Bash")
        let mixed = rig.core.crew(at: rig.now)
        XCTAssertEqual([mixed.waiting, mixed.working, mixed.rows.count], [1, 0, 4])
        XCTAssertEqual(mixed.rows.map(\.status), [.waiting, .done, .failed, .stopped])
        XCTAssertEqual(mixed.rows[1].id, original.rows[0].id)
        XCTAssertTrue(mixed.rows.dropFirst().allSatisfy { $0.request == 0 && $0.workKind.isEmpty })
        rig.send(.turnStart, session: "c")
        rig.wait(Core.crewFinishMs - 500)
        XCTAssertEqual(rig.core.crew(at: rig.now).rows.map(\.status), [.waiting, .working, .failed])
        rig.wait(500)
        XCTAssertEqual(rig.core.crew(at: rig.now).rows.map(\.status), [.waiting, .working])
        XCTAssertTrue(rig.core.crewFinishes.isEmpty)
    }

    func testReplayAndStrayStopsNeverProduceFinishes() {
        let rig = CoreRig()
        rig.coreAlone = true
        rig.core.replay(rig.event(.turnStart))
        rig.core.replay(rig.event(.turnEnd))
        rig.send(.turnEnd)
        XCTAssertTrue(rig.core.crew(at: rig.now).rows.isEmpty)
        rig.send(.turnStart)
        rig.wait(31_000)
        rig.send(.turnStopped, notice: true)
        XCTAssertTrue(rig.core.crew(at: rig.now).rows.isEmpty)
        rig.send(.turnStart)
        rig.send(.turnEnd)
        rig.send(.sessionEnd)
        XCTAssertTrue(rig.core.crew(at: rig.now).rows.isEmpty)
    }

    func testCodexDesktopRecoveryAndUnverifiedPermissionsStayDisplayOnly() throws {
        let rig = CoreRig()
        let t = CodexLiveTurn(thread: "s1", turn: "t", start: rig.now - 2000, last: rig.now,
                              tool: "commandExecution", toolAt: rig.now)
        rig.core.displayCodex([t], at: rig.now)
        rig.wait(100)
        let initial = try XCTUnwrap(rig.core.crew(at: rig.now).rows.first)
        XCTAssertEqual(initial.status, .working)
        XCTAssertEqual(initial.workKind, "", "A display-only poll cannot start a spoken update")
        rig.core.displayCodex([], ended: ["s1": rig.now], at: rig.now)
        rig.wait(100)
        XCTAssertTrue(rig.core.crew(at: rig.now).rows.isEmpty)

        rig.send(.turnStart, .codex)
        var hook = rig.event(.needsYou, .codex, tool: "Bash")
        hook.data["requires_user_input"] = nil
        rig.send(hook)
        rig.wait(5000)
        let crew = rig.core.crew(at: rig.now)
        XCTAssertEqual(crew.rows.map(\.status), [.working])
        XCTAssertEqual(crew.rows.first?.request, 0)
        XCTAssertEqual(crew.waiting, 0)
    }

    func testSameIDAcrossClientsStaysDistinctAndNamesStayLocal() throws {
        let rig = CoreRig()
        var e = rig.event(.turnStart, .codex, prompt: "private input")
        e.data["name"] = "跨境结账"
        rig.send(e)
        rig.send(.turnStart, .claude)
        let before = rig.core.snapshot(at: rig.now)
        let crew = rig.core.crew(at: rig.now)
        XCTAssertEqual(Set(crew.rows.map(\.id)).count, 2)
        let data = try JSONEncoder().encode(crew)
        let json = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(json.contains("private input"))
        XCTAssertFalse(json.contains("跨境结账"))
        XCTAssertFalse(json.contains("s1"))
        XCTAssertEqual(before, rig.core.snapshot(at: rig.now))
    }
}
