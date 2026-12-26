import AgentHooks
import AppKit
import BoopKit
import SwiftUI

/// The window's front page: Boop on its desk with how it feels, and a sheet
/// with three tabs. Now is your agents, who needs you first; Boop and World
/// are their own views. While you talk to Boop the whole page listens
/// (`TalkPage`). Controls live in Settings; the exceptions are Talk and Hush.
struct OverviewPane: View {
    @ObservedObject var model: AppModel
    @ObservedObject var talk: TalkState

    init(model: AppModel) { (self.model, talk) = (model, model.talk) }

    var body: some View {
        if model.listening || talk.phase != .off {
            TalkPage(model: model, talk: talk)
        } else if model.tab == .world, let pick = model.worldPick {
            FriendPage(model: model, id: pick)
        } else {
            DeskPage(model: model, look: model.tab == .world ? DeskLook(boop: 0, light: model.ownLight) : now.look) {
                switch model.tab {
                case .now, .boop:
                    Feeling(model: model, asking: now.asking, mood: mood)
                case .world: WorldScene(model: model)
                }
            } paper: {
                TabBar(tab: $model.tab, name: model.name)
                Group {
                    // Not running, every tab says so.
                    switch model.status == nil ? .now : model.tab {
                    case .now: NowSheet(model: model, now: now)
                    case .boop: BoopPane(model: model)
                    case .world: WorldPane(model: model)
                    }
                }
                .id(model.tab)
                .transition(.opacity)
            }
        }
    }

    private var now: Now { Now(model) }

    /// Its mood, and why, or only "Calm" when there's no more to it.
    private var mood: (String, why: String?)? {
        guard let status = model.status else {
            return model.startError == nil ? ("Waking up", nil) : nil
        }
        if case .connect = now.kind, model.tab == .now { return ("Lonely", "no agents yet") }
        return (status.moodTitle, status.moodWhy ?? status.moodHint(model.name))
    }
}

/// Its name and how it feels, or who needs you. What it says is on the sign it holds up.
private struct Feeling: View {
    let model: AppModel
    let asking: [SessionSummary]
    let mood: (String, why: String?)?

    var body: some View {
        DeskHeader(title: asking.isEmpty ? model.name : asking.count == 1 ? asking[0].callsYou : "\(asking.count) need you",
                   mood: asking.isEmpty ? mood : nil, note: note, with: asking.isEmpty ? model.status?.followed : nil) { DeskControls(model: model) }
    }

    /// Who they are, when there's more than one; one is named already.
    private var note: String? {
        asking.count < 2 ? nil : asking.map(\.title).formatted(.list(type: .and).locale(Locale(identifier: "en_GB")))
    }
}

/// What the Now tab shows, worked out once for its scene and its sheet. Boop
/// stands in the same place whatever that is, and on the Boop tab too.
@MainActor
struct Now {
    enum Kind { case starting, stopped, connect, empty, agents }
    let kind: Kind
    /// The ones that need you, and the others.
    let asking: [SessionSummary], listed: [SessionSummary]
    let notices: [PaneNotice]
    let look: DeskLook

    init(_ model: AppModel) {
        let sessions = model.status?.sessions ?? []
        asking = sessions.filter(\.needsYou)
        listed = SessionSummary.byNeed(sessions.filter { !$0.needsYou }, finished: model.news.unseen)
        notices = model.notices
        let connected = Agent.allCases.contains { [.installed, .outdated].contains(model.hooks[$0]) }
        kind = if model.startError != nil { .stopped } else if model.status == nil { .starting }
            else if !sessions.isEmpty { .agents }
            else { connected ? .empty : .connect }

        let light = (model.status?.followed ?? sessions.first { $0.status == .working }).map(AgentLights.shared.light) ?? model.ownLight
        look = if !asking.isEmpty { DeskLook(light: Color(hex: "#FFC94D"), needsYou: true) }
            else if case .connect = kind, model.tab == .now { DeskLook(light: light, mood: "lonely") }
            else { DeskLook(light: light) }
    }
}

