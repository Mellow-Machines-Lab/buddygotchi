import AVFoundation
import Foundation
import LinkKit
import XCTest
@testable import BoopKit

/// The Mac's speech on the board's speaker (`BoardSpeech`): the codec the
/// board decodes, what goes on the link, the log line of the board's
/// report, and where `LiveSpeaker` plays a line (the board, or the Mac).
final class BoardSpeechTests: XCTestCase {
    /// 50 samples of a sawtooth in blocks of 20 bytes, and how the board
    /// decodes them: the same vectors as the firmware's test_stream, so
    /// the Mac's encoder and the board's decoder agree.
    static let pcm: [Int16] = (0..<50).map { Int16(($0 * 2500 % 20000) - 10000) }
    static let block1: [UInt8] = [240, 216, 0, 0, 119, 119, 119, 231, 67, 51, 67, 243, 15, 1, 17, 241, 8, 16, 16, 241]
    static let decoded1: [Int16] = [-10000, -9989, -9959, -9896, -9760, -9467, -8836, -7479, -10001, -7597, -4786,
                                    -2140, 264, 2449, 5005, 7409, 2725, -7320, -5885, -1970, -784, 2451,
                                    5392, 8066, -4091, -5828, -4249, -2814, 1101, 2287, 5522, 8463, -4909]
    static let block2: [UInt8] = [180, 226, 80, 0, 0, 1, 1, 15, 0, 16, 0, 15]
    static let decoded2: [Int16] = [-7500, -5589, -3852, 885, 2320, 6235, 7421, -8759, -6447,
                                    -4345, -2434, -697, 4040, 5475, 6780, -11018, -8475]

    func testTheCodecMatchesTheBoards() {
        let blocks = ImaAdpcm.encode(Self.pcm, blockBytes: 20)
        XCTAssertEqual(blocks.map { [UInt8]($0) }, [Self.block1, Self.block2])
        XCTAssertEqual(ImaAdpcm.decode(Data(Self.block1)), Self.decoded1)
        XCTAssertEqual(ImaAdpcm.decode(Data(Self.block2)), Self.decoded2)
        XCTAssertEqual(ImaAdpcm.samples(inBlockOf: BoardSpeech.blockBytes), 641)
    }

    /// A voice-like sound survives the codec: what comes back is close to
    /// what went in (signal to noise above 20 dB), the same length.
    func testARoundTripKeepsTheSound() {
        let tone = BoardSpeech.testTone(seconds: 1)
        XCTAssertEqual(tone.count, 16000)
        let blocks = ImaAdpcm.encode(tone, blockBytes: BoardSpeech.blockBytes)
        XCTAssertTrue(blocks.allSatisfy { $0.count <= Wire.maxStreamPart })
        let back = blocks.flatMap(ImaAdpcm.decode)
        XCTAssertEqual(back.count, tone.count + 1)  // the last block's odd sample out, padded
        var signal = 0.0, noise = 0.0
        for (a, b) in zip(tone, back) {
            signal += Double(a) * Double(a)
            noise += (Double(a) - Double(b)) * (Double(a) - Double(b))
        }
        XCTAssertGreaterThan(10 * log10(signal / max(noise, 1)), 20)
        // 16 kHz in 324-byte blocks is about 8 kB a second.
        XCTAssertEqual(BoardSpeech.bytesPerSecond, 8087)
    }

    /// A pitched-up voice for measuring the board's sound, the same as
    /// the firmware's test_stream makes it (voiceAt): f0 300 ± 100 Hz,
    /// 18 harmonics at 1/k, in syllables, peaks near -8 dBFS as the Mac's
    /// pitched lines come out.
    static func speechLike(_ t: Double) -> Double {
        let phase = 300 * t - 100 / (2 * .pi * 1.3) * cos(2 * .pi * 1.3 * t)
        var s = 0.0
        for k in 1...18 { s += sin(2 * .pi * Double(k) * phase + 0.7 * Double(k * k)) / Double(k) }
        return s * (0.55 + 0.45 * sin(2 * .pi * 3 * t)) * 0.7 * 32767 / 3.5
    }

    static let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../firmware/test/test_stream/speech.h").standardizedFileURL

