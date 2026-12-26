import AppKit
import BoopKit

/// Where Boop's body is on the screen while it shows, for Boop to follow
/// your pointer from (`Runtime.Options.onScreen`): set as its window shows
/// it, read on the runtime's own queue. Every body on the screen says where
/// it is through this: the simulator (`BoardWindow`), and the Mac's own in
/// the app's window (`SlimeFeed`).
final class BodyPlace: @unchecked Sendable {
    private let lock = NSLock()
    private var anchor: Anchor?

    var now: Anchor? { lock.withLock { anchor } }

    /// It's at `rect` in `window`: its middle, in the display coordinates
    /// the pointer is read in (`Anchor`).
    @MainActor func set(_ rect: NSRect, in window: NSWindow?) {
        guard let window, window.isVisible, let main = NSScreen.screens.first,
              let id = (window.screen ?? main).deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return clear() }
        let on = window.convertToScreen(rect)
        let anchor = Anchor(x: on.midX, y: main.frame.maxY - on.midY, display: AlongReader.rect(CGDisplayBounds(id)), onScreen: true)
        lock.withLock { self.anchor = anchor }
    }

    /// Nowhere: it's put away, or Boop's body is elsewhere.
    func clear() { lock.withLock { anchor = nil } }
}
