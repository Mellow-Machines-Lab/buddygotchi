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
        let missing = try XCTUnwrap(hint("Wrong"))
        XCTAssertTrue(rig.pipeline.card(missing, process: process, at: rig.now).recorded.isEmpty)
        let stale = try XCTUnwrap(hint("Stale", thread: UUID().uuidString))
        XCTAssertTrue(rig.pipeline.card(stale, process: process, at: rig.now).recorded.isEmpty)
        let malformed = try hint("Broken", thread: "bad")
        XCTAssertNil(malformed)
        let right = try XCTUnwrap(hint("Freight", thread: second))
        let step = rig.pipeline.card(right, process: process, at: rig.now)
        XCTAssertEqual(step.recorded.first?.data["session"]?.string, second)
        XCTAssertFalse(step.recorded.contains { $0.data["short_name"] != nil })
        // The Mac's stack calls it by that name, and only it.
        let topics = rig.core.sessionList(at: rig.now).map(\.topic)
        XCTAssertEqual(topics.compactMap { $0 }, ["Freight"])
        XCTAssertEqual(topics.count, 2)
    }

    func testCodexDesktopWithoutThreadMetadataStillRoutesWhenAlone() throws {
        for host in [HostApp.codex, nil] {
            let rig = CoreRig()
            start(rig, first, "Checkout", app: host)
            let missing = try XCTUnwrap(hint("Wrong"))
            let step = rig.pipeline.card(missing, process: process, at: rig.now)
            XCTAssertEqual(step.recorded.first?.data["session"]?.string, first)
        }
    }

    func testRecoveryNeverClaimsAStatusOrATitleRead() throws {
        let r = CoreRig()
        let recovered = CodexLiveTurn(thread: first, turn: "t", start: r.now - 600, last: r.now, tool: nil, toolAt: nil)
        r.core.displayCodex([recovered], at: r.now)
        r.wait(100)
        let card = try XCTUnwrap(hint("Wrong", thread: first))
        XCTAssertTrue(r.pipeline.card(card, process: process, at: r.now).recorded.isEmpty)
        XCTAssertTrue(r.core.titleTargets(for: r.core.crew(at: r.now)).isEmpty)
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
        let targets = r.core.titleTargets(for: original)
        XCTAssertEqual(targets.count, 2)
        let board = r.core.snapshot(at: r.now)
        let before = r.sent.count
        var reader = CrewTitles(codexHome: root.path, home: root.path)
        func poll() -> [String?] {
            r.core.crewNames.matches = reader.read(targets)
            XCTAssertEqual(r.core.crew(at: r.now), original, "a title never moves a row")
            return r.core.sessionList(at: r.now).map(\.name)
        }
        func record(_ id: String, _ title: String) -> String {
            "{\"id\":\"\(id)\",\"thread_name\":\"\(title)\"}\n"
        }
        let firstName = record(first, "Shipping")
        try Data(firstName.utf8).write(to: index)
        XCTAssertEqual(poll(), ["Shipping", "Payment"])
        let update = firstName + record(first, "Checkout") + record(second, "Payment") + "{"
        try Data(update.utf8).write(to: index, options: .atomic)
        XCTAssertEqual(poll(), ["Checkout", "Payment"])
        XCTAssertEqual(r.core.snapshot(at: r.now), board)
        XCTAssertEqual(before, r.sent.count)
        try FileManager.default.removeItem(at: index)
        XCTAssertEqual(poll(), ["Checkout", "Payment"])
        try Data(record(first, "Delivery").utf8).write(to: index)
        XCTAssertEqual(poll().first, "Delivery")
        var newer = r.event(.activity, .codex, session: first, tool: "Read")
        newer.data["name"] = "Newer"
        r.send(newer)
        r.core.crewNames.matches = reader.read(r.core.titleTargets(for: r.core.crew(at: r.now)))
        XCTAssertEqual(r.core.sessionList(at: r.now).first?.name, "Newer")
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
        options.brain = { nil }
        let runtime = try Runtime(options)
        try runtime.start()
        defer { runtime.stop() }
        transport.onConnection?(true)
        eventually("simulator connected") { runtime.home.sync { runtime.link.hello != nil } }
        let thread = first
        try Data("{\"id\":\"\(thread)\",\"thread_name\":\"Shipping\"}\n".utf8).write(to: index)
        func name() -> String? { runtime.home.sync { runtime.core.sessionList(at: options.clock()).first?.name } }
        runtime.home.sync {
            runtime.crewTitleReader = CrewTitles(codexHome: root.path, home: root.path)
            runtime.hook(HookLine(agent: "codex", hook: "UserPromptSubmit", session: thread, cwd: "/tmp/boop-title",
                                  name: "Shipping", app: HostApp.codex, ts: options.wallClock()), received: options.clock())
            runtime.tick()
        }
        eventually("initial desk") { name() == "Shipping" && runtime.home.sync { !runtime.crewTitlesPending } }
        let before = runtime.home.sync { runtime.lastCrew?.rows.first?.id }
        try Data("{\"id\":\"\(thread)\",\"thread_name\":\"Tax report\"}\n".utf8).write(to: index, options: .atomic)
        eventually("rename without another hook") { name() == "Tax report" }
        XCTAssertEqual(before, runtime.home.sync { runtime.lastCrew?.rows.first?.id })
    }

    /// A click on an agent on the Mac brings it to the front, and the
    /// marker with it, on the board as in the window.
    func testAClickOnTheMacBringsAnAgentToTheFront() throws {
        let root = URL(fileURLWithPath: "/tmp/boop-follow-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: root) }
        try Runtime.setUp(stateDir: root, name: "Pip")
        let transport = FakeTransport()
        let steering = try Steering(directory: CharacterPack.active.directory.appendingPathComponent("steering"))
        var options = Runtime.Options(stateDir: root, socketPath: root.appendingPathComponent("boop.sock").path,
                                      link: transport, steering: steering)
        options.brain = { nil }
        let runtime = try Runtime(options)
        let seen = Seen()
        runtime.onChange = { seen.status = $0 }
        try runtime.start()
        defer { runtime.stop() }
        runtime.home.sync {
            for id in ["a", "b"] {
                runtime.hook(HookLine(agent: "claude", hook: "UserPromptSubmit", session: id, cwd: "/tmp/\(id)", ts: options.wallClock()),
                             received: options.clock())
            }
            runtime.status()
        }
        /// The number of the agent in front.
        func front() -> Int? { runtime.home.sync { runtime.core.watched(at: options.clock()).flatMap { runtime.core.rows[$0] } } }
        eventually("two agents, one in front") { seen.status?.sessions.count == 2 && seen.status?.followed != nil }
        let other = try XCTUnwrap(seen.status?.sessions.first { $0.key != seen.status?.followed?.key })
        runtime.follow(try XCTUnwrap(other.thread))
        eventually("the other in front") { front() == other.number && seen.status?.followed?.key == other.key }
        runtime.follow(ThreadRef(agent: "claude", session: "gone"))
        XCTAssertEqual(front(), other.number, "one that has gone changes nothing")
    }

    private final class Seen: @unchecked Sendable {
        private let lock = NSLock()
        private var last: Runtime.Status?
        var status: Runtime.Status? {
            get { lock.withLock { last } }
            set { lock.withLock { last = newValue } }
        }
    }
}