/// Hush, Settings and Talk, at the top right of the scene.
struct DeskControls: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: Theme.gapSnug) {
            if let until = model.status?.quietUntil { quiet(until) } else if model.status != nil {
                DeskIconButton(symbol: "moon", label: "Hush for \(Core.quietForMs / 60_000) minutes") { model.runtime?.quietForAWhile() }
            }
            SettingsButton(model: model)
            if model.status != nil {
                Button(action: model.startTalking) { Text("Talk") }.buttonStyle(.desk(.glass))
                    .help("Talk to \(model.name) with the Mac’s mic. Try “how many agents are running?”")
                    .accessibilityLabel("Talk to \(model.name)")
            }
        }
    }

    private static func label(_ symbol: String, _ words: Text) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
            words
        }
    }

    /// The minutes left, never one more than it was hushed for: the clock's
    /// last tick is from before the click.
    private static func minutes(_ until: Date, at date: Date) -> Int {
        min(Int(Core.quietForMs / 60_000), max(1, Int((until.timeIntervalSince(date) / 60).rounded(.up))))
    }

    /// While it's quiet for a while, how long until it talks again,
    /// counting down; a click ends it now.
    private func quiet(_ until: Date) -> some View {
        Button { model.runtime?.quietForAWhile(false) } label: {
            Ticking(.periodic(from: .now, by: 15)) { date in
                Self.label("moon.fill", Text("\(Self.minutes(until, at: date))m").monospacedDigit())
            }
        }
        .buttonStyle(.desk(.white))
        .help("Click to let \(model.name) talk now")
        .accessibilityLabel("Quiet for now. Let \(model.name) talk again")
    }
}

/// The way to Settings, on every tab.
struct SettingsButton: View {
    let model: AppModel

    var body: some View {
        DeskIconButton(symbol: "slider.horizontal.3", label: "Settings") { model.pane = .settings }
            .keyboardShortcut(",", modifiers: .command)
    }
}

extension Runtime.Status {
    /// What you can do about its mood, when it's one that wants something:
    /// "say hi, or stroke it".
    func moodHint(_ name: String) -> String? {
        let pack = CharacterPack.active.named(name)
        let hint = lonelyNotice != nil ? pack.hint(MoodOutput.missing)
            : pack.wantsYou(snapshot.mood) ? pack.hint(snapshot.mood, level: moodLevel, eased: moodEased) : nil
        return hint?.withoutFullStop.lowercasedFirst
    }

    /// Its mood in a word or two, "Very cross", or that it sleeps.
    var moodTitle: String {
        snapshot.doing == "asleep" ? "Asleep" : CharacterPack.active.title(snapshot.mood, level: moodLevel)
    }

    /// Why, short enough for a line: today's special day, what moved its
    /// mood, or what it's at. Nothing for a calm one with nothing to say. A
    /// special day is no reason to be cross, sad or lonely.
    var moodWhy: String? {
        if CharacterPack.active.lasting(snapshot.mood)?.levelled != true, let day = celebrating.first?.why { return day.hasPrefix("It") ? day.lowercasedFirst : day }
        if snapshot.doing == "asleep" { return doingReason.map(Self.line) }
        guard snapshot.mood != CharacterPack.active.startupMood else { return nil }
        return (moodReason ?? doingReason).map(Self.line)
    }

    /// The whole sentence while it's short, else its few words.
    private static func line(_ why: Narration) -> String {
        let whole = why.cause.withoutFullStop
        guard whole.count <= 36 else { return why.short }
        let small = ["You ", "The ", "Your ", "Nothing", "No ", "It ", "A ", "An "]
        return small.contains { whole.hasPrefix($0) } ? whole.lowercasedFirst : whole
    }
}

/// The Now tab's sheet: who needs you, what's wrong, your agents, or the way
/// to connect one.
private struct NowSheet: View {
    @ObservedObject var model: AppModel
    let now: Now
    @ObservedObject private var open = OpenDetails.shared

