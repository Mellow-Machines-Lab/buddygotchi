import AgentHooks
import AppKit
import BoopKit
import SwiftUI

/// `Boop --walk SCRIPT --state-dir DIR`: the app's own window, or setup's
/// with `--setup`, on a real runtime with a home of its own, worked by the
/// script as a mouse and a keyboard would, in a window off every screen, so
/// a flow can be walked with nobody at the Mac. A line a step:
///
///     click LABEL       the first control whose label starts so ("2 LABEL", the second)
///     at X Y [SECONDS]  a click there, or a hold
///     hover LABEL       the pointer on it
///     type WORDS        into the field with the focus
///     key esc|return|cmd-X
///                       a click and a key say the longest the window stood still
///     hook AGENT JSON   what that agent's hook would send
///     answer WHAT no    what macOS is told in setup: meetings, reminders, mail or talk (all say yes)
///     wait SECONDS
///     shot NAME         DIR/NAME.png
///     say               every control and word on the page
///     reopen            the window closes and opens again
///
/// What it opens outside is printed, never opened. No Bluetooth, no
/// sound, no Keychain, no real agent, and the world only at BOOP_WORLD_URL.
@MainActor
final class Walk {
    private let model: AppModel
    private var window: NSWindow
    private let popover = NSPopover()
    private let dir: URL
    private var onboarding: OnboardingModel?
    /// What macOS is told no about.
    private var refuses: Set<String> = []

    static func run(_ args: Arguments) -> Never {
        guard let script = args["--walk"], let text = try? String(contentsOfFile: script, encoding: .utf8) else { fail("--walk needs a script") }
        guard let folder = args["--state-dir"] else { fail("--walk needs --state-dir") }
        setlinebuf(stdout)
        let walk = Walk(dir: URL(fileURLWithPath: folder), setup: args.has("--setup"))
        for line in text.split(separator: "\n").map({ $0.trimmingCharacters(in: .whitespaces) }) where !line.isEmpty && !line.hasPrefix("#") {
            walk.step(line)
        }
        walk.model.runtime?.stop()
        exit(0)
    }

    private init(dir: URL, setup: Bool) {
        self.dir = dir
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        NSApp.finishLaunching()
        let home = dir.appendingPathComponent("home"), state = dir.appendingPathComponent("state")
        let bin = state.appendingPathComponent("bin/agent-hook")
        for each in [home.appendingPathComponent(".claude"), home.appendingPathComponent(".codex"), bin.deletingLastPathComponent()] {
            try? FileManager.default.createDirectory(at: each, withIntermediateDirectories: true)
        }
        if let built = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("agent-hook") {
            try? FileManager.default.copyItem(at: built, to: bin)
        }
        let model = Snapshots.model(.boop(home: home, hookPath: bin.path), status: nil, link: .none)
        model.slime.stillStage = nil
        model.stateDir = state
        model.backupStateDir = state
        self.model = model
        window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: Theme.width, height: Theme.height), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        if setup {
            let made = OnboardingModel(app: model, act: .hello, stateDir: state)
            made.startRuntime = { [weak self] in self?.start() }
            made.finished = { print("walk: setup is finished") }
            made.log = { print("walk: \($0)") }
            made.ask = { [weak self] what in
                print("walk: macOS asks about \(what)")
                try? await Task.sleep(for: .milliseconds(300))
                return self?.refuses.contains("\(what)") == true ? .no : .yes
            }
            OnboardingSound.enabled = false
            model.onboardingShown = true
            onboarding = made
            window.contentView = NSHostingView(rootView: OnboardingView(model: made))
            window.setContentSize(OnboardingView.size)
        } else {
            if (try? MemoryStore(directory: state, log: { _ in }))?.isSetUp != true { try? Runtime.setUp(stateDir: state, name: "Mochi") }
            // As the menu bar opens it (`AppDelegate`), off the corner of nothing.
            let host = NSHostingController(rootView: PopoverView(model: model) { print("walk: the window closes") })
            host.sizingOptions = .preferredContentSize
            popover.contentViewController = host
            popover.behavior = .transient
            popover.animates = false
            model.shown = true
        }
        try? AppSettings.update(in: state) { $0.volume = 0 }
        if !setup { start() }
        window.orderFrontRegardless()
        if !setup, let anchor = window.contentView {
            popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
            if let shown = popover.contentViewController?.view.window { window = shown }
        }
        NSApp.activate(ignoringOtherApps: true)
        if setup { window.makeKey() } else { AppDelegate.giveKeys(popover) }
        // SwiftUI says what's on a page only once somebody asks as VoiceOver does.
        let me = AXUIElementCreateApplication(getpid())
        DispatchQueue.global().async {
            AXUIElementSetAttributeValue(me, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
            var windows: CFTypeRef?
            let said = AXUIElementCopyAttributeValue(me, kAXWindowsAttribute as CFString, &windows)
            for window in windows as? [AXUIElement] ?? [] {
                var inside: CFTypeRef?
                AXUIElementCopyAttributeValue(window, kAXChildrenAttribute as CFString, &inside)
            }
            if said != .success { print("walk: accessibility says \(said.rawValue)") }
        }
        pause(1.5)
        watchPauses()
        print("walk: at \(window.frame), key \(window.isKeyWindow), first \(window.firstResponder.map { "\(type(of: $0))" } ?? "none")")
    }

