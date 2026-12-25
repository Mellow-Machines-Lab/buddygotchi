import Foundation

/// How a line the writer wrote is said with the recorded takes: Lively's
/// voice with no speech key, or when its speech can't be made. The line's
/// own words are on the sign, so what's heard must never say something else:
///
/// 1. `match`: a take that means the line. The writer is shown a few that
///    are true at the moment (`offer`) and picks one word for word; else the
///    one nearest in meaning, if it means the line (`means`).
/// 2. `sound`: a little sound for the face, which the pack lists for it
///    (`Fact.written`). It says nothing, so it fits any line.
///
/// None is one Boop just said (`RecordingSearch.Lately`). The rules' own first
/// guess (`plain`) is said only when the writer has no line at all.
public enum NearestRecording {
    /// The facts a line's record keeps of it: which step said it, and at
    /// `match` how near the take was. A day's are how this is tuned
    /// (`near`): every `sound` is a line no take was near.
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
                                      "aww", "ahh", "eek", "okay", "yes", "hey", "wait"]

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

    /// Whether one of two lines says no to something and the other doesn't:
    /// the vectors hardly see it ("not done yet" is near "Done").
    static func disagree(_ a: String, _ b: String) -> Bool { negates(a) != negates(b) }

    /// Whether one answers yes and the other no, by the first yes or no word in each.
    static func contradict(_ a: String, _ b: String) -> Bool {
        func yes(_ text: String) -> Bool? {
            text.lowercased().split { !$0.isLetter }.lazy.compactMap { word -> Bool? in
                ["yes", "yep", "yeah", "yup", "sure"].contains(word) ? true : ["no", "nope", "nah", "nay"].contains(word) ? false : nil
            }.first
        }
        guard let a = yes(a), let b = yes(b) else { return false }
        return a != b
    }

    private static func negates(_ text: String) -> Bool {
        text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").split { !$0.isLetter && $0 != "'" }
            .contains { ["not", "no", "never", "nope", "nothing", "without", "cannot", "nah"].contains($0) || $0.hasSuffix("n't") }
    }

    /// `text` with only its letters, to tell one line from another.
    private static func letters(_ text: String) -> String { text.lowercased().filter(\.isLetter) }

    /// What your words may have meant. The rules' own reading of them is a
    /// guess, so the writer, who reads them whole, is shown takes for all of these.
    private static let meanings: Set<Fact> = [.youSpoke, .praised, .playful, .joked, .personSad, .personWorn, .personFedUp, .asked, .askedYesNo, .greeted, .goodNews]

    /// What they did mean, once the writer has read them (`heard`) and made
    /// its `face`: only then does a take thank you, laugh or pity.
    static func meant(_ heard: WriterAnswer.Heard?, face: String) -> Set<Fact> {
        var facts: Set<Fact> = [.youSpoke, .asked, .askedYesNo, .greeted]
        if Fit.tone(face) == .bright { facts.insert(.goodNews) }
        if ["amused", "mischievous"].contains(face) { facts.formUnion([.joked, .playful]) }
        switch heard {
        case .kind, .thanks: facts.insert(.praised)
        case .joking: facts.formUnion([.joked, .playful])
        case .sadNews: facts.insert(.personSad)
        case .frustrated: facts.formUnion([.personSad, .personWorn, .personFedUp])
        case .sorry, .rude, .plain, nil: break
        }
        return facts
    }

    /// Every recording that may go with a written line where `wish` is the
    /// rules' (nil for none): what's true at the moment, and no "Take a
    /// look!" or "Pardon?", which only fit with the rules' own answer.
    /// `words` is what yours may have meant, where the line answers them.
    private static func pool(_ wish: Wish, words: Set<Fact>?, title: AddressTitle?, anyFace: Bool, in pack: CharacterPack) -> [LabelledRecording] {
        var plain = wish
        plain.facts = wish.facts.subtracting([.askedStatus, .misheard])
        if let words { plain.facts = plain.facts.subtracting(meanings).union(words) }
        plain.title = nil
        var named = plain
        named.title = title
        return RecordingSearch.fitting(plain, anyFace: anyFace, in: pack) + (title == nil ? [] : RecordingSearch.fitting(named, anyFace: anyFace, in: pack))
    }

    /// How many recordings the writer is shown.
    static let offered = 12

    /// The recordings the writer may pick from for its line, as it reads
    /// them: a few of each purpose, none said lately.
    public static func offer(_ wish: Wish, words: Bool, lately: RecordingSearch.Lately = .init(),
                             in pack: CharacterPack = .active, rng: inout SplitMix64) -> [String] {
        let fresh = pool(wish, words: words ? meanings : nil, title: nil, anyFace: true, in: pack)
            .filter { $0.take.kind != .sound && !Voice.borrowed($0.take.id) && !lately.words.contains($0.take.text) }
        var out: [String] = []
        var left = Purpose.allCases.map { purpose in
            var texts = Array(Set(fresh.filter { $0.label.purpose == purpose }.map(\.take.text))).sorted()
            for i in texts.indices.dropLast() { texts.swapAt(i, rng.int(in: i...(texts.count - 1))) }
            return texts
        }.filter { !$0.isEmpty }
        while out.count < offered, !left.isEmpty {
            for i in left.indices where out.count < offered {
                let text = left[i].removeLast()
                if !out.contains(text) { out.append(text) }
            }
            left.removeAll(where: \.isEmpty)
        }
        return out
    }

    /// What Boop says for the writer's `line` (and its short form, `sign`),
    /// where `wish` is the kind of line the rules wanted there, its face the
    /// line's. `words`: it answers your words, which the writer read as `heard`. `gentle`: the moment is a sad one, so no sound laughs. `title`
    /// is what the soul calls you: a line may match one that says it.
    public static func pick(line: String, sign: String? = nil, wish: Wish, words: Bool = false, heard: WriterAnswer.Heard? = nil, gentle: Bool = false,
                            title: AddressTitle? = nil, lately: RecordingSearch.Lately = .init(), match: RecordingMatch?, in pack: CharacterPack = .active,
                            rng: inout SplitMix64) -> Pick {
        let fresh = { (takes: [Recording]) in takes.filter { !lately.words.contains($0.text) } }
        let meant = words ? meant(heard, face: wish.face) : nil
        // Word for word, in the face's own voice, or one of its kind; never
        // a yes ("right you are") to a sign that says no.
        let same = fresh(pool(wish, words: meant, title: title, anyFace: true, in: pack)
            .filter { $0.label.purpose != .yes || !negates(sign ?? "") }.map(\.take))
            .filter { letters($0.text) == letters(line) && !contradict(sign ?? "", $0.text) }
        if !letters(line).isEmpty, let take = same.first(where: { Fit.voices($0, face: wish.face, mood: wish.mood) })
            ?? same.first(where: { Fit.tone($0.moods.first ?? "") == Fit.tone(wish.face) }) {
            return Pick(takes: [take], step: .match, score: 1)
        }
        if let match {
            // No sound, and none borrowed from another language: the
            // matching reads English.
            let pool = fresh(pool(wish, words: meant, title: title, anyFace: false, in: pack).map(\.take))
                .filter { $0.kind != .sound && !Voice.borrowed($0.id) }
            let lines = Set([sign, line].compactMap { $0 }.map(cleaned)).filter { !$0.isEmpty }
            // The nearest take, if it means the line; else the nearest of
            // those that share a word with it, if near enough.
            let found = lines.flatMap { line in
                let scored = match.scored(line, among: pool.filter { !disagree(line, $0.text) }), words = meaningWords(line)
                return [RecordingMatch.nearest(scored), RecordingMatch.nearest(scored.filter { !words.isDisjoint(with: meaningWords($0.take.text)) })]
                    .compactMap { $0 }.filter { means(line, $0.take, score: $0.score) }
            }.max { $0.score < $1.score }
            if let found { return Pick(takes: [found.take], step: .match, score: found.score) }
        }
        let tone: Fact = switch gentle ? .soft : Fit.tone(wish.face) {
        case .bright: .writtenBright
        case .soft: .writtenSoft
        case .cross: .writtenCross
        }
        let sound = Wish(purpose: wish.purpose.strict ? .thanks : wish.purpose, length: .sound, atMost: .sound, facts: [tone], face: wish.face, mood: wish.mood)
        guard let take = RecordingSearch.find(sound, lately: lately, in: pack, rng: &rng)?.take else { return Pick() }
        return Pick(takes: [take], step: .sound)
    }
}
