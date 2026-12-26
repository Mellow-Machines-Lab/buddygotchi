import AgentHooks
import AppKit
import BoopKit
import EventKit
import SwiftUI

/// The first launch's walkthrough, as the window shows it: which step, and
/// what's on in each. The steps (`Onboarding.Act`) and where a launch starts
/// are BoopKit's. Everything here starts on: a step's Next takes it as it
/// stands. It reads the app's model for everything that lasts (the draft
/// name, the runtime's status, the hooks, the login item, the firmware) and
/// is told by the app when the board is tapped.
@MainActor
final class OnboardingModel: ObservableObject {
    @Published var progress: Onboarding.Progress { didSet { app.runtime?.asksForTap(progress.asksForTap) } }
    /// The last move went forward, for which way the steps slide.
    @Published private(set) var forward = true

    var act: Onboarding.Act { progress.act }

    /// Step 1: Boop has landed.
    @Published var greeted = false
    /// Step 1: why naming couldn't save, if it couldn't.
    @Published var nameError: String?

    /// Step 2: Lively, unless you pick Standard; and the soul picked.
    @Published var wantsLively = true
    @Published var soul = Soul.defaultID

    /// Step 3: the gadget is picked, not this Mac.
    @Published var wantsGadget = false
    /// Step 3: how many times it has looked for the gadget, and whether this
    /// look has gone on too long: "No gadget nearby".
    @Published private(set) var looks = 0
    @Published var tookLong = false

    /// Step 4: the moment of the sidebar it opens on.
    var sidebarMoment = SidebarDemo.Moment.pointed

    /// Step 5: a row's own page, one row deep.
    enum Page { case agents, day, talk }
    @Published var page: Page?
    /// Step 5: what gets added to your agents, shown.
    @Published var showHooks = false
    /// Step 5: the field for your own speech key, shown.
    @Published var addingKey = false
    /// Step 5: what Boop helps with beside your agents (`app.setup.agents`).
    @Published var wants = Set(Ask.allCases)

    /// What macOS asks about, one at a time.
    enum Ask: CaseIterable { case meetings, reminders, mail, talk }
    enum Answer: Equatable {
        case yes, no
        /// Apple Mail isn't open, so macOS can't ask about it yet.
        case mailClosed
    }
    @Published var answers: [Ask: Answer] = [:]
    /// The one macOS asks about now.
    @Published var asking: Ask?
    /// Asks macOS. A walk with nobody at the Mac answers for itself.
    lazy var ask: (Ask) async -> Answer = { [weak self] in await self?.askMac($0) ?? .no }

    /// Step 6: the last two, which "Let's go!" acts on.
    @Published var world = true
    @Published var login = true

    /// Goes up for each celebration, which the confetti bursts on.
    @Published var confetti = 0

    let app: AppModel
    let stateDir: URL
    /// The on-screen Boop's slime, when the character pack has one.
    let feed = SlimeFeed()
    /// Starts the runtime, once; the app's.
    var startRuntime: () -> Void = {}
    /// Onboarding is over: the app takes the menu bar.
    var finished: () -> Void = {}
    var log: (String) -> Void = { _ in }

    init(app: AppModel, act: Onboarding.Act, stateDir: URL) {
        self.app = app
        progress = Onboarding.Progress(act: act)
        self.stateDir = stateDir
        greeted = act != .hello
        wantsGadget = app.seeksBoard && app.seekable && act != .hello
        // Come back to the last step, it's as you left it.
        app.setup.agents = Set(detectedAgents.filter { act != .finale || app.hooks[$0] == .installed })
    }

    var name: String { app.setup.trimmedName.isEmpty ? app.name : app.setup.trimmedName }

    // MARK: Moving

    func go(_ to: Onboarding.Act) {
        // Past the name, a quit comes back here. Back at the name, it comes
        // back to the step after it.
        if to.afterNaming { save(to) }
        stopLooking()
        forward = to.index > act.index
        OnboardingSound.play(.step)
        withAnimation(.boopEase(0.45)) {
            page = nil
            progress.move(to: to)
        }
        entered(to)
    }