    private func start() {
        guard model.runtime == nil, let state = model.stateDir else { return }
        let log = LogFile(directory: state, echo: false)
        var options = Runtime.Options(stateDir: state, socketPath: state.appendingPathComponent("s").path, link: nil, steering: bundledSteering())
        options.writerSession = { _, _, _ in nil }
        options.writerReadiness = { _ in .ready }
        options.devLines = true
        options.idleMs = { 0 }  // you're at the Mac
        options.log = { log.write($0) }
        if ProcessInfo.processInfo.environment["BOOP_WORLD_URL"] != nil { options.worldURL = WorldClient.url() }
        options.open = { print("walk: opens \($0)"); return true }
        do {
            let runtime = try Runtime(options)
            let model = model
            runtime.onChange = { status in Task { @MainActor in model.take(status) } }
            let slime = model.slime
            runtime.onBoardLine = { line in DispatchQueue.main.async { MainActor.assumeIsolated { slime.send(line) } } }
            runtime.onBoardGesture = { kind in DispatchQueue.main.async { MainActor.assumeIsolated { slime.felt(kind) } } }
            slime.onTouched = { [weak runtime] line in runtime?.touchedInWindow(line) }
            runtime.onAnswer = { words in Task { @MainActor in model.talk.answered(words) } }
            runtime.onAgentHook = { agent in
                Task { @MainActor in if let source = Agent(rawValue: agent) { model.heard(source) } }
            }
            model.restart = { [weak self] in
                model.runtime?.stop()
                model.runtime = nil
                self?.start()
            }
            try runtime.start()
            model.runtime = runtime
            runtime.refresh()
        } catch { fail("walk: \(error)") }
    }

    // MARK: Its speed

    /// The longest the main thread was at one thing since `longest` was last
    /// set to 0, in ms: a click's pause, as an eye would see it.
    private var longest = 0.0

