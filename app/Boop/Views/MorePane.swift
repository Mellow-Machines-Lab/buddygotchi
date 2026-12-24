import BoopKit
import SwiftUI

/// Settings' last page: what most people set once or never. Who the buddy
/// is, where it lives, how it talks, and the app itself.
struct MorePane: View {
    @ObservedObject var model: AppModel
    @FocusState private var nameFocused: Bool
    /// The world's switch was turned off: it asks before it leaves.
    @ViewState private var leavingWorld = false

    var body: some View {
        SettingsPage(model: model, title: "More", foot: versions) {
            DeskRows {
                if let status = model.status { buddy(status) }
                loginRow
                OpensRow(title: "Report a bug", tip: .bug, open: model.reportBug)
                // Only the everyday Boop uninstalls; a copy on another folder
                // would ask and then do nothing.
                if model.ownsHooks { OpensRow(title: "Uninstall Boop", tip: .uninstall, open: model.uninstall) }
            }
        }
    }

    /// On the screen its firmware is the app's own, with no version of its own.
    private var versions: String {
        "Boop \(BoopVersion.current)" + (model.usingSimulator ? "" : model.status?.device.map { " · firmware \($0.fw)" } ?? "")
    }

    @ViewBuilder private func buddy(_ status: Runtime.Status) -> some View {
        nameRow
        if !model.usingSimulator {
            OpensRow(title: "Board", value: board.words, trouble: board.trouble, tip: .board) { model.pane = .board }
        }
        // With no link there's no body to choose between.
        if model.showsSimulatorSwitch, model.link != .none {
            DeskRow(title: "\(model.name) on this Mac", tip: .mac) {
                HStack(spacing: Theme.gapMid) {
                    if model.usingSimulator {
                        Button("Show", action: model.showSimulator).buttonStyle(.deskSmall(.soft))
                            .help("Bring \(model.name) back onto your screen")
                    }
                    Toggle("\(model.name) on this Mac", isOn: Binding(get: { model.usingSimulator }, set: { model.use($0 ? .simulator : .board) }))
                        .toggleStyle(.boop).labelsHidden()
                }
            }
        }
        if status.settings.tier == .lively {
            let trouble = status.writerSignedOut || status.writerTrouble != nil
            OpensRow(title: "Lively", value: trouble ? "Needs a look" : "On", trouble: trouble, tip: .lively) { model.pane = .lively }
        }
        if status.world != nil { worldRow }
    }

    private var board: (words: String, trouble: Bool) {
        if model.firmwareOffer != nil, model.firmwareWrite == .idle { return ("Update ready", false) }
        let device = model.device
        return device.trouble != nil ? ("Needs a look", true) : (device.connected ? "Connected" : "Not connected", false)
    }

    // MARK: The world

    private var worldOff: Bool { model.status?.settings.worldOn == false }

    /// Whether the buddy is in the world. Leaving can't be undone (the
    /// server deletes the buddy), so it asks first.
    private var worldRow: some View {
        DeskRow(title: "In the world",
                sub: leavingWorld ? "Leave? \(model.name)’s medals and place there are gone for good. You can join again as new." : nil, tip: .world) {
            Toggle("In the world", isOn: Binding(get: { !worldOff && !leavingWorld }, set: { on in
                if on, worldOff { model.change { $0.answerWorld(join: true) } }
                leavingWorld = !on
            }))
            .toggleStyle(.boop).labelsHidden()
        } below: {
            if leavingWorld {
                AreYouSure(yes: "Leave", no: "Stay") {
                    leavingWorld = false
                    model.change { $0.answerWorld(join: false) }
                } keep: { leavingWorld = false }
            }
        }
    }

    // MARK: The name

    /// What the world made of the name, when it isn't the name itself.
    private var nameTaken: String? {
        guard !worldOff, let link = model.status?.world?.link else { return nil }
        if link.nameHidden { return "The world didn’t take it, so others see “a buddy”" }
        return link.shownName.flatMap { $0 == model.name ? nil : "Others see “\($0)”" }
    }

