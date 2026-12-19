import AppKit
import BoopKit
import Foundation
import LinkKit
import WebKit

/// Boop's body on the screen: the simulator (simulator/README.md), the
/// board's firmware, in a small window of the app's own, for when there's
/// no board on the desk. It floats over everything, the size a board is,
/// wherever it's put.
///
/// Its page (`simulator/web/desk.html`, with the simulator's core beside
/// it, app/tools/simulator.sh) is the board, and shows only its screen. It
/// comes from the app's Resources, or from beside `make dev`'s debug
/// binary, served to the window by a scheme of its own, since a page from
/// a file may not fetch its WebAssembly. The window is what's round a
/// board: its case, the button on its side, and the hand on it
/// (`CaseView`), which the board feels as it would on a desk: a finger on
/// its panel, BOOT, its motion sensor's readings. Its USB is the app
/// itself (`BoardLink`): what the board says comes in as messages, and
/// what the app sends it goes in by script.
///
/// One window, made when the simulator's link starts and shown again
/// whenever the app is asked to. Put away, the board is gone, as a board
/// unplugged: the link drops until it's shown again.
@MainActor
final class BoardWindow: NSObject, WKScriptMessageHandler, WKURLSchemeHandler, WKNavigationDelegate, NSWindowDelegate {
    static let shared = BoardWindow()

    /// The page's folder in the app's Resources, if the build has one.
    nonisolated static let folder: URL? = {
        guard let folder = Bundle.main.url(forResource: "simulator", withExtension: nil),
              FileManager.default.fileExists(atPath: folder.appendingPathComponent("desk.html").path) else { return nil }
        return folder
    }()
    static let scheme = "boop-board"

    /// Where the body is on the screen while it shows, for Boop to follow
    /// your pointer from (`Runtime.Options.onScreen`), read on the
    /// runtime's own queue.
    final class Place: @unchecked Sendable {
        private let lock = NSLock()
        private var anchor: Anchor?

        var now: Anchor? { lock.withLock { anchor } }
        fileprivate func set(_ anchor: Anchor?) { lock.withLock { self.anchor = anchor } }
    }
    nonisolated static let place = Place()

    /// Boop's name, for the window and its menu.
    var name: () -> String = { "Boop" }
    /// A window to land beside, onboarding's while it's there.
    var beside: () -> NSWindow? = { nil }
    var log: (String) -> Void = { _ in }

    private(set) var window: NSPanel?
    private var caseView: CaseView?
    private var webView: WKWebView?
    /// The link the board is plugged into, while the simulator is Boop's body.
    private var link: BoardLink?
    /// The board is on, its cable in.
    private var on = false
    /// It lies on its face, its back showing.
    private var faceDown = false
    private var desks: CrewSnapshot?
    private var crewEnabled = true
    // Focus belongs to the current page and selection. Only the choice
    // between automatic close-ups and a steady Fleet survives a launch.
    private var focused = false
    private var canFocus = false
    private var automatic: Bool {
        get { UserDefaults.standard.object(forKey: Self.autoKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Self.autoKey) }
    }
    private var crewTime: Int64 = 0
    private var receivedAt = ContinuousClock.now
    var renameDesk: ((Int, String?) -> Void)?
    var petDesk: ((Int, Touch, String?) -> Void)?
    var focusDesk: ((Int?) -> Void)?
    var previewReaction: ((Runtime.ReactionPreview) -> Void)?

    func updateCrew(_ snapshot: CrewSnapshot, at now: Int64) {
        crewTime = now
        receivedAt = .now
        desks = snapshot
        AgendaController.shared.preferences(snapshot)
        AgendaController.shared.allow(on && isShown && !faceDown && snapshot.agendaAllowed)
        refreshCrew()
    }

    private func refreshCrew() {
        let data = desks.flatMap { try? JSONEncoder().encode($0) }
        let roster = data.flatMap { String(data: $0, encoding: .utf8) } ?? "null"
        // Use the same clock as the event stamps even after a reload,
        // a sleep or the user changing their wall clock.
        let elapsed = (ContinuousClock.now - receivedAt).components
        let now = crewTime + elapsed.seconds * 1000 + elapsed.attoseconds / 1_000_000_000_000_000
        page("window.crew?.update(JSON.parse(roster), enabled, now, automatic)",
             ["roster": roster, "enabled": crewEnabled, "now": now, "automatic": automatic])
    }

