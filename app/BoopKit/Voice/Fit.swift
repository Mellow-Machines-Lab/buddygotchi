import Foundation

/// Whether what Boop shows fits its lasting mood: the one rule that every
/// picker of a take, a face, a clip or a sign goes by, so the character is
/// one. A low mood (an upset, cross or sad, or missing you, lonely) never
/// gets a cheering, teasing or bright take, face, clip or sign. The moment
/// that makes up moves the mood first, so it is no longer low then.
public enum Fit {
    /// The lasting moods that are low.
    public static let lowMoods: Set<String> = [MomentRule.cross, MomentRule.sad, MoodOutput.missing]

    /// Whether `mood`, a lasting mood, is low.
    public static func low(_ mood: String?) -> Bool { mood.map(lowMoods.contains) ?? false }

    /// The faces that cheer, tease or beam.
    public static let bright: Set<String> = ["happy", "excited", "amused", "mischievous", "smug", "affectionate", "pleased", "proud"]

    /// How a face sounds: bright, cross, or soft for the rest, the sad ones too.
    enum Tone { case bright, soft, cross }
    static func tone(_ face: String) -> Tone {
        bright.contains(face) ? .bright : ["annoyed", "grumpy", "angry", "silent_scream"].contains(face) ? .cross : .soft
    }

    /// The voice bank's families (a take id's second part) whose words
    /// celebrate, boast, cheer a success, delight, laugh or love, whatever
    /// delivery they were said in: lent flat to a low face, the words still
    /// cheer ("Victory", "We did it", "Love you too", "Haha").
    static let brightFamilies: Set<String> = ["celebrate", "pride", "success", "delight", "talk-love", "talk-hehe"]

    /// Hellos too cheery for a low mood, though the bank has them in a low
    /// face: a lonely Boop gets a softer one.
    static let cheeryLines: Set<String> = ["Well, look at you!", "Big welcome back!", "Long time no boop!"]

    /// A win's words that only say it's done. Said flat, they cheer nothing,
    /// so a low mood keeps them.
    static let plainWins: Set<String> = ["Done", "Finished", "Complete"]

    /// The bank's family of `take`, as its id names it (`word.celebrate.victory__calm`).
    static func family(_ take: Recording) -> String {
        let parts = take.id.split(separator: ".")
        return parts.count > 2 ? String(parts[1]) : ""
    }

    /// Whether `take` may be said in the lasting `mood`. In a low mood: not
    /// one performed in a bright face, not one of a bright family, no cheery hello, and no
    /// win's word but a plain one: a win then gets the pack's glum lines.
    public static func take(_ take: Recording, mood: String?) -> Bool {
        guard low(mood) else { return true }
        if take.part == .skit, take.meaning == "win" { return plainWins.contains(take.text) && !bright.contains(take.moods.first ?? "") }
        if cheeryLines.contains(take.text) { return false }
        return !bright.contains(take.moods.first ?? "") && !brightFamilies.contains(family(take))
    }

    /// The meme faces with few takes of their own, and the face whose takes
    /// they speak in too, but for your title, which each has takes for.
    static let lends = ["smug": "proud", "faint": "sad", "silent_scream": "angry"]

    /// Whether `take` has the voice for `face`: it was recorded for it or for
    /// the face that lends it takes (`lends`), or,
    /// in a low mood, it's a calm take. A win then shows a proud or pleased
    /// face (`RulesDecision.tints`), and its quiet lines have no take there.
    static func voices(_ take: Recording, face: String, mood: String?) -> Bool {
        take.moods.contains(face) || (take.title == nil && lends[face].map(take.moods.contains) == true)
            || (low(mood) && bright.contains(face) && take.moods.contains("calm"))
    }

    /// Whether `take` plays in `face` and fits `mood`: what every take
    /// picker asks.
    public static func plays(_ take: Recording, face: String, mood: String?) -> Bool {
        take.moods.contains(face) && Self.take(take, mood: mood)
    }
}
