import Foundation

/// Codex, kept open: `codex app-server`, JSON-RPC in lines. One thread,
/// read-only, never asking for approval, kept nowhere, with its apps,
/// plugins and hooks off and every MCP server of yours turned off for it,
/// so it has nothing to call and Boop never hears it as an agent at work.
public final class CodexWriter: WriterSession, @unchecked Sendable {
    public let id: String
    let executables: [String], seed: String, folder: URL, model: String
    private let waiter = AnswerWaiter()
    private let lock = NSLock()
    private var process: LineProcess?
    private var thread: String?
    private var dead = false
    private var said = ""
    private var nextID = 10
    /// How many copies of Codex turned out too old: the next start passes them over.
    private var passed = 0
    /// Which start is the current one: an older process ending changes nothing.
    private var round = 0
    /// The setup calls' answers, by request id.
    private var replies: [Int: CheckedContinuation<[String: Any]?, Never>] = [:]

    public var turns: Int { waiter.turns }

    public init(executables: [String], seed: String, folder: URL, model: String = WriterTool.codex.model) {
        self.executables = executables
        self.seed = seed
        self.folder = folder
        self.model = model
        id = "codex:\(model)"
    }

    private func took(_ line: String, round mine: Int) {
        guard lock.withLock({ round == mine }),
              let o = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any] else { return }
        if let rid = o["id"] as? Int, o["method"] == nil {
            let waiting = lock.withLock { replies.removeValue(forKey: rid) }
            waiting?.resume(returning: o)
            return
        }
        let params = o["params"] as? [String: Any] ?? [:]
        switch o["method"] as? String {
        case "item/agentMessage/delta":
            if let delta = params["delta"] as? String { lock.withLock { said += delta } }
        case "item/completed":
            // The whole message, in case no delta came.
            if let item = params["item"] as? [String: Any], (item["type"] as? String)?.lowercased() == "agentmessage",
               let text = item["text"] as? String, !text.isEmpty { lock.withLock { said = text } }
        case "turn/completed":
            let text = lock.withLock { defer { said = "" }; return said }
            let turn = params["turn"] as? [String: Any]
            let failed = (turn?["status"] as? String).map { $0 == "failed" } ?? false
            let why = ((turn?["error"] as? [String: Any])?["message"] as? String) ?? ""
            if failed || text.isEmpty {
                waiter.finish(.failure(why.isEmpty ? .failed("no words came") : WriterTrouble.error(why)))
            } else {
                waiter.finish(.success(text))
            }
        case "error":
            let why = ((params["error"] as? [String: Any])?["message"] as? String) ?? ""
            if let trouble = WriterTrouble.read(why) { lock.withLock { said = "" }; waiter.finish(.failure(trouble)) }
        default: break
        }
    }

    private func call(_ p: LineProcess, _ method: String, _ params: [String: Any], within seconds: TimeInterval) async -> [String: Any]? {
        let rid = lock.withLock { nextID += 1; return nextID }
        return await withCheckedContinuation { (c: CheckedContinuation<[String: Any]?, Never>) in
            lock.withLock { replies[rid] = c }
            guard p.send(["id": rid, "method": method, "params": params]) else {
                lock.withLock { replies.removeValue(forKey: rid) }?.resume(returning: nil)
                return
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + max(0, seconds)) { [weak self] in
                self?.lock.withLock { self?.replies.removeValue(forKey: rid) }?.resume(returning: nil)
            }
        }
    }

    /// A started thread on the first copy of Codex that takes it, `by`
    /// then: a start that hangs is late, not too old.
    private func start(by end: Date) async -> Result<(LineProcess, String), WriterError> {
        var last = WriterError.notFound
        for executable in executables.dropFirst(lock.withLock { passed }) {
            guard end.timeIntervalSinceNow > 0 else { return .failure(.late) }
            let mine = lock.withLock { round += 1; return round }
            guard let p = LineProcess(executable: executable, arguments: Self.arguments, folder: folder,
                                      onLine: { [weak self] in self?.took($0, round: mine) },
                                      onExit: { [weak self] in self?.ended(round: mine) }) else { continue }
            guard await call(p, "initialize", ["clientInfo": ["name": "boop", "title": "Boop", "version": "1"]],
                             within: end.timeIntervalSinceNow) != nil else {
                last = p.neverRan ? .cantStart : end.timeIntervalSinceNow <= 0 ? .late : .tooOld
                p.stop()
                continue
            }
            p.send(["method": "initialized", "params": [String: Any]()])
            // Your own MCP servers, each turned off for this thread alone.
            let listed = await call(p, "mcpServerStatus/list", [:], within: min(5, end.timeIntervalSinceNow))
            let servers = ((listed?["result"] as? [String: Any])?["data"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
            let off = Dictionary(uniqueKeysWithValues: servers.map { ($0, ["enabled": false]) })
            let started = await call(p, "thread/start", ["cwd": folder.path, "baseInstructions": seed, "sandbox": "read-only",
                                                         "approvalPolicy": "never", "ephemeral": true, "model": model,
                                                         "config": ["mcp_servers": off]], within: end.timeIntervalSinceNow)
            if let id = ((started?["result"] as? [String: Any])?["thread"] as? [String: Any])?["id"] as? String {
                return .success((p, id))
            }
            let why = ((started?["error"] as? [String: Any])?["message"] as? String) ?? ""
            last = started != nil ? WriterTrouble.error(why) : end.timeIntervalSinceNow <= 0 ? .late : .tooOld
            p.stop()
        }
        return .failure(last)
    }

    static let arguments = ["app-server", "-c", "features.apps=false", "-c", "features.plugins=false", "-c", "features.hooks=false"]

    private func ended(round mine: Int) {
        guard lock.withLock({ round == mine }) else { return }
        let waiting = lock.withLock { () -> [CheckedContinuation<[String: Any]?, Never>] in
            defer { replies = [:] }
            process = nil
            thread = nil
            return Array(replies.values)
        }
        waiting.forEach { $0.resume(returning: nil) }
        waiter.ended()
    }

    public func ask(_ text: String, within seconds: TimeInterval) async -> Result<String, WriterError> {
        let end = Date(timeIntervalSinceNow: seconds)
        var live = lock.withLock { process.flatMap { p in thread.map { (p, $0) } } }
        if live == nil {
            guard !lock.withLock({ dead }) else { return .failure(.failed("the tool is closed")) }
            switch await start(by: end) {
            case .failure(let error): return .failure(error)
            case .success(let made):
                lock.withLock { process = made.0; thread = made.1 }
                live = made
            }
        }
        guard let (p, thread) = live else { return .failure(.failed("the tool didn't start")) }
        let rid = lock.withLock { nextID += 1; return nextID }
        let result = await waiter.wait(max(0, end.timeIntervalSinceNow)) {
            p.send(["id": rid, "method": "turn/start",
                    "params": ["threadId": thread, "input": [["type": "text", "text": text]], "effort": "low"]])
        }
        // This copy starts a thread but can't run the model: the next copy may.
        if case .failure(.tooOld) = result, lock.withLock({ passed + 1 < executables.count }) {
            lock.withLock { passed += 1; round += 1; process = nil; self.thread = nil }
            p.stop()
            return await ask(text, within: end.timeIntervalSinceNow)
        }
        return result
    }

    public func close() {
        let p = lock.withLock { () -> LineProcess? in
            dead = true
            defer { process = nil; thread = nil }
            return process
        }
        p?.stop()
    }
}
