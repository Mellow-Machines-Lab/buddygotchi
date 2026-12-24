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
    public static let faces = ["calm", "pleased", "happy", "excited", "proud", "amused", "affectionate", "mischievous",
                               "curious", "determined", "surprised", "annoyed", "grumpy", "angry", "sad", "wounded", "lonely", "forlorn"]

    /// A line said out loud has no sign to fit. The mind is asked to keep
    /// it to one thought and a twist, `spoken` characters at most; code refuses one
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

    /// `line` for the sign: whole when it fits; else its first sentences
    /// whole, when they fill a third of the sign or more; else whole words
    /// and three dots, with no comma or little word ("a", "the", "on")
    /// left hanging before them. Only one long word is ever cut inside.
    public static func short(_ line: String) -> String {
        let most = NoteRules.signMax
        guard line.count > most else { return line }
        let head = line.prefix(most)
        if let end = head.lastIndex(where: { ".!?".contains($0) }), head.distance(from: head.startIndex, to: end) >= most / 3,
           line[line.index(after: end)...].first?.isWhitespace != false {
            return String(head[...end])
        }
        let room = line.prefix(most - 3)
        var words = room.split(separator: " ").map(String.init)
        if words.count > 1, line[room.endIndex] != " " { words.removeLast() }
        while words.count > 1, let last = words.last?.trimmingCharacters(in: .punctuationCharacters).lowercased(),
              last.count < 2 || hanging.contains(last) { words.removeLast() }
        return words.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " ,;:-")) + "..."
    }

    /// Little words a cut line never ends on.
    static let hanging: Set<String> = ["an", "the", "and", "or", "but", "to", "of", "with", "for", "my", "your",
                                       "on", "in", "at", "by", "from", "into", "is", "are", "so"]

    /// The page that opens the day's session: who Boop is, from the
    /// pack's steering (`mind.md` with the chosen soul's VOICE and
    /// EXAMPLES in it, then its PERSONALITY), what it remembers, and the
    /// last days as counts. A new soul is a new session from this page.
    /// `title`: what the soul calls the person now and then (`Soul.calls`);
    /// nil for none.
    public static func seed(name: String, mind: String, voice: String = "", examples: String = "", personality: String, notes: [String],
                            lately: [String], moods: [String] = [], today: String? = nil,
                            title: String? = nil) -> String {
        var page = [mind.replacingOccurrences(of: "{soul}", with: voice).replacingOccurrences(of: "{examples}", with: examples)
            .replacingOccurrences(of: "{name}", with: name)
            .replacingOccurrences(of: "{max}", with: "\(LiveLines.asked)")
            .replacingOccurrences(of: "{faces}", with: faces.joined(separator: ", "))
            .replacingOccurrences(of: "{heard}", with: Heard.allCases.map(\.rawValue).joined(separator: ", ")),
            "", personality]
        if let today { page.insert(contentsOf: ["", "TODAY: \(today)"], at: 1) }
        if let title { page += ["", called(title, name: name)] }
        if !notes.isEmpty { page += ["", "KNOWS"] + notes.map { "- " + $0 } }
        if !lately.isEmpty { page += ["", "LATELY"] + lately.map { "- " + $0 } }
        if !moods.isEmpty { page += ["", "MOOD, the last days"] + moods.map { "- " + $0 } }
        return page.joined(separator: "\n")
    }

    /// What the soul calls the person, for the mind's page.
    static func called(_ title: String, name: String) -> String {
        "CALLS THEM: \(name) calls the person \"\(title)\" now and then, in about one line in three, never twice running. "
            + "Never in a line about sad news."
    }

    /// One wake: what happened since the last one, a row each, then how
    /// Boop feels now and what is asked.
    /// - `rows`: the transcript's own lines, oldest first.
    /// - `skipped`: how many older rows were left out.
    /// - `mood`: the mood's own steering (`Steering.mood`), when the
    ///   session hasn't been told of it yet; else "".
    /// - `heart`: the mood and feelings now, in a line.
    /// - `moment`: why Boop was woken, in a few words.
    /// - `words`: your words to Boop, when the wake is for them.
    /// - `maySpeak`: false when the rules keep Boop quiet now.
    /// - `aloud`: whether a line is said out loud now, so it may run long.
    /// - `recorded`: said out loud by a recorded take (`TakeLadder`), not
    ///   in live speech: the one line of steering the recorded voice has,
    ///   for a short, plain reaction a take can say, with the detail on
    ///   the sign. The question and its answer are the same.
    public static func wake(rows: [String], skipped: Int = 0, mood: String = "", heart: String, moment: String, words: Bool, maySpeak: Bool,
                            aloud: Bool = false, recorded: Bool = false) -> String {
        var out: [String] = []
        if skipped > 0 { out.append("(\(skipped) earlier rows left out)") }
        out += rows
        if !mood.isEmpty { out += ["", mood] }
        out.append("")
        out.append("NOW: \(moment). \(heart)")
        out.append(!maySpeak ? "May speak: no, so say is empty."
            : aloud && recorded ? Self.recorded
            : aloud ? "May speak: yes, out loud. Two short sentences at most, \(spoken) characters in all."
            : "May speak: yes, on the sign only, not out loud. say is about six words, at most \(LiveLines.asked) characters, no sign.")
        out.append(words ? "HEARD? AT? SAY? FACE?" : "SAY? FACE?")
        return out.joined(separator: "\n")
    }

    /// What a wake says where a recorded take says the line.
    static let recorded = "May speak: yes, out loud, in a recorded voice. say is one short, plain reaction, a few words, the way a pet "
        + "blurts it (\"yes! finally\", \"oh no, not again\", \"hey, stop that\"): no names, no numbers. "
        + "sign is your own line with the detail, at most \(LiveLines.asked) characters."

    /// The mind's answer to a wake, checked: anything it may not say is dropped.
    public struct Reply: Equatable, Sendable {
        public var heard: Heard?
        public var at: Target?
        /// The line, or nil for none: one that may be said out loud
        /// (`mayBeSaid`); shown only, the runtime asks for a drawable one.
        public var say: String?
        /// The line as the sign shows it: the mind's own short form if a
        /// sign draws it, else the line whole or cut (`short`) if a sign
        /// draws that, else nil, for a line said with no sign.
        public var sign: String?
        public var face: String?
        /// Something worth keeping for the next dream, or nil: one line
        /// that may be kept (`Card.note`).
        public var note: String?

        public init() {}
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
        // A line put on the sign alone, with say left empty, is still the line.
        let said = (o["say"] as? String).map(clean) ?? ""
        if let given = said.isEmpty ? o["sign"] as? String : said {
            let line = clean(given)
            if mayBeSaid(line, most: spokenMost, aloud: true) {
                reply.say = line
                let sign = (o["sign"] as? String).map(clean) ?? ""
                reply.sign = [sign, short(line)].first { mayBeSaid($0, most: NoteRules.signMax) }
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

extension MindPage {
    /// Your hand on Boop: the slots that wake the mind for it, which the
    /// speaking head spaces out (`Feelings.Speaking`).
    public static let touches: Set<RulesBrain.Slot> = [.stroke, .hold, .pickup, .shake, .pokesMany]

    /// A turn this long is worth a word when it finishes, or fails; a
    /// shorter one is routine, and with several agents at work it happens
    /// all day.
    public static let longTurnMs: Int64 = 10 * 60_000

    /// Why an event wakes the mind, in the words its wake says, and whether
    /// it's asked what your words meant; nil for an event that isn't worth
    /// words. The table is the whole strategy: the rules react to
    /// everything, and the mind is woken only at what is important or
    /// unusual, never at the routine.
    ///
    /// | The event | The mind is told |
    /// | --- | --- |
    /// | you talk to Boop | to answer you, and to read what you meant |
    /// | a prompt that sounds fed up, or says Boop's name | that, and to read what you meant |
    /// | you show up for the first time today | that, and that a hello is always due |
    /// | you come back from a break, or after days away | that; from a break, that most get silence |
    /// | a turn of `longTurnMs` or more done | that, with its minutes |
    /// | a turn of a minute or more done after failed checks on the way (not the echo of a fix Boop just cheered) | that |
    /// | a thread's `Asides.failsWorthWords`th failed turn in a row or later (`TranscriptView.failsInARowFact`) | that, and which in a row |
    /// | a failed turn of `longTurnMs` or more | that, with its minutes |
    /// | an agent giving up | that |
    /// | a check failing the `Asides.failsWorthWords`th time in a row or later, or passing again | that |
    /// | a push going out | that |
    /// | a stroke, a hold, a pick-up, a shake, pokes on end | your hand |
    /// | an idle check-in, a few times an hour | that it's quiet, and a musing is welcome |
    ///
    /// A plain prompt, a turn done in under `longTurnMs` with no failed
    /// check, a first or second failure in a row of any length under
    /// `longTurnMs`, a tool call and a single poke wake nothing here: their
    /// rows go with the next wake. In one voice, where the rules would have
    /// voiced one of them, it wakes the mind as `voiced` says, the routine
    /// ones only as often as the routine rule lets them speak. A turn done
    /// is told as finished, never as worked: only its last words, in its
    /// rows (`TurnDigest`), say how it came out. A request
    /// that needs you wakes nothing here: its alert is the rules', and in
    /// one voice only its reminders' words are the mind's (`reminder`).
    public static func moment(_ e: Event, facts: [String: JSONValue], name: String) -> (moment: String, words: Bool)? {
        if e.type == .said { return ("the person just said this to \(name). " + pet, true) }
        if e.type == .checkIn {
            return MomentOutput.isWorkingCheckIn(e) ? nil
                : ("a quiet moment. \(name) may muse about the day, the work, the person, or nothing at all", false)
        }
        if e.type == .act, e.specificType == "push", e["passed"]?.bool == true { return ("a push just went out", false) }
        let slot = RulesBrain.read(e, facts: facts).slot
        if facts[TranscriptView.firstTodayFact] != nil, slot == .back || slot == .backDays || slot == .backMissingYou {
            return ("the person shows up for the first time today. Always say hello", false)
        }
        let ms = facts["length_ms"]?.int ?? 0, minutes = Int(ms / 60_000), hard = (facts["checks_failed"]?.int ?? 0) > 0
        let fails = Int(facts[TranscriptView.failsInARowFact]?.int ?? 0)
        let nth = { (n: Int) in n == 2 ? "2nd" : n == 3 ? "3rd" : "\(n)th" }
        switch slot {
        case .promptFrustrated: return ("the person sounds fed up in what they typed to an agent", true)
        case .promptNamed: return ("the person said \(name)'s name in what they typed to an agent", true)
        case .back, .backMissingYou: return ("the person is back from a break. Most breaks get silence: speak only if something new happened while they were away", false)
        case .backDays: return ("the person is back after days away", false)
        case .failed, .failedVeryLong:
            if fails >= Asides.failsWorthWords { return ("an agent's turn failed, the \(nth(fails)) in a row on this thread. Say who and on what, never why", false) }
            return ms >= longTurnMs ? ("an agent's turn failed after \(minutes) minutes of work", false) : nil
        case .gaveUp: return ("an agent just gave up and said it is stuck", false)
        case .doneLong, .doneVeryLong:
            if ms >= longTurnMs { return ("a turn of \(minutes) minutes just finished", false) }
            return hard ? ("a turn just finished, after failed checks on the way", false) : nil
        case .checkFailing:
            let n = Int(facts["failed_before"]?.int ?? 0) + 1
            return n >= Asides.failsWorthWords ? ("an agent's check failed, the \(nth(n)) time in a row", false) : nil
        case .checkFixed: return ("an agent's check passes again after failing", false)
        case .stroke, .hold: return ("the person is stroking \(name). " + reflex, false)
        case .pickup: return ("the person just picked \(name) up. " + reflex, false)
        case .shake: return ("the person is shaking \(name). " + reflex, false)
        case .pokesMany: return ("the person keeps poking \(name). " + reflex, false)
        default: return nil
        }
    }

    /// A quiet moment with something to bring up (`IdleBeat`): what Boop
    /// noticed or remembers is the moment, so the line is about that.
    public static func bringsUp(_ context: String) -> String {
        "a quiet moment. \(context.hasSuffix(".") ? String(context.dropLast()) : context). One short line that brings it up, or nothing"
    }

    /// Why the mind is woken at a reminder of a request that waits on you,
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
        let seconds = r.waitedMs / 1000, minutes = seconds / 60
        let waited = seconds < 10 ? "just started waiting"
            : seconds < 90 ? "has waited \(seconds) seconds" : "has waited \(minutes) minutes"
        let who = r.thread.isEmpty || r.thread == r.agent ? r.agent : "\(r.agent) on \(r.thread)"
        if r.patient { return "\(who) \(waited) \(what). " + checkIn }
        return "\(who) \(waited) \(what). Reminder \(r.nth) of \(Core.Nudges.maxRounds). " + alert
    }

    /// What the Mac window's check-in's wake says of the line.
    public static let checkIn = "A patient check-in: one short, gentle line that leaves the person time, never pressing"

    /// What a reminder's wake says of the line.
    public static let alert = "An alert: always say a short line that says who waits and where, patient and never pressing; a later reminder in new words"

    /// What a wake says when Boop holds up its palm for a high five, in
    /// one voice: the ask is said, not only shown.
    public static func highFiveAsk(name: String) -> String {
        "\(name) holds up a palm for a high five: ask for it out loud, short, with what it is for"
    }

    /// Why the mind is woken as a high five Boop asked for ends, in one
    /// voice: your hand met it (`answered`, `late`), or it went by
    /// (`missed`). Nil for an end that wakes nothing (`cut`).
    public static func highFive(_ end: Moment.Invite.End, name: String) -> String? {
        switch end {
        case .answered, .late: "the person just gave \(name) the high five it asked for. The payoff: a short happy word or line"
        case .missed: "the person left \(name)'s high five hanging. A small line or silence, your choice"
        case .cut: nil
        }
    }

    /// Why the mind is woken at a noticing (`Noticings`), in one voice:
    /// what Boop noticed of your day, as its narration says it
    /// (`Noticings.Noticing.what`), made of the report's facts alone: a
    /// category, a count, a length, a temperature; never an app, a title
    /// or a word of a message. Small talk is routine.
    public static func noticed(_ n: Noticings.Noticing, name: String) -> String {
        let what = n.what.hasSuffix(".") ? String(n.what.dropLast()) : n.what
        return "\(name) noticed something of the person's day: \(what). " + (n.small ? smallTalk : noticing)
    }

    /// What a wake for a noticing says of the line: news, or small talk,
    /// which is routine.
    public static let noticing = "Something noticed: a short line or silence, never a report, and nothing past what NOW says"
    public static let smallTalk = "Something noticed, small talk: usually silence, at most a few words, and nothing past what NOW says"

    /// Why the mind is woken as your alert's card shows on the Mac, in one
    /// voice: what it is about, from its facts alone (`Signal.Alert`):
    /// its kind, the minutes until it, how many it's about. The card holds
    /// the rest, which the mind never sees. It always gets a line: with
    /// none, the card's recorded take plays (`Runtime.mindAlertLate`).
    /// Nil for a report that is no alert.
    public static func yourAlert(_ r: Signal.Report, name: String) -> String? {
        guard r.labels.sort == .alert else { return nil }
        let minutes = r.facts["minutes"]?.int, items = max(1, r.facts["items"]?.int ?? 1)
        let soon = minutes.map { $0 <= 0 ? " starting now" : $0 == 1 ? " in 1 minute" : " in \($0) minutes" } ?? ""
        let what: String = switch r.name == "mail_alert" ? "mail" : r.facts["kind"]?.string ?? "" {
        case "mail": "new mail"
        case "meeting": (items > 1 ? "\(items) meetings" : "a meeting") + soon
        case "reminder": (items > 1 ? "\(items) reminders due" : "a reminder due") + soon
        case "invitation": items > 1 ? "\(items) new invitations" : "a new invitation"
        case "cancelled": items > 1 ? "\(items) events cancelled" : "an event cancelled"
        case "briefing": "the day ahead"
        default: "something the person asked to hear about"
        }
        return "the person's own notice just showed on the Mac: \(what). Their own notice: always a short line; "
            + "its card has the rest, which \(name) doesn't know"
    }

    /// Why the mind is woken while the front agent works, in one voice: whose
    /// work it is and its kind (`Core.CrewWork`), never how it goes.
    public static func work(_ kind: String, agent: String, thread: String) -> String {
        let who = thread.isEmpty || thread == agent ? agent : "\(agent) on \(thread)"
        return "\(who), the agent on the screen, is \(kind) now. " + workTalk
    }

    /// What a wake for a work line says of the line.
    public static let workTalk = "Work talk: a few words of company about that work, or silence; never a report, and never how far along or how well it goes"

    /// What a wake for a touch says of the line: a reflex, as a pet
    /// answers a hand.
    public static let reflex = "A reflex: a sound or a few words at most"
    /// What a wake for a routine moment says of the line.
    public static let routine = "Routine: most get silence, at most a few words, never a report"
    /// What a wake for a win Boop cheers at says of the line: a strong
    /// lean, not a law. The mind may still say nothing.
    public static let cheer = "A cheer: give it a voice. Say something with feeling, almost every time, never a report"

    /// What a wake for your words adds: Boop does no assistant's work.
    static let pet = "It is a pet: it gives no answers to trivia, no advice and no work done for them"

    /// What a wake for your question of what is going on adds: the fact the
    /// status card would hold up (`StatusReply`).
    static func status(_ fact: String) -> String {
        "They ask what is going on. The fact: \"\(fact)\". Say it your own way, one thing only"
    }

    /// What a wake for your answer to an agent says of the line.
    public static let thanks = "A short thanks: a word or a few"

    /// Why the mind is woken at a moment the rules would have voiced, in
    /// one voice (`Runtime.oneVoice`), where `moment` wakes nothing: what
    /// happened, in a few words, then how the line goes. A touch is a
    /// `reflex`; a win it cheers at asks for words (`cheer`); a `routine`
    /// moment says so, as the everyday mostly gets silence.
    public static func voiced(_ e: Event, facts: [String: JSONValue], name: String, routine: Bool) -> String {
        let what: String
        var answer = false
        if let touch = Touch(e) {
            let done: String = switch touch {
            case .poke: (facts["in_a_row"]?.int ?? 1) > 1 ? "the person keeps poking \(name)" : "the person poked \(name), once"
            case .stroke, .hold: "the person is stroking \(name)"
            case .shake: "the person is shaking \(name)"
            case .pickup: "the person just picked \(name) up"
            case .swipe: "the person swiped across \(name)"
            case .facedown: "the person turned \(name) face down"
            }
            return done + ". " + reflex
        }
        switch e.type {
        case .lock?: what = e.phase == .start ? "the person is locking the screen to leave" : "the person is back at the screen"
        case .world?: what = "another buddy in the world reached out to \(name)"
        case .checkIn?: what = "agents are at work and it is quiet. \(name) may muse or bring something up, or say nothing"
        case .prompt?: what = "the person just asked an agent for something"
        case .needsYou? where RulesBrain.read(e, facts: facts).slot == .quick || facts["quick"] != nil:
            what = "the person just answered an agent that was waiting on them"
            answer = true
        default:
            switch RulesBrain.read(e, facts: facts).slot {
            case .doneVeryShort, .doneShort, .doneLong, .doneVeryLong: what = "an agent's turn just finished"
            case .failed, .failedVeryLong: what = "an agent's turn failed"
            case .gaveUp: what = "an agent just gave up and said it is stuck"
            case .checkFailed, .checkFailing: what = "an agent's check failed"
            case .checkFixed: what = "an agent's check passes again after failing"
            case .quick:
                what = "the person just answered an agent that was waiting on them"
                answer = true
            case .back, .backDays, .backMissingYou: what = "the person is back"
            default: what = "\(name) just reacted to the last row"
            }
        }
        if answer { return what + ". " + Self.thanks }
        if MomentRule.cheers(e, facts: facts) { return what + ". " + Self.cheer }
        return routine ? what + ". " + Self.routine : what
    }

    /// What a wake says of a moment that isn't the front agent's: whose it
    /// is, so a line never credits the agent on the screen with it.
    public static func another(agent: String, thread: String) -> String {
        "This is \(agent) on \(thread), not the agent on the screen now, so name it"
    }

    /// How Boop feels, in a wake's line: the mood on the screen, then the
    /// feelings that stand out, a held low mood's first (`Feelings.told`).
    public static func heart(mood: String, level: Int, feelings: Feelings.State?, name: String) -> String {
        var line = "\(name) is \(mood)" + (level > 1 ? ", level \(level)" : "")
        if let feelings = feelings.map({ Feelings.told($0, mood: mood) }) {
            let strong = Feelings.Feeling.allCases.map { ($0, feelings[$0]) }.filter { $0.1 >= 0.35 }.sorted { $0.1 > $1.1 }.prefix(3)
            // The feeling by its name: its raw value is a number.
            if !strong.isEmpty { line += "; feels " + strong.map { "\($0.0) \(String(format: "%.1f", $0.1))" }.joined(separator: ", ") }
        }
        return line + "."
    }
}
