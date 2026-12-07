import Foundation
import MellowHarness

/// Full voice (Settings, off unless you turn it on): Boop says a line that
/// was written for you, aloud, in a voice made as it speaks. Two writers,
/// never the brain: your coding agent offers a line at its turn's end (the
/// card's `boop_lines`), and the night's run writes one line for each of a
/// few moments of tomorrow (`Case`), each said once and then gone. The rules
/// here decide whether a line is said: decisions only, the effects are the
/// runtime's (`LiveSpeaker`, `LiveLineStore`).
public enum LiveLines {
    /// The moments the night writes a line for.
    public enum Case: String, CaseIterable, Sendable {
        case morning, night, back
        case pickedUp = "picked_up"
        case lonely
        case sameProject = "same_project"
        case newProject = "new_project"
        case longTurn = "long_turn"
        case quiet, waiting
        case manyAgents = "many_agents"

        /// The moment, as the night's writer is told it.
        public var moment: String {
            switch self {
            case .morning: "the person shows up for the first time today"
            case .night: "the person stops for the night"
            case .back: "the person comes back from a break"
            case .pickedUp: "the person picks you up off the desk"
            case .lonely: "the person has been here all day and has not touched you once"
            case .sameProject: "the person's first agent of the day starts on the same project as yesterday"
            case .newProject: "the person's first agent of the day starts on a project that isn't yesterday's"
            case .longTurn: "an agent's turn has run far longer than their turns usually do"
            case .quiet: "nothing has happened for a long while and the person is still at the desk"
            case .waiting: "an agent has waited on the person's answer for a while"
            case .manyAgents: "the person has three or more agents working at once"
            }
        }
    }

    /// The fact a Moment's record says which line it said by: a case's name,
    /// or `agentLine`.
    public static let fact = "live"
    public static let agentLine = "agent_line"

    /// The least time between two lines said, a day's most, and the most
    /// characters of one (a low sign's room).
    public static let gapMs: Int64 = 10 * 60_000
    public static let aDay = 8
    public static let room = MemoryPipeline.signMax
    /// What the writer is asked to keep to: under the room, since it counts loosely.
    public static let asked = 34
    /// A turn is far past usual from twice your usual turn, and never
    /// under ten minutes; with no usual kept yet, from twenty minutes.
    public static let longTurnMs: Int64 = 10 * 60_000
    public static let longTurnUnknownMs: Int64 = 20 * 60_000
    /// A break worth a line: ten minutes away, the presence detector's own.
    public static let breakMs: Int64 = 10 * 60_000
    public static let many = 3

    /// What was said so far on a day: how many lines, and when the last.
    public struct Said: Codable, Equatable, Sendable {
        public var day: String
        public var count: Int
        public var at: Int64

        public init(day: String, count: Int, at: Int64) {
            self.day = day
            self.count = count
            self.at = at
        }
    }

    /// Why no line may be said at `at` on `day`, or nil when one may: the
    /// day's lines are spent, or one was said under `gapMs` ago.
    public static func held(_ said: Said?, day: String, at: Int64) -> String? {
        guard let said else { return nil }
        if said.day == day, said.count >= aDay { return "the day's \(aDay) lines are said" }
        if at >= said.at, at - said.at < gapMs { return "one was said \((at - said.at) / 60_000) min ago" }
        return nil
    }

    /// What an event is, as the rules here read it.
    public struct At: Equatable, Sendable {
        public var slot: RulesBrain.Slot?
        public var firstToday = false
        /// The rules' own good night, and their hello at an unlock.
        public var goodNight = false
        public var unlock = false
        public var awayMs: Int64?
        public var beat: IdleBeat.Kind?
        public var lonely = false
        /// At a working check-in: how long the turn has run, and your usual.
        public var workingMs: Int64?
        public var usualTurnMs: Int64?
        /// At a prompt: how many agents work, whether it's the day's first,
        /// its project and yesterday's.
        public var working = 0
        public var firstPrompt = false
        public var project: String?
        public var yesterday: String?

        public init() {}
    }

