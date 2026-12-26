import Foundation

/// The first launch's walkthrough, in six steps: hello and a name, lively or
/// not, where Boop lives, the sidebar, what it does, and all set. Everything is on, so
/// Next is enough; each step says what's on and lets you turn it off. The
/// app shows it once: until it's finished, there's no menu-bar icon.
public enum Onboarding {
    public enum Act: String, CaseIterable, Codable, Sendable {
        case hello, manner, home, sidebar, helps, finale

        /// Its place, from 0.
        public var index: Int { Self.allCases.firstIndex(of: self)! }
        public var next: Act? { index + 1 < Self.allCases.count ? Self.allCases[index + 1] : nil }
        /// The act Back goes to, if any.
        public var back: Act? { index > 0 ? Self.allCases[index - 1] : nil }
        /// The acts after naming, which need Boop's memory and its runtime.
        public var afterNaming: Bool { self != .hello }
    }

    /// Where a launch starts: from the top when Boop hasn't been named; at
    /// the act saved in `settings.json` (`AppSettings.onboarding`) when one
    /// is, after a quit partway; and nowhere (nil, onboarding is done) when
    /// Boop is named and none is saved, which includes every Boop named
    /// before onboarding existed. Before the name nothing is kept, so a quit
    /// there starts again.
    public static func resume(isSetUp: Bool, saved: Act?) -> Act? {
        guard isSetUp else { return .hello }
        guard let saved, saved.afterNaming else { return nil }
        return saved
    }

    /// Where the walkthrough is, and the gadget it may be looking for. The
    /// window shows it; nothing here touches the board or the Mac.
    public struct Progress: Equatable, Sendable {
        /// The gadget for your desk, a board: looked for only once you ask.
        public enum Gadget: Equatable, Sendable {
            case none
            /// It was picked, and Next pressed: the runtime is looking.
            case looking
            /// The board was tapped while found: paired.
            case joined
        }

        public private(set) var act: Act
        public var gadget = Gadget.none

        public init(act: Act) { self.act = act }

        /// Moves to `act`. A look for the gadget doesn't go along.
        public mutating func move(to act: Act) {
            self.act = act
            if gadget == .looking { gadget = .none }
        }

        /// A tap on the board, its screen or its button: while looking and
        /// with a board found, it pairs it, and says so; else it's a poke.
        public mutating func tapped(boardFound: Bool) -> Bool {
            guard act == .home, gadget == .looking, boardFound else { return false }
            gadget = .joined
            return true
        }

        /// Whether it asks for a tap on the board now: that one pleases Boop.
        public var asksForTap: Bool { act == .home && gadget == .looking }
    }

    /// Saves where onboarding stands (`AppSettings.onboarding`), or that
    /// it's done (nil), straight into `stateDir`'s settings, whether the
    /// runtime runs or not (`AppSettings.update`), so a quit comes back to
    /// the act, and a finish stays finished.
    public static func save(_ act: Act?, stateDir: URL) throws {
        try AppSettings.update(in: stateDir) { $0.onboarding = act }
    }
}
