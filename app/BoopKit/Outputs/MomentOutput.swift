import Foundation
import MellowHarness

/// Whether Boop reacts to NOW, in one answer every pass: its face
/// (`react.face`); to what you said, its reply too (`react.reply`). What
/// its body does, how big the moment is and what it says are code's
/// (`MomentRule`, `Skits`). A reaction is a mood × a visual for a while:
/// the device draws that mood's design of whatever look is showing, or of
/// the move the rule picked (a turn's finish: task_complete for its
/// outcome, or reply_ready; wake_up, you back after a long break; notice,
/// its name in your prompt; or to what you said on push-to-talk, its
/// reply's clip), for as many loops as its size holds. It speaks only
/// where a rule says: at a skit (a long win, a failure, a fix, you back),
/// which the brain can't veto, a take of the skit's own; a single win word
/// for a short work finish or a win whose sentence faded; to what you said,
/// the reply's own words; at a lock's real wave, its hello's or bye's. Voice
/// finds a take as big as the moment, in the face's mood, or finds none,
/// and then the face plays in silence. A word at a medium moment or bigger
/// sometimes gets a sound of the same meaning
/// before it (`Voice.lead`). A reply's sign is one of the pack's lines for
/// it, which may play back your words, and a status reply's the agents'
/// facts, never guessed. At an idle check-in the one thing it may hold up
/// is dealt by code (`IdleBeat`), and the sign's question is only whether.
/// A skit's Moment plays the skit's clip as its face starts, if it has one.
/// After a skit it may invite one touch, on the last Moment it queues, as
/// the invite ledger allows (`invite(for:)`, `InviteLedger`). A skit
/// may carry a remark too, as text: how now differs from your usual
/// (`remark(for:about:facts:)`, `Remarks`). A Moment queued behind a
/// finish (the agent's line, or the remark) has its own record, right
/// after the finish's (`following`).
/// The Moments with no pass (your lock or unlock, a working check-in, a
/// boop from the world) are made here too, from the rule's picks (`ruled`,
/// `play`). It waits in the device's queue until
/// whatever plays there has finished. It's started, not done, until
/// whoever plays it ends its handle.
public final class MomentOutput: Output {
    public static let outputName = "react"
    public let name = MomentOutput.outputName
    /// Whose reactions: its character.
    let pack: CharacterPack
    /// The questions' keys.
    public static let emotionKey = "react.face", replyKey = "react.reply"
    /// Its questions, built once: none of them changes. What you said gets
    /// its reply's too (`talkQuestions`).
    let asked: [Question]
    let askedOfTalk: [Question]
    /// Sends a brain reaction, which waits in the device's queue behind
    /// whatever is playing, with the handle to end once the device says how
    /// it ended, or once it never will.
    let queue: (Moment, Pending) -> Void
    /// Why a reaction can't play now (something needs you), or nil.
    let blocked: () -> String?
    /// Why a reply to what you said can't play now, or nil: it shows over
    /// needs you, as listening does. `blocked`'s when not given.
    let replyBlocked: (() -> String?)?
    /// The agent and thread the event the brain answers is about, or nil
    /// (a poke, an idle check-in): a finish, or a face for a finished
    /// turn, names it on the device.
    let who: (Event?) -> Moment.Who?
    /// What the event a moment is about earned, and for what: a finish
    /// shows it on its sign, a ship or a fix on a low sign of its own.
    public var earned: (Event?) -> (source: Growth.Source, xp: Int)? = { _ in nil }
    /// Whether the event a moment is about is the front agent's (or no
    /// agent's): another agent's routine news plays small, and what matters
    /// whole (`playsWhole`), under its own name.
    public var front: (Event?) -> Bool = { _ in true }
    /// How long the turn that event finished ran, in ms, or nil when it
    /// finished none: a finish sends the tier it reached as its `turn`,
    /// which the device may size it by.
    let turnMs: (Event?) -> Int64?
    /// Whether the device plays the takes Voice picks from: false while its
    /// card has another pack, or none, and then Boop says
    /// nothing.
    let speaks: () -> Bool
    /// The pack's sign captions (`signs.md`), and the calendar's tags at an
    /// event: a prompt's reading may get a sign (`Signs`).
    let signs: [TaggedLine]
    let calendar: (Event) -> [String]
    /// Why it reacts to the event the brain answered, in plain words
    /// (`Narration`), or nil: its fact goes to the board's lane, and its
    /// sentence to the transcript.
    let reason: (Event?) -> Narration?
    /// The board's caption for a mood this pass really moved, or nil
    /// (`MoodOutput.boardFact`): used when the reason has no fact of its own.
    let moodMoved: (Event?, LogView) -> String?
    /// A caption with no Moment, for that mood when the pass plays nothing.
    let note: (String, Int64) -> Void
    /// The line the brain read for an event, whose facts say what it was to the
    /// view (`hello`, `fixed`).
    let line: (Event) -> Line?
    /// The pack's dream signs (`dreams.md`): a hello that tells the dream
    /// holds up one of those its tags fit.
    let dreams: [TaggedLine]
    /// Your hello at an event, by its line (`MomentRule.hello`), or nil.
    func hello(_ e: Event, mood: String? = nil) -> MomentRule.Hello? {
        MomentRule.hello(e, facts: line(e)?.facts ?? [:], mood: mood)
    }
    /// The tags of the dream an event's hello tells, or nil when it tells none.
    func told(_ e: Event) -> [String]? {
        if case .telling(let tags)? = hello(e)?.extra { return tags }
        return nil
    }
    /// The idle beat due at an event (`IdleBeat.due`), if any: the one
    /// thing it may hold up at an idle check-in; for a pass forced from
    /// outside, every one there is, due or not (`IdleBeat.every`).
    let idleBeat: (Event, LogView, _ forced: Bool) -> [IdleBeat.Candidate]
    /// The face of its mood now, for something held up with no face.
    let moodFace: (LogView) -> String?
    /// Its lasting mood now, which the rules read (`MomentRule`).
    let moodID: (LogView) -> String?
    /// The day so far, for `{turns}` in a reply's line.
    let today: () -> MemoryReader.Tallies?
    /// Its lasting mood's level now (from 1; `MoodLevel`), for the face a
    /// skit plays in when the brain picked none.
    let moodLevel: (LogView) -> Int
    /// What your making up at an event did to an upset (`MoodOutput.eased`):
    /// its answer is an aside (`Asides.makingUp`).
    let eased: (Event, LogView) -> MoodOutput.Eased?
    /// Whether the turn an event finished got past a failed check: only
    /// then, or at the check passing again, may Boop say a word that claims
    /// a fix (`CharacterPack.claimsAFix`).
    func fixed(_ e: Event) -> Bool { (line(e)?.facts["checks_failed"]?.int ?? 0) > 0 }

    /// The replies that say your words to it were rude, and that ask it
    /// to be quiet for a while.
    static let rudeReply = "ouch", hushReply = "hush"

    /// Whether `e` is an idle check-in, or a working one.
    static func isCheckIn(_ e: Event) -> Bool { e.type == .checkIn && e.specificType == "check_in" }
    static func isWorkingCheckIn(_ e: Event) -> Bool { e.type == .checkIn && e.specificType == "working" }

    /// The idle beat at `about` as it's offered: the one dealt, with the
    /// signs the question shows: one, or for a musing a few, never the
    /// last sign held up while another fits. A pass `forced` from outside
    /// is offered every beat there is, with all its signs, to name one. At
    /// a working check-in, the one the rules hold up (`ruled`).
    func beats(_ about: Event?, _ log: LogView, forced: Bool = false) -> [IdleBeat.Candidate] {
        guard let about, Self.isCheckIn(about) || Self.isWorkingCheckIn(about) else { return [] }
        let all = idleBeat(about, log, forced)
        if forced { return all }
        recall(log)
        return all.prefix(1).compactMap { beat in
            var beat = beat
            beat.signs = Array(Self.unrepeated(beat.signs, last: lastSign).prefix(beat.kind == .musing ? IdleBeat.musingsOffered : 1))
            return beat.signs.isEmpty ? nil : beat
        }
    }

    /// What the sign's question says of an idle beat's sign, by its kind.
    static func option(_ sign: String, for beat: IdleBeat.Candidate, name: String) -> Option {
        switch beat.kind {
        case .waiting: Option(sign, "Something \(name) noticed, true now: \(beat.notice?.fact ?? ""). Of use to the person.")
        case .remembered: Option(sign, "Something it remembers, from MEMORY: \(beat.remembered?.note ?? "") Due now, if it fits the hour.")
        case .musing: Option(sign, "A musing to hold up, asking nothing.")
        }
    }

    /// What a reply holds up (`replies.md`), and for a `status` one about
    /// what you said, the agents' facts that answer it and where the board
    /// shows the rest (`StatusReply`), or nil for none.
    let replies: [TaggedLine]
    let status: (Event) -> StatusReply.Answer?
    /// The moment's tags for a reply's sign at an event: `working` while an
    /// agent works, `waiting` while something waits on you.
    let moment: (Event) -> [String]
    /// Makes it quiet for a while from a time (`Core.quiet`): the hush
    /// reply's doing.
    let quiet: (_ at: Int64) -> Void
    /// Whether that quiet still holds at a time (`Core.quietUntil`). The
    /// Quiet setting alone is not a hush.
    let hushed: (_ at: Int64) -> Bool
    /// Whether the Mac is locked: a finish then shows, with no voice.
    public var macLocked: () -> Bool = { false }
    /// Boop goes to sleep now, at your lock at night (`Core.nap`).
    let nap: (Int64) -> Void
    /// How much it says now, the setting's or quiet for a while: on Quiet,
    /// a small moment or a finish says nothing, and nothing swears.
    let talk: () -> Talk
    /// Whether it may swear, chosen in Settings: off, no skit swears
    /// (`Skits.play`) and no swear take plays. The evals keep it on.
    let swears: () -> Bool
    /// Picks among the takes that fit, and remembers the last
    /// `recentSays` says' words, the newest first, which aren't said again
    /// while another fits: a quiet face has few takes, and "Cozy" three
    /// check-ins of five read as a loop. The seed is the caller's: a launch's
    /// is its own (`Runtime.Mind`), so no two launches say the same order,
    /// and the words said before a launch are read back from the log.
    var takes: SplitMix64
    var address: () -> AddressTitle? = { nil }
    var temperament: () -> Temperament? = { nil }
    var addresses: Voice.AddressRotation
    /// The way it greeted last (`MomentRule.Greeting`), not played twice running.
    var lastGreeting: String?
    private var recentThanks: [String] = []
    private var lastThanks: String?

    /// The way it greets now, at `e`: one of `kind`'s, by the event's own roll.
    func greeting(_ kind: MomentRule.Greeting, at e: Event) -> String {
        var rng = SplitMix64(seed: UInt64(bitPattern: e.at) &+ UInt64(e.seq))
        let clip = kind.clip(avoiding: lastGreeting, roll: rng.next() >> 16,
                             quiet: talk() == .quiet || inviting?.onCall() == true)
        lastGreeting = clip
        return clip
    }
    private var recentSpeech: [[Take]] = []
    var lastWords: [String] { recentSpeech.reversed().flatMap { $0.map(\.text) } }
    /// Count spoken choices across every agent. A lead and its word
    /// are one choice. A silent check-in doesn't move this window.
    private var restBorrowed: Bool {
        recentSpeech.suffix(6).contains { $0.contains { Voice.borrowed($0.id) } }
    }

    private func preferSentence(_ meaning: String) -> Bool {
        !restBorrowed || Voice.ordinary(meaning)
    }
    /// When a touch last got a word, which the next waits a while after
    /// (`MomentRule.touchWordRestMs`).
    var lastTouchWordAt: Int64?
    /// When a routine moment last spoke (`Asides.routineSays`), which the
    /// next routine one waits a while after.
    var lastRoutineSaidAt: Int64?
    private var heardTouches = Set<String>()
    public static let recentSays = 12
    /// The last sign it held up, of any kind, which the next doesn't hold up
    /// again while another fits.
    var lastSign: String?
    /// Whether it has read back what it said before this launch.
    var recalled = false

    /// Reads back what it said and held up last, before this launch.
    func recall(_ log: LogView) {
        guard !recalled else { return }
        recalled = true
        let mine = log.events.filter { $0.kind == Event.did && $0.action == Self.outputName }
        for event in mine where event["ok"]?.bool != false {
            let ids = event["takes"]?.array?.compactMap(\.string) ?? []
            let said = ids.compactMap { Voice.recorded($0, in: pack) }
            rememberSpeech(said, skit: event["skit"]?.string)
            if event[Self.touchWordFact]?.bool == true, let meaning = said.first?.meaning {
                heardTouches.insert(meaning)
                if event.at <= log.now { lastTouchWordAt = event.at }
            }
            if event[Self.routineSaidFact]?.bool == true, event.at <= log.now { lastRoutineSaidAt = event.at }
        }
        lastSign = lastSign ?? mine.last { $0["sign"] != nil }?["sign"]?.string
    }