    /// The moment an event is, or nil when it's none of them.
    ///
    /// | The event | The moment |
    /// | --- | --- |
    /// | the rules' good night at a lock | `night` |
    /// | you show up, the first of the day | `morning` |
    /// | you're back after ten minutes or more | `back` |
    /// | you pick Boop up | `pickedUp` |
    /// | the day's first prompt | `sameProject` or `newProject`, by yesterday's |
    /// | a prompt with three agents working | `manyAgents` |
    /// | a working check-in far past your usual turn | `longTurn` |
    /// | an idle beat: an agent waits | `waiting` |
    /// | an idle beat: a musing | `lonely` in that mood, else `quiet` |
    public static func kase(_ at: At) -> Case? {
        if at.goodNight { return .night }
        if at.firstToday, at.slot != nil || at.unlock { return .morning }
        if at.slot == .back || at.slot == .backDays || at.slot == .backMissingYou { return .back }
        if at.unlock, let away = at.awayMs, away >= breakMs { return .back }
        if at.slot == .pickup { return .pickedUp }
        if let slot = at.slot, prompts.contains(slot) {
            if at.firstPrompt, let project = at.project, let yesterday = at.yesterday {
                return project == yesterday ? .sameProject : .newProject
            }
            return at.working >= many ? .manyAgents : nil
        }
        if let ms = at.workingMs {
            let far = at.usualTurnMs.map { max($0 * 2, longTurnMs) } ?? longTurnUnknownMs
            return ms >= far ? .longTurn : nil
        }
        switch at.beat {
        case .waiting?: return .waiting
        case .musing?: return at.lonely ? .lonely : .quiet
        default: return nil
        }
    }

    static let prompts: Set<RulesBrain.Slot> = [.prompt, .promptFrustrated, .promptPlayful, .promptPolite, .promptNamed]

    /// A line written for one of two moments that can't both come is gone
    /// with the other: the day's first prompt is on yesterday's project or
    /// it isn't.
    public static func goesWith(_ kase: Case) -> [Case] {
        switch kase {
        case .sameProject: [.newProject]
        case .newProject: [.sameProject]
        default: []
        }
    }

    /// Whether the agent's line at a finish is worth saying aloud: the turn
    /// failed, was hard-won, or ran five minutes or more (`Band.length`'s very long). A quicker routine win keeps its line
    /// as text.
    public static func saysAgentLine(facts: [String: JSONValue]) -> Bool {
        if MomentRule.finish(facts) == .failure { return true }
        if (facts["checks_failed"]?.int ?? 0) > 0 { return true }
        return facts["length"]?.string == "very long"
    }

    // MARK: The night's writer

    /// What the night's writer is told before the page.
    public static func instructions(name: String) -> String {
        """
        You write lines for \(name), a small desk pet that sits beside a person who works with coding agents. \
        \(name) says each line aloud, once, at one moment tomorrow. Write one line for each moment listed, in \
        \(name)'s own voice: short, warm, cheeky, on the person's side, never a nag and never advice. Use what \
        \(name) knows of the person and of the last days where it fits, so the line could only be said to this \
        person; a plain line is better than a forced one. Each line is at most \(asked) characters, spaces \
        included: count them, because a longer line is thrown away. Five to seven words is right. Plain ASCII, \
        no emoji, no quotes. Answer with one line per moment, exactly as `moment: line`, and nothing else.
        """
    }

    /// The page the night's writer reads: who Boop is, how it feels, what
    /// it knows of you, the last days as counts, and the moments. No quote
    /// of your words is on it.
    public static func page(name: String, personality: String, mood: String, notes: [String], digests: [DayDigest],
                            moments: [Case] = Case.allCases) -> String {
        var page = ["WHO", personality, "", "FEELING", mood]
        if !notes.isEmpty { page += ["", "KNOWS"] + notes.map { "- " + $0 } }
        let days = digests.filter(\.active).suffix(3)
        if !days.isEmpty { page += ["", "LATELY"] + days.map { "- " + lately($0) } }
        // What `same_project` and `new_project` are read against.
        if let project = yesterday(digests) { page.append("- Yesterday's project, for same_project and new_project: \(project)") }
        page += ["", "MOMENTS"] + moments.map { "- \($0.rawValue): \($0.moment)" }
        return page.joined(separator: "\n")
    }

