import AgentHooks
import Foundation
import LinkKit

/// What Boop does about one thing that happened, sent to the board as a
/// `do`. It has two parts, and either may be blank:
///
/// | Part | Filled by | Holds |
/// | --- | --- | --- |
/// | `reflex` | the rules, at once | the facts and the move: the scene or clip, whose turn, how it ended, the XP, how big, and a face and a sign of its own to fall back on |
/// | `thought` | the decisions | what Boop makes of it: the face it picked, its words, its sign, its reply to you, what it asks of you |
///
/// The thought goes on top of the reflex: its face and its sign win, and it
/// can't touch the facts. With no thought the reflex plays alone. The
/// writer's words can come seconds later: then the Moment they belong to
/// has played, and they follow as its thought alone, once.
///
/// One thing that happened (`about`) gets one Moment, and at most one late
/// thought: the player turns a second one away (`Reactions.admits`).
///
/// With a scene it's the `do` of that name (task_complete, wake_up,
/// notice); with none, a `react`.
public struct Moment: Equatable, Sendable {
    /// The agent and thread the finish is for.
    public struct Who: Equatable, Sendable {
        /// `claude` or `codex`.
        public var agent: String
        /// The thread's name, cut as `BoardState.clip` cuts names, to
        /// `maxThreadBytes`.
        public var thread: String
        /// Where a tap on the finish opens the thread.
        /// Not sent: the device's tap names the finish's `do` id instead.
        public var opens: ThreadRef?

        public init(agent: String, thread: String, opens: ThreadRef? = nil) {
            self.agent = agent
            self.thread = BoardState.clip(thread, marked: true, max: BoardState.maxThreadBytes)
            self.opens = opens
        }
    }

    /// What a brain reaction says: its recorded take, or nothing; the
    /// `do` carries up to two, one after the other. A reaction
    /// always has one, even with no take: it's the reply that ends
    /// push-to-talk's `listening`.
    public struct Say: Equatable, Sendable {
        public var takes: [Recording]

        public init(takes: [Recording]) {
            self.takes = Array(takes.prefix(2))
        }

        /// The `say` object: `{"take":"word.success.done__happy"}`, with its
        /// second take as `then`, or `{}`.
        public var json: JSON {
            var say = JSONObject()
            if let first = takes.first { say["take"] = .string(first.id) }
            if takes.count > 1 { say["then"] = .string(takes[1].id) }
            return .object(say)
        }

        /// What the bubble shows, and HISTORY reads: the takes' words.
        public var text: String? { takes.isEmpty ? nil : takes.map(\.shown).joined(separator: " ") }
    }

    /// How a Moment is said. The decisions set what's `wanted`, and it's
    /// turned into one of the others before the Moment plays: `recorded`, by
    /// the search (`RecordingSearch`), or, where the writer has the words, a
    /// late thought's `line`. A rule's own reaction, which never speaks,
    /// has none.
    public enum Voice: Equatable, Sendable {
        case nothing
        case wanted(purpose: Purpose?, length: Length?)
        /// The board says these from its card, one after the other.
        case recorded([Recording])
        /// A written line and its sound (`MomentPlayer`), or none: then it's
        /// only shown.
        case line(SpokenLine, Sound?)
    }

    /// When it may play. Not sent as such: the `do`'s `play`
    /// (`BoopDevice.play`).
    public enum Plays: Equatable, Sendable {
        /// At once, cutting what plays, but for a finish or an invite: it
        /// answers a touch.
        case atOnce
        /// In turn, behind what plays.
        case inTurn
    }

