import AgentHooks
import AppKit
import BoopKit
import LinkKit
import SwiftUI

/// The menu-bar app: an icon that mirrors Boop and a popover.
/// Setup and settings open inside the popover. It pops up by itself only
/// once, on first launch, to show setup, and never sends notifications.
enum MenuBarApp {
    static func run(_ args: Arguments) -> Never {
        let stateDir = args["--state-dir"].map { URL(fileURLWithPath: $0) } ?? AppSettings.defaultStateDir()
        guard let link = LinkSetting(args["--link"] ?? "ble") else { fail("--link is ble, usb:SOCKET or none") }
        let debug = args.has("--debug")
        MainActor.assumeIsolated {
            let app = NSApplication.shared
            let delegate = AppDelegate(stateDir: stateDir, link: link, debug: debug)
            app.delegate = delegate
            app.setActivationPolicy(.accessory)
            // Ctrl-C on `make dev`, or a kill: quit as the menu's Quit does,
            // so the runtime stops and the next launch doesn't count it as
            // a crash.
            let signals = [SIGINT, SIGTERM].map { sig in
                signal(sig, SIG_IGN)
                let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
                source.setEventHandler { NSApp.terminate(nil) }
                source.resume()
                return source
            }
            withExtendedLifetime((delegate, signals)) { app.run() }
        }
        exit(0)
    }
}

/// Opens a page, a macOS setting or a sign-in, away from Boop's window.
@MainActor
enum Outside {
    private static var opened = Date.distantPast
    /// What's opening now closes the window: it wasn't you.
    static var sentYou: Bool { -opened.timeIntervalSinceNow < 5 }

    static func open(_ url: URL) {
        opened = Date()
        NSWorkspace.shared.open(url)
    }
}

enum Pane: Equatable {
    case overview, settings, colour, lively, agents, more, board, voice, alerts, memory
}

/// The overview's three tabs: how things are now, Boop itself, and the
/// world of buddies. Now is where the popover opens.
enum Tab: String, CaseIterable, Equatable {
    case now, boop, world

    /// Its label: Now, your Boop's name, and World.
    func title(_ name: String) -> String { self == .boop ? name : rawValue.capitalized }
}

/// What the person has chosen so far in onboarding: a name, a colour, and
/// which agents to watch. It lives in the app's model, so moving between
/// acts loses nothing.
struct SetupDraft {
    /// Boop's name until you change it.
    static let firstName = "Mochi"
    var name = SetupDraft.firstName
    var color = 0
    var agents = Set(Agent.allCases)

    var trimmedName: String { BuddyName.trimmed(name) }

    /// The name field's rules are `BuddyName`'s, which Settings' Rename
    /// shares: 23 characters, not the device protocol's 23 bytes.
    mutating func editName(_ text: String) {
        name = BuddyName.edited(text)
    }

    var nameIssue: String? { BuddyName.issue(name) }

    var canContinueName: Bool { BuddyName.valid(name) }
}

/// What the views show. Updated on the main thread only.
@MainActor
final class AppModel: ObservableObject {
    @Published var pane = Pane.overview {
        didSet {
            if pane == .memory, oldValue != .memory { memoryFrom = oldValue == .settings ? .settings : .overview }
            PointedTip.shared.tip = nil
            worldInSight()
        }
    }
    /// The pane "What Boop knows" was opened from, which it goes back to.
    private var memoryFrom = Pane.overview
    /// The pane Back goes to; nil on the overview.
    var back: Pane? {
        switch pane {
        case .overview: nil
        case .settings: .overview
        case .memory: memoryFrom
        // Turned on, Lively is a row under More.
        case .lively: status?.settings.tier == .lively ? .more : .settings
        case .colour, .agents, .more, .alerts, .board: .settings
        case .voice: .lively
        }
    }
    func goBack() { if let back { pane = back } }
    @Published var tab = Tab.now {
        didSet {
            worldInSight()
            if tab != .world { worldPick = nil }
        }
    }
    /// The buddy whose card is open on the World tab, and what was sent it.
    /// The World tab's board: each buddy's own day, or the week.
    @Published var worldBoard = WorldPane.Board.today
    /// When you last looked at what came for Boop.
    @Published var worldSeen = Date.distantPast
    let globe = GlobeState()
    @Published var worldPick: String? {
        didSet { if worldPick != oldValue { runtime?.worldOpen(worldPick) } }
    }
    @Published var worldSent: [String: WorldSend] = [:]
    /// What was sent one buddy this launch: the kinds that went through,
    /// which stay sent (the world takes 3 gestures to a buddy an hour),
    /// the one on its way, and the last one that didn't go.
    struct WorldSend: Equatable {
        var sent: Set<World.GestureKind> = []
        var sending: World.GestureKind?
        var failed: World.GestureKind?
    }
    /// A gesture is on its way to some buddy: every button waits for it.
    var worldSending: Bool { worldSent.values.contains { $0.sending != nil } }
    /// The popover is open. Its views live on while it's closed, so they
    /// hold their loops still until it opens again.
    @Published var shown = false {
        didSet {
            if shown { catchUp() }
            worldInSight()
        }
    }
    /// The pages whose first layout takes longer than a frame or two.
    static let slowPages: [(Pane, Tab)] = [(.settings, .now), (.colour, .now), (.lively, .now), (.agents, .now), (.memory, .now), (.overview, .boop), (.overview, .world)]

    /// Lays `page` out in the closed popover's view, and goes back.
    func warm(_ page: (Pane, Tab), in view: NSView) {
        guard !shown, pane == .overview, tab == .now else { return }
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { (pane, tab) = page }
        view.layoutSubtreeIfNeeded()
        withTransaction(still) { (pane, tab) = (.overview, .now) }
        view.layoutSubtreeIfNeeded()
    }

    /// Whether the runtime was last told the World tab is open.
    private var worldTabOpen = false

    /// The world is fetched only while its tab is in sight: the popover
    /// open, on the overview, at the World tab.
    private func worldInSight() {
        let open = shown && pane == .overview && tab == .world
        guard open != worldTabOpen else { return }
        worldTabOpen = open
        runtime?.worldTab(open: open)
    }