    public init(queue: @escaping (Moment, Pending) -> Void, blocked: @escaping () -> String?,
                replyBlocked: (() -> String?)? = nil, who: @escaping (Event?) -> Moment.Who? = { _ in nil },
                turnMs: @escaping (Event?) -> Int64? = { _ in nil }, speaks: @escaping () -> Bool = { true },
                pack: CharacterPack = .active, signs: [TaggedLine] = [],
                calendar: @escaping (Event) -> [String] = { _ in [] }, replies: [TaggedLine] = [],
                status: @escaping (Event) -> StatusReply.Answer? = { _ in nil }, moment: @escaping (Event) -> [String] = { _ in [] },
                quiet: @escaping (_ at: Int64) -> Void = { _ in }, hushed: @escaping (_ at: Int64) -> Bool = { _ in false },
                nap: @escaping (Int64) -> Void = { _ in },
                talk: @escaping () -> Talk = { .default }, swears: @escaping () -> Bool = { true }, reason: @escaping (Event?) -> Narration? = { _ in nil },
                moodMoved: @escaping (Event?, LogView) -> String? = { _, _ in nil }, note: @escaping (String, Int64) -> Void = { _, _ in },
                dreams: [TaggedLine] = [], line: @escaping (Event) -> Line? = { _ in nil },
                idleBeat: @escaping (Event, LogView, Bool) -> [IdleBeat.Candidate] = { _, _, _ in [] },
                moodFace: @escaping (LogView) -> String? = { _ in nil },
                moodID: @escaping (LogView) -> String? = { _ in nil },
                moodLevel: @escaping (LogView) -> Int = { _ in 1 },
                eased: @escaping (Event, LogView) -> MoodOutput.Eased? = { _, _ in nil },
                today: @escaping () -> MemoryReader.Tallies? = { nil }, seed: UInt64 = 0x7A4E) {
        self.today = today
        self.idleBeat = idleBeat
        self.moodFace = moodFace
        self.moodID = moodID
        self.moodLevel = moodLevel
        self.eased = eased
        takes = SplitMix64(seed: seed)
        addresses = Voice.AddressRotation(seed: seed ^ 0xADD2)
        asideRng = SplitMix64(seed: seed ^ 0x11E5)
        self.pack = pack
        asked = Self.questions(in: pack)
        askedOfTalk = Self.talkQuestions(asked, in: pack)
        self.queue = queue
        self.blocked = blocked
        self.replyBlocked = replyBlocked
        self.who = who
        self.turnMs = turnMs
        self.speaks = speaks
        self.signs = signs
        self.calendar = calendar
        self.replies = replies
        self.status = status
        self.moment = moment
        self.quiet = quiet
        self.hushed = hushed
        self.nap = nap
        self.talk = talk
        self.swears = swears
        self.reason = reason
        self.moodMoved = moodMoved
        self.note = note
        self.dreams = dreams
        self.line = line
    }

    static func article(_ word: String) -> String { "aeiou".contains(word.first ?? "x") ? "an" : "a" }

    /// What Boop replies to what you said on push-to-talk: what you meant,
    /// answered (`react.reply`). The board plays the pack's clip for it
    /// (`reply-<name>`, characters/CHARACTER.md §15), and the sign is the
    /// pack's line for it that answers what you said best (`replies.md`,
    /// `react.sign`), or for `status` the agents' facts (`StatusReply`).
    /// Yes and no are never about the agents, and never a promise:
    /// `status` answers a question about them from what the core knows, so
    /// the brain never guesses a fact, and a request is turned down.
    public static var replies: [Option] { replies(of: CharacterPack.active.name) }
    static func replies(of name: String) -> [Option] {
        let agents = "A question about the agents or their work, which is status."
        return [
            Option("yes", "Yes: agreeing, or yes to a question about \(name) itself (\"are you awake?\", \"are you okay?\"). It nods.",
                   notFor: agents + " Asking \(name) to do something, which is no."),
            Option("no", "No: disagreeing, no to a question about \(name) itself, or turning down something it's asked to do: a trick (\"roll over\", \"dance\"), \"go away\", or anything for an agent (\"tell claude yes\", \"approve it\"), which \(name) never does. It shakes its head.",
                   notFor: agents),
            Option("huh", "Huh: \(name) can't answer it: words that make no sense, are cut off or aren't meant for it, or a question it can't know, about the world, the weather or dinner. It shrugs, or tilts its head.",
                   notFor: agents + " A question about \(name) itself, which is yes or no."),
            Option("hello", "Hello: a greeting, even one that asks how it's going (\"hey, how's it going?\", \"what's up?\"), calling out for \(name) (\"where are you?\"), or you saying you're back. It waves.",
                   notFor: "Goodbye or good night, which is bye; a question about the agents' work, which is status."),
            Option("bye", "Bye: goodbye, good night, or you saying you're off for a while. It waves you off."),
            Option("thanks", "Thanks: something good or fond: praise or thanks for \(name) or the work (\"good job\", \"nice one\"), affection or making up (\"I love you\", \"you're cute\", \"sorry, \(name)\"), your good news (\"we shipped it\"), or wishing you luck. It puffs up, proud."),
            Option("ouch", "Ouch: rude words or an insult to \(name). It flinches."),
            Option("comfort", "Comfort: you sound tired, sad or stressed, or tell it bad news. It leans in close."),
            Option("hehe", "Hehe: a joke, teasing or something silly. It giggles."),
            Option("status", "Status: a question about the agents or their work: done yet, how long, how many are running, what they're doing (\"what are you doing?\" too, asked of \(name) at its desk), anyone need me, how's the work going, did it work, how long you've been at it. It holds up the answer on a sign, from what it knows.",
                   notFor: "A question about \(name) itself, which is yes, no or huh; a greeting, which is hello."),
            Option(hushReply, "Hush: asked to stop talking: \"shh\", \"be quiet\", \"shut up\", \"stop talking\". It zips its lips, and is quiet for half an hour.",
                   notFor: "Rude words that aren't asking for quiet, which is ouch."),
        ]
    }

    /// The reply `react.reply` picked of what you said: `huh` when its
    /// answer is missing, below the floor or not a reply, since Boop
    /// answers what you said with something, and a guess at what you meant
    /// is worse.
    public static func reply(_ answers: Answers) -> String {
        pick(answers, replyKey, replies) ?? "huh"
    }

    /// What the board plays for `reply` to `words`: a `huh` at a question
    /// is a shrug (`dunno`), at anything else a head tilt.
    public static func played(_ reply: String, words: String) -> String {
        guard reply == "huh" else { return reply }
        let said = words.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let first = said.split { !$0.isLetter && $0 != "'" }.first.map(String.init) ?? ""
        return said.hasSuffix("?") || questionWords.contains(first) ? "dunno" : "huh"
    }

    /// Words a question starts with, for `played`.
    static let questionWords: Set<String> = [
        "what", "what's", "who", "who's", "where", "where's", "when", "why", "how", "how's", "which", "will", "would",
        "is", "are", "can", "could", "do", "does", "did", "should",
    ]

    /// The board's reply for a slight wave, a small hello or bye: a
    /// slighter motion than `bye` or `hello`, the pack's `reply-wave` clip.
    public static let wave = "wave"

    /// What it plays at a notice: it looks up at you.
    public static let noticeScene = "notice"

    /// The clip it plays bringing up what it remembers: the pack's
    /// `reply-remember`.
    public static let rememberClip = "remember"
    /// The low signs a ship and a fix hold up, with what they earned.
    public static let shippedSign = "shipped", fixedSign = "tests fixed"

    /// A move as a reply: to what you said, or a hello's or a bye's wave.
    struct Reply {
        /// Its name, which picks its lines and words.
        var word: String
        /// What the board plays: a slight wave is the slighter motion; what
        /// you said is as it is.
        var played: String
        /// How HISTORY's line says it.
        var did: String
        /// Whether Boop goes for its nap.
        var naps = false
    }

    /// The tag of a reply's sign for a low mood (`Fit.low`), when a bright
    /// one doesn't fit.
    static let lowTag = "low"

    /// The tags of a reply's sign that cheers you on: you wished for luck,
    /// or told it good news (`RulesBrain.Words.cheer`).
    static let luckTag = "luck", newsTag = "news"

    /// The moment's tags a reply's sign may have, beside the calendar's.
    public static let momentTags = ["working", "waiting", lowTag, luckTag, newsTag]

    /// Whether `e` is something you said on push-to-talk, which a reply
    /// answers.
    static func isTalk(_ e: Event?) -> Bool { e?.type == .said }

    /// What a pass is about: its event, or for one forced from outside
    /// (a demo's), the latest that happened, but for push-to-talk's own
    /// listening after what you said, the harness's, and the background's
    /// (`Event.isBackground`).
    static func about(_ now: Event?, _ log: LogView) -> Event? {
        now ?? log.events.last { !$0.fromHarness && $0.type != .listen && !$0.isBackground }
    }

    /// What a size sets: how many loops the face holds and the kind of
    /// take it says.
    public struct Size: Equatable, Sendable {
        public let name: String
        public let loops: Int
        public let kind: Take.Kind
    }

    /// Each size, the smallest first (`MomentRule.small`…): once a sound,
    /// twice a word, three times a phrase.
    public static let sizes: [Size] = [
        Size(name: "small", loops: 1, kind: .sound), Size(name: "medium", loops: 2, kind: .word),
        Size(name: "big", loops: 3, kind: .phrase),
    ]

    /// The size of a Moment as it played, by its loops.
    public static func size(loops: Int?) -> Size { sizes.first { $0.loops == loops } ?? sizes[0] }

    /// The moves a Moment can play at an event (`MomentRule.move`): a
    /// turn's finish, a wake-up when you come back from a long break, or
    /// a notice when your prompt says its name.
    public static let moves = ["success", "failure", "wake up", "notice", "nod", "fuller nod", "relieved nod", "tilt", "wince"]

    /// The move a Moment played, as the tools name it: its scene's, else
    /// its reply, or nil for none.
    public static func move(of m: Moment) -> String? {
        scenes.first { $0.value.anim == m.anim && $0.value.outcome == m.outcome }?.key
            ?? replyMoves.first { $0.value == m.reply }?.key ?? m.reply
    }

    /// The moves that are a clip of the pack's over the Moment's face,
    /// sent as its reply (the board's `reply-<reply>`): a chat turn's nod,
    /// by its length, and its wince; a question's tilt. A board without
    /// the clip shows the face alone.
    public static let replyMoves: [String: String] = [
        "nod": "nod", "fuller nod": "nod-full", "relieved nod": "nod-relieved", "tilt": "tilt", "wince": "wince",
    ]

    /// What the device plays for each of `moves`: the face's
    /// task_complete scene for a success or a failure, with that outcome,
    /// its wake_up for a wake up, and its notice for a notice.
    public static let scenes: [String: (anim: String, outcome: String?)] = [
        "success": ("task_complete", "success"), "failure": ("task_complete", "failure"),
        "wake up": ("wake_up", nil), "notice": ("notice", nil),
    ]

    /// A reaction still in progress this long after it started is ended as
    /// failed: past the longest reaction, held three times (`big`) in the
    /// design with the longest loop. The longest hold of the longest design
    /// must end on the device before the link stops waiting for its
    /// `ended` (its `ttl` plus 60 s, linkkit/SPEC.md §5), or a reaction that
    /// played would read as failed: `testAReactionEndsBeforeTheHarnessCeiling`
    /// holds it so.
    public static let openForMs: Int64 = 90_000

    /// The result card an agent handed in for the turn `now` finished, if
    /// any: its offered lines play after the finish (`MomentRule.offeredLine`).
    public var offered: (Event?) -> Card? = { _ in nil }

    /// What a skit's invite is asked by, or nil for none ever (the evals',
    /// and most tests'): whether the board plays invites (its `hello`'s
    /// `invites`), whether you're on a call, the ledger (`InviteLedger`, nil
    /// for none), and what care would add today for the touch (`Growth.adds`):
    /// what the payoff shows. It's paid as the touch comes, by what fits
    /// then, so a finish filling the day during the wait may leave less.
    public struct Inviting {
        public var board: () -> Bool
        /// Whether the board knows the newer asks (`DeviceInfo.newAsks`).
        public var newAsks: () -> Bool
        public var onCall: () -> Bool
        /// Whether you're here to answer: not away, and the Mac not locked.
        public var here: () -> Bool = { true }
        public var ledger: () -> InviteLedger?
        public var care: () -> Int
        /// Whether the person is in the middle of work (`Actions.busy`): then
        /// the rules ask nothing.
        public var busy: (_ now: Int64) -> Bool = { _ in false }
        /// How hard the feelings ask `ask` at the event `about`, or nil
        /// for a whole ask (`RulesBrain.askStep`).
        public var step: (_ about: Event, _ ask: String) -> Feelings.Step? = { _, _ in nil }

