import Foundation

/// Which Boop runs, Settings' one choice. Standard is everything in the
/// box: the rules, the recorded voice and what your own agent does on your
/// plan. Nothing in it calls a service that costs. Lively adds a
/// personality of your choice (`Temperament`) and full voice (`LiveLines`),
/// which a hosted service makes as Boop speaks, on your own key for now.
/// The mind's own lines are the one thing said out loud in either, wherever
/// a speech key is saved (`Runtime.mindAloud`): a sign alone is easy to miss.
/// Every feature that needs a paid service asks `Tier` and nothing else,
/// so there's one switch and no feature has its own.
public enum Tier: String, CaseIterable, Codable, Sendable {
    case standard, lively

    /// Its name in Settings.
    public var title: String { rawValue.capitalized }

    /// What it is, in one line, for Settings.
    public func about(_ name: String) -> String {
        switch self {
        case .standard: "\(name) runs on this Mac, with its own rules and its recorded voice. Free, and nothing to set up."
        case .lively: "\(name) takes the personality you pick, and says its lines out loud. "
            + "Each spoken line goes to ElevenLabs. Your code doesn't. For now, you bring your own key."
        }
    }
}

/// How Boop reacts when there's room for a choice. The pack's own
/// temperament is cheeky. The same choices, timing and limits apply to all.
public enum Temperament: String, Codable, CaseIterable, Sendable {
    case gentle, cheeky, grumpy, provocative

    public var title: String { rawValue.capitalized }

    public var detail: String {
        switch self {
        case .gentle: "Affectionate, quick to forgive and a little apologetic."
        case .cheeky: "Playful, fond of teasing and a little smug."
        case .grumpy: "Easily annoyed by interruptions, but softens with a stroke."
        case .provocative: "Blunt, sarcastic and quick with a comeback."
        }
    }

    private var leaning: String {
        switch self {
        case .gentle: "Lean calm or happy. Take a poke in good part, warm to kind words and offer comfort before teasing."
        case .cheeky: "" // Already in the pack.
        case .grumpy: "Lean cross sooner when interrupted, especially by repeated pokes or demands. Grumble, then soften at a kind word."
        case .provocative: "Lean cross at pestering and proud at a win. Give a dry, even rude comeback when teased. Aim it at the situation."
        }
    }

    /// The last section of SOUL.md is the pack's temperament and its
    /// examples. Keep the shared rules, replace that section in memory only.
    func personality(_ text: String) -> String {
        guard self != .cheeky, let heart = text.range(of: "\nAt heart ") else { return text }
        let shared = text[..<heart.lowerBound].replacingOccurrences(
            of: "Pokes wear on it: a cheeky grin, then miffed, then fed up.",
            with: "Pokes wear on it at its own pace.")
        return """
        \(shared)
        At heart \(CharacterPack.active.name) is \(rawValue). \(detail) It's on the person's side. Keep the language clean.
        Where it has a choice, follow these preferences.
        \(leaning)
        Stick to the offered choices and answer what the person meant. Keep facts, quiet requests and alerts clear.
        Drop the act when someone needs comfort. Never insult the person or ask more often.
        """
    }
}
