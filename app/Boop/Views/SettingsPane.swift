import AgentHooks
import BoopKit
import SwiftUI

/// Settings, inside the window: where your agents show, the volume, and
/// five pages. What only some need (its board, the world, uninstalling)
/// waits under More. Until Boop is lively, it offers that itself, in the one
/// box on the page: turned on, it's a row under More. Boop explains whatever
/// you point at (`Tip`). When its board has trouble, that's at the top.
struct SettingsPane: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let trouble = model.boardTrouble
        SettingsPage(model: model, title: "Settings", folds: 2, from: trouble != nil ? 2 : offers ? 1 : 0, foot: "") {
            // Its band starts under the sheet's round corners.
            if let trouble { NoticeBox(notice: trouble).padding(.top, Theme.gapSnug) }
            if model.status != nil {
                if offers { offer }
                ShowMyAgents(model: model)
            }
            DeskRows { rows }
        }
    }

    /// Lively is off, so the page offers it, unless its board's trouble comes first.
    private var offers: Bool { model.status?.settings.tier == .standard && model.boardTrouble == nil }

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
            agentsRow
            DeskRow(title: "Volume", tip: .volume) {
                HStack(spacing: Theme.gapMid) {
                    if settings.volume == 0 { Text("Off").font(.deskRow).foregroundStyle(Theme.inkSoft).fixedSize() }
                    StepSlider(value: Binding(get: { settings.volume }, set: { vol in model.change { $0.volume = vol } }), most: 10, color: settings.color)
                        .frame(width: 132)
                        .accessibilityLabel("Volume")
                }
            }
            OpensRow(title: "Name and colour", value: model.name, tip: .colour) { model.pane = .colour }
            OpensRow(title: "What \(model.name) knows", tip: .knows) { model.pane = .memory }
        } else {
            agentsRow
        }
        OpensRow(title: "Mail and calendar", tip: .mail) {
            CalendarReview.shared.schedule = false
            model.pane = .alerts
        }
        // What's wrong there shows here, or nobody would look; and where
        // Lively went once it's on.
        OpensRow(title: "More", value: model.livelyTrouble ? "Needs a look" : model.status?.settings.tier == .lively ? "Lively is on" : "", trouble: model.livelyTrouble, tip: .more) { model.pane = .more }
    }

    private var agentsRow: some View {
        OpensRow(title: "Agents", value: agents.words, trouble: agents.trouble, tip: .agents) { model.pane = .agents }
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
        case .system(let label, let url)?: (label, { Outside.open(url) })
        // The write's progress is on the board's own page.
        case .update? where firmwareWrite == .idle: ("Update it", { [self] in pane = .board; updateFirmware() })
        case .showSimulator?: ("Show it", showSimulator)
        case .update?, nil: nil
        }
        return PaneNotice(title: title, detail: device.detail, action: action, more: device.more)
    }
}

/// Where your agents show: down the side of the screen, or in the menu bar
/// alone, in one picture of your desktop.
private struct ShowMyAgents: View {
    @ObservedObject var model: AppModel
    @Environment(\.paneFold) private var fold