    /// Saves the act, or nil once done (`Onboarding.save`), and logs it
    /// when it can't.
    private func save(_ act: Onboarding.Act?) {
        do {
            try Onboarding.save(act, stateDir: stateDir)
        } catch {
            log("onboarding: can't save where it stands: \(error)")
        }
    }

    func next() {
        if let next = act.next { go(next) } else { finish() }
    }

    var canGoBack: Bool { asking == nil && (page != nil || progress.gadget != .none || act.back != nil) }

    /// Out of a page of the step's own first, then to the step before.
    func back() {
        if page != nil { return open(nil) }
        if progress.gadget != .none { return closeGadget() }
        if let back = act.back { go(back) }
    }

    /// What a step does as it opens.
    func entered(_ act: Onboarding.Act) {
        switch act {
        case .helps:
            app.refreshInBackground()
        case .finale:
            app.refreshLoginItem()
            if answers.isEmpty { answers = granted }
            confetti += 1
            OnboardingSound.play(.success)
            app.runtime?.greet(.finale)
        default:
            break
        }
    }

    // MARK: Step 1: hello

    /// Saves the name, and goes on. Boop's memory starts here; back here
    /// later, it takes the new name.
    func saveName() {
        let draft = app.setup
        guard act == .hello, draft.canContinueName else { return }
        guard app.runtime == nil else {
            guard draft.trimmedName != app.name else { return next() }
            return app.rename(draft.trimmedName) { [weak self] why in
                self?.nameError = why
                if why == nil { self?.next() }
            }
        }
        do {
            try Runtime.setUp(stateDir: stateDir, name: draft.trimmedName)
            // macOS asks about Bluetooth only once you pick the gadget.
            try AppSettings.update(in: stateDir) { 
                $0.seeksBoard = false
                $0.color = draft.color
            }
            nameError = nil
            log("onboarding: named \(draft.trimmedName)")
            startRuntime()
            next()
        } catch {
            log("onboarding: can't save the name: \(error)")
            nameError = "I couldn’t save my name. What happened is in boop.log, in my folder."
        }
    }

    // MARK: Step 2: lively or standard

    /// The pack's souls, the runtime's, and the one picked.
    var souls: [Soul.Choice] { app.status?.souls ?? [] }
    var pickedSoul: Soul.Choice? { souls.first { $0.id == soul } ?? souls.first }

    /// What Boop would write its lines with: the first of your agent tools
    /// that's ready. Settings changes it.
    var tool: WriterTool? { WriterTool.offered(app.status?.writerTools ?? [], ready: app.status?.writerReady ?? [:]) }
    /// Neither tool is on this Mac, as far as Boop has looked.
    var noTool: Bool { app.status != nil && tool == nil }
    var lively: Bool { wantsLively && !noTool }

    func saveManner() {
        if lively, let tool, let soul = pickedSoul {
            app.makeLively(with: tool, soul: soul.id)
            log("onboarding: lively, \(soul.id) with \(tool.rawValue)")
        } else {
            app.makeStandard()
            log("onboarding: standard")
        }
        // Picking Standard is saying no to your plan, which a night's
        // learning uses too. With no tool there's nothing to say no to.
        app.change { [learns = wantsLively] in $0.dreams = learns }
        next()
    }

    // MARK: Step 3: where Boop lives

    /// The board as the runtime sees it, once looking.
    enum Board: Equatable {
        case none
        /// Bluetooth is off, refused or missing: the app's device line,
        /// which says why and where it's fixed.
        case trouble(AppModel.DeviceState)
        case found(String)
    }

    var board: Board {
        let device = app.device
        guard device.connected else { return device.trouble == nil ? .none : .trouble(device) }
        return app.status?.device.map { .found(BoopDevice.advertised($0.id) ?? $0.id) } ?? .none
    }

