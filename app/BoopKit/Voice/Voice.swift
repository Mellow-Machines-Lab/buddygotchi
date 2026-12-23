import Foundation

/// Boop's voice: the recorded takes the board has, and what a
/// reaction says. The only code that knows what Boop can say. A rule says
/// what a Moment says (a skit's takes, a reply's own words, the hello at a
/// lock), how big the moment is picks the kind, and the face picks the
/// mood; Voice finds a take of it that plays in that mood. Which moods a
/// take plays in is the pack's table's to say; Voice never borrows one from
/// another mood.
public enum Voice {
    /// A big pack has many sentence rows. Looking up each possible aside
    /// should read only the recordings of that sentence, in table order.
    private struct Index {
        var parts: [Take.Part: [String: [Take]]] = [:]
        var byID: [String: Take] = [:]

        init(_ pack: CharacterPack) {
            for take in Take.all(in: pack) {
                parts[take.part, default: [:]][take.meaning, default: []].append(take)
                byID[take.id] = take
            }
        }
    }

    private static let indexes = PackCache<Index>()

    private static func index(_ pack: CharacterPack) -> Index {
        indexes.get(pack.directory) { _ in Index(pack) }
    }

    static func recordings(_ part: Take.Part, meaning: String, in pack: CharacterPack) -> [Take] {
        index(pack).parts[part]?[meaning] ?? []
    }

    /// Only the text and recording of a replayed take matter. A word may
    /// have more than one meaning in the table.
    static func recorded(_ id: String, in pack: CharacterPack) -> Take? {
        index(pack).byID[id]
    }

    /// The older borrowed words and the new cross-language takes share
    /// a rest, including across desks and when a sound leads a word.
    static func borrowed(_ id: String) -> Bool {
        id.hasPrefix("borrowed.") || id.contains(".globe.")
    }

    static func ordinary(_ meaning: String) -> Bool { !meaning.hasPrefix("globe.") }

    /// A request can point to its card. Don't borrow a victory, an
    /// instruction to approve it, or a reply that sounds like an answer.
    static func nudge(for kind: StateSnapshot.Attention.Kind, face: String, reminder: Bool, checkIn: Bool = false, avoiding recent: [String],
                      in pack: CharacterPack, rng: inout SplitMix64) -> Take? {
        let lines = recordings(.nudge, meaning: reminder ? "shared" : kind.rawValue, in: pack)
        let matching = fresh(lines.filter {
            $0.moods.contains(face) && $0.kind == .phrase && $0.ms <= 1250
        }, avoiding: recent)
        if checkIn {
            let patient = matching.filter { ["When you're ready", "I'm here", "I'll be here", "Here I am", "Over here!", "Right here!"].contains($0.text) }
            if !patient.isEmpty { return patient[rng.int(in: 0...(patient.count - 1))] }
        }
        if !matching.isEmpty { return matching[rng.int(in: 0...(matching.count - 1))] }
        // Older packs can still point to the card without guessing the request.
        let attention: Set<String> = ["Psst", "Psst, here", "Over here", "Psst psst!", "Hey hey", "Hey hey hey!"]
        let point: Set<String> = ["Have a look", "Look", "Look here", "Take a look!", "Look this way",
                                  "Have a peek", "Peek here", "Check this out", "Right over here", "Here, look",
                                  "Over this way", "Right here, look", "Take a peek", "Looky here"]
        let calls = (recordings(.reply, meaning: "hello", in: pack) + recordings(.skit, meaning: "back", in: pack))
            .filter { attention.contains($0.text) }
        let looks = recordings(.reply, meaning: "status", in: pack).filter { point.contains($0.text) }
        // Some recordings have both a hello and a welcome-back entry.
        var seen = Set<String>()
        let pool = (calls + looks).filter {
            $0.kind != .swear && $0.ms <= 1250 && $0.moods.contains(face) && seen.insert($0.id).inserted
        }
        let options = fresh(pool, avoiding: recent)
        let preferred = options.filter { point.contains($0.text) == reminder }
        let choices = preferred.isEmpty ? options : preferred
        return choices.isEmpty ? nil : choices[rng.int(in: 0...(choices.count - 1))]
    }

    private static func preferred(_ pool: [Take], resting: Bool) -> [Take] {
        guard resting else { return pool }
        let plain = pool.filter { !borrowed($0.id) }
        return plain.isEmpty ? pool : plain
    }

