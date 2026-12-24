import AppKit
import BoopKit
import Combine
import SwiftUI

/// What the stack is doing now that isn't your agents': what you point at,
/// what's open, and where it's being dragged.
@MainActor
final class StackState: ObservableObject {
    /// What's open beside a place: an agent's card, or the ones under "+5".
    enum Open: Equatable { case card(String), more }

    @Published var places = StackPlaces([])
    @Published var left = false
    @Published var pointed: String?
    @Published var open: Open?
    /// The agent whose words show in a bubble: one that has just asked for
    /// you, or has just finished.
    @Published var saying: String?
    /// The places are in the lower half of the screen, so what opens beside
    /// one goes up from it.
    @Published var low = false
    /// Being dragged, leaning into it.
    @Published var dragging = false
    /// A full-screen app is in front: only who asks for you peeks in.
    @Published var peeking = false

    /// Something's beside the bar, so the window needs the room.
    var isWide: Bool { pointed != nil || open != nil || saying != nil || peeking }
}

/// It takes a click while another app is in front: the stack never is.
private final class StackHost: NSHostingView<StackView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Your agents down one side of the screen, a small Boop each (`StackView`):
/// a window at the screen's edge no larger than what it shows, over every
/// space, which never takes the keyboard. In a full-screen app it's away
/// until you push the pointer against its edge, or an agent needs you.
@MainActor
final class StackWindow {
    private let model: AppModel
    let state = StackState()
    private let openSettings: () -> Void
    private(set) var panel: NSPanel?
    private var landing: (panel: NSPanel, host: NSHostingView<StackLanding>)?
    /// Whether an app fills the screen, and when that was last looked at.
    private var full = (now: false, at: Date.distantPast)
    private var watching: Set<AnyCancellable> = []
    private var bubble: Task<Void, Never>?
    /// The requests and finishes that have had their bubble.
    private var said: Set<String> = []
    /// The agents whose bubble waits its turn.
    private var queue: [String] = []
    private var dragFrom: (mouse: NSPoint, frame: NSRect)?
    private var pointer: Any?
    private var reveal: Task<Void, Never>?
    private var revealed = false
    private var clicks: Any?

    /// How long an agent that needs you says so in words; it stays out after.
    private static let askingFor: Duration = .seconds(60)
    /// Looking for a full-screen app reads every window on the screen, so
    /// between two spaces or apps it's done no more often than this.
    private static let fullFor: TimeInterval = 2

