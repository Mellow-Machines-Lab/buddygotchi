import AgentHooks
import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

/// Synthetic hooks as each host supplies them, through the socket encoding,
/// adapter, session tracker, board state and the finish facts the brain sees.
final class ClientCompatibilityTests: XCTestCase {
    private enum Client {
        case claudeCLI, claudeDesktop, codexCLI, codexDesktop

        var agent: Agent {
            switch self {
            case .claudeCLI, .claudeDesktop: .claude
            case .codexCLI, .codexDesktop: .codex
            }
        }

        var desktop: Bool { self == .claudeDesktop || self == .codexDesktop }

        func environment(_ id: String) -> [String: String] {
            switch self {
            case .claudeCLI, .codexCLI:
                ["__CFBundleIdentifier": "com.apple.Terminal", "TERM_PROGRAM": "Apple_Terminal"]
            case .claudeDesktop:
                ["__CFBundleIdentifier": "com.anthropic.claudefordesktop", "CLAUDE_CODE_HOST_SESSION_ID": "local_\(id)"]
            case .codexDesktop:
                ["CODEX_INTERNAL_ORIGINATOR_OVERRIDE": "Codex Desktop"]
            }
        }

        func target(_ id: String) -> ThreadLink.Target {
            switch self {
            case .claudeCLI, .codexCLI:
                .terminal(app: "com.apple.Terminal", tab: TerminalTab(program: "Apple_Terminal", tty: "/dev/ttys003"))
            case .claudeDesktop: .url("claude://code/continue?session=local_\(id)")
            case .codexDesktop: .url("codex://threads/\(id)")
            }
        }

        var command: (tool: String, input: [String: Any]) {
            switch self {
            case .claudeCLI, .claudeDesktop: ("Bash", ["command": "swift test"])
            case .codexCLI: ("shell", ["command": ["swift", "test"]])
            case .codexDesktop: ("exec_command", ["cmd": "swift test"])
            }
        }
    }

    private let first = "10000000-0000-4000-8000-000000000001"
    private let second = "10000000-0000-4000-8000-000000000002"

    @discardableResult
    private func send(_ rig: CoreRig, _ client: Client, _ id: String, _ hook: String,
                      tool: String? = nil, input: [String: Any]? = nil, call: String = "call-1",
                      response: String? = nil, prompt: String? = nil) throws -> Fx {
        var payload: [String: Any] = ["hook_event_name": hook, "session_id": id, "cwd": "/rig/example"]
        if hook == "SessionStart" { payload["source"] = "resume" }
        if hook == "UserPromptSubmit" { payload["prompt"] = prompt ?? "Check the project" }
        if let tool {
            payload["tool_name"] = tool
            payload["tool_use_id"] = call
        }
        if let input { payload["tool_input"] = input }
        if let response { payload["tool_response"] = response }
        let data = try JSONSerialization.data(withJSONObject: payload)
        let line = try XCTUnwrap(HookLine.extract(agent: client.agent.rawValue, payload: data, ts: rig.now,
            env: client.environment(id), tty: client.desktop ? nil : "/dev/ttys003",
            process: AgentProcess(pid: 4242, started: CoreRig.start - 300_000), home: "/rig", keepText: true))
        let received = try XCTUnwrap(HookLine.decode(line.encoded()))
        let event = try XCTUnwrap(Adapter.event(from: received, receivedAt: rig.now))
        XCTAssertEqual(event.agent, client.agent)
        XCTAssertEqual(event.session, id)
        return rig.send(event)
    }

    func testClaudeCodeCLI() throws { try check(.claudeCLI) }
    func testClaudeCodeDesktop() throws { try check(.claudeDesktop) }
    func testCodexCLI() throws { try check(.codexCLI) }
    func testCodexDesktop() throws { try check(.codexDesktop) }

