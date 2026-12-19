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
            XCTAssertFalse(original.manualName)
            let card = try XCTUnwrap(hint("Billing", agent: client, thread: client == .codex ? first : nil))
            rig.pipeline.card(card, process: process, at: rig.now)
            XCTAssertEqual(rig.core.crew(at: rig.now).rows.first?.shortName, "Billing")
            XCTAssertEqual(rig.core.crew(at: rig.now).rows.first?.manualName, false)
            let before = rig.core.snapshot(at: rig.now)
            XCTAssertTrue(rig.core.renameDesk(original.id, to: "收款", at: rig.now))
            XCTAssertEqual(before, rig.core.snapshot(at: rig.now))
            rig.send(.turnEnd, client, session: first)
            start(rig, first, "Changed title", agent: client, app: host)
            rig.pipeline.card(card, process: process, at: rig.now)
            let after = try XCTUnwrap(rig.core.crew(at: rig.now).rows.first)
            XCTAssertEqual(after.shortName, "收款")
            XCTAssertTrue(after.manualName)
            XCTAssertEqual(after.title, "Changed title")
            XCTAssertEqual(original.id, after.id)
            XCTAssertTrue(rig.core.renameDesk(after.id, to: nil, at: rig.now))
            XCTAssertNotEqual(rig.core.crew(at: rig.now).rows.first?.shortName, "收款")
            XCTAssertEqual(rig.core.crew(at: rig.now).rows.first?.manualName, false)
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
        start(next, first, "Review Orbit front-end")
        XCTAssertEqual(next.core.crew(at: next.now).rows.first?.shortName, "Front end")

        let fresh = CoreRig()
        start(fresh, first, "Review Orbit front-end")
        fresh.core.crewNames.suggest("End", for: Agent.codex.rawValue + "/" + first)
        XCTAssertEqual(fresh.core.crew(at: fresh.now).rows.first?.shortName, "End")
        r.core.crewNames.suggest("End", for: Agent.codex.rawValue + "/" + first)
        XCTAssertEqual(r.core.crew(at: r.now).rows.first?.shortName, "Front end")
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
        XCTAssertEqual(next.core.crew(at: next.now).rows.map(\.shortName), ["Review", "More"])
    }

    func testRecoveryIsProvisionalAndNeverClaimsAStatus() throws {
        let r = CoreRig()
        let recovered = CodexLiveTurn(thread: first, turn: "t", start: r.now - 600, last: r.now, tool: nil, toolAt: nil)
        r.core.displayCodex([recovered], at: r.now)
        r.wait(100)
        let card = try XCTUnwrap(hint("Wrong", thread: first))
        XCTAssertTrue(r.pipeline.card(card, process: process, at: r.now).recorded.isEmpty)
        let desks = r.core.crew(at: r.now)
        XCTAssertEqual(desks.rows.first?.shortName, "Chat 1111")
        XCTAssertTrue(r.core.titleTargets(for: desks).isEmpty)
        let storage = try KeyValueStore(directory: nil)
        try r.core.crewNames.save(storage)
        XCTAssertNil(storage.string("crew.names.v1"))
        start(r, first, "Actual")
        XCTAssertEqual(r.core.crew(at: r.now).rows.first?.shortName, "Actual")
    }

    func testNewHookTitleRefreshesAnAutomaticOrSuggestedNameAcrossAllClients() throws {
        for (client, host) in [(Agent.codex, HostApp.codex), (.codex, "com.apple.Terminal"),
                               (.claude, HostApp.claude), (.claude, "com.apple.Terminal")] {
            let r = CoreRig()
            start(r, first, "Shipping", agent: client, app: host)
            let desk = try XCTUnwrap(r.core.crew(at: r.now).rows.first)
            let key = SessionFold.key(client, first)
            r.core.crewNames.suggest("Freight", for: key)
            XCTAssertEqual(r.core.crew(at: r.now).rows.first?.shortName, "Freight")
            var event = r.event(.activity, client, session: first, tool: "Read", app: host)
            event.data["name"] = "报价整理"
            r.send(event)
            let after = try XCTUnwrap(r.core.crew(at: r.now).rows.first)
            XCTAssertEqual(after.id, desk.id)
            XCTAssertEqual(after.title, "报价整理")
            XCTAssertEqual(after.shortName, after.title)
            r.core.crewNames.suggest("Freight", for: key)
            XCTAssertEqual(r.core.crew(at: r.now).rows.first?.shortName, after.title)
        }
    }

    func testCodexRenameWithNoNewHookWhileWaiting() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let index = root.appendingPathComponent("session_index.jsonl")
        let r = CoreRig()
        start(r, first, "Shipping")
        start(r, second, "Payment")
        r.send(.needsYou, .codex, session: first, tool: "request_user_input")
        r.tick(after: SessionTracker.codexGraceMs)
        let original = r.core.crew(at: r.now)
        let waiting = try XCTUnwrap(original.rows.first { $0.status == .waiting })
        let targets = r.core.titleTargets(for: original)
        XCTAssertEqual(targets.count, 2)
        let board = r.core.snapshot(at: r.now)
        let before = r.sent.count
        var reader = CrewTitles(codexHome: root.path, home: root.path)
        func poll() -> CrewSnapshot {
            r.core.crewNames.matches = reader.read(targets)
            return r.core.crew(at: r.now)
        }
        func record(_ id: String, _ title: String) -> String {
            "{\"id\":\"\(id)\",\"thread_name\":\"\(title)\"}\n"
        }
        let firstName = record(first, "Shipping")
        try Data(firstName.utf8).write(to: index)
        XCTAssertEqual(poll(), original)
        let update = firstName + record(first, "Checkout") + record(second, "Payment") + "{"
        try Data(update.utf8).write(to: index, options: .atomic)
        let changed = poll()
        let row = try XCTUnwrap(changed.rows.first { $0.id == waiting.id })
        XCTAssertEqual(row.title, "Checkout")
        XCTAssertEqual(row.shortName, "Checkout")
        XCTAssertEqual(row.request, waiting.request)
        XCTAssertEqual(row.requestedAt, waiting.requestedAt)
        XCTAssertEqual(row.checkInAt, waiting.checkInAt)
        XCTAssertEqual(changed.rows.last, original.rows.last)
        XCTAssertEqual(r.core.sessionList(at: r.now).first?.name, "Checkout")
        XCTAssertEqual(r.core.snapshot(at: r.now), board)
        XCTAssertEqual(before, r.sent.count)
        XCTAssertEqual(poll(), changed)
        try FileManager.default.removeItem(at: index)
        XCTAssertEqual(poll(), changed)
        XCTAssertTrue(r.core.renameDesk(row.id, to: "Mine", at: r.now))
        try Data(record(first, "Delivery").utf8).write(to: index)
        XCTAssertEqual(poll().rows.first?.title, "Delivery")
        XCTAssertEqual(poll().rows.first?.shortName, "Mine")
        XCTAssertTrue(r.core.renameDesk(row.id, to: nil, at: r.now))
        XCTAssertEqual(poll().rows.first?.shortName, "Delivery")
        var newer = r.event(.activity, .codex, session: first, tool: "Read")
        newer.data["name"] = "Newer"
        r.send(newer)
        let latest = r.core.crew(at: r.now)
        r.core.crewNames.matches = reader.read(r.core.titleTargets(for: latest))
        XCTAssertEqual(r.core.crew(at: r.now).rows.first { $0.id == row.id }?.title, "Newer")
    }

    func testClaudeRecordMustBelongToTheSelectedSession() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folder = root.appendingPathComponent("Library/Application Support/Claude/claude-code-sessions/a/b")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let id = "local_" + first
        let r = CoreRig()
        r.send(.turnStart, .claude, session: first, app: HostApp.claude, appSession: id)
        let targets = r.core.titleTargets(for: r.core.crew(at: r.now))
        XCTAssertEqual(targets.count, 1)
        var reader = CrewTitles(codexHome: root.path, home: root.path)
        for thread in [second, first, second] {
            let data = try JSONSerialization.data(withJSONObject: ["sessionId": id, "cliSessionId": thread, "title": "Invoice"])
            try data.write(to: folder.appendingPathComponent(id + ".json"))
            let found = reader.read(targets)
            XCTAssertEqual(found.values.first?.title, thread == first ? "Invoice" : nil)
        }
    }

    func testTitleFingerprintSurvivesRestartAndOnlyTheCompactNameIsStored() throws {
        let storage = try KeyValueStore(directory: nil)
        let title = "Review Orbit checkout and billing"
        let r = CoreRig()
        start(r, first, title)
        _ = r.core.crew(at: r.now)
        r.core.crewNames.suggest("Prices", for: SessionFold.key(.codex, first))
        try r.core.crewNames.save(storage)
        let data = try XCTUnwrap(storage.string("crew.names.v1"))
        XCTAssertFalse(data.contains(title))
        XCTAssertFalse(data.contains(first))
        for (source, expected) in [(title, "Prices"), ("Payments", "Payments")] {
            let next = CoreRig()
            next.core.crewNames.load(storage)
            start(next, first, source)
            XCTAssertEqual(next.core.crew(at: next.now).rows.first?.shortName, expected)
        }
    }

    func testChangingTitleDoesNotRenameAnUnchangedNeighbour() throws {
        let r = CoreRig()
        start(r, first, "Shipping")
        start(r, second, "Payment")
        let original = r.core.crew(at: r.now)
        var event = r.event(.activity, .codex, session: first, tool: "Read")
        event.data["name"] = "Payment"
        r.send(event)
        let after = r.core.crew(at: r.now)
        XCTAssertEqual(after.rows.last?.shortName, original.rows.last?.shortName)
        XCTAssertEqual(after.rows.first?.shortName, "Payment 2")
    }

    func testLegacyCacheRebuildsStaleAutomaticLabelsButPreservesManual() throws {
        let r = CoreRig()
        start(r, first, "Checkout")
        start(r, second, "Delivery")
        let row = try XCTUnwrap(r.core.crew(at: r.now).rows.last)
        XCTAssertTrue(r.core.renameDesk(row.id, to: "Mine", at: r.now))
        let store = try KeyValueStore(directory: nil)
        try r.core.crewNames.save(store)
        let raw = try XCTUnwrap(store.string("crew.names.v1"))
        var records = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [[String: Any]])
        for i in records.indices {
            var entry = try XCTUnwrap(records[i]["entry"] as? [String: Any])
            entry.removeValue(forKey: "titleID")
            records[i]["entry"] = entry
        }
        let data = try JSONSerialization.data(withJSONObject: records)
        try store.set(["crew.names.v1": String(decoding: data, as: UTF8.self)])
        let next = CoreRig()
        next.core.crewNames.load(store)
        start(next, first, "Shipping")
        start(next, second, "Billing")
        XCTAssertEqual(next.core.crew(at: next.now).rows.map(\.shortName), ["Shipping", "Mine"])
    }

    func testRuntimePublishesARenameOnItsOwnTick() throws {
        let root = URL(fileURLWithPath: "/tmp/boop-title-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: root) }
        try Runtime.setUp(stateDir: root, name: "Pip")
        let index = root.appendingPathComponent("session_index.jsonl")
        let transport = FakeTransport()
        transport.name = "simulator"
        let steering = try Steering(directory: CharacterPack.active.directory.appendingPathComponent("steering"))
        var options = Runtime.Options(stateDir: root, socketPath: root.appendingPathComponent("boop.sock").path,
                                      link: transport, steering: steering)
        options.alone = true
        options.readJevKey = { _ in nil }
        let runtime = try Runtime(options)
        try runtime.start()
        defer { runtime.stop() }
        transport.onConnection?(true)
        eventually("simulator connected") { runtime.home.sync { runtime.link.hello != nil } }
        let names = Lines()
        let thread = first
        try Data("{\"id\":\"\(thread)\",\"thread_name\":\"Shipping\"}\n".utf8).write(to: index)
        runtime.home.sync {
            runtime.crewTitleReader = CrewTitles(codexHome: root.path, home: root.path)
            runtime.onCrew = { desks, _ in
                if let row = desks.rows.first { names.add(row.shortName) }
            }
            runtime.hook(HookLine(agent: "codex", hook: "UserPromptSubmit", session: thread, cwd: "/tmp/boop-title",
                                  name: "Shipping", app: HostApp.codex, ts: options.wallClock()), received: options.clock())
            runtime.tick()
        }
        eventually("initial desk") { names.all.last == "Shipping" && runtime.home.sync { !runtime.crewTitlesPending } }
        let before = runtime.home.sync { runtime.lastCrew?.rows.first?.id }
        try Data("{\"id\":\"\(thread)\",\"thread_name\":\"Tax report\"}\n".utf8).write(to: index, options: .atomic)
        eventually("rename without another hook") { names.all.last == "Tax report" }
        XCTAssertEqual(before, runtime.home.sync { runtime.lastCrew?.rows.first?.id })
    }
}
