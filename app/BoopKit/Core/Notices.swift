import Foundation

/// What Boop notices about your day. Code finds what's true. A notice
/// never makes a Moment where one exists: at your coming back, your prompt
/// or your goodnight it only adds a fact to that Moment (its narration). New Moments come only at an idle check-in, as an idle beat
/// (`IdleBeat`), and only one kind: a thread that finished a while ago
/// and that you haven't gone back to (`waiting`), a pure function here over the moment, with its rest. It counts only once it has played (`Memory.recordNotice`). Nothing here holds a
/// word of code, a command or a tool's output: thread names, counts and
/// times.
public enum Notices {
    /// The notice that may make a Moment of its own, with lines in the
    /// pack's `sign-lines/everyday.md` (`[notice waiting]`).
    public enum Kind: String, CaseIterable, Sendable {
        case waiting

        /// How many Boop days a played notice rests: a day, per thread.
        public var restDays: Int { 1 }
    }

    /// An idle agent counts from this long: past the upper end you've moved on.
    public static let waitingMs: ClosedRange<Int64> = (15 * 60_000)...(60 * 60_000)
    /// At most this many a day, whichever the threads.
    public static let waitingPerDay = 3
    /// The longest name a notice's sign has room for, in columns.
    static let maxNameColumns = 10

    /// A thread at rest: its session, what the row calls it, and since when.
    public struct Thread: Equatable, Sendable {
        public var key: String
        public var agent: String
        public var name: String
        public var since: Int64
        /// It ended by asking you something, still unanswered.
        public var asked = false
    }
    /// A thread comes back from this many days away.
    public static let backOnDays = 7

    /// What a notice reads, all of it given.
    public struct Moment: Sendable {
        public var at: Int64
        public var wall: Int64
        public var time: LocalTime
        public var resting: [Thread] = []
        /// What every live thread is called, so a cut name is still its own.
        public var names: [String] = []
        /// Whether an agent's request shows: nothing comes then.
        public var needsYou = false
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
        /// What it rests by: its kind, and for `waiting` its session, as a
        /// thread's title may change.
        public var key: String
        /// The reason's words.
        public var fact: String
        /// The reason on the board, in its lane (`Narration.fact`).
        public var short: String
        /// For `{thread}` in its lines.
        public var thread: String?
        /// Its thread asked you something: its lines are `[notice waiting asked]`.
        public var asked = false
    }

    /// The `waiting` notice due at `m`: nil if no thread has sat long
    /// enough, all that have rest, Boop has dozed off, or something needs
    /// you.
    public static func dueWaiting(_ m: Moment) -> Notice? {
        m.needsYou || m.dozing ? nil : waiting(m)
    }

    /// Whether the notice kept under `key` still rests: it played today.
    static func rests(_ key: String, _ kind: Kind, _ m: Moment) -> Bool {
        guard let last = m.shown[key], let then = LocalTime.dayNumber(m.time.boopDay(last)),
              let now = LocalTime.dayNumber(m.time.boopDay(m.at)) else { return false }
        return now - then < kind.restDays
    }

    /// A thread that has sat a while, whichever has rested longest, never
    /// one played today, and only a few a day.
    static func waiting(_ m: Moment) -> Notice? {
        let kind = Kind.waiting, prefix = kind.rawValue + ":"
        guard m.shown.keys.filter({ $0.hasPrefix(prefix) && rests($0, kind, m) }).count < waitingPerDay else { return nil }
        return m.resting.filter { waitingMs.contains(m.at - $0.since) && !rests(prefix + $0.key, kind, m) }
            .min { ($0.since, $0.key) < ($1.since, $1.key) }
            .map { t in
                let span = Narration.span(ms: m.at - t.since).short, name = Core.shortName(t.name, among: m.names, columns: maxNameColumns)
                return Notice(kind: kind, key: prefix + t.key,
                              fact: "\(t.agent)'s turn on \"\(BoardState.clip(t.name))\" ended\(t.asked ? " with a question for them" : "") \(span) ago, and nobody has been back to it since",
                              short: Narration.fit(["\(name), \(span) ago"], name: "") ?? "\(span) ago", thread: name, asked: t.asked)
            }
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