    var body: some View {
        let whole = open.texts.contains(AgentList.moreKey)
        FittedScroll(folds: AgentList.steps.count - 1, whole: whole, long: whole && now.kind == .agents && now.listed.count > 10) {
            VStack(alignment: .leading, spacing: 0) {
                if !now.asking.isEmpty { AskRows(model: model, sessions: now.asking) }
                if !now.notices.isEmpty { NoticeStrip(notices: now.notices, foldKey: NoticeStrip.foldKey(model)) }
                switch now.kind {
                case .connect: connect()
                case .empty: earlier
                case .agents: AgentList(model: model, sessions: now.listed)
                case .starting, .stopped: EmptyView()
                }
                if now.kind == .agents || now.kind == .empty { LimitRows(limits: model.status?.limits ?? []) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, Theme.gapTight)
            .animation(.boopPop, value: now.asking.map(\.key))
        }
    }

    private var connected: [Agent] { Agent.allCases.filter { [.installed, .outdated].contains(model.hooks[$0]) } }

    /// Each agent on this Mac, and its Connect.
    private func connect(_ agents: [Agent] = Agent.allCases) -> some View {
        DeskRows {
            ForEach(agents, id: \.self) { agent in
                let here = model.installer.detected(agent)
                DeskRow(title: agent.displayName, sub: here ? "Found on this Mac" : "Not on this Mac") {
                    if here { Button("Connect") { model.install(agent) }.buttonStyle(.deskSmall(.ink)) }
                }
            }
        }
    }

    @ViewBuilder private var earlier: some View {
        if let turns = model.status?.earlier, !turns.isEmpty {
            Text("Earlier").font(.deskHeading).accessibilityAddTraits(.isHeader)
            ForEach(Array(turns.prefix(3).enumerated()), id: \.element.key) { i, turn in
                if i > 0 { AgentLine() }
                AgentRow(model: model, session: turn, earlier: true)
            }
        } else {
            // The other agent on this Mac, until you've begun.
            connect(Agent.allCases.filter { !connected.contains($0) && model.installer.detected($0) })
            Text("Start \(connected.map(\.displayName).joined(separator: " or "))\nand it shows up here.").font(.deskSub).foregroundStyle(Theme.inkSoft)
                .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.top, 44)
        }
    }
}

/// What's left of an agent's limit, under your agents while it's low: a
/// line of text for each, until it starts over.
private struct LimitRows: View {
    let limits: [LimitsSource.Standing]

    var body: some View {
        ForEach(limits, id: \.agent) { limit in
            Hairline()
            VStack(alignment: .leading, spacing: 0) {
                Text(limit.title).font(.deskRowStrong).foregroundStyle(Theme.ink)
                Text(limit.line).font(.deskLine).foregroundStyle(Theme.inkSoft)
            }
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
    }
}

/// The agents that need you: solid amber from edge to edge of the window,
/// the only amber on it. A click opens the agent, where you answer it.
private struct AskRows: View {
    @ObservedObject var model: AppModel
    let sessions: [SessionSummary]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(sessions.enumerated()), id: \.element.key) { i, session in
                row(session)
                    .overlay(alignment: .top) { if i > 0 { Theme.onAmber.opacity(0.18).frame(height: 1).padding(.leading, AgentRow.text) } }
            }
        }
        .edgeToEdge(Theme.amber)
        .padding(.bottom, Theme.gapTight)
    }

    private func row(_ session: SessionSummary) -> some View {
        let sub = session.target == nil ? session.askLine : session.ask
        let title = session.wantsSignIn ? session.callsYou : session.title
        return HStack(spacing: Theme.gapSnug) {
            HStack(spacing: Theme.gapMid) {
                CutBoop(look: .asking, color: model.color, width: AgentRow.boop, height: 46)
                    .shadow(color: Color(hex: "#5A3200").opacity(0.35), radius: 3, y: 3)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.deskRowStrong).foregroundStyle(Theme.onAmber)
                        .lineLimit(2)  // cut: whole in .help
                    Text(sub).font(.deskSub).foregroundStyle(Theme.onAmberSoft)
                        .lineLimit(2)  // cut: whole in .help
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
            .onTapGesture { if session.target != nil { model.open(session) } }
            .help([session.title, sub, session.place].joined(separator: "\n"))
            .accessibilityElement(children: .combine)
            Button { model.dismiss(session) } label: {
                Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.onAmber)
                    .frame(width: 28, height: 28).background(Theme.onAmber.opacity(0.12), in: Circle()).contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(session.wantsSignIn ? "Not now. It still can’t get in." : "Not now. It still waits for you where it runs.")
            .accessibilityLabel("Not now")
            if let opens = session.target {
                Button("Open") { model.open(session) }.buttonStyle(.desk(.onAmber)).help(openVerb(opens).capitalisedFirst)
            }
        }
        .padding(.vertical, Theme.gapSnug)
        .frame(minHeight: 64)
        .background { if sessions.count > 1, model.status?.followed?.key == session.key { Marker(color: Theme.onAmber.opacity(0.12)) } }
    }
}

