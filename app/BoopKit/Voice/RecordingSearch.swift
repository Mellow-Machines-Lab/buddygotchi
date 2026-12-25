import Foundation

/// The kind of line Boop wants at a moment, and what is true there.
public struct Wish: Sendable, Equatable {
    public var purpose: Purpose
    public var length: Length
    /// The longest it may be, whatever the length asked for.
    public var atMost: Length = .long
    public var facts: Set<Fact>
    public var subject: Subject?
    public var face: String
    /// The lasting mood.
    public var mood: String?
    /// The title it says, or nil for none.
    public var title: AddressTitle?
    /// The work it's about, in the agent's own few words, for the search
    /// by meaning. It never leaves the Mac.
    public var work: String?
    public var maxMs = Int.max

    /// As the transcript keeps it: `relief, long`.
    public var name: String { "\(purpose.rawValue), \(length.name)" }

    /// What is true, with what the title and the mood add.
    var allFacts: Set<Fact> { facts.union(title == nil ? [] : [.titled]).union(Fit.low(mood) ? [.boopLow] : []) }

    /// What happened, in plain words.
    var happened: String { Fact.happened(facts) + (work.map { " The work: \($0)." } ?? "") }
}

/// Finds the recording to say. It drops every line that would be untrue,
/// names another subject or wasn't recorded for the face. The rest is a
/// wish: each line left gets a score, and the best is said.
public enum RecordingSearch {
    /// How much each wish counts. Tune them here: `RecordingSearchTests`
    /// has a list of moments with the lines that would be good.
    public struct Weights: Sendable {
        /// It has the wanted purpose.
        var purpose = 10.0
        /// It names the moment's subject.
        var subject = 4.0
        /// For each step away from the wanted length.
        var length = -3.0
        /// For each fact it needs: a line for just this moment beats one
        /// for any.
        var fact = 1.5
        /// It swears, where the moment and the soul allow it. More than the
        /// purpose: a moment that bad gets the swear.
        var swear = 12.0
        /// How near its `say_when` is to what happened, 0 to 1.
        var meaning = 5.0
        /// It was performed with this face, not lent to it.
        var face = 0.5
        /// It was the last line said; less for each line since.
        var lately = -12.0
        /// Another language, within a few lines of the last.
        var borrowed = -20.0
        /// A little chance, so lines that fit alike take turns.
        var chance = 1.0

        public init() {}
    }

    public struct Found: Sendable, Equatable {
        public var take: Recording
        public var label: RecordingLabel
        /// Whether it has the purpose asked for. When it hasn't, the voice
        /// has no such line, and the transcript says so.
        public var asWished: Bool
    }

    /// The lines Boop said last, the newest first.
    public struct Lately: Sendable {
        static let kept = 40, borrowedRest = 6
        public private(set) var words: [String] = []
        private var borrowed: [Bool] = []

        public init() {}

        mutating func say(_ takes: [Recording]) {
            guard !takes.isEmpty else { return }
            words = Array((takes.map(\.text).reversed() + words).prefix(Self.kept))
            borrowed = Array(([takes.contains { Voice.borrowed($0.id) }] + borrowed).prefix(Self.borrowedRest))
        }

        var restsBorrowed: Bool { borrowed.contains(true) }
    }

    /// The moments whose lines are glad, and the moods that say only the
    /// lines made for a low one there (`boop_low`): a win and a joke in any
    /// low mood, a lift and a friendly poke in an upset.
    private static let quiet: [Fact: Set<String>] = [.finished: Fit.lowMoods, .playful: Fit.lowMoods, .lifted: upsets, .poked: upsets]
    private static let upsets: Set<String> = [MomentRule.cross, MomentRule.sad]

    /// Whether `r` would be true, whatever face Boop makes: what no wish
    /// gets past.
    private static func isTrue(_ r: LabelledRecording, _ facts: Set<Fact>, subject: Subject?, mood: String?) -> Bool {
        r.label.needs.allSatisfy(facts.contains) && (r.label.subject == nil || r.label.subject == subject) && Fit.take(r.take, mood: mood)
            && (r.label.needs.contains(.boopLow) || quiet[r.label.needs[0]]?.contains(mood ?? "") != true)
    }