    var body: some View {
        let on = model.status?.settings.stack.on == true
        VStack(spacing: 10) {
            TinyDesktop(stack: on, color: model.color, size: fold < 2 ? 1 : 0.6)
                .animation(.boopSettle, value: on)
            HStack(spacing: Theme.gapTight) {
                choice("On the side", on, tip: .side) { model.change { $0.stack.on = true } }
                choice("Menu bar only", !on, tip: .menu) { model.change { $0.stack.on = false } }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Show my agents")
    }

    private func choice(_ title: String, _ on: Bool, tip: Tip, pick: @escaping () -> Void) -> some View {
        Button { withAnimation(.boopSettle) { pick() } } label: {
            Text(title).font(.deskTab.weight(on ? .bold : .semibold)).foregroundStyle(on ? Theme.ink : Theme.inkSoft)
                .frame(maxWidth: .infinity).frame(height: Theme.buttonTall)
                .chosen(on)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .explains(tip)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A small desktop, with its agents down the side or none.
struct TinyDesktop: View {
    let stack: Bool
    let color: Int
    /// Smaller, with little room on the page.
    var size: CGFloat = 1
    /// With the app open under its icon.
    var app = false

    var body: some View {
        // The menu bar is over the desktop and not on it, or the desktop's
        // edge would show round its corners.
        VStack(spacing: 0) {
            Color(hex: "#F6EFF3").frame(height: 15 * size)
            LinearGradient(stops: [.init(color: Color(hex: "#D9CBD6"), location: 0), .init(color: Color(hex: "#B3A4C4"), location: 0.5),
                                   .init(color: Color(hex: "#7D74A3"), location: 1)], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        // Over the desktop, never making it taller.
        .overlay(alignment: .topLeading) { window.padding(.leading, (app ? 20 : 52) * size).padding(.top, 34 * size) }
        .overlay(alignment: .topTrailing) {
            if stack {
                VStack(spacing: 3 * size) { ForEach(0..<3) { i in CutBoop(look: i < 2 ? .awake : .asleep, color: color, width: 30 * size) } }
                    .fixedSize()
                    .padding(.vertical, 10 * size).padding(.horizontal, 8 * size)
                    .background(Theme.night, in: UnevenRoundedRectangle(topLeadingRadius: 13 * size, bottomLeadingRadius: 13 * size, style: .continuous))
                    .padding(.top, 26 * size)
                    .transition(.move(edge: .trailing))
            }
        }
        .overlay(alignment: .topTrailing) {
            if app {
                VStack(spacing: 2 * size) {
                    CutBoop(look: SmallBoop(mood: "happy"), color: color, width: 15 * size, height: 15 * size)
                    desk
                }
                .padding(.trailing, 62 * size)
            } else if !stack {
                Image(nsImage: MenuBarIcon.image(.open)).renderingMode(.template).resizable().scaledToFit()
                    .foregroundStyle(Theme.night).frame(height: 11 * size)
                    .padding(.trailing, 60 * size).padding(.top, 2 * size)
            }
        }
        .frame(height: 138 * size)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityHidden(true)
    }

    /// The app, open: Boop over a page.
    private var desk: some View {
        VStack(spacing: 0) {
            CutBoop(look: SmallBoop(mood: "happy"), color: color, width: 42 * size)
                .frame(maxWidth: .infinity).frame(height: 48 * size)
                .background(LinearGradient(colors: [Color(hex: "#0C2846"), Color(hex: "#1D4A80")], startPoint: .top, endPoint: .bottom))
            VStack(alignment: .leading, spacing: 7 * size) {
                ForEach([52, 38, 46], id: \.self) { w in Capsule().fill(Color(hex: "#C3D2E3")).frame(width: w * size, height: 5 * size) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.white)
        }
        .frame(width: 75 * size, height: 102 * size)
        .clipShape(RoundedRectangle(cornerRadius: 8 * size, style: .continuous))
        .shadow(color: Color(hex: "#1E143C").opacity(0.3), radius: 6 * size, y: 4 * size)
    }

    /// An agent's window: a few lines of its work.
    private var window: some View {
        VStack(alignment: .leading, spacing: 9 * size) {
            Capsule().fill(Color(hex: "#596178")).frame(width: 70 * size, height: 5 * size)
            Capsule().fill(Color(hex: "#3C4356")).frame(width: 112 * size, height: 5 * size)
            Capsule().fill(Color(hex: "#3C4356")).frame(width: 92 * size, height: 5 * size)
            Capsule().fill(Color(hex: "#3C4356")).frame(width: 50 * size, height: 5 * size)
        }
        .padding(.leading, 14 * size).padding(.top, 16 * size)
        .frame(width: (app ? 140 : 176) * size, height: 86 * size, alignment: .topLeading)
        .background(Color(hex: "#20242F"))
        .clipShape(RoundedRectangle(cornerRadius: 8 * size, style: .continuous))
        .shadow(color: Color(hex: "#1E143C").opacity(0.3), radius: 6 * size, y: 4 * size)
    }
}

/// One of Boop's colours to pick, ringed once it's the one.
struct ColourDot: View {
    let color: BuddyColor
    let size: CGFloat
    let on: Bool

    var body: some View {
        Circle().fill(Color(hex: color.hex)).frame(width: size, height: size)
            // A soft shine, as Boop has.
            .overlay {
                Circle().fill(RadialGradient(colors: [.white.opacity(0.55), .white.opacity(0)], center: UnitPoint(x: 0.34, y: 0.26), startRadius: 0, endRadius: size * 0.375))
            }
            .overlay { if on { Circle().strokeBorder(Theme.ring, lineWidth: 2).padding(-5) } }
            .contentShape(Circle())
    }
}

/// Who Boop is: itself, large, its name, and its eight colours.
struct ColourPane: View {
    @ObservedObject var model: AppModel
    @FocusState private var nameFocused: Bool

    /// Beside each other, the ones most alike.
    private static let order = ["Blue", "Ocean", "Indigo", "Berry", "Forest", "Slate", "Graphite", "Pearl"]
    static let colors = order.compactMap { name in BuddyColor.all.first { $0.name == name } }

    var body: some View {
        SettingsPage(model: model, title: "Name and colour",
                     look: DeskLook(height: 292, boop: 184, foot: 228, light: model.ownLight, glow: 222, strength: 0.6, still: model.atRest)) {
            // As tall while you type, so the colours stay where they are.
            DeskRows { nameRow.frame(minHeight: Theme.rowTall) }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 4), spacing: 18) {
                ForEach(Self.colors) { swatch($0) }
            }
        }
        // Its still looks in each, so a colour you pick shows at once.
        .onAppear { SlimeStills.shared.want(Self.colors.map { SmallBoop(mood: "calm").snapshot(color: $0.id) }) }
    }

    /// What the world made of the name, when it isn't the name itself.
    private var nameTaken: String? {
        guard model.status?.settings.worldOn != false, let link = model.status?.world?.link else { return nil }
        if link.nameHidden { return "The world didn’t take it, so others see “a buddy”" }
        return link.shownName.flatMap { $0 == model.name ? nil : "Others see “\($0)”" }
    }

    /// Its name, changed in its own row; Esc leaves it as it was.
    private var nameRow: some View {
        let draft = model.renameDraft, issue = model.renameError ?? draft.flatMap(BuddyName.issue)
        return DeskRow(title: "Name", sub: draft == nil ? nameTaken : issue ?? "Once a week", trouble: issue != nil) {
            if let draft {
                RowField(title: "Name", text: Binding(get: { draft }, set: {
                    model.renameDraft = BuddyName.edited($0)
                    model.renameError = nil
                }), focus: $nameFocused, submit: saveName)
                    .frame(width: 150)
                    .onExitCommand(perform: keepName)
                Button("Save", action: saveName).buttonStyle(.deskSmall(.ink))
                    .disabled(!BuddyName.valid(draft) || BuddyName.trimmed(draft) == model.name)
            } else {
                Button {
                    model.renameDraft = model.name
                    model.renameError = nil
                    nameFocused = true
                } label: {
                    if model.status?.nextRename == nil { Opens(value: model.name) } else { Text(model.name).font(.deskRow).foregroundStyle(Theme.inkSoft) }
                }
                .buttonStyle(.plain)
                .disabled(model.status?.nextRename != nil)
                .help(model.status?.nextRename.map { "You can change it on \($0.formatted(.dateTime.day().month(.wide)))" } ?? "Give \(model.name) a new name")
                .accessibilityLabel("Change its name, \(model.name)")
            }
        }
    }

    private func keepName() {
        model.renameDraft = nil
        model.renameError = nil
    }

    private func saveName() {
        guard let draft = model.renameDraft, BuddyName.valid(draft) else { return }
        guard BuddyName.trimmed(draft) != model.name else { return keepName() }
        model.rename(draft) { why in
            model.renameError = why
            if why == nil { model.renameDraft = nil }
        }
    }

    // MARK: The colours

    private func swatch(_ c: BuddyColor) -> some View {
        let on = c.id == model.color
        return Button { model.change { $0.color = c.id } } label: {
            VStack(spacing: Theme.gapSnug) {
                ColourDot(color: c, size: 40, on: on)
                Text(c.name).font(on ? .deskLine.weight(.semibold) : .deskLine).foregroundStyle(on ? Theme.ink : Theme.inkSoft)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(c.name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