    /// The gadget is Boop's: paired here, or there after a launch past it.
    var hasGadget: Bool { progress.gadget == .joined || app.status?.connected == true && !app.usingSimulator }
    /// The gadget that joined has no voice file on its card.
    var voiceless: Bool { app.status?.device.map { !$0.hasTheVoice } ?? false }

    /// After this long with nothing found, it says so.
    static let looksFor: Duration = .seconds(20)

    func looksTooLong() async {
        guard progress.gadget == .looking, (try? await Task.sleep(for: Self.looksFor)) != nil else { return }
        withAnimation(.boopEase(0.4)) { tookLong = true }
    }

    /// Next: the gadget is looked for, and with this Mac picked, one that
    /// joined is let go of, still paired.
    func saveHome() {
        if wantsGadget, !hasGadget { return connectGadget() }
        if !wantsGadget, app.seeksBoard {
            progress.gadget = .none
            app.seekBoard(false)
        }
        next()
    }

    /// macOS asks about Bluetooth as this starts looking.
    private func connectGadget() {
        withAnimation(.boopEase(0.4)) { progress.gadget = hasGadget ? .joined : .looking }
        lookAgain()
    }

    func lookAgain() {
        tookLong = false
        looks += 1
        if app.seeksBoard { app.runtime?.reconnectDevice() } else { app.seekBoard(true) }
    }

    /// Back to where Boop lives, with the gadget or without.
    func closeGadget() {
        stopLooking()
        withAnimation(.boopEase(0.4)) { progress.gadget = .none }
    }

    /// A look that found nothing isn't kept: Settings connects it later.
    private func stopLooking() {
        guard progress.gadget == .looking, !hasGadget else { return }
        wantsGadget = false
        app.seekBoard(false)
    }

    /// How often a found board beckons until it's tapped.
    static let beckonEvery: Duration = .seconds(6)

    /// While a board is found and not yet tapped, it beckons, holding up
    /// its sign, so you know which board is the one. It stops once it's
    /// tapped, lost, or the step moves on (the task is cancelled).
    func beckon() async {
        while !Task.isCancelled, case .found = board, progress.gadget == .looking {
            app.runtime?.greet(.beckon)
            try? await Task.sleep(for: Self.beckonEvery)
        }
    }

    /// A tap on the board.
    func tapped() {
        var found = false, next = progress
        if case .found = board { found = true }
        guard next.tapped(boardFound: found) else { return }
        OnboardingSound.play(.success)
        withAnimation(.spring(response: 0.55, dampingFraction: 0.6)) { progress = next }
        app.runtime?.greet(.wake)
        log("onboarding: the board was tapped; paired")
    }

    // MARK: Step 5: what Boop does

    var detectedAgents: [Agent] { Agent.allCases.filter(app.installer.detected) }

    func open(_ page: Page?) {
        withAnimation(.boopEase(0.4)) {
            self.page = page
            showHooks = false
        }
    }

    static let day: Set<Ask> = [.meetings, .reminders, .mail]

    /// Whether something of a group is on; and the whole of it, on or off.
    func isOn(_ group: Set<Ask>) -> Bool { !wants.isDisjoint(with: group) }
    func set(_ group: Set<Ask>, on: Bool) { if on { wants.formUnion(group) } else { wants.subtract(group) } }

    /// What's wanted, and macOS or Apple Mail said no to.
    var refused: [Ask: Answer] { answers.filter { wants.contains($0.key) && $0.value != .yes } }
    /// Why each agent wanted couldn't be connected.
    var agentErrors: [String] {
        Agent.allCases.compactMap { agent in
            app.setup.agents.contains(agent) ? app.hookErrors[agent].map { "I couldn’t connect \(agent.displayName): \($0)" } : nil
        }
    }

    /// The refusals the step has shown: Next goes on past them.
    private var shown: [Ask: Answer]?