    /// Its name, changed in its own row; Esc leaves it as it was.
    private var nameRow: some View {
        let draft = model.renameDraft, issue = model.renameError ?? draft.flatMap(BuddyName.issue)
        return DeskRow(title: "Name", sub: draft == nil ? nameTaken : issue, trouble: issue != nil, tip: .name) {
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

    // MARK: The rest

    private var loginRow: some View {
        let state = model.loginItemState
        let sub: String? = if let why = model.loginItemError { "Couldn’t change it: \(why)" } else {
            switch state {
            case .on, .off: nil
            case .needsApproval: "Allow it in System Settings, under Login Items"
            case .unavailable: "Only Boop.app opens at login, and this copy isn’t it"
            }
        }
        return DeskRow(title: "Open at login", sub: sub, trouble: state != .unavailable && sub != nil, tip: .login) {
            if state == .needsApproval {
                Button("Open") { NSWorkspace.shared.open(LoginItem.settingsURL) }.buttonStyle(.deskSmall(.soft))
            } else {
                Toggle("Open at login", isOn: Binding(get: { state == .on }, set: { model.setOpenAtLogin($0) }))
                    .toggleStyle(.boop).labelsHidden()
                    .disabled(state == .unavailable)
            }
        }
    }
}

/// Yes or no, under a row that asks before it does something for good.
struct AreYouSure: View {
    let yes: String, no: String
    let act: () -> Void
    let keep: () -> Void

    var body: some View {
        HStack(spacing: Theme.gapSnug) {
            Button(yes, action: act).buttonStyle(.deskSmall(.danger))
            Button(no, action: keep).buttonStyle(.deskSmall(.soft))
        }
        .padding(.bottom, Theme.gapTight)
    }
}

/// The board, a page under More: whether it's well, where it sits and its
/// firmware, then what you can do about it.
struct BoardPane: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let device = model.device
        // The one board Boop takes over Bluetooth, once it has met one.
        let paired = model.link == .bluetooth ? model.status?.settings.board : nil
        let here = model.status?.device?.id ?? paired
        SettingsPage(model: model, title: "Board", look: scene) {
            DeskRows {
                DeskRow(title: device.trouble ?? here.map { BoopDevice.advertised($0) ?? $0 } ?? "No board yet",
                        sub: device.trouble != nil || !device.connected ? device.detail : "Connected \(device.detail.lowercasedFirst)",
                        trouble: device.trouble != nil, good: device.connected && device.trouble == nil, more: device.more) { EmptyView() }
                if let status = model.status { placeRow(status) }
                if model.firmwareOffer != nil || model.firmwareWrite != .idle {
                    firmware
                } else if let version = model.status?.device?.fw {
                    DeskRow(title: "Firmware") { Text(version).font(.deskRow).foregroundStyle(Theme.inkSoft).textSelection(.enabled) }
                }
                // Reconnecting can't help while Boop isn't running or Bluetooth is off.
                if model.link != .none, let status = model.status, status.linkTrouble == nil {
                    DoRow(title: "Reconnect") { model.runtime?.reconnectDevice() }
                }
                if paired != nil {
                    DoRow(title: "Unpair", note: "Then tap a board to pair it") { model.runtime?.forgetBoard() }
                }
            }
        }
    }

    /// On this page the board is Boop's home, so it's in one.
    private var scene: DeskLook {
        DeskLook(height: 108, boop: 74, foot: 87, middle: 276, light: model.ownLight, glow: 90, glowWidth: 240, onBoard: true, still: model.atRest)
    }

    /// Where Boop sits beside your screen (`Anchor`): it follows your
    /// pointer from there, and turns to your Mac when an agent needs you.
    /// Not known until you show it. What it notices of you there (that
    /// you type, scroll or listen, never what) has no switch: it's Boop.
    private func placeRow(_ status: Runtime.Status) -> some View {
        let known = status.settings.anchor != nil && !status.anchorGone
        return DeskRow(title: "Where \(model.name) sits",
                       sub: status.placing ? "Move your pointer to the edge of your screen nearest \(model.name), then tap \(model.name)"
                           : status.anchorGone ? "Your screens changed, so show it again" : nil, trouble: status.anchorGone) {
            Button(status.placing ? "Cancel" : known ? "Show again" : "Show", action: model.showWhereBoopSits).buttonStyle(.deskSmall(.soft))
        }
        .help(Tip.sits.words(model.name))
    }

    /// Newer firmware for the board, which the app writes over USB.
    private var firmware: some View {
        let version = model.firmwareOffer?.version ?? ""
        let (title, sub, trouble): (String, String, Bool) = switch model.firmwareWrite {
        case .idle: ("Firmware \(version)", "Plug it into this Mac. Half a minute.", false)
        case .writing: ("Updating the board", "Keep the cable in", false)
        case .done(let v): ("Updated to \(v)", "It’s starting again", false)
        case .failed(let why): ("The board didn’t update", why.capitalisedFirst, true)
        }
        return DeskRow(title: title, sub: sub, trouble: trouble) {
            switch model.firmwareWrite {
            case .idle: Button("Update", action: model.updateFirmware).buttonStyle(.deskSmall(.ink))
            case .failed: Button("Try again", action: model.updateFirmware).buttonStyle(.deskSmall(.ink))
            case .writing, .done: EmptyView()
            }
        } below: {
            if case .writing(let done) = model.firmwareWrite { LevelBar(part: done).padding(.bottom, Theme.gapSnug) }
        }
    }
}

/// What Lively says its lines with, a page under it: the recorded takes, or
/// ElevenLabs with your own key.
struct VoicePane: View {
    @ObservedObject var model: AppModel
    /// Picked here; nil, what's so.
    @ViewState private var picked: Bool?

    var body: some View {
        let trouble = model.status?.speechTrouble, live = picked ?? model.speaksWithKey
        SettingsPage(model: model, title: "Voice") {
            DeskRows {
                PickRow(title: "Recorded voice", on: !live) { pick(false) }
                PickRow(title: "ElevenLabs", sub: "Says its own lines out loud", on: live) { pick(true) }
            }
            if live {
                Text("Your key").font(.deskHeading).accessibilityAddTraits(.isHeader)
                KeyField(trouble: trouble == LiveSpeaker.noKey ? nil : trouble, docs: AppModel.speechKeys, read: model.readSpeechKey, save: model.saveSpeechKey)
                    .padding(.top, -6)
            }
        }
        .looksForSpeechKey(model)
    }

    /// Kept at once. With no key yet, the recorded voice speaks until there is one.
    private func pick(_ live: Bool) {
        withAnimation(.boopSettle) { picked = live }
        model.change { $0.liveVoice = live }
    }
}

extension AppModel {
    /// Lively speaks with your key, or would: it's what you chose, and
    /// there is one.
    var speaksWithKey: Bool { (status?.settings.liveVoice ?? true) && hasSpeechKey }
}

extension View {
    /// Whether a speech key is saved, read off the main thread as this shows.
    func looksForSpeechKey(_ model: AppModel) -> some View {
        task {
            let read = model.readSpeechKey
            model.hasSpeechKey = await Task.detached { read()?.isEmpty == false }.value
        }
    }
}
