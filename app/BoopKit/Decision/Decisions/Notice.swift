import Foundation
import MellowHarness

/// What Boop makes of a thing the rules noticed (`NoticingRules`): the face,
/// the line, and whether it says it. The thought of a noticing's Moment.
/// Decided as the rules look and not in a pass of its own: a pass for a
/// signal could go ahead of your poke.
extension NoticingRules {
    public struct Thought: Equatable, Sendable {
        /// The face, as the mood colours it.
        public var face: String
        /// The pack's line for it; in one voice the words are the writer's.
        public var line: Line
        /// False: no words now, and the reflex plays in this face alone.
        public var speaks = true
    }

    /// What Boop makes of `p` of `s`, or nil where the pack has no line
    /// for it. `roll` picks among the lines, `used` are today's.
    static func thought(_ p: Pattern, _ s: Seen, now: Now, rows: [TaggedLine], used: Set<String>,
                        voiced: (_ take: String, _ face: String) -> Bool, roll: UInt64) -> Thought? {
        let own = face(p, s), face = RulesDecision.colour([own], mood: now.mood, level: now.level).first ?? own
        let pool = lines(rows, s, p, n: number(p, s), used: used, voiced: { voiced($0, face) })
        return pool.isEmpty ? nil : Thought(face: face, line: pool[Int(mixed(roll) % UInt64(pool.count))])
    }

    // MARK: The face

    /// The face for `p`, one of the pack's: the pattern's where it has its
    /// own, else the sort's.
    public static func face(_ p: Pattern, _ s: Seen) -> String { faceByPattern[p] ?? faceBySort[s.labels.sort] ?? "curious" }

    static let faceByPattern: [Pattern: String] = [.late: "affectionate", .long: "affectionate", .longer: "determined", .quiet: "calm"]
    static let faceBySort: [Signal.Sort: String] = [
        .arrived: "surprised", .wentWell: "happy", .wentBadly: "sad", .distraction: "mischievous", .started: "curious", .ended: "pleased",
        .alert: "curious",
    ]

    // MARK: The line

    /// A line it may hold up: its row (what the once-a-day limit goes by),
    /// its words filled in, and the recorded sentence that says it.
    public struct Line: Equatable, Sendable {
        public var row: String
        public var text: String
        public var take: String?
    }

    /// The lines for `p` of `s`: the pack's `[noticing <report> <pattern>
    /// <tags…>]` rows whose extra tags are each one of the report's facts'
    /// values (`code`, the category), not shown today (`used`), with `{n}`
    /// filled from `n` (a row with `{n}` and no number is left out) and a
    /// fact's slot with its words ("{back}", "Saturday night"), each
    /// fitting the low sign. Of those, the rows with the most tags, so a
    /// line about code beats one about any app; and of them, the ones the
    /// board can say whole (`voiced`) when there are any.
    public static func lines(_ rows: [TaggedLine], _ s: Seen, _ p: Pattern, n: Int64?, used: Set<String>,
                             voiced: (String) -> Bool = { _ in false }) -> [Line] {
        let values = Set(s.facts.values.compactMap(\.string))
        let fit = rows.compactMap { row -> (line: Line, tags: Int)? in
            guard row.tags.count >= 3, row.tags[0] == fact, row.tags[1] == s.name, row.tags[2] == p.rawValue,
                  Set(row.tags.dropFirst(3)).isSubset(of: values), !used.contains(row.text) else { return nil }
            if row.text.contains("{n}"), n == nil { return nil }
            let words = Signal.catalog[s.name]?.entry.filled(row.text, s.facts) ?? row.text
            guard let text = Signs.drawn(words.replacingOccurrences(of: "{n}", with: n.map(String.init) ?? "")),
                  !text.isEmpty, Asides.fits(text) else { return nil }
            return (Line(row: row.text, text: text, take: row.take), row.tags.count)
        }
        guard let most = fit.map(\.tags).max() else { return [] }
        let best = fit.filter { $0.tags == most }.map(\.line)
        let said = best.filter { $0.take.map(voiced) ?? false }
        return said.isEmpty ? best : said
    }

    // MARK: Whether it says it

    /// The brain's two answers to small talk (`FeelingsNet.speaks`).
    public static let say = "say", keep = "keep"

    /// The roll the brain weighs `n` by at the event `seq`: the same for
    /// the same event and noticing, so a replay answers the same.
    public static func roll(_ seq: Int, _ n: Noticing) -> UInt64 {
        // A seed of its own: Swift's hash differs from launch to launch.
        mixed(UInt64(seq) ^ SplitMix64.seed(of: n.key))
    }

    /// `roll` mixed, so seqs next to each other pick far apart.
    static func mixed(_ roll: UInt64) -> UInt64 { (roll &* 0x9E37_79B9_7F4A_7C15) >> 11 }
}
