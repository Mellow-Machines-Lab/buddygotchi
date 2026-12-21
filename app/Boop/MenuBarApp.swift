import AgentHooks
import AppKit
import BoopKit
import LinkKit
import SwiftUI

/// The menu-bar app: an icon that mirrors Boop and a popover.
/// Onboarding and Settings have their own windows.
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

enum Pane: Equatable {
    case overview, memory
}

/// The overview's three tabs: how things are now, Boop itself, and the
/// world of buddies. Now is where the popover opens.
enum Tab: String, CaseIterable, Equatable {
    case now, boop, world

    /// Its label: Now, Boop and World, whatever the buddy is called.
    var title: String { rawValue.capitalized }
}

/// What the person has chosen so far in onboarding: a name, and which
/// agents to watch. It lives in the app's model, so moving between
/// acts loses nothing.
struct SetupDraft {
    var name = ""
    var agents = Set(Agent.allCases)
    var includeRunningChats = true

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
    @Published var settingsTab = SettingsTab.buddy
    @Published var settingsDetail: SettingsDetail? {
        didSet { worldInSight() }
    }
    var openSettings: (SettingsTab?, SettingsDetail?) -> Void = { _, _ in }
    var settingsShown = false {
        didSet {
            if settingsShown { catchUp() }
            worldInSight()
        }
    }

    @Published var pane = Pane.overview {
        didSet { worldInSight() }
    }
    @Published var tab = Tab.now {
        didSet { worldInSight() }
    }
    /// The buddy whose card is open on the World tab, and what was sent it.
    /// The World tab's board: each buddy's own day, or the week.
    @Published var worldBoard = WorldPane.Board.today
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
    /// Whether the runtime was last told the World tab is open.
    private(set) var worldTabOpen = false