    /// A raw permission hook during an accepted question cannot answer
    /// it, replace it or produce a second request. Exercise the wire for
    /// both Codex clients without injecting proof into any raw hook.
    func testCodexPermissionReviewDuringAQuestion() throws {
        for client in [Client.codexCLI, .codexDesktop] {
            let rig = CoreRig(isRunning: { _ in true })
            try send(rig, client, first, "SessionStart")
            try send(rig, client, first, "UserPromptSubmit")
            let question = "request_user_input_async"
            try send(rig, client, first, "PreToolUse", tool: question, call: "call_question")
            XCTAssertNil(rig.state.attn)
            try send(rig, client, first, "PostToolUse", tool: question, call: "call_question",
                     response: #"{"accepted":true}"#)
            let request = try XCTUnwrap(rig.state.attn?.id)
            XCTAssertEqual(rig.state.attn?.kind, .question)
            let tool = client.command
            for name in ["PreToolUse", "PermissionRequest", "PostToolUse"] {
                try send(rig, client, first, name, tool: tool.tool, input: tool.input, call: "call_review")
                rig.wait(3000)
                XCTAssertEqual(rig.state.attn?.id, request)
                XCTAssertEqual(rig.state.attn?.kind, .question)
            }
            func answer(_ call: String) throws {
                let prompt = #"""
                <send_user_message_question_reply>
                [{"questionItemId":"[\"request_user_input_async\",\"\#(call)\",0]","question":"Test?","answer":"yes"}]
                </send_user_message_question_reply>
                """#
                try send(rig, client, first, "UserPromptSubmit", prompt: prompt)
            }
            try answer("call_other")
            XCTAssertEqual(rig.state.attn?.id, request)
            try answer("call_question")
            XCTAssertNil(rig.state.attn)
            let changes = rig.pipeline.transcript.events.filter { $0.type == .needsYou }
            XCTAssertEqual(changes.map(\.kind), ["needs_you_start", "needs_you_end"])
        }
    }

    private func check(_ client: Client) throws {
        let rig = CoreRig(isRunning: { _ in true })
        try send(rig, client, first, "SessionStart")
        XCTAssertEqual(rig.sent.last?["source"], "resume")
        XCTAssertEqual(rig.state.doing, "idle")
        let key = SessionFold.key(client.agent, first)
        let session = try XCTUnwrap(rig.core.sessions[key])
        XCTAssertEqual(ThreadLink.target(session.thread), client.target(first))
        XCTAssertEqual(session.lifetime.oneThreadPerProcess, !client.desktop)
        if client == .codexDesktop { XCTAssertEqual(session.app, HostApp.codex) }

        try send(rig, client, first, "UserPromptSubmit")
        XCTAssertEqual(rig.state.activity, "chat_lean")
        let command = client.command
        try send(rig, client, first, "PreToolUse", tool: command.tool, input: command.input)
        XCTAssertEqual(rig.sent.last?["topic"], "tests")
        XCTAssertEqual(rig.state.activity, "terminal")
        XCTAssertEqual(rig.state.working, 1)

        // Codex can review the command itself after PreToolUse. Waiting
        // longer than its grace period is no evidence that a person saw it.
        try send(rig, client, first, "PermissionRequest", tool: command.tool, input: command.input)
        rig.wait(5000)
        if client.agent == .claude {
            XCTAssertEqual(rig.state.attn?.kind, .approve)
        } else {
            XCTAssertNil(rig.state.attn)
            XCTAssertEqual(rig.state.activity, "terminal")
        }
        try send(rig, client, first, "PostToolUse", tool: command.tool)
        XCTAssertNil(rig.state.attn)
        let attention = rig.pipeline.transcript.events.filter { $0.type == .needsYou }
        XCTAssertEqual(attention.map(\.kind), client.agent == .claude ? ["needs_you_start", "needs_you_end"] : [])

        let stop = try send(rig, client, first, "Stop")
        XCTAssertEqual(finished(stop), ["done"])
        XCTAssertEqual(events(stop).last { $0.name == "turn end" }?.facts["mode"], "work")
        XCTAssertEqual(rig.state.working, 0)
        XCTAssertEqual(rig.state.doing, "idle")

        // Boop can launch after the session and its prompt. The first
        // observed call joins that turn and the normal one-minute rule applies.
        let late = CoreRig(isRunning: { _ in true })
        try send(late, client, first, "PreToolUse", tool: "mcp__example__search")
        XCTAssertEqual(late.state.activity, "chat_lean")
        try send(late, client, first, "PostToolUse", tool: "mcp__example__search")
        late.wait(59_000)
        XCTAssertEqual(late.state.activity, "chat_bored")
        late.wait(1000)
        XCTAssertEqual(late.state.visual, "working")
        XCTAssertEqual(late.state.working, 1)
        try send(late, client, first, "Stop")
        XCTAssertEqual(late.state.working, 0)
    }

    func testDesktopSessionsStayDistinctEvenWhenTheyShareAProcess() throws {
        for client in [Client.claudeDesktop, .codexDesktop] {
            let rig = CoreRig(isRunning: { _ in true })
            for id in [first, second] {
                try send(rig, client, id, "UserPromptSubmit")
                let command = client.command
                try send(rig, client, id, "PreToolUse", tool: command.tool, input: command.input)
            }
            XCTAssertEqual(rig.state.working, 2)
            // Both threads used call-1. A repeated delivery belongs to
            // the same call in just the second thread.
            try send(rig, client, second, "PreToolUse", tool: client.command.tool, input: client.command.input)
            for id in [first, second] {
                let session = try XCTUnwrap(rig.core.sessions[SessionFold.key(client.agent, id)])
                XCTAssertEqual(Array(session.calls.keys), ["call-1"])
            }
            try send(rig, client, first, "Stop")
            rig.wait(6000)
            XCTAssertEqual(rig.state.working, 1)
            XCTAssertEqual(rig.state.idle, 1)
            try send(rig, client, first, "SessionEnd")
            try send(rig, client, first, "PostToolUse", tool: client.command.tool)
            XCTAssertEqual(rig.core.sessions.count, 1, "a late result cannot reopen the ended session")
            let remaining = try XCTUnwrap(rig.core.sessions[SessionFold.key(client.agent, second)])
            XCTAssertEqual(ThreadLink.target(remaining.thread), client.target(second))
            XCTAssertEqual(rig.state.working, 1)
            try send(rig, client, second, "Stop")
            XCTAssertEqual(rig.state.working, 0)
        }
    }

    func testClaudeContextDoesNotChangeTheReviewedCodexCommand() {
        let home = URL(fileURLWithPath: "/rig")
        let installer = HookInstaller.boop(home: home, hookPath: "/rig/Boop App/bin/agent-hook")
        XCTAssertEqual(installer.command(.codex), #""/rig/Boop App/bin/agent-hook" codex --keep-text"#)
        XCTAssertEqual(installer.command(.claude),
                       #""/rig/Boop App/bin/agent-hook" claude --keep-text --context "/rig/Boop App/agent-context.txt""#)
    }
}
