import AgentHooks
import Foundation
import MellowHarness

/// How much of its plan's limit an agent has left, as the agent's own
/// tool counts it. Its reader (`LimitsReader`) hands each count (`Reading`)
/// to `Watch`, which decides what to report. A percent and a time are all
/// it knows: never what the plan is, whose it is, or what used it.
public enum LimitsSource: SignalSource {
    public static let name = "limits"

    /// How bad it is, the mildest first: running out well before it comes
    /// back, nearly gone, all gone.
    public enum Stage: String, CaseIterable, Comparable, Sendable {
        case fast, low, out

        public static func < (a: Stage, b: Stage) -> Bool { allCases.firstIndex(of: a)! < allCases.firstIndex(of: b)! }
    }

    /// The report name of `agent` at `stage`: `claude_low`.
    static func report(_ agent: Agent, _ stage: Stage) -> String { "\(agent.rawValue)_\(stage.rawValue)" }

    /// The facts: the percent left, when it comes back, and when it runs out
    /// at this pace. Every hour or day is the same news, so none counts apart.
    static let left = "left", back = "back", gone = "gone"
    static let facts: [String: Signal.Fact] = [left: .number, back: .one(of: When.words, counts: false), gone: .one(of: When.words, counts: false)]

    /// A report of a limit, short for the board: "claude: 8% left", or
    /// "claude's limit" with none to tell; nil for another source's.
    static func short(_ name: String, _ facts: [String: JSONValue]) -> String? {
        guard entries[name] != nil, let agent = name.split(separator: "_").first else { return nil }
        return facts[left]?.int.map { "\(agent): \($0)% left" } ?? "\(agent)'s limit"
    }

    /// Every agent's stages are the same three conditions. Running out and
    /// coming back are news only right away. Out is no news of its own:
    /// Boop has just reacted to the turn that hit the limit.
    public static let entries: [String: Signal.Entry] = Dictionary(uniqueKeysWithValues: Agent.allCases.flatMap { agent in
        Stage.allCases.map { stage in
            let who = agent.shortName
            let (start, end): (Signal.Part, Signal.Part) = switch stage {
            case .fast: (.init(.wentBadly, .work, .small, "\(who) has {left}% of its limit left, and runs out {gone} at this pace.", prompt: true),
                         .init(.ended, .work, .small, "\(who) slowed down on its limit."))
            case .low: (.init(.wentBadly, .work, .medium, "\(who) has {left}% of its limit left, and it starts over {back}.", prompt: true),
                        .init(.ended, .work, .small, "\(who) is no longer low on its limit."))
            case .out: (.init(.wentBadly, .work, .small, "\(who) is at its limit, and it starts over {back}."),
                        .init(.wentWell, .work, .medium, "\(who) is back from its limit.", prompt: true))
            }
            return (report(agent, stage), Signal.Entry.condition(start: start, end: end, longestMs: 8 * 24 * Signal.hourMs, facts: facts))
        }
    })

    // MARK: A count

    /// One of a plan's limits: how much is used, when it starts over, and
    /// how long it runs. Times are the wall's, in ms.
    public struct Window: Equatable, Sendable {
        public var used: Double
        public var resetsAt: Int64
        public var lengthMs: Int64

        public init(used: Double, resetsAt: Int64, lengthMs: Int64) {
            self.used = used
            self.resetsAt = resetsAt
            self.lengthMs = lengthMs
        }

        /// The percent left. Never 0 while there's any.
        public var left: Int { used >= 100 ? 0 : max(1, Int((100 - used).rounded(.down))) }
    }

    /// An agent's limits as its tool counted them at `at`. `carriesOn`: the
    /// plan pays for more past its limit, so it never runs out.
    public struct Reading: Equatable, Sendable {
        public var at: Int64
        public var windows: [Window]
        public var carriesOn = false

        public init(at: Int64, windows: [Window], carriesOn: Bool = false) {
            self.at = at
            self.windows = windows
            self.carriesOn = carriesOn
        }
    }

    /// From what percent left each stage is worth telling: the pack's
    /// (`Manners`, `limit`).
    public struct Marks: Equatable, Sendable {
        public var low = 10, fast = 50

        public init(low: Int = 10, fast: Int = 50) {
            self.low = low
            self.fast = fast
        }

        init(_ manners: Manners) {
            func mark(_ tag: String?, _ plain: Int) -> Int { manners.way(.limit, [tag], mood: nil).flatMap(Int.init) ?? plain }
            self.init(low: mark(nil, 10), fast: mark(Stage.fast.rawValue, 50))
        }
    }