    /// Every line that could be said: true, and recorded for the face, or
    /// with `anyFace` for any.
    static func fitting(_ wish: Wish, anyFace: Bool = false, in pack: CharacterPack) -> [LabelledRecording] {
        let byFact = LabelledRecording.byFact(pack)
        return wish.allFacts.flatMap { byFact[$0] ?? [] }.filter {
            $0.take.title == wish.title && $0.length <= wish.atMost && $0.take.ms <= wish.maxMs && (anyFace || Fit.voices($0.take, face: wish.face, mood: wish.mood))
                && isTrue($0, wish.allFacts, subject: wish.subject, mood: wish.mood)
        }
        // In one order, so a seed repeats a run.
        .sorted { ($0.take.id, $0.label.sayWhen) < ($1.take.id, $1.label.sayWhen) }
    }

    /// The purposes that have a line that is true now, in some face: the
    /// question's choices.
    static func purposes(_ facts: Set<Fact>, subject: Subject?, mood: String?, in pack: CharacterPack) -> [Purpose] {
        let byFact = LabelledRecording.byFact(pack), all = Fit.low(mood) ? facts.union([.boopLow]) : facts
        var found = Set<Purpose>()
        for fact in all {
            for r in byFact[fact] ?? [] where !found.contains(r.label.purpose) && isTrue(r, all, subject: subject, mood: mood) {
                found.insert(r.label.purpose)
            }
        }
        return Purpose.allCases.filter(found.contains)
    }

    public static func find(_ wish: Wish, lately: Lately = .init(), meaning: RecordingMatch? = nil, weights w: Weights = Weights(),
                            in pack: CharacterPack = .active, rng: inout SplitMix64) -> Found? {
        let lines = fitting(wish, in: pack).filter { $0.label.purpose == wish.purpose || !(wish.purpose.strict || $0.label.purpose.strict) }
        let near = meaning?.scores(of: Set(lines.map(\.label.sayWhen)), to: wish.happened) ?? [:]
        var best: (found: Found, score: Double)?
        for r in lines {
            var score = w.fact * Double(r.label.needs.count) + w.chance * rng.fraction()
            if r.label.purpose == wish.purpose { score += w.purpose }
            if r.label.subject != nil { score += w.subject }
            if r.label.needs.contains(.swears) { score += w.swear }
            score += w.length * Double(abs(r.length.rawValue - wish.length.rawValue))
            score += w.meaning * (near[r.label.sayWhen] ?? 0)
            if r.take.moods.first == wish.face { score += w.face }
            if let ago = lately.words.firstIndex(of: r.take.text) { score += w.lately * (1 - Double(ago) / Double(Lately.kept)) }
            if lately.restsBorrowed, Voice.borrowed(r.take.id) { score += w.borrowed }
            if score > best?.score ?? -.infinity { best = (Found(take: r.take, label: r.label, asWished: r.label.purpose == wish.purpose), score) }
        }
        return best?.found
    }

    /// How often a word gets a sound before it, in percent.
    static let leadChance = 50

    /// A sound to say before the word `found`, now and then: one with the
    /// same purpose and the same first mood, so "Phew... Fixed" is one
    /// thing said twice over, never two. Nil before a longer line.
    static func lead(before found: Found, _ wish: Wish, lately: Lately = .init(), in pack: CharacterPack = .active, rng: inout SplitMix64) -> Recording? {
        guard found.take.kind == .word || found.take.kind == .swear else { return nil }
        let plain = lately.restsBorrowed || Voice.borrowed(found.take.id)
        let sounds = fitting(wish, in: pack).filter {
            $0.length == .sound && $0.label.purpose == found.label.purpose && $0.take.moods.first == found.take.moods.first
                && $0.take.text != found.take.text && !(plain && Voice.borrowed($0.take.id))
                && $0.take.ms + Voice.joinGapMs + found.take.ms <= min(wish.maxMs, Voice.maxSayMs)
        }
        guard !sounds.isEmpty, rng.chance(leadChance) else { return nil }
        let fresh = sounds.filter { !lately.words.contains($0.take.text) }, pool = fresh.isEmpty ? sounds : fresh
        return pool[rng.int(in: 0...(pool.count - 1))].take
    }
}
