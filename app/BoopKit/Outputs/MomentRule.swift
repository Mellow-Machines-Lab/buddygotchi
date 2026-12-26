import Foundation
import MellowHarness

/// What code decides of a Moment, so the brain is never asked: its move and its
/// size at every pass, your hello and your bye (`hello`, `bye`), and the
/// whole Moment at your lock or unlock, a working check-in and a boop from
/// the world, which have no pass. What it says is code's too (`Skits`).
/// Plain
/// functions of the event, its line's facts and the mood: the tables are
/// here and nowhere else (`MomentRuleTests` pins them).
public enum MomentRule {
    /// The sizes, as indexes into `MomentOutput.sizes`.
    public static let small = 0, medium = 1, big = 2

    /// The lasting moods the rules read by name, as `MoodOutput.missing`
    /// is. What a mood does is the pack's (`Manners`).
    public static let cross = "cross", sad = "sad"

    /// You back after this long gets the wake-up, and a medium moment;
    /// after `daysMs`, a big one.
    public static let longAwayMs: Int64 = 60 * 60_000
    public static let daysMs: Int64 = 24 * 60 * 60_000

    /// A win is hard-won from this many failed checks on the way: one is
    /// how work goes, and how a test written first starts.
    public static let hardFrom: Int64 = 2
    static func hardWon(_ facts: [String: JSONValue]) -> Bool { (facts["checks_failed"]?.int ?? 0) >= hardFrom }

    /// Whether a turn was huge: it reached the last of the tiers (`Tags.tiers`).
    static func huge(_ facts: [String: JSONValue]) -> Bool { Moment.tier(lengthMs: facts["length_ms"]?.int ?? 0) >= 3 }

    /// From this many gold rushes in Boop's day, gold comes `often`.
    static let goldsOften: Int64 = 3

    // MARK: The move

    /// The move a Moment plays at `e`, by its line's `facts`, or nil for
    /// just the face: a turn's finish by how it ended, a hello's (`hello`),
    /// the notice when your prompt says the buddy's name.
    ///
    /// | The event | The move |
    /// | --- | --- |
    /// | A work turn finished, failed | failure |
    /// | A chat turn finished, failed | wince |
    /// | A turn finished, its last message only asking, giving up, or saying part of it isn't working, or done over a red check, or its push rejected | tilt: it turns to you, its head tilted |
    /// | A chat turn finished, done | a nod, by its length (`nod`) |
    /// | A work turn finished, done | success |
    /// | A turn stopped | none |
    /// | You back after an hour or more, under a day | wake up |
    /// | Your prompt saying the buddy's name | notice |
    /// | Anything else | none |
    public static func move(_ e: Event, facts: [String: JSONValue]) -> String? {
        if let finish = finish(facts) {
            switch finish {
            case .failure: return TurnMode.of(facts) == .chat ? "wince" : "failure"
            case .success: return "success"
            case .reply: return asks(facts) || partly(facts) ? "tilt" : nod(lengthMs: facts["length_ms"]?.int ?? 0)
            case .stopped: return nil
            }
        }
        if let move = hello(e, facts: facts, mood: nil, manners: Manners())?.move { return move }
        if e.type == .prompt, PromptReading(facts: e.data)?.named.isEmpty == false { return "notice" }
        return nil
    }

    /// How a finished turn ended, for the move and the size. A reply, a
    /// chat turn done or a question back, plays no finish: a nod, or a
    /// tilt at a question. Only a work turn's success is a win, one that
    /// told what it made and then asked too.
    enum Finish { case success, failure, reply, stopped }

