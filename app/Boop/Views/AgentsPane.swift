import AgentHooks
import BoopKit
import SwiftUI

/// The agents Boop watches, a page of Settings: each one's hooks, whether
/// it's heard, and the button that connects, repairs or removes it.
struct AgentsPane: View {
    @ObservedObject var model: AppModel

    var body: some View {
        SettingsPage(model: model, title: "Agents") {
            DeskRows { ForEach(Agent.allCases, id: \.self, content: agentRow) }
            if model.restartAgents { note("Restart the agents you have open, so \(model.name) sees them") }
            note("\(model.name) only watches. You always answer in the agent.")
        }
    }

    private func note(_ words: String) -> some View {
        Text(words).font(.deskLine).foregroundStyle(Theme.inkSoft).fixedSize(horizontal: false, vertical: true)
    }

    /// No agent is connected: then Connect is the one thing to do, and
    /// filled.
    private var noneConnected: Bool {
        !Agent.allCases.contains { model.hooks[$0] == .installed }
    }

    private func agentRow(_ agent: Agent) -> some View {
        let health = model.hooks[agent]
        let found = model.installer.detected(agent)
        // A short state; the why behind Details.
        let (text, trouble, more): (String, Bool, String?) = if let why = model.hookErrors[agent] {
            ("Couldn’t change its hooks", true, why)
        } else if !found {
            // Nothing to connect, so nothing missing for it.
            ("Not found on this Mac", false, nil)
        } else {
            switch health {
            case .installed?:
                if let last = model.lastHook[agent] {
                    ("Last heard \(last.formatted(date: .abbreviated, time: .shortened))", false,
                     agent == .codex ? "\(model.name) hears Codex's questions. It can't see Codex ask for your OK yet." : nil)
                } else {
                    ("Connected, nothing heard yet", false,
                     agent == .codex
                        ? "Start a new Codex turn. Nothing? Run /hooks in the Codex CLI and review the change. \(model.name) can't see Codex ask for your OK yet."
                        : "\(model.name) hasn't heard from Claude Code since it opened. Start a new turn.")
                }
            case .outdated?: ("Needs a repair", true, nil)
            case .unreadable(let why)?: ("Can’t read its settings", true, why)
            case .clientMissing?: ("Can’t connect. Install Boop again.", true, AppModel.clientMissing)
            case .hooksOff?: ("Its hooks are off in its own settings. Turn them on there.", true, nil)
            default: ("Not connected", false, nil)
            }
        }
        return DeskRow(title: agent.displayName, sub: text, trouble: trouble, more: more) {
            switch health {
            case .installed?:
                Button("Disconnect") { model.remove(agent) }.buttonStyle(.desk(.soft))
                    .help("Take \(model.name)'s hooks out of \(agent.displayName). Everything else stays as it is")
            case .hooksOff(let file)?:
                // Boop never turns an agent's hooks back on: the person turned them off.
                Button("Show file") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: file)]) }
                    .buttonStyle(.desk(.soft))
                    .help((file as NSString).abbreviatingWithTildeInPath)
            case .outdated?:
                Button("Repair") { model.install(agent) }.buttonStyle(.desk(.ink))
            case .unreadable?, .clientMissing?:
                EmptyView()
            default:
                // Not on this Mac: nothing to do. Opening the popover looks
                // again, so Connect appears once it's installed.
                if found {
                    Button("Connect") { model.install(agent) }.buttonStyle(.desk(noneConnected ? .ink : .soft))
                }
            }
        }
    }
}
