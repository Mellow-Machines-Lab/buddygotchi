import Foundation
import MellowHarness

/// Something Boop notices of your day on the Mac, besides your hands: a
/// call, music, mail, a meeting, the weather. A source reports it
/// (`SignalSource`), and it goes into the transcript as a `signal` event:
/// facts only, never content, never an app's name. Every report carries
/// three labels (`Labels`) and its small facts; a brain reads those and
/// its derived facts (`Derived`), never the report's name or its source.
public enum Signal {
    /// What kind of thing happened.
    public enum Sort: String, Sendable, CaseIterable, Codable {
        case arrived, started, ended
        case wentWell = "went_well"
        case wentBadly = "went_badly"
        case distraction
        /// One of your own alerts, which you asked for (a meeting soon, a
        /// reminder due, new mail in your mail app): its card shows on the
        /// Mac at once (`NoticingRules.askedFacts`). It moves no feelings, and no
        /// noticing is made of it.
        case alert
    }

    /// Whom it's about.
    public enum About: String, Sendable, CaseIterable, Codable {
        case you
        case work = "your_work"
        case others = "other_people"
    }

    /// How much it matters: how much it moves Boop's feelings. When Boop
    /// notices it is the part's (`Part.prompt`). No signal wakes the brain
    /// (`TranscriptView.quiet`).
    public enum Weight: String, Sendable, CaseIterable, Comparable, Codable {
        case small, medium, big

        public static func < (a: Weight, b: Weight) -> Bool {
            allCases.firstIndex(of: a)! < allCases.firstIndex(of: b)!
        }
    }

    /// A report's three labels.
    public struct Labels: Equatable, Sendable, Codable {
        public var sort: Sort
        public var about: About
        public var weight: Weight

        public init(_ sort: Sort, _ about: About, _ weight: Weight) {
            self.sort = sort
            self.about = about
            self.weight = weight
        }
    }

    /// One report from a source: its name (`on_call`, `mail`), its phase
    /// (a condition's `start` or `end`, nil for one that just happens),
    /// its labels, its small facts (a count, a category, a temperature)
    /// and the source's name (`by`).
    public struct Report: Equatable, Sendable {
        public var name: String
        public var phase: Event.Phase?
        public var labels: Labels
        public var facts: [String: JSONValue]
        public var by: String

        public init(name: String, phase: Event.Phase? = nil, labels: Labels, facts: [String: JSONValue] = [:], by: String) {
            self.name = name
            self.phase = phase
            self.labels = labels
            self.facts = facts
            self.by = by
        }

        /// A report of a name the catalog knows, with its labels (for its
        /// facts, `Part.labels(_:)`) and source from there; nil for a name
        /// it doesn't, or a phase the name doesn't have (a condition starts
        /// and ends; the rest just happen).
        public init?(_ name: String, phase: Event.Phase? = nil, facts: [String: JSONValue] = [:]) {
            guard let known = Signal.catalog[name], let part = known.entry.part(phase) else { return nil }
            self.init(name: name, phase: phase, labels: part.labels(facts), facts: facts, by: known.source)
        }

        /// The `signal` event it is: from the Mac, its name the specific
        /// type, its labels and source in `data` beside its facts. Only the
        /// facts its catalog entry allows go in (`Entry.allows`), `unseen`,
        /// and a condition end's `since`; any other is dropped, and a name
        /// the catalog doesn't know keeps none.
        public func event(at now: Int64) -> Event {
            var data = allowedFacts
            data[Signal.sortKey] = .string(labels.sort.rawValue)
            data[Signal.aboutKey] = .string(labels.about.rawValue)
            data[Signal.weightKey] = .string(labels.weight.rawValue)
            data[Signal.byKey] = .string(by)
            return Event(at: now, source: .mac, type: .signal, phase: phase, specificType: name, data: data)
        }

        /// Its facts that its catalog entry allows (`Entry.allows`), with
        /// `unseen` and a condition end's `since`: none for a name the
        /// catalog doesn't know.
        public var allowedFacts: [String: JSONValue] {
            let entry = Signal.catalog[name]?.entry
            return facts.filter { key, value in entry?.allows(key, value, phase: phase) ?? false }
        }

        /// The report a `signal` event is; nil for any other event.
        public init?(_ e: Event) {
            guard e.type == .signal, !e.specificType.isEmpty,
                  let sort = e[Signal.sortKey]?.string.flatMap(Sort.init(rawValue:)),
                  let about = e[Signal.aboutKey]?.string.flatMap(About.init(rawValue:)),
                  let weight = e[Signal.weightKey]?.string.flatMap(Weight.init(rawValue:)) else { return nil }
            name = e.specificType
            phase = e.phase
            labels = Labels(sort, about, weight)
            by = e[Signal.byKey]?.string ?? ""
            facts = e.data.filter { !Event.metaKeys.contains($0.key) && !Signal.ownKeys.contains($0.key) }
        }