    /// The finish a line's `facts` tell, or nil when they tell none: the
    /// turn's outcome, then what its last message's reading says, then its
    /// mode (`TurnMode`). The reading is a guess, so it makes no failure of
    /// a turn that ended well, and takes no win from one that has proof
    /// (`proven`). Only the turn failing, or its last check, is a failure,
    /// and a check red under a message that says it's done is only half
    /// one: it was red before, or was left so on purpose.
    ///
    /// | The turn | Chat | Work |
    /// | --- | --- | --- |
    /// | done | reply | success |
    /// | done, its last message only asking | reply | reply |
    /// | done, telling what it did and then asking | reply | success if it made something (`made`), else reply |
    /// | done, but part of it isn't working, or its last message giving up (`partly`) | reply | reply: no win yet |
    /// | done, its last message only answering (`answers`), or claiming nothing where the turn made nothing | reply | reply |
    /// | its last check red, its last message asking, or saying it's done or that part of it isn't working | reply | reply: no failure either |
    /// | failed | failure: a wince, small, naming nothing | failure |
    static func finish(_ facts: [String: JSONValue]) -> Finish? {
        guard let outcome = facts["outcome"]?.string else { return nil }
        let says = says(facts)
        if outcome == "failed" { return says == .partly || says == .done || asks(facts) ? .reply : .failure }
        guard outcome == "done" else { return .stopped }
        switch says {
        case .question?, .answer?: return .reply
        case _ where partly(facts): return .reply
        // What a turn that only looked tells is its answer; with no message, nobody knows.
        case nil where facts["message"] != nil && !made(facts): return .reply
        default: return TurnMode.of(facts) == .work ? .success : .reply
        }
    }

    /// Whether a turn made something, by its facts: lines changed, a check
    /// or a deploy run, or a push that went out.
    static func made(_ facts: [String: JSONValue]) -> Bool {
        changed(facts) || facts["topics"]?.object?.isEmpty == false || facts[TranscriptView.pushOutFact]?.bool == true
    }
    static func changed(_ facts: [String: JSONValue]) -> Bool {
        (facts["lines_added"]?.int ?? 0) + (facts["lines_removed"]?.int ?? 0) > 0
    }

    /// The class of a turn's error that says its agent can't use its
    /// account: signed out, most often (`ErrorClass`).
    static let signedOutError = "auth"
    /// The classes that cut a turn off from outside: nothing of the
    /// agent's own went wrong, so its turn stopped and didn't fail.
    static let cutOffErrors: Set<String> = [signedOutError, "rate_limit", "overloaded", "api_error", "network", "timeout"]
    /// Which of them a finish's line `facts` tell, or nil.
    static func cutOff(_ facts: [String: JSONValue]) -> String? {
        guard facts["outcome"] != nil, let error = facts["error"]?.string, cutOffErrors.contains(error) else { return nil }
        return error
    }
    /// The face at it: a look up at you where that's yours to put right,
    /// else a sorry one, for a moment only.
    static func cutOffFace(_ error: String) -> String { error == signedOutError ? "curious" : "sad" }

    /// Whether a finished turn's last message asks you something.
    static func asks(_ facts: [String: JSONValue]) -> Bool {
        let message = facts["message"]?.object
        return message?["asks"]?.bool == true || message?["kind"]?.string == MessageText.Kind.question.rawValue
    }

    /// What a finished turn's last message says of it, as it was read.
    static func says(_ facts: [String: JSONValue]) -> MessageText.Kind? {
        (facts["message"]?.object?["kind"]?.string).flatMap(MessageText.Kind.init(rawValue:))
    }

    /// Whether part of a finished turn's work isn't there: its last push
    /// failed, or its last message gives up, or says it's done over a red
    /// check, or says so, or that it can't tell, and there is no proof of the work.
    static func partly(_ facts: [String: JSONValue]) -> Bool {
        facts[TranscriptView.pushFailedFact]?.bool == true || (says(facts) == .stuck && facts["outcome"]?.string == "done") || doneOverRed(facts)
            || (says(facts) == .partly && !proven(facts))
    }

    /// Whether its last message says it's done, and its last check failed.
    static func doneOverRed(_ facts: [String: JSONValue]) -> Bool { says(facts) == .done && facts["outcome"]?.string == "failed" }

    /// Whether a check that failed in the turn never passed after it.
    static func red(_ facts: [String: JSONValue]) -> Bool { checks(facts).contains("failing") }
    private static func checks(_ facts: [String: JSONValue]) -> [String] {
        (facts["topics"]?.object ?? [:]).filter { TranscriptView.checks.contains($0.key) }.values.compactMap(\.string)
    }

    /// Whether a turn has proof that its work came out: its checks all
    /// passed last. What its message then adds is a footnote to a win. A
    /// push proves only the push.
    static func proven(_ facts: [String: JSONValue]) -> Bool {
        facts["outcome"]?.string == "done" && !red(facts) && !checks(facts).isEmpty
    }

