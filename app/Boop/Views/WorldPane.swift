import BoopKit
import SwiftUI

/// The World tab's scene: the globe with everyone on it.
struct WorldScene: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let world = model.status?.world, offline = WorldPane.offline(model.status), boops = model.globeBoops
        ZStack(alignment: .top) {
            GlobeView(globe: model.globe, boops: boops, me: model.isInWorld ? model.globeMe : nil,
                      size: CGSize(width: Theme.width, height: 216), offline: offline, wave: model.worldWave) { id in
                withAnimation(.boopSettle) { model.worldPick = id }
            }
            DeskHeader(title: model.name, mood: place.map { ($0, nil) }) {
                HStack(spacing: Theme.gapSnug) {
                if offline {
                    Text("Offline").font(.boop(14)).foregroundStyle(Theme.skySoft)
                        .help(world?.link.trouble ?? "The world isn’t reachable from here")
                } else if model.worldWave != nil {
                    Text("Sent").font(.boop(14)).foregroundStyle(Theme.skySoft)
                } else if let (from, kind) = model.owedGesture {
                    Button("\(WorldPane.verb(kind)) back") { model.sendGesture(kind, to: from) }.buttonStyle(.desk(.glass))
                }
                SettingsButton(model: model)
                }
            }
        }
        .onAppear { turn(to: boops.first, gently: false) }
        .onChange(of: boops.first?.spot) { turn(to: boops.first, gently: true) }
    }

    /// "3rd today", once it has a place.
    private var place: String? {
        guard model.isInWorld, let league = model.status?.world?.link.league else { return nil }
        if let me = league.today?.me { return me.xp > 0 ? "\(World.ordinal(me.place)) today" : nil }
        return league.today == nil ? league.me.map { "\(World.ordinal($0.place)) this week" } : nil
    }

    /// What its first open would wait on: the land, and everyone's Boops.
    static func warm() {
        Task.detached(priority: .utility) { Globe.warm() }
        SlimeStills.shared.want(BuddyColor.all.flatMap { color in [SmallBoop.happy, .asleep].map { $0.snapshot(color: color.id) } })
    }

    /// Your own side of the world.
    private func turn(to me: GlobeBoop?, gently: Bool) {
        if model.globe.pointing.id == nil, let me { model.globe.look(over: me.spot, gently: gently) }
    }
}

extension AppModel {
    /// Your own id on the globe, before the world has given you one too.
    var globeMe: String { status?.world?.link.id ?? "me" }

    var isInWorld: Bool { status?.settings.worldOn == true }

    /// Everyone on the globe, you first: the league's, and who came by today
    /// if their clock is known.
    var globeBoops: [GlobeBoop] {
        guard let world = status?.world else { return [] }
        let mine = GlobeBoop(id: globeMe, name: name, color: color, activity: status?.snapshot.doing == "asleep" ? .asleep : .coding, offset: world.utcOffset)
        var seen = Set([globeMe]), places = Set<String>()
        let others = (world.link.league?.everyone ?? []).filter { seen.insert($0.id).inserted }
            .compactMap { GlobeBoop(id: $0.id, name: $0.name, color: $0.color, activity: $0.activity, offset: $0.utcOffset) }
            // One in each place, so none hides another.
            .filter { $0.spot != mine?.spot && places.insert("\($0.spot)").inserted }
        return (mine.map { [$0] } ?? []) + others.prefix(24)
    }

    /// The newest one who said hello today and had none back: who, and what
    /// to send.
    var owedGesture: (String, World.GestureKind)? {
        guard let world = status?.world, isInWorld, world.inWorld, !worldSending else { return nil }
        for arrival in world.link.today where arrival.plays {
            guard let from = arrival.fromID, let back = WorldPane.answer(to: arrival), worldSent[from]?.sent.isEmpty != false else { continue }
            return (from, back)
        }
        return nil
    }
}

