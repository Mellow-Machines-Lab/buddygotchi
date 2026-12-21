import Foundation

/// How a line the mind wrote is said with the recorded takes: Standard's
/// voice, and Lively's when its speech can't be made. The mind's question
/// is the same either way, so the pick is made here, after its answer, in
/// three steps, each safer than the one before:
///
/// 1. `match`: of the takes that fit the moment and the face, the one
///    nearest in meaning to the line, if it is near enough (`near`).
/// 2. `plain`: the take the rules chose for the moment, or with none a
///    plain line of the moment's own (one that names no fact).
/// 3. `sound`: a sound of the moment's, in the face's mood.
///
/// The line's own words go on the sign in every step. A take that names a
/// fact (the tests, the build, "again", "finally") plays only when the
/// line names it too, so a take never says what didn't happen.
public enum TakeLadder {
    /// What a moment is, for its takes: where the ladder looks.
    public enum Bucket: String, CaseIterable, Sendable {
        case win, fix, upset, back, hello, bye, quick
        /// A high five you gave.
        case payoff
        /// Your hand: glad of it, cross at it, being made up to, picked up.
        case hehe, ouch, cross, lifted
        /// Your words to Boop: thanked or praised, comforted, puzzled.
        case thanks, comfort, huh

        /// The takes it draws on, by part and the start of the meaning.
        /// The first is its core: where a plain line or a sound comes from.
        var draws: [(part: Take.Part, meaning: String)] {
            switch self {
            case .win: [(.skit, "win"), (.sentence, "win."), (.sentence, "mix.win"), (.sentence, "ship.")]
            case .fix: [(.skit, "fix"), (.sentence, "fix."), (.sentence, "mix.fix")]
            case .upset: [(.skit, "upset"), (.sentence, "upset."), (.sentence, "oops."), (.sentence, "mix.upset")]
            case .back: [(.skit, "back"), (.reply, "hello"), (.sentence, "back."), (.sentence, "mix.back")]
            case .hello: [(.reply, "hello")]
            case .bye: [(.reply, "bye")]
            case .quick: [(.sentence, "mix.quick"), (.sentence, "needs.")]
            case .payoff: [(.sentence, "payoff."), (.skit, "win")]
            case .hehe: [(.reply, "hehe"), (.sentence, "mix.pet"), (.sentence, "touch.")]
            case .ouch: [(.reply, "ouch"), (.sentence, "touch.")]
            case .cross: [(.sentence, "cross."), (.sentence, "sad."), (.sentence, "madeup.")]
            case .lifted: [(.sentence, "mix.lifted")]
            case .thanks: [(.reply, "thanks"), (.reply, "hehe")]
            case .comfort: [(.reply, "comfort")]
            case .huh: [(.reply, "huh"), (.reply, "dunno")]
            }
        }

        /// Where a take with your title fits (`Voice.AddressMoment`).
        var address: Voice.AddressMoment? {
            switch self {
            case .win, .fix, .payoff: .finish
            case .back, .hello: .welcome
            case .quick, .thanks: .thanks
            default: nil
            }
        }
    }

    /// Faces a hand is unwelcome in.
    static let sore: Set<String> = ["annoyed", "grumpy", "angry", "sad", "wounded", "forlorn", "silent_scream"]

    /// The bucket of a moment the rules read as `slot`, in `face`, with
    /// the mind's reading of your words (`heard`) where it gave one. Nil
    /// for a moment with no takes of its own: a musing, a prompt, what
    /// Boop noticed.
    public static func bucket(_ slot: RulesBrain.Slot, face: String, heard: MindPage.Heard? = nil) -> Bucket? {
        switch slot {
        case .doneVeryShort, .doneShort, .doneLong, .doneVeryLong: .win
        case .checkFixed: .fix
        case .failed, .failedVeryLong, .gaveUp, .checkFailed, .checkFailing, .failing: .upset
        case .back, .backDays, .backMissingYou: .back
        case .quick: .quick
        case .poke, .pokes, .pokesMany, .shake, .otherTouch: sore.contains(face) ? .ouch : .hehe
        case .stroke, .hold: sore.contains(face) ? .cross : .hehe
        case .pickup: .lifted
        case .wordsHello: .hello
        case .wordsBye: .bye
        case .wordsKind, .wordsThanks: .thanks
        case .wordsSad, .wordsSorry: .comfort
        case .wordsRude: .ouch
        case .words, .wordsQuestion:
            switch heard {
            case .kind?, .thanks?, .joking?: .thanks
            case .sorry?, .sadNews?, .frustrated?: .comfort
            case .rude?: .ouch
            case .plain?, nil: nil
            }
        case .chat, .echo, .prompt, .promptFrustrated, .promptPlayful, .promptPolite, .promptNamed, .idle, .other, .signal: nil
        }
    }

    /// The facts a line's record keeps of it: which step said it, and at
    /// `match` how near the take was. A day's are how the ladder is tuned
    /// (`near`): every `plain` and `sound` is a line no take was near.
    public static let stepFact = "ladder", scoreFact = "ladder_score"

    /// Which step said it.
    public enum Step: String, Sendable { case match, plain, sound, none }

    /// What the ladder chose: the takes to say (none at `none`), its
    /// step, and at `match` how near the take was to the line.
    public struct Pick: Equatable, Sendable {
        public var takes: [Take]
        public var step: Step
        public var score: Double?

        public init(takes: [Take] = [], step: Step = .none, score: Double? = nil) {
            self.takes = takes
            self.step = step
            self.score = score
        }
    }

    /// How near a take must be to the line to be said for it (the cosine
    /// of the two, 0 to 1). On Apple's sentence vectors a take that says
    /// the same scores 0.55 and up, and one that only fits the moment 0.5
    /// and under.
    public static let near = 0.55

