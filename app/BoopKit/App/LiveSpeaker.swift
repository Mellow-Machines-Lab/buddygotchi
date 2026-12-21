import AVFoundation
import Foundation

/// Says a line aloud on the Mac in Boop's voice, made as it speaks (full
/// voice, `LiveLines`): the words go to ElevenLabs, the voice the recorded
/// takes were made with, and what comes back plays pitched up and quick, as
/// the takes are. The core decided the words (`Moment.aloud`); this only
/// makes them heard, and never holds the Moment: too slow or failing, the
/// line is only shown. The key is the one pasted in Settings (the
/// Keychain), else a developer's own, from `ELEVENLABS_API_KEY` or
/// `~/.config/boop/elevenlabs.key`.
public final class LiveSpeaker: @unchecked Sendable {
    /// The recorded bank's own voice and model, and how its takes are
    /// pitched and paced (`characters/boop/tools/voicegen/record.py`).
    public struct Config: Equatable, Sendable {
        public var url = "https://api.elevenlabs.io/v1/text-to-speech"
        public var voice = "N2lVS1w4EtoT3dr4eOWO"
        public var model = "eleven_v4"
        public var seed = 42
        public var pitch = 1.55
        public var pace = 1.15

        public init() {}
    }

    public static let keyVariable = "ELEVENLABS_API_KEY"
    /// The longest it waits for the audio, in seconds: later than this, a
    /// line would be heard long after its Moment.
    public static let deadline: TimeInterval = 6

    let config: Config
    let key: @Sendable () -> String?
    let session: URLSession
    /// Where each line's audio is written instead of played, for runs that
    /// mustn't make a sound.
    let folder: URL?
    let note: @Sendable (String) -> Void
    /// Why lines are only shown, in a buyer's words, for Settings: nil once
    /// a line is heard again. Only for what lasts (no key, a refused key,
    /// no credits left), never a slow answer.
    let trouble: @Sendable (String?) -> Void
    private let lock = NSLock()
    private var written = 0
    private var engine: AVAudioEngine?

    public init(config: Config = Config(), key: @escaping @Sendable () -> String? = { LiveSpeaker.key() }, session: URLSession = .shared,
                folder: URL? = nil, note: @escaping @Sendable (String) -> Void = { _ in },
                trouble: @escaping @Sendable (String?) -> Void = { _ in }) {
        self.config = config
        self.key = key
        self.session = session
        self.folder = folder
        self.note = note
        self.trouble = trouble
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

    /// The request for `words` in the face `feeling`: the feeling leads the
    /// script as a tag, as the bank's scripts do (`[happy] Done!`).
    public func request(_ words: String, feeling: String, key: String) -> URLRequest? {
        guard let url = URL(string: "\(config.url)/\(config.voice)?output_format=mp3_44100_128") else { return nil }
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: Self.deadline)
        r.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        r.httpMethod = "POST"
        r.setValue(key, forHTTPHeaderField: "xi-api-key")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let tag = feeling.isEmpty ? "" : "[\(feeling.replacingOccurrences(of: "_", with: " "))] "
        let body: [String: Any] = ["text": tag + words, "model_id": config.model, "seed": config.seed]
        r.httpBody = try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        return r
    }

    /// Why the service said no, from its status and body: ElevenLabs
    /// answers 401 both for a wrong key and for no credits left, and only
    /// the body's `detail.status` tells them apart.
    public enum Refusal: Equatable, Sendable {
        case outOfCredits, badKey, other(Int)

        public init(status: Int, body: Data) {
            let detail = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
            let inner = detail?["detail"] as? [String: Any]
            let code = (inner?["status"] as? String) ?? (inner?["code"] as? String) ?? ""
            switch (status, code) {
            case (_, "quota_exceeded"), (402, _): self = .outOfCredits
            case (401, _), (403, _): self = .badKey
            default: self = .other(status)
            }
        }

        var result: LivelyResult {
            switch self {
            case .outOfCredits: .noCredit
            case .badKey: .rejected
            case .other(429): .busy
            case .other(408), .other(504): .timeout
            case .other: .unavailable
            }
        }

        /// For the log.
        var logged: String {
            switch self {
            case .outOfCredits: "the speech key is out of credits"
            case .badKey: "the speech service refused the key"
            case .other(let status): "the speech service answered \(status)"
            }
        }

        /// For Settings, under the key; nil for what may pass by itself.
        public var words: String? {
            switch self {
            case .outOfCredits: "This key is out of credits, so lines are only shown. Add credits on ElevenLabs, or use another key."
            case .badKey: "ElevenLabs refused this key, so lines are only shown. Check it and save it again."
            case .other: nil
            }
        }
    }

