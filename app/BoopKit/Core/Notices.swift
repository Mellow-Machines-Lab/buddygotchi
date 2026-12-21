import Foundation

/// What Boop notices about your day. Code finds what's true. A notice
/// never makes a Moment where one exists: at your coming back, your prompt
/// or your goodnight it only adds a fact to that Moment (CONTEXT's Noticed
/// row). New Moments come only at an idle check-in, as an idle beat
/// (`IdleBeat`), and only one kind: an agent that waits on you
/// (`waiting`), a pure function here over the moment, with its rest. It counts only once it has played (`Memory.recordNotice`). Nothing here holds a
/// word of code, a command or a tool's output: thread names, counts and
/// times.
public enum Notices {
    /// The notice that may make a Moment of its own, with lines in the
    /// pack's `signs.md` (`[notice waiting]`).
    public enum Kind: String, CaseIterable, Sendable {
        case waiting

        /// How many Boop days a played notice rests: a day, per agent.
        public var restDays: Int { 1 }
    }

    /// An idle agent counts from this long: past the upper end you've moved on.
    public static let waitingMs: ClosedRange<Int64> = (15 * 60_000)...(60 * 60_000)
    /// A thread comes back from this many days away.
    public static let backOnDays = 7

    /// What a notice reads, all of it given.
    public struct Moment: Sendable {
        public var at: Int64
        public var wall: Int64
        public var time: LocalTime
        public var agents: [StatusReply.Agent] = []
        /// When each notice was last played, by its key (`Notice.key`).
        public var shown: [String: Int64] = [:]
        /// Whether Boop has dozed off: nothing comes then.
        public var dozing = false

        public init(at: Int64, wall: Int64, time: LocalTime) {
            self.at = at
            self.wall = wall
            self.time = time
        }
    }

    /// One notice that's true now.
    public struct Notice: Equatable, Sendable {
        public var kind: Kind
        /// What it rests by: its kind, and for `waiting` its agent, as a
        /// thread's title may change.
        public var key: String
        /// CONTEXT's words, and the reason's.
        public var fact: String
        /// The reason on the board, in its lane (`Narration.fact`).
        public var short: String
        /// For `{agent}` in its lines.
        public var agent: String?
    }

    /// The `waiting` notice due at `m`: nil if no agent has sat long
    /// enough, all that have rest, Boop has dozed off, or something needs
    /// you.
    public static func dueWaiting(_ m: Moment) -> Notice? {
        m.agents.contains(where: \.needsYou) || m.dozing ? nil : waiting(m)
    }

    static func rests(_ n: Notice, _ m: Moment) -> Bool {
        guard let last = m.shown[n.key], let then = LocalTime.dayNumber(m.time.boopDay(last)),
              let now = LocalTime.dayNumber(m.time.boopDay(m.at)) else { return false }
        return now - then < n.kind.restDays
    }

    /// An idle agent that has sat a while, whichever has rested longest,
    /// never one played today.
    static func waiting(_ m: Moment) -> Notice? {
        m.agents.filter { $0.restingSince.map { waitingMs.contains(m.at - $0) } == true }
            .sorted { $0.restingSince! < $1.restingSince! }
            .map { a in
                let on = a.places.last.map { " on \"\(StateSnapshot.clip($0))\"" } ?? ""
                return Notice(kind: .waiting, key: Kind.waiting.rawValue + ":" + a.agent,
                              fact: "\(a.agent) has sat idle\(on) for \(Narration.span(ms: m.at - a.restingSince!).short)",
                              short: "\(a.agent) idle \(Narration.span(ms: m.at - a.restingSince!).short)", agent: a.agent)
            }
            .first { !rests($0, m) }
    }

    // MARK: Facts on the Moments that exist

    /// Your coming back: "While you were away, claude finished on "api"."
    /// At most `shownAway` finishes, by thread, a failure said as one.
    public static func whileAway(_ finishes: [(agent: String, thread: String, failed: Bool)]) -> String? {
        guard !finishes.isEmpty else { return nil }
        var parts = finishes.prefix(shownAway).map { "\($0.agent) \($0.failed ? "failed" : "finished") on \($0.thread)" }
        if finishes.count > shownAway { parts.append("\(finishes.count - shownAway) more") }
        return "While you were away, " + parts.joined(separator: ", ") + "."
    }
    static let shownAway = 2

    /// Your first prompt today on a thread you've left: "First time on "api"
    /// in 9 days." `key` is the name the digests keep it by. Nil for one you
    /// were on lately, or never: only the kept days say so, and `known`, the
    /// thread's turns since the last dream, says it's not been left at all.
    public static func backOn(_ key: String, digests: [DayDigest], known: Bool, at wall: Int64, time: LocalTime) -> String? {
        guard !known, let today = LocalTime.dayNumber(time.boopDay(wall)),
              let last = digests.filter({ ($0.threads[key] ?? 0) > 0 }).compactMap({ LocalTime.dayNumber($0.day) }).max(),
              today - last >= backOnDays else { return nil }
        return "First time on \"\(key)\" in \(today - last) days."
    }

    /// Your goodnight: "23 turns today."
    public static func goodnight(turns: Int) -> String? {
        turns > 0 ? "\(turns) turn\(turns == 1 ? "" : "s") today." : nil
    }
}
