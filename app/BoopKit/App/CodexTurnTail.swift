import Darwin
import Foundation

/// One serial reader per observer. Follow only a known rollout, never search for chats.
/// Missing or stale lifecycle evidence means unknown. A tool or file write cannot start a turn.
final class CodexTurnTail {
    struct Update {
        var live: CodexLiveTurn? = nil
        var ended: Int64? = nil
    }

    private struct Cursor {
        let file: URL
        let inode: ino_t
        let device: dev_t
        var offset: Int64 = 0
        var seenSize: Int64 = 0
        var update = Update()
    }
    private var cursors: [String: Cursor] = [:]
    private let limit: Int64 = 12 * 1024 * 1024
    private var budget: Int64 = 0
    private let iso = ISO8601DateFormatter()

    init() { iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds] }

    // Keep only cursors for the recent Desktop IDs. A fresh reader may need
    // several polls to catch up, but never reads 12 MiB per chat per tick.
    func beginPoll(recent: Set<String>) {
        cursors = cursors.filter { recent.contains($0.key) }
        budget = limit
    }

    func read(root: URL, path: String, thread: String, now: Int64) -> Update? {
        guard root.isFileURL, path.hasPrefix("/"), !path.utf8.contains(0),
              UUID(uuidString: thread) != nil else { return nil }
        // Keep the literal path for O_NOFOLLOW_ANY. Standardizing the URL on
        // macOS can replace /private/var with the symlink /var.
        let candidate = URL(fileURLWithPath: path)
        let name = candidate.lastPathComponent
        guard path.hasPrefix(root.path + "/"), !path.split(separator: "/").contains(".."),
              name.hasPrefix("rollout-"), name.hasSuffix(".jsonl") else { return nil }
        // Resumed Desktop rollouts can append a second UUID to the owning thread's ID.
        let ids = name.dropLast(6).split(separator: "_", omittingEmptySubsequences: false)
        guard ids.first?.hasSuffix("-\(thread)") == true,
              ids.count == 1 || (ids.count == 2 && UUID(uuidString: String(ids[1])) != nil) else { return nil }
        let fd = open(path, O_RDONLY | O_NOFOLLOW_ANY | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_uid == getuid() else { return nil }
        let size = info.st_size
        var c = cursors.removeValue(forKey: thread)
        if c?.file != candidate || c?.inode != info.st_ino || c?.device != info.st_dev || (c?.seenSize ?? 0) > size {
            c = nil
        }
        var state = c ?? Cursor(file: candidate, inode: info.st_ino, device: info.st_dev)
        defer { cursors[thread] = state }
        if size > state.seenSize {
            guard min(size - state.offset, limit) <= budget else { return nil }
            if size - state.offset > limit {
                state.update = Update()
                state.offset = size - limit
            }
            budget -= size - state.offset
            // Read the preceding byte too. A bootstrap can start in the middle of an arbitrary line.
            let start = max(0, state.offset - 1)
            let count = Int(size - start)
            var data = Data(count: count)
            guard data.withUnsafeMutableBytes({ pread(fd, $0.baseAddress, count, start) }) == count else { return nil }
            // Leave the cursor before an unfinished line, but never re-read it until the file grows.
            state.seenSize = size
            data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
                guard let address = bytes.baseAddress else { return }
                var i = Int(state.offset - start)
                var skip = i > 0 && bytes[i - 1] != 10
                while i < count, let end = memchr(address + i, 10, count - i) {
                    let j = address.distance(to: end)
                    if !skip {
                        consume(bytes[i..<min(i + 512, j)], thread: thread, now: now, state: &state)
                    }
                    i = j + 1
                    skip = false
                    state.offset = start + Int64(i)
                }
            }
        }
        // Keep the matching start in memory for an item after a long pause.
        // The caller hides quiet turns until another real item arrives.
        return state.update
    }

    /// Only the anchored envelope and the first metadata keys are inspected.
    /// No line body, message, tool argument or result is decoded or retained.
    private func consume(_ bytes: Slice<UnsafeRawBufferPointer>, thread: String, now: Int64, state: inout Cursor) {
        var p = Prefix(bytes: bytes)
        guard p.take(#"{"timestamp":"#), let stamp = p.token() else { return }
        if p.take(#","ordinal":"#) {
            guard p.digits() else { return }
        }
        guard p.take(#","type":"event_msg","payload":{"type":"#), let event = p.token(),
              ["task_started", "task_complete", "turn_aborted", "item_completed"].contains(event) else { return }
        if event == "item_completed" {
            guard p.take(#","thread_id":"#), p.token() == thread else { return }
        } else if p.take(#","thread_id":"#), p.token() != thread { return }
        if p.take(#","root_turn_id":"#), !p.take("null"), p.token() == nil { state.update.live = nil; return }
        if event == "task_started", p.take(#","turn_attribution":{"#) {
            guard p.take(#""turn_id":"#) else { state.update.live = nil; return }
        } else if !p.take(#","turn_id":"#) {
            if event != "item_completed" { state.update.live = nil }
            return
        }
        guard let turn = p.token(), UUID(uuidString: turn) != nil else {
            if event != "item_completed" { state.update.live = nil }
            return
        }
        guard let date = iso.date(from: stamp) else { state.update.live = nil; return }
        let time = Int64((date.timeIntervalSince1970 * 1000).rounded())
        guard time <= now + 2000 else { state.update.live = nil; return }
        if event == "task_complete" || event == "turn_aborted" {
            guard let live = state.update.live, live.turn == turn, time >= live.last else { return }
            state.update = Update(ended: time)
            return
        }
        if event == "task_started" {
            guard time > (state.update.ended ?? 0), time >= (state.update.live?.last ?? 0),
                  state.update.live?.turn != turn else { return }
            state.update.live = CodexLiveTurn(thread: thread, turn: turn, start: time, last: time, tool: nil, toolAt: nil)
            return
        }
        guard let active = state.update.live, active.turn == turn, time >= active.last,
              p.take(#","item":{"type":"#), let kind = p.token() else { return }
        let tool: String?
        switch kind {
        case "CommandExecution": tool = "commandExecution"
        case "McpToolCall": tool = "mcpToolCall"
        case "WebSearch": tool = "webSearch"
        case "Extension" where p.take(#","kind":"web.search""#): tool = "webSearch"
        case "FileChange": tool = "fileChange"
        case "ImageView": tool = "imageView"
        case "DynamicToolCall": tool = "dynamicToolCall"
        case "CollabAgentToolCall", "SubAgentActivity": tool = "subAgentActivity"
        case "Reasoning", "AgentMessage", "UserMessage": tool = nil
        default: return
        }
        state.update.live = CodexLiveTurn(thread: thread, turn: turn, start: active.start, last: time,
                                    tool: tool ?? active.tool, toolAt: tool == nil ? active.toolAt : time)
    }

    private struct Prefix {
        var bytes: Slice<UnsafeRawBufferPointer>
        mutating func take(_ fixed: String) -> Bool {
            guard bytes.starts(with: fixed.utf8) else { return false }
            bytes = bytes.dropFirst(fixed.utf8.count)
            return true
        }
        mutating func digits() -> Bool {
            let n = bytes.prefix(20).prefix { (48...57).contains($0) }.count
            bytes = bytes.dropFirst(n)
            return n > 0
        }
        mutating func token() -> String? {
            guard bytes.first == 34, let end = bytes.dropFirst().prefix(65).firstIndex(of: 34) else { return nil }
            let value = bytes[(bytes.startIndex+1)..<end]
            bytes = bytes[(end+1)...]
            return String(decoding: value, as: UTF8.self)
        }
    }
}
