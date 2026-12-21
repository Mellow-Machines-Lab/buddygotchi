import Foundation
import MellowHarness

/// You at the Mac as signals (`Along`): a call, music and speaking
/// starting and ending, each a condition. The runtime reads `Along` every
/// hands tick for the board, and hands each reading here (`Watch`); your
/// hands, scrolling, typing fast and the pointer are never a signal.
public enum AlongSource: SignalSource {
    public static let name = "along"

    public static let entries: [String: Signal.Entry] = [
        // A camera on.
        "on_call": .condition(start: .init(.started, .others, .medium, "You're on a call."),
                              end: .init(.ended, .others, .medium, "You're off the call."),
                              now: "on a call", longestMs: 4 * Signal.hourMs),
        // Any sound playing, held.
        "music": .condition(start: .init(.started, .you, .small, "Music started playing."),
                            end: .init(.ended, .you, .small, "The music stopped."), now: "music on", longestMs: 8 * Signal.hourMs),
        // Another app recording you, with no camera.
        "speaking": .condition(start: .init(.started, .you, .small, "You started speaking."),
                               end: .init(.ended, .you, .small, "You stopped speaking."), now: "speaking", longestMs: Signal.hourMs),
    ]

    /// Each hold's report name.
    public static func name(_ hold: Along.Hold) -> String {
        switch hold {
        case .call: "on_call"
        case .music: "music"
        case .speaking: "speaking"
        }
    }

    /// What Boop last saw while it looked, and the reports as it changes.
    /// While Boop isn't looking (the screen locked, you away) nothing
    /// flips: what was last seen is kept. When it looks again, `Along`'s
    /// holds start from nothing, so each is compared again only once it
    /// knows what's on (`Along.Now.undecided`): a change then is real, and
    /// an end found then happened while Boop wasn't looking, so it's
    /// `unseen`, with no length; so is one on at the first reading it
    /// decides after the launch (`first look`). Music is the raw reading (`musicHeard`),
    /// not the board's, which a call masks.
    public struct Watch: Sendable {
        /// The holds on, as last seen.
        var on: Set<Along.Hold> = []
        /// The holds not compared since Boop looked again.
        var unseen: Set<Along.Hold> = []
        /// The holds decided at least once since the launch.
        var decided: Set<Along.Hold> = []

        public init() {}

        /// The reports for `reading`; nil while Boop isn't looking.
        public mutating func reports(_ reading: Along.Now?) -> [Signal.Report] {
            guard let reading else {
                unseen = Set(Along.Hold.allCases)
                return []
            }
            return Along.Hold.allCases.compactMap { hold in
                guard !reading.undecided.contains(hold) else { return nil }
                let was = unseen.remove(hold) != nil, first = decided.insert(hold).inserted, now = reading[hold]
                guard on.contains(hold) != now else { return nil }
                if now { on.insert(hold) } else { on.remove(hold) }
                let why = first ? "first look" : was && !now ? "away" : nil
                return Signal.Report(AlongSource.name(hold), phase: now ? .start : .end, facts: Signal.unseen(why))
            }
        }
    }
}