        public init(board: @escaping () -> Bool, newAsks: @escaping () -> Bool = { false }, onCall: @escaping () -> Bool = { false },
                    ledger: @escaping () -> InviteLedger?, care: @escaping () -> Int = { 0 }) {
            self.board = board
            self.newAsks = newAsks
            self.onCall = onCall
            self.ledger = ledger
            self.care = care
        }
    }
    public var inviting: Inviting?

    /// The whim Boop has at a check-in, if any (`Whims`): the feelings
    /// brain's pick, where the rules leave room for one. Nil, no whims ever.
    public var whim: ((Event, LogView) -> Whims.Whim?)?
    /// The noticing due at a prompt signal or a check-in, if any
    /// (`Noticings`): what Boop makes of your day, where the rules leave
    /// room for it, small talk said or kept by the feelings brain
    /// (`Feelings.speaks`). Nil, no noticings ever.
    public var noticing: ((Event, LogView) -> Noticings.Noticing?)?

    /// Full voice (`LiveLines`): what was said this hour, and what the
    /// Mac's side knows that the rules read. Nil, or `on` false, nothing
    /// here changes a Moment.
    public struct Live {
        public var on: () -> Bool
        /// The Mac keeps quiet now: on a call, as you talk, or at volume 0.
        /// The line still shows.
        public var hushed: () -> Bool
        /// Whether live speech can say a line now: a key that works. With
        /// none the line shows, and the finish keeps its recorded take.
        public var speaks: () -> Bool = { true }
        /// What was said, once Boop's store is open.
        public var lines: () -> LiveLineStore?
        /// The wall clock at an event's time.
        public var wall: (Int64) -> Int64
        public var log: (String) -> Void = { _ in }

        public init(on: @escaping () -> Bool, hushed: @escaping () -> Bool = { false }, lines: @escaping () -> LiveLineStore?,
                    wall: @escaping (Int64) -> Int64 = { $0 }) {
            self.on = on
            self.hushed = hushed
            self.lines = lines
            self.wall = wall
        }
    }
    public var live: Live?

    /// One voice (`Runtime.oneVoice`): true while the mind speaks for Boop
    /// out loud. Then a Moment carries none of Boop's own voice or words:
    /// no take, no line said on the Mac, no sign of Boop's words (a status
    /// sign stays: the agents' facts, a special day, shipped or fixed with
    /// its XP), no agent's line behind a finish and no payoff word. Its
    /// face, move, size, clip, XP, invite and reason are the rules', at
    /// once. False (the evals, a run with no mind): nothing here changes.
    public var oneVoice: () -> Bool = { false }
    /// Where a moment the rules would have voiced goes in one voice: the
    /// mind is woken for it instead (`Runtime.mindVoiced`). A routine one
    /// goes only when the routine rule lets it speak (`Asides.routineSays`),
    /// and a touch's word by its own rest (`MomentRule.touchWord`).
    public var toMind: ((Withheld) -> Void)?
    /// Whether the speaking head gives a moment of `kind` words now
    /// (`Runtime.mindSpeaks`).
    public var mindSpeaks: (_ kind: Feelings.Speaking.Kind, _ log: LogView) -> Bool = { _, _ in true }
    /// The work line a working check-in's face alone leaves to the mind, as
    /// its wake says it (`Runtime.mindWork`), or nil for none now.
    public var workLine: ((_ log: LogView) -> String?)?
    /// Whether the brain is asked if this moment gets words
    /// (`Feelings.Speaking.questionKey`): true where a mind writes Boop's
    /// words, which is woken by the answer (`Runtime.mindConsider`). No
    /// output of this one's reads it. False (the evals, a run with no
    /// mind): the question isn't asked.
    public var asksSpeak: () -> Bool = { false }

    /// Whether the mind answers when you ask what is going on, so no status
    /// card shows beside its line: Lively's, while the mind can answer.
    /// Standard keeps the card.
    public var statusMinds: () -> Bool = { false }

    /// A moment whose words the rules left to the mind.
    public struct Withheld: Equatable, Sendable {
        /// The event the Moment was about.
        public var about: Event
        /// Routine (`Asides.routine`, a short turn's win word, a prompt),
        /// but a win Boop cheers at (`MomentRule.cheers`): the mind is
        /// told most get silence. Never the thanks for your
        /// answer to an agent, which is always worded, and short.
        public var routine: Bool
        /// What the rules held up that the mind should know, in a few
        /// words: what Boop noticed, or a note it remembers. Nil for none.
        public var context: String?
        /// The facts of the idle beat `context` tells of (its kind, the
        /// line, the notice's key), kept on the mind's line once it says
        /// one: brought up, it rests; with no line, it's offered again.
        public var brings: [String: JSONValue] = [:]
        /// The Moment asks you for a high five (`Actions.highFive`, asked,
        /// not offered): the mind words the ask.
        public var highFive: Bool
        /// What Boop noticed of your day (`Noticings`), or your alert that
        /// showed, as the wake says it: facts only (a category, a count,
        /// a length, minutes until), never a title, an app or a word of
        /// a card (`MindPage.noticed`, `MindPage.yourAlert`); or the kind of
        /// work the front agent does (`MindPage.work`). Nil for none.
        public var noticed: String?
        /// The kind of moment its words are, where the rules know it (a
        /// noticing's, an alert's), for the speaking head; nil: the
        /// runtime reads it off the event (`Runtime.mindKind`).
        public var kind: Feelings.Speaking.Kind?
        /// The takes the rules would have said: where the mind's line is
        /// said with the recorded takes, the ladder's safe choice for it
        /// (`TakeLadder`), and what is said if the mind has no answer.
        public var takes: [Take] = []
        /// What the status card would have held up, when you asked what is
        /// going on and the answer is the mind's (`statusMinds`): the wake
        /// tells it, and the card shows only if no line comes.
        public var status: StatusReply.Answer?
        /// With the Mac at volume 0, the sign the rules would have answered
        /// your words with. The mind answers on the sign too, and two would
        /// contradict each other, so this one shows only if no line comes.
        public var reserve: String?

        public init(about: Event, routine: Bool, context: String? = nil, brings: [String: JSONValue] = [:], highFive: Bool = false,
                    noticed: String? = nil, kind: Feelings.Speaking.Kind? = nil, takes: [Take] = [], status: StatusReply.Answer? = nil) {
            self.takes = takes
            self.brings = brings
            self.status = status
            self.about = about
            self.routine = routine
            self.context = context
            self.highFive = highFive
            self.noticed = noticed
            self.kind = kind
        }
    }

    /// How long a high five asked in one voice waits for your hand: the
    /// longer wait, so the mind's ask, a few seconds behind the pose, is
    /// said while the palm is still up.
    public static let oneVoiceAskMs = InviteLedger.firstWaitMs

    /// Whether the agent's line is due at this pass, and whether the rules
    /// find the finish worth saying it (`LiveLines.worth`). Nil with none
    /// due, with full voice off, in one voice (the mind is Boop's only
    /// voice), or with the hour's budget spent.
    func liveDue(_ now: Event?, _ log: LogView) -> Bool? {
        guard let live, live.on(), !oneVoice(), let lines = live.lines(), let about = Self.about(now, log), !Self.isTalk(about),
              LiveLines.held(lines.said, at: live.wall(about.at)) == nil else { return nil }
        let facts = line(about)?.facts ?? [:]
        guard MomentRule.finish(facts) != nil, let card = offered(now), !card.lines.isEmpty, MomentRule.namesTurn(facts) else { return nil }
        return LiveLines.worth(finish: facts)
    }

    /// What `skit`'s invite comes to: none unless the board plays invites,
    /// nothing blocks the Moment and you're not on a call; else the
    /// ledger's (`InviteLedger.asking`), with the pack's word for the touch
    /// (`Signs.invite`) and the XP care would add now, none with no room.
    func invite(for skit: Skit, offer: Bool = false) -> InviteLedger.Asking {
        guard let ledger = mayInvite(skit), let inviting else { return .nothing }
        let care = inviting.care()
        var asking = ledger.asking(skit, label: { Signs.invite(self.signs, touch: $0) }, xp: care > 0 ? care : nil, offer: offer)
        if case .asks(var invite) = asking {
            invite.say = payoffWord(invite.payoff)
            asking = .asks(invite)
        }
        return asking
    }

    /// The ledger, where `skit`'s invite may be asked at all: the board
    /// plays invites, nothing blocks the Moment, and you're here and not on
    /// a call.
    func mayInvite(_ skit: Skit) -> InviteLedger? {
        guard skit.invite != nil, let inviting, inviting.board(), blocked() == nil, inviting.here(), !inviting.onCall() else { return nil }
        return inviting.ledger()
    }

    /// The skit a decision point's ask rides at `about`: the skit that
    /// plays there, or, when a musing is the beat due, the quiet stretch's
    /// (`Skits.quiet`). Nil anywhere else.
    func point(_ about: Event?, facts: [String: JSONValue], musing: () -> Bool) -> Skit? {
        if let slot = slot(about, facts: facts, ruled: false), let skit = skit(at: slot, facts: facts) { return skit.skit }
        return musing() ? Skits.quiet : nil
    }

    /// At a decision point, which action Boop asks of you, or none
    /// (`Actions`): asked only where the rules would let an ask through
    /// now, so a spent day or a call asks no brain anything.
    func actionQuestion(_ now: Event?, _ log: LogView) -> Question? {
        let about = Self.about(now, log)
        if let about, Self.isTalk(about) { return nil }
        let facts = about.flatMap { line($0)?.facts } ?? [:]
        guard inviting != nil,
              let skit = point(about, facts: facts, musing: { beats(about, log, forced: now == nil).first?.kind == .musing }), let ledger = mayInvite(skit),
              case .asks = ledger.asking(skit, label: { _ in nil }, xp: nil) else { return nil }
        return Actions.question(at: skit, mood: moodID(log) ?? pack.defaultMood, newAsks: inviting?.newAsks() ?? false,
                                busy: inviting?.busy(log.now) ?? false, name: pack.name)
    }

    /// The take an invite's payoff says as your touch lands, in its sound's
    /// place (`Asides.payoff`), by its id: the pack's sentence for it, as
    /// the board's voice has it; nil for the sound, and on Quiet.
    func payoffWord(_ payoff: Skit.Invite.Payoff) -> String? {
        guard let (moment, face) = Asides.payoff(payoff),
              let sentence = sentence(at: moment, facts: [:], mood: pack.defaultMood, face: face) else { return nil }
        return Voice.take(.sentence, meaning: sentence, kind: .phrase, face: face, in: pack, rng: &takes)?.id
    }

    /// The record of the low Moment queued behind the last finish, still to
    /// be written: its line for HISTORY, its facts and its handle. The
    /// brain's rules write it right after the finish's own record, so each
    /// Moment's record ends as the board says that one ended
    /// (`Runtime.brain`); nil when nothing was queued behind it.
    public internal(set) var following: (message: String, facts: [String: JSONValue], pending: Pending)?

    /// What a skit's remark is picked by, or nil for none ever (the evals',
    /// and most tests'): your usual (`Normals`, nil for none) and a time's
    /// minutes after 5:00, when Boop's day starts.
    public struct Remarking {
        public var normals: () -> Normals?
        public var minutes: (Int64) -> Int

        public init(normals: @escaping () -> Normals?, minutes: @escaping (Int64) -> Int) {
            self.normals = normals
            self.minutes = minutes
        }
    }
    public var remarking: Remarking?

    /// The last of the pack's aside rows said, which the next doesn't say
    /// again while another fits.
    var lastAsideRow: String?
    /// Picks the pack's asides, apart from `takes`, so an aside never
    /// moves which take or sign comes next.
    var asideRng = SplitMix64(seed: 0x11E5)

    /// A run of wins can fill the whole spoken history between pickups or
    /// hellos. Give each moment its own rotation across thread changes,
    /// launches and deliveries. The same line can serve two moments.
    private var recentSentences: [String: [String]] = [:]
    private lazy var momentsBySentence: [String: Set<String>] = {
        var moments: [String: Set<String>] = [:]
        for row in signs where row.tags.first == "aside" && row.tags.count >= 2 {
            if let id = row.take { moments[id, default: []].insert(row.tags[1]) }
        }
        return moments
    }()

    /// Only the final choice counts. A personal title or a live line
    /// doesn't use up the word it replaced.
    private func rememberSpeech(_ said: [Take], skit: String?, quick: Bool = false) {
        guard let take = said.first else { return }
        recentSpeech.append(said)
        if recentSpeech.count > Self.recentSays { recentSpeech.removeFirst() }
        var moments = Set<String>()
        if take.part == .sentence {
            moments = momentsBySentence[take.meaning] ?? []
            if let skit { moments.insert(skit) } // A remark may have no aside row.
            for moment in moments {
                let older = recentSentences[moment, default: []].filter { $0 != take.meaning }
                recentSentences[moment] = Array(([take.meaning] + older).prefix(Self.recentSays))
            }
        }
        if quick || moments.contains(Asides.quick) {
            let older = recentThanks.filter { $0 != take.text }
            recentThanks = Array(([take.text] + older).prefix(Self.recentSays))
        }
    }

