import BoopKit
import Foundation
import MellowHarness

/// Replays a kept transcript through the feelings brain (`Feelings`): what
/// Boop would have felt at each pass of a real day, beside the mood the
/// map set, the asks it would have picked, and the whims it would have
/// had at each check-in. It reads a copy: the transcript it's given is
/// never written. What it can't know of the day (whether something
/// needed you, closeness, how long you'd been at the Mac) it leaves out,
/// so a whim it shows may have been held back on the day. The noticings
/// it plays again (`Replayed`) keep to Noticings' own limits only.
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

    /// A noticing Boop played on the day (`NoticingRules`).
    public struct Noticed: Sendable {
        public var at: Int64
        public var key: String
        public var line: String
    }

    /// The noticings the day would bring, played again at each check-in
    /// and each prompt signal (`NoticingRules.due`): with the rules saying
    /// every one, and with the feelings weighing small talk
    /// (`FeelingsNet.speaks`). Each keeps its own record of what played, so
    /// what one said moves its own limits only.
    public struct Replayed: Sendable {
        public var at: Int64
        public var key: String
        /// Small talk (`NoticingRules.small`).
        public var small: Bool
        public var line: String
        /// Saying's share of the roll, for small talk the feelings weighed.
        public var p: Double?
    }

    /// One way of playing the noticings again: whether the feelings
    /// weigh its small talk, what it played, the last check-in at which
    /// it held nothing back, and the small talk it kept.
    struct Lane {
        var weighs: Bool
        var played: [NoticingRules.Played] = []
        var fresh: Int?
        var out: [Replayed] = []
        var kept: [Replayed] = []
    }

    public struct Report: Sendable {
        public var passes: [Pass] = []
        /// What the feelings read in the day's signals, which wake no pass,
        /// and the noticings played.
        public var signals: [Feelings.Happening: Int] = [:]
        public var noticed: [Noticed] = []
        /// The noticings played again: the rules', every one; the feelings'.
        public var everyOne: [Replayed] = []
        public var weighed: [Replayed] = []
        /// The small talk the feelings kept, each with saying's share.
        public var kept: [Replayed] = []
        public var whims: [Whim] = []
        /// Check-ins in the day, and those with room for a whim.
        public var checkIns = 0
        public var room = 0
        public var from: Int64 = 0
        public var to: Int64 = 0
    }

    /// Replays the transcript in `folder` (a state directory's
    /// `transcript/`), its last day's worth. `seed` fixes the rolls.
    public static func run(transcript folder: URL, steering: Steering, time: LocalTime = LocalTime(), seed: UInt64 = 7, net: FeelingsNet = CharacterPack.active.feelings) throws -> Report {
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
        let (harness, mood) = Runtime.harness(pipeline: pipeline, steering: steering, queue: { _, _ in })
        return home.sync {
            harness.resume()
            let log = harness.log
            let brain = RulesDecision(seed: seed, facts: { harness.line($0)?.facts },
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
                s.minuteOfDay = time.minuteOfDay(at)
                s.untouchedMs = touched.map { at - $0 }
                s.sinceTouchedMs = s.untouchedMs
                return s
            }
            // The conditions open as the day went, from its signals.
            var conditions = OpenConditions()
            // Each way of playing the noticings again.
            var everyOne = Lane(weighs: false), weighed = Lane(weighs: true)
            var played: [(id: String, at: Int64)] = []
            // Busy, as near as the transcript says: a turn began and hasn't ended.
            var open: Set<String> = []
            var asks = 0
            var askedAt: Int64?, offeredAt: Int64?
            /// The noticing due among `seen` at `e` in `lane`, played into
            /// its record; where the lane weighs it, small talk said or kept
            /// by the feelings, `feels`.
            func replay(_ e: Event, _ seen: [NoticingRules.Seen], moment: [Feelings.Moment: Double], feels: () -> Feelings.State, lane: inout Lane) {
                var now = NoticingRules.Now(at: e.at, time: time)
                now.open = conditions.open
                now.lastCheckIn = lane.fresh
                var share: Double?
                let outcome = seen.isEmpty ? .nothing : NoticingRules.due(seen, played: lane.played, rows: steering.signs, now: now,
                                                                      roll: UInt64(e.seq)) { n in
                    guard lane.weighs, let pick = net.speaks(n, feels: feels(), at: moment, seq: e.seq) else { return true }
                    share = pick.share
                    if !pick.say { lane.kept.append(Replayed(at: e.at, key: n.key, small: true, line: n.line.text, p: pick.share)) }
                    return pick.say
                }
                if case .held = outcome { return }
                if e.type == .checkIn { lane.fresh = e.seq }
                guard case .plays(let n) = outcome else { return }
                lane.played.append(NoticingRules.Played(key: n.key, row: n.line.row, at: e.at, kind: n.small ? .small : .noticing))
                lane.out.append(Replayed(at: e.at, key: n.key, small: n.small, line: n.line.text, p: n.small ? share : nil))
            }
            let events = Array(log.events)
            report.from = events.first?.at ?? 0
            report.to = events.last?.at ?? 0
            for e in events {
                if e.type == .poke || e.type == .gesture || e.type == .said { touched = e.at }
                if e.type == .signal, let line = harness.line(e.seq) {
                    for h in Feelings.happenings(RulesDecision.read(e, facts: line.facts)) { report.signals[h, default: 0] += 1 }
                }
                if e.kind == Event.did, let key = e[NoticingRules.fact]?.string {
                    report.noticed.append(Noticed(at: e.at, key: key, line: e["sign"]?.string ?? ""))
                }
                if e.type == .turn, let session = e.session {
                    if e.phase == .start { open.insert(session) } else { open.remove(session) }
                }
                if e.type == .checkIn || (e.type == .signal && Signal.Report(e)?.prompt == true) {
                    let before = log.view(before: e)
                    var stands = standing(e.at)
                    stands.busy = !open.isEmpty
                    stands.open = conditions.open
                    // Seen once for both lanes, each signal's derived facts
                    // the view's, worked out once; the feelings once, if asked.
                    let seen = NoticingRules.seen(at: e, log: before, open: conditions.open, running: [:], time: time,
                                              derived: { view.derived($0, before, signals: $1) })
                    var felt: Feelings.State?
                    func feels() -> Feelings.State {
                        if let felt { return felt }
                        let alone = net.feel(brain.tokens(before), now: e.at, standing: stands)
                        let anchored = net.anchored(alone, mood: MoodOutput.value(mood, before), level: MoodOutput.level(mood, before))
                        felt = anchored
                        return anchored
                    }
                    let read = before.recent(within: Derived.recentMs).last { $0.type == .signal }.map { RulesDecision.read($0, facts: harness.line($0.seq)?.facts ?? [:]) }
                    let moment = Feelings.moment(read, standing: stands, at: e.at, mood: MoodOutput.value(mood, before), level: MoodOutput.level(mood, before))
                    replay(e, seen, moment: moment, feels: feels, lane: &everyOne)
                    replay(e, seen, moment: moment, feels: feels, lane: &weighed)
                }
                if e.type == .signal, let r = Signal.Report(e) { _ = conditions.take(r, at: e.at) }
                if e.kind == Event.pass, let about = e.about.flatMap(log.event) {
                    let before = log.view(before: e)
                    var stands = standing(e.at)
                    stands.busy = !open.isEmpty
                    var ledger = InviteLedger()
                    ledger.askedToday = asks
                    stands.ledger = ledger
                    let alone = net.feel(brain.tokens(before), now: e.at, standing: stands)
                    let answers = e["answers"]?.object
                    let set = answers?[MoodOutput.outputName]?.object?["choice"]?.string ?? MoodOutput.value(mood, before)
                    let read = harness.line(about.seq).map { RulesDecision.read(about, facts: $0.facts) }
                    var pass = Pass(at: e.at, kind: about.kind, read: read.map(Feelings.happenings) ?? [], mood: set, feels: alone)
                    if let asked = answers?[Actions.questionKey]?.object?["choice"]?.string {
                        pass.asked = asked
                        let level = MoodOutput.level(mood, before, before: e)
                        let leaning = net.anchored(alone, mood: set, level: level)
                        let offered = (answers?[Actions.questionKey]?.object?["p"]?.object).map { Array($0.keys).sorted() } ?? []
                        var at = Feelings.moment(read, standing: stands, at: e.at, mood: set, level: level)
                        if let last = askedAt, e.at - last < Feelings.askRestMs { at[.askedLately] = 1 }
                        if let last = offeredAt, e.at - last < Feelings.offerRestMs { at[.offeredLately] = 1 }
                        let scores = net.askScores(leaning, at: at)
                        pass.busy = stands.busy
                        pass.ask = offered.compactMap { name in scores[name].map { (name, $0) } }.sorted { $0.1 > $1.1 }
                        pass.pick = net.ask(leaning, at: at, among: offered, roll: roll())?.choice
                        pass.step = pass.pick.map { net.askStep(leaning, at: at, ask: $0) } ?? .show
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
                let alone = net.feel(tokens, now: e.at, standing: stands)
                let leaning = net.anchored(alone, mood: set, level: MoodOutput.level(mood, before, before: e))
                var at = Feelings.moment(nil, standing: stands, working: working, mood: set, level: MoodOutput.level(mood, before, before: e))
                if !working { at[.quiet] = 1 }
                let offered = Whims.all.map(\.id).filter { $0 != played.last?.id } + [Actions.none]
                guard let pick = net.whim(leaning, at: at, among: offered, roll: roll()), pick.choice != Actions.none else { continue }
                played.append((pick.choice, e.at))
                report.whims.append(Whim(at: e.at, working: working, id: pick.choice, mood: set, feels: alone))
            }
            report.everyOne = everyOne.out
            report.weighed = weighed.out
            report.kept = weighed.kept
            return report
        }
    }
}
