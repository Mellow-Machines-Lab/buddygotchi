import AppKit
import BoopKit

/// The stack in its real window, worked as a hand would (`Boop
/// --body-check`): with another app in front, a pointer over a place says
/// who it is, a click opens its card, and a drag lands it on the other
/// side. No runtime: the agents are fixtures. It borrows the pointer for a
/// few seconds, and puts it back.
@MainActor
enum StackCheck {
    static func run() {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("boop-stack-check-\(getpid())")
        defer { try? FileManager.default.removeItem(at: home) }
        let model = Snapshots.model(.boop(home: home, hookPath: home.appendingPathComponent("agent-hook").path), status: nil)
        let stack = StackWindow(model: model, openSettings: {}), state = stack.state
        var status = Snapshots.status(sessions: [["claude", "boop-website", "work", "Login page"], ["codex", "api", "work", "Checkout"], ["claude", "notes", "idle", "Docs"]])
        func take() {
            model.take(status)
            stack.update()
        }
        guard let screen = NSScreen.screens.first else { fail("stack: no screen") }
        let was = NSEvent.mouseLocation
        func point(_ p: NSPoint) { CGWarpMouseCursorPosition(CGPoint(x: p.x, y: screen.frame.maxY - p.y)) }
        defer { point(was) }

        // With no agent awake there's no stack.
        point(NSPoint(x: screen.frame.midX, y: screen.frame.midY))
        let agents = status.sessions
        status.sessions = [agents[2]]
        take()
        guard stack.panel?.isVisible != true else { fail("stack: it shows with every agent at rest") }
        status.sessions = agents
        take()
        guard let panel = stack.panel, panel.isVisible else { return print("stack: a full-screen app is in front, so it's away: not checked") }
        pause(0.5)
        guard panel.frame.maxX == screen.frame.maxX else { fail("stack: at \(panel.frame), not at the right edge") }
        guard !panel.isKeyWindow else { fail("stack: it took the keyboard") }

        /// The middle of a place, from the top.
        func place(_ i: Int) -> NSPoint {
            NSPoint(x: state.left ? screen.frame.minX + StackView.bar / 2 : screen.frame.maxX - StackView.bar / 2,
                    y: panel.frame.midY + StackView.barHeight(state.places) / 2 - StackView.middle(of: i, in: state.places))
        }
        func mouse(_ type: NSEvent.EventType, _ p: NSPoint) {
            let at = NSPoint(x: p.x - panel.frame.minX, y: p.y - panel.frame.minY)
            guard let event = NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                 windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                                                 pressure: type == .leftMouseUp ? 0 : 1) else { fail("stack: no event") }
            NSApp.sendEvent(event)
        }
        point(place(1))
        wait("the place pointed at to say who it is") { state.pointed == state.places.shown[1].key }
        guard panel.frame.maxX == screen.frame.maxX, panel.frame.width > 300 else { fail("stack: no room for a label: \(panel.frame)") }
        mouse(.leftMouseDown, place(1))
        pause(0.05)
        mouse(.leftMouseUp, place(1))
        wait("a click to open its card") { state.open == .card(state.places.shown[1].key) }
        pause(0.5)
        mouse(.leftMouseDown, place(1))
        pause(0.05)
        mouse(.leftMouseUp, place(1))
        wait("a second click to close it") { state.open == nil }

        // Dragged to the other side, it lands there and stays.
        pause(0.4)
        let from = place(0), to = NSPoint(x: screen.frame.minX + 200, y: from.y - 120)
        mouse(.leftMouseDown, from)
        for step in 1...20 {
            let t = CGFloat(step) / 20, p = NSPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t)
            point(p)
            mouse(.leftMouseDragged, p)
            pause(0.02)
        }
        guard state.dragging else { fail("stack: a drag doesn't move it") }
        mouse(.leftMouseUp, to)
        wait("it to land on the left") { !state.dragging && state.left && panel.frame.minX == screen.frame.minX }
        point(NSPoint(x: screen.frame.midX, y: screen.frame.midY))
        pause(0.6)
        guard model.latest?.settings.stack.left == true, abs(panel.frame.midY - (from.y - 120 - (from.y - panel.frame.midY))) < 400 else { fail("stack: it isn't kept on the left") }

        // One that asks says so by itself.
        status = model.latest ?? status
        status.sessions[1].status = .waiting
        status.sessions[1].asks = .approve
        status.sessions[1].request = 1
        take()
        wait("the agent that asks to say so") { state.saying == state.places.shown[0].key && state.places.shown[0].needsYou }
        status.settings.stack.on = false
        take()
        guard !panel.isVisible else { fail("stack: switched off, it still shows") }
        print("stack: points, clicks, drags, lands, asks and goes, with another app in front")
    }

    private static func wait(_ what: String, until done: () -> Bool) {
        let deadline = Date().addingTimeInterval(3)
        while !done() {
            guard Date() < deadline else { fail("stack: waited 3 s for \(what)") }
            pause(0.02)
        }
    }

    private static func pause(_ seconds: Double) {
        let until = Date().addingTimeInterval(seconds)
        while let event = NSApp.nextEvent(matching: .any, until: until, inMode: .default, dequeue: true) { NSApp.sendEvent(event) }
    }
}
