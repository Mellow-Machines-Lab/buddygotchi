import Foundation
import SQLite3

/// Display evidence only. No names, messages, commands, results or permissions.
struct CodexLiveTurn: Sendable {
    let thread: String
    let turn: String
    let start: Int64
    let last: Int64
    let tool: String?
    let toolAt: Int64?

    static let quietMs: Int64 = 120_000
    func fresh(at now: Int64) -> Bool {
        start > 0 && start <= last && last >= now - Self.quietMs && last <= now + 2000
    }
}

/// Optional recovery for local Codex Desktop threads already running when hooks
/// came online. Only the utility queue touches the rollout cursors. The caller
/// owns the opt-in and allows only one outstanding poll.
final class CodexDesktopActivity: @unchecked Sendable {
    struct Sample: Sendable {
        var live: [CodexLiveTurn] = []
        var ended: [String: Int64] = [:]
    }

    private let root: URL
    private let enabled: @Sendable () -> Bool
    private let queue = DispatchQueue(label: "boop.desktop.activity", qos: .utility)
    private let tail = CodexTurnTail()

    init(root: URL, enabled: @escaping @Sendable () -> Bool = { true }) {
        self.root = root
        self.enabled = enabled
    }

    func poll(at wall: Int64, partial: [String], deliver: @escaping @Sendable (Sample) -> Void) {
        queue.async { [self] in
            guard enabled() else {
                tail.beginPoll(recent: [])
                return deliver(Sample())
            }
            deliver(read(at: wall, partial: partial))
        }
    }

    private func read(at wall: Int64, partial: [String]) -> Sample {
        var result = Sample()
        guard let state = Database(root.appendingPathComponent("state_5.sqlite")),
              let recent = state.rows("""
                SELECT id, rollout_path, updated_at_ms FROM threads INDEXED BY idx_threads_updated_at_ms
                WHERE updated_at_ms BETWEEN ? AND ? AND archived=0 AND source='vscode' AND originator='Codex Desktop'
                ORDER BY updated_at_ms DESC LIMIT 12
                """, [String(wall - CodexLiveTurn.quietMs), String(wall + 2000)]) else { return result }

        // A helper may report tool hooks under its parent ID without a parent
        // stop. Check that ID for an end even if it aged out before launch.
        let ids = Set(recent.map { $0[0] })
        tail.beginPoll(recent: ids)
        let others = Set(partial).subtracting(ids).prefix(12)
        guard !recent.isEmpty || !others.isEmpty,
              let history = Database(root.appendingPathComponent("thread_history_1.sqlite")) else { return result }
        let existing = others.compactMap {
            state.rows("""
                SELECT id, rollout_path, updated_at_ms FROM threads
                WHERE id=? AND archived=0 AND source='vscode' AND originator='Codex Desktop' LIMIT 1
                """, [$0])?.first
        }
        var seen = Set<String>()
        for row in recent + existing {
            let thread = row[0]
            guard UUID(uuidString: thread) != nil, seen.insert(thread).inserted,
                  let rows = history.rows("""
                    SELECT turn_id, status, started_at, completed_at FROM thread_turns
                    WHERE thread_id=? ORDER BY rollout_ordinal DESC LIMIT 1
                    """, [thread]) else { continue }

            if let latest = rows.first {
                guard UUID(uuidString: latest[0]) != nil, let seconds = Int64(latest[2]),
                      seconds > 0, seconds <= wall / 1000 + 2 else { continue }
                switch latest[1] {
                case "inProgress":
                    guard latest[3].isEmpty else { continue }
                    if let live = indexed(history, thread: thread, turn: latest[0], start: seconds * 1000),
                       live.fresh(at: wall) {
                        result.live.append(live)
                        continue
                    }
                case "completed", "interrupted", "failed":
                    guard let end = Int64(latest[3]), end >= seconds, end <= wall / 1000 + 2 else { continue }
                    // The history index stores whole seconds. Native events use milliseconds.
                    result.ended[thread] = end * 1000 + 999
                    guard let updated = Int64(row[2]), updated > end * 1000 + 999 else { continue }
                default: continue
                }
            }
            // Some resumed chats stop updating the history index. Only a recent
            // thread with an explicit start in its own rollout can fill that gap.
            guard ids.contains(thread),
                  let update = tail.read(root: root.appendingPathComponent("sessions"), path: row[1],
                                         thread: thread, now: wall) else { continue }
            if let end = update.ended { result.ended[thread] = max(end, result.ended[thread] ?? 0) }
            if let live = update.live, live.fresh(at: wall), live.start > (result.ended[thread] ?? 0) {
                result.live.append(live)
            }
        }
        return result
    }

    private func indexed(_ history: Database, thread: String, turn: String, start: Int64) -> CodexLiveTurn? {
        guard let rows = history.rows("""
            SELECT item_type, max(coalesce(completed_at_ms,0), coalesce(started_at_ms,0), coalesce(created_at_ms,0))
            FROM thread_items WHERE thread_id=? AND turn_id=? ORDER BY rollout_ordinal DESC LIMIT 48
            """, [thread, turn]) else { return nil }
        let last = max(start, rows.compactMap { Int64($0[1]) }.max() ?? 0)
        let tool = rows.first {
            ["commandExecution", "fileChange", "mcpToolCall", "webSearch", "subAgentActivity",
             "collabAgentToolCall", "imageView", "dynamicToolCall"].contains($0[0]) && (Int64($0[1]) ?? 0) >= start
        }
        return CodexLiveTurn(thread: thread, turn: turn, start: start, last: last,
                             tool: tool?[0], toolAt: tool.flatMap { Int64($0[1]) })
    }

    /// Only query known metadata columns. An absent or changed schema, a busy
    /// database or a query plan that would scan large tables yields no evidence.
    private final class Database {
        private let db: OpaquePointer

        init?(_ url: URL) {
            var handle: OpaquePointer?
            guard sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOFOLLOW, nil) == SQLITE_OK,
                  let handle else { sqlite3_close(handle); return nil }
            db = handle
            sqlite3_progress_handler(db, 50_000, { _ in 1 }, nil)
        }

        deinit { sqlite3_close(db) }

        func rows(_ query: String, _ args: [String]) -> [[String]]? {
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, query, -1, &statement, nil) == SQLITE_OK, let statement else { return nil }
            defer { sqlite3_finalize(statement) }
            for (i, value) in args.enumerated() {
                let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
                guard sqlite3_bind_text(statement, Int32(i + 1), value, -1, copy) == SQLITE_OK else { return nil }
            }
            var output: [[String]] = []
            while true {
                switch sqlite3_step(statement) {
                case SQLITE_ROW:
                    output.append((0..<sqlite3_column_count(statement)).map { i in
                        sqlite3_column_text(statement, i).map { String(cString: $0) } ?? ""
                    })
                case SQLITE_DONE: return output
                default: return nil
                }
            }
        }
    }
}