    static func thanks(sentences: [String], face: String, mood: String? = nil, avoiding recent: [String],
                       in pack: CharacterPack, rng: inout SplitMix64) -> Take? {
        let neutral: Set<String> = ["Thanks", "Got it. Thank you!", "Right. Thank you", "Thanks for getting back",
                                    "I got your reply", "Message received!", "Much appreciated", "Thank you kindly!",
                                    "Aha! Thank you", "I hear you. Thanks", "Lovely. Thanks!", "Thanks, I see"]
        let lines = sentences.flatMap { recordings(.sentence, meaning: $0, in: pack) }
        let options = fresh((lines + recordings(.reply, meaning: "thanks", in: pack)).filter {
            Fit.plays($0, face: face, mood: mood) && neutral.contains($0.text) && $0.kind != .swear && $0.ms <= 1550
        }, avoiding: recent)
        return options.isEmpty ? nil : options[rng.int(in: 0...(options.count - 1))]
    }

    /// Most of the "thanks" replies answer someone thanking Boop. Only
    /// borrow takes that make sense when Boop is doing the thanking.
    static func acknowledgement(sentences: [String], kind: StateSnapshot.Attention.Kind? = nil, face: String, mood: String? = nil,
                                avoiding recent: [String], resting: Bool, in pack: CharacterPack, rng: inout SplitMix64) -> Take? {
        let lines = sentences.flatMap { recordings(.sentence, meaning: $0, in: pack) }
        // Thank the person for responding, without guessing what they
        // decided. Leave the same neutral fallback for a face without
        // its own sentence, or a pack with fewer recordings.
        if let kind {
            let words: Set<String>
            switch kind {
            case .approve:
                words = ["Quick! Thanks", "Thanks for jumping in", "Thanks for the hand!", "Hey, thanks for helping", "Oh, thanks for that!"]
            case .question:
                words = ["Got it. Thank you!", "Thanks, I see", "I hear you. Thanks", "Thanks for the pointer", "I got your reply"]
            case .plan:
                words = ["Much appreciated", "Thank you kindly!", "Thanks for getting back", "Right. Thank you"]
            }
            let fitting = lines.filter { Fit.plays($0, face: face, mood: mood) && words.contains($0.text) && $0.kind != .swear }
            let choices = fresh(preferred(fitting, resting: resting), avoiding: recent)
            guard !choices.isEmpty else {
                return thanks(sentences: sentences, face: face, mood: mood, avoiding: recent, in: pack, rng: &rng)
            }
            return choices[rng.int(in: 0...(choices.count - 1))]
        }
        let words = ["thanks", "yes"].flatMap { recordings(.reply, meaning: $0, in: pack) }.filter { take in
            return take.id.hasPrefix("word.talk-thanks.thanks__") || take.id.hasPrefix("nonverbal.talk-yes.mhm__")
                || take.id.hasPrefix("nonverbal.talk-thanks.aww__")
        }
        let pool = (lines + words).filter { Fit.plays($0, face: face, mood: mood) }
        let options = fresh(preferred(pool, resting: resting), avoiding: recent)
        return options.isEmpty ? nil : options[rng.int(in: 0...(options.count - 1))]
    }

    /// The kinds to try for `kind`, nearest first: the kind
    /// itself, then plainer and fancier by distance, plainer first; a
    /// swear only when one was asked for.
    static func order(_ kind: Take.Kind) -> [Take.Kind] {
        let all = Take.Kind.allCases
        let at = all.firstIndex(of: kind)!
        return all.indices.sorted { (abs($0 - at), $0 > at ? 1 : 0) < (abs($1 - at), $1 > at ? 1 : 0) }
            .map { all[$0] }.filter { $0 != .swear || kind == .swear }
    }

