import Foundation
import MellowHarness

// Whether Boop may start something of its own: you're at the Mac, and it
// hasn't dozed off.
extension Core {
    /// Whether Boop may start something of its own now: you're here,
    /// nothing needs you and it isn't listening.
    public var mayBeOwnBeat: Bool {
        !awayFromMac && needsYouBlock == nil && listening == nil
    }

    /// Whether Boop sleeps past wanting anything: asleep with agents to
    /// watch, or from its nap. With none open and you here, its look is
    /// asleep with time on its hands, so it may still want something.
    func dozes(at now: Int64) -> Bool {
        let (shown, dismissed, working, idle) = groups(at: now)
        return working.isEmpty && dozedOff(at: now, rests: resting(idle: idle, dismissed: dismissed), waiting: !shown.isEmpty || !dismissed.isEmpty)
    }

    /// You stepped away from the Mac or came back (the presence detector's).
    @discardableResult
    public func presence(away: Bool, since: Int64? = nil, at now: Int64) -> [CoreEffect] {
        guard away != awayFromMac else { return [] }
        if !away { shownUp(at: now) }
        awayFromMac = away
        return []
    }
}
