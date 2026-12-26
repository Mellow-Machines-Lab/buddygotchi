import AppKit
import BoopKit
import Combine
import SwiftUI

/// What the stack is doing now that isn't your agents': what you point at,
/// what's open, and where it's being dragged.
@MainActor
final class StackState: ObservableObject {
    @Published var places = StackPlaces([])
    @Published var left = false
    @Published var pointed: String?
    /// The pointer is on the bar, so it's open: every full name, and what
    /// each is at.
    @Published var open = false
    /// The agents under "+5" are listed beside it.
    @Published var moreOpen = false
    /// The agent whose words show in a bubble: one that has just asked for
    /// you, or has just finished.
    @Published var saying: String?
    /// An agent's limit, told once in a bubble of its own.
    @Published var limit: LimitsSource.Standing?
    /// Being dragged, leaning into it.
    @Published var dragging = false
    /// A full-screen app is in front: only who asks for you peeks in.
    @Published var peeking = false

    /// What the second window shows now: what you opened, everyone while you
    /// point at the bar, or who has something to say.
    var beside: StackBeside.Says? {
        guard !dragging, !peeking else { return nil }
        if moreOpen, !places.more.isEmpty { return .more(places.more) }
        func session(_ key: String?) -> SessionSummary? { key.flatMap { key in places.shown.first { $0.key == key } } }
        if open { return .open }
        // Two that ask say so once, beside the first.
        let asking = places.asking
        if let one = session(saying), one.needsYou, asking.count > 1 { return .bubble(asking[0], asking: asking.count) }
        if let session = session(saying) { return .bubble(session) }
        return limit.flatMap { l in places.shown.first { $0.agent == l.agent.rawValue }.map { .limit(l, at: $0.key) } }
    }
}

/// It takes a click while another app is in front: the stack never is.
private final class StackHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Your agents down one side of the screen, a small Boop each (`StackView`):
/// a window at the screen's edge, over every space, which never takes the
/// keyboard. What it says beside the bar, and the bar opened, is a second
/// window, so the bar's own never changes size or place under the pointer. In a full-screen app it's away
/// until you push the pointer against its edge, or an agent needs you.
@MainActor
final class StackWindow {
    private let model: AppModel
    let state = StackState()
    private let openSettings: () -> Void, openWindow: () -> Void
    private(set) var panel: NSPanel?
    private(set) var side: (panel: NSPanel, host: NSHostingView<StackBeside>, says: StackBeside.Says)?
    /// It's fading out.
    private var sideLeaves = false
    private var leaving: Task<Void, Never>?
    private var landing: (panel: NSPanel, host: NSHostingView<StackLanding>)?
    /// Whether an app fills the screen, and when that was last looked at.
    private var full = (now: false, at: Date.distantPast)
    private var watching: Set<AnyCancellable> = []
    private var bubble: Task<Void, Never>?
    private var changing: (at: Date, task: Task<Void, Never>)?
    /// The requests and finishes that have had their bubble.
    private var said: Set<String> = []
    /// The limits that have had theirs.
    private var limitsSaid: Set<String> = []
    /// The agents whose bubble waits its turn.
    private var queue: [String] = []
    private var dragFrom: (mouse: NSPoint, frame: NSRect)?
    private var pointer: Any?
    private var reveal: Task<Void, Never>?
    private var revealed = false
    private var clicks: Any?

    /// How long an agent that needs you says so in words; it stays out after.
    private static let askingFor: Duration = .seconds(60)
    /// How long a name stays once the pointer has left the bar: past the
    /// edge and back is no reason to blink.
    private static let leavesIn: Duration = .milliseconds(120)
    /// From the bar to what's beside it.
    private static let apart: CGFloat = 8
    /// Looking for a full-screen app reads every window on the screen, so
    /// between two spaces or apps it's done no more often than this.
    private static let fullFor: TimeInterval = 2

