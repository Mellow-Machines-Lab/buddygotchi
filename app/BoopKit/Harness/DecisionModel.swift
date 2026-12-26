import Foundation
import MellowHarness

/// What decides: it reads one page and answers multiple-choice questions
/// about it. The rules are one (`RulesDecision`), and any other can take the
/// questions in their place (`PageBrain`): a hosted model or one of your own.
public protocol DecisionModel: Sendable {
    /// For logs: `rules`, `jev:jev-latest`.
    var id: String { get }
    /// An answer for each question it can answer, by the question's key.
    func answer(_ page: Page, _ questions: [Question], within: Duration) async throws -> Answers
}

/// A model that reads text, as a decision model: it gets the decision's
/// template, filled in, and nothing else.
public struct TextDecisionModel: DecisionModel {
    let model: any Brain
    public init(_ model: any Brain) { self.model = model }
    public var id: String { model.id }

    public func answer(_ page: Page, _ questions: [Question], within: Duration) async throws -> Answers {
        try await model.answer(state: page.text(for: .decision), questions: questions, deadline: within)
    }
}

/// Another decision model in the rules' place. The rules answer every
/// question too, at once, so a model that is late, fails, leaves a question
/// out, picks what wasn't offered or isn't sure enough (`Decision.floor`)
/// costs nothing: theirs stands there. What is the rules' alone
/// (`Decision.rulesOnly`) it's never asked.
public final class PageBrain: ReadingBrain, @unchecked Sendable {
    let model: any DecisionModel
    let rules: RulesDecision
    let log: @Sendable (String) -> Void
    let rest: Rest

    public init(_ model: any DecisionModel, rules: RulesDecision, now: @escaping @Sendable () -> ContinuousClock.Instant = { .now },
                log: @escaping @Sendable (String) -> Void = { _ in }) {
        self.model = model
        self.rules = rules
        self.log = log
        rest = Rest(now: now)
    }

    public var id: String { model.id }

    /// Kept back from the pass's deadline, for the rules' answers to count:
    /// on a busy Mac a timer wakes 100 ms late and more, and a pass that
    /// ends late is dropped whole.
    static let spare: Duration = .milliseconds(300)

    struct Call: Brain {
        let model: any DecisionModel
        let page: Page
        let rules: RulesDecision.Call
        let rest: Rest
        let log: @Sendable (String) -> Void
        let took = Took()
        /// The pass's deadline runs from about here, as its event is read.
        let begun = ContinuousClock.now

        /// Whose answers these are, once they're in: `rules`, or
        /// `rules+jev:jev-1.16.0:mood,react.face`, with what the model decided.
        var id: String {
            let keys = took.keys
            return keys.isEmpty ? rules.id : "\(rules.id)+\(model.id):\(keys.joined(separator: ","))"
        }

        func answer(state: String, questions: [Question], deadline: Duration) async throws -> Answers {
            var out = try await rules.answer(state: state, questions: questions, deadline: deadline)
            let asked = questions.filter { q in rules.decisions[q.key].map { !$0.rulesOnly(q, page, rules) } ?? false }
            guard !asked.isEmpty, !rest.resting else { return out }
            do {
                let given = try await first(within: max(.zero, begun + deadline - PageBrain.spare - .now)) { left in
                    try await model.answer(page, asked, within: left)
                }
                rest.answered()
                var keys: [String] = []
                for q in asked {
                    guard let decision = rules.decisions[q.key], let a = given[q.key], q.options.contains(where: { $0.name == a.choice }) else {
                        log("\(model.id) has no answer to \(q.key) that was offered: the rules'")
                        continue
                    }
                    guard a.p >= decision.floor else { continue }
                    // What the rules added is about their own pick.
                    if let own = out[q.key], own.choice != a.choice {
                        for key in decision.adds(rules, q, own).keys { out[key] = nil }
                    }
                    out[q.key] = a
                    keys.append(q.key)
                }
                took.keys = keys
            } catch {
                rest.failed(error)
                log("\(model.id) didn't answer, so the rules did: \(error)" + (rest.resting ? ". It isn't asked for \(Rest.length.components.seconds / 60) min" : ""))
            }
            return out
        }
    }

    public func reading(now: Event, log view: LogView) -> any Brain {
        let page = rules.pages.page(for: now, view)
        return Call(model: model, page: page, rules: rules.call(page), rest: rest, log: log)
    }

    /// With no event read, as a pass forced from outside is: the rules'.
    public func answer(state: String, questions: [Question], deadline: Duration) async throws -> Answers {
        try await rules.answer(state: state, questions: questions, deadline: deadline)
    }

    /// The questions the model decided in one pass.
    final class Took: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [String] = []
        var keys: [String] {
            get { lock.withLock { all } }
            set { lock.withLock { all = newValue } }
        }
    }

    /// A model that is down isn't asked for a while, so Boop doesn't wait for
    /// it at every moment: after three failures in a row, or one that says it
    /// won't answer (a wrong key, no credit). Then it's tried once again.
    final class Rest: @unchecked Sendable {
        static let length: Duration = .seconds(300), most = 3
        private let lock = NSLock()
        private let now: @Sendable () -> ContinuousClock.Instant
        private var failures = 0, until: ContinuousClock.Instant?

        init(now: @escaping @Sendable () -> ContinuousClock.Instant) { self.now = now }

        var resting: Bool { lock.withLock { until.map { now() < $0 } ?? false } }
        func answered() { lock.withLock { (failures, until) = (0, nil) } }
        func failed(_ error: any Error) {
            let refused = [401, 402, 403].contains((error as? BrainError)?.status)
            lock.withLock {
                failures = refused ? Self.most : failures + 1
                if failures >= Self.most { until = now() + Self.length }
            }
        }
    }
}

/// What `work` returns, or `Late` once `limit` is over, even for work that
/// doesn't stop when it's cancelled.
func first<T: Sendable>(within limit: Duration, _ work: @escaping @Sendable (Duration) async throws -> T) async throws -> T {
    let (results, feed) = AsyncThrowingStream<T, any Error>.makeStream()
    let running = Task {
        do {
            feed.yield(try await work(limit))
            feed.finish()
        } catch { feed.finish(throwing: error) }
    }
    let timer = Task {
        try await Task.sleep(for: limit)
        feed.finish(throwing: Late())
    }
    defer {
        running.cancel()
        timer.cancel()
    }
    for try await result in results { return result }
    throw Late()
}

struct Late: Error, CustomStringConvertible { var description: String { "it was late" } }
