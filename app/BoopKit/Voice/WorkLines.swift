import Foundation

/// The short recorded lines Boop says to itself while the front agent works
/// ("Running tests"), and when: a first one 12 to 21 s into the work, then
/// one every 42 to 75 s. The runtime says when one may play
/// (`Runtime.workLine`), and it's spoken on whichever body Boop has.
/// The takes are a bank of their own (`work.bin`), apart from the card's
/// voice, so a board needs no new card to say them.
struct WorkLines {
    struct Take: Equatable {
        let text: String
        /// Said brightly, or calmly.
        let bright: Bool
        /// 8-bit samples at `rate`.
        let audio: Data
        var samples: [Int16] {
            SoundPlayer.resample(audio.map { (Float($0) - 128) / 128 }, from: Double(WorkLines.rate), to: BoardSound.rate)
        }
    }

    static let rate = 11_025
    /// Ms to the first line of a stretch of work, between two lines about
    /// one agent, and between any two.
    static let firstMs = 12_000.0...21_000.0, againMs = 42_000.0...75_000.0, restMs = 10_000.0...16_000.0

    /// The takes for each kind of work (`Core.workKind`).
    let takes: [String: [Take]]
    /// The moods that lean to a bright take.
    let brightMoods: Set<String>

    private var roll: SplitMix64
    /// The front agent now, by its row, and when its next line is due.
    private var front: (id: Int, due: Double)?
    private var restsUntil = 0.0
    /// The last two texts said of each kind, the latest first.
    private var said: [String: [String]] = [:]
    private var lastBright: Bool?

    init(takes: [String: [Take]], brightMoods: Set<String> = [], seed: UInt64) {
        (self.takes, self.brightMoods, roll) = (takes, brightMoods, SplitMix64(seed: seed))
    }

    struct BadBank: Error {}

    /// The bank `characters/boop/tools/voicegen/work.py` makes in `folder`.
    init(folder: URL, seed: UInt64) throws {
        struct Index: Decodable { var version: String, bright: [String], routes: [String: [String]] }
        let index = try JSONDecoder().decode(Index.self, from: Data(contentsOf: folder.appendingPathComponent("work.json")))
        let bytes = [UInt8](try Data(contentsOf: folder.appendingPathComponent("work.bin")))
        func word(_ at: Int) -> Int { (0..<4).reduce(0) { $0 | Int(bytes[at + $1]) << (8 * $1) } }
        func text(_ at: Int, _ most: Int) -> String { String(decoding: bytes[at..<at + most].prefix { $0 != 0 }, as: UTF8.self) }
        guard bytes.count >= 64, text(0, 8) == "BOOPVOX1", text(8, 16) == index.version, word(24) == index.routes.count,
              word(28) == 128, word(36) == Self.rate, bytes.count >= 64 + word(24) * 128 else { throw BadBank() }
        var takes: [String: [Take]] = [:]
        for i in 0..<word(24) {
            let entry = 64 + i * 128, from = word(entry + 108), size = word(entry + 112)
            guard let route = index.routes[text(entry, 72)], route.count == 2, size > 0, from + size <= bytes.count else { throw BadBank() }
            takes[route[0], default: []].append(Take(text: text(entry + 72, 36), bright: route[1] == "happy", audio: Data(bytes[from..<from + size])))
        }
        self.init(takes: takes, brightMoods: Set(index.bright), seed: seed)
    }

    /// Nothing may be said now: the next stretch of work starts afresh.
    mutating func rest() { front = nil }

    /// The line to say now, of the front agent (`id`) and the kind of work
    /// it does, or nil while none is due. `feels` is asked only for one that is.
    mutating func next(_ kind: String, of id: Int, mood: String?, temperament: Temperament?, at now: Int64,
                       feels: () -> Feelings.State?) -> Take? {
        guard let pool = takes[kind], !pool.isEmpty else { rest(); return nil }
        let now = Double(now)
        if front?.id != id { front = (id, now + some(Self.firstMs)) }
        guard let due = front?.due, due <= now, restsUntil <= now else { return nil }
        guard let take = pick(pool, kind, mood: mood, feels: feels(), temperament: temperament) else { return nil }
        front = (id, now + some(Self.againMs))
        restsUntil = now + some(Self.restMs)
        return take
    }

    /// Fresh words first, then the tone that suits how Boop feels, which
    /// leans the odds and never sets them; a low mood is only ever calm.
    private mutating func pick(_ pool: [Take], _ kind: String, mood: String?, feels: Feelings.State?, temperament: Temperament?) -> Take? {
        func f(_ feeling: Feelings.Feeling) -> Double { feels?[feeling] ?? 0 }
        let low = f(.sad) >= 0.5 || f(.cross) >= 0.5 || ["sad", "wounded", "cross", "annoyed", "grumpy", "angry"].contains(mood ?? "")
        let options = low ? pool.filter { !$0.bright } : pool
        guard !options.isEmpty else { return nil }
        let leans = 0.14 * (f(.happy) + f(.playful)) + 0.08 * (f(.proud) + f(.company))
            - 0.12 * (f(.tired) + f(.tense) + f(.cross) + f(.sad)) - 0.07 * (f(.focused) + f(.lonely))
        let nature = switch temperament {
        case .cheeky: 0.08
        case .grumpy: -0.08
        case .provocative: 0.04
        case .gentle: -0.04
        default: 0.0
        }
        let contrast = lastBright.map { $0 ? -0.09 : 0.09 } ?? 0
        let odds = (brightMoods.contains(mood ?? "") ? 0.7 : 0.3) + leans + nature + contrast
        let bright = !low && some(0...1) < max(0.1, min(0.9, odds))
        let last = said[kind] ?? []
        var fresh = options.filter { !last.contains($0.text) }
        if fresh.isEmpty { fresh = options.filter { $0.text != last.first } }
        if fresh.isEmpty { fresh = options }
        let suits = fresh.filter { $0.bright == bright }, from = suits.isEmpty ? fresh : suits
        let take = from[roll.int(in: 0...from.count - 1)]
        said[kind] = Array(([take.text] + last).prefix(2))
        lastBright = take.bright
        return take
    }

    private mutating func some(_ range: ClosedRange<Double>) -> Double {
        range.lowerBound + Double(roll.int(in: 0...1000)) / 1000 * (range.upperBound - range.lowerBound)
    }
}