    /// Whether a last message that says it's not all done only answers: a
    /// chat turn, or one that made nothing, had nothing to finish, so what
    /// is broken in it is the answer to your question. A give-up is one in
    /// chat alone: work that stopped before it made a thing still stopped.
    static func answers(_ facts: [String: JSONValue]) -> Bool {
        let chat = TurnMode.of(facts) == .chat
        return says(facts) == .partly ? chat || !made(facts) : says(facts) == .stuck && chat
    }

    /// A chat turn that ends well nods, by how long it ran: one small nod
    /// under `fullNodMs`, a fuller one to `relievedNodMs`, and from there a
    /// relieved one, a breath out and then the nod.
    ///
    /// | The turn | The nod |
    /// | --- | --- |
    /// | under 10 s | nod |
    /// | 10 to 30 s | fuller nod |
    /// | 30 s and more | relieved nod |
    public static let fullNodMs: Int64 = 10_000, relievedNodMs: Int64 = 30_000
    static func nod(lengthMs: Int64) -> String {
        lengthMs >= relievedNodMs ? "relieved nod" : lengthMs >= fullNodMs ? "fuller nod" : "nod"
    }

    /// Whether a finished turn's face names its thread on the board (the
    /// low sign): a work turn's, but a reply.
    static func namesTurn(_ facts: [String: JSONValue]) -> Bool {
        finish(facts) != .reply && cutOff(facts) == nil && TurnMode.of(facts) == .work
    }

    // MARK: The agent's line

    /// The faces that cheer: a line in one of them doesn't play at a finish
    /// the pack's manners call plain.
    static let cheering: Set<String> = ["proud", "happy", "excited", "pleased", "amused", "affectionate", "mischievous"]

    /// Which of the lines an agent offered Boop says at its finish, or none
    /// (documentation/architecture.md#brain, layer 2): Boop's pick, not the
    /// agent's. Which may play is the pack's (`Manners`): plain takes no
    /// cheering line, doubtful one that doesn't cheer if there is one; else
    /// the line whose feeling is the face Boop shows, then the first that
    /// fits. A finish that names no thread says nothing.
    public static func offeredLine(_ lines: [Card.Line], facts: [String: JSONValue], face: String, mood: String,
                                   room: Int, manners: Manners) -> Card.Line? {
        guard let finish = finish(facts), finish == .success || finish == .failure, namesTurn(facts) else { return nil }
        var fits = lines.filter { $0.says.count <= room }
        let suits = manners.way(.line, finishTags(facts), mood: mood)
        if suits == "plain" { fits.removeAll { cheering.contains($0.feeling) } }
        if suits == "doubtful", let doubtful = fits.first(where: { !cheering.contains($0.feeling) }) { return doubtful }
        return fits.first { $0.feeling == face } ?? fits.first
    }

    /// What is true of the finish a line's `facts` tell, as the tags of its
    /// manners (`Manners`): none for no finish.
    static func finishTags(_ facts: [String: JSONValue]) -> [String] {
        guard let finish = finish(facts) else { return [] }
        let won = finish == .success, tier = Moment.tier(lengthMs: facts["length_ms"]?.int ?? 0)
        let on: [(String, Bool)] = [
            ("win", won), ("loss", finish == .failure), ("stopped", finish == .stopped),
            ("chat", TurnMode.of(facts) == .chat || (finish == .reply && !asks(facts) && !partly(facts))),
            ("question", asks(facts)), ("minute", tier >= 1), ("long", tier >= 2), ("huge", huge(facts)),
            ("often", (facts[TranscriptView.goldsTodayFact]?.int ?? 0) >= goldsOften), ("hard", won && hardWon(facts)),
            ("fixed", facts["reacted_to_fix"]?.bool == true), ("pushed", facts["reacted_to_push"]?.bool == true)]
        let said: [(String, Bool)] = [("partly", partly(facts) || says(facts) == .partly || (won && red(facts))), ("fedup", facts[TranscriptView.fedUpFact]?.bool == true)]
        return (on + said).filter(\.1).map(\.0)
    }

    // MARK: The size