/// Your agents, a row each: its Boop at its desk, on its own light, its name,
/// what it's at in a few words, and for how long. The ones that rest share
/// a line while others work, and a long list folds under "5 more"; a click
/// on either opens it all in place.
struct AgentList: View {
    @ObservedObject var model: AppModel
    let sessions: [SessionSummary]
    @Environment(\.paneFold) private var fold
    /// The most rows at each step of `paneFold`.
    static let steps = [7, 6, 5, 4, 3, 2, 1]
    /// The key the rest are open under (`OpenDetails`, the same in every
    /// copy: FittedScroll lays its content out more than once).
    static let moreKey = "agents.more"
    @ObservedObject private var open = OpenDetails.shared

    var body: some View {
        let most = Self.steps[min(fold, Self.steps.count - 1)]
        let all = open.texts.contains(Self.moreKey)
        let (up, resting) = parts
        let folds = up.count + (resting.isEmpty ? 0 : 1) > most
        let rows = all ? sessions : folds ? Array(up.prefix(most)) : up
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.key) { i, session in
                VStack(spacing: 0) {
                    if i > 0 { AgentLine() }
                    AgentRow(model: model, session: session)
                }
            }
            if folds || (all && !resting.isEmpty) {
                AgentLine()
                MoreButton(words: all ? "Show fewer" : "\(sessions.count - rows.count) more", inset: AgentRow.text) { open.toggle(Self.moreKey) }
            } else if !resting.isEmpty {
                AgentLine()
                RestingRow(sessions: resting, color: model.color) { open.toggle(Self.moreKey) }
            }
        }
        // Rows coming, going and changing places spring into place; the
        // words change with every call an agent makes, so they just change.
        .animation(.boopPop, value: rows.map { [$0.key, "\($0.status)"] })
    }

    /// The ones with a row each, and the ones that share the last line: two
    /// or more at rest, while another does something.
    private var parts: ([SessionSummary], [SessionSummary]) {
        let now = Date(), unseen = model.news.unseen
        let resting = sessions.filter { $0.isResting(at: now) && !$0.needsYou && !unseen.contains($0.key) }
        guard resting.count > 1, resting.count < sessions.count else { return (sessions, []) }
        let keys = Set(resting.map(\.key))
        return (sessions.filter { !keys.contains($0.key) }, resting)
    }
}

/// Behind the agent Boop follows, in its own light.
private struct Marker: View {
    let color: Color

    var body: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous).fill(color).padding(.horizontal, -10).padding(.vertical, 2)
    }
}

/// Between two agents: from where their words start.
struct AgentLine: View {
    var body: some View { Hairline().padding(.leading, AgentRow.text) }
}

/// The agents at rest, on one line: asleep side by side, and their names.
private struct RestingRow: View {
    let sessions: [SessionSummary]
    let color: Int
    let open: () -> Void

    var body: some View {
        let names = sessions.map(\.title).joined(separator: ", ")
        Button { withAnimation(.boopSettle) { open() } } label: {
            HStack(spacing: Theme.gapMid) {
                HStack(spacing: -4) { ForEach(sessions.prefix(2), id: \.key) { _ in CutBoop(look: .asleep, color: color, width: 28) } }
                    .dimmed(true)
                    .frame(width: AgentRow.boop)
                Text(names).font(.deskLine).foregroundStyle(Theme.inkSoft)
                    .lineLimit(1).truncationMode(.tail)  // cut: whole in .help
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowButtonStyle())
        .help(names)
        .accessibilityLabel("Resting: \(names)")
        .accessibilityHint("Shows each")
    }
}

/// "5 more", under a list that's folded.
struct MoreButton: View {
    let words: String
    var inset: CGFloat = 0
    let act: () -> Void