    init(model: AppModel, openSettings: @escaping () -> Void) {
        (self.model, self.openSettings) = (model, openSettings)
        let center = NotificationCenter.default, spaces = NSWorkspace.shared.notificationCenter
        center.publisher(for: NSApplication.didChangeScreenParametersNotification).sink { [weak self] _ in self?.update() }.store(in: &watching)
        spaces.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)
            .merge(with: spaces.publisher(for: NSWorkspace.didActivateApplicationNotification))
            // The space is on its way in as this comes.
            .debounce(for: .milliseconds(250), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.revealed = false; self?.full.at = .distantPast; self?.update() }.store(in: &watching)
        // The window follows what it shows, once that's settled.
        state.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] in self?.place() }.store(in: &watching)
        state.$open.map { $0 != nil }.removeDuplicates().sink { [weak self] in self?.closesOutside($0) }.store(in: &watching)
        // Once you look away it may have nothing left to show.
        state.$open.map { _ in }.merge(with: state.$pointed.map { _ in }).debounce(for: .milliseconds(300), scheduler: DispatchQueue.main)
            .sink { [weak self] in if self?.held.isEmpty == true { self?.update() } }.store(in: &watching)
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
              case let places = StackPlaces(status.sessions, finished: model.news.unseen.union(held)), !places.shown.isEmpty else {
            watchEdge(false)
            return hide()
        }
        let settings = status.settings.stack
        if places != state.places {
            // A new word for what one does is no reason to move.
            func stands(_ p: StackPlaces) -> [String] { p.shown.map { "\($0.key) \($0.status) \($0.needsYou)" } + ["\(p.more.count)"] }
            withAnimation(stands(places) == stands(state.places) ? nil : .boopPop) { state.places = places }
        }
        if settings.left != state.left { state.left = settings.left }
        let low = settings.height > 0.5
        if low != state.low { state.low = low }
        // What was open for an agent that has gone goes with it.
        let here = Set(status.sessions.map(\.key))
        if case .card(let key) = state.open, !here.contains(key) { state.open = nil }
        if let key = state.pointed, !here.contains(key) { state.pointed = nil }
        speak(status)

        if Date().timeIntervalSince(full.at) > Self.fullFor { full = (Self.isFullScreen(screen), Date()) }
        watchEdge(full.now)
        let peeks = full.now && !revealed
        if peeks != state.peeking { state.peeking = peeks }
        guard !peeks || places.shown.contains(where: \.needsYou) else { return hide() }
        show()
    }

    /// The one whose card is open, or which you point at: it stays while you
    /// look, though you've seen its finish.
    private var held: [String] {
        if case .card(let key) = state.open { return [key] }
        return state.pointed.map { [$0] } ?? []
    }

    /// Who has just asked for you, or finished, says so in a bubble: one at
    /// a time, who asks first.
    private func speak(_ status: Runtime.Status) {
        func id(_ s: SessionSummary) -> String { "\(s.key) \(s.needsYou ? "asks \(s.request ?? 0)" : "ended \(s.finish?.at.timeIntervalSince1970 ?? 0)")" }
        let now = (status.sessions.filter(\.needsYou) + model.news.finished(in: status.sessions))
            .filter { s in state.places.shown.contains { $0.key == s.key } }
        let fresh = now.filter { !said.contains(id($0)) }
        said = Set(now.map(id))
        queue = (queue + fresh.map(\.key)).filter(hasNews)
        if fresh.contains(where: \.needsYou) || state.saying.map(hasNews) != true { sayNext() }
    }

    /// It still asks, or its finish is still unseen.
    private func hasNews(_ key: String) -> Bool { asks(key) || model.news.unseen.contains(key) }
    private func asks(_ key: String) -> Bool { state.places.shown.contains { $0.key == key && $0.needsYou } }

    private func sayNext() {
        let next = queue.first(where: asks) ?? queue.first
        queue.removeAll { $0 == next }
        guard next != nil || state.saying != nil else { return }
        withAnimation(next == nil ? .boopSettle : .boopPop) { state.saying = next }
        bubble?.cancel()
        guard let next else { return }
        // With another waiting its turn, no longer than a finish.
        let long = asks(next) && queue.isEmpty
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

    private func hide() {
        guard panel?.isVisible == true else { return }
        (state.pointed, state.open) = (nil, nil)
        panel?.orderOut(nil)
    }

    /// At its edge, as large as what it shows: the bar in the window's
    /// middle, so growing moves nothing.
    private func place() {
        guard let panel, dragFrom == nil, let screen = NSScreen.screens.first, let settings = model.latest?.settings.stack else { return }
        let size = StackView.size(state), area = screen.visibleFrame
        let bar = StackView.barHeight(state.places)
        let half = min(area.height, bar + 32) / 2
        let middle = min(max(area.maxY - area.height * settings.height, area.minY + half), area.maxY - half)
        let frame = NSRect(x: settings.left ? screen.frame.minX : screen.frame.maxX - size.width, y: middle - size.height / 2,
                           width: size.width, height: size.height).integral
        if panel.frame != frame { panel.setFrame(frame, display: true) }
    }

    // MARK: Moving it

    /// A drag moves it under the pointer; let go, it lands on the nearer side.
    func drag() {
        let mouse = NSEvent.mouseLocation
        guard let panel, let screen = NSScreen.screens.first else { return }
        if dragFrom == nil {
            (state.open, state.pointed, state.saying) = (nil, nil, nil)
            // As it is with nothing beside it, before it leaves its edge.
            place()
            dragFrom = (mouse, panel.frame)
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
        menu.add("Show in menu bar only") { [model] in model.change { $0.stack.on = false } }
        menu.addItem(.separator())
        menu.add("Settings\u{2026}") { [openSettings] in openSettings() }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    /// A click anywhere else closes what's open.
    private func closesOutside(_ on: Bool) {
        if let clicks { NSEvent.removeMonitor(clicks) }
        clicks = !on ? nil : NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { withAnimation(.boopSettle) { self?.state.open = nil } }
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
