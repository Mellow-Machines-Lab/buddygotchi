import BoopKit
import SwiftUI

/// Settings' last page: what most people set once or never. Who the buddy
/// is (its name and colour), its live voice, its body and the body's
/// firmware, and the app itself.
struct MorePane: View {
    @ObservedObject var model: AppModel
    var maxHeight: CGFloat
    @FocusState private var nameFocused: Bool
    /// The world's switch was turned off: it asks before it leaves.
    @ViewState private var leavingWorld = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PaneTitle("More") { model.goBack() }
            FittedScroll(maxHeight: maxHeight) {
                VStack(alignment: .leading, spacing: Theme.gapSection) {
                    if let status = model.status {
                        PaneSection(model.name) { buddy(status) }
                    } else {
                        NoteCard("\(model.name) isn't running, so you can't change its name or colour yet.")
                    }
                    PaneSection("Body") { Card(padding: Card<EmptyView>.rows) { VStack(spacing: 0) { bodyRows } } }
                    PaneSection("App") { app }
                }
                .padding(.horizontal, Theme.gutter)
                .padding(.bottom, Theme.gutter)
            }
        }
    }

    private func buddy(_ status: Runtime.Status) -> some View {
        Card(padding: Card<EmptyView>.rows) {
            VStack(spacing: 0) {
                nameRow
                RowDivider()
                colorRow
                if status.world != nil {
                    RowDivider()
                    worldRow
                }
                // Only Lively speaks live.
                if status.settings.tier == .lively {
                    RowDivider()
                    KeyRow(title: "Live voice", icon: "waveform",
                           detail: "\(model.name) says its own words out loud with an ElevenLabs key, which stays in your Keychain. Without one it keeps its recorded voice.",
                           trouble: status.speechTrouble == LiveSpeaker.noKey ? nil : status.speechTrouble,
                           docs: ("Get a key", AppModel.speechKeys), read: model.readSpeechKey, save: model.saveSpeechKey)
                }
            }
        }
    }

    private var worldOff: Bool { model.status?.settings.worldOn == false }

    /// Whether the buddy is in the world. Leaving can't be undone (the
    /// server deletes the buddy), so it asks first.
    private var worldRow: some View {
        let name = model.name
        return SettingRow(icon: "globe", title: "In the world",
                          detail: leavingWorld ? "Leave the world? Others stop seeing \(name), and its medals and place there are gone for good. You can join again as new."
                              : worldOff ? "Off. Nothing is shared, and other buddies can't see \(name)."
                              : "\(name) is there with everyone's buddies. They see its name, its level and what it's doing, never your work.") {
            Toggle("In the world", isOn: Binding(get: { !worldOff && !leavingWorld }, set: { on in
                if on, worldOff { model.change { $0.answerWorld(join: true) } }
                leavingWorld = !on
            }))
            .toggleStyle(.boop).labelsHidden()
        } below: {
            if leavingWorld {
                HStack(spacing: Theme.gutter) {
                    Button("Leave") {
                        leavingWorld = false
                        model.change { $0.answerWorld(join: false) }
                    }
                    .buttonStyle(.wordLink(Theme.clayInk))
                    Button("Stay") { leavingWorld = false }.buttonStyle(.wordLink(Theme.inkSoft))
                }
            }
        }
    }

    /// Where the name is seen: by other buddies in the world, under the
    /// name the world took, and in which region.
    private var nameSeen: String {
        let name = model.name
        guard !worldOff, let world = model.status?.world else { return "\(name)'s name, here and on its board." }
        if world.link.nameHidden { return "The world didn't take “\(name)”, so other buddies see “a buddy”." }
        let shown = world.link.shownName ?? name
        let region = World.Region(offset: world.utcOffset)?.within
        return "Other buddies see “\(shown)”" + (region.map { ", and that you're \($0)." } ?? ".")
    }

    @ViewBuilder private var nameRow: some View {
        if let draft = model.renameDraft {
            SettingRow(icon: "character.cursor.ibeam", title: "Name",
                       detail: model.renameError ?? BuddyName.issue(draft) ?? (worldOff ? "Once a week." : "Once a week. Other buddies see the new name too."),
                       detailTone: model.renameError ?? BuddyName.issue(draft) == nil ? Theme.inkSoft : Theme.clayInk) {
                EmptyView()
            } below: {
                HStack(spacing: Theme.gapSnug) {
                    RowField(title: "Name", text: Binding(get: { draft }, set: {
                        model.renameDraft = BuddyName.edited($0)
                        model.renameError = nil
                    }), focus: $nameFocused, submit: saveName)
                    Button("Save", action: saveName).buttonStyle(.row)
                        .disabled(!BuddyName.valid(draft) || BuddyName.trimmed(draft) == model.name)
                    Button("Cancel") {
                        model.renameDraft = nil
                        model.renameError = nil
                    }
                    .buttonStyle(.quiet).font(.detailStrong)
                }
            }
        } else {
            SettingRow(icon: "character.cursor.ibeam", title: "Name", detail: nameSeen) {
                if let next = model.status?.nextRename {
                    // Once a week: the button says when.
                    Button("Rename on \(next.formatted(.dateTime.day().month(.abbreviated)))") {}
                        .buttonStyle(.row).disabled(true)
                        .help("\(model.name) can have a new name once a week.")
                } else {
                    Button("Rename…") {
                        model.renameDraft = model.name
                        model.renameError = nil
                        nameFocused = true
                    }
                    .buttonStyle(.row)
                    .help("Give \(model.name) a new name")
                }
            }
        }
    }

    private func saveName() {
        guard let draft = model.renameDraft, BuddyName.valid(draft) else { return }
        guard BuddyName.trimmed(draft) != model.name else { return model.renameDraft = nil }
        model.rename(draft) { why in
            model.renameError = why
            if why == nil { model.renameDraft = nil }
        }
    }

    // MARK: Body

    @ViewBuilder private var bodyRows: some View {
        let device = model.device
        // The one board Boop takes over Bluetooth, once it has met one.
        let board = model.link == .bluetooth ? model.status?.settings.board : nil
        SettingRow(icon: "rectangle.inset.filled", title: "Body",
                   // With trouble, the strip at the top says it in full.
                   detail: (device.trouble != nil ? device.short : device.detail)
                       + (board.map { " \(model.name) talks only to \(BoopDevice.advertised($0) ?? $0)." } ?? ""),
                   detailTone: device.trouble != nil ? Theme.clayInk : device.connected ? Theme.sageInk : Theme.inkSoft,
                   more: device.trouble != nil ? nil : device.more) {
            HStack(spacing: Theme.gapSnug) {
                if board != nil {
                    Button("Unpair") { model.runtime?.forgetBoard() }.buttonStyle(.row)
                        .help("Let \(model.name) take any board, and remember the next one tapped")
                }
                // Reconnecting can't help while Boop isn't running or Bluetooth is off.
                if model.link != .none, let status = model.status, status.linkTrouble == nil {
                    Button("Reconnect") { model.runtime?.reconnectDevice() }.buttonStyle(.row)
                        .help("Drop the connection and look for \(model.name)'s body again now")
                }
            }
        }
        if model.status != nil, !model.usingSimulator {
            RowDivider()
            placeRow
        }
        // Newer firmware for the board, which the app writes over USB.
        if model.firmwareOffer != nil || model.firmwareWrite != .idle {
            RowDivider()
            firmwareRow
        }
        // A body on the screen (the simulator) is one to choose, on or
        // off, in a build that has it; with no link (`--link none`) there's
        // nothing to choose between.
        if AppModel.offersSimulator, model.link != .none {
            RowDivider()
            SettingRow(icon: "macwindow", title: "On your screen", detail: simulatorDetail) {
                HStack(spacing: Theme.gapSnug) {
                    if model.usingSimulator {
                        Button("Show") { model.showSimulator() }.buttonStyle(.row)
                            .help("Bring \(model.name) back onto your screen")
                    }
                    Toggle("On your screen", isOn: Binding(get: { model.usingSimulator }, set: { model.use($0 ? .simulator : .board) }))
                        .toggleStyle(.boop).labelsHidden()
                        .help(model.usingSimulator ? "Go back to \(model.name)'s board" : "Put \(model.name) on your screen, from now on")
                }
            }
        }
    }

    /// Where Boop sits beside your screen (`Anchor`): it follows your
    /// pointer from there, and turns to your Mac when an agent needs you.
    /// Not known until you show it. What it notices of you there (that
    /// you type, scroll or listen, never what) has no switch: it's Boop.
    private var placeRow: some View {
        let status = model.status, name = model.name
        let gone = status?.anchorGone == true
        let detail = status?.placing == true
            ? "Move your pointer to the spot on your screen nearest \(name), then tap \(name)."
            : gone ? "Your screens changed. Show \(name) where it sits again, and it follows your pointer."
            : "\(name) follows your pointer, and turns to your screen when an agent needs you."
        let title = gone ? "Show \(name) where it sits again" : "Show \(name) where it sits"
        return SettingRow(icon: "cursorarrow.rays", title: title, detail: detail) {
            Button(status?.placing == true ? "Cancel" : status?.settings.anchor != nil && !gone ? "Again" : "Show") { model.showWhereBoopSits() }
                .buttonStyle(.row)
        }
    }


    /// Eight swatches: the buddy's colour, on the board and in the world.
    private var colorRow: some View {
        let now = model.status?.settings.color ?? 0
        return SettingRow(icon: "paintpalette", title: "Colour",
                          detail: "\(model.name) is \(BuddyColor.of(now).name.lowercased())." + (worldOff ? "" : " Others in the world see it too.")) {
            EmptyView()
        } below: {
            HStack(spacing: Theme.gapSnug) {
                ForEach(BuddyColor.all) { c in
                    Button { model.change { $0.color = c.id } } label: {
                        Circle().fill(Color(hex: c.hex)).frame(width: 22, height: 22)
                            .overlay(Circle().strokeBorder(Theme.ink, lineWidth: c.id == now ? 2 : 0).padding(-3))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(c.name)
                    .accessibilityAddTraits(c.id == now ? .isSelected : [])
                }
            }
            .padding(.vertical, Theme.gapTight)
        }
    }

    // MARK: App

    private var app: some View {
        Card(padding: Card<EmptyView>.rows) {
            VStack(spacing: 0) {
                loginRow
                RowDivider()
                SettingRow(icon: "ladybug", title: "Report a bug",
                           detail: "Zips up what \(model.name) saw, to email to the Boop team.") {
                    Button("Report…") { model.reportBug() }.buttonStyle(.row)
                        .help("Say what went wrong. Boop makes a report and opens an email to attach it to")
                }
                RowDivider()
                // Only the everyday Boop uninstalls; a copy on another folder says
                // so rather than ask and then do nothing.
                SettingRow(icon: "trash", title: "Uninstall",
                           detail: model.ownsHooks ? "Takes \(model.name) out of your agents and off this Mac. Its memory stays."
                                                   : "Only the everyday Boop uninstalls. This copy runs on a folder of its own.") {
                    Button("Uninstall…") { model.uninstall() }.buttonStyle(.row).disabled(!model.ownsHooks)
                }
            }
        }
    }

    /// What the row for a body on the screen says: whether it's in use.
    private var simulatorDetail: String {
        model.usingSimulator ? "\(model.name) lives on your screen, not on its board. Drag it by its edge, or right-click it for more."
            : "No board here? \(model.name) can live on your screen instead."
    }

    private var firmwareRow: some View {
        let version = model.firmwareOffer?.version ?? ""
        let runs = model.status?.device.map { "\(model.name)'s body runs \($0.fw). " } ?? ""
        let (text, tone): (String, Color) = switch model.firmwareWrite {
        case .idle: (runs + "Plug it into this Mac with a USB cable, then update. It takes about half a minute.", Theme.inkSoft)
        case .writing(let done): ("Writing… \(Int(done * 100))%. Keep the cable in.", Theme.inkSoft)
        case .done(let v): ("Updated to \(v). \(model.name)'s body is starting it.", Theme.sageInk)
        case .failed(let why): ("Couldn't update: \(why)", Theme.clayInk)
        }
        return SettingRow(icon: "arrow.down.circle", title: version.isEmpty ? "Firmware" : "Update to \(version)",
                          detail: text, detailTone: tone) {
            // Outlined: an update is offered, not broken.
            switch model.firmwareWrite {
            case .idle: Button("Update") { model.updateFirmware() }.buttonStyle(.row)
            case .failed: Button("Try again") { model.updateFirmware() }.buttonStyle(.row)
            case .writing, .done: EmptyView()
            }
        }
    }

    private var loginRow: some View {
        let state = model.loginItemState
        let (text, tone): (String, Color) = if let why = model.loginItemError {
            ("Couldn't change it: \(why)", Theme.clayInk)
        } else {
            switch state {
            case .on: ("\(model.name) opens when you log in, so it's there for your agents.", Theme.inkSoft)
            case .off: ("\(model.name) only watches your agents while it's open.", Theme.inkSoft)
            case .needsApproval: ("Allow \(model.name) in System Settings, under General, Login Items.", Theme.clayInk)
            case .unavailable: ("Only Boop.app opens at login, and this copy isn't it. Turn this on in Boop.app.", Theme.inkSoft)
            }
        }
        return SettingRow(icon: "power", title: "Open at login", detail: text, detailTone: tone) {
            if state == .needsApproval {
                Button("Open") { NSWorkspace.shared.open(LoginItem.settingsURL) }.buttonStyle(.row)
            } else {
                Toggle("Open at login", isOn: Binding(get: { state == .on }, set: { model.setOpenAtLogin($0) }))
                    .toggleStyle(.boop).labelsHidden()
                    .disabled(state == .unavailable)
            }
        }
    }
}
