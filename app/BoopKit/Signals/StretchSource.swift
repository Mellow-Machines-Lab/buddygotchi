import Foundation
import MellowHarness

/// A stretch of work with no real break, and the break after a long one.
/// The runtime hands `Watch` each tick's look at you at the Mac
/// (`MacNow`), and it decides what to report.
public enum StretchSource: SignalSource {
    public static let name = "stretch"

    public static let entries: [String: Signal.Entry] = [
        "stretch": .condition(start: .init(.started, .work, .small, "A stretch of work started."),
                              end: .init(.ended, .work, .medium, "The stretch of work ended."),
                              now: "working with no break", longestMs: 12 * Signal.hourMs),
        // A welcome back is news only right away: a check-in can be half
        // an hour off.
        "break": .condition(start: .init(.started, .you, .small, "You took a break."),
                            end: .init(.ended, .you, .medium, "You came back from a break.", prompt: true),
                            now: "on a break", longestMs: 16 * Signal.hourMs),
    ]

    /// What Boop saw, and the reports as it changes. A `stretch` opens at
    /// the first key or mouse (within `activeMs`) after a real break, and
    /// stays open while you come back within `breakMs`; it ends at a real
    /// break: `breakMs` with no key or mouse, or Boop not seeing you (the
    /// screen locked, the Mac asleep), an end it didn't see, so `unseen`,
    /// with no length. A stretch of `Signal.longMs` or more, up to your last key
    /// or mouse Boop saw, opens a `break` as it ends, which ends when
    /// you're back. A short break after a short stretch
    /// says nothing. One open at the first look was going before Boop
    /// looked: its start is `unseen`.
    public struct Watch: Sendable {
        public static let breakMs: Int64 = 5 * 60_000, activeMs: Int64 = 60_000

        /// When the open stretch started; whether a break is open; your
        /// last key or mouse Boop saw; whether it has looked yet.
        var since: Int64?
        var onBreak = false
        var lastInput: Int64 = 0
        var looked = false

        public init() {}

        /// The reports for a look at `mac`.
        public mutating func reports(_ mac: MacNow) -> [Signal.Report] {
            let first = !looked
            looked = true
            if mac.present { lastInput = mac.lastInput }
            var out: [Signal.Report] = []
            if let started = since, !mac.present || mac.idleMs >= Self.breakMs {
                since = nil
                out.append(Signal.Report("stretch", phase: .end, facts: Signal.unseen(mac.whyUnseen))!)
                if lastInput - started >= Signal.longMs {
                    onBreak = true
                    out.append(Signal.Report("break", phase: .start)!)
                }
            }
            if since == nil, mac.present, mac.idleMs < Self.activeMs {
                if onBreak {
                    onBreak = false
                    out.append(Signal.Report("break", phase: .end)!)
                }
                since = mac.at
                out.append(Signal.Report("stretch", phase: .start, facts: Signal.unseen(first ? "first look" : nil))!)
            }
            return out
        }
    }
}