    /// How big a Moment at `e` is, by its line's `facts` and the lasting
    /// `mood`.
    ///
    /// | The event | The size |
    /// | --- | --- |
    /// | A finish | the pack's (`Manners`) |
    /// | Your words | medium, sometimes big for a spoken phrase (`replySize`) |
    /// | A touch (a poke, a stroke, a shake…) | small; medium for a run of pokes it takes as play |
    /// | Your prompt | medium when it sounds like something or says the buddy's name, else small |
    /// | A hello (`hello`) | small; medium after an hour away; big after a day |
    /// | A check failing | small; medium the 2nd and the 3rd in a row |
    /// | A check passing after it failed | medium the first time in a turn, and after `hardFrom` failures; else small |
    /// | Calls failing in a row, a push's result | medium |
    /// | Anything else (an idle check-in, an answered ask…) | small |
    public static func size(_ e: Event, facts: [String: JSONValue], mood: String?, manners: Manners) -> Int {
        if finish(facts) != nil { return finishSize(facts, mood: mood, manners: manners) }
        if let hello = hello(e, facts: facts, mood: mood, manners: manners) { return hello.size }
        switch e.type {
        case .said?: return medium
        case .prompt?:
            guard let r = PromptReading(facts: e.data) else { return small }
            return !r.named.isEmpty || (r.tone != nil && r.tone != .calm) ? medium : small
        case .tool?:
            if facts["failing"] != nil { return medium }
            let before = facts["failed_before"]?.int ?? 0
            if facts["result"]?.string == "failed" { return before > 0 && before < Skits.checkFailingFrom ? medium : small }
            return before >= hardFrom || (before > 0 && (facts["fixes_before"]?.int ?? 0) == 0) ? medium : small
        case .act?: return medium
        default: return playActs(e, facts: facts, mood: mood) ? medium : small
        }
    }

    private static func finishSize(_ facts: [String: JSONValue], mood: String?, manners: Manners) -> Int {
        let way = manners.way(.finish, finishTags(facts), mood: mood)
        return MomentOutput.sizes.firstIndex { $0.name == way } ?? small
    }

    /// Whether a finish is a big win by the pack's manners, before a low
    /// mood makes it small. It is never routine, and it has its own cheer
    /// even just after its fix or its push (`RulesDecision.finish`).
    static func bigWin(_ facts: [String: JSONValue], manners: Manners = CharacterPack.active.manners) -> Bool {
        finish(facts) == .success && finishSize(facts, mood: nil, manners: manners) == big
    }

    /// Whether `e` is a win Boop cheers at, medium or bigger, before a low
    /// mood makes it small: one the writer is steered to say a few words at.
    static func cheers(_ e: Event, facts: [String: JSONValue], manners: Manners = CharacterPack.active.manners) -> Bool {
        finish(facts) == .success && size(e, facts: facts, mood: nil, manners: manners) >= medium
    }

    /// A direct answer can stretch to a short phrase. A status question
    /// deserves a clear pointer to the sign. Keep a hush brief, and never
    /// turn a small, quiet or already big response into something else.
    static func replySize(_ reply: String, base: Int, quiet: Bool, strong: Bool, rng: inout SplitMix64) -> Int {
        guard base == medium, !quiet, reply != MomentOutput.hushReply else { return base }
        let chance = reply == "status" ? 80 : strong ? 50 : 35
        return rng.chance(chance) ? big : medium
    }

    // MARK: You came or went: hello and bye

    /// The one thing a hello may add, the first that's there: the special
    /// day's sign; else the dream, told; else what happened while you were
    /// away, as a fact (in the narration). The view
    /// picks it as it writes the hello's line (`TranscriptView.hello`).
    public enum Extra: Equatable, Sendable {
        case day(sign: String)
        case telling(tags: [String])
        case whileAway(String)

        /// The extra a line's `facts` carry, or nil for none.
        public init?(facts: [String: JSONValue]) {
            if let sign = facts[TranscriptView.daySignFact]?.string {
                self = .day(sign: sign)
            } else if case .array(let tags)? = facts["dream_tags"] {
                self = .telling(tags: tags.compactMap(\.string))
            } else if let noticed = facts[TranscriptView.noticedFact]?.string {
                self = .whileAway(noticed)
            } else {
                return nil
            }
        }
    }

