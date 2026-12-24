import Foundation

/// How a line the writer wrote is said with the recorded takes: Lively's
/// voice with no speech key, or when its speech can't be made. The writer is
/// asked the same either way, so the pick is made here, after its answer,
/// in three steps, each safer than the one before:
///
/// 1. `match`: of the recordings that are true at the moment and fit the
///    face, the one nearest in meaning to the line, if it means the line
///    (`means`): near and sharing a word of meaning, or nearer still.
/// 2. `plain`: the recording the rules chose for the moment, or the one
///    the search finds for the same wish.
/// 3. `sound`: that, where it's only a sound.
///
/// The line's own words go on the sign in every step.
public enum NearestRecording {
    /// The facts a line's record keeps of it: which step said it, and at
    /// `match` how near the take was. A day's are how this is tuned
    /// (`near`): every `plain` and `sound` is a line no take was near.
    public static let stepFact = "ladder", scoreFact = "ladder_score"

    /// Which step said it.
    public enum Step: String, Codable, Sendable { case match, plain, sound, none }

    /// The takes to say (none at `none`), the step that found them, and at
    /// `match` how near the take was to the line.
    public struct Pick: Equatable, Sendable {
        public var takes: [Recording]
        public var step: Step
        public var score: Double?

        public init(takes: [Recording] = [], step: Step = .none, score: Double? = nil) {
            self.takes = takes
            self.step = step
            self.score = score
        }
    }

    /// How near a take must be to the line to be said for it (the cosine
    /// of the two, 0 to 1), when it shares a word of meaning with the line
    /// (`shares`). On Apple's sentence vectors a take that says the same
    /// scores 0.55 and up, and one that only fits the moment 0.5 and under.
    public static let near = 0.55
    /// How near a take must be to be said for a line it shares no word
    /// with ("hehe, boop!" by "Wiggle giggle!", 0.77). Between `near` and
    /// this, Apple's vectors also pair lines that mean something else:
    /// "okay, you're relentless. i give up" and "Mm? I'm up" (0.65),
    /// "mmm... still a little sad" and "Mm. A bit better. Still mad" (0.70).
    public static let sure = 0.75

    /// Words that carry no meaning of their own for a match.
    static let filler: Set<String> = ["the", "and", "but", "you", "youre", "your", "yours", "that", "thats", "this", "its", "one",
                                      "just", "still", "little", "bit", "with", "for", "are", "was", "not", "now", "all", "too",
                                      "very", "really", "what", "how", "who", "got", "get", "let", "would", "mmm", "hmm", "ooh",
                                      "aww", "ahh", "eek", "okay", "yes", "hey"]

    /// The words of meaning in `text`, each without its ending ("tests"
    /// and "test", "failed" and "fail" are one).
    static func meaningWords(_ text: String) -> Set<String> {
        Set(text.lowercased().replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "\u{2019}", with: "")
            .split { !$0.isLetter }.map(String.init).filter { $0.count >= 3 && !filler.contains($0) }.map { word in
                for end in ["ing", "ed", "es", "s"] where word.hasSuffix(end) && word.count - end.count >= 3 {
                    if end == "es", !word.hasSuffix("sses") { continue }
                    return String(word.dropLast(end.count))
                }
                return word
            })
    }

    /// Whether `take` shares a word of meaning with `line`.
    static func shares(_ line: String, _ take: Recording) -> Bool { !meaningWords(line).isDisjoint(with: meaningWords(take.text)) }

    /// Whether a take `score` near to `line` means the line: near and
    /// sharing a word of meaning, or near beyond doubt (`sure`).
    public static func means(_ line: String, _ take: Recording, score: Double) -> Bool {
        score >= sure || (score >= near && shares(line, take))
    }

    /// `line` as it is matched: lower case, without the agents' names or
    /// any number, which no take says.
    public static func cleaned(_ line: String) -> String {
        line.lowercased().split(separator: " ").filter { word in
            let bare = word.trimmingCharacters(in: .punctuationCharacters)
            return !["claude", "codex", "min", "mins"].contains(bare) && !word.contains(where: \.isNumber)
        }.joined(separator: " ")
    }

    /// What Boop says for the writer's `line` (and its short form, `sign`),
    /// where `wish` is the kind of line the rules wanted there and `rules`
    /// the takes they chose. With no wish, only those can be said. `title`
    /// is what the soul calls you: a line may match one that says it.
    public static func pick(line: String, sign: String? = nil, wish: Wish?, rules: [Recording] = [], title: AddressTitle? = nil,
                            lately: RecordingSearch.Lately = .init(), match: RecordingMatch?, in pack: CharacterPack = .active,
                            rng: inout SplitMix64) -> Pick {
        if let wish, let match {
            var plain = wish, named = wish
            plain.title = nil
            named.title = title
            // No sound, and none borrowed from another language: the
            // matching reads English.
            let pool = (RecordingSearch.fitting(plain, in: pack) + (title == nil ? [] : RecordingSearch.fitting(named, in: pack))).map(\.take)
                .filter { $0.kind != .sound && !Voice.borrowed($0.id) }
            let lines = Set([sign, line].compactMap { $0 }.map(cleaned)).filter { !$0.isEmpty }
            // The nearest take, if it means the line; else the nearest of
            // those that share a word with it, if near enough.
            let found = lines.flatMap { line in
                let scored = match.scored(line, among: pool), words = meaningWords(line)
                return [RecordingMatch.nearest(scored), RecordingMatch.nearest(scored.filter { !words.isDisjoint(with: meaningWords($0.take.text)) })]
                    .compactMap { $0 }.filter { means(line, $0.take, score: $0.score) }
            }.max { $0.score < $1.score }
            if let found { return Pick(takes: [found.take], step: .match, score: found.score) }
        }
        if !rules.isEmpty { return Pick(takes: rules, step: .plain) }
        guard let wish, let take = RecordingSearch.find(wish, lately: lately, meaning: match, in: pack, rng: &rng)?.take else { return Pick() }
        return Pick(takes: [take], step: take.kind == .sound ? .sound : .plain)
    }
}
