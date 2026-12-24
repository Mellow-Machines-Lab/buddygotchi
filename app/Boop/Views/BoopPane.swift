import BoopKit
import SwiftUI

/// The Boop tab's scene: Boop at the left, and beside it how it feels, why,
/// and what you can do about it, so a face never needs decoding.
struct BoopScene: View {
    @ObservedObject var model: AppModel

    /// Boop beside its words, on a light no wider than it is.
    @MainActor static func look(_ model: AppModel) -> DeskLook {
        DeskLook(height: 272, boop: 140, foot: 208, middle: 106, light: model.ownLight, glow: 218, glowWidth: 200)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            DeskHeader(title: model.name) { if model.status != nil { DeskControls(model: model) } }
            if let status = model.status {
                feeling(status).frame(width: 196, height: 160, alignment: .leading).offset(x: 206, y: 66)
            }
        }
    }

    private func feeling(_ status: Runtime.Status) -> some View {
        let why = status.celebrating.first?.why ?? (status.snapshot.doing == "asleep" ? status.doingReason : status.moodReason)?.cause
        let tip = tip(status)
        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(status.moodTitle).font(.boop(24, .bold))
                if let why {
                    let words = why.withoutFullStop
                    Text(words).font(words.count > 60 ? .deskLine : .deskRow).foregroundStyle(Theme.nightSoft)
                        .lineLimit(tip == nil ? 6 : 3)  // cut: beside a tip a long reason has three lines; whole in .help
                        .help(words)
                }
            }
            if let tip {
                Text(tip).font(.boop(tip.count > 34 ? 13 : 15))
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Theme.nightButton, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
        .foregroundStyle(.white)
        .fixedSize(horizontal: false, vertical: true)
        .animation(.boopSettle, value: status.moodTitle)
        .accessibilityElement(children: .combine)
    }

    /// What you can do about its mood, when it's one that wants something:
    /// the lonely notice first, whatever the mood is now.
    private func tip(_ status: Runtime.Status) -> String? {
        let pack = CharacterPack.active.named(model.name)
        if status.lonelyNotice != nil { return pack.hint(MoodOutput.missing) }
        guard pack.wantsYou(status.snapshot.mood) else { return nil }
        return pack.hint(status.snapshot.mood, level: status.moodLevel, eased: status.moodEased)
    }
}

/// The Boop tab's sheet, your buddy's profile (documentation/behaviour.md#growth):
/// how close it is and how awake, its level, today's XP and what earned it,
/// the last 7 days, and the way to what it knows.
struct BoopPane: View {
    @ObservedObject var model: AppModel

    var body: some View {
        FittedScroll(folds: 1) { BoopSheet(model: model, feed: model.slime) }
    }

    /// "12 days in a row", or nil before the second.
    static func inARow(_ n: Int) -> String? { n > 1 ? "\(n.formatted()) days in a row" : nil }

    /// What earned today's XP, one a source: its words and its XP. Last,
    /// what closeness added to the work's.
    static func rows(_ by: [Growth.Source: GrowthStore.Earned], bonus: Int = 0, name: String) -> [(words: String, xp: Int)] {
        let earned: [(words: String, xp: Int)] = Growth.Source.allCases.compactMap { source in
            guard let e = by[source], e.xp > 0 else { return nil }
            let words = switch source {
            case .turns: e.n == 1 ? "1 turn" : "\(e.n) turns"
            case .ships: e.n == 1 ? "1 ship" : "\(e.n) ships"
            case .fixes: e.n == 1 ? "1 fix" : "\(e.n) fixes"
            case .care: "Time with \(name)"
            }
            return (words, e.xp)
        }
        return earned + (bonus > 0 ? [("Being close", bonus)] : [])
    }

    /// One of the week's seven slots: a day's ring, or a day before the first.
    struct Slot {
        var day: String
        var name: String
        var ring: Runtime.Status.DayRing?
    }

    /// The last seven days, oldest first: the rings there are, after a
    /// dashed slot for each day before the first ring.
    static func seven(_ days: [Runtime.Status.DayRing]) -> [Slot] {
        let rings = Array(days.suffix(7))
        let missing = 7 - rings.count
        guard missing > 0, let first = rings.first, let start = dayFormat.date(from: first.day) else {
            return rings.map { Slot(day: $0.day, name: $0.name, ring: $0) }
        }
        let before = (1...missing).reversed().map { back -> Slot in
            let date = utc.date(byAdding: .day, value: -back, to: start) ?? start
            let day = dayFormat.string(from: date)
            return Slot(day: day, name: weekdayFormat.string(from: date), ring: nil)
        }
        return before + rings.map { Slot(day: $0.day, name: $0.name, ring: $0) }
    }

    private static let utc = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    private static let dayFormat = {
        let f = DateFormatter()
        f.calendar = utc
        f.timeZone = utc.timeZone
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static let weekdayFormat = {
        let f = DateFormatter()
        f.calendar = utc
        f.timeZone = utc.timeZone
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE"
        return f
    }()
}

private struct BoopSheet: View {
    @ObservedObject var model: AppModel
    @ObservedObject var feed: SlimeFeed
    @Environment(\.paneFold) private var fold