    /// Things a take may name that a moment may not have: a take naming
    /// one plays only when the line names it too.
    static let facts = ["test", "build", "ship", "quick", "fast", "forever", "long", "late", "early", "night", "bed", "tea", "plan",
                        "again", "finally", "first", "five", "ten", "day", "week", "morning", "lunch", "fix", "pass", "green",
                        "minute", "hour", "magic"]

    /// The facts `text` names.
    public static func named(_ text: String) -> Set<String> {
        let low = text.lowercased()
        return Set(facts.filter(low.contains))
    }

    /// `line` as it is matched: lower case, without the agents' names or
    /// any number, which no take says.
    public static func cleaned(_ line: String) -> String {
        line.lowercased().split(separator: " ").filter { word in
            let bare = word.trimmingCharacters(in: .punctuationCharacters)
            return !["claude", "codex", "min", "mins"].contains(bare) && !word.contains(where: \.isNumber)
        }.joined(separator: " ")
    }

    /// Whether `line` laughs (your words' laugh, `RulesBrain.Words.laugh`):
    /// only a line that laughs is said by a laugh.
    static func laughs(_ line: String) -> Bool {
        let low = line.lowercased()
        return RulesBrain.Words.laugh.contains(where: low.contains)
    }

    /// Whether `take` fits a line: no laugh for a line that doesn't laugh
    /// ("oof! rude" is never "Hilarious!").
    static func fits(_ take: Take, laughs: Bool) -> Bool {
        laughs || !(take.part == .reply && take.meaning == "hehe")
    }

    /// The takes a line may be matched to: `bucket`'s, that play in
    /// `face` and fit the lasting `mood` (`Fit`) and the line (`fits`), a word or a phrase, no swear unless `swears`, none borrowed
    /// from another language (the matching reads English), none with a
    /// title but your own (`title`), and none naming a fact outside `has`.
    static func pool(_ bucket: Bucket, face: String, mood: String? = nil, laughs: Bool = true, has: Set<String>, swears: Bool,
                     title: AddressTitle?, in pack: CharacterPack) -> [Take] {
        var seen = Set<String>()
        var out: [Take] = []
        for take in Take.all(in: pack) where Fit.plays(take, face: face, mood: mood) && fits(take, laughs: laughs) {
            guard take.kind == .word || take.kind == .phrase || (swears && take.kind == .swear), !Voice.borrowed(take.id),
                  bucket.draws.contains(where: { $0.part == take.part && take.meaning.hasPrefix($0.meaning) }),
                  named(take.text).isSubset(of: has), seen.insert(take.text).inserted else { continue }
            out.append(take)
        }
        if let title, let moment = bucket.address {
            out += Voice.recordings(.sentence, meaning: "address.\(title.rawValue).\(moment.rawValue)", in: pack)
                .filter { Fit.plays($0, face: face, mood: mood) && seen.insert($0.text).inserted }
        }
        return out
    }

    /// A take of `bucket`'s core that plays in `face` and names nothing:
    /// a word or a phrase, or with `sound` a sound. Not one said lately
    /// (`avoiding`) while another fits.
    static func core(_ bucket: Bucket, face: String, mood: String? = nil, laughs: Bool = true, sound: Bool, avoiding: [String],
                     in pack: CharacterPack, rng: inout SplitMix64) -> Take? {
        guard let first = bucket.draws.first else { return nil }
        let fit = Take.all(in: pack).filter { take in
            take.part == first.part && take.meaning.hasPrefix(first.meaning) && Fit.plays(take, face: face, mood: mood)
                && fits(take, laughs: laughs) && !Voice.borrowed(take.id)
                && (sound ? take.kind == .sound : take.kind == .word || take.kind == .phrase)
                && named(take.text).isEmpty && take.ms <= Voice.maxSayMs
        }
        let choices = Voice.fresh(fit, avoiding: avoiding)
        return choices.isEmpty ? nil : choices[rng.int(in: 0...(choices.count - 1))]
    }

    /// What Boop says for the mind's `line` (and its short form, `sign`)
    /// at a moment of `bucket`, in `face`, in the lasting `mood`. `rules` are the takes the rules
    /// chose for the moment before they left its words to the mind: the
    /// second step's first choice, since they were picked with all the
    /// rules know. With no bucket, only they can be said.
    public static func pick(line: String, sign: String? = nil, bucket: Bucket?, face: String, mood: String? = nil, rules: [Take] = [],
                            avoiding: [String] = [], swears: Bool = false, title: AddressTitle? = nil,
                            match: TakeMatch?, in pack: CharacterPack = .active, rng: inout SplitMix64) -> Pick {
        let laughs = laughs(line) || sign.map(laughs) == true
        if let bucket, let match {
            let has = named(line).union(sign.map(named) ?? [])
            let pool = pool(bucket, face: face, mood: mood, laughs: laughs, has: has, swears: swears, title: title, in: pack)
            let lines = Set(([sign, line].compactMap { $0 }).map(cleaned)).filter { !$0.isEmpty }
            let best = lines.compactMap { match.nearest($0, among: pool) }.max { $0.score < $1.score }
            if let best, best.score >= near { return Pick(takes: [best.take], step: .match, score: best.score) }
        }
        if !rules.isEmpty { return Pick(takes: rules, step: .plain) }
        guard let bucket else { return Pick() }
        if let take = core(bucket, face: face, mood: mood, laughs: laughs, sound: false, avoiding: avoiding, in: pack, rng: &rng) {
            return Pick(takes: [take], step: .plain)
        }
        if let take = core(bucket, face: face, mood: mood, laughs: laughs, sound: true, avoiding: avoiding, in: pack, rng: &rng) {
            return Pick(takes: [take], step: .sound)
        }
        return Pick()
    }
}
