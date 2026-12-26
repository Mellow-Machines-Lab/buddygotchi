import AVFoundation
import Foundation

/// Plays a line's sound, pitched up and quick as the recorded voice is, on
/// the speaker of whichever body Boop has: a real board, the simulator and
/// the Mac's own Boop all take it the same way (`BoardSound`).
/// `MomentPlayer` says when.
final class SoundPlayer: @unchecked Sendable {
    /// The pitch and the pace.
    let card: VoiceCard
    /// Where each sound is written instead of played, for runs that
    /// mustn't make a sound.
    let folder: URL?
    /// The body it speaks on.
    let board: Board?
    let note: @Sendable (String) -> Void
    /// Takes each sound in the body's place, for tests.
    let heard: (@Sendable (Data) async -> Void)?
    private let lock = NSLock()
    private var written = 0
    /// The last sound made ready for the board (`prepare`).
    private var prepared: (sound: Sound, samples: Task<[Int16]?, Never>)?

    /// Where a line's sound goes when a board can play it.
    struct Board: Sendable {
        /// Whether a body that plays speech is on the link now.
        var ready: @Sendable () async -> Bool
        /// Sends the sound (16-bit mono at `BoardSound.rate`): true once
        /// it's on its way.
        var send: @Sendable (_ samples: [Int16]) async -> Bool
    }

    init(card: VoiceCard, folder: URL? = nil, board: Board? = nil, note: @escaping @Sendable (String) -> Void = { _ in },
         heard: (@Sendable (Data) async -> Void)? = nil) {
        self.card = card
        self.folder = folder
        self.board = board
        self.note = note
        self.heard = heard
    }

    /// Starts making `sound` ready for the board, so it goes at once when
    /// it's played. Nothing where no board would play it.
    func prepare(_ sound: Sound) {
        guard folder == nil, let board else { return }
        let samples = Task.detached { [self] in await board.ready() ? render(sound.audio, rate: BoardSound.rate) : nil }
        lock.withLock { prepared = (sound, samples) }
    }

    /// `sound` as the board plays it: as `prepare` made it, else made now.
    private func samples(_ sound: Sound) async -> [Int16]? {
        let made = lock.withLock {
            defer { prepared = nil }
            return prepared?.sound == sound ? prepared?.samples : nil
        }
        return await made?.value ?? render(sound.audio, rate: BoardSound.rate)
    }

    /// Plays `sound`, at the body's own volume. Returns once it's on its way.
    func play(_ sound: Sound) async {
        let data = sound.audio
        if let folder {
            let n = lock.withLock { written += 1; return written }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? data.write(to: folder.appendingPathComponent(String(format: "live-%03d.mp3", n)))
            return
        }
        if let heard { return await heard(data) }
        guard let board, await board.ready() else { return note("full voice: no body here plays speech, so nothing is heard") }
        guard let samples = await samples(sound) else { return note("full voice: the audio couldn't be read, so nothing is heard") }
        if await board.send(samples) {
            note(String(format: "full voice: %.1f s sent to the board", Double(samples.count) / Double(BoardSound.rate)))
        }
    }

    /// The audio pitched up and quick: 16-bit mono at `rate`. Nil when it
    /// can't be read or made.
    func render(_ data: Data, rate: Int) -> [Int16]? {
        // The service's MP3, or a test's CAF, named so it's read as what it is.
        let kind = data.starts(with: Data("caff".utf8)) ? "caf" : "mp3"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("boop-render-\(UUID().uuidString).\(kind)")
        defer { try? FileManager.default.removeItem(at: url) }
        guard (try? data.write(to: url)) != nil, let file = try? AVAudioFile(forReading: url) else { return nil }
        return Self.render(file, pitch: card.pitch, pace: card.pace, rate: rate)
    }

    /// `file` through the pitch and pace, offline, then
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
}