    /// Step 5's Next: connects your agents, then has macOS ask about each
    /// thing that's on, one at a time, and goes on once all said yes. A no is
    /// shown first, and the next Next goes on without it.
    func turnOn() async {
        guard asking == nil else { return }
        connectAgents()
        for each in Ask.allCases where wants.contains(each) && answers[each] != .yes {
            withAnimation(.boopSettle) { asking = each }
            let answer = await ask(each)
            withAnimation(.boopSettle) { answers[each] = answer }
            log("onboarding: \(each): \(answer)")
        }
        withAnimation(.boopSettle) { asking = nil }
        if !wants.contains(.mail) { AgendaController.shared.stopMail() }
        for (type, each) in [(EKEntityType.event, Ask.meetings), (.reminder, .reminders)] where !wants.contains(each) {
            AgendaController.shared.select([], for: type)
        }
        guard agentErrors.isEmpty && refused.isEmpty || shown == refused else { return shown = refused }
        shown = nil
        next()
    }

    /// Connects the agents chosen; the app backs up each one's settings first.
    /// One left out goes. A copy on another folder leaves the hooks to the
    /// everyday Boop, and only listens.
    private func connectAgents() {
        guard app.ownsHooks, app.installer.clientInPlace else { return }
        for agent in detectedAgents {
            let wanted = app.setup.agents.contains(agent), there = app.hooks[agent] == .installed
            if wanted, !there { app.install(agent) } else if !wanted, there { app.remove(agent) }
        }
    }

    /// What macOS allows already, after a quit at the last step.
    private var granted: [Ask: Answer] {
        let alerts = AgendaController.shared.alerts
        let there: [Ask: Bool] = [.meetings: !alerts.calendars.isEmpty, .reminders: !alerts.reminders.isEmpty, .mail: alerts.mail, .talk: SpeechListener.allowed]
        return there.filter(\.value).mapValues { _ in .yes }
    }

    /// Mail has to be open for macOS to ask about it.
    func openMail() {
        guard let mail = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.mail") else { return }
        NSWorkspace.shared.openApplication(at: mail, configuration: NSWorkspace.OpenConfiguration())
    }

    private func askMac(_ what: Ask) async -> Answer {
        switch what {
        case .meetings: return await CalendarReview.shared.takeAll(.event) ? .yes : .no
        case .reminders: return await CalendarReview.shared.takeAll(.reminder) ? .yes : .no
        case .mail:
            let mail = AgendaController.shared.mail
            guard mail.isOpen else { return .mailClosed }
            await mail.connect()
            return mail.enabled && !mail.needsAccess ? .yes : .no
        case .talk:
            return await withCheckedContinuation { reply in
                SpeechListener(log: { _ in }).authorize { reply.resume(returning: $0 == nil ? .yes : .no) }
            }
        }
    }

    // MARK: Step 6: all set

    var watches: Bool { detectedAgents.contains { app.hooks[$0] == .installed } }
    /// What of `group` is on, and macOS lets it be.
    func works(_ group: Set<Ask>) -> Bool { group.contains { wants.contains($0) && answers[$0] == .yes } }

    /// "Let's go!": the world hears from this Mac only now, if at all.
    func finish() {
        app.change { [world] in $0.answerWorld(join: world) }
        log("onboarding: \(world ? "joins the world" : "stays out of the world")")
        if app.ownsHooks, app.loginItemState != .unavailable, (app.loginItemState == .on) != login { app.setOpenAtLogin(login) }
        if let why = app.loginItemError { log("onboarding: can't change opening at login: \(why)") }
        log("onboarding: finished")
        save(nil)
        finished()
    }

    /// A click on the on-screen Boop: it pokes back, as the board does.
    func pokeOnScreen() {
        feed.poke()
        OnboardingSound.play(.step)
    }
}

/// Small sounds for onboarding's moments, quietly: a step, and a success.
/// Off where nobody listens (snapshots).
enum OnboardingSound {
    enum Kind { case step, success }
    nonisolated(unsafe) static var enabled = true

    static func play(_ kind: Kind) {
        guard enabled, let sound = NSSound(named: kind == .step ? "Pop" : "Glass")?.copy() as? NSSound else { return }
        sound.volume = kind == .step ? 0.2 : 0.35
        sound.play()
    }
}
