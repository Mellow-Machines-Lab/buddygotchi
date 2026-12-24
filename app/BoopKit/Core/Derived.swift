import Foundation
import MellowHarness

/// What the transcript says of a signal beyond the report itself: how
/// many of the same today, this hour and in the last 10 minutes, how long
/// since the last one, how long a condition lasted, how many came in a
/// row. Worked out from the log when it's read, never written back, and
/// the same for every report name: nothing here knows one name from
/// another.
///
/// "The same" is the same report name, with the same value of each fact
/// its entry lists as one of a few (`Signal.Fact.one`), counted apart,
/// that the report carries: a visit to something social counts other visits there, not
/// every switch of the app in front. Counts count a
/// condition's starts or a one-off's events, the one read included, each
/// by its amount (mail's messages, else 1); an end counts none of its own. A report's own fact of a derived fact's
/// name gives way to the derived one in its line. The log keeps a day in memory
/// (`Log.Options.keepMs`), so nothing older than that is counted.
public enum Derived {
    /// This Boop day's count, from 5:00 (`LocalTime.boopDay`).
    public static let countToday = "count_today"
    /// The last hour's count.
    public static let countHour = "count_hour"
    /// The last 10 minutes' count.
    public static let countRecent = "count_recent"
    /// Since the last one of the same name, its start, end or one-off as
    /// this one is, in ms; none for the first in view.
    public static let sinceLast = "since_last_ms"
    /// For an end: since its start, in ms; none for one no one saw
    /// (`Signal.unseenFact`), whose length isn't known.
    public static let lastedMs = "lasted_ms"
    /// How many of the same came one after another, the one read included,
    /// with no other report of the same source (`by`) between, this Boop
    /// day: three visits to something social with no other app between.
    public static let inARow = "in_a_row"
    /// `countToday` as a band (`Band.count`).
    public static let count = "count"
    /// `lastedMs` as a band (`Band.lasted`).
    public static let lasted = "lasted"
    /// For a start: how many other conditions about the same whom were
    /// open as it started (your work already under way).
    public static let alikeOpen = "alike_open"
    /// For an end: since the last end of another condition about the same
    /// whom, in ms; none for none in view.
    public static let sinceAlikeEnd = "since_alike_end_ms"
    /// For an end whose start is known, of a report whose end is a rest
    /// (`NoticingRules.Override.rest`): how many conditions about other people
    /// were open while it was (a call during a break), and how many
    /// distractions started.
    public static let othersDuring = "others_during"
    public static let distractionsDuring = "distractions_during"

    public static let recentMs: Int64 = 10 * 60_000

    /// A signal's derived facts, as numbers, and as the line's facts
    /// (`json`, with the bands).
    public struct Facts: Equatable, Sendable {
        public var today: Int64 = 0
        public var hour: Int64 = 0
        public var recent: Int64 = 0
        public var sinceLastMs: Int64?
        public var lastedMs: Int64?
        public var inARow: Int64 = 0
        public var alikeOpen: Int64 = 0
        public var sinceAlikeEndMs: Int64?
        public var othersDuring: Int64 = 0
        public var distractionsDuring: Int64 = 0

        public init() {}

        /// As the line's facts read them, each under its name, with the
        /// bands; what else was going on only where there was some.
        public var json: [String: JSONValue] {
            var out: [String: JSONValue] = [
                Derived.countToday: .int(today), Derived.countHour: .int(hour), Derived.countRecent: .int(recent),
                Derived.inARow: .int(inARow), Derived.count: .string(Band.count(Int(today))),
            ]
            if let sinceLastMs { out[Derived.sinceLast] = .int(sinceLastMs) }
            if alikeOpen > 0 { out[Derived.alikeOpen] = .int(alikeOpen) }
            if let sinceAlikeEndMs { out[Derived.sinceAlikeEnd] = .int(sinceAlikeEndMs) }
            if othersDuring > 0 { out[Derived.othersDuring] = .int(othersDuring) }
            if distractionsDuring > 0 { out[Derived.distractionsDuring] = .int(distractionsDuring) }
            if let lastedMs {
                out[Derived.lastedMs] = .int(lastedMs)
                out[Derived.lasted] = .string(Band.lasted(ms: lastedMs))
            }
            return out
        }
    }

    /// The derived facts of the signal `e`, from `log`: the view before it
    /// (a line's transform) or one with it in (it's counted once). Nil
    /// for anything but a signal. `signals`, the signals in view oldest
    /// first, if already fetched (`LogView.signals`). `rest`, the caller's
    /// say that its end is a rest: then what had you during it counts too.
    public static func facts(_ e: Event, _ log: LogView, signals: [Event]? = nil, time: LocalTime, rest: Bool = false) -> Facts? {
        guard e.type == .signal, !e.specificType.isEmpty else { return nil }
        let earlier = (signals ?? log.signals()).filter { e.seq == 0 || $0.seq < e.seq }
        // An end Boop didn't see has no length it knows.
        let guessed = e[Signal.unseenFact] != nil
        var out = facts(Kind(e), phase: e.phase, at: e.at, current: amount(e), since: e[Signal.sinceFact]?.int, guessed: guessed,
                        earlier: earlier, time: time)
        // What had you during it, only for an end that's a rest.
        if let r = Signal.Report(e) {
            around(r, at: e.at, since: rest ? e[Signal.sinceFact]?.int : nil, earlier: earlier, into: &out)
        }
        return out
    }

