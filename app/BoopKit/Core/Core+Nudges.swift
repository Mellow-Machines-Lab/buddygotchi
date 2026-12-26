import Foundation
import MellowHarness

extension Core {
    /// Only the front request runs a clock. The board owns the opening
    /// knocks and ding. Later rings reuse its ding without starting over.
    struct Nudges {
        enum Cue { case ring, call, point, checkIn }
        static let checkInMs: Int64 = 8000
        static let speechGapMs: Int64 = 3500
        static let maxRounds = 3
        var replayedThrough = 0
        var lately = RecordingSearch.Lately()
        var lastSpoken: Int64?
        private var request: Int?
        private var kind: BoardState.Attention.Kind?
        private var since: Int64 = 0
        private var roundStart: Int64 = 0
        private var next: Cue?
        private var deadline: Int64 = 0
        private var paused = false
        private var rng = SplitMix64(seed: 0)
        private(set) var round = 0
        /// Whether you've been to this request's thread, or put it off
        /// (`onIt`).
        private var seenTo = false
        /// How long it leaves you to it then.
        static let onItMs: Int64 = 150_000
        /// How long the Mac went untouched for your hands on it again to
        /// be a return (`back`).
        static let backAfterMs: Int64 = 10 * 60_000

        /// You're on it: its thread opened, or you put it off. What's left
        /// of this round is dropped and the next ring moves out, once a request.
        mutating func onIt(at now: Int64) {
            guard request != nil, !seenTo, next != nil else { return }
            seenTo = true
            if next != .ring { advanceRound() }
            guard next == .ring else { return }
            ring(at: max(deadline, now + Self.onItMs))
        }

        /// You're back at the Mac with it still waiting: a ring as you
        /// sit down, one more if the rounds are over.
        mutating func back(at now: Int64) {
            guard request != nil, next == nil || next == .ring else { return }
            if next == nil { round = Self.maxRounds - 1 }
            ring(at: min(next == .ring ? deadline : .max, now + 2000))
        }

        /// Leave the stronger knock (20–25 s) clear even after a return
        /// to the desk. A pair needs room for the second voice too.
        private mutating func ring(at time: Int64) {
            next = .ring
            deadline = kind == .approve && (8000..<26_000).contains(time - since) ? since + 26_000 : time
        }

        private mutating func advanceRound() {
            guard round < Self.maxRounds else { next = nil; return }
            let gap: ClosedRange<Int>
            switch kind {
            case .approve: gap = round == 1 ? 26...30 : 50...65
            case .question: gap = round == 1 ? 45...60 : 70...90
            case .plan: gap = round == 1 ? 55...70 : 90...110
            case nil: return
            }
            let seconds = rng.int(in: gap)
            ring(at: roundStart + Int64(seconds * 1000))
        }

        /// Advance by actual playback opportunities. A missed call never
        /// leaves a pointing phrase behind, and a long tick never catches up.
        /// `aside`: you put it behind another agent. `busy`: you're on a
        /// call, speaking, or asked for quiet. Both pause it. `once`: one
        /// round is all it has left.
        mutating func due(_ id: Int?, kind: BoardState.Attention.Kind?, at now: Int64,
                          aside: Bool, busy: Bool = false, once: Bool = false, audible: Bool, onScreen: Bool = false) -> Cue? {
            if request != id {
                request = id
                self.kind = kind
                since = now
                roundStart = now
                // The board's own opening ding is the first round.
                round = aside || busy ? 0 : once ? Self.maxRounds : 1
                paused = false
                seenTo = false
                next = .call
                // A fast answer can bring up the next desk while the
                // previous one is still speaking. Keep its first call.
                deadline = max(now + 2200, lastSpoken.map { $0 + Self.speechGapMs } ?? now)
                rng = SplitMix64(seed: UInt64(truncatingIfNeeded: id ?? 0))
            } else if self.kind != kind {
                // A notice can be refined by a tool on the same request.
                // Keep the opening and round budget. Drop a stale pointer
                // and use the corrected cadence for the next reminder.
                self.kind = kind
                if !paused, next == .point || next == .ring {
                    advanceRound()
                    deadline = max(deadline, now + 5000)
                }
            }
            guard id != nil, kind != nil, let cue = next else { return nil }
            if aside || busy {
                paused = true
                if once { round = max(round, Self.maxRounds - 1) }
                // Back in front of the others, it rings afresh.
                if aside { (next, deadline) = (.ring, 0) }
                return nil
            }
            if paused {
                paused = false
                // Resume with a fresh ring, never the rest of an old pair,
                // and not before the one that was still to come.
                if round < Self.maxRounds { ring(at: max(cue == .ring ? deadline : now, now + 5000)) } else { next = nil }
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
            // The Mac uses the opening pair's second slot for a patient
            // check-in. A later round or a return to the front keeps its own pace.
            case .call where onScreen && round == 1 && roundStart == since:
                next = .checkIn
                deadline = since + Self.checkInMs
            case .call where rng.chance(43):
                next = .point
                deadline = now + Int64(rng.int(in: 4000...5300))
            case .call, .point, .checkIn:
                advanceRound()
            }
            if cue == .checkIn && !onScreen { return nil }
            return cue
        }
    }

