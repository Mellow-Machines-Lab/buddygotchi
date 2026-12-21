import Foundation
import MellowHarness

/// Full voice (Lively's): Boop says a line that was written for you,
/// aloud, in a voice made as it speaks. Two writers, never the brain: your
/// coding agent offers a line at its turn's end (the card's `boop_lines`),
/// and the mind writes one at a moment worth words (`LiveMind`). Whether
/// the agent's line is said is a pick (`question`), under an hour's budget
/// that both share: decisions only, the effects are the runtime's
/// (`LiveSpeaker`, `LiveLineStore`).
public enum LiveLines {
    /// The fact a Moment's record says it said the agent's line by.
    public static let fact = "live"
    public static let agentLine = "agent_line"

    /// The most lines said in one clock hour, and the most characters of
    /// one (a low sign's room). In one voice these lines are all Boop says,
    /// so the budget is high on purpose while this is
    /// tried: what keeps Boop from talking too much is the pick at each
    /// line (`question`), the rules' or the brain's.
    public static let anHour = 30
    public static let room = NoteRules.signMax
    /// The shortest time between two lines: one is never said over another.
    public static let breathMs: Int64 = 3000
    /// What the writer is asked to keep to: under the room, since it counts loosely.
    public static let asked = 34
    /// What was said in a clock hour: which hour (since 1970), and how many lines.
    public struct Said: Codable, Equatable, Sendable {
        public var hour: Int64
        public var count: Int

        public init(hour: Int64, count: Int) {
            self.hour = hour
            self.count = count
        }
    }

    static func hour(_ at: Int64) -> Int64 { at / 3_600_000 }

    /// Why no line may be said at `at` (the wall clock's ms), or nil when
    /// one may: the hour's budget is spent. It starts again each hour.
    public static func held(_ said: Said?, at: Int64) -> String? {
        guard let said, said.hour == hour(at), said.count >= anHour else { return nil }
        return "the hour's \(anHour) lines are said"
    }

    // MARK: The pick

    /// The question a pass with a line due asks: say it aloud, or keep it.
    /// The rules' answer is the first option. It never reads the line:
    /// only that one is due.
    public static let questionKey = "react.say"
    public static let say = "say", keep = "keep"
    /// How sure the brain must be for its pick to replace the rules' measure.
    public static let floor = 0.7

    /// The question, with the rules' pick first: `worth` says whether the
    /// finish is worth a spoken line by the rules' own measure.
    public static func question(worth: Bool, name: String) -> Question {
        let saying = Option(say, "It says it: this finish matters to the person (a failure, a hard-won or long piece of work "
            + "done), or \(name) has been quiet a while. When unsure, it says it.")
        let keeping = Option(keep, "It shows the line without a sound: the finish is small or routine, "
            + "the person is in quick back-and-forth with an agent, \(name) has spoken several times in the last minutes, "
            + "or MOOD makes it too low or too cross to chat.")
        return Question(key: questionKey,
                        text: "\(name) has a line ready for this finish. Does it say it out loud now? Speech is for the "
                            + "moments worth it: often enough that \(name) feels alive, never so often that it nags.",
                        about: "NOW, CONTEXT and HISTORY", judgeBy: "how much NOW matters to the person, then MOOD and how much "
                            + "\(name) has said lately",
                        options: worth ? [saying, keeping] : [keeping, saying])
    }

    /// Whether the line is said: the pass's answer, or with none (a Moment
    /// the rules make whole asks no one) the rules' own measure.
    public static func says(_ answers: Answers, worth: Bool) -> Bool {
        switch answers[questionKey]?.choice {
        case say?: true
        case keep?: false
        default: worth
        }
    }

