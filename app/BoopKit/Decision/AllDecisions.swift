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
    /// Sets the answer's field of the Moment. A decision that isn't the
    /// Moment's (the mood) sets none.
    let fills: @Sendable (_ choice: String, inout Moment) -> Void

    init(key: String, asks: @escaping @Sendable (Asking) -> Question?, rule: @escaping @Sendable (RulesDecision.Call, Question) -> Answer?,
         fills: @escaping @Sendable (_ choice: String, inout Moment) -> Void = { _, _ in }) {
        self.key = key
        self.asks = asks
        self.rule = rule
        self.fills = fills
    }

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

    /// Sets each answered field of `moment`: `choices` by the question's key.
    func fill(_ moment: inout Moment, from choices: [String: String]) {
        for decision in self {
            if let choice = choices[decision.key] { decision.fills(choice, &moment) }
        }
    }
}

extension Answer {
    /// A rule's answer: it's sure of its pick.
    static func sure(_ choice: String) -> Answer { Answer(choice: choice, probabilities: [choice: 1]) }
}
