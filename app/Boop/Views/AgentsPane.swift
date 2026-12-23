import AgentHooks
import BoopKit
import SwiftUI

/// The agents Boop watches, a page of Settings: each one's hooks, whether
/// it's heard, and the button that connects, repairs or removes it.
struct AgentsPane: View {
    @ObservedObject var model: AppModel
    var maxHeight: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PaneTitle("Agents") { model.goBack() }
            FittedScroll(maxHeight: maxHeight) {
                VStack(alignment: .leading, spacing: Theme.gapSection) {
                    agents
                    Text("\(model.name) only watches. It never approves anything for you.")
                        .caption()
                        .padding(.leading, Theme.gap)
                }
                .padding(.horizontal, Theme.gutter)
                .padding(.bottom, Theme.gutter)
            }
        }
    }

    private var agents: some View {
        VStack(alignment: .leading, spacing: Theme.gapSnug) {
            Card(padding: Card<EmptyView>.rows) {
                VStack(spacing: 0) {
                    ForEach(Array(Agent.allCases.enumerated()), id: \.element) { index, agent in
                        if index > 0 { RowDivider() }
                        agentRow(agent)
                    }
                }
            }
            if model.restartAgents {
                Label("Restart the agents you have open, so \(model.name) hears them.", systemImage: "arrow.clockwise")
                    .caption()
                    .padding(.leading, Theme.gap)
            }
        }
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
        let (text, tone, more): (String, Color, String?) = if let why = model.hookErrors[agent] {
            ("Couldn't change its hooks", Theme.clayInk, why)
        } else if !found {
            // Nothing to connect, so nothing missing for it.
            ("Not found on this Mac", Theme.inkSoft, nil)
        } else {
            switch health {
            case .installed?:
                if let last = model.lastHook[agent] {
                    ("Last heard \(last.formatted(date: .abbreviated, time: .shortened))", Theme.sageInk,
                     agent == .codex ? "\(model.name) hears Codex's questions. It can't see Codex ask for your OK yet." : nil)
                } else {
                    ("Connected · nothing heard yet", Theme.inkSoft,
                     agent == .codex
                        ? "Start a new Codex turn. Nothing? Run /hooks in the Codex CLI and review the change. \(model.name) can't see Codex ask for your OK yet."
                        : "\(model.name) hasn't heard from Claude Code since it opened. Start a new turn.")
                }
            case .outdated?: ("Needs a repair", Theme.clayInk, nil)
            case .unreadable(let why)?: ("Can't read its settings", Theme.clayInk, why)
            case .clientMissing?: ("Can't connect: install Boop again", Theme.clayInk, AppModel.clientMissing)
            case .hooksOff?: ("Its hooks are off in its own settings. Turn them on there.", Theme.clayInk, nil)
            default: ("Not connected", Theme.inkSoft, nil)
            }
        }
        return SettingRow(icon: agentSymbol(agent.rawValue), title: agent.displayName,
                          detail: text, detailTone: tone, more: more) {
            switch health {
            case .installed?:
                Button("Disconnect") { model.remove(agent) }.buttonStyle(.row)
                    .help("Take \(model.name)'s hooks out of \(agent.displayName). Everything else stays as it is")
            case .hooksOff(let file)?:
                // Boop never turns an agent's hooks back on: the person turned them off.
                Button("Show file") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: file)]) }
                    .buttonStyle(.row)
                    .help((file as NSString).abbreviatingWithTildeInPath)
            case .outdated?:
                Button("Repair") { model.install(agent) }.buttonStyle(.rowFilled)
            case .unreadable?, .clientMissing?:
                EmptyView()
            default:
                // Not on this Mac: nothing to do. Opening the popover looks
                // again, so Connect appears once it's installed.
                if found {
                    Button("Connect") { model.install(agent) }.buttonStyle(RowButtonStyle(filled: noneConnected))
                }
            }
        }
    }
}