    /// The rules' measure of the agent's line at a finish: worth saying
    /// when the turn failed, was hard-won, made the third win in a row, or
    /// ran a minute or more. A quick routine win or a chat turn keeps its
    /// line as text.
    public static func worth(finish facts: [String: JSONValue]) -> Bool {
        if MomentRule.finish(facts) == .failure { return true }
        if (facts["checks_failed"]?.int ?? 0) > 0 { return true }
        if (facts["wins_in_a_row"]?.int ?? 0) >= 3 { return true }
        let band = facts["length"]?.string ?? ""
        return band == "long" || band == "very long"
    }

    /// A day as the page says it, counts only.
    public static func lately(_ d: DayDigest) -> String {
        var parts = ["\(d.weekday): here \(d.first) to \(d.last)", turns(d.turns)]
        if d.failed > 0 { parts.append("\(d.failed) failed") }
        // The agent may say it, so a folder named like an id is left out.
        let projects = d.threads.filter { !looksLikeAnID($0.key) }.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(3)
        if !projects.isEmpty { parts.append("on " + projects.map { "\($0.key) (\(turns($0.value)))" }.joined(separator: ", ")) }
        if let worst = d.failing.filter({ !looksLikeAnID($0.key) }).max(by: { ($0.value, $1.key) < ($1.value, $0.key) }), worst.value > 1 {
            parts.append("\(worst.key) kept failing (\(worst.value) times)")
        }
        if let sore = d.frustrated.filter({ !looksLikeAnID($0.key) }).max(by: { ($0.value, $1.key) < ($1.value, $0.key) }) { parts.append("sounded fed up on \(sore.key)") }
        if d.isLate { parts.append("stayed late") }
        if d.strokes == 0, d.pokes == 0 { parts.append("never touched \(Self.it)") } else { parts.append("touched \(Self.it) \(times(d.strokes + d.pokes))") }
        return parts.joined(separator: ", ")
    }

    static let it = "the pet"

    private static func turns(_ n: Int) -> String { n == 1 ? "1 turn" : "\(n) turns" }
    private static func times(_ n: Int) -> String { n == 1 ? "once" : "\(n) times" }

    /// A folder named like an id, a cloud session's or a hash: a run of ten
    /// or more letters and digits with three digits or more. Not a name to
    /// say out loud.
    static func looksLikeAnID(_ name: String) -> Bool {
        name.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains { $0.count >= 10 && $0.filter(\.isNumber).count >= 3 }
    }

    /// A line with a model's typography made plain: straight quotes, three
    /// dots, a hyphen for a dash.
    static func plain(_ text: String) -> String {
        var t = text
        for (from, to) in [("\u{2019}", "'"), ("\u{2018}", "'"), ("\u{201C}", ""), ("\u{201D}", ""), ("\u{2026}", "..."),
                           ("\u{2014}", "-"), ("\u{2013}", "-")] {
            t = t.replacingOccurrences(of: from, with: to)
        }
        return t
    }

}

/// What was said this hour, kept in Boop's key-value store. Touched on the
/// harness's queue only.
public final class LiveLineStore: @unchecked Sendable {
    static let saidKey = "live.said"
    let store: KeyValueStore
    let note: (String) -> Void

    public init(_ store: KeyValueStore, note: @escaping (String) -> Void = { _ in }) {
        self.store = store
        self.note = note
    }

    func read<T: Decodable>(_ key: String) -> T? {
        store.string(key).flatMap { try? JSONDecoder().decode(T.self, from: Data($0.utf8)) }
    }

    func write<T: Encodable>(_ key: String, _ value: T, with other: [String: String] = [:]) {
        guard let data = try? JSONEncoder().encode(value), let text = String(data: data, encoding: .utf8) else { return }
        do { try store.set(other.merging([key: text]) { _, new in new }) } catch { note("full voice: can't keep \(key): \(error)") }
    }

    public var said: LiveLines.Said? { read(Self.saidKey) }

    /// A line was said at `at`: it counts in its hour.
    public func used(at: Int64) {
        let before = said, hour = LiveLines.hour(at)
        write(Self.saidKey, LiveLines.Said(hour: hour, count: (before?.hour == hour ? before?.count ?? 0 : 0) + 1))
    }
}
