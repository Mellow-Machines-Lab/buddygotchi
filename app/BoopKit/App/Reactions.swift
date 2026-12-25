import AgentHooks
import Foundation
import MellowHarness
import LinkKit

/// The brain's reactions on the device, until each ends.
/// The device decides what plays when (its queue, linkkit/SPEC.md §4):
/// each reaction goes out at once, a `do` that waits in the queue there, and the
/// link hands back how it came out, once. This
/// reads that as its handle's end, holds a reaction your tap cut short in
/// progress until the pokes stop, and keeps where a tap on the brain's
/// finish opens its thread while the finish may still
/// play or linger after, a link that drops briefly included, since the
/// device plays on. The device alone says a tap landed on a finish, so
/// this keeps each until the link would have given up on it, past its
/// `ended`.
///
/// On the runtime's queue and clock. Its bookkeeping is done before any
/// handle is finished, so what an end sets off may call back in.
public final class Reactions {
    /// How a reaction your tap cut short reads while the pokes go on, in
    /// the logs: the eval's steps say it so (EVALS.md §1).
    public static var tapCut: String { "cut short: you tapped \(CharacterPack.active.name)" }

    /// The handles of reactions your tap cut short: in progress while the
    /// pokes go on, so the pokes after it don't get it again, and done
    /// once they stop (`pokesStopped`).
    public private(set) var cutByTap: [Pending] = []
    /// Where a tap on each finish sent opens its thread, by its `do` id,
    /// until the link would have given up on it.
    public private(set) var opens: [Int: (thread: ThreadRef, until: Int64)] = [:]

    /// The invite in flight: the `do` that asks it, from when it's sent
    /// until its `ended`, and until when it may hold the device's queue.
    public private(set) var invite: (id: Int, until: Int64)?

    /// The invite this session asked last, by its skit and touch, which
    /// the board sends back with its end: an end of any other (a former
    /// session's, still queued on the board) ends nothing of this one.
    public private(set) var asked: (skit: String, touch: String)?

    public init() {}

    /// Whether the board's end of `skit`'s invite, with `touch`, may be
    /// the invite asked last: this session's, or with none asked yet, the
    /// transcript's (`InviteLedger.ends`), a former session's own.
    public func isAsked(skit: String, touch: String?) -> Bool {
        guard let asked else { return true }
        return asked.skit == skit && (touch ?? asked.touch) == asked.touch
    }

    /// The `do` sent as `id` at `now`, waiting up to `ttl` in the queue,
    /// asks `invite`: it holds the queue up to the pose's own wait and
    /// `BoopDevice.inviteHoldsMs` after.
    public func sent(_ id: Int, inviting invite: Moment.Invite, ttl: Int, now: Int64) {
        self.invite = (id, now + Int64(ttl + BoopDevice.inviteHoldsMs(invite.ms * invite.times)))
        asked = (invite.skit, invite.touch.rawValue)
    }

    /// What has had its Moment, and what has had a late thought too, the
    /// newest `admittedMost` of each.
    private var had: [Int] = [], late: [Int] = []
    static let admittedMost = 64

    /// Whether `moment` may play: one Moment to each thing it's about, and
    /// one late thought (`Moment`). One about nothing always may. Counted
    /// as it's asked.
    public func admits(_ moment: Moment) -> Bool {
        guard let key = moment.about else { return true }
        func first(_ keys: inout [Int]) -> Bool {
            guard !keys.contains(key) else { return false }
            keys = (keys + [key]).suffix(Self.admittedMost)
            return true
        }
        return moment.reflex == nil ? first(&late) : first(&had)
    }

    /// The `do`s in flight, in the order the board plays them, and whether
    /// each is a finish: the first is the one playing.
    private var playing: [(id: Int, finish: Bool)] = []

    /// The `do` sent as `id`: ahead of those that wait, if it plays at once.
    public func sent(_ id: Int, finish: Bool, atOnce: Bool) {
        playing.insert((id, finish), at: atOnce ? 0 : playing.count)
    }

