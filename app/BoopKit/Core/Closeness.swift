import Foundation
import MellowHarness

/// How close Boop feels to you: one hidden number, 0 to 100, that builds
/// up with your time with it and fades slowly, so it's an average of the
/// last weeks, never a clock one touch resets. It is never shown as a
/// number or a bar. Three things read it: the mood (while it's low, Boop
/// rests lonely where it would rest calm), the hello and the asks through
/// that mood, and XP (work earns `multiplier` times as much). The Mac says
/// its stage in words. A pure model: `ClosenessStore` keeps it.
public struct Closeness: Equatable, Sendable, Codable {
    /// 0 to 100.
    public private(set) var value: Double
    /// The stage, which moves only once the value is `margin` past a line.
    public private(set) var stage: Stage
    /// The time the value is faded to.
    public var at: Int64?
    /// Since when you've been away; nil while you're here.
    var awaySince: Int64?
    /// The burst of your time with Boop that's open: when it began, and
    /// what it has added before the room left scaled it.
    var burst: Burst?
    /// What work added on Boop day `day`, before scaling.
    var work: Work?

    struct Burst: Equatable, Sendable, Codable {
        var at: Int64
        var raw: Double
    }

    struct Work: Equatable, Sendable, Codable {
        var day: String
        var raw: Double
    }

    public init(value: Double = Closeness.start, at: Int64? = nil) {
        let v = max(0, min(100, value))
        self.value = v
        stage = Stage.allCases.last { v >= $0.from } ?? .veryLonely
        self.at = at
    }

    /// Where a new Boop starts: content.
    public static let start = 50.0
    /// A stage changes only this far past its line, so Boop doesn't flip
    /// back and forth at a border.
    public static let margin = 3.0

    /// How close, the lowest first. The Mac says five of them: both lonely
    /// stages read "lonely".
    public enum Stage: Int, CaseIterable, Comparable, Sendable, Codable {
        case veryLonely, lonely, missesYou, content, close, adores

        /// The value it begins at.
        public var from: Double {
            switch self {
            case .veryLonely: 0
            case .lonely: 15
            case .missesYou: 25
            case .content: 40
            case .close: 60
            case .adores: 80
            }
        }

        public static func < (a: Stage, b: Stage) -> Bool { a.rawValue < b.rawValue }

        /// Whether Boop rests lonely in it.
        public var isLow: Bool { self < .content }

        /// The lonely mood's level in it, from 1; nil above the low stages.
        public var lonelyLevel: Int? {
            switch self {
            case .missesYou: 1
            case .lonely: 2
            case .veryLonely: 3
            case .content, .close, .adores: nil
            }
        }
    }

    /// Whether Boop rests lonely now.
    public var isLow: Bool { stage.isLow }
    /// What work XP is multiplied by: 1 at 0, 2 at 100.
    public var multiplier: Double { 1 + value / 100 }

    // MARK: What adds

    /// What adds to it, each before the room left scales it.
    public enum Gain: Equatable, Sendable {
        /// A gentle touch, or your words to Boop.
        case touch, words
        /// An ask you answered, in time or late; and picking Boop up.
        case answered, pickedUp
        /// A turn an agent finished.
        case work

        public var raw: Double {
            switch self {
            case .touch, .words: 2
            case .answered, .pickedUp: 4
            case .work: 0.25
            }
        }
    }

    /// Your time with Boop inside this long counts as one burst, which adds
    /// at most `burstMost`: ten strokes in a row are one visit.
    public static let burstMs: Int64 = 10 * 60_000
    public static let burstMost = 4.0
    /// The most work adds in a Boop day: it keeps Boop company a little,
    /// and can't hold closeness alone.
    public static let workMostADay = 1.0

    /// What `e` adds, or nil: a touch that's care and not rough, an invite
    /// answered, your words, and a turn that finished as a
    /// success (`facts` are its line's, as `Growth.source` reads them).
    public static func gain(of e: Event, facts: [String: JSONValue]?) -> Gain? {
        if let touch = Touch(e), touch.isCare, !touch.isRough {
            return touch == .pickup && e.specificType != "putdown" ? .pickedUp : .touch
        }
        switch e.type {
        case .invite? where Touch.answering(e) != nil: return .answered
        case .said?: return .words
        default: return Growth.source(of: e, facts: facts) == .turns ? .work : nil
        }
    }