    /// The rules' part.
    public struct Reflex: Equatable, Sendable {
        /// The scene, or nil for a face alone, a `react`.
        public var anim: String?
        /// Whose turn it was, and how it ended.
        public var who: Who?
        public var outcome: Outcome?
        /// The variation to play, from 1; nil, and the device picks.
        public var variant: Int?
        /// How many times its design plays (the size, `MomentOutput.sizes`).
        /// Nil reads as 1.
        public var loops: Int?
        /// The pack's clip that is its move, as a reply's is (`reply-<name>`):
        /// a chat turn's nod, another agent's.
        public var move: String?
        /// A clip to play as its face starts, with none of a reply's rights.
        public var clip: String?
        /// The XP it earned, shown on its low sign or its finish's as "+5 XP".
        public var xp: Int?
        /// A celebration's words, held low in gold with the rim glowing gold
        /// (`level 13!`), and what's before them: `ring` for today's ring, a
        /// league's medal, else a star. At most `Signs.maxLength` characters.
        public var gold: String?
        public var mark: Mark?
        /// The first moment of your day, or the one that tells the dream: it
        /// plays whole. Its sign waits until its words end, and the work
        /// stream waits until it's over.
        public var greeting = false
        /// Why it plays, short enough for the board's lane (`Narration.fact`),
        /// shown there while nothing is said.
        public var reason: String?
        /// Its face and its sign where there's no thought, or none of its own.
        public var face: String?
        public var sign: String?
        /// Its sign goes low, in the lane, so the face stays clear.
        public var low = false
        /// Another agent's finish: the row marks it, and no sign goes up.
        public var inRow = false
        /// The request it reminds you of: the board plays it only while that
        /// one waits. `ring`: a ring, and nothing said.
        public var request: Int?
        public var ring = false
        /// Nil: as its scene and sign say (`BoopDevice.play`).
        public var plays: Plays?

        public init(anim: String? = nil, who: Who? = nil, outcome: Outcome? = nil, variant: Int? = nil,
                    loops: Int? = nil, move: String? = nil, clip: String? = nil, reason: String? = nil,
                    face: String? = nil, sign: String? = nil, request: Int? = nil, ring: Bool = false) {
            (self.anim, self.who, self.outcome, self.variant, self.loops) = (anim, who, outcome, variant, loops)
            (self.move, self.clip, self.reason, self.face, self.sign) = (move, clip, reason, face, sign)
            (self.request, self.ring) = (request, ring)
        }
    }

    /// The decisions' part.
    public struct Thought: Equatable, Sendable {
        /// The face Boop makes of it, one of the pack's.
        public var face: String?
        /// How long that face holds, where a decision says or the thought
        /// comes alone; else the reflex's.
        public var loops: Int?
        /// How it's said.
        public var voice: Voice?
        /// What Boop holds up (`Signs`), and whether low, in the lane, once
        /// its words end: up to `NoteRules.signMax` characters there.
        public var sign: String?
        public var low = false
        /// On a finish, whether that low sign goes under the turn's name on
        /// its card, not in its place: a remark, or the agent's line.
        public var after = false
        /// Its reply to what you said (`MomentOutput.replies`): the board plays
        /// the pack's clip for it over the face.
        public var reply: String?
        /// With a reply, one of the board's own screens that shows the rest
        /// of the answer once its sign has been read (`StatusReply`).
        public var show: Screen?
        /// The touch it asks of you.
        public var invite: Invite?
        /// The longest it may wait in the device's queue, or nil for the
        /// usual (`Reactions.ttl`): a written line no longer than it stays
        /// fresh. Not sent.
        public var waitsMs: Int?

        public init(face: String? = nil, loops: Int? = nil, voice: Voice? = nil, sign: String? = nil, low: Bool = false) {
            (self.face, self.loops, self.voice, self.sign, self.low) = (face, loops, voice, sign, low)
        }
    }

    /// The event it's about, by its `seq`; a turn's end and the reading of
    /// its last message are one thing, the turn's end (`TranscriptView.key`).
    /// Nil for what no event began: a caption, a reminder, setup. Not sent.
    public var about: Int?
    public var reflex: Reflex?
    public var thought: Thought?

    public init(about: Int? = nil, reflex: Reflex? = nil, thought: Thought? = nil) {
        (self.about, self.reflex, self.thought) = (about, reflex, thought)
    }

    // MARK: The two parts, as one

