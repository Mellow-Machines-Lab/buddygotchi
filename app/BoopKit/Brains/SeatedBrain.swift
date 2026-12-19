import Foundation
import MellowHarness

/// The one brain every real launch has: the rules always answer, at once
/// and with no network (`RulesBrain`), and Jev, with a key, may replace an
/// answer in one of its seats (`seats`), at a decision point only
/// (`decisions`). Jev is asked the same state and its seats' questions;
/// its answer to a seat replaces the rules' only if it comes
/// within the pass's deadline, less `margin`, names one of that
/// question's options and is as sure as the output needs (`floor`). A
/// pass's brain, as the transcript keeps it, says whose answers it played
/// (`Call.id`). A slow, failing, absent or wrong Jev changes nothing
/// a person sees: the pass plays on the rules' answers, and how Jev did
/// goes to `report`, never to the harness as a dropped pass. It keeps
/// nothing between passes: each reads the transcript and the pass alone.
public final class SeatedBrain: ReadingBrain, @unchecked Sendable {
    /// The questions Jev may answer in the rules' place, the higher-level
    /// calls only: the mood, the action at a decision point (`Actions`),
    /// a reply to your words, and with full voice on whether a line that's
    /// due is said aloud (`LiveLines.question`). The face, the sign, the take a skit says
    /// and any other question stay the rules'.
    public static let seats: Set<String> = [MoodOutput.outputName, Actions.questionKey, MomentOutput.replyKey, LiveLines.questionKey]
    /// The questions that make a pass a decision point: Jev is asked only
    /// at a pass that has one, and then the mood with it. At every other
    /// pass (a prompt, an agent's message, a touch, a check-in with
    /// nothing to ask) the rules answer alone and nothing goes to Jev.
    public static let decisions: Set<String> = [Actions.questionKey, MomentOutput.replyKey, LiveLines.questionKey]
    /// How long before the pass's deadline Jev's answer must be in, so the
    /// rules' answers reach the outputs within it. The deadline runs from
    /// the pass's start, which the harness times from just after it reads
    /// the event (`reading`), so Jev is timed from there too: from the
    /// call's own start, after a hop and the rules' answer, a Jev that
    /// stalls would end the pass late, and the harness would drop it, the
    /// rules' answers with it.
    /// 300 ms: on a busy Mac (CI's runner showed it) a timer wakes 100 ms
    /// late and more, and a pass that ends late is dropped whole.
    public static let margin: Duration = .milliseconds(300)

    public var id: String { jev?.id ?? rules.id }
    let rules: RulesBrain
    let jev: (any Brain)?
    let margin: Duration
    /// After each pass that asked Jev: nil when it answered in time, else
    /// why not. Off the harness's queue.
    let report: @Sendable (BrainError?) -> Void

    public init(rules: RulesBrain, jev: (any Brain)?, margin: Duration = SeatedBrain.margin,
                report: @escaping @Sendable (BrainError?) -> Void = { _ in }) {
        self.rules = rules
        self.jev = jev
        self.margin = margin
        self.report = report
    }

    public func reading(now: Event, log: LogView) -> any Brain {
        Call(rules: rules.reading(now: now, log: log), jev: (jev as? any ReadingBrain)?.reading(now: now, log: log) ?? jev,
             margin: margin, report: report)
    }

    /// Asked with no reading: the rules' answers with none, and Jev's in
    /// their seats.
    public func answer(state: String, questions: [Question], deadline: Duration) async throws -> Answers {
        try await Call(rules: rules, jev: jev, margin: margin, report: report).answer(state: state, questions: questions, deadline: deadline)
    }

    /// How sure Jev's answer to `key` must be for its output to play it:
    /// below `MomentOutput.replyFloor` a reply is a guess the output turns
    /// into a `huh`, so the rules' reply stands instead; below
    /// `LiveLines.floor` a pick to say a line or keep it is a coin toss, so
    /// the rules' measure stands. Any other seat takes an answer at any
    /// probability.
    static func floor(_ key: String) -> Double {
        key == MomentOutput.replyKey ? MomentOutput.replyFloor : key == LiveLines.questionKey ? LiveLines.floor : 0
    }

