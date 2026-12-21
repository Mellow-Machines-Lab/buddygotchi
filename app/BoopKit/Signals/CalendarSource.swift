import Foundation
import MellowHarness

/// The calendar and reminders you picked for your alerts (Settings →
/// Mail, Calendar and Reminders), once macOS allows them: a meeting, the
/// rest of the day free, and your own alerts. Its readers are the app's:
/// one reads the picked calendars' meetings, as times only, and hands
/// them to `Watch`, which decides what to report; the alerts' planner
/// (`Agenda`) asks about each alert as its card is about to show, and it
/// is logged as it shows (`calendar_alert`), with a few facts. Never a title, a person or a
/// calendar's name: a card's words stay with the card.
public enum CalendarSource: SignalSource {
    public static let name = "calendar"

    public static let entries: [String: Signal.Entry] = [
        "meeting": .condition(start: .init(.started, .others, .medium, "A meeting started."),
                              end: .init(.ended, .others, .medium, "The meeting ended."),
                              now: "in a meeting", longestMs: longestMeetingMs),
        "free": .condition(start: .init(.started, .you, .medium, "Nothing else is on the calendar today."),
                           end: .init(.ended, .you, .small, "The free time ended."),
                           now: "free for the rest of the day", longestMs: 24 * Signal.hourMs),
        // Its card says the rest: a meeting's "Meeting soon" is the one soon.
        "calendar_alert": .once(.init(.alert, .you, .small, "Your alert showed: {kind}."), facts: Signal.Alert.facts.merging([
            "kind": .one(of: ["meeting": "a meeting soon", "reminder": "a reminder due", "invitation": "an invitation",
                              "cancelled": "a cancelled event", "briefing": "the day ahead"]),
        ]) { a, _ in a }),
    ]

    /// The longest event that is a meeting: a longer one is a block.
    public static let longestMeetingMs: Int64 = 8 * Signal.hourMs

    /// A timed event, a meeting to Boop: when it starts and ends, in
    /// epoch ms. All Boop keeps of it.
    public struct Meeting: Hashable, Sendable {
        public var start: Int64
        public var end: Int64

        public init(start: Int64, end: Int64) {
            self.start = start
            self.end = end
        }
    }

    /// What the reader saw, and the reports as it changes, at each look at
    /// the meetings from today's start to a little past its end. A
    /// `meeting` is open while one runs, known by its start, so one moved
    /// or made longer goes on. When one Boop hasn't opened yet starts,
    /// inside another or right after it, the open one ends as it starts,
    /// so each counts once; back in one already opened (the rest of a
    /// long block around a short one), nothing is said. A start or end
    /// found more than `lateMs` after it was (the Mac asleep), or a
    /// meeting already running at the first look, wasn't seen: `unseen`.
    /// A meeting soon is the alert's (`calendar_alert`), never the
    /// watch's. `free`
    /// starts once a day, in the afternoon (`freeFrom` to `freeUntil`;
    /// after that it would say a free afternoon in the evening), on a day
    /// that had meetings, once none is left; it ends when another is on
    /// today, or the day ends. One true at the first look (a relaunch) was
    /// so before Boop looked: `unseen`, so it's said once a day.
    public struct Watch: Sendable {
        public static let lateMs: Int64 = 2 * 60_000
        public static let freeFrom = 12 * 60, freeUntil = 17 * 60

        /// The meeting open, with its end as last read; the starts opened,
        /// the last day of them; the day `free` last started, and whether
        /// it's open; whether it has looked yet.
        var open: Meeting?
        var opened: Set<Int64> = []
        var freeDay: String?
        var free = false
        var looked = false

        public init() {}

        /// The reports for a look at `at` at `meetings`.
        public mutating func reports(_ meetings: [Meeting], at: Int64, time: LocalTime) -> [Signal.Report] {
            var out: [Signal.Report] = []
            let first = !looked
            looked = true
            opened = opened.filter { $0 > at - 24 * Signal.hourMs }
            let running = meetings.filter { $0.start <= at && at < $0.end }
            if let next = running.filter({ !opened.contains($0.start) }).max(by: Self.earlier) {
                if let open { out.append(end(open, at: at)) }
                opened.insert(next.start)
                let unseen = first ? "first look" : at - next.start > Self.lateMs ? "late" : nil
                out.append(Signal.Report("meeting", phase: .start, facts: Signal.unseen(unseen))!)
                open = next
            } else if let current = open {
                if let still = running.filter({ $0.start == current.start }).max(by: Self.earlier) ?? running.max(by: Self.earlier) {
                    open = still
                } else {
                    out.append(end(current, at: at))
                    open = nil
                }
            }
            let day = time.day(at), minute = time.minuteOfDay(at)
            let today = meetings.filter { time.day($0.start) == day }
            let done = !today.isEmpty && today.allSatisfy { $0.end <= at }
            if free, freeDay != day || !done {
                free = false
                out.append(Signal.Report("free", phase: .end)!)
            }
            if freeDay != day, done, minute >= Self.freeFrom, minute < Self.freeUntil {
                freeDay = day
                free = true
                out.append(Signal.Report("free", phase: .start, facts: Signal.unseen(first ? "first look" : nil))!)
            }
            return out
        }

        /// Started earlier, or as early and ending earlier.
        static func earlier(_ a: Meeting, _ b: Meeting) -> Bool { (a.start, a.end) < (b.start, b.end) }

        /// The end of `m`, found at `at`: unseen if it ended a while ago.
        func end(_ m: Meeting, at: Int64) -> Signal.Report {
            Signal.Report("meeting", phase: .end, facts: Signal.unseen(at - m.end > Self.lateMs ? "late" : nil))!
        }
    }
}
