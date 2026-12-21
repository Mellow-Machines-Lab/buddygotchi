import Foundation

/// How things stand, for the brain on every pass: the CONTEXT section. Events
/// stay in their lines (NOW and HISTORY); this says what is true now, in
/// a row or a few: the talk setting, the buddy, you, what's true now of
/// your day (on a call, music on), the agents and the day so far, and how close the buddy feels to you (`Closeness.context`).
/// A row shows only when it has something to say. It gives
/// facts only: when they make the buddy lonely, or anything else, is the
/// steering's.
public enum ContextSection {
    public static let heading = "CONTEXT (how things stand. Background, not news: react to NOW.)"
    /// You at the Mac, and untouched, show from this long.
    public static let hereShownMs: Int64 = 60 * 60_000
    public static let untouchedShownMs: Int64 = 60 * 60_000
    /// How long after a lonely spell ends its "last lonely" shows.
    public static let lastLonelyShownMs: Int64 = 3 * 60 * 60_000
    /// The most agents named; the rest are "and N more".
    public static let maxAgents = 3
    /// The section's ceiling, in tokens (`Steering.tokens`).
    public static let maxTokens = 190

    /// The buddy as CONTEXT's Boop row tells it: its level, today's ring
    /// and how old it is.
    public struct Buddy: Equatable, Sendable {
        public var level: Int
        public var today: Int
        public var daysOld: Int?

        public init(level: Int, today: Int, daysOld: Int? = nil) {
            self.level = level
            self.today = today
            self.daysOld = daysOld
        }
    }

    /// How long it has gone since you touched or talked to the buddy, or
    /// came back, or first did something today, at `now`; nil while you're
    /// away, or before any of that.
    public static func untouchedMs(_ c: MemoryReader.Tallies?, at now: Int64) -> Int64? {
        guard let c, c.awaySince == nil, let base = [c.touchedAt, c.hereSince].compactMap({ $0 }).max() else { return nil }
        return max(0, now - base)
    }

    /// The When row, first: the time, the weekday, the part of the day, and
    /// the special days in words: "When: 09:02, Saturday, morning;
    /// Halloween."
    public static func when(at wall: Int64, specialDays: [String], time: LocalTime) -> String {
        "When: " + [time.clock(wall), time.weekday(wall), Days.dayPart(at: wall, time: time)].joined(separator: ", ")
            + (specialDays.isEmpty ? "" : "; " + specialDays.joined(separator: ", ")) + "."
    }

    /// The Talk row, while Talk is quiet, a fact for the brain, which never
    /// picks what Boop says; with `forMs`, for how much longer ("shh" or
    /// the popover's button, `Core.quiet`).
    static func talk(_ t: Talk, forMs: Int64? = nil, name: String) -> String? {
        guard t == .quiet else { return nil }
        let span = forMs.flatMap { $0 > 0 ? " for \(max(1, ($0 + 59_999) / 60_000)) more min" : nil } ?? ""
        return "Talk: quiet\(span). You asked \(name) to say less."
    }

    /// The buddy's row: "Boop: level 12, 40 days old; today's ring 82 of 100."
    static func buddy(_ b: Buddy?, name: String) -> String? {
        guard let b else { return nil }
        return "\(name): level \(b.level)" + (b.daysOld.map { $0 == 0 ? ", hatched today" : ", \($0) day\($0 == 1 ? "" : "s") old" } ?? "")
            + "; today's ring \(b.today) of \(Growth.perDay)."
    }

    /// The You row: "You: at the Mac for 3 h; you haven't touched or talked
    /// to Boop in 2 h; Boop was last lonely 40 min ago."
    static func you(_ c: MemoryReader.Tallies?, at now: Int64, name: String) -> String? {
        guard let c, c.awaySince == nil else { return nil }
        var parts: [String] = []
        if let here = c.hereSince, now - here >= hereShownMs { parts.append("at the Mac for \(span(now - here))") }
        if let ms = untouchedMs(c, at: now), ms >= untouchedShownMs {
            parts.append("you haven't touched or talked to \(name) in \(span(ms))")
        }
        if let ended = c.lonelyEndedAt, now - ended < lastLonelyShownMs { parts.append("\(name) was last lonely \(span(now - ended)) ago") }
        return parts.isEmpty ? nil : "You: " + parts.joined(separator: "; ") + "."
    }

