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
/// where a rule gives it room (`LineRoom`). The answers say what the line is
/// for and how long it is (`Decision.purpose`, `length`), and
/// `RecordingSearch` finds the recording that is true and closest to that,
/// in the face shown, or none, and then the face plays in silence. A
/// reply's sign is one of the pack's lines for
/// it, which may play back your words, and a status reply's the agents'
/// facts, never guessed. At an idle check-in the one thing it may hold up
/// is dealt by code (`IdleBeat`), and the sign's question is only whether.
/// A skit's Moment plays the skit's clip as its face starts, if it has one.
/// After a skit it may invite one touch, once the rest has played, as
/// the invite ledger allows (`invite(for:)`, `InviteLedger`). A skit
/// may carry a remark too, as text: how now differs from your usual
/// (`remark(for:about:facts:)`, `Remarks`). All of it is one Moment, with one record.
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
    /// What a pass decides about a Moment, each in its own file.
    var decisions = Decisions.all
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
    /// finished none.
    let turnMs: (Event?) -> Int64?
    /// Whether the device plays the takes Voice picks from: false while its
    /// card has another pack, or none, and then Boop says
    /// nothing.
    let speaks: () -> Bool
    /// The pack's sign captions (`sign-lines/everyday.md`), and the calendar's tags at an
    /// event: a prompt's reading may get a sign (`Signs`).
    let signs: [TaggedLine]
    /// What it does at the small moments (`steering/manners.md`).
    let manners: Manners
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
    /// The pack's dream signs (`sign-lines/dreams.md`): a hello that tells the dream
    /// holds up one of those its tags fit.
    let dreams: [TaggedLine]
    /// Your hello at an event, by its line (`MomentRule.hello`), or nil.
    func hello(_ e: Event, mood: String? = nil) -> MomentRule.Hello? {
        MomentRule.hello(e, facts: line(e)?.facts ?? [:], mood: mood, manners: manners)
    }
    /// The words of the special day an event's hello may greet, or nil on any other.
    func specialDay(_ e: Event) -> String? {
        if case .day(let words)? = hello(e)?.extra { return words }
        return nil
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
    func moodNow(_ log: LogView) -> String { moodID(log) ?? pack.defaultMood }
    /// The day so far, for `{turns}` in a reply's line.
    let today: () -> MemoryReader.Tallies?
    /// Its lasting mood's level now (from 1; `MoodLevel`), for the face a
    /// skit plays in when the brain picked none.
    let moodLevel: (LogView) -> Int
    /// What your making up at an event did to an upset (`MoodOutput.eased`):
    /// its answer is an aside (`Asides.makingUp`).
    let eased: (Event, LogView) -> MoodOutput.Eased?

    /// The replies that say your words to it were rude, and that ask it
    /// to be quiet for a while.
    static let rudeReply = "ouch", hushReply = "hush"
    /// Boop heard you, with no answer to give: an "mm-hm", and the board's nod.
    static let listenReply = "listen", listenClip = "nod"
    /// The tag of a reply that says no word aloud, only its sign.
    static let silentTag = "silent"

    /// Whether `e` is an idle check-in, or a working one.
    static func isCheckIn(_ e: Event) -> Bool { e.type == .checkIn && e.specificType == "check_in" }
    static func isWorkingCheckIn(_ e: Event) -> Bool { e.type == .checkIn && e.specificType == "working" }

    /// The idle beat at `about` as it's offered: the one dealt, with a few
    /// of its signs for the question, never the last sign held up while
    /// another fits. A pass `forced` from outside
    /// is offered every beat there is, with all its signs, to name one. At
    /// a working check-in, the one the rules hold up (`ruled`).
    func beats(_ about: Event?, _ log: LogView, forced: Bool = false) -> [IdleBeat.Candidate] {
        guard let about, Self.isCheckIn(about) || Self.isWorkingCheckIn(about) else { return [] }
        let all = idleBeat(about, log, forced)
        if forced { return all }
        recall(log)
        return all.prefix(1).compactMap { beat in
            var beat = beat
            beat.signs = Array(Self.unrepeated(beat.signs, last: lastSign).prefix(IdleBeat.mostOffered))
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

    /// What a reply holds up (`sign-lines/replies.md`), and for a `status` one about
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
    /// The chance in what it says. The seed is the caller's: a launch's is
    /// its own (`Runtime.BuddySetup`), so no two launches say the same order.
    var takes: SplitMix64
    var address: () -> AddressTitle? = { nil }
    var temperament: () -> Temperament? = { nil }
    var addresses: AddressRotation
    /// The way it last said hello and goodbye (`MomentRule.Greeting`), neither
    /// played twice running. They're apart: a lock's wave between two
    /// unlocks doesn't make it forget how it said hello.
    var lastHello: String?, lastBye: String?
    /// What Boop said last, which it doesn't say again while another line fits.
    var lately = RecordingSearch.Lately()
    /// Ranks the lines by meaning (`RecordingMatch`), or nil for none, as the
    /// evals and the tests have it.
    var meaning: () -> RecordingMatch? = { nil }
    var lastThanks: String?
    /// When it last thanked you in words, for the pack's `again`.
    var lastThankedAt: Int64?

    /// The way it greets now, at `e`: one of `kind`'s, by the event's own roll.
    func greeting(_ kind: MomentRule.Greeting, at e: Event) -> String {
        var rng = SplitMix64(seed: UInt64(bitPattern: e.at) &+ UInt64(e.seq))
        let clip = kind.clip(avoiding: kind.leaves ? lastBye : lastHello, roll: rng.next() >> 16,
                             quiet: talk() == .quiet || inviting?.onCall() == true)
        if kind.leaves { lastBye = clip } else { lastHello = clip }
        return clip
    }
    /// The last word a touch got, and when, which the next waits a while
    /// after (`MomentRule.touchWord`). What it was is lost at a relaunch.
    var lastTouchWord: (at: Int64, fact: Fact?)?
    /// When a touch last got a word or a sound.
    var lastTouchHeardAt: Int64?
    /// When a routine moment last spoke (`Asides.routineSays`), which the
    /// next routine one waits a while after.
    var lastRoutineSaidAt: Int64?
    /// When it last said anything, which a win's one word waits a while
    /// after (`Asides.winWordSays`), and when a push last spoke.
    var lastSaidAt: Int64?, lastShipSaidAt: Int64?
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
            lately.say(said)
            if event[Self.touchWordFact]?.bool == true, !said.isEmpty, event.at <= log.now { lastTouchWord = (event.at, nil) }
            if event[Self.routineSaidFact]?.bool == true, event.at <= log.now { lastRoutineSaidAt = event.at }
            if !said.isEmpty, event.at <= log.now { spoke(at: event.at, about: event.about.flatMap { log.event($0) }) }
        }
        lastSign = lastSign ?? mine.last { $0["sign"] != nil }?["sign"]?.string
    }

    /// Boop said something at `at`, about `about`.
    func spoke(at: Int64, about: Event?) {
        lastSaidAt = at
        if about.map(Self.pushed) == true { lastShipSaidAt = at }
    }

    public init(queue: @escaping (Moment, Pending) -> Void, blocked: @escaping () -> String?,
                replyBlocked: (() -> String?)? = nil, who: @escaping (Event?) -> Moment.Who? = { _ in nil },
                turnMs: @escaping (Event?) -> Int64? = { _ in nil }, speaks: @escaping () -> Bool = { true },
                pack: CharacterPack = .active, signs: [TaggedLine] = [], manners: Manners? = nil,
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
        addresses = AddressRotation(seed: seed ^ 0xADD2)
        asideRng = SplitMix64(seed: seed ^ 0x11E5)
        self.pack = pack
        self.queue = queue
        self.blocked = blocked
        self.replyBlocked = replyBlocked
        self.who = who
        self.turnMs = turnMs
        self.speaks = speaks
        self.signs = signs
        self.manners = manners ?? pack.manners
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

    /// The reply `react.reply` picked of what you said: `huh` when its
    /// answer is missing, below the floor or not a reply, since Boop
    /// answers what you said with something, and a guess at what you meant
    /// is worse.
    public static func reply(_ answers: Answers) -> String {
        pick(answers, replyKey, replies) ?? "huh"
    }

    /// How `reply` plays to the words `read`: a `huh` is a shrug at a
    /// question (`dunno`), a nod that says go on at something you told it
    /// (`listen`), and a head tilt only at words that make no sense.
    static func played(_ reply: String, as read: SaidWords.Reading) -> String {
        guard reply == "huh" else { return reply }
        return ["dunno", listenReply].contains(read.reply) ? read.reply : read.miss
    }

    /// What the pack's table makes of what you said at `e` (`steering/words.md`).
    func heard(_ e: Event) -> SaidWords.Reading {
        Self.heldOff(e) ? RulesDecision.Words.heldOff : RulesDecision.Words.reading(e["words"]?.string ?? "", facts: line(e)?.facts ?? [:])
    }

    /// The board's reply for a slight wave, a small hello or bye: a
    /// slighter motion than `bye` or `hello`, the pack's `reply-wave` clip.
    public static let wave = "wave"

    /// What it plays at a notice: it looks up at you.
    public static let noticeScene = "notice"

    /// The clip it plays bringing up what it remembers: the pack's
    /// `reply-remember`.
    public static let rememberClip = "remember"
    /// The low signs a ship and a fix hold up, with what they earned: the
    /// fix's names its check.
    public static let shippedSign = "shipped"
    public static func fixedSign(_ topic: String?) -> String { topic.map { "\($0) fixed" } ?? "fixed!" }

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

    /// The moment's tags a reply's sign may have, beside the calendar's and
    /// those of what you said (`SaidWords.Reading.tags`).
    public static let momentTags = ["working", "waiting", lowTag]

    /// Whether `e` is something you said on push-to-talk, which a reply
    /// answers.
    static func isTalk(_ e: Event?) -> Bool { e?.type == .said }
    /// You held a request away: answered as "not now" is (`Words.heldOff`), in the rules' own nod.
    static func heldOff(_ e: Event?) -> Bool { e?.type == .gesture && e?.specificType == Core.dismissGesture }

    /// What a pass is about: its event, or for one forced from outside
    /// (a demo's), the latest that happened, but for push-to-talk's own
    /// listening after what you said, the harness's, and the background's
    /// (`Event.isBackground`).
    static func about(_ now: Event?, _ log: LogView) -> Event? {
        now ?? log.events.last { !$0.fromHarness && $0.type != .listen && !$0.isBackground }
    }

    /// What a size sets: how many loops the face holds and how long the
    /// word of a reply is.
    public struct Size: Equatable, Sendable {
        public let name: String
        public let loops: Int
        public let length: Length
    }

    /// Each size, the smallest first (`MomentRule.small`…): once a sound,
    /// twice a word, three times a phrase.
    public static let sizes: [Size] = [
        Size(name: "small", loops: 1, length: .sound), Size(name: "medium", loops: 2, length: .short),
        Size(name: "big", loops: 3, length: .long),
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
    public static let scenes: [String: (anim: String, outcome: Moment.Outcome?)] = [
        "success": ("task_complete", .success), "failure": ("task_complete", .failure),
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
        /// Whether an agent has a result to show, which waits its turn.
        public var showing: () -> Bool = { false }
        /// How hard the feelings ask `ask` at the event `about`, or nil
        /// for a whole ask (`RulesDecision.askStep`).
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
    /// Whether Boop just tried for you (`IdleBeat.reached`), a tag of `ask`.
    public var reached: () -> Bool = { false }
    static let reachedTag = "reached"

    /// The whim Boop has at a check-in, if any (`Whims`): the feelings
    /// brain's pick, where the rules leave room for one. Nil, no whims ever.
    public var whim: ((Event, LogView) -> Whims.Whim?)?
    /// The noticing due at a prompt signal or a check-in, if any
    /// (`NoticingRules`): what Boop makes of your day, where the rules leave
    /// room for it, small talk said or kept by the feelings brain
    /// (`FeelingsNet.speaks`). Nil, no noticings ever.
    public var noticing: ((Event, LogView) -> NoticingRules.Noticing?)?

    /// The Mac keeps quiet now: on a call, as you talk, or at volume 0.
    /// A sentence then only shows.
    public var macQuiet: () -> Bool = { false }

    /// One voice (`Runtime.oneVoice`): true while the writer speaks for Boop
    /// out loud. Then a Moment carries none of Boop's own voice or words:
    /// no take, no line said on the Mac, no sign of Boop's words (a status
    /// sign stays: the agents' facts, a special day, shipped or fixed with
    /// its XP), no agent's line on a finish and no payoff word. Its
    /// face, move, size, clip, XP, invite and reason are the rules', at
    /// once. False (the evals, a run with no writer): nothing here changes.
    public var oneVoice: () -> Bool = { false }
    /// Where a moment the rules would have voiced goes in one voice: the
    /// writer is woken for it instead (`Runtime.writerVoiced`). A routine one
    /// goes only when the routine rule lets it speak (`Asides.routineSays`),
    /// and a touch's word by its own rest (`MomentRule.touchWord`).
    public var toWriter: ((Withheld) -> Void)?
    /// Whether the speaking head gives a moment of `kind` words now
    /// (`Runtime.writerSpeaks`).
    public var writerSpeaks: (_ kind: Feelings.Speaking.Kind, _ log: LogView) -> Bool = { _, _ in true }
    /// The work line a working check-in's face alone leaves to the writer, as
    /// its wake says it (`Runtime.writerWork`), or nil for none now.
    public var workLine: ((_ log: LogView) -> String?)?
    /// Whether the brain is asked if this moment gets words
    /// (`Feelings.Speaking.questionKey`): true where a writer writes Boop's
    /// words, which is woken by the answer (`Runtime.writerConsider`). No
    /// output of this one's reads it. False (the evals, a run with no
    /// writer): the question isn't asked.
    public var asksSpeak: () -> Bool = { false }

    /// Whether the writer answers when you ask what is going on, so no status
    /// card shows beside its line: Lively's, while the writer can answer.
    /// Standard keeps the card.
    public var statusWriters: () -> Bool = { false }

    /// The reply a written answer to your words is, to the board: it has no
    /// clip of its own, as the rules' reflex has played one.
    public static let answerReply = "answer"

    /// A moment whose words the rules left to the writer.
    public struct Withheld: Equatable, Sendable {
        /// The event the Moment was about.
        public var about: Event
        /// Routine (`Asides.routine`, a short turn's win word, a prompt),
        /// but a win Boop cheers at (`MomentRule.cheers`): the writer is
        /// told most get silence. Never the thanks for your
        /// answer to an agent, which is always worded, and short.
        public var routine: Bool
        /// What the rules held up that the writer should know, in a few
        /// words: what Boop noticed, or a note it remembers. Nil for none.
        public var context: String?
        /// The facts of the idle beat `context` tells of (its kind, the
        /// line, the notice's key), kept on the writer's line once it says
        /// one: brought up, it rests; with no line, it's offered again.
        public var brings: [String: JSONValue] = [:]
        /// The Moment asks you for a high five (`Actions.highFive`, asked,
        /// not offered): the writer words the ask.
        public var highFive: Bool
        /// What Boop noticed of your day (`NoticingRules`), or your alert that
        /// showed, as the wake says it: facts only (a category, a count,
        /// a length, minutes until), never a title, an app or a word of
        /// a card (`WriterAnswer.noticed`, `WriterAnswer.yourAlert`); or the kind of
        /// work the front agent does (`WriterAnswer.work`). Nil for none.
        public var noticed: String?
        /// The kind of moment its words are, where the rules know it (a
        /// noticing's, an alert's), for the speaking head; nil: the
        /// runtime reads it off the event (`Runtime.writerKind`).
        public var kind: Feelings.Speaking.Kind?
        /// The takes the rules would have said: what is said if the writer
        /// has no answer.
        public var takes: [Recording] = []
        /// The kind of line the rules wanted, and what was true there.
        public var wish: Wish?
        /// What the status card would have held up, when you asked what is
        /// going on and the answer is the writer's (`statusWriters`): the wake
        /// tells it, and the card shows only if no line comes.
        public var status: StatusReply.Answer?
        /// With the Mac at volume 0, the sign the rules would have answered
        /// your words with; or the pack's line for what Boop noticed. The writer
        /// answers on the sign too, and two would contradict each other, so this
        /// one shows only if no line comes.
        public var reserve: String?

        public init(about: Event, routine: Bool, context: String? = nil, brings: [String: JSONValue] = [:], highFive: Bool = false,
                    noticed: String? = nil, kind: Feelings.Speaking.Kind? = nil, takes: [Recording] = [], status: StatusReply.Answer? = nil,
                    wish: Wish? = nil) {
            self.wish = wish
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
    /// longer wait, so the writer's ask, a few seconds behind the pose, is
    /// said while the palm is still up.
    public static let oneVoiceAskMs = InviteLedger.firstWaitMs

    /// What `skit`'s invite comes to: none unless the board plays invites,
    /// nothing blocks the Moment and you're not on a call; else the
    /// ledger's (`InviteLedger.asking`), with the pack's word for the touch
    /// (`Signs.invite`) and the XP care would add now, none with no room.
    func invite(for skit: Skit, facts: [String: JSONValue] = [:], mood: String?, offer: Bool = false) -> InviteLedger.Asking {
        guard let ledger = mayInvite(skit, facts: facts, mood: mood), let inviting else { return .nothing }
        let care = inviting.care()
        var asking = ledger.asking(skit, label: { Signs.invite(self.signs, touch: $0) }, xp: care > 0 ? care : nil, offer: offer)
        if case .asks(var invite) = asking {
            invite.say = payoffWord(invite.payoff)
            asking = .asks(invite)
        }
        return asking
    }

    /// The ledger, where `skit`'s invite may be asked at all: the board
    /// plays invites, nothing blocks the Moment, the pack lets it ask in
    /// `mood` and at a moment with these `facts` (`Manners`), and you're
    /// here and not on a call.
    func mayInvite(_ skit: Skit, facts: [String: JSONValue], mood: String?) -> InviteLedger? {
        guard skit.invite != nil, let inviting, inviting.board(), blocked() == nil,
              manners.way(.ask, [skit.id, inviting.showing() ? "result" : nil, reached() ? Self.reachedTag : nil] + MomentRule.finishTags(facts) + MomentRule.backTags(facts), mood: mood) != "no", inviting.here(), !inviting.onCall() else { return nil }
        return inviting.ledger()
    }

    /// The skit a decision point's ask rides at `about`: the skit that
    /// plays there, or, when a musing is the beat due, the quiet stretch's
    /// (`Skits.quiet`). Nil anywhere else.
    func point(_ about: Event?, facts: [String: JSONValue], musing: () -> Bool) -> Skit? {
        if let slot = slot(about, facts: facts, ruled: false), let skit = skit(at: slot, facts: facts) { return skit.skit }
        return musing() ? Skits.quiet : nil
    }

    /// The take an invite's payoff says as your touch lands, in its sound's
    /// place, by its id: the high five's and the stroke's after a failure,
    /// in the payoff's own face on the board; nil for the sound, and on Quiet.
    func payoffWord(_ payoff: Skit.Invite.Payoff) -> String? {
        guard let wish = Self.wish(for: payoff), speaks(), talk() != .quiet else { return nil }
        return RecordingSearch.find(wish, in: pack, rng: &takes)?.take.id
    }

    /// The line a payoff wants, or nil where its sound says it.
    static func wish(for payoff: Skit.Invite.Payoff) -> Wish? {
        switch payoff {
        case .highfive: Wish(purpose: .cheer, length: .long, facts: [.highFive], face: "excited")
        case .sigh: Wish(purpose: .thanks, length: .long, facts: [.soothed], face: "calm")
        case .purr, .giggle, .wiggle: nil
        }
    }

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

    /// The pack's aside for `skit` or a failed check at `slot`, if any
    /// (`Asides`): none on Quiet; it swears only when the skit does.
    func packAside(_ m: MomentReading, about: Event, log: LogView) -> String? {
        guard let slot = m.slot, let moment = Asides.moment(skit: m.skit, slot: slot) else { return nil }
        return aside(moment, slot: slot, facts: m.facts, work: work(about, facts: m.facts, log: log), calendar: calendar(about),
                     mood: moodNow(log), swears: m.skit?.swears ?? false)
    }

    func aside(_ moment: String, slot: RulesDecision.Slot, facts: [String: JSONValue], work: String? = nil, calendar: [String],
                       mood: String, swears: Bool, quiet: Bool? = nil) -> String? {
        guard let pick = Asides.pick(signs, moment: moment, slot: slot, facts: facts, work: work, calendar: calendar, mood: mood,
                                     swears: swears, quiet: quiet ?? (talk() == .quiet), avoiding: lastAsideRow, rng: &asideRng) else { return nil }
        lastAsideRow = pick.row
        return pick.text
    }

    /// Whether `e` is a push that went out.
    static func pushed(_ e: Event) -> Bool { e.type == .act && e.specificType == "push" && e["passed"]?.bool == true }
    /// And one that didn't, but a deploy's, whose failed check is its own line.
    static func pushFailed(_ e: Event) -> Bool {
        e.type == .act && e.specificType == "push" && e["passed"]?.bool == false && e["topic"]?.string.map(TranscriptView.checks.contains) != true
    }

    /// What the turn `about` finished was, as its agent put it
    /// (`Asides.work`): its last status card's `doing` this turn, its
    /// result's headline, its last work act, the thread's name, the
    /// project's. An act is named only where it came out as the turn did,
    /// and first where it was the job: the turn changed no lines. Nil for
    /// anything but a finish.
    func work(_ about: Event, facts: [String: JSONValue], log: LogView) -> String? {
        guard let finish = MomentRule.finish(facts), let key = TranscriptView.about(about, facts: facts) else { return nil }
        var doing: String?, act: String?, acted = false
        for e in log.events.reversed() where e.seq < about.seq {
            if e.type == .turn, e.phase == .start, TranscriptView.about(e, facts: nil) == key { break }
            if doing == nil, e.type == .card, e.phase == .start, TranscriptView.about(e, facts: nil) == key { doing = e["text"]?.string }
            if !acted, e.type == .act, e.phase == .end, e["session"]?.string == key {
                acted = true
                if (e["passed"]?.bool == false) == (finish == .failure) { act = WorkStream.actNamed(e) }
            }
            if doing != nil { break }
        }
        let project = facts["thread"]?.object?["name"]?.string
        let thread = who(about)?.thread
        return Asides.work(doing: doing, headline: offered(about)?.text, act: act, isJob: !MomentRule.changed(facts), thread: thread == project ? nil : thread, project: project)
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

    /// Its questions at `now` (`Decision.asks`): the face, and wherever
    /// they're asked, the reply, the sign, the ask and the words.
    public func questions(now: Event?, log: LogView) -> [Question] {
        decisions.questions(Decision.Asking(react: self, now: now, about: Self.about(now, log), log: log))
    }

    /// The meme face `about` calls for, as an option of the emotion
    /// question: offered there alone (`RulesDecision.meme`), never where the
    /// rules make the Moment whole.
    func meme(_ about: Event?) -> Option? {
        guard let about else { return nil }
        let facts = line(about)?.facts ?? [:]
        var read = RulesDecision.read(about, facts: facts)
        // A run it may take as play has that one's.
        if read.cues.contains(.threePokes), read.slot != .pokesMany { read.slot = .pokesPlay }
        // Or one the slot has among its own: smug at praise.
        return (RulesDecision.meme(read, facts: facts) ?? RulesDecision.faces[read.slot]?.first { pack.memes[$0] != nil }).flatMap { pack.memes[$0] }
    }

    /// The slot the rules read `about` as, whose line has `facts`, for its
    /// skit: none for your words, nor for a Moment the rules make whole.
    func slot(_ about: Event?, facts: [String: JSONValue], ruled: Bool) -> RulesDecision.Slot? {
        guard let about, !Self.isTalk(about), !ruled else { return nil }
        return RulesDecision.read(about, facts: facts).slot
    }

    /// The skit that plays at `slot`, if any (`Skits.play`). On Quiet
    /// nothing swears.
    func skit(at slot: RulesDecision.Slot, facts: [String: JSONValue]) -> Skits.Play? {
        Skits.play(slot: slot, facts: facts, swears: swears() && talk() != .quiet, in: pack.skits)
    }

    /// The captions a sign may show for `now`, if it's a prompt's reading;
    /// with no event (a pass forced from outside, such as a demo's), for
    /// a prompt's reading only when it's the latest thing that happened.
    func offered(_ now: Event?, _ log: LogView) -> [String] {
        guard let about = Self.about(now, log) else { return [] }
        // The line that tells the dream: a sign the dream's tags fit.
        recall(log)
        return Self.unrepeated(offering(about, log), last: lastSign)
    }

    /// `captions` without the last sign held up, while another fits.
    static func unrepeated(_ captions: [String], last: String?) -> [String] {
        captions.count > 1 ? captions.filter { $0 != last } : captions
    }

    func offering(_ about: Event, _ log: LogView) -> [String] {
        if let day = specialDay(about) { return Signs.specialDay(signs, words: day, tags: replyTags(about, log)) }
        if let tags = told(about) { return Signs.dreams(dreams, tags: tags + calendar(about)) }
        guard about.type == .prompt, let reading = PromptReading(facts: about.data) else { return [] }
        return Signs.offered(signs, reading: reading, name: pack.name, calendar: calendar(about))
    }

    /// The captions a reply to `said` may hold up, each once with the
    /// replies it's for: every reply's lines that fit the moment
    /// (`Signs.replies`), with what you said played back; `dunno`'s and
    /// `listen`'s beside `huh`'s, and none for `status`, whose sign is the agents' facts.
    func replyCaptions(_ said: Event, _ log: LogView) -> [(text: String, replies: [String])] {
        let tags = replyTags(said, log)
        let phrases = Signs.phrases(of: said["words"]?.string ?? "", name: pack.name)
        let names = Self.replies(of: pack.name).map(\.name).flatMap { $0 == "huh" ? ["huh", "dunno", Self.listenReply] : [$0] }
        let heard = heard(said)
        var out: [(text: String, replies: [String])] = []
        for reply in names where reply != "status" {
            // Of your words, those that alone get this very reply: "hi 2
            // u!" for "hi, is it done?", never "is it done 2 u!".
            let yours = ["huh", "dunno"].contains(reply) ? phrases : phrases.filter {
                let alone = RulesDecision.Words.reading($0)
                return alone.reply == reply && alone.tags == heard.tags
            }
            for text in Signs.replies(replies, reply, calendar: tags, phrases: yours, avoiding: lastSign, turns: today()?.turns ?? 0) {
                if let i = out.firstIndex(where: { $0.text == text }) { out[i].replies.append(reply) } else { out.append((text, [reply])) }
            }
        }
        return out
    }

    /// The calendar's and the moment's tags a reply's sign may have at
    /// `said`: `working` and `waiting`, `low`, and what your words were.
    func replyTags(_ said: Event, _ log: LogView) -> [String] {
        calendar(said) + moment(said) + (Fit.low(moodID(log)) ? [Self.lowTag] : []) + (Self.isTalk(said) || Self.heldOff(said) ? heard(said).tags.sorted() : [])
    }

    /// The fact of the writer's line, or its silence, as company while the
    /// front agent works (`Feelings.Speaking.Kind.work`).
    public static let workLineFact = "work_line"
    /// The fact of a working check-in's face alone (`MomentRule.checkIn`).
    public static let checkInFaceFact = "check_in_face"

    /// The fact of a Moment whose word answered a touch
    /// (`MomentRule.touchWord`): the day's speech doesn't count it.
    public static let touchWordFact = "touch_word"
    /// In a Moment's record: it only play-acted at a run of pokes
    /// (`MomentRule.playActs`), so the next one is meant (`PageBuilder.playsAlong`).
    public static let playedFact = "played"
    /// The fact of a Moment at a routine moment that spoke
    /// (`Asides.routineSays`): what the rest after it counts from.
    public static let routineSaidFact = "routine_said"
    /// The fact of a big win's Moment: what makes the day's next ones `often`.
    static let goldFact = "gold"
    /// The fact that marks a lock's good night.
    static let goodNightFact = "good_night"
    /// The fact that marks a lock's real goodbye, good night too.
    static let wavedFact = "waved"
    /// The fact of the writer's line said out loud (`Core.writerSays`): it
    /// counts toward the day's speech as a take does.
    public static let writerAloudFact = "aloud"
    /// What said the writer's line, in its record: a speech model
    /// (`SpeechModel.id`), a `recording`, or the `sign` alone; `nobody` with
    /// the board away.
    public static let saidByFact = "said_by"
    public enum SaidBy { public static let recording = "recording", sign = "sign", nobody = "nobody" }

    /// A Moment the rules make whole, with no pass (`ruled`): its face,
    /// its size, its sign, and its wave, and whether it says the wave's
    /// word (its hello's or bye's own take).
    public struct Ruled {
        var face: String
        var size: Int
        var sign: String?
        var wave: Reply?
        var saysWave = false
        /// The recorded sentence it says, by its id (a noticing's).
        var sentence: String?
        /// Words held low in gold, and what's before them (`Moment.mark`).
        var gold: String?
        var mark: Moment.Mark?
        /// The idle beat it holds up, `sign` its sign (a working check-in's).
        var beat: IdleBeat.Candidate?
        /// The rules' good night.
        var night = false
        /// The whim it plays (`Whims`): its clip, over the face.
        var whim: Whims.Whim?
        /// The noticing it plays (`NoticingRules`): its clip, its line held
        /// low, and its narration.
        var noticing: NoticingRules.Noticing?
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
        let mood = moodNow(log)
        let face = RulesDecision.colour([whim.face], mood: mood, level: moodLevel(log)).first { pack.isFace($0) }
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
    /// With no words now (`Noticing.speaks`), its face, clip and caption alone.
    /// Small talk is routine: its sentence goes by the routine moments'
    /// rule (`Asides.routineSays`), and once said starts their rest.
    func ruled(_ n: NoticingRules.Noticing, about: Event, log: LogView) -> Ruled {
        recall(log)
        let face = pack.isFace(n.face) ? n.face : moodFace(log) ?? pack.restingFace(moodNow(log))
        let says = n.small ? routineRoom(at: about) : !fadedOut(about)
        let sentence = n.speaks && says ? n.line.take : nil
        // Your alert stays up longer: you asked to see it.
        return Ruled(face: face, size: n.asked ? MomentRule.medium : MomentRule.small, sign: n.speaks ? n.line.text : nil, sentence: sentence, noticing: n)
    }

    /// Whether Boop answered your bye within `byeSaidMs` of `at`.
    func saidBye(at: Int64, _ log: LogView) -> Bool {
        log.lastDid(Self.outputName) { $0["ok"]?.bool == true && $0["reply"]?.string == "bye" && at - $0.at < Self.byeSaidMs } != nil
    }
    static let byeSaidMs: Int64 = 2 * 60_000

    /// Whether Boop said good night at a lock within `MomentRule.lockWhileMs`
    /// of `at`: up late, you may leave a few times more.
    static func saidGoodNight(at: Int64, _ log: LogView) -> Bool {
        log.lastDid(outputName) { $0["ok"]?.bool == true && $0[goodNightFact]?.bool == true }.map { at - $0.at < MomentRule.lockWhileMs } ?? false
    }

    /// Whether Boop waved a real goodbye within `MomentRule.wavedMs` of
    /// `at`, at a lock or as you said bye.
    static func waved(at: Int64, _ log: LogView) -> Bool {
        log.lastDid(outputName) { $0["ok"]?.bool == true && $0[wavedFact]?.bool == true }.map { at - $0.at < MomentRule.wavedMs } ?? false
    }

    /// The Moment the rules make at `e`, whose line has `facts`, or nil
    /// where they make none: at your lock its bye and at your unlock its
    /// hello (`MomentRule.bye`, `hello`), at a working check-in its face in
    /// silence (`MomentRule.checkIn`), or in its mood's face the beat due
    /// there, held up (`IdleBeat.atWork`), and at another buddy's gesture a
    /// warm face and a sign that answers it (`MomentRule.world`). First,
    /// wherever one is due (at a prompt signal, and at a check-in, working
    /// or idle: `NoticingRules`), a noticing.
    public func ruled(_ e: Event, facts: [String: JSONValue], log: LogView) -> Ruled? {
        recall(log)
        if let n = noticing?(e, log) { return ruled(n, about: e, log: log) }
        var mood = moodNow(log)
        var face = moodFace(log) ?? pack.restingFace(mood)
        switch e.type {
        case .lock?:
            let lock = e.phase == .start
            // Told to hush, Boop does it in the mood the pack says.
            let hushed = hushed(e.at)
            if hushed, let way = manners.way(.hush, mood: mood), way != Manners.own { mood = way; face = pack.restingFace(mood) }
            let usual = lock ? remarking.flatMap { r in r.normals().map { ($0.usual(before: e.seq, minutes: r.minutes), r.minutes(e.at)) } } : nil
            let wave = lock ? MomentRule.bye(stayedMs: facts[TranscriptView.stayedFact]?.int, day: calendar(e),
                                             working: moment(e).contains("working"), mood: mood,
                                             stopping: usual.map { MomentRule.stopping(minutes: $0.1, usual: $0.0) } ?? false,
                                             hushed: hushed, said: Self.saidGoodNight(at: e.at, log), waved: Self.waved(at: e.at, log), manners: manners)
                : MomentRule.hello(e, facts: facts, mood: mood, manners: manners)?.wave ?? .slight
            let word = lock ? "bye" : "hello"
            // You said bye and Boop answered: the lock that follows gets a
            // small wave, not a second goodbye (at night it still naps).
            if lock, wave != .snub, saidBye(at: e.at, log) {
                return Ruled(face: face, size: MomentRule.small,
                             wave: Reply(word: word, played: greeting(.slightBye, at: e), did: wave == .nap ? ", waving, and going to sleep" : ", waving",
                                         naps: wave == .nap), night: wave == .nap || wave == .night)
            }
            switch wave {
            case .snub: return Ruled(face: face, size: MomentRule.small)
            case .slight:
                // An unlock after a while greets as a hello does, still small,
                // but never with a hop while told to hush.
                let back = !lock && !hushed && (facts["locked_ms"]?.int ?? 0) >= MomentRule.unlockWhileMs
                let kind: MomentRule.Greeting = lock ? .slightBye : back ? .hello(size: MomentRule.small, mood: mood, manners: manners) : .slightHello
                return Ruled(face: face, size: MomentRule.small, wave: Reply(word: word, played: greeting(kind, at: e), did: ", waving"))
            case .wave, .nap, .night:
                // Good night's signs are the night's own, whatever the hour
                // you stop at and whoever still works.
                let night = wave != .wave && lock
                let sign = night
                    ? Signs.reply(replies.filter { $0.tags.contains("night") }, word, calendar: ["night"], avoiding: lastSign,
                                  turns: today()?.turns ?? 0, rng: &takes)
                    : Signs.reply(replies, word, calendar: replyTags(e, log), avoiding: lastSign, turns: today()?.turns ?? 0, rng: &takes)
                return Ruled(face: face, size: MomentRule.medium, sign: sign,
                             wave: Reply(word: word, played: greeting(night ? .night : lock ? .bye : .hello(size: MomentRule.medium, mood: mood, manners: manners), at: e),
                                         did: wave == .nap ? ", waving, and going to sleep" : ", waving",
                                         naps: wave == .nap), saysWave: true, night: night)
            }
        case .checkIn? where e.specificType == "working":
            if let beat = beats(e, log).first {
                let sign = beat.signs[Int(UInt64(bitPattern: Int64(e.seq)) % UInt64(beat.signs.count))]
                return Ruled(face: face, size: MomentRule.small, sign: sign, beat: beat)
            }
            // A whim, when it has one: the check-in's face gives way to it.
            if let whim = whim?(e, log) { return ruled(whim, log: log) }
            let rung = EventLine.rung(Int(facts["check_in"]?.int ?? 1), of: EventLine.round)
            return Ruled(face: MomentRule.checkIn(rung: rung, mood: mood, face: face, manners: manners), size: MomentRule.small)
        case .world? where e.specificType == World.leagueKind:
            // Last week's place, told once: a medal's cheer, or a small hello.
            guard let place = facts["place"]?.int.map(Int.init), let xp = facts["xp"]?.int.map(Int.init) else { return nil }
            let medal = place <= 3
            return Ruled(face: medal ? "proud" : face, size: medal ? MomentRule.big : MomentRule.small,
                         gold: World.leagueSign(place: place, xp: xp), mark: World.medal(place) ?? .star)
        case .world?:
            let kind = facts["world"]?.string ?? e.specificType
            let pick = MomentRule.world(kind: kind, mood: mood, manners: manners)
            let lines = Self.unrepeated(Signs.world(signs, kind: kind), last: lastSign)
            return Ruled(face: pick.face, size: pick.size,
                         sign: lines.isEmpty ? nil : lines[takes.int(in: 0...(lines.count - 1))])
        default: return nil
        }
    }

    /// Plays a Moment the rules made at `about`, as a pass's is played:
    /// its voice, its sign and its line in HISTORY are worked out the same.
    public func play(_ ruled: Ruled, about: Event, log: LogView) -> OutputResult? {
        run([Self.emotionKey: .sure(ruled.face)], now: about, log: log, ruled: ruled)
    }

    public func run(_ answers: Answers, now: Event?, log: LogView) -> OutputResult? {
        run(answers, now: now, log: log, ruled: nil)
    }

    /// The reflex alone at `e`, whose decisions failed or came too late: the
    /// move, the facts and the rules' face for it, with no words, no sign of
    /// Boop's own and nothing asked. Nil where the rules have no face for it.
    public func reflex(_ e: Event, log: LogView) -> OutputResult? {
        Self.isCheckIn(e) ? nil : run([:], now: e, log: log, ruled: nil, alone: true)
    }

    /// Makes the Moment for the decisions' `answers`, a step at a time
    /// (`Draft`), and plays it: the one place a Moment about an event gets
    /// both its parts. `alone`: only the reflex.
    func run(_ answers: Answers, now: Event?, log: LogView, ruled: Ruled?, alone: Bool = false) -> OutputResult? {
        let about = Self.about(now, log)
        let checkIn = about.flatMap { $0.seq == now?.seq && Self.isCheckIn($0) ? $0 : nil }
        // At an idle check-in the rules' Moment, if they make one (a
        // noticing), comes first, before the brain's beat or a whim.
        if ruled == nil, let checkIn, let own = self.ruled(checkIn, facts: line(checkIn)?.facts ?? [:], log: log) {
            return play(own, about: checkIn, log: log)
        }
        let m = reading(about, now: now, ruled: ruled)
        var answers = answers
        pickFace(&answers, about, m, now: now, log: log)
        guard let face = answers[Self.emotionKey]?.choice, pack.isFace(face) else {
            // An idle check-in with nothing to hold up: a whim, when it has one.
            if ruled == nil, let checkIn, let whim = whim?(checkIn, log) {
                return play(self.ruled(whim, log: log), about: checkIn, log: log)
            }
            // No Moment, but a mood that moved still says so.
            if let now, let moved = moodMoved(now, log) { note(moved, now.at) }
            return nil
        }
        if let why = stopped(about) { return .failed(why) }
        if ruled == nil, !Self.isTalk(about), let about, !front(about), !playsWhole(about, facts: m.facts) {
            if Self.workStream(about, slot: m.slot) { return nil }
            let small = otherAgents(about, key: now == nil ? nil : TranscriptView.key(about, log), facts: m.facts, face: face, mood: moodID(log))
            if !small.plays { return small.result }
        }
        if m.acknowledge, let about, thanks(about, m, face: face, log) == "nothing" { return nil }
        var d = draft(about, m, now: now, log: log, ruled: ruled, answers: answers, face: face)
        if alone {
            compose(&d)
            thank(&d)
            d.thought.voice = .nothing
            return play(d)
        }
        say(&d)
        holdUp(&d)
        compose(&d)
        offerAgentsLine(&d)
        thank(&d)
        remark(&d)
        holdAside(&d)
        makeUp(&d)
        ask(&d)
        sayOnce(&d)
        leaveToWriter(&d)
        return play(d)
    }

    /// Whether `ruled` is a working check-in's face and nothing more.
    static func faceAlone(_ ruled: Ruled?, at now: Event?) -> Bool {
        guard let ruled, let now else { return false }
        return isWorkingCheckIn(now) && ruled.sign == nil && ruled.whim == nil && ruled.noticing == nil
    }

    /// The face for another agent's failure: a wince, never a cry.
    static let wince = "annoyed"

    /// What a reply holds up about `said`, what you said, and where the
    /// board shows the rest: for `status` the agents' facts, else of the
    /// reply's captions (`replyCaptions`) the one the brain likes best, or
    /// nothing where it picked none of them (`facts`);
    /// with no brain's pick among them, one of the pack's lines for it at
    /// random, never your words.
    func replySign(_ reply: String, _ said: Event, _ answers: Answers, _ log: LogView) -> (sign: String?, show: Moment.Screen?) {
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