    /// `self` with `gain` added at `now` on Boop day `day`: scaled by the
    /// room left, so it's harder near the top and settles where your habit
    /// puts it; inside a burst only up to the burst's most; work only up to
    /// the day's.
    public func adding(_ gain: Gain, at now: Int64, day: String) -> Closeness {
        var c = self
        var raw = gain.raw
        if gain == .work {
            let had = c.work?.day == day ? c.work?.raw ?? 0 : 0
            raw = min(raw, Self.workMostADay - had)
            c.work = Work(day: day, raw: had + max(0, raw))
        } else {
            let open = c.burst.flatMap { now - $0.at < Self.burstMs ? $0 : nil }
            let had = open?.raw ?? 0
            raw = min(raw, Self.burstMost - had)
            c.burst = Burst(at: open?.at ?? now, raw: had + max(0, raw))
        }
        guard raw > 0 else { return c }
        c.set(c.value + raw * (100 - c.value) / 100)
        return c
    }

    // MARK: How it fades

    /// It loses this part of its value for each hour you're at the Mac, and
    /// this part for each day you're away: nights and holidays barely move it.
    public static let fadeAnHourHere = 0.005, fadeADayAway = 0.01
    /// No event for this long is time away, whatever explains it, as the
    /// memory reads it (`MemoryReader.breakGapMs`).
    public static let breakGapMs = MemoryReader.breakGapMs

    /// `self` faded to `now`: as time at the Mac, or away while a presence
    /// event said so or nothing at all was heard for `breakGapMs`.
    public func faded(to now: Int64) -> Closeness {
        var c = self
        guard let from = at, now > from else {
            if c.at == nil { c.at = now }
            return c
        }
        let ms = Double(now - from)
        let away = awaySince != nil || now - from >= Self.breakGapMs
        let keep = away ? pow(1 - Self.fadeADayAway, ms / 86_400_000) : pow(1 - Self.fadeAnHourHere, ms / 3_600_000)
        c.set(c.value * keep)
        c.at = now
        return c
    }

    /// `self` after `e` on Boop day `day`: faded to it, your going or
    /// coming read, and what it adds added.
    public func reading(_ e: Event, facts: [String: JSONValue]?, day: String) -> Closeness {
        var c = faded(to: e.at)
        var away = AwayAndBack(since: c.awaySince)
        _ = away.fold(e)
        c.awaySince = away.since
        if let gain = Self.gain(of: e, facts: facts) { c = c.adding(gain, at: e.at, day: day) }
        return c
    }

    private mutating func set(_ v: Double) {
        value = max(0, min(100, v))
        while let up = Stage(rawValue: stage.rawValue + 1), value >= up.from + Self.margin { stage = up }
        while stage != .veryLonely, value < stage.from - Self.margin, let down = Stage(rawValue: stage.rawValue - 1) { stage = down }
    }

    // MARK: In words

    /// The stage as the Mac says it: "Mochi feels close to you."
    public func sentence(name: String) -> String {
        switch stage {
        case .adores: "\(name) adores you."
        case .close: "\(name) feels close to you."
        case .content: "You and \(name) get along."
        case .missesYou: "\(name) misses you a little."
        case .lonely, .veryLonely: "\(name) is lonely."
        }
    }

    /// What work earns now, as the Mac says it, in words, not a
    /// multiplier: "Your work earns 1.7 times the XP today.", "double XP",
    /// or "its usual XP" at ×1.
    public var earnsLine: String {
        let tenths = (multiplier * 10).rounded() / 10
        let how = tenths <= 1 ? "its usual XP" : tenths >= 2 ? "double XP" : String(format: "%.1f times the XP", tenths)
        return "Your work earns \(how) today."
    }

    /// "×1.7"; "×2" for a whole one.
    public static func times(_ m: Double) -> String {
        let tenths = (m * 10).rounded() / 10
        return "×" + (tenths == tenths.rounded() ? String(Int(tenths)) : String(format: "%.1f", tenths))
    }

    /// The stage for the brain, CONTEXT's row: "Closeness: misses you a little."
    public func context(name: String) -> String {
        let words = switch stage {
        case .adores: "adores you"
        case .close: "feels close to you"
        case .content: "content"
        case .missesYou: "misses you a little"
        case .lonely: "lonely: you've had little time for \(name) lately"
        case .veryLonely: "very lonely: you've had almost no time for \(name) for weeks"
        }
        return "Closeness: \(words)."
    }
}