    var body: some View {
        Button { withAnimation(.boopSettle) { act() } } label: {
            Text(words).font(.deskRow).foregroundStyle(Theme.inkSoft)
                .padding(.leading, inset)
                .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// One agent. Pointed at, it says where it runs, and has a button to go there.
struct AgentRow: View {
    @ObservedObject var model: AppModel
    let session: SessionSummary
    /// It has gone: its last turn, and when that ended.
    var earlier = false
    @ViewState private var hovering = false

    /// Its Boop's room, desk and all, and where its words start.
    static let boop: CGFloat = 62, text = boop + Theme.gapMid

    var body: some View {
        let opens = session.target, pointed = hovering && opens != nil
        let followed = !earlier && model.status?.followed?.key == session.key
        let fresh = !earlier && model.news.unseen.contains(session.key)
        Button { model.open(session) } label: {
            Ticking(.periodic(from: .now, by: 30)) { date in
                let look = earlier ? .asleep : SmallBoop(session, finished: fresh, atDesk: true, now: date)
                HStack(spacing: Theme.gapMid) {
                    LitBoop(look: look, color: model.color, light: AgentLights.shared.light(session), width: look.doing == "working" ? Self.boop : 46, height: 42,
                            onPage: true, faint: look == .asleep)
                        .frame(width: Self.boop)
                        // It stands at its room's foot: this is the row's middle.
                        .offset(y: -3)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(session.title).font(.deskRowStrong).foregroundStyle(Theme.ink)
                            .lineLimit(1).truncationMode(.tail)  // cut: whole in .help
                        Text(pointed ? session.place : line(date)).font(.deskLine)
                            .foregroundStyle(Theme.inkSoft)
                            .lineLimit(1).truncationMode(.tail)  // cut: whole in .help
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if pointed {
                        Text("Open").font(.boop(12, .bold)).foregroundStyle(Theme.fillLabel)
                            .padding(.horizontal, 11).frame(height: Theme.button)
                            .background(Theme.fill, in: Capsule())
                    } else if fresh, let how = session.finish?.how, how != .limit, how != .signedOut {
                        // It just ended: how, until you look.
                        Image(systemName: how == .failed ? "exclamationmark" : "checkmark").font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white).frame(width: 18, height: 18)
                            .background(Color(hex: how == .failed ? Palette.stopped : Palette.sageSignalLight), in: Circle())
                            .accessibilityLabel(how == .failed ? "Stopped" : "Done")
                    } else {
                        Text(when(date)).font(.deskLine.monospacedDigit()).foregroundStyle(Theme.inkSoft).fixedSize()
                    }
                }
                .frame(height: 54)
                .background {
                    if followed {
                        Marker(color: AgentLights.shared.light(session).opacity(0.16))
                    }
                }
                .background { if pointed { Rectangle().fill(Theme.raised).padding(.horizontal, -Theme.deskGutter) } }
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(RowButtonStyle())
        .onHover { hovering = $0 }
        .disabled(opens == nil)
        .help(help(opens))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(followed ? .isSelected : [])
    }

    private func line(_ date: Date) -> String {
        guard earlier, let finish = session.finish else { return session.doing(at: date) }
        return finish.said ?? session.doing(at: finish.at)
    }

    private func when(_ date: Date) -> String {
        guard earlier, let ended = session.finish?.at else { return session.since(at: date) }
        return Calendar.current.isDateInToday(ended) ? ended.formatted(.short)
            : ended.formatted(.dateTime.weekday(.abbreviated))
    }

    /// The whole of what the row cuts, where it runs, and what a click does.
    private func help(_ opens: ThreadLink.Target?) -> String {
        [session.title, line(Date()), session.place, opens.map { "Click to \(openVerb($0))" } ?? ""]
            .filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

// MARK: - Notices

/// A notice's button: its label, and what it does.
typealias NoticeAction = (String, () -> Void)

/// One trouble: what's up in a line, a line on it, a button for what the
/// person can do about it, and a way to put it away. The raw detail, if
/// there's any, is behind Details.
struct PaneNotice: Identifiable {
    let title: String
    let detail: String
    var action: NoticeAction?
    /// A second, quieter thing to do.
    var other: NoticeAction?
    var more: String?
    var dismiss: NoticeAction?
    /// How far something it waits for has got.
    var progress: Double?
    var id: String { title }
}

extension AppModel {
    /// Every trouble worth a word, most urgent first.
    var notices: [PaneNotice] {
        var all: [PaneNotice] = []
        if let startError {
            return [PaneNotice(title: "Boop couldn’t start", detail: startError, action: ("Try again", start), other: ("Report a bug", reportBug))]
        }
        if status?.uncleanExit == true {
            all.append(PaneNotice(title: "\(name) stopped unexpectedly", detail: "A bug report helps us find out why",
                                  action: ("Report a bug", reportBug), dismiss: ("Dismiss", { [self] in runtime?.dismissUncleanExit() })))
        }
        all += boardNotices
        if let why = status?.micTrouble {
            let page = SpeechListener.settings(for: why)
            all.append(PaneNotice(title: page == nil ? "\(name) can’t hear you" : "The microphone is off for Boop",
                                  detail: page == nil ? why : "Turn it on to talk to \(name)",
                                  action: page.map { url in ("Open Settings", { Outside.open(url) }) },
                                  dismiss: ("Dismiss", dismissMicTrouble)))
        }
        if status?.writerSignedOut == true, let tool = status?.settings.writer {
            all.append(PaneNotice(title: "\(tool.title) is signed out", detail: "\(name) only has its recorded words until you sign in",
                                  action: ("Sign in", signInToWriter)))
        }
        if restartAgents {
            all.append(PaneNotice(title: "Restart \(toRestart.who)", detail: "\(name) can’t see \(toRestart.them) until then",
                                  dismiss: ("OK", { [self] in restartAgents = false })))
        }
        // A change that failed, at setup or in Settings, until it's dismissed
        // or the hooks change.
        for agent in Agent.allCases where hookErrors[agent] != nil && !hookErrorsDismissed.contains(agent) {
            all.append(PaneNotice(title: "Couldn’t connect \(agent.displayName)", detail: "Its settings are as they were",
                                  action: ("Open Settings", { [self] in pane = .agents }), more: hookErrors[agent],
                                  dismiss: ("Dismiss", { [self] in dismissHookError(agent) })))
        }
        return all
    }

    /// The board's: an update, what's wrong with it, or that it's missing.
    private var boardNotices: [PaneNotice] {
        switch firmwareWrite {
        case .writing(let done):
            return [PaneNotice(title: "Updating the board", detail: "Keep the cable in", progress: done)]
        case .failed(let why):
            return [PaneNotice(title: "The board didn’t update", detail: why.capitalisedFirst, action: ("Try again", updateFirmware),
                               dismiss: ("Dismiss", { [self] in firmwareWrite = .idle }))]
        case .idle, .done: break
        }
        if firmwareOffer != nil, !boardUpdateLater {
            return [PaneNotice(title: "Board update ready", detail: "Plug the board into this Mac. Takes half a minute.",
                               action: ("Update", updateFirmware), more: device.more,
                               dismiss: ("Later", { [self] in boardUpdateLater = true }))]
        }
        if let trouble = boardTrouble { return [trouble] }
        guard bodyMissing else { return [] }
        let here: NoticeAction = ("Use this Mac", { [self] in seekBoard(false) })
        return [PaneNotice(title: "\(name)’s board is disconnected", detail: "Is it plugged in? \(name) is quiet until it’s back.",
                           action: link == .bluetooth ? here : nil,
                           dismiss: ("Dismiss", { [self] in bodyMissedFrom = nil }))]
    }
}

/// Every notice, one under the other; two show, and "3 more" opens the rest in place.
struct NoticeStrip: View {
    let notices: [PaneNotice]
    /// Whether the rest are open, by this key, the same in every copy (as
    /// Details are): FittedScroll lays its content out more than once.
    let foldKey: String
    @ObservedObject private var open = OpenDetails.shared

    /// How many show before "3 more"; with rows under them and little room, one.
    @Environment(\.paneFold) private var fold

    /// The key a model's notices fold under, for a snapshot to open them.
    @MainActor static func foldKey(_ model: AppModel) -> String { "notices@\(ObjectIdentifier(model).hashValue)" }

    var body: some View {
        let most = fold < 3 ? 2 : 1
        let all = notices.count <= most || open.texts.contains(foldKey)
        let shown = all ? notices : Array(notices.prefix(most))
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { i, notice in
                NoticeBox(notice: notice).overlay(alignment: .top) { if i > 0 { Hairline(strong: true).padding(.leading, NoticeBox.text) } }
            }
            if notices.count > most {
                MoreButton(words: all ? "Show fewer" : "\(notices.count - most) more", inset: NoticeBox.text) { open.toggle(foldKey) }.edgeToEdge(Theme.raised)
            }
        }
        .padding(.bottom, Theme.gapTight)
        .transition(.opacity)
    }
}

/// A trouble, on a band across the page: one red mark, and one dark button.
struct NoticeBox: View {
    let notice: PaneNotice
    /// Where its words start.
    static let text: CGFloat = 24

    var body: some View {
        HStack(alignment: .top, spacing: Theme.gapSnug) {
            Image(systemName: notice.progress == nil ? "exclamationmark.circle" : "arrow.down.circle")
                .font(.system(size: 14, weight: .medium)).foregroundStyle(notice.progress == nil ? Theme.clayInk : Theme.ring)
                .frame(width: Self.text - Theme.gapSnug, height: 18)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(notice.title).font(.deskRowStrong).fixedSize(horizontal: false, vertical: true)
                Text(notice.detail).font(.deskSub).foregroundStyle(Theme.inkSoft).fixedSize(horizontal: false, vertical: true)
                if let progress = notice.progress { LevelBar(part: progress).padding(.top, Theme.gapSnug) }
                if let more = notice.more { MoreDetails(more) }
                if notice.action != nil || notice.other != nil {
                    HStack(spacing: Theme.gapSnug) {
                        if let (label, act) = notice.action { Button(label, action: act).buttonStyle(.deskSmall(.ink)) }
                        if let (label, act) = notice.other { Button(label, action: act).buttonStyle(.deskSmall(.soft)) }
                    }
                    .padding(.top, 10)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let (label, act) = notice.dismiss {
                Button { withAnimation(.boopSettle) { act() } } label: { Image(systemName: "xmark") }
                    .buttonStyle(.quietIcon)
                    .help(label).accessibilityLabel(label)
                    // Its cross ends on the page's edge, in line with the title.
                    .padding(.trailing, -7).padding(.vertical, -3)
            }
        }
        .padding(.vertical, Theme.gapMid)
        .edgeToEdge(Theme.raised)
    }
}

/// A bar filled so far, in Boop's colour.
struct LevelBar: View {
    let part: Double
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { g in
            Capsule().fill(Theme.well)
            if part > 0 { Capsule().fill(Theme.ring).frame(width: max(height, g.size.width * min(1, part))) }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityValue(Text(part, format: .percent.precision(.fractionLength(0))))
    }
}

// MARK: - Parts

/// What a click on a session does, after "Click to".
@MainActor func openVerb(_ target: ThreadLink.Target) -> String {
    switch target {
    case .url(let url) where url.hasPrefix("claude:"): "open it in Claude"
    case .url(let url) where url.hasPrefix("codex:"): "open it in Codex"
    case .url: "open it"
    case .app(let id): "switch to " + appName(id)
    case .terminal(let app, _): "open its tab in " + appName(app)
    }
}

/// An app's name by its bundle ID, as Finder shows it. Kept once found: a
/// row asks for it at every status, and each look-up is LaunchServices'.
@MainActor func appName(_ id: String) -> String {
    if let name = appNames[id] { return name }
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return "its app" }
    let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    appNames[id] = name
    return name
}

@MainActor private var appNames: [String: String] = [:]
