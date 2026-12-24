import BoopKit
import SwiftUI

/// The World tab's scene: the globe with everyone on it.
struct WorldScene: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let world = model.status?.world, offline = WorldPane.offline(model.status), boops = model.globeBoops
        ZStack(alignment: .top) {
            GlobeView(globe: model.globe, boops: boops, me: model.isInWorld ? model.globeMe : nil,
                      size: CGSize(width: Theme.width, height: 320), offline: offline, wave: model.worldWave) { id in
                withAnimation(.boopSettle) { model.worldPick = id }
            }
            DeskHeader(title: model.name) {
                if offline {
                    Text("Offline").font(.boop(16)).foregroundStyle(Theme.nightSoft)
                        .help(world?.link.trouble ?? "The world isn’t reachable from here")
                } else if model.worldWave != nil {
                    Text("Sent").font(.boop(16)).foregroundStyle(Theme.nightSoft)
                } else if let (from, kind) = model.owedGesture {
                    Button("\(WorldPane.verb(kind)) back") { model.sendGesture(kind, to: from) }.buttonStyle(.desk(.glass))
                }
            }
        }
        .onAppear { turn(to: boops.first, gently: false) }
        .onChange(of: boops.first?.spot) { turn(to: boops.first, gently: true) }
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
        guard let world = status?.world, world.inWorld, !worldSending else { return nil }
        for arrival in world.link.today where arrival.plays {
            guard let from = arrival.fromID, let back = WorldPane.answer(to: arrival), worldSent[from]?.sent.isEmpty != false else { continue }
            return (from, back)
        }
        return nil
    }
}

/// The World tab's sheet (documentation/wiki.html#growth): the day's league
/// and the week's, how you stand, and what other Boops did for yours. A row
/// turns the globe to that Boop, and opens its page. The league is fetched
/// only while this tab is in sight (`AppModel.tab`).
struct WorldPane: View {
    @ObservedObject var model: AppModel

    /// The rows the list shows, at each step of `paneFold`.
    static let steps = [10, 8, 7, 6, 5, 4, 3]
    /// The most the server sends that are worth a list.
    static let longest = 10
    /// The key the whole list is open under, in the place of how you stand.
    static let moreKey = "league.more"
    /// Under this many Boops with XP, no percent: it says nothing yet.
    static let percentFrom = 50

    /// Which list shows: each Boop's own day, the week, or what came for yours.
    enum Board: CaseIterable { case today, week, arrivals }

    var body: some View {
        FittedScroll(folds: Self.steps.count - 1) {
            WorldSheet(model: model)
        }
    }

    static func offline(_ status: Runtime.Status?) -> Bool {
        guard let status, status.settings.worldOn else { return false }
        return status.world == nil || status.world?.link.trouble != nil
    }

    // MARK: In words

    /// How you stand among everyone, and how many are awake.
    static func standing(_ league: World.League) -> String {
        let awake = "\(league.awake.formatted()) \(league.awake == 1 ? "is" : "are") awake"
        if let p = league.me?.topPercent, league.withXP >= percentFrom {
            return "Top \(p)% of \(league.total.formatted()) Boops. " + awake
        }
        return "\(league.total.formatted()) \(league.total == 1 ? "Boop" : "Boops") in the world. " + awake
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
        Text("Can’t reach the world. \(model.name) keeps trying").font(.deskLine).foregroundStyle(Theme.inkSoft)
    }

    /// Not in the world, by your choice or not asked yet: what it is, and the
    /// way in.
    private var join: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Join the world").font(.boop(20, .bold))
            Text("See other people’s Boops, wave at them, and earn XP together.").font(.deskRow)
            Text("They see \(model.name)’s name, colour, level, XP, your time zone, what it’s doing, and counts like tests passed. Never your projects, files or words.")
                .font(.deskLine).foregroundStyle(Theme.inkSoft)
            HStack(spacing: Theme.gapSnug) {
                Button("Join") { model.change { $0.answerWorld(join: true) } }.buttonStyle(.desk(.ink, height: 44, wide: true))
                Button("Not now") {
                    model.change { $0.answerWorld(join: false) }
                    withAnimation(.boopSettle) { model.tab = .now }
                }
                .buttonStyle(.desk(.soft, height: 44, wide: true)).frame(width: 134)
            }
            .padding(.top, Theme.gapTight)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: The lists