    /// Settings' words with no key at all.
    public static let noKey = "No speech key yet, so lines are only shown."

    /// An explicit check in Settings. Ask for a fixed line with the same
    /// voice and model, then open the audio in memory without playing it.
    public func check() async -> LivelyResult {
        await deliver("Hi!", feeling: "", volume: nil)
    }

    /// Says `words`, at `volume` of 10. Returns once it has played, or at
    /// once when it can't be made.
    @discardableResult
    public func speak(_ words: String, feeling: String, volume: Int = 10) async -> LivelyResult {
        await deliver(words, feeling: feeling, volume: volume)
    }

    /// A nil volume is a check. Only a real line reports playback to the
    /// log and the speaker's trouble callback. Neither exposes response text.
    private func deliver(_ words: String, feeling: String, volume: Int?) async -> LivelyResult {
        func failed(_ result: LivelyResult, _ reason: String, message: String? = nil) -> LivelyResult {
            if volume != nil {
                if let message { trouble(message) }
                note("full voice: \(reason), so the line is only shown")
            }
            return result
        }

        guard let key = key()?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else {
            return failed(.noKey, "no speech key", message: Self.noKey)
        }
        guard !Task.isCancelled, let request = request(words, feeling: feeling, key: key) else { return .unavailable }
        let started = Date()
        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where error.code == .timedOut {
            return failed(.timeout, "no audio in time")
        } catch {
            return failed(.unavailable, "the speech service couldn't be reached")
        }
        guard let status = (response as? HTTPURLResponse)?.statusCode else {
            return failed(.invalidResponse, "no speech response")
        }
        guard (200..<300).contains(status) else {
            let refusal = Refusal(status: status, body: data)
            return failed(refusal.result, refusal.logged, message: refusal.words)
        }
        guard !data.isEmpty else { return failed(.invalidResponse, "the audio was empty") }
        if volume == nil || folder != nil {
            guard let clip = try? AVAudioPlayer(data: data), clip.duration > 0, clip.numberOfChannels > 0 else {
                return failed(.invalidResponse, "the audio couldn't be read")
            }
        }
        guard let volume else { return .success }
        note("full voice: audio in \(Int(Date().timeIntervalSince(started) * 1000)) ms")
        if let folder {
            let n = lock.withLock { written += 1; return written }
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try data.write(to: folder.appendingPathComponent(String(format: "live-%03d.mp3", n)))
            } catch {
                return failed(.playbackFailed, "the audio couldn't be saved")
            }
            trouble(nil)
            return .success
        }
        let result = await play(data, volume: volume)
        if result == .success { trouble(nil) }
        return result
    }

    /// Plays the audio pitched up and quick, as the bank's takes are, held
    /// until it ends.
    func play(_ data: Data, volume: Int) async -> LivelyResult {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("boop-live-\(UUID().uuidString).mp3")
        defer { try? FileManager.default.removeItem(at: url) }
        guard (try? data.write(to: url)) != nil else { return .playbackFailed }
        guard let file = try? AVAudioFile(forReading: url), file.length > 0 else {
            note("full voice: the audio couldn't be read, so the line is only shown")
            return .invalidResponse
        }
        let engine = AVAudioEngine(), player = AVAudioPlayerNode(), shift = AVAudioUnitTimePitch()
        shift.pitch = Float(1200 * log2(config.pitch))
        shift.rate = Float(config.pace)
        engine.attach(player)
        engine.attach(shift)
        engine.connect(player, to: shift, format: file.processingFormat)
        engine.connect(shift, to: engine.mainMixerNode, format: file.processingFormat)
        engine.mainMixerNode.outputVolume = Float(max(0, min(10, volume))) / 10
        guard (try? engine.start()) != nil else {
            note("full voice: the Mac's sound wouldn't start, so the line is only shown")
            return .playbackFailed
        }
        lock.withLock { self.engine = engine }
        player.scheduleFile(file, at: nil, completionHandler: nil)
        player.play()
        let seconds = Double(file.length) / file.processingFormat.sampleRate / config.pace
        try? await Task.sleep(nanoseconds: UInt64((seconds + 0.3) * 1_000_000_000))
        player.stop()
        engine.stop()
        note("full voice: played \(String(format: "%.1f", seconds)) s on the Mac at volume \(volume)")
        lock.withLock { if self.engine === engine { self.engine = nil } }
        return .success
    }
}
