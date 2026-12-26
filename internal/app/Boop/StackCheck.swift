import AppKit
import BoopKit

/// The stack in its real window, worked as a hand would (`Boop
/// --body-check`): with another app in front, a pointer along the bar
/// opens it, says who each is and moves nothing, a click goes to it, and a
/// drag lands it on the other side. No runtime: the agents are fixtures. It borrows the pointer for a
/// few seconds, and puts it back.
@MainActor
enum StackCheck {
    static func run() {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("boop-stack-check-\(getpid())")
        defer { try? FileManager.default.removeItem(at: home) }
        let model = Snapshots.model(.boop(home: home, hookPath: home.appendingPathComponent("agent-hook").path), status: nil)
        var windows = 0
        let stack = StackWindow(model: model, openSettings: {}, openWindow: { windows += 1 }), state = stack.state
        var status = Snapshots.status(sessions: [["claude", "boop-website", "work", "Login page"], ["codex", "api", "work", "Checkout"], ["claude", "notes", "idle", "Docs"]])
        // With no thread, a click can only go to Boop's own window.
        for i in status.sessions.indices { status.sessions[i].thread = nil }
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
        /// To the window under a hand there: the open bar's, or its own.
        func mouse(_ type: NSEvent.EventType, _ p: NSPoint, open: Bool = false) {
            let window = open ? stack.side?.panel ?? panel : panel
            let at = NSPoint(x: p.x - window.frame.minX, y: p.y - window.frame.minY)
            guard let event = NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                 windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                                                 pressure: type == .leftMouseUp ? 0 : 1) else { fail("stack: no event") }
            NSApp.sendEvent(event)
        }
        /// The pointer goes down the bar, point by point, and back up, as
        /// its own events: the names follow it with none missing, and the
        /// bar's window keeps still under it.
        guard let watcher = find(panel.contentView) else { fail("stack: nothing watches the pointer") }
        func over(_ y: CGFloat, _ type: NSEvent.EventType = .mouseMoved) {
            let at = watcher.convert(NSPoint(x: StackView.bar / 2, y: y), to: nil)
            guard let event = NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                 windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0) else { return }
            watcher.mouseMoved(with: event)
        }
        /// What's beside the bar is on the screen, large enough to read, and
        /// next to the bar, not over it.
        func readable(_ what: String) {
            guard let side = stack.side?.panel, side.isVisible else { fail("stack: \(what) isn't there") }
            let f = side.frame.insetBy(dx: StackBeside.margin, dy: StackBeside.margin)
            guard f.width > 40, f.height > 24, screen.frame.contains(f) else { fail("stack: \(what) can't be read at \(side.frame)") }
            let gap = state.left ? f.minX - (screen.frame.minX + StackView.bar) : screen.frame.maxX - StackView.bar - f.maxX
            guard (0...40).contains(gap) else { fail("stack: \(what) is \(gap) pt from the bar") }
        }
        /// The bar opened lies over the bar, place for place, and as wide as its names need.
        func opened(_ what: String) {
            guard let side = stack.side?.panel, side.isVisible, side.alphaValue > 0 else { fail("stack: \(what): it isn't open") }
            let f = side.frame, tall = StackView.barHeight(state.places)
            guard abs(f.width - StackView.openBar - StackBeside.margin) < 2, abs(f.height - tall - 2 * StackBeside.margin) < 2,
                  abs(f.midY - panel.frame.midY) < 2, state.left ? f.minX == screen.frame.minX : f.maxX == screen.frame.maxX else {
                fail("stack: \(what): open at \(f), over the bar's \(panel.frame)")
            }
        }
        let still = panel.frame, tall = StackView.barHeight(state.places)
        var names: [String] = []
        for y in Array(stride(from: 1, to: tall, by: 2)) + Array(stride(from: tall - 1, to: 0, by: -2)) {
            over(y)
            pause(0.008)
            guard let key = state.pointed, stack.side?.panel.isVisible == true else { fail("stack: no name at \(y) pt down the bar") }
            guard panel.frame == still else { fail("stack: its window went from \(still) to \(panel.frame) under the pointer") }
            if names.last != key {
                names.append(key)
                opened("pointing at \(key)")
            }
        }
        let shown = state.places.shown.map(\.key)
        guard names == shown + shown.reversed().dropFirst() else { fail("stack: down the bar and back the names were \(names)") }
        // Out past the edge and back is no blink; out for good, it goes.
        stack.point(nil)
        pause(0.05)
        over(tall / 2)
        pause(0.2)
        guard stack.side?.panel.isVisible == true else { fail("stack: the name went though the pointer came back") }
        stack.point(nil)
        wait("the name to go once the pointer has left") { stack.side?.panel.isVisible == false }

        // A click goes to the agent: or, with none to go to, to the window.
        // On the bar, and on a name in the open one.
        mouse(.leftMouseDown, place(1))
        pause(0.05)
        mouse(.leftMouseUp, place(1))
        wait("a click to go to its agent") { windows == 1 }
        over(tall / 2)
        pause(0.4)
        let name = NSPoint(x: place(1).x - 120, y: place(1).y)
        mouse(.leftMouseDown, name, open: true)
        pause(0.05)
        mouse(.leftMouseUp, name, open: true)
        wait("a click on a name to go to its agent") { windows == 2 }
        wait("the open bar to close after it") { stack.side?.panel.isVisible == false }

        // Dragged to the other side, it lands there and stays. A hand on the
        // bar has opened it, so the drag begins on the open one.
        pause(0.4)
        over(StackView.pad + 4)
        pause(0.4)
        let from = place(0), to = NSPoint(x: screen.frame.minX + 200, y: from.y - 120)
        mouse(.leftMouseDown, from, open: true)
        for step in 1...20 {
            let t = CGFloat(step) / 20, p = NSPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t)
            point(p)
            mouse(.leftMouseDragged, p, open: true)
            pause(0.02)
        }
        guard state.dragging, stack.side?.panel.alphaValue == 0 else { fail("stack: a drag doesn't move it") }
        mouse(.leftMouseUp, to, open: true)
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
        wait("the agent that asks to say so") { state.saying == status.sessions[1].key && state.places.shown.map(\.key) == shown }
        readable("what it asks")

        // One that finishes says so too, with nobody asking.
        status.sessions[1].status = .idle
        status.sessions[1].asks = nil
        status.sessions[1].request = nil
        status.sessions[1].finish = .init(.done, at: Date(), said: "All 24 tests passed")
        take()
        wait("the agent that finished to say so") { state.saying.map { key in state.places.shown.contains { $0.key == key && !$0.needsYou } } == true }
        pause(0.2)
        readable("what it finished")
        status.settings.stack.on = false
        take()
        guard !panel.isVisible else { fail("stack: switched off, it still shows") }
        print("stack: opens and reads, clicks, drags, lands, asks, finishes and goes, with another app in front")
    }

    private static func find(_ view: NSView?) -> PointedAt.Watcher? {
        view as? PointedAt.Watcher ?? view?.subviews.lazy.compactMap { find($0) }.first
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