    /// How an agent stands with its limit now, for the Mac and the pages.
    public struct Standing: Equatable, Sendable {
        public var agent: Agent
        /// Nil while there's nothing to tell.
        public var stage: Stage?
        public var left: Int
        public var resetsAt: Int64
        /// When it runs out at this pace, if that's before it comes back.
        public var goneAt: Int64?
        /// The times in words, as they were at the count's look.
        public var back: String, gone: String?

        public init(agent: Agent, stage: Stage?, left: Int, resetsAt: Int64, goneAt: Int64? = nil, back: String, gone: String?) {
            (self.agent, self.stage, self.left, self.resetsAt) = (agent, stage, left, resetsAt)
            (self.goneAt, self.back, self.gone) = (goneAt, back, gone)
        }

        /// "Claude has 8% left", the same on every surface.
        public var title: String { stage == .out ? "\(agent.shortName) hit its limit" : "\(agent.shortName) has \(left)% left" }
        /// "Back Saturday night".
        public var line: String {
            if stage == .fast, let gone { return "Out \(gone) at this pace" }
            return "Back \(back)"
        }
        /// The same as a sentence for a page (`PageFields.TrueNow.limits`).
        var sentence: String {
            stage == .out ? "\(agent.shortName) is at its usage limit. It comes back \(back)."
                : "\(agent.shortName) has \(left)% of its usage limit left"
                    + (stage == .fast ? gone.map { ", and runs out \($0) at this pace." } ?? "." : ". It starts over \(back).")
        }
        /// One bubble for each: a stage of one stretch of the limit.
        public var key: String { "\(agent.rawValue) \(stage?.rawValue ?? "") \((resetsAt + Signal.hourMs / 2) / Signal.hourMs)" }
    }

    /// Low this near to starting over is no news.
    static let soonMs: Int64 = 30 * 60_000
    /// A pace says something only over a long limit, once this much of it
    /// has gone by, and only when it runs out this much of it too early.
    static let paceFromMs: Int64 = 24 * Signal.hourMs, paceAfter = 0.2, paceEarly = 0.06

    /// How `agent` stands at `now` by its last `reading`, by the worst of
    /// its limits; nil when all of them have started over since, so
    /// nobody knows.
    public static func standing(_ agent: Agent, _ reading: Reading, marks: Marks = Marks(), at now: Int64, time: LocalTime = LocalTime()) -> Standing? {
        let all = reading.windows.filter { $0.resetsAt > now }.map { w -> (stage: Stage?, window: Window, gone: Int64?) in
            if w.used >= 100 { return (reading.carriesOn ? nil : .out, w, nil) }
            if w.left <= marks.low { return (w.resetsAt - now > soonMs ? .low : nil, w, nil) }
            let gone = runsOut(w, counted: reading.at)
            return (w.left <= marks.fast && gone.map { $0 > now } == true ? .fast : nil, w, gone)
        }
        func rank(_ s: Stage?) -> Int { s.flatMap { Stage.allCases.firstIndex(of: $0) } ?? -1 }
        // Two all gone: it's back when both are. Else the one with less left.
        guard let worst = all.max(by: { a, b in
            if a.stage != b.stage { return rank(a.stage) < rank(b.stage) }
            return a.stage == .out ? a.window.resetsAt < b.window.resetsAt : a.window.left > b.window.left
        }) else { return nil }
        return Standing(agent: agent, stage: worst.stage, left: worst.window.left, resetsAt: worst.window.resetsAt, goneAt: worst.gone,
                        back: When.words[When.key(worst.window.resetsAt, from: now, time: time)] ?? "",
                        gone: worst.gone.flatMap { When.words[When.day($0, from: now, time: time)] })
    }

    /// When `w` runs out at the pace it had when it was `counted`; nil when
    /// that's no sooner than it starts over, near enough.
    static func runsOut(_ w: Window, counted: Int64) -> Int64? {
        let elapsed = Double(counted - (w.resetsAt - w.lengthMs)), length = Double(w.lengthMs)
        guard w.lengthMs >= paceFromMs, w.used > 0, elapsed >= length * paceAfter, elapsed <= length else { return nil }
        let left = elapsed * (100 - w.used) / w.used
        return elapsed + left < length * (1 - paceEarly) ? counted + Int64(left) : nil
    }

    // MARK: When, in words

    /// A time to come as a friend says it: "soon", "at 11 pm", "tomorrow
    /// morning", "Saturday night". A few fixed words, since a report carries
    /// no text of its own.
    enum When {
        static let days = ["sun": "Sunday", "mon": "Monday", "tue": "Tuesday", "wed": "Wednesday", "thu": "Thursday", "fri": "Friday", "sat": "Saturday"]
        private static let order = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
        static let parts = ["morning", "afternoon", "evening", "night"]

