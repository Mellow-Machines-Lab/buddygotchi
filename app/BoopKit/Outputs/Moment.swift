import AgentHooks
import Foundation
import LinkKit

/// A reaction for the device to play, sent as a `do`: a
/// rule's reaction is its animation; a brain reaction has a `say` and a
/// `mood`, its expression: the device draws that mood's version of the
/// look while it plays, and says the takes in `say`, if there are any,
/// over it. With no animation it's a `react`; with one it's the brain's
/// finish (task_complete, reply_ready), its wake_up (you back after a
/// long break) or its notice (its name in your prompt). The rules'
/// reactions never carry
/// a mood. Whoever plays an animation or a face says how many `loops` of
/// its design. The finish for a thread's turn, or a face for it, says
/// `who`: the device names it in the strip, and marks it on the face, while
/// it plays and for a moment after.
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
        public var text: String? { takes.isEmpty ? nil : takes.map(\.text).joined(separator: " ") }
    }

    /// How a Moment is said. The decisions set what's `wanted`, and it's
    /// turned into one of the others before the Moment plays: `recorded`, by
    /// the search (`RecordingSearch`), or, where the writer has the words, a
    /// second Moment's `line`. A rule's own reaction, which never speaks,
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

    /// What the board is told to say: `voice`'s recordings.
    public var say: Say? {
        switch voice {
        case .recorded(let takes): Say(takes: takes)
        case .nothing, .wanted: Say(takes: [])
        case .line, nil: nil
        }
    }

    /// The animation: a rule's reaction, or the brain's finish, wake_up or notice;
    /// nil for a brain reaction with none, a `react`.
    public var anim: String?
    /// How it's said.
    public var voice: Voice?
    /// A rule's single ring or voice take expires with this request.
    var attentionID: Int?
    var ring = false
    public var mood: String?
    /// With an animation, how many times its design plays; with a `mood`
    /// and no animation, how many loops of the design it's drawn in the
    /// face holds. Nil sends none, which the device reads as 1.
    public var loops: Int?
    /// With the finish, or a face for a finished turn, whose turn it was;
    /// nil sends none.
    public var who: Who?
    /// With task_complete, the turn's outcome: `success` or `failure`;
    /// the device plays a variation for it. With a face for another
    /// agent's finished turn, how it ended, for its sign. Nil sends none.
    public var outcome: Outcome?
    public enum Outcome: String, Codable, Sendable { case success, failure }
    /// With task_complete, the tier its turn reached (`turn(lengthMs:)`),
    /// which the device may size the finish by. Nil sends none.
    public var turn: Int?
    /// The variation to play, from 1, when one is wanted; nil sends none,
    /// and the device picks.
    public var variant: Int?
    /// What the buddy holds up on a sign while it plays (`Signs`); nil
    /// for none.
    public var sign: String?
    /// With a brain reaction to what you said, its reply
    /// (`MomentOutput.replies`): the board plays its pack's clip for it
    /// over the face. Nil sends none.
    public var reply: String?
    /// With a reply, one of the board's own screens that shows the rest of
    /// the answer once its sign has been read: `drawer`, the agents'
    /// drawer, for a question about all of them (`StatusReply`). Nil sends
    /// none.
    public var show: Screen?
    public enum Screen: String, Codable, Sendable { case drawer }
    /// Why it plays, short enough for the board's lane (`Narration.fact`):
    /// the board shows it there while the reaction plays and nothing is
    /// said. Nil sends none.
    public var reason: String?
    /// An invite, after a skit: once the Moment has played, Boop turns to
    /// you in its pose and waits for the one touch, then plays the payoff
    /// or a shrug, all before the `do` ends. The board says how it ended
    /// (`ev invite`). Nil sends none.
    public var invite: Invite?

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
    /// The first moment of your day, or the one that tells the dream: it
    /// plays whole. Its sign waits until its words end, and the work stream
    /// waits until it's over.
    public var greeting = false
    /// Its sign goes low, in the lane, so the face stays clear: up to
    /// `NoteRules.signMax` characters, once its words end.
    public var low = false
    /// A celebration's words, held low in gold with the rim glowing gold
    /// (`level 13!`), beside its `sign` or alone, so one moment shows two
    /// things: today's ring closing on the sign, the level on the gold.
    /// At most `Signs.maxLength` characters. Nil sends none.
    public var gold: String?
    /// What the gold's words have before them: `ring` for today's ring,
    /// `gold`, `silver` or `bronze` for a league's medal, else a star,
    /// which nil gets too.
    public var mark: Mark?
    public enum Mark: String, Codable, Sendable { case ring, gold, silver, bronze, star }
    /// The XP the moment's event earned, shown on its low sign or its
    /// finish's as "+5 XP". Nil sends none.
    public var xp: Int?
    /// A clip of the pack's to play as its face starts, as a reply's does
    /// (`reply-<name>`), with none of a reply's rights. Nil sends none.
    public var clip: String?
    /// Queued behind a finish, as the agent's line or a remark is: it waits
    /// in the device's queue as long as the finish waits and plays
    /// (`BoopDevice.behindFinishTTL`). Not sent.
    public var behindFinish = false
    /// The longest it may wait in the device's queue, an invite in flight
    /// or not, or nil for the usual (`Reactions.ttl`): a line of the
    /// writer's no longer than its moment stays fresh. Not sent.
    public var waitsMs: Int?
    /// It answers a touch, a poke or a gesture: it plays at once
    /// (`BoopDevice.play(brain:finishing:)`). Not sent.
    public var answersTouch = false

    public init(anim: String? = nil, say: Say? = nil, mood: String? = nil, loops: Int? = nil,
                who: Who? = nil, outcome: Outcome? = nil, turn: Int? = nil, variant: Int? = nil,
                sign: String? = nil, reason: String? = nil) {
        self.reason = reason
        self.anim = anim
        voice = say.map { $0.takes.isEmpty ? .nothing : .recorded($0.takes) }
        self.mood = mood
        self.loops = loops
        self.who = who
        self.outcome = outcome
        self.turn = turn
        self.variant = variant
        self.sign = sign
    }

    /// A finished turn's length as a finish's `turn`: the tier it reached,
    /// as the tags count them (`Tags.tiers`), from 1 for `tier1` to 3
    /// for `tier3`, and 0 short of the first.
    public static func turn(lengthMs: Int64) -> Int {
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
        if let turn { args["turn"] = .int(turn) }
        if let variant { args["variant"] = .int(variant) }
        if let sign { args["sign"] = .string(sign) }
        if let reason { args["reason"] = .string(reason) }
        if let invite { args["invite"] = invite.json }
        if let reply { args["reply"] = .string(reply) }
        if let show { args["show"] = .string(show.rawValue) }
        if greeting { args["greeting"] = true }
        if low { args["low"] = true }
        if let gold { args["gold"] = .string(gold) }
        if let mark { args["mark"] = .string(mark.rawValue) }
        if let xp { args["xp"] = .int(xp) }
        if let clip { args["clip"] = .string(clip) }
        if let who { args["who"] = ["agent": .string(who.agent), "thread": .string(who.thread)] }
        if let say { args["say"] = say.json }
        if let attentionID { args["attn"] = .int(attentionID) }
        if ring { args["ring"] = .bool(true) }
        if let mood { args["mood"] = .string(mood) }
        if let loops { args["loops"] = .int(loops) }
        return args
    }
}