    /// Whether Boop keeps its reminders to itself now: you're on a call or
    /// speaking, or asked for quiet, by the setting or for a while.
    func hearsNoReminder(at now: Int64) -> Bool { along.onCall || along.speaking || hushed(at: now) }
    private func hushed(at now: Int64) -> Bool { nudgeTalk().map { talk($0, at: now) == .quiet } == true }

    /// The reminders of `front`'s request. `aside`: it waits while the
    /// screen follows another agent you picked, which pauses them, as a
    /// call, your own voice or a "shh" does: they ring once that's over,
    /// after a "shh" one time only, as does a request you put off that came
    /// back (`recall`). Being
    /// away from the Mac never does: a request calls you back to it.
    func nudge(_ front: Session?, aside: Bool = false, at now: Int64, _ fx: inout [CoreEffect]) {
        let eligible = front.flatMap { session -> Int? in
            guard session.request > 0 else { return nil }
            if desktopApprovals[session.key]?.display?.request == session.request { return session.request }
            guard let ref = session.requestRef, ref > nudges.replayedThrough else { return nil }
            return session.request
        }
        let audible = eligible != nil && config.volume > 0 &&
            (nudges.lastSpoken.map { now - $0 >= Nudges.speechGapMs } ?? true) &&
            !showsListening(at: now) && nudgeTalk() != nil
        let kind = eligible == nil ? nil : front.map { Self.kind(of: $0) }
        guard let cue = nudges.due(eligible, kind: kind, at: now, aside: aside, busy: hearsNoReminder(at: now),
                                   once: hushed(at: now) || eligible.map(recalled.contains) == true, audible: audible, onScreen: onScreen()),
              let id = eligible, let kind else { return }
        // The clock's, not an event's: each round has its own.
        var reaction = Moment(reflex: Moment.Reflex(request: id))
        var facts: [String: JSONValue] = ["nudge": .int(Int64(nudges.round)), "request_kind": .string(kind.rawValue)]
        if cue == .ring {
            guard canRing() else { return }  // version 1 can still speak
            reaction.reflex?.ring = true
            facts["ring"] = true
        } else {
            let pointer = cue == .point || cue == .checkIn
            // One voice: a round's one line is the writer's, at its call;
            // the pair's second, the pointer, is left out. The Mac
            // window's check-in stays, as the writer's patient reminder.
            let minded = oneVoice()
            if minded, cue == .point { return }
            var rng = SplitMix64(seed: UInt64(id) &* 7 &+ UInt64(nudges.round * 2 + (pointer ? 1 : 0)))
            // The first call names what it asks; the pointer only points
            // at the card, patiently at the Mac window's check-in.
            let (what, subject): (Fact, Subject?) = switch kind {
            case .approve: (.waitsApproval, nil)
            case .question: (.waitsQuestion, .question)
            case .plan: (.waitsPlan, .plan)
            }
            let wish = Wish(purpose: .ask, length: .long, facts: [.waits, cue == .checkIn ? .patient : pointer ? .pointing : what], subject: subject,
                            face: mood(), maxMs: 1250)
            guard let take = RecordingSearch.find(wish, lately: nudges.lately, in: config.pack, rng: &rng)?.take else { return }
            nudges.lately.say([take])
            nudges.lastSpoken = now
            if minded, let front, let ref = front.requestRef {
                // The take waits as the fallback (`reminded`).
                let waited = now - (front.needsSince ?? now)
                fx.append(.remind(Reminder(request: id, ref: ref, nth: nudges.round, kind: kind, agent: front.agent.rawValue,
                                           thread: threadName(of: front.key), waitedMs: waited, take: take, at: now,
                                           patient: cue == .checkIn)))
                return
            }
            reaction.thought = Moment.Thought(voice: .recorded([take]))
            facts["takes"] = .array([.string(take.id)])
        }
        fx.append(.reaction(reaction))
        // A live sidebar badge has no hook or transcript event to answer.
        guard let ref = front?.requestRef else { return }
        var did = Event.did("", for: ref, action: reaction.name, by: "rule", facts: facts, at: now)
        did.data["message"] = nil
        fx.append(.record(did))
    }

