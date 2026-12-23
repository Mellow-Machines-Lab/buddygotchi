import Foundation

/// Why the mind gave no answer. Only what lasts is shown in Settings
/// (`LiveMind.Status`); a late or failed answer changes nothing a person sees.
public enum MindError: Error, Equatable, Sendable {
    /// No agent tool of this kind on this Mac.
    case notFound
    /// The tool is there but nobody is signed in to it.
    case signedOut
    /// The tool is there but doesn't run: what it needs (Node, for an npm
    /// install) isn't anywhere Boop looks.
    case cantStart
    /// The tool is too old to keep a session open.
    case tooOld
    /// The plan's limit is reached, for now.
    case limit
    /// An answer is still on its way from the last question.
    case busy
    /// No answer in time.
    case late
    case failed(String)
}

/// One warm conversation with the person's own agent tool: started once,
/// asked many times, each answer in about a second because the tool keeps
/// what was said so far. It has no tools, runs none of your hooks and keeps
/// no session on disk. One question at a time.
public protocol MindSession: AnyObject, Sendable {
    /// The tool and its model, for the log: `claude:haiku`.
    var id: String { get }
    /// How many questions it has answered.
    var turns: Int { get }
    func ask(_ text: String, within seconds: TimeInterval) async -> Result<String, MindError>
    func close()
}

/// Which agent tool the mind thinks with.
public enum MindTool: String, Codable, CaseIterable, Sendable {
    case claude, codex

    /// Its name in Settings.
    public var title: String {
        switch self {
        case .claude: "Claude Code"
        case .codex: "Codex"
        }
    }

    /// The small, fast model of each: the mind's questions are small, and
    /// they run on the person's own plan.
    public var model: String {
        switch self {
        case .claude: "haiku"
        case .codex: AgentToolModel.codexModel
        }
    }

    /// Every place this tool may be installed, the likeliest first. An app
    /// launched from the Finder has a short PATH, so the usual install
    /// places are looked in too, and for Codex the copy inside the ChatGPT
    /// app, which is often newer than the one on the PATH. Node's version
    /// managers come last.
    public func executables(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                            path: String = ProcessInfo.processInfo.environment["PATH"] ?? "",
                            systemBins: [String] = ["/opt/homebrew/bin", "/usr/local/bin"],
                            apps: [String] = ["/Applications"]) -> [String] {
        var dirs = Self.bins(home: home, path: path, systemBins: systemBins)
        if self == .codex {
            dirs += apps.flatMap { ["\($0)/ChatGPT.app/Contents/Resources/codex-cli/bin", "\($0)/Codex.app/Contents/Resources"] }
        }
        var seen = Set<String>(), out: [String] = []
        for dir in dirs {
            let candidate = URL(fileURLWithPath: dir).appendingPathComponent(rawValue).path
            let real = URL(fileURLWithPath: candidate).resolvingSymlinksInPath().path
            if FileManager.default.isExecutableFile(atPath: candidate), seen.insert(real).inserted { out.append(candidate) }
        }
        return out
    }

