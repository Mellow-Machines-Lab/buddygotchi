import Foundation

/// Which Boop runs, Settings' one choice. Standard is everything in the
/// box: the rules, the recorded voice and what your own agent does on your
/// plan. Nothing in it calls a service that costs. Lively adds what a hosted
/// service does as it happens: Jev in the rules' seats (`SeatedBrain`) and
/// full voice (`LiveLines`), each on your own key for now. Every feature that needs a paid service asks
/// `Tier` and nothing else, so there's one switch and no feature has its own.
public enum Tier: String, CaseIterable, Codable, Sendable {
    case standard, lively

    /// Its name in Settings.
    public var title: String { rawValue.capitalized }

    /// What it is, in one line, for Settings.
    public func about(_ name: String) -> String {
        switch self {
        case .standard: "\(name) runs on this Mac, with its own rules and its recorded voice. Free, and nothing to set up."
        case .lively: "\(name) also thinks with Jev, a small hosted model, and says lines written for you out loud. "
            + "What \(name) notices goes to TypeSafe, and each spoken line goes to ElevenLabs. Your code goes to neither. For now, you bring your own keys."
        }
    }
}
