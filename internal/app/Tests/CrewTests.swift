import AgentHooks
import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

final class CrewTests: XCTestCase {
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
        XCTAssertEqual([asking.waiting, asking.working, asking.finished], [2, 8, 0])
        XCTAssertEqual(asking.rows.prefix(2).map(\.id), [start.rows[9].id, start.rows[1].id])
        XCTAssertEqual(asking.rows.prefix(2).map(\.kind), ["question", "plan"])
        XCTAssertEqual(asking.rows.first?.request, rig.state.attn?.id)
        XCTAssertEqual(rig.state.attn?.more, 1)
        XCTAssertTrue(rig.state.pips.isEmpty)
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
        XCTAssertEqual([mixed.waiting, mixed.working, mixed.finished], [1, 0, 3])
        XCTAssertEqual(mixed.rows.map(\.status), [.waiting, .done, .failed, .stopped])
        XCTAssertEqual(mixed.rows[1].id, original.rows[0].id)
        XCTAssertTrue(mixed.rows.dropFirst().allSatisfy { $0.request == 0 && $0.kind.isEmpty })
        rig.send(.turnStart, session: "c")
        rig.wait(Core.crewFinishMs - 500)
        XCTAssertEqual(rig.core.crew(at: rig.now).rows.map(\.status), [.waiting, .working, .failed])
        rig.wait(500)
        XCTAssertEqual(rig.core.crew(at: rig.now).finished, 0)
        XCTAssertTrue(rig.core.crewFinishes.isEmpty)
    }

    func testReplayAndStrayStopsNeverProduceFinishes() {
        let rig = CoreRig()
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
        XCTAssertEqual(initial.client, "codex")
        XCTAssertEqual(initial.status, .working)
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

    func testSameIDAcrossClientsAndCJKLabelsStayDistinctAndLocal() throws {
        let rig = CoreRig()
        var e = rig.event(.turnStart, .codex, prompt: "private input")
        e.data["name"] = "跨境结账"
        rig.send(e)
        rig.send(.turnStart, .claude)
        let before = rig.core.snapshot(at: rig.now)
        let crew = rig.core.crew(at: rig.now)
        XCTAssertEqual(crew.rows.map(\.client), ["codex", "claude"])
        XCTAssertEqual(crew.rows.first?.title, "跨境结账")
        XCTAssertEqual(Set(crew.rows.map(\.id)).count, 2)
        let data = try JSONEncoder().encode(crew)
        let json = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(json.contains("private input"))
        XCTAssertFalse(json.contains("s1"))
        XCTAssertEqual(before, rig.core.snapshot(at: rig.now))
    }
}
