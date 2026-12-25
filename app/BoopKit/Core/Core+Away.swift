import Foundation

// Whether Boop may start something of its own: you're at the Mac, and it
// hasn't dozed off.
extension Core {
    /// Whether Boop may start something of its own now: you're here, the
    /// Mac isn't locked, nothing needs you and it isn't listening.
    public var mayBeOwnBeat: Bool {
        !awayFromMac && !screenLocked && needsYouBlock == nil && listening == nil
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
    public func presence(away: Bool, at now: Int64) -> [CoreEffect] {
        guard away != awayFromMac else { return [] }
        if !away {
            shownUp(at: now)
            // Your hands brought you back, whatever the Mac's idle time says yet.
            lastInputAt = max(lastInputAt ?? .min, now)
        }
        newsWaits(from: away, at: now)
        awayFromMac = away
        return []
    }

    /// You go (`leaving`), from your last touch of the Mac, or come back:
    /// what comes in between is news as you return. Gone again while the last
    /// time's is still news, it's both times'.
    func newsWaits(from leaving: Bool, at now: Int64) {
        if leaving, !awayFromMac, !screenLocked, newsWaitsFrom.map({ now - $0 >= StatusReply.recentMs }) ?? true {
            newsWaitsSince = min(lastInputAt ?? now, now)
        }
        newsWaitsFrom = now
    }
}