    /// A reminder's words left to the writer, in one voice (`oneVoice`): the
    /// ring, the needs-you screen and its priority stay the rules', at
    /// once, and the round's spoken line is the writer's, which may say who
    /// waits, where and for how long, short and patient each time, never
    /// pressing; the Mac window's check-in (`patient`) is gentler still. `take` is
    /// the recorded nudge the rules picked: it plays in the line's place
    /// if the writer has none in time (`reminded`), so a reminder is never
    /// silent.
    public struct Reminder: Equatable, Sendable {
        /// The request's number, and the event that made it show.
        public var request: Int
        public var ref: Int
        /// Which reminder this is: the round, from 1.
        public var nth: Int
        public var kind: BoardState.Attention.Kind
        /// The agent that waits (`claude`, `codex`) and its thread's name.
        public var agent: String
        public var thread: String
        /// How long it has waited on you.
        public var waitedMs: Int64
        public var take: Recording
        public var at: Int64
        /// The Mac window's check-in, the opening pair's second slot: a
        /// patient line, never a push (`WriterAnswer.checkIn`).
        public var patient = false
    }

    /// What a reminder left to the writer plays at `now`: the writer's `line`,
    /// said aloud in `sound`, or with none the recorded `take`. Nothing once the
    /// request no longer waits on you, or isn't the one the screen shows,
    /// or Boop must keep quiet now (the volume, a call, your voice,
    /// listening), as a reminder never plays then.
    public func reminded(_ r: Reminder, line: String?, sound: Sound? = nil, at now: Int64) -> [CoreEffect] {
        let waits = sessions.values.contains { $0.request == r.request && $0.needsSince != nil && !isDismissed($0) }
        guard waits, frontAsker(at: now)?.request == r.request,
              config.volume > 0, !along.onCall, !along.speaking, !showsListening(at: now) else { return [] }
        var reaction = Moment(reflex: Moment.Reflex(request: r.request))
        var facts: [String: JSONValue] = ["nudge": .int(Int64(r.nth)), "request_kind": .string(r.kind.rawValue)]
        let by: String
        if let line {
            reaction.thought = Moment.Thought(voice: .line(SpokenLine(words: line, feeling: ""), sound))
            facts[MomentOutput.writerAloudFact] = true
            facts[MomentOutput.saidByFact] = (sound?.by).map { .string($0) }
            by = "mind"
        } else {
            reaction.thought = Moment.Thought(voice: .recorded([r.take]))
            facts["takes"] = .array([.string(r.take.id)])
            by = "rule"
        }
        nudges.lastSpoken = now
        var did = Event.did(line ?? "", for: r.ref, action: reaction.name, by: by, facts: facts, at: now)
        if line == nil { did.data["message"] = nil }
        return [.reaction(reaction), .record(did)]
    }
}