    private func watchPauses() {
        var woke = CACurrentMediaTime()
        let watch = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.allActivities.rawValue, true, .max) { [weak self] _, what in
            MainActor.assumeIsolated {
                let now = CACurrentMediaTime()
                if what == .afterWaiting || what == .entry { woke = now } else if what == .beforeWaiting || what == .exit {
                    self?.longest = max(self?.longest ?? 0, (now - woke) * 1000)
                    woke = now
                }
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), watch, .commonModes)
    }

    // MARK: A step

    private func step(_ line: String) {
        let parts = line.split(separator: " ", maxSplits: 1).map(String.init), rest = parts.count > 1 ? parts[1] : ""
        print("> \(line)")
        switch parts[0] {
        case "click":
            guard let at = find(rest) else { return print("  NOT FOUND: \(rest)") }
            mouse(.mouseMoved, at)
            pause(0.05)
            mouse(.leftMouseDown, at)
            pause(0.03)
            longest = 0
            mouse(.leftMouseUp, at)
            pause(0.7)
            print("  \(Int(longest.rounded())) ms")
        case "at":
            let xy = rest.split(separator: " ").compactMap { Double($0) }, at = NSPoint(x: xy[0], y: xy[1])
            mouse(.mouseMoved, at)
            pause(0.05)
            mouse(.leftMouseDown, at)
            pause(xy.count > 2 ? xy[2] : 0.03)
            mouse(.leftMouseUp, at)
            pause(0.7)
        case "hover":
            guard let at = find(rest) else { return print("  NOT FOUND: \(rest)") }
            mouse(.mouseMoved, at)
            pause(0.4)
        case "type":
            for c in rest { key(String(c), code: 0) }
            pause(0.3)
        case "key":
            longest = 0
            switch rest {
            case "esc": key("\u{1B}", code: 53)
            case "return": key("\r", code: 36)
            case "selectall": NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil)
            default: if rest.hasPrefix("cmd-") { key(String(rest.dropFirst(4)), code: 0, flags: .command) }
            }
            pause(0.6)
            print("  \(Int(longest.rounded())) ms")
        case "hook":
            let hook = rest.split(separator: " ", maxSplits: 1).map(String.init)
            let run = Process(), pipe = Pipe()
            run.executableURL = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("agent-hook")
            run.arguments = [hook[0], "--keep-text"]
            run.environment = ["AGENT_HOOKS_SOCKET": model.stateDir!.appendingPathComponent("s").path, "HOME": dir.appendingPathComponent("home").path]
            run.standardInput = pipe
            try? run.run()
            pipe.fileHandleForWriting.write(Data(hook[1].utf8))
            try? pipe.fileHandleForWriting.close()
            pause(0.8)
        case "answer":
            let words = rest.split(separator: " ").map(String.init)
            if words.last == "no" { refuses.insert(words[0]) } else { refuses.remove(words[0]) }
        case "wait": pause(Double(rest) ?? 1)
        case "shot": shot(rest)
        case "say": for (label, role, frame) in elements() { print("  \(role) \"\(label)\" \(Int(frame.minX)),\(Int(frame.minY)) \(Int(frame.width))x\(Int(frame.height))") }
        case "first": print("  key \(window.isKeyWindow), first \(window.firstResponder.map { "\(type(of: $0))" } ?? "none")")
        case "reopen":
            model.shown = false
            pause(0.2)
            model.shown = true
            pause(0.5)
        default: print("  what? \(parts[0])")
        }
    }

    private func pause(_ seconds: Double) {
        let until = Date().addingTimeInterval(seconds)
        while let event = NSApp.nextEvent(matching: .any, until: until, inMode: .default, dequeue: true) { NSApp.sendEvent(event) }
    }

    private func mouse(_ type: NSEvent.EventType, _ at: NSPoint) {
        guard let event = NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                                             pressure: type == .leftMouseDown ? 1 : 0) else { return }
        if type == .mouseMoved { hover(window.contentView, event) } else { NSApp.sendEvent(event) }
    }

    /// Off the screen no pointer moves, so each view that watches one is told.
    private func hover(_ view: NSView?, _ event: NSEvent) {
        guard let view else { return }
        if !view.trackingAreas.isEmpty { view.mouseMoved(with: event) }
        view.subviews.forEach { hover($0, event) }
    }

    private func key(_ characters: String, code: UInt16, flags: NSEvent.ModifierFlags = []) {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            guard let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: window.windowNumber, context: nil, characters: characters,
                                               charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code) else { continue }

            NSApp.sendEvent(event)
        }
    }

    // MARK: What's there

    private func elements() -> [(String, String, NSRect)] {
        var out: [(String, String, NSRect)] = []
        // SwiftUI's nodes answer the accessibility calls without saying so in their type.
        func ask(_ node: NSObject, _ what: String) -> Any? {
            node.responds(to: Selector((what))) ? node.perform(Selector((what)))?.takeUnretainedValue() : nil
        }
        func walk(_ node: NSObject, _ depth: Int) {
            guard depth < 40 else { return }
            let label = ["accessibilityLabel", "accessibilityTitle", "accessibilityValue"].compactMap { ask(node, $0) as? String }.first { !$0.isEmpty } ?? ""
            let role = (ask(node, "accessibilityRole") as? String ?? "-").replacingOccurrences(of: "AX", with: "")
            if !label.isEmpty || ["Button", "TextField", "CheckBox"].contains(role) {
                let value = ask(node, "accessibilityValue").map { "\($0)" }.flatMap { $0 == label || $0.isEmpty ? nil : " = \($0)" } ?? ""
                let on = (node as AnyObject).isAccessibilityEnabled?() ?? true
                out.append((label, role + (on ? "" : " (off)") + value, window.convertFromScreen((node as AnyObject).accessibilityFrame?() ?? .zero)))
            }
            (ask(node, "accessibilityChildren") as? [NSObject])?.forEach { walk($0, depth + 1) }
        }
        if let view = window.contentView { walk(view, 0) }
        return out
    }

    private func find(_ label: String) -> NSPoint? {
        var label = label, nth = 1
        if let n = label.split(separator: " ").first.flatMap({ Int($0) }), label.contains(" ") { (nth, label) = (n, String(label.drop { $0 != " " }.dropFirst())) }
        let all = elements().filter { $0.0.hasPrefix(label) && $0.2.width > 0 }
        let controls = all.filter { !$0.1.hasPrefix("StaticText") && !$0.1.hasPrefix("Group") && !$0.1.hasPrefix("Heading") }
        let from = controls.isEmpty ? all : controls
        guard from.count >= nth else { return nil }
        let frame = from[nth - 1].2
        return NSPoint(x: frame.midX, y: frame.midY)
    }

    private func shot(_ name: String) {
        guard let picture = WindowCheck.shot(window) else { return print("  no picture") }
        try? NSBitmapImageRep(cgImage: picture).representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("\(name).png"))
    }
}
