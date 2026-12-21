import Foundation

/// What says Boop's words, Settings' one choice. Everything else is the
/// same in both: the rules decide the face, the mood and when Boop speaks,
/// and the mind (`LiveMind`, your own agent tool, on your plan) writes the
/// words, asked the same question. Standard says them with the recorded
/// takes (`TakeLadder`), and nothing in it calls a service that costs.
/// Lively says them in a voice made as Boop speaks, by a hosted service,
/// on your own key for now, and adds full voice (`LiveLines`).
/// The one place that asks `Tier` is the speaker (`Runtime.liveSpeaker`),
/// so there's one switch and no feature has its own.
public enum Tier: String, CaseIterable, Codable, Sendable {
    case standard, lively

    /// Its name in Settings.
    public var title: String { rawValue.capitalized }

    /// What it is, in one line, for Settings.
    public func about(_ name: String) -> String {
        switch self {
        case .standard: "\(name) speaks in its recorded voice. Free, and nothing to set up."
        case .lively: "\(name) says its lines in a voice made as it speaks. "
            + "Each spoken line goes to ElevenLabs. Your code doesn't. For now, you bring your own key."
        }
    }
}

/// How Boop reacts when there's room for a choice: a soul's heart
/// (`Soul.temperament`). The pack's own temperament is cheeky. The same
/// choices, timing and limits apply to all.
public enum Temperament: String, Codable, CaseIterable, Sendable {
    case gentle, cheeky, grumpy, provocative
}
