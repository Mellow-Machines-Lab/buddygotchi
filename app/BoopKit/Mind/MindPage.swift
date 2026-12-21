import Foundation
import MellowHarness

/// What the mind reads and what it may answer, as text: the page that
/// opens its day, each wake, and the reply. Decisions only; the session
/// and the effects are the runtime's (`LiveMind`, `Runtime+Mind`).
///
/// The mind is a writer and a reader, never the brain: the rules still
/// decide the mood, the face and when Boop may speak. The mind writes the
/// line Boop says at a moment worth words, and reads what your words meant
/// as one of a few tags (`Heard`).
public enum MindPage {
    /// What your words meant, the mind's reading: the rules read your
    /// words by key words alone, and this corrects them.
    public enum Heard: String, CaseIterable, Sendable {
        case kind, thanks, sorry, rude, joking, frustrated
        case sadNews = "sad_news"
        case plain

        /// The feelings' own word for it, or nil for what moves nothing.
        var happening: Feelings.Happening? {
            switch self {
            case .kind: .kindWords
            case .thanks: .thanks
            case .sorry: .sorry
            case .rude: .rudeWords
            case .frustrated: .frustrated
            case .sadNews: .sadNews
            case .joking, .plain: nil
            }
        }
    }

    /// Who the words were for.
    public enum Target: String, CaseIterable, Sendable {
        case boop, agent, nobody
    }

    /// The faces a line may be said in: the pack's, as the rules pick them.
    public static let faces = ["calm", "pleased", "happy", "excited", "proud", "amused", "affectionate", "mischievous",
                               "curious", "determined", "surprised", "annoyed", "grumpy", "sad", "wounded"]

    /// What the mind is asked to keep a line to: under a sign's room, since it counts loosely.
    public static let asked = LiveLines.asked

    /// The page that opens the day's session: who Boop is, from the
    /// pack's steering (`mind.md`, then PERSONALITY in the chosen
    /// temperament), what it remembers, and the last days as counts.
    public static func seed(name: String, mind: String, personality: String, notes: [String], lately: [String], moods: [String] = [], today: String? = nil) -> String {
        var page = [mind.replacingOccurrences(of: "{name}", with: name)
            .replacingOccurrences(of: "{max}", with: "\(asked)")
            .replacingOccurrences(of: "{faces}", with: faces.joined(separator: ", "))
            .replacingOccurrences(of: "{heard}", with: Heard.allCases.map(\.rawValue).joined(separator: ", ")),
            "", personality]
        if let today { page.insert(contentsOf: ["", "TODAY: \(today)"], at: 1) }
        if !notes.isEmpty { page += ["", "KNOWS"] + notes.map { "- " + $0 } }
        if !lately.isEmpty { page += ["", "LATELY"] + lately.map { "- " + $0 } }
        if !moods.isEmpty { page += ["", "MOOD, the last days"] + moods.map { "- " + $0 } }
        return page.joined(separator: "\n")
    }

    /// One wake: what happened since the last one, a row each, then how
    /// Boop feels now and what is asked.
    /// - `rows`: the transcript's own lines, oldest first.
    /// - `skipped`: how many older rows were left out.
    /// - `heart`: the mood and feelings now, in a line.
    /// - `moment`: why Boop was woken, in a few words.
    /// - `words`: your words to Boop, when the wake is for them.
    /// - `maySpeak`: false when the rules keep Boop quiet now.
    public static func wake(rows: [String], skipped: Int = 0, heart: String, moment: String, words: Bool, maySpeak: Bool) -> String {
        var out: [String] = []
        if skipped > 0 { out.append("(\(skipped) earlier rows left out)") }
        out += rows
        out.append("")
        out.append("NOW: \(moment). \(heart)")
        out.append(maySpeak ? "May speak: yes." : "May speak: no, so say is empty.")
        out.append(words ? "HEARD? AT? SAY? FACE?" : "SAY? FACE?")
        return out.joined(separator: "\n")
    }

    /// The mind's answer to a wake, checked: anything it may not say is dropped.
    public struct Reply: Equatable, Sendable {
        public var heard: Heard?
        public var at: Target?
        /// The line, or nil for none: one that passes a sign's checks.
        public var say: String?
        public var face: String?
        /// Something worth keeping for the next dream, or nil: one line
        /// that may be kept (`Card.note`).
        public var note: String?

        public init(heard: Heard? = nil, at: Target? = nil, say: String? = nil, face: String? = nil) {
            self.heard = heard
            self.at = at
            self.say = say
            self.face = face
        }
    }

