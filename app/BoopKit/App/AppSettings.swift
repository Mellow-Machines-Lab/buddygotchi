import Darwin
import AgentHooks
import Foundation

/// The app's own settings, in `settings.json` next to the memory files. Name
/// lives in `IDENTITY.md`; the API key lives in the Keychain.
public struct AppSettings: Codable, Equatable, Sendable {
    /// Standard, or Lively with a tool to think with (`Tier`).
    public var tier: Tier { writer == nil ? .standard : .lively }
    /// When Boop was last renamed in Settings, in ms since 1970: a rename
    /// waits a week after it (`BuddyName.nextRename`). Nil for never.
    public var renamed: Int64?
    /// 0 to 10.
    public var volume = 6 { didSet { volume = max(0, min(10, volume)) } }
    /// The one Boop's board, by its `hello.id`, remembered the first time
    /// it's tapped over Bluetooth: from then on Boop takes only it, until
    /// Settings forgets it.
    public var board: String?
    /// Boop looks for its gadget, a board, over Bluetooth. Setup turns it
    /// off until you press Connect, there or in Settings, so macOS asks
    /// about Bluetooth only then. Older settings have none: it looks.
    public var seeksBoard = true
    /// The onboarding act a quit left off at, after Boop was named; none
    /// once it's finished (`Onboarding.resume`).
    public var onboarding: Onboarding.Act?
    /// Boop's body is the simulator, on the screen in a window of the
    /// app's own, rather than its board: chosen in onboarding or Settings, and
    /// kept from launch to launch. Off, the board, unless chosen.
    public var simulator = false
    /// Whether the simulator is offered as Boop's body, in Settings and
    /// when the board can't be found. It's finished, and hidden for now: to
    /// show it to everyone, `simulatorForEveryone` goes on. Set here
    /// (`"offersSimulator": true` in settings.json), it's this Boop's alone.
    public var offersSimulator: Bool?
    public static let simulatorForEveryone = false
    /// Where your agents show on the Mac.
    public var stack = Stack()
    /// Boop may look at Codex Desktop's sidebar for "Needs approval"
    /// (`CodexApprovalSidebar`): off until you turn it on, and off again
    /// once Codex is disconnected.
    public var codexApprovalAlerts = false

    /// The stack: your agents' small Boops down one side of the screen.
    /// Off, the menu bar alone tells of them.
    public struct Stack: Codable, Equatable, Sendable {
        public var on = true
        /// On the left side, not the right.
        public var left = false
        /// Where its middle is down the screen, from 0 at the top to 1.
        public var height = 0.45 { didSet { height = max(0, min(1, height)) } }

        public init() {}

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            on = (try? c.decode(Bool.self, forKey: .on)) ?? on
            left = (try? c.decode(Bool.self, forKey: .left)) ?? left
            height = max(0, min(1, (try? c.decode(Double.self, forKey: .height)) ?? height))
        }