    @ViewBuilder private func content(_ world: Runtime.WorldStatus) -> some View {
        let league = world.link.league, offline = world.link.trouble != nil
        // A server with no Today board has the week's alone.
        let board = model.worldBoard == .today && league != nil && league?.today == nil ? .week : model.worldBoard
        VStack(alignment: .leading, spacing: 10) {
            titles(board, league: league, world: world)
            switch board {
            case .arrivals: arrivals(world.link.today)
            case .today, .week:
                if let league {
                    let today = board == .today ? league.today : nil
                    list(rows: today?.rows ?? league.rows, me: today.map { $0.me } ?? league.me, crown: today?.crown?.id, world: world, today: today != nil)
                        .opacity(offline ? 0.55 : 1)
                    if !offline, !open.texts.contains(WorldPane.moreKey) { standing(league, today: today, world: world) }
                } else if offline {
                    offlineWords
                } else {
                    LeaguePlaceholder()
                }
            }
        }
    }

    /// "**Today** This week For Mochi", and what the numbers are.
    private func titles(_ board: WorldPane.Board, league: World.League?, world: Runtime.WorldStatus) -> some View {
        HStack(spacing: Theme.gap) {
            if league == nil || league?.today != nil { title("Today", .today, board) }
            title("This week", .week, board)
            title("For \(model.name)", .arrivals, board)
                .overlay(alignment: .trailing) {
                    if board != .arrivals, let newest = world.link.today.first?.at, newest > model.worldSeen {
                        Circle().fill(Theme.careSignal).frame(width: 8, height: 8).offset(x: 14)
                            .accessibilityLabel("Something new")
                    }
                }
            Spacer(minLength: Theme.gapSnug)
            Group {
                if world.link.trouble != nil, let at = world.link.leagueAt {
                    Text("As of \(at.formatted(.short))")
                } else if board == .week, let league, let ends = WorldPane.ends(league) {
                    Text(ends)
                } else if board != .arrivals {
                    Text("XP")
                }
            }
            .font(.deskLine).foregroundStyle(Theme.inkSoft).fixedSize()
        }
        .padding(.top, 2)
    }

    private func title(_ words: String, _ board: WorldPane.Board, _ shown: WorldPane.Board) -> some View {
        Button {
            withAnimation(.boopSettle) { model.worldBoard = board }
        } label: {
            Text(words).font(.boop(17, board == shown ? .bold : .semibold)).fixedSize()
                .foregroundStyle(board == shown ? Theme.ink : Theme.inkSoft)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(board == shown ? [.isSelected, .isHeader] : [])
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
                Text(today ? "No XP yet today" : "No XP yet this week").font(.deskRow).foregroundStyle(Theme.inkSoft).frame(minHeight: 38)
            }
            ForEach(top) { row in
                LeagueRow(model: model, pointing: model.globe.pointing, row: row, you: row.id == world.link.id, crowned: row.id == crown, today: today,
                          height: whole ? 28 : 38)
            }
            if whole || rows.count > top.count {
                Button(whole ? "Show fewer" : "Top \(min(rows.count, WorldPane.longest))") {
                    withAnimation(.boopSettle) { open.toggle(WorldPane.moreKey) }
                }
                .buttonStyle(.plain).font(.deskLine).foregroundStyle(Theme.inkSoft)
                .padding(.vertical, 6)
            }
        }
    }

    /// Who's just ahead, who was first yesterday, and among how many.
    @ViewBuilder private func standing(_ league: World.League, today: World.League.Today?, world: Runtime.WorldStatus) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let me = today.map({ $0.me }) ?? league.me, let line = WorldPane.rival(me) {
                Fact("flag", line.lead).help(line.more ?? "")
            }
            if let crown = today?.crown { Fact("crown", WorldPane.crownLine(crown, you: world.link.id, name: model.name)) }
            Fact("globe", WorldPane.standing(league))
        }
        .padding(.top, 4)
    }

    // MARK: For Boop

    /// What other Boops did today, newest first, and an answer to each that
    /// can have one.
    @ViewBuilder private func arrivals(_ today: [WorldLink.Arrival]) -> some View {
        let room = max(3, 7 - fold)
        VStack(alignment: .leading, spacing: 0) {
            if today.isEmpty {
                Text("No hellos yet today").font(.deskRow).foregroundStyle(Theme.inkSoft).frame(minHeight: 38)
            }
            ForEach(today.prefix(room)) { arrival in
                let (who, did) = WorldPane.words(arrival)
                HStack(spacing: Theme.gapMid) {
                    Text(arrival.at.formatted(.short)).font(.deskLine).monospacedDigit().foregroundStyle(Theme.inkSoft)
                        .frame(width: 40, alignment: .leading)
                    (Text(who).fontWeight(.semibold) + Text(" " + did)).font(.deskRow)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let from = arrival.fromID, let back = WorldPane.answer(to: arrival) {
                        if model.worldSent[from]?.sent.isEmpty == false {
                            Text("Sent one back").font(.deskLine).foregroundStyle(Theme.inkSoft)
                        } else {
                            Button("\(WorldPane.verb(back)) back") { model.sendGesture(back, to: from) }
                                .buttonStyle(.desk(.soft, height: 36)).disabled(model.worldSending)
                        }
                    }
                }
                .frame(minHeight: 48)
                .accessibilityElement(children: .contain)
            }
            if today.count > room {
                Text("\(today.count - room) more").font(.deskLine).foregroundStyle(Theme.inkSoft).padding(.vertical, 6)
            }
        }
        .onAppear { model.worldSeen = Date() }
        .onChange(of: today.first?.id) { model.worldSeen = Date() }
    }
}

