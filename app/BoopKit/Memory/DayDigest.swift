import Foundation

/// One dream's span in numbers and the few words that may be kept: what the
/// mind and an agent's brief read of the last days. It holds no code and none of your prompts
/// beyond `said`, which holds only what you said to Boop that passed the
/// private list and holds no secret.
public struct DayDigest: Codable, Equatable, Sendable {
    public var day: String, weekday: String
    /// Your first and last events, `HH:mm`; your first stroke of the
    /// morning (empty with none, or in a digest from before it was kept).
    public var first = "", last = "", strokedAt = ""
    public var hereMinutes = 0, strokes = 0, strokesAM = 0, pokes = 0, talks = 0, prompts = 0, late = 0, turns = 0, failed = 0
    public var threads: [String: Int] = [:]
    /// By thread: checks and turns that failed, prompts frustrated, checks passed after failing.
    public var failing: [String: Int] = [:], frustrated: [String: Int] = [:], passed: [String: Int] = [:]
    /// Your prompts' tones and lengths, by the words the lines use.
    public var tones: [String: Int] = [:], lengths: [String: Int] = [:]
    /// What you said to Boop, `HH:mm` and the words, lowercased.
    public var said: [Said] = []

    public struct Said: Codable, Equatable, Sendable {
        public var at: String, words: String
        public init(at: String, words: String) { self.at = at; self.words = words }
    }

    public init(day: String, weekday: String) { self.day = day; self.weekday = weekday }

    /// A field the file doesn't have takes its default, so a new field never
    /// costs the digests already kept. A new field goes here too.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        day = try c.decode(String.self, forKey: .day)
        weekday = try c.decode(String.self, forKey: .weekday)
        func read<T: Decodable>(_ key: CodingKeys, _ into: inout T) throws {
            if let value = try c.decodeIfPresent(T.self, forKey: key) { into = value }
        }
        try read(.first, &first); try read(.last, &last); try read(.strokedAt, &strokedAt)
        try read(.hereMinutes, &hereMinutes); try read(.strokes, &strokes); try read(.strokesAM, &strokesAM)
        try read(.pokes, &pokes); try read(.talks, &talks); try read(.prompts, &prompts)
        try read(.late, &late); try read(.turns, &turns); try read(.failed, &failed)
        try read(.threads, &threads); try read(.failing, &failing); try read(.frustrated, &frustrated); try read(.passed, &passed)
        try read(.tones, &tones); try read(.lengths, &lengths); try read(.said, &said)
    }

    /// Whether you were really here that day.
    public var active: Bool { prompts > 0 || turns > 0 || hereMinutes >= 30 }
    public var isLate: Bool { late > 0 || last >= "22:00" || (!last.isEmpty && last < "05:00") }
    public var weekend: Bool { weekday == "Saturday" || weekday == "Sunday" }
    /// Whether you were still here past 1:00, the next morning.
    public var pastOne: Bool { last >= "01:00" && last < "05:00" }
    public var topThread: String? { threads.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key }

    /// What's left when you ask Boop to forget what it learned about you:
    /// the care counts, which are Boop's, and how much you were here, in bare
    /// numbers, so those days still count for the care note (`active`). Your
    /// hours, your threads, your tones and your words go.
    public var forgotten: DayDigest {
        var d = DayDigest(day: day, weekday: weekday)
        d.hereMinutes = hereMinutes; d.prompts = prompts; d.turns = turns
        d.strokes = strokes; d.strokesAM = strokesAM; d.pokes = pokes; d.talks = talks
        return d
    }

    /// Two dreams on one day, as one.
    public func joined(with o: DayDigest) -> DayDigest {
        var d = self
        func add(_ a: [String: Int], _ b: [String: Int]) -> [String: Int] { a.merging(b, uniquingKeysWith: +) }
        if d.first.isEmpty || (!o.first.isEmpty && o.first < d.first) { d.first = o.first }
        // The day runs from 5:00, so 01:30 is later than 23:50.
        func later(_ a: String, _ b: String) -> Bool { (a < "05:00" ? "1" : "0") + a > (b < "05:00" ? "1" : "0") + b }
        if !o.last.isEmpty, d.last.isEmpty || later(o.last, d.last) { d.last = o.last }
        if d.strokedAt.isEmpty || (!o.strokedAt.isEmpty && o.strokedAt < d.strokedAt) { d.strokedAt = o.strokedAt }
        d.hereMinutes += o.hereMinutes; d.strokes += o.strokes; d.strokesAM += o.strokesAM; d.pokes += o.pokes; d.talks += o.talks
        d.prompts += o.prompts; d.late += o.late; d.turns += o.turns; d.failed += o.failed
        d.threads = add(d.threads, o.threads); d.failing = add(d.failing, o.failing); d.frustrated = add(d.frustrated, o.frustrated)
        d.passed = add(d.passed, o.passed); d.tones = add(d.tones, o.tones); d.lengths = add(d.lengths, o.lengths)
        d.said += o.said
        return d
    }

    /// The digest of a span, from its tallies and the journal's lines.
    public static func from(day: String, weekday: String, tallies t: MemoryReader.Tallies, first: String, last: String,
                            strokedAt: String = "", journal: [(at: String, line: String)]) -> DayDigest {
        var d = DayDigest(day: day, weekday: weekday)
        d.first = first; d.last = last; d.strokedAt = strokedAt; d.strokesAM = t.strokesAM ?? 0
        d.hereMinutes = t.hereMinutes; d.strokes = t.strokes; d.pokes = t.pokes; d.talks = t.talks; d.prompts = t.prompts
        d.late = t.late; d.turns = t.turns; d.failed = t.failed; d.threads = t.threads
        for (at, line) in journal {
            let head = line.components(separatedBy: "\n")[0]
            let thread = NoteRules.thread(in: head)
            if head.hasPrefix("You asked") {
                for tone in ["frustrated", "in a hurry", "politely", "playfully", "SHOUTING", "carefully"] where head.contains(tone) {
                    d.tones[tone, default: 0] += 1
                    if tone == "frustrated" || tone == "SHOUTING", let thread { d.frustrated[thread, default: 0] += 1 }
                }
                for length in ["in a few words", "in a sentence", "in a paragraph", "at length"] where head.contains(length) {
                    d.lengths[length, default: 0] += 1
                }
            } else if head.hasPrefix("You said to"), let words = NoteRules.quotes(in: head).first {
                if !NoteRules.isPrivate(words), !NoteRules.hasSecret(words) { d.said.append(.init(at: at, words: words.lowercased())) }
            } else if let thread {
                if head.contains(" failed on ") || head.contains(" failed again on ") || head.contains(": failed,") {
                    d.failing[thread, default: 0] += 1
                }
                if head.contains(" passed on ") { d.passed[thread, default: 0] += 1 }
            }
        }
        return d
    }
}
