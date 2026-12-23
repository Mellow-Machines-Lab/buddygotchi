import Darwin
import Foundation

/// The app's own settings, in `settings.json` next to the memory files. Name
/// lives in `IDENTITY.md`; the API key lives in the Keychain.
public struct AppSettings: Codable, Equatable, Sendable {
    /// How much it says (`Talk`).
    public var talk = Talk.default
    /// Whether Boop may swear when a turn fails badly: off unless you turn
    /// it on. Off, the brain is never offered a swear and no swear take
    /// plays (`MomentOutput.speech`).
    public var swearing = false
    /// Opt in to reading local Desktop turn metadata when a hook is missing.
    public var codexDesktopRecovery = false
    /// When Boop was last renamed in Settings, in ms since 1970: a rename
    /// waits a week after it (`BuddyName.nextRename`). Nil for never.
    public var renamed: Int64?
    public var volume = 6
    /// The one Boop's board, by its `hello.id`, remembered the first time
    /// it's tapped over Bluetooth: from then on Boop takes only it, until
    /// Settings forgets it.
    public var board: String?
    /// The onboarding act a quit left off at, after Boop was named; none
    /// once it's finished (`Onboarding.resume`).
    public var onboarding: Onboarding.Act?
    /// Boop's body is the simulator, on the screen in a window of the
    /// app's own, rather than its board: chosen in onboarding or Settings, and
    /// kept from launch to launch. Off, the board, unless chosen.
    public var simulator = false
    /// Where Boop sits beside your screen, shown once in Settings: where it
    /// turns when something needs you, and where your pointer is from it.
    /// Not set, it doesn't turn or follow.
    public var anchor: Anchor?
    /// Onboarding's world screen has been shown: nothing goes to the world
    /// before it.
    public var worldShown = false
    /// The buddy's colour, 0 to 7 (`BuddyColor`): 0 is its own blue.
    public var color = 0
    /// Standard or Lively (`Tier`). Not set, nobody has chosen: Standard.
    public var tier: Tier?
    public var addressTitle: AddressTitle?
    public var addressFrequency = AddressFrequency.sometimes
    /// The agent tool Boop thinks with (`LiveMind`), on your own plan. Not
    /// set, none: Boop keeps to its recorded words.
    public var mind: MindTool?
    /// The soul Boop talks in (`Soul`), by its id. Not set, the pack's own.
    public var soul: String?
    /// Your city, typed once in Settings, for the weather
    /// (`WeatherReader`): the only thing of yours that leaves the Mac for
    /// it. None, Boop asks nothing about the weather.
    public var weatherCity: String?
    /// Where Open-Meteo found `weatherCity`, kept so it's found once: for
    /// another city, it's found again.
    public var weatherPlace: WeatherSource.Place?
    /// `weatherCity` when Open-Meteo found no such city: not asked again
    /// until you type another.
    public var weatherNotFound: String?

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
        // the Mac, the world and your agent's help each had a switch.
        // `temperament`, Lively's personality, is read once more, below.
        let c = try decoder.container(keyedBy: CodingKeys.self)
        talk = (try? c.decodeIfPresent(Talk.self, forKey: .talk)) ?? .default
        swearing = (try? c.decodeIfPresent(Bool.self, forKey: .swearing)) ?? false
        codexDesktopRecovery = (try? c.decodeIfPresent(Bool.self, forKey: .codexDesktopRecovery)) ?? false
        renamed = try? c.decodeIfPresent(Int64.self, forKey: .renamed)
        volume = max(0, min(10, try c.decodeIfPresent(Int.self, forKey: .volume) ?? volume))
        board = try? c.decodeIfPresent(String.self, forKey: .board)
        onboarding = try? c.decodeIfPresent(Onboarding.Act.self, forKey: .onboarding)
        simulator = (try? c.decodeIfPresent(Bool.self, forKey: .simulator)) ?? false
        anchor = try? c.decodeIfPresent(Anchor.self, forKey: .anchor)
        worldShown = (try? c.decodeIfPresent(Bool.self, forKey: .worldShown)) ?? false
        color = max(0, min(BuddyColor.all.count - 1, (try? c.decodeIfPresent(Int.self, forKey: .color)) ?? 0))
        tier = try? c.decodeIfPresent(Tier.self, forKey: .tier)
        addressTitle = try? c.decodeIfPresent(AddressTitle.self, forKey: .addressTitle)
        addressFrequency = (try? c.decode(AddressFrequency.self, forKey: .addressFrequency)) ?? .sometimes
        mind = try? c.decodeIfPresent(MindTool.self, forKey: .mind)
        soul = try? c.decodeIfPresent(String.self, forKey: .soul)
        // The personality Lively once had a picker of its own for is a
        // soul now (`Soul.temperament`): one chosen then, with no soul
        // chosen, is kept as the soul of its name.
        if soul == nil, tier == .lively, let old = try? c.decodeIfPresent(Temperament.self, forKey: .temperament), old != .cheeky {
            soul = old.rawValue
        }
        weatherCity = try? c.decodeIfPresent(String.self, forKey: .weatherCity)
        weatherPlace = try? c.decodeIfPresent(WeatherSource.Place.self, forKey: .weatherPlace)
        weatherNotFound = try? c.decodeIfPresent(String.self, forKey: .weatherNotFound)
    }

    enum CodingKeys: String, CodingKey {
        case addressTitle, addressFrequency, temperament, mind, soul
        case talk, swearing, codexDesktopRecovery, renamed, volume, board, onboarding, anchor, simulator, worldShown, color, tier
        case weatherCity, weatherPlace, weatherNotFound
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(talk, forKey: .talk)
        if swearing { try c.encode(swearing, forKey: .swearing) }
        if codexDesktopRecovery { try c.encode(true, forKey: .codexDesktopRecovery) }
        try c.encodeIfPresent(renamed, forKey: .renamed)
        try c.encode(volume, forKey: .volume)
        try c.encodeIfPresent(board, forKey: .board)
        try c.encodeIfPresent(onboarding, forKey: .onboarding)
        try c.encodeIfPresent(anchor, forKey: .anchor)
        if simulator { try c.encode(simulator, forKey: .simulator) }
        if worldShown { try c.encode(worldShown, forKey: .worldShown) }
        if color != 0 { try c.encode(color, forKey: .color) }
        try c.encodeIfPresent(tier, forKey: .tier)
        try c.encodeIfPresent(addressTitle, forKey: .addressTitle)
        if addressFrequency != .sometimes { try c.encode(addressFrequency, forKey: .addressFrequency) }
        try c.encodeIfPresent(mind, forKey: .mind)
        try c.encodeIfPresent(soul, forKey: .soul)
        try c.encodeIfPresent(weatherCity, forKey: .weatherCity)
        try c.encodeIfPresent(weatherPlace, forKey: .weatherPlace)
        try c.encodeIfPresent(weatherNotFound, forKey: .weatherNotFound)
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
