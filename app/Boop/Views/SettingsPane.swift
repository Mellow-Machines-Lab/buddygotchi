import AgentHooks
import BoopKit
import SwiftUI

/// Settings, inside the window: where your agents show, the volume, and
/// five pages. What only some need (its name, its board, uninstalling)
/// waits under More. Until Boop is lively, it offers that itself, in the one
/// box on the page: turned on, it's a row under More. Boop explains whatever
/// you point at (`Tip`). When its board has trouble, that's at the top.
struct SettingsPane: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let trouble = model.boardTrouble
        SettingsPage(model: model, title: "Settings", folds: 1, foot: "") {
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
                Text("I make up my own lines").font(.deskLine).foregroundStyle(Theme.inkSoft)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("Turn on") { model.pane = .lively }.buttonStyle(.deskSmall(.ink))
        }
        .padding(.horizontal, Theme.gapMid)
        .frame(height: Theme.rowTall)
        .deskCard()
        // Its tail, up to Boop, who says it.
        .background(alignment: .topTrailing) {
            RoundedRectangle(cornerRadius: 3).fill(Theme.raised).frame(width: 14, height: 14)
                .rotationEffect(.degrees(45)).padding(.trailing, 49).offset(y: -5)
        }
        .explains(.lively)
    }

    @ViewBuilder private var rows: some View {
        if let settings = model.status?.settings {
            DeskRow(title: "Volume", tip: .volume) {
                HStack(spacing: Theme.gapMid) {
                    if settings.volume == 0 { Text("Off").font(.deskRow).foregroundStyle(Theme.inkSoft) }
                    StepSlider(value: Binding(get: { settings.volume }, set: { vol in model.change { $0.volume = vol } }), most: 10, color: settings.color)
                        .frame(width: 132)
                        .accessibilityLabel("Volume")
                }
            }
            OpensRow(title: "Colour", value: BuddyColor.of(settings.color).name, tip: .colour) { model.pane = .colour }
        }
        OpensRow(title: "Mail and calendar", tip: .mail) {
            CalendarReview.shared.schedule = false
            model.pane = .alerts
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
        VStack(alignment: .leading, spacing: Theme.gapSnug) {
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
            VStack(spacing: Theme.gapTight) {
                TinyDesktop(stack: stack, color: model.color).frame(height: fold == 0 ? 74 : 40)
                Text(title).font(on ? .deskRowStrong : .deskRow).foregroundStyle(on ? Theme.ink : Theme.inkSoft)
                    .padding(.bottom, 1)
            }
            .padding(5)
            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(on ? Theme.ring : Theme.hairline, lineWidth: on ? 2 : 1))
            .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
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
        LinearGradient(stops: [.init(color: Color(hex: "#D9CBD6"), location: 0), .init(color: Color(hex: "#B3A4C4"), location: 0.5),
                               .init(color: Color(hex: "#7D74A3"), location: 1)], startPoint: .topLeading, endPoint: .bottomTrailing)
        .overlay(alignment: .top) { Color(hex: "#F6EFF3").frame(height: 11) }
        // Over the desktop, never making it taller.
        .overlay(alignment: .topLeading) { window.padding(.leading, Theme.gap).padding(.top, 22) }
        .overlay(alignment: stack ? .trailing : .topTrailing) {
            if stack {
                VStack(spacing: 2) { ForEach(0..<3) { i in CutBoop(look: i < 2 ? .awake : .asleep, color: color, width: 15) } }
                    .padding(Theme.gapTight)
                    .background(Theme.night, in: UnevenRoundedRectangle(topLeadingRadius: 8, bottomLeadingRadius: 8))
                    .padding(.top, 11)
            } else {
                Image(nsImage: MenuBarIcon.image(.open)).renderingMode(.template).resizable().scaledToFit()
                    .foregroundStyle(Theme.night).frame(height: 8)
                    .padding(.trailing, 42).padding(.top, 1.5)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .accessibilityHidden(true)
    }

    /// An agent's window: a few lines of its work.
    private var window: some View {
        VStack(alignment: .leading, spacing: 5) {
            Capsule().fill(Color(hex: "#596178")).frame(width: 34, height: 3)
            Capsule().fill(Color(hex: "#3C4356")).frame(width: 52, height: 3)
            Capsule().fill(Color(hex: "#3C4356")).frame(width: 44, height: 3)
        }
        .padding(.leading, 7).padding(.top, 10)
        .frame(width: 80, height: 40, alignment: .topLeading)
        .background(Color(hex: "#20242F"))
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .shadow(color: Color(hex: "#1E143C").opacity(0.3), radius: 4, y: 3)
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
                     look: DeskLook(height: 344, boop: 220, foot: 270, light: model.ownLight, glow: 264, strength: 0.6, still: model.atRest)) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 4), spacing: 18) {
                ForEach(Self.colors) { swatch($0) }
            }
            .padding(.top, 10)
        }
        // Its still looks in each, so a colour you pick shows at once.
        .onAppear { SlimeStills.shared.want(Self.colors.map { SmallBoop(mood: "calm").snapshot(color: $0.id) }) }
    }

    private func swatch(_ c: BuddyColor) -> some View {
        let on = c.id == model.color
        return Button { model.change { $0.color = c.id } } label: {
            VStack(spacing: Theme.gapSnug) {
                Circle().fill(Color(hex: c.hex)).frame(width: 40, height: 40)
                    // A soft shine, as Boop has.
                    .overlay {
                        Circle().fill(RadialGradient(colors: [.white.opacity(0.55), .white.opacity(0)], center: UnitPoint(x: 0.34, y: 0.26), startRadius: 0, endRadius: 15))
                    }
                    .overlay { if on { Circle().strokeBorder(Theme.ring, lineWidth: 2).padding(-5) } }
                Text(c.name).font(on ? .deskLine.weight(.semibold) : .deskLine).foregroundStyle(on ? Theme.ink : Theme.inkSoft)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(c.name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
