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
/// out or picks what wasn't offered costs nothing: theirs stands there.
public final class PageBrain: ReadingBrain, @unchecked Sendable {
    let model: any DecisionModel
    let rules: RulesDecision
    let log: @Sendable (String) -> Void

    public init(_ model: any DecisionModel, rules: RulesDecision, log: @escaping @Sendable (String) -> Void = { _ in }) {
        self.model = model
        self.rules = rules
        self.log = log
    }

    public var id: String { model.id }

    /// Kept back from the pass's deadline, for the rules' answers to count.
    static let spare: Duration = .milliseconds(200)

    struct Call: Brain {
        var id: String { model.id }
        let model: any DecisionModel
        let page: Page
        let rules: RulesDecision.Call
        let log: @Sendable (String) -> Void

        func answer(state: String, questions: [Question], deadline: Duration) async throws -> Answers {
            var out = try await rules.answer(state: state, questions: questions, deadline: deadline)
            do {
                let given = try await first(within: max(.zero, deadline - PageBrain.spare)) { left in
                    try await model.answer(page, questions, within: left)
                }
                for q in questions {
                    guard let a = given[q.key], q.options.contains(where: { $0.name == a.choice }) else {
                        log("\(id) has no answer to \(q.key) that was offered: the rules'")
                        continue
                    }
                    out[q.key] = a
                }
            } catch {
                log("\(id) didn't answer, so the rules did: \(error)")
            }
            return out
        }
    }

    public func reading(now: Event, log view: LogView) -> any Brain {
        let page = rules.pages.page(for: now, view)
        return Call(model: model, page: page, rules: rules.call(page), log: log)
    }

    /// With no event read, as a pass forced from outside is: the rules'.
    public func answer(state: String, questions: [Question], deadline: Duration) async throws -> Answers {
        try await rules.answer(state: state, questions: questions, deadline: deadline)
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
