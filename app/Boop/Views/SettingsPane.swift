import AgentHooks
import BoopKit
import SwiftUI

/// Settings, inside the window: where Boop lives, the sidebar, the volume,
/// and five pages. What only some need (the world, uninstalling)
/// waits under More. Until Boop is lively, it offers that itself, in the one
/// box on the page: turned on, it's a row under More. Boop explains whatever
/// you point at (`Tip`). When its board has trouble, that's at the top.
struct SettingsPane: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let trouble = model.boardTrouble
        SettingsPage(model: model, title: "Settings", folds: 3, from: trouble != nil ? 2 : offers ? 1 : 0, foot: "") {
            // Its band starts under the sheet's round corners.
            if let trouble { NoticeBox(notice: trouble).padding(.top, Theme.gapSnug) }
            if model.status != nil {
                if offers { offer }
                if model.homes.count > 1 { HomePicker(model: model) }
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
            // The page of the one it lives on.
            switch model.home {
            case .mac: EmptyView()
            case .gadget: OpensRow(title: "My gadget", value: gadget.words, trouble: gadget.trouble, tip: .board) { model.pane = .board }
            case .screen:
                DeskRow(title: "\(model.name) on your screen", tip: .mac) {
                    Button("Show", action: model.showSimulator).buttonStyle(.deskSmall(.soft)).help("Bring \(model.name) back onto your screen")
                }
            }
            DeskRow(title: "Sidebar", sub: "Your agents, at the side of your screen", tip: .side) {
                Toggle("Sidebar", isOn: Binding(get: { settings.stack.on }, set: { on in model.change { $0.stack.on = on } }))
                    .toggleStyle(.boop).labelsHidden()
            }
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

    private var gadget: (words: String, trouble: Bool) {
        if model.firmwareOffer != nil, model.firmwareWrite == .idle { return ("Update ready", false) }
        let device = model.device
        return device.trouble != nil ? ("Needs a look", true) : (device.connected ? "Connected" : "Not connected", false)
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

/// Where Boop lives, each place a picture.
private struct HomePicker: View {
    @ObservedObject var model: AppModel
    @Environment(\.paneFold) private var fold

    var body: some View {
        let homes = model.homes
        VStack(alignment: .leading, spacing: fold < 2 ? Theme.gapSnug : Theme.gapTight) {
            Text("\(model.name) lives on").font(.deskHeading).lineLimit(1)  // cut: a long name, whole on the way in
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: Theme.gapSnug) { ForEach(homes, id: \.self) { choice($0, narrow: homes.count > 2) } }
        }
        .accessibilityElement(children: .contain)
    }

    private func choice(_ home: AppModel.Home, narrow: Bool) -> some View {
        let on = model.home == home
        return Button { withAnimation(.boopSettle) { model.live(on: home) } } label: {
            VStack(spacing: Theme.gapTight) {
                // Its trouble needs the room more.
                if fold < 3 {
                    HomePicture(home: home, color: model.color, size: narrow || fold == 2 ? 0.4 : 0.5, narrow: narrow)
                        .frame(height: fold == 2 ? 48 : 80)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                Text(home.title).font(.deskTab.weight(on ? .bold : .semibold)).foregroundStyle(on ? Theme.ink : Theme.inkSoft).fixedSize()
            }
            .padding(.horizontal, Theme.gapSnug).padding(.vertical, fold < 2 ? Theme.gapSnug : 6)
            .frame(maxWidth: .infinity)
            .tile(on: on)
        }
        .buttonStyle(.plain)
        .explains(home.tip)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

extension AppModel.Home {
    var title: String {
        switch self {
        case .mac: "This Mac"
        case .gadget: "My gadget"
        case .screen: "On screen"
        }
    }

    var tip: Tip {
        switch self {
        case .mac: .here
        case .gadget: .board
        case .screen: .mac
        }
    }
}

/// A small picture of where Boop lives: your desktop with the app open,
/// its gadget on your desk, or a board on your screen. It fills its frame.
struct HomePicture: View {
    let home: AppModel.Home
    let color: Int
    var size: CGFloat = 1
    /// No room for a window beside the app's.
    var narrow = false

    var body: some View {
        Group {
            switch home {
            case .mac: desktop
            case .gadget:
                VStack(spacing: 0) {
                    Color(hex: "#E3D3C4")
                    Color(hex: "#C8A98C").frame(height: 34 * size)
                }
                .overlay { board }
            case .screen: wallpaper.overlay { board }
            }
        }
        .accessibilityHidden(true)
    }

    private var wallpaper: some View {
        LinearGradient(stops: [.init(color: Color(hex: "#D9CBD6"), location: 0), .init(color: Color(hex: "#B3A4C4"), location: 0.5),
                               .init(color: Color(hex: "#7D74A3"), location: 1)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private var board: some View {
        CutBoop(look: SmallBoop(mood: "happy"), color: color, width: 74 * size)
            .frame(width: 104 * size, height: 86 * size)
            .background(Theme.night, in: RoundedRectangle(cornerRadius: 17 * size, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 21 * size, style: .continuous).strokeBorder(Color(hex: "#2A2E37"), lineWidth: 4 * size).padding(-4 * size))
            .shadow(color: Color(hex: "#14100A").opacity(0.3), radius: 5 * size, y: 4 * size)
    }

    private var desktop: some View {
        // The menu bar is over the desktop and not on it, or the desktop's
        // edge would show round its corners.
        VStack(spacing: 0) {
            Color(hex: "#F6EFF3").frame(height: 15 * size)
            wallpaper
        }
        // Over the desktop, never making it taller.
        .overlay(alignment: .topLeading) { if !narrow { window.padding(.leading, 20 * size).padding(.top, 34 * size) } }
        .overlay(alignment: narrow ? .top : .topTrailing) {
            VStack(spacing: 2 * size) {
                CutBoop(look: SmallBoop(mood: "happy"), color: color, width: 15 * size, height: 15 * size)
                app
            }
            .padding(.trailing, narrow ? 0 : 36 * size)
        }
    }

    /// The app, open: Boop over a page.
    private var app: some View {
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
            Capsule().fill(Color(hex: "#596178")).frame(width: 60 * size, height: 5 * size)
            ForEach([96, 80, 44], id: \.self) { w in Capsule().fill(Color(hex: "#3C4356")).frame(width: w * size, height: 5 * size) }
        }
        .padding(.leading, 12 * size).padding(.top, 14 * size)
        .frame(width: 122 * size, height: 82 * size, alignment: .topLeading)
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