    /// One pass's answers: the rules' first, then Jev's in its seats.
    struct Call: Brain {
        /// Whose answers the pass played, once it has: `rules` when Jev took
        /// no seat (late, failing, absent, or no answer it could take), else
        /// the rules and Jev with the seats it took, `rules+jev:…:mood,react.action`.
        /// The harness reads it as the pass ends, for the pass's `brain`.
        var id: String {
            let seats = took.seats
            guard let jev, !seats.isEmpty else { return rules.id }
            return "\(rules.id)+\(jev.id):\(seats.sorted().joined(separator: ","))"
        }
        let rules: any Brain
        let jev: (any Brain)?
        let margin: Duration
        let report: @Sendable (BrainError?) -> Void
        let took = Took()
        /// When the pass started, as near as the brain can tell: when the
        /// harness read the event for it, just before it started its timer.
        let begun = ContinuousClock.now

        func answer(state: String, questions: [Question], deadline: Duration) async throws -> Answers {
            var out = try await rules.answer(state: state, questions: questions, deadline: deadline)
            // Only at a decision point, and only its seats' questions.
            // A recognized status question is answered from the local desks.
            // No remote reply can turn it into a generic acknowledgement.
            let localStatus = out[MomentOutput.replyKey]?.choice == "status"
            let asked = questions.filter {
                SeatedBrain.seats.contains($0.key) && !(localStatus && $0.key == MomentOutput.replyKey)
            }
            guard let jev, asked.contains(where: { SeatedBrain.decisions.contains($0.key) }) else { return out }
            let limit = max(.zero, deadline - margin), until = begun + limit
            let left = max(.zero, until - .now)
            switch await SeatedBrain.within(limit, until: until, { try await jev.answer(state: state, questions: asked, deadline: left) }) {
            case .failure(let error):
                report(error)
            case .success(let answers):
                report(nil)
                var seats: [String] = []
                for q in asked {
                    if let a = answers[q.key], q.options.contains(where: { $0.name == a.choice }), a.p >= SeatedBrain.floor(q.key) {
                        out[q.key] = a
                        seats.append(q.key)
                    }
                }
                took.seats = seats
            }
            return out
        }
    }

    /// The seats Jev took in one pass, set as its answers are merged and
    /// read once the pass ends.
    final class Took: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [String] = []
        var seats: [String] {
            get { lock.withLock { all } }
            set { lock.withLock { all = newValue } }
        }
    }

    /// `body`'s answers, or why there are none: it failed, or wasn't done
    /// by `until`, `limit` after the pass began, and then it's cancelled and
    /// not waited for. The timer may wake 5 ms late at most, as a sleep's
    /// own tolerance can be far more.
    static func within(_ limit: Duration, until: ContinuousClock.Instant,
                       _ body: @escaping @Sendable () async throws -> Answers) async -> Result<Answers, BrainError> {
        await withCheckedContinuation { done in
            let once = Once(done)
            let asked = Task {
                do {
                    once.finish(.success(try await body()))
                } catch let error as BrainError {
                    once.finish(.failure(error))
                } catch {
                    once.finish(.failure(BrainError("\(error)")))
                }
            }
            once.timing(Task {
                try? await Task.sleep(until: until, tolerance: .milliseconds(5), clock: .continuous)
                if once.finish(.failure(BrainError("late: no answer within \(Int(limit / .milliseconds(1))) ms"))) { asked.cancel() }
            })
        }
    }

    /// A race's continuation, resumed once, with whichever result comes
    /// first; the timer is cancelled once one has.
    final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var done: CheckedContinuation<Result<Answers, BrainError>, Never>?
        private var timer: Task<Void, Never>?

        init(_ done: CheckedContinuation<Result<Answers, BrainError>, Never>) { self.done = done }

        func timing(_ timer: Task<Void, Never>) {
            let over = lock.withLock {
                if done == nil { return true }
                self.timer = timer
                return false
            }
            if over { timer.cancel() }
        }

        /// Whether this result was the first.
        @discardableResult
        func finish(_ result: Result<Answers, BrainError>) -> Bool {
            let (first, timer) = lock.withLock {
                defer { done = nil }
                return (done, self.timer)
            }
            guard let first else { return false }
            timer?.cancel()
            first.resume(returning: result)
            return true
        }
    }
}
