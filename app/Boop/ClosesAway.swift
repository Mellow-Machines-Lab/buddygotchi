import AppKit
import BoopKit
import Combine

/// Closes the popover once you turn to something else, on any display or
/// space (`LookedAway`). It asks as a click away does, so the popover's
/// delegate can still keep it open, while macOS asks you something.
@MainActor
final class ClosesAway {
    private let popover: NSPopover
    private var away = LookedAway()
    private var clicks: Any?
    private var watching: Set<AnyCancellable> = []

    init(_ popover: NSPopover) { self.popover = popover }

    /// Listens only while the popover is open.
    func watch(_ on: Bool) {
        if let clicks { NSEvent.removeMonitor(clicks) }
        clicks = nil
        watching = []
        guard on else { return }
        away = LookedAway()
        // Clicks in other apps only: one in the popover, or on the agents
        // down the side, never comes here.
        clicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.saw(.click(onMenuBar: Self.onMenuBar(NSEvent.mouseLocation))) }
        }
        let spaces = NSWorkspace.shared.notificationCenter
        spaces.publisher(for: NSWorkspace.didActivateApplicationNotification).receive(on: DispatchQueue.main).sink { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.saw(.app(ours: app == .current, regular: app.activationPolicy == .regular))
        }.store(in: &watching)
        spaces.publisher(for: NSWorkspace.activeSpaceDidChangeNotification).receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.saw(.space) }.store(in: &watching)
    }

    /// The icon's click is the end of the press that closed the popover.
    func closedByThisPress() -> Bool { away.closedByThisPress() }

    private func saw(_ sign: LookedAway.Sign) {
        guard popover.isShown, away.closes(sign) else { return }
        popover.performClose(nil)
    }

    private static func onMenuBar(_ point: NSPoint) -> Bool {
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(point, $0.frame, false) }) else { return false }
        return point.y >= screen.frame.maxY - max(NSStatusBar.system.thickness, screen.safeAreaInsets.top)
    }
}