    /// A day as the page says it, counts only.
    public static func lately(_ d: DayDigest) -> String {
        var parts = ["\(d.weekday): here \(d.first) to \(d.last)", "\(d.turns) turns"]
        if d.failed > 0 { parts.append("\(d.failed) failed") }
        if let top = d.topThread { parts.append("mostly on \(top)") }
        if d.isLate { parts.append("stayed late") }
        if d.strokes == 0, d.pokes == 0 { parts.append("never touched \(Self.it)") } else { parts.append("touched \(Self.it) \(d.strokes + d.pokes) times") }
        return parts.joined(separator: ", ")
    }

    static let it = "the pet"

    /// The project of the last day you were here, which the day's first
    /// prompt is read against.
    public static func yesterday(_ digests: [DayDigest]) -> String? {
        digests.last(where: \.active)?.topThread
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

    /// The lines in the writer's reply: each `moment: line` whose moment is
    /// one of the cases and whose line may go on a sign.
    public static func parse(_ reply: String) -> [Case: String] {
        var lines: [Case: String] = [:]
        for row in reply.split(whereSeparator: \.isNewline) {
            let parts = row.split(separator: ":", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let key = parts[0].trimmingCharacters(in: CharacterSet(charactersIn: " -*`\t"))
            let text = plain(String(parts[1])).trimmingCharacters(in: CharacterSet(charactersIn: " \"`\t"))
            guard let kase = Case(rawValue: key), MemoryPipeline.signIsValid(text) else { continue }
            lines[kase] = text
        }
        return lines
    }
}

/// The night's lines and what was said, kept in Boop's key-value store. A
/// line is taken once and then gone; a night's write replaces what's left.
/// Touched on the harness's queue only.
public final class LiveLineStore: @unchecked Sendable {
    static let linesKey = "live.lines", saidKey = "live.said", promptKey = "live.prompt"
    let store: KeyValueStore
    let note: (String) -> Void

    public init(_ store: KeyValueStore, note: @escaping (String) -> Void = { _ in }) {
        self.store = store
        self.note = note
    }

    func read<T: Decodable>(_ key: String) -> T? {
        store.string(key).flatMap { try? JSONDecoder().decode(T.self, from: Data($0.utf8)) }
    }

    func write<T: Encodable>(_ key: String, _ value: T) {
        guard let data = try? JSONEncoder().encode(value), let text = String(data: data, encoding: .utf8) else { return }
        do { try store.set([key: text]) } catch { note("full voice: can't keep \(key): \(error)") }
    }

    public var lines: [LiveLines.Case: String] {
        let kept: [String: String] = read(Self.linesKey) ?? [:]
        return Dictionary(uniqueKeysWithValues: kept.compactMap { k, v in LiveLines.Case(rawValue: k).map { ($0, v) } })
    }

    public func line(_ kase: LiveLines.Case) -> String? { lines[kase] }

    /// A night's write: these lines, in the place of any left.
    public func keep(_ lines: [LiveLines.Case: String]) {
        write(Self.linesKey, Dictionary(uniqueKeysWithValues: lines.map { ($0.key.rawValue, $0.value) }))
    }

    public var said: LiveLines.Said? { read(Self.saidKey) }

    /// A line was said at `at` on `day`: it counts, and a case's line is gone.
    public func used(_ kase: LiveLines.Case?, day: String, at: Int64) {
        let before = said
        write(Self.saidKey, LiveLines.Said(day: day, count: (before?.day == day ? before?.count ?? 0 : 0) + 1, at: at))
        guard let kase else { return }
        var left = lines
        ([kase] + LiveLines.goesWith(kase)).forEach { left[$0] = nil }
        keep(left)
    }

    /// Whether the prompt `seq` is the first of `day`: the first one asked
    /// about on a day is, and stays so if asked again.
    public func firstPrompt(day: String, seq: Int) -> Bool {
        let mark = "\(day)|\(seq)"
        guard let kept = store.string(Self.promptKey) else {
            try? store.set([Self.promptKey: mark])
            return true
        }
        if kept == mark { return true }
        if kept.hasPrefix(day + "|") { return false }
        try? store.set([Self.promptKey: mark])
        return true
    }
}