    /// The pack's aside for `skit`, a failed check or a push at `slot`,
    /// if any (`Asides`): none on Quiet; it swears only when the skit
    /// does.
    func packAside(skit: Skits.Play?, slot: RulesBrain.Slot?, about: Event, facts: [String: JSONValue], log: LogView,
                   voiced: (String) -> Bool = { _ in false }) -> Asides.Pick? {
        guard let slot, let moment = Asides.moment(skit: skit, slot: slot, pushed: Self.pushed(about)) else { return nil }
        let mood = moodID(log) ?? pack.defaultMood, work = work(about, facts: facts, log: log), calendar = calendar(about)
        guard let pick = Asides.pick(signs, moment: moment, slot: slot, facts: facts, work: work, calendar: calendar, mood: mood,
                                     swears: skit?.swears ?? false, quiet: talk() == .quiet, voiced: voiced,
                                     avoiding: lastAsideRow, recent: recentSentences[moment] ?? [], preferred: preferSentence, rng: &asideRng)
        else { return nil }
        lastAsideRow = pick.row
        return pick
    }

    /// Whether `e` is a push that went out.
    static func pushed(_ e: Event) -> Bool { e.type == .act && e.specificType == "push" && e["passed"]?.bool == true }

    /// Whether the board can say the sentence `id` whole in `face`: a
    /// board that speaks, with a take of it in that face that fits the
    /// lasting `mood` (`Fit`). Nil `face`: in any.
    func voices(_ id: String, face: String?, mood: String? = nil) -> Bool {
        speaks() && Voice.has(.sentence, meaning: id, face: face, mood: mood, in: pack)
    }

    /// What the turn `about` finished was, as its agent put it
    /// (`Asides.work`): its last status card's `doing` this turn, its
    /// result's headline, its last work act, the thread's name, the
    /// project's. Nil for anything but a finish.
    func work(_ about: Event, facts: [String: JSONValue], log: LogView) -> String? {
        guard MomentRule.finish(facts) != nil, let key = TranscriptView.about(about, facts: facts) else { return nil }
        var doing: String?, act: String?
        for e in log.events.reversed() where e.seq < about.seq {
            if e.type == .turn, e.phase == .start, TranscriptView.about(e, facts: nil) == key { break }
            if doing == nil, e.type == .card, e.phase == .start, TranscriptView.about(e, facts: nil) == key { doing = e["text"]?.string }
            if act == nil, e.type == .act, e["session"]?.string == key { act = e.specificType }
            if doing != nil { break }
        }
        let project = facts["thread"]?.object?["name"]?.string
        let thread = who(about)?.thread
        return Asides.work(doing: doing, headline: offered(about)?.text, act: act, thread: thread == project ? nil : thread, project: project)
    }

    /// The remark on `skit` at `about`, whose line has `facts`, and its
    /// words, or nil: the rule's pick against your usual before it
    /// (`Remarks.pick`), in one of the pack's lines for it (`Signs.remarkRows`),
    /// not the last sign held up while another fits.
    /// Of the lines the board can say whole (`voiced`: the row names a
    /// sentence recorded for the face), only those, so what it says and
    /// what it shows are one choice; the sentence comes back with it.
    func remark(for skit: Skit, about: Event, facts: [String: JSONValue],
                voiced: (String) -> Bool = { _ in false }) -> (id: String, words: String, take: String?)? {
        guard let remarking, let normals = remarking.normals() else { return nil }
        let usual = normals.usual(before: about.seq, minutes: remarking.minutes)
        guard let id = Remarks.pick(skit: skit.id, facts: facts, usual: usual, minutes: remarking.minutes(about.at), quiet: talk() == .quiet)
        else { return nil }
        let rows = Signs.remarkRows(signs, id, n: Remarks.number(id, usual: usual))
        let said = rows.filter { $0.take.map(voiced) ?? false }
        let pool = said.isEmpty ? rows.map { ($0.text, nil as String?) } : said.map { ($0.text, $0.take) }
        let fresh = pool.count > 1 ? pool.filter { $0.0 != lastSign } : pool
        guard !fresh.isEmpty else { return nil }
        let (words, take) = fresh[takes.int(in: 0...(fresh.count - 1))]
        // Keep the observation on the sign. When its one sentence has
        // just played, the ordinary hello or the win's own words rotate.
        if let take, !preferSentence(take) || recentSentences[skit.id]?.prefix(6).contains(take) == true {
            return (id, words, nil)
        }
        return (id, words, take)
    }

    /// Below this, the brain is guessing at what you meant, and a `huh` beats a
    /// guessed reply.
    public static let replyFloor = 0.35

    /// A question's pick: its answer if it isn't `none`, reaches the floor
    /// and is one of `options`, else nil.
    static func pick(_ answers: Answers, _ key: String, _ options: [Option]) -> String? {
        guard let a = answers[key], a.choice != "none", a.p >= replyFloor,
              options.contains(where: { $0.name == a.choice }) else { return nil }
        return a.choice
    }

    /// Its questions, the sign's where there's one to pick, and at a
    /// decision point which action it asks of you (`actionQuestion`).
    public func questions(now: Event?, log: LogView) -> [Question] {
        let about = Self.about(now, log)
        let meme = self.meme(about)
        return faceAndSign(now: now, log: log).map { q in
            guard q.key == Self.emotionKey, let meme else { return q }
            return Question(key: q.key, text: q.text, about: q.about, judgeBy: q.judgeBy, options: q.options + [meme])
        } + (actionQuestion(now, log).map { [$0] } ?? [])
            + (liveDue(now, log).map { [LiveLines.question(worth: $0, name: pack.name)] } ?? [])
            + (now != nil && asksSpeak() ? [Feelings.Speaking.question(name: pack.name)] : [])
    }

    /// The meme face `about` calls for, as an option of the emotion
    /// question: offered there alone (`RulesBrain.meme`), never at your
    /// words, nor where the rules make the Moment whole.
    func meme(_ about: Event?) -> Option? {
        guard let about, !Self.isTalk(about) else { return nil }
        let facts = line(about)?.facts ?? [:]
        return RulesBrain.meme(RulesBrain.read(about, facts: facts), facts: facts).flatMap { pack.memes[$0] }
    }

    /// The face, and the sign's where there's one to pick: for what you
    /// said, a prompt's reading or a dream's telling, a
    /// caption that fits; at an idle check-in, whether to hold up the one
    /// thing that's due (`IdleBeat`).
    func faceAndSign(now: Event?, log: LogView) -> [Question] {
        let about = Self.about(now, log)
        if let about, Self.isTalk(about) {
            let asked = askedOfTalk
            let captions = replyCaptions(about, log)
            guard !captions.isEmpty else { return asked }
            return asked + [Question(key: Signs.questionKey,
                                     text: "Which sign does \(pack.name) hold up with its reply? The one that answers what you said best, of those for the reply it makes. Your own words played back are the best of these, when they fit.",
                                     about: "the words NOW quotes", judgeBy: "what the person said and meant, then PERSONALITY and MOOD",
                                     options: [Option("facts", "With a status reply: the agents' facts, none of these.")]
                                         + captions.map { Option($0.text, "With \(Self.article($0.replies[0])) \($0.replies.joined(separator: " or ")) reply"
                                                                 + ($0.replies.contains("dunno") ? " (dunno, a huh to a question)." : ".")) })]
        }
        // An idle check-in: the one thing that's due, held up or not.
        let beats = beats(about, log, forced: now == nil)
        if !beats.isEmpty {
            return asked + [Question(key: Signs.questionKey,
                                     text: "Does \(pack.name) hold this up now, or nothing? It's the one thing due, already timed for it (an hour apart at most), whatever face it makes or none: hold it up, unless the moment is wrong for it.",
                                     about: "NOW, CONTEXT and HISTORY", judgeBy: "PERSONALITY and MOOD",
                                     options: [Option("none", "Nothing, now and then: MOOD is cross or low and this is playful, or NOW isn't a quiet moment.")]
                                         + beats.flatMap { beat in beat.signs.map { Self.option($0, for: beat, name: pack.name) } })]
        }
        // On Quiet a sign is held up only for a prompt that sounds like
        // something or says its name.
        let prompt = about.flatMap { $0.type == .prompt ? PromptReading(facts: $0.data) : nil }
        if talk() == .quiet, let prompt, prompt.named.isEmpty, prompt.tone == nil || prompt.tone == .calm { return asked }
        let captions = offered(now, log)
        guard !captions.isEmpty else { return asked }
        if let about, told(about) != nil {
            return asked + [Question(key: Signs.questionKey,
                                     text: "\(pack.name) tells its dream, under NOW's line. Which sign does it hold up? The one that fits what it dreamed of best, the person's part of it first.",
                                     about: "the dream NOW tells", judgeBy: "the dream, then PERSONALITY and MOOD",
                                     options: [Option("none", "No sign: none of these fits what it dreamed of.")]
                                         + captions.map { Option($0, "A sign for the dream.") })]
        }
        return asked + [Question(key: Signs.questionKey,
                                 text: "If \(pack.name) reacts, does it hold up a sign about your prompt, as PERSONALITY says? Your own words played back in \(pack.name)'s way are the best of these, when they fit the face.",
                                 about: "the NOW section and the words under it", judgeBy: "PERSONALITY and MOOD, how the person sounds, and CONTEXT's Talk row when it's there",
                                 options: [Option("none", "No sign: PERSONALITY gives this prompt none, or nothing in it is worth holding up.")]
                                     + captions.map { Option($0, "A sign that says this.") })]
    }

    /// The slot the rules read `about` as, whose line has `facts`, for its
    /// skit: none for your words, nor for a Moment the rules make whole.
    func slot(_ about: Event?, facts: [String: JSONValue], ruled: Bool) -> RulesBrain.Slot? {
        guard let about, !Self.isTalk(about), !ruled else { return nil }
        return RulesBrain.read(about, facts: facts).slot
    }

    /// The skit that plays at `slot`, if any (`Skits.play`). On Quiet
    /// nothing swears.
    func skit(at slot: RulesBrain.Slot, facts: [String: JSONValue]) -> Skits.Play? {
        Skits.play(slot: slot, facts: facts, swears: swears() && talk() != .quiet, in: pack.skits)
    }

    /// The words it never says at `about`: one that claims a fix, unless
    /// the turn got past a failed check or the check passes again.
    func never(_ about: Event?, slot: RulesBrain.Slot?) -> Set<String> {
        about.map(fixed) == true || slot == .checkFixed ? [] : pack.claimsAFix
    }

    /// Whether it says nothing at a Moment this big, with this move: on
    /// Quiet, nothing at a small moment or a finish.
    func silent(_ size: Size, move: String?) -> Bool {
        talk() == .quiet && (size.name == "small" || move != nil)
    }

    /// The captions a sign may show for `now`, if it's a prompt's reading;
    /// with no event (a pass forced from outside, such as a demo's), for
    /// a prompt's reading only when it's the latest thing that happened.
    func offered(_ now: Event?, _ log: LogView) -> [String] {
        guard let about = Self.about(now, log) else { return [] }
        // The line that tells the dream: a sign the dream's tags fit.
        recall(log)
        return Self.unrepeated(offering(about), last: lastSign)
    }

    /// `captions` without the last sign held up, while another fits.
    static func unrepeated(_ captions: [String], last: String?) -> [String] {
        captions.count > 1 ? captions.filter { $0 != last } : captions
    }

    func offering(_ about: Event) -> [String] {
        if let tags = told(about) { return Signs.dreams(dreams, tags: tags + calendar(about)) }
        guard about.type == .prompt, let reading = PromptReading(facts: about.data) else { return [] }
        return Signs.offered(signs, reading: reading, name: pack.name, calendar: calendar(about))
    }

    /// The captions a reply to `said` may hold up, each once with the
    /// replies it's for: every reply's lines that fit the moment
    /// (`Signs.replies`), with what you said played back; `dunno`'s beside
    /// `huh`'s, and none for `status`, whose sign is the agents' facts.
    func replyCaptions(_ said: Event, _ log: LogView) -> [(text: String, replies: [String])] {
        let tags = replyTags(said, log)
        let phrases = Signs.phrases(of: said["words"]?.string ?? "", name: pack.name)
        let names = Self.replies(of: pack.name).map(\.name).flatMap { $0 == "huh" ? ["huh", "dunno"] : [$0] }
        var out: [(text: String, replies: [String])] = []
        for reply in names where reply != "status" {
            // Your question is no greeting to hand back ("how are you 2
            // u!"), nor is what you say of yourself ("i'm back 2 u!").
            let yours = ["huh", "dunno"].contains(reply) ? phrases : phrases.filter {
                let first = String($0.prefix { $0 != " " })
                return !Self.questionWords.contains(first) && !(["hello", "bye"].contains(reply) && (first == "i" || first == "im" || first.hasPrefix("i'")))
            }
            for text in Signs.replies(replies, reply, calendar: tags, phrases: yours, avoiding: lastSign, turns: today()?.turns ?? 0) {
                if let i = out.firstIndex(where: { $0.text == text }) { out[i].replies.append(reply) } else { out.append((text, [reply])) }
            }
        }
        return out
    }

