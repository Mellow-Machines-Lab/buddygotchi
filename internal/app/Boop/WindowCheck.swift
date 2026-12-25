import AppKit
import BoopKit
import LinkKit
import SwiftUI

/// `Boop --window-check [--pictures DIR]`: the live Boop in the app's own
/// window, as the window server draws it, in a real window off every
/// screen, then exits. The snapshots draw a still in its place, so only
/// this sees what a live view does with the board's picture. No runtime, no
/// Bluetooth, no sound.
@MainActor
enum WindowCheck {
    static func run(pictures: URL?) -> Never {
        guard SlimeFeed.canShow else { fail("window: this build has no Boop to show; it needs Emscripten (app/tools/simulator.sh)") }
        setlinebuf(stdout)
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        NSApp.finishLaunching()
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("boop-window-check-\(getpid())")
        defer { try? FileManager.default.removeItem(at: home) }
        let model = Snapshots.model(.boop(home: home, hookPath: home.appendingPathComponent("agent-hook").path), status: nil)
        model.status = Snapshots.status(sessions: [["claude", "jetpack", "work"]])
        model.shown = true
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: Theme.width, height: Theme.height),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: PopoverView(model: model, height: Theme.height))
        window.orderFrontRegardless()
        if let pictures { try? FileManager.default.createDirectory(at: pictures, withIntermediateDirectories: true) }

        if let file = ProcessInfo.processInfo.environment["BOOP_STATES"], let pictures { states(file, window, model, pictures) }
        for (name, line, wait) in poses {
            model.status = Snapshots.status(sessions: [["claude", "jetpack", name == "asking" ? "wait" : "work"]])
            model.slime.send(line)
            pause(wait)
            guard let picture = shot(window), let crown = crown(picture) else { fail("window: no Boop in the window's picture") }
            // Its foot is on its light, so its head is well under the buttons.
            guard (60...90).contains(crown) || ["working", "won", "greets"].contains(name) else { fail("window: \(name), Boop's head is at \(crown) pt, not under the header") }
            if let pictures { save(picture, pictures.appendingPathComponent("\(name).png")) }
        }
        let cost = cost(model)
        touch(window, model, pictures)
        print("window: ok, \(cost)")
        exit(0)
    }

    /// To compare with the board: each state in the file (BOOP_STATES), played on the window's Boop on a
    /// frozen clock, as a scenario is on the board.
    private static func states(_ file: String, _ window: NSWindow, _ model: AppModel, _ pictures: URL) {
        let all = try! JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: file))) as! [[String: Any]]
        let only = ProcessInfo.processInfo.environment["BOOP_STATE"]
        model.hooks[.claude] = .installed
        for one in all where only == nil || one["name"] as? String == only {
            let mac = one["mac"] as! [String: Any], name = one["name"] as! String
            var status = Snapshots.status(base: mac["base"] as? String ?? "idle", sessions: mac["sessions"] as? [[String]] ?? [],
                                          name: "Boop", mood: mac["mood"] as? String ?? "calm")
            if let why = mac["why"] as? String { status.moodReason = Narration(cause: why) }
            for (i, act) in (mac["acts"] as? [String] ?? []).enumerated() where i < status.sessions.count { status.sessions[i].word = act }
            model.status = status
            model.shown = true
            pause(0.3)
            for line in one["lines"] as! [String] { model.slime.send(line); pause(0.02) }
            pause(0.9)
            if let picture = shot(window) { save(picture, pictures.appendingPathComponent("\(name).png")) }
        }
        exit(0)
    }

    /// What the open window costs with Boop at rest in it: the pictures it
    /// shows a second, and how busy the main thread is with them.
    private static func cost(_ model: AppModel) -> String {
        func busy() -> Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e9 }
        model.slime.send(state(#""base":"idle","busy":0"#))
        pause(1)
        let from = busy(), start = Date(), seen = model.slime.shownCount
        pause(4)
        let took = Date().timeIntervalSince(start)
        return String(format: "%.0f pictures a second, main thread %.1f%% busy", Double(model.slime.shownCount - seen) / took, (busy() - from) / took * 100)
    }

    /// A mouse on Boop is a finger on its board, and beside it nothing; the
    /// buttons stay the window's.
    private static func touch(_ window: NSWindow, _ model: AppModel, _ pictures: URL?) {
        var felt: [String] = []
        model.slime.onTouched = { line in
            if case .event(let ev) = Wire.decode(line) { felt.append("\(ev.kind) \(ev.did ?? "")") }
        }
        func hand(_ path: [(CGFloat, CGFloat)], every: TimeInterval = 0.03, _ what: String, _ wants: [String]) {
            felt = []
            for (i, p) in path.enumerated() {
                mouse(window, i == 0 ? .leftMouseDown : .leftMouseDragged, p)
                pause(every)
            }
            mouse(window, .leftMouseUp, path[path.count - 1])
            pause(0.5)
            guard felt == wants else { fail("window: \(what) felt as \(felt), not \(wants)") }
            pause(3)
        }
        let middle = Theme.width / 2
        // With no agents connected it's lonely, whatever its board shows, and as live.
        model.status = Snapshots.status(base: "asleep")
        model.slime.send(state(#""base":"asleep","busy":0"#))
        pause(3)
        if let pictures, let picture = shot(window) { save(picture, pictures.appendingPathComponent("lonely.png")) }
        hand([(middle, 100)], every: 0.1, "a poke at a lonely one", ["tap poked"])
        if let pictures, let picture = shot(window) { save(picture, pictures.appendingPathComponent("lonely-again.png")) }
        model.status = Snapshots.status(sessions: [["claude", "jetpack", "work"]])
        model.slime.send(state(#""base":"idle","busy":0"#))
        pause(2)
        if let pictures, let picture = shot(window) { save(picture, pictures.appendingPathComponent("cheered.png")) }
        hand([(middle, 100)], every: 0.1, "a poke", ["tap poked"])
        hand((0..<12).map { (middle - 55 + CGFloat($0) * 10, 150) }, every: 0.06, "a stroke", ["gesture stroke"])
        hand(Array(repeating: (middle, 100), count: 30), every: 0.1, "a hold", ["gesture lean"])
        hand([(40, 150)], every: 0.1, "a click beside it", [])
        hand([(259, 32)], every: 0.1, "the Settings button", [])
        guard model.pane == .settings else { fail("window: the Settings button didn't open Settings") }
        // On that page Boop is another size, in another place.
        model.status = Snapshots.status(base: "idle")
        pause(1)
        hand([(284, 60)], every: 0.1, "a poke in Settings", ["tap poked"])
    }

    /// The left button, at `p` down from the window's top left corner.
    private static func mouse(_ window: NSWindow, _ type: NSEvent.EventType, _ p: (CGFloat, CGFloat)) {
        let at = NSPoint(x: p.0, y: window.frame.height - p.1)
        guard let event = NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
        window.sendEvent(event)
    }

    private static func state(_ rest: String) -> String { #"{"t":"state","vol":0,"mood":"calm",\#(rest)}"# }
    private static func react(_ name: String, _ args: String) -> String { #"{"t":"do","name":"\#(name)","play":"now","args":{\#(args)}}"# }
    /// Each pose, and how long after its message it's looked at.
    private static let poses = [
        ("idle", state(#""base":"idle","busy":0"#), 2.2),
        ("working", state(#""base":"working","act":"terminal","busy":1"#), 2.2),
        ("typing", state(#""base":"idle","busy":0,"when":["typing"]"#), 2.2),
        ("asleep", state(#""base":"asleep","busy":0"#), 2.2),
        ("asking", state(#""base":"idle","busy":0,"attn":{"agent":"claude","project":"jetpack","id":7,"kind":"permission"}"#), 2.2),
        ("rest", state(#""base":"idle","busy":0"#), 2.2),
        ("won", react("task_complete", #""mood":"proud","outcome":"success","loops":2,"who":{"agent":"claude","thread":"Fix nav"}"#), 1.6),
        ("rested", state(#""base":"idle","busy":0"#), 9),
        ("greets", react("react", #""mood":"excited","sign":"good morning!""#), 1.6),
    ]

    static func pause(_ seconds: TimeInterval) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }

    /// The window as the window server has it, live layers and all: its own
    /// process may take that with no permission.
    static func shot(_ window: NSWindow) -> CGImage? {
        typealias Take = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
        return unsafeBitCast(symbol, to: Take.self)(.null, 1 << 3, UInt32(window.windowNumber), 1 << 0 | 1 << 3)?.takeRetainedValue()
    }

    /// How far down the window Boop's head is, at its middle.
    private static func crown(_ image: CGImage) -> CGFloat? {
        let bitmap = NSBitmapImageRep(cgImage: image), scale = CGFloat(image.width) / Theme.width
        return (0..<Int(180 * scale)).first { y in
            // Its bright blue rim: lighter than the scene, and not white, as words are.
            guard let c = bitmap.colorAt(x: image.width / 2, y: y)?.usingColorSpace(.sRGB) else { return false }
            return c.blueComponent > 0.72 && c.redComponent < 0.6
        }.map { CGFloat($0) / scale }
    }

    private static func save(_ image: CGImage, _ url: URL) {
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
    }
}
