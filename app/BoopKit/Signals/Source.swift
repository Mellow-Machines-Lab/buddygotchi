import Foundation

/// One thing on the Mac Boop notices, as a small plug-in: it only
/// reports (`Signal.Report`), and never decides what Boop does. Each
/// declares its own report names (`entries`), with their labels and
/// sentences; the catalog merges them (`Signal.catalog`). A condition it
/// reports (on a call, raining) it starts and ends itself; the runtime
/// keeps it open between the two (`OpenConditions`).
public protocol SignalSource {
    /// Its name, every report's `by`.
    static var name: String { get }
    /// Every report name it makes, and what Boop knows of each.
    static var entries: [String: Signal.Entry] { get }
}

/// The reader of a source (`source`): the part that watches the Mac. The
/// app makes one of each (`Runtime.Options.sources`); the runtime starts
/// it at launch and stops it at quit, and it hands each report, of its
/// source's names, to `report`, on any thread; one after `stop` is
/// dropped. It reads in BoopKit when it needs no AppKit, else in
/// `app/Boop/`. Its watch measures time on a clock that never steps
/// (`Runtime.steadyClock`), unless it compares with the wall's (a
/// meeting's start). One that goes by you at the Mac (your idle time,
/// the lock) reads no timer of its own: the runtime hands it each tick's
/// look (`look`), on `home`.
public protocol ReadingSource: AnyObject {
    /// The source it reads for.
    var source: any SignalSource.Type { get }
    func start(report: @escaping @Sendable (Signal.Report) -> Void)
    func stop()
    /// Every tick while it's started, on `home`: the reports for the Mac
    /// as it is now. None by default.
    func look(_ mac: MacNow) -> [Signal.Report]
    /// Whether it reads now: started, allowed, and its last look worked
    /// (a calendar refused, or no badge read, isn't). Asked on `home`
    /// every tick: a quiet day is news only from a source that has read
    /// for hours (`Runtime.sourcesRunning`).
    var reading: Bool { get }
}

extension ReadingSource {
    public func look(_ mac: MacNow) -> [Signal.Report] { [] }
}

/// You at the Mac as the runtime reads it each tick, the one feed every
/// watch that goes by it shares: when, on the steady clock; how long since
/// your last key or mouse; and whether the screen is locked (or another
/// user's in front) or the Mac or its displays asleep, as the presence
/// detector heard. Locked or asleep, Boop doesn't see you: whatever ends
/// then, it didn't see end.
public struct MacNow: Equatable, Sendable {
    public var at: Int64
    public var idleMs: Int64
    public var locked = false
    public var asleep = false

    public init(at: Int64, idleMs: Int64 = 0, locked: Bool = false, asleep: Bool = false) {
        self.at = at
        self.idleMs = idleMs
        self.locked = locked
        self.asleep = asleep
    }

    /// Boop can see you: unlocked and awake.
    public var present: Bool { !locked && !asleep }

    /// Why Boop can't see you, for what ends then (`Signal.unseen`); nil
    /// when it can.
    public var whyUnseen: String? { locked ? "locked" : asleep ? "asleep" : nil }

    /// When your last key or mouse was.
    public var lastInput: Int64 { at - max(0, idleMs) }
}

/// Whether a reader reads now (`ReadingSource.reading`): set on its own
/// queue, asked on `home`.
public final class ReadingFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    public init() {}

    public var on: Bool { lock.withLock { value } }

    public func set(_ on: Bool) { lock.withLock { value = on } }
}

/// A reader's queue and its look on a timer: what each timed reader
/// shares. Everything of it, and the reader's own state, lives on
/// `queue`; after `stop` no look runs.
public final class Ticker: @unchecked Sendable {
    public let queue: DispatchQueue
    private let every: TimeInterval
    private var timer: DispatchSourceTimer?
    /// Stopped: no look runs, and none starts. On `queue`.
    public private(set) var stopped = true

    public init(_ label: String, every: TimeInterval) {
        queue = DispatchQueue(label: label)
        self.every = every
    }

    /// On `queue`: started, with no looks yet (a reader that waits for
    /// an answer before it looks).
    public func open() { stopped = false }

    /// On `queue`: `look` now and every `every` after, while it runs;
    /// nothing if it's stopped or already looking.
    public func tick(_ look: @escaping () -> Void) {
        guard !stopped, timer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: every, leeway: .seconds(5))
        timer.setEventHandler { [weak self] in
            guard let self, !stopped else { return }
            look()
        }
        timer.resume()
        self.timer = timer
    }

    /// From anywhere: `open`, then `tick`.
    public func start(_ look: @escaping () -> Void) {
        queue.async { [self] in
            open()
            tick(look)
        }
    }

    /// From anywhere: stopped, then `then`, on `queue`.
    public func stop(then: @escaping () -> Void = {}) {
        queue.async { [self] in
            stopped = true
            timer?.cancel()
            timer = nil
            then()
        }
    }
}

extension Signal {
    /// Every source, the one list: a new source is its file and its line
    /// here (and its reader, `ReadingSource`, in the app's
    /// `Runtime.Options.sources`).
    public static var sources: [any SignalSource.Type] { [
        AlongSource.self, FrontAppSource.self, StretchSource.self, BadgesSource.self, CalendarSource.self,
        WeatherSource.self, LimitsSource.self,
    ] }
}
