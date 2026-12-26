import Foundation
import MellowHarness

/// One thing Boop decides about a moment: the question a decision model
/// answers, the rule that answers it with no model, and the field of the
/// Moment the answer sets. Each is one small file here, and `Decisions.all`
/// lists them.
///
/// | To do this | Change this |
/// | --- | --- |
/// | Add a choice | Its line in the decision's file, and the rule, if the rule should pick it |
/// | Remove a choice | That line, and what in the rule names it |
/// | Add a decision | One new file, and its name in `Decisions.all` |
/// | Remove a decision | Its file, and its name there |
struct Decision: Sendable {
    /// The question's name, in the transcript, the evals and a demo's
    /// script. It never changes.
    let key: String
    /// The question where it's asked, with the choices on offer there, or
    /// nil where it isn't asked.
    let asks: @Sendable (Asking) -> Question?
    /// The rule's answer, one of the question's own choices.
    let rule: @Sendable (RulesDecision.Call, Question) -> Answer?
    /// Sets the answer's field of the Moment's thought: a decision reaches
    /// nothing else of it. One that isn't the Moment's (the mood) sets none.
    var fills: @Sendable (_ choice: String, inout Moment.Thought) -> Void = { _, _ in }
    /// What the rules answer besides, as how hard Boop asks; most add nothing.
    var adds: @Sendable (RulesDecision.Call, Question, Answer) -> Answers = { _, _, _ in [:] }

    // With another decision model in the rules' place (`PageBrain`):

    /// How sure it must be of its answer, 0 to 1. Less sure, the rule's stands.
    var floor = 0.0
    /// Where it isn't asked at all, and the rule's answer is the one: the
    /// rule knows, or the choices say what no such model may be told.
    var rulesOnly: @Sendable (Question, Page, RulesDecision.Call) -> Bool = { _, _, _ in false }

    /// Where a decision is asked.
    struct Asking {
        /// What makes the Moment: the pack, the signs, what may be asked.
        let react: MomentOutput
        /// The event the brain answers, nil at a pass forced from outside,
        /// and the one the decision is about (`MomentOutput.about`).
        let now: Event?, about: Event?
        let log: LogView

        var name: String { react.pack.name }
        /// Whether it's about your words to Boop.
        var talk: Bool { MomentOutput.isTalk(about) }
    }
}

/// Every decision, in the order the questions go out.
enum Decisions {
    static let all: [Decision] = [.mood, .face, .reply, .sign, .purpose, .length, .ask, .speak]
}

extension Array where Element == Decision {
    subscript(key: String) -> Decision? { first { $0.key == key } }

    /// The questions at one place.
    func questions(_ at: Decision.Asking) -> [Question] { compactMap { $0.asks(at) } }

    /// Sets each answered field of `thought`: `choices` by the question's key.
    func fill(_ thought: inout Moment.Thought, from choices: [String: String]) {
        for decision in self {
            if let choice = choices[decision.key] { decision.fills(choice, &thought) }
        }
    }
}

extension Answer {
    /// A rule's answer: it's sure of its pick.
    static func sure(_ choice: String) -> Answer { Answer(choice: choice, probabilities: [choice: 1]) }
}

extension Question {
    /// The rule's usual answer: the first of `wanted` that's on offer, else
    /// the question's first choice.
    func first(of wanted: [String?]) -> Answer? {
        let names = options.map(\.name)
        return (wanted.compactMap { $0 }.first(where: names.contains) ?? names.first).map(Answer.sure)
    }
}
