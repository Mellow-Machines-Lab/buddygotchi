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
        SettingsPage(model: model, title: "More") {
            DeskRows {
                if let status = model.status { buddy(status) }
                loginRow
                OpensRow(title: "Report a bug", tip: .bug, open: model.reportBug)
                // Only the everyday Boop uninstalls; a copy on another folder
                // would ask and then do nothing.
                if model.ownsHooks { OpensRow(title: "Uninstall", tip: .uninstall, open: model.uninstall) }
            }
        }
    }

    @ViewBuilder private func buddy(_ status: Runtime.Status) -> some View {
        nameRow
        if status.world != nil { worldRow }
        // With no link there's no body to choose between.
        if model.showsSimulatorSwitch, model.link != .none {
            DeskRow(title: "\(model.name) on this Mac", tip: .mac) {
                HStack(spacing: Theme.gapMid) {
                    if model.usingSimulator {
                        Button("Show", action: model.showSimulator).buttonStyle(.desk(.soft, height: 36))
                            .help("Bring \(model.name) back onto your screen")
                    }
                    Toggle("\(model.name) on this Mac", isOn: Binding(get: { model.usingSimulator }, set: { model.use($0 ? .simulator : .board) }))
                        .toggleStyle(.boop).labelsHidden()
                }
            }
        }
        // A trial of the learned feelings, for `make dev` alone.
        if CommandLine.arguments.contains("--debug") {
            DeskRow(title: "Learned feelings") {
                Toggle("Learned feelings", isOn: Binding(get: { status.settings.learnedFeelings }, set: { model.runtime?.setLearnedFeelings($0) }))
                    .toggleStyle(.boop).labelsHidden()
            }
        }
        if !model.usingSimulator {
            OpensRow(title: "Board", value: board.words, trouble: board.trouble, tip: .board) { model.pane = .board }
            placeRow(status)
        }
        if status.settings.tier == .lively {
            OpensRow(title: "Voice key", value: status.speechTrouble == LiveSpeaker.noKey ? "None" : status.speechTrouble == nil ? "On" : "Needs a look",
                     trouble: status.speechTrouble != nil && status.speechTrouble != LiveSpeaker.noKey, tip: .voice) { model.pane = .voice }
            OpensRow(title: "Lively", value: status.writerSignedOut || status.writerTrouble != nil ? "Needs a look" : "On",
                     trouble: status.writerSignedOut || status.writerTrouble != nil, tip: .lively) { model.pane = .lively }
        }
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

    private var nameRow: some View {
        let draft = model.renameDraft, issue = model.renameError ?? draft.flatMap(BuddyName.issue)
        return DeskRow(title: "Name", sub: draft == nil ? nameTaken : issue ?? "Once a week", trouble: issue != nil, tip: .name) {
            if draft == nil {
                Button(model.name) {
                    model.renameDraft = model.name
                    model.renameError = nil
                    nameFocused = true
                }
                .buttonStyle(.desk(.soft, height: 36))
                .disabled(model.status?.nextRename != nil)
                .help(model.status?.nextRename.map { "You can change it on \($0.formatted(.dateTime.day().month(.wide)))" } ?? "Give \(model.name) a new name")
                .accessibilityLabel("Change its name, \(model.name)")
            }
        } below: {
            if let draft {
                HStack(spacing: Theme.gapSnug) {
                    RowField(title: "Name", text: Binding(get: { draft }, set: {
                        model.renameDraft = BuddyName.edited($0)
                        model.renameError = nil
                    }), focus: $nameFocused, submit: saveName)
                    Button("Save", action: saveName).buttonStyle(.desk(.ink, height: 36))
                        .disabled(!BuddyName.valid(draft) || BuddyName.trimmed(draft) == model.name)
                    Button("Cancel") {
                        model.renameDraft = nil
                        model.renameError = nil
                    }
                    .buttonStyle(.desk(.soft, height: 36))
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

    // MARK: The rest

    /// Where Boop sits beside your screen (`Anchor`): it follows your
    /// pointer from there, and turns to your Mac when an agent needs you.
    /// Not known until you show it. What it notices of you there (that
    /// you type, scroll or listen, never what) has no switch: it's Boop.
    private func placeRow(_ status: Runtime.Status) -> some View {
        let known = status.settings.anchor != nil && !status.anchorGone
        return DeskRow(title: "Where \(model.name) sits",
                       sub: status.placing ? "Move your pointer to the edge of your screen nearest \(model.name), then tap \(model.name)"
                           : status.anchorGone ? "Your screens changed, so show it again" : nil, trouble: status.anchorGone, tip: .sits) {
            Button(status.placing ? "Cancel" : known ? "Show again" : "Show", action: model.showWhereBoopSits).buttonStyle(.desk(.soft, height: 36))
        }
    }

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
                Button("Open") { NSWorkspace.shared.open(LoginItem.settingsURL) }.buttonStyle(.desk(.soft, height: 36))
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
            Button(yes, action: act).buttonStyle(.desk(.danger, height: 36))
            Button(no, action: keep).buttonStyle(.desk(.soft, height: 36))
        }
        .padding(.bottom, Theme.gapTight)
    }
}

/// The board, a page under More: how it's connected, and its firmware.
struct BoardPane: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let device = model.device
        // The one board Boop takes over Bluetooth, once it has met one.
        let paired = model.link == .bluetooth ? model.status?.settings.board : nil
        SettingsPage(model: model, title: "Board") {
            DeskRows {
                DeskRow(title: device.trouble ?? (device.connected ? "Connected" : "Not connected"), sub: device.detail,
                        trouble: device.trouble != nil, more: device.more) {
                    // Reconnecting can't help while Boop isn't running or Bluetooth is off.
                    if model.link != .none, let status = model.status, status.linkTrouble == nil {
                        Button("Reconnect") { model.runtime?.reconnectDevice() }.buttonStyle(.desk(.soft, height: 36))
                    }
                }
                if let paired {
                    DeskRow(title: BoopDevice.advertised(paired) ?? paired, sub: "\(model.name) only talks to this one") {
                        Button("Unpair") { model.runtime?.forgetBoard() }.buttonStyle(.desk(.soft, height: 36))
                            .help("Take any board, and keep to the next one tapped")
                    }
                }
                if model.firmwareOffer != nil || model.firmwareWrite != .idle { firmware }
            }
        }
    }

    /// Newer firmware for the board, which the app writes over USB.
    private var firmware: some View {
        let version = model.firmwareOffer?.version ?? ""
        let (title, sub, trouble): (String, String, Bool) = switch model.firmwareWrite {
        case .idle: ("Update to \(version)", "Plug it into this Mac. Takes half a minute.", false)
        case .writing: ("Updating the board", "Keep the cable in", false)
        case .done(let v): ("Updated to \(v)", "It’s starting again", false)
        case .failed(let why): ("The board didn’t update", why.capitalisedFirst, true)
        }
        return DeskRow(title: title, sub: sub, trouble: trouble) {
            switch model.firmwareWrite {
            case .idle: Button("Update", action: model.updateFirmware).buttonStyle(.desk(.ink, height: 36))
            case .failed: Button("Try again", action: model.updateFirmware).buttonStyle(.desk(.ink, height: 36))
            case .writing, .done: EmptyView()
            }
        } below: {
            if case .writing(let done) = model.firmwareWrite { LevelBar(part: done).padding(.bottom, Theme.gapSnug) }
        }
    }
}

/// The key Boop's live voice needs, a page under More.
struct VoicePane: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let trouble = model.status?.speechTrouble
        SettingsPage(model: model, title: "Voice key") {
            KeyRow(title: "ElevenLabs", detail: "\(model.name) says its own lines out loud with it. The key stays in your Keychain.",
                   trouble: trouble == LiveSpeaker.noKey ? nil : trouble,
                   docs: ("Get a key", AppModel.speechKeys), read: model.readSpeechKey, save: model.saveSpeechKey)
        }
    }
}