    /// The Agents row: each open session, what needs you first, at most
    /// `maxAgents`: "Agents: claude working on "api" for 12 min; codex idle
    /// on "blog" for 40 min."
    static func agents(_ agents: [StatusReply.Agent], at now: Int64) -> String? {
        guard !agents.isEmpty else { return nil }
        var parts = agents.prefix(maxAgents).map { a -> String in
            let on = a.places.last.map { " on \"\(StateSnapshot.clip($0))\"" } ?? ""
            if a.needsYou { return "\(a.agent) waiting on you\(on)" }
            if let since = a.workingSince { return "\(a.agent) working\(on) for \(span(now - since))" }
            return "\(a.agent) idle\(on)" + (a.restingSince.map { " for \(span(now - $0))" } ?? "")
        }
        if agents.count > maxAgents { parts.append("and \(agents.count - maxAgents) more") }
        return "Agents: " + parts.joined(separator: "; ") + "."
    }

    /// The Today row, once a turn finished or you touched or talked to the
    /// buddy since 5:00: "Today: 7 turns, 3 failed; you touched Boop 6
    /// times and talked to it twice."
    static func today(_ c: MemoryReader.Tallies?, name: String) -> String? {
        guard let c, c.turns > 0 || c.touches > 0 || c.talks > 0 else { return nil }
        var parts: [String] = []
        if c.turns > 0 { parts.append("\(c.turns) turn\(c.turns == 1 ? "" : "s")" + (c.failed > 0 ? ", \(c.failed) failed" : "")) }
        var care: [String] = []
        if c.touches > 0 { care.append("you touched \(name) \(times(c.touches))") }
        if c.talks > 0 { care.append((c.touches > 0 ? "talked to it " : "you talked to \(name) ") + times(c.talks)) }
        if !care.isEmpty { parts.append(care.joined(separator: " and ")) }
        return "Today: " + parts.joined(separator: "; ") + "."
    }

    /// The Now row: the conditions true now (`OpenConditions`) that have
    /// words for it, the newest `nowMost`, then how many more, the oldest
    /// first, each in its entry's words and for how long: "Now: on a call
    /// for 20 min; music on for 1 h." Never an app's name: your work is
    /// its category.
    static func now(_ open: [String: OpenConditions.Open], at now: Int64) -> String? {
        let parts = open.sorted { ($0.value.since, $0.key) > ($1.value.since, $1.key) }.compactMap { name, was -> String? in
            Signal.catalog[name]?.entry.now(was.facts).map { "\($0) for \(span(now - was.since))" }
        }
        guard !parts.isEmpty else { return nil }
        let more = parts.count - nowMost
        return "Now: " + parts.prefix(nowMost).reversed().joined(separator: "; ") + (more > 0 ? "; and \(more) more" : "") + "."
    }

    /// The most conditions the Now row names.
    static let nowMost = 4

    /// The section, or nil when no row has anything to say.
    public static func section(when: String? = nil, talk t: Talk = .normal, quietForMs: Int64? = nil, buddy b: Buddy? = nil,
                               closeness: String? = nil, company: MemoryReader.Tallies?, agents list: [StatusReply.Agent],
                               open: [String: OpenConditions.Open] = [:],
                               noticed: String? = nil, asks: String? = nil, free: String? = nil, at now: Int64, name: String) -> String? {
        let rows = [when, talk(t, forMs: quietForMs, name: name), buddy(b, name: name), closeness, you(company, at: now, name: name),
                    self.now(open, at: now), agents(list, at: now), free, today(company, name: name), asks,
                    noticed.map { "Noticed: \($0)" }].compactMap { $0 }
        return rows.isEmpty ? nil : ([heading] + rows).joined(separator: "\n")
    }

    static func times(_ n: Int) -> String { n == 1 ? "once" : n == 2 ? "twice" : "\(n) times" }

    /// A span in words with a number: "12 min", "3 h".
    static func span(_ ms: Int64) -> String {
        let minutes = max(1, ms / 60_000)
        return minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h"
    }
}
