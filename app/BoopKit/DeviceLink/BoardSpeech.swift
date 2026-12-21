import Foundation
import LinkKit

/// The Mac's speech on the board's speaker: a line's finished sound (made
/// by `LiveSpeaker`, pitched and paced already) goes to the board as a
/// LinkKit stream on the channel `voice`, IMA ADPCM at 16 kHz in blocks of
/// one part each, about 8 kB of sound a second, and the board plays it as
/// it comes (firmware/src/voice/stream.h). A board whose `hello` names no
/// such stream (older firmware, the simulator, Boop's body on the screen)
/// gets none, and the Mac speaks itself.
public enum BoardSpeech {
    public static let channel = "voice"
    /// Samples a second. The board plays at 22.05 kHz, upsampled; 16 kHz
    /// keeps the pitched-up voice's highs (11.025 kHz would cut them at
    /// 5.5 kHz) for 8 kB a second.
    public static let rate = 16_000
    /// A block's bytes, one stream part: its 4-byte header and 640 samples
    /// after the first, 40 ms at 16 kHz.
    public static let blockBytes = Wire.maxStreamPart
    /// How fast the stream plays, in its own bytes a second.
    public static var bytesPerSecond: Int { blockBytes * rate / ImaAdpcm.samples(inBlockOf: blockBytes) }

    /// What the board is told of the stream's sound.
    public static var info: JSONObject { ["fmt": "ima_adpcm", "rate": .int(rate), "block": .int(blockBytes)] }

    /// Whether the board on `link` plays speech now.
    public static func takes(_ link: DeviceLink) -> Bool {
        link.connected && link.hello?.streams.contains(channel) == true
    }

    /// Sends `samples` (16-bit mono at `rate`) to the board on `link`:
    /// its stream's id, or nil when it can't go (nothing was sent then).
    /// `fast` sends it as fast as the link takes it, ahead of real time
    /// by up to the link's own pace (for a speed test); otherwise its
    /// parts go at most `DeviceLink.streamAheadMs` ahead of how it plays,
    /// so USB isn't flooded and the board's ring never fills.
    public static func send(_ samples: [Int16], on link: DeviceLink, fast: Bool = false, now: Int64) -> Int? {
        guard takes(link), !samples.isEmpty else { return nil }
        let blocks = ImaAdpcm.encode(samples, blockBytes: blockBytes)
        let size = blocks.reduce(0) { $0 + $1.count }
        guard case .success(let id) = link.openStream(channel, size: size, info: info,
                                                      rate: fast ? bytesPerSecond * 4 : bytesPerSecond, now: now)
        else { return nil }
        for block in blocks { link.writeStream(id, block, now: now) }
        link.endStream(id, now: now)
        return id
    }

    /// The board's report, as one line of boop.log: `audio: 31 kB in 5.2 s,
    /// 6.0 kB/s, 0 underruns`, then what went wrong, if anything.
    public static func logLine(_ r: DeviceLink.StreamReport) -> String {
        if r.how == "refused" { return "audio: the board refused stream \(r.id)" }
        let kb = Double(r.bytes) / 1000, s = Double(r.ms) / 1000
        let rate = r.ms > 0 ? Double(r.bytes) / Double(r.ms) : 0
        var line = String(format: "audio: %.0f kB in %.1f s, %.1f kB/s, %d underruns", kb, s, rate, r.fields["underruns"]?.int ?? 0)
        if let played = r.fields["played_ms"]?.int { line += String(format: ", played %.1f s", Double(played) / 1000) }
        if r.lost > 0 { line += ", \(r.lost) parts lost" }
        if let full = r.fields["full"]?.int, full > 0 { line += ", \(full) blocks with no room" }
        if r.how == "cut" { line += ", cut" }
        return line
    }