        /// Whether it's news only right away (`Part.prompt`).
        public var prompt: Bool { Signal.prompt(name, phase) }

        /// Whether it's a condition's start or end, which the runtime keeps
        /// open between them (`OpenConditions`).
        public var isCondition: Bool { phase != nil && Signal.catalog[name]?.entry.isCondition == true }
    }

    static let sortKey = "sort", aboutKey = "about", weightKey = "weight", byKey = "by"
    /// The data keys a report's own fields take, never a fact's.
    static let ownKeys: Set<String> = [sortKey, aboutKey, weightKey, byKey]
    /// An hour: a condition's longest believable length is so many, and
    /// the derived count of the last one.
    public static let hourMs: Int64 = 3_600_000
    /// How long is long: a condition open or lasting this long (a call, a
    /// stretch of work), whoever reads it.
    public static let longMs: Int64 = hourMs

    /// The fact a start, an end or a one-off carries when Boop didn't see
    /// it happen; its value says why, for the log: `launch` (left open by
    /// the last run), `stale` (open past its longest believable length),
    /// `first look` (already true when its source first looked), `locked`,
    /// `asleep` or `away` (Boop couldn't see you), `late` (found well after
    /// it began), `replaced` (rain turned to snow), `no reading` (its
    /// source stopped reading). An end's length isn't known, and none of them is noticed.
    public static let unseenFact = "unseen"

    /// Whether the report `name` at `phase` is news only right away (`Part.prompt`).
    public static func prompt(_ name: String, _ phase: Event.Phase?) -> Bool {
        catalog[name]?.entry.part(phase)?.prompt ?? false
    }

    /// The facts that say Boop didn't see it happen, for `why`; none for nil.
    public static func unseen(_ why: String?) -> [String: JSONValue] {
        why.map { [unseenFact: .string($0)] } ?? [:]
    }

    /// The fact a condition's end carries: when it started, in epoch ms.
    /// It pairs the end with its start, and never reaches the brain.
    public static let sinceFact = "since"

    /// A fact a report may carry, as its catalog entry allows it.
    public enum Fact: Sendable, Equatable {
        /// A whole number: how many new, a temperature.
        case number
        /// One of these values, each with the words a sentence says it in
        /// (`{category}` in "You switched to {category}."). The derived
        /// counts count each value apart (`Derived`), unless `counts` is
        /// false: then every value is the same one thing.
        case one(of: [String: String], counts: Bool = true)

        func allows(_ v: JSONValue) -> Bool {
            switch self {
            case .number: v.int != nil
            case .one(let values, _): v.string.map { values[$0] != nil } ?? false
            }
        }

        /// Whether the derived counts count each of its values apart.
        var countsApart: Bool {
            if case .one(_, true) = self { return true }
            return false
        }
    }

    /// A condition's start or end, or a one-off: its labels, and the
    /// plain sentence the view says it in, with a `{fact}` slot where a
    /// fact goes ("You switched to {category}."). With a fact's value in
    /// `distractionIf`, its sort is a distraction: the app in front is
    /// one when it's something social. `prompt`, it's news only right
    /// away (rain starting, you back from a break): Boop notices it as it comes,
    /// or at a check-in while it's still news (`NoticingRules.seen`).
    public struct Part: Sendable, Equatable {
        public var labels: Labels
        public var sentence: String
        public var distractionIf: Set<String> = []
        public var prompt = false

        public init(_ sort: Sort, _ about: About, _ weight: Weight, _ sentence: String,
                    distractionIf: Set<String> = [], prompt: Bool = false) {
            labels = Labels(sort, about, weight)
            self.sentence = sentence
            self.distractionIf = distractionIf
            self.prompt = prompt
        }

        /// Its labels for a report with `facts`.
        public func labels(_ facts: [String: JSONValue]) -> Labels {
            guard facts.values.contains(where: { $0.string.map(distractionIf.contains) == true }) else { return labels }
            return Labels(.distraction, labels.about, labels.weight)
        }
    }

    /// What Boop knows of one report name: a condition, true until it
    /// ends, with its start, its end and its longest believable length;
    /// or a one-off that just happens. Either lists the facts it may
    /// carry: any other is dropped (`Report.event`).
    public enum Entry: Sendable {
        case condition(start: Part, end: Part, longestMs: Int64, facts: [String: Fact] = [:])
        /// `amount`, if any, names the number fact that says how many it
        /// counts for (mail's `new`): the derived counts sum it.
        case once(Part, facts: [String: Fact] = [:], amount: String? = nil)

        public var isCondition: Bool {
            if case .condition = self { return true }
            return false
        }

