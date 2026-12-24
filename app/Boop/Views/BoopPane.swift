import BoopKit
import SwiftUI

/// The Boop tab's sheet, your buddy's profile (documentation/behaviour.md#growth):
/// how close it is, its level, today's XP and what earned it,
/// the last 7 days, and the way to what it knows.
struct BoopPane: View {
    @ObservedObject var model: AppModel

    var body: some View {
        FittedScroll(folds: 1) { BoopSheet(model: model).padding(.bottom, Theme.gapSnug) }
    }

    /// "12 days in a row", or nil before the second.
    static func inARow(_ n: Int) -> String? { n > 1 ? "\(n.formatted()) days in a row" : nil }

    /// What earned today's XP, one a source: its words and its XP. Last,
    /// what closeness added to the work's.
    static func rows(_ by: [Growth.Source: GrowthStore.Earned], bonus: Int = 0) -> [(words: String, xp: Int)] {
        let earned: [(words: String, xp: Int)] = Growth.Source.allCases.compactMap { source in
            guard let e = by[source], e.xp > 0 else { return nil }
            let words = switch source {
            case .turns: e.n == 1 ? "1 turn" : "\(e.n) turns"
            case .ships: e.n == 1 ? "1 ship" : "\(e.n) ships"
            case .fixes: e.n == 1 ? "1 fix" : "\(e.n) fixes"
            case .care: "time with you"
            }
            return (words, e.xp)
        }
        return earned + (bonus > 0 ? [("being close", bonus)] : [])
    }

    /// "8 turns, 1 ship and time with you".
    static func sentence(_ rows: [(words: String, xp: Int)]) -> String { rows.map(\.words).formatted(.list(type: .and).locale(Locale(identifier: "en_GB"))) }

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
    @Environment(\.paneFold) private var fold

    var body: some View {
        if let status = model.status {
            VStack(alignment: .leading, spacing: 0) {
                if let close = status.closeness {
                    HStack(spacing: Theme.gapSnug) {
                        Image(systemName: "heart").font(.system(size: 13))
                        Text(close)
                        Spacer(minLength: Theme.gapMid)
                        if let earns = status.closeEarns {
                            Text(earns).foregroundStyle(Theme.inkSoft)
                                .help("The closer you are, the more your work earns")
                        }
                    }
                    .font(.deskRow).frame(minHeight: Theme.row).accessibilityElement(children: .combine)
                    Hairline()
                }
                if let growth = status.growth {
                    level(growth, medals: status.world?.link.medals).padding(.vertical, pad)
                    Hairline()
                    today(growth, status).padding(.vertical, pad)
                }
                OpensRow(title: "What \(model.name) knows") { model.pane = .memory }
                    .overlay(alignment: .top) { Hairline() }
                    .help("See everything \(model.name) knows about you (⇧⌘M)")
            }
        }
    }

    private var pad: CGFloat { fold == 0 ? Theme.deskGap : Theme.gapSnug }

    /// The level and its medals, and the bar to the next.
    private func level(_ growth: Growth, medals: World.Profile.Medals?) -> some View {
        VStack(alignment: .leading, spacing: Theme.gapSnug) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.gapSnug) {
                Text("Level \(growth.level.formatted())").font(.boop(16, .bold))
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
        let rows = BoopPane.rows(status.todayBy, bonus: status.bonusXP)
        return VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(growth.today) XP today").font(.deskHeading)
                    .help(growth.ringClosed ? "Today’s ring is full" : "\(Growth.perDay - growth.today) more fills today’s ring")
                Spacer(minLength: 0)
                if let days = BoopPane.inARow(status.daysInARow) { Text(days).font(.deskSub).foregroundStyle(Theme.inkSoft) }
            }
            if !rows.isEmpty {
                Text(BoopPane.sentence(rows)).font(.deskSub).foregroundStyle(Theme.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(rows.map { "+\($0.xp) \($0.words)" }.joined(separator: "\n"))
            }
            if !status.week.isEmpty { week(status.week).padding(.top, Theme.gapMid) }
        }
    }

    /// Always seven: the days before Boop was born are dashed and faint.
    private func week(_ days: [Runtime.Status.DayRing]) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(BoopPane.seven(days).enumerated()), id: \.element.day) { i, slot in
                let isToday = slot.ring?.isToday == true
                if i > 0 { Spacer(minLength: 0) }
                VStack(spacing: Theme.gapTight) {
                    Group {
                        if let ring = slot.ring {
                            Ring(fill: Double(ring.xp) / Double(Growth.perDay), width: 4)
                        } else {
                            Circle().strokeBorder(Theme.hairlineStrong, style: StrokeStyle(lineWidth: 1.5, dash: [2, 3]))
                        }
                    }
                    .frame(width: 30, height: 30)
                    Text(isToday ? "Today" : slot.name).font(.system(size: 11, weight: isToday ? .semibold : .regular)).fixedSize()
                        .foregroundStyle(isToday ? Theme.ink : Theme.inkSoft)
                }
                .frame(width: 36)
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