extension WorldPane {
}

/// A soft line with its icon: something that's so, not something to press.
struct Fact: View {
    let icon: String, words: String
    init(_ icon: String, _ words: String) { (self.icon, self.words) = (icon, words) }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: icon).font(.system(size: 14)).frame(width: 18)
            Text(words).font(.deskSub).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Theme.inkSoft)
        .accessibilityElement(children: .combine)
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
                Text("\(row.place)").font(.deskSub.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.inkSoft)
                    .frame(minWidth: 31, alignment: .leading)
                (Text(row.name).fontWeight(.semibold) + Text(crowned ? " \(Image(systemName: "crown.fill"))" : "").font(.caption)
                    + Text(" " + WorldPane.doing(row.activity)).foregroundStyle(Theme.inkSoft))
                    .font(.deskRow)
                    .lineLimit(1)  // cut: a league row is one line; the whole name is on its page
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(row.xp.formatted()).font(.deskRow).monospacedDigit().fixedSize()
            }
            .foregroundStyle(Theme.ink)
            .frame(height: height)
            .padding(.horizontal, Theme.gapMid)
            .background(lit ? Theme.tabs : .clear, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .contentShape(Rectangle())
            .padding(.horizontal, -Theme.gapMid)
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
                HStack {
                    Capsule().fill(Theme.tabs).frame(width: 170 * part, height: 12)
                    Spacer()
                    Capsule().fill(Theme.tabs).frame(width: 30, height: 12)
                }
                .frame(height: 38)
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

    private static let size = CGSize(width: Theme.width, height: 306)
    private static let frame = Globe.Frame(middle: CGPoint(x: 210, y: 470), radius: 330)
    /// How far down it stands on its globe.
    private static let foot: CGFloat = 234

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
            LitBoop(look: activity == .asleep ? .asleep : .happy, color: color, light: AppModel.ownLight(color), width: 150)
                .alignmentGuide(.top) { $0.height - Self.foot }
                .alignmentGuide(.leading) { $0.width / 2 - Theme.width / 2 }
            if let boop {
                GlobeLabel(name: boop.name, sub: boop.time).position(x: Theme.width / 2, y: 254)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .accessibilityHidden(true)
    }

    private var sheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.gapMid) {
                Text("Level \((profile?.level ?? row?.level ?? 1).formatted())").font(.boop(24, .bold))
                if let medals = profile?.medals, medals.any { MedalsRow(medals: medals) }
                Spacer(minLength: 0)
                if let days = profile.flatMap({ BoopPane.inARow($0.daysInARow) }) {
                    Text(days).font(.deskSub).foregroundStyle(Theme.inkSoft)
                }
            }
            DeskRows {
                number("Now", WorldPane.doing(activity, in: profile?.region))
                if let p = profile {
                    number("Today", Self.today(p.today))
                    number("This week", "\(p.week.xp.formatted()) XP, \(World.ordinal(p.week.place))")
                    number("Best week", "\(p.bestWeek.formatted()) XP")
                }
            }
            if isYou {
                Text("How others see \(model.name)").font(.deskLine).foregroundStyle(Theme.inkSoft)
            } else if let world {
                gestures(world)
                if let between = profile?.between { youTwo(WorldPane.youTwo(between, them: name, you: model.name)) }
            }
        }
        .padding(.top, 2)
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
                        .buttonStyle(.desk(kind == kinds.first ? .ink : .soft, height: 44, wide: true))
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
                                    .buttonStyle(.desk(.soft, height: 36))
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
                    Circle().fill(Theme.medal(place)).frame(width: 12, height: 12)
                    Text("\(n)").font(.deskSub.weight(.semibold)).monospacedDigit()
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Medals: \(medals.gold) gold, \(medals.silver) silver, \(medals.bronze) bronze")
    }
}
