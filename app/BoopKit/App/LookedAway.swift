import Foundation

/// What closes Boop's window when you turn to something else. macOS closes
/// it itself for most clicks, but not for every one on another display or
/// space, so the app listens too (`ClosesAway`).
public struct LookedAway: Sendable {
    public enum Sign: Equatable, Sendable {
        /// A click in another app, on any display.
        case click(onMenuBar: Bool)
        /// Another app came to the front. Only a `regular` one, with a Dock
        /// icon, is you leaving: what macOS asks with comes forward too.
        case app(ours: Bool, regular: Bool)
        /// Another space, or a full-screen app.
        case space
    }

    /// How long a press on the menu bar icon may last and still be one press.
    static let press: TimeInterval = 1
    private var pressedMenuBar: Date?

    public init() {}

    /// Whether `sign` closes the window.
    public mutating func closes(_ sign: Sign, at now: Date = Date()) -> Bool {
        switch sign {
        case .click(let onMenuBar):
            pressedMenuBar = onMenuBar ? now : nil
            return true
        case .app(let ours, let regular): return !ours && regular
        case .space: return true
        }
    }

    /// The press on Boop's icon that closed the window comes to the icon
    /// too, as it's let go. It mustn't open the window again.
    public mutating func closedByThisPress(at now: Date = Date()) -> Bool {
        defer { pressedMenuBar = nil }
        return pressedMenuBar.map { now.timeIntervalSince($0) < Self.press } ?? false
    }
}