    /// A test sound for the link's speed, no speech service needed: a
    /// hum of a few harmonics that slides up and down in syllables, like a
    /// voice, `seconds` long.
    public static func testTone(seconds: Double, rate: Int = rate) -> [Int16] {
        let n = Int(seconds * Double(rate))
        var phase = 0.0
        return (0..<n).map { i in
            let t = Double(i) / Double(rate)
            phase += (220 + 120 * sin(2 * .pi * 0.7 * t)) / Double(rate)
            let p = 2 * .pi * phase
            let hum = (sin(p) + 0.5 * sin(2 * p) + 0.3 * sin(3 * p) + 0.15 * sin(4 * p)) / 1.95
            let syllable = 0.55 + 0.45 * sin(2 * .pi * 3 * t)
            let edge = min(1, t / 0.02, (seconds - t) / 0.02)
            return Int16(max(-1, min(1, hum * syllable * edge * 0.8)) * 32767)
        }
    }
}

/// IMA ADPCM, as Microsoft's WAV blocks lay it out, which the board's
/// decoder reads (firmware/src/voice/stream.cpp): each block a 4-byte
/// header (its first sample, Int16 little-endian, and the step index),
/// then a 4-bit code for each sample after it, the low nibble first.
/// Each block starts from its own first sample, so one lost on the way
/// costs only its own 40 ms.
public enum ImaAdpcm {
    static let steps: [Int] = [
        7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97, 107, 118,
        130, 143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658, 724, 796, 876, 963, 1060, 1166,
        1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024, 3327, 3660, 4026, 4428, 4871, 5358, 5894, 6484, 7132, 7845,
        8630, 9493, 10442, 11487, 12635, 13899, 15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794, 32767,
    ]
    static let indexStep: [Int] = [-1, -1, -1, -1, 2, 4, 6, 8, -1, -1, -1, -1, 2, 4, 6, 8]

    /// The samples a block of `bytes` holds.
    public static func samples(inBlockOf bytes: Int) -> Int { bytes < 4 ? 0 : 1 + 2 * (bytes - 4) }

    /// `samples` in blocks of at most `blockBytes`; the last is as short
    /// as it can be (an odd sample out is padded with its last).
    public static func encode(_ samples: [Int16], blockBytes: Int) -> [Data] {
        let per = Self.samples(inBlockOf: blockBytes)
        guard per > 0 else { return [] }
        var blocks: [Data] = []
        var index = 0
        var start = 0
        while start < samples.count {
            let end = min(samples.count, start + per)
            var block = Data()
            var pred = Int(samples[start])
            block.append(UInt8(truncatingIfNeeded: pred))
            block.append(UInt8(truncatingIfNeeded: pred >> 8))
            block.append(UInt8(index))
            block.append(0)
            var rest = Array(samples[(start + 1)..<end])
            if rest.count % 2 == 1 { rest.append(rest.last!) }
            var i = 0
            while i < rest.count {
                let lo = code(Int(rest[i]), &pred, &index), hi = code(Int(rest[i + 1]), &pred, &index)
                block.append(UInt8(lo | hi << 4))
                i += 2
            }
            blocks.append(block)
            start = end
        }
        return blocks
    }

    /// One sample's 4-bit code, moving the predictor and step index on as
    /// the decoder will.
    static func code(_ sample: Int, _ pred: inout Int, _ index: inout Int) -> Int {
        var diff = sample - pred
        var code = 0
        if diff < 0 { code = 8; diff = -diff }
        var step = steps[index]
        var moved = step >> 3
        if diff >= step { code |= 4; diff -= step; moved += step }
        step >>= 1
        if diff >= step { code |= 2; diff -= step; moved += step }
        step >>= 1
        if diff >= step { code |= 1; moved += step }
        pred = max(-32768, min(32767, pred + (code & 8 != 0 ? -moved : moved)))
        index = max(0, min(88, index + indexStep[code]))
        return code
    }

    /// One block's samples, as the board decodes it: for tests.
    public static func decode(_ block: Data) -> [Int16] {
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