    /// The firmware's test_stream measures the board's sound on 0.75 s of
    /// `speechLike` as this encoder makes it, kept in its speech.h: the
    /// file must be what the encoder makes now. BOOP_WRITE_FIXTURE=1
    /// writes it again.
    func testTheBoardsSpeechFixtureIsTheEncoders() throws {
        let n = 12_000
        let pcm = (0..<n).map { Int16((Self.speechLike(Double($0) / Double(BoardSpeech.rate))).rounded()) }
        let bytes = ImaAdpcm.encode(pcm, blockBytes: BoardSpeech.blockBytes).flatMap { [UInt8]($0) }
        var text = """
        // 0.75 s of a pitched-up voice (voiceAt in test_main.cpp), as the
        // Mac's encoder makes it: IMA ADPCM at 16 kHz in blocks of \(BoardSpeech.blockBytes)
        // bytes. Made by BoardSpeechTests.testTheBoardsSpeechFixtureIsTheEncoders.
        #pragma once
        #include <cstdint>

        constexpr uint32_t kSpeechSamples = \(n), kSpeechBlock = \(BoardSpeech.blockBytes);
        const uint8_t kSpeech[] = {

        """
        for row in stride(from: 0, to: bytes.count, by: 24) {
            text += "    " + bytes[row..<min(bytes.count, row + 24)].map(String.init).joined(separator: ", ") + ",\n"
        }
        text += "};\n"
        if ProcessInfo.processInfo.environment["BOOP_WRITE_FIXTURE"] == "1" {
            try text.write(to: Self.fixture, atomically: true, encoding: .utf8)
        }
        let kept = try String(contentsOf: Self.fixture, encoding: .utf8)
        XCTAssertEqual(kept, text)
    }

    /// The Mac's line, pitched up, goes down to 16 kHz with what's above
    /// 8 kHz filtered out first: a 10 or 12 kHz tone must not fold back
    /// into the voice (the old moving average let it through at -4 dB),
    /// and a 3 kHz one passes whole.
    func testTheLineGoesDownTo16kHzWithoutFoldingBack() {
        func level(_ x: [Int16], at f: Double) -> Double {
            var re = 0.0, im = 0.0
            let a = x.count / 4, b = 3 * x.count / 4
            for i in a..<b {
                let p = 2 * .pi * f * Double(i) / Double(BoardSpeech.rate)
                re += Double(x[i]) * cos(p)
                im += Double(x[i]) * sin(p)
            }
            let amplitude = 2 * (re * re + im * im).squareRoot() / Double(b - a)
            return 20 * log10(max(amplitude, 1e-9) / (0.5 * 32767))
        }
        for (tone, heard) in [(3000.0, 3000.0), (10_000.0, 6000.0), (12_000.0, 4000.0)] {
            let x = (0..<44_100).map { Float(0.5 * sin(2 * .pi * tone * Double($0) / 44_100)) }
            let y = LiveSpeaker.resample(x, from: 44_100, to: BoardSpeech.rate)
            XCTAssertTrue(abs(y.count - 16_000) <= 2, "\(y.count) samples")
            if tone < 8000 {
                XCTAssertTrue(abs(level(y, at: heard)) < 0.5, "\(tone) Hz passes")
            } else {
                XCTAssertLessThan(level(y, at: heard), -60, "\(tone) Hz folds to \(heard) Hz")
            }
        }
    }

    static let streamsHello = #"{"t":"hello","kit":1,"app":"boop","id":"b00p-54fe","fw":"1.0.0","does":["react"],"streams":["voice"]}"#
    static let oldHello = #"{"t":"hello","kit":1,"app":"boop","id":"b00p-54fe","fw":"1.0.0","does":["react"]}"#

    func link(_ hello: String?) -> (DeviceLink, FakeTransport) {
        let t = FakeTransport()
        t.greeting = nil
        let link = DeviceLink(app: "boop", transport: t)
        link.connection(true, now: 0)
        if let hello { link.receive(hello, now: 0) }
        return (link, t)
    }