/// The World tab's sheet (documentation/behaviour.md#growth): the day's league
/// and the week's, how you stand, and what other Boops did for yours. A row
/// turns the globe to that Boop, and opens its page. The league is fetched
/// only while this tab is in sight (`AppModel.tab`).
struct WorldPane: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var open = OpenDetails.shared

    /// The rows the list shows, at each step of `paneFold`.
    static let steps = [7, 6, 5, 4, 3]
    /// The most the server sends that are worth a list.
    static let longest = 10
    /// The key the whole list is open under, in the place of how you stand.
    static let moreKey = "league.more"
    static let arrivalsKey = "arrivals.more"
    /// Under this many Boops with XP, no percent: it says nothing yet.
    static let percentFrom = 50

    /// Which list shows: each Boop's own day, the week, or what came for yours.
    enum Board: CaseIterable { case today, week, arrivals }

    var body: some View {
        FittedScroll(folds: Self.steps.count - 1, whole: open.texts.contains(Self.moreKey)) {
            WorldSheet(model: model).padding(.bottom, Theme.gapMid)
        }
        // Its rows come in softly in the place of their shapes.
        .animation(.boopSettle, value: model.status?.world?.link.league == nil)
    }

    static func offline(_ status: Runtime.Status?) -> Bool {
        guard let status, status.settings.worldOn else { return false }
        return status.world == nil || status.world?.link.trouble != nil
    }

    // MARK: In words

    /// How you stand among everyone, kept on one line.
    static func standing(_ league: World.League) -> String {
        if let p = league.me?.topPercent, league.withXP >= percentFrom {
            return "Top \(p)% of \(league.total.formatted()) Boops".replacingOccurrences(of: " ", with: "\u{A0}")
        }
        return "\(league.total.formatted()) \(league.total == 1 ? "Boop" : "Boops") in the world".replacingOccurrences(of: " ", with: "\u{A0}")
    }

    /// When the week's league ends: "Ends in 2 days".
    static func ends(_ league: World.League, now: Date = Date()) -> String? {
        guard let ends = league.ends else { return nil }
        let days = Int(ceil(ends.timeIntervalSince(now) / 86_400))
        return days <= 1 ? (ends.timeIntervalSince(now) < 12 * 3600 ? "Ends today" : "Ends tomorrow") : "Ends in \(days) days"
    }

    /// "Bean was first yesterday, with 236 XP" A day counts once it has
    /// ended everywhere, so it may be the day before: then its weekday.
    static func crownLine(_ crown: World.League.Crown, you: String?, name: String, now: Date = Date(), time: LocalTime = LocalTime()) -> String {
        let ms = Int64(now.timeIntervalSince1970 * 1000)
        let recent = [time.day(ms), time.day(ms - 86_400_000)].contains(crown.day)
        let weekday = time.weekday(of: crown.day)
        let when = recent || weekday.isEmpty ? "yesterday" : "on \(weekday)"
        return "\(crown.id == you ? name : crown.name) was first \(when), with \(crown.xp.formatted()) XP"
    }

    /// The Boop just ahead: "37 XP behind Nori"; and what would pass it, for
    /// whoever points at that.
    static func rival(_ me: World.League.Me) -> (lead: String, more: String?)? {
        if let ahead = me.ahead {
            let need = ahead.by + 1
            let ships = (need + Growth.shipXP - 1) / Growth.shipXP, turns = (need + Growth.turnXP - 1) / Growth.turnXP
            let words = ["One", "Two", "Three"]
            let more = ships <= 3 ? "\(words[ships - 1]) \(ships == 1 ? "ship" : "ships") would pass \(ahead.name)"
                : "\(turns.formatted()) turns would pass \(ahead.name)"
            return (ahead.by == 0 ? "Level with \(ahead.name)" : "\(ahead.by.formatted()) XP behind \(ahead.name)", more)
        }
        guard me.xp > 0 else { return nil }
        if let behind = me.behind { return ("First, \(behind.by.formatted()) XP ahead of \(behind.name)", nil) }
        return ("First", nil)
    }

    /// The kinds a card offers: a wave, a heart and a boop, and first a cheer while it ships.
    static func gestures(for activity: World.Activity) -> [World.GestureKind] {
        (activity == .shipping ? [.cheer] : []) + [.wave, .heart, .boop]
    }

    /// A gesture's button word.
    static func verb(_ kind: World.GestureKind) -> String {
        switch kind {
        case .boop: "Boop"
        case .wave: "Wave"
        case .heart: "Heart"
        case .cheer: "Cheer"
        }
    }

    /// "You two": what each last sent the other, and the last week you beat them.
    static func youTwo(_ b: World.Profile.Between, them: String, you: String, now: Date = Date()) -> [(words: String, back: World.GestureKind?)] {
        var out: [(String, World.GestureKind?)] = []
        if let sent = b.fromThem, let kind = World.GestureKind(rawValue: sent.kind) {
            let did = switch kind {
            case .boop: "booped \(you)"
            case .wave: "waved at \(you)"
            case .heart: "sent \(you) a heart"
            case .cheer: "cheered your ship"
            }
            out.append(("\(them) \(did) \(ago(sent.at, now: now))", kind == .cheer ? .heart : kind))
        }
        if let week = b.youBeatThem { out.append(("You beat \(them) \(weeksAgo(week, now: now))", nil)) }
        return out
    }

    /// "today", "yesterday", "3 days ago".
    static func ago(_ iso: String, now: Date) -> String {
        guard let at = World.iso.date(from: iso) else { return "lately" }
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: at), to: Calendar.current.startOfDay(for: now)).day ?? 0
        return days <= 0 ? "today" : days == 1 ? "yesterday" : "\(days) days ago"
    }

    /// "last week", "2 weeks ago", for a week's Monday.
    static func weeksAgo(_ monday: String, now: Date) -> String {
        guard let at = World.iso.date(from: monday + "T00:00:00Z") else { return "lately" }
        let weeks = Int(now.timeIntervalSince(at) / (7 * 86_400))
        return weeks <= 1 ? "last week" : "\(weeks) weeks ago"
    }

    /// Where it is, with what it's doing: "Testing, in Europe or Africa".
    static func doing(_ activity: World.Activity, in region: World.Region?) -> String {
        doing(activity).capitalisedFirst + (region.map { ", \($0.within)" } ?? "")
    }

    /// What a Boop is doing, in the app's words: the wire's idle is resting.
    static func doing(_ activity: World.Activity) -> String {
        activity == .idle ? "resting" : activity.words
    }

    /// Under the buttons: why they can't be pressed, or how the last went,
    /// and whether that's a failure.
    static func sentWords(_ sent: AppModel.WorldSend, name: String, asleep: Bool, world: Runtime.WorldStatus, me: String) -> (String, Bool)? {
        if !world.inWorld { return ("\(me) is still finding its way into the world", false) }
        if sent.failed != nil { return ("That didn’t go through", true) }
        if sent.sending != nil { return nil }
        return asleep && !sent.sent.isEmpty ? ("\(name) will see it when it wakes", false) : nil
    }

    /// What goes back for what came: a wave for a wave, a heart for a cheer.
    static func answer(to arrival: WorldLink.Arrival) -> World.GestureKind? {
        arrival.counts.first.map { $0.kind == .cheer ? .heart : $0.kind }
    }

    /// Who came by, and what they did: "Plum", "waved". A Boop sent as a
    /// boop arrives as a hello.
    static func words(_ arrival: WorldLink.Arrival) -> (who: String, did: String) {
        let n = arrival.counts.first?.n ?? 1
        let who = n > 1 ? "\(n) Boops" : arrival.fromName ?? "Someone" + (arrival.region.map { " \($0.within)" } ?? "")
        let did = arrival.counts.enumerated().map { i, c in
            let deed = switch c.kind {
            case .boop: "said hi"
            case .wave: "waved"
            case .heart: c.n > 1 ? "sent hearts" : "sent a heart"
            case .cheer: "cheered your ship"
            }
            return i == 0 ? deed : "\(c.n) \(deed)"
        }
        return (who, did.joined(separator: ", "))
    }
}