    init(model: AppModel, openSettings: @escaping () -> Void, openWindow: @escaping () -> Void) {
        (self.model, self.openSettings, self.openWindow) = (model, openSettings, openWindow)
        let center = NotificationCenter.default, spaces = NSWorkspace.shared.notificationCenter
        center.publisher(for: NSApplication.didChangeScreenParametersNotification).sink { [weak self] _ in self?.update() }.store(in: &watching)
        spaces.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)
            .merge(with: spaces.publisher(for: NSWorkspace.didActivateApplicationNotification))
            // The space is on its way in as this comes.
            .debounce(for: .milliseconds(250), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.revealed = false; self?.full.at = .distantPast; self?.update() }.store(in: &watching)
        // The window follows what it shows, once that's settled.
        state.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] in self?.place() }.store(in: &watching)
        state.$moreOpen.removeDuplicates().sink { [weak self] in self?.closesOutside($0) }.store(in: &watching)
        // Once you look away it may have nothing left to show.
        state.$pointed.debounce(for: .milliseconds(300), scheduler: DispatchQueue.main)
            .sink { [weak self] in if $0 == nil { self?.update() } }.store(in: &watching)
    }

    // MARK: What it shows

    /// The latest status, the settings' switch, or another space.
    func update() {
        // In your hand it stays as it is. Let go with no word of it, it lands.
        if dragFrom != nil {
            if NSEvent.pressedMouseButtons == 0 { drop() }
            return
        }
        guard let status = model.latest, status.settings.stack.on, let screen = NSScreen.screens.first,
              case let places = StackPlaces(status.sessions, finished: model.news.unseen, before: state.places, held: state.pointed,
                                               follows: status.followed?.key), !places.shown.isEmpty else {
            watchEdge(false)
            return hide()
        }
        let settings = status.settings.stack
        if places != state.places {
            // A new word for what one does is no reason to move.
            func stands(_ p: StackPlaces) -> [String] { p.shown.map { "\($0.key) \($0.status) \($0.needsYou)" } + ["\(p.more.count)"] }
            withAnimation(stands(places) == stands(state.places) ? nil : .boopPop) { state.places = places }
        }
        changes(at: places.changesAt)
        if settings.left != state.left { state.left = settings.left }
        // What was open for agents that have gone goes with them.
        if state.moreOpen, places.more.isEmpty { state.moreOpen = false }
        if let key = state.pointed, !places.shown.contains(where: { $0.key == key }) { state.pointed = nil }
        speak(status)

        if Date().timeIntervalSince(full.at) > Self.fullFor { full = (Self.isFullScreen(screen), Date()) }
        watchEdge(full.now)
        let peeks = full.now && !revealed
        if peeks != state.peeking { state.peeking = peeks }
        guard !peeks || places.shown.contains(where: \.needsYou) else { return hide() }
        show()
        speakOfLimits(status)
    }

    /// Looks again at `at`, when one that rests gives up its place.
    private func changes(at: Date?) {
        guard at != changing?.at else { return }
        changing?.task.cancel()
        changing = at.map { at in
            (at, Task { [weak self] in
                try? await Task.sleep(for: .seconds(max(0, at.timeIntervalSinceNow) + 0.1))
                guard !Task.isCancelled else { return }
                self?.changing = nil
                self?.update()
            })
        }
    }

    /// An agent low on its limit, once no other bubble shows.
    private func speakOfLimits(_ status: Runtime.Status) {
        guard state.limit == nil, state.saying == nil, !state.peeking,
              let next = status.limits.first(where: { l in
                  (l.stage == .low || l.stage == .fast) && !limitsSaid.contains(l.key) && state.places.shown.contains { $0.agent == l.agent.rawValue }
              }) else { return }
        limitsSaid.insert(next.key)
        withAnimation(.boopPop) { state.limit = next }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(AgentNews.limitFor))
            withAnimation(.boopSettle) { self?.state.limit = nil }
        }
    }

    /// Who has just asked for you, or finished, says so in a bubble: one at
    /// a time, who asks first.
    private func speak(_ status: Runtime.Status) {
        func id(_ s: SessionSummary) -> String { "\(s.key) \(s.wantsSignIn ? "signed out" : s.needsYou ? "asks \(s.request ?? 0)" : "ended \(s.finish?.at.timeIntervalSince1970 ?? 0)")" }
        let now = (status.sessions.filter(\.needsYou) + model.news.finished(in: status.sessions))
            .filter { s in state.places.shown.contains { $0.key == s.key } }
        let fresh = now.filter { !said.contains(id($0)) }
        said = Set(now.map(id))
        queue = (queue + fresh.map(\.key)).filter(hasNews)
        let interrupts = fresh.contains(where: \.needsYou) && state.saying.map(asks) != true
        if interrupts || state.saying.map(hasNews) != true { sayNext() }
    }

    /// It still asks, or its finish is still unseen.
    private func hasNews(_ key: String) -> Bool { asks(key) || model.news.unseen.contains(key) }
    private func asks(_ key: String) -> Bool { state.places.shown.contains { $0.key == key && $0.needsYou } }

    private func sayNext() {
        // The rest that ask have been in the one bubble with it.
        if let was = state.saying, asks(was) { queue.removeAll(where: asks) }
        let next = queue.first(where: asks) ?? queue.first
        queue.removeAll { $0 == next }
        guard next != nil || state.saying != nil else { return }
        withAnimation(next == nil ? .boopSettle : .boopPop) { state.saying = next }
        bubble?.cancel()
        guard let next else { return }
        let long = asks(next)
        bubble = Task { [weak self] in
            try? await Task.sleep(for: long ? Self.askingFor : .seconds(AgentNews.showFor))
            if !Task.isCancelled { self?.sayNext() }
        }
    }

    // MARK: The window

    private func show() {
        if panel == nil {
            let panel = NSPanel.floating()
            panel.collectionBehavior.formUnion([.stationary, .ignoresCycle])
            panel.becomesKeyOnlyIfNeeded = true
            let host = StackHost(rootView: StackView(model: model, state: state, stack: self))
            host.sizingOptions = []
            panel.contentView = host
            self.panel = panel
        }
        place()
        if panel?.isVisible != true { panel?.orderFrontRegardless() }
    }

    /// Nothing pointed at, nothing open.
    private func close() { (state.open, state.pointed, state.moreOpen) = (false, nil, false) }

    private func hide() {
        guard panel?.isVisible == true else { return }
        close()
        panel?.orderOut(nil)
        placeSide()
    }

    /// At its edge, the bar in the window's middle, and what it says beside it.
    private func place() {
        defer { placeSide() }
        guard let panel, dragFrom == nil, let screen = NSScreen.screens.first, let settings = model.latest?.settings.stack else { return }
        let size = StackView.size(state), area = screen.visibleFrame
        let bar = StackView.barHeight(state.places)
        let half = min(area.height, bar + 32) / 2
        let middle = min(max(area.maxY - area.height * settings.height, area.minY + half), area.maxY - half)
        let frame = NSRect(x: settings.left ? screen.frame.minX : screen.frame.maxX - size.width, y: middle - size.height / 2,
                           width: size.width, height: size.height).integral
        if panel.frame != frame { panel.setFrame(frame, display: true) }
    }

    /// What's beside the bar, level with its place, wholly on the screen; or
    /// the bar opened, over the bar.
    private func placeSide() {
        // In your hand: a drag that began on the open bar is still that
        // window's, so it's only out of sight.
        if dragFrom != nil {
            side?.panel.alphaValue = 0
            return
        }
        guard let panel, panel.isVisible, let says = state.beside, let screen = NSScreen.screens.first,
              let i = says.key == nil ? state.places.shown.count : state.places.shown.firstIndex(where: { $0.key == says.key }) else {
            return leaveSide()
        }
        if side == nil {
            let made = NSPanel.floating(), host = StackHost(rootView: StackBeside(model: model, says: says, stack: self))
            made.collectionBehavior.formUnion([.stationary, .ignoresCycle])
            made.becomesKeyOnlyIfNeeded = true
            // Its words give the window its size: with no sizing at all,
            // `fittingSize` is zero and nothing shows.
            host.sizingOptions = .intrinsicContentSize
            made.contentView = host
            made.animationBehavior = .none
            side = (made, host, says)
        } else if side?.says != says {
            side?.host.rootView = StackBeside(model: model, says: says, stack: self)
            side?.says = says
        }
        guard let (beside, host, _) = side else { return }
        let size = host.fittingSize, area = screen.visibleFrame, isOpen = says == .open
        let away = isOpen ? 0 : StackView.bar + Self.apart - StackBeside.margin
        let middle = panel.frame.midY + StackView.barHeight(state.places) / 2 - (isOpen ? StackView.barHeight(state.places) / 2 : StackView.middle(of: i, in: state.places))
        let y = isOpen ? middle - size.height / 2
            : min(max(middle - size.height / 2, area.minY + Self.apart - StackBeside.margin), area.maxY - Self.apart + StackBeside.margin - size.height)
        let frame = NSRect(x: state.left ? screen.frame.minX + away : screen.frame.maxX - away - size.width, y: y,
                           width: size.width, height: size.height).integral
        if beside.frame != frame { beside.setFrame(frame, display: true) }
        // Words alone take no clicks: what's under them does.
        beside.ignoresMouseEvents = !says.isClicked
        guard !beside.isVisible || sideLeaves else { return }
        // Opened, it starts as the bar it covers and grows out of it.
        if !beside.isVisible { beside.alphaValue = isOpen ? 1 : 0 }
        sideLeaves = false
        beside.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.12; beside.animator().alphaValue = 1 }
    }

    /// It fades, and takes no more clicks as it goes.
    private func leaveSide() {
        guard let beside = side?.panel, beside.isVisible, !sideLeaves else { return }
        sideLeaves = true
        beside.ignoresMouseEvents = true
        NSAnimationContext.runAnimationGroup { $0.duration = 0.15; beside.animator().alphaValue = 0 } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.sideLeaves else { return }
                self.sideLeaves = false
                beside.orderOut(nil)
            }
        }
    }

    // MARK: The pointer on it

    /// Where the pointer is on the bar, down from its top, or nil once a
    /// window says it has left it.
    func point(_ at: CGPoint?) {
        guard dragFrom == nil else { return }
        guard let at, let i = StackView.place(at: at.y, in: state.places) else {
            guard state.open, leaving == nil else { return }
            leaving = Task { [weak self] in
                // One window opening over the other says so too, with the
                // pointer still there: only where it is counts.
                repeat {
                    try? await Task.sleep(for: Self.leavesIn)
                    guard !Task.isCancelled else { return }
                } while self?.isPointedAt == true
                guard let self else { return }
                leaving = nil
                (state.open, state.pointed) = (false, nil)
            }
            return
        }
        leaving?.cancel()
        leaving = nil
        // "+N" has no name to say.
        let key = i < state.places.shown.count ? state.places.shown[i].key : nil
        if state.pointed != key { state.pointed = key }
        if !state.open { state.open = true }
    }

    /// The pointer is on the bar, as wide as it is now.
    private var isPointedAt: Bool {
        guard let panel, panel.isVisible, let screen = NSScreen.screens.first else { return false }
        let wide = state.beside == .open ? StackView.openBar : StackView.bar, tall = StackView.barHeight(state.places)
        // Up to the screen's own edge, where the pointer stops.
        return NSRect(x: state.left ? screen.frame.minX - 1 : screen.frame.maxX - wide, y: panel.frame.midY - tall / 2, width: wide + 1, height: tall)
            .contains(NSEvent.mouseLocation)
    }

    /// A click on an agent goes to it, or, when Boop can't take you there,
    /// to Boop's own window, which says where it is.
    func press(_ session: SessionSummary) {
        close()
        if session.target == nil {
            model.saw(session)
            openWindow()
        } else {
            model.open(session)
        }
        update()
    }

    func pressMore() {
        state.open = false
        state.moreOpen.toggle()
    }

    /// The rest of a long "+N" list: the window has everyone.
    func pressAll() {
        close()
        openWindow()
        update()
    }

    // MARK: Moving it

    /// A drag moves it under the pointer; let go, it lands on the nearer side.
    /// `pressed` is where in its window the drag began, the bar's own or the
    /// `open` one's: a quick one is far along by the time it's known for a
    /// drag, and the bar has to catch up.
    func drag(from pressed: CGPoint, open: Bool = false) {
        let mouse = NSEvent.mouseLocation
        guard let panel, let screen = NSScreen.screens.first else { return }
        if dragFrom == nil {
            let from = (open ? side?.panel : panel)?.frame ?? panel.frame
            let began = NSPoint(x: from.minX + pressed.x, y: from.maxY - pressed.y)
            (state.moreOpen, state.open, state.pointed, state.saying) = (false, false, nil, nil)
            // As it is with nothing beside it, before it leaves its edge.
            place()
            dragFrom = (began, panel.frame)
            withAnimation(.boopPop) { state.dragging = true }
        }
        guard let from = dragFrom else { return }
        panel.setFrameOrigin(NSPoint(x: from.frame.minX + mouse.x - from.mouse.x, y: from.frame.minY + mouse.y - from.mouse.y))
        showLanding(on: panel.frame.midX < screen.frame.midX, over: panel.frame, screen)
    }

    func drop() {
        guard let panel, dragFrom != nil, let screen = NSScreen.screens.first else { return }
        let area = screen.visibleFrame, left = panel.frame.midX < screen.frame.midX
        let height = Double((area.maxY - panel.frame.midY) / area.height)
        landing?.panel.orderOut(nil)
        withAnimation(.boopPop) { state.dragging = false }
        state.left = left
        dragFrom = nil
        model.change { ($0.stack.left, $0.stack.height) = (left, height) }
        place()
    }

    /// Where it would land, a dashed shape at that edge.
    private func showLanding(on left: Bool, over frame: NSRect, _ screen: NSScreen) {
        let (panel, host) = landing ?? (NSPanel.floating(), NSHostingView(rootView: StackLanding(left: left)))
        if landing == nil {
            panel.contentView = host
            panel.ignoresMouseEvents = true
            landing = (panel, host)
        }
        if host.rootView.left != left { host.rootView = StackLanding(left: left) }
        let bar = StackView.barHeight(state.places)
        panel.setFrame(NSRect(x: left ? screen.frame.minX : screen.frame.maxX - StackView.bar, y: frame.midY - bar / 2, width: StackView.bar, height: bar), display: true)
        if !panel.isVisible { panel.order(.below, relativeTo: self.panel?.windowNumber ?? 0) }
    }

    // MARK: Its menu

    func showMenu() {
        let menu = NSMenu(), left = state.left
        menu.addHush(model)
        menu.add(left ? "Move to the right" : "Move to the left") { [model] in model.change { $0.stack.left = !left } }
        menu.add("Hide the sidebar") { [model] in model.change { $0.stack.on = false } }
        menu.addItem(.separator())
        menu.add("Settings\u{2026}") { [openSettings] in openSettings() }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    /// A click in another app closes the list under "+5".
    private func closesOutside(_ on: Bool) {
        if let clicks { NSEvent.removeMonitor(clicks) }
        clicks = !on ? nil : NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.state.moreOpen = false }
        }
    }

    // MARK: Full screen

    /// Whether an app fills `screen`: one of its windows covers it to the
    /// foot, and the menu bar is away.
    private static func isFullScreen(_ screen: NSScreen) -> Bool {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        var covered = false
        for window in list {
            guard let layer = window[kCGWindowLayer as String] as? Int,
                  let bounds = (window[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }) else { continue }
            if layer == Int(CGWindowLevelForKey(.mainMenuWindow)), bounds.minX == 0, bounds.minY >= 0, bounds.width >= screen.frame.width { return false }
            if layer == 0, bounds.minX <= 0, bounds.width >= screen.frame.width, bounds.maxY >= screen.frame.height,
               bounds.minY <= max(screen.safeAreaInsets.top, 1) { covered = true }
        }
        return covered
    }

    /// In a full-screen app, the pointer pushed against the stack's edge
    /// for a moment brings it in, and it goes once you've left it.
    private func watchEdge(_ full: Bool) {
        guard full != (pointer != nil) else { return }
        if let pointer { NSEvent.removeMonitor(pointer) }
        pointer = nil
        guard full else { return revealed = false }
        pointer = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in MainActor.assumeIsolated { self?.pointerMoved() } }
    }

    private func pointerMoved() {
        guard let screen = NSScreen.screens.first else { return }
        let x = NSEvent.mouseLocation.x, away = state.left ? x - screen.frame.minX : screen.frame.maxX - x
        let wants = revealed ? away < StackView.size(state).width + 40 : away <= 1
        guard wants != revealed else {
            reveal?.cancel()
            return reveal = nil
        }
        guard reveal == nil else { return }
        reveal = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(wants ? 200 : 600))
            guard !Task.isCancelled, let self else { return }
            reveal = nil
            revealed = wants
            update()
        }
    }
}
