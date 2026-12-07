import Foundation
import MellowHarness

/// Full voice (Settings, off unless you turn it on): Boop says a line that
/// was written for you, aloud, in a voice made as it speaks. Two writers,
/// never the brain: your coding agent offers a line at its turn's end (the
/// card's `boop_lines`), and the night's run writes one line for each of a
/// few moments of tomorrow (`Case`), each said once and then gone. Whether a
/// line is said is a pick at each one (`question`), the rules' or Jev's, under an
/// hour's budget: decisions only, the effects are the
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
        /// Boop's mood has just turned: one line for each mood it turns to.
        case moodCalm = "mood_calm"
        case moodCross = "mood_cross"
        case moodSad = "mood_sad"
        case moodHappy = "mood_happy"
        case moodProud = "mood_proud"
        case moodLonely = "mood_lonely"

        public static let moods: Set<Case> = [.moodCalm, .moodCross, .moodSad, .moodHappy, .moodProud, .moodLonely]

        /// The line for a mood Boop has just turned to, if the night writes one for it.
        public static func mood(_ id: String) -> Case? {
            Case(rawValue: "mood_" + id).flatMap { moods.contains($0) ? $0 : nil }
        }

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
            case .moodCalm: "your mood has just settled back to calm after being cross or sad: a line that shows it, without naming the mood"
            case .moodCross: "your mood has just turned cross (a failure too many, a rude word, too many pokes): a line that shows it, without naming the mood"
            case .moodSad: "your mood has just turned sad (things keep failing, or the person was unkind): a line that shows it, without naming the mood"
            case .moodHappy: "your mood has just turned happy (things are going well): a line that shows it, without naming the mood"
            case .moodProud: "your mood has just turned proud of the person (a hard thing got done): a line that shows it, without naming the mood"
            case .moodLonely: "your mood has just turned lonely (the person has had no time for you lately): a line that shows it, without naming the mood"
            }
        }
    }

    /// The fact a Moment's record says which line it said by: a case's name,
    /// or `agentLine`.
    public static let fact = "live"
    public static let agentLine = "agent_line"

    /// The most lines said in one clock hour, and the most characters of
    /// one (a low sign's room). The budget is high on purpose while this is
    /// tried: what keeps Boop from talking too much is the pick at each
    /// line (`question`), the rules' or Jev's.
    public static let anHour = 12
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
    /// The rules' answer is the first option; Jev may take the seat
    /// (`SeatedBrain.seats`). Neither reads the line: only that one is due.
    public static let questionKey = "react.say"
    public static let say = "say", keep = "keep"
    /// How sure Jev must be for its pick to replace the rules' measure.
    public static let floor = 0.7

    /// The question, with the rules' pick first: `worth` says whether the
    /// moment is worth a spoken line by the rules' own measure.
    public static func question(worth: Bool, name: String) -> Question {
        let saying = Option(say, "It says it: this moment matters to the person (a failure, a hard-won or long piece of work "
            + "done, the person arriving, leaving or coming back, a touch, a long wait), or \(name) has been quiet a while. "
            + "Two spoken lines close together are fine when both moments matter. When unsure, it says it.")
        let keeping = Option(keep, "It shows the line without a sound, or holds it for later: the moment is small or routine, "
            + "the person is in quick back-and-forth with an agent, \(name) has spoken several times in the last minutes "
            + "about moments like this one, or MOOD makes it too low or too cross to chat.")
        return Question(key: questionKey,
                        text: "\(name) has a line ready for this moment. Does it say it out loud now? Speech is for the "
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
        /// The mood this pass turned Boop to, if it turned.
        public var movedTo: String?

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
    /// | none of these, and the mood has just turned | that mood's line |
    public static func kase(_ at: At) -> Case? {
        moment(at) ?? at.movedTo.flatMap(Case.mood)
    }

    static func moment(_ at: At) -> Case? {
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
    static let linesKey = "live.lines", saidKey = "live.said", promptKey = "live.prompt", askedKey = "live.asked"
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

    /// The moments the last write was asked for, and those of `all` it
    /// wasn't: a newer Boop's own, which get their lines at its launch
    /// instead of waiting for the night.
    public func asked(_ moments: [LiveLines.Case]) {
        write(Self.askedKey, Array(Set((read(Self.askedKey) ?? [String]()) + moments.map(\.rawValue))).sorted())
    }

    public func neverAsked(of all: [LiveLines.Case] = LiveLines.Case.allCases) -> [LiveLines.Case] {
        let asked = Set(read(Self.askedKey) ?? [String]())
        return all.filter { !asked.contains($0.rawValue) }
    }

    public var said: LiveLines.Said? { read(Self.saidKey) }

    /// A line was said at `at`: it counts in its hour, and a case's line is gone.
    public func used(_ kase: LiveLines.Case?, at: Int64) {
        let before = said, hour = LiveLines.hour(at)
        write(Self.saidKey, LiveLines.Said(hour: hour, count: (before?.hour == hour ? before?.count ?? 0 : 0) + 1))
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
