import Foundation
import MellowHarness

/// What the writer is asked at a moment, and what it may answer. The page it
/// reads is `PageBuilder`'s, by `steering/writer/page-template.md`; asking
/// and the effects are the runtime's (`LineWriter`, `Runtime+BuddySetup`).
///
/// The writer is a writer and a reader, never the brain: the rules still
/// decide the mood, the face and when Boop may speak. The writer writes the
/// line Boop says at a moment worth words, and reads what your words meant
/// as one of a few tags (`Heard`).
public enum WriterAnswer {
    /// What your words meant, the writer's reading: the rules read your
    /// words by key words alone, and this corrects them.
    public enum Heard: String, Codable, CaseIterable, Sendable {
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
    public enum Target: String, Codable, CaseIterable, Sendable {
        case boop, agent, nobody
    }

    /// The faces a line may be said in: the pack's, as the rules pick them.
    public static let faces = ["calm", "pleased", "happy", "excited", "proud", "smug", "amused", "affectionate", "mischievous",
                               "curious", "determined", "surprised", "annoyed", "grumpy", "angry", "sad", "wounded", "lonely", "forlorn"]

    /// A line said out loud has no sign to fit. The writer is asked to keep
    /// it to one thought and a twist, `spoken` characters at most; code cuts one
    /// past `spokenMost`, so a bad answer never has Boop talk for a minute.
    public static let spoken = 70, spokenMost = 240

