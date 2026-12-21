import Foundation

/// Labels a scrubbed prompt, or an agent's last message: its kind, its
/// tone, and phrases of it, from `Of`'s lists. Nil when it can't, which
/// leaves the reading counted only. The app has none: a demo's script and
/// the evals give theirs.
public protocol PromptLabeler: Sendable {
    func label<Of: ReadingText>(_ text: String, as: Of.Type) async -> Reading<Of>.Labels?
}
