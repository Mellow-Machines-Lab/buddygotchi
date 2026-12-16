import AgentHooks
import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

final class CrewRoutingTests: XCTestCase {
    private let first = "aaaaaaaa-1111-4222-8333-111111111111"
    private let second = "bbbbbbbb-1111-4222-8333-222222222222"
    private let process = AgentProcess(pid: 42, started: 11)

    private func start(_ r: CoreRig, _ id: String, _ title: String?, agent: Agent = .codex, app: String? = HostApp.codex) {
        var e = r.event(.turnStart, agent, session: id, project: "Orbit", app: app)
        if let title { e.data["name"] = .string(title) }
        e.data["process"] = .object(["pid": 42, "started": 11])
        r.send(e)
    }

    private func hint(_ name: String, agent: Agent = .codex, thread: String? = nil) throws -> Card? {
        let card = try XCTUnwrap(Card.make(.status, ["doing": "Running tests", "short_name": name, "threadId": first]))
        let meta: [String: Any]? = thread.map { ["threadId": $0] }
        let data = CardTool.line(card, process: process, agent: agent, metadata: meta)
        let wire = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        return CardTool.read(wire)?.card
    }

    func testSharedProcessRequiresHostIdentityAndUsesTheRightDesk() throws {
        let rig = CoreRig()
        start(rig, first, "Checkout")
        start(rig, second, "Shipping")
        func labels() -> [String] { rig.core.crew(at: rig.now).rows.map(\.shortName) }
        XCTAssertEqual(labels(), ["Checkout", "Shipping"])
        let missing = try XCTUnwrap(hint("Wrong"))
        XCTAssertTrue(rig.pipeline.card(missing, process: process, at: rig.now).recorded.isEmpty)
        let stale = try XCTUnwrap(hint("Stale", thread: UUID().uuidString))
        XCTAssertTrue(rig.pipeline.card(stale, process: process, at: rig.now).recorded.isEmpty)
        let malformed = try hint("Broken", thread: "bad")
        XCTAssertNil(malformed)
        XCTAssertEqual(labels(), ["Checkout", "Shipping"])
        let right = try XCTUnwrap(hint("Freight", thread: second))
        let step = rig.pipeline.card(right, process: process, at: rig.now)
        XCTAssertEqual(step.recorded.first?.data["session"]?.string, second)
        XCTAssertEqual(labels(), ["Checkout", "Freight"])
        rig.pipeline.card(try XCTUnwrap(hint("Later", thread: second)), process: process, at: rig.now)
        XCTAssertEqual(labels(), ["Checkout", "Freight"])
        XCTAssertFalse(step.recorded.contains { $0.data["short_name"] != nil })
    }

    func testCodexDesktopWithoutThreadMetadataKeepsItsNameEvenWhenAlone() throws {
        for host in [HostApp.codex, nil] {
            let rig = CoreRig()
            start(rig, first, "Checkout", app: host)
            let missing = try XCTUnwrap(hint("Wrong"))
            let step = rig.pipeline.card(missing, process: process, at: rig.now)
            XCTAssertEqual(step.recorded.first?.data["session"]?.string, first)
            XCTAssertEqual(rig.core.crew(at: rig.now).rows.first?.shortName, "Checkout")
        }
    }

    func testAllFourClientsNameImmediatelyAndManualWinsOnResume() throws {
        for (client, host) in [(Agent.codex, HostApp.codex), (.codex, "com.apple.Terminal"),
                               (.claude, HostApp.claude), (.claude, "com.apple.Terminal")] {
            let rig = CoreRig()
            start(rig, first, "Review Orbit checkout and billing", agent: client, app: host)
            let original = try XCTUnwrap(rig.core.crew(at: rig.now).rows.first)
            XCTAssertEqual(original.shortName, "Checkout")
            let card = try XCTUnwrap(hint("Billing", agent: client, thread: client == .codex ? first : nil))
            rig.pipeline.card(card, process: process, at: rig.now)
            XCTAssertEqual(rig.core.crew(at: rig.now).rows.first?.shortName, "Billing")
            let before = rig.core.snapshot(at: rig.now)
            XCTAssertTrue(rig.core.renameDesk(original.id, to: "收款", at: rig.now))
            XCTAssertEqual(before, rig.core.snapshot(at: rig.now))
            rig.send(.turnEnd, client, session: first)
            start(rig, first, "Changed title", agent: client, app: host)
            rig.pipeline.card(card, process: process, at: rig.now)
            let after = try XCTUnwrap(rig.core.crew(at: rig.now).rows.first)
            XCTAssertEqual(after.shortName, "收款")
            XCTAssertEqual(after.title, "Changed title")
            XCTAssertEqual(original.id, after.id)
            XCTAssertTrue(rig.core.renameDesk(after.id, to: nil, at: rig.now))
            XCTAssertNotEqual(rig.core.crew(at: rig.now).rows.first?.shortName, "收款")
        }
    }

