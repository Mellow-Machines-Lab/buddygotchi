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
    /// The line Jev read for an event, whose facts say what it was to the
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
    var address: () -> (AddressTitle, AddressFrequency)? = { nil }
    var temperament: () -> Temperament? = { nil }
    private var addresses: Voice.AddressRotation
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
    /// Count spoken choices across the whole Fleet. A lead and its word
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
        }
        lastSign = lastSign ?? mine.last { $0["sign"] != nil }?["sign"]?.string
    }

    public init(queue: @escaping (Moment, Pending) -> Void, blocked: @escaping () -> String?,
                replyBlocked: (() -> String?)? = nil, who: @escaping (Event?) -> Moment.Who? = { _ in nil },
                turnMs: @escaping (Event?) -> Int64? = { _ in nil }, speaks: @escaping () -> Bool = { true },
                pack: CharacterPack = .active, signs: [TaggedLine] = [],
                calendar: @escaping (Event) -> [String] = { _ in [] }, replies: [TaggedLine] = [],
                status: @escaping (Event) -> StatusReply.Answer? = { _ in nil }, moment: @escaping (Event) -> [String] = { _ in [] },
                quiet: @escaping (_ at: Int64) -> Void = { _ in },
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

    /// The moment's tags a reply's sign may have, beside the calendar's.
    public static let momentTags = ["working", "waiting"]

    /// Whether `e` is something you said on push-to-talk, which a reply
    /// answers.
    static func isTalk(_ e: Event?) -> Bool { e?.type == .said }

    /// What a pass is about: its event, or for one forced from outside
    /// (a demo's), the latest that happened, but for push-to-talk's own
    /// listening after what you said, and the harness's.
    static func about(_ now: Event?, _ log: LogView) -> Event? {
        now ?? log.events.last { !$0.fromHarness && $0.type != .listen }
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

    /// Full voice (`LiveLines`): the night's lines and what was said, and
    /// what the Mac's side knows that the rules read. Nil, or `on` false,
    /// nothing here changes a Moment.
    public struct Live {
        public var on: () -> Bool
        /// The Mac keeps quiet now: on a call, as you talk, or at volume 0.
        /// The line still shows.
        public var hushed: () -> Bool
        /// The night's lines, once Boop's store is open.
        public var lines: () -> LiveLineStore?
        /// Boop's day and the wall clock at an event's time.
        public var day: (Int64) -> String
        public var wall: (Int64) -> Int64
        /// How many agents work now.
        public var working: (Int64) -> Int = { _ in 0 }
        /// The project of the last day you were here.
        public var yesterday: () -> String? = { nil }
        /// Whether Boop's day at an event's time is a Friday.
        public var friday: (Int64) -> Bool = { _ in false }
        public var log: (String) -> Void = { _ in }

        public init(on: @escaping () -> Bool, hushed: @escaping () -> Bool = { false }, lines: @escaping () -> LiveLineStore?,
                    day: @escaping (Int64) -> String, wall: @escaping (Int64) -> Int64 = { $0 }) {
            self.on = on
            self.hushed = hushed
            self.lines = lines
            self.day = day
            self.wall = wall
        }
    }
    public var live: Live?

    /// The moment `about` is for full voice (`LiveLines.kase`), by what's
    /// known before a face is picked, and with the idle `beat` once it is.
    func liveCase(_ about: Event, facts: [String: JSONValue], slot: RulesBrain.Slot?, ruled: Ruled?, beat: IdleBeat.Kind?,
                  log: LogView) -> LiveLines.Case? {
        guard let live, live.on(), let lines = live.lines() else { return nil }
        var at = LiveLines.At()
        // A Moment the rules make whole has no slot of its own: a finish's and a touch's still count.
        at.slot = slot ?? (ruled == nil && !Self.isTalk(about) ? RulesBrain.read(about, facts: facts).slot : nil)
        let tally = liveTally(about, facts: facts, live: live)
        at.failsInARow = tally.fails
        at.allQuiet = tally.quiet
        at.pushed = Self.pushed(about)
        at.putDown = about.type == .gesture && about.specificType == "putdown"
        if about.type == .world {
            if about.specificType == World.leagueKind { at.medal = (facts["place"]?.int ?? 9) <= 3 } else { at.boop = true }
        }
        at.friday = live.friday(about.at)
        if let r = remarking, let usual = r.normals()?.usual(before: about.seq, minutes: r.minutes) {
            at.minutes = r.minutes(about.at)
            at.usualStop = usual.stop
            at.usualFirst = usual.firstMinutes.count >= Remarks.daysNeeded ? Normals.median(usual.firstMinutes.map(Int64.init)).map(Int.init) : nil
            if MomentRule.finish(facts) == .success { at.run = usual.run }
        }
        at.firstToday = facts[TranscriptView.firstTodayFact] != nil
        at.goodNight = ruled?.night == true
        at.unlock = ruled != nil && about.type == .lock && about.phase == .end
        at.awayMs = facts["away_ms"]?.int ?? facts["since_last_ms"]?.int
        at.beat = beat
        at.lonely = moodID(log) == MoodOutput.missing
        at.movedTo = moodMoved(about, log) != nil ? moodID(log) : nil
        if about.type == .checkIn, about.specificType == "working" {
            at.workingMs = facts["working_ms"]?.int
            at.usualTurnMs = remarking.flatMap { r in r.normals().flatMap { Normals.median($0.usual(before: about.seq, minutes: r.minutes).turnsMs) } }
        }
        if about.type == .prompt {
            at.working = live.working(about.at)
            at.firstPrompt = lines.firstPrompt(day: live.day(about.at), seq: about.seq)
            at.project = facts["thread"]?.object?["name"]?.string
            at.yesterday = live.yesterday()
        }
        return LiveLines.kases(at).first { lines.line($0) != nil }
    }

    /// What full voice counts across events, once an event: the failed
    /// turns in a row, and whether a finish is the last of several agents'
    /// (two or more worked at a prompt since things were last quiet).
    var liveCounts = (seq: -1, fails: 0, peak: 0, quiet: false)

    func liveTally(_ about: Event, facts: [String: JSONValue], live: Live) -> (fails: Int, quiet: Bool) {
        guard about.seq != liveCounts.seq else { return (liveCounts.fails, liveCounts.quiet) }
        liveCounts.seq = about.seq
        liveCounts.quiet = false
        if about.type == .prompt {
            let working = live.working(about.at)
            liveCounts.peak = working <= 1 ? working : max(liveCounts.peak, working)
        }
        switch MomentRule.finish(facts) {
        case .failure?: liveCounts.fails += 1
        case .success?: liveCounts.fails = 0
        default: break
        }
        if MomentRule.finish(facts) != nil, live.working(about.at) == 0 {
            liveCounts.quiet = liveCounts.peak >= 2
            liveCounts.peak = 0
        }
        return (liveCounts.fails, liveCounts.quiet)
    }

    /// Whether full voice has a line due at this pass, and whether the
    /// rules find the moment worth saying it (`LiveLines.worth`): the
    /// agent's at a finish, or the night's for the moment this is. Nil with
    /// none due, with full voice off, or with the hour's budget spent.
    func liveDue(_ now: Event?, _ log: LogView) -> Bool? {
        guard let live, live.on(), let lines = live.lines(), let about = Self.about(now, log), !Self.isTalk(about),
              LiveLines.held(lines.said, at: live.wall(about.at)) == nil || Self.byHand(about) else { return nil }
        let facts = line(about)?.facts ?? [:]
        if MomentRule.finish(facts) != nil {
            guard let card = offered(now), !card.lines.isEmpty, MomentRule.namesTurn(facts) else { return nil }
            return LiveLines.worth(finish: facts)
        }
        let slot = self.slot(about, facts: facts, ruled: false)
        guard let kase = liveCase(about, facts: facts, slot: slot, ruled: nil, beat: beats(about, log, forced: now == nil).first?.kind, log: log),
              lines.line(kase) != nil else { return nil }
        return true
    }

    /// Your hand on Boop (a poke, a stroke, a shake, a pick-up): what it
    /// says then is free of the hour's budget, its lines come round again,
    /// and the pick is steered hard to saying it (`LiveLines.question`).
    static func byHand(_ about: Event) -> Bool { about.type == .poke || about.type == .gesture }

    /// When the last line was said, by the events' clock.
    var liveSaidAt: Int64 = -60_000

    /// The night's line due at `kase` now, or nil with why not noted: no
    /// line is left for it, or the rules hold it (`LiveLines.held`).
    func liveLine(_ kase: LiveLines.Case, about: Event) -> String? {
        let at = about.at
        // Never over a line still being said.
        guard let live, let lines = live.lines(), let words = lines.line(kase), at - liveSaidAt >= LiveLines.breathMs else { return nil }
        if !Self.byHand(about), let why = LiveLines.held(lines.said, at: live.wall(at)) {
            live.log("full voice: the \(kase.rawValue) line is held, \(why)")
            return nil
        }
        return words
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
    /// plays invites, nothing blocks the Moment and you're not on a call.
    func mayInvite(_ skit: Skit) -> InviteLedger? {
        guard skit.invite != nil, let inviting, inviting.board(), blocked() == nil, !inviting.onCall() else { return nil }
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
        // Follow the skit's existing language decision even when a
        // different face makes a milder sentence available.
        let rows = skit?.swears == true ? signs.filter { $0.tags.contains("swear") } : signs
        guard let pick = Asides.pick(rows, moment: moment, slot: slot, facts: facts, work: work, calendar: calendar, mood: mood,
                                     swears: skit?.swears ?? false, quiet: talk() == .quiet, voiced: voiced,
                                     avoiding: lastAsideRow, recent: recentSentences[moment] ?? [], preferred: preferSentence, rng: &asideRng)
        else { return nil }
        lastAsideRow = pick.row
        return pick
    }

    /// Whether `e` is a push that went out.
    static func pushed(_ e: Event) -> Bool { e.type == .act && e.specificType == "push" && e["passed"]?.bool == true }

    /// The texts the voice's takes of the sentence `id` say, in any face.
    func sentences(of id: String) -> [String] { Voice.texts(of: .sentence, meaning: id, in: pack) }

    /// Whether the board can say the sentence `id` whole in `face`: a
    /// board that speaks, with a take of it in that face. Nil `face`: in any.
    func voices(_ id: String, face: String?) -> Bool {
        speaks() && Voice.has(.sentence, meaning: id, face: face, in: pack)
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
    /// (`Remarks.pick`), in one of the pack's lines for it (`Signs.remark`),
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

    /// Below this, Jev is guessing at what you meant, and a `huh` beats a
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
        let meme = self.meme(Self.about(now, log))
        return faceAndSign(now: now, log: log).map { q in
            guard q.key == Self.emotionKey, let meme else { return q }
            return Question(key: q.key, text: q.text, about: q.about, judgeBy: q.judgeBy, options: q.options + [meme])
        } + (actionQuestion(now, log).map { [$0] } ?? [])
            + (liveDue(now, log).map { [LiveLines.question(worth: $0, name: pack.name, hand: Self.about(now, log).map(Self.byHand) ?? false)] } ?? [])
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
            let captions = replyCaptions(about)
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
    func replyCaptions(_ said: Event) -> [(text: String, replies: [String])] {
        let tags = replyTags(said)
        let phrases = Signs.phrases(of: said["words"]?.string ?? "", name: pack.name)
        let names = Self.replies(of: pack.name).map(\.name).flatMap { $0 == "huh" ? ["huh", "dunno"] : [$0] }
        var out: [(text: String, replies: [String])] = []
        for reply in names where reply != "status" {
            for text in Signs.replies(replies, reply, calendar: tags, phrases: phrases, avoiding: lastSign, turns: today()?.turns ?? 0) {
                if let i = out.firstIndex(where: { $0.text == text }) { out[i].replies.append(reply) } else { out.append((text, [reply])) }
            }
        }
        return out
    }

    /// The calendar's and the moment's tags a reply's sign may have at
    /// `said`: `working` and `waiting`.
    func replyTags(_ said: Event) -> [String] { calendar(said) + moment(said) }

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
                    quiet: talk() == .quiet, voiced: { self.voices($0, face: face) },
                    recent: recentSentences[moment] ?? [], preferred: preferSentence, rng: &asideRng)?.take
    }

    /// The fact of a Moment whose word answered a touch
    /// (`MomentRule.touchWord`): the day's speech doesn't count it.
    public static let touchWordFact = "touch_word"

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
        let face = RulesBrain.colour([whim.face], mood: mood, level: moodLevel(log), pack: pack).first { pack.isFace($0) }
        return Ruled(face: face ?? moodFace(log) ?? pack.restingFace(mood), size: MomentRule.small, whim: whim)
    }

    /// The Moment the rules make at `e`, whose line has `facts`, or nil
    /// where they make none: at your lock its bye and at your unlock its
    /// hello (`MomentRule.bye`, `hello`), at a working check-in its face in
    /// silence (`MomentRule.checkIn`), or in its mood's face the beat due
    /// there, held up (`IdleBeat.atWork`), and at another buddy's gesture a
    /// warm face and a sign that answers it (`MomentRule.world`).
    public func ruled(_ e: Event, facts: [String: JSONValue], log: LogView) -> Ruled? {
        recall(log)
        let mood = moodID(log) ?? pack.defaultMood
        let face = moodFace(log) ?? pack.restingFace(mood)
        switch e.type {
        case .lock?:
            let lock = e.phase == .start
            let usual = lock ? remarking.flatMap { r in r.normals().map { ($0.usual(before: e.seq, minutes: r.minutes), r.minutes(e.at)) } } : nil
            let wave = lock ? MomentRule.bye(sinceLastMs: facts["since_last_ms"]?.int, night: calendar(e).contains("night"),
                                             working: moment(e).contains("working"), mood: mood,
                                             stopping: usual.map { MomentRule.stopping(minutes: $0.1, usual: $0.0) } ?? false)
                : MomentRule.hello(e, facts: facts, mood: mood)?.wave ?? .slight
            let word = lock ? "bye" : "hello"
            switch wave {
            case .snub: return Ruled(face: face, size: MomentRule.small)
            case .slight:
                // An unlock after a while greets as a hello does, still small.
                let back = !lock && (facts["locked_ms"]?.int ?? 0) >= MomentRule.unlockWhileMs
                let kind: MomentRule.Greeting = lock ? .slightBye : back ? .hello(size: MomentRule.small, mood: mood) : .slightHello
                return Ruled(face: face, size: MomentRule.small, wave: Reply(word: word, played: greeting(kind, at: e), did: ", waving"))
            case .wave, .nap, .night:
                // Good night's signs are the night's own, whatever the hour
                // you stop at and whoever still works.
                let night = wave != .wave && lock
                let sign = night
                    ? Signs.reply(replies.filter { $0.tags.contains("night") }, word, calendar: ["night"], avoiding: lastSign,
                                  turns: today()?.turns ?? 0, rng: &takes)
                    : Signs.reply(replies, word, calendar: replyTags(e), avoiding: lastSign, turns: today()?.turns ?? 0, rng: &takes)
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
        // 1. Does Jev want a reaction at all, and with which face? Something
        // held up at an idle check-in with no face takes the mood's, small.
        var answers = answers
        let about = Self.about(now, log)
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
            let face = MomentRule.asks(lineFacts) ? "curious" : moodFace(log) ?? pack.defaultMood
            answers[Self.emotionKey] = Answer(choice: face)
        }
        if let slot, skit != nil || acknowledge || shortWin, !pack.isFace(answers[Self.emotionKey]?.choice ?? ""),
           let face = RulesBrain.colour(RulesBrain.faces[acknowledge ? .quick : slot] ?? [],
                                        mood: moodID(log) ?? pack.defaultMood, level: moodLevel(log), pack: pack).first {
            answers[Self.emotionKey] = Answer(choice: face)
        }
        // Full voice: a moment with a line due plays in the mood's face
        // when the brain picked none.
        if !pack.isFace(answers[Self.emotionKey]?.choice ?? ""), let about, !talk,
           LiveLines.says(answers, worth: true),
           let kase = liveCase(about, facts: lineFacts, slot: slot, ruled: ruled, beat: nil, log: log),
           liveLine(kase, about: about) != nil, let face = moodFace(log) {
            answers[Self.emotionKey] = Answer(choice: face)
        }
        guard let proposed = answers[Self.emotionKey]?.choice, pack.isFace(proposed) else {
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
        // MoodOutput has now applied the pass (including any Jev decision).
        // Resolve once, before picking takes, recording history or queuing a
        // second sign. A desk pose may have been chosen before the event.
        let recovery = about.flatMap { talk || Touch($0) != nil ? eased($0, log) : nil }
        let current = moodID(log) ?? moodFace(log).flatMap(pack.settled) ?? pack.defaultMood
        let level = moodLevel(log)
        let choice: String
        if let recovery, recovery.left > 0 {
            choice = pack.restingFace(recovery.mood, level: recovery.left)
        } else if recovery != nil || (current == pack.defaultMood && about.flatMap({ moodMoved($0, log) }) != nil) {
            choice = pack.restingFace(current, level: level)
        } else {
            choice = pack.reactionFace(proposed, mood: current, level: level)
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
        let noticing = beat?.notice, remembering = beat?.remembered
        // At a notice it looks up at you first, so it's no quiet face.
        let pick = noticing.map { _ in Self.noticeScene } ?? moved
        let silent = self.silent(size, move: pick)
        // What it says, only where a rule says so: to what you said, and at
        // a lock's real wave, the reply's own words, in this face; at a
        // skit, one of the skit's takes, a swear when it swears: the one
        // the brain picked, if this face has it.
        var said: [Take] = []
        recall(log)
        let never = self.never(about, slot: slot)
        // The day's speech fades (`Remarks.speaks`): the more Boop has
        // said today, the less often a small moment or a routine win
        // (`Asides.routineWin`) speaks at length. A faded win gets just
        // one word after we know whether a live line will play.
        let fadedOut = { (about: Event) in
            !Remarks.speaks(spokenToday: self.remarking.flatMap { r in r.normals()?.usual(before: about.seq, minutes: r.minutes).spokenToday } ?? 0,
                            seq: about.seq)
        }
        let hushedWin = Asides.routineWin(skit: skit, slot: slot ?? .other, facts: lineFacts) && (about.map(fadedOut) ?? false)
        if speaks(), !silent {
            let take: Take?
            if let reply, talk || ruled?.saysWave == true, let about {
                let target = talk ? MomentRule.replySize(reply, base: base, quiet: self.talk() == .quiet,
                                                         strong: strong, rng: &takes) : base
                let tags = ruled?.night == true ? ["night"] : replyTags(about)
                take = Voice.reply(reply, kind: Self.sizes[target].kind, face: choice, strong: strong, temperament: style,
                                   tags: tags, words: about["words"]?.string ?? "", avoiding: lastWords, never: never,
                                   resting: restBorrowed, in: pack, rng: &takes)
                if take?.kind == .phrase { size = Self.sizes[target] }
            } else if let skit, slot != nil, about != nil, !hushedWin {
                take = Voice.take(.skit, meaning: skit.skit.id, kind: skit.swears ? .swear : size.kind, face: choice,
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
           let lead = Voice.lead(before: word, face: choice, avoiding: lastWords, resting: restBorrowed, in: pack, rng: &takes) {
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
                if let take = Voice.touch(meaning, first: heardTouches.contains(meaning) ? nil : text, face: choice,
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
            (sign, show) = replySign(reply, about, answers)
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
        // A skit's own clip, as its face starts, when the Moment has none:
        // any invite comes after it.
        if reaction.clip == nil { reaction.clip = ruled?.whim?.clip ?? skit?.skit.clip }
        if let pick, let scene = Self.scenes[pick] {
            let (anim, outcome) = scene
            // Its scene and a finish's outcome, whose variation the device
            // picks: a turn's finish names whose turn it was, and says how
            // long it ran.
            reaction.anim = anim
            reaction.outcome = outcome
            // A notice isn't a turn's: it keeps its sign and reason.
            if noticing == nil { reaction.who = who(about) }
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
        if MomentRule.finish(lineFacts) != nil, !MomentRule.namesTurn(lineFacts), noticing == nil, ruled == nil, !talk {
            // A nod, wince or tilt belongs to this desk even though it
            // carries no thread sign or tap target on the board.
            if reaction.reply != nil { reaction.desk = who(about)?.opens }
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
        if let (source, xp) = earned(about) {
            switch source {
            case .turns where reaction.who != nil:
                reaction.xp = xp
            case .ships where reaction.who == nil && !reaction.low, .fixes where reaction.who == nil && !reaction.low:
                reaction.low = true
                reaction.sign = source == .ships ? Self.shippedSign : Self.fixedSign
                reaction.xp = xp
            default:
                break
            }
        }
        // Why, for the person: the board shows the fact in its lane, unless
        // the strip already names the finished turn it's about.
        // Bringing up a note, the note is why, on the Mac: the board shows the line.
        let why = remembering.map { Narration(cause: Narration.remembers($0.note, name: pack.name)) }
            ?? noticing.map { Narration(cause: Narration.noticed($0.fact), fact: $0.short) } ?? reason(about)
        if reaction.who == nil, remembering == nil { reaction.reason = why?.fact ?? moodMoved(now, log) }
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
        if reaction.outcome != nil, ruled == nil, blocked() == nil, let card = offered(now),
           let line = MomentRule.offeredLine(card.lines, facts: lineFacts, face: choice, mood: moodID(log) ?? pack.defaultMood,
                                             room: MemoryPipeline.signMax) {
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
        let room = finishing ? spoken == nil
            : (reaction.sign == nil || about.flatMap(told) != nil) && !reaction.low
        let voiced = { (id: String) in self.voices(id, face: choice) && !silent }
        // Good night's sentence, in its bye's word's place.
        var sentence: String? = (ruled?.sentence ?? itsOwn).flatMap { voiced($0) ? $0 : nil }
        // A long wait gets a little bow or nod and a neutral thank-you.
        // Once the day's longer lines fade, just the word.
        if acknowledge, let about, !silent, inviting?.onCall() != true {
            let faded = fadedOut(about)
            let brief = slot != .quick || faded
            let bright = ["pleased", "happy", "affectionate", "amused", "excited", "proud", "mischievous"].contains(choice)
            var roll = SplitMix64(seed: UInt64(bitPattern: about.at) &+ UInt64(about.seq))
            let clip = MomentRule.acknowledgement(answerKind, bright: bright && !brief, avoiding: lastThanks, rng: &roll)
            lastThanks = clip
            reaction.clip = clip
            reaction.desk = who(about)?.opens
            if speaks() {
                let lines = Asides.pool(signs, moment: Asides.quick, slot: .quick, facts: lineFacts,
                                        mood: moodID(log) ?? pack.defaultMood, swears: false, quiet: self.talk() == .quiet,
                                        voiced: voiced).compactMap(\.take)
                let thanks = brief
                    ? Voice.thanks(sentences: faded ? [] : lines, face: choice, avoiding: recentThanks + lastWords,
                                   in: pack, rng: &takes)
                    : Voice.acknowledgement(sentences: lines, kind: answerKind, face: choice, avoiding: recentThanks + lastWords,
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
        // The pack's aside, where neither took the place (`Asides`): a
        // finish's behind it, held low; a check's as the Moment's own low
        // sign, over a fix's. Its words never go to HISTORY, nor does a
        // check's: its record has them.
        var asided: String?
        let sworn = skit?.swears == true && said.contains { $0.kind == .swear }
        if ruled == nil, !talk, let about, finishing ? spoken == nil : (beat == nil && remembering == nil),
           let pick = packAside(skit: skit, slot: slot, about: about, facts: lineFacts, log: log,
                                voiced: voiced) {
            let aside = pick.text
            // A small moment and a routine win speak less as the day's speech fades.
            let spent = hushedWin || Asides.small.contains(Asides.moment(skit: skit, slot: slot ?? .other, pushed: Self.pushed(about)) ?? "")
                && fadedOut(about)
            // Keep the second failed check a silent beat, including when
            // its new mood rules out the original voiceless deadpan face.
            let secondCheck = slot == .checkFailing && lineFacts["failed_before"]?.int == 1
            if sentence == nil, !spent, !secondCheck, !sworn, let take = pick.take, voiced(take) { sentence = take }
            if Asides.moment(skit: skit, slot: slot ?? .other) == Asides.back {
                // You back: the sentence only; its sign stays the remark's or the dream's.
            } else if finishing {
                spoken = behind(aside)
                after["aside"] = .string(aside)
                after["sign"] = .string(aside)
                afterSaid = "After it, \(pack.name) held up an aside about it"
            } else {
                reaction.low = true
                reaction.sign = aside
                sign = aside
                asided = aside
            }
            if Asides.moment(skit: skit, slot: slot ?? .other) != Asides.back { lastSign = aside }
        }
        // Your making up with an upset: a stroke or your words took a step
        // off it and it holds, or ended it. Boop says so, low, and the
        // first time in an upset the line says what would help.
        if ruled == nil, asided == nil, spoken == nil, beat == nil, remembering == nil, skit == nil, let about,
           let eased = recovery {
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
                lastSign = pick.text
            }
        }
        // The sentence the Moment shows, said whole by the board in its
        // skit's word's place (or, at a failed check or a push, where it
        // said nothing): voice and text are one choice.
        // A musing asks an invite too: the lean for a pet (`Skits.quiet`),
        // and as it leans it says so.
        // Which it asks is the action picked for this decision point, the
        // rules' or Jev's, or none (`Actions`).
        let invited = (skit?.skit ?? (beat?.kind == .musing ? Skits.quiet : nil)).map { at in
            let action = Actions.picked(answers, at: at, mood: moodID(log) ?? pack.defaultMood,
                                        newAsks: self.inviting?.newAsks() ?? false, busy: self.inviting?.busy(log.now) ?? false)
            // Asked lightly unless the feeling is strong: an ask the
            // feelings would only show, Jev's, is an offer too.
            let step = action.flatMap { action in about.flatMap { self.inviting?.step($0, action.id) } }
            return invite(for: Actions.asking(action, at: at), offer: step == .offer || step == .show)
        } ?? .nothing
        if case .asks(let invite) = invited, invite.pose == .lean, skit == nil, sentence == nil, speaks(), !silent {
            sentence = self.sentence(at: Asides.pet, facts: lineFacts, mood: moodID(log) ?? pack.defaultMood, face: choice)
        }
        if let sentence, let take = Voice.take(.sentence, meaning: sentence, kind: .phrase, face: choice, avoiding: lastWords, in: pack, rng: &takes) {
            said = [take]
            reaction.say = Moment.Say(takes: said)
        }
        // Full voice: the Mac says a line written for you, in the board's
        // take's place. At a finish the agent's line; at one of the
        // night's moments its line, held low, taken once. Whether it's
        // said is the pass's pick (`LiveLines.question`), the rules' or
        // Jev's, and the rules' own measure where no pass asks; an hour's
        // budget is over them (`LiveLines.held`). Never over a special
        // day's sign, a remembered note or what names a turn. Its words
        // stay out of HISTORY, as an aside's do.
        var lived: String?
        if let live, live.on(), !talk, let about, let lines = live.lines() {
            let loud = !live.hushed() && !silent
            var special = false
            if case .day? = hello?.extra { special = true }
            if spoken != nil, after["offered_line"] != nil {
                let why = !LiveLines.says(answers, worth: LiveLines.worth(finish: lineFacts)) ? "the pick was to keep it"
                    : !loud ? "the Mac keeps quiet" : LiveLines.held(lines.said, at: live.wall(about.at))
                if let why {
                    live.log("full voice: the agent's line shows unsaid, \(why)")
                } else if let words = spoken?.sign {
                    reaction.aloud = words
                    after[LiveLines.fact] = .string(LiveLines.agentLine)
                    said = []
                    reaction.say = Moment.Say(takes: [])
                    lines.used(nil, at: live.wall(about.at))
                    liveSaidAt = about.at
                    live.log("full voice: says the agent's line")
                }
            } else if finishing, ruled == nil, blocked() == nil, LiveLines.says(answers, worth: true),
                      let kase = liveCase(about, facts: lineFacts, slot: slot, ruled: ruled, beat: nil, log: log),
                      LiveLines.Case.behind.contains(kase), let words = liveLine(kase, about: about) {
                // A finish that turned the mood, with no line from the agent: how
                // Boop feels now, behind the finish, in a remark's or an aside's place.
                var behind = behind(words)
                behind.invite = spoken?.invite
                spoken = behind
                after = ["takes": .array([]), "aside": .string(words), LiveLines.fact: .string(kase.rawValue)]
                afterSaid = "After it, \(pack.name) said a line of its own"
                if loud {
                    reaction.aloud = words
                    said = []
                    reaction.say = Moment.Say(takes: [])
                }
                lines.used(kase, at: live.wall(about.at), free: Self.byHand(about))
                if loud { liveSaidAt = about.at }
                live.log("full voice: \(loud ? "says" : "shows, unsaid,") the \(kase.rawValue) line")
            } else if !finishing, recovery == nil, spoken == nil, remembering == nil, noticing == nil, !special, blocked() == nil,
                      loud || (reaction.who == nil && reaction.gold == nil),
                      LiveLines.says(answers, worth: true),
                      let kase = liveCase(about, facts: lineFacts, slot: slot, ruled: ruled, beat: beat?.kind, log: log),
                      let words = liveLine(kase, about: about) {
                // Gold words (a medal's) and the turn a Moment names stay shown: the line is only said.
                if reaction.gold == nil, reaction.who == nil {
                    reaction.low = true
                    reaction.sign = words
                    sign = words
                    lastSign = words
                }
                asided = words
                lived = kase.rawValue
                if loud {
                    reaction.aloud = words
                    said = []
                    reaction.say = Moment.Say(takes: [])
                }
                lines.used(kase, at: live.wall(about.at), free: Self.byHand(about))
                if loud { liveSaidAt = about.at }
                live.log("full voice: \(loud ? "says" : "shows, unsaid,") the \(kase.rawValue) line")
            }
        }
        // A title changes only an existing recorded line. Preserve quiet,
        // special greetings, written lines, attention and the current face.
        if !said.isEmpty, !silent, !talk, self.talk() != .quiet, speaks(), blocked() == nil,
           inviting?.onCall() != true, live?.hushed() != true, reaction.aloud == nil,
           lived == nil, !reaction.greeting, reaction.gold == nil, let (title, frequency) = address() {
            let purpose: Voice.AddressMoment?
            if skit?.skit.id == Asides.back { purpose = .welcome }
            // Generic titles include "Yes!" and "On it". A decision can
            // be a refusal, and a question deserves its own reply.
            else if answerKind == nil, slot == .quick, reaction.clip != nil, let about, !fadedOut(about) { purpose = .thanks }
            else if skit?.skit.id == "win", reaction.outcome == "success" { purpose = .finish }
            else { purpose = nil }
            if let purpose, let take = addresses.pick(title, frequency: frequency, at: purpose, face: choice, in: pack) {
                said = [take]
                reaction.say = Moment.Say(takes: said)
            }
        }
        // Keep the cue short, without a lead or title. It shares the
        // existing voice, mood, rotation and mute rules across all desks.
        if shortWin || hushedWin, reaction.outcome == "success", said.isEmpty, reaction.aloud == nil,
           !silent, speaks(), inviting?.onCall() != true, live?.hushed() != true,
           let word = Voice.take(.skit, meaning: "win", kind: .word, face: choice, avoiding: lastWords,
                                 never: never, resting: restBorrowed, strong: strong, temperament: style, in: pack, rng: &takes) {
            said = [word]
            reaction.say = Moment.Say(takes: said)
        }
        rememberSpeech(said, skit: skit?.skit.id, quick: acknowledge)
        if touchWord, let first = said.first, let about {
            lastTouchWordAt = about.at
            heardTouches.insert(first.meaning)
        }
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
        // One name on the screen: the pack's aside behind a finish names
        // the turn itself ("{what}: done."), so the finish before it doesn't.
        if spoken != nil, after["sign"] != nil, after["aside"] != nil, reaction.outcome != nil {
            reaction.desk = reaction.who?.opens
            reaction.who = nil
        }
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
        let did = "\(pack.name) had \(Self.article(choice)) \(choice.replacingOccurrences(of: "_", with: " ")) moment (\(size.name))"
            + (pick.map { ", playing \(Self.article($0)) \($0)" }
                ?? replied?.did ?? ruled?.whim.map { ": on a whim, it \($0.did)" } ?? "")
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
        if let reply { facts["reply"] = .string(reply) }
        if let sign { facts["sign"] = .string(sign) }
        if let why { facts["reason"] = .string(why.reaction(face: choice, name: pack.name)) }
        // An idle beat that showed counts against the cap, by its kind;
        // what the memory keeps of each kind's rest reads the rest.
        if let beat, sign != nil { facts[IdleBeat.fact] = .string(beat.kind.rawValue) }
        // A whim counts against its own cap (`Whims.offered`).
        if let whim = ruled?.whim { facts[Whims.fact] = .string(whim.id) }
        if let noticing {
            facts["notice"] = .string(noticing.kind.rawValue)
            facts["notice_key"] = .string(noticing.key)
        }
        if let remembering { facts["felt"] = .string(remembering.line) }
        // A remark this Moment showed: what your usual counts the skits since by.
        if let remarked { facts[Normals.remarkFact] = .string(remarked) }
        // An aside it held up: what the counts read.
        if let asided { facts["aside"] = .string(asided) }
        if let lived { facts[LiveLines.fact] = .string(lived) }
        // An invite this Moment asked, or skipped for the misses: what the
        // ledger reads.
        if spoken == nil { facts.merge(invitedFacts) { _, new in new } }
        return .started(did + held + spoke, pending, facts: facts)
    }

    /// What a reply holds up about `said`, what you said, and where the
    /// board shows the rest: for `status` the agents' facts, else of the
    /// reply's captions (`replyCaptions`) the one the brain likes best;
    /// with no brain's pick among them, one of the pack's lines for it at
    /// random, never your words.
    func replySign(_ reply: String, _ said: Event, _ answers: Answers) -> (sign: String?, show: String?) {
        let tags = replyTags(said)
        let mine = reply == "status" ? [] : replyCaptions(said).filter { $0.replies.contains(reply) }.map(\.text)
        let answer = reply == "status" ? status(said) : nil
        let p = answers[Signs.questionKey]?.probabilities ?? [:]
        let liked = mine.filter { (p[$0] ?? 0) > 0 }.max { p[$0]! < p[$1]! }
        let sign = reply == "status" ? answer?.sign
            : liked ?? Signs.reply(replies, reply, calendar: tags, avoiding: lastSign, rng: &takes)
        return (sign, answer?.show)
    }
}
