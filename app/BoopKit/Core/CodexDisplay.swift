import AgentHooks
import Foundation

/// Read-only display projection. Never feed recovery through the hook server, the
/// transcript, or the reward/approval pipeline. A real hook always takes priority.
struct CodexDisplay {
    let session: SessionTracker.Session
    let turn: String
    let last: Int64
    var calls: TurnMode.Calls
    let act: Act?
    let toolAt: Int64?
}

extension Core {
    // A tool-only record has no native prompt to pair with a Stop. A Desktop
    // terminal timestamp may retire it from the display, never from the event log.
    func partialDesktop(_ s: Session) -> Bool {
        s.agent == .codex && s.terminal == nil && (s.app == nil || s.app == HostApp.codex)
            && s.working && s.turn.startedAt != s.turn.promptedAt
            && s.needsSince == nil && s.pendingSince == nil
    }

    func displayCodex(_ turns: [CodexLiveTurn], ended: [String: Int64] = [:], at now: Int64) {
        // An empty poll (or switching recovery off) cannot undo a known end.
        // Only a native event or expiry clears the old native row's suppression.
        desktopEnds = desktopEnds.filter { now - $0.value <= CodexLiveTurn.quietMs + 2000 }
        desktopFinished.formUnion(ended.compactMap { thread, end -> String? in
            let key = SessionFold.key(.codex, thread)
            guard let s = sessions[key], partialDesktop(s), wall(s.lastEventAt) <= end else { return nil }
            return key
        })
        let view = SessionTracker(place: { Place(project: $0) }, isRunning: { _ in true }, archive: { _ in .open })
        var next: [String: CodexDisplay] = [:]
        for t in turns.sorted(by: { ($0.start, $0.thread) < ($1.start, $1.thread) }) {
            let key = SessionFold.key(.codex, t.thread)
            let start = t.start - wallOffsetMs, last = t.last - wallOffsetMs
            guard t.fresh(at: wall(now)), start > (desktopEnds[key] ?? .min) else { continue }
            if let s = tracker.sessions[key] {
                guard s.terminal == nil, s.app == nil || s.app == HostApp.codex else { continue }
                // Never downgrade an active native command with an older chat sample.
                if partialDesktop(s), !desktopFinished.contains(key),
                   s.lastEventAt > last || !s.calls.isEmpty || mode(of: s, at: now) == .work { continue }
                if s.needsSince != nil || s.pendingSince != nil || (tracker.isWorking(s, at: now) && !partialDesktop(s))
                    || (s.turn.lastEndedAt ?? .min) >= start { continue }
            }
            let previous = desktopDisplay[key].flatMap { $0.turn == t.turn ? $0 : nil }
            // SessionTracker is used solely to construct the same session view as native activity.
            // No real path, thread title, prompt, or command is needed for a display label.
            view.handle(AgentEvent(agent: .codex, kind: .turn, phase: .start, hook: "DesktopActivity",
                                   session: t.thread, at: start, cwd: "Codex", name: "Chat \(t.thread.suffix(4))",
                                   app: HostApp.codex))
            guard let session = view.sessions[key] else { continue }
            var calls = previous?.calls ?? TurnMode.Calls(turn: start)
            calls.turn = start
            let tool: String? = switch t.tool {
            case "fileChange": "apply_patch"
            case "commandExecution": "exec_command"
            case "subAgentActivity", "collabAgentToolCall": "Agent"
            case "webSearch": "WebSearch"
            case "imageView": "Read"
            case "mcpToolCall", "dynamicToolCall": "mcp__desktop"
            default: nil
            }
            if let tool { calls.call(tool: tool, topic: nil, helper: false, turn: start) }
            next[key] = CodexDisplay(session: session, turn: t.turn, last: last, calls: calls,
                                     act: tool.map { Act.of(tool: $0, topic: nil) } ?? previous?.act,
                                     toolAt: t.toolAt.map { $0 - wallOffsetMs } ?? previous?.toolAt)
        }
        desktopDisplay = next
        expireDesktopApprovals(at: now)
    }

    var visibleSessions: [String: Session] {
        guard !desktopDisplay.isEmpty else { return sessions }
        return sessions.merging(desktopDisplay.mapValues(\.session)) { _, displayed in displayed }
    }
}
