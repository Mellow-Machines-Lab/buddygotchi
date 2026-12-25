import AVFoundation
import Foundation

/// Plays a line's sound, pitched up and quick as the recorded voice is: on
/// the board's speaker when the board on the link plays speech
/// (`BoardSound`), else on the Mac. `MomentPlayer` says when.
final class SoundPlayer: @unchecked Sendable {
    /// The pitch and the pace.
    let card: VoiceCard
    /// Where each sound is written instead of played, for runs that
    /// mustn't make a sound.
    let folder: URL?
    /// The board, when there may be one to speak on.
    let board: Board?
    let note: @Sendable (String) -> Void
    /// Plays on the Mac in place of `play(_:volume:)`, for tests that mustn't make a sound.
    let onMac: (@Sendable (Data, Int) async -> Void)?
    private let lock = NSLock()
    private var written = 0
    private var engine: AVAudioEngine?
    /// The last sound made ready for the board (`prepare`).
    private var prepared: (sound: Sound, samples: Task<[Int16]?, Never>)?

    /// Where a line's sound goes when a board can play it.
    struct Board: Sendable {
        /// Whether a board that plays speech is on the link now.
        var ready: @Sendable () async -> Bool
        /// Sends the sound (16-bit mono at `BoardSound.rate`): true once
        /// it's going to the board. Nothing plays on the Mac then, even if
        /// the link drops halfway: heard late on the Mac would be worse.
        var send: @Sendable (_ samples: [Int16]) async -> Bool
    }

    init(card: VoiceCard, folder: URL? = nil, board: Board? = nil, note: @escaping @Sendable (String) -> Void = { _ in },
         onMac: (@Sendable (Data, Int) async -> Void)? = nil) {
        self.card = card
        self.folder = folder
        self.board = board
        self.note = note
        self.onMac = onMac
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

    /// Plays `sound`, at `volume` of 10. Returns once it has played.
    func play(_ sound: Sound, volume: Int) async {
        let data = sound.audio
        if let folder {
            let n = lock.withLock { written += 1; return written }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? data.write(to: folder.appendingPathComponent(String(format: "live-%03d.mp3", n)))
            return
        }
        if let board, await board.ready() {
            if let samples = await samples(sound) {
                if await board.send(samples) {
                    return note(String(format: "full voice: %.1f s sent to the board", Double(samples.count) / Double(BoardSound.rate)))
                }
            } else {
                note("full voice: the audio couldn't be made for the board, so it plays on the Mac")
            }
        }
        if let onMac { return await onMac(data, volume) }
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
        return Self.render(file, pitch: card.pitch, pace: card.pace, rate: rate)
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
    private func play(_ data: Data, volume: Int) async {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("boop-live-\(UUID().uuidString).mp3")
        defer { try? FileManager.default.removeItem(at: url) }
        guard (try? data.write(to: url)) != nil, let file = try? AVAudioFile(forReading: url) else {
            return note("full voice: the audio couldn't be read, so nothing is heard")
        }
        let engine = AVAudioEngine(), player = AVAudioPlayerNode(), shift = AVAudioUnitTimePitch()
        shift.pitch = Float(1200 * log2(card.pitch))
        shift.rate = Float(card.pace)
        engine.attach(player)
        engine.attach(shift)
        engine.connect(player, to: shift, format: file.processingFormat)
        engine.connect(shift, to: engine.mainMixerNode, format: file.processingFormat)
        engine.mainMixerNode.outputVolume = Float(max(0, min(10, volume))) / 10
        guard (try? engine.start()) != nil else { return note("full voice: the Mac's sound wouldn't start, so nothing is heard") }
        lock.withLock { self.engine = engine }
        player.scheduleFile(file, at: nil, completionHandler: nil)
        player.play()
        let seconds = Double(file.length) / file.processingFormat.sampleRate / card.pace
        try? await Task.sleep(nanoseconds: UInt64((seconds + 0.3) * 1_000_000_000))
        player.stop()
        engine.stop()
        note("full voice: played \(String(format: "%.1f", seconds)) s on the Mac at volume \(volume)")
        lock.withLock { if self.engine === engine { self.engine = nil } }
    }
}
