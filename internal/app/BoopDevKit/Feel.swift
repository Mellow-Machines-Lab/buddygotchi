import BoopKit
import Foundation
import MellowHarness

/// Replays a kept transcript through the feelings brain (`Feelings`): what
/// Boop would have felt at each pass of a real day, beside the mood the
/// map set, the asks it would have picked, and the whims it would have
/// had at each check-in. It reads a copy: the transcript it's given is
/// never written. What it can't know of the day (whether something
/// needed you, closeness, how long you'd been at the Mac) it leaves out,
/// so a whim it shows may have been held back on the day.
public enum Feel {
    public struct Pass: Sendable {
        public var at: Int64
        /// The event's kind, and what the feelings read in it.
        public var kind: String
        public var read: [Feelings.Happening]
        /// The mood the map set, and the feelings' own.
        public var mood: String
        public var feels: Feelings.State
        /// The ask the pass recorded, among those it was offered, and the
        /// feelings' pick among the same, with each one's score.
        public var asked: String?
        public var pick: String?
        public var step = Feelings.Step.show
        public var busy = false
        public var ask: [(name: String, score: Double)] = []
    }

    public struct Whim: Sendable {
        public var at: Int64
        public var working: Bool
        public var id: String
        public var mood: String
        public var feels: Feelings.State
    }

    public struct Report: Sendable {
        public var passes: [Pass] = []
        public var whims: [Whim] = []
        /// Check-ins in the day, and those with room for a whim.
        public var checkIns = 0
        public var room = 0
        public var from: Int64 = 0
        public var to: Int64 = 0
    }

    /// Replays the transcript in `folder` (a state directory's
    /// `transcript/`), its last day's worth. `seed` fixes the rolls.
    public static func run(transcript folder: URL, steering: Steering, time: LocalTime = LocalTime(), seed: UInt64 = 7) throws -> Report {
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("boop-feel-\(UUID().uuidString)")
        try FileManager.default.copyItem(at: folder, to: copy)
        defer { try? FileManager.default.removeItem(at: copy) }
        guard let last = Transcript.events(in: copy, after: 0).last else { return Report() }
        let end = last.at + 1000
        let core = Core(config: .init(time: time), isRunning: { _ in true }, archive: { _ in .open })
        core.setWallClock(end, at: end)
        let view = TranscriptView(rules: steering.rules(talk: .default), seed: seed)
        let home = DispatchQueue(label: "boop.feel")
        let pipeline = Pipeline(core: core, view: view, transcript: Transcript.log(folder: copy, time: time), time: time,
                                clock: Harness.Clock(now: { end }), queue: home, loop: false)
        let (harness, mood) = Runtime.harness(pipeline: pipeline, steering: steering, queue: { _, _ in }, wall: { end })
        return home.sync {
            harness.resume()
            let log = harness.log
            let brain = RulesBrain(seed: seed, facts: { harness.line($0)?.facts },
                                   mood: { log, now in (MoodOutput.value(mood, log), MoodOutput.level(mood, log, before: now)) })
            var report = Report()
            var touched: Int64?
            var rng = seed
            func roll() -> UInt64 {
                rng = rng &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                return rng >> 33
            }
            func standing(_ at: Int64) -> Feelings.Standing {
                var s = Feelings.Standing()
                s.minuteOfDay = LocalTime.minutes(of: time.clock(at))
                s.untouchedMs = touched.map { at - $0 }
                s.sinceTouchedMs = s.untouchedMs
                return s
            }
            var played: [(id: String, at: Int64)] = []
            // Busy, as near as the transcript says: a turn began and hasn't ended.
            var open: Set<String> = []
            var asks = 0
            var askedAt: Int64?, offeredAt: Int64?
            let events = Array(log.events)
            report.from = events.first?.at ?? 0
            report.to = events.last?.at ?? 0
            for e in events {
                if e.type == .poke || e.type == .gesture || e.type == .said { touched = e.at }
                if e.type == .turn, let session = e.session {
                    if e.phase == .start { open.insert(session) } else { open.remove(session) }
                }
                if e.kind == Event.pass, let about = e.about.flatMap(log.event) {
                    let before = log.view(before: e)
                    var stands = standing(e.at)
                    stands.busy = !open.isEmpty
                    var ledger = InviteLedger()
                    ledger.askedToday = asks
                    stands.ledger = ledger
                    let alone = Feelings.feel(brain.tokens(before), now: e.at, standing: stands)
                    let answers = e["answers"]?.object
                    let set = answers?[MoodOutput.outputName]?.object?["choice"]?.string ?? MoodOutput.value(mood, before)
                    let read = harness.line(about.seq).map { RulesBrain.read(about, facts: $0.facts) }
                    var pass = Pass(at: e.at, kind: about.kind, read: read.map(Feelings.happenings) ?? [], mood: set, feels: alone)
                    if let asked = answers?[Actions.questionKey]?.object?["choice"]?.string {
                        pass.asked = asked
                        let leaning = Feelings.anchored(alone, mood: set, level: MoodOutput.level(mood, before, before: e))
                        let offered = (answers?[Actions.questionKey]?.object?["p"]?.object).map { Array($0.keys).sorted() } ?? []
                        var at = Feelings.moment(read, standing: stands)
                        if let last = askedAt, e.at - last < Feelings.askRestMs { at[.askedLately] = 1 }
                        if let last = offeredAt, e.at - last < Feelings.offerRestMs { at[.offeredLately] = 1 }
                        let scores = Feelings.askScores(leaning, at: at)
                        pass.busy = stands.busy
                        pass.ask = offered.compactMap { name in scores[name].map { (name, $0) } }.sorted { $0.1 > $1.1 }
                        pass.pick = Feelings.ask(leaning, at: at, among: offered, roll: roll())?.choice
                        pass.step = pass.pick.map { Feelings.askStep(leaning, at: at, ask: $0) } ?? .show
                        if pass.step == .ask { asks += 1; askedAt = e.at }
                        if pass.step != .show { offeredAt = e.at }
                    }
                    report.passes.append(pass)
                }
                guard e.type == .checkIn else { continue }
                report.checkIns += 1
                let working = e.specificType == "working"
                let before = log.view(before: e)
                // The rules this replay can check: no Moment in the last
                // minute, and the whims' cap.
                let moment = before.recent(within: IdleBeat.afterMomentMs).last {
                    ($0.kind == Event.did || $0.kind == Event.ended) && $0.action == MomentOutput.outputName
                }
                let today = time.boopDay(e.at)
                guard moment == nil, played.last.map({ e.at - $0.at >= Whims.everyMs }) ?? true,
                      played.filter({ time.boopDay($0.at) == today }).count < Whims.perDay else { continue }
                report.room += 1
                let stands = standing(e.at)
                let set = MoodOutput.value(mood, before)
                let tokens = brain.tokens(before) + [Feelings.Token(.longWorking, at: e.at)].filter { _ in working }
                let alone = Feelings.feel(tokens, now: e.at, standing: stands)
                let leaning = Feelings.anchored(alone, mood: set, level: MoodOutput.level(mood, before, before: e))
                var at = Feelings.moment(nil, standing: stands, working: working)
                if !working { at[.quiet] = 1 }
                let offered = Whims.all.map(\.id).filter { $0 != played.last?.id } + [Actions.none]
                guard let pick = Feelings.whim(leaning, at: at, among: offered, roll: roll()), pick.choice != Actions.none else { continue }
                played.append((pick.choice, e.at))
                report.whims.append(Whim(at: e.at, working: working, id: pick.choice, mood: set, feels: alone))
            }
            return report
        }
    }
}