    func testLateTitleAndStaleRenameNeverTakeAnotherSeat() throws {
        let r = CoreRig()
        start(r, first, nil)
        let before = try XCTUnwrap(r.core.crew(at: r.now).rows.first)
        XCTAssertEqual(before.shortName, "Orbit")
        let long = "Review " + String(repeating: "international ", count: 5) + "checkout"
        var e = r.event(.activity, .codex, session: first, tool: "exec_command")
        e.data["name"] = .string(long)
        r.send(e)
        let named = try XCTUnwrap(r.core.crew(at: r.now).rows.first)
        XCTAssertEqual(named.title, long)
        XCTAssertEqual(named.shortName, "Checkout")
        r.send(.sessionEnd, .codex, session: first)
        start(r, second, "Another")
        XCTAssertFalse(r.core.renameDesk(before.id, to: "Wrong", at: r.now))
        XCTAssertEqual(r.core.crew(at: r.now).rows.first?.shortName, "Another")
    }

    func testSavedEndIsRepairedOnlyForAutomaticNames() throws {
        let storage = try KeyValueStore(directory: nil)
        let old = CoreRig()
        start(old, first, "End")
        XCTAssertEqual(old.core.crew(at: old.now).rows.first?.shortName, "End")
        try old.core.crewNames.save(storage)

        let r = CoreRig()
        r.core.crewNames.load(storage)
        start(r, first, "Review Orbit front-end")
        let row = try XCTUnwrap(r.core.crew(at: r.now).rows.first)
        XCTAssertEqual(row.shortName, "Front end")
        try r.core.crewNames.save(storage)
        let next = CoreRig()
        next.core.crewNames.load(storage)
        start(next, first, "Another title")
        XCTAssertEqual(next.core.crew(at: next.now).rows.first?.shortName, "Front end")

        r.core.crewNames.suggest("End", for: Agent.codex.rawValue + "/" + first)
        XCTAssertEqual(r.core.crew(at: r.now).rows.first?.shortName, "End")
        XCTAssertTrue(r.core.renameDesk(row.id, to: "End", at: r.now))
        XCTAssertEqual(r.core.crew(at: r.now).rows.first?.shortName, "End")
    }

    func testNamesStayDistinctAcrossReorderingAndLocalStoreReload() throws {
        let r = CoreRig()
        start(r, first, "Billing", agent: .claude, app: HostApp.claude)
        start(r, first, "Billing")
        start(r, second, "Billing")
        let before = r.core.crew(at: r.now).rows
        XCTAssertEqual(Set(before.map(\.shortName)).count, 3)
        r.send(.needsYou, .claude, session: first, tool: "AskUserQuestion")
        let after = r.core.crew(at: r.now).rows
        XCTAssertEqual(before.map(\.shortName), after.sorted { $0.id < $1.id }.map(\.shortName))
        XCTAssertTrue(r.core.renameDesk(before[0].id, to: "Review", at: r.now))
        let storage = try KeyValueStore(directory: nil)
        try r.core.crewNames.save(storage)
        let stored = try XCTUnwrap(storage.string("crew.names.v1"))
        XCTAssertFalse(stored.contains(first))
        let next = CoreRig()
        next.core.crewNames.load(storage)
        start(next, first, "Unrelated", agent: .claude, app: HostApp.claude)
        start(next, first, "More")
        XCTAssertEqual(next.core.crew(at: next.now).rows.map(\.shortName), ["Review", before[1].shortName])
    }

    func testRecoveryIsProvisionalAndNeverClaimsAStatus() throws {
        let r = CoreRig()
        let recovered = CodexLiveTurn(thread: first, turn: "t", start: r.now - 600, last: r.now, tool: nil, toolAt: nil)
        r.core.displayCodex([recovered], at: r.now)
        r.wait(100)
        let card = try XCTUnwrap(hint("Wrong", thread: first))
        XCTAssertTrue(r.pipeline.card(card, process: process, at: r.now).recorded.isEmpty)
        XCTAssertEqual(r.core.crew(at: r.now).rows.first?.shortName, "Chat 1111")
        let storage = try KeyValueStore(directory: nil)
        try r.core.crewNames.save(storage)
        XCTAssertNil(storage.string("crew.names.v1"))
        start(r, first, "Actual")
        XCTAssertEqual(r.core.crew(at: r.now).rows.first?.shortName, "Actual")
    }
}