/// What's on the sheet, laid out at each step of its folding.
private struct WorldSheet: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var open = OpenDetails.shared
    @Environment(\.paneFold) private var fold

    var body: some View {
        if let status = model.status {
            if !status.settings.worldOn {
                join
            } else if let world = status.world {
                content(world)
            } else {
                offlineWords
            }
        }
    }

    private var offlineWords: some View {
        Text("Can’t reach the world. \(model.name) keeps trying.").font(.deskLine).foregroundStyle(Theme.inkSoft).frame(minHeight: 44)
    }

    /// Not in the world, by your choice or not asked yet: what it is, and the
    /// way in.
    private var join: some View {
        VStack(spacing: Theme.deskGap) {
            VStack(spacing: Theme.gapTight) {
                Text("Join the world").font(.boop(18, .bold)).accessibilityAddTraits(.isHeader)
                Text("See other people’s Boops, and wave at them.").font(.deskRow)
            }
            .padding(.top, Theme.gapSnug)
            DeskRows {
                fact("They see", "Name, colour, level, XP, time zone, what \(model.name) is doing, and counts like tests passed")
                fact("They never see", "Projects, files or words")
            }
            Button("Join") { model.change { $0.answerWorld(join: true) } }
                .buttonStyle(.desk(.ink, height: Theme.buttonMain, wide: true))
            Button("Not now") {
                model.change { $0.answerWorld(join: false) }
                withAnimation(.boopSettle) { model.tab = .now }
            }
            .buttonStyle(.plain).font(.deskRow).foregroundStyle(Theme.inkSoft)
        }
        .frame(maxWidth: .infinity)
    }

    private func fact(_ title: String, _ words: String) -> some View {
        DeskRow(title: title) {
            Text(words).font(.deskSub).foregroundStyle(Theme.inkSoft).multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 204, alignment: .trailing).padding(.vertical, Theme.gapSnug).onTheLine()
        }
    }

    // MARK: The lists

    @ViewBuilder private func content(_ world: Runtime.WorldStatus) -> some View {
        let league = world.link.league, offline = world.link.trouble != nil
        // A server with no Today board has the week's alone.
        let board = model.worldBoard == .today && league != nil && league?.today == nil ? .week : model.worldBoard
        VStack(alignment: .leading, spacing: 6) {
            titles(board, league: league, world: world)
            switch board {
            case .arrivals: arrivals(world.link.today)
            case .today, .week:
                if let league {
                    let today = board == .today ? league.today : nil
                    list(rows: today?.rows ?? league.rows, me: today.map { $0.me } ?? league.me, crown: today?.crown?.id, world: world, today: today != nil)
                        .opacity(offline ? 0.55 : 1)
                    if !open.texts.contains(WorldPane.moreKey) { standing(league, today: today, world: world) }
                } else if offline {
                    offlineWords
                } else {
                    LeaguePlaceholder()
                }
            }
        }
    }

    /// "Today, This week, For Mochi".
    private func titles(_ board: WorldPane.Board, league: World.League?, world: Runtime.WorldStatus) -> some View {
        HStack(spacing: Theme.gapTight) {
            if league == nil || league?.today != nil { title("Today", .today, board) }
            title("This week", .week, board)
            title("For \(model.name)", .arrivals, board,
                  news: board != .arrivals && (world.link.today.first.map { $0.at > model.worldSeen } ?? false))
        }
    }

    private func title(_ words: String, _ board: WorldPane.Board, _ shown: WorldPane.Board, news: Bool = false) -> some View {
        let on = board == shown
        return Button {
            withAnimation(.boopSettle) { model.worldBoard = board }
        } label: {
            Text(words).font(.boop(13, on ? .bold : .medium)).fixedSize()
                // Beside the words, which stay in the middle.
                .overlay(alignment: .trailing) {
                    if news { Circle().fill(Theme.careSignal).frame(width: 6, height: 6).offset(x: 11).accessibilityLabel("Something new") }
                }
            .foregroundStyle(on ? Theme.ink : Theme.inkSoft)
            .frame(maxWidth: .infinity).frame(height: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? [.isSelected, .isHeader] : [])
    }

    /// The top rows, and your own after them if it's lower.
    private func list(rows: [World.League.Row], me: World.League.Me?, crown: String?, world: Runtime.WorldStatus, today: Bool) -> some View {
        let whole = open.texts.contains(WorldPane.moreKey)
        let room = whole ? WorldPane.longest : WorldPane.steps[min(fold, WorldPane.steps.count - 1)]
        var top = Array(rows.prefix(room))
        if let me, !top.contains(where: { $0.id == world.link.id }) {
            let mine = rows.first { $0.id == world.link.id } ?? World.League.Row(
                place: me.place, id: world.link.id ?? "me", name: model.name, level: 0, color: model.color, activity: .coding, xp: me.xp)
            top = top.prefix(room - 1) + [mine]
        }
        return VStack(alignment: .leading, spacing: 0) {
            if top.isEmpty {
                Text(today ? "No XP yet today" : "No XP yet this week").font(.deskRow).foregroundStyle(Theme.inkSoft).frame(minHeight: 44)
            }
            ForEach(Array(top.enumerated()), id: \.element.id) { i, row in
                // Your own row's band has edges of its own.
                if i > 0 { Hairline().opacity([row.id, top[i - 1].id].contains(world.link.id) ? 0 : 1) }
                LeagueRow(model: model, pointing: model.globe.pointing, row: row, you: row.id == world.link.id, crowned: row.id == crown, today: today,
                          height: whole ? 28 : 44)
            }
            if whole || rows.count > top.count {
                Hairline().opacity(top.last?.id == world.link.id ? 0 : 1)
                MoreButton(words: whole ? "Show fewer" : "\(min(rows.count, WorldPane.longest) - top.count) more") { open.toggle(WorldPane.moreKey) }
            }
        }
    }

    /// Who's just ahead and among how many, or how old this is. Who was
    /// first yesterday is on pointing: the list has its crown.
    @ViewBuilder private func standing(_ league: World.League, today: World.League.Today?, world: Runtime.WorldStatus) -> some View {
        let rival = (today.map { $0.me } ?? league.me).flatMap(WorldPane.rival)
        let offline = world.link.trouble != nil
        let parts = offline ? [world.link.leagueAt.map { "As of \($0.formatted(.short))" }]
            : [today == nil ? WorldPane.ends(league) : nil, rival?.lead, WorldPane.standing(league)]
        Text(parts.compactMap { $0 }.map { $0 + "." }.joined(separator: " "))
            .font(.deskSub).foregroundStyle(Theme.inkSoft).fixedSize(horizontal: false, vertical: true)
            .help([rival?.more, today?.crown.map { WorldPane.crownLine($0, you: world.link.id, name: model.name) }].compactMap { $0 }.joined(separator: "\n"))
    }

    // MARK: For Boop

    /// What other Boops did today, newest first, and an answer to each that
    /// can have one.
    @ViewBuilder private func arrivals(_ today: [WorldLink.Arrival]) -> some View {
        let whole = open.texts.contains(WorldPane.arrivalsKey)
        let room = whole ? today.count : max(3, 7 - fold)
        VStack(alignment: .leading, spacing: 0) {
            if today.isEmpty {
                Text("No hellos yet today").font(.deskRow).foregroundStyle(Theme.inkSoft).frame(minHeight: Theme.row)
            }
            ForEach(today.prefix(room)) { arrival in
                let (who, did) = WorldPane.words(arrival)
                if arrival.id != today.first?.id { Hairline() }
                HStack(spacing: Theme.gapMid) {
                    Text(arrival.at.formatted(.short)).font(.deskLine).monospacedDigit().foregroundStyle(Theme.inkSoft)
                        .fixedSize().frame(width: 40, alignment: .leading).onTheLine()
                    (Text(who).fontWeight(.semibold) + Text(" " + did)).font(.deskRow)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let from = arrival.fromID, let back = WorldPane.answer(to: arrival) {
                        if model.worldSent[from]?.sent.isEmpty == false {
                            Text("Sent one back").font(.deskLine).foregroundStyle(Theme.inkSoft)
                        } else {
                            Button("\(WorldPane.verb(back)) back") { model.sendGesture(back, to: from) }
                                .buttonStyle(.deskSmall(.soft)).disabled(model.worldSending)
                        }
                    }
                }
                .frame(minHeight: Theme.row)
                .accessibilityElement(children: .contain)
            }
            if whole || today.count > room {
                Hairline()
                MoreButton(words: whole ? "Show fewer" : "\(today.count - room) more") { open.toggle(WorldPane.arrivalsKey) }
            }
        }
        .onAppear { model.worldSeen = Date() }
        .onChange(of: today.first?.id) { model.worldSeen = Date() }
    }
}