        enum CodingKeys: String, CodingKey { case on, left, height }
    }
    /// Where Boop sits beside your screen, shown once in Settings: where it
    /// turns when something needs you, and where your pointer is from it.
    /// Not set, it doesn't turn or follow.
    public var anchor: Anchor?
    /// Onboarding's world switch was answered: nothing goes to the world
    /// before it.
    public var worldShown = false
    /// You turned the world off in onboarding, or switched it off: nothing goes to
    /// it, and a buddy that had joined leaves it.
    public var worldOff = false
    /// Whether the world may hear from this Mac.
    public var worldOn: Bool { worldShown && !worldOff }
    /// Onboarding's world switch, answered.
    public mutating func answerWorld(join: Bool) { (worldShown, worldOff) = (true, !join) }
    /// The buddy's colour, 0 to 7 (`BuddyColor`): 0 is its own blue.
    public var color = 0 { didSet { color = max(0, min(BuddyColor.all.count - 1, color)) } }
    /// The agent tool Boop thinks with (`LineWriter`), on your own plan. Not
    /// set, none: Boop keeps to its recorded words.
    public var writer: WriterTool?
    /// The soul Boop talks in (`Soul`), by its id. Not set, the pack's own.
    public var soul: String?
    /// A dream may ask your own agent tool, once a sleep, to write the
    /// memory. Off, it asks nothing, and the day's notes wait.
    public var dreams = true
    /// Lively speaks with your ElevenLabs key when there is one. Off, the
    /// recorded voice does, and the key stays where it is.
    public var liveVoice = true
    /// Whether Boop looks at how much is left of Codex's limit, and of
    /// Claude's. Nil, not chosen: Codex's, which it reads on this Mac, and
    /// Claude's once Boop may run your Claude Code anyway (`writer`).
    public var codexLimits: Bool?, claudeLimits: Bool?
    public func readsLimits(_ agent: Agent) -> Bool {
        switch agent {
        case .codex: codexLimits ?? true
        case .claude: claudeLimits ?? (writer == .claude)
        }
    }
    public mutating func setReadsLimits(_ agent: Agent, _ on: Bool) {
        switch agent {
        case .codex: codexLimits = on
        case .claude: claudeLimits = on
        }
    }
    /// Your city as you typed it, for the weather (`WeatherReader`). None,
    /// the guess (`weatherGuess`) stands.
    public var weatherCity: String? {
        didSet {
            weatherCity = weatherCity.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
            if weatherCity != oldValue { (weatherPlace, weatherNotFound) = (nil, nil) }
        }
    }
    /// Where Open-Meteo found `weatherCity`, kept so it's found once: for
    /// another city, it's found again.
    public var weatherPlace: WeatherSource.Place?
    /// `weatherCity` when Open-Meteo found no such city: not asked again
    /// until you type another.
    public var weatherNotFound: String?
    /// Where you seem to be, as the world's server reads it from the
    /// address its replies go to (`World.Reply.near`). Boop reads the
    /// weather there until you type a city.
    public var weatherGuess: WeatherSource.Place?
    /// Where the weather is read: your city, with where it was found once
    /// it is, else the guess. Nil with neither, or a city that isn't found.
    public var weatherAt: (city: String, place: WeatherSource.Place?)? {
        guard let weatherCity else { return weatherGuess.map { ($0.city, $0) } }
        return weatherCity == weatherNotFound ? nil : (weatherCity, weatherPlace)
    }
    /// Your alerts (`Alerts`). Nil only until the app has looked for the
    /// choices older versions kept outside this file.
    public var alerts: Alerts?

    /// What of your day Boop may tell you about, chosen under Mail,
    /// Calendar and Reminders. The lists are EventKit's ids.
    public struct Alerts: Codable, Equatable, Sendable {
        public var mail = false
        public var calendars = Set<String>()
        public var reminders = Set<String>()
        /// The kinds of alert turned on: every one, unless you turn it off.
        public var kinds = Set(AgendaEntry.Kind.allCases)
        /// Say a short line after the ding.
        public var spoken = true
        /// Whether anything is picked to tell of.
        public var picked: Bool { mail || !calendars.isEmpty || !reminders.isEmpty }

        public init() {}

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            mail = (try? c.decode(Bool.self, forKey: .mail)) ?? mail
            calendars = (try? c.decode(Set<String>.self, forKey: .calendars)) ?? calendars
            reminders = (try? c.decode(Set<String>.self, forKey: .reminders)) ?? reminders
            kinds = (try? c.decode([String].self, forKey: .kinds)).map { Set($0.compactMap(AgendaEntry.Kind.init(rawValue:))) } ?? kinds
            spoken = (try? c.decode(Bool.self, forKey: .spoken)) ?? spoken
        }

        /// Sorted, so the same choices are the same file.
        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(mail, forKey: .mail)
            try c.encode(calendars.sorted(), forKey: .calendars)
            try c.encode(reminders.sorted(), forKey: .reminders)
            try c.encode(kinds.map(\.rawValue).sorted(), forKey: .kinds)
            try c.encode(spoken, forKey: .spoken)
        }

        enum CodingKeys: String, CodingKey { case mail, calendars, reminders, kinds, spoken }
    }

    public init() {}

    public init(from decoder: Decoder) throws {
        // Missing keys keep their defaults, so older files still load; keys
        // this version doesn't know are ignored: `moodGraph` from before the
        // one mood graph (2026-10-15), `mode` from before the
        // personalities (2026-09-27), `personality` from before each pack
        // had one (2026-11-01), `workStream` from before the work stream
        // was always on, `classifier`, `writer` and `brain` from
        // before the modes, and `focus`, `away`, `awaySince`, `finished` and
        // `projects` from before 2026-09-26, `macSide` from before the
        // anchor (2026-11-16), `voice` and `cloudVoice` from the spoken
        // modes (2026-11-26), gone: the board says recorded sentences, and
        // `typesAlong`, `world` and `agentsThink` from when noticing you at
        // the Mac, the world and your agent's help each had a switch (the
        // world's is `worldOff` now, which an old file never set).
        // `swearing` and what to call you (`addressTitle`,
        // `addressFrequency`) are the soul's now (`Soul`), `tier` is
        // whether there's a `mind`, `talk`'s quiet is the volume's or a
        // hush's, and `codexDesktopRecovery` is always on. `temperament`,
        // Lively's personality, is read once more, below.
        let c = try decoder.container(keyedBy: CodingKeys.self)
        renamed = try? c.decodeIfPresent(Int64.self, forKey: .renamed)
        volume = max(0, min(10, try c.decodeIfPresent(Int.self, forKey: .volume) ?? volume))
        board = try? c.decodeIfPresent(String.self, forKey: .board)
        seeksBoard = (try? c.decodeIfPresent(Bool.self, forKey: .seeksBoard)) ?? true
        onboarding = try? c.decodeIfPresent(Onboarding.Act.self, forKey: .onboarding)
        simulator = (try? c.decodeIfPresent(Bool.self, forKey: .simulator)) ?? false
        offersSimulator = try? c.decodeIfPresent(Bool.self, forKey: .offersSimulator)
        stack = (try? c.decodeIfPresent(Stack.self, forKey: .stack)) ?? Stack()
        codexApprovalAlerts = (try? c.decodeIfPresent(Bool.self, forKey: .codexApprovalAlerts)) ?? false
        anchor = try? c.decodeIfPresent(Anchor.self, forKey: .anchor)
        worldShown = (try? c.decodeIfPresent(Bool.self, forKey: .worldShown)) ?? false
        worldOff = (try? c.decodeIfPresent(Bool.self, forKey: .worldOff)) ?? false
        color = max(0, min(BuddyColor.all.count - 1, (try? c.decodeIfPresent(Int.self, forKey: .color)) ?? 0))
        writer = try? c.decodeIfPresent(WriterTool.self, forKey: .writer)
        soul = try? c.decodeIfPresent(String.self, forKey: .soul)
        dreams = (try? c.decodeIfPresent(Bool.self, forKey: .dreams)) ?? true
        liveVoice = (try? c.decodeIfPresent(Bool.self, forKey: .liveVoice)) ?? true
        // The personality Lively once had a picker of its own for is a
        // soul now (`Soul.temperament`): one chosen then, with no soul
        // chosen, is kept as the soul of its name.
        if soul == nil, (try? c.decode(Tier.self, forKey: .tier)) == .lively, let old = try? c.decodeIfPresent(Temperament.self, forKey: .temperament), old != .cheeky {
            soul = old.rawValue
        }
        codexLimits = try? c.decodeIfPresent(Bool.self, forKey: .codexLimits)
        claudeLimits = try? c.decodeIfPresent(Bool.self, forKey: .claudeLimits)
        weatherCity = try? c.decodeIfPresent(String.self, forKey: .weatherCity)
        weatherPlace = try? c.decodeIfPresent(WeatherSource.Place.self, forKey: .weatherPlace)
        weatherNotFound = try? c.decodeIfPresent(String.self, forKey: .weatherNotFound)
        weatherGuess = try? c.decodeIfPresent(WeatherSource.Place.self, forKey: .weatherGuess)
        alerts = try? c.decodeIfPresent(Alerts.self, forKey: .alerts)
    }

    enum CodingKeys: String, CodingKey {
        case writer = "mind"
        case temperament, soul, dreams, liveVoice, codexApprovalAlerts
        case renamed, volume, board, seeksBoard, onboarding, anchor, stack, simulator, offersSimulator, worldShown, worldOff, color, tier
        case codexLimits, claudeLimits, weatherCity, weatherPlace, weatherNotFound, weatherGuess, alerts
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(renamed, forKey: .renamed)
        try c.encode(volume, forKey: .volume)
        try c.encodeIfPresent(board, forKey: .board)
        if !seeksBoard { try c.encode(false, forKey: .seeksBoard) }
        try c.encodeIfPresent(onboarding, forKey: .onboarding)
        try c.encodeIfPresent(anchor, forKey: .anchor)
        if stack != Stack() { try c.encode(stack, forKey: .stack) }
        if codexApprovalAlerts { try c.encode(true, forKey: .codexApprovalAlerts) }
        if simulator { try c.encode(simulator, forKey: .simulator) }
        try c.encodeIfPresent(offersSimulator, forKey: .offersSimulator)
        if worldShown { try c.encode(worldShown, forKey: .worldShown) }
        if worldOff { try c.encode(worldOff, forKey: .worldOff) }
        if color != 0 { try c.encode(color, forKey: .color) }
        try c.encodeIfPresent(writer, forKey: .writer)
        try c.encodeIfPresent(soul, forKey: .soul)
        if !dreams { try c.encode(dreams, forKey: .dreams) }
        if !liveVoice { try c.encode(liveVoice, forKey: .liveVoice) }
        try c.encodeIfPresent(codexLimits, forKey: .codexLimits)
        try c.encodeIfPresent(claudeLimits, forKey: .claudeLimits)
        try c.encodeIfPresent(weatherCity, forKey: .weatherCity)
        try c.encodeIfPresent(weatherPlace, forKey: .weatherPlace)
        try c.encodeIfPresent(weatherNotFound, forKey: .weatherNotFound)
        try c.encodeIfPresent(weatherGuess, forKey: .weatherGuess)
        try c.encodeIfPresent(alerts, forKey: .alerts)
    }

    public static let file = "settings.json"

    public static func load(from directory: URL) -> AppSettings {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent(file)),
              let settings = try? JSONDecoder().decode(AppSettings.self, from: data) else { return AppSettings() }
        return settings
    }

    public func save(to directory: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: directory.appendingPathComponent(Self.file), options: .atomic)
    }

    /// Reads the settings in `directory`, changes them and writes them
    /// back, under one lock: the app's two writers, onboarding's window
    /// and the runtime on its queue, each change only what's theirs, so
    /// neither undoes the other's change. Returns them as written.
    @discardableResult
    public static func update(in directory: URL, _ change: (inout AppSettings) -> Void) throws -> AppSettings {
        try writing.withLock {
            var settings = load(from: directory)
            change(&settings)
            try settings.save(to: directory)
            return settings
        }
    }

    private static let writing = NSLock()

    /// `~/Library/Application Support/Boop`: the everyday app's memory files,
    /// settings and hook socket.
    public static func defaultStateDir(home: String = NSHomeDirectory()) -> URL {
        URL(fileURLWithPath: home).appendingPathComponent("Library/Application Support/Boop")
    }

    /// `make dev`'s folder, beside the everyday one (internal/tools/dev.sh).
    public static func devStateDir(home: String = NSHomeDirectory()) -> URL {
        URL(fileURLWithPath: home).appendingPathComponent("Library/Application Support/Boop-dev")
    }

    /// Whether `dir` is the everyday Boop's folder. Only that Boop repairs
    /// hooks at launch, opens at login and uninstalls.
    public static func isEveryday(_ dir: URL, home: String = NSHomeDirectory()) -> Bool {
        same(dir, defaultStateDir(home: home))
    }

    /// Whether the Boop on `dir` may change the agents' hooks when asked to
    /// in Settings: the everyday one and `make dev`'s. A copy on any other
    /// folder, a test's say, never does.
    public static func mayChangeHooks(_ dir: URL, home: String = NSHomeDirectory()) -> Bool {
        isEveryday(dir, home: home) || same(dir, devStateDir(home: home))
    }

    private static func same(_ a: URL, _ b: URL) -> Bool {
        func canonical(_ url: URL) -> String { url.standardizedFileURL.resolvingSymlinksInPath().path }
        return canonical(a) == canonical(b)
    }

    /// What a copy on another folder than the everyday one is called where
    /// the everyday Boop's names are shared: its hook socket's listing
    /// (`dev-boop-onboarding.sock`) and its the brain key's Keychain entry. Made
    /// of its folder's name, letters, digits and dashes only.
    public static func copyName(_ dir: URL) -> String {
        copyPrefix + dir.lastPathComponent.filter { $0.isLetter || $0.isNumber || $0 == "-" }
    }

    /// What every copy's name starts with.
    public static let copyPrefix = "dev-"
}

/// One app per state directory: a second copy would fight over the memory
/// files and the hook socket. The lock goes away with the process.
public final class InstanceLock {
    let fd: Int32
    private var released = false
    private let releasing = NSLock()

    public init?(directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fd = open(directory.appendingPathComponent("boop.lock").path, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else { return nil }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            close(fd)
            return nil
        }
        self.fd = fd
    }

    /// Lets the folder go before this lock goes away: a runtime that
    /// stopped hands the folder to the next one at once, as a rename's
    /// restart needs. Safe to call twice.
    public func release() {
        releasing.withLock {
            guard !released else { return }
            released = true
            flock(fd, LOCK_UN)
            close(fd)
        }
    }

    deinit { release() }
}
