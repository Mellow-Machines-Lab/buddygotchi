import AVFoundation
import Foundation

/// Says a line aloud on the Mac in Boop's voice, made as it speaks (full
/// voice, `LiveLines`): the words go to ElevenLabs, the voice the recorded
/// takes were made with, and what comes back plays pitched up and quick, as
/// the takes are. The core decided the words (`Moment.aloud`); this only
/// makes them heard, and never holds the Moment: too slow or failing, the
/// line is only shown. A prototype: the key is a developer's own, from
/// `ELEVENLABS_API_KEY` or `~/.config/boop/elevenlabs.key`.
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
    private let lock = NSLock()
    private var written = 0
    private var engine: AVAudioEngine?

    public init(config: Config = Config(), key: @escaping @Sendable () -> String? = { LiveSpeaker.key() }, session: URLSession = .shared,
                folder: URL? = nil, note: @escaping @Sendable (String) -> Void = { _ in }) {
        self.config = config
        self.key = key
        self.session = session
        self.folder = folder
        self.note = note
    }

    /// The key: the environment's, else the developer's file.
    public static func key(environment: [String: String] = ProcessInfo.processInfo.environment,
                           home: URL = FileManager.default.homeDirectoryForCurrentUser) -> String? {
        if let key = environment[keyVariable]?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty { return key }
        let file = home.appendingPathComponent(".config/boop/elevenlabs.key")
        let key = (try? String(contentsOf: file, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
        return key?.isEmpty == false ? key : nil
    }

    /// The request for `words` in the face `feeling`: the feeling leads the
    /// script as a tag, as the bank's scripts do (`[happy] Done!`).
    public func request(_ words: String, feeling: String, key: String) -> URLRequest? {
        guard let url = URL(string: "\(config.url)/\(config.voice)?output_format=mp3_44100_128") else { return nil }
        var r = URLRequest(url: url, timeoutInterval: Self.deadline)
        r.httpMethod = "POST"
        r.setValue(key, forHTTPHeaderField: "xi-api-key")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let tag = feeling.isEmpty ? "" : "[\(feeling.replacingOccurrences(of: "_", with: " "))] "
        let body: [String: Any] = ["text": tag + words, "model_id": config.model, "seed": config.seed]
        r.httpBody = try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        return r
    }

    /// Says `words`, at `volume` of 10. Returns once it has played, or at
    /// once when it can't be made.
    public func speak(_ words: String, feeling: String, volume: Int = 10) async {
        guard let key = key() else { return note("full voice: no speech key, so the line is only shown") }
        guard let request = request(words, feeling: feeling, key: key) else { return }
        let started = Date()
        guard let (data, response) = try? await session.data(for: request) else {
            return note("full voice: no audio in time, so the line is only shown")
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status), !data.isEmpty else {
            return note("full voice: the speech service answered \(status), so the line is only shown")
        }
        note("full voice: audio in \(Int(Date().timeIntervalSince(started) * 1000)) ms")
        if let folder {
            let n = lock.withLock { written += 1; return written }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? data.write(to: folder.appendingPathComponent(String(format: "live-%03d.mp3", n)))
            return
        }
        await play(data, volume: volume)
    }

    /// Plays the audio pitched up and quick, as the bank's takes are, held
    /// until it ends.
    func play(_ data: Data, volume: Int) async {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("boop-live-\(UUID().uuidString).mp3")
        defer { try? FileManager.default.removeItem(at: url) }
        guard (try? data.write(to: url)) != nil, let file = try? AVAudioFile(forReading: url) else {
            return note("full voice: the audio couldn't be read, so the line is only shown")
        }
        let engine = AVAudioEngine(), player = AVAudioPlayerNode(), shift = AVAudioUnitTimePitch()
        shift.pitch = Float(1200 * log2(config.pitch))
        shift.rate = Float(config.pace)
        engine.attach(player)
        engine.attach(shift)
        engine.connect(player, to: shift, format: file.processingFormat)
        engine.connect(shift, to: engine.mainMixerNode, format: file.processingFormat)
        engine.mainMixerNode.outputVolume = Float(max(0, min(10, volume))) / 10
        guard (try? engine.start()) != nil else { return note("full voice: the Mac's sound wouldn't start, so the line is only shown") }
        lock.withLock { self.engine = engine }
        player.scheduleFile(file, at: nil, completionHandler: nil)
        player.play()
        let seconds = Double(file.length) / file.processingFormat.sampleRate / config.pace
        try? await Task.sleep(nanoseconds: UInt64((seconds + 0.3) * 1_000_000_000))
        player.stop()
        engine.stop()
        note("full voice: played \(String(format: "%.1f", seconds)) s on the Mac at volume \(volume)")
        lock.withLock { if self.engine === engine { self.engine = nil } }
    }
}