private struct LeagueRow: View {
    @ObservedObject var model: AppModel
    @ObservedObject var pointing: GlobeState.Pointing
    let row: World.League.Row
    let you: Bool, crowned: Bool, today: Bool
    let height: CGFloat

    var body: some View {
        let lit = pointing.id.map { $0 == row.id } ?? you
        Button { withAnimation(.boopSettle) { model.worldPick = row.id } } label: {
            HStack(spacing: 0) {
                Text("\(row.place)").font(.deskSub).monospacedDigit().foregroundStyle(Theme.inkSoft).onTheLine()
                    .frame(minWidth: 22, alignment: .leading)
                CutBoop(look: row.activity == .asleep ? .asleep : .happy, color: row.color, width: height * 0.8)
                    .padding(.trailing, 10)
                (Text(row.name).fontWeight(.semibold) + Text(crowned ? " \(Image(systemName: "crown.fill"))" : "").font(.caption).foregroundStyle(Theme.medal(0))
                    + Text(" " + WorldPane.doing(row.activity)).foregroundStyle(Theme.inkSoft))
                    .font(.deskRow)
                    .lineLimit(1)  // cut: a league row is one line; the whole name is on its page
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(row.xp.formatted()).font(.deskRow).monospacedDigit().fixedSize()
            }
            .foregroundStyle(Theme.ink)
            .frame(height: height)
            .background { if lit { Rectangle().fill(Theme.well).padding(.horizontal, -Theme.deskGutter) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Pointing at a name turns the globe to it, and back to you after.
        .onHover { over in
            if over {
                pointing.id = row.id
                turn(to: row.id)
            } else if pointing.id == row.id {
                pointing.id = nil
                turn(to: model.globeMe)
            }
        }
        .accessibilityLabel("\(row.place). \(row.name)\(you ? ", you" : ""), \(WorldPane.doing(row.activity)), \(row.xp) XP \(today ? "today" : "this week")\(crowned ? ", first yesterday" : "")")
    }

    private func turn(to id: String) {
        guard let offset = id == model.globeMe ? model.status?.world?.utcOffset : row.utcOffset else { return }
        model.globe.look(over: Globe.spot(offset: offset, id: id), gently: true)
    }
}

/// The league before it's fetched: its rows' shapes, with nothing in them.
struct LeaguePlaceholder: View {
    /// Each row's name, as a part of the widest.
    private static let names: [CGFloat] = [0.7, 0.5, 0.85, 0.45, 0.6]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Self.names, id: \.self) { part in
                if part != Self.names[0] { Hairline() }
                HStack(spacing: 0) {
                    Capsule().fill(Theme.well).frame(width: 9, height: 12).frame(width: 22, alignment: .leading)
                    UnevenRoundedRectangle(topLeadingRadius: 17, bottomLeadingRadius: 11, bottomTrailingRadius: 11, topTrailingRadius: 17, style: .continuous)
                        .fill(Theme.well).frame(width: 35, height: 27).padding(.trailing, 10)
                    Capsule().fill(Theme.well).frame(width: 146 * part, height: 12)
                    Spacer()
                    Capsule().fill(Theme.well).frame(width: 26, height: 12)
                }
                .frame(height: 44)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Looking round the world")
    }
}

// MARK: - A Boop's page

/// Another Boop, or yours as others see it: where it is, what it's doing,
/// its numbers, and what you can send it.
struct FriendPage: View {
    @ObservedObject var model: AppModel
    let id: String

    private static let size = CGSize(width: Theme.width, height: 216)
    private static let frame = Globe.Frame(middle: CGPoint(x: 180, y: 367), radius: 283)
    /// How far down it stands on its globe.
    private static let foot: CGFloat = 165

    private var world: Runtime.WorldStatus? { model.status?.world }
    private var isYou: Bool { id == model.globeMe }
    /// Its page, once it's fetched; before that, what its row said.
    private var profile: World.Profile? { world?.link.profile.flatMap { $0.id == id ? $0 : nil } }
    private var row: World.League.Row? {
        world?.link.league?.everyone.first { $0.id == id }
    }
    private var name: String { profile?.name ?? row?.name ?? (isYou ? model.name : "A Boop") }
    private var activity: World.Activity { profile?.activity ?? row?.activity ?? .idle }
    private var color: Int { profile?.color ?? row?.color ?? (isYou ? model.color : 0) }

    var body: some View {
        DeskPage(model: model, look: DeskLook(height: Self.size.height, boop: 0, light: .clear)) {
            ZStack(alignment: .top) {
                scene
                DeskHeader(title: name, back: { withAnimation(.boopSettle) { model.worldPick = nil } })
            }
        } paper: {
            FittedScroll(folds: 1) { sheet }
        }
    }

    private var scene: some View {
        let offset = profile?.utcOffset ?? row?.utcOffset ?? (isYou ? world?.utcOffset : nil)
        let boop = GlobeBoop(id: id, name: name, color: color, activity: activity, offset: offset)
        let spot = boop?.spot ?? Globe.Spot(0, 10)
        return ZStack(alignment: .topLeading) {
            GlobePicture(size: Self.size, frame: Self.frame, eye: Globe.Spot(spot.lon, spot.lat - 46))
            LitBoop(look: activity == .asleep ? .asleep : .happy, color: color, light: AppModel.ownLight(color), width: 129)
                .alignmentGuide(.top) { $0.height - Self.foot }
                .alignmentGuide(.leading) { $0.width / 2 - Theme.width / 2 }
            if let boop {
                GlobeLabel(name: boop.name, sub: boop.time).position(x: Theme.width / 2, y: 183)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .accessibilityHidden(true)
    }

    private var sheet: some View {
        VStack(alignment: .leading, spacing: Theme.gapSnug) {
            if isYou {
                Text("How others see \(model.name)").font(.deskSub).foregroundStyle(Theme.inkSoft)
            } else if let world {
                gestures(world)
            }
            VStack(spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.gapSnug) {
                    Text("Level \((profile?.level ?? row?.level ?? 1).formatted())").font(.boop(16, .bold))
                    if let medals = profile?.medals, medals.any { MedalsRow(medals: medals) }
                    Spacer(minLength: 0)
                    if let days = profile.flatMap({ BoopPane.inARow($0.daysInARow) }) {
                        Text(days).font(.deskSub).foregroundStyle(Theme.inkSoft)
                    }
                }
                .frame(minHeight: Theme.row)
                number("Now", WorldPane.doing(activity, in: profile?.region))
                if let p = profile {
                    number("Today", Self.today(p.today))
                    number("This week", "\(p.week.xp.formatted()) XP, \(World.ordinal(p.week.place))")
                    number("Best week", "\(p.bestWeek.formatted()) XP")
                }
            }
            if !isYou, let between = profile?.between { youTwo(WorldPane.youTwo(between, them: name, you: model.name)) }
        }
    }

    /// "164 XP, 2nd", with the counts for whoever points at it; the counts
    /// alone from a server with no Today board.
    static func today(_ t: World.Profile.Today) -> String {
        guard let xp = t.xp, let place = t.place else { return counts(t) }
        return "\(xp.formatted()) XP, \(World.ordinal(place))"
    }
    static func counts(_ t: World.Profile.Today) -> String {
        "\(t.turns) \(t.turns == 1 ? "turn" : "turns"), \(t.ships) \(t.ships == 1 ? "ship" : "ships")"
    }

    private func number(_ label: String, _ value: String) -> some View {
        DeskRow(title: label) {
            Text(value).font(.deskRow).monospacedDigit().foregroundStyle(Theme.inkSoft)
                .multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)
        }
        .help(label == "Today" ? profile.map { Self.counts($0.today) } ?? "" : "")
    }

    /// Wave, Heart and Boop, and Cheer while it ships; under them how it went.
    private func gestures(_ world: Runtime.WorldStatus) -> some View {
        let sent = model.worldSent[id] ?? .init(), kinds = WorldPane.gestures(for: activity)
        return VStack(alignment: .leading, spacing: Theme.gapSnug) {
            HStack(spacing: Theme.gapSnug) {
                ForEach(kinds, id: \.self) { kind in
                    let done = sent.sent.contains(kind)
                    Button(done ? "Sent" : WorldPane.verb(kind)) { model.sendGesture(kind, to: id) }
                        .buttonStyle(.desk(kind == kinds.first ? .ink : .soft, wide: true))
                        .disabled(done || !world.inWorld || model.worldSending)
                }
            }
            if let (words, isFailure) = WorldPane.sentWords(sent, name: name, asleep: activity == .asleep, world: world, me: model.name) {
                Text(words).font(.deskLine).foregroundStyle(isFailure ? Theme.clayInk : Theme.inkSoft)
            }
        }
    }

    @ViewBuilder private func youTwo(_ lines: [(words: String, back: World.GestureKind?)]) -> some View {
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text("You two").font(.deskHeading).accessibilityAddTraits(.isHeader)
                DeskRows {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        DeskRow(title: line.words) {
                            if let back = line.back {
                                let done = model.worldSent[id]?.sent.contains(back) == true
                                Button(done ? "Sent" : "\(WorldPane.verb(back)) back") { model.sendGesture(back, to: id) }
                                    .buttonStyle(.deskSmall(.soft))
                                    .disabled(done || world?.inWorld != true || model.worldSending)
                            }
                        }
                    }
                }
            }
        }
    }
}

/// A buddy's medals: a gold, silver and bronze disk, each with its count; none shown at 0.
struct MedalsRow: View {
    let medals: World.Profile.Medals

    var body: some View {
        HStack(spacing: Theme.gapSnug) {
            ForEach([(medals.gold, 0), (medals.silver, 1), (medals.bronze, 2)].filter { $0.0 > 0 }, id: \.1) { n, place in
                HStack(spacing: Theme.gapTight) {
                    Circle().fill(Theme.medal(place)).frame(width: 9, height: 9)
                    Text("\(n)").font(.deskSub.weight(.semibold)).monospacedDigit()
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Medals: \(medals.gold) gold, \(medals.silver) silver, \(medals.bronze) bronze")
    }
}