    var body: some View {
        if let status = model.status {
            VStack(alignment: .leading, spacing: fold == 0 ? 20 : 14) {
                facts(status)
                if let growth = status.growth {
                    level(growth, medals: status.world?.link.medals)
                    today(growth, status)
                }
                Button { model.pane = .memory } label: {
                    VStack(spacing: 0) {
                        Hairline()
                        HStack {
                            Text("What \(model.name) knows").font(.deskRow)
                            Spacer(minLength: 0)
                            Opens()
                        }
                        .frame(minHeight: 48)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("See everything \(model.name) knows about you (⇧⌘M)")
            }
            .padding(.top, 2)
        }
    }

    /// How close it feels and what work earns for that, how awake it is,
    /// what it hears, and what it's up to.
    @ViewBuilder private func facts(_ status: Runtime.Status) -> some View {
        let music = status.snapshot.music
        let passing = music && feed.passing == "music" ? nil : feed.passing
        let up = passing.flatMap { Narration.passing($0, in: CharacterPack.active.named(model.name)) }
            ?? (status.snapshot.doing == "asleep" ? nil : status.doingReason?.cause)
        let rows: [(String, String)] = [
            ("heart", status.closeness),
            (status.snapshot.energy == Energy.tired.rawValue ? "moon.zzz" : "sun.max", Narration.energy(status.snapshot.energy)),
            ("music.note", music ? Narration.music : nil),
            ("pawprint", up?.withoutFullStop),
        ].compactMap { icon, words in words.map { (icon, $0) } }
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(rows, id: \.0) { Fact($0.0, $0.1) }
                Hairline().padding(.top, 8)
            }
            .animation(.boopSettle, value: rows.map(\.1))
        }
    }

    /// The level and its medals, and the bar to the next.
    private func level(_ growth: Growth, medals: World.Profile.Medals?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Text("Level \(growth.level.formatted())").font(.boop(20, .bold))
                if let medals, medals.any { MedalsRow(medals: medals) }
                Spacer(minLength: 0)
                Text("\(growth.toNextLevel) XP to level \(growth.level + 1)").font(.deskSub).foregroundStyle(Theme.inkSoft)
            }
            LevelBar(part: Double(Growth.perLevel - growth.toNextLevel) / Double(Growth.perLevel)).accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }

    /// Today's XP and what earned it, over the last seven days' rings.
    private func today(_ growth: Growth, _ status: Runtime.Status) -> some View {
        let rows = BoopPane.rows(status.todayBy, bonus: status.bonusXP, name: model.name)
        return VStack(alignment: .leading, spacing: Theme.gapMid) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(growth.today) XP today").font(.boop(20, .bold))
                    .help(growth.ringClosed ? "Today’s ring is full" : "\(Growth.perDay - growth.today) more fills today’s ring")
                Spacer(minLength: 0)
                if let days = BoopPane.inARow(status.daysInARow) { Text(days).font(.deskSub).foregroundStyle(Theme.inkSoft) }
            }
            if !rows.isEmpty {
                HStack(alignment: .top, spacing: rows.count > 3 ? Theme.gap : 40) {
                    ForEach(rows, id: \.words) { row in
                        VStack(alignment: .leading, spacing: 0) {
                            Text("+\(row.xp)").font(.boop(18, .bold)).monospacedDigit()
                            Text(row.words).font(rows.count > 4 ? .detail : .deskLine).foregroundStyle(Theme.inkSoft)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            if !status.week.isEmpty { week(status.week).padding(.top, 4) }
        }
    }

    /// Always seven: the days before Boop was born are dashed and faint.
    private func week(_ days: [Runtime.Status.DayRing]) -> some View {
        HStack(spacing: 0) {
            ForEach(BoopPane.seven(days), id: \.day) { slot in
                let isToday = slot.ring?.isToday == true
                VStack(spacing: 5) {
                    Group {
                        if let ring = slot.ring {
                            Ring(fill: Double(ring.xp) / Double(Growth.perDay), width: 4)
                        } else {
                            Circle().strokeBorder(Theme.hairlineStrong, style: StrokeStyle(lineWidth: 1.5, dash: [2, 3]))
                        }
                    }
                    .frame(width: 30, height: 30)
                    Text(isToday ? "Today" : slot.name).font(.system(size: 13)).fixedSize()
                        .foregroundStyle(isToday ? Theme.ink : Theme.inkSoft)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(slot.ring.map { "\(slot.name): \($0.xp >= Growth.perDay ? "full" : "\($0.xp) XP")" }
                    ?? "\(slot.name): before \(model.name)")
            }
        }
    }
}

/// A day's ring: a track, and the day's share of it from the top,
/// clockwise: blue while it fills, sage when full. The arc starts and ends
/// half a round cap in, so a cap never pokes back past the top.
struct Ring: View {
    /// 0 to 1.
    let fill: Double
    let width: CGFloat
    var full: Bool { fill >= 1 }

    var body: some View {
        GeometryReader { geo in
            let radius = max(1, (min(geo.size.width, geo.size.height) - width) / 2)
            // Half the cap's width, as a share of the circle.
            let cap = Double(width / 2) / Double(2 * .pi * radius)
            let shown = max(0, min(1, fill))
            ZStack {
                Circle().stroke(Theme.well, lineWidth: width)
                if full {
                    Circle().stroke(Theme.sageSignal, lineWidth: width)
                } else if shown > 0 {
                    Circle()
                        .trim(from: cap, to: cap + shown * (1 - 2 * cap))
                        .stroke(Theme.ring, style: StrokeStyle(lineWidth: width, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
            }
            .padding(width / 2)
        }
    }
}