    /// What the board is told to say: the thought's recordings.
    public var say: Say? {
        switch voice {
        case .recorded(let takes): Say(takes: takes)
        case .nothing, .wanted: Say(takes: [])
        case .line, nil: nil
        }
    }
    public var voice: Voice? { thought?.voice }
    public var mood: String? { thought?.face ?? reflex?.face }
    public var loops: Int? { thought?.loops ?? reflex?.loops }
    public var sign: String? { thought?.sign ?? reflex?.sign }
    public var low: Bool { (thought?.low ?? false) || (thought?.sign == nil && reflex?.low == true) }
    public var reply: String? { thought?.reply ?? reflex?.move }
    public var show: Screen? { thought?.show }
    public var invite: Invite? { thought?.invite }
    public var anim: String? { reflex?.anim }
    public var who: Who? { reflex?.who }
    public var outcome: Outcome? { reflex?.outcome }
    public var variant: Int? { reflex?.variant }
    public var clip: String? { reflex?.clip }
    public var xp: Int? { reflex?.xp }
    public var gold: String? { reflex?.gold }
    public var mark: Mark? { reflex?.mark }
    public var greeting: Bool { reflex?.greeting ?? false }
    public var reason: String? { reflex?.reason }
    var request: Int? { reflex?.request }
    var ring: Bool { reflex?.ring ?? false }

    // MARK: When a line may take over

    /// What the board holds up to be read shows at least this long
    /// (firmware `Behaviour::kSignMinMs`).
    static let readMs = 2500
    /// A face alone has changed by now.
    static let faceMs = 600

    /// How long after it starts a line about it may take its place, or nil
    /// where it plays whole. A `react` is a clip and then a face that only
    /// holds, for `loops` of 2.6 s: a line waits for the clip, for a recorded
    /// word and for what's there to read, and not for the held face. Whole:
    ///
    /// | What | Why |
    /// | --- | --- |
    /// | a scene (a finish, a notice, a wake-up) | it moves to its end, and a finish names whose turn it was |
    /// | a written line | it's being said |
    /// | gold, a greeting, an invite, a request's nudge, a screen of the board's | each comes once, or waits for you |
    ///
    /// `clipMs` is the pack's (`CharacterPack.clipMs`); a clip it doesn't
    /// have plays whole.
    func settlesMs(_ clipMs: [String: Int]) -> Int? {
        guard anim == nil, gold == nil, !greeting, invite == nil, request == nil, show == nil else { return nil }
        if case .line = voice { return nil }
        var ms = Self.faceMs
        // As the board finds it (`GelFace::reply`): a reply's own clip, else the clip by that name.
        if let move = reply ?? clip {
            guard let moves = clipMs["reply-" + move] ?? clipMs[move] else { return nil }
            ms = max(ms, moves)
        }
        if let say { ms = max(ms, say.takes.reduce(0) { $0 + $1.ms }) }
        return sign == nil && reason == nil ? ms : max(ms, Self.readMs)
    }

    // MARK: Its words for things

    /// The words it's said in: its recordings', or its written line's.
    var words: String? {
        if case .line(let line, _) = voice { return line.words }
        return say?.text
    }

    /// What it tells you, read rather than seen: its words, and under them
    /// the fact a status reply holds up, which is the answer. With no words,
    /// its sign; and a written line's own, whatever take goes with it.
    var answer: String? {
        if reflex == nil, low, let sign, case .recorded = voice { return sign }
        guard let words else { return sign }
        guard reply == "status", let sign, !words.localizedCaseInsensitiveContains(sign) else { return words }
        return words + "\n" + sign
    }

    public enum Outcome: String, Codable, Sendable { case success, failure }
    public enum Screen: String, Codable, Sendable { case drawer }
    public enum Mark: String, Codable, Sendable { case ring, gold, silver, bronze, star }

    /// The invite a Moment asks: its skit's (`Skit.Invite`), with the word
    /// by the place to touch, the wait and what the touch will earn.
    public struct Invite: Equatable, Sendable {
        /// The skit's id, which the board sends back.
        public var skit: String
        public var pose: Skit.Invite.Pose
        public var touch: Skit.Invite.Touch
        public var payoff: Skit.Invite.Payoff
        /// The word shown by the place to touch, or nil for the glow alone.
        public var label: String?
        /// How many touches it takes (`Skit.Invite.times`).
        public var times: Int
        /// How long the board waits for the touch, `waits` at most; with
        /// more touches than one, again after each.
        public var ms: Int
        /// The XP the touch will earn, shown in the payoff as "+3 XP", or nil.
        public var xp: Int?
        /// The take the payoff says, in its sound's place, by its id, or
        /// nil for the sound (`MomentOutput.payoffWord`).
        public var say: String?
        /// An offer: asked lightly, with no word and a short wait, and
        /// nothing lost if it goes by (`InviteLedger.asking`). The Mac's
        /// alone: the board plays it as any invite.
        public var offer = false

