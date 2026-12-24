import Foundation

/// Why the writer gave no answer. Only what lasts is shown in Settings
/// (`LineWriter.Status`); a late or failed answer changes nothing a person sees.
public enum WriterError: Error, Equatable, Sendable {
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
public protocol WriterSession: AnyObject, Sendable {
    /// The tool and its model, for the log: `claude:haiku`.
    var id: String { get }
    /// How many questions it has answered.
    var turns: Int { get }
    func ask(_ text: String, within seconds: TimeInterval) async -> Result<String, WriterError>
    func close()
}

/// Which agent tool the writer thinks with.
public enum WriterTool: String, Codable, CaseIterable, Sendable {
    case claude, codex

    /// Its name in Settings.
    public var title: String {
        switch self {
        case .claude: "Claude Code"
        case .codex: "Codex"
        }
    }

    /// The small, fast model of each: the writer's questions are small, and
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
    public func session(seed: String, folder: URL) -> WriterSession? {
        let found = executables()
        guard !found.isEmpty else { return nil }
        switch self {
        case .claude: return ClaudeWriter(executable: found[0], seed: seed, folder: folder)
        case .codex: return CodexWriter(executables: found, seed: seed, folder: folder)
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
        var env = WriterTool.environment(for: executable)
        // Its hooks report nowhere: Boop never hears its own writer as an agent at work.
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

    /// Whether it ended without ever running (`WriterTool.neverRan`).
    var neverRan: Bool { !process.isRunning && WriterTool.neverRan(process.terminationStatus) }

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
final class AnswerWaiter: @unchecked Sendable {
    private let lock = NSLock()
    private var done: CheckedContinuation<Result<String, WriterError>, Never>?
    /// Questions sent whose answers haven't come: a late answer still
    /// comes, and the next question waits for it to be out of the way.
    private var open = 0
    private var answered = 0
    /// Which wait is the current one: an older wait's timer does nothing.
    private var round = 0

    var busy: Bool { lock.withLock { open > 0 } }
    var turns: Int { lock.withLock { answered } }

    /// Waits for the answer to the question `send` sends, for `seconds`.
    func wait(_ seconds: TimeInterval, send: () -> Bool) async -> Result<String, WriterError> {
        await withCheckedContinuation { (c: CheckedContinuation<Result<String, WriterError>, Never>) in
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
    func finish(_ result: Result<String, WriterError>, closes: Bool = true) {
        let c: CheckedContinuation<Result<String, WriterError>, Never>? = lock.withLock {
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
enum WriterTrouble {
    /// What went wrong, as the tool put it in `text`.
    static func error(_ text: String) -> WriterError { read(text) ?? .failed(String(text.prefix(120))) }

    static func read(_ text: String) -> WriterError? {
        let t = text.lowercased()
        if t.contains("failed to authenticate") || t.contains("oauth") || t.contains("/login") || t.contains("not logged in")
            || t.contains("invalid api key") || t.contains("unauthorized") || t.contains("sign in") { return .signedOut }
        if t.contains("newer version") || t.contains("not supported when using") || t.contains("please update") { return .tooOld }
        if t.contains("usage limit") || t.contains("rate limit") || t.contains("limit reached") || t.contains("quota") { return .limit }
        return nil
    }
}