        /// A condition's longest believable length: open past it, it's
        /// closed as stale.
        public var longestMs: Int64? {
            if case .condition(_, _, let ms, _) = self { return ms }
            return nil
        }

        /// The facts it may carry.
        public var facts: [String: Fact] {
            switch self {
            case .condition(_, _, _, let facts), .once(_, let facts, _): facts
            }
        }

        /// The number fact that says how many a report counts for, if any.
        public var amount: String? {
            if case .once(_, _, let amount) = self { return amount }
            return nil
        }

        /// Its part at `phase`; nil for a phase it doesn't have.
        public func part(_ phase: Event.Phase?) -> Part? {
            switch (self, phase) {
            case (.condition(let start, _, _, _), .start?): start
            case (.condition(_, let end, _, _), .end?): end
            case (.once(let part, _, _), nil): part
            default: nil
            }
        }

        /// `text` with each `{fact}` slot filled: a value's words for a
        /// fact of one of a few, the number for a number, "something" for
        /// one it doesn't carry.
        public func filled(_ text: String, _ given: [String: JSONValue]) -> String {
            var out = text
            for (key, fact) in facts where out.contains("{\(key)}") {
                let words: String? = switch fact {
                case .one(let values, _): given[key]?.string.flatMap { values[$0] }
                case .number: given[key]?.int.map(String.init)
                }
                out = out.replacingOccurrences(of: "{\(key)}", with: words ?? "something")
            }
            return out
        }

        /// Its labels at `phase`, for a report with `facts` (`Part.labels(_:)`).
        public func labels(_ phase: Event.Phase?, facts: [String: JSONValue] = [:]) -> Labels? { part(phase)?.labels(facts) }

        /// Whether a report of it at `phase` may carry `key` as `value`:
        /// a fact it lists, of the value it lists; `unseen`, with why; and
        /// a condition's end its `since`.
        func allows(_ key: String, _ value: JSONValue, phase: Event.Phase?) -> Bool {
            if key == unseenFact { return value.string != nil }
            if key == sinceFact { return isCondition && phase == .end && value.int != nil }
            return facts[key]?.allows(value) ?? false
        }
    }

    /// An entry and the source that reports it.
    public struct Known: Sendable {
        public let source: String
        public let entry: Entry
    }

    /// Every report name Boop knows, from every source's own entries
    /// (`sources`): its source, and its entry. Sources and dev lines take
    /// labels from here unless they give their own.
    public static let catalog: [String: Known] = Dictionary(
        sources.flatMap { s in s.entries.map { ($0.key, Known(source: s.name, entry: $0.value)) } },
        uniquingKeysWith: { first, _ in first })

    /// Your alert's facts (`Sort.alert`), the one place they're made:
    /// whether its line called you by your title, and beside it, for a
    /// calendar's, the minutes until what it's about and how many it's
    /// about (`items`: invitations at once). Never a word of its card.
    public enum Alert {
        public static let addressed: [String: Fact] = ["addressed": .one(of: ["yes": "by your title", "no": "plainly"], counts: false)]
        public static let facts: [String: Fact] = addressed.merging(["minutes": .number, "items": .number]) { a, _ in a }

        /// The report `name` of an alert whose line calls you by your
        /// title or not, with `more` of its facts.
        public static func report(_ name: String, addressed called: Bool, _ more: [String: JSONValue] = [:]) -> Report? {
            Report(name, facts: more.merging(["addressed": .string(called ? "yes" : "no")]) { a, _ in a })
        }

        /// What an alert is, in words made of its facts alone: "a meeting
        /// in 5 minutes", "new mail". The writer reads it, and the board
        /// captions an alert with it (`short`: "a meeting in 5 min"). Nil for
        /// a report that is no alert.
        public static func what(_ r: Report, short: Bool = false) -> String? {
            guard r.labels.sort == .alert else { return nil }
            let minutes = r.facts["minutes"]?.int, items = max(1, r.facts["items"]?.int ?? 1)
            let soon = minutes.map { $0 <= 0 ? (short ? " now" : " starting now") : short && $0 < 120 ? " in \($0) min" : $0 == 1 ? " in 1 minute"
                : $0 < 120 ? " in \($0) minutes" : " in \(($0 + 30) / 60) hours" } ?? ""
            return switch r.name == "mail_alert" ? "mail" : r.facts["kind"]?.string ?? "" {
            case "mail": "new mail"
            case "meeting": (items > 1 ? "\(items) meetings" : "a meeting") + soon
            case "reminder": (items > 1 ? "\(items) reminders due" : "a reminder due") + (minutes == 0 ? "" : soon)
            case "invitation": items > 1 ? "\(items) new invitations" : "a new invitation"
            case "cancelled": items > 1 ? "\(items) events cancelled" : "an event cancelled"
            case "briefing": "the day ahead"
            default: "something the person asked to hear about"
            }
        }
    }
}
