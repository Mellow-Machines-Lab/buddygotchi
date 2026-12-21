import Foundation
import MellowHarness

/// The conditions true now (on a call since 14:02, raining since noon):
/// each open condition's name, when it started and its start's facts (the
/// app in front's category), kept in the key-value store (`key`, as JSON)
/// so a relaunch still knows. Its end carries the same facts, so an end
/// says what ended even when the runtime closed it. Its source owns a
/// condition: it starts and ends it. At a launch every one left open is
/// closed (`atLaunch`), and the source reports a fresh start if it's still
/// true; one open past its longest believable length is closed as stale
/// (`stale`).
public struct OpenConditions: Equatable, Sendable {
    /// Where they're kept in the key-value store.
    public static let key = "signals.open"

    /// One open condition: when it started, and its start's facts, only
    /// those its entry allows (a number or one of a few words).
    public struct Open: Equatable, Sendable, Codable {
        public var since: Int64
        public var facts: [String: JSONValue]

        public init(since: Int64, facts: [String: JSONValue] = [:]) {
            self.since = since
            self.facts = facts
        }

        /// Its start's labels, as the condition `name`, which may depend
        /// on its facts (an app's category).
        public func labels(of name: String) -> Signal.Labels? { Signal.catalog[name]?.entry.labels(.start, facts: facts) }

        enum Keys: String, CodingKey { case since, words, numbers }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            since = try c.decode(Int64.self, forKey: .since)
            let words = try c.decodeIfPresent([String: String].self, forKey: .words) ?? [:]
            let numbers = try c.decodeIfPresent([String: Int64].self, forKey: .numbers) ?? [:]
            facts = words.mapValues(JSONValue.string).merging(numbers.mapValues(JSONValue.int)) { a, _ in a }
        }

        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: Keys.self)
            try c.encode(since, forKey: .since)
            let words = facts.compactMapValues(\.string), numbers = facts.compactMapValues(\.int)
            if !words.isEmpty { try c.encode(words, forKey: .words) }
            if !numbers.isEmpty { try c.encode(numbers, forKey: .numbers) }
        }
    }

    /// Each open condition, by its name.
    public private(set) var open: [String: Open] = [:]

    public init(open: [String: Open] = [:]) { self.open = open }

    /// Each open condition's name, and when it started.
    public var since: [String: Int64] { open.mapValues(\.since) }

    /// The conditions `store` keeps; none for no store, or a value it can't
    /// read.
    public static func load(from store: KeyValueStore?) -> OpenConditions {
        guard let text = store?.string(key), let data = text.data(using: .utf8),
              let open = try? JSONDecoder().decode([String: Open].self, from: data) else { return OpenConditions() }
        return OpenConditions(open: open)
    }

    /// Keeps them in `store`; with none open, the key goes.
    public func save(to store: KeyValueStore?) throws {
        guard let store else { return }
        if open.isEmpty { return try store.remove([Self.key]) }
        let data = try JSONEncoder().encode(open)
        try store.set([Self.key: String(decoding: data, as: UTF8.self)])
    }

    /// Takes `report` at `now`: a condition's start opens it, with the facts
    /// its entry allows, and its end closes it, with when it started as
    /// its `since` fact and the start's facts it doesn't give itself.
    /// Returns the report to log, or nil for one that changes nothing: a
    /// start of one already open, or an end of one that isn't. Anything
    /// not a condition passes as it is.
    public mutating func take(_ report: Signal.Report, at now: Int64) -> Signal.Report? {
        guard report.isCondition else { return report }
        switch report.phase {
        case .start?:
            guard open[report.name] == nil else { return nil }
            // A start Boop didn't see begin is open all the same; its end
            // is seen or not on its own.
            var facts = report.allowedFacts
            facts[Signal.unseenFact] = nil
            open[report.name] = Open(since: now, facts: facts)
            return report
        case .end?:
            guard let was = open.removeValue(forKey: report.name) else { return nil }
            var r = report
            r.facts.merge(was.facts) { own, _ in own }
            r.facts[Signal.sinceFact] = .int(was.since)
            return r
        default:
            return report
        }
    }

    /// The ends to log at a launch: every condition the last run left
    /// open, closed (`unseen`: `launch`). How long each went on isn't
    /// known: the last run may have quit long before.
    public mutating func atLaunch() -> [Signal.Report] {
        close(open.keys.sorted(), why: "launch")
    }

    /// The ends to log at `now` for the conditions open past their longest
    /// believable length (`unseen`: `stale`). The source still believes
    /// such a condition is on: it reports no fresh start until it has
    /// seen it end and start again.
    public mutating func stale(at now: Int64) -> [Signal.Report] {
        let old = open.filter { name, was in
            Signal.catalog[name]?.entry.longestMs.map { now - was.since > $0 } ?? false
        }
        return close(old.keys.sorted(), why: "stale")
    }

    /// Closes each of `names`, open now: the end to log, with its start's
    /// facts, when it started and why the runtime
    /// closed it. A name the catalog no longer knows is only dropped.
    private mutating func close(_ names: [String], why: String) -> [Signal.Report] {
        names.compactMap { name in
            guard let was = open.removeValue(forKey: name) else { return nil }
            guard var end = Signal.Report(name, phase: .end, facts: was.facts) else { return nil }
            end.facts[Signal.sinceFact] = .int(was.since)
            end.facts.merge(Signal.unseen(why)) { _, new in new }
            return end
        }
    }
}