    /// You came: what Boop's hello is.
    public struct Hello: Equatable, Sendable {
        /// How big it is.
        public var size: Int
        /// The move it plays (`MomentOutput.moves`), or nil for the face alone.
        public var move: String?
        /// At an unlock, its wave; nil when the brain picks the face.
        public var wave: Wave?
        /// Whether it plays whole (`Moment.greeting`): the first of Boop's
        /// day, or the one that tells the dream.
        public var whole: Bool
        public var extra: Extra?
        /// Whether the brain is asked: only after a real away (the presence
        /// detector's, 10 min or more), or where the hello is your touch,
        /// which has a pass of its own.
        public var asksBrain: Bool
    }

    /// The hello at `e`, by its line's `facts` and the lasting `mood`, or
    /// nil when `e` isn't you coming.
    ///
    /// | You | The hello |
    /// | --- | --- |
    /// | unlock the Mac, not away | small, its wave the pack's (`Manners`) |
    /// | come back from an away | the brain's face and word: small; medium with the wake-up after an hour; big after a day |
    /// | touch it, the first you show up on Boop's day or with a dream to tell | the touch's own Moment, as a hello |
    ///
    /// The first of Boop's day, and one that tells the dream, plays whole.
    /// The first of the day is a size bigger while Boop feels close to you
    /// (`TranscriptView.closeFact`), and the pack may keep a mood's small.
    /// At most one extra comes with it (`Extra`).
    public static func hello(_ e: Event, facts: [String: JSONValue], mood: String?, manners: Manners) -> Hello? {
        if e.type == .lock, e.phase == .end {
            return Hello(size: small, move: nil, wave: manners.way(.unlock, mood: mood).flatMap(Wave.init) ?? .slight, whole: false, extra: nil, asksBrain: false)
        }
        let extra = Extra(facts: facts)
        var whole = facts[TranscriptView.firstTodayFact] != nil
        if case .telling? = extra { whole = true }
        // Closeness shows in the hello: a size bigger at the first of the
        // day while Boop feels close to you, unless the pack keeps it small.
        let warmer = whole && facts[TranscriptView.closeFact] != nil ? 1 : 0, kept = manners.way(.hello, mood: mood) == "small"
        if TranscriptView.comesBack(e, facts) {
            let away = facts["away_ms"]?.int ?? 0
            let size = away >= daysMs ? big : away >= longAwayMs ? medium : small
            // After days its hello is its own, both hands up (`Greeting.bigHello`).
            return Hello(size: kept ? small : min(big, size + warmer), move: away >= longAwayMs && away < daysMs ? "wake up" : nil,
                         wave: nil, whole: whole, extra: extra, asksBrain: true)
        }
        guard whole, Yours.touch(e) else { return nil }
        return Hello(size: small + warmer, move: nil, wave: nil, whole: true, extra: extra, asksBrain: true)
    }

    /// You went: the bye at your lock of the Mac, `stayedMs` after you
    /// came (nil when that isn't known), at that part of the `day`
    /// (`Days.dayPart`), with an agent `working` or not, in the lasting
    /// `mood`, you `stopping` for the day or not (`stopping(minutes:usual:)`),
    /// Boop `hushed` or not (`Core.quietUntil`), good night `said` already
    /// or not, a real goodbye just `waved` or not.
    /// Which wave goes with what is the pack's (`Manners`). Stepping away
    /// has none: nobody's there to see it.
    public static func bye(stayedMs: Int64?, day: [String], working: Bool, mood: String?, stopping: Bool = false,
                           hushed: Bool = false, said: Bool = false, waved: Bool = false, manners: Manners) -> Wave {
        let long = stayedMs.map { $0 >= longStayMs } ?? false
        return manners.way(.lock, day + [working ? "working" : "resting", stopping ? "stopping" : nil, hushed ? "hushed" : nil,
                                         said ? "said" : nil, waved ? "waved" : nil, long ? "long" : nil], mood: mood).flatMap(Wave.init) ?? .slight
    }

    /// A lock from this many minutes before the hour you usually stop is
    /// you stopping for the day.
    public static let stopEarlyMinutes = 45

