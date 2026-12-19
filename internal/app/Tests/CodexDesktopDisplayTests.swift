import AgentHooks
import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

/// The recovery view must never invent a paid-off turn or a person answering.
final class CodexDesktopDisplayTests: XCTestCase {
    private let now: Int64 = 1_797_336_000_000
    private let thread = UUID().uuidString
    private let other = UUID().uuidString
    private let core = Core(config: Core.Config(), isRunning: { _ in true }, archive: { _ in .open })
    private lazy var pipe = Pipeline(core: core, view: TranscriptView())

    private func input(_ id: String, _ tool: String?, age: Int64 = 14_000) -> CodexLiveTurn {
        CodexLiveTurn(thread: id, turn: UUID().uuidString, start: now - age, last: now,
                      tool: tool, toolAt: tool == nil ? nil : now)
    }

    private func check(_ turns: [CodexLiveTurn], _ working: Int, chat: Bool = false,
                       after: Int64 = 0, ended: [String: Int64] = [:]) {
        let time = now + after
        core.displayCodex(turns, ended: ended, at: time)
        let step = pipe.tick(at: time)
        let s = core.snapshot(at: time)
        XCTAssertNil(s.attn)
        XCTAssertEqual(s.working, working)
        XCTAssertEqual(s.doing == "working", working > 0)
        XCTAssertFalse(step.recorded.contains { $0.source == "codex" || $0.kind == "needs_you" || $0.kind == "finish" })
        if working > 0 { XCTAssertEqual(s.activity?.hasPrefix("chat_") == true, chat) }
    }

    func testRecoveryIsOptInAcrossSettingsUpgrades() throws {
        let decoder = JSONDecoder()
        var settings = try decoder.decode(AppSettings.self, from: Data("{}".utf8))
        XCTAssertFalse(settings.codexDesktopRecovery)
        settings.codexDesktopRecovery = true
        let saved = try JSONEncoder().encode(settings)
        let reloaded = try decoder.decode(AppSettings.self, from: saved)
        XCTAssertTrue(reloaded.codexDesktopRecovery)
    }

    func testAlreadyRunningTurnsCountOnceAndExpireWithoutAHook() {
        _ = pipe.tick(at: now)
        let work = input(thread, "commandExecution")
        let call = input(other, "mcpToolCall", age: 75_000)
        check([], 0)
        check([input(thread, nil)], 1, chat: true)
        check([work], 1)
        check([work, work, call], 2)
        XCTAssertTrue(core.status(at: now, results: [:]).isEmpty)
        XCTAssertTrue(core.nativeGroups(at: now).working.isEmpty)
        check([call], 1)
        check([], 0)
        check([input(thread, "webSearch")], 1, chat: true)
        check([input(thread, "webSearch", age: 65_000)], 1)
        check([call], 0, after: 121_000)
        XCTAssertTrue(core.sessions.isEmpty)
    }

    func testNativePromptWinsAndDelayedPollCannotReviveStoppedTurn() {
        _ = pipe.tick(at: now)
        let work = input(thread, "commandExecution")
        check([work], 1)
        _ = pipe.agent(Event(AgentEvent(agent: .codex, kind: .turn, phase: .start, hook: "UserPromptSubmit",
                                       session: thread, at: now + 5, app: HostApp.codex)))
        check([work], 1, chat: true, after: 10)
        _ = pipe.agent(Event(AgentEvent(agent: .codex, kind: .turn, phase: .end, hook: "Stop",
                                       session: thread, at: now + 1000, app: HostApp.codex)))
        check([work], 0, after: 1100)
        _ = pipe.agent(Event(AgentEvent(agent: .codex, kind: .session, phase: .end, hook: "SessionEnd",
                                       session: thread, at: now + 1200, app: HostApp.codex)))
        check([work], 0, after: 1300)
        let resumed = CodexLiveTurn(thread: thread, turn: UUID().uuidString, start: now + 2000,
                                    last: now + 2000, tool: nil, toolAt: nil)
        check([resumed], 1, chat: true, after: 2100)
    }

    func testHelperOnlyActivityRetiresWithParentAndNewNativePromptWins() {
        _ = pipe.tick(at: now)
        _ = pipe.agent(Event(AgentEvent(agent: .codex, kind: .tool, phase: .start, hook: "PreToolUse",
                                       session: thread, at: now, tool: "Bash", toolUseID: "1")))
        let delayed = CodexLiveTurn(thread: thread, turn: UUID().uuidString, start: now - 14000,
                                    last: now - 1000, tool: nil, toolAt: nil)
        check([delayed], 1)
        XCTAssertTrue(core.desktopDisplay.isEmpty)
        _ = pipe.agent(Event(AgentEvent(agent: .codex, kind: .tool, phase: .end, hook: "PostToolUse",
                                       session: thread, at: now + 1, tool: "Bash", toolUseID: "1")))
        let second = input(other, "commandExecution")
        let ended = [thread: now + 1000]
        check([input(thread, "commandExecution"), second], 2, after: 50)
        check([second], 1, after: 1200, ended: ended)
        XCTAssertEqual(core.desktopFinished.count, 1)
        check([], 0, after: 1400, ended: ended)
        check([], 0, after: 1450)
        let newer = CodexLiveTurn(thread: thread, turn: UUID().uuidString, start: now + 1460,
                                  last: now + 1460, tool: nil, toolAt: nil)
        check([newer], 1, chat: true, after: 1460)
        check([], 0, after: 1470)
        _ = pipe.agent(Event(AgentEvent(agent: .codex, kind: .turn, phase: .start, hook: "UserPromptSubmit",
                                       session: thread, at: now + 1500, app: HostApp.codex)))
        check([], 1, chat: true, after: 1600, ended: ended)
        XCTAssertTrue(core.desktopFinished.isEmpty)
    }
}