    /// A little more weight for the actual performance when the mood
    /// runs high. Many of the older words have just two deliveries across
    /// all faces, so a temperament can also favour a turn of phrase.
    /// Never let either preference bring back an ineligible or recent take.
    private static func pick(_ choices: [Take], face: String, strong: Bool, temperament: Temperament?,
                             rng: inout SplitMix64) -> Take? {
        guard !choices.isEmpty else { return nil }
        if strong, rng.chance(65) {
            let own = choices.filter { $0.moods.first == face }
            if !own.isEmpty { return own[rng.int(in: 0...(own.count - 1))] }
        }
        if let temperament, rng.chance(70) {
            let lean = choices.filter { take in
                let mood = take.moods.first ?? ""
                switch temperament {
                case .gentle:
                    return ["affectionate", "pleased"].contains(mood)
                        || ["Aww", "Aww, you", "Big hug", "Tiny hug", "No, thank you", "Sorry, no", "Owie!", "Hehe", "Oof"].contains(take.text)
                case .cheeky:
                    return ["amused", "mischievous", "excited"].contains(mood)
                        || ["Hehehe...", "Cheeky!", "Tickles", "Haha", "Hey!", "Nice try, though", "Looky look", "Bingo", "Plot twist"].contains(take.text)
                case .grumpy:
                    return ["annoyed", "grumpy", "angry"].contains(mood)
                        || ["Hmph", "Heh...", "Ouch", "Rude", "Not today", "Not my job", "Drat", "Not again"].contains(take.text)
                case .provocative:
                    return ["smug", "angry", "mischievous"].contains(mood)
                        || ["Ha!", "Rude", "Mean", "Make me", "Heh, obviously", "No way", "Not my job", "You little rascal"].contains(take.text)
                }
            }
            if !lean.isEmpty { return lean[rng.int(in: 0...(lean.count - 1))] }
        }
        return choices[rng.int(in: 0...(choices.count - 1))]
    }

    /// Keep the spoken reply about the same thing as the sign. The
    /// status card owns every fact, including whether a reply arrived.
    static func reply(_ meaning: String, kind: Take.Kind, face: String, mood: String? = nil, strong: Bool, temperament: Temperament?,
                      tags: [String], words: String, avoiding recent: [String], never: Set<String>, resting: Bool,
                      in pack: CharacterPack, rng: inout SplitMix64) -> Take? {
        let tokens = Set(words.lowercased().split { !$0.isLetter }.map(String.init))
        let working = tags.contains("working") || tags.contains("waiting")
        let fit = recordings(.reply, meaning: meaning, in: pack).filter { take in
            guard take.kind != .swear, take.ms <= maxSayMs, Fit.plays(take, face: face, mood: mood), !never.contains(take.text) else { return false }
            // Your luck or good news gets a cheer, never a thank-you.
            if meaning == "thanks", tags.contains(MomentOutput.luckTag) { return ["Yay", "Woo"].contains(take.text) }
            if meaning == "thanks", tags.contains(MomentOutput.newsTag) {
                return ["Yay", "Woo", "Nice", "Nice one", "Good stuff"].contains(take.text)
                    || (take.text == "We did it" && !tokens.isDisjoint(with: ["shipped", "we"]))
            }
            switch take.text {
            case "Night", "Night night", "Rest easy", "Sleep well":
                return tokens.contains("goodnight") || tokens.contains("night") || (tags.contains("night") && !working)
            case "Love you too": return tokens.contains("love")
            case "Forgiven": return tokens.contains("sorry") || tokens.contains("apologies")
            case "We did it", "Team effort": return !tokens.isDisjoint(with: ["shipped", "succeeded", "finished", "won"])
            case "Fresh reply", "One reply", "Got something", "Mac", "Them", "Ask the Mac", "Tickles", "Wiggle giggle!": return false
            case "Mission update", "Tiny report": return working
            case "Make me", "Not my job", "Heh, obviously": return temperament == .grumpy || temperament == .provocative
            default: return true
            }
        }
        // Never let "Mm-hm" stand in for an actual status answer.
        let order: [Take.Kind] = meaning == "status" ? (kind == .phrase ? [.phrase, .word] : [.word, .phrase]) : Self.order(kind)
        let choices = preferred(fit, resting: resting)
        for k in order where k != .swear {
            let pool = fresh(choices.filter { $0.kind == k }, avoiding: recent)
            if let take = pick(pool, face: face, strong: strong, temperament: temperament, rng: &rng) { return take }
        }
        return nil
    }

    /// A touch gets at most one short protest or laugh. Never borrow
    /// the reply's phrases about insults or jokes for a physical poke, nor
    /// "Aua!", which people don't know for an ow.
    static func touch(_ meaning: String, first: String?, face: String, mood: String? = nil, strong: Bool, temperament: Temperament?,
                      avoiding recent: [String], never: Set<String>, resting: Bool,
                      in pack: CharacterPack, rng: inout SplitMix64) -> Take? {
        let blunt = temperament == .grumpy || temperament == .provocative
            || (temperament != .gentle && ["annoyed", "grumpy", "angry", "silent_scream"].contains(face))
        let fit = recordings(.reply, meaning: meaning, in: pack).filter { take in
            (take.kind == .sound || take.kind == .word) && take.ms <= 1250 && Fit.plays(take, face: face, mood: mood)
                && !never.contains(take.text) && !["Lol", "Silly", "Hilarious!", "Aua!"].contains(take.text)
                && (blunt || !["Rude", "Mean"].contains(take.text))
        }
        let pool = fresh(preferred(fit, resting: resting), avoiding: recent)
        if !strong, temperament == nil, let first, let familiar = pool.first(where: { $0.text == first }) { return familiar }
        return pick(pool, face: face, strong: strong, temperament: temperament, rng: &rng)
    }