    /// Whether a lock at `minutes` after 5:00 is you stopping for the day,
    /// against `usual`: at or after the hour you usually stop, less
    /// `stopEarlyMinutes`, and the first such lock today, so good night is
    /// said once a day. Never with fewer days kept than a usual hour needs
    /// (`Normals.Usual.stop`).
    public static func stopping(minutes: Int, usual: Normals.Usual) -> Bool {
        guard let stop = usual.stop else { return false }
        let from = stop - stopEarlyMinutes
        return minutes >= from && !(usual.lockedToday.map { $0 >= from } ?? false)
    }

    /// How a hello or a bye waves.
    public enum Wave: String, Equatable, Sendable {
        /// Cross with you: its cross face, no wave, no word, no sign.
        case snub
        /// Routine: the slighter wave, small, in silence, no sign.
        case slight
        /// The end of the day, or of a long stay: a real wave, medium, with a word and a sign.
        case wave
        /// A lock at night with nothing to watch: good night, a real wave,
        /// medium, with a word and a sign, and it sleeps at once.
        case nap
        /// You stopping for the day: good night as the nap's, a real wave,
        /// medium, with a word and a sign, and no sleep, as an agent may
        /// still work.
        case night
    }

    /// Whether Boop says a line as you come back, by the back's `facts`:
    /// at the first of Boop's day, and after an away of `longAwayMs` or
    /// more. At any other back it greets you with a move alone
    /// (`Greeting`), so the words stay fresh.
    public static func backSpeaks(_ facts: [String: JSONValue]) -> Bool {
        facts[TranscriptView.firstTodayFact] != nil || (facts["away_ms"]?.int ?? 0) >= longAwayMs
    }

    /// Gone this long is hours, for whether a hello asks (`Manners`).
    public static let hoursAwayMs: Int64 = 2 * 60 * 60_000

    /// A hello's tags for the pack's manners: the `first` of Boop's day,
    /// and after `hours` away.
    static func backTags(_ facts: [String: JSONValue]) -> [String] {
        (facts[TranscriptView.firstTodayFact] != nil ? ["first"] : []) + ((facts["away_ms"]?.int ?? 0) >= hoursAwayMs ? ["hours"] : [])
    }

    // MARK: Greetings

    /// How a hello or a bye moves: Boop has a few ways for each, the
    /// pack's rig clips, and never greets the same way twice running.
    ///
    /// | The greeting | Its ways |
    /// | --- | --- |
    /// | An unlock soon after the lock | a slight sway, a perk up, a pop up to see you |
    /// | An unlock after `unlockWhileMs`, or you back from an away | up tall and a side stretched out to you, a hop and a sway, three little hops |
    /// | You back after a day | a jump with a spin in the air, and bounces |
    /// | A hello while lonely | it looks up at you and bounces, or stretches out to you |
    /// | A hello while cross or sad | the slight hello's |
    /// | A routine lock | a slight sway |
    /// | A lock after a while | a slide after you to the edge, a slow sway |
    /// | Good night | a yawn and a sink into a heap, or the slide after you |
    public enum Greeting: CaseIterable, Sendable {
        case slightHello, hello, bigHello, lonelyHello, slightBye, bye, night

        /// Its ways, each what the board plays by that name (a reply's
        /// clip or a rig clip, `GelFace::reply`).
        private var plain: [String] {
            switch self {
            case .slightHello: ["wave", "notice", "think-peek"]
            case .hello: ["greet-wave", "hello", "hop"]
            case .bigHello: ["greet-big"]
            case .lonelyHello: ["hopeful", "greet-wave"]
            case .slightBye: ["wave"]
            case .bye: ["bye-wave", "bye"]
            case .night: ["bye-sleepy", "bye-wave"]
            }
        }

        /// Whether it's a goodbye, not a hello.
        var leaves: Bool {
            switch self {
            case .slightBye, .bye, .night: true
            default: false
            }
        }

        public var clips: [String] {
            switch self {
            case .slightHello: plain + ["greet-peek", "greet-bob"]
            case .hello: plain + ["greet-sway", "greet-bound"]
            case .bigHello: plain + ["greet-spin"]
            case .lonelyHello: plain + ["greet-reach"]
            default: plain
            }
        }

