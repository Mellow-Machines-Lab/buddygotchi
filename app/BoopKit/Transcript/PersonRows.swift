import Foundation
import MellowHarness

// What you do to Boop and at the Mac, as rows of the transcript.

/// `poke`: you tapped the screen, or pressed BOOT with nobody in line.
public struct PokeRow: TranscriptRow {
    public enum Specific: String, Codable, Sendable { case input }
    /// BOOT's says so; a finger's says nothing.
    public enum Source: String, Codable, Sendable { case button }
    public var specificType = Specific.input
    /// Whether it slept as you poked it.
    public var asleep: Bool?
    public var src: Source?
    /// A boop on the nose, or a tickle.
    public var way: Touch.Way?
    /// Setup asked you for it.
    public var asked: Bool?

    public static let example = PokeRow(asleep: false, src: .button, way: .tickle, asked: true)
}

/// `press`: BOOT, for the next agent in line; a row picked in the board's
/// drawer; or a tap on the card Boop holds.
public struct PressRow: TranscriptRow {
    public enum Specific: String, Codable, Sendable { case button, drawer, card }
    public var specificType: Specific

    public static let example = PressRow(specificType: .button)
}

/// `invite`: how an invite of Boop's ended, as the board decided it.
public struct InviteRow: TranscriptRow {
    public var specificType: Moment.Invite.End
    public var skit: String
    public var touch: String?
    /// How long after the pose began.
    public var ms: Int?
    /// It offered to say something.
    public var offer: Bool?
    public var pose: Skit.Invite.Pose?

    public static let example = InviteRow(specificType: .answered, skit: "high_five", touch: "tap", ms: 1200, offer: true, pose: .palm)
}

/// `gesture` and `gesture_end`: a touch that isn't a poke, or a finger held
/// on the needs-you screen to dismiss it.
public struct GestureRow: TranscriptRow {
    /// A `Touch`, or `dismiss`.
    public var specificType: AnyWord
    /// Whether a pick-up woke it.
    public var asleep: Bool?
    /// A stroke the wrong way.
    public var way: Touch.Way?

    public static let example = GestureRow(specificType: "pickup", asleep: true, way: .ruffle)

    public func check() throws {
        let did = specificType.rawValue
        if Touch(rawValue: did) == nil, did != Core.dismissGesture { throw ShapeProblem("specific_type: \(did) is not a touch") }
    }
}

/// `link_start`, `link_end` and `link`: the board's link up, down, and a
/// hello new on it.
public struct LinkRow: TranscriptRow {
    public enum Specific: String, Codable, Sendable { case board, hello }
    public var specificType: Specific

    public static let example = LinkRow(specificType: .board)
}

/// `talk`: what you said to Boop on push-to-talk, scrubbed.
public struct SaidRow: TranscriptRow {
    public var specificType: Core.Talker
    public var words: String

    public static let example = SaidRow(specificType: .device, words: "how is it going?")
}

/// `presence_start`: you stepped away; why, and since when.
public struct AwayRow: TranscriptRow {
    public var specificType: AnyWord
    public var since: Int64

    public static let example = AwayRow(specificType: "locked", since: 1_798_000_000_000)
}

/// `presence_end`: you're back, by what showed it, away since then.
public struct BackRow: TranscriptRow {
    public var specificType: AnyWord
    public var since: Int64?

    public static let example = BackRow(specificType: "unlocked", since: 1_798_000_000_000)
}

/// `lock_start`: the Mac's screen locked.
public struct LockRow: TranscriptRow {
    public enum Specific: String, Codable, Sendable { case locked }
    public var specificType = Specific.locked

    public static let example = LockRow()
}

/// `lock_end`: it unlocked, locked since then.
public struct UnlockRow: TranscriptRow {
    public enum Specific: String, Codable, Sendable { case unlocked }
    public var specificType = Specific.unlocked
    public var since: Int64?

    public static let example = UnlockRow(since: 1_798_000_000_000)
}

/// `world`: another buddy's gestures, together.
public struct WorldRow: TranscriptRow {
    public var specificType: World.GestureKind
    public var count: Int
    /// Each kind's count, when more than one kind came.
    public var counts: [String: Int]?
    public var fromId: String?
    public var fromName: String?
    public var fromRegion: World.Region?
    /// They waited for the morning.
    public var held: Bool?
    /// Whether the board plays it: past the hour's few, it only counts.
    public var plays: Bool?

    public static let example = WorldRow(specificType: .wave, count: 2, counts: [:], fromId: "b1", fromName: "Pip",
                                         fromRegion: .americas, held: true, plays: false)

    public func check() throws {
        for kind in (counts ?? [:]).keys.sorted() where World.GestureKind(rawValue: kind) == nil {
            throw ShapeProblem("counts.\(kind): no such field")
        }
    }
}

/// `world`, as last week's place in the league.
public struct LeagueRow: TranscriptRow {
    public var specificType = AnyWord(rawValue: World.leagueKind)
    public var place: Int
    public var xp: Int
    public var of: Int
    public var week: String

    public static let example = LeagueRow(place: 3, xp: 410, of: 28, week: "2026-W51")
}
