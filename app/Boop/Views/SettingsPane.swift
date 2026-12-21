import AgentHooks
import BoopKit
import SwiftUI

/// Settings, inside the popover, in the order of use and in small groups:
/// the buddy itself (its name and colour), Standard or Lively (`Tier`, the
/// one choice for everything a hosted service does, its key under it), how
/// it talks and sounds, what it does with you at the Mac, the agents, the
/// memory and the app. What only support needs (the body and
/// its board, the firmware, the simulator, uninstalling) waits under
/// Advanced, closed. When the body has trouble, one strip at the top says
/// so with its one fix, and the rows say only the short state.
struct SettingsPane: View {
    @ObservedObject var model: AppModel
    var maxHeight: CGFloat
    /// "Forget about me" was pressed once: it asks before it forgets.
    @ViewState private var confirmingForget = false
    @ViewState private var addressSample = 0
    @FocusState private var nameFocused: Bool
    /// Your city for the weather as you type it, until it's saved.
    @ViewState private var cityDraft: String?
    @FocusState private var cityFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PaneTitle("Settings") { model.pane = .overview }
            FittedScroll(maxHeight: maxHeight) {
                VStack(alignment: .leading, spacing: Theme.gapSection) {
                    if model.device.trouble != nil { troubleStrip(model.device) }
                    if AppModel.offersSimulator || model.status != nil {
                        PaneSection("Your day") { yourDay }
                    }
                    PaneSection(model.name) { buddy }
                    if model.status != nil {
                        PaneSection("Mind and voice") {
                            tier
                            mind
                        }
                        PaneSection("Talk and sound") { sound }
                        if !model.usingSimulator { PaneSection("At your Mac") { atYourMac } }
                    }
                    PaneSection("Agents") { agents }
                    PaneSection("Memory") { memorySetting }
                    PaneSection("App") { app }
                }
                .padding(.horizontal, Theme.gutter)
                .padding(.bottom, Theme.gutter)
            }
        }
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
                model.advancedOpen = true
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
                }
            }
        }
    }

    /// Standard or Lively: the one choice for what a hosted service does.
    /// Lively shows what it adds under it: the personality, and your own
    /// ElevenLabs key for full voice.
    private var tier: some View {
        let now = model.status?.tier ?? .standard
        return Card(padding: Card<EmptyView>.rows) {
            VStack(spacing: 0) {
                SettingRow(icon: "wand.and.stars", title: "Standard or Lively", detail: now.about(model.name)) {
                    Segmented(label: "Standard or Lively", options: Tier.allCases.map { ($0, $0.title) },
                              chosen: Binding(get: { now }, set: { model.setTier($0) }))
                }
                if now == .lively {
                    RowDivider()
                    if let temperament = model.status?.temperament {
                        RowDivider()
                        SettingRow(icon: "face.smiling", title: "Personality", detail: temperament.detail) {
                            Picker("Personality", selection: Binding(get: { temperament }, set: { model.setTemperament($0) })) {
                                ForEach(Temperament.allCases, id: \.self) { choice in
                                    Text(choice.title).tag(choice)
                                }
                            }
                            .pickerStyle(.menu).labelsHidden()
                        }
                    }
                    RowDivider()
                    KeyRow(title: "Speech key", icon: "waveform",
                           detail: "An ElevenLabs API key, for \(model.name)'s voice. It stays in your Keychain. Until there's a key, lines are only shown.",
                           trouble: model.status?.speechTrouble == LiveSpeaker.noKey ? nil : model.status?.speechTrouble,
                           docs: ("Get a key", AppModel.speechKeys), read: model.readSpeechKey, save: model.saveSpeechKey)
                }
            }
        }
    }

    /// The agent tool Boop thinks with, on your own plan: off, or one of
    /// the tools found on this Mac. With none found, the row says so.
    private var mind: some View {
        let found = model.status?.mindTools ?? [], now = model.status?.mind
        let detail = found.isEmpty
            ? "With Claude Code or Codex on this Mac, \(model.name) can find its own words for the moment. Neither is here yet."
            : "\(model.name) finds its own words for the moment with your Claude Code or Codex, on the plan you already have. "
                + "It sees what \(model.name) notices, never your code."
        return Card(padding: Card<EmptyView>.rows) {
            VStack(spacing: 0) {
                SettingRow(icon: "bubble.left.and.text.bubble.right", title: "Thinks with", detail: detail) {
                    Picker("Thinks with", selection: Binding(get: { now }, set: { model.setMind($0) })) {
                        Text("Off").tag(MindTool?.none)
                        ForEach(found, id: \.self) { tool in Text(tool.title).tag(MindTool?.some(tool)) }
                    }
                    .pickerStyle(.menu).labelsHidden().disabled(found.isEmpty)
                }
                if let trouble = model.status?.mindTrouble {
                    RowDivider()
                    Text(trouble).font(.callout).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.vertical, 8)
                }
                soulRow
            }
        }
    }

    /// The soul Boop talks in (`Soul`): the pack's own, or one of the
    /// others. Its own words are the mind's, so with no tool to think
    /// with, the row says it waits for one.
    @ViewBuilder private var soulRow: some View {
        let souls = model.status?.souls ?? [], now = model.status?.soul ?? Soul.defaultID
        if souls.count > 1, let chosen = souls.first(where: { $0.id == now }) ?? souls.first {
            let waits = model.status?.mind == nil ? " It speaks up once \(model.name) thinks with Claude Code or Codex." : ""
            RowDivider()
            SettingRow(icon: "sparkles", title: "Soul", detail: chosen.about + waits) {
                Picker("Soul", selection: Binding(get: { chosen.id }, set: { model.setSoul($0) })) {
                    ForEach(souls) { soul in Text(soul.name).tag(soul.id) }
                }
                .pickerStyle(.menu).labelsHidden()
            }
        }
    }

    /// How much it says, what it calls you, whether it swears, and how loud.
    private var sound: some View {
        Card(padding: Card<EmptyView>.rows) {
            VStack(spacing: 0) {
                talkRow
                RowDivider()
                addressRow
                RowDivider()
                SettingRow(icon: "exclamationmark.bubble", title: "Swearing",
                           detail: "\(model.name) may swear when things break. Explicit mail also needs its own switch.") {
                    Toggle("Swearing", isOn: Binding(get: { model.status?.swearing ?? false }, set: { model.setSwearing($0) }))
                        .toggleStyle(.boop).labelsHidden()
                }
                RowDivider()
                volumeRow
            }
        }
    }

    /// Your alerts (mail, the calendar and reminders, which the meetings
    /// Boop notices come from too) and your city for the weather: what of
    /// your day Boop may read, each turned on here.
    private var yourDay: some View {
        Card(padding: Card<EmptyView>.rows) {
            VStack(spacing: 0) {
                if AppModel.offersSimulator {
                    SettingRow(icon: "bell", title: "Mail, Calendar and Reminders",
                               detail: model.usingSimulator ? "Connect accounts and choose alerts." :
                                   "Alerts appear when Boop is on this Mac.") {
                        Button("Manage") {
                            CalendarReview.shared.schedule = false
                            model.pane = .alerts
                        }.buttonStyle(.row)
                        .accessibilityLabel("Manage Mail, Calendar and Reminders")
                    }
                    if model.status != nil { RowDivider() }
                }
                if model.status != nil { weatherRow }
            }
        }
    }

    /// Where it sits beside your Mac. What it notices of you there (that
    /// you type, scroll or listen, never what) has no switch: it's Boop.
    /// On the screen, it knows where it is.
    private var atYourMac: some View {
        Card(padding: Card<EmptyView>.rows) { placeRow }
    }

    /// Your city, typed once, for the weather: only its name leaves the
    /// Mac. Empty, Boop asks nothing about the weather.
    private var weatherRow: some View {
        let saved = model.status?.weatherCity ?? ""
        let draft = cityDraft ?? saved
        let name = model.name
        let notFound = model.status?.weatherNotFound == true
        let detail = saved.isEmpty ? "Type it once, and \(name) notices rain, snow, heat and cold. Only the city's name leaves your Mac."
            : notFound ? "Can't find that city. Try another spelling?"
            : "\(name) notices the weather in \(model.status?.weatherPlace ?? saved). Only the city's name leaves your Mac."
        return SettingRow(icon: "cloud.sun", title: "Your city, for the weather", detail: detail,
                          detailTone: notFound ? Theme.clayInk : Theme.inkSoft) {
            EmptyView()
        } below: {
            HStack(spacing: Theme.gapSnug) {
                TextField("City", text: Binding(get: { draft }, set: { cityDraft = $0 }))
                    .font(.body)
                    .padding(.horizontal, Theme.gapSnug)
                    .frame(height: Theme.target)
                    .fieldBox(Theme.paper, radius: Theme.wellRadius, focus: $cityFocused)
                    .onSubmit { saveCity() }
                Button("Save", action: saveCity).buttonStyle(.row)
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines) == saved)
            }
        }
    }

    private func saveCity() {
        guard let draft = cityDraft else { return }
        model.setWeatherCity(draft)
        cityDraft = nil
        cityFocused = false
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
            SettingRow(icon: "character.cursor.ibeam", title: "Name",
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
                       detail: reason ?? "Recorded English titles for greetings, thanks and celebrations.") {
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
        return SettingRow(icon: "paintpalette", title: "Colour",
                          detail: "\(model.name) is \(BuddyColor.of(now).name.lowercased()). Others in the world see it too.") {
            EmptyView()
        } below: {
            HStack(spacing: Theme.gapSnug) {
                ForEach(BuddyColor.all) { c in
                    Button { model.setColor(c.id) } label: {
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
                    if model.ownsHooks, model.hooks[.codex] == .installed || model.codexDesktopRecovery {
                        RowDivider()
                        SettingRow(icon: "desktopcomputer", title: "Recover Codex Desktop activity",
                                   detail: "Show running chats when hooks miss them. Reads turn times, IDs and tool types from local Codex history. Messages stay private.") {
                            Toggle("Recover Codex Desktop activity",
                                   isOn: Binding(get: { model.codexDesktopRecovery }, set: { model.setDesktopRecovery($0) }))
                                .toggleStyle(.boop).labelsHidden()
                        }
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
                    ("Last hook \(last.formatted(date: .abbreviated, time: .shortened))", Theme.sageInk,
                     agent == .codex ? "Boop follows confirmed Codex questions while work continues. Permission approvals are still unavailable." : nil)
                } else {
                    ("Hooks installed · waiting for activity", Theme.inkSoft,
                     agent == .codex
                        ? "Try a new Codex turn. If nothing arrives, check /hooks in the Codex CLI for changes to review. Codex approval alerts are unavailable."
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
                          detail: text, detailTone: tone, more: more) {
            switch health {
            case .installed?:
                Button("Remove") { model.remove(agent) }.buttonStyle(.row)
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

    // MARK: Memory

    /// What Boop remembers, a way to read it, and forgetting it, which asks
    /// first and never looks like the rows' buttons.
    private var memorySetting: some View {
        Card(padding: Card<EmptyView>.rows) {
            VStack(alignment: .leading, spacing: 0) {
                SettingRow(icon: "brain", title: "What \(model.name) remembers",
                           detail: "Written on this Mac as \(model.name) dreams. Its notes go to the brain with each request.") {
                    Button("See it ›") { model.pane = .memory }.buttonStyle(.row)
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
                advancedToggle
                if model.advancedOpen { advanced }
            }
        }
    }

    private var advancedToggle: some View {
        Button {
            withAnimation(.boopSettle) { model.advancedOpen.toggle() }
        } label: {
            HStack(alignment: .top, spacing: Theme.gapSnug) {
                Image(systemName: "chevron.right")
                    .font(.detailStrong)
                    .rotationEffect(.degrees(model.advancedOpen ? 90 : 0))
                    .foregroundStyle(Theme.inkSoft)
                    .frame(width: Theme.iconColumn, height: SettingLine.firstLine)
                VStack(alignment: .leading, spacing: Theme.hair) {
                    Text("Advanced").font(.bodyMedium).foregroundStyle(Theme.ink)
                        .frame(minHeight: SettingLine.firstLine)
                    if !model.advancedOpen {
                        Text("The body and its board, updates, uninstall").caption()
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, Theme.gap).padding(.vertical, Theme.gapSnug)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Advanced")
        .accessibilityValue(model.advancedOpen ? "open" : "closed")
    }

    @ViewBuilder private var advanced: some View {
        let device = model.device
        RowDivider()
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
        RowDivider()
        // Only the everyday Boop uninstalls; a copy on another folder says
        // so rather than ask and then do nothing.
        SettingRow(icon: "trash", title: "Uninstall",
                   detail: model.ownsHooks ? "Takes \(model.name) out of your agents and off this Mac. Its memory stays."
                                           : "Only the everyday Boop uninstalls. This copy runs on a folder of its own.") {
            Button("Uninstall…") { model.uninstall() }.buttonStyle(.row).disabled(!model.ownsHooks)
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

/// A key pasted in Settings, under Lively: a row like the others, the field
/// under its words, and where to get one. It reads what the Keychain holds
/// off the main thread, since a Keychain prompt would freeze the popover.
struct KeyRow: View {
    let title: String
    var icon = "key"
    let detail: String
    /// What's wrong with the saved key, in place of `detail`.
    var trouble: String?
    let docs: (title: String, url: URL)
    let read: @Sendable () -> String?
    let save: (String) async -> Bool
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
        let key = Keychain.cleaned(apiKey)
        Task {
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
        // A trouble shows only while nothing new is typed in.
        let shown = keyFailed ? "Couldn't save the key in your Keychain. Try again, or check Keychain Access."
            : (canSaveKey ? nil : trouble) ?? detail
        SettingRow(icon: icon, title: title, detail: shown,
                   detailTone: keyFailed || (!canSaveKey && trouble != nil) ? Theme.clayInk : Theme.inkSoft) {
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
                    // Done, not disabled.
                    Label("Saved", systemImage: "checkmark")
                        .font(.detailStrong)
                        .foregroundStyle(Theme.sageInk)
                        .frame(height: Theme.target)
                        .transition(.opacity)
                } else {
                    // A blank field takes the key out, and says so.
                    Button(Keychain.cleaned(apiKey).isEmpty && savedKey?.isEmpty == false ? "Remove" : "Save", action: saveKey)
                        .buttonStyle(.row)
                        .disabled(!canSaveKey)
                }
            }
        }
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