        /// One of its ways by `roll`, not `last` where it has another.
        public func clip(avoiding last: String?, roll: UInt64, quiet: Bool = false) -> String {
            let choices = quiet ? plain : clips
            let fresh = choices.filter { $0 != last }, from = fresh.isEmpty ? choices : fresh
            return from[Int(roll % UInt64(from.count))]
        }

        /// The hello of that `size` in the lasting `mood`, as the pack has it.
        public static func hello(size: Int, mood: String?, manners: Manners) -> Greeting {
            switch manners.way(.greet, [size >= MomentRule.big ? "big" : nil], mood: mood) {
            case "lonely": .lonelyHello
            case "slight": .slightHello
            case "big": .bigHello
            default: .hello
            }
        }
    }

    /// An unlock this long after its lock is a hello with a wave, still small.
    public static let unlockWhileMs: Int64 = 5 * 60_000

    /// A lock this long after the last, or the first one, gets a real wave.
    public static let lockWhileMs = EventLine.lockWhileMs

    /// You were at the Mac this long before a lock: a long stay, no coffee.
    public static let longStayMs: Int64 = 3 * 60 * 60_000
    /// A real goodbye this lately needs no second one.
    public static let wavedMs: Int64 = 60 * 60_000

    // MARK: The working check-in

    /// The face of a working check-in, the `rung`th of its round on the
    /// turn (from 1, of `EventLine.round`), with the mood's own resting
    /// `face`: a small Moment in silence, never a sign. The pack picks it.
    public static func checkIn(rung: Int, mood: String?, face: String, manners: Manners) -> String {
        let way = manners.way(.working, [rung > EventLine.round / 2 ? "later" : nil], mood: mood) ?? "focused"
        return way == Manners.own ? face : way
    }

    // MARK: A boop from the world

    /// The face and the size for another buddy's gesture of `kind`, as the
    /// pack has them. A sign answers it either way (`Signs.world`), in silence.
    public static func world(kind: String, mood: String?, manners: Manners) -> (face: String, size: Int) {
        let way = (manners.way(.world, [kind], mood: mood) ?? "happy").split(separator: " ").map(String.init)
        return (way[0], way.count > 1 ? MomentOutput.sizes.firstIndex { $0.name == way[1] } ?? small : small)
    }

    // MARK: A touch's word

    /// A touch's word comes no sooner than this after the last one, so a
    /// run of pokes isn't a word each; but a run that wears on it
    /// (`wearing`) gets the next step's at once.
    public static let touchWordRestMs: Int64 = 8_000
    /// Pokes or shakes that keep coming: a friendly word, a miffed one, a
    /// fed-up one from `fedUpFrom` in a row, as the mood turns cross. Tickles
    /// that keep coming: a giggle, then "enough!", laughing.
    static let wearing: [Fact] = [.poked, .pokedAgain, .pokedLots], laughing: [Fact] = [.tickled, .tickledLots]
    static let fedUpFrom = 3
    /// Whether Boop only plays at being fed up at `e`: a run of pokes or
    /// shakes that left its lasting `mood` well, as the pack's manners or
    /// another brain had it. Its line and its size then say so.
    static func playActs(_ e: Event, facts: [String: JSONValue], mood: String?) -> Bool {
        guard let touch = Touch(e), touch == .poke || touch == .shake else { return false }
        return (facts["in_a_row"]?.int ?? 1) >= fedUpFrom && mood != cross && mood != sad
    }

    /// What a touch's word may be.
    static let touchWords: Set<Fact> = Set(wearing + laughing + [.pokedPlay, .greeted, .ruffled, .woken, .lifted])
    /// While its word rests, a touch gets a sound this long after the last
    /// it got, so a poke now and then is never met with silence; tickles
    /// giggle on.
    static func touchSoundRestMs(_ fact: Fact) -> Int64 { laughing.contains(fact) ? 1_200 : 3_000 }
    /// A pick-up says something only this long after the last one.
    public static let liftWordRestMs: Int64 = 3_600_000