    @objc private func switchCrew() {
        crewEnabled.toggle()
        focusDesk?(nil)
        focused = false
        canFocus = false
        page("window.crew?.preview(0)")
        refreshCrew()
    }

    private enum ThreadView: String, CaseIterable {
        case auto, fleet, focus

        var hint: String {
            switch self {
            case .auto: "See a close-up, then return to the Fleet."
            case .fleet: "Keep all the desks in view."
            case .focus: "Stay with the selected desk."
            }
        }
    }

    @objc private func chooseView(_ item: NSMenuItem) {
        guard let value = item.representedObject as? String, let mode = ThreadView(rawValue: value),
              crewEnabled, !faceDown, mode != .focus || canFocus else { return }
        if mode != .focus { automatic = mode == .auto }
        page("window.crew?.view(mode)", ["mode": value])
    }

    @objc private func previewDesks(_ item: NSMenuItem) {
        page("window.crew?.preview(count)", ["count": item.tag])
    }

    @objc private func tryReaction(_ item: NSMenuItem) {
        guard let kind = Runtime.ReactionPreview(rawValue: item.tag) else { return }
        page("window.crew?.preview(0)")
        previewReaction?(kind)
    }

    var isShown: Bool { window?.isVisible == true }
    /// Its shape now, while there's a window.
    var shape: BodyShape? { caseView?.shape }

    // MARK: The link

    /// The simulator is Boop's body now: its board is plugged into `link`,
    /// and the window shows.
    func attach(_ link: BoardLink) {
        self.link = link
        if on { link.plugged(true) }
        show()
    }

    /// Boop's body is its board again: the window goes.
    func detach(_ link: BoardLink) {
        guard self.link === link else { return }
        desks = nil
        self.link = nil
        window?.close()
    }

    /// The link asked for the board again: it's plugged back in if it's on,
    /// else the window shows, which powers it on.
    func replug(_ link: BoardLink) {
        guard self.link === link else { return }
        if on { link.plugged(true) } else { show() }
    }

    /// A message from the app to the board, which a board that's off never hears.
    func send(_ line: String, from link: BoardLink) {
        guard self.link === link else { return }
        page("window.usb(line)", ["line": line])
    }

    /// Runs a line of the page's script (desk.html): the board's USB, or
    /// the hand on it. A board that's off hears and feels nothing.
    private func page(_ script: String, _ arguments: [String: Any] = [:]) {
        guard on, let webView else { return }
        webView.callAsyncJavaScript(script, arguments: arguments, in: nil, in: .page) { _ in }
    }

    // MARK: The window

    /// The window takes Boop's name again, which a launch learns after the
    /// window has opened, and onboarding gives.
    func retitle() {
        guard let window, window.title != name() else { return }
        window.title = name()
        caseView?.name = name()
    }

    /// Shows the window, making it and its board if it's gone. It never
    /// takes the keyboard, so nothing you were typing in loses it.
    func show() {
        guard let folder = Self.folder else { return }
        if window == nil { make(folder) }
        retitle()
        settle()
        window?.orderFrontRegardless()
        moved()
    }

