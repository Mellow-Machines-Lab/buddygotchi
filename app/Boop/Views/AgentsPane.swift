import AgentHooks
import BoopKit
import SwiftUI

/// The agents Boop watches, a page of Settings: each one's hooks, whether
/// it's heard, and the button that connects, repairs or removes it.
struct AgentsPane: View {
    @ObservedObject var model: AppModel
    /// macOS lets Boop look at Codex's sidebar.
    @ViewState private var mayLook = Runtime.canReadCodexApprovals

    var body: some View {
        SettingsPage(model: model, title: "Agents") {
            DeskRows {
                ForEach(Agent.allCases, id: \.self, content: agentRow)
                if model.hooks[.codex] == .installed { approvalsRow }
                ForEach(Agent.allCases.filter { model.hooks[$0] == .installed }, id: \.self, content: limitsRow)
            }
            if model.restartAgents {
                Text("Restart the agents you have open, so \(model.name) sees them.").font(.deskLine).foregroundStyle(Theme.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Codex's hooks can't say that it waits for your OK, so Boop looks at
    /// its sidebar for that, only once you allow it here and in macOS.
    private var approvalsRow: some View {
        let on = model.codexApprovalAlerts
        let sub = !on ? "Off. \(model.name) can’t see Codex wait for your OK"
            : mayLook ? "Keep a Codex window open, with its sidebar"
            : "Allow \(model.name) under Accessibility in System Settings"
        return DeskRow(title: "Codex approvals", sub: sub, trouble: on && !mayLook) {
            HStack(spacing: Theme.gapSnug) {
                if on, !mayLook {
                    Button("Open") { Outside.open(Self.accessibility) }.buttonStyle(.deskSmall(.ink))
                        .help("Open Accessibility in System Settings")
                }
                Toggle("Codex approvals", isOn: Binding(get: { on }, set: { value in model.change { $0.codexApprovalAlerts = value } }))
                    .toggleStyle(.boop).labelsHidden()
            }
        }
        .help("\(model.name) looks for “Needs approval” beside a chat’s name in the Codex app. It never reads the chat, and never answers for you.")
        .onAppear { mayLook = Runtime.canReadCodexApprovals }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            mayLook = Runtime.canReadCodexApprovals
        }
    }

    /// Whether Boop looks at how much is left of an agent's plan.
    private func limitsRow(_ agent: Agent) -> some View {
        let on = model.readsLimits(agent), who = agent.shortName
        return DeskRow(title: "\(who)’s limit", sub: on ? "\(model.name) says when it runs low" : "Off. \(model.name) won’t see it run low") {
            Toggle("\(who)’s limit", isOn: Binding(get: { on }, set: { value in model.change { $0.setReadsLimits(agent, value) } }))
                .toggleStyle(.boop).labelsHidden()
        }
        .help(agent == .codex ? "Read from Codex’s own logs on this Mac: only the percent used and when it starts over."
            : "\(model.name) asks Claude Code on this Mac how much is used. That spends none of it, and \(model.name) never sees your sign-in.")
    }

    private static let accessibility = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!

    /// No agent is connected: then Connect is the one thing to do, and
    /// filled.
    private var noneConnected: Bool {
        !Agent.allCases.contains { model.hooks[$0] == .installed }
    }

    private func agentRow(_ agent: Agent) -> some View {
        let health = model.hooks[agent]
        let found = model.installer.detected(agent)
        // A short state; the why behind Details, or on pointing.
        let (text, trouble, more): (String, Bool, String?) = if let why = model.hookErrors[agent] {
            ("Couldn’t change its hooks", true, why)
        } else if !found {
            // Nothing to connect, so nothing missing for it.
            ("Not on this Mac", false, nil)
        } else {
            switch health {
            case .installed?:
                (model.lastHook[agent].map { "Heard \($0.formatted(.relative(presentation: .numeric)))" } ?? "Connected", false, nil)
            case .outdated?: ("Needs a repair", true, nil)
            case .unreadable(let why)?: ("Can’t read its settings", true, why)
            case .clientMissing?: ("Can’t connect. Install Boop again.", true, AppModel.clientMissing)
            case .hooksOff?: ("Its hooks are off in its own settings. Turn them on there.", true, nil)
            default: ("Not connected", false, nil)
            }
        }
        let good = found && health == .installed && !trouble
        let quiet = health == .installed && model.lastHook[agent] == nil
        let face = LitBoop(look: trouble ? SmallBoop(mood: "sad") : good ? .awake : .asleep, color: model.color,
                           light: Color(hex: agent == .codex ? Palette.codex : Palette.claude), width: 32, faint: !found)
        return DeskRow(face: face, title: agent.displayName, sub: text, trouble: trouble, good: good, more: more) {
            switch health {
            case .installed?:
                Button("Disconnect") { model.remove(agent) }.buttonStyle(.plain).font(.deskSub).foregroundStyle(Theme.inkSoft)
                    .help("Take \(model.name)’s hooks out of \(agent.displayName). Everything else stays as it is")
            case .hooksOff(let file)?:
                // Boop never turns an agent's hooks back on: the person turned them off.
                Button("Show file") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: file)]) }
                    .buttonStyle(.deskSmall(.soft))
                    .help((file as NSString).abbreviatingWithTildeInPath)
            case .outdated?:
                Button("Repair") { model.install(agent) }.buttonStyle(.deskSmall(.ink))
            case .unreadable?, .clientMissing?:
                EmptyView()
            default:
                // Not on this Mac: nothing to do. Opening the popover looks
                // again, so Connect appears once it's installed.
                if found {
                    Button("Connect") { model.install(agent) }.buttonStyle(.deskSmall(noneConnected ? .ink : .soft))
                }
            }
        }
        .help(!quiet ? "" : agent == .codex
            ? "Nothing heard yet. Start a new Codex turn. Still nothing? Run /hooks in the Codex CLI and review the change."
            : "Nothing heard yet. Start a new Claude Code turn.")
    }
}
