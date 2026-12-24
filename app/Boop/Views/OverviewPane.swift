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
            DeskPage(model: model, look: look) {
                switch model.tab {
                case .now: NowScene(model: model, now: now)
                case .boop: BoopScene(model: model)
                case .world: WorldScene(model: model)
                }
            } paper: {
                TabBar(tab: $model.tab)
                Group {
                    switch model.tab {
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

    private var look: DeskLook {
        switch model.tab {
        case .now: now.look
        case .boop: BoopScene.look(model)
        case .world: DeskLook(height: 320, boop: 0, light: model.ownLight)
        }
    }
}

/// What the Now tab shows, worked out once for its scene and its sheet.
@MainActor
struct Now {
    enum Kind { case starting, stopped, connect, empty, needsYou(SessionSummary), agents }
    let kind: Kind
    /// The sheet's agents: all but the one Boop is telling you of.
    let listed: [SessionSummary]
    let notices: [PaneNotice]
    let look: DeskLook

    init(_ model: AppModel) {
        let sessions = model.status?.sessions ?? []
        let asker = sessions.first(where: \.needsYou)
        listed = SessionSummary.byNeed(sessions.filter { $0.key != asker?.key }, finished: model.news.unseen)
        notices = model.notices
        let connected = Agent.allCases.contains { [.installed, .outdated].contains(model.hooks[$0]) }
        kind = if model.startError != nil { .stopped } else if model.status == nil { .starting }
            else if let asker { .needsYou(asker) }
            else if !sessions.isEmpty { .agents }
            else { connected ? .empty : .connect }

        // The tighter the sheet, the further Boop steps back.
        let own = model.ownLight, atDesk = model.status?.snapshot.doing == "working"
        switch kind {
        case .needsYou(let asker):
            let headline = asker.callsYou.count
            look = DeskLook(height: headline > 40 ? 444 : headline > 18 ? 420 : 400, foot: 270, light: Theme.amber, glow: 268, desk: 262, still: .asking)
        case .agents where listed.count > 5 || listed.count + 2 * notices.count > 5:
            look = DeskLook(height: 258, boop: 127, foot: 176, light: Self.light(sessions) ?? own, glow: 180, desk: atDesk ? nil : 178)
        case .agents where !notices.isEmpty:
            look = DeskLook(height: 294, boop: 154, foot: 206, light: Self.light(sessions) ?? own, glow: 212, desk: atDesk ? nil : 208)
        case .agents:
            look = DeskLook(foot: atDesk ? 242 : 264, light: Self.light(sessions) ?? own, desk: atDesk ? nil : 262)
        case .starting, .empty:
            look = notices.isEmpty ? DeskLook(height: 456, boop: 238, foot: 340, light: own, glow: 330, strength: 0.35)
                : DeskLook(foot: 264, light: own, strength: 0.35, desk: 262)
        case .connect:
            look = notices.isEmpty ? DeskLook(height: 456, boop: 228, foot: 306, light: own, glow: 330, strength: 0.6, still: .asking)
                : DeskLook(foot: 264, light: own, desk: 262, still: .asking)
        case .stopped:
            look = DeskLook(height: 456, boop: 250, foot: 306, light: own, glow: 330, strength: 0.35)
        }
    }

    /// The light of the first agent at work, which Boop works in.
    private static func light(_ sessions: [SessionSummary]) -> Color? {
        sessions.first { $0.status == .working }.map(AgentLights.shared.light)
    }
}

/// The scene over the Now tab: how Boop feels, Talk and Hush, and who needs you.
private struct NowScene: View {
    @ObservedObject var model: AppModel
    let now: Now

    var body: some View {
        VStack(spacing: 0) {
            DeskHeader(title: model.name, back: nil, mood: mood) {
                if model.status != nil { DeskControls(model: model) }
            }
            Spacer(minLength: 0)
            words.padding(.bottom, DeskLook.overlap + 22)
        }
    }

    /// Its mood, and why, or only "Calm" when there's no more to it.
    private var mood: (String, why: String?)? {
        guard let status = model.status else {
            return model.startError == nil ? ("Waking up", nil) : nil
        }
        if case .needsYou = now.kind { return (status.moodTitle, nil) }
        return (status.moodTitle, status.moodWhy)
    }

    @ViewBuilder private var words: some View {
        switch now.kind {
        case .needsYou(let asker):
            let opens = asker.target
            DeskWords(headline: asker.callsYou,
                      sub: asker.askLine,
                      needsYou: true) {
                if let opens {
                    HStack(spacing: Theme.gapSnug) {
                        DeskIconButton(symbol: "xmark", label: "Stop showing this. It still waits for you where it runs.", size: 44) {
                            model.dismiss(asker)
                        }
                        Button("Open") { model.open(asker) }.buttonStyle(.desk(.amber, height: 44))
                            .help(openVerb(opens).capitalisedFirst)
                    }
                } else {
                    Button("Dismiss") { model.dismiss(asker) }.buttonStyle(.desk(.amber, height: 44))
                        .help("Stop showing this. It still waits for you where it runs.")
                }
            }
        case .connect: DeskWords(headline: "Connect your agents") { EmptyView() }
        case .stopped:
            DeskWords(headline: "Boop couldn’t start") {
                Button("Try again", action: model.start).buttonStyle(.desk(.white, height: 44))
            }
        case .starting, .empty, .agents: EmptyView()
        }
    }
}

/// Hush and Talk, at the top right of the scene.
struct DeskControls: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: Theme.gapSnug) {
            if let until = model.status?.quietUntil { quiet(until) } else {
                DeskIconButton(symbol: "moon", label: "Hush for \(Core.quietForMs / 60_000) minutes") { model.runtime?.quietForAWhile() }
            }
            Button("Talk", action: model.startTalking).buttonStyle(.desk(.glass))
                .help("Talk to \(model.name) with the Mac's mic. Try “how many agents are running?”")
                .accessibilityLabel("Talk to \(model.name)")
        }
    }

    /// While it's quiet for a while, how long until it talks again,
    /// counting down; a click ends it now.
    private func quiet(_ until: Date) -> some View {
        Button { model.runtime?.quietForAWhile(false) } label: {
            Ticking(.periodic(from: .now, by: 15)) { date in
                Text("Quiet \(max(1, Int((until.timeIntervalSince(date) / 60).rounded(.up))))m")
            }
        }
        .buttonStyle(.desk(.white))
        .help("Click to let \(model.name) talk now")
        .accessibilityLabel("Quiet for now. Let \(model.name) talk again")
    }
}