    private func make(_ folder: URL) {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        // The board's speaker, without a click first.
        config.mediaTypesRequiringUserActionForPlayback = []
        config.setURLSchemeHandler(self, forURLScheme: Self.scheme)
        config.userContentController.add(self, name: "board")
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        // Clear, as the board's picture is in its panel's round corners: the glass shows there.
        web.setValue(false, forKey: "drawsBackground")
        webView = web
        // Its speaker is Boop's own voice, never your music (`OwnSound`).
        OwnSound.shared.add(web)

        let view = CaseView(shape: shape(on: NSScreen.main))
        view.owner = self
        view.addSubview(web)
        caseView = view

        // A thing on the desk, not a window to work in: no title bar, over
        // every app and on every Space, and a click on it leaves the app
        // you're in in front.
        let window = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.hidesOnDeactivate = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.contentView = view
        window.isReleasedWhenClosed = false
        window.delegate = self
        self.window = window
        // Where it was left; else beside onboarding's window, or in the
        // corner of the screen.
        if !window.setFrameUsingName(Self.keeps) {
            let size = NSSize(width: view.shape.width, height: view.shape.height)
            let screen = (beside()?.screen ?? NSScreen.main)?.visibleFrame ?? .zero
            var at = NSPoint(x: screen.maxX - size.width - Self.margin, y: screen.minY + Self.margin)
            if let other = beside()?.frame, other.maxX + Self.margin + size.width <= screen.maxX {
                at = NSPoint(x: other.maxX + Self.margin, y: other.maxY - size.height)
            }
            window.setFrame(NSRect(origin: at, size: size), display: false)
        }
        window.setFrameAutosaveName(Self.keeps)
        fit()
        settle()
        NotificationCenter.default.addObserver(self, selector: #selector(displaysChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        load()
    }

    /// The name its place and its size are kept under, from launch to
    /// launch (the body's check keeps its own, internal/app/Boop/BodyCheck.swift).
    static var keeps = "BoopBody"
    static var timesKey: String { keeps + "Size" }
    static var autoKey: String { keeps + "Auto" }
    static let margin = 24.0

    /// How big it is, one of `BodyShape.sizes`.
    private var times: Double {
        get {
            let kept = UserDefaults.standard.double(forKey: Self.timesKey)
            return BodyShape.sizes.contains { $0.times == kept } ? kept : 1
        }
        set { UserDefaults.standard.set(newValue, forKey: Self.timesKey) }
    }

    /// The body's shape on a screen, which says how big it is: a board there is as big as a board.
    private func shape(on screen: NSScreen?) -> BodyShape {
        var pointsPerMM = 0.0
        if let screen, let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID {
            let mm = CGDisplayScreenSize(id).width
            if mm > 0 { pointsPerMM = screen.frame.width / mm }
        }
        return BodyShape(pointsPerMM: pointsPerMM, times: times)
    }

    /// The window takes its shape for the screen it's on and the size
    /// chosen, about the middle it has.
    private func fit() {
        guard let window, let view = caseView, let web = webView else { return }
        let shape = shape(on: window.screen ?? NSScreen.main)
        view.shape = shape
        web.frame = NSRect(shape.screen)
        let frame = NSRect(x: (window.frame.midX - shape.width / 2).rounded(), y: (window.frame.midY - shape.height / 2).rounded(),
                           width: shape.width, height: shape.height)
        if frame != window.frame { window.setFrame(frame, display: true) }
        window.invalidateShadow()
        moved()
    }

    /// Says where the body is now (`place`): the middle of its screen, in
    /// the display coordinates the pointer is read in (`Anchor`), and
    /// nowhere while it's put away.
    private func moved() {
        guard let window, window.isVisible, let view = caseView, let main = NSScreen.screens.first,
              let id = (window.screen ?? main).deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else {
            return Self.place.set(nil)
        }
        let screen = view.shape.screen
        Self.place.set(Anchor(x: window.frame.minX + screen.x + screen.width / 2,
                              y: main.frame.maxY - (window.frame.minY + screen.y + screen.height / 2),
                              display: AlongSignals.rect(CGDisplayBounds(id)), onScreen: true))
    }

    /// Put down, it's wholly on a screen, clear of the menu bar and the
    /// Dock (`BodyShape.kept`): the one its middle is on, or the nearest
    /// when the display it was left on is gone.
    fileprivate func settle() {
        guard let window else { return }
        let screens = NSScreen.screens.map(\.visibleFrame).map { BodyShape.Rect(x: $0.minX, y: $0.minY, width: $0.width, height: $0.height) }
        let frame = window.frame
        let kept = BodyShape.kept(BodyShape.Rect(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height), on: screens)
        if NSRect(kept) != frame { window.setFrame(NSRect(kept), display: true) }
    }

    /// A display came or went, or changed its size: it takes the size of
    /// a board on the one it's on now, and is wholly on it.
    @objc private func displaysChanged() {
        fit()
        settle()
    }

    func windowDidMove(_ notification: Notification) { moved() }

    /// Another screen has other points to the millimetre.
    func windowDidChangeScreen(_ notification: Notification) { fit() }

    private func load() {
        guard let webView, let url = URL(string: "\(Self.scheme)://board/desk.html") else { return }
        webView.load(URLRequest(url: url))
    }

    /// Put away, its board goes with it, as a board unplugged.
    func windowWillClose(_ notification: Notification) {
        unplug()
        Self.place.set(nil)
        NotificationCenter.default.removeObserver(self, name: NSApplication.didChangeScreenParametersNotification, object: nil)
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: "board")
        webView?.navigationDelegate = nil
        webView = nil
        caseView = nil
        window = nil
        faceDown = false
    }