    /// Reads the reply's one JSON object, wherever it sits in the text. Nil
    /// for no object at all; a field that isn't one of its choices is nil.
    public static func parse(_ text: String) -> Reply? {
        guard let open = text.firstIndex(of: "{"), let close = text.lastIndex(of: "}"), open < close,
              let o = (try? JSONSerialization.jsonObject(with: Data(text[open...close].utf8))) as? [String: Any] else { return nil }
        func word(_ key: String) -> String? {
            (o[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().replacingOccurrences(of: " ", with: "_")
        }
        var reply = Reply()
        reply.heard = word("heard").flatMap(Heard.init(rawValue:))
        reply.at = word("at").flatMap(Target.init(rawValue:))
        reply.face = word("face").flatMap { faces.contains($0) ? $0 : nil }
        if let said = o["say"] as? String {
            let line = LiveLines.plain(said).trimmingCharacters(in: CharacterSet(charactersIn: " \"`\t\n"))
            if NoteRules.signIsValid(line) { reply.say = line }
        }
        reply.note = (o["note"] as? String).flatMap(Card.note)
        return reply
    }

    /// The feelings' word for a reading, by who the words were for: words
    /// to an agent are never kind or rude to Boop, only how you sound.
    public static func happening(_ heard: Heard, at: Target?) -> Feelings.Happening? {
        switch (heard, at ?? .boop) {
        case (.rude, .agent), (.rude, .nobody): .frustrated
        case (.kind, .agent), (.kind, .nobody), (.sorry, .agent), (.sorry, .nobody): nil
        default: heard.happening
        }
    }
}

extension MindPage {
    /// Why an event wakes the mind, in the words its wake says, and whether
    /// it's asked what your words meant; nil for an event that isn't worth
    /// words. The table is the whole strategy: the rules react to
    /// everything, and the mind is woken only where a line could matter.
    ///
    /// | The event | The mind is told |
    /// | --- | --- |
    /// | you talk to Boop | to answer you, and to read what you meant |
    /// | a prompt that sounds fed up, or says Boop's name | that, and to read what you meant |
    /// | you show up, or come back | that you're here |
    /// | a turn failed, or an agent gave up | that |
    /// | a long turn done, or checks passing again | that |
    /// | a stroke, a hold, a pick-up, a shake, pokes on end | your hand |
    /// | an idle check-in, a few times an hour | that it's quiet |
    ///
    /// A plain prompt, a short turn, a tool call and a single poke wake
    /// nothing: their rows go with the next wake.
    public static func moment(_ e: Event, facts: [String: JSONValue], name: String) -> (moment: String, words: Bool)? {
        if e.type == .said { return ("the person just said this to \(name)", true) }
        if e.type == .checkIn { return MomentOutput.isWorkingCheckIn(e) ? nil : ("a quiet moment, and \(name) has a thought", false) }
        let slot = RulesBrain.read(e, facts: facts).slot
        if facts[TranscriptView.firstTodayFact] != nil, slot == .back || slot == .backDays || slot == .backMissingYou {
            return ("the person shows up for the first time today", false)
        }
        switch slot {
        case .promptFrustrated: return ("the person sounds fed up in what they typed to an agent", true)
        case .promptNamed: return ("the person said \(name)'s name in what they typed to an agent", true)
        case .back, .backMissingYou: return ("the person is back from a break", false)
        case .backDays: return ("the person is back after days away", false)
        case .failed, .failedVeryLong: return ("an agent's turn just failed", false)
        case .gaveUp: return ("an agent just gave up and said it is stuck", false)
        case .doneLong, .doneVeryLong: return ("a long piece of work just finished", false)
        case .checkFixed: return ("an agent's tests pass again after failing", false)
        case .stroke, .hold: return ("the person is stroking \(name)", false)
        case .pickup: return ("the person just picked \(name) up", false)
        case .shake: return ("the person is shaking \(name)", false)
        case .pokesMany: return ("the person keeps poking \(name)", false)
        default: return nil
        }
    }

    /// How Boop feels, in a wake's line: the mood on the screen, then the
    /// feelings that stand out.
    public static func heart(mood: String, level: Int, feelings: Feelings.State?, name: String) -> String {
        var line = "\(name) is \(mood)" + (level > 1 ? ", level \(level)" : "")
        if let feelings {
            let strong = Feelings.Feeling.allCases.map { ($0, feelings[$0]) }.filter { $0.1 >= 0.35 }.sorted { $0.1 > $1.1 }.prefix(3)
            if !strong.isEmpty { line += "; feels " + strong.map { "\($0.0.rawValue) \(String(format: "%.1f", $0.1))" }.joined(separator: ", ") }
        }
        return line + "."
    }
}