extension Runtime.Status {
    /// Its mood in a word or two, "Very cross", or that it sleeps.
    var moodTitle: String {
        snapshot.doing == "asleep" ? "Asleep" : CharacterPack.active.title(snapshot.mood, level: moodLevel)
    }

    /// Why, short enough for a line: today's special day, what moved its
    /// mood, or what it's at. Nothing for a calm one with nothing to say.
    var moodWhy: String? {
        if let day = celebrating.first?.why { return day }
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

/// The Now tab's sheet: what's wrong, your agents, or the way to connect one.
private struct NowSheet: View {
    @ObservedObject var model: AppModel
    let now: Now

    var body: some View {
        FittedScroll(folds: AgentList.steps.count - 1) {
            VStack(alignment: .leading, spacing: 14) {
                if !now.notices.isEmpty { NoticeStrip(notices: now.notices, foldKey: NoticeStrip.foldKey(model)) }
                switch now.kind {
                case .connect: connect
                case .empty: earlier
                case .needsYou, .agents: AgentList(model: model, sessions: now.listed)
                case .starting, .stopped: EmptyView()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Each agent on this Mac, and its Connect.
    @ViewBuilder private var connect: some View {
        let here = Agent.allCases.filter(model.installer.detected)
        DeskRows {
            ForEach(here.isEmpty ? Agent.allCases : here, id: \.self) { agent in
                DeskRow(title: agent.displayName, sub: here.isEmpty ? "Not on this Mac yet" : "On this Mac") {
                    if !here.isEmpty { Button("Connect") { model.install(agent) }.buttonStyle(.desk(.ink)) }
                }
            }
        }
    }

    @ViewBuilder private var earlier: some View {
        if let turns = model.status?.earlier, !turns.isEmpty {
            VStack(alignment: .leading, spacing: Theme.gapTight) {
                Text("Earlier").font(.deskSub).foregroundStyle(Theme.inkSoft)
                    .accessibilityAddTraits(.isHeader)
                ForEach(Array(turns.prefix(3).enumerated()), id: \.element.key) { i, turn in
                    if i > 0 { Hairline() }
                    AgentRow(model: model, session: turn, earlier: true)
                }
            }
        }
    }
}

/// Your agents, a row each: its Boop on its own light, its name, what it's
/// at in a few words, and for how long. A long list folds under "5 more",
/// which opens it in place.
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
        let folds = sessions.count > most
        let all = open.texts.contains(Self.moreKey)
        let rows = folds && !all ? Array(sessions.prefix(most)) : sessions
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.key) { i, session in
                VStack(spacing: 0) {
                    if i > 0 { Hairline() }
                    AgentRow(model: model, session: session)
                }
            }
            if folds {
                Hairline()
                MoreButton(words: all ? "Show fewer" : "\(sessions.count - most) more") { open.toggle(Self.moreKey) }
            }
        }
        // Rows coming, going and changing places spring into place; the
        // words change with every call an agent makes, so they just change.
        .animation(.boopPop, value: rows.map { [$0.key, "\($0.status)"] })
    }
}

/// "5 more", under a list that's folded.
private struct MoreButton: View {
    let words: String
    let act: () -> Void

    var body: some View {
        Button { withAnimation(.boopSettle) { act() } } label: {
            Text(words).font(.deskButton).foregroundStyle(Theme.inkSoft)
                .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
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

    var body: some View {
        let opens = session.target, pointed = hovering && opens != nil
        Button { model.open(session) } label: {
            Ticking(.periodic(from: .now, by: 30)) { date in
                HStack(spacing: Theme.gapMid) {
                    LitBoop(look: earlier ? .asleep : SmallBoop(session, finished: model.news.unseen.contains(session.key), now: date),
                            color: model.color, light: AgentLights.shared.light(session))
                        .frame(width: 58, height: 43)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(session.title).font(.deskRowStrong).foregroundStyle(Theme.ink)
                            .lineLimit(1).truncationMode(.tail)  // cut: whole in .help
                        Text(pointed ? session.place : line(date)).font(.deskLine)
                            .foregroundStyle(session.needsYou && !pointed ? Theme.amberInk : Theme.inkSoft)
                            .lineLimit(1).truncationMode(.tail)  // cut: whole in .help
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if pointed {
                        Text("Open").font(.deskButton).foregroundStyle(Theme.fillLabel)
                            .padding(.horizontal, Theme.gap).frame(height: 36)
                            .background(Theme.fill, in: Capsule())
                            .padding(.vertical, -4)
                    } else {
                        Text(when(date)).font(.deskLine.monospacedDigit()).foregroundStyle(Theme.inkSoft).fixedSize()
                    }
                }
                .padding(.vertical, 7)
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .disabled(opens == nil)
        .help(help(opens))
        .accessibilityElement(children: .combine)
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
/// person can do about it, and one to put it away. The raw detail, if
/// there's any, is behind Details.
struct PaneNotice: Identifiable {
    let title: String
    let detail: String
    var action: NoticeAction?
    var more: String?
    var dismiss: NoticeAction?
    /// How far something it waits for has got.
    var progress: Double?
    var id: String { title }
}

extension AppModel {
    /// Every trouble worth a card, most urgent first.
    var notices: [PaneNotice] {
        var all: [PaneNotice] = []
        if let startError {
            return [PaneNotice(title: "What went wrong", detail: startError, action: ("Report a bug", reportBug))]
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
                                  action: page.map { url in ("Open Settings", { NSWorkspace.shared.open(url) }) },
                                  dismiss: ("Dismiss", dismissMicTrouble)))
        }
        if status?.writerSignedOut == true, let tool = status?.settings.writer {
            all.append(PaneNotice(title: "\(tool.title) is signed out", detail: "\(name) only has its recorded words until you sign in",
                                  action: ("Sign in", signInToWriter)))
        }
        if restartAgents {
            all.append(PaneNotice(title: "Restart the agents you have open", detail: "\(name) can’t see them until then",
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
        let here: NoticeAction = ("Show on this Mac", useSimulator)
        return [PaneNotice(title: "Can’t find \(name)’s board", detail: "Is it plugged in, with its screen on?",
                           action: Self.offersSimulator ? here : nil,
                           dismiss: ("Dismiss", { [self] in bodyMissedFrom = nil }))]
    }
}

/// Every notice, a card each; two show, and "3 more" opens the rest in place.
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
        VStack(alignment: .leading, spacing: 10) {
            ForEach(all ? notices : Array(notices.prefix(most))) { NoticeBox(notice: $0) }
            if notices.count > most {
                MoreButton(words: all ? "Show fewer" : "\(notices.count - most) more") { open.toggle(foldKey) }
                    .padding(.vertical, -6)
            }
        }
        .transition(.opacity)
    }
}

struct NoticeBox: View {
    let notice: PaneNotice

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.hair) {
            Text(notice.title).font(.deskRowStrong).fixedSize(horizontal: false, vertical: true)
            Text(notice.detail).font(.deskLine).foregroundStyle(Theme.inkSoft).fixedSize(horizontal: false, vertical: true)
            if let progress = notice.progress {
                LevelBar(part: progress).padding(.top, 14)
            }
            if let more = notice.more { MoreDetails(more) }
            if notice.action != nil || notice.dismiss != nil {
                HStack(spacing: Theme.gapSnug) {
                    if let (label, act) = notice.action {
                        Button(label, action: act).buttonStyle(.desk(.raised))
                    }
                    if let (label, act) = notice.dismiss {
                        Button(label) { withAnimation(.boopSettle) { act() } }
                            .buttonStyle(.desk(notice.action == nil ? .raised : .soft))
                    }
                }
                .padding(.top, 10)
            }
        }
        .padding(Theme.gap)
        .frame(maxWidth: .infinity, alignment: .leading)
        .deskCard()
    }
}

/// A bar filled so far, in Boop's blue.
struct LevelBar: View {
    let part: Double

    var body: some View {
        GeometryReader { g in
            Capsule().fill(Theme.hairline)
            Capsule().fill(Theme.ring).frame(width: max(10, g.size.width * min(1, max(0, part))))
        }
        .frame(height: 10)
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