    /// The calendar's and the moment's tags a reply's sign may have at
    /// `said`: `working` and `waiting`, `low`, or the cheer your words ask for.
    func replyTags(_ said: Event, _ log: LogView) -> [String] {
        let cheer = Self.isTalk(said) ? RulesBrain.Words.cheer(said["words"]?.string ?? "") : nil
        return calendar(said) + moment(said) + (Fit.low(moodID(log)) ? [Self.lowTag] : cheer.map { [$0] } ?? [])
    }

    /// The questions asked of what you said, from `asked`: the face, but
    /// never none, since what you said always gets one, and its reply.
    static func talkQuestions(_ asked: [Question], in pack: CharacterPack) -> [Question] {
        let name = pack.name
        return asked.flatMap { q -> [Question] in
            switch q.key {
            case emotionKey:
                return [Question(key: q.key, text: "Which emotion does \(name) show at what you said? It always shows one.", about: q.about,
                                 judgeBy: q.judgeBy, options: q.options.filter { $0.name != "none" }),
                        Question(key: replyKey, text: "What does \(name) reply to what you said? It answers what you meant with its body and a sign, never with words of its own.",
                                 about: "the words NOW quotes", judgeBy: "what the person meant, then PERSONALITY and MOOD",
                                 options: replies(of: name))]
            default: return [q]
            }
        }
    }

    /// Every question, for `pack`'s character: the face.
    static func questions(in pack: CharacterPack = .active) -> [Question] {
        let name = pack.name
        let byBoth = "PERSONALITY and MOOD"
        return [
            Question(key: emotionKey, text: "How should \(name) react to NOW, if at all? A moment: it shows one emotion in this mood's way.",
                     about: "the NOW section", judgeBy: byBoth,
                     options: [Option("none", "Stay quiet: most check-ins where nothing has happened; nothing in NOW is worth a moment, "
                                          + "or HISTORY shows \(name) still having the one it calls for, about the same thing (in progress).",
                                      notFor: "Something new said to \(name), which always gets a moment of its own, even while one plays; "
                                          + "a turn that finished done or failed, which always gets a moment; "
                                          + "or anything PERSONALITY reacts to that \(name) isn't already doing.")]
                         + pack.faces),
        ]
    }

    /// The recorded sentence the pack has for `moment`, one of those said
    /// with no sign of their own (`Asides.voiceOnly`), if the board can say
    /// any; nil on Quiet.
    func sentence(at moment: String, facts: [String: JSONValue], mood: String, face: String) -> String? {
        Asides.pick(signs, moment: moment, slot: .other, facts: facts, mood: mood, swears: false,
                    quiet: talk() == .quiet, voiced: { self.voices($0, face: face, mood: mood) },
                    recent: recentSentences[moment] ?? [], preferred: preferSentence, rng: &asideRng)?.take
    }

    /// The fact of the mind's line, or its silence, as company while the
    /// front agent works (`Feelings.Speaking.Kind.work`).
    public static let workLineFact = "work_line"
    /// The fact of a working check-in's face alone (`MomentRule.checkIn`).
    public static let checkInFaceFact = "check_in_face"

    /// The fact of a Moment whose word answered a touch
    /// (`MomentRule.touchWord`): the day's speech doesn't count it.
    public static let touchWordFact = "touch_word"
    /// The fact of a Moment at a routine moment that spoke
    /// (`Asides.routineSays`): what the rest after it counts from.
    public static let routineSaidFact = "routine_said"
    /// The fact of the mind's line said out loud (`Core.mindSays`): it
    /// counts toward the day's speech as a take does.
    public static let mindAloudFact = "aloud"

    /// A Moment the rules make whole, with no pass (`ruled`): its face,
    /// its size, its sign, and its wave, and whether it says the wave's
    /// word (its hello's or bye's own take).
    public struct Ruled {
        var face: String
        var size: Int
        var sign: String?
        var wave: Reply?
        var saysWave = false
        /// The recorded sentence it says in the wave's word's place, when
        /// the board can (good night's, `Asides.night`).
        var sentence: String?
        /// Words held low in gold, and what's before them (`Moment.mark`).
        var gold: String?
        var mark: String?
        /// The idle beat it holds up, `sign` its sign (a working check-in's).
        var beat: IdleBeat.Candidate?
        /// The rules' good night, which full voice may say a line at.
        var night = false
        /// The whim it plays (`Whims`): its clip, over the face.
        var whim: Whims.Whim?
        /// The noticing it plays (`Noticings`): its clip, its line held
        /// low, and its narration.
        var noticing: Noticings.Noticing?
    }

    /// A touch's facts for its word: its line's, and for a pick-up whether
    /// it woke Boop, which its event says.
    static func touchFacts(_ e: Event, _ facts: [String: JSONValue]) -> [String: JSONValue] {
        guard let asleep = e["asleep"], facts["asleep"] == nil else { return facts }
        return facts.merging(["asleep": asleep]) { a, _ in a }
    }

    /// How long before the pick-up `e` the last one was, in the log; nil for none.
    static func sinceLift(_ e: Event, _ log: LogView) -> Int64? {
        guard Touch(e) == .pickup else { return nil }
        return log.events.last { $0.seq < e.seq && $0.type == .gesture && $0.phase == nil && Touch($0) == .pickup }.map { e.at - $0.at }
    }

    /// A whim as the rules' Moment: small, in the whim's face as the mood
    /// colours it (a cross Boop's hop isn't happy), or the mood's own.
    func ruled(_ whim: Whims.Whim, log: LogView) -> Ruled {
        let mood = moodID(log) ?? pack.defaultMood
        let face = RulesBrain.colour([whim.face], mood: mood, level: moodLevel(log)).first { pack.isFace($0) }
        return Ruled(face: face ?? moodFace(log) ?? pack.restingFace(mood), size: MomentRule.small, whim: whim)
    }

    /// Whether the day's speech has faded at `about` (`Remarks.speaks`):
    /// the more Boop has said today, the less often a small moment speaks.
    func fadedOut(_ about: Event) -> Bool {
        !Remarks.speaks(spokenToday: remarking.flatMap { r in r.normals()?.usual(before: about.seq, minutes: r.minutes).spokenToday } ?? 0,
                        seq: about.seq)
    }

    /// Whether a routine moment at `about` may speak (`Asides.routineSays`):
    /// a while after the last routine one that did, and as the day's
    /// speech allows. Read after `recall`.
    public func routineRoom(at about: Event) -> Bool {
        Asides.routineSays(sinceLastMs: lastRoutineSaidAt.map { about.at - $0 }, faded: fadedOut(about))
    }

    /// A noticing as the rules' Moment: small, in its face (the mood's
    /// own if the pack has no such face), its line held low, said whole
    /// where the board has its sentence and the day's speech hasn't faded
    /// it (`Remarks.speaks`).
    /// Small talk is routine: its sentence goes by the routine moments'
    /// rule (`Asides.routineSays`), and once said starts their rest.
    func ruled(_ n: Noticings.Noticing, about: Event, log: LogView) -> Ruled {
        recall(log)
        let face = pack.isFace(n.face) ? n.face : moodFace(log) ?? pack.restingFace(moodID(log) ?? pack.defaultMood)
        let says = n.small ? routineRoom(at: about) : !fadedOut(about)
        let sentence = n.line.take.flatMap { says ? $0 : nil }
        return Ruled(face: face, size: MomentRule.small, sign: n.line.text, sentence: sentence, noticing: n)
    }

    /// Whether Boop answered your bye within `byeSaidMs` of `at`.
    func saidBye(at: Int64, _ log: LogView) -> Bool {
        log.lastDid(Self.outputName) { $0["ok"]?.bool == true && $0["reply"]?.string == "bye" && at - $0.at < Self.byeSaidMs } != nil
    }
    static let byeSaidMs: Int64 = 2 * 60_000

    /// The Moment the rules make at `e`, whose line has `facts`, or nil
    /// where they make none: at your lock its bye and at your unlock its
    /// hello (`MomentRule.bye`, `hello`), at a working check-in its face in
    /// silence (`MomentRule.checkIn`), or in its mood's face the beat due
    /// there, held up (`IdleBeat.atWork`), and at another buddy's gesture a
    /// warm face and a sign that answers it (`MomentRule.world`). First,
    /// wherever one is due (at a prompt signal, and at a check-in, working
    /// or idle: `Noticings`), a noticing.
    public func ruled(_ e: Event, facts: [String: JSONValue], log: LogView) -> Ruled? {
        recall(log)
        if let n = noticing?(e, log) { return ruled(n, about: e, log: log) }
        var mood = moodID(log) ?? pack.defaultMood
        var face = moodFace(log) ?? pack.restingFace(mood)
        switch e.type {
        case .lock?:
            let lock = e.phase == .start
            // Told to hush, Boop waves calmly, with no cheer, unless its
            // mood is low: then as it is.
            let hushed = hushed(e.at)
            if hushed, !Fit.low(mood) { mood = pack.defaultMood; face = pack.restingFace(mood) }
            let usual = lock ? remarking.flatMap { r in r.normals().map { ($0.usual(before: e.seq, minutes: r.minutes), r.minutes(e.at)) } } : nil
            let wave = lock ? MomentRule.bye(sinceLastMs: facts["since_last_ms"]?.int, night: calendar(e).contains("night"),
                                             working: moment(e).contains("working"), mood: mood,
                                             stopping: usual.map { MomentRule.stopping(minutes: $0.1, usual: $0.0) } ?? false,
                                             hushed: hushed)
                : MomentRule.hello(e, facts: facts, mood: mood)?.wave ?? .slight
            let word = lock ? "bye" : "hello"
            // You said bye and Boop answered: the lock that follows gets a
            // small wave, not a second goodbye (at night it still naps).
            if lock, wave != .snub, saidBye(at: e.at, log) {
                return Ruled(face: face, size: MomentRule.small,
                             wave: Reply(word: word, played: greeting(.slightBye, at: e), did: wave == .nap ? ", waving, and going to sleep" : ", waving",
                                         naps: wave == .nap))
            }
            switch wave {
            case .snub: return Ruled(face: face, size: MomentRule.small)
            case .slight:
                // An unlock after a while greets as a hello does, still small,
                // but never with a hop while told to hush.
                let back = !lock && !hushed && (facts["locked_ms"]?.int ?? 0) >= MomentRule.unlockWhileMs
                let kind: MomentRule.Greeting = lock ? .slightBye : back ? .hello(size: MomentRule.small, mood: mood) : .slightHello
                return Ruled(face: face, size: MomentRule.small, wave: Reply(word: word, played: greeting(kind, at: e), did: ", waving"))
            case .wave, .nap, .night:
                // Good night's signs are the night's own, whatever the hour
                // you stop at and whoever still works.
                let night = wave != .wave && lock
                let sign = night
                    ? Signs.reply(replies.filter { $0.tags.contains("night") }, word, calendar: ["night"], avoiding: lastSign,
                                  turns: today()?.turns ?? 0, rng: &takes)
                    : Signs.reply(replies, word, calendar: replyTags(e, log), avoiding: lastSign, turns: today()?.turns ?? 0, rng: &takes)
                let sentence = night ? self.sentence(at: Asides.night, facts: facts, mood: mood, face: face) : nil
                return Ruled(face: face, size: MomentRule.medium, sign: sign,
                             wave: Reply(word: word, played: greeting(night ? .night : lock ? .bye : .hello(size: MomentRule.medium, mood: mood), at: e),
                                         did: wave == .nap ? ", waving, and going to sleep" : ", waving",
                                         naps: wave == .nap), saysWave: true, sentence: sentence, night: night)
            }
        case .checkIn? where e.specificType == "working":
            if let beat = beats(e, log).first, let sign = beat.signs.first {
                return Ruled(face: face, size: MomentRule.small, sign: sign, beat: beat)
            }
            // A whim, when it has one: the check-in's face gives way to it.
            if let whim = whim?(e, log) { return ruled(whim, log: log) }
            let rung = EventLine.rung(Int(facts["check_in"]?.int ?? 1), of: EventLine.round)
            return Ruled(face: MomentRule.checkIn(rung: rung, mood: mood, face: face), size: MomentRule.small)
        case .world? where e.specificType == World.leagueKind:
            // Last week's place, told once: a medal's cheer, or a small hello.
            guard let place = facts["place"]?.int.map(Int.init), let xp = facts["xp"]?.int.map(Int.init) else { return nil }
            let medal = place <= 3
            return Ruled(face: medal ? "proud" : face, size: medal ? MomentRule.big : MomentRule.small,
                         gold: World.leagueSign(place: place, xp: xp), mark: World.medal(place) ?? "star")
        case .world?:
            let kind = facts["world"]?.string ?? e.specificType
            let pick = MomentRule.world(kind: kind, mood: mood)
            let lines = Self.unrepeated(Signs.world(signs, kind: kind), last: lastSign)
            return Ruled(face: pick.face, size: pick.size,
                         sign: lines.isEmpty ? nil : lines[takes.int(in: 0...(lines.count - 1))])
        default: return nil
        }
    }

