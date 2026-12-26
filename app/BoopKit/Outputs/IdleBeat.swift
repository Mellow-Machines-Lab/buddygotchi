import Foundation
import MellowHarness

/// Boop's own beat at an idle check-in: the one thing it may hold up
/// there. Code deals it: of the three kinds, the first in `Kind`'s order
/// that has something due, under one cap. Only while Boop may start
/// something of its own (`Core.mayBeOwnBeat`) and you're on no call; dozed off, nothing. The brain is
/// only asked whether to hold it up, or nothing
/// (`Decision.sign`). A remembered line goes on the low sign.
///
/// In a long working stretch a working check-in may deal one too, under
/// the same cap and in the same order, but no musing (`atWork`): the
/// rules hold it up on their own Moment, with no pass
/// (`MomentOutput.ruled`).
public enum IdleBeat {
    /// The kinds, in the order they're dealt.
    ///
    /// | Kind | What it is | Its own rest | On Quiet |
    /// | --- | --- | --- | --- |
    /// | waiting | The notice that an agent has sat idle a while | a Boop day for each agent | yes |
    /// | remembered | A remembered line (`Memory.Felt`) | 14 days for each line | no |
    /// | musing | An `[idle]` line of `sign-lines/everyday.md` | until half of those that fit had their turn (`Signs.musings`) | no |
    public enum Kind: String, CaseIterable, Sendable {
        case waiting, remembered, musing

        /// Whether it comes on Quiet: only an
        /// agent waiting on you, which is of use to you.
        var always: Bool { self == .waiting }
        /// Whether it comes at a working check-in: all but a musing, an
        /// idle thought ("quiet day...") that's wrong over work.
        var atWork: Bool { self != .musing }
    }

    /// What's due: its kind, the signs for it, a few to choose among
    /// where the pack has them, and what its kind carries.
    public struct Candidate {
        public var kind: Kind
        public var signs: [String]
        public var notice: Notices.Notice?
        public var remembered: Memory.Felt?
        /// Its signs call you (`missed`), after hours with no touch or word.
        public var reaches = false

        public init(_ kind: Kind, signs: [String], notice: Notices.Notice? = nil, remembered: Memory.Felt? = nil) {
            self.kind = kind
            self.signs = signs
            self.notice = notice
            self.remembered = remembered
        }
    }

    /// The one cap: how far apart idle beats are, and the most a Boop day.
    /// Far enough apart that a long day alone still has one in the evening,
    /// near enough that a thread's hour of news (`Notices.waitingMs`) isn't missed.
    public static let everyMs: Int64 = 75 * 60_000
    public static let perDay = 8
    /// The most signs offered to choose among.
    public static let mostOffered = 5

    /// The fact a Moment's record carries when it showed an idle beat: its kind.
    public static let fact = "beat"

    /// Left alone, Boop keeps itself busy and tries for you only now and
    /// then: a sign that calls you (an `[idle missed]` line, once you've
    /// given it no touch or word for `missedMs`), a whim that looks for you
    /// (`Whims.Whim.looks`) or the ask for a pet. One of them in
    /// `reachEveryMs`, by the pack's `[ask look reached]` and
    /// `[ask quiet reached]` (`Manners`).
    public static let missedMs: Int64 = 2 * 60 * 60_000
    public static let reachEveryMs: Int64 = 2 * 60 * 60_000
    /// The fact of a Moment that tried.
    public static let reachFact = "reach"

    /// Whether Boop tried for you within `reachEveryMs` of `at`.
    public static func reached(_ log: LogView, at: Int64) -> Bool {
        log.lastDid(MomentOutput.outputName) { $0["ok"]?.bool == true && $0[reachFact]?.bool == true }.map { at - $0.at < reachEveryMs } ?? false
    }

    /// When each idle beat in `log` was shown.
    public static func shownAt(_ log: LogView) -> [Int64] {
        log.events.filter { $0.kind == Event.did && $0.action == MomentOutput.outputName && $0["ok"]?.bool == true && $0[fact] != nil }.map(\.at)
    }

    /// Whether the cap has room at `now`, by when the others were shown.
    public static func room(_ shownAt: [Int64], now: Int64, sameDay: (Int64) -> Bool) -> Bool {
        !shownAt.contains { now - $0 < everyMs } && shownAt.filter(sameDay).count < perDay
    }

    /// The one candidate due: the first kind in order that `offer`s
    /// something, if the cap has `room`. On `quiet`, only an agent waiting
    /// on you; `atWork`, no musing.
    public static func due(room: Bool, quiet: Bool, atWork: Bool = false,
                           offer: (Kind) -> Candidate?) -> Candidate? {
        guard room else { return nil }
        for kind in Kind.allCases where (kind.always || !quiet) && (kind.atWork || !atWork) {
            if let c = offer(kind), !c.signs.isEmpty { return c }
        }
        return nil
    }

    /// A working stretch at least this long (`tier2`) may have a beat at
    /// its check-in, and none within this long of a Moment.
    public static let workStretchMs: Int64 = 5 * 60_000
    public static let afterMomentMs: Int64 = 60_000

    /// Whether a working check-in may deal a beat: the agents have worked
    /// `stretchMs` (from the working stretch's start), at least
    /// `workStretchMs`; Boop may start something of its own (`mayStart`:
    /// you're at the Mac, nothing needs you, not listening, awake, and no
    /// Moment started or ended in the last `afterMomentMs`); not Quiet.
    public static func atWork(stretchMs: Int64?, mayStart: Bool, quiet: Bool) -> Bool {
        guard let stretchMs, stretchMs >= workStretchMs else { return false }
        return mayStart && !quiet
    }

    /// Every candidate `offer` has, whatever the order and the cap: for a
    /// pass forced from outside (a demo's, the dashboard's), which names
    /// the sign Boop holds up itself, as it sets a mood.
    public static func every(offer: (Kind) -> Candidate?) -> [Candidate] {
        Kind.allCases.compactMap(offer).filter { !$0.signs.isEmpty }
    }
}
