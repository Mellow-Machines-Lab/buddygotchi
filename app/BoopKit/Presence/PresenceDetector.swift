import Foundation
import MellowHarness

/// The only code that decides whether you're at the Mac.
/// It hears the Mac's raw signals (locks, sleeps, wakes) and, on
/// every tick, its idle time, and makes the `presence` events: a start when
/// you stepped away, an end when you're back. It also makes a `lock` event
/// for every lock and unlock, which say nothing of whether you're here.
/// Nothing after it decides again. Plain state with no clock or OS calls of
/// its own, so tests drive it; the runtime keeps one on `home`.
public struct PresenceDetector {
    public struct Config: Sendable {
        /// A lock or sleep this long is an away; a shorter one is nothing,
        /// so a minute away to fetch a coffee isn't worth a hello.
        public var lockAwayMs: Int64 = 10 * 60_000
        /// No key or mouse for this long is an away. Idle alone can be a
        /// video or a long read, so it waits much longer than a lock.
        public var idleAwayMs: Int64 = 30 * 60_000
        /// While away, a key or mouse within this long is you, back.
        public var backInputMs: Int64 = 5_000
        /// No app ran for this long before a launch: from Boop's side you
        /// were away, longer than any break.
        public var offAwayMs: Int64 = Normals.breakUntilMs

        public init() {}
    }

    /// What the Mac says, as macOS's notifications do. Switching to another
    /// user counts as a lock, and the displays sleeping as sleep.
    public enum Signal: String, Sendable, CaseIterable {
        case locked, unlocked, asleep, woke
    }

    public let config: Config
    /// Whether you're away: an away recorded and its back not yet.
    public private(set) var away: Bool
    /// Since when the screen has been locked, and the Mac or its displays
    /// asleep; nil when not.
    var lockedAt: Int64? { didSet { lockRead = false } }
    /// The lock is the last launch's: the unlock may have come while no
    /// app ran, and then no signal of the Mac's will say so.
    private(set) var lockRead = false
    var asleepAt: Int64?
    /// When the last run's transcript ended, till the first tick.
    private var offSince: Int64?
    /// The last unlock or wake since the away, which names the back.
    var cleared: Signal?

    /// Where the runtime keeps an away's start, `since`, in the key-value
    /// store, till its back: a relaunch during a long absence still knows.
    public static let awayKey = "presence.away_since"

    /// `away` is where the last launch left it: whether the transcript's
    /// last `presence` is a start (`TranscriptView.away`); `lockedAt`, the
    /// lock the transcript ends in, if it does; `offSince`, its last event.
    public init(config: Config = Config(), away: Bool = false, lockedAt: Int64? = nil, offSince: Int64? = nil) {
        self.config = config
        self.away = away
        self.lockedAt = lockedAt
        self.offSince = offSince
        lockRead = lockedAt != nil
    }

    /// Whether your hand on the Mac shows that the last launch's lock is
    /// over: at `idleMs` since a key or the mouse.
    public func unlockedUnseen(idleMs: Int64) -> Bool { lockRead && idleMs <= config.backInputMs }

    /// A signal from the Mac at `now`: what it makes, in order. A lock or
    /// an unlock makes its `lock` event, once however many of the Mac's
    /// notifications say so. An unlock or a wake after a lock or sleep that
    /// lasted `lockAwayMs` makes the away it was, if no tick saw it first:
    /// the Mac doesn't tick while it sleeps.
    public mutating func signal(_ signal: Signal, at now: Int64) -> [Event] {
        switch signal {
        case .locked:
            guard lockedAt == nil else { return [] }
            lockedAt = now
            return [Self.lockEvent(at: now)]
        case .asleep:
            if asleepAt == nil { asleepAt = now }
            return []
        case .unlocked, .woke:
            let since = signal == .unlocked ? lockedAt : asleepAt
            let why: Signal = signal == .unlocked ? .locked : .asleep
            var out: [Event] = []
            if !away, let since, now - since >= config.lockAwayMs {
                out.append(goAway(why.rawValue, since: since, at: now))
            }
            if signal == .unlocked {
                if let since { out.append(Self.unlockEvent(since: since, at: now)) }
                lockedAt = nil
            } else {
                asleepAt = nil
            }
            if away { cleared = signal }
            return out
        }
    }

    /// Every tick, with the Mac's idle time: at a launch the away that no
    /// app saw (`offAwayMs`), an away once a lock or sleep
    /// has lasted `lockAwayMs` or you've been idle long enough, and a back
    /// once you touch the Mac while it's unlocked and awake. At most one.
    public mutating func tick(at now: Int64, idleMs: Int64) -> Event? {
        let lastInput = now - max(0, idleMs)
        defer { offSince = nil }
        if !away, let at = offSince, now - at >= config.offAwayMs { return goAway("off", since: at, at: now) }
        if away {
            guard lockedAt == nil, asleepAt == nil, idleMs <= config.backInputMs else { return nil }
            away = false
            let why = cleared?.rawValue ?? "input"
            cleared = nil
            return Self.backEvent(why: why, at: now)
        }
        if let at = lockedAt, now - at >= config.lockAwayMs {
            return goAway(Signal.locked.rawValue, since: min(at, lastInput), at: now)
        }
        if let at = asleepAt, now - at >= config.lockAwayMs {
            return goAway(Signal.asleep.rawValue, since: min(at, lastInput), at: now)
        }
        if idleMs >= config.idleAwayMs {
            return goAway("idle", since: lastInput, at: now)
        }
        return nil
    }

    mutating func goAway(_ why: String, since: Int64, at now: Int64) -> Event {
        away = true
        cleared = nil
        return Self.awayEvent(why: why, since: since, at: now)
    }

    /// The `presence` events: you away since `since`, for `why`, as decided
    /// at `now`; and you back at `now`, `why` naming what showed it.
    public static func awayEvent(why: String, since: Int64, at now: Int64) -> Event {
        Event(at: now, source: .mac, type: .presence, phase: .start, row: AwayRow(specificType: AnyWord(rawValue: why), since: since))
    }

    public static func backEvent(why: String, at now: Int64) -> Event {
        Event(at: now, source: .mac, type: .presence, phase: .end, row: BackRow(specificType: AnyWord(rawValue: why)))
    }

    /// The `lock` events: the screen locked at `now`; and unlocked at `now`,
    /// locked since `since`.
    public static func lockEvent(at now: Int64) -> Event {
        Event(at: now, source: .mac, type: .lock, phase: .start, row: LockRow())
    }

    public static func unlockEvent(since: Int64, at now: Int64) -> Event {
        Event(at: now, source: .mac, type: .lock, phase: .end, row: UnlockRow(since: since))
    }
}