    private func unplug() {
        guard on else { return }
        on = false
        focusDesk?(nil)
        AgendaController.shared.disconnect()
        focused = false
        canFocus = false
        link?.plugged(false)
    }

    // MARK: The hand on it

    /// A finger on the panel, so far across and down it (0 to 1), or lifted.
    fileprivate func finger(_ at: (x: Double, y: Double)?) {
        if let at { page("window.touch(x, y)", ["x": at.x, "y": at.y]) }
        else { page("window.release()") }
    }

    /// The button on its side, BOOT.
    fileprivate func button(_ down: Bool) { page("window.boot(down)", ["down": down]) }

    /// The whole board moved: picked up, shaken, put down (`Carry.Move`) or
    /// thumped, as the page's `Hand` plays them to the motion sensor.
    fileprivate func hand(_ move: String) { page("window.hand(move)", ["move": move]) }

    /// Turned over onto its face (do not disturb, the board says), or back up.
    @objc fileprivate func turnOver() { lie(faceDown: !faceDown) }

    private func lie(faceDown down: Bool) {
        faceDown = down
        AgendaController.shared.allow(on && isShown && !down && desks?.agendaAllowed == true)
        caseView?.faceDown = down
        webView?.isHidden = down
        page("window.hand('face', down)", ["down": down])
    }