    /// What a touch that gets a word is, by the `last` touch's word and how
    /// long ago it was, or nil for none; and whether a sound is all it gets,
    /// `heardAgo` after the last word or sound of a touch. A touch never counts toward the
    /// day's speech (`Remarks.speaks`): you asked for it.
    ///
    /// | The touch | It says |
    /// | --- | --- |
    /// | a poke that wakes it | "Mm? I'm up." |
    /// | the day's first touch (`hello`), but a shake | a hello, such as "Hiya" |
    /// | a tickle | a giggle, such as "Hehe"; from the 3rd in a row "Stop it", laughing |
    /// | a ruffle | a mild protest, such as "Hey!" |
    /// | a poke on its own | something friendly, such as "You rang?" |
    /// | the 2nd poke in a row, a shake | a short protest, such as "Hey!" |
    /// | the 3rd in a row and on | it's fed up: "Personal space"; while it only `plays`, a mock huff: "Oh, the cheek!" |
    /// | a pick-up that wakes it | "Mm? I'm up." |
    /// | a pick-up, the first in an hour (`sinceLiftMs`, since the last one) | one of its lifted lines: "Whoa!", "Hey, there you are!" |
    /// | any other pick-up | nothing: you're moving it about, and the body answers |
    /// | a stroke, a finger at rest, a thump on the desk, a swipe, face down | nothing: the body answers |
    public static func touchWord(_ touch: Touch, facts: [String: JSONValue], hello: Bool = false, plays: Bool = false, last: (ago: Int64, fact: Fact?)? = nil,
                                 heardAgo: Int64? = nil, way: Touch.Way? = nil, sinceLiftMs: Int64? = nil) -> (fact: Fact, sound: Bool)? {
        let inARow = Int(facts["in_a_row"]?.int ?? 1)
        let word: Fact
        switch touch {
        case .poke, .pickup:
            if facts["asleep"]?.bool == true { word = .woken }
            else if hello { word = .greeted }
            else if touch == .pickup {
                if let sinceLiftMs, sinceLiftMs < liftWordRestMs { return nil }
                word = .lifted
            }
            else if way == .tickle { word = (facts[Touch.Way.ticklesFact]?.int ?? 1) >= fedUpFrom ? .tickledLots : .tickled }
            else { word = plays ? .pokedPlay : inARow >= fedUpFrom ? .pokedLots : inARow > 1 ? .pokedAgain : .poked }
        case .shake: word = plays ? .pokedPlay : inARow >= fedUpFrom ? .pokedLots : .pokedAgain
        case .stroke, .hold:
            guard hello || way == .ruffle else { return nil }
            word = hello ? .greeted : .ruffled
        case .thump, .swipe, .facedown: return nil
        }
        func step(_ fact: Fact?) -> Int { fact.flatMap { wearing.firstIndex(of: $0) ?? laughing.firstIndex(of: $0) } ?? 0 }
        // A mock huff is a show of its own: never held back.
        if word == .pokedPlay { return (word, false) }
        guard let last, last.ago < touchWordRestMs, step(word) <= step(last.fact) else { return (word, false) }
        return min(heardAgo ?? last.ago, last.ago) >= touchSoundRestMs(word) ? (word, true) : nil
    }

    /// An agent that needed you, answered within this, was answered quickly.
    public static let quickMs: Int64 = 60_000

    /// Small reactions to an answer. A nod or bow suits even a low mood.
    static let acknowledgements = ["ack-nod", "ack-bow", "ack-glow", "ack-bounce"]

    /// A quick decision releases a little bounce, an answer gets a warm
    /// glow and a plan review gets a bow. Fall back to the gentler pair
    /// on a repeat, after a long wait or in a quieter mood.
    static func acknowledgement(_ kind: BoardState.Attention.Kind?, bright: Bool, avoiding last: String?,
                                rng: inout SplitMix64) -> String {
        if let kind {
            let clip: String
            switch kind {
            case .approve: clip = bright ? "ack-bounce" : "ack-nod"
            case .question: clip = bright ? "ack-glow" : "ack-bow"
            case .plan: clip = "ack-bow"
            }
            if clip != last { return clip }
        }
        let pool = acknowledgements.prefix(kind == nil && bright ? 4 : 2).filter { $0 != last }
        return pool[rng.int(in: 0...(pool.count - 1))]
    }
}
