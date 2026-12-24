import Foundation

/// Gets a written line's sound for live speech (full voice), from the
/// speech model the voice card names. It only gets the sound: `MomentPlayer`
/// says it, with its Moment. The key is the one pasted in Settings (the
/// Keychain), else a developer's own, from `ELEVENLABS_API_KEY` or
/// `~/.config/boop/elevenlabs.key`.
public final class LiveSpeaker: @unchecked Sendable {
    public static let keyVariable = "ELEVENLABS_API_KEY"
    /// The longest a line waits for its voice, in seconds: later than this
    /// it's only shown.
    public static let deadline: TimeInterval = 3

    /// What came of asking for a line's sound.
    public enum Answer: Equatable, Sendable {
        case sound(Sound)
        /// None in time, or a failure that may pass by itself: the line is
        /// only shown.
        case late
        /// No key, a refused key or no credits left: the nearest recording
        /// says it.
        case refused

        var sound: Sound? { if case .sound(let sound) = self { sound } else { nil } }
    }

    /// The services a voice card may name, each with its adapter. A new one
    /// is its file and its line here.
    static let services: [String: @Sendable (_ key: @escaping @Sendable () -> String?, _ session: URLSession) -> any SpeechModel] = [
        "elevenlabs": { ElevenLabsSpeech(key: $0, session: $1) },
    ]

    let card: VoiceCard
    let deadline: TimeInterval
    let key: @Sendable () -> String?
    let model: (any SpeechModel)?
    let note: @Sendable (String) -> Void
    /// Why lines are only shown, in a buyer's words, for Settings: nil once
    /// a line is heard again. Only for what lasts (no key, a refused key,
    /// no credits left), never a slow answer.
    let trouble: @Sendable (String?) -> Void
    let now: @Sendable () -> Date
    private let lock = NSLock()
    /// The key as last read, and when (`currentKey`).
    private var known: (key: String?, at: Date)?

    /// `model` stands in for the card's service, and `deadline` for the
    /// usual one, for tests.
    public init(card: VoiceCard, key: @escaping @Sendable () -> String? = { LiveSpeaker.key() }, session: URLSession = .shared,
                model: (any SpeechModel)? = nil, deadline: TimeInterval = LiveSpeaker.deadline, note: @escaping @Sendable (String) -> Void = { _ in },
                trouble: @escaping @Sendable (String?) -> Void = { _ in }, now: @escaping @Sendable () -> Date = Date.init) {
        self.card = card
        self.key = key
        self.deadline = deadline
        self.model = model ?? Self.services[card.service]?(key, session)
        self.note = note
        self.trouble = trouble
        self.now = now
    }

    /// Whether a line can be said now: there is a key to say it with.
    /// Asked at every wake of the writer, so it reads the key no more often
    /// than `keyEverySeconds` (`currentKey`).
    public var ready: Bool { model != nil && currentKey().map { !$0.isEmpty } ?? false }

    /// The key is read again after this long: the Keychain is slow, and a
    /// key saved in Settings counts within it.
    public static let keyEverySeconds: TimeInterval = 30

    /// The key, read again when the last read is older than
    /// `keyEverySeconds` or `fresh` asks. A key that changed has no
    /// trouble known yet: Settings and the writer try it again.
    func currentKey(fresh: Bool = false) -> String? {
        let at = now()
        if !fresh, let known = lock.withLock({ known }), at.timeIntervalSince(known.at) < Self.keyEverySeconds { return known.key }
        let key = key()
        let changed = lock.withLock {
            defer { known = (key, at) }
            return known.map { $0.key != key } ?? false
        }
        if changed { trouble(nil) }
        return key
    }

    /// The key: the environment's, else the one saved in Settings
    /// (`saved`, the Keychain, in the menu-bar app only), else the
    /// developer's file.
    public static func key(environment: [String: String] = ProcessInfo.processInfo.environment,
                           home: URL = FileManager.default.homeDirectoryForCurrentUser,
                           saved: () -> String? = { nil }) -> String? {
        if let key = environment[keyVariable]?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty { return key }
        if let key = saved()?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty { return key }
        let file = home.appendingPathComponent(".config/boop/elevenlabs.key")
        let key = (try? String(contentsOf: file, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
        return key?.isEmpty == false ? key : nil
    }

    /// The sound of `line`, in `deadline` seconds at most.
    public func sound(_ line: SpokenLine) async -> Answer {
        guard let model else {
            note("full voice: no speech service \(card.service)")
            return .refused
        }
        guard currentKey(fresh: true) != nil else {
            trouble(Self.noKey)
            note("full voice: no speech key")
            return .refused
        }
        let started = Date(), card = card
        do {
            let sound = try await Self.within(deadline) { try await model.speak(line, as: card) }
            guard let sound, !sound.audio.isEmpty else {
                note("full voice: no audio in time")
                return .late
            }
            trouble(nil)
            note("full voice: audio in \(Int(Date().timeIntervalSince(started) * 1000)) ms")
            return .sound(sound)
        } catch {
            let refusal = error as? SpeechRefusal
            if let words = refusal?.words { trouble(words) }
            note("full voice: \(refusal?.logged ?? "no audio")")
            return refusal?.words == nil ? .late : .refused
        }
    }

    /// What `work` gives within `seconds`, or nil.
    static func within<T: Sendable>(_ seconds: TimeInterval, _ work: @escaping @Sendable () async throws -> T) async throws -> T? {
        try await withThrowingTaskGroup(of: T?.self) { group in
            group.addTask { try await work() }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                return nil
            }
            defer { group.cancelAll() }
            return try await group.next() ?? nil
        }
    }

    /// Settings' words with no key at all.
    public static let noKey = "No speech key yet, so lines are only shown."
}

extension SpeechRefusal {
    /// For the log.
    var logged: String {
        switch self {
        case .noKey: "no speech key"
        case .outOfCredits: "the speech key is out of credits"
        case .badKey: "the speech service refused the key"
        case .other(let status): "the speech service answered \(status)"
        }
    }

    /// For Settings, under the key; nil for what may pass by itself.
    public var words: String? {
        switch self {
        case .noKey: LiveSpeaker.noKey
        case .outOfCredits: "This key is out of credits, so lines are only shown. Add credits on ElevenLabs, or use another key."
        case .badKey: "ElevenLabs refused this key, so lines are only shown. Check it and save it again."
        case .other: nil
        }
    }
}
