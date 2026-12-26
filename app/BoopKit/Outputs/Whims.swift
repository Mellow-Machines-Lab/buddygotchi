import Foundation
import MellowHarness

/// Boop's whims: the small things it does on its own from how it feels, a
/// hop when it's proud, a peek at you when it wants company, a yawn late
/// in the day. A whim is a Moment with no outside event: a face, small,
/// and one clip of the pack's rig over it, in silence, with nothing held
/// up and nothing asked of you.
///
/// Which whim, or none, is the feelings brain's pick (`FeelingsNet.whims`),
/// at a check-in, working or idle. When one may play at all is plain
/// rules, here: never while something needs you, you're away or Boop
/// listens (`Core.mayBeOwnBeat`), never while it has dozed off or is on
/// Quiet, at most one in `everyMs` and `perDay` a Boop day, and never one
/// of the `restCount` it did last.
public enum Whims {
    /// A whim: the clip it plays (a name of the pack's rig, which a board
    /// without it leaves out: the face alone shows), and the face it plays in.
    public struct Whim: Equatable, Sendable {
        public let id: String
        public let clip: String
        public let face: String
        /// What HISTORY says it did.
        public let did: String
        /// It looks for you: one of Boop's few tries (`IdleBeat.reached`).
        public var looks = false
    }

    public static let all: [Whim] = [
        Whim(id: "hop", clip: "hop", face: "happy", did: "did a little hop"),
        Whim(id: "hopeful", clip: "hopeful", face: "affectionate", did: "looked up at you, hoping", looks: true),
        Whim(id: "peek", clip: "think-peek", face: "curious", did: "peeked over at you", looks: true),
        Whim(id: "chin", clip: "think-chin", face: "focused", did: "thought the work over"),
        Whim(id: "twiddle", clip: "think-twiddle", face: "determined", did: "twiddled its thumbs"),
        Whim(id: "drum", clip: "think-drum", face: "annoyed", did: "drummed its fingers"),
        Whim(id: "sink", clip: "think-sink", face: "sad", did: "sighed and slumped"),
        Whim(id: "yawn", clip: "think-yawn", face: "calm", did: "yawned"),
        Whim(id: "stretch", clip: "stretch", face: "calm", did: "had a stretch"),
        Whim(id: "look", clip: "look-around", face: "curious", did: "looked round the room"),
        Whim(id: "rock", clip: "think-rock", face: "calm", did: "rocked from side to side"),
        Whim(id: "melt", clip: "melt", face: "calm", did: "melted into a puddle"),
        Whim(id: "spin", clip: "greet-spin", face: "happy", did: "spun round once"),
        Whim(id: "sway", clip: "greet-sway", face: "happy", did: "swayed to a tune of its own"),
        Whim(id: "glow", clip: "ack-glow", face: "affectionate", did: "glowed a little"),
        Whim(id: "ceiling", clip: "think-ceiling", face: "calm", did: "daydreamed along the ceiling"),
        Whim(id: "weigh", clip: "think-weigh", face: "curious", did: "weighed something up"),
        Whim(id: "giggle", clip: "invite-giggle", face: "amused", did: "giggled to itself"),
        Whim(id: "settle", clip: "settle", face: "calm", did: "settled in"),
        Whim(id: "search", clip: "idle-lonely", face: "lonely", did: "looked around for you", looks: true),
    ]

    public static func whim(_ id: String) -> Whim? { all.first { $0.id == id } }

    /// The least time between two whims, and the most a Boop day.
    public static let everyMs: Int64 = 15 * 60_000
    public static let perDay = 24
    /// How many of its last whims rest, so a quiet day isn't two in turn.
    public static let restCount = 5

    /// The fact a whim's `did` carries, with its id.
    public static let fact = "whim"

    /// When each whim in the log played, oldest first, with its id.
    public static func played(_ log: LogView) -> [(id: String, at: Int64)] {
        log.events.filter { $0.kind == Event.did && $0.action == MomentOutput.outputName && $0[fact]?.string != nil }
            .map { ($0[fact]?.string ?? "", $0.at) }
    }

    /// The whims Boop may pick among at `at`, or none when it has no room
    /// for one: one played within `everyMs`, or `perDay` have this Boop
    /// day. The last `restCount` played are left out, and those that look
    /// for you unless it `mayLook`.
    public static func offered(at: Int64, log: LogView, mayLook: Bool = true, day: (Int64) -> String) -> [Whim] {
        let played = played(log)
        if let last = played.last, at - last.at < everyMs { return [] }
        let today = day(at)
        guard played.filter({ day($0.at) == today }).count < perDay else { return [] }
        let rest = Set(played.suffix(restCount).map(\.id))
        return all.filter { !rest.contains($0.id) && (mayLook || !$0.looks) }
    }
}
