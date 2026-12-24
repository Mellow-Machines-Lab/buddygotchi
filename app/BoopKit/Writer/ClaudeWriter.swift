import Foundation

/// Claude Code, kept open: `claude -p` reading and writing JSON lines. No
/// setting sources (so none of your hooks, memory or instructions load), no
/// MCP servers, no tools, and no session kept on disk.
public final class ClaudeWriter: WriterSession, @unchecked Sendable {
    public let id: String
    let executable: String, seed: String, folder: URL
    private let waiter = AnswerWaiter()
    private let lock = NSLock()
    private var process: LineProcess?
    private var dead = false

    public var turns: Int { waiter.turns }

    public init(executable: String, seed: String, folder: URL, model: String = WriterTool.claude.model) {
        self.executable = executable
        self.seed = seed
        self.folder = folder
        id = "claude:\(model)"
    }

    static func arguments(seed: String, model: String) -> [String] {
        ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--model", model,
         "--system-prompt", seed, "--tools", "", "--strict-mcp-config", "--setting-sources", "", "--no-session-persistence"]
    }

    private func running() -> LineProcess? {
        lock.withLock {
            if let process { return process }
            guard !dead else { return nil }
            let model = String(id.dropFirst("claude:".count))
            process = LineProcess(executable: executable, arguments: Self.arguments(seed: seed, model: model), folder: folder,
                                  onLine: { [weak self] in self?.took($0) },
                                  onExit: { [weak self] in
                                      self?.lock.withLock { self?.dead = true; self?.process = nil }
                                      self?.waiter.ended()
                                  })
            if process == nil { dead = true }
            return process
        }
    }

    private func took(_ line: String) {
        guard let o = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any], o["type"] as? String == "result" else { return }
        let text = o["result"] as? String ?? ""
        if o["is_error"] as? Bool == true || (o["subtype"] as? String).map({ $0 != "success" }) == true {
            waiter.finish(.failure(WriterTrouble.read(text) ?? .failed(String(text.prefix(120)))))
        } else if let trouble = WriterTrouble.read(text), text.count < 200, !text.contains("{") {
            // A signed-out tool answers in plain words, with no error flag.
            waiter.finish(.failure(trouble))
        } else {
            waiter.finish(.success(text))
        }
    }

    public func ask(_ text: String, within seconds: TimeInterval) async -> Result<String, WriterError> {
        guard let process = running() else { return .failure(.failed("the tool didn't start")) }
        let result = await waiter.wait(seconds) {
            process.send(["type": "user", "message": ["role": "user", "content": text]])
        }
        if case .failure(.failed) = result, process.neverRan { return .failure(.cantStart) }
        return result
    }

    public func close() {
        let p = lock.withLock { () -> LineProcess? in
            dead = true
            defer { process = nil }
            return process
        }
        p?.stop()
    }
}