    /// Whether a touch's answer would cut what mustn't be: a finish, or an
    /// invite, that plays now. One still waiting its turn plays after it.
    public var holdsTouch: Bool { playing.first.map { $0.finish || $0.id == invite?.id } ?? false }

    /// The `do` sent as `id` ended: an invite it asked holds the queue no
    /// more, nor a finish.
    public func ended(_ id: Int) {
        if invite?.id == id { invite = nil }
        playing.removeAll { $0.id == id }
    }

    /// How long a `do` sent at `now` may wait in the queue, `ttl` its own:
    /// while an invite is in flight, until the invite would be over, as the
    /// pose holds the queue until its payoff or shrug ends. With its own,
    /// the ring's gold after a win that invites a tap would be skipped late.
    /// Never past `most`, for a line that is news only so long.
    public func ttl(_ ttl: Int, now: Int64, most: Int? = nil) -> Int {
        let waits = invite.map { $0.until > now ? max(ttl, Int($0.until - now)) : ttl } ?? ttl
        return most.map { min(waits, $0) } ?? waits
    }

    /// The finish sent as `id` at `now`, waiting up to `ttl` in the queue:
    /// a tap on it opens `thread`.
    public func sent(_ id: Int, opens thread: ThreadRef, ttl: Int, now: Int64) {
        opens[id] = (thread, now + Int64(ttl) + DeviceLink.answerGraceMs)
    }

    /// Once a second: forgets the finishes the link has given up on, and
    /// an invite past its time.
    public func tick(now: Int64) {
        opens = opens.filter { $0.value.until > now }
        if let invite, invite.until <= now { self.invite = nil }
    }

    /// The thread a tap on the finish `id` opens: the device said the tap
    /// landed on it, as it played or lingered after. Nil once the link
    /// has given up on it.
    public func opens(finish id: Int) -> ThreadRef? { opens[id]?.thread }

    /// How the reaction whose handle is `pending` came out: its end, or
    /// nil, holding it while the pokes go on, when your tap cut it.
    public func read(_ outcome: DeviceLink.Outcome, _ pending: Pending) -> Pending.End? {
        guard let end = Self.end(outcome) else {
            cutByTap.append(pending)
            return nil
        }
        return end
    }

    /// The pokes stopped, or something else happened: the reactions a tap
    /// cut short end as done, since you saw them begin.
    public func pokesStopped() {
        let held = cutByTap
        cutByTap = []
        for pending in held { pending.finish(.done) }
    }

    /// How a reaction ended, from the device's
    /// `ended` or the link's failure; nil for a cut by your tap, which is
    /// held until the pokes stop.
    public static func end(_ outcome: DeviceLink.Outcome) -> Pending.End? {
        switch outcome {
        case .ended(let ended):
            switch (ended.how, ended.why) {
            case (.done, _): return .done
            case (.cut, "tap"): return nil
            case (.cut, let why): return .failed("cut short" + (why.flatMap { cutBy[$0] }.map { ": " + $0 } ?? ""))
            case (.skipped, "late"): return .failed("waited too long")
            case (.skipped, BoopDevice.micOn): return .failed("the mic went on")
            case (.skipped, let why?): return .failed(skippedBy[why] ?? "skipped: " + why)
            case (.skipped, nil): return .failed("skipped")
            }
        case .failed(let failure):
            // No device connected, the device disconnected, or it never
            // said it ended: in the link's own words.
            return .failed(failure.description)
        }
    }

    /// What cut a reaction short, as its end says it; a tap's holds it
    /// until the pokes stop, and `reset` is a tool's.
    static let cutBy = [
        "now": "something newer played",
        "needs_you": "something needed you",
        BoopDevice.micOn: "the mic went on",
        "facedown": "it was put face down",
    ]

    /// Why the board's behaviour refused a reaction, as its end says it:
    /// HISTORY tells the brain what really happened.
    static let skippedBy = [
        "needs_you": "something needed you",
        BoopDevice.listening: "it was listening to you",
        "not_listening": "it wasn't listening",
        "no_app": "the board hadn't heard from the Mac",
        "nothing": "it had nothing it could play",
        "stale": "a new turn had started",
    ]
}
