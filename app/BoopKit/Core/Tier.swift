import Foundation

/// The big switch: Standard, or Lively. Standard is whole with nothing to
/// set up: the rules decide the face, the mood and when Boop speaks, in
/// the pack's own soul, with its recorded words, and nothing in it calls
/// your agent tool or a service that costs. Lively has a writer (`LineWriter`,
/// your own agent tool, on your plan) that writes the words, in the soul
/// you pick (`Soul`), whose heart leans the rules. It says them with the
/// recorded takes (`NearestRecording`), or, with your own speech key, in a voice
/// made as Boop speaks (`LiveSpeaker`).
/// There's no switch to keep beside the tool: a tool to think with is
/// Lively, and none is Standard (`AppSettings.tier`), so Lively can't be
/// on without one.
public enum Tier: String, CaseIterable, Codable, Sendable {
    case standard, lively

    /// Its name in Settings.
    public var title: String { rawValue.capitalized }
}

/// How Boop reacts when there's room for a choice: a soul's heart
/// (`Soul.temperament`). The pack's own temperament is cheeky. The same
/// choices, timing and limits apply to all.
public enum Temperament: String, Codable, CaseIterable, Sendable {
    case gentle, cheeky, grumpy, provocative
}
