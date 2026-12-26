import Foundation
import MellowHarness

/// One kind of moment that has takes of its own and always speaks: the
/// pack's `skits` in `character.json` (characters/CHARACTER.md §8), each the
/// slots of the rules' reading (`RulesDecision.Slot`) it plays at. Its takes
/// are the voice's, part `skit`, its id their meaning. It may have a clip
/// of the pack's, which its Moment plays as its face starts, and an invite:
/// after it plays, Boop asks for one touch, and the touch pays off.
public struct Skit: Equatable, Sendable {
    public let id: String
    public let slots: [RulesDecision.Slot]
    /// The pack's clip its Moment plays as its face starts (`Moment.clip`),
    /// before any invite, or nil for the face alone.
    public let clip: String?
    /// What it asks of you after it plays, or nil for nothing.
    public let invite: Invite?

    /// The most bytes a clip's name has: what the board keeps of one
    /// (firmware `kReplyBytes`, less its end).
    public static let clipBytes = 15
    /// The most bytes a skit's id has: what the board keeps of one to name
    /// the invite it ends (firmware `kSkitBytes`, less its end).
    public static let idBytes = 15

    /// Whether `name` is one the board keeps whole in `bytes`: letters,
    /// digits or dashes, so it's never escaped either.
    static func fits(_ name: String, _ bytes: Int) -> Bool {
        !name.isEmpty && name.utf8.count <= bytes && name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
    }

    public init(id: String, slots: [RulesDecision.Slot], clip: String? = nil, invite: Invite? = nil) {
        self.id = id
        self.slots = slots
        self.clip = clip
        self.invite = invite
    }

    /// The pack's invite for a skit (`character.json`'s `invite`): the pose
    /// Boop turns to you in, the one touch it asks for, and what that touch
    /// pays off with. The board plays each by its name.
    public struct Invite: Equatable, Sendable {
        /// A palm held up, a lean in, its back turned to you, its nose
        /// pressed to the glass, or both arms up.
        public enum Pose: String, Codable, CaseIterable, Sendable { case palm, lean, back, nose, up }
        /// A tap (on the Mac a poke), a stroke, or a lift off the desk.
        public enum Touch: String, Codable, CaseIterable, Sendable {
            case tap, stroke, lift

            /// The touch it is on the Mac.
            public var touch: BoopKit.Touch {
                switch self {
                case .tap: .poke
                case .stroke: .stroke
                case .lift: .pickup
                }
            }
        }
        /// A high five, a purr, a sigh of relief, a giggle, a wiggle in
        /// your hand.
        public enum Payoff: String, Codable, CaseIterable, Sendable { case highfive, purr, sigh, giggle, wiggle }

        public let pose: Pose
        public let touch: Touch
        public let payoff: Payoff
        /// How many of the touch it takes before it pays off: 1, or 2 for
        /// the grumpy back, which shrugs the first off (`timesRange`).
        public let times: Int

        public static let timesRange = 1...3

        public init(pose: Pose, touch: Touch, payoff: Payoff, times: Int = 1) {
            self.pose = pose
            self.touch = touch
            self.payoff = payoff
            self.times = min(max(times, Self.timesRange.lowerBound), Self.timesRange.upperBound)
        }
    }
}

/// When a skit plays, and whether it swears: plain functions of the slot
/// an event reads as and its line's facts, the table here and nowhere else
/// (`SkitTests` pins it). The brain never vetoes one: its Moment plays,
/// in the slot's face when the brain picked none (`MomentOutput`).
public enum Skits {
    /// A skit playing: which, and whether it swears.
    public struct Play: Equatable, Sendable {
        public let skit: Skit
        public let swears: Bool
    }

    /// What a musing asks after it: in a quiet stretch, with nothing else
    /// to hold up, Boop leans in for a pet. No skit of the pack's: it has
    /// no slot and no takes, only the invite, which the board ends by this id.
    public static let quiet = Skit(id: "quiet", slots: [], invite: Skit.Invite(pose: .lean, touch: .stroke, payoff: .purr))

    /// A check failing plays its skit at this one in a row: the first two
    /// are no drama yet, and those after it are the same news again.
    public static let checkFailingFrom = 3
    /// A failed turn swears with this many failed checks on the way.
    public static let swearsAtChecksFailed = 2

    /// The skit that plays at `slot`, by the event's line's `facts`, or nil
    /// for none: the one of `skits` that lists the slot, unless the table
    /// says it waits. It swears only when `swears` (the soul's, `Soul.swears`)
    /// and the failures have piled up.
    ///
    /// | The slot | It plays | It swears |
    /// | --- | --- | --- |
    /// | `checkFailing` | at the 3rd failed check in a row (`failed_before` 2) | always |
    /// | `failed`, `failedVeryLong`, `gaveUp` | always | with 2 or more failed checks in the turn (`checks_failed`) |
    /// | `checkFixed` | but at a small one: a single failure's, after another fix in the turn | never |
    /// | Any other the pack's skits list | always | never |
    /// | One no skit lists | no | |
    /// | A finish that names no thread: chat's, or a question back | no | |
    public static func play(slot: RulesDecision.Slot, facts: [String: JSONValue], swears: Bool, in skits: [Skit]) -> Play? {
        // A finish that names no thread (a chat turn's nod or wince, a
        // question's tilt) is the move alone, in silence.
        if MomentRule.finish(facts) != nil, !MomentRule.namesTurn(facts) { return nil }
        guard let skit = skits.first(where: { $0.slots.contains(slot) }) else { return nil }
        switch slot {
        case .checkFailing:
            guard facts["failed_before"]?.int == Int64(checkFailingFrom - 1) else { return nil }
            return Play(skit: skit, swears: swears)
        case .failed, .failedVeryLong, .gaveUp:
            return Play(skit: skit, swears: swears && (facts["checks_failed"]?.int ?? 0) >= Int64(swearsAtChecksFailed))
        // A small fix (`MomentRule.size`) is its face alone.
        case .checkFixed where (facts["failed_before"]?.int ?? 0) < MomentRule.hardFrom && (facts["fixes_before"]?.int ?? 0) > 0:
            return nil
        default:
            return Play(skit: skit, swears: false)
        }
    }
}
