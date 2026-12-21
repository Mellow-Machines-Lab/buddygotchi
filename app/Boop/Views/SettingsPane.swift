import AgentHooks
import BoopKit
import SwiftUI

enum SettingsTab: String, CaseIterable {
    case buddy = "My Boop", sound = "Sound & Display", connections = "Connections"

    var symbol: String {
        switch self {
        case .buddy: "sparkles"
        case .sound: "speaker.wave.2"
        case .connections: "link"
        }
    }
}

enum SettingsDetail: Hashable {
    case profile, world, services, privacy, memory, profileMemory, window, agent(Agent), mail, calendar, reminders, today

    var title: String {
        switch self {
        case .services: "Lively services"
        case .privacy: "App & Privacy"
        case .profile: "Boop"
        case .world: "World"
        case .memory, .profileMemory: "Memory"
        case .window: "Window controls"
        case .agent(let agent): agent.displayName
        case .mail: "Apple Mail"
        case .calendar: "Calendar"
        case .reminders: "Reminders"
        case .today: "Today"
        }
    }
}

struct SettingsLink: View {
    let label: String
    let action: () -> Void

    init(_ label: String, action: @escaping () -> Void) {
        self.label = label
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(label)
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
            }
            .font(.bodyMedium)
            .foregroundStyle(SettingsPane.accent)
            .frame(minHeight: Theme.target)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// One route per task, shared by the board window, popover and agenda.
struct SettingsPane: View {
    static let initialSize = NSSize(width: 816, height: 564)
    static let accent = Color(nsColor: NSColor(name: nil) { appearance in
        NSColor(hex: appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? "#A1D1FF" : "#16569B")
    })
    @ObservedObject var model: AppModel
    var close: () -> Void = {}
    @ObservedObject private var review = CalendarReview.shared
    @ObservedObject private var agenda = AgendaController.shared
    @ObservedObject private var mail = AgendaController.shared.mail
    @ObservedObject private var board = BoardWindow.shared
    @ViewState private var includeRunning = true
    private var tab: SettingsTab { model.settingsTab }
    private var detail: SettingsDetail? { model.settingsDetail }
    private var waiting: Bool { review.requestingAccess }
    private var hasApps: Bool {
        AppModel.offersSimulator || ProcessInfo.processInfo.arguments.contains("--snapshots")
    }
    /// "Forget about me" was pressed once: it asks before it forgets.
    @ViewState private var confirmingForget = false
    @ViewState private var addressSample = 0
    @ViewState private var editingJev = false
    @ViewState private var editingSpeech = false
    @FocusState private var nameFocused: Bool

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle().fill(Theme.hairline).frame(width: 1)
            if detail == .memory || detail == .profileMemory {
                MemoryPane(model: model, maxHeight: .infinity, onBack: back)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.gap) {
                        if detail != nil {
                            Button(action: back) { Label(tab.rawValue, systemImage: "chevron.left") }
                                .buttonStyle(.plain).foregroundStyle(Self.accent)
                                .keyboardShortcut("[", modifiers: .command)
                        }
                        HStack {
                            Text(detail?.title ?? tab.rawValue).font(.system(size: 22, weight: .bold, design: .rounded))
                            Spacer()
                            if tab == .buddy, detail == nil, let status = model.status {
                                if status.tier == .lively {
                                    TimelineView(.periodic(from: .now, by: 30)) { context in
                                        let phase = status.lively.phase(at: context.date)
                                        Label(phase.title, systemImage: phase.symbol)
                                            .font(.detailStrong).foregroundStyle(phase.tone)
                                    }
                                } else {
                                    Label("Standard", systemImage: "desktopcomputer").caption()
                                }
                            }
                        }
                        pages
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Theme.gutter)
                }
                .id(detail == .world && model.worldPick != nil ? "buddy-card" : detail?.title ?? tab.rawValue)
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.paper).foregroundStyle(Theme.ink).tint(Self.accent)
        .disabled(waiting)
        .background {
            Button("Close Settings") { if !waiting { close() } }
                .keyboardShortcut("w", modifiers: .command)
                .opacity(0).accessibilityHidden(true).allowsHitTesting(false)
        }
        .onExitCommand {
            guard !waiting else { return }
            if detail != nil { back() } else { close() }
        }
        .onChange(of: tab, initial: true) { previous, current in
            guard hasApps else { return }
            if current == .connections { review.enter() }
            else if previous == .connections { review.leave() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            guard !waiting, model.settingsShown else { return }
            model.refreshInBackground()
            if tab == .connections, hasApps { review.refresh() }
        }
        .onChange(of: detail) { _, _ in
            confirmingForget = false
            editingJev = false
            editingSpeech = false
            includeRunning = true
        }
        .onChange(of: model.status?.tier) { _, tier in
            if detail == .services, tier != .lively { back() }
        }
    }

    private func back() {
        switch detail {
        case .memory: model.settingsDetail = .privacy
        case .profileMemory: model.settingsDetail = .profile
        default: model.settingsDetail = nil
        }
    }

    private var issueCount: Int {
        let agents = Agent.allCases.filter {
            model.hookErrors[$0] != nil || model.hooks[$0] == .outdated
        }.count
        return agents + (mail.enabled && mail.needsAccess ? 1 : 0)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 44, height: 44)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.name).font(.system(size: 17, weight: .bold, design: .rounded)).fixedSize(horizontal: false, vertical: true)
                    Text("Settings").caption()
                }
            }
            .padding(.horizontal, 6).padding(.bottom, 16)
            ForEach(SettingsTab.allCases, id: \.self) { page in
                let selected = page == tab
                Button {
                    model.settingsDetail = nil
                    model.settingsTab = page
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: page.symbol).frame(width: 18)
                        Text(page.rawValue).font(.system(size: 13, weight: selected ? .semibold : .regular))
                        Spacer(minLength: 0)
                        if page == .connections, issueCount > 0 {
                            Text("\(issueCount)").font(.detailStrong).foregroundStyle(Theme.paper)
                                .padding(4).background(Theme.amberInk, in: Circle())
                                .accessibilityLabel("\(issueCount) need attention")
                        }
                    }
                    .padding(.horizontal, 10).frame(height: 39)
                    .foregroundStyle(selected ? Self.accent : Theme.ink)
                    .background(Self.accent.opacity(selected ? 0.16 : 0), in: RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
            }
            Spacer()
            Label(model.usingSimulator ? "On this Mac" : model.device.short, systemImage: model.usingSimulator ? "display" : "cpu")
                .caption().padding(8)
        }
        .padding(.horizontal, 10).padding(.vertical, 20)
        .frame(width: 190).frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.raised)
    }

    @ViewBuilder private var pages: some View {
        switch detail {
        case .profile: BoopPane(model: model, onMemory: { model.settingsDetail = .profileMemory })
        case .world: WorldPane(model: model)
        case .services: services
        case .privacy:
            memorySetting
            app
            Text("Boop \(BoopVersion.current)" + (model.usingSimulator ? "" : model.status?.device.map { " · firmware \($0.fw)" } ?? ""))
                .caption().textSelection(.enabled)
        case .window: windowOptions
        case .agent(let agent): agentDetails(agent)
        case .mail, .calendar, .reminders, .today:
            if let detail { ConnectionDetail(model: model, detail: detail) }
        case .memory, .profileMemory: EmptyView()
        case nil:
            switch tab {
            case .buddy:
                HStack(spacing: Theme.gapSnug) {
                    shortcut(.profile, icon: "heart", summary: profileSummary)
                    shortcut(.world, icon: "globe", summary: "Leaderboard & buddies")
                }
                buddy
                if model.status != nil { PaneSection("Personality & voice") { tier } }
                SettingsLink("App & Privacy") { model.settingsDetail = .privacy }
            case .sound:
                if model.device.trouble != nil { troubleStrip(model.device) }
                if let status = model.status {
                    sound
                    if let until = status.quietUntil {
                        HStack {
                            Text("Hushed until \(until.formatted(date: .omitted, time: .shortened))").caption()
                            Spacer()
                            Button("Resume sound") { model.runtime?.quietForAWhile(false) }.buttonStyle(.row)
                        }
                    }
                }
                PaneSection("Display") { display }
            case .connections:
                PaneSection("Agents") { agents }
                if hasApps { ConnectionApps(model: model, detail: $model.settingsDetail) }
            }
        }
    }

    /// The summaries use local state. Opening My Boop alone never asks
    /// World for the league or for another buddy’s profile.
    private var profileSummary: String {
        guard let status = model.status else { return "Mood & level" }
        let mood = CharacterPack.active.title(status.snapshot.mood, level: status.moodLevel)
        return status.growth.map { "Level \($0.level.formatted()) · \(mood)" } ?? mood
    }

    private func shortcut(_ destination: SettingsDetail, icon: String, summary: String) -> some View {
        Button { model.settingsDetail = destination } label: {
            Card(padding: 12) {
                HStack(spacing: Theme.gapSnug) {
                    Image(systemName: icon).foregroundStyle(Self.accent).frame(width: Theme.iconColumn)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(destination.title).font(.bodyStrong)
                        Text(summary).caption().fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.detailStrong).foregroundStyle(Self.accent)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
    }

    // MARK: Trouble

    /// The body's trouble, at full width, with its one fix: the rows below
    /// say only the short state.
    private func troubleStrip(_ device: AppModel.DeviceState) -> some View {
        Card(tone: Theme.clayInk) {
            HStack(alignment: .top, spacing: Theme.gapSnug) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.detail)
                    .foregroundStyle(Theme.clayInk)
                    .frame(width: Theme.iconColumn, height: SettingLine.firstLine)
                VStack(alignment: .leading, spacing: Theme.gapTight) {
                    Text(device.trouble ?? "").font(.bodyStrong).foregroundStyle(Theme.clayInk)
                        .frame(minHeight: SettingLine.firstLine)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(device.detail).font(.detail).foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if let more = device.more { MoreDetails(more) }
                    troubleFix(device.fix)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder private func troubleFix(_ fix: AppModel.DeviceState.Fix?) -> some View {
        switch fix {
        case .system(let label, let url)?:
            Button(label) { NSWorkspace.shared.open(url) }.buttonStyle(.row).padding(.top, Theme.gapTight)
        case .update?:
            // The write's progress is the firmware row's, under Advanced.
            Button("Update its firmware") {
                model.updateFirmware()
            }
            .buttonStyle(.row).padding(.top, Theme.gapTight)
            .disabled(model.firmwareWrite != .idle)
        case .showSimulator?:
            Button("Show it") { model.showSimulator() }.buttonStyle(.row).padding(.top, Theme.gapTight)
        case nil:
            EmptyView()
        }
    }

    // MARK: The buddy

    /// Its name and its colour. Not running, nothing of the buddy's can
    /// change: one note says so, in place of its three groups.
    @ViewBuilder private var buddy: some View {
        if model.status == nil {
            NoteCard("\(model.name) isn't running, so you can't change its name, talk or sound yet.")
        } else {
            Card(padding: Card<EmptyView>.rows) {
                VStack(spacing: 0) {
                    nameRow
                    RowDivider()
                    colorRow
                    RowDivider()
                    addressRow
                }
            }
        }
    }

    private var tier: some View {
        let now = model.status?.tier ?? .standard
        return Card(padding: 0) {
            VStack(spacing: 0) {
                SettingRow(icon: "wand.and.stars", title: "Mode",
                           detail: now == .standard ? "Local rules and recorded sounds." : nil) {
                    Segmented(label: "Mode", options: Tier.allCases.map { ($0, $0.title) },
                              chosen: Binding(get: { now }, set: { model.setTier($0) }))
                }
                if now == .lively, let status = model.status {
                    if let temperament = status.temperament {
                        RowDivider()
                        SettingRow(icon: "face.smiling", title: "Personality", detail: temperament.detail) {
                            Picker("Personality", selection: Binding(get: { temperament }, set: { model.setTemperament($0) })) {
                                ForEach(Temperament.allCases, id: \.self) { Text($0.title).tag($0) }
                            }.pickerStyle(.menu).labelsHidden()
                        }
                    }
                    RowDivider()
                    SettingRow(icon: "sparkles", title: "Lively services",
                               detail: "Jev receives context. ElevenLabs receives spoken lines.") {
                        SettingsLink("Manage") { model.settingsDetail = .services }
                    }
                }
            }
        }
    }

    @ViewBuilder private var services: some View {
        if let status = model.status {
            Card(padding: 0) {
                VStack(spacing: 0) {
                    LivelyView(status: status.lively, dirty: editingJev || editingSpeech,
                               muted: status.snapshot.vol == 0, runtime: model.runtime)
                    RowDivider()
                    KeyRow(title: "Jev API key", detail: "Save a key to choose \(model.name)’s personality.",
                           docs: ("Jev’s docs", AppModel.jevDocs), read: model.readKey, save: model.saveKey, editing: $editingJev)
                    RowDivider()
                    KeyRow(title: "ElevenLabs API key", icon: "waveform", detail: "Gives written lines a voice.",
                           docs: ("Get a key", AppModel.speechKeys), read: model.readSpeechKey, save: model.saveSpeechKey, editing: $editingSpeech)
                }
            }
            Text("Keys stay in Keychain. \(Tier.lively.about(model.name))").caption()
        }
    }

    private var sound: some View {
        Card(padding: 0) {
            VStack(spacing: 0) {
                volumeRow
                RowDivider()
                talkRow
                if hasApps {
                    RowDivider()
                    SettingRow(icon: "bell", title: "Personal alerts",
                               detail: "Mail, Calendar and Reminders. Quiet and mute silence both options.") {
                        Segmented(label: "Personal alerts", options: [(false, "Ding only"), (true, "Ding + voice")],
                                  chosen: Binding(get: { agenda.spoken }, set: { agenda.setSpoken($0) }))
                    }
                }
                RowDivider()
                SettingRow(icon: "exclamationmark.bubble", title: "Cuss",
                           detail: "Allow strong language in reactions and spoken mail alerts.") {
                    Toggle("Cuss", isOn: Binding(get: { model.status?.swearing ?? false }, set: { model.setSwearing($0) }))
                        .toggleStyle(.boop).labelsHidden()
                }
            }
        }
    }

    /// Where the name is seen: by other buddies in the world, under the
    /// name the world took, and in which region.
    private var nameSeen: String {
        let name = model.name
        guard let world = model.status?.world else { return "\(name)'s name, here and on its board." }
        if world.link.nameHidden { return "The world didn't take “\(name)”, so other buddies see “a buddy”." }
        let shown = world.link.shownName ?? name
        let region = World.Region(offset: world.utcOffset)?.name
        return "Other buddies see “\(shown)”" + (region.map { ", in \($0)." } ?? ".")
    }

    @ViewBuilder private var nameRow: some View {
        if let draft = model.renameDraft {
            SettingRow(icon: "character.cursor.ibeam", title: "Boop’s name",
                       detail: model.renameError ?? BuddyName.issue(draft) ?? "Once a week. Other buddies see the new name too.",
                       detailTone: model.renameError ?? BuddyName.issue(draft) == nil ? Theme.inkSoft : Theme.clayInk) {
                EmptyView()
            } below: {
                HStack(spacing: Theme.gapSnug) {
                    TextField("Name", text: Binding(get: { draft }, set: {
                        model.renameDraft = BuddyName.edited($0)
                        model.renameError = nil
                    }))
                    .font(.body)
                    .padding(.horizontal, Theme.gapSnug)
                    .frame(height: Theme.target)
                    .fieldBox(Theme.paper, radius: Theme.wellRadius, focus: $nameFocused)
                    .onSubmit { saveName() }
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
            SettingRow(icon: "character.cursor.ibeam", title: "Boop’s name", detail: nameSeen) {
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
                    .help("Give \(model.name) a new name, here, on its board and in the world")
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

    private var talkRow: some View {
        SettingRow(icon: "bubble.left", title: "Talk", detail: model.talk.about(model.name)) {
            Segmented(label: "Talk", options: Talk.allCases.map { ($0, $0.title) },
                      chosen: Binding(get: { model.talk }, set: { model.setTalk($0) }))
        }
    }

    @ViewBuilder private var addressRow: some View {
        if let status = model.status {
            let title = status.addressTitle.flatMap { AddressTitle.available.contains($0) ? $0 : nil }
            let frequency = status.addressFrequency
            let reason = model.usingSimulator && title != nil ? previewUnavailable(status) : nil
            SettingRow(icon: "person.crop.circle", title: "Call me",
                       detail: reason) {
                Picker("Call me", selection: Binding(get: { title }, set: { choice in
                    addressSample = 0
                    model.setAddress(choice, frequency: frequency)
                })) {
                    Text("Off").tag(AddressTitle?.none)
                    ForEach(AddressTitle.available, id: \.self) { choice in
                        Text(choice.title).tag(Optional(choice))
                    }
                }
                .pickerStyle(.menu).labelsHidden()
            } below: {
                if let title {
                    HStack(spacing: Theme.gapSnug) {
                        Segmented(label: "How often to say \(title.title)",
                                  options: AddressFrequency.allCases.map { ($0, $0.rawValue.capitalized) },
                                  chosen: Binding(get: { frequency }, set: { model.setAddress(title, frequency: $0) }))
                        if model.usingSimulator {
                            let samples = Runtime.ReactionPreview.allCases
                            let sample = samples[addressSample]
                            Spacer(minLength: 0)
                            Button("Try") {
                                model.previewAddress(sample)
                                addressSample = (addressSample + 1) % samples.count
                            }
                            .buttonStyle(.row)
                            .disabled(reason != nil)
                            .accessibilityLabel("Try \(sample.title.lowercased()) with \(title.title)")
                            .help(reason ?? "Try \(sample.title.lowercased()) with “\(title.title)”")
                        }
                    }
                }
            }
        }
    }

    private func previewUnavailable(_ status: Runtime.Status) -> String? {
        let state = status.snapshot
        if !status.connected { return "Show \(model.name) on your screen to try it." }
        if status.quietUntil != nil { return "Try it when Quiet ends." }
        if status.talk == .quiet { return "Set Talk to Normal to try it." }
        if state.vol == 0 { return "Turn up the volume to try it." }
        if state.attn != nil { return "Try it after you answer the request." }
        if state.onCall || state.speaking || status.listening || state.list != nil || state.doing == "asleep" {
            return "Try it when \(model.name) is free."
        }
        return nil
    }

    /// Where Boop sits beside your screen (`Anchor`): it follows your
    /// pointer from there, and turns to your Mac when an agent needs you.
    /// Not known until you show it.
    private var placeRow: some View {
        let status = model.status, name = model.name
        let gone = status?.anchorGone == true
        let detail = status?.placing == true
            ? "Move your pointer to the spot on your screen nearest \(name), then tap \(name)."
            : gone ? "Your screens changed. Show \(name) where it sits again, and it follows your pointer."
            : "\(name) follows your pointer, and turns to your screen when an agent needs you."
        let title = gone ? "Show \(name) where it sits again" : "Show \(name) where it sits"
        return SettingRow(icon: "cursorarrow.rays", title: title, detail: detail) {
            Button(status?.placing == true ? "Cancel" : status?.anchored == true && !gone ? "Again" : "Show") { model.showWhereBoopSits() }
                .buttonStyle(.row)
        }
    }


    /// Eight swatches: the buddy's colour, on the board and in the world.
    private var colorRow: some View {
        let now = model.status?.snapshot.color ?? 0
        return SettingRow(icon: "paintpalette", title: "Color", detail: BuddyColor.of(now).name) {
            HStack(spacing: Theme.gapSnug) {
                ForEach(BuddyColor.all) { c in
                    Button { model.setColor(c.id) } label: {
                        Circle().fill(Color(hex: c.hex)).frame(width: 22, height: 22)
                            .overlay(Circle().strokeBorder(Theme.ink, lineWidth: c.id == now ? 2 : 0).padding(-3))
                    }
                    .buttonStyle(.plain)
                    .help(c.name)
                    .accessibilityLabel(c.name)
                    .accessibilityAddTraits(c.id == now ? .isSelected : [])
                }
            }
            .padding(.vertical, Theme.gapTight)
        }
    }

    private var volumeRow: some View {
        let vol = model.status?.snapshot.vol ?? 6
        return SettingRow(icon: vol == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill", title: "Volume") {
            HStack(spacing: Theme.gapSnug) {
                StepSlider(value: Binding(get: { vol }, set: { model.setVolume($0) }), most: 10)
                    .frame(width: 120)
                    .accessibilityLabel("Volume")
                Text(vol == 0 ? "Off" : "\(vol)")
                    .font(.detailStrong.monospacedDigit())
                    .foregroundStyle(Theme.inkSoft)
                    .frame(width: Theme.target, alignment: .trailing)
            }
        }
    }

    // MARK: Agents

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
                Label("Restart open agent sessions to pick up the change.", systemImage: "arrow.clockwise")
                    .caption()
                    .padding(.leading, Theme.gap)
            }
        }
    }

    private func agentRow(_ agent: Agent, managing: Bool = false) -> some View {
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
                    ("Last activity \(last.formatted(date: .abbreviated, time: .shortened))", Theme.sageInk,
                     agent == .codex ? "Boop follows confirmed Codex questions while work continues." : nil)
                } else {
                    ("Connected · Waiting for activity", Theme.inkSoft,
                     agent == .codex
                        ? "Try a new Codex turn. If nothing arrives, check /hooks in the Codex CLI for changes to review."
                        : "I haven't heard from Claude Code since I opened. Try a new turn.")
                }
            case .outdated?: ("Needs a repair", Theme.clayInk, nil)
            case .unreadable(let why)?: ("Can't read its settings", Theme.clayInk, why)
            case .clientMissing?: ("Its hook helper is missing", Theme.clayInk, AppModel.clientMissing)
            case .hooksOff?: ("Its hooks are off in its own settings. Turn them on there.", Theme.clayInk, nil)
            default: ("Not connected", Theme.inkSoft, nil)
            }
        }
        return SettingRow(icon: agentSymbol(agent.rawValue), title: agent.displayName,
                          detail: text, detailTone: tone, more: managing ? more : nil) {
            if !managing {
                SettingsLink(health == .installed || !found ? "Manage" : "Set up") {
                    model.settingsDetail = .agent(agent)
                }.accessibilityLabel("Manage \(agent.displayName)")
            } else {
                switch health {
                case .installed?:
                    Button("Disconnect") { model.remove(agent) }.buttonStyle(.row)
                case .hooksOff(let file)?:
                    Button("Show file") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: file)]) }
                        .buttonStyle(.row)
                        .help((file as NSString).abbreviatingWithTildeInPath)
                case .outdated?:
                    Button("Repair") { model.install(agent) }.buttonStyle(.rowFilled)
                case .unreadable?, .clientMissing?: EmptyView()
                default:
                    if found {
                        Button("Connect") {
                            model.install(agent, includeRunningChats: agent == .codex ? includeRunning : nil)
                        }.buttonStyle(.rowFilled)
                    }
                }
            }
        }
    }

    private var codexApprovalRow: some View {
        SettingRow(icon: "hand.raised", title: "Desktop approval alerts",
                   detail: "With Accessibility access, Boop checks the visible Codex sidebar for “Needs approval”. It only matches active chats with unique titles and Desktop hooks. It never reads the conversation or clicks for you.") {
            Toggle("Desktop approval alerts", isOn: Binding(get: { model.codexApprovalAlerts },
                                                           set: { model.setCodexApprovalAlerts($0) }))
                .toggleStyle(.boop).labelsHidden()
        } below: {
            if model.codexApprovalAlerts {
                if model.hooks[.codex] != .installed {
                    Text("Reconnect Codex to resume approval alerts.").caption()
                } else if model.codexApprovalAccess {
                    Label("Accessibility access granted", systemImage: "checkmark.circle").caption()
                } else {
                    Text("Allow Boop in Accessibility. If it’s missing, use + to add Boop from Applications.").caption()
                    Button("Open Accessibility Settings") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                            NSWorkspace.shared.open(url)
                        }
                    }.buttonStyle(.wordLink)
                }
            }
        }
    }

    private func agentDetails(_ agent: Agent) -> some View {
        let installed = model.hooks[agent] == .installed
        let isSetup = model.offersCodexRecovery
        return VStack(alignment: .leading, spacing: Theme.gap) {
            Card(padding: 0) {
                VStack(spacing: 0) {
                    agentRow(agent, managing: true)
                    if agent == .codex, model.ownsHooks, installed || isSetup || model.codexDesktopRecovery {
                        RowDivider()
                        SettingRow(icon: "desktopcomputer", title: "Show chats already in progress",
                                   detail: "Boop checks recent Codex Desktop activity on this Mac. It skips messages and commands.") {
                            Toggle("Show chats already in progress", isOn: isSetup
                                   ? $includeRunning
                                   : Binding(get: { model.codexDesktopRecovery }, set: { model.setDesktopRecovery($0) }))
                                .toggleStyle(.boop).labelsHidden()
                        }
                    }
                    if agent == .codex, model.ownsHooks, installed || model.codexApprovalAlerts {
                        RowDivider()
                        codexApprovalRow
                    }
                }
            }
            Text(agent == .codex
                 ? "Boop follows questions in Codex Desktop and CLI even when approval alerts are off. Answer requests in Codex."
                 : "Respond to questions and approval requests in Claude Code.").caption()
            if model.restartAgents { Text("Restart open agent sessions to pick up the change.").caption() }
        }
    }

    // MARK: Memory

    /// What Boop remembers, a way to read it, and forgetting it, which asks
    /// first and never looks like the rows' buttons.
    private var memorySetting: some View {
        Card(padding: Card<EmptyView>.rows) {
            VStack(alignment: .leading, spacing: 0) {
                SettingRow(icon: "brain", title: "What \(model.name) remembers",
                           detail: "Written on this Mac as \(model.name) dreams. Its notes go to the brain with each request.") {
                    Button("See it ›") { model.settingsDetail = .memory }.buttonStyle(.row)
                }
                // Not running, nothing can forget.
                if model.status != nil {
                    RowDivider()
                    // Under the words, at their edge.
                    HStack(alignment: .top, spacing: Theme.gapSnug) {
                        Color.clear.frame(width: Theme.iconColumn, height: Theme.hair)
                        forgetLine.frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, Theme.gap)
                    .padding(.vertical, Theme.gapTight)
                }
            }
        }
        .disabled(model.status == nil)
    }

    @ViewBuilder private var forgetLine: some View {
        if confirmingForget {
            VStack(alignment: .leading, spacing: 0) {
                Text("Forget the notes about you and your work, and your recent days? This can't be undone.")
                    .font(.detail).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Theme.gapTight)
                HStack(spacing: Theme.gutter) {
                    Button("Forget") {
                        model.runtime?.forgetAboutYou()
                        confirmingForget = false
                    }
                    .buttonStyle(.wordLink(Theme.clayInk))
                    Button("Keep it") { confirmingForget = false }.buttonStyle(.wordLink(Theme.inkSoft))
                }
            }
        } else {
            Button("Forget about me…") { confirmingForget = true }
                .buttonStyle(.wordLink(Theme.clayInk))
                .help("Forget the notes about you and your work, and your recent days")
        }
    }

    // MARK: App

    private var app: some View {
        Card(padding: Card<EmptyView>.rows) {
            VStack(spacing: 0) {
                loginRow
                RowDivider()
                SettingRow(icon: "ladybug", title: "Report a bug",
                           detail: "Zips up what Boop saw, so you can email it to the Boop team.") {
                    Button("Report…") { model.reportBug() }.buttonStyle(.row)
                        .help("Say what went wrong. Boop makes a report and opens an email to attach it to")
                }
                RowDivider()
                SettingRow(icon: "trash", title: "Uninstall",
                           detail: "Removes Boop and its hooks. Keeps its memory on this Mac.") {
                    Button("Uninstall…") { model.uninstall() }.buttonStyle(.row).disabled(!model.ownsHooks)
                }
            }
        }
    }

    private var display: some View {
        Card(padding: 0) {
            VStack(spacing: 0) {
                if hasApps, model.link != .none {
                    SettingRow(icon: "display", title: "Show Boop") {
                        Picker("Show Boop", selection: Binding(get: { model.usingSimulator },
                            set: { model.use($0 ? .simulator : .board) })) {
                            Text("On this Mac").tag(true)
                            Text("Physical board").tag(false)
                        }.pickerStyle(.menu).labelsHidden().disabled(model.devices == nil)
                    }
                    RowDivider()
                }
                if model.usingSimulator {
                    SettingRow(icon: "arrow.up.left.and.arrow.down.right", title: "Window size") {
                        Picker("Window size", selection: Binding(get: { board.times }, set: { board.resize(to: $0) })) {
                            ForEach(BodyShape.sizes, id: \.times) { size in Text(size.name).tag(size.times) }
                        }.pickerStyle(.menu).labelsHidden()
                    }
                    RowDivider()
                    SettingRow(icon: "macwindow", title: "Window controls",
                               detail: board.isShown ? (board.faceDown ? "Visible · Face down" : "Visible · Face up") : "Hidden") {
                        HStack(spacing: Theme.gapSnug) {
                            SettingsLink("Manage") { model.settingsDetail = .window }
                            if !board.isShown {
                                Button("Show Boop") { model.showSimulator() }.buttonStyle(.row)
                            }
                        }
                    }
                } else {
                    boardOptions
                    if model.status != nil, model.link != .none {
                        RowDivider()
                        placeRow
                    }
                }
            }
        }
    }

    private var windowOptions: some View {
        Card(padding: 0) {
            VStack(spacing: 0) {
                SettingRow(icon: "macwindow", title: "Visibility", detail: board.isShown ? "Visible" : "Hidden") {
                    Button(board.isShown ? "Put away" : "Show Boop") {
                        if board.isShown { board.putAway() } else { model.showSimulator() }
                    }.buttonStyle(.row)
                }
                if board.isShown {
                    RowDivider()
                    SettingRow(icon: "arrow.turn.up.left", title: "Orientation", detail: board.faceDown ? "Face down" : "Face up") {
                        Button(board.faceDown ? "Turn face up" : "Turn face down") { board.turnOver() }.buttonStyle(.row)
                    }
                }
                RowDivider()
                boardOptions
            }
        }
    }

    @ViewBuilder private var boardOptions: some View {
        let device = model.device
        SettingRow(icon: "rectangle.inset.filled", title: "Body",
                   // With trouble, the strip at the top says it in full.
                   detail: device.trouble != nil ? device.short : device.detail,
                   detailTone: device.trouble != nil ? Theme.clayInk : device.connected ? Theme.sageInk : Theme.inkSoft,
                   more: device.trouble != nil ? nil : device.more) {
            // Reconnecting can't help while Boop isn't running or Bluetooth is off.
            if model.link != .none, let status = model.status, status.linkTrouble == nil {
                Button("Reconnect") { model.runtime?.reconnectDevice() }.buttonStyle(.row)
                    .help("Drop the connection and look for \(model.name)'s body again now")
            }
        }
        // The one board Boop takes over Bluetooth, once it has met one.
        if model.link == .bluetooth, let board = model.status?.board {
            RowDivider()
            SettingRow(icon: "pin.fill", title: "Paired board",
                       detail: "\(BoopDevice.advertised(board) ?? board). \(model.name) talks only to this board over Bluetooth.") {
                Button("Unpair") { model.runtime?.forgetBoard() }.buttonStyle(.row)
                    .help("Let \(model.name) take any board, and remember the next one tapped")
            }
        }
        // Newer firmware for the board, which the app writes over USB.
        if model.firmwareOffer != nil || model.firmwareWrite != .idle {
            RowDivider()
            firmwareRow
        }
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

/// A key pasted in Settings, under Lively: a row like the others, the field
/// under its words, and where to get one. It reads what the Keychain holds
/// off the main thread, since a Keychain prompt would freeze the popover.
struct KeyRow: View {
    let title: String
    var icon = "key"
    let detail: String
    let docs: (title: String, url: URL)
    let read: @Sendable () -> String?
    let save: (String) async -> Bool
    @Binding var editing: Bool
    @ViewState private var saving = false
    @ViewState private var apiKey = ""
    /// The key the Keychain holds, as far as this row knows: nil until
    /// it's read.
    @ViewState private var savedKey: String?
    /// Typed in before the Keychain answered, which mustn't overwrite it.
    @ViewState private var keyEdited = false
    @ViewState private var keyFailed = false
    @FocusState private var keyFocused: Bool

    /// The field holds the key the Keychain has.
    private var keySaved: Bool {
        guard let savedKey, !savedKey.isEmpty else { return false }
        return Keychain.cleaned(apiKey) == savedKey
    }

    /// Something to save: a new key, or a blank field over a saved one.
    private var canSaveKey: Bool {
        guard let savedKey else { return false }
        let key = Keychain.cleaned(apiKey)
        return key != savedKey && !(key.isEmpty && savedKey.isEmpty)
    }

    private func saveKey() {
        guard !saving else { return }
        saving = true
        let key = Keychain.cleaned(apiKey)
        Task {
            defer { saving = false }
            if await save(key) {
                savedKey = key
                apiKey = key
                keyFailed = false
            } else {
                keyFailed = true
            }
        }
    }

    var body: some View {
        let shown = keyFailed ? "Couldn't save the key in your Keychain. Try again, or check Keychain Access."
            : detail
        SettingRow(icon: icon, title: title, detail: shown,
                   detailTone: keyFailed ? Theme.clayInk : Theme.inkSoft) {
            Link(destination: docs.url) {
                HStack(spacing: Theme.hair) {
                    Text(docs.title)
                    Image(systemName: "arrow.up.right")
                }
            }
            .font(.detail).foregroundStyle(Theme.inkSoft)
        } below: {
            HStack(spacing: Theme.gapSnug) {
                SecureField(title, text: $apiKey)
                    .disabled(saving)
                    .font(.body)
                    .padding(.horizontal, Theme.gapSnug)
                    .frame(height: Theme.target)
                    .fieldBox(Theme.paper, radius: Theme.wellRadius, focus: $keyFocused)
                    .onChange(of: apiKey) {
                        keyEdited = true
                        keyFailed = false
                    }
                    .onSubmit { if canSaveKey { saveKey() } }
                if keySaved {
                    Label("Saved", systemImage: "lock.fill")
                        .font(.detailStrong)
                        .foregroundStyle(Theme.inkSoft)
                        .help("Stored in Keychain. Use Check APIs to test the connection.")
                        .frame(height: Theme.target)
                        .transition(.opacity)
                } else {
                    // A blank field takes the key out, and says so.
                    Button(Keychain.cleaned(apiKey).isEmpty && savedKey?.isEmpty == false ? "Remove" : "Save", action: saveKey)
                        .buttonStyle(.row)
                        .disabled(!canSaveKey || saving)
                }
            }
        }
        .onChange(of: canSaveKey || saving, initial: true) { editing = canSaveKey || saving }
        .onDisappear { editing = false }
        .task {
            let read = read
            let key = await Task.detached { read() }.value ?? ""
            if !keyEdited { apiKey = key }
            savedKey = key
        }
    }
}

/// A choice of a few short words, as the tab bar draws one: segments on a
/// well, the chosen one lifted. Drawn here rather than the system's
/// segmented control, which draws grey in the popover's inactive window.
struct Segmented<Value: Hashable>: View {
    let label: String
    let options: [(value: Value, title: String)]
    @Binding var chosen: Value

    var body: some View {
        HStack(spacing: Theme.hair) {
            ForEach(options, id: \.value) { option in
                let on = option.value == chosen
                Button { withAnimation(.boopSettle) { chosen = option.value } } label: {
                    Text(option.title)
                        .font(on ? .bodyStrong : .bodyMedium)
                        .foregroundStyle(on ? Theme.ink : Theme.inkSoft)
                        .fixedSize()
                        .padding(.horizontal, Theme.gapSnug).padding(.vertical, Theme.hair)
                        .liftedChip(on)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(Theme.hair)
        .background(Theme.well, in: RoundedRectangle(cornerRadius: Theme.wellRadius))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

/// What every settings line shares, whatever it holds.
enum SettingLine {
    /// The height of a title's first line, which its icon and control
    /// centre on.
    static let firstLine = Theme.gutter
}

/// One settings row: an icon, a title with its control at the trailing
/// edge, both on the title's first line, and under them a line of words
/// the row's whole width, so it wraps only when it must; and under the
/// words, at their edge, anything more (a field).
struct SettingRow<Trailing: View, Below: View>: View {
    let icon: String
    let title: String
    var detail: String?
    var detailTone: Color = Theme.inkSoft
    /// The raw detail under the plain words, behind Details.
    var more: String?
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var below: Below

    init(icon: String, title: String, detail: String? = nil, detailTone: Color = Theme.inkSoft, more: String? = nil,
         @ViewBuilder trailing: () -> Trailing, @ViewBuilder below: () -> Below) {
        self.icon = icon
        self.title = title
        self.detail = detail
        self.detailTone = detailTone
        self.more = more
        self.trailing = trailing()
        self.below = below()
    }

    var body: some View {
        HStack(alignment: .top, spacing: Theme.gapSnug) {
            Image(systemName: icon)
                .font(.body)
                .foregroundStyle(Theme.inkSoft)
                .frame(width: Theme.iconColumn, height: SettingLine.firstLine)
            VStack(alignment: .leading, spacing: Theme.hair) {
                HStack(alignment: .top, spacing: Theme.gapSnug) {
                    Text(title).font(.bodyMedium)
                        .frame(minHeight: SettingLine.firstLine)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    // Centred on the first line: a taller control reaches
                    // into the row's padding and never pushes the words down.
                    trailing.fixedSize()
                        .frame(height: SettingLine.firstLine)
                }
                if let detail {
                    Text(detail).font(.detail).foregroundStyle(detailTone)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let more { MoreDetails(more) }
                if Below.self != EmptyView.self {
                    VStack(alignment: .leading, spacing: Theme.gapTight) { below }
                        .padding(.top, Theme.gapTight)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, Theme.gap).padding(.vertical, Theme.gapSnug)
    }
}

extension SettingRow where Below == EmptyView {
    init(icon: String, title: String, detail: String? = nil, detailTone: Color = Theme.inkSoft, more: String? = nil,
         @ViewBuilder trailing: () -> Trailing) {
        self.init(icon: icon, title: title, detail: detail, detailTone: detailTone, more: more, trailing: trailing,
                  below: { EmptyView() })
    }
}