    /// What a right click on it offers.
    func menu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: faceDown ? "Turn face up" : "Turn face down", action: #selector(turnOver), keyEquivalent: "").target = self
        let crew = menu.addItem(withTitle: "Show all threads", action: #selector(switchCrew), keyEquivalent: "")
        crew.target = self
        crew.state = crewEnabled ? .on : .off
        if crewEnabled && !faceDown {
            let views = NSMenu()
            views.autoenablesItems = false
            let current: ThreadView = focused ? .focus : automatic ? .auto : .fleet
            for mode in ThreadView.allCases {
                let item = views.addItem(withTitle: mode.rawValue.capitalized, action: #selector(chooseView(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = mode.rawValue
                item.toolTip = mode.hint
                item.state = mode == current ? .on : .off
                item.isEnabled = mode != .focus || canFocus
            }
            menu.addItem(withTitle: "Thread view", action: nil, keyEquivalent: "").submenu = views
            if let rows = desks?.rows, !rows.isEmpty {
                let names = NSMenu()
                for row in rows {
                    let title = "\(row.shortName)   ·   \(row.title.prefix(50))"
                    let item = names.addItem(withTitle: title, action: #selector(editDesk(_:)), keyEquivalent: "")
                    item.target = self
                    item.tag = row.id
                    item.toolTip = row.title
                }
                menu.addItem(withTitle: "Rename desk", action: nil, keyEquivalent: "").submenu = names
            }
            let preview = NSMenu()
            preview.autoenablesItems = false
            for (tag, title, hint) in [
                (-1, "Auto close-ups", "Watch four desks take turns in a silent preview."),
                (-2, "Waiting for you", "Watch an unanswered request come back twice in a silent preview.")
            ] {
                let item = preview.addItem(withTitle: title, action: #selector(previewDesks(_:)), keyEquivalent: "")
                item.target = self
                item.tag = tag
                item.toolTip = hint
                item.isEnabled = (desks?.waiting ?? 0) == 0 && desks?.previewID == nil
                    && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            }
            for count in [1, 5, 9, 0] {
                let title = count == 0 ? "Return to live threads" : count == 1 ? "1 thread" : "\(count) threads"
                let item = preview.addItem(withTitle: title, action: #selector(previewDesks(_:)), keyEquivalent: "")
                item.target = self
                item.tag = count
            }
            menu.addItem(withTitle: "Preview threads", action: nil, keyEquivalent: "").submenu = preview
        }
        if !faceDown, previewReaction != nil {
            let samples = NSMenu()
            samples.autoenablesItems = false
            for kind in Runtime.ReactionPreview.allCases {
                let item = samples.addItem(withTitle: kind.title, action: #selector(tryReaction(_:)), keyEquivalent: "")
                item.target = self
                item.tag = kind.rawValue
                item.isEnabled = (desks?.waiting ?? 0) == 0 && desks?.previewID == nil
                    && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                item.toolTip = "Play one example on this Mac. Choose again for a different one."
            }
            menu.addItem(withTitle: "Preview reactions", action: nil, keyEquivalent: "").submenu = samples
        }
        menu.addItem(withTitle: "Mail, Calendar and Reminders…", action: #selector(reviewSources), keyEquivalent: "").target = self
        let sizes = NSMenu()
        for (index, size) in BodyShape.sizes.enumerated() {
            let item = sizes.addItem(withTitle: size.name, action: #selector(resize(_:)), keyEquivalent: "")
            item.target = self
            item.tag = index
            item.state = size.times == times ? .on : .off
        }
        menu.addItem(withTitle: "Size", action: nil, keyEquivalent: "").submenu = sizes
        menu.addItem(.separator())
        menu.addItem(withTitle: "Put \(name()) away", action: #selector(putAway), keyEquivalent: "").target = self
        return menu
    }

    @objc private func reviewSources() { CalendarReview.shared.show() }

    @objc private func resize(_ item: NSMenuItem) {
        times = BodyShape.sizes[item.tag].times
        fit()
        settle()
    }

    @objc private func editDesk(_ item: NSMenuItem) {
        guard let row = desks?.rows.first(where: { $0.id == item.tag }) else { return }
        let alert = NSAlert()
        alert.messageText = "Rename this desk"
        alert.informativeText = "\(row.title)\n\nOnly Boop uses this name. Up to 10 narrow or 5 wide characters fit."
        let field = NSTextField(string: row.shortName)
        field.frame = NSRect(x: 0, y: 0, width: 270, height: 24)
        field.setAccessibilityLabel("Desk name")
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Use automatic name")
        NSApp.activate(ignoringOtherApps: true)
        while true {
            switch alert.runModal() {
            case .alertFirstButtonReturn:
                guard let name = Core.shortDeskName(field.stringValue) else {
                    alert.informativeText = "Choose a name with letters or numbers."
                    continue
                }
                if name != field.stringValue {
                    field.stringValue = name
                    alert.informativeText = "This is how the name will fit. Save it or choose a shorter name."
                    continue
                }
                renameDesk?(row.id, name)
            case .alertThirdButtonReturn: renameDesk?(row.id, nil)
            default: break
            }
            return
        }
    }

    @objc private func putAway() { window?.close() }

    // MARK: The page

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else { return }
        if let token = body["agendaSeen"] as? Int {
            AgendaController.shared.seen(token, open: false)
        } else if let token = body["agendaOpen"] as? Int {
            AgendaController.shared.seen(token, open: true)
        } else if let line = body["line"] as? String {
            link?.heard(line)
        } else if let pinned = body["focus"] as? Bool, let available = body["canFocus"] as? Bool {
            canFocus = on && crewEnabled && available
            focused = canFocus && pinned
        } else if let id = body["focusDesk"] as? Int {
            let visible = on && crewEnabled && id > 0 && desks?.rows.contains(where: { $0.id == id }) == true
            focusDesk?(visible ? id : nil)
        } else if let id = body["desk"] as? Int, let kind = body["pet"] as? String,
                  let touch = Touch(rawValue: kind), touch == .poke || touch == .stroke,
                  on, crewEnabled, !faceDown, desks?.rows.contains(where: { $0.id == id }) == true {
            petDesk?(id, touch, body["face"] as? String)
        } else if let power = body["power"] as? Bool {
            // A reset is a power-on with no power-off: the cable comes out
            // and goes in again, so the app greets the board that's there now.
            if on { link?.plugged(false) }
            on = power
            if !power { focusDesk?(nil) }
            if power {
                link?.plugged(true)
                refreshCrew()
                AgendaController.shared.connect { [weak self] sign in
                    if let sign { self?.page("window.agenda?.(sign)", ["sign": sign]) }
                    else { self?.page("window.agenda?.(null)") }
                }
                AgendaController.shared.allow(isShown && desks?.agendaAllowed == true)
            } else {
                AgendaController.shared.disconnect()
            }
            // A board powered on lies face up (the page's `Hand`).
            if faceDown { lie(faceDown: false) }
        } else if let text = body["log"] as? String {
            log("board window: \(text)")
        }
    }

    /// WebKit ended the page's process: the board went with it, so it's
    /// loaded again, a new power-on.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        unplug()
        load()
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        decisionHandler(action.request.url?.scheme == Self.scheme ? .allow : .cancel)
    }

    /// The page's files, from its folder and nowhere else.
    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let folder = Self.folder, let url = task.request.url else { return task.didFailWithError(URLError(.badURL)) }
        let file = folder.appendingPathComponent(url.path).standardizedFileURL
        guard file.path.hasPrefix(folder.standardizedFileURL.path + "/"), let data = try? Data(contentsOf: file) else {
            return task.didFailWithError(URLError(.fileDoesNotExist))
        }
        let type = switch file.pathExtension {
        case "html": "text/html; charset=utf-8"
        case "js": "text/javascript"
        case "wasm": "application/wasm"
        case "png": "image/png"
        default: "application/octet-stream"
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": type, "Content-Length": String(data.count)])!
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}

/// The case round the board's screen, and the hand on it: every click on
/// the window comes here, never to the page. A press on the screen is a
/// finger on the panel, and on the button, BOOT. A press on the case takes
/// the board in a hand: dragged, it's carried there (`Carry`); knocked
/// twice, it's thumped. Lying on its face it shows its back, where every
/// press takes it, and a click turns it up again.
private final class CaseView: NSView {
    weak var owner: BoardWindow?
    var shape: BodyShape { didSet { if shape != oldValue { needsDisplay = true } } }
    var faceDown = false { didSet { needsDisplay = true } }
    var name = "" { didSet { if faceDown { needsDisplay = true } } }

    private enum Press {
        case finger
        case button
        /// The case, taken with the pointer at a place on the displays
        /// (`place`) and the window at another.
        case hand(Carry, from: NSPoint, window: NSPoint)
    }
    private var press: Press?

    init(shape: BodyShape) {
        self.shape = shape
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("not from a nib") }

    // MARK: The hand

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func menu(for event: NSEvent) -> NSMenu? { owner?.menu() }

    /// Where the pointer was at an event, in the displays' coordinates, y
    /// down: the event's own place, which the window moving under the
    /// pointer doesn't shift.
    private func place(_ event: NSEvent) -> NSPoint {
        if let at = event.cgEvent?.location { return at }
        let at = NSEvent.mouseLocation
        return NSPoint(x: at.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - at.y)
    }

    /// How far across and down the panel a place in the view is.
    private func onPanel(_ p: NSPoint) -> (x: Double, y: Double) {
        ((p.x - shape.screen.x) / shape.screen.width, 1 - (p.y - shape.screen.y) / shape.screen.height)
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        switch shape.part(atX: p.x, y: p.y) {
        case .button:
            press = .button
            needsDisplay = true
            owner?.button(true)
        case .screen where !faceDown:
            press = .finger
            owner?.finger(onPanel(p))
        case .screen, .edge:
            let at = place(event)
            press = .hand(Carry(x: at.x, y: at.y), from: at, window: window?.frame.origin ?? .zero)
        case .outside:
            press = nil
        }
    }

    override func mouseDragged(with event: NSEvent) {
        switch press {
        case .finger:
            let p = convert(event.locationInWindow, from: nil)
            // Past the panel's edge, the finger has left it.
            guard shape.part(atX: p.x, y: p.y) == .screen else {
                press = nil
                owner?.finger(nil)
                return
            }
            owner?.finger(onPanel(p))
        case .hand(var carry, let from, let origin):
            let at = place(event)
            let moves = carry.moved(x: at.x, y: at.y, at: Int64(event.timestamp * 1000))
            press = .hand(carry, from: from, window: origin)
            if carry.lifted { window?.setFrameOrigin(NSPoint(x: origin.x + at.x - from.x, y: origin.y - (at.y - from.y))) }
            for move in moves { owner?.hand(move.rawValue) }
        case .button, nil:
            break
        }
    }

    override func mouseUp(with event: NSEvent) {
        switch press {
        case .finger:
            owner?.finger(nil)
        case .button:
            needsDisplay = true
            owner?.button(false)
        case .hand(let carry, _, _):
            if let move = carry.ended() {
                owner?.hand(move.rawValue)
                owner?.settle()
            } else if faceDown {
                owner?.turnOver()
            } else if event.clickCount == 2 {
                owner?.hand("thump")
            }
        case nil:
            break
        }
        press = nil
    }

    // MARK: The case

    override func draw(_ dirtyRect: NSRect) {
        // The button, half under the case, and further in while it's pressed.
        var button = NSRect(shape.button)
        if case .button = press { button.origin.x -= button.width / 4 }
        NSColor(white: 0.27, alpha: 1).setFill()
        NSBezierPath(roundedRect: button, xRadius: 2, yRadius: 2).fill()
        // The case, lit from above.
        let body = NSBezierPath(roundedRect: NSRect(shape.body), xRadius: shape.bodyCorner, yRadius: shape.bodyCorner)
        NSGradient(starting: NSColor(white: 0.17, alpha: 1), ending: NSColor(white: 0.11, alpha: 1))?.draw(in: body, angle: -90)
        guard !faceDown else {
            // Its back, with its name on it.
            let words = NSAttributedString(string: name, attributes: [
                .font: NSFont.systemFont(ofSize: (shape.body.height * 0.1).rounded(), weight: .semibold),
                .foregroundColor: NSColor(white: 0.3, alpha: 1),
            ])
            let size = words.size()
            return words.draw(at: NSPoint(x: shape.body.x + (shape.body.width - size.width) / 2, y: shape.body.y + (shape.body.height - size.height) / 2))
        }
        // The black glass over the panel.
        NSColor.black.setFill()
        NSBezierPath(roundedRect: NSRect(shape.glass), xRadius: shape.glassCorner, yRadius: shape.glassCorner).fill()
    }
}

private extension NSRect {
    init(_ r: BodyShape.Rect) { self.init(x: r.x, y: r.y, width: r.width, height: r.height) }
}

/// The board window's USB, as a transport: what the board says comes in,
/// what the app sends goes to it, and it's up while the board is on and
/// the window open. Made each time the simulator is chosen.
final class BoardLink: Transport, @unchecked Sendable {
    let name = "simulator"
    var trouble: TransportTrouble? { nil }
    private let lock = NSLock()
    private var onLine: (@Sendable (String) -> Void)?
    private var onConnection: (@Sendable (Bool) -> Void)?
    private var up = false

    func start(onLine: @escaping @Sendable (String) -> Void, onConnection: @escaping @Sendable (Bool) -> Void) {
        lock.withLock {
            self.onLine = onLine
            self.onConnection = onConnection
        }
        DispatchQueue.main.async { BoardWindow.shared.attach(self) }
    }

    func send(_ line: String) {
        DispatchQueue.main.async { BoardWindow.shared.send(line, from: self) }
    }

    /// Plugs the board in afresh.
    func reconnect() {
        plugged(false)
        DispatchQueue.main.async { BoardWindow.shared.replug(self) }
    }

    func stop() {
        let dropped = lock.withLock { () -> (@Sendable (Bool) -> Void)? in
            defer { onLine = nil; onConnection = nil; up = false }
            return up ? onConnection : nil
        }
        dropped?(false)
        DispatchQueue.main.async { BoardWindow.shared.detach(self) }
    }

    /// A line the board said.
    func heard(_ line: String) { lock.withLock { onLine }?(line) }

    /// The board was plugged in or out: on, or off, a reset, the window closed.
    func plugged(_ on: Bool) {
        let changed = lock.withLock { () -> (@Sendable (Bool) -> Void)? in
            guard up != on else { return nil }
            up = on
            return onConnection
        }
        changed?(on)
    }
}