    /// What else was going on around the report `r` at `now`, by labels
    /// only, from the signals `earlier`, oldest first: for a start, the
    /// other conditions about the same whom open; for an end, since the
    /// last other end about the same whom, and with `since`, while it was
    /// open, the conditions about other people and the distractions.
    static func around(_ r: Signal.Report, at now: Int64, since: Int64?, earlier: [Event], into out: inout Facts) {
        func about(_ x: Event) -> String? { x[Signal.aboutKey]?.string }
        let whom = r.labels.about.rawValue, others = Signal.About.others.rawValue
        // Each condition open, by its name, with whom it's about.
        var open: [String: String] = [:]
        var during: Set<String>?
        var distractions: Int64 = 0
        var lastAlikeEnd: Int64?
        for x in earlier {
            if let since, during == nil, x.at >= since {
                during = Set(open.filter { $0.value == others }.keys)
            }
            let name = x.specificType
            if during != nil, x.phase == .start {
                if about(x) == others, name != r.name { during?.insert(name) }
            }
            if during != nil, x.phase != .end, x[Signal.sortKey]?.string == Signal.Sort.distraction.rawValue { distractions += 1 }
            switch x.phase {
            case .start?: open[name] = about(x)
            case .end?:
                open[name] = nil
                if name != r.name, about(x) == whom { lastAlikeEnd = x.at }
            default: break
            }
        }
        switch r.phase {
        case .start?:
            out.alikeOpen = Int64(open.filter { $0.key != r.name && $0.value == whom }.count)
        case .end?:
            out.sinceAlikeEndMs = lastAlikeEnd.map { now - $0 }
            if since != nil {
                let seen = during ?? Set(open.filter { $0.value == others }.keys)
                out.othersDuring = Int64(seen.subtracting([r.name]).count)
                out.distractionsDuring = distractions
            }
        default: break
        }
    }

    /// How much the signal `e` counts for (`Signal.Entry.amount`): mail's
    /// messages, else 1.
    static func amount(_ e: Event) -> Int64 {
        guard let key = Signal.catalog[e.specificType]?.entry.amount, let n = e[key]?.int else { return 1 }
        return max(0, n)
    }

    /// What "the same" is: a name, the values of its facts of one of a
    /// few that are given, and the source.
    struct Kind {
        var name: String
        var narrow: [String: String]
        var by: String?

        init(_ e: Event) {
            name = e.specificType
            let ones = Signal.catalog[name]?.entry.facts.filter(\.value.countsApart) ?? [:]
            narrow = ones.keys.reduce(into: [:]) { out, key in out[key] = e[key]?.string }
            by = e[Signal.byKey]?.string
        }

        func matches(_ x: Event) -> Bool {
            x.type == .signal && x.specificType == name && narrow.allSatisfy { x[$0.key]?.string == $0.value }
        }
    }

    /// The facts at `now` of `kind` at `phase`, `current` the amount of the
    /// event read.
    static func facts(_ kind: Kind, phase: Event.Phase?, at now: Int64, current: Int64, since: Int64?, guessed: Bool,
                      earlier: [Event], time: LocalTime) -> Facts {
        // A start or a one-off counts; an end doesn't.
        let own = phase == .end ? 0 : current
        let today = time.boopDayStart(now)
        let same = earlier.filter(kind.matches)
        let counted = same.filter { $0.phase != .end }
        // One pass, each one's amount worked out once.
        var out = Facts()
        out.today = own
        out.hour = own
        out.recent = own
        for x in counted {
            let n = amount(x)
            if now - x.at < recentMs { out.recent += n }
            if now - x.at < Signal.hourMs { out.hour += n }
            if x.at >= today { out.today += n }
        }
        if let previous = same.last(where: { $0.phase == phase }) { out.sinceLastMs = now - previous.at }
        if phase == .end, !guessed { out.lastedMs = lasted(since: since, at: now, same: same) }
        // In a row: back through the source's starts and one-offs today,
        // until one that isn't the same. Events, not amounts.
        var row: Int64 = phase != .end ? 1 : 0
        for x in earlier.reversed() where x.phase != .end && x[Signal.byKey]?.string == kind.by {
            guard x.at >= today, kind.matches(x) else { break }
            row += 1
        }
        out.inARow = row
        return out
    }

    /// An end's length: from its `since` fact, or else from the last
    /// start of the same with no end of it after.
    static func lasted(since: Int64?, at now: Int64, same: [Event]) -> Int64? {
        if let since { return max(0, now - since) }
        guard let start = same.last, start.phase == .start else { return nil }
        return now - start.at
    }
}

extension LogView {
    /// The signals in view, oldest first.
    public func signals() -> [Event] {
        TranscriptView.signals.flatMap { all($0) }.sorted { $0.seq < $1.seq }
    }
}
