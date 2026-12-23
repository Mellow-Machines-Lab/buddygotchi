import AVFoundation
import Foundation

/// Says a line aloud in Boop's voice, made as it speaks (full voice,
/// `LiveLines`): the words go to ElevenLabs, the voice the recorded takes
/// were made with, and what comes back plays pitched up and quick, as the
/// takes are. It plays on the board's speaker when a board that plays
/// speech is on the link (`board`, `BoardSpeech`), made pitched and quick
/// here first; else on the Mac. The core decided the words (`Moment.aloud`); this only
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
    let now: @Sendable () -> Date
    /// Plays on the Mac in place of `play`, for tests that mustn't make a sound.
    let playOnMac: (@Sendable (Data, Int) async -> Void)?
    private let lock = NSLock()
    /// The board, when the app has one to speak on: set by the runtime.
    public var board: Board? {
        get { lock.withLock { boardOut } }
        set { lock.withLock { boardOut = newValue } }
    }
    private var boardOut: Board?
    private var written = 0
    private var engine: AVAudioEngine?
    /// The key as last read, and when (`currentKey`).
    private var known: (key: String?, at: Date)?

    public init(config: Config = Config(), key: @escaping @Sendable () -> String? = { LiveSpeaker.key() }, session: URLSession = .shared,
                folder: URL? = nil, note: @escaping @Sendable (String) -> Void = { _ in },
                trouble: @escaping @Sendable (String?) -> Void = { _ in }, now: @escaping @Sendable () -> Date = Date.init,
                playOnMac: (@Sendable (Data, Int) async -> Void)? = nil) {
        self.config = config
        self.key = key
        self.session = session
        self.folder = folder
        self.note = note
        self.trouble = trouble
        self.now = now
        self.playOnMac = playOnMac
    }

    /// Whether a line can be said now: there is a key to say it with.
    /// Asked at every wake of the mind, so it reads the key no more often
    /// than `keyEverySeconds` (`currentKey`).
    public var ready: Bool { currentKey().map { !$0.isEmpty } ?? false }

    /// The key is read again after this long: the Keychain is slow, and a
    /// key saved in Settings counts within it.
    public static let keyEverySeconds: TimeInterval = 30

    /// The key, read again when the last read is older than
    /// `keyEverySeconds` or `fresh` asks. A key that changed has no
    /// trouble known yet: Settings and the mind try it again.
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
            case (_, "quota_exceeded"): self = .outOfCredits
            case (401, _), (403, _): self = .badKey
            default: self = .other(status)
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

    /// Where a line's sound goes when a board can play it.
    public struct Board: Sendable {
        /// Whether a board that plays speech is on the link now.
        public var ready: @Sendable () async -> Bool
        /// Sends the sound (16-bit mono at `BoardSpeech.rate`): true once
        /// it's going to the board. Nothing plays on the Mac then, even if
        /// the link drops halfway: heard late on the Mac would be worse.
        public var send: @Sendable (_ samples: [Int16]) async -> Bool

        public init(ready: @escaping @Sendable () async -> Bool, send: @escaping @Sendable (_ samples: [Int16]) async -> Bool) {
            self.ready = ready
            self.send = send
        }
    }

    /// Says `words`, at `volume` of 10. Returns once it has played, or at
    /// once when it can't be made.
    public func speak(_ words: String, feeling: String, volume: Int = 10) async {
        guard let key = currentKey(fresh: true) else {
            trouble(Self.noKey)
            return note("full voice: no speech key, so the line is only shown")
        }
        guard let request = request(words, feeling: feeling, key: key) else { return }
        let started = Date()
        guard let (data, response) = try? await session.data(for: request) else {
            return note("full voice: no audio in time, so the line is only shown")
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status), !data.isEmpty else {
            let refusal = Refusal(status: status, body: data)
            if let words = refusal.words { trouble(words) }
            return note("full voice: \(refusal.logged), so the line is only shown")
        }
        trouble(nil)
        note("full voice: audio in \(Int(Date().timeIntervalSince(started) * 1000)) ms")
        if let folder {
            let n = lock.withLock { written += 1; return written }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? data.write(to: folder.appendingPathComponent(String(format: "live-%03d.mp3", n)))
            return
        }
        if let board, await board.ready() {
            if let samples = render(data, rate: BoardSpeech.rate) {
                if await board.send(samples) {
                    return note(String(format: "full voice: %.1f s sent to the board", Double(samples.count) / Double(BoardSpeech.rate)))
                }
            } else {
                note("full voice: the audio couldn't be made for the board, so it plays on the Mac")
            }
        }
        if let playOnMac { return await playOnMac(data, volume) }
        await play(data, volume: volume)
    }

    /// The audio as it plays, pitched up and quick, made at once rather
    /// than played: 16-bit mono at `rate`, for the board. Nil when it can't
    /// be read or made.
    func render(_ data: Data, rate: Int) -> [Int16]? {
        // The service's MP3, or a test's CAF, named so it's read as what it is.
        let kind = data.starts(with: Data("caff".utf8)) ? "caf" : "mp3"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("boop-render-\(UUID().uuidString).\(kind)")
        defer { try? FileManager.default.removeItem(at: url) }
        guard (try? data.write(to: url)) != nil, let file = try? AVAudioFile(forReading: url) else { return nil }
        return Self.render(file, pitch: config.pitch, pace: config.pace, rate: rate)
    }

    /// `file` through the same pitch and pace as `play`, offline, then
    /// mixed to mono and converted to `rate`.
    static func render(_ file: AVAudioFile, pitch: Double, pace: Double, rate: Int) -> [Int16]? {
        let format = file.processingFormat, frames: AVAudioFrameCount = 4096
        let engine = AVAudioEngine(), player = AVAudioPlayerNode(), shift = AVAudioUnitTimePitch()
        shift.pitch = Float(1200 * log2(pitch))
        shift.rate = Float(pace)
        engine.attach(player)
        engine.attach(shift)
        engine.connect(player, to: shift, format: format)
        engine.connect(shift, to: engine.mainMixerNode, format: format)
        guard let mono = AVAudioFormat(standardFormatWithSampleRate: format.sampleRate, channels: 1),
              (try? engine.enableManualRenderingMode(.offline, format: mono, maximumFrameCount: frames)) != nil,
              (try? engine.start()) != nil,
              let chunk = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: frames)
        else { return nil }
        defer { engine.stop() }
        player.scheduleFile(file, at: nil, completionHandler: nil)
        player.play()
        // Its length at its pace, and a little after, for the pitch's tail.
        let total = AVAudioFramePosition(Double(file.length) / pace + 0.05 * format.sampleRate)
        var made: [Float] = []
        made.reserveCapacity(Int(total))
        while engine.manualRenderingSampleTime < total {
            let n = min(frames, AVAudioFrameCount(total - engine.manualRenderingSampleTime))
            guard (try? engine.renderOffline(n, to: chunk)) == .success, let samples = chunk.floatChannelData?[0] else { return nil }
            made.append(contentsOf: UnsafeBufferPointer(start: samples, count: Int(chunk.frameLength)))
        }
        return resample(made, from: format.sampleRate, to: rate)
    }

    /// Mono float samples at `from` as 16-bit at `to`, through the system's
    /// sample-rate converter at its best quality: it filters out what's
    /// above the new rate's limit before it drops samples. The pitched-up
    /// voice has much of its sound above 8 kHz, and without that filter it
    /// folds back down into the voice as a hiss (a simple average let a
    /// 10 kHz tone through at -4 dB, heard at 6 kHz; this one, under -150 dB).
    static func resample(_ input: [Float], from: Double, to rate: Int) -> [Int16] {
        guard !input.isEmpty, from > 0, rate > 0,
              let inFormat = AVAudioFormat(standardFormatWithSampleRate: from, channels: 1),
              let outFormat = AVAudioFormat(standardFormatWithSampleRate: Double(rate), channels: 1),
              let converter = AVAudioConverter(from: inFormat, to: outFormat),
              let source = AVAudioPCMBuffer(pcmFormat: inFormat, frameCapacity: AVAudioFrameCount(input.count)),
              let made = AVAudioPCMBuffer(pcmFormat: outFormat,
                                          frameCapacity: AVAudioFrameCount(Double(input.count) * Double(rate) / from) + 1024),
              let into = source.floatChannelData?[0]
        else { return [] }
        converter.sampleRateConverterQuality = AVAudioQuality.max.rawValue
        converter.sampleRateConverterAlgorithm = AVSampleRateConverterAlgorithm_Mastering
        source.frameLength = AVAudioFrameCount(input.count)
        input.withUnsafeBufferPointer { into.update(from: $0.baseAddress!, count: input.count) }
        var given = false
        let status = converter.convert(to: made, error: nil) { _, state in
            if given {
                state.pointee = .endOfStream
                return nil
            }
            given = true
            state.pointee = .haveData
            return source
        }
        guard status != .error, let out = made.floatChannelData?[0] else { return [] }
        return (0..<Int(made.frameLength)).map { Int16(max(-1, min(1, out[$0])) * 32767) }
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
