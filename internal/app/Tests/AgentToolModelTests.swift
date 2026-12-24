import Foundation
import XCTest
@testable import BoopKit

/// The dream's model on your own agent tool (`AgentToolModel`): how it's
/// found, how it's run unseen, and how its answers are read.
final class AgentToolModelTests: XCTestCase {
    func tempDir() -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("agenttool-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// A stand-in tool: a script that prints `answer`.
    func fakeTool(_ name: String, in dir: URL, answer: String, exit: Int = 0) -> URL {
        let url = dir.appendingPathComponent(name)
        let script = "#!/bin/sh\ncat > /dev/null\nprintf '%s' '\(answer)'\nexit \(exit)\n"
        FileManager.default.createFile(atPath: url.path, contents: Data(script.utf8), attributes: [.posixPermissions: 0o755])
        return url
    }

    /// Claude Code first, then Codex; none found is nil.
    func testItFindsClaudeFirst() {
        let bin = tempDir(), home = tempDir(), folder = tempDir(), system = tempDir()
        func find() -> AgentToolModel? {
            AgentToolModel.find(folder: folder, home: home, path: bin.path, systemBins: [system.path])
        }
        XCTAssertNil(find())
        _ = fakeTool("codex", in: bin, answer: "yes")
        XCTAssertEqual(find()?.tool, .codex)
        _ = fakeTool("claude", in: system, answer: "yes")
        XCTAssertEqual(find()?.tool, .claude)
    }

    /// The tool Boop thinks with is the only one a dream may ask,
    /// whatever else is on the Mac; chosen and not here is none, never the
    /// other one.
    func testTheToolChosenIsTheOnlyOne() {
        let bin = tempDir(), home = tempDir(), folder = tempDir()
        func find(_ chosen: WriterTool) -> AgentToolModel? {
            AgentToolModel.find(folder: folder, chosen: chosen, home: home, path: bin.path, systemBins: [], apps: [])
        }
        _ = fakeTool("claude", in: bin, answer: "yes")
        XCTAssertNil(find(.codex), "never the tool you didn't pick")
        XCTAssertEqual(find(.claude)?.tool, .claude)
        _ = fakeTool("codex", in: bin, answer: "yes")
        XCTAssertEqual(find(.codex)?.tool, .codex)
        XCTAssertEqual(find(.codex)?.executable, bin.appendingPathComponent("codex").path)
    }

    /// Run unseen: no settings (so no hooks), no MCP, no tools, no session
    /// kept; never `--bare`, which refuses a plan's login.
    func testItRunsUnseen() {
        let m = AgentToolModel(tool: .claude, executable: "/x/claude", folder: tempDir())
        let args = m.arguments(answerFile: URL(fileURLWithPath: "/tmp/a"))
        for flag in ["-p", "--strict-mcp-config", "--no-session-persistence", "--tools", "--setting-sources"] {
            XCTAssertTrue(args.contains(flag), flag)
        }
        XCTAssertFalse(args.contains("--bare"))
        let codex = AgentToolModel(tool: .codex, executable: "/x/codex", folder: tempDir()).arguments(answerFile: URL(fileURLWithPath: "/tmp/a"))
        XCTAssertTrue(codex.contains("--ephemeral"))
        XCTAssertTrue(codex.contains("features.hooks=false"))
        XCTAssertTrue(codex.contains("read-only"))
    }

    /// Its answer comes back; a failing run is nil, and the dream writes
    /// nothing.
    func testItAsksAndReads() async {
        let bin = tempDir(), folder = tempDir()
        let text = AgentToolModel(tool: .claude, executable: fakeTool("claude2", in: bin, answer: "## Day\na day").path, folder: folder)
        let t = await text.run("the page")
        XCTAssertEqual(t?.trimmingCharacters(in: .whitespacesAndNewlines), "## Day\na day")
        let broken = AgentToolModel(tool: .claude, executable: fakeTool("claude3", in: bin, answer: "yes", exit: 1).path, folder: folder)
        let b = await broken.run("the page")
        XCTAssertNil(b)
    }

    /// The dream asks the biggest model: Claude Code's Opus by its alias,
    /// Codex's own choice with no model named. The writer's stay small.
    func testTheDreamAsksTheBigModelAndTheWriterASmallOne() {
        let claude = AgentToolModel(tool: .claude, executable: "/x/claude", folder: tempDir()).arguments(answerFile: URL(fileURLWithPath: "/tmp/a"))
        XCTAssertEqual(claude.drop { $0 != "--model" }.dropFirst().first, "opus")
        XCTAssertTrue(claude.contains("--max-budget-usd"))
        let codex = AgentToolModel(tool: .codex, executable: "/x/codex", folder: tempDir()).arguments(answerFile: URL(fileURLWithPath: "/tmp/a"))
        XCTAssertFalse(codex.contains("--model"))
        XCTAssertEqual([WriterTool.claude.model, WriterTool.codex.model], ["haiku", AgentToolModel.codexModel])
    }
}