    /// A board that names the voice stream gets the line as a stream: its
    /// open says the format, every part is one block, and it ends. One
    /// whose hello names none (older firmware, the simulator, Boop's body
    /// on the screen), or none on the link, gets nothing, and the Mac
    /// speaks. A link that drops midway drops the rest.
    func testOnlyABoardThatPlaysSpeechGetsIt() throws {
        let (board, t) = link(Self.streamsHello)
        XCTAssertTrue(BoardSpeech.takes(board))
        let id = try XCTUnwrap(BoardSpeech.send(BoardSpeech.testTone(seconds: 0.5), on: board, now: 0))
        // A link with no backlog of its own (USB) takes a quarter second
        // ahead at once, the rest as it plays.
        XCTAssertEqual(t.sent.filter { $0.contains(#""d":""#) }.count, 6)
        // The speed test goes twice speech's rate on USB, which the board
        // reads, and four times on Bluetooth, whose outbox paces it.
        XCTAssertEqual(BoardSpeech.fastTimes(board), 2)
        t.holds = true
        XCTAssertEqual(BoardSpeech.fastTimes(board), 4)
        board.pump(now: 500)
        let streams = t.sent.filter { $0.hasPrefix(#"{"t":"stream""#) }
        XCTAssertTrue(streams[0].contains(#""ch":"voice""#))
        XCTAssertTrue(streams[0].contains(#""info":{"fmt":"ima_adpcm","rate":16000,"block":324}"#))
        XCTAssertTrue(streams[0].contains(#""id":\#(id)"#))
        XCTAssertEqual(streams.filter { $0.contains(#""d":""#) }.count, 13)  // 8000 samples, 641 a block
        XCTAssertTrue(streams.last?.contains(#""end":true"#) == true)
        XCTAssertNil(board.streaming)

        let (old, oldT) = link(Self.oldHello)
        XCTAssertFalse(BoardSpeech.takes(old))
        XCTAssertNil(BoardSpeech.send(BoardSpeech.testTone(seconds: 0.5), on: old, now: 0))
        XCTAssertFalse(oldT.sent.contains { $0.hasPrefix(#"{"t":"stream""#) })
        let (none, _) = link(nil)
        XCTAssertNil(BoardSpeech.send(BoardSpeech.testTone(seconds: 0.5), on: none, now: 0))

        // Over a slow link most of it waits; the link drops: it's gone.
        let (slow, _) = link(Self.streamsHello)
        _ = try XCTUnwrap(BoardSpeech.send(BoardSpeech.testTone(seconds: 6), on: slow, now: 0))
        XCTAssertNotNil(slow.streaming)
        slow.connection(false, now: 1)
        XCTAssertNil(slow.streaming)
    }

    /// The board's report as one line of boop.log.
    func testTheReportsLogLine() {
        let r = DeviceLink.StreamReport(id: 3, how: "end", bytes: 31_000, parts: 96, lost: 0, ms: 5200,
                                        fields: ["underruns": 0, "played_ms": 4100, "full": 0])
        XCTAssertEqual(BoardSpeech.logLine(r), "audio: 31 kB in 5.2 s, 6.0 kB/s, 0 underruns, played 4.1 s")
        let bad = DeviceLink.StreamReport(id: 3, how: "cut", bytes: 8000, parts: 25, lost: 2, ms: 2000,
                                          fields: ["underruns": 3, "full": 4])
        XCTAssertEqual(BoardSpeech.logLine(bad), "audio: 8 kB in 2.0 s, 4.0 kB/s, 3 underruns, 2 parts lost, 4 blocks with no room, cut")
        XCTAssertEqual(BoardSpeech.logLine(DeviceLink.StreamReport(id: 9, how: "refused")), "audio: the board refused stream 9")
    }

    // MARK: - Where LiveSpeaker plays a line

    /// The speech service, answered from here with a short sound.
    final class Speech: URLProtocol, @unchecked Sendable {
        nonisolated(unsafe) static var audio = Data()
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: [:])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Speech.audio)
            client?.urlProtocolDidFinishLoading(self)
        }
        override func stopLoading() {}
    }

    /// Half a second of a tone at 44.1 kHz, as a file's bytes.
    static func toneFile() throws -> Data {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("boop-test-\(UUID().uuidString).caf")
        defer { try? FileManager.default.removeItem(at: url) }
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1))
        do {
            let file = try AVAudioFile(forWriting: url, settings: format.settings)
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 22050))
            buffer.frameLength = 22050
            for i in 0..<22050 { buffer.floatChannelData![0][i] = Float(0.5 * sin(2 * Double.pi * 300 * Double(i) / 44100)) }
            try file.write(from: buffer)
        }
        return try Data(contentsOf: url)
    }

    final class Seen: @unchecked Sendable {
        let lock = NSLock()
        var mac = 0, board: [[Int16]] = [], notes: [String] = []
        func add(_ f: (Seen) -> Void) { lock.withLock { f(self) } }
    }

    /// Plays `words` with a board that is `ready` and whose send says
    /// `sends`, or with none: what went where.
    func speak(board: (ready: Bool, sends: Bool)?, audio: Data) async -> Seen {
        Speech.audio = audio
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [Speech.self]
        let seen = Seen()
        let speaker = LiveSpeaker(key: { "k" }, session: URLSession(configuration: config),
                                  note: { line in seen.add { $0.notes.append(line) } },
                                  playOnMac: { _, _ in seen.add { $0.mac += 1 } })
        if let board {
            speaker.board = LiveSpeaker.Board(ready: { board.ready }, send: { samples in
                seen.add { $0.board.append(samples) }
                return board.sends
            })
        }
        await speaker.speak("hi there", feeling: "happy")
        return seen
    }

    /// The fallback rules: no board, or one that doesn't play speech, or
    /// one that won't take it, or audio that can't be made for it, and the
    /// Mac speaks; a board that takes it gets the line pitched up and
    /// quick (shorter than it was), and the Mac stays quiet, even if the
    /// link then drops.
    func testTheBoardSpeaksWhenItCanElseTheMac() async throws {
        let tone = try Self.toneFile()
        var seen = await speak(board: nil, audio: tone)
        XCTAssertEqual(seen.mac, 1)
        seen = await speak(board: (ready: false, sends: true), audio: tone)
        XCTAssertEqual(seen.mac, 1)
        XCTAssertTrue(seen.board.isEmpty)
        seen = await speak(board: (ready: true, sends: true), audio: tone)
        XCTAssertEqual(seen.mac, 0)
        XCTAssertEqual(seen.board.count, 1)
        // 0.5 s at a pace of 1.15 is about 0.43 s, plus a short tail, at 16 kHz.
        let samples = try XCTUnwrap(seen.board.first)
        XCTAssertGreaterThan(samples.count, 6400)
        XCTAssertLessThan(samples.count, 8000)
        XCTAssertGreaterThan(samples.map { abs(Int($0)) }.max() ?? 0, 3000, "it isn't silence")
        XCTAssertTrue(seen.notes.contains { $0.contains("sent to the board") })
        seen = await speak(board: (ready: true, sends: false), audio: tone)
        XCTAssertEqual(seen.mac, 1)
        XCTAssertEqual(seen.board.count, 1)
        seen = await speak(board: (ready: true, sends: true), audio: Data("not audio".utf8))
        XCTAssertEqual(seen.mac, 1)
        XCTAssertTrue(seen.board.isEmpty)
    }
}

extension ImaAdpcm {
    /// One block's samples, as the board decodes it.
    static func decode(_ block: Data) -> [Int16] {
        let b = [UInt8](block)
        guard b.count >= 4, b[2] <= 88 else { return [] }
        var pred = Int(Int16(bitPattern: UInt16(b[0]) | UInt16(b[1]) << 8)), index = Int(b[2])
        var out = [Int16(pred)]
        for byte in b[4...] {
            for code in [Int(byte & 15), Int(byte >> 4)] {
                let step = steps[index]
                var diff = step >> 3
                if code & 4 != 0 { diff += step }
                if code & 2 != 0 { diff += step >> 1 }
                if code & 1 != 0 { diff += step >> 2 }
                pred = max(-32768, min(32767, pred + (code & 8 != 0 ? -diff : diff)))
                index = max(0, min(88, index + indexStep[code]))
                out.append(Int16(pred))
            }
        }
        return out
    }
}
