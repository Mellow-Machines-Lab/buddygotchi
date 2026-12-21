import AppKit
import BoopKit
import LinkKit
import MellowHarness

/// `Boop --body-check`: Boop's body on the screen (app/Boop/BoardWindow.swift),
/// worked as a hand would and checked end to end, then exits
/// (VERIFICATION.md L0). The real window with the real page in it, the
/// simulator's board, and this in the app's place on its USB: each click
/// goes to the window as a click does, and what the board made of it comes
/// back as the line it says. No runtime, no Bluetooth, and no sound: the
/// board is told the volume is 0.
///
/// It shows the window for the half minute it takes, where the body was
/// last left by this check, and keeps that place apart from the app's own.
@MainActor
enum BodyCheck {
    static func run() -> Never {
        guard BoardWindow.folder != nil else {
            fail("body: this build has no body on the screen; it needs Emscripten (app/tools/simulator.sh)")
        }
        setlinebuf(stdout)  // each step as it passes, a failure after them
        _ = NSApplication.shared
        // As the app is: no Dock icon, and its window really on the screen.
        NSApp.setActivationPolicy(.accessory)
        NSApp.finishLaunching()
        BoardWindow.keeps = "BoopBodyCheck"
        BoardWindow.shared.log = { print("body: \($0)") }
        for key in [BoardWindow.timesKey, "NSWindow Frame \(BoardWindow.keeps)"] {
            UserDefaults.standard.removeObject(forKey: key)
        }
        let board = Board()
        board.plugIn()
        board.says("hello") { $0["t"] as? String == "hello" && $0["fw"] != nil }
        greeted(board)
        let front = BoardWindow.shared
        front.updateMode(.standard, LivelyStatus())
        guard board.window.contentView?.accessibilityLabel() == "Standard" else { fail("body: missing Standard mode") }
        front.updateMode(.lively, LivelyStatus())
        guard board.window.contentView?.accessibilityLabel() == "\(Tier.lively.title) · Unverified" else { fail("body: missing Lively mode") }
        front.setPermissionPrompt(true)
        front.show()
        guard !front.isShown else { fail("body: board covered the permission request") }
        front.setPermissionPrompt(false)
        guard front.isShown else { fail("body: board stayed hidden after the request") }
        print("body: mode label and access prompt visibility")
        shape(board)
        desks(board)
        hand(board)
        carried(board)
        turnedOver(board)
        putAway(board)
        print("body: ok")
        exit(0)
    }

    /// What the board has said, and whether it's plugged in, as its link tells it.
    final class Ear: @unchecked Sendable {
        private let lock = NSLock()
        private var lines: [[String: Any]] = []
        private var on = false
        private var greeting: String?

        func heard(_ line: String) {
            guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { return }
            lock.withLock {
                lines.append(object)
                if object["t"] as? String == "hello" { greeting = line }
            }
        }
        /// Its last hello, as the app's link reads one.
        var hello: Hello? {
            guard let line = lock.withLock({ greeting }), case .hello(let hello) = Wire.decode(line) else { return nil }
            return hello
        }
        func plugged(_ on: Bool) { lock.withLock { self.on = on } }
        var up: Bool { lock.withLock { on } }
        func forget() { lock.withLock { lines = [] } }
        func any(_ fits: ([String: Any]) -> Bool) -> Bool { lock.withLock { lines.contains(where: fits) } }
        /// The last line of a kind it said.
        func last(_ kind: String) -> [String: Any]? { lock.withLock { lines.last { $0["t"] as? String == kind } } }
        /// What it said, for a check that failed.
        var said: String {
            let lines = lock.withLock { self.lines }
            return lines.isEmpty ? "nothing" : lines.map { line in
                ["t", "kind", "did"].compactMap { line[$0] as? String }.joined(separator: " ")
            }.joined(separator: ", ")
        }
    }

    /// The board in the window, and the app's end of its USB.
    @MainActor
    final class Board {
        let link = BoardLink()
        private let ear = Ear()
        private var clicks = 0
        /// Where the mouse is pressed, while it is.
        private var at = NSPoint.zero

        var window: NSWindow {
            guard let window = BoardWindow.shared.window else { fail("body: no window") }
            return window
        }
        var shape: BodyShape {
            guard let shape = BoardWindow.shared.shape else { fail("body: no window") }
            return shape
        }

