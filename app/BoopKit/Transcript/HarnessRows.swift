import Foundation
import MellowHarness

// What the harness writes of Boop: what it did, how that ended, and each
// time the decision was asked. They have no `specific_type`.

/// `did`: something Boop did, or didn't and why. `action` says what; the
/// facts after it are each action's own.
public struct DidRow: CheckedShape {
    public var action: String
    public var by: String
    public var ok: Bool
    /// The row it's for.
    public var `for`: Int?
    /// The line HISTORY shows.
    public var message: String?
    /// It plays on: an `ended` follows.
    public var open: Bool?
    public var voice: String?
    /// How long doing it took.
    public var latencyMs: Int?

    // What it said and showed.
    /// The recordings, by their ids.
    public var takes: [String]?
    /// The kind of line it wished for (`Wish.name`), and true where the
    /// voice has none like it, so the nearest was said.
    public var wish: String?
    public var wishMissed: Bool?
    public var sign: String?
    /// The skit played, by its id.
    public var skit: String?
    public var clip: String?
    /// The reply it was: `hush`, `bye`.
    public var reply: String?
    /// Why, for the popover.
    public var reason: String?
    /// How a recording was found, and how near it is.
    public var ladder: NearestRecording.Step?
    public var ladderScore: Double?

    // Which kind of thing it was, for the limits that count them.
    public var touchWord: Bool?
    public var played: Bool?
    public var workLine: Bool?
    public var routineSaid: Bool?
    /// The Moment was a big win's gold rush (`MomentOutput.goldFact`).
    public var gold: Bool?
    public var goodNight: Bool?
    public var waved: Bool?
    public var checkInFace: Bool?
    /// Said out loud by the writer.
    public var aloud: Bool?
    /// What said its line (`MomentOutput.saidByFact`).
    public var saidBy: String?
    public var beat: String?
    public var reach: Bool?
    public var whim: String?
    public var remark: String?
    public var aside: String?
    /// It held up the words an agent offered.
    public var offeredLine: Bool?
    public var otherAgent: String?
    public var noticing: String?
    public var noticingLine: String?
    public var noticingSmall: Bool?
    public var noticingAsked: Bool?
    public var mindWords: Bool?
    public var makingUpFirst: Bool?
    public var makingUpBy: String?
    public var makingUpMood: String?
    /// What it brought up: a notice, and a remembered line by its text.
    public var notice: String?
    public var noticeKey: String?
    public var felt: String?

    // An invite.
    public var invite: Skit.Invite.Pose?
    public var inviteSkipped: Skit.Invite.Pose?
    public var offer: Bool?

    // A change of mood.
    public var from: String?
    public var to: String?
    public var level: Int?
    public var was: Int?
    public var eased: String?
    public var fade: Bool?
    public var closer: Bool?

    // A word of the work stream.
    public var `as`: String?
    public var word: String?
    public var session: String?

    // A thread it opened, and a nudge.
    public var agent: String?
    public var thread: String?
    public var more: Int?
    /// Whether the thread it opened waited on you.
    public var waiting: Bool?
    public var nudge: Int?
    public var requestKind: String?
    public var ring: Bool?

    public static let example = DidRow(
        action: "react", by: "rule", ok: true, for: 12, message: "Boop had an excited moment.", open: true, voice: "boop", latencyMs: 2,
        takes: ["win.finally__excited"], wish: "relief, long", wishMissed: true, sign: "shop is done!", skit: "high_five", clip: "cheer", reply: "hush",
        reason: "claude finished", ladder: .plain, ladderScore: 0.83, touchWord: true, played: true, workLine: true, routineSaid: true, gold: true, goodNight: true, waved: true,
        checkInFace: true, aloud: true, saidBy: "elevenlabs/eleven_v4", beat: "musing", reach: true, whim: "hum", remark: "longest_yet", aside: "weather", offeredLine: true, otherAgent: "landing",
        noticing: "rain start", noticingLine: "rain-started", noticingSmall: true, noticingAsked: true, mindWords: true,
        makingUpFirst: true, makingUpBy: "poke", makingUpMood: "grumpy", notice: "long_day", noticeKey: "long_day 2026-12-23",
        felt: "You ship on Fridays.", invite: .palm, inviteSkipped: .nose, offer: true,
        from: "calm", to: "happy", level: 2, was: 1, eased: "kind_words", fade: true, closer: true, as: "low", word: "test",
        session: "claude/s1", agent: "claude", thread: "shop", more: 2, waiting: true, nudge: 1, requestKind: "permission", ring: true)
}

/// `ended`: how a `did` that played on ended.
public struct EndedRow: CheckedShape {
    public var action: String
    public var by: String
    public var `for`: Int
    public var outcome: Ending
    public var why: String?

    public static let example = EndedRow(action: "react", by: "rule", for: 14, outcome: .failed, why: "busy")

    public func check() throws { try outcome.check(why: why) }
}

/// `pass`: the decision asked about a row, and what it answered.
public struct PassRow: CheckedShape {
    public struct Answer: Codable, Sendable {
        public var choice: String
        /// Each option's probability.
        public var p: [String: Double]?
    }
    public var `for`: Int?
    public var brain: String?
    public var by: String?
    public var answers: [String: Answer]
    public var ms: Int
    /// Why its answers were let go, or why it was never asked.
    public var dropped: String?
    public var held: String?
    public var voice: String?

    public static let example = PassRow(for: 12, brain: "rules", by: "dashboard", answers: [:], ms: 3, dropped: "too late",
                                        held: "a reaction is playing", voice: "boop")
}