    /// Sends `kind` to the buddy `id`, and keeps how it went for its card.
    func sendGesture(_ kind: World.GestureKind, to id: String) {
        guard !worldSending, worldSent[id]?.sent.contains(kind) != true else { return }
        worldSent[id, default: .init()].sending = kind
        worldSent[id]?.failed = nil
        runtime?.sendGesture(kind, to: id) { [weak self] ok in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.worldSent[id]?.sending = nil
                if ok { self.worldSent[id]?.sent.insert(kind); self.showWave(to: id) } else { self.worldSent[id]?.failed = kind }
            }
        }
    }
    /// A wave of yours on its way over the globe, to whom.
    @Published private(set) var worldWave: String?
    private var waving: Task<Void, Never>?

    private func showWave(to id: String) {
        withAnimation(.boopSettle) { worldWave = id }
        waving?.cancel()
        waving = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { withAnimation(.boopSettle) { self?.worldWave = nil } }
        }
    }
    /// Onboarding's window is open: its acts show the status too.
    var onboardingShown = false {
        didSet { if onboardingShown { catchUp() } }
    }
    @Published var setup = SetupDraft()
    /// What the views show. It changes only when what they show does, and
    /// only while something shows it: the popover, or onboarding.
    @Published var status: Runtime.Status?
    /// The runtime's latest status, kept whether or not anything shows it:
    /// the menu-bar icon reads it, and `status` catches up with it when the
    /// popover opens.
    private(set) var latest: Runtime.Status?
    /// The Mac's mic, while the runtime runs.
    var listener: SpeechListener?
    let slime = SlimeFeed(mirrorsBoard: true)
    /// Talking to Boop from the desk window.
    let talk = TalkState()
    /// What finished while Boop watched, for the window, the stack
    /// and the menu bar.
    @Published private(set) var news = AgentNews()
    @Published var hooks: [Agent: HookInstaller.Health] = [:]
    /// Live delivery this launch, independent of what's in the settings files.
    @Published var lastHook: [Agent: Date] = [:]

    /// Tells the runtime whether Codex's hooks are in, for reading Codex
    /// Desktop. Only the everyday Boop does.
    func shareCodexHooks() {
        guard ownsHooks else { return }
        runtime?.codexHooks(hooks[.codex] == .installed ? (installer.home, installer.hookPath) : nil)
    }
    @Published var restartAgents = false
    /// Why the last Connect, Repair or Remove failed, per agent, until its
    /// hooks change.
    @Published var hookErrors: [Agent: String] = [:]
    /// The agents whose failed change the Overview no longer shows. Settings'
    /// row still says why, until the hooks change.
    @Published var hookErrorsDismissed: Set<Agent> = []
    @Published var startError: String?
    /// The simulator is Boop's body (`DeviceChooser`), on the screen.
    @Published var usingSimulator = false
    /// The runtime starts on the simulator: the body it was last given
    /// (`AppSettings.simulator`), or chosen in onboarding before it started.
    var startOnSimulator = false
    /// Boop's body is the simulator: chosen, or about to be when the
    /// runtime starts.
    var onSimulator: Bool { devices.map { $0.choice == .simulator } ?? startOnSimulator }
    /// Keeps the choice of body for the next launch (`AppSettings.simulator`).
    var rememberBody: (DeviceChoice) -> Void = { _ in }
    var devices: DeviceChooser? {
        didSet {
            devices?.onChoice { [weak self] choice in Task { @MainActor in self?.usingSimulator = choice == .simulator } }
            usingSimulator = devices?.choice == .simulator
        }
    }
    /// The firmware Boop.app carries for each board (none for `make dev`'s).
    var boardFirmware = BoardFirmware.bundled()
    /// Writing firmware onto the board over USB, from Settings.
    enum FirmwareWrite: Equatable {
        case idle
        case writing(Double)
        case done(String)
        case failed(String)
    }
    @Published var firmwareWrite = FirmwareWrite.idle
    /// You put the board's update off, until Boop next opens. Settings has it.
    @Published var boardUpdateLater = false
    /// Writes to `boop.log`.
    var log: @Sendable (String) -> Void = { _ in }

    /// Opening Boop at login, and how it stands.
    var loginItem = LoginItem.system()
    @Published var loginItemState = LoginItem.State.unavailable
    /// Why the last change to it failed, until the next try.
    @Published var loginItemError: String?

    let installer: HookInstaller
    /// Registers the card server with each agent whose hooks are in.
    let cards: CardInstaller
    /// False on a folder other than the everyday one: then this copy leaves
    /// the real hooks alone at launch, and the login item always.
    let ownsHooks: Bool
    /// Whether Settings' Connect, Repair and Remove work here
    /// (`AppSettings.mayChangeHooks`).
    let changesHooks: Bool
    /// Puts this build's `agent-hook` and `boop-cards` where the hooks run
    /// them, so the entries and the helpers they call stay in step.
    var placeHelpers: () -> Void = {}
    /// Where `HookBackup` keeps the agents' settings from before Boop
    /// changed them; nil keeps none (snapshots).
    var backupStateDir: URL?
    /// How this run reaches a board, by its flags; over Bluetooth, only
    /// once you asked for one (`AppSettings.seeksBoard`).
    private let given: LinkSetting
    var link: LinkSetting { given == .bluetooth && !seeksBoard && !onSimulator ? .none : given }
    var seeksBoard: Bool { kept.seeksBoard }
    /// This run could have a board, looking for one or not.
    var seekable: Bool { given != .none && !onSimulator }
    /// The one board Boop takes over Bluetooth, once it has met one, looking for it or not.
    var paired: String? { given == .bluetooth && !usingSimulator ? status?.settings.board : nil }
    var runtime: Runtime?
    /// Boop's folder, for a bug report from a Boop that couldn't start.
    var stateDir: URL?
    /// Starts the runtime again, after it couldn't start.
    var start: () -> Void = {}
    /// Stops the runtime and starts a new one, which reads what changed
    /// on disk: a new name.
    var restart: () -> Void = {}
    /// The new name being typed on Settings' Name and colour page: nil while it isn't
    /// being renamed. Why the last rename failed, until the next try.
    @Published var renameDraft: String?
    @Published var renameError: String?
    /// Asks, then takes Boop off this Mac and quits (`Uninstall`).
    var uninstall: () -> Void = {}
    /// The Keychain entry this copy keeps full voice's speech key in
    /// (`Keychain.speechAccount(for:)`), and its read. Settings calls it off the
    /// main thread, since the Keychain may stop to ask for access.
    let speechAccount: String
    var readSpeechKey: @Sendable () -> String?

    init(installer: HookInstaller, cards: CardInstaller, ownsHooks: Bool = true, changesHooks: Bool = true, link: LinkSetting,
         speechAccount: String = "speech") {
        self.installer = installer
        self.cards = cards
        self.ownsHooks = ownsHooks
        if !ownsHooks { loginItem = .unavailable }
        self.changesHooks = changesHooks
        given = link
        self.speechAccount = speechAccount
        readSpeechKey = { Keychain.speechKey(account: speechAccount) }
        refreshHooks()
    }

    /// Saves full voice's speech key, off the main thread. Full voice
    /// reads it for each line, so it counts from the next one.
    func saveSpeechKey(_ key: String) async -> Bool {
        let key = Keychain.cleaned(key), account = speechAccount
        let saved = await Task.detached(operation: { Keychain.setSpeechKey(key, account: account) }).value
        if saved { hasSpeechKey = !key.isEmpty }
        return saved
    }
    /// A speech key is saved, as far as Settings has looked.
    @Published var hasSpeechKey = false

    static let speechKeys = URL(string: "https://elevenlabs.io/app/settings/api-keys")!

    var name: String { (latest ?? status)?.name ?? "Boop" }

    /// A status from the runtime. The work stream's lanes are left out:
    /// they change every few hundred milliseconds while an agent works,
    /// and only Boop's own face shows them, which the board's own lines
    /// feed.
    /// The views get it only when it changed and something shows it.
    func take(_ status: Runtime.Status) {
        var status = status
        status.snapshot.calls = []
        if status.connected != latest?.connected {
            bodyMissedFrom = status.connected ? nil : Date()
            // The views look again once it has been gone long enough to say.
            if !status.connected {
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.missedAfter + 0.1) { [weak self] in
                    if self?.bodyMissing == true { self?.objectWillChange.send() }
                }
            }
        }
        latest = status
        var news = news
        news.take(status.sessions)
        news.take(limits: status.limits)
        if news != self.news { self.news = news }
        AgentLights.shared.use(status.sessions)
        if shown || onboardingShown { catchUp() }
    }

    /// When the body went, or the look for it began; nil with it here, or
    /// once its notice is closed.
    @Published var bodyMissedFrom: Date?
    /// How long a look goes unsaid: a board is often back within seconds.
    static let missedAfter: TimeInterval = 10

    /// The board you chose has been gone a while, with no trouble that says
    /// why. Boop is silent meanwhile (`DeviceChooser`).
    var bodyMissing: Bool {
        guard let from = bodyMissedFrom, let status, !status.connected, link != .none, !usingSimulator,
              status.linkTrouble == nil, link != .bluetooth || status.settings.board != nil else { return false }
        return Date().timeIntervalSince(from) >= Self.missedAfter
    }

    /// The views' `status`, brought up to the runtime's latest, when it differs.
    private func catchUp() {
        if let latest, status != latest { status = latest }
    }

    /// The firmware the board should take: its board's, when it runs an
    /// older version than the app carries, or another character pack; or,
    /// when its firmware doesn't fit the app at all, the app's, whichever
    /// fits its chip once it's on USB.
    var firmwareOffer: BoardFirmware? {
        // On the screen its firmware is the app's own: there's no board to write.
        if usingSimulator { return nil }
        if let device = status?.device { return BoardFirmware.update(for: device, among: boardFirmware) }
        return status?.deviceTrouble == nil ? nil : boardFirmware.first
    }

    /// The update a write that began and didn't finish was for, for Try
    /// again: the board, half written, has left Bluetooth and its offer
    /// with it, but its MAC still says which board it is.
    private var unfinished: (board: String?, firmware: [BoardFirmware])?

    /// Writes the app's firmware onto the board on USB, off the main
    /// thread, and says how it goes in `firmwareWrite`. The offer is for
    /// the board on Bluetooth, whether its firmware fits or not, so the
    /// one on USB must be that one, as its MAC says; it gets the image for
    /// the chip its bootloader reports.
    func updateFirmware() {
        if case .usb = link {
            firmwareWrite = .failed("this Boop is using the board’s USB port itself. Update it from Boop.app, over Bluetooth.")
            return
        }
        let ports = BoardFirmware.usbPorts()
        guard let port = ports.first else {
            firmwareWrite = .failed("plug \(name)’s body into this Mac with a USB cable that carries data, then try again.")
            return
        }
        guard ports.count == 1 else {
            firmwareWrite = .failed("more than one board is plugged in. Leave only \(name)’s, then try again.")
            return
        }
        // A board whose firmware fits takes its board's firmware; one whose doesn't, whichever fits its chip.
        guard let update = unfinished ?? firmwareOffer.map({ offer in
            (board: status?.device?.id ?? status?.misfit, firmware: status?.device == nil ? boardFirmware : [offer])
        }) else {
            firmwareWrite = .idle  // nothing to offer any more
            return
        }
        unfinished = update
        firmwareWrite = .writing(0)
        let log = self.log
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var shown = -1
            do {
                let written = try BoardFirmware.install(update.firmware, on: update.board, port: port, log: log) { [weak self] done in
                    let percent = Int(done * 100)
                    guard percent != shown else { return }
                    shown = percent
                    Task { @MainActor [weak self] in self?.firmwareWrite = .writing(done) }
                }
                Task { @MainActor in
                    self?.unfinished = nil
                    self?.firmwareWrite = .done(written.version)
                }
            } catch {
                log("firmware: couldn't update: \(error)")
                Task { @MainActor in
                    // Refused before anything was written: the next try asks again.
                    if error is BoardFirmware.Refusal { self?.unfinished = nil }
                    self?.firmwareWrite = .failed("\(error)")
                }
            }
        }
    }

    func refreshLoginItem() {
        let now = loginItem.state()
        if loginItemState != now { loginItemState = now }
    }

    /// Turns opening at login on or off. Only the everyday Boop does: a copy
    /// on another folder would open at login in its place.
    func setOpenAtLogin(_ on: Bool) {
        guard ownsHooks else {
            loginItemError = "only the everyday Boop opens at login"
            return
        }
        do {
            try loginItem.set(on)
            loginItemError = nil
        } catch {
            loginItemError = error.localizedDescription
        }
        refreshLoginItem()
    }
    /// Hooks that changed since the last look, however they changed, make
    /// a failed change's reason stale, so it goes.
    func refreshHooks() {
        show(hooks: Self.health(installer))
    }

    private nonisolated static func health(_ installer: HookInstaller) -> [Agent: HookInstaller.Health] {
        Dictionary(uniqueKeysWithValues: Agent.allCases.map { ($0, installer.health($0)) })
    }

    private func show(hooks now: [Agent: HookInstaller.Health]) {
        guard now != hooks else { return }
        let before = hooks
        hooks = now
        if before[.codex] != now[.codex] { shareCodexHooks() }
        for agent in Agent.allCases where before[agent] != nil && before[agent] != hooks[agent] {
            hookErrors[agent] = nil
            lastHook[agent] = nil
        }
    }

    /// The hooks and the login item, read off the main thread, as the
    /// popover opens: the agents' settings files are parsed, and the login
    /// item's state asks macOS. Each is assigned only when it changed.
    func refreshInBackground() {
        // A struct of constants, only read.
        nonisolated(unsafe) let installer = installer
        let loginItem = loginItem
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let hooks = Self.health(installer), login = loginItem.state()
            Task { @MainActor in
                guard let self else { return }
                self.show(hooks: hooks)
                if self.loginItemState != login { self.loginItemState = login }
            }
        }
    }

    func install(_ agent: Agent) {
        changeHooks(agent) {
            placeHelpers()
            try installer.install(agent)
            changeCards(agent) { try cards.install(agent) }
            restartAgents = true
        }
    }

    func remove(_ agent: Agent) {
        changeHooks(agent) {
            try installer.remove(agent)
            changeCards(agent) { _ = try cards.remove(agent) }
            // Connecting again asks for it again.
            if agent == .codex { change { $0.codexApprovalAlerts = false } }
        }
        restartedAll()
    }

    /// The card server's entry goes in and out with the hooks. Its failing
    /// is only logged: the hooks are what Boop needs.
    func changeCards(_ agent: Agent, _ change: () throws -> Void) {
        do { try change() } catch { log("cards: \(agent.rawValue): \(error.localizedDescription)") }
    }

    /// A change that failed says why on the agent's row.
    private func changeHooks(_ agent: Agent, _ change: () throws -> Void) {
        hookErrorsDismissed.remove(agent)
        guard changesHooks else {
            hookErrors[agent] = "only your everyday Boop or make dev does that. Change them there."
            return
        }
        var why: String?
        if let backupStateDir { HookBackup.once(installer, agent, stateDir: backupStateDir) }
        do {
            try change()
        } catch {
            why = error.localizedDescription
        }
        refreshHooks()
        hookErrors[agent] = why
    }

    /// Closes the Overview's notice for a change that failed.
    func dismissHookError(_ agent: Agent) {
        hookErrorsDismissed.insert(agent)
    }

    /// `agent`'s hook came. Once every connected one is heard, nothing is
    /// left to restart.
    func heard(_ agent: Agent, at now: Date = Date()) {
        if let last = lastHook[agent], Calendar.current.isDate(last, equalTo: now, toGranularity: .minute) { return }
        lastHook[agent] = now
        restartedAll()
    }

    private func restartedAll() {
        if restartAgents, unheard.isEmpty { restartAgents = false }
    }

    /// Connected, with no word from it yet.
    private var unheard: [Agent] { Agent.allCases.filter { hooks[$0] == .installed && lastHook[$0] == nil } }

    /// Who to restart: the one Boop hasn't heard, or all you have open.
    var toRestart: (who: String, them: String) {
        unheard.count == 1 ? (unheard[0].displayName, "it") : ("your open agents", "them")
    }

    var listening: Bool { (latest ?? status)?.listening == true }

    /// How things are, in a few words: the menu-bar icon's tooltip, and what
    /// VoiceOver reads for it.
    func headline(of status: Runtime.Status?) -> String {
        guard let s = status?.snapshot else {
            return startError == nil ? "Waking up…" : "Not running"
        }
        if status?.listening == true { return "Listening…" }
        if s.waiting > 0 { return s.waiting == 1 ? "Needs you" : "\(s.waiting) agents need you" }
        switch s.doing {
        case "working": return "Working"
        case "idle" where s.music: return "Likes your music"
        case "idle": return "Resting"
        default: return "Asleep"
        }
    }

    /// Talk: the mic goes on.
    func startTalking() {
        guard let runtime else { return }
        talk.start()
        runtime.setListening(true)
    }

    /// The mic goes off, and Boop answers what it heard.
    func sendTalk() { runtime?.setListening(false) }

    /// The window goes back to how it was. With the mic on, what it heard is dropped.
    func endTalk() {
        dropTalk()
        talk.end()
    }

    /// You began to type instead: the mic goes off, and what it heard is dropped.
    func startTyping() {
        dropTalk()
        talk.typing()
        if status?.micTrouble != nil { runtime?.dismissMicTrouble() }
    }

    /// What you typed goes to Boop, which hears it as it hears your voice.
    func sendTyped() {
        guard let words = talk.send() else { return }
        // With nothing running to answer, nothing is coming.
        if let runtime { runtime.typed(words) } else { talk.answered(nil) }
    }

    private func dropTalk() {
        if listening || talk.phase == .listening { listener?.cancel(); runtime?.setListening(false) }
    }

    /// Takes you to where an agent runs, since you always answer it there.
    /// Boop follows it from then on, too.
    func open(_ session: SessionSummary) {
        saw(session)
        if session.wantsSignIn { runtime?.putOffSignIn(session.agent) }
        if let thread = session.thread { runtime?.openThread(thread) }
    }

    /// You clicked it: you've seen its finish, and Boop follows it.
    func saw(_ session: SessionSummary) {
        news.saw(session.key)
        if let thread = session.thread { runtime?.follow(thread) }
    }

    /// Stops showing an agent's request, as a finger held on the board's
    /// does; it still waits for you where it runs.
    func dismiss(_ session: SessionSummary) {
        if session.wantsSignIn { runtime?.putOffSignIn(session.agent); return }
        guard let thread = session.thread, let id = session.request else { return }
        runtime?.dismiss(thread, request: id)
    }

    /// You've seen every finish.
    func sawNews() { news.sawAll() }

    /// Hides the "can't hear you" notice until the next try.
    func dismissMicTrouble() {
        runtime?.dismissMicTrouble()
    }

    /// How Boop's body stands, in the words the Overview's device line and
    /// notice, and Settings, use.
    struct DeviceState: Equatable {
        var connected: Bool
        /// Something only the person can fix, as the Overview's notice
        /// names it.
        var trouble: String?
        /// A sentence, for Settings, the device line's help and the notice.
        var detail: String
        /// The fix in full, for whoever wants it: behind Details.
        var more: String?
        /// Where the person fixes the trouble.
        var fix: Fix?

        enum Fix: Equatable {
            /// A pane of System Settings.
            case system(label: String, url: URL)
            /// Settings' firmware update.
            case update
            /// Boop's body on the screen, brought back.
            case showSimulator
        }
    }

    /// Where Bluetooth's trouble is fixed, by its cause. None for a Mac
    /// without Bluetooth.
    private static func bluetoothFix(_ cause: TransportTrouble.Cause) -> DeviceState.Fix? {
        let settings = "x-apple.systempreferences:"
        return switch cause {
        case .off: .system(label: "Open Bluetooth Settings", url: URL(string: settings + "com.apple.BluetoothSettings")!)
        case .notAllowed:
            .system(label: "Open Privacy & Security", url: URL(string: settings + "com.apple.preference.security?Privacy_Bluetooth")!)
        case .unsupported: nil
        }
    }

    /// Whether this build can have the simulator as Boop's body, on the
    /// screen in a window of the app's own: every build with its page, in
    /// Boop.app's Resources or beside a debug binary. One built with no
    /// Emscripten has none (app/tools/simulator.sh).
    nonisolated static let hasSimulator = BoardPage.folder != nil

    /// Whether Boop offers it: the one gate, `AppSettings.offersSimulator`,
    /// which debug mode (`--debug`, as `make dev` runs) opens too.
    var offersSimulator: Bool {
        Self.hasSimulator && (kept.offersSimulator ?? (AppSettings.simulatorForEveryone || CommandLine.arguments.contains("--debug")))
    }

    /// Where Boop lives: this Mac, its board (its gadget, in what people
    /// read), or the simulator, a board on the screen.
    enum Home: Hashable { case mac, gadget, screen }

    /// The one you picked, there or not.
    var home: Home {
        if usingSimulator { return .screen }
        return given == .none || given == .bluetooth && !seeksBoard ? .mac : .gadget
    }

    /// The ones to pick from. A run given a USB board has no other, and one
    /// given none has no gadget. The simulator is there while it's offered,
    /// or picked already, so that it can always be left.
    var homes: [Home] {
        var homes: [Home] = given == .bluetooth ? [.mac, .gadget] : given == .none ? [.mac] : [.gadget]
        if offersSimulator && devices != nil || usingSimulator { homes.append(.screen) }
        return homes
    }

    /// Boop moves. Off the Mac macOS may ask about Bluetooth.
    func live(on home: Home) {
        guard home != self.home else { return }
        guard home != .screen else { return use(.simulator) }
        guard usingSimulator else { return seekBoard(home == .gadget) }
        // The runtime takes its link as it starts, and this one's was made
        // for the simulator.
        rememberBody(.board)
        change { $0.seeksBoard = home == .gadget }
        devices = nil
        (usingSimulator, startOnSimulator) = (false, false)
        restart()
    }

    /// What Settings says when the hook client is missing.
    static var clientMissing: String {
        AboutThisMac.isApp() ? "Part of Boop is missing, the part your agents talk to. Install Boop again." : "agent-hook isn’t built. Run make dev again."
    }

    /// Boop's body from now on, the choice kept for the next launch.
    func use(_ choice: DeviceChoice) {
        rememberBody(choice)
        if let devices {
            devices.choose(choice)
        } else {
            // Not looking for a board, it runs with no link to choose on.
            usingSimulator = choice == .simulator
            startOnSimulator = usingSimulator
            restart()
        }
    }

    /// Looks for a board over Bluetooth, which macOS may ask about, or
    /// stops. The runtime takes a link only as it starts.
    func seekBoard(_ on: Bool) {
        guard on != seeksBoard else { return }
        change { $0.seeksBoard = on }
        if given == .bluetooth { restart() }
    }

    /// Brings Boop's body back onto the screen.
    func showSimulator() { BoardWindow.shared.show() }

    var device: DeviceState {
        let how = switch link {
        case .bluetooth: "Bluetooth"
        case .usb: "USB"
        case .none: ""
        }
        // "Over Bluetooth", "On your screen", under the row's "Connected".
        let over = usingSimulator ? "On your screen" : "Over \(how)"
        guard let status else {
            return startError == nil ? DeviceState(connected: false, detail: "\(name) is starting.")
                : DeviceState(connected: false, detail: "\(name) isn’t running, so it isn’t looking for its body.")
        }
        if link == .none {
            return DeviceState(connected: false, detail: paired != nil ? "Disconnected. \(name) is on this Mac for now." : seekable ? "\(name)’s gadget for your desk. Plug it in, then connect it."
                : "This copy of Boop runs without a device.")
        }
        guard status.connected else {
            if let why = status.linkTrouble {
                return DeviceState(connected: false, trouble: "\(name) can’t look for its body", detail: why.cause == .notAllowed ? "Bluetooth is off for Boop in Privacy & Security." : why.words,
                                   fix: Self.bluetoothFix(why.cause))
            }
            if usingSimulator, !BoardWindow.shared.isShown {
                return DeviceState(connected: false, trouble: "\(name) is put away",
                                   detail: "\(name) lives on your screen. Show it to bring \(name) back.",
                                   fix: .showSimulator)
            }
            if usingSimulator {
                return DeviceState(connected: false, detail: "Waking up on your screen.")
            }
            return DeviceState(connected: false, detail: "Looking for it over \(how). Plug it into USB power.")
        }
        // Both firmware troubles are fixed by Settings' update, when the app carries one.
        let update: DeviceState.Fix? = firmwareOffer == nil ? nil : .update
        // Its firmware doesn't fit the app, so it gets the looks but no
        // reactions (linkkit/SPEC.md §6).
        if let why = status.deviceTrouble {
            // In plain words, with an update to give it; LinkKit's own
            // ("flash it", for a build that carries none) behind Details.
            return DeviceState(connected: true, trouble: "\(name)’s board needs an update",
                               detail: "It’s older than this app, so \(name) can’t react.",
                               more: why, fix: update)
        }
        // Its firmware has another character pack's faces: it works, but
        // draws its startup mood for a mood it doesn't have.
        if status.device?.pack != nil, status.device?.hasThePack == false {
            return DeviceState(connected: true, trouble: "\(name)’s board has another character’s faces",
                               detail: "Some won’t match until it has this app’s firmware.",
                               fix: update)
        }
        // Its card's voice isn't the app's, so it gets no takes.
        // `none` is no card, one it can't read, or no pack on it.
        if let voice = status.device?.voice, status.device?.hasTheVoice == false {
            let card = voice == "none" ? "The board’s card has no voice file" : "The board’s card has another voice file"
            return DeviceState(connected: true, trouble: "\(name) has lost its voice",
                               detail: "\(card). Copy this app’s onto it, then press the board’s reset button.",
                               more: "The voice file is the character pack’s voice/voice.bin, copied onto the card as boop/voice.bin. "
                                   + "The card must be FAT32: cards over 32 GB come as exFAT, so format one first.")
        }
        return DeviceState(connected: true, detail: over)
    }

    /// Settings as they are, with or without a runtime.
    private var kept: AppSettings {
        status?.settings ?? stateDir.map { AppSettings.load(from: $0) } ?? AppSettings()
    }

    /// How loud Boop is, 0 to 10; whether your agents are down the side of
    /// the screen; and whether it's Lively.
    var volume: Int { kept.volume }
    var stackOn: Bool { kept.stack.on }
    var isLively: Bool { kept.tier == .lively }

    /// Boop's colour, before its runtime too.
    func pick(color: Int) {
        setup.color = color
        if runtime != nil { change { $0.color = color } }
    }
    /// Whether Boop may look for Codex approvals in its sidebar.
    var codexApprovalAlerts: Bool { kept.codexApprovalAlerts }
    func readsLimits(_ agent: Agent) -> Bool { kept.readsLimits(agent) }

    /// Changes Settings (`Runtime.change`), the one way in for the
    /// popover and onboarding. The views show it at once; the runtime's
    /// next status confirms it. With no runtime it's only kept, for the
    /// next one to read.
    func change(_ edit: @escaping @Sendable (inout AppSettings) -> Void) {
        if var next = status {
            edit(&next.settings)
            if next != status { status = next }
        }
        // The stack and the menu bar go by this one.
        if var next = latest {
            edit(&next.settings)
            latest = next
        }
        if let runtime {
            runtime.change(edit)
        } else if let stateDir {
            do { try AppSettings.update(in: stateDir, edit) } catch { log("settings: can't save: \(error)") }
        }
    }

    /// Lively: Boop thinks with `tool`, in the soul `id`. The pack's own
    /// is kept as none.
    func makeLively(with tool: WriterTool, soul id: String) {
        change {
            $0.writer = tool
            $0.soul = id == Soul.defaultID ? nil : id
        }
    }

    /// Back to Standard. The soul is kept, for coming back.
    func makeStandard() {
        change { $0.writer = nil }
    }

    /// Settings' "Show Boop where it sits": starts waiting for the tap, or
    /// stops.
    func showWhereBoopSits() {
        status?.placing.toggle()
        runtime?.showWhereBoopSits()
    }

    /// Signs in to the tool Boop thinks with, by the tool's own command in
    /// Terminal, where you see it. Boop picks it up within half a minute.
    func signInToWriter() {
        if let tool = status?.settings.writer { signIn(to: tool) }
    }

    /// The same for a tool Boop is only offered to think with.
    func signIn(to tool: WriterTool) {
        guard let script = tool.signInScript() else { return }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("boop-sign-in.command")
        do {
            try Data(script.utf8).write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
        } catch { return }
        Outside.open(file)
    }

    /// Gives Boop a new name, then starts the runtime again under it, so
    /// every place the name lives reads it. `done` gets why not, or nil.
    func rename(_ name: String, done: @escaping @MainActor (String?) -> Void) {
        guard let runtime else { return done("\(self.name) isn’t running.") }
        runtime.rename(to: name) { result in
            Task { @MainActor [weak self] in
                switch result {
                case .success(let renamed):
                    done(nil)
                    if renamed { self?.restart() }
                case .failure(let refusal):
                    done("Couldn’t rename: \(refusal.description).")
                }
            }
        }
    }

    /// Opens "Report a bug": the person says what went wrong, and Boop
    /// makes a zip of what it knew for them to email to the Boop team
    /// (`BugReportWindow`). It works when Boop couldn't start, too.
    func reportBug() {
        BugReportWindow.shared.show(app: self)
    }

    /// What "Boop couldn't start" says, in plain words, above its Try again;
    /// the log keeps the error itself.
    static func startProblem(_ error: Error) -> String {
        switch error {
        case Runtime.OpenError.locked: "Another copy of Boop is already running. Quit it, then try again."
        case is HookServer.StartError: "Boop can’t listen for your agents. Quit any other copy of Boop, then try again."
        default: "Try again, or quit Boop and open it again."
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    let stateDir: URL
    /// Debug mode: everything printed to the terminal that
    /// started the app, and every pass to `debug.jsonl`.
    let debug: Bool
    let log: LogFile
    let model: AppModel
    /// Boop in the menu bar, and your agents down the side of the screen.
    private var menuBar: MenuBarItem?
    private var stack: StackWindow?
    let popover = NSPopover()
    private lazy var closesAway = ClosesAway(popover)
    /// The page a button there sent you out of Boop from (a key, a sign-in,
    /// a macOS setting), which the window opens on when you come back.
    private var returnTo: (pane: Pane, at: Date)?

    init(stateDir: URL, link: LinkSetting, debug: Bool) {
        self.stateDir = stateDir
        self.debug = debug
        log = LogFile(directory: stateDir, echo: debug)
        // On another folder the installer still reads the real hooks, as the
        // everyday Boop keeps them, so settings shows how they stand. `make
        // dev`'s changes them there too, when asked in Settings.
        let everyday = AppSettings.isEveryday(stateDir)
        let hookDir = everyday ? stateDir : AppSettings.defaultStateDir()
        let home = URL(fileURLWithPath: NSHomeDirectory())
        model = AppModel(installer: .boop(home: home, hookPath: hookDir.appendingPathComponent("bin/\(HookInstaller.client)").path),
                         cards: CardInstaller(home: home, serverPath: hookDir.appendingPathComponent("bin/\(CardInstaller.name)").path),
                         ownsHooks: everyday, changesHooks: AppSettings.mayChangeHooks(stateDir), link: link,
                         speechAccount: Keychain.speechAccount(for: stateDir))
        model.backupStateDir = model.changesHooks ? hookDir : nil
        model.stateDir = stateDir
        super.init()
    }

    /// A menu bar that's never shown. A menu-bar-only app has none, but
    /// ⌘X, ⌘C, ⌘V, ⌘A and ⌘Z reach a text field through the Edit menu's
    /// shortcuts, so without one the popover's fields (Boop's name in setup,
    /// The brain's key in settings) can't paste.
    static func editMenu() -> NSMenu {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z").keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let menu = NSMenu()
        // The app menu, seen while onboarding gives Boop a Dock icon and a
        // menu bar of its own: a way to quit that isn't only ⌘Q.
        let app = NSMenu(title: "Boop")
        app.addItem(withTitle: "Hide Boop", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(.separator())
        app.addItem(withTitle: "Quit Boop", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let appItem = NSMenuItem()
        appItem.submenu = app
        menu.addItem(appItem)
        let item = NSMenuItem()
        item.submenu = edit
        menu.addItem(item)
        return menu
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = AppDelegate.editMenu()
        model.placeHelpers = { [weak self] in self?.placeHelpers() }
        if model.ownsHooks {
            placeHelpers()
            // agent-hook sends to every socket listed in agent-hooks' folder:
            // Boop's is listed as a link.
            do {
                try HookSocket.register(stateDir.appendingPathComponent("boop.sock").path, as: "boop")
            } catch {
                log.write("hooks: can't list boop.sock in \(HookSocket.directory()): \(error)")
            }
            // A repair edits the agents' settings, so they're kept first.
            for agent in Agent.allCases where model.installer.health(agent) == .outdated {
                HookBackup.once(model.installer, agent, stateDir: stateDir)
            }
            let repaired = model.installer.repair()
            if !repaired.isEmpty {
                log.write("hooks: repaired \(repaired.map(\.rawValue).joined(separator: ", "))")
                model.restartAgents = true
            }
            // Every agent with hooks gets the card server, an app from before
            // it existed too.
            for agent in Agent.allCases where model.installer.health(agent) == .installed && !model.cards.installed(agent) {
                model.changeCards(agent) {
                    try model.cards.install(agent)
                    log.write("cards: registered with \(agent.rawValue)")
                    model.restartAgents = true
                }
            }
        } else {
            // The hooks run the everyday Boop's helpers whichever copy put
            // them in. This copy lists its own socket beside that Boop's, so
            // they reach it too (onboarding's live hello on `make dev`'s
            // folder), until it quits. On a Mac that only ever ran
            // `make dev` there are no helpers yet, and Settings can't offer
            // Connect without them.
            if model.changesHooks, !model.installer.clientInPlace { placeHelpers() }
            let name = AppSettings.copyName(stateDir)
            try? HookSocket.register(stateDir.appendingPathComponent("boop.sock").path, as: name)
            log.write("hooks: left alone at launch, since only the everyday Boop (\(AppSettings.defaultStateDir().path)) "
                      + "repairs them then; this copy hears them as \(name).sock")
        }
        // The hooks as the steps above left them, and the login item's state,
        // for Settings, before it's first opened.
        model.refreshInBackground()
        model.start = { [weak self] in self?.startRuntime() }
        model.restart = { [weak self] in self?.restartRuntime() }
        model.uninstall = { [weak self] in self?.uninstall() }
        model.log = { [log] in log.write($0) }
        // It starts on the body it was last given.
        if AppModel.hasSimulator, AppSettings.load(from: stateDir).simulator { model.startOnSimulator = true }
        model.rememberBody = { [stateDir, log] choice in
            do {
                try AppSettings.update(in: stateDir) { $0.simulator = choice == .simulator }
            } catch {
                log.write("settings: can't keep Boop's body: \(error)")
            }
        }
        // The runtime's latest, since the views' status waits for the popover.
        BoardWindow.shared.name = { [weak self] in self?.model.latest?.name ?? self?.model.name ?? "Boop" }
        BoardWindow.shared.beside = { [weak self] in self?.onboardingWindow }
        BoardWindow.shared.log = { [log] in log.write($0) }
        // The popover's Boop is the one on the screen, while there is one.
        BoardWindow.shared.onBody = { [model] in model.slime.follow($0) }

        BoardWindow.shared.openSettings = { [weak self] in self?.showSettings(.settings) }
        AgendaController.shared.open(stateDir: stateDir) { [model] edit in model.change(edit) }
        AgendaController.shared.showToday = { [weak self] in
            CalendarReview.shared.schedule = true
            self?.showSettings(.alerts)
        }

        let host = NSHostingController(rootView: PopoverView(model: model) { [weak self] in self?.popover.performClose(nil) })
        host.sizingOptions = [.preferredContentSize]
        popover.contentViewController = host
        popover.behavior = .transient
        // Panes change height; an animated resize would clip them mid-way.
        popover.animates = false
        popover.delegate = self

        // The first launch is onboarding, in its own window, and the menu
        // bar waits for it. Past the name, the runtime runs.
        let memory = try? MemoryStore(directory: stateDir, log: { [log] in log.write($0) })
        if let act = Onboarding.resume(isSetUp: memory?.isSetUp == true, saved: AppSettings.load(from: stateDir).onboarding) {
            log.write("onboarding: from \(act.rawValue)")
            // Past the name it's kept, and the steps call it by it before
            // the runtime's first status.
            if let name = memory?.name { model.setup.name = name }
            showOnboarding(at: act)
            if act.afterNaming { startRuntime() }
            // What the act does as it opens, as if it had just been moved to.
            onboarding?.entered(act)
        } else {
            makeStatusItem()
            startRuntime()
        }
    }

    /// The menu-bar icon and its popover: the app, once onboarding is done.
    func makeStatusItem() {
        guard menuBar == nil else { return }
        let settings = { [weak self] in self?.showSettings(.settings) ?? () }
        menuBar = MenuBarItem(model: model, click: { [weak self] in self?.togglePopover() }, openTalk: { [weak self] in
            guard let self else { return }
            if !popover.isShown { showPopover() }
            model.pane = .overview
            model.startTalking()
        }, openSettings: settings)
        stack = StackWindow(model: model, openSettings: settings) { [weak self] in
            // An agent was asked for, not the page you left.
            self?.returnTo = nil
            self?.model.pane = .overview
            self?.model.tab = .now
            if self?.popover.isShown == false { self?.showPopover() }
        }
        // With no body, your alerts show under the icon.
        let card = AlertCard(model: model) { [weak self] in self?.menuBar?.item.button?.window?.frame }
        AgendaController.shared.card = card.show
        updateOutside()
        warmPopover()
    }

    /// The popover's first open as quick as the ones after it: a moment
    /// after the icon appears, while nothing waits on it, its Boop's page
    /// loads and its views are laid out, so it opens without a black tile
    /// that fills in. The first open would make both anyway, and keep them.
    /// Your agents' Boops, and the World tab's land and small Boops too, so
    /// each opens whole.
    func warmPopover() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, !popover.isShown else { return }
            if SlimeFeed.canShow { model.slime.preload() }
            popover.contentViewController?.view.layoutSubtreeIfNeeded()
            SmallBoop.warm(model.color)
            WorldScene.warm()
            warmPages(AppModel.slowPages)
        }
    }

    /// Lays each page out once while the popover is closed, one at a time
    /// with a breath between, until it's opened.
    private func warmPages(_ pages: [(Pane, Tab)]) {
        guard let page = pages.first else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard let self, !popover.isShown, let view = popover.contentViewController?.view else { return }
            model.warm(page, in: view)
            warmPages(Array(pages.dropFirst()))
        }
    }

    // MARK: Onboarding

    var onboardingWindow: NSWindow?
    var onboarding: OnboardingModel?

    func showOnboarding(at act: Onboarding.Act) {
        let onboarding = OnboardingModel(app: model, act: act, stateDir: stateDir)
        onboarding.startRuntime = { [weak self] in self?.startRuntime() }
        onboarding.finished = { [weak self] in self?.finishOnboarding() }
        onboarding.log = { [log] in log.write($0) }
        // A Boop turned all the way down is quiet here too.
        OnboardingSound.enabled = AppSettings.load(from: stateDir).volume > 0
        self.onboarding = onboarding
        model.onboardingShown = true
        // Its slime's page loads with the window, and every act shows it.
        if SlimeFeed.canShow { onboarding.feed.preload() }
        let window = NSWindow(contentViewController: NSHostingController(rootView: OnboardingView(model: onboarding)))
        // No close button: it ends at the finale; ⌘Q quits, and the next
        // launch picks up where it left off.
        window.styleMask = [.titled, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.title = "Welcome to Boop"
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.setContentSize(OnboardingView.size)
        window.center()
        onboardingWindow = window
        // Until the menu-bar icon, the window is all there is of Boop: a
        // Dock icon and ⌘Tab bring it back from behind other windows.
        NSApp.setActivationPolicy(.regular)
        bringOnboardingForward()
    }

    /// The window in front of every other app's, when it opens, and when
    /// Boop is opened again or its Dock icon clicked.
    func bringOnboardingForward() {
        guard let window = onboardingWindow else { return }
        NSApp.activate()
        // macOS may refuse an app the activation it didn't ask for; the
        // window comes to the front either way.
        window.orderFrontRegardless()
        window.makeKey()
    }

    /// Opening Boop again while it runs (from Finder, Spotlight or the
    /// Dock): onboarding's window, or the popover.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // Boop's body on the screen comes back too.
        if model.usingSimulator { BoardWindow.shared.show() }
        if onboardingWindow != nil { bringOnboardingForward() } else if !popover.isShown { showPopover() }
        return false
    }

    /// Onboarding's last button: the menu-bar icon appears, the window
    /// shrinks into it, and it blinks twice so you see where Boop went.
    func finishOnboarding() {
        // Gone, so the runtime's taps reach it no more. Its
        // slime stops once the window has gone.
        let feed = onboarding?.feed
        onboarding = nil
        startRuntime()
        model.runtime?.asksForTap(false)
        makeStatusItem()
        guard let window = onboardingWindow else {
            feed?.close()
            return
        }
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        // A turn of the run loop, so the menu bar has placed the new icon.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            guard let self else { return }
            let target = menuBar?.item.button?.window?.frame
                ?? NSRect(x: window.frame.maxX - 40, y: window.frame.maxY - 30, width: 30, height: 22)
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = still ? 0 : 0.45
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.5, 0, 0.75, 0)
                window.animator().setFrame(NSRect(x: target.midX - 30, y: target.midY - 20, width: 60, height: 40), display: true)
                window.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                Task { @MainActor in
                    window.orderOut(nil)
                    feed?.close()
                    self?.onboardingWindow = nil
                    self?.model.onboardingShown = false
                    // The menu-bar app from now on: no Dock icon.
                    NSApp.setActivationPolicy(.accessory)
                    if !still { self?.menuBar?.blink(times: 2) }
                }
            })
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.runtime?.stop()
        // A copy on another folder takes its socket's listing with it.
        guard !model.ownsHooks else { return }
        _ = try? HookSocket.unregister(stateDir.appendingPathComponent("boop.sock").path, as: AppSettings.copyName(stateDir))
    }

    /// What the hooks run and read, where the everyday Boop keeps it:
    /// `agent-hook`, `boop-cards`, and what Claude reads at each session's
    /// start (`CardTool.context`).
    func placeHelpers() {
        place(HookInstaller.client, at: model.installer.hookPath)
        place(CardInstaller.name, at: model.cards.serverPath)
        let context = URL(fileURLWithPath: model.installer.hookPath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent(CardTool.contextFile)
        do {
            try Data(CardTool.context.utf8).write(to: context, options: .atomic)
        } catch {
            log.write("cards: can't write \(CardTool.contextFile): \(error)")
        }
    }

    /// The hooks call a stable copy of agent-hooks' `agent-hook` in the
    /// state directory, and the agents a stable copy of `boop-cards`, so a
    /// rebuilt or moved app doesn't break them: `name`, from beside the
    /// app's binary, to `path`.
    func place(_ name: String, at path: String) {
        let fm = FileManager.default
        let target = URL(fileURLWithPath: path)
        guard let built = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent(name),
              fm.isExecutableFile(atPath: built.path) else {
            let placed = fm.isExecutableFile(atPath: path) ? "keeping the copy in place" : "it can't be installed or repaired"
            log.write("install: no \(name) next to the app; \(placed)")
            return
        }
        if fm.contentsEqual(atPath: built.path, andPath: target.path) { return }
        do {
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            let staged = target.appendingPathExtension("new")
            try? fm.removeItem(at: staged)
            try fm.copyItem(at: built, to: staged)
            _ = try fm.replaceItemAt(target, withItemAt: staged)
        } catch {
            log.write("install: can't place \(name): \(error)")
        }
    }

    let presenceSignals = PresenceSignals()
    let alongReader = AlongReader()
    var screens: NSObjectProtocol?

    /// Starts the runtime, once.
    func startRuntime() {
        guard model.runtime == nil else { return }
        // In debug mode (`make dev`) the dashboard can drive it; without
        // --debug, as Boop.app runs, it stays deaf to it.
        var options = runtimeOptions(stateDir: stateDir, socketPath: stateDir.appendingPathComponent("boop.sock").path,
                                     link: model.link, debug: debug, devLines: debug,
                                     mac: model.slime, log: log)
        // Here and away: the Mac's idle time on
        // every tick, and its locks, sleeps and wakes below.
        options.idleMs = PresenceSignals.idleMs
        options.keyIdleMs = PresenceSignals.keyIdleMs
        // The rest of you at the Mac (`Along`), never content.
        alongReader.start()
        options.along = { [alongReader] in alongReader.read() }
        // The readers of your day (`ReadingSource`), one per source that
        // reads the Mac; the runtime starts and stops them.
        let meetings = MeetingsReader(log: options.log)
        AgendaController.shared.meetings = meetings
        options.sources = [FrontAppReader(), BadgesReader(log: options.log), meetings, WeatherReader(log: options.log),
                           LimitsReader(asks: [.codex: CodexLimits.ask(home: URL(fileURLWithPath: ThreadName.codexHome)),
                                               .claude: ClaudeLimits.ask(folder: stateDir.appendingPathComponent("limits"))], log: options.log)]
        options.displays = { AlongReader.displays() }
        options.onScreen = { [place = model.slime.place] in BoardWindow.place.now ?? place.now }
        // Your prompts, read on this Mac on macOS 26 whenever Apple
        // Intelligence is on, even if it's turned on later.
        // The world of buddies: the live server, or BOOP_WORLD_URL's.
        options.worldURL = WorldClient.url()
        model.devices = options.link as? DeviceChooser
        if model.startOnSimulator { model.devices?.choose(.simulator) }
        do {
            let runtime = try Runtime(options)
            // Your alerts' cards go by the rules: each shows once they let
            // it (`Runtime.alert`), and is logged, facts only, as it shows
            // (`Runtime.alertShown`).
            AgendaController.shared.rules = runtime
            runtime.onChange = { [weak self] status in
                Task { @MainActor in
                    self?.model.take(status)
                    AgendaController.shared.use(status)
                    self?.updateOutside()
                    BoardWindow.shared.retitle()
                }
            }
            // The popover's Boop, with none on the screen: what the board is sent and
            // does by itself, in order.
            let slime = model.slime
            runtime.onBoardLine = { line in DispatchQueue.main.async { MainActor.assumeIsolated { slime.send(line) } } }
            runtime.onBoardTap = { button in DispatchQueue.main.async { MainActor.assumeIsolated { slime.tap(button: button) } } }
            runtime.onBoardGesture = { kind in DispatchQueue.main.async { MainActor.assumeIsolated { slime.felt(kind) } } }
            slime.onTouched = { [weak runtime] line in runtime?.touchedInWindow(line) }
            runtime.onBoardListening = { DispatchQueue.main.async { MainActor.assumeIsolated { slime.listening() } } }
            // Push-to-talk: the core says when the mic
            // is on; what it heard goes back to the runtime.
            let listener = SpeechListener(log: { [log] in log.write($0) }), talk = model.talk
            model.listener = listener
            // Weakly: a runtime that fails to start must go, and take its
            // lock with it, or "Try again" finds the folder still locked.
            runtime.onListen = { [weak runtime] (on: Bool) in
                guard let runtime else { return }
                if on {
                    listener.start { why in runtime.micFailed(why) }
                } else {
                    listener.stop { words in
                        Task { @MainActor in
                            if let words { runtime.said(words) } else { runtime.heardNothing() }
                        }
                    }
                }
            }
            listener.onWords = { words in Task { @MainActor in talk.words = words } }
            listener.onLevel = { level in Task { @MainActor in talk.voice.heard(level) } }
            runtime.onAnswer = { words in Task { @MainActor in talk.answered(words) } }
            // Onboarding listens for a tap on the board, while it's there.
            runtime.onTap = { [weak self] in Task { @MainActor in self?.onboarding?.tapped() } }
            runtime.onHeard = { words in Task { @MainActor in talk.sent(words) } }
            runtime.onAgentHook = { [weak self] agent in
                Task { @MainActor in
                    if let source = Agent(rawValue: agent) { self?.model.heard(source) }
                }
            }
            try runtime.start()
            // Only once it runs, so a failed start leaves nothing holding it.
            presenceSignals.start { [weak runtime] in runtime?.presence($0) }
            // A display coming or going: is the one Boop sits by still there?
            screens = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
            ) { [weak runtime] _ in runtime?.displaysChanged() }
            model.runtime = runtime
            runtime.asksForTap(onboarding?.progress.asksForTap == true)
            model.shareCodexHooks()
            model.startError = nil
            runtime.refresh()
        } catch {
            log.write("boop: can't start: \(error)")
            model.startError = AppModel.startProblem(error)
            updateOutside()
        }
    }

    /// Stops the runtime and starts a new one on the same folder and body:
    /// after a rename, which the runtime reads only as it starts.
    func restartRuntime() {
        guard let old = model.runtime else { return }
        log.write("boop: starting again, to read what changed")
        presenceSignals.stop()
        model.startOnSimulator = model.usingSimulator
        old.onChange = nil
        AgendaController.shared.rules = nil
        old.stop()
        model.runtime = nil
        startRuntime()
    }

    /// What shows outside the window follows every status.
    private func updateOutside() {
        menuBar?.update()
        stack?.update()
    }

    private func showSettings(_ pane: Pane) {
        guard menuBar != nil else { bringOnboardingForward(); return }
        model.pane = pane
        if !popover.isShown { showPopover() }
    }

    // The macOS permission sheet temporarily takes focus from this
    // transient popover. Keep the person on the same settings page.
    func popoverShouldClose(_ popover: NSPopover) -> Bool {
                // macOS asking for the microphone, or for your calendar, is no click away.
        if model.talk.phase == .listening, SpeechListener.undecided { return false }
        return model.pane != .alerts || !CalendarReview.shared.requestingAccess
    }

    func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
        } else if !closesAway.closedByThisPress() {
            showPopover()
        }
    }

    /// The keys go to the page, not to the popover's own window, which
    /// closes on Esc before the page can go back.
    static func giveKeys(_ popover: NSPopover) {
        guard let view = popover.contentViewController?.view else { return }
        view.window?.makeKey()
        view.window?.makeFirstResponder(view)
    }

    func showPopover() {
        guard let button = menuBar?.item.button else { return }
        if let left = returnTo, model.pane == .overview, -left.at.timeIntervalSinceNow < 600 { model.pane = left.pane }
        returnTo = nil
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        Self.giveKeys(popover)
        // Shown first: reading the agents' settings and the login item's
        // state waits on disk and on macOS, so it's done off the main
        // thread, and only what changed is shown when it's back.
        model.refreshInBackground()
        model.runtime?.refresh()
    }

    /// Before it's on screen: Boop draws where it is now, not
    /// the pose it had when the popover last closed, and the views catch
    /// up with the runtime's latest status.
    func popoverWillShow(_ notification: Notification) {
        model.slime.show(true)
        model.shown = true
        closesAway.watch(true)
    }

    /// Settings and the memory close back to the overview; setup stays where it was.
    func popoverDidClose(_ notification: Notification) {
        closesAway.watch(false)
        model.shown = false
        model.slime.show(false)
        // A finished update's word has been seen; one going on keeps going.
        if case .done = model.firmwareWrite { model.firmwareWrite = .idle }
        returnTo = Outside.sentYou ? (model.pane, Date()) : nil
        if model.pane != .overview { model.pane = .overview }
        // It opens on Now each time: most of the time, that's what's wanted.
        model.tab = .now
        OpenDetails.shared.foldLists()
        model.sawNews()
        // What you say through the board's own button goes on.
        if model.talk.phase != .off { model.endTalk() }
        model.worldSent = [:]
        // A half-typed name goes with Settings.
        model.renameDraft = nil
        model.renameError = nil
    }

    /// Settings' Uninstall: asks first, then takes out the hooks, the
    /// socket's listing, the hook client's copy and the login item, keeps
    /// the memory, moves Boop.app to the Trash and quits.
    func uninstall() {
        let name = model.name
        let bundled = AboutThisMac.isApp()
        let folder = (stateDir.path as NSString).abbreviatingWithTildeInPath
        popover.performClose(nil)
        NSApp.activate()
        let ask = NSAlert()
        ask.alertStyle = .warning
        ask.messageText = "Uninstall \(name)?"
        ask.informativeText = "\(name) takes its hooks and its cards out of Claude Code and Codex, stops opening at login"
            + (bundled ? ", moves Boop.app to the Trash" : "") + " and quits.\n\n"
            + "Its memory stays in \(folder), so if you install Boop again, it remembers you. Delete that folder to erase that too."
        // Never by Return alone.
        let go = ask.addButton(withTitle: "Uninstall")
        go.hasDestructiveAction = true
        go.keyEquivalent = ""
        ask.addButton(withTitle: "Cancel")
        guard ask.runModal() == .alertFirstButtonReturn else { return }
        guard model.ownsHooks else {
            log.write("uninstall: refused, since only the everyday Boop (\(AppSettings.defaultStateDir().path)) uninstalls")
            return
        }
        model.runtime?.stop()
        for agent in Agent.allCases { HookBackup.once(model.installer, agent, stateDir: stateDir) }
        let result = Uninstall.run(installer: model.installer, cards: model.cards, stateDir: stateDir,
                                   loginItem: model.loginItem)
        log.write("uninstall: removed " + (result.removed.isEmpty ? "nothing" : result.removed.joined(separator: ", "))
                  + (result.kept.isEmpty ? "" : "; left " + result.kept.joined(separator: "; "))
                  + (result.problems.isEmpty ? "" : "; couldn't remove " + result.problems.joined(separator: "; ")))
        if !result.problems.isEmpty {
            let told = NSAlert()
            told.messageText = "\(name) couldn’t take everything out"
            told.informativeText = result.problems.joined(separator: "\n")
            told.runModal()
        }
        if bundled {
            NSWorkspace.shared.recycle([Bundle.main.bundleURL]) { _, error in
                if let error { self.log.write("uninstall: can't move Boop.app to the Trash: \(error)") }
                Task { @MainActor in NSApp.terminate(nil) }
            }
        } else {
            NSApp.terminate(nil)
        }
    }
}