    /// The folders commands live in: the PATH's, then the usual install
    /// places it may leave out.
    static func bins(home: URL, path: String, systemBins: [String]) -> [String] {
        /// `inside` of each version in `folder`, the newest first.
        func versions(_ folder: String, _ inside: String) -> [String] {
            let root = home.appendingPathComponent(folder)
            return ((try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? [])
                .filter { $0.hasPrefix("v") }
                .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
                .map { root.appendingPathComponent($0).appendingPathComponent(inside).path }
        }
        return path.split(separator: ":").map(String.init)
            + [".local/bin", ".claude/local"].map { home.appendingPathComponent($0).path }
            + systemBins
            + [".npm-global/bin", ".volta/bin", ".bun/bin", ".asdf/shims", ".local/share/mise/shims"].map { home.appendingPathComponent($0).path }
            + versions(".nvm/versions/node", "bin")
            + versions(".local/share/fnm/node-versions", "installation/bin")
            + versions("Library/Application Support/fnm/node-versions", "installation/bin")
    }

    /// The environment to run `executable` in: Boop's own, with a PATH that
    /// has the tool's folder first and every place in `bins`. An npm install
    /// is a script that asks the PATH for `node`, which sits beside it or in
    /// one of those, and an app opened from the Finder has neither.
    static func environment(for executable: String, home: URL = FileManager.default.homeDirectoryForCurrentUser,
                            base: [String: String] = ProcessInfo.processInfo.environment,
                            systemBins: [String] = ["/opt/homebrew/bin", "/usr/local/bin"]) -> [String: String] {
        var env = base, seen = Set<String>()
        let own = URL(fileURLWithPath: executable).deletingLastPathComponent().path
        env["PATH"] = ([own] + bins(home: home, path: base["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin", systemBins: systemBins))
            .filter { seen.insert($0).inserted }.joined(separator: ":")
        return env
    }

    /// The exit codes that say a command never ran: not allowed to, or its
    /// interpreter wasn't found.
    static func neverRan(_ status: Int32) -> Bool { status == 126 || status == 127 }

    /// A session on the first copy of the tool that works: a copy that is
    /// too old is passed over for the next.
    public func session(seed: String, folder: URL) -> MindSession? {
        let found = executables()
        guard !found.isEmpty else { return nil }
        switch self {
        case .claude: return ClaudeMindSession(executable: found[0], seed: seed, folder: folder)
        case .codex: return CodexMindSession(executables: found, seed: seed, folder: folder)
        }
    }
}

/// A child process spoken to in lines: one JSON value a line each way.
final class LineProcess: @unchecked Sendable {
    private let process = Process()
    private let input = Pipe(), output = Pipe()
    private let lock = NSLock()
    private var rest = Data()

    /// Starts `executable` in `folder`, or nil if it can't be started.
    /// `onLine` and `onExit` come on a thread of the process's own.
    init?(executable: String, arguments: [String], folder: URL, onLine: @escaping @Sendable (String) -> Void,
          onExit: @escaping @Sendable () -> Void) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = folder
        var env = MindTool.environment(for: executable)
        // Its hooks report nowhere: Boop never hears its own mind as an agent at work.
        env["AGENT_HOOKS_SOCKET"] = folder.appendingPathComponent("nobody.sock").path
        process.environment = env
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        // A tool that's gone fails the write; it must not end Boop.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        do { try process.run() } catch { return nil }
        let handle = output.fileHandleForReading
        Thread.detachNewThread { [weak self] in
            while true {
                let data = handle.availableData
                if data.isEmpty { break }
                self?.took(data, onLine)
            }
            self?.process.waitUntilExit()
            onExit()
        }
    }

    private func took(_ data: Data, _ onLine: (String) -> Void) {
        let lines: [String] = lock.withLock {
            rest.append(data)
            var out: [String] = []
            while let nl = rest.firstIndex(of: 0x0A) {
                if let line = String(data: rest[rest.startIndex..<nl], encoding: .utf8), !line.isEmpty { out.append(line) }
                rest.removeSubrange(rest.startIndex...nl)
            }
            return out
        }
        lines.forEach(onLine)
    }

    /// Whether it ended without ever running (`MindTool.neverRan`).
    var neverRan: Bool { !process.isRunning && MindTool.neverRan(process.terminationStatus) }

    /// Writes one JSON value as a line. False once the process is gone.
    @discardableResult
    func send(_ value: [String: Any]) -> Bool {
        guard process.isRunning, var data = try? JSONSerialization.data(withJSONObject: value) else { return false }
        data.append(0x0A)
        do { try input.fileHandleForWriting.write(contentsOf: data) } catch { return false }
        return true
    }

    func stop() {
        try? input.fileHandleForWriting.close()
        if process.isRunning { process.terminate() }
    }
}

/// The one answer a session waits for, resumed once: by the answer, by the
/// timer or by the process ending, whichever is first.
final class MindWaiter: @unchecked Sendable {
    private let lock = NSLock()
    private var done: CheckedContinuation<Result<String, MindError>, Never>?
    /// Questions sent whose answers haven't come: a late answer still
    /// comes, and the next question waits for it to be out of the way.
    private var open = 0
    private var answered = 0
    /// Which wait is the current one: an older wait's timer does nothing.
    private var round = 0

