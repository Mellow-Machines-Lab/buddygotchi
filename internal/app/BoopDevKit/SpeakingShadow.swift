import BoopKit
import Foundation
import MellowHarness

/// Replays a kept transcript through the feelings brain's speaking head
/// (`Feelings.Speaking`) beside the rules that decide today: at each moment
/// that could get words, what the timers would answer and what the head
/// answers. Each side counts its own answers as said, and the writer as
/// never choosing silence, so it shows the most either would say. It
/// reads a copy: the transcript it's given is never written. What it
/// can't know of the day (a request that waited, a call, a hush, the
/// words the rules left to the writer at a lock or a boop from the world)
/// it leaves out on both sides.
public enum SpeakingShadow {
    public typealias Speaking = Feelings.Speaking

    public struct Row: Sendable {
        public var at: Int64
        public var kind: Speaking.Kind
        public var rules: Speaking.Choice
        public var head: Speaking.Choice
        public var talkedOut: Double
        public var justSpoke: Double
        public var upset: Bool
        /// The event's line, as the transcript shows it.
        public var line: String
    }

    public struct Report: Sendable {
        public var rows: [Row] = []
        public var from: Int64 = 0
        public var to: Int64 = 0

        /// The moments where the two answer the same, of all that could get words.
        public var same: Int { rows.filter { $0.rules == $0.head }.count }

        /// The most sentences in any clock hour, by `side`.
        public func mostAnHour(_ side: (Row) -> Speaking.Choice) -> Int {
            Dictionary(grouping: rows.filter { side($0) == .speak }, by: { $0.at / 3_600_000 }).values.map(\.count).max() ?? 0
        }
    }

    /// What the timers before the head answered: an important moment
    /// always, a musing, a routine moment and a touch each by its own rest.
    struct Rules {
        /// The timers' rests, as they were: your hand, a musing.
        static let touchMs: Int64 = 30_000, museMs: Int64 = 12 * 60_000

        var touched: Int64?, mused: Int64?, routine: Int64?

        mutating func answer(_ kind: Speaking.Kind, at: Int64, upset: Bool) -> Speaking.Choice {
            func rested(_ last: Int64?, _ ms: Int64) -> Bool { last.map { at - $0 >= ms } ?? true }
            switch kind {
            // No timer had a work line: the Mac window's recorded ones kept their own.
            case .never, .work: return .quiet
            case .always: return .speak
            case .touch:
                guard upset || rested(touched, Self.touchMs) else { return .quiet }
                touched = at
                return .reflex
            case .muse:
                guard rested(mused, Self.museMs) else { return .quiet }
                mused = at
                return .speak
            case .routine, .cheer:
                guard rested(routine, Asides.routineRestMs) else { return .quiet }
                routine = at
                return .speak
            }
        }
    }

    /// Replays the transcript in `folder` (a state directory's
    /// `transcript/`). With `moods`, the feelings bend the head's worth.
    public static func run(transcript folder: URL, steering: Steering, time: LocalTime = LocalTime(), moods: Bool = false,
                           name: String = "Boop") throws -> Report {
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("boop-speak-\(UUID().uuidString)")
        try FileManager.default.copyItem(at: folder, to: copy)
        defer { try? FileManager.default.removeItem(at: copy) }
        guard let last = Transcript.events(in: copy, after: 0).last else { return Report() }
        let end = last.at + 1000
        let core = Core(config: .init(time: time), isRunning: { _ in true }, archive: { _ in .open })
        core.setWallClock(end, at: end)
        let view = TranscriptView(rules: steering.rules(talk: .default), seed: 7)
        let home = DispatchQueue(label: "boop.speak")
        let pipeline = Pipeline(core: core, view: view, transcript: Transcript.log(folder: copy, time: time), time: time,
                                clock: Harness.Clock(now: { end }), queue: home, loop: false)
        let (harness, mood) = Runtime.harness(pipeline: pipeline, steering: steering, queue: { _, _ in })
        return home.sync {
            harness.resume()
            let log = harness.log
            let brain = RulesDecision(seed: 7, facts: { harness.line($0)?.facts },
                                   mood: { log, now in (MoodOutput.value(mood, log), MoodOutput.level(mood, log, before: now)) })
            var report = Report()
            var rules = Rules()
            var said: [Speaking.Said] = []
            let events = Array(log.events)
            report.from = events.first?.at ?? 0
            report.to = events.last?.at ?? 0
            for e in events where !e.fromHarness {
                guard let line = harness.line(e.seq) else { continue }
                let kind = Speaking.kind(e, facts: line.facts, name: name)
                guard kind != .never else { continue }
                let before = log.view(before: e)
                let set = MoodOutput.value(mood, before)
                let upset = set == MomentRule.cross || set == MomentRule.sad
                var feels: Feelings.State?
                if moods {
                    var stands = Feelings.Standing()
                    stands.minuteOfDay = LocalTime.minutes(of: time.clock(e.at))
                    let alone = CharacterPack.active.feelings.feel(brain.tokens(before), now: e.at, standing: stands)
                    feels = CharacterPack.active.feelings.anchored(alone, mood: set, level: MoodOutput.level(mood, before, before: e))
                }
                let head = Speaking.answer(kind, said: said, now: e.at, feels: feels, upset: upset).choice
                report.rows.append(Row(at: e.at, kind: kind, rules: rules.answer(kind, at: e.at, upset: upset), head: head,
                                       talkedOut: Speaking.talkedOut(said, now: e.at), justSpoke: Speaking.justSpoke(said, now: e.at),
                                       upset: upset, line: line.text))
                if head != .quiet { said.append(Speaking.Said(at: e.at, reflex: head == .reflex)) }
            }
            return report
        }
    }
}