    /// Plays a Moment the rules made at `about`, as a pass's is played:
    /// its voice, its sign and its line in HISTORY are worked out the same.
    public func play(_ ruled: Ruled, about: Event, log: LogView) -> OutputResult? {
        run([Self.emotionKey: Answer(choice: ruled.face, probabilities: [ruled.face: 1])], now: about, log: log, ruled: ruled)
    }

    public func run(_ answers: Answers, now: Event?, log: LogView) -> OutputResult? {
        run(answers, now: now, log: log, ruled: nil)
    }

    func run(_ answers: Answers, now: Event?, log: LogView, ruled: Ruled?) -> OutputResult? {
        // 1. Does the brain want a reaction at all, and with which face? Something
        // held up at an idle check-in with no face takes the mood's, small.
        var answers = answers
        let about = Self.about(now, log)
        // At an idle check-in the rules' Moment, if they make one (a
        // noticing), comes first, before the brain's beat or a whim.
        if ruled == nil, let now, let about, about.seq == now.seq, Self.isCheckIn(about),
           let own = self.ruled(about, facts: line(about)?.facts ?? [:], log: log) {
            return play(own, about: about, log: log)
        }
        let talk = Self.isTalk(about)
        let lineFacts = about.flatMap { line($0)?.facts } ?? [:]
        if answers[Self.emotionKey]?.choice == "none", let about, Self.isCheckIn(about),
           let held = answers[Signs.questionKey]?.choice, held != "none", let face = moodFace(log) {
            answers[Self.emotionKey] = Answer(choice: face)
        }
        // A skit, at a pass that's neither your words nor the rules' own
        // Moment: it always plays, so with no face picked it takes the
        // slot's first, as the mood colours it (`RulesBrain.faces`).
        let slot = self.slot(about, facts: lineFacts, ruled: ruled != nil)
        let skit = slot.flatMap { self.skit(at: $0, facts: lineFacts) }
        // Even a short work turn gets its finish. Borrow the win's voice
        // without starting its skit, asking for a high five or adding a sign.
        let shortWin = now != nil && (slot == .doneShort || slot == .doneVeryShort)
        // A confirmed answer can take a while. Keep it distinct from
        // dismissals and from a finish released by the same event.
        let answered = now?.type == .needsYou && now?.phase == .end && now?["outcome"]?.string == "done"
            && now?["requires_user_input"]?.bool == true && lineFacts["quick"]?.bool != nil
            && lineFacts[TranscriptView.missedFact] != true
        let acknowledge = slot == .quick || answered
        let answerKind = answered ? lineFacts[TranscriptView.answerKindFact]?.string
            .flatMap(StateSnapshot.Attention.Kind.init(rawValue:)) : nil
        // Chat shares a slot with stopped turns. Only a real reply gets
        // a silent nod or tilt when the brain left the face to us.
        if now != nil, slot == .chat, MomentRule.finish(lineFacts) == .reply,
           !pack.isFace(answers[Self.emotionKey]?.choice ?? "") {
            let face = MomentRule.asks(lineFacts)
                ? RulesBrain.colour(["curious"], mood: moodID(log) ?? pack.defaultMood, level: moodLevel(log), slot: .chat)[0]
                : moodFace(log) ?? pack.defaultMood
            answers[Self.emotionKey] = Answer(choice: face)
        }
        if let slot, skit != nil || acknowledge || shortWin, !pack.isFace(answers[Self.emotionKey]?.choice ?? ""),
           let face = RulesBrain.colour(RulesBrain.faces[acknowledge ? .quick : slot] ?? [],
                                        mood: moodID(log) ?? pack.defaultMood, level: moodLevel(log),
                                        slot: acknowledge ? .quick : slot).first {
            answers[Self.emotionKey] = Answer(choice: face)
        }
        guard let choice = answers[Self.emotionKey]?.choice, pack.isFace(choice) else {
            // An idle check-in with nothing to hold up: a whim, when it has one.
            if ruled == nil, let now, let about, about.seq == now.seq, Self.isCheckIn(about), let whim = whim?(about, log) {
                return play(self.ruled(whim, log: log), about: about, log: log)
            }
            // No Moment, but a mood that moved still says so.
            if let now, let moved = moodMoved(now, log) { note(moved, now.at) }
            return nil
        }
        // 2. This output's own rules: a reply to what you said shows over
        // needs you, nothing else does.
        if let why = (talk ? replyBlocked ?? blocked : blocked)() { return .failed(why) }
        let anothers = ruled == nil && !talk && about.map(front) == false
        if anothers, let about {
            if Self.workStream(about, slot: slot) { return nil }
            if !playsWhole(about, facts: lineFacts),
               let small = otherAgents(about, slot: slot, facts: lineFacts, face: choice) { return small }
        }
        // 3. The effect: the face, its move, held as long as the moment is
        // big, and what a rule says it says, if Voice has a take of it, as
        // big, in this face's mood. The move and the size are the rule's
        // (`MomentRule`); to what you said, the move is the reply.
        let base = ruled?.size ?? about.map { MomentRule.size($0, facts: lineFacts, mood: moodID(log)) } ?? MomentRule.small
        let replied: Reply?
        if talk {
            let word = Self.played(Self.reply(answers), words: about?["words"]?.string ?? "")
            replied = Reply(word: word, played: word, did: ", replying \(word)")
        } else {
            replied = ruled?.wave
        }
        let reply = replied?.word
        let style = temperament()
        let strong = moodLevel(log) >= 2 || ["angry", "grumpy", "wounded", "silent_scream", "excited"].contains(choice)
        var size = Self.sizes[base]
        let moved = talk || ruled != nil ? nil : about.flatMap { MomentRule.move($0, facts: lineFacts) }
        let at = about?.at ?? 0
        // What the brain held up at an idle check-in: the beat that was
        // dealt, if it's still the one due.
        let holding = talk || ruled != nil ? nil : (answers[Signs.questionKey]?.choice).flatMap { $0 == "none" ? nil : $0 }
        // A pass forced from outside names what it holds up itself; a
        // rule's Moment brings its own.
        let beat = ruled?.beat ?? holding.flatMap { held in beats(about, log, forced: now == nil).first { $0.signs.contains(held) } }
        let notice = beat?.notice, remembering = beat?.remembered
        // At a notice it looks up at you first, so it's no quiet face.
        let pick = notice.map { _ in Self.noticeScene } ?? moved
        // An agent finishing while the Mac is locked is shown, never said aloud.
        let unheard = !talk && MomentRule.finish(lineFacts) != nil && macLocked()
        let silent = unheard || self.silent(size, move: pick)
        // What it says, only where a rule says so: to what you said, and at
        // a lock's real wave, the reply's own words, in this face; at a
        // skit, one of the skit's takes, a swear when it swears: the one
        // the brain picked, if this face has it.
        var said: [Take] = []
        recall(log)
        let never = self.never(about, slot: slot)
        // A routine moment says its sentence only now and then
        // (`Asides.routineSays`). A routine win that doesn't gets just one
        // word, after we know whether a live line will play.
        let routine = about != nil && Asides.routine(skit: skit, slot: slot ?? .other, facts: lineFacts, ruled: ruled)
        let routineSays = routine && about.map(routineRoom(at:)) == true
        let hushedWin = routine && !routineSays && Asides.routineWin(skit: skit, slot: slot ?? .other, facts: lineFacts)
        if speaks(), !silent {
            let take: Take?
            if let reply, talk || ruled?.saysWave == true, let about {
                let target = talk ? MomentRule.replySize(reply, base: base, quiet: self.talk() == .quiet,
                                                         strong: strong, rng: &takes) : base
                let tags = ruled?.night == true ? ["night"] : replyTags(about, log)
                take = Voice.reply(reply, kind: Self.sizes[target].kind, face: choice, mood: moodID(log), strong: strong, temperament: style,
                                   tags: tags, words: about["words"]?.string ?? "", avoiding: lastWords, never: never,
                                   resting: restBorrowed, in: pack, rng: &takes)
                if take?.kind == .phrase { size = Self.sizes[target] }
            } else if let skit, slot != nil, about != nil, !hushedWin {
                take = Voice.take(.skit, meaning: skit.skit.id, kind: skit.swears ? .swear : size.kind, face: choice, mood: moodID(log),
                                  avoiding: lastWords, never: never, resting: restBorrowed, strong: strong, temperament: style,
                                  in: pack, rng: &takes)
            } else {
                take = nil
            }
            said = take.map { [$0] } ?? []
        }
        // A word may get a sound of the same before it. Keep a status
        // pointer or a hush short, as well as a small or Quiet moment.
        if let word = said.first, size.name != "small", self.talk() != .quiet, reply != "status", reply != Self.hushReply,
           let lead = Voice.lead(before: word, face: choice, mood: moodID(log), avoiding: lastWords, resting: restBorrowed, in: pack, rng: &takes) {
            said.insert(lead, at: 0)
        }
        // Your hello, if this is one: it may play whole, and a special
        // day's sign is code's, over the brain's.
        let hello = ruled == nil ? about.flatMap { self.hello($0) } : nil
        // A touch's own word (`MomentRule.touchWord`), unless the touch is
        // your hello: a recorded word here, a sentence below.
        var itsOwn: String?
        var touchWord = false
        if said.isEmpty, hello == nil, ruled == nil, speaks(), !silent, let about, let touch = Touch(about),
           let word = MomentRule.touchWord(touch, facts: Self.touchFacts(about, lineFacts), sinceLastMs: lastTouchWordAt.map { about.at - $0 },
                                           sinceLiftMs: Self.sinceLift(about, log)) {
            switch word {
            case .word(let meaning, let text):
                if let take = Voice.touch(meaning, first: heardTouches.contains(meaning) ? nil : text, face: choice, mood: moodID(log),
                                          strong: strong, temperament: style, avoiding: lastWords, never: never,
                                          resting: restBorrowed, in: pack, rng: &takes) {
                    said = [take]
                }
            case .sentence(let moment):
                itsOwn = sentence(at: moment, facts: lineFacts, mood: moodID(log) ?? pack.defaultMood, face: choice)
            }
            touchWord = !said.isEmpty || itsOwn != nil
        }
        let say = Moment.Say(takes: said)
        var sign: String?
        var show: String?
        if talk, let reply, let about {
            (sign, show) = replySign(reply, about, answers, log)
            // The board opens no drawer over the needs-you screen: the
            // sign answers alone then.
            if blocked() != nil { show = nil }
        } else if let ruled {
            // The rule's own sign, or none: a snub holds up nothing.
            sign = ruled.sign
        } else {
            // The idle beat's sign, or a caption the brain picked of those offered.
            sign = beat != nil ? holding : holding.flatMap { offered(now, log).contains($0) ? $0 : nil }
        }
        if case .day(let day)? = hello?.extra { sign = day }
        var reaction = Moment(say: say, mood: choice, loops: size.loops, sign: sign)
        reaction.answersTouch = about.flatMap(Touch.init) != nil
        reaction.gold = ruled?.gold
        reaction.mark = ruled?.mark
        if let sign { lastSign = sign }
        reaction.reply = replied?.played
        reaction.show = show
        reaction.greeting = hello?.whole == true
        if remembering != nil {
            reaction.low = true
            reaction.clip = Self.rememberClip
        }
        if ruled?.noticing != nil { reaction.low = true }
        // A skit's own clip, as its face starts, when the Moment has none:
        // any invite comes after it.
        if reaction.clip == nil { reaction.clip = ruled?.whim?.clip ?? ruled?.noticing?.clip ?? skit?.skit.clip }
        if let pick, let scene = Self.scenes[pick] {
            let (anim, outcome) = scene
            // Its scene and a finish's outcome, whose variation the device
            // picks: a turn's finish names whose turn it was, and says how
            // long it ran.
            reaction.anim = anim
            reaction.outcome = outcome
            // A notice isn't a turn's: it keeps its sign and reason.
            if notice == nil { reaction.who = who(about) }
            if outcome != nil { reaction.turn = turnMs(about).map { Moment.turn(lengthMs: $0) } }
        } else if let pick, let reply = Self.replyMoves[pick] {
            reaction.reply = reply
        }
        // You back from an away, with no move of the hello's own: it
        // greets you one of its ways (`MomentRule.Greeting`).
        if let hello, let about, about.type == .presence, reaction.anim == nil, reaction.reply == nil, reaction.clip == nil {
            reaction.clip = greeting(.hello(size: hello.size, mood: moodID(log)), at: about)
        } else if turnMs(about) != nil, MomentRule.namesTurn(lineFacts) {
            // A face for a finished turn names it too: the device marks
            // the turn it's about while it plays. A chat turn's doesn't.
            reaction.who = who(about)
        }
        // A finish that names no thread, a chat turn's or a question back:
        // its move alone, small, with nothing held up, of the brain's or
        // the face's.
        if MomentRule.finish(lineFacts) != nil, !MomentRule.namesTurn(lineFacts), notice == nil, ruled == nil, !talk {
            reaction.who = nil
            reaction.turn = nil
            reaction.sign = nil
        }
        // A finish that names its thread holds up nothing of the brain's:
        // the face holds up that name.
        if reaction.who != nil {
            reaction.sign = nil
        }
        // What it earned, on the sign that names it.
        var earnedSign: String?
        if let (source, xp) = earned(about) {
            switch source {
            case .turns where reaction.who != nil:
                reaction.xp = xp
            case .ships where reaction.who == nil && !reaction.low, .fixes where reaction.who == nil && !reaction.low:
                reaction.low = true
                earnedSign = source == .ships ? Self.shippedSign : Self.fixedSign
                reaction.sign = earnedSign
                reaction.xp = xp
            default:
                break
            }
        }
        // Why, for the person: the board shows the fact in its lane, unless
        // the strip already names the finished turn it's about.
        // Bringing up a note, the note is why, on the Mac: the board shows the line.
        let why = remembering.map { Narration(cause: Narration.remembers($0.note, name: pack.name)) }
            ?? notice.map { Narration(cause: Narration.noticed($0.fact), fact: $0.short) }
            ?? ruled?.noticing.map { Narration(cause: Narration.noticing($0.what, name: pack.name), fact: $0.short) } ?? reason(about)
        // A noticing's cause shows by its line, even where the line doesn't
        // say it: "they're all writing at once" by "mail: 3 in 10 min".
        if reaction.who == nil, remembering == nil {
            reaction.reason = why?.fact ?? (ruled?.noticing == nil ? moodMoved(now, log) : nil)
        }
        let pending = Pending()
        // The agent's line, after its finish: Boop's pick of what it offered,
        // held low in the face Boop shows, with the narration saying whose
        // words they were. Never in HISTORY: the brain never reads them.
        // What's behind the finish is a low Moment of its own, queued after
        // it to wait as long as it does, with a record of its own
        // (`following`): its facts, and its words for HISTORY.
        var spoken: Moment?
        var after: [String: JSONValue] = ["takes": .array([])]
        var afterSaid = ""
        func behind(_ words: String) -> Moment {
            var m = Moment(say: Moment.Say(takes: []), mood: choice, loops: 1, sign: words)
            m.low = true
            m.behindFinish = true
            return m
        }
        // Another agent's finish holds up its name alone, the board's own
        // sign: a line behind it would read as the front agent's.
        if reaction.outcome != nil, ruled == nil, !anothers, blocked() == nil, let card = offered(now),
           let line = MomentRule.offeredLine(card.lines, facts: lineFacts, face: choice, mood: moodID(log) ?? pack.defaultMood,
                                             room: NoteRules.signMax) {
            spoken = behind(line.says)
            spoken?.reason = reaction.who.map { "\($0.agent) offered it" }
            after["offered_line"] = true
            after["aside"] = .string(line.says)
            afterSaid = "After it, \(pack.name) held up the agent's words"
        }
        // A remark on the skit, as text: a finish names its thread and holds
        // up nothing else, so it's a low Moment after it, unless the agent
        // offered a line; any other skit holds it up as its sign, over the
        // dream's or with what happened while you were away, but not over
        // a special day's or anything held low.
        var remarked: String?
        let finishing = reaction.outcome != nil
        let room = finishing ? spoken == nil && !anothers
            : (reaction.sign == nil || about.flatMap(told) != nil) && !reaction.low
        let voiced = { (id: String) in self.voices(id, face: choice, mood: self.moodID(log)) && !silent }
        // Good night's sentence, in its bye's word's place.
        var sentence: String? = (ruled?.sentence ?? itsOwn).flatMap { voiced($0) ? $0 : nil }
        // A long wait gets a little bow or nod and a neutral thank-you.
        // Once the day's longer lines fade, just the word.
        if acknowledge, let about, !silent, inviting?.onCall() != true {
            let faded = fadedOut(about)
            let brief = slot != .quick || faded
            // A bright bounce only in a bright face, never in a low mood (`Fit`).
            let bright = Fit.bright.contains(choice) && choice != "smug" && !Fit.low(moodID(log))
            var roll = SplitMix64(seed: UInt64(bitPattern: about.at) &+ UInt64(about.seq))
            let clip = MomentRule.acknowledgement(answerKind, bright: bright && !brief, avoiding: lastThanks, rng: &roll)
            lastThanks = clip
            reaction.clip = clip
            if speaks() {
                let lines = Asides.pool(signs, moment: Asides.quick, slot: .quick, facts: lineFacts,
                                        mood: moodID(log) ?? pack.defaultMood, swears: false, quiet: self.talk() == .quiet,
                                        voiced: voiced).compactMap(\.take)
                let thanks = brief
                    ? Voice.thanks(sentences: faded ? [] : lines, face: choice, mood: moodID(log), avoiding: recentThanks + lastWords,
                                   in: pack, rng: &takes)
                    : Voice.acknowledgement(sentences: lines, kind: answerKind, face: choice, mood: moodID(log), avoiding: recentThanks + lastWords,
                                            resting: restBorrowed, in: pack, rng: &takes)
                if let take = thanks {
                    said = [take]
                    reaction.say = Moment.Say(takes: said)
                }
            }
        }
        if let skit, let about, room, let (id, words, take) = remark(for: skit.skit, about: about, facts: lineFacts, voiced: voiced) {
            sentence = hushedWin ? nil : take
            if finishing {
                spoken = behind(words)
                after[Normals.remarkFact] = .string(id)
                after["sign"] = .string(words)
                afterSaid = "After it, \(pack.name) held up a sign: \"\(words)\""
            } else {
                remarked = id
                reaction.sign = words
                sign = words
            }
            lastSign = words
        }
        // The pack's aside, where neither took the place (`Asides`): the
        // Moment's own low sign, a finish's or a check's, over a fix's. Its words never go to HISTORY, nor does a
        // check's: its record has them.
        var asided: String?
        // Its recorded sentence, where its row names one.
        var asideTake: String?
        var quietBack = false
        if ruled == nil, !talk, let about, finishing ? spoken == nil : (beat == nil && remembering == nil),
           let pick = packAside(skit: skit, slot: slot, about: about, facts: lineFacts, log: log,
                                voiced: voiced) {
            let aside = pick.text, moment = Asides.moment(skit: skit, slot: slot ?? .other, pushed: Self.pushed(about))
            // A routine moment speaks by its own rule; a small one less as the day's speech fades.
            let spent = routine ? !routineSays : Asides.small.contains(moment ?? "") && fadedOut(about)
            if sentence == nil, !spent, let take = pick.take, voiced(take) { sentence = take }
            if moment == Asides.back {
                // You back: the sentence only; its sign stays the remark's or
                // the dream's. One that doesn't speak greets with its move alone.
                quietBack = spent
            } else {
                // A finish's too: held low once its words end, its own sign
                // stands in for the one naming the turn, with its XP, so the
                // finish says it once (the board).
                // Another agent's keeps the name's sign, whatever is said.
                if !(finishing && anothers) {
                    reaction.low = true
                    reaction.sign = aside
                    sign = aside
                    asided = aside
                    asideTake = pick.take
                }
                lastSign = aside
            }
        }
        // Your making up with an upset: a stroke or your words took a step
        // off it and it holds, or ended it. Boop says so, low, and the
        // first time in an upset the line says what would help.
        if ruled == nil, asided == nil, spoken == nil, beat == nil, remembering == nil, skit == nil, let about,
           talk || Touch(about) != nil, let eased = eased(about, log) {
            let (moment, made) = Asides.makingUp(eased)
            if let pick = Asides.pick(signs, moment: moment, slot: slot ?? .other, facts: lineFacts.merging(made) { _, new in new },
                                      calendar: calendar(about), mood: eased.mood, swears: false, quiet: self.talk() == .quiet,
                                      voiced: voiced, avoiding: lastAsideRow, recent: recentSentences[moment] ?? [],
                                      preferred: preferSentence, rng: &asideRng) {
                lastAsideRow = pick.row
                if sentence == nil, let take = pick.take, voiced(take) { sentence = take }
                reaction.low = !talk
                reaction.sign = pick.text
                sign = pick.text
                asided = pick.text
                asideTake = pick.take
                lastSign = pick.text
            }
        }
        // The sentence the Moment shows, said whole by the board in its
        // skit's word's place (or, at a failed check or a push, where it
        // said nothing): voice and text are one choice.
        // A musing asks an invite too: the lean for a pet (`Skits.quiet`),
        // and as it leans it says so.
        // Which it asks is the action picked for this decision point, the
        // rules' or the brain's, or none (`Actions`).
        var invited = (skit?.skit ?? (beat?.kind == .musing ? Skits.quiet : nil)).map { at in
            let action = Actions.picked(answers, at: at, mood: moodID(log) ?? pack.defaultMood,
                                        newAsks: self.inviting?.newAsks() ?? false, busy: self.inviting?.busy(log.now) ?? false)
            // Asked lightly unless the feeling is strong: an ask the
            // feelings would only show, the brain's, is an offer too.
            let step = action.flatMap { action in about.flatMap { self.inviting?.step($0, action.id) } }
            return invite(for: Actions.asking(action, at: at), offer: step == .offer || step == .show)
        } ?? .nothing
        if case .asks(let invite) = invited, invite.pose == .lean, skit == nil, sentence == nil, speaks(), !silent {
            sentence = self.sentence(at: Asides.pet, facts: lineFacts, mood: moodID(log) ?? pack.defaultMood, face: choice)
        }
        if let sentence, let take = Voice.take(.sentence, meaning: sentence, kind: .phrase, face: choice, mood: moodID(log), avoiding: lastWords, in: pack, rng: &takes) {
            said = [take]
            reaction.say = Moment.Say(takes: said)
        } else if quietBack, sentence == nil {
            // A routine back: the move alone, in silence.
            said = []
            reaction.say = Moment.Say(takes: [])
        }
        // Full voice: at a finish the Mac says the agent's line, in the
        // board's take's place. Whether it's said is the pass's pick
        // (`LiveLines.question`); an hour's budget is over it
        // (`LiveLines.held`).
        // In one voice the mind is Boop's only voice: no agent's line.
        if let live, live.on(), !talk, !oneVoice(), let about, let lines = live.lines() {
            let loud = !live.hushed() && !silent
            if spoken != nil, after["offered_line"] != nil {
                let why = !LiveLines.says(answers, worth: LiveLines.worth(finish: lineFacts)) ? "the pick was to keep it"
                    : !loud ? "the Mac keeps quiet" : !live.speaks() ? "there's no live speech" : LiveLines.held(lines.said, at: live.wall(about.at))
                if let why {
                    live.log("full voice: the agent's line shows unsaid, \(why)")
                } else if let words = spoken?.sign {
                    reaction.aloud = words
                    after[LiveLines.fact] = .string(LiveLines.agentLine)
                    said = []
                    reaction.say = Moment.Say(takes: [])
                    lines.used(at: live.wall(about.at))
                    live.log("full voice: says the agent's line")
                }
            }
        }
        // A title changes only an existing recorded line. Preserve quiet,
        // special greetings, written lines, attention and the current face.
        if !said.isEmpty, !silent, !talk, self.talk() != .quiet, speaks(), blocked() == nil,
           inviting?.onCall() != true, live?.hushed() != true, reaction.aloud == nil,
           !reaction.greeting, reaction.gold == nil, let title = address() {
            let purpose: Voice.AddressMoment?
            if skit?.skit.id == Asides.back { purpose = .welcome }
            // Generic titles include "Yes!" and "On it". A decision can
            // be a refusal, and a question deserves its own reply.
            else if answerKind == nil, slot == .quick, reaction.clip != nil, let about, !fadedOut(about) { purpose = .thanks }
            else if skit?.skit.id == "win", reaction.outcome == "success" { purpose = .finish }
            else { purpose = nil }
            if let purpose, let take = addresses.pick(title, at: purpose, face: choice, mood: moodID(log), in: pack) {
                said = [take]
                reaction.say = Moment.Say(takes: said)
            }
        }
        // Keep the cue short, without a lead or title. It shares the
        // existing voice, mood, rotation and mute rules across all desks.
        if shortWin || hushedWin, reaction.outcome == "success", said.isEmpty, reaction.aloud == nil,
           !silent, speaks(), inviting?.onCall() != true, live?.hushed() != true,
           let word = Voice.take(.skit, meaning: "win", kind: .word, face: choice, mood: moodID(log), avoiding: lastWords,
                                 never: never, resting: restBorrowed, strong: strong, temperament: style, in: pack, rng: &takes) {
            said = [word]
            reaction.say = Moment.Say(takes: said)
        }
        // A sentence is said once: said aloud, the bubble has it, and the
        // sign is the Moment's own, a finish's mark, name and XP or what a
        // fix or a push earned, else none; with the Mac keeping quiet (the
        // volume at 0), the sign has it alone.
        if asided != nil, let first = said.first, first.part == .sentence, first.meaning == asideTake {
            if live?.hushed() == true {
                said = []
                reaction.say = Moment.Say(takes: [])
            } else {
                reaction.low = earnedSign != nil
                reaction.sign = earnedSign
                sign = earnedSign
                asided = nil
            }
        }
        // A routine moment that was let speak starts the rest for the next.
        var routineSaid = routineSays && !said.isEmpty
        // A noticing whose words are the mind's (one voice).
        var mindWords = false
        if touchWord, let first = said.first, let about {
            lastTouchWordAt = about.at
            heardTouches.insert(first.meaning)
        }
        // One answer: the face alone now, kept short so the mind's own
        // words and sign come right behind it.
        var statusLeft: StatusReply.Answer?
        let statusTakes = said
        if talk, reply == "status", let answer = reaction.sign, statusMinds() {
            statusLeft = StatusReply.Answer(sign: answer, show: reaction.show)
            reaction.sign = nil
            reaction.show = nil
            reaction.loops = 1
            sign = nil
        }
        // Shown only, one answer too: the mind's, a few seconds on. A hush
        // is answered at once, as it holds at once.
        var reserve: String?
        if talk, statusLeft == nil, let own = reaction.sign, reply != Self.hushReply, statusMinds(), !oneVoice() {
            reserve = own
            reaction.sign = nil
            reaction.loops = 1
            sign = nil
        }
        // What an idle beat brings up, as the record of the line that
        // said it has it: a notice and a remembered line rest by these.
        var brings: [String: JSONValue] = [:]
        if let notice {
            brings["notice"] = .string(notice.kind.rawValue)
            brings["notice_key"] = .string(notice.key)
        }
        if let remembering { brings["felt"] = .string(remembering.line) }
        // One voice: the decision above stands, and only its words leave.
        // Every word and sound of Boop's own voice is the mind's; this
        // Moment keeps the rest. The mind is woken where these words were.
        if oneVoice(), let about {
            let status: String? = if reply == "status" || hello.map({ if case .day = $0.extra { true } else { false } }) == true {
                reaction.sign
            } else {
                earnedSign
            }
            let voiced = !unheard && (!said.isEmpty || reaction.aloud != nil || spoken != nil || (reaction.sign != nil && reaction.sign != status))
            // The everyday wakes the mind only as often as it would speak.
            // What Boop noticed of your day (`Noticings`): the rules chose
            // that it notices, and its face, move and clip; its words are
            // the mind's, from the noticing's facts alone. Small talk is
            // routine. Your answer to an agent is not: its thanks is short,
            // and always worded.
            let noticing = ruled?.noticing
            // A win it cheers at wakes the mind each time, and the
            // speaking head alone keeps two from coming too close.
            let routineLike = !acknowledge && !MomentRule.cheers(about, facts: lineFacts) && (routine || shortWin || about.type == .prompt || noticing?.small == true)
            let room = !routineLike || routineRoom(at: about)
            // A high five asked (not offered) is always worded: the rules
            // and the feelings chose the moment, the mind says the ask.
            let highFive: Bool = if case .asks(let invite) = invited, invite.payoff == .highfive, !invite.offer { true } else { false }
            mindWords = noticing != nil
            if (voiced && room) || highFive {
                // Only words that will come start the rest: a win the head
                // keeps quiet at mustn't hold back the next.
                if voiced, room { routineSaid = routineLike && mindSpeaks(noticing?.wordsKind ?? .routine, log) }
                let context = notice.map { "\(pack.name) noticed: \($0.fact)" }
                    ?? remembering.map { "\(pack.name) remembers: \($0.note)" }
                toMind?(Withheld(about: about, routine: routineLike && !highFive, context: context,
                                 brings: brings.merging(beat.map { [IdleBeat.fact: .string($0.kind.rawValue)] } ?? [:]) { a, _ in a }, highFive: highFive,
                                 noticed: noticing.map { MindPage.noticed($0, name: pack.name) },
                                 kind: noticing?.wordsKind, takes: said))
            } else if Self.faceAlone(ruled, at: now), let work = workLine?(log) {
                toMind?(Withheld(about: about, routine: false, noticed: work, kind: .work))
            }
            brings = [:]
            said = []
            reaction.say = Moment.Say(takes: [])
            reaction.aloud = nil
            spoken = nil
            if asided != nil, status == nil { reaction.low = false }
            reaction.sign = status
            sign = status
            asided = nil
            remarked = nil
            if case .asks(var invite) = invited {
                invite.say = nil
                if highFive { invite.ms = max(invite.ms, Self.oneVoiceAskMs) }
                invited = .asks(invite)
            }
        }
        if let statusLeft, let about {
            toMind?(Withheld(about: about, routine: false, takes: oneVoice() ? statusTakes : [], status: statusLeft))
        }
        if let reserve, let about {
            var left = Withheld(about: about, routine: false)
            left.reserve = reserve
            toMind?(left)
        }
        rememberSpeech(said, skit: skit?.skit.id, quick: acknowledge)
        if routineSaid, let about { lastRoutineSaidAt = about.at }
        // A skit's invite, on the last Moment queued, so the pose comes
        // after the agent's line or the remark; the record of the Moment
        // that carries it says so, and what HISTORY reads.
        if case .asks(let invite) = invited {
            if spoken != nil { spoken?.invite = invite } else { reaction.invite = invite }
        }
        var invitedFacts: [String: JSONValue] = [:]
        switch invited {
        case .asks(let invite):
            invitedFacts[InviteLedger.askedFact] = .string(invite.pose.rawValue)
            if invite.offer { invitedFacts[InviteLedger.offerFact] = true }
        case .skipped(let pose): invitedFacts[InviteLedger.skippedFact] = .string(pose.rawValue)
        case .nothing: break
        }
        let thenInviting = { (m: Moment) in m.invite.map { ", then " + EventLine.inviting($0.pose, $0.touch) } ?? "" }
        queue(reaction, pending)
        following = nil
        if let spoken {
            let next = Pending()
            queue(spoken, next)
            following = (afterSaid + thenInviting(spoken) + ".", after.merging(invitedFacts) { _, new in new }, next)
        }
        // Asked to hush: quiet for a while, from here on.
        if reply == Self.hushReply { quiet(at) }
        if replied?.naps == true { nap(at) }
        // 4. What it started, as its line in HISTORY: in progress until
        // the device says how the reaction ended.
        let noticed: String? = ruled?.noticing.map { ": it noticed " + Narration.lowered(String($0.what.dropLast())) }
        let did = "\(pack.name) had \(Self.article(choice)) \(choice.replacingOccurrences(of: "_", with: " ")) moment (\(size.name))"
            + (pick.map { ", playing \(Self.article($0)) \($0)" }
                ?? replied?.did ?? ruled?.whim.map { ": on a whim, it \($0.did)" } ?? noticed ?? "")
        // The takes' ids in order, and the reply as it played, for the
        // tools to say what it did.
        let held: String = ((asided != nil ? "" : nil)
            ?? sign.map { ", holding up a sign: \"\($0)\"" } ?? "")
            + (show == StatusReply.drawer ? " and showing every agent" : "")
        let spoke: String = (reaction.say?.text.map { ", and said \"\($0)\"" } ?? "") + thenInviting(reaction) + "."
        var facts: [String: JSONValue] = ["takes": .array(said.map { .string($0.id) })]
        // A skit that played, whether it spoke or not (`takes` says): what
        // your usual counts the skits since a remark by.
        if let skit { facts["skit"] = .string(skit.skit.id) }
        if touchWord, !said.isEmpty { facts[Self.touchWordFact] = true }
        if routineSaid { facts[Self.routineSaidFact] = true }
        if let reply { facts["reply"] = .string(reply) }
        if let sign { facts["sign"] = .string(sign) }
        if let why { facts["reason"] = .string(why.reaction(face: choice, name: pack.name)) }
        // An idle beat that showed counts against the cap, by its kind;
        // what the memory keeps of each kind's rest reads the rest.
        if let beat, sign != nil { facts[IdleBeat.fact] = .string(beat.kind.rawValue) }
        // A whim counts against its own cap (`Whims.offered`).
        if let whim = ruled?.whim { facts[Whims.fact] = .string(whim.id) }
        // A working check-in's face alone: what a noticing needn't wait out.
        if Self.faceAlone(ruled, at: now) {
            facts[Self.checkInFaceFact] = true
        }
        // A noticing counts against its limits (`Noticings.played`), and
        // says the clip it played, which the line in HISTORY doesn't.
        if let n = ruled?.noticing {
            facts.merge(n.facts) { _, new in new }
            facts["clip"] = .string(n.clip)
            // In one voice it said nothing itself: its words, if any, are
            // the mind's line, which the speaking head counts instead.
            if mindWords { facts[Noticings.mindWordsFact] = true }
        }
        facts.merge(brings) { _, new in new }
        // A remark this Moment showed: what your usual counts the skits since by.
        if let remarked { facts[Normals.remarkFact] = .string(remarked) }
        // An aside it held up: what the counts read.
        if let asided { facts["aside"] = .string(asided) }
        // An invite this Moment asked, or skipped for the misses: what the
        // ledger reads.
        if spoken == nil { facts.merge(invitedFacts) { _, new in new } }
        return .started(did + held + spoke, pending, facts: facts)
    }