    /// Both windows present the same board and buddy card. Only the last
    /// visible World view leaving should dismiss the card and stop updates.
    private func worldInSight() {
        let open = (shown && pane == .overview && tab == .world)
            || (settingsShown && settingsDetail == .world)
        guard open != worldTabOpen else { return }
        worldTabOpen = open
        if !open, worldPick != nil { worldPick = nil }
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
                if ok { self.worldSent[id]?.sent.insert(kind) } else { self.worldSent[id]?.failed = kind }
            }
        }
    }
    /// Onboarding's window is open: its acts show the status too.
    var onboardingShown = false {
        didSet { if onboardingShown { catchUp() } }
    }
    @Published var setup = SetupDraft()
    /// What the views show. It changes only when what they show does, and
    /// only while the popover, Settings or onboarding is visible.
    @Published var status: Runtime.Status?
    /// The runtime's latest status, kept whether or not anything shows it:
    /// the menu-bar icon reads it, and `status` catches up with it when the
    /// popover opens.
    private(set) var latest: Runtime.Status?
    let slime = SlimeFeed(mirrorsBoard: true)
    @Published var hooks: [Agent: HookInstaller.Health] = [:]
    /// Live delivery this launch, independent of what's in the settings files.
    @Published var lastHook: [Agent: Date] = [:]
    @Published private(set) var codexDesktopRecovery = false
    @Published private(set) var codexApprovalAlerts = false
    @Published private(set) var codexApprovalAccess = false

    /// A new connection may offer recovery. Repair must never offer a choice
    /// it will ignore, or replace an existing user's saved preference.
    var offersCodexRecovery: Bool {
        ownsHooks && hooks[.codex] == .notInstalled && installer.detected(.codex) && installer.clientInPlace
    }

    func setDesktopRecovery(_ enabled: Bool) {
        guard ownsHooks, let stateDir, !enabled || hooks[.codex] == .installed else { return }
        do {
            try AppSettings.update(in: stateDir) { $0.codexDesktopRecovery = enabled }
            codexDesktopRecovery = enabled
            updateDesktopRecovery()
        } catch {
            hookErrors[.codex] = "Couldn’t save the Desktop setting."
        }
    }

    func updateDesktopRecovery() {
        guard ownsHooks else { return }
        runtime?.recoverCodexDesktop(codexDesktopRecovery && hooks[.codex] == .installed,
                                     home: installer.home, hookPath: installer.hookPath)
    }

    func setCodexApprovalAlerts(_ enabled: Bool) {
        guard ownsHooks, let stateDir, !enabled || hooks[.codex] == .installed else { return }
        do {
            try AppSettings.update(in: stateDir) { $0.codexApprovalAlerts = enabled }
            codexApprovalAlerts = enabled
            updateCodexApprovalAlerts()
        } catch {
            hookErrors[.codex] = "Couldn’t save the approval alert setting."
        }
    }

    /// Check access silently when returning from System Settings. Only the
    /// link in Codex settings opens the macOS privacy pane.
    private func refreshCodexApprovalAccess() {
        let allowed = ownsHooks && codexApprovalAlerts && hooks[.codex] == .installed
            && Runtime.canReadCodexApprovals
        if codexApprovalAccess != allowed { codexApprovalAccess = allowed }
    }

    private func updateCodexApprovalAlerts() {
        guard ownsHooks else { return }
        refreshCodexApprovalAccess()
        runtime?.watchCodexApprovals(codexApprovalAlerts && hooks[.codex] == .installed,
                                     home: installer.home, hookPath: installer.hookPath)
    }

    func loadDesktopRecovery() {
        guard ownsHooks, let stateDir else { return }
        let settings = AppSettings.load(from: stateDir)
        codexDesktopRecovery = settings.codexDesktopRecovery
        codexApprovalAlerts = settings.codexApprovalAlerts
        updateDesktopRecovery()
        updateCodexApprovalAlerts()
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
    /// Where the simulator is, in Boop's words.
    let simulatorWhere = "on your screen"
    /// Keeps the choice of body for the next launch (`AppSettings.simulator`).
    var rememberBody: (DeviceChoice) -> Void = { _ in }
    var devices: DeviceChooser? {
        didSet {
            devices?.onChoice { [weak self] choice in Task { @MainActor in self?.usingSimulator = choice == .simulator } }
            usingSimulator = devices?.choice == .simulator
        }
    }
    /// The firmware Boop.app carries for each board (none for `make dev`'s bare binary).
    var boardFirmware = BoardFirmware.bundled()
    /// Writing firmware onto the board over USB, from Settings.
    enum FirmwareWrite: Equatable {
        case idle
        case writing(Double)
        case done(String)
        case failed(String)
    }
    @Published var firmwareWrite = FirmwareWrite.idle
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
    /// False on a folder other than the everyday one: then this copy never
    /// changes the real hooks.
    let ownsHooks: Bool
    /// Where `HookBackup` keeps the agents' settings from before Boop
    /// changed them; nil keeps none (snapshots).
    var backupStateDir: URL?
    let link: LinkSetting
    var runtime: Runtime?
    /// Boop's folder, for a bug report from a Boop that couldn't start.
    var stateDir: URL?
    /// Starts the runtime again, after it couldn't start.
    var start: () -> Void = {}
    /// Stops the runtime and starts a new one, which reads what changed
    /// on disk: a new name.
    var restart: () -> Void = {}
    /// The new name being typed in Settings' Name row: nil while it isn't
    /// being renamed. Why the last rename failed, until the next try.
    @Published var renameDraft: String?
    @Published var renameError: String?
    /// Asks, then takes Boop off this Mac and quits (`Uninstall`).
    var uninstall: () -> Void = {}
    /// The Keychain entry this copy keeps Jev's key in
    /// (`Keychain.account(for:)`).
    let keyAccount: String
    /// Reads Jev's key. Settings calls it off the main thread, since the
    /// Keychain may stop to ask for access; snapshots read none.
    var readKey: @Sendable () -> String?
    /// The Keychain entry this copy keeps full voice's speech key in
    /// (`Keychain.speechAccount(for:)`), and its read, as `readKey`'s.
    let speechAccount: String
    var readSpeechKey: @Sendable () -> String?

    init(installer: HookInstaller, cards: CardInstaller, ownsHooks: Bool = true, link: LinkSetting, keyAccount: String,
         speechAccount: String = "speech") {
        self.installer = installer
        self.cards = cards
        self.ownsHooks = ownsHooks
        self.link = link
        self.keyAccount = keyAccount
        readKey = { Keychain.jevKey(account: keyAccount) }
        self.speechAccount = speechAccount
        readSpeechKey = { Keychain.speechKey(account: speechAccount) }
        refreshHooks()
    }

    /// Saves Jev's key in this copy's entry, off the main thread, since
    /// the Keychain may stop to ask, and gives it to the brain from the
    /// next event. True when the Keychain holds it.
    func saveKey(_ key: String) async -> Bool {
        let key = Keychain.cleaned(key), account = keyAccount
        guard await Task.detached(operation: { Keychain.setJevKey(key, account: account) }).value else { return false }
        runtime?.reloadBrain(jevKey: key.isEmpty ? nil : key)
        return true
    }

    /// Saves full voice's speech key, off the main thread. Full voice
    /// reads it for each line, so it counts from the next one.
    func saveSpeechKey(_ key: String) async -> Bool {
        let key = Keychain.cleaned(key), account = speechAccount
        guard await Task.detached(operation: { Keychain.setSpeechKey(key, account: account) }).value else { return false }
        runtime?.reloadSpeechKey()
        return true
    }

    static let speechKeys = URL(string: "https://elevenlabs.io/app/settings/api-keys")!

    var name: String { status?.name ?? "Boop" }

    /// A status from the runtime. The work stream's lanes are left out:
    /// they change every few hundred milliseconds while an agent works,
    /// and only the board's mirror shows them, which the board's own lines
    /// feed. Onboarding keeps them: its own slime shows the agent's work
    /// after the hello, fed its snapshot, not the board's lines.
    /// The views get it only when it changed and something shows it.
    func take(_ status: Runtime.Status) {
        var status = status
        if !onboardingShown { status.snapshot.calls = [] }
        latest = status
        if shown || onboardingShown || settingsShown { catchUp() }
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
            firmwareWrite = .failed("this Boop is using the board's USB port itself. Update it from Boop.app, over Bluetooth.")
            return
        }
        let ports = BoardFirmware.usbPorts()
        guard let port = ports.first else {
            firmwareWrite = .failed("plug \(name)'s body into this Mac with a USB cable that carries data, then try again.")
            return
        }
        guard ports.count == 1 else {
            firmwareWrite = .failed("more than one board is plugged in. Leave only \(name)'s, then try again.")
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
    /// How much it says, chosen in settings.
    var talk: Talk { status?.talk ?? .default }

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
        if before[.codex] != now[.codex] {
            updateDesktopRecovery()
            updateCodexApprovalAlerts()
        }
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
                if self.settingsShown { self.refreshCodexApprovalAccess() }
                if self.loginItemState != login { self.loginItemState = login }
            }
        }
    }

    /// Only an explicit connection with the disclosure visible can enable
    /// Desktop activity. Startup repairs and upgrades keep the saved choice.
    func install(_ agent: Agent, includeRunningChats: Bool? = nil) {
        let newCodex = agent == .codex && offersCodexRecovery
        changeHooks(agent) {
            try installer.install(agent)
            changeCards(agent) { try cards.install(agent) }
        }
        if newCodex, let includeRunningChats, hookErrors[agent] == nil,
           hooks[agent] == .installed, includeRunningChats != codexDesktopRecovery {
            setDesktopRecovery(includeRunningChats)
        }
    }

    func remove(_ agent: Agent) {
        changeHooks(agent) {
            try installer.remove(agent)
            changeCards(agent) { _ = try cards.remove(agent) }
            if agent == .codex, let stateDir, codexDesktopRecovery || codexApprovalAlerts {
                try AppSettings.update(in: stateDir) {
                    $0.codexDesktopRecovery = false
                    $0.codexApprovalAlerts = false
                }
                codexDesktopRecovery = false
                codexApprovalAlerts = false
            }
        }
    }

    /// The card server's entry goes in and out with the hooks. Its failing
    /// is only logged: the hooks are what Boop needs.
    func changeCards(_ agent: Agent, _ change: () throws -> Void) {
        do { try change() } catch { log("cards: \(agent.rawValue): \(error.localizedDescription)") }
    }

    /// Only a change that worked asks for a restart; one that failed says
    /// why on the agent's row.
    private func changeHooks(_ agent: Agent, _ change: () throws -> Void) {
        hookErrorsDismissed.remove(agent)
        guard ownsHooks else {
            hookErrors[agent] = "only your everyday Boop does that. Change them there."
            return
        }
        var why: String?
        if let backupStateDir { HookBackup.once(installer, agent, stateDir: backupStateDir) }
        do {
            try change()
            restartAgents = true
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

    var listening: Bool { status?.listening == true }

    /// Jev's docs, at TypeSafe, the one page of theirs Boop knows. They
    /// don't say where a key comes from, so a link says only what it is.
    static let jevDocs = URL(string: "https://docs.typesafe.ai/api")!

    /// How things are, in a few words: the Overview's status line, and the
    /// menu-bar icon's tooltip and what VoiceOver reads for it.
    var headline: String { headline(of: status) }

    /// `status`'s headline: the menu-bar icon's reads the runtime's latest.
    func headline(of status: Runtime.Status?) -> String {
        guard let s = status?.snapshot else {
            return startError == nil ? "Waking up…" : "Not running"
        }
        if status?.listening == true { return "Listening…" }
        if s.waiting > 0 { return s.waiting == 1 ? "Needs you" : "\(s.waiting) sessions need you" }
        switch s.doing {
        case "working": return "Working"
        case "idle" where s.music: return "Likes your music"
        case "idle": return "Resting"
        default: return "Napping"
        }
    }

    /// The mic button: click to talk, click again to send.
    func toggleTalk() {
        runtime?.setListening(!listening)
    }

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
        /// A word or two, for the Overview.
        var short: String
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

    /// Whether this build offers the simulator as Boop's body, on the
    /// screen in a window of the app's own: every build with its page, in
    /// Boop.app's Resources or beside a debug binary. One built with no
    /// Emscripten has none (app/tools/simulator.sh).
    nonisolated static let offersSimulator = BoardWindow.folder != nil

    /// What Settings says when the hook client is missing.
    static var clientMissing: String {
        AboutThisMac.isApp() ? "Boop's hook helper is missing. Install Boop again." : "agent-hook isn't built. Run make dev again."
    }

    /// Boop's body from now on, the choice kept for the next launch.
    func use(_ choice: DeviceChoice) {
        devices?.choose(choice)
        rememberBody(choice)
    }

    /// Makes the simulator Boop's body: now, if the runtime runs, else as it
    /// starts, so the board isn't looked for first.
    func useSimulator() {
        if devices != nil {
            use(.simulator)
        } else {
            startOnSimulator = true
            rememberBody(.simulator)
        }
    }

    /// Brings Boop's body back onto the screen.
    func showSimulator() { BoardWindow.shared.show() }

    var device: DeviceState {
        let how = switch link {
        case .bluetooth: "Bluetooth"
        case .usb: "USB"
        case .none: ""
        }
        // "Connected over Bluetooth", "Connected on your screen".
        let over = usingSimulator ? simulatorWhere : "over \(how)"
        guard let status else {
            return startError == nil ? DeviceState(connected: false, short: "Starting…", detail: "\(name) is starting.")
                : DeviceState(connected: false, short: "Not running", detail: "\(name) isn't running, so it isn't looking for its body.")
        }
        if link == .none {
            return DeviceState(connected: false, short: "No device", detail: "This copy of Boop runs without a device.")
        }
        guard status.connected else {
            if let why = status.linkTrouble {
                return DeviceState(connected: false, trouble: "\(name) can't look for its body", short: "No \(how)", detail: why.words,
                                   fix: Self.bluetoothFix(why.cause))
            }
            if usingSimulator, !BoardWindow.shared.isShown {
                return DeviceState(connected: false, trouble: "\(name) is put away", short: "Put away",
                                   detail: "\(name) lives on your screen. Show it to bring \(name) back.",
                                   fix: .showSimulator)
            }
            if usingSimulator {
                return DeviceState(connected: false, short: "Looking…", detail: "Waking up on your screen.")
            }
            return DeviceState(connected: false, short: "Looking…", detail: "Looking for it over \(how). Plug it into USB power.")
        }
        // Both firmware troubles are fixed by Settings' update, when the app carries one.
        let update: DeviceState.Fix? = firmwareOffer == nil ? nil : .update
        // Its firmware doesn't fit the app, so it gets the looks but no
        // reactions (linkkit/SPEC.md §6).
        if let why = status.deviceTrouble {
            // With an update to give it, say so in plain words; LinkKit's own
            // ("flash it") is for a build that carries none.
            return DeviceState(connected: true, trouble: "\(name)'s body has the wrong firmware", short: "Wrong firmware",
                               detail: update == nil ? "Connected \(over), but \(why)."
                                   : "Connected \(over), but its firmware doesn't match this app, so \(name) "
                                   + "can't react. Update its firmware.",
                               more: update == nil ? nil : why, fix: update)
        }
        // Its firmware has another character pack's faces: it works, but
        // draws its startup mood for a mood it doesn't have.
        if let pack = status.device?.pack, status.device?.hasThePack == false {
            return DeviceState(connected: true, trouble: "\(name)'s body has another character's faces", short: "Other character",
                               detail: "Connected \(over), but the board was built with the \(pack) character pack, "
                                   + "and the app runs \(DeviceInfo.appPack), so some faces won't match. "
                                   + (update == nil ? "Flash the board with the app's character pack." : "Update its firmware."),
                               fix: update)
        }
        // Its card's voice isn't the app's, so it gets no takes.
        // `none` is no card, one it can't read, or no pack on it.
        if let voice = status.device?.voice, status.device?.hasTheVoice == false {
            let card = voice == "none" ? "it has no card, or no voice file on its card" : "its card's voice file isn't this app's"
            return DeviceState(connected: true, trouble: "\(name) has lost its voice", short: "No voice",
                               detail: "Connected \(over), but \(card), so \(name) can't talk. "
                                   + "Put this app's voice file on the card, then press the board's reset button.",
                               more: "The voice file is the character pack's voice/voice.bin, copied onto the card as boop/voice.bin. "
                                   + "The card must be FAT32: cards over 32 GB come as exFAT, so format one first.")
        }
        return DeviceState(connected: true, short: "Connected", detail: "Connected \(over).")
    }

    // The switches show the change at once; the runtime's next status confirms it.

    func setColor(_ color: Int) {
        guard status?.snapshot.color != color else { return }
        status?.snapshot.color = color
        runtime?.setColor(color)
    }

    func setVolume(_ volume: Int) {
        guard status?.snapshot.vol != volume else { return }
        status?.snapshot.vol = volume
        runtime?.setVolume(volume)
    }

    /// Settings' "Show Boop where it sits": starts waiting for the tap, or
    /// stops.
    func showWhereBoopSits() {
        status?.placing.toggle()
        runtime?.showWhereBoopSits()
    }

    /// Standard or Lively, from the next event.
    func setTier(_ tier: Tier) {
        guard status?.tier != tier else { return }
        status?.tier = tier
        if tier == .standard { status?.temperament = nil }
        runtime?.setTier(tier)
    }

    func setTemperament(_ temperament: Temperament) {
        guard let current = status?.temperament, current != temperament else { return }
        status?.temperament = temperament
        runtime?.setTemperament(temperament)
    }

    /// Takes effect from the next event.
    func setSwearing(_ on: Bool) {
        guard status?.swearing != on else { return }
        status?.swearing = on
        runtime?.setSwearing(on)
    }

    func setAddress(_ title: AddressTitle?, frequency: AddressFrequency) {
        status?.addressTitle = title
        status?.addressFrequency = frequency
        runtime?.setAddress(title, frequency: frequency)
    }

    func previewAddress(_ kind: Runtime.ReactionPreview) {
        runtime?.previewReaction(kind, addressed: true)
    }

    /// Gives Boop a new name, then starts the runtime again under it, so
    /// every place the name lives reads it. `done` gets why not, or nil.
    func rename(_ name: String, done: @escaping @MainActor (String?) -> Void) {
        guard let runtime else { return done("\(self.name) isn't running.") }
        runtime.rename(to: name) { result in
            Task { @MainActor [weak self] in
                switch result {
                case .success(let renamed):
                    done(nil)
                    if renamed { self?.restart() }
                case .failure(let refusal):
                    done("Couldn't rename: \(refusal.description).")
                }
            }
        }
    }

    /// Takes effect from the next event.
    func setTalk(_ talk: Talk) {
        guard talk != self.talk else { return }
        status?.talk = talk
        runtime?.setTalk(talk)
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
        case is HookServer.StartError: "Boop can't listen for your agents. Quit any other copy of Boop, then try again."
        default: "Try again, or quit Boop and open it again."
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate, NSWindowDelegate {
    private var settingsWindow: NSWindow?
    private var promptInFlight = false
    let stateDir: URL
    /// Debug mode: everything printed to the terminal that
    /// started the app, and every pass to `debug.jsonl`.
    let debug: Bool
    let log: LogFile
    let model: AppModel
    var statusItem: NSStatusItem?
    /// The Boop day of the last lonely notice the icon blinked for.
    var lonelyNoticed: String?
    private var iconMood: FaceMood?
    let popover = NSPopover()

    init(stateDir: URL, link: LinkSetting, debug: Bool) {
        self.stateDir = stateDir
        self.debug = debug
        log = LogFile(directory: stateDir, echo: debug)
        // On another folder the installer still reads the real hooks, as the
        // everyday Boop keeps them, so settings shows how they stand.
        let everyday = AppSettings.isEveryday(stateDir)
        let hookDir = everyday ? stateDir : AppSettings.defaultStateDir()
        let home = URL(fileURLWithPath: NSHomeDirectory())
        model = AppModel(installer: .boop(home: home, hookPath: hookDir.appendingPathComponent("bin/\(HookInstaller.client)").path),
                         cards: CardInstaller(home: home, serverPath: hookDir.appendingPathComponent("bin/\(CardInstaller.name)").path),
                         ownsHooks: everyday, link: link, keyAccount: Keychain.account(for: stateDir),
                         speechAccount: Keychain.speechAccount(for: stateDir))
        model.backupStateDir = everyday ? stateDir : nil
        model.stateDir = stateDir
        super.init()
    }

    /// A menu bar that's never shown. A menu-bar-only app has none, but
    /// ⌘X, ⌘C, ⌘V, ⌘A and ⌘Z reach a text field through the Edit menu's
    /// shortcuts, so without one the popover's fields (Boop's name in setup,
    /// Jev's key in settings) can't paste.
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
        app.addItem(withTitle: "Settings…", action: #selector(AppDelegate.settingsAction), keyEquivalent: ",")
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
        if model.ownsHooks {
            place(HookInstaller.client, at: model.installer.hookPath)
            place(CardInstaller.name, at: model.cards.serverPath)
            // What Claude reads at each session's start (`CardTool.context`).
            do {
                try Data(CardTool.context.utf8).write(to: stateDir.appendingPathComponent(CardTool.contextFile), options: .atomic)
            } catch {
                log.write("cards: can't write \(CardTool.contextFile): \(error)")
            }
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
            // They report to the everyday Boop's socket, so pointing them here
            // would only break them once this folder is gone. This copy lists
            // its own socket beside it instead, so the hooks already there
            // reach it too (onboarding's live hello on `make dev`'s folder), until it quits.
            let name = AppSettings.copyName(stateDir)
            try? HookSocket.register(stateDir.appendingPathComponent("boop.sock").path, as: name)
            log.write("hooks: left alone, since only the everyday Boop (\(AppSettings.defaultStateDir().path)) installs "
                      + "or repairs them; this copy hears them as \(name).sock")
        }
        // The hooks as the steps above left them, and the login item's state,
        // for Settings, before it's first opened.
        model.refreshInBackground()
        model.start = { [weak self] in self?.startRuntime() }
        model.restart = { [weak self] in self?.restartRuntime() }
        model.uninstall = { [weak self] in self?.uninstall() }
        model.log = { [log] in log.write($0) }
        // It starts on the body it was last given.
        if AppModel.offersSimulator, AppSettings.load(from: stateDir).simulator { model.startOnSimulator = true }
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

        model.openSettings = { [weak self] tab, detail in self?.showSettings(tab, detail) }
        BoardWindow.shared.openSettings = { [weak self] in self?.showSettings() }
        CalendarReview.shared.permissionPrompt = { [weak self] showing in
            self?.permissionPrompt(showing)
        }
        AgendaController.shared.showToday = { [weak self] in
            self?.showSettings(.connections, .today)
        }

        let host = NSHostingController(rootView: PopoverView(model: model) { [weak self] in self?.popover.performClose(nil) })
        host.sizingOptions = [.preferredContentSize]
        popover.contentViewController = host
        popover.behavior = .transient
        // Panes change height; an animated resize would clip them mid-way.
        popover.animates = false
        popover.delegate = self

        // The first launch is onboarding, in its own window, and the menu
        // bar waits for it. Past the name, the runtime runs, except while
        // the board's act waits to explain Bluetooth before asking.
        let memory = try? MemoryStore(directory: stateDir, log: { [log] in log.write($0) })
        if let act = Onboarding.resume(isSetUp: memory?.isSetUp == true, saved: AppSettings.load(from: stateDir).onboarding) {
            log.write("onboarding: from \(act.rawValue)")
            // Past the name it's kept, and the acts call it by it before
            // the runtime's first status (act 4 doesn't start it).
            if let name = memory?.name { model.setup.name = name }
            showOnboarding(at: act)
            if act.afterNaming, act != .body { startRuntime() }
            // What the act does as it opens, as if it had just been moved to.
            onboarding?.entered(act)
        } else {
            makeStatusItem()
            startRuntime()
        }
    }

    /// The menu-bar icon and its popover: the app, once onboarding is done.
    func makeStatusItem() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(togglePopover)
        statusItem = item
        iconMood = nil
        updateIcon()
        warmPopover()
    }

    /// The popover's first open as quick as the ones after it: a moment
    /// after the icon appears, while nothing waits on it, its slime's page
    /// loads and its views are laid out, so it opens without a black tile
    /// that fills in. The first open would make both anyway, and keep them.
    func warmPopover() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, !popover.isShown else { return }
            if SlimeFeed.folder != nil { model.slime.preload() }
            popover.contentViewController?.view.layoutSubtreeIfNeeded()
        }
    }

    // MARK: Onboarding

    var onboardingWindow: NSWindow?
    var onboarding: OnboardingModel?

    func showOnboarding(at act: Onboarding.Act) {
        let onboarding = OnboardingModel(app: model, act: act, stateDir: stateDir)
        onboarding.startRuntime = { [weak self] in self?.startRuntime() }
        onboarding.finished = { [weak self] in self?.finishOnboarding() }
        onboarding.bringForward = { [weak self] in self?.bringOnboardingForward() }
        onboarding.log = { [log] in log.write($0) }
        self.onboarding = onboarding
        model.onboardingShown = true
        // Its slime's page loads with the window, and every act shows it.
        if SlimeFeed.folder != nil { onboarding.feed.preload() }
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

    /// The window in front of every other app's. It comes back by itself
    /// for the agent's hello, after act 6 sent you to your terminal, and
    /// when Boop is opened again or its Dock icon clicked.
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
        // Gone, so the runtime's taps and hooks reach it no more. Its
        // slime stops once the window has gone.
        let feed = onboarding?.feed
        onboarding = nil
        startRuntime()
        makeStatusItem()
        guard let window = onboardingWindow else {
            feed?.close()
            return
        }
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        // A turn of the run loop, so the menu bar has placed the new icon.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            guard let self else { return }
            let target = statusItem?.button?.window?.frame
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
                    if !still { self?.blinkIcon(times: 2) }
                }
            })
        }
    }

    /// The menu-bar icon dims and comes back, `times` times.
    func blinkIcon(times: Int) {
        guard times > 0, let button = statusItem?.button else { return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.18
            button.animator().alphaValue = 0.15
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                NSAnimationContext.runAnimationGroup({ context in
                    context.duration = 0.22
                    button.animator().alphaValue = 1
                }, completionHandler: { [weak self] in
                    Task { @MainActor in self?.blinkIcon(times: times - 1) }
                })
            }
        })
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.runtime?.stop()
        // A copy on another folder takes its socket's listing with it.
        guard !model.ownsHooks else { return }
        _ = try? HookSocket.unregister(stateDir.appendingPathComponent("boop.sock").path, as: AppSettings.copyName(stateDir))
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
    let alongSignals = AlongSignals()
    var screens: NSObjectProtocol?

    /// Starts the runtime, once.
    func startRuntime() {
        guard model.runtime == nil else { return }
        // In debug mode (`make dev`) the dashboard can drive it; without
        // --debug, as Boop.app runs, it stays deaf to it.
        var options = runtimeOptions(stateDir: stateDir, socketPath: stateDir.appendingPathComponent("boop.sock").path,
                                     link: model.link, debug: debug, devLines: debug, log: log)
        // Here and away: the Mac's idle time on
        // every tick, and its locks, sleeps and wakes below.
        options.idleMs = PresenceSignals.idleMs
        options.keyIdleMs = PresenceSignals.keyIdleMs
        // The rest of you at the Mac (`Along`), never content.
        alongSignals.start()
        options.along = { [alongSignals] in alongSignals.read() }
        options.displays = { AlongSignals.displays() }
        options.onScreen = { BoardWindow.place.now }
        // Your prompts, read on this Mac on macOS 26 whenever Apple
        // Intelligence is on, even if it's turned on later.
        options.labeler = AppleIntelligenceLabeler.onThisMac
        // The world of buddies: the live server, or BOOP_WORLD_URL's.
        options.worldURL = WorldClient.url()
        model.devices = options.link as? DeviceChooser
        if model.startOnSimulator { model.devices?.choose(.simulator) }
        do {
            let runtime = try Runtime(options)
            BoardWindow.shared.petDesk = { [weak runtime] id, touch, face in runtime?.petDesk(id, touch: touch, face: face) }
            BoardWindow.shared.focusDesk = { [weak runtime] id in runtime?.selectCrewDesk(id) }
            runtime.onCrew = { desks, now in
                DispatchQueue.main.async { BoardWindow.shared.updateCrew(desks, at: now) }
            }
            runtime.onChange = { [weak self] status in
                Task { @MainActor in
                    self?.model.take(status)
                    self?.updateIcon()
                    BoardWindow.shared.updateMode(status.tier, status.lively)
                    BoardWindow.shared.retitle()
                }
            }
            // The popover's mirror of the board: what the board is sent and
            // does by itself, in order.
            let slime = model.slime
            runtime.onBoardLine = { line in DispatchQueue.main.async { MainActor.assumeIsolated { slime.send(line) } } }
            runtime.onBoardTap = { button in DispatchQueue.main.async { MainActor.assumeIsolated { slime.tap(button: button) } } }
            runtime.onBoardListening = { DispatchQueue.main.async { MainActor.assumeIsolated { slime.listening() } } }
            // Push-to-talk: the core says when the mic
            // is on; what it heard goes back to the runtime.
            let listener = SpeechListener(log: { [log] in log.write($0) })
            // Weakly: a runtime that fails to start must go, and take its
            // lock with it, or "Try again" finds the folder still locked.
            runtime.onListen = { [weak runtime] (on: Bool) in
                guard let runtime else { return }
                if on {
                    listener.start { why in runtime.micFailed(why) }
                } else {
                    listener.stop { words in
                        if let words { runtime.said(words) } else { runtime.heardNothing() }
                    }
                }
            }
            // Onboarding listens for a tap on the board, what push-to-talk
            // heard, an agent's first hook and the agents' drawer, while
            // it's there.
            runtime.onTap = { [weak self] button, onFinish in
                Task { @MainActor in self?.onboarding?.tapped(button: button, onFinish: onFinish) }
            }
            runtime.onDrawer = { [weak self] did in Task { @MainActor in self?.onboarding?.drawer(did) } }
            runtime.onHeard = { [weak self] words in Task { @MainActor in self?.onboarding?.talked(words) } }
            runtime.onAgentHook = { [weak self] agent in
                Task { @MainActor in
                    self?.onboarding?.agentHook(agent)
                    guard let model = self?.model, let source = Agent(rawValue: agent) else { return }
                    let now = Date()
                    if let last = model.lastHook[source], Calendar.current.isDate(last, equalTo: now, toGranularity: .minute) { return }
                    model.lastHook[source] = now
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
            if model.worldTabOpen {
                runtime.worldTab(open: true)
                if let pick = model.worldPick { runtime.worldOpen(pick) }
            }
            model.loadDesktopRecovery()
            model.startError = nil
            runtime.refresh()
        } catch {
            log.write("boop: can't start: \(error)")
            model.startError = AppModel.startProblem(error)
            updateIcon()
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
        old.stop()
        model.runtime = nil
        startRuntime()
    }

    /// Every status push lands here, and most change neither the look nor
    /// the words.
    func updateIcon() {
        guard let button = statusItem?.button else { return }
        let latest = model.latest
        // The lonely notice: the icon blinks, once for each day's, and no
        // macOS notification is sent.
        if let notice = latest?.lonelyNotice, notice != lonelyNoticed {
            lonelyNoticed = notice
            blinkIcon(times: 3)
        }
        let mood = model.startError == nil ? FaceMood(latest) : .stopped
        if mood != iconMood {
            iconMood = mood
            button.image = MenuBarIcon.image(mood)
        }
        let lonely = latest?.lonelyNotice != nil ? latest?.closeness.map { " \($0)" } ?? "" : ""
        let words = "\(latest?.name ?? model.name): \(model.headline(of: latest))\(lonely)"
        if button.toolTip != words {
            button.toolTip = words
            button.setAccessibilityLabel(words)
        }
    }

    private func showSettings(_ tab: SettingsTab? = nil, _ detail: SettingsDetail? = nil) {
        guard statusItem != nil else { bringOnboardingForward(); return }
        guard !promptInFlight, !CalendarReview.shared.requestingAccess else { return }
        popover.close()
        if let tab {
            model.settingsTab = tab
            model.settingsDetail = detail
        }
        model.settingsShown = true
        if settingsWindow == nil {
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: SettingsPane.initialSize),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable],
                                  backing: .buffered, defer: false)
            window.title = "Boop Settings"
            window.isReleasedWhenClosed = false
            window.delegate = self
            let host = NSHostingController(rootView: SettingsPane(model: model, close: { [weak window] in
                window?.performClose(nil)
            }))
            host.sizingOptions = []
            window.contentViewController = host
            window.contentMinSize = NSSize(width: 690, height: 420)
            window.setContentSize(SettingsPane.initialSize)
            window.center()
            window.setFrameAutosaveName("BoopSettings")
            settingsWindow = window
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
        model.refreshInBackground()
        model.runtime?.refresh()
    }

    func windowDidMiniaturize(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === settingsWindow else { return }
        model.settingsShown = false
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === settingsWindow else { return }
        model.settingsShown = true
        model.refreshInBackground()
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === settingsWindow else { return }
        model.settingsShown = false
        CalendarReview.shared.leave()
        settingsWindow = nil
        model.settingsDetail = nil
        model.renameDraft = nil
        model.renameError = nil
        if case .done = model.firmwareWrite { model.firmwareWrite = .idle }
    }

    /// Keep the same window and route while macOS owns the keyboard.
    private func permissionPrompt(_ showing: Bool) {
        promptInFlight = showing
        BoardWindow.shared.setPermissionPrompt(showing)
        if showing {
            popover.close()
            settingsWindow?.orderOut(nil)
        } else {
            DispatchQueue.main.async { [weak self] in
                guard let self, !promptInFlight, let window = settingsWindow else { return }
                NSApp.activate()
                window.makeKeyAndOrderFront(nil)
                CalendarReview.shared.refresh()
            }
        }
    }

    @objc func settingsAction() { showSettings() }

    @objc func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
        } else {
            showPopover()
        }
    }

    func showPopover() {
        guard !CalendarReview.shared.requestingAccess, let button = statusItem?.button else { return }
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        // Shown first: reading the agents' settings and the login item's
        // state waits on disk and on macOS, so it's done off the main
        // thread, and only what changed is shown when it's back.
        model.refreshInBackground()
        model.runtime?.refresh()
    }

    /// Before it's on screen: the mirror draws where the board is now, not
    /// the pose it had when the popover last closed, and the views catch
    /// up with the runtime's latest status.
    func popoverWillShow(_ notification: Notification) {
        model.slime.show(true)
        model.shown = true
    }

    /// Closing the popover leaves the separate Settings window alone.
    func popoverDidClose(_ notification: Notification) {
        model.shown = false
        model.slime.show(false)
        if model.pane != .overview { model.pane = .overview }
        // It opens on Now each time: most of the time, that's what's wanted.
        model.tab = .now
        if !model.worldTabOpen { model.worldSent = [:] }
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
        ask.addButton(withTitle: "Uninstall")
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
            told.messageText = "\(name) couldn't take everything out"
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