    var busy: Bool { lock.withLock { open > 0 } }
    var turns: Int { lock.withLock { answered } }

    /// Waits for the answer to the question `send` sends, for `seconds`.
    func wait(_ seconds: TimeInterval, send: () -> Bool) async -> Result<String, MindError> {
        await withCheckedContinuation { (c: CheckedContinuation<Result<String, MindError>, Never>) in
            let ok: Bool = lock.withLock {
                guard open == 0, send() else { return false }
                open += 1
                round += 1
                done = c
                return true
            }
            guard ok else { return c.resume(returning: .failure(busy ? .busy : .failed("the tool is gone"))) }
            let mine = lock.withLock { round }
            DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { [weak self] in
                guard let self, lock.withLock({ round == mine }) else { return }
                finish(.failure(.late), closes: false)
            }
        }
    }

    /// The answer, or why there's none. `closes`: the question is over, so
    /// the next may be asked (the timer leaves it open).
    func finish(_ result: Result<String, MindError>, closes: Bool = true) {
        let c: CheckedContinuation<Result<String, MindError>, Never>? = lock.withLock {
            if closes, open > 0 {
                open -= 1
                if case .success = result { answered += 1 }
            }
            defer { done = nil }
            return done
        }
        c?.resume(returning: result)
    }

    /// The process ended: nothing more comes.
    func ended() {
        lock.withLock { open = 0 }
        finish(.failure(.failed("the tool stopped")), closes: false)
    }
}

/// What an agent tool says when it can't answer, read from its own words.
enum MindTrouble {
    static func read(_ text: String) -> MindError? {
        let t = text.lowercased()
        if t.contains("failed to authenticate") || t.contains("oauth") || t.contains("/login") || t.contains("not logged in")
            || t.contains("invalid api key") || t.contains("unauthorized") || t.contains("sign in") { return .signedOut }
        if t.contains("newer version") || t.contains("not supported when using") || t.contains("please update") { return .tooOld }
        if t.contains("usage limit") || t.contains("rate limit") || t.contains("limit reached") || t.contains("quota") { return .limit }
        return nil
    }
}

/// Claude Code, kept open: `claude -p` reading and writing JSON lines. No
/// setting sources (so none of your hooks, memory or instructions load), no
/// MCP servers, no tools, and no session kept on disk.
public final class ClaudeMindSession: MindSession, @unchecked Sendable {
    public let id: String
    let executable: String, seed: String, folder: URL
    private let waiter = MindWaiter()
    private let lock = NSLock()
    private var process: LineProcess?
    private var dead = false

    public var turns: Int { waiter.turns }

    public init(executable: String, seed: String, folder: URL, model: String = MindTool.claude.model) {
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
            waiter.finish(.failure(MindTrouble.read(text) ?? .failed(String(text.prefix(120)))))
        } else if let trouble = MindTrouble.read(text), text.count < 200, !text.contains("{") {
            // A signed-out tool answers in plain words, with no error flag.
            waiter.finish(.failure(trouble))
        } else {
            waiter.finish(.success(text))
        }
    }

    public func ask(_ text: String, within seconds: TimeInterval) async -> Result<String, MindError> {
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

/// Codex, kept open: `codex app-server`, JSON-RPC in lines. One thread,
/// read-only, never asking for approval, kept nowhere, with its apps,
/// plugins and hooks off and every MCP server of yours turned off for it,
/// so it has nothing to call and Boop never hears it as an agent at work.
public final class CodexMindSession: MindSession, @unchecked Sendable {
    public let id: String
    let executables: [String], seed: String, folder: URL, model: String
    private let waiter = MindWaiter()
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

    public init(executables: [String], seed: String, folder: URL, model: String = MindTool.codex.model) {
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
                waiter.finish(.failure(MindTrouble.read(why) ?? .failed(why.isEmpty ? "no words came" : String(why.prefix(120)))))
            } else {
                waiter.finish(.success(text))
            }
        case "error":
            let why = ((params["error"] as? [String: Any])?["message"] as? String) ?? ""
            if let trouble = MindTrouble.read(why) { lock.withLock { said = "" }; waiter.finish(.failure(trouble)) }
        default: break
        }
    }

