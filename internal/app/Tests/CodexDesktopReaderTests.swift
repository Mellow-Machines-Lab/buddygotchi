import Darwin
import Foundation
import SQLite3
import XCTest
@testable import BoopKit

/// A private fixture with only the metadata columns the reader needs. No
/// installed client, command execution, network, or real chat files.
final class CodexDesktopReaderTests: XCTestCase {
    private let now: Int64 = 1_700_000_000_000
    private let thread = UUID().uuidString
    private let turn = UUID().uuidString
    private var root: URL!
    private var reader: CodexDesktopActivity!
    private var state: URL { root.appendingPathComponent("state_5.sqlite") }
    private var history: URL { root.appendingPathComponent("thread_history_1.sqlite") }
    private var sessions: URL { root.appendingPathComponent("sessions/2020/01/02") }

    override func setUpWithError() throws {
        // Foundation can shorten /private/var to /var, a symlink rejected
        // by SQLITE_OPEN_NOFOLLOW and the rollout reader's O_NOFOLLOW_ANY.
        let resolved = try XCTUnwrap(realpath(FileManager.default.temporaryDirectory.path, nil))
        defer { free(resolved) }
        root = URL(fileURLWithPath: String(cString: resolved), isDirectory: true)
            .appendingPathComponent("desktop-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
        reader = CodexDesktopActivity(root: root)
        try sql(state, """
            CREATE TABLE threads(id TEXT PRIMARY KEY, source TEXT, originator TEXT, archived INTEGER,
                                 updated_at_ms INTEGER, rollout_path TEXT);
            CREATE INDEX idx_threads_updated_at_ms ON threads(updated_at_ms);
            """)
        try sql(history, """
            CREATE TABLE thread_turns(thread_id TEXT, turn_id TEXT, rollout_ordinal INTEGER, status TEXT,
                                      started_at INTEGER, completed_at INTEGER);
            CREATE TABLE thread_items(thread_id TEXT, turn_id TEXT, rollout_ordinal INTEGER, item_type TEXT,
                                      created_at_ms INTEGER, started_at_ms INTEGER, completed_at_ms INTEGER);
            """)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: root) }

    private func sql(_ url: URL, _ statement: String) throws {
        var handle: OpaquePointer?
        defer { sqlite3_close(handle) }
        XCTAssertEqual(sqlite3_open(url.path, &handle), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(handle, statement, nil, nil, nil), SQLITE_OK)
    }

    private func chat(_ id: String, source: String = "vscode", origin: String = "Codex Desktop",
                      archived: Bool = false, age: Int64 = 0, file: URL? = nil) throws {
        let path = (file?.path ?? "").replacingOccurrences(of: "'", with: "''")
        try sql(state, "INSERT INTO threads VALUES ('\(id)', '\(source)', '\(origin)', \(archived ? 1 : 0), \(now - age), '\(path)')")
    }

    private func record(_ id: String, _ status: String, age: Int64 = 20, ordinal: Int = 1) throws {
        let end = status == "inProgress" ? "NULL" : String(now / 1000 - age + 1)
        try sql(history, """
            INSERT INTO thread_turns VALUES ('\(id)', '\(turn)', \(ordinal), '\(status)', \(now / 1000 - age), \(end))
            """)
    }

    private func sample(at time: Int64? = nil, partial: [String] = []) async -> CodexDesktopActivity.Sample {
        await withCheckedContinuation { continuation in
            reader.poll(at: time ?? now, partial: partial) { continuation.resume(returning: $0) }
        }
    }

    func testRunningBeforeLaunchOnlyCountsOnceAndOnlyUsesTheCurrentTurn() async throws {
        try chat(thread)
        try record(thread, "inProgress", age: 600)
        try sql(history, """
            INSERT INTO thread_items VALUES ('\(thread)', '\(turn)', 1, 'commandExecution', 0, 0, \(now - 1000));
            INSERT INTO thread_items VALUES ('\(thread)', '\(turn)', 2, 'reasoning', \(now), NULL, NULL);
            INSERT INTO thread_items VALUES ('\(thread)', '\(UUID().uuidString)', 3, 'fileChange', \(now), NULL, NULL);
            """)
        for _ in 0..<2 {
            let result = await sample(partial: [thread, thread])
            XCTAssertEqual(result.live.map(\.thread), [thread])
            let active = try XCTUnwrap(result.live.first)
            XCTAssertEqual(active.turn, turn)
            XCTAssertEqual(active.start, now - 600_000)
            XCTAssertEqual(active.last, now)
            XCTAssertEqual(active.tool, "commandExecution")
            XCTAssertEqual(active.toolAt, now - 1000)
        }
        try record(thread, "completed", ordinal: 2)
        let done = await sample()
        XCTAssertTrue(done.live.isEmpty)
        XCTAssertNotNil(done.ended[thread])
    }

