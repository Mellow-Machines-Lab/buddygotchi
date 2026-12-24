import Foundation

/// The dream's model on the person's own coding agent (documentation/
/// architecture.md#brain, layer 3): Claude Code's `claude -p` or Codex's `codex exec`, run
/// by Boop while it sleeps, one question a dream, with no tools, no hooks
/// and no session kept. It uses the plan the person already has; there's no
/// key and nothing to set up. Asked only at the dream, never while a turn of
/// theirs runs; a refusal, a failure or a timeout is nil, which every
/// question takes as no to writing anything.
public struct AgentToolModel: DreamModel {
    public let tool: WriterTool
    public let executable: String
    /// Where the runs start: a folder of Boop's own, so the agent keeps no
    /// trace in any project of yours.
    public let folder: URL
    public static let timeout: TimeInterval = 300
    /// The dream's model: the biggest the person's tool has, since it is
    /// one question a night and all the judgement of what to keep is its.
    /// Claude Code's Opus, by its alias, so it follows the newest; Codex
    /// with no model named, which is the one the person set for their work.
    public static let claudeModel = "opus"
    /// Codex's fast, affordable model: the writer's, which speaks many times
    /// a day (`WriterTool.model`). Never the dream's.
    public static let codexModel = "gpt-6-luna"
    /// The most a dream may spend where the plan is billed by use.
    public static let budgetUSD = "1.00"
    public init(tool: WriterTool, executable: String, folder: URL) {
        self.tool = tool
        self.executable = executable
        self.folder = folder
    }

    /// The agent tool Boop thinks with, and never another: nil when
    /// it isn't on this Mac, as the notes the dream sends go only where the
    /// person picked. With none chosen, the first found, Claude Code first,
    /// but not a Codex that is only inside another app.
    /// An app launched from the Finder has a short PATH, so the usual
    /// install places are looked in too.
    /// Tests supply isolated install places, even on Macs with both clients.
    public static func find(folder: URL, chosen: WriterTool? = nil, home: URL = FileManager.default.homeDirectoryForCurrentUser,
                            path: String = ProcessInfo.processInfo.environment["PATH"] ?? "",
                            systemBins: [String] = ["/opt/homebrew/bin", "/usr/local/bin"], apps: [String] = ["/Applications"]) -> AgentToolModel? {
        for tool in chosen.map({ [$0] }) ?? WriterTool.allCases {
            if let found = tool.executables(home: home, path: path, systemBins: systemBins, apps: chosen == nil ? [] : apps).first {
                return AgentToolModel(tool: tool, executable: found, folder: folder)
            }
        }
        return nil
    }

    /// The command line for one question. Claude Code: no setting sources
    /// (so none of your hooks run and Boop doesn't see itself as an agent at
    /// work), no MCP servers, no tools and no session kept. `--bare` would be
    /// simpler but refuses a plan's login. Codex: read-only, its hooks off,
    /// nothing kept, the answer written to a file.
    func arguments(answerFile: URL) -> [String] {
        switch tool {
        case .claude:
            ["-p", "--model", Self.claudeModel, "--effort", "medium", "--max-budget-usd", Self.budgetUSD,
             "--setting-sources", "", "--strict-mcp-config", "--no-session-persistence", "--tools", "",
             "--output-format", "text"]
        case .codex:
            ["exec", "-c", "model_reasoning_effort=\"medium\"", "--skip-git-repo-check",
             "--sandbox", "read-only", "--ephemeral", "-c", "features.hooks=false",
             "--output-last-message", answerFile.path, "-"]
        }
    }

    /// Runs the tool on `text` (on stdin), off the caller's queue, and
    /// returns its answer, or nil on a failure or past the timeout.
    public func run(_ text: String) async -> String? {
        await withCheckedContinuation { (done: CheckedContinuation<String?, Never>) in
            DispatchQueue.global(qos: .utility).async { done.resume(returning: runNow(text)) }
        }
    }

    func runNow(_ text: String) -> String? {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let answerFile = folder.appendingPathComponent("answer-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: answerFile) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments(answerFile: answerFile)
        process.currentDirectoryURL = folder
        var env = WriterTool.environment(for: executable)
        // Its hooks report nowhere: Boop never hears its own dream.
        env["AGENT_HOOKS_SOCKET"] = folder.appendingPathComponent("nobody.sock").path
        process.environment = env
        let input = Pipe(), output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        // A tool that ends before it reads the page fails the write; it must not end Boop.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        do { try process.run() } catch { return nil }
        try? input.fileHandleForWriting.write(contentsOf: Data(text.utf8))
        try? input.fileHandleForWriting.close()
        let ended = DispatchSemaphore(value: 0)
        var data = Data()
        DispatchQueue.global().async {
            data = output.fileHandleForReading.readDataToEndOfFile()
            ended.signal()
        }
        if ended.wait(timeout: .now() + Self.timeout) == .timedOut {
            process.terminate()
            return nil
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        if tool == .codex { return try? String(contentsOf: answerFile, encoding: .utf8) }
        return String(data: data, encoding: .utf8)
    }
}