        static let words: [String: String] = {
            var out = ["soon": "soon", "today": "today", "tonight": "tonight", "tomorrow": "tomorrow", "next_week": "next week"]
            for h in 0..<24 { out["at_\(h)"] = "at \((h + 11) % 12 + 1) \(h < 12 ? "am" : "pm")" }
            for (day, name) in days.merging(["tomorrow": "tomorrow"], uniquingKeysWith: { a, _ in a }) {
                out[day] = name
                for part in parts { out["\(day)_\(part)"] = "\(name) \(part)" }
            }
            return out
        }()

        /// The word for `at`: by the hour within half a day, then by the
        /// part of its day.
        static func key(_ at: Int64, from now: Int64, time: LocalTime) -> String {
            if at - now < Signal.hourMs { return "soon" }
            if at - now < 12 * Signal.hourMs { return "at_\(time.components(at + Signal.hourMs / 2).hour)" }
            let day = day(at, from: now, time: time)
            guard day != "next_week", day != "today", day != "tonight" else { return day }
            // The small hours are the night before's.
            let hour = time.components(at - 1).hour
            return "\(day)_\(hour < 4 || hour >= 21 ? "night" : hour < 12 ? "morning" : hour < 17 ? "afternoon" : "evening")"
        }

        /// The word for the day `at` is on, which ends at 4 in the morning.
        static func day(_ at: Int64, from now: Int64, time: LocalTime) -> String {
            let early = 4 * Signal.hourMs
            let there = time.components(at - 1 - early), here = time.components(now - early)
            let apart = (there.weekday - here.weekday + 7) % 7
            if at - now >= 6 * 24 * Signal.hourMs, apart < 2 { return "next_week" }
            switch apart {
            case 0: return there.hour + 4 >= 17 ? "tonight" : "today"
            case 1: return "tomorrow"
            default: return order[there.weekday - 1]
            }
        }
    }

    // MARK: What to report

    /// The reports as an agent's stage changes: one open at a time for each
    /// agent. Within one stretch of a limit a stage is told once: a pace
    /// that comes and goes is not news again. What it finds at its first
    /// look began before that, so it's `unseen`.
    public struct Watch: Sendable {
        private struct Told { var stage: Stage; var resetsAt: Int64 }
        private var open: [Agent: Stage] = [:], told: [Agent: Told] = [:], looked: Set<Agent> = []

        public init() {}

        /// The reports for `agent` as it stands now.
        public mutating func reports(_ agent: Agent, _ now: Standing?) -> [Signal.Report] {
            let first = looked.insert(agent).inserted
            let was = open[agent]
            guard now?.stage != was else { return [] }
            var out: [Signal.Report] = []
            if let was {
                open[agent] = nil
                out += [Signal.Report(LimitsSource.report(agent, was), phase: .end)].compactMap { $0 }
            }
            guard let now, let stage = now.stage else { return out }
            // A reset is told a little apart from count to count.
            if let told = told[agent], abs(told.resetsAt - now.resetsAt) < Signal.hourMs, stage <= told.stage { return out }
            told[agent] = Told(stage: stage, resetsAt: now.resetsAt)
            open[agent] = stage
            var facts = Signal.unseen(first ? "first look" : nil)
            facts[LimitsSource.left] = .int(Int64(now.left))
            facts[LimitsSource.back] = When.key(of: now.back)
            facts[LimitsSource.gone] = now.gone.flatMap(When.key(of:))
            return out + [Signal.Report(LimitsSource.report(agent, stage), phase: .start, facts: facts)].compactMap { $0 }
        }

        /// Nothing is read any more for `agent`: what's open ends, unseen.
        public mutating func stop(_ agent: Agent) -> [Signal.Report] {
            looked.remove(agent)
            told[agent] = nil
            guard let was = open.removeValue(forKey: agent) else { return [] }
            return [Signal.Report(LimitsSource.report(agent, was), phase: .end, facts: Signal.unseen("no reading"))].compactMap { $0 }
        }
    }
}

extension LimitsSource.When {
    private static let keys = Dictionary(words.map { ($0.value, $0.key) }, uniquingKeysWith: min)

    static func key(of words: String) -> JSONValue? { keys[words].map(JSONValue.string) }
}

extension Agent {
    /// What Boop calls it in a few words: "Claude".
    public var shortName: String { self == .claude ? "Claude" : displayName }
}
