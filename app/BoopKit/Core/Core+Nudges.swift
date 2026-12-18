import Foundation
import MellowHarness

extension Core {
    /// Only the front request runs a clock. The board owns the opening
    /// knocks and ding. Later rings reuse its ding without starting over.
    struct Nudges {
        enum Cue { case ring, call, point }
        static let idleMs: Int64 = 90_000
        static let maxRounds = 3
        var replayedThrough = 0
        var recent: [String] = []
        var lastSpoken: Int64?
        private var request: Int?
        private var since: Int64 = 0
        private var roundStart: Int64 = 0
        private var next: Cue?
        private var deadline: Int64 = 0
        private var paused = false
        private var rng = SplitMix64(seed: 0)
        private(set) var round = 0

        /// Leave the stronger knock (20–25 s) clear even after a return
        /// to the desk. A pair needs room for the second voice too.
        private mutating func ring(at time: Int64) {
            next = .ring
            deadline = (8000..<26_000).contains(time - since) ? since + 26_000 : time
        }

        private mutating func advanceRound() {
            guard round < Self.maxRounds else { next = nil; return }
            let seconds = rng.int(in: round == 1 ? 28...35 : 50...65)
            ring(at: roundStart + Int64(seconds * 1000))
        }

        /// Advance by actual playback opportunities. A missed call never
        /// leaves a pointing phrase behind, and a long tick never catches up.
        mutating func due(_ id: Int?, at now: Int64, absent: Bool, audible: Bool) -> Cue? {
            if request != id {
                request = id
                since = now
                roundStart = now
                // Count the automatic opening ding even if the Mac
                // locks between that sound and the first spoken line.
                round = absent ? 0 : 1
                paused = false
                next = .call
                deadline = now + 2200
                rng = SplitMix64(seed: UInt64(truncatingIfNeeded: id ?? 0))
            }
            guard id != nil, let cue = next else { return nil }
            if absent {
                paused = true
                return nil
            }
            if paused {
                paused = false
                // Resume with a fresh ring, never the rest of an old pair.
                if round < Self.maxRounds { ring(at: now + 5000) } else { next = nil }
                return nil
            }
            guard now >= deadline else { return nil }
            let inTime = now - deadline < 2000
            if cue == .ring {
                round += 1
                roundStart = now
            }
            guard inTime, audible else {
                if !inTime { roundStart = now }
                advanceRound()
                return nil
            }
            switch cue {
            case .ring:
                next = .call
                deadline = now + 1100
            case .call where rng.chance(50):
                next = .point
                deadline = now + Int64(rng.int(in: 4000...5300))
            case .call, .point:
                advanceRound()
            }
            return cue
        }
    }

    /// The long absence that changes greetings has its own detector.
    /// Here only the sound of a waiting request pauses after short idle.
    func awayForAlerts(at now: Int64) -> Bool {
        screenLocked || displayAsleep || awayFromMac || napping ||
            lastInputAt.map { now - $0 >= Nudges.idleMs } == true
    }

    func nudge(_ front: Session?, at now: Int64, _ fx: inout [CoreEffect]) {
        let eligible = front.flatMap { session -> Int? in
            guard session.request > 0, let ref = session.requestRef, ref > nudges.replayedThrough else { return nil }
            return session.request
        }
        let audible = eligible != nil && config.volume > 0 && !along.onCall && !along.speaking &&
            (nudges.lastSpoken.map { now - $0 >= 3500 } ?? true) &&
            !showsListening(at: now) && nudgeTalk().map { talk($0, at: now) != .quiet } == true
        let absent = awayForAlerts(at: now)
        guard let cue = nudges.due(eligible, at: now, absent: absent, audible: audible),
              let id = eligible, let ref = front?.requestRef else { return }
        var reaction = Moment()
        reaction.attentionID = id
        var facts: [String: JSONValue] = ["nudge": .int(Int64(nudges.round))]
        if cue == .ring {
            guard canRing() else { return }  // version 1 can still speak
            reaction.ring = true
            facts["ring"] = true
        } else {
            var rng = SplitMix64(seed: UInt64(id) &* 7 &+ UInt64(nudges.round * 2 + (cue == .point ? 1 : 0)))
            guard let take = Voice.nudge(face: mood(), reminder: cue == .point, avoiding: nudges.recent,
                                         in: config.pack, rng: &rng) else { return }
            nudges.recent = [take.text] + nudges.recent.prefix(4)
            nudges.lastSpoken = now
            reaction.say = .init(takes: [take])
            facts["takes"] = .array([.string(take.id)])
        }
        fx.append(.reaction(reaction))
        var did = Event.did("", for: ref, action: reaction.name, by: "rule", facts: facts, at: now)
        did.data["message"] = nil
        fx.append(.record(did))
    }
}