        /// Chooses the simulator, as the app does, and waits for its board to power on.
        func plugIn() {
            link.start(onLine: { [ear] in ear.heard($0) }, onConnection: { [ear] in ear.plugged($0) })
            wait("the board to power on", 20) { ear.up }
            // Quiet, idle, with the app there: the looks only.
            link.send(#"{"t":"hello"}"#)
            alive()
        }

        /// The app is still there, as its `state` says every few seconds.
        func alive() { link.send(#"{"t":"state","base":"idle","mood":"calm","busy":0,"vol":0}"#) }

        var connected: Bool { ear.up }
        var pickedOrTapped: Bool { ear.any { ["drawer", "tap"].contains($0["kind"] as? String ?? "") } }
        var hello: Hello? { ear.hello }

        /// Runs the app's loop until `done`, or fails, with what the board said meanwhile.
        func wait(_ what: String, _ seconds: Double, until done: () -> Bool) {
            let deadline = Date().addingTimeInterval(seconds)
            while !done() {
                guard Date() < deadline else { fail("body: waited \(seconds) s for \(what); it said: \(ear.said)") }
                pause(0.01)
            }
        }

        /// The app's own loop for a while: its events, as `NSApplication.run` takes them.
        func pause(_ seconds: Double) {
            let until = Date().addingTimeInterval(seconds)
            while let event = NSApp.nextEvent(matching: .any, until: until, inMode: .default, dequeue: true) { NSApp.sendEvent(event) }
        }

        /// Forgets what the board has said, before the next thing is done to it.
        func listen() { ear.forget() }

        /// Waits for the board to say a line that fits.
        func says(_ what: String, within seconds: Double = 5, _ fits: ([String: Any]) -> Bool) {
            wait("the board to say \(what)", seconds) { ear.any(fits) }
            print("body: \(what)")
        }

        /// Waits for a gesture's event.
        func did(_ what: String, within seconds: Double = 5) {
            says(what, within: seconds) { $0["t"] as? String == "ev" && $0["did"] as? String == what }
        }

        /// The board hasn't said a gesture since it was last listened to.
        func didnt(_ what: String) {
            if ear.any({ $0["t"] as? String == "ev" && $0["did"] as? String == what }) { fail("body: the board said \(what)") }
        }

        /// The board's loop keeps a board's pace: it answers the app as
        /// soon as it's asked, five times over, and says it draws 24
        /// frames a second or more (its own count, `dbg.ping`'s). A hidden
        /// page's own timers run once a second, and a board on them would
        /// be as slow (`Board.awake` in the page's script).
        func keepsPace(_ when: String) {
            var slowest = 0.0, fps = 0
            for _ in 0..<5 {
                listen()
                let asked = Date()
                link.send(#"{"t":"dbg.ping"}"#)
                wait("the board to answer", 3) { ear.any { $0["t"] as? String == "dbg.ping" } }
                slowest = max(slowest, Date().timeIntervalSince(asked))
                fps = ear.last("dbg.ping")?["fps"] as? Int ?? 0
                pause(0.3)
            }
            guard slowest < 0.25 else { fail("body: \(when), the board took \(Int(slowest * 1000)) ms to answer: its loop has slowed") }
            guard fps >= 24 else { fail("body: \(when), the board draws \(fps) frames a second") }
            print("body: it keeps its pace \(when): \(fps) frames a second, \(Int(slowest * 1000)) ms at most to answer")
        }

        /// A mouse event at a place on the displays (AppKit's, y up), sent
        /// to the window as the app's loop would send it.
        func mouse(_ type: NSEvent.EventType, at p: NSPoint, clicks count: Int = 1) {
            clicks += 1
            let at = NSPoint(x: p.x - window.frame.minX, y: p.y - window.frame.minY)
            guard let event = NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                 windowNumber: window.windowNumber, context: nil, eventNumber: clicks,
                                                 clickCount: count, pressure: type == .leftMouseUp ? 0 : 1) else { fail("body: no event") }
            window.sendEvent(event)
        }

        /// A place on the displays for one in the window's own shape.
        func onDisplays(_ x: Double, _ y: Double) -> NSPoint { NSPoint(x: window.frame.minX + x, y: window.frame.minY + y) }

        /// The middle of the case's left edge, where a hand takes it.
        var edge: NSPoint { onDisplays(shape.body.x + 3, shape.body.height / 2) }

        /// A click: down, a moment, up.
        func click(_ p: NSPoint, held: Double = 0.06, clicks count: Int = 1) {
            mouse(.leftMouseDown, at: p, clicks: count)
            pause(held)
            mouse(.leftMouseUp, at: p, clicks: count)
        }

        /// The mouse pressed at a place, dragged from where it is to another
        /// in steps of 20 ms, and let go there.
        func press(_ p: NSPoint) {
            mouse(.leftMouseDown, at: p)
            at = p
        }

        func drag(to p: NSPoint, steps: Int = 5) {
            let from = at
            for step in 1...steps {
                pause(0.02)
                let t = Double(step) / Double(steps)
                mouse(.leftMouseDragged, at: NSPoint(x: from.x + (p.x - from.x) * t, y: from.y + (p.y - from.y) * t))
            }
            at = p
        }

        func release() { mouse(.leftMouseUp, at: at) }
    }

    /// Its hello is a board's at the app's own version: the app's character
    /// pack and voice, every ask a board knows, and a boot of its own, so
    /// the app has nothing to say is wrong with it. Unlike a board it names
    /// none (`board`), so there's none to write firmware to.
    static func greeted(_ board: Board) {
        guard let hello = board.hello else { fail("body: its hello isn't one the app reads") }
        let info = DeviceInfo(hello)
        guard info.pack != nil, info.hasThePack else { fail("body: its character pack is \(info.pack ?? "none"), the app's \(DeviceInfo.appPack)") }
        guard let voice = info.voice, voice != "none", info.hasTheVoice else {
            fail("body: its voice is \(info.voice ?? "none"), the app's \(Take.voiceVersion)")
        }
        guard info.invites, info.newAsks else { fail("body: it doesn't say it knows a board's asks") }
        guard hello.kit == Wire.kit, hello.boot != nil else { fail("body: it says kit \(hello.kit ?? 0) and boot \(hello.boot ?? "none")") }
        guard info.board == nil else { fail("body: it says it's the board \(info.board ?? "")") }
        print("body: the app's pack and voice, a board's asks, a boot of its own, no board to write")
    }

    /// Each size is the shape's, the panel in it, and the board's own size is a board's.
    static func shape(_ board: Board) {
        let menu = BoardWindow.shared.menu()
        guard let sizes = menu.item(withTitle: "Size")?.submenu, sizes.items.count == BodyShape.sizes.count else { fail("body: no sizes to choose") }
        var widths: [Double] = []
        for (index, size) in BodyShape.sizes.enumerated().reversed() {
            let item = sizes.items[index]
            guard item.title == size.name, let action = item.action, NSApp.sendAction(action, to: item.target, from: item) else {
                fail("body: can't choose \(size.name)")
            }
            board.pause(0.1)
            let shape = board.shape, frame = board.window.frame
            guard frame.width == shape.width, frame.height == shape.height else { fail("body: at \(size.name) the window is \(frame.size), not its shape") }
            let center = NSPoint(x: shape.screen.x + shape.screen.width * 77 / BodyShape.panel.width,
                                 y: shape.screen.y + shape.screen.height * (1 - 53 / BodyShape.panel.height))
            guard shape.part(atX: center.x, y: center.y) == .screen else { fail("body: mode icon outside screen") }
            let icon = board.onDisplays(center.x, center.y)
            func expanded() -> Bool { board.window.contentView?.isAccessibilityExpanded() == true }
            board.listen()
            board.click(icon)
            board.wait("mode details to open", 2) { expanded() }
            board.click(icon, clicks: 2)
            board.wait("mode details to close", 2) { !expanded() }
            if index == 0 {
                board.click(icon)
                board.wait("mode details to reopen", 2) { expanded() }
                board.wait("mode to collapse automatically", 4) { !expanded() }
                print("body: mode icon expands and collapses at three sizes")
            }
            guard !board.pickedOrTapped else { fail("body: mode icon triggered a board touch") }
            widths.append(shape.screen.width)
        }
        // Largest, larger, the board's own: 2, 1.5 and 1 times it.
        guard widths[0] > widths[1], widths[1] > widths[2], abs(widths[0] / widths[2] - 2) < 0.02 else { fail("body: the sizes are \(widths)") }
        // A board's panel is 40.5 mm wide: so is this one, on a screen that says how big it is.
        if let screen = board.window.screen, let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
           CGDisplayScreenSize(id).width > 0 {
            let mm = widths[2] * CGDisplayScreenSize(id).width / screen.frame.width
            guard (2.5...8).contains(screen.frame.width / CGDisplayScreenSize(id).width) ? abs(mm - BodyShape.panelMM) < 0.5 : true else {
                fail("body: the panel is \(mm) mm wide, not \(BodyShape.panelMM)")
            }
            print("body: the panel is \(String(format: "%.1f", mm)) mm wide, a board's")
        }
        guard let place = BoardWindow.place.now, place.onScreen else { fail("body: it doesn't say where it is") }
        print("body: three sizes; it is at \(Int(place.x)), \(Int(place.y)) on its display")
    }

    /// The menu stays small. Exercise the same renderer using isolated fixtures.
    static func desks(_ board: Board) {
        let window = BoardWindow.shared
        let previous = window.log
        var frames: [String] = []
        window.log = { frames.append($0); previous($0) }
        defer { window.log = previous }
        let menu = window.menu()
        guard menu.items.filter({ !$0.isSeparatorItem }).map(\.title) ==
            ["Turn face down", "Settings…", "Size", "Put \(window.name()) away"] else {
            fail("body: unexpected contextual actions")
        }
        let savedSettings = window.openSettings
        var opened = false
        window.openSettings = { opened = true }
        guard let settings = menu.item(withTitle: "Settings…"), let action = settings.action,
              NSApp.sendAction(action, to: settings.target, from: settings), opened else {
            fail("body: Settings is unreachable")
        }
        window.openSettings = savedSettings
        print("body: simplified menu opens Settings")
        func choose(_ count: Int) { window.showTestDesks(count) }
        board.listen()
        choose(9)
        board.wait("nine desks", 5) { frames.contains { $0.contains("desks preview total=9") } }
        // The board reports a completed one-second interval. Wait for
        // both requests so the sample covers nine moving desks instead
        // of the initial page load, image decoding and three resizes.
        board.wait("two requests on nine desks", 4) {
            frames.contains { $0.contains("desks preview total=9 ") && $0.contains("waiting=2 ") }
        }
        board.keepsPace("with nine desks")
        board.wait("two knocks and two completions", 6) {
            frames.contains { $0.contains("waiting=2 done=2 failed=1") }
        }
        board.wait("two tea breaks", 5) {
            frames.contains { $0.contains("desks preview total=9") && $0.contains("tea=2") }
        }
        let panel = board.shape.screen
        board.click(board.onDisplays(panel.x + panel.width / 2, panel.y + panel.height * 0.12))
        choose(5)
        board.wait("five desks", 4) { frames.contains { $0.contains("desks preview total=5") } }
        func point(_ x: Double, _ y: Double) -> NSPoint {
            board.onDisplays(panel.x + panel.width * x / BodyShape.panel.width,
                             panel.y + panel.height * (1 - y / BodyShape.panel.height))
        }
        func doubleClick(_ place: NSPoint) {
            board.click(place)
            board.pause(0.05)
            board.click(place, clicks: 2)
        }
        // The large body takes a poke. The little ones only change the selection.
        board.wait("a featured desk", 3) { frames.contains { $0.contains("center=-1 ") && $0.contains("total=5 ") } }
        doubleClick(point(251, 154))
        board.pause(0.12)
        guard !frames.contains(where: { $0.contains("focus=") }) else { fail("body: poking changed the view") }
        board.wait("the first request in the center", 5) {
            frames.contains { $0.contains("desks preview total=5 ") && $0.contains("waiting=2 ") && $0.contains("center=-2 ") }
        }
        board.pause(0.3)
        // Waiting desks move to the left of the row in request order.
        board.click(point(161, 349))
        board.wait("the other waiting desk", 2) {
            frames.contains { $0.contains("total=5 ") && $0.contains("center=-4 ") }
        }
        frames.removeAll()
        doubleClick(point(251, 164))
        board.pause(0.12)
        guard !frames.contains(where: { $0.contains("focus=") }) else { fail("body: poking pinned a desk") }
        board.click(point(251, 22))
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            board.alive()
            choose(-1)
            board.wait("four desks in the Auto preview", 4) {
                frames.contains { $0.contains("desks preview total=4 ") }
            }
            board.wait("a completion close-up", 5) {
                frames.contains { $0.contains("desks preview total=4 ") && $0.contains("spot=done") }
            }
            board.wait("a permission close-up", 7) {
                frames.contains { $0.contains("desks preview total=4 ") && $0.contains("spot=approve") }
            }
            print("body: automatic close-ups followed the finish and permission request")
            choose(-2)
            board.wait("the same approval to come back", 14) {
                frames.contains { $0.contains("desks preview total=4 ") && $0.contains("spot=check-in") }
            }
            print("body: the unanswered request returned without pinning Focus")
        }
        choose(1)
        board.wait("solo tea break", 9) {
            frames.contains { $0.contains("desks preview total=1 ") && $0.contains("tea=1") }
        }
        board.click(board.onDisplays(panel.x + panel.width / 2, panel.y + panel.height / 2))
        board.click(board.onDisplays(panel.x + panel.width / 2, panel.y + panel.height * 0.94))
        board.pause(0.2)
        guard !board.pickedOrTapped else {
            fail("body: a preview click reached the board")
        }
        board.alive()
        print("body: previews stayed local")
        // Use two isolated session rows to exercise the WebKit → Mac path
        // too. No real agent, runtime or thread opener is attached here.
        board.click(point(248, 22)) // exit the preview
        let core = Core(config: .init(volume: 0), isRunning: { _ in true }, archive: { _ in .open })
        for i in 1...2 {
            core.handle(Event(seq: i, at: 1000, source: .codex, type: .turn, phase: .start,
                              specificType: "UserPromptSubmit", session: "test-\(i)", cwd: "/rig/desk"))
        }
        let rows = core.crew(at: 1000)
        guard rows.rows.count == 2 else { fail("body: expected two working desks") }
        let savedPet = window.petDesk
        let savedFocus = window.focusDesk
        defer { window.petDesk = savedPet; window.focusDesk = savedFocus }
        var selectedDesk: Int?
        window.focusDesk = { selectedDesk = $0 }
        var pets: [Touch] = []
        window.petDesk = { id, touch, face in
            if let face, !CharacterPack.active.isFace(face) { fail("body: an unknown gesture face") }
            guard id == rows.rows[1].id else { fail("body: wrong desk received a touch") }
            pets.append(touch)
        }
        board.alive()
        window.updateCrew(rows, at: 1000)
        board.wait("two working desks", 4) { frames.contains { $0.contains("desks live total=2 ") } }
        guard frames.contains(where: { $0.contains("desks live total=2 ") && $0.contains(" row=1") }) else {
            fail("body: automatic thread row absent")
        }
        board.pause(0.25)
        board.listen()
        board.click(point(302, 350))
        board.wait("the second worker in the center", 3) {
            frames.contains { $0.contains("desks live total=2 ") && $0.contains("center=\(rows.rows[1].id) ") &&
                (NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || $0.contains("rig=live")) }
        }
        board.pause(0.3)
        guard selectedDesk == rows.rows[1].id else { fail("body: speech follows the wrong desk") }
        guard pets.isEmpty else { fail("body: a thumbnail sent a poke") }
        board.click(point(77, 53))
        board.wait("mode details over the thread row", 2) { board.window.contentView?.isAccessibilityExpanded() == true }
        board.click(point(77, 53))
        board.wait("mode details off the thread row", 2) { board.window.contentView?.isAccessibilityExpanded() == false }
        doubleClick(point(251, 160))
        board.press(point(251, 160))
        board.drag(to: point(156, 160))
        board.release()
        board.wait("two pokes and a stroke", 3) { pets.count >= 3 }
        guard pets == [.poke, .poke, .stroke], !board.pickedOrTapped else {
            fail("body: desk touches must stay separate from the panel")
        }
        window.updateCrew(Core(config: .init(volume: 0)).crew(at: 1000), at: 1000)
        board.pause(0.15)
        guard selectedDesk == nil else { fail("body: removed desk still targeted for speech") }
        print("body: pokes and stroke reached the right desk without opening a thread")
    }

    /// A finger on the panel, the button on its side, and a knock on the case.
    static func hand(_ board: Board) {
        let shape = board.shape
        board.keepsPace("on the screen")
        // On the dome, above the nose: a poke (the page's TAP).
        board.listen()
        board.click(board.onDisplays(shape.screen.x + shape.screen.width / 2, shape.screen.y + shape.screen.height * (1 - 100.0 / 240)))
        board.says("a tap on its screen") { $0["kind"] as? String == "tap" && ($0["data"] as? [String: Any])?["src"] as? String == "screen" }
        board.pause(1)
        board.listen()
        board.click(board.onDisplays(shape.button.x + shape.button.width / 2, shape.button.y + shape.button.height / 2))
        board.says("a tap of its button") { $0["kind"] as? String == "tap" && ($0["data"] as? [String: Any])?["src"] as? String == "button" }
        // Still for a moment, as a thump needs; then two knocks.
        board.alive()
        board.pause(1.8)
        board.listen()
        board.click(board.edge)
        board.pause(0.05)
        board.click(board.edge, clicks: 2)
        board.did("startle")
    }

    /// Taken by its edge: carried, it's picked up and goes where the
    /// pointer does; swung, it's shaken; let go, it's put down.
    static func carried(_ board: Board) {
        board.alive()
        board.pause(2)
        board.listen()
        let from = board.edge, origin = board.window.frame.origin
        let there = NSPoint(x: from.x - 80, y: from.y + 50)
        board.press(from)
        board.drag(to: there)
        guard board.window.frame.origin == NSPoint(x: origin.x - 80, y: origin.y + 50) else {
            fail("body: dragged 80 left and 50 up, it went from \(origin) to \(board.window.frame.origin)")
        }
        board.did("pickup")
        // Held still in the hand, it's still held: a hand is never quite still.
        board.pause(2)
        board.didnt("putdown")
        // Swung back and forth under the hand.
        board.listen()
        for swing in 0..<6 { board.drag(to: NSPoint(x: there.x + (swing % 2 == 0 ? 60 : 0), y: there.y), steps: 3) }
        board.did("dizzy")
        board.release()
        board.alive()
        board.did("putdown", within: 6)
        guard let place = BoardWindow.place.now, let main = NSScreen.screens.first else { fail("body: it doesn't say where it is") }
        let screen = board.shape.screen, frame = board.window.frame
        guard abs(place.x - (frame.minX + screen.x + screen.width / 2)) < 1, abs(place.y - (main.frame.maxY - frame.minY - screen.y - screen.height / 2)) < 1 else {
            fail("body: it says it's at \(place.x), \(place.y), and its window is at \(frame)")
        }
        print("body: it says where it was put")
        // Carried past the screen's edge and let go there, it's put down wholly on the screen.
        guard let visible = board.window.screen?.visibleFrame else { fail("body: it's on no screen") }
        let hold = board.edge
        board.alive()
        board.listen()
        board.press(hold)
        board.drag(to: NSPoint(x: hold.x - (frame.minX - visible.minX) - frame.width / 3, y: hold.y))
        guard board.window.frame.minX < visible.minX else { fail("body: carried past the screen's edge, it stopped at \(board.window.frame)") }
        board.did("pickup")
        board.release()
        guard visible.contains(board.window.frame) else { fail("body: put down past the screen's edge, it's at \(board.window.frame), not in \(visible)") }
        board.did("putdown", within: 6)
        print("body: put down past the screen's edge, it's wholly on the screen")
    }

    /// Turned onto its face from its menu, and back up with a click on its back.
    static func turnedOver(_ board: Board) {
        board.alive()
        board.listen()
        guard let item = BoardWindow.shared.menu().item(withTitle: "Turn face down"), let action = item.action,
              NSApp.sendAction(action, to: item.target, from: item) else { fail("body: can't turn it over") }
        board.did("facedown")
        guard BoardWindow.shared.menu().item(withTitle: "Turn face up") != nil else { fail("body: face down, its menu doesn't offer to turn it up") }
        // On its face its page is hidden, as it is behind a locked screen.
        board.keepsPace("with its page hidden")
        board.alive()
        board.listen()
        board.click(board.onDisplays(board.shape.screen.x + board.shape.screen.width / 2, board.shape.screen.y + board.shape.screen.height / 2))
        board.did("peekaboo")
    }

    /// Put away, the board is unplugged, and nowhere; shown again, it's a board powered on.
    static func putAway(_ board: Board) {
        guard let item = BoardWindow.shared.menu().items.last, item.title.hasPrefix("Put"), let action = item.action,
              NSApp.sendAction(action, to: item.target, from: item) else { fail("body: can't put it away") }
        board.wait("the board to be unplugged", 3) { !board.connected }
        guard !BoardWindow.shared.isShown, BoardWindow.place.now == nil else { fail("body: put away, it still says where it is") }
        BoardWindow.shared.show()
        board.wait("the board to power on again", 20) { board.connected }
        print("body: put away and shown again")
        board.link.stop()
        board.pause(0.2)
        for key in [BoardWindow.timesKey, "NSWindow Frame \(BoardWindow.keeps)"] { UserDefaults.standard.removeObject(forKey: key) }
    }
}
