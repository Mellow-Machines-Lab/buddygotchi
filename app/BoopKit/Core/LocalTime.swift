import Foundation

/// Local calendar maths: the core's days, and the time of day and weekday
/// The brain's state shows. Times are milliseconds since 1970.
public struct LocalTime: Sendable {
    public var timeZone: TimeZone
    private var calendar: Calendar
    private var chinese: Calendar

    public init(timeZone: TimeZone = .current) {
        self.timeZone = timeZone
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        self.calendar = calendar
        var chinese = Calendar(identifier: .chinese)
        chinese.timeZone = timeZone
        self.chinese = chinese
    }

    func date(_ ms: Int64) -> Date { Date(timeIntervalSince1970: Double(ms) / 1000) }

    /// `2026-10-14`.
    public func day(_ ms: Int64) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date(ms))
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Whether `s` is a `yyyy-MM-dd` that names a real day.
    public static func isDay(_ s: String) -> Bool {
        let p = s.split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
        guard s.count == 10, p.count == 3, let y = p[0], let m = p[1], let d = p[2], (1...12).contains(m),
              String(format: "%04d-%02d-%02d", y, m, d) == s else { return false }
        let leap = y % 4 == 0 && (y % 100 != 0 || y % 400 == 0)
        return (1...[31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][m - 1]).contains(d)
    }

    struct Parts {
        var month: Int, day: Int, hour: Int, weekday: Int, dayOfYear: Int
    }

    /// The month, day, hour, weekday (1 Sunday … 7 Saturday) and day of the
    /// year at `ms`.
    func components(_ ms: Int64) -> Parts {
        let d = date(ms)
        let c = calendar.dateComponents([.month, .day, .hour, .weekday], from: d)
        return Parts(month: c.month ?? 1, day: c.day ?? 1, hour: c.hour ?? 0, weekday: c.weekday ?? 1,
                     dayOfYear: calendar.ordinality(of: .day, in: .year, for: d) ?? 1)
    }

    /// Whole days from the day `from` (`yyyy-MM-dd`) to the day at `ms`.
    public func days(from day: String, to ms: Int64) -> Int {
        let c = calendar.dateComponents([.year, .month, .day], from: date(ms))
        guard let y = c.year, let m = c.month, let d = c.day, let from = Self.dayNumber(day) else { return 0 }
        return Self.dayNumber(y, m, d) - from
    }

    /// Days since 1970-01-01 of a `yyyy-MM-dd`.
    static func dayNumber(_ day: String) -> Int? {
        let p = day.split(separator: "-").compactMap { Int($0) }
        return p.count == 3 ? dayNumber(p[0], p[1], p[2]) : nil
    }

    /// `text` with each day in it (`2026-12-17`) told from `today` too:
    /// "2026-12-17 (2 days ago)". A small model gets the sum wrong, and
    /// speaks of what is over as if it were to come.
    static func dated(_ text: String, today: String) -> String {
        guard let now = dayNumber(today) else { return text }
        return text.replacing(/\b\d{4}-\d{2}-\d{2}\b/) { found in
            guard isDay(String(found.output)), let day = dayNumber(String(found.output)) else { return String(found.output) }
            let off = switch day - now {
            case 0: "today"
            case 1: "tomorrow"
            case -1: "yesterday"
            case let n: n > 0 ? "in \(n) days" : "\(-n) days ago"
            }
            return "\(found.output) (\(off))"
        }
    }

    /// Minutes since midnight of a `HH:mm`.
    public static func minutes(of clock: String) -> Int? {
        let p = clock.split(separator: ":").compactMap { Int($0) }
        return p.count == 2 ? p[0] * 60 + p[1] : nil
    }

    /// `day` as a person says it on `today` (both `yyyy-MM-dd`): Today,
    /// Yesterday, its weekday up to six days back, where a weekday can only
    /// mean one day, and `Oct 14` before that.
    public static func spoken(_ day: String, today: String) -> String {
        let p = day.split(separator: "-").compactMap { Int($0) }
        guard isDay(day), let now = dayNumber(today) else { return day }
        return switch now - dayNumber(p[0], p[1], p[2]) {
        case 0: "Today"
        case 1: "Yesterday"
        case 2...6: weekday(of: day) ?? day
        default: "\(months[p[1] - 1]) \(p[2])"
        }
    }

    /// `day`'s weekday (`yyyy-MM-dd`), as `weekday(_:)` names it:
    /// 1970-01-01 was a Thursday.
    static func weekday(of day: String) -> String? {
        dayNumber(day).map { weekdays[($0 % 7 + 11) % 7] }
    }

    /// Days since 1970-01-01 of a day on the proleptic Gregorian calendar.
    static func dayNumber(_ year: Int, _ month: Int, _ day: Int) -> Int {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        return era * 146_097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719_468
    }

    /// Whether `ms` falls on the first day of the Chinese calendar's first
    /// month: Lunar New Year.
    func isLunarNewYear(_ ms: Int64) -> Bool {
        let c = chinese.dateComponents([.month, .day, .isLeapMonth], from: date(ms))
        return c.month == 1 && c.day == 1 && c.isLeapMonth != true
    }

    /// The hour Boop's day starts: a day runs from 5:00 to 5:00, so work
    /// until 1:00 is the same day, and the night after it is the one Boop
    /// dreams through. Its own number, never the time of day's parts, so a
    /// change to when "morning" starts never moves a day.
    public static let boopDayStartHour = 5

    /// Boop's day at `ms`, named for the date it starts on: `2026-10-26`
    /// from 5:00 that day to 5:00 the next. By the calendar, so a day of
    /// 23 or 25 hours is one day.
    public func boopDay(_ ms: Int64) -> String {
        let d = date(ms)
        guard calendar.component(.hour, from: d) < Self.boopDayStartHour,
              let before = calendar.date(byAdding: .day, value: -1, to: d) else { return day(ms) }
        return day(Int64(before.timeIntervalSince1970 * 1000))
    }

    /// How far into Boop's day `ms` is, in minutes after 5:00: 0 at 5:00,
    /// 1439 at 4:59.
    public func minutesIntoBoopDay(_ ms: Int64) -> Int {
        (minuteOfDay(ms) - Self.boopDayStartHour * 60 + 1440) % 1440
    }

    /// When the Boop day of `ms` began (`boopDayStartHour`), in ms.
    public func boopDayStart(_ ms: Int64) -> Int64 {
        let d = date(ms), hour = Self.boopDayStartHour
        guard var start = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: d) else { return ms }
        if start > d, let before = calendar.date(byAdding: .day, value: -1, to: d) {
            start = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: before) ?? start
        }
        return Int64((start.timeIntervalSince1970 * 1000).rounded())
    }

    /// When the Boop day of `at` began, on `at`'s own clock: `wall` turns
    /// that clock's time into the wall's, which the day goes by (the
    /// log's time into the Mac's, `Core.wall`).
    public func boopDayStart(_ at: Int64, wall: (Int64) -> Int64) -> Int64 {
        let w = wall(at)
        return at - (w - boopDayStart(w))
    }

    /// Minutes since midnight at `ms`.
    public func minuteOfDay(_ ms: Int64) -> Int {
        let c = calendar.dateComponents([.hour, .minute], from: date(ms))
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    /// The weekday Boop's day `day` (`yyyy-MM-dd`) falls on: `Monday`.
    public func weekday(of day: String) -> String { Self.weekday(of: day) ?? "" }

    /// The weekday at `ms` by the calendar, which turns at midnight.
    public func weekday(at ms: Int64) -> String { Self.weekdays[calendar.component(.weekday, from: date(ms)) - 1] }

    /// `14:05`.
    public func clock(_ ms: Int64) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: date(ms))
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    static let weekdays = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
    static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
}

/// A small seeded generator, so rule timings are repeatable in tests.
public struct SplitMix64: Sendable {
    /// A seed from a name, the same one each launch.
    public static func seed(of text: String) -> UInt64 { text.utf8.reduce(UInt64(0)) { $0 &* 31 &+ UInt64($1) } }

    var state: UInt64
    public init(seed: UInt64) { state = seed }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Uniform in `range`.
    public mutating func int(in range: ClosedRange<Int>) -> Int {
        let span = UInt64(range.upperBound - range.lowerBound + 1)
        return range.lowerBound + Int(next() % span)
    }

    /// Which of `weights` a `roll` picks, each as likely as it weighs; nil for none.
    static func pick(_ weights: [Int], roll: UInt64) -> Int? {
        guard case let all = weights.reduce(0, +), all > 0 else { return nil }
        var left = Int(roll % UInt64(all))
        for (i, weight) in weights.enumerated() {
            if left < weight { return i }
            left -= weight
        }
        return nil
    }

    /// From 0 up to 1.
    mutating func fraction() -> Double { Double(next() >> 11) / Double(1 << 53) }

    public mutating func chance(_ percent: Int) -> Bool { int(in: 0...99) < percent }
}
