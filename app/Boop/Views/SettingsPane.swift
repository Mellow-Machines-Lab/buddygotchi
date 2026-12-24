import AgentHooks
import BoopKit
import SwiftUI

/// Settings, inside the window: where your agents show, the volume, and
/// five pages. What only some need (its name, its board, uninstalling)
/// waits under More. Until Boop is lively, a card at the top offers that,
/// once: turned on, it's a row under More. Boop explains whatever you point
/// at (`Tip`). When its board has trouble, that's a card at the top too.
struct SettingsPane: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let trouble = model.boardTrouble
        SettingsPage(model: model, title: "Settings", tight: !lively || trouble != nil, folds: 1) {
            if let trouble { NoticeBox(notice: trouble) }
            if model.status != nil {
                if !lively, trouble == nil { offer }
                ShowMyAgents(model: model)
            }
            DeskRows { rows }
        }
    }

    private var lively: Bool { model.status?.settings.tier != .standard }

    private var offer: some View {
        HStack(spacing: Theme.gapMid) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Lively").font(.deskRowStrong)
                Text("\(model.name) makes up its own lines").font(.deskLine).foregroundStyle(Theme.inkSoft)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("Turn on") { model.pane = .lively }.buttonStyle(.desk(.ink))
        }
        .padding(.leading, Theme.gap).padding(.trailing, Theme.gapMid).padding(.vertical, 10)
        .deskCard()
        .explains(.lively)
    }

    @ViewBuilder private var rows: some View {
        if let settings = model.status?.settings {
            DeskRow(title: "Volume", tip: .volume) {
                HStack(spacing: Theme.gapMid) {
                    if settings.volume == 0 { Text("Off").font(.deskRow).foregroundStyle(Theme.inkSoft) }
                    StepSlider(value: Binding(get: { settings.volume }, set: { vol in model.change { $0.volume = vol } }), most: 10)
                        .frame(width: 140)
                        .accessibilityLabel("Volume")
                }
            }
            OpensRow(title: "Colour", value: BuddyColor.of(settings.color).name, tip: .colour) { model.pane = .colour }
        }
        // Only its body on the screen shows an alert. With something picked
        // already, the page stays, so that it can be switched off.
        if model.showsSimulatorSwitch || AgendaController.shared.alerts.picked {
            OpensRow(title: "Mail and calendar", tip: .mail) {
                CalendarReview.shared.schedule = false
                model.pane = .alerts
            }
        }
        if model.status != nil { OpensRow(title: "What \(model.name) knows", tip: .knows) { model.pane = .memory } }
        OpensRow(title: "Agents", value: agents.words, trouble: agents.trouble, tip: .agents) { model.pane = .agents }
        OpensRow(title: "More", tip: .more) { model.pane = .more }
    }

    /// The agents Boop hears, or that one wants a look.
    private var agents: (words: String, trouble: Bool) {
        let troubled = Agent.allCases.contains { agent in
            if model.hookErrors[agent] != nil { return true }
            switch model.hooks[agent] {
            case .outdated?, .unreadable?, .clientMissing?, .hooksOff?: return true
            default: return false
            }
        }
        if troubled { return ("Needs a look", true) }
        let heard = Agent.allCases.filter { model.hooks[$0] == .installed }
        return heard.isEmpty ? ("None", true) : (heard.map(\.displayName).joined(separator: ", "), false)
    }
}

extension AppModel {
    /// The board's trouble as a card, with its one fix.
    var boardTrouble: PaneNotice? {
        let device = device
        guard let title = device.trouble else { return nil }
        let action: NoticeAction? = switch device.fix {
        case .system(let label, let url)?: (label, { NSWorkspace.shared.open(url) })
        // The write's progress is on the board's own page.
        case .update? where firmwareWrite == .idle: ("Update it", { [self] in pane = .board; updateFirmware() })
        case .showSimulator?: ("Show it", showSimulator)
        case .update?, nil: nil
        }
        return PaneNotice(title: title, detail: device.detail, action: action, more: device.more)
    }
}

/// Where your agents show: down the side of the screen, or in the menu bar alone.
private struct ShowMyAgents: View {
    @ObservedObject var model: AppModel
    @Environment(\.paneFold) private var fold

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Show my agents").font(.deskHeading).accessibilityAddTraits(.isHeader)
            HStack(spacing: Theme.gapMid) {
                tile("On the side", stack: true, tip: .side)
                tile("Menu bar only", stack: false, tip: .menu)
            }
        }
    }

    private func tile(_ title: String, stack: Bool, tip: Tip) -> some View {
        let on = model.status?.settings.stack.on == stack
        return Button { model.change { $0.stack.on = stack } } label: {
            VStack(spacing: Theme.gapSnug) {
                TinyDesktop(stack: stack, color: model.color).frame(height: fold == 0 ? 66 : 46)
                Text(title).font(.deskButton).foregroundStyle(Theme.ink)
            }
            .padding(9)
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(on ? Theme.ink : Theme.hairline, lineWidth: 2.5))
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .explains(tip)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A desktop the size of a stamp, with its agents down the side or none.
private struct TinyDesktop: View {
    let stack: Bool
    let color: Int

    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Color(hex: "#D9CBD6"), Color(hex: "#7C74A0")], startPoint: .topLeading, endPoint: .bottomTrailing)
            Color(hex: "#FBF0E6").frame(height: 12)
            RoundedRectangle(cornerRadius: 4).fill(Color(hex: "#20242F"))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.leading, 14).padding(.trailing, 70).padding(.top, 21).padding(.bottom, 11)
            if stack {
                VStack(spacing: 2) { ForEach(0..<3) { _ in CutBoop(look: .awake, color: color, width: 13) } }
                    .padding(.vertical, 4).padding(.horizontal, 4)
                    .background(Theme.night, in: UnevenRoundedRectangle(topLeadingRadius: 7, bottomLeadingRadius: 7))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                    .padding(.top, 10)
            } else {
                Image(nsImage: MenuBarIcon.image(.open)).renderingMode(.template).resizable().scaledToFit()
                    .foregroundStyle(Theme.night).frame(height: 9)
                    .frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 26).padding(.top, 1.5)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// Boop's colour: Boop itself, large, and its eight.
struct ColourPane: View {
    @ObservedObject var model: AppModel

    /// Beside each other, the ones most alike.
    private static let order = ["Blue", "Ocean", "Indigo", "Berry", "Forest", "Slate", "Graphite", "Pearl"]
    static let colors = order.compactMap { name in BuddyColor.all.first { $0.name == name } }

    var body: some View {
        SettingsPage(model: model, title: "Colour",
                     look: DeskLook(height: 422, boop: 266, foot: 286, light: model.ownLight, glow: 306, strength: 0.6)) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 4), spacing: 18) {
                ForEach(Self.colors) { c in
                    let on = c.id == model.color
                    Button { model.change { $0.color = c.id } } label: {
                        VStack(spacing: 9) {
                            Circle().fill(Color(hex: c.hex)).frame(width: 48, height: 48)
                                .overlay { if on { Circle().strokeBorder(Theme.ink, lineWidth: 2.5).padding(-6) } }
                            Text(c.name).font(on ? .deskLine.weight(.bold) : .deskLine)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(c.name)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(.top, 10)
        }
    }
}