    func testOnlyRecentLocalDesktopActivityCanRecover() async throws {
        let cli = UUID().uuidString, helper = UUID().uuidString, archived = UUID().uuidString
        let stale = UUID().uuidString, future = UUID().uuidString
        try chat(thread)
        try chat(cli, source: "cli")
        try chat(helper, origin: "helper")
        try chat(archived, archived: true)
        try chat(stale)
        try chat(future)
        for id in [thread, cli, helper, archived] { try record(id, "inProgress") }
        try record(stale, "inProgress", age: 121)
        try record(future, "inProgress", age: -20)
        let result = await sample(partial: [cli, helper, archived])
        XCTAssertEqual(result.live.map(\.thread), [thread])
        XCTAssertNil(result.live.first?.tool)
        let expired = await sample(at: now + 121_000)
        XCTAssertTrue(expired.live.isEmpty)
    }

    func testToolOnlyParentCanEndEvenAfterFallingOutOfTheRecentList() async throws {
        for status in ["completed", "interrupted", "failed"] {
            let id = UUID().uuidString
            try chat(id, age: 300_000)
            try record(id, status, age: 301)
            let result = await sample(partial: [id, id])
            XCTAssertTrue(result.live.isEmpty)
            XCTAssertEqual(result.ended, [id: now - 300_000 + 999])
        }
    }

    func testDisabledOrMissingIndexGivesNoEvidence() async throws {
        try chat(thread)
        try record(thread, "inProgress")
        reader = CodexDesktopActivity(root: root, enabled: { false })
        let off = await sample()
        XCTAssertTrue(off.live.isEmpty)
        reader = CodexDesktopActivity(root: root)
        try FileManager.default.removeItem(at: history)
        let missing = await sample()
        XCTAssertTrue(missing.live.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: history.path))
    }

    private func event(_ fields: String, age: Int64 = 0) -> String {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let stamp = iso.string(from: Date(timeIntervalSince1970: Double(now - age) / 1000))
        return #"{"timestamp":"\#(stamp)","ordinal":1,"type":"event_msg","payload":{\#(fields)}}"# + "\n"
    }

    private func start(_ id: String, age: Int64 = 10_000) -> String {
        event(#""type":"task_started","turn_attribution":{"turn_id":"\#(id)"},"turn_id":"\#(id)""#, age: age)
    }

    private func item(_ id: String, in chat: String, kind: String = "McpToolCall") -> String {
        event(#""type":"item_completed","thread_id":"\#(chat)","turn_id":"\#(id)","item":{"type":"\#(kind)"}"#)
    }

    private func stop(_ id: String, aborted: Bool = false) -> String {
        let kind = aborted ? "turn_aborted" : "task_complete"
        return event(#""type":"\#(kind)","root_turn_id":"\#(id)","turn_id":"\#(id)""#)
    }

    private func append(_ text: String, to url: URL) throws {
        let file = try FileHandle(forWritingTo: url)
        defer { try? file.close() }
        try file.seekToEnd()
        try file.write(contentsOf: Data(text.utf8))
    }

    func testResumedRolloutWithStalledIndexKeepsOneExactTurnAndHandlesPartialWrites() async throws {
        let url = sessions.appendingPathComponent("rollout-old-\(thread)_\(UUID().uuidString).jsonl")
        try chat(thread, file: url)
        try record(thread, "interrupted", age: 86_400)
        let current = UUID().uuidString
        try (start(current) + item(current, in: thread) + item(turn, in: thread, kind: "FileChange")
             + item(current, in: UUID().uuidString, kind: "FileChange") + stop(turn))
            .write(to: url, atomically: true, encoding: .utf8)
        let live = await sample()
        XCTAssertEqual(live.live.map(\.turn), [current])
        XCTAssertEqual(live.live.first?.tool, "mcpToolCall")
        try append(String(stop(current).dropLast()), to: url)
        let partial = await sample()
        XCTAssertEqual(partial.live.map(\.turn), [current])
        try append("\n" + item(current, in: thread), to: url)
        let ended = await sample()
        XCTAssertTrue(ended.live.isEmpty)
        XCTAssertEqual(ended.ended[thread], now)
    }

    func testRolloutNeedsAStartAndFreshEvidenceAndStopsOnInterrupt() async throws {
        let url = sessions.appendingPathComponent("rollout-old-\(thread).jsonl")
        try chat(thread, file: url)
        try item(turn, in: thread).write(to: url, atomically: true, encoding: .utf8)
        let orphan = await sample()
        XCTAssertTrue(orphan.live.isEmpty)
        try append(start(turn, age: 121_000), to: url)
        let stale = await sample()
        XCTAssertTrue(stale.live.isEmpty)
        try append(item(turn, in: thread, kind: "CommandExecution"), to: url)
        let resumed = await sample()
        XCTAssertEqual(resumed.live.first?.tool, "commandExecution")
        try append(stop(turn, aborted: true), to: url)
        let ended = await sample()
        XCTAssertTrue(ended.live.isEmpty)
        XCTAssertEqual(ended.ended[thread], now)
    }

    func testIgnoresUnownedOrRedirectedRollouts() async throws {
        let outside = root.appendingPathComponent("rollout-wrong-\(thread).jsonl")
        try start(turn).write(to: outside, atomically: true, encoding: .utf8)
        try chat(thread, file: outside)
        let other = UUID().uuidString
        let link = sessions.appendingPathComponent("rollout-old-\(other).jsonl")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)
        try chat(other, file: link)
        let result = await sample()
        XCTAssertTrue(result.live.isEmpty)
    }
}