    /// Whether `ruled` is a working check-in's face and nothing more.
    static func faceAlone(_ ruled: Ruled?, at now: Event?) -> Bool {
        guard let ruled, let now else { return false }
        return isWorkingCheckIn(now) && ruled.sign == nil && ruled.whim == nil && ruled.noticing == nil
    }

    /// Whether another agent's finish plays whole, as the front agent's
    /// would, on the sign that names it: one the speaking head finds
    /// important (`Feelings.Speaking.kind`), and the one held back while an
    /// agent needed you, which plays once that clears.
    func playsWhole(_ about: Event, facts: [String: JSONValue]) -> Bool {
        facts[TranscriptView.missedFact] == true || Feelings.Speaking.kind(about, facts: facts, name: pack.name) == .always
    }

    /// Another agent's news, while the screen follows the front agent: nothing
    /// of its work stream (a check, a fix, a push), and a routine finish small
    /// and named, so the top line stays the front agent's: a nod for a win,
    /// a wince for a failure, no words, trophy or invite, and the board's
    /// sign naming it with what it earned. Nil for anything else, which
    /// plays as ever.
    func otherAgents(_ about: Event, slot: RulesBrain.Slot?, facts: [String: JSONValue], face: String) -> OutputResult? {
        guard MomentRule.namesTurn(facts), let finish = MomentRule.finish(facts), finish == .success || finish == .failure,
              let named = who(about) else { return nil }
        let won = finish == .success
        let mood = won ? face : Self.wince
        var m = Moment(say: Moment.Say(takes: []), mood: mood, loops: 1)
        m.reply = won ? "nod" : "wince"
        m.who = named
        m.outcome = won ? "success" : "failure"
        if won, let (source, xp) = earned(about), source == .turns { m.xp = xp }
        let pending = Pending()
        queue(m, pending)
        let did = "\(pack.name) had \(Self.article(mood)) \(mood.replacingOccurrences(of: "_", with: " ")) moment (small), "
            + (won ? "nodding at" : "wincing at") + " \(named.thread)'s finish."
        return .started(did, pending, facts: ["takes": .array([]), "other_agent": .string(named.thread)])
    }