    private func call(_ p: LineProcess, _ method: String, _ params: [String: Any], within seconds: TimeInterval = 20) async -> [String: Any]? {
        let rid = lock.withLock { nextID += 1; return nextID }
        return await withCheckedContinuation { (c: CheckedContinuation<[String: Any]?, Never>) in
            lock.withLock { replies[rid] = c }
            guard p.send(["id": rid, "method": method, "params": params]) else {
                lock.withLock { replies.removeValue(forKey: rid) }?.resume(returning: nil)
                return
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { [weak self] in
                self?.lock.withLock { self?.replies.removeValue(forKey: rid) }?.resume(returning: nil)
            }
        }
    }

    /// A started thread on the first copy of Codex that takes it.
    private func start() async -> Result<(LineProcess, String), MindError> {
        var last = MindError.notFound
        for executable in executables.dropFirst(lock.withLock { passed }) {
            let mine = lock.withLock { round += 1; return round }
            guard let p = LineProcess(executable: executable, arguments: Self.arguments, folder: folder,
                                      onLine: { [weak self] in self?.took($0, round: mine) },
                                      onExit: { [weak self] in self?.ended(round: mine) }) else { continue }
            guard await call(p, "initialize", ["clientInfo": ["name": "boop", "title": "Boop", "version": "1"]]) != nil else {
                last = p.neverRan ? .cantStart : .tooOld
                p.stop()
                continue
            }
            p.send(["method": "initialized", "params": [String: Any]()])
            // Your own MCP servers, each turned off for this thread alone.
            let listed = await call(p, "mcpServerStatus/list", [:], within: 5)
            let servers = ((listed?["result"] as? [String: Any])?["data"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
            let off = Dictionary(uniqueKeysWithValues: servers.map { ($0, ["enabled": false]) })
            let started = await call(p, "thread/start", ["cwd": folder.path, "baseInstructions": seed, "sandbox": "read-only",
                                                         "approvalPolicy": "never", "ephemeral": true, "model": model,
                                                         "config": ["mcp_servers": off]])
            if let id = ((started?["result"] as? [String: Any])?["thread"] as? [String: Any])?["id"] as? String {
                return .success((p, id))
            }
            let why = ((started?["error"] as? [String: Any])?["message"] as? String) ?? ""
            last = MindTrouble.read(why) ?? (started == nil ? .tooOld : .failed(String(why.prefix(120))))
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

    public func ask(_ text: String, within seconds: TimeInterval) async -> Result<String, MindError> {
        var live = lock.withLock { process.flatMap { p in thread.map { (p, $0) } } }
        if live == nil {
            guard !lock.withLock({ dead }) else { return .failure(.failed("the tool is closed")) }
            switch await start() {
            case .failure(let error): return .failure(error)
            case .success(let made):
                lock.withLock { process = made.0; thread = made.1 }
                live = made
            }
        }
        guard let (p, thread) = live else { return .failure(.failed("the tool didn't start")) }
        let rid = lock.withLock { nextID += 1; return nextID }
        let result = await waiter.wait(seconds) {
            p.send(["id": rid, "method": "turn/start",
                    "params": ["threadId": thread, "input": [["type": "text", "text": text]], "effort": "low"]])
        }
        // This copy starts a thread but can't run the model: the next copy may.
        if case .failure(.tooOld) = result, lock.withLock({ passed + 1 < executables.count }) {
            lock.withLock { passed += 1; round += 1; process = nil; self.thread = nil }
            p.stop()
            return await ask(text, within: seconds)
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