    /// What a reaction says: `part`'s `meaning`,
    /// that plays in the `face`'s mood and fits the lasting `mood` (`Fit`), of the nearest kind to `kind` that has one, at random, and not one whose
    /// text is in `avoiding` (the last says', the newest first) when another
    /// fits: the bank has some words recorded twice in one mood, and most in
    /// several. With every one said lately, the one said longest ago. None
    /// in `never`, whatever else fits. With a `text` the face has a take of,
    /// that one, whatever its kind. Nil when none fits.
    public static func take(_ part: Take.Part, meaning: String, kind: Take.Kind, face: String, mood: String? = nil,
                            avoiding: [String] = [], never: Set<String> = [], text: String? = nil, resting: Bool = false,
                            strong: Bool = false, temperament: Temperament? = nil,
                            in pack: CharacterPack = .active,
                            rng: inout SplitMix64) -> Take? {
        let fit = recordings(part, meaning: meaning, in: pack).filter {
            Fit.plays($0, face: face, mood: mood) && !never.contains($0.text) && (kind == .swear || $0.kind != .swear)
        }
        let picked = fit.filter { $0.text == text }
        if !picked.isEmpty { return picked[rng.int(in: 0...(picked.count - 1))] }
        let choices = preferred(fit, resting: resting)
        for k in Self.order(kind) {
            let pool = fresh(choices.filter { $0.kind == k }, avoiding: avoiding)
            if let take = pick(pool, face: face, strong: strong, temperament: temperament, rng: &rng) { return take }
        }
        return nil
    }

    /// Those of `pool` not said lately (`avoiding`, the newest first), or
    /// with all of them said lately, those said longest ago.
    static func fresh(_ pool: [Take], avoiding: [String]) -> [Take] {
        let unsaid = pool.filter { !avoiding.contains($0.text) }
        if !unsaid.isEmpty { return unsaid }
        let oldest = pool.compactMap { avoiding.firstIndex(of: $0.text) }.max()
        return pool.filter { avoiding.firstIndex(of: $0.text) == oldest }
    }

    /// Whether `part`'s `meaning` has a take that plays in `face` and fits
    /// the lasting `mood`; nil `face`: in any.
    public static func has(_ part: Take.Part, meaning: String, face: String?, mood: String? = nil, in pack: CharacterPack = .active) -> Bool {
        recordings(part, meaning: meaning, in: pack).contains { take in face.map { Fit.plays(take, face: $0, mood: mood) } ?? true }
    }

    /// The pause between a `say`'s two takes, in milliseconds, as the board
    /// plays it (firmware `kJoinGapMs`), and the longest `say` of two, the
    /// gap included.
    public static let joinGapMs = 180, maxSayMs = 2800
    /// How often a word gets a sound before it, in percent.
    public static let leadChance = 50

    /// A sound to say before `word`, now and then: a word or a swear gets
    /// one of the same meaning, performed in the same mood, that plays in
    /// the `face`'s mood, so "Phew... Fixed" is one
    /// thing said twice over, never two things. Not one whose text is in
    /// `avoiding` while another fits, nor one that makes the `say` longer
    /// than `maxSayMs`. Nil for any other take, or none that fits.
    public static func lead(before word: Take, face: String, mood: String? = nil, avoiding: [String] = [], resting: Bool = false,
                            in pack: CharacterPack = .active, rng: inout SplitMix64) -> Take? {
        guard word.kind == .word || word.kind == .swear else { return nil }
        let ordinaryOnly = resting || borrowed(word.id)
        let pool = recordings(word.part, meaning: word.meaning, in: pack).filter {
            $0.kind == .sound && $0.text != word.text && $0.moods.first == word.moods.first && (!ordinaryOnly || !borrowed($0.id))
                && Fit.plays($0, face: face, mood: mood) && $0.ms + joinGapMs + word.ms <= maxSayMs
        }
        guard !pool.isEmpty, rng.chance(leadChance) else { return nil }
        let fresh = fresh(pool, avoiding: avoiding)
        return fresh[rng.int(in: 0...(fresh.count - 1))]
    }
}