    /// Whether a moment is about the work stream: a check failing or
    /// fixed, or a push.
    static func workStream(_ about: Event, slot: RulesBrain.Slot?) -> Bool {
        slot.map { [.checkFailed, .checkFailing, .checkFixed, .failing].contains($0) } == true || pushed(about)
    }

    /// The face for another agent's failure: a wince, never a cry.
    static let wince = "annoyed"

    /// What a reply holds up about `said`, what you said, and where the
    /// board shows the rest: for `status` the agents' facts, else of the
    /// reply's captions (`replyCaptions`) the one the brain likes best, or
    /// nothing where it picked none of them (`facts`);
    /// with no brain's pick among them, one of the pack's lines for it at
    /// random, never your words.
    func replySign(_ reply: String, _ said: Event, _ answers: Answers, _ log: LogView) -> (sign: String?, show: String?) {
        let tags = replyTags(said, log)
        let mine = reply == "status" ? [] : replyCaptions(said, log).filter { $0.replies.contains(reply) }.map(\.text)
        let answer = reply == "status" ? status(said) : nil
        let p = answers[Signs.questionKey]?.probabilities ?? [:]
        let liked = mine.filter { (p[$0] ?? 0) > 0 }.max { p[$0]! < p[$1]! }
        let sign = reply == "status" ? answer?.sign
            : answers[Signs.questionKey]?.choice == "facts" ? nil : liked ?? Signs.reply(replies, reply, calendar: tags, avoiding: lastSign, rng: &takes)
        return (sign, answer?.show)
    }
}