        /// The longest and shortest wait the board takes.
        public static let waits = 1000...30_000

        public init(skit: String, _ invite: Skit.Invite, label: String?, ms: Int, xp: Int?) {
            self.skit = skit
            pose = invite.pose
            touch = invite.touch
            payoff = invite.payoff
            times = invite.times
            self.label = label
            self.ms = min(max(ms, Self.waits.lowerBound), Self.waits.upperBound)
            self.xp = xp
        }

        /// The `invite` object of the `do`'s `args`.
        public var json: JSON {
            var o: JSONObject = ["skit": .string(skit), "pose": .string(pose.rawValue), "touch": .string(touch.rawValue),
                                 "payoff": .string(payoff.rawValue)]
            if let label { o["label"] = .string(label) }
            o["ms"] = .int(ms)
            if times > 1 { o["times"] = .int(times) }
            if let xp { o["xp"] = .int(xp) }
            if let say { o["say"] = .string(say) }
            return .object(o)
        }
    }

    /// The rules' own, with a face and a sign to fall back on, and with
    /// `say` what it says.
    public init(anim: String? = nil, say: Say? = nil, mood: String? = nil, loops: Int? = nil,
                who: Who? = nil, outcome: Outcome? = nil, variant: Int? = nil,
                sign: String? = nil, reason: String? = nil) {
        self.init(reflex: Reflex(anim: anim, who: who, outcome: outcome, variant: variant, loops: loops,
                                 reason: reason, face: mood, sign: sign),
                  thought: say.map { Thought(voice: $0.takes.isEmpty ? .nothing : .recorded($0.takes)) })
    }

    /// The tier a turn's length reached,
    /// as the tags count them (`Tags.tiers`), from 1 for `tier1` to 3
    /// for `tier3`, and 0 short of the first.
    public static func tier(lengthMs: Int64) -> Int {
        Tags.tiers.lastIndex { lengthMs >= $0.fromMs }.map { $0 + 1 } ?? 0
    }

    /// A brain reaction with no animation: takes, a face, or both.
    public static let react = "react"

    /// The most `loops` the device plays (firmware `Behaviour::kMaxLoops`).
    public static let maxLoops = 6

    /// The `do`'s name: its animation, or `react`.
    public var name: String { anim ?? Self.react }

    /// The `do`'s `args`, in the order the protocol's
    /// examples give them. Every string is escaped as JSON. Their strict
    /// shape, with every field, is `BoardMoment`.
    public var args: JSONObject {
        var args = JSONObject()
        if let outcome { args["outcome"] = .string(outcome.rawValue) }
        if let variant { args["variant"] = .int(variant) }
        if let sign { args["sign"] = .string(sign) }
        if let reason { args["reason"] = .string(reason) }
        if let invite { args["invite"] = invite.json }
        if let reply { args["reply"] = .string(reply) }
        if let show { args["show"] = .string(show.rawValue) }
        if greeting { args["greeting"] = true }
        if low { args["low"] = true }
        if low, thought?.after == true { args["after"] = true }
        if let gold { args["gold"] = .string(gold) }
        if let mark { args["mark"] = .string(mark.rawValue) }
        if let xp { args["xp"] = .int(xp) }
        if reflex?.inRow == true { args["row"] = true }
        if let clip { args["clip"] = .string(clip) }
        if let who { args["who"] = ["agent": .string(who.agent), "thread": .string(who.thread)] }
        if let say { args["say"] = say.json }
        if let request { args["attn"] = .int(request) }
        if ring { args["ring"] = .bool(true) }
        if let mood { args["mood"] = .string(mood) }
        if let loops { args["loops"] = .int(loops) }
        return args
    }
}