    /// Whether `line` may be said: a letter in it, at most `most`
    /// characters, no control character and no secret. Said out loud it
    /// may hold any letters (a project named in Chinese); shown, it must be
    /// what a sign draws (`NoteRules.printable`). What it may talk about is
    /// the person's choice, so nothing is held back by topic.
    static func mayBeSaid(_ line: String, most: Int, aloud: Bool = false) -> Bool {
        !line.isEmpty && line.count <= most && line.contains(where: \.isLetter)
            && (aloud ? !line.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) } : NoteRules.printable(line))
            && !NoteRules.hasSecret(line)
    }

    /// A speech cut to `most`: its first sentences whole, when they fill a
    /// third of it or more; else whole words and three dots, with no comma or
    /// little word ("a", "the", "on") left hanging before them. Only one
    /// long word is ever cut inside.
    static func short(_ line: String, most: Int) -> String {
        guard line.count > most else { return line }
        let head = line.prefix(most)
        if let end = head.lastIndex(where: { ".!?".contains($0) }), head.distance(from: head.startIndex, to: end) >= most / 3,
           line[line.index(after: end)...].first?.isWhitespace != false { return String(head[...end]) }
        let room = line.prefix(most - 3)
        var words = room.split(separator: " ").map(String.init)
        if words.count > 1, line[room.endIndex] != " " { words.removeLast() }
        while words.count > 1, let last = words.last?.trimmingCharacters(in: .punctuationCharacters).lowercased(),
              last.count < 2 || hanging.contains(last) { words.removeLast() }
        return words.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " ,;:-")) + "..."
    }

    /// `line` as the sign can show it: whole when it fits; else its last
    /// sentences, as many as fit, since the joke comes last and the screen
    /// names the thread already; else its first ones. Never a part of a
    /// sentence, and never without the one that says what isn't done:
    /// "dark mode SHIPPED. invoice PDF still white-on-white" is no plain win.
    /// Nil where nothing of it may stand alone, or a sign can't draw it: a
    /// recording says it then.
    ///
    /// | The line | The sign |
    /// | --- | --- |
    /// | one zip with everyone's notes. the customer is SAFE | the customer is SAFE |
    /// | claude lost the seating chart to a test. three times | claude lost the seating chart to a test. |
    /// | all the invoices went out this morning. but not the one for Lisbon | none |
    static func fitted(_ line: String) -> String? {
        let fits = { (s: String) in mayBeSaid(s, most: NoteRules.signMax) && Asides.fits(s) }
        if fits(line) { return line }
        let said = sentenceEnd.split(line)
        let part = { (kept: ArraySlice<String>, rest: ArraySlice<String>) -> String? in
            let own = kept.joined(separator: " "), left = rest.joined(separator: " ")
            guard own.split(separator: " ").count > 2, !leaning.matches(own), !undone.matches(left) || undone.matches(own) else { return nil }
            return fits(own) ? own : nil
        }
        return (1..<max(1, said.count)).lazy.compactMap { part(said[$0...], said[..<$0]) }.first
            ?? (1..<max(1, said.count)).reversed().lazy.compactMap { part(said[..<$0], said[$0...]) }.first
    }

    private static let sentenceEnd = Pattern(#"(?<=[.!?])\s+"#)
    /// A sentence that leans on the one before it.
    private static let leaning = Pattern(#"^(?:but|and|or|so|which|because|except|then|than)\b"#)
    /// Words that say something isn't done, or isn't so.
    private static let undone = Pattern(#"\b(?:not|never|no|none|nobody|nothing|still|yet|except|almost|half|\w+n't)\b"#)

    /// Little words a cut line never ends on.
    static let hanging: Set<String> = ["an", "the", "and", "or", "but", "to", "of", "with", "for", "my", "your",
                                       "on", "in", "at", "by", "from", "into", "is", "are", "so"]

    /// The writer's standing instructions (`steering/writer/instructions.md`),
    /// with the chosen soul's VOICE and EXAMPLES in them.
    public static func instructions(_ text: String, name: String, voice: String = "", examples: String = "") -> String {
        text.replacingOccurrences(of: "{soul}", with: voice).replacingOccurrences(of: "{examples}", with: examples)
            .replacingOccurrences(of: "{name}", with: name)
            .replacingOccurrences(of: "{max}", with: "\(LiveLines.asked)")
            .replacingOccurrences(of: "{faces}", with: faces.joined(separator: ", "))
            .replacingOccurrences(of: "{heard}", with: Heard.allCases.map(\.rawValue).joined(separator: ", "))
    }

    /// What the soul calls the person (`Soul.calls`), and whether this line
    /// may: `rests` while one of the last few did, since a model told
    /// "now and then" says it every time.
    static func called(_ title: String, name: String, rests: Bool = false) -> String {
        rests ? "\(name) just called the person \"\(title)\": this line calls them nothing."
            : "\(name) calls the person \"\(title)\" now and then: this line may, unless it's about sad news."
    }

    /// The line asked for, as the page says it (`PageFields.Wish`).
    /// - `why`: why Boop wants it, in a few words.
    /// - `kind`: the purpose and the length decided on, where they were.
    /// - `words`: whether your words are to be read too (`Heard`).
    /// - `maySpeak`: false when the rules keep Boop quiet now.
    /// - `aloud`: whether a line is said out loud now, so it may run long.
    /// - `recorded`: said out loud by a recorded take (`NearestRecording`), not
    ///   in live speech: the one line of steering the recorded voice has,
    ///   with the whole line on the sign. The question and its answer are
    ///   the same.
    /// - `takes`: the recordings it may pick from (`NearestRecording.offer`).
    public static func wish(_ why: String, kind: (purpose: Purpose, length: Length)? = nil, words: Bool, maySpeak: Bool, aloud: Bool = false,
                            recorded: Bool = false, takes: [String] = []) -> PageFields.Wish {
        PageFields.Wish(
            why: why, kind: maySpeak ? kind.map { "\($0.purpose.rawValue), \($0.length.what.lowercased())" } : nil,
            goesOut: !maySpeak ? "May speak: no, so say is empty."
                : aloud && recorded ? Self.recorded + takes.map { " \"\($0)\"" }.joined()
                : aloud ? "May speak: yes, out loud. Two short sentences at most, \(spoken) characters in all."
                : "May speak: yes, on the sign only, not out loud. say is about six words, at most \(LiveLines.asked) characters, no sign.",
            answer: (words ? "HEARD? AT? " : "") + (maySpeak && aloud && recorded ? "SIGN, 7 words at most? " : "") + "SAY? FACE?")
    }

    /// What a wish says where a recorded take says the line. The sign is
    /// written first (`answer` too): with the recording picked first, the
    /// line only said that stock phrase again.
    static let recorded = "May speak: yes, in a recorded voice. sign is your line, whole, for the person to read, and written first: "
        + "7 words at most (\(LiveLines.asked) characters). say is heard with it: one of these recordings word for word, if it would fit "
        + "right after your sign and has none of its words. "
        + "Often none does, and a wrong one spoils the line: one that thanks, laughs, pities or agrees is right only when your sign does that too. "
        + "With none, say is \"\", and a little sound goes with it."

    /// The writer's answer to a wake, checked: anything it may not say is dropped.
    public struct Reply: Equatable, Sendable {
        public var heard: Heard?
        public var at: Target?
        /// The line, or nil for none: one that may be said out loud
        /// (`mayBeSaid`); shown only, the runtime asks for a drawable one.
        public var say: String?
        /// The line as the sign shows it (`fitted`): the writer's own short
        /// form, else what stands alone of the line, else nil, for a line
        /// said with no sign.
        public var sign: String?
        public var face: String?
        /// Something worth keeping for the next dream, or nil: one line
        /// that may be kept (`Card.note`).
        public var note: String?

        public init() {}
    }

    /// The first JSON object in `text`, whatever is written around it.
    static func object(in text: String) -> [String: Any]? {
        for open in text.indices where text[open] == "{" {
            for close in text[open...].indices.reversed() where text[close] == "}" {
                if let o = (try? JSONSerialization.jsonObject(with: Data(text[open...close].utf8))) as? [String: Any] { return o }
            }
        }
        return nil
    }

    /// Reads the reply's JSON object, wherever it sits in the text. Nil
    /// for no object at all; a field that isn't one of its choices is nil,
    /// and a line too long is cut.
    public static func parse(_ text: String) -> Reply? {
        guard let o = object(in: String(text.prefix(4000))) else { return nil }
        func word(_ key: String) -> String? {
            (o[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().replacingOccurrences(of: " ", with: "_")
        }
        var reply = Reply()
        reply.heard = word("heard").flatMap(Heard.init(rawValue:))
        reply.at = word("at").flatMap(Target.init(rawValue:))
        reply.face = word("face").flatMap { faces.contains($0) ? $0 : nil }
        // A line put on the sign alone, with say left empty, is still the line.
        let said = (o["say"] as? String).map(clean) ?? ""
        if let given = said.isEmpty ? o["sign"] as? String : said {
            let line = short(clean(given), most: spokenMost)
            if mayBeSaid(line, most: spokenMost, aloud: true) {
                reply.say = line
                let sign = (o["sign"] as? String).map(clean) ?? ""
                reply.sign = fitted(sign) ?? fitted(line)
            }
        }
        reply.note = (o["note"] as? String).flatMap(Card.note)
        return reply
    }

    /// A line as the model gave it, made plain: no curly quotes or dashes,
    /// no quotes or space around it, and none inside it.
    static func clean(_ text: String) -> String {
        LiveLines.plain(text).replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\"", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: " `\t"))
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

extension WriterAnswer {
    /// Your hand on Boop: the slots that wake the writer for it, which the
    /// speaking head spaces out (`Feelings.Speaking`).
    public static let touches: Set<RulesDecision.Slot> = [.stroke, .ruffle, .hold, .pickup, .shake, .pokesMany]

    /// A turn this long is worth a word when it finishes, or fails; a
    /// shorter one is routine, and with several agents at work it happens
    /// all day.
    public static let longTurnMs: Int64 = 10 * 60_000

    /// Why an event wakes the writer, in the words its wake says, and whether
    /// it's asked what your words meant; nil for an event that isn't worth
    /// words. The table is the whole strategy: the rules react to
    /// everything, and the writer is woken only at what is important or
    /// unusual, never at the routine.
    ///
    /// | The event | The writer is told |
    /// | --- | --- |
    /// | you talk to Boop | to answer you, and to read what you meant |
    /// | a prompt that sounds fed up, or says Boop's name | that, and to read what you meant |
    /// | you show up for the first time today | that, and that a hello is always due |
    /// | you come back from a break, or after days away | that; from a break, that most get silence |
    /// | a turn of `longTurnMs` or more done | that, with its minutes |
    /// | a long turn done (`longTier`), its last message saying part of it isn't working, or that it couldn't | that, and to say which part |
    /// | a turn of a minute or more done after checks failed twice or more on the way (not the echo of a fix Boop just cheered) | that |
    /// | a turn of `longTurnMs` or more done just after a fix Boop cheered, when it is a big win | that, and to tell only what the fix didn't |
    /// | a thread's `Asides.failsWorthWords`th failed turn in a row or later (`TranscriptView.failsInARowFact`) | that, and which in a row |
    /// | a failed turn of `longTurnMs` or more | that, with its minutes |
    /// | a failed turn whose agent says it gave up | that |
    /// | a check failing the `Asides.failsWorthWords`th time in a row, or passing again after two failures or more | that |
    /// | a push going out | that |
    /// | a stroke, a hold, a pick-up, a shake, pokes on end | your hand |
    /// | an idle check-in, a few times an hour | that it's quiet, and a musing is welcome |
    ///
    /// A plain prompt, a turn done in under `longTurnMs` with no two failed
    /// checks, a fix after one failure, a first or second failure in a row of any length under
    /// `longTurnMs`, a tool call and a single poke wake nothing here: their
    /// rows go with the next wake. In one voice, where the rules would have
    /// voiced one of them, it wakes the writer as `voiced` says, the routine
    /// ones only as often as the routine rule lets them speak. A turn done
    /// is told as finished, never as worked: only its last words, in its
    /// rows (`TurnDigest`), say how it came out. A request
    /// that needs you wakes nothing here: its alert is the rules', and in
    /// one voice only its reminders' words are the writer's (`reminder`).
    public static func moment(_ e: Event, facts: [String: JSONValue], name: String) -> (moment: String, words: Bool)? {
        if e.type == .said { return ("the person just said this to \(name). " + pet, true) }
        if e.type == .checkIn {
            return MomentOutput.isWorkingCheckIn(e) ? nil
                : ("a quiet moment. " + musing(name), false)
        }
        if e.type == .act, e.specificType == "push", e["passed"]?.bool == true { return ("a push just went out. " + sent, false) }
        let slot = RulesDecision.reading(e, facts: facts).slot
        if facts[TranscriptView.firstTodayFact] != nil, slot == .back || slot == .backDays || slot == .backMissingYou {
            return ("the person shows up for the first time today. Always a line", false)
        }
        let ms = facts["length_ms"]?.int ?? 0, minutes = Int(ms / 60_000), hard = MomentRule.hardWon(facts)
        let fails = Int(facts[TranscriptView.failsInARowFact]?.int ?? 0)
        if MomentRule.partly(facts), Moment.tier(lengthMs: ms) >= longTier {
            return ("a turn of \(minutes) minutes just finished, but \(MomentRule.says(facts) == .stuck ? "it seems it couldn't get there" : MomentRule.doneOverRed(facts) ? "a check is still red" : "part of it isn't working"). " + partly, false)
        }
        let nth = { (n: Int) in n == 2 ? "2nd" : n == 3 ? "3rd" : "\(n)th" }
        switch slot {
        case .promptFrustrated: return ("the person sounds fed up in what they typed to an agent. " + overheard, true)
        case .promptNamed: return ("the person said \(name)'s name in what they typed to an agent. " + overheard, true)
        case .back, .backMissingYou: return ("the person is back from a break. Most breaks get silence: speak only if something new happened while they were away", false)
        case .backDays: return ("the person is back after days away", false)
        case .failed, .failedVeryLong:
            if fails >= Asides.failsWorthWords { return ("an agent's turn failed, the \(nth(fails)) in a row on this thread. " + again(name), false) }
            return ms >= longTurnMs ? ("an agent's turn failed after \(minutes) minutes of work", false) : nil
        case .gaveUp: return ("an agent just gave up and said it is stuck", false)
        case .doneLong, .doneVeryLong:
            // Just after its fix, which had its line, only a big win is worth another, and not the same.
            if facts["reacted_to_fix"]?.bool == true, ms >= longTurnMs || hard {
                return MomentRule.bigWin(facts) ? ("a turn of \(minutes) minutes just finished, right after the fix \(name) spoke of. Not a word of the checks again. " + made(name), false) : nil
            }
            if ms >= longTurnMs { return ("a turn of \(minutes) minutes just finished. " + made(name), false) }
            return hard ? ("a turn just finished, after failed checks on the way. " + made(name), false) : nil
        case .checkFailing:
            let n = Int(facts["failed_before"]?.int ?? 0) + 1
            // The next ones are the everyday, as in Standard: a word now and then (`LineRoom`).
            return n == Asides.failsWorthWords ? ("an agent's check failed, the \(nth(n)) time in a row. " + again(name), false) : nil
        case .checkFixed where facts["failed_before"]?.int ?? 0 >= MomentRule.hardFrom: return ("an agent's check passes again after failing. " + made(name), false)
        default: return touches.contains(slot) ? Touch.told(e, facts: facts, name: name).map { ($0 + ". " + reflex, false) } : nil
        }
    }

    /// What the day's first hello is about: with only that you are back to
    /// tell, the writer read out the day and the hour. `about`: the one thing
    /// there is to bring up (`Runtime.writerNews`), nil for none.
    static func hello(about: String?, name: String) -> String {
        (about.map { "It is only about this, a question or a tease, and of what is past it asks how it went: \($0.hasSuffix(".") ? String($0.dropLast()) : $0)" }
            ?? "It is only about one odd little thing \(name) did or found while alone, told as news")
            + ". No greeting in the sign, no day or hour, nothing of being back, waiting or missing"
    }

    /// A finish that isn't all there is worth words from this tier on
    /// (`Moment.tier`: 5 minutes): what is left is news you'd act on.
    static let longTier = 2
    /// What its wake says of the line.
    static let partly = "Say only what still doesn't work, not what does: no cheer"

    /// What a win's wake says of the line: with nothing to joke about, the
    /// writer fell back on one stock phrase for all of them.
    static func made(_ name: String) -> String {
        "Play with what got made: what it does now, who gets to use it, or what \(name) would do with it"
    }
    /// The same for a push, whose work was told as it was made.
    static let sent = "The work was called done already: play with where the thing goes now, or who gets it"

    /// What a wake at a quiet moment says of the line.
    public static func musing(_ name: String) -> String {
        "\(name) may say one small odd thought that starts from something today has, or nothing at all. "
            + "If it just looked round or peeked, the line is what it found, not that it looked"
    }

    /// A quiet moment with something to bring up (`IdleBeat`): what Boop
    /// noticed or remembers is the moment, so the line is about that.
    public static func bringsUp(_ context: String) -> String {
        "a quiet moment. \(context.hasSuffix(".") ? String(context.dropLast()) : context). One short line of what it is about, or nothing: how long it has been quiet is no news"
    }

    /// Why the writer is woken at a reminder of a request that waits on you,
    /// in one voice (`Core.Reminder`): who waits, where, what for, how
    /// long, and which reminder this is, so no two say the same words; each
    /// is as short and patient as the first. An alert always gets a line:
    /// the rules play a recorded one if none comes in time.
    public static func reminder(_ r: Core.Reminder) -> String {
        let what = switch r.kind {
        case .approve: "for the person's OK"
        case .question: "for the person to answer its question"
        case .plan: "for the person to read its plan"
        }
        let waited = r.waitedMs < 10_000 ? "just started waiting" : "has waited \(span(r.waitedMs))"
        let who = r.thread.isEmpty || r.thread == r.agent ? r.agent : "\(r.agent) on \(r.thread)"
        if r.patient { return "\(who) \(waited) \(what). " + checkIn }
        return "\(who) \(waited) \(what). Reminder \(r.nth) of \(Core.Nudges.maxRounds). " + alert
    }

    /// A wait, as a wake says it.
    private static func span(_ ms: Int64) -> String { ms < 90_000 ? "\(ms / 1000) seconds" : "\(ms / 60_000) minutes" }

    /// What the Mac window's check-in's wake says of the line.
    public static let checkIn = "A patient check-in: one short, gentle line that leaves the person time, never pressing"

    /// What a reminder's wake says of the line.
    public static let alert = "An alert: always say a short line that says who waits and where, patient and never pressing; a later reminder in new words"

    /// What a wake says when Boop holds up its palm for a high five, in
    /// one voice: the ask is said, not only shown.
    public static func highFiveAsk(name: String) -> String {
        "\(name) holds up a palm for a high five: ask for it out loud, short, with what it is for"
    }

    /// Why the writer is woken as a high five Boop asked for ends, in one
    /// voice: your hand met it (`answered`, `late`), or it went by
    /// (`missed`). Nil for an end that wakes nothing (`cut`).
    public static func highFive(_ end: Moment.Invite.End, name: String) -> String? {
        switch end {
        case .answered, .late: "the person just gave \(name) the high five it asked for. The payoff: a short happy word or line"
        case .missed: "the person left \(name)'s high five hanging. A small line or silence, your choice"
        case .cut: nil
        }
    }

    /// Why the writer is woken at a noticing (`NoticingRules`), in one voice:
    /// what Boop noticed of your day, as its narration says it
    /// (`NoticingRules.Noticing.what`), made of the report's facts alone: a
    /// category, a count, a length, a temperature; never an app, a title
    /// or a word of a message. Small talk is routine.
    public static func noticed(_ n: NoticingRules.Noticing, name: String) -> String {
        let what = n.what.hasSuffix(".") ? String(n.what.dropLast()) : n.what
        return "\(name) noticed something of the person's day: \(what). " + (n.small ? smallTalk : noticing)
    }

    /// What a wake for a noticing says of the line: news, or small talk,
    /// which is routine.
    public static let noticing = "Something noticed: a short line or silence, never a report, and nothing past what NOW says"
    public static let smallTalk = "Something noticed, small talk: usually silence, at most a few words, and nothing past what NOW says"

    /// Why the writer is woken as your alert's card shows on the Mac, in one
    /// voice: what it is about, from its facts alone (`Signal.Alert`):
    /// its kind, the minutes until it, how many it's about. The card holds
    /// the rest, which the writer never sees. It always gets a line: with
    /// none, the card's recorded take plays (`Runtime.writerAlertLate`).
    /// Nil for a report that is no alert.
    /// `carded`: a card on the Mac shows it; else Boop's own body tells of
    /// it, and there is no card.
    public static func yourAlert(_ r: Signal.Report, name: String, carded: Bool = true) -> String? {
        guard let what = Signal.Alert.what(r) else { return nil }
        guard carded else {
            return "the person's own notice, which \(name) tells them of now: \(what). Their own notice: always a short line "
                + "that says what it is; \(name) knows no more of it than that"
        }
        return "the person's own notice just showed on the Mac: \(what). Their own notice: always a short line; "
            + "its card has the rest, which \(name) doesn't know"
    }

    /// Why the writer is woken while the front agent works, in one voice: whose
    /// work it is and its kind (`Core.CrewWork`), never how it goes.
    public static func work(_ kind: String, agent: String, thread: String) -> String {
        let who = thread.isEmpty || thread == agent ? agent : "\(agent) on \(thread)"
        return "\(who), the agent on the screen, is \(kind) now. " + workTalk
    }

    /// What a wake for a failure in a row says of the line. Asked only for
    /// who and what, the writer read out the count.
    static func again(_ name: String) -> String {
        "Say who and on what, with a jab only \(name) would make, one that fits that work and no other: the count alone is no line. Never why"
    }

    /// What a wake for a work line says of the line.
    public static let workTalk = "Work talk: a few words of company about that work, or silence; never a report, and never how far along or how well it goes"

    /// What a wake for a touch says of the line: a reflex, as a pet
    /// answers a hand.
    public static let reflex = "A reflex: a sound or a few words at most, about this touch: no dare and no threat about the next"
    /// What a wake for a routine moment says of the line.
    public static let routine = "Routine: most get silence, at most a few words, never a report"
    /// What a wake for a win Boop cheers at says of the line: a strong
    /// lean, not a law. The writer may still say nothing.
    public static let cheer = "A cheer: give it a voice. Say something with feeling, almost every time, never a report"

    /// What a wake for your words adds: Boop does no assistant's work.
    static let pet = "It is a pet: no answers to trivia, no advice, no work done for them; asked for a joke, tell it at once, answer and all. "
        + "Take one thing in their words somewhere of its own, and never open with their word"

    /// What a wake for your question of what is going on adds: the fact the
    /// status card would hold up (`StatusReply`).
    static func status(_ fact: String) -> String {
        "They ask what is going on. The fact: \"\(fact)\". Your line says it, with its number if it has one, in your own way; one thing only"
    }

    /// What a wake for your answer to an agent says of the line. Told what
    /// the agent does now, the writer said it back, true or not.
    public static let thanks = "That is over. A few words to the person alone: a thanks, or a tease about how fast or slow they were; or nothing. Not a word about the agent, its work or what comes next"

    /// What a wake for your words to an agent adds: Boop overheard them.
    static let overheard = "What they asked is between the two of them: never ask about it, answer it or say it back"

    /// What a wake adds when your hand or your words helped a low mood
    /// (`MoodOutput.eased`): that it isn't over yet, or that it is.
    static func eased(_ step: MoodOutput.Eased, name: String) -> String {
        step.left == 0 ? "That made it up: \(name) isn't \(step.mood) any more"
            : "That helped a little, and \(name) is still \(step.mood). It may let on that it isn't over"
                + (step.first ? ", or that " + (step.cue == .sorry ? "a pat" : "a sorry") + " would help" : "")
    }

    /// What a wake adds at a run of pokes or shakes: whether Boop only plays
    /// at being hurt (`MomentRule.playActs`) or means it.
    static func run(_ e: Event, facts: [String: JSONValue], mood: String, name: String) -> String? {
        if MomentRule.playActs(e, facts: facts, mood: mood) { return "\(name) only plays at being hurt: it is a game to it" }
        guard let touch = Touch(e), touch == .poke || touch == .shake, (facts["in_a_row"]?.int ?? 1) >= MomentRule.fedUpFrom else { return nil }
        return "\(name) means it: it has had enough"
    }

    /// Why the writer is woken at a moment the rules would have voiced, in
    /// one voice (`Runtime.oneVoice`), where `moment` wakes nothing: what
    /// happened, in a few words, then how the line goes. A touch is a
    /// `reflex`; a win it cheers at asks for words (`cheer`); a `routine`
    /// moment says so, as the everyday mostly gets silence.
    public static func voiced(_ e: Event, facts: [String: JSONValue], name: String, routine: Bool) -> String {
        let what: String
        var answer = false
        if let done = Touch.told(e, facts: facts, name: name) { return done + ". " + reflex }
        let answered = "the person just answered an agent that was waiting on them"
            + (facts[TranscriptView.waitedFact]?.int.map { ", after " + span($0) } ?? "")
        switch e.type {
        case .lock?: what = e.phase == .start ? "the person is locking the screen to leave" : "the person is back at the screen"
        case .world?: what = "another buddy in the world reached out to \(name)"
        case .checkIn?: what = "agents are at work and it is quiet. \(name) may muse or bring something up, or say nothing"
        case .prompt?:
            what = "the person just asked an agent for something" + (RulesDecision.read(e, facts: facts).slot == .promptPolite ? ", and asked nicely" : "")
                + ". " + overheard
        case .needsYou? where RulesDecision.read(e, facts: facts).slot == .quick || facts["quick"] != nil:
            what = answered
            answer = true
        default:
            switch RulesDecision.read(e, facts: facts).slot {
            case .doneVeryShort, .doneShort, .doneLong, .doneVeryLong: what = "an agent's turn just finished"
            case .failed, .failedVeryLong: what = "an agent's turn failed"
            case .gaveUp: what = "an agent just gave up and said it is stuck"
            case .checkFailed, .checkFailing: what = MomentOutput.pushFailed(e) ? "an agent's push failed" : "an agent's check failed"
            case .checkFixed: what = "an agent's check passes again after failing"
            case .quick:
                what = answered
                answer = true
            case .back, .backDays, .backMissingYou: what = "the person is back"
            default: what = "\(name) just reacted to the last row"
            }
        }
        if answer { return what + ". " + Self.thanks }
        if MomentRule.cheers(e, facts: facts) { return what + ". " + Self.cheer + ". " + made(name) }
        return routine ? what + ". " + Self.routine : what
    }

    /// What a wake says of a moment that isn't the front agent's: whose it
    /// is, so a line never credits the agent on the screen with it.
    public static func another(agent: String, thread: String) -> String {
        "This is \(agent) on \(thread), not the agent on the screen now, so name it"
    }
}
