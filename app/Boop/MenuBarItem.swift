import AppKit
import BoopKit
import Combine

/// Boop in the menu bar: its face, a pill beside it when there's something
/// to say (`MenuBarPill`), and the menu a right-click opens.
@MainActor
final class MenuBarItem: NSObject {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let model: AppModel
    private let click: () -> Void
    private let openTalk: () -> Void
    private let openSettings: () -> Void
    /// What the button shows, so an update that changes nothing draws nothing.
    private var shown: Shown?
    /// The Boop day of the last lonely notice the icon blinked for.
    private var lonelyNoticed: String?
    /// The pill whose words the bar had no room for, which shows its face alone.
    private var noRoomFor: String?
    private var next: Task<Void, Never>?
    private var watching: Set<AnyCancellable> = []

    /// No more than is drawn: an agent's pill holds its whole session, and
    /// that changes many times a second.
    private enum Shown: Equatable { case face(MenuBarFace, faint: Bool), pill(MenuBarFace, words: String?, dots: [Bool], levels: [Float]) }

    init(model: AppModel, click: @escaping () -> Void, openTalk: @escaping () -> Void, openSettings: @escaping () -> Void) {
        (self.model, self.click, self.openTalk, self.openSettings) = (model, click, openTalk, openSettings)
        super.init()
        item.button?.target = self
        item.button?.action = #selector(pressed)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        item.button?.imagePosition = .imageOnly
        model.talk.$phase.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.update() }.store(in: &watching)
        // Your voice's bars, ten times a second: plenty for bars 3 pt wide.
        model.talk.voice.$latest.throttle(for: .milliseconds(100), scheduler: DispatchQueue.main, latest: true)
            .sink { [weak self] _ in if self?.model.listening == true { self?.update() } }.store(in: &watching)
        update()
    }

    // MARK: What it shows

    /// Every status lands here, and most change nothing.
    func update() {
        guard let button = item.button else { return }
        let status = model.latest, now = Date()
        // The lonely notice: the icon blinks, once for each day's, and no
        // macOS notification is sent.
        if let notice = status?.lonelyNotice, notice != lonelyNoticed {
            lonelyNoticed = notice
            blink(times: 3)
        }
        let pill = status.flatMap {
            MenuBarPill.now($0.sessions, news: model.news, listening: $0.listening, thinking: model.talk.phase == .thinking,
                            limits: $0.limits,
                            stack: $0.settings.stack.on, at: now)
        }
        if pill?.words != noRoomFor { noRoomFor = nil }
        let show: Shown = if let pill {
            .pill(pill.face, words: noRoomFor == nil ? pill.words : nil, dots: pill.dots,
                  levels: pill == .listening ? Array(model.talk.voice.latest.suffix(5)) : [])
        } else {
            .face(face(status), faint: status == nil && model.startError == nil)
        }
        if show != shown {
            shown = show
            switch show {
            case .face(let face, let faint):
                button.image = MenuBarIcon.image(face)
                button.appearsDisabled = faint
            case .pill(_, let words, _, let levels):
                guard let pill else { break }
                button.appearsDisabled = false
                button.image = MenuBarIcon.image(pill, words: words != nil, levels: levels)
                if let words { DispatchQueue.main.async { [weak self] in self?.checkRoom(for: words) } }
            }
        }
        let words = "\(status?.name ?? model.name): \(pill == .listening ? "Listening" : pill?.words ?? model.headline(of: status))"
        if button.toolTip != words {
            button.toolTip = words
            button.setAccessibilityLabel(words)
        }
        // News shows for a few seconds, then the face is back.
        next?.cancel()
        if let at = model.news.changes(after: now) {
            next = Task { [weak self] in
                try? await Task.sleep(for: .seconds(at.timeIntervalSince(now) + 0.05))
                if !Task.isCancelled { self?.update() }
            }
        }
    }

    private func face(_ status: Runtime.Status?) -> MenuBarFace {
        guard model.startError == nil else { return .crossed }
        guard let status else { return .open }
        if status.quietUntil != nil { return .hushed }
        return status.sessions.contains { $0.status != .idle } || status.snapshot.doing != "asleep" ? .open : .asleep
    }

    /// macOS takes an item the bar has no room for off the screen, or puts
    /// it under the notch. Its words go then, and its face stays.
    private func checkRoom(for words: String) {
        guard case .pill(_, words: words, _, _) = shown, let window = item.button?.window else { return }
        let screen = window.screen ?? NSScreen.screens.first
        let underNotch = screen?.auxiliaryTopRightArea.map { window.frame.minX < $0.minX && window.frame.maxX > (screen?.auxiliaryTopLeftArea?.maxX ?? 0) } ?? false
        guard window.screen == nil || underNotch else { return }
        noRoomFor = words
        update()
    }

    /// The icon dims and comes back, `times` times.
    func blink(times: Int) {
        guard times > 0, let button = item.button else { return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.18
            button.animator().alphaValue = 0.15
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                NSAnimationContext.runAnimationGroup({ context in
                    context.duration = 0.22
                    button.animator().alphaValue = 1
                }, completionHandler: { [weak self] in
                    Task { @MainActor in self?.blink(times: times - 1) }
                })
            }
        })
    }

    // MARK: Clicks

    @objc private func pressed() {
        guard let event = NSApp.currentEvent, event.type == .rightMouseUp || event.modifierFlags.contains(.control) else { return click() }
        let menu = NSMenu()
        if model.status ?? model.latest != nil {
            menu.add("Talk to \(model.name)") { [openTalk] in openTalk() }
            menu.addHush(model)
            let on = model.latest?.settings.stack.on == true
            menu.add(on ? "Show in menu bar only" : "Show on the side") { [model] in model.change { $0.stack.on = !on } }
            menu.addItem(.separator())
        }
        menu.add("Settings\u{2026}") { [openSettings] in openSettings() }
        menu.add("Quit") { NSApp.terminate(nil) }
        guard let button = item.button else { return }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 5), in: button)
    }
}

extension NSMenu {
    /// An item that does `act`.
    func add(_ title: String, _ act: @escaping @MainActor () -> Void) {
        let item = MenuAction(title: title, act: act)
        addItem(item)
    }

    /// Hush, or talk again while it's hushed.
    @MainActor func addHush(_ model: AppModel) {
        let quiet = model.latest?.quietUntil != nil
        add(quiet ? "Let \(model.name) talk" : "Hush for \(Core.quietForMs / 60_000) minutes") { model.runtime?.quietForAWhile(!quiet) }
    }
}

private final class MenuAction: NSMenuItem {
    private let act: @MainActor () -> Void

    init(title: String, act: @escaping @MainActor () -> Void) {
        self.act = act
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("not from a nib") }

    @MainActor @objc private func run() { act() }
}
