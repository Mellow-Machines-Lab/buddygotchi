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
        /// A turn's end that's more than a finish, said behind it.
        case gaveUp = "gave_up"
        case thirdFailure = "third_failure"
        case onARoll = "on_a_roll"
        case allDone = "all_done"
        /// What an agent did mid-turn, and how fast you answered one.
        case checksFixed = "checks_fixed"
        case shipped
        case quickAnswer = "quick_answer"
        /// Your hands on Boop.
        case stroked, poked, shaken
        case putDown = "put_down"
        /// A prompt that names Boop, or that sounds fed up.
        case named
        case roughPatch = "rough_patch"
        /// The clock against your usual hours.
        case late, early, weekend
        case backDays = "back_days"
        /// Growth, and the world's buddies.
        case ringFull = "ring_full"
        case levelUp = "level_up"
        case buddyBoop = "buddy_boop"
        case medal

        /// The lines said behind a finish, in a remark's place.
        public static let behind: Set<Case> = moods.union([.gaveUp, .thirdFailure, .onARoll, .allDone])

        /// How many lines the night writes for the moment: three for one
        /// that comes several times a day, each said once.
        public var count: Int {
            switch self {
            case .stroked, .poked, .shaken, .pickedUp, .quickAnswer, .checksFixed, .shipped, .back, .named: 3
            case .waiting, .longTurn: 2
            default: 1
            }
        }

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
            case .moodCalm: "you have just settled down after being upset: a line that shows it, without naming a mood or saying why"
            case .moodCross: "you have just turned cross: a line that shows it, without naming a mood or guessing why"
            case .moodSad: "you have just turned sad: a line that shows it, without naming a mood or guessing why"
            case .moodHappy: "you have just turned happy: a line that shows it, without naming a mood or guessing why"
            case .moodProud: "you have just turned proud of the person: a line that shows it, without naming a mood or guessing why"
            case .moodLonely: "you have just started to miss the person, who has had no time for you lately: a line that shows it, without naming a mood"
            case .gaveUp: "an agent has just given up on its task and said it is stuck"
            case .thirdFailure: "an agent's turn has just failed for the third time in a row"
            case .onARoll: "the person's agents have just finished five turns in a row with no failure"
            case .allDone: "the last of several agents has just finished, and nothing is running any more"
            case .checksFixed: "an agent's tests pass again after failing"
            case .shipped: "an agent has just pushed the person's work out"
            case .quickAnswer: "an agent asked for the person's OK and the person answered within seconds"
            case .stroked: "the person strokes you"
            case .poked: "the person has poked you four times or more in a row"
            case .shaken: "the person shakes you"
            case .putDown: "the person puts you back down after carrying you"
            case .named: "the person has just said your name in what they typed to an agent"
            case .roughPatch: "the person sounds fed up in what they typed to an agent: you are on their side"
            case .late: "the person is still working an hour past when they usually stop"
            case .early: "the person shows up for the day an hour or more earlier than usual"
            case .weekend: "the person stops for the night on a Friday"
            case .backDays: "the person is back after days away"
            case .ringFull: "the person has just filled today's XP ring"
            case .levelUp: "you have just reached a new level"
            case .buddyBoop: "another person's buddy has just sent you a boop"
            case .medal: "you finished last week's league in the top three"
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
    /// The shortest time between two lines: one is never said over another.
    public static let breathMs: Int64 = 3000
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
    /// `hand`: you've just touched Boop, and the question says so, steered
    /// hard to answering you.
    public static func question(worth: Bool, name: String, hand: Bool = false) -> Question {
        let saying = Option(say, "It says it: this moment matters to the person (a failure, a hard-won or long piece of work "
            + "done, the person arriving, leaving or coming back, a touch, a long wait), or \(name) has been quiet a while. "
            + "Two spoken lines close together are fine when both moments matter. When unsure, it says it."
            + (hand ? " The person has just put a hand on \(name), and a pet that is touched answers: this is the pick nearly every time." : ""))
        let keeping = Option(keep, hand
            ? "It answers the touch without words this once: only when \(name) has already spoken to several touches in the last "
                + "few seconds, or MOOD has it so cross or so low that it would sulk in silence. Rare."
            : "It shows the line without a sound, or holds it for later: the moment is small or routine, "
                + "the person is in quick back-and-forth with an agent, \(name) has spoken several times in the last minutes "
                + "about moments like this one, or MOOD makes it too low or too cross to chat.")
        return Question(key: questionKey,
                        text: hand
                            ? "The person has just touched \(name), and it has a line ready. Does it say it out loud? A touch is "
                                + "the person reaching out, so \(name) nearly always answers aloud."
                            : "\(name) has a line ready for this moment. Does it say it out loud now? Speech is for the "
                                + "moments worth it: often enough that \(name) feels alive, never so often that it nags. While "
                                + "the person works, \(name) is careful not to interrupt.",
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
        /// At a finish: the failed turns in a row it made, the run of wins
        /// it made, and whether it was the last of several agents at work.
        public var failsInARow = 0
        public var run: Int64 = 0
        public var allQuiet = false
        /// A push that went out, and a pick-up's end.
        public var pushed = false
        public var putDown = false
        /// The time of day as minutes after 5:00, with the hours you
        /// usually show up and stop at, and whether it's a Friday.
        public var minutes: Int?
        public var usualFirst: Int?
        public var usualStop: Int?
        public var friday = false
        /// Another buddy's gesture, or a league place in the top three.
        public var boop = false
        public var medal = false

        public init() {}
    }

    /// The moments an event is, the likeliest first: the first with a line
    /// left is the one said, so a rarer moment falls back to its plain one.
    ///
    /// | The event | The moments |
    /// | --- | --- |
    /// | the rules' good night at a lock | `weekend` on a Friday, `night` |
    /// | you show up, the first of the day | `backDays` after days away, `early` an hour before usual, `morning` |
    /// | you're back after ten minutes or more | `backDays` after days, `back` |
    /// | you pick Boop up; you put it down | `pickedUp`; `putDown` |
    /// | a stroke or a hold; four pokes in a row; a shake | `stroked`; `poked`; `shaken` |
    /// | you answered an agent within seconds | `quickAnswer` |
    /// | a check passes again; a push went out | `checksFixed`; `shipped` |
    /// | another buddy's gesture; a league place in the top three | `buddyBoop`; `medal` |
    /// | the day's first prompt | `sameProject` or `newProject`, by yesterday's |
    /// | a prompt | `named`, `roughPatch`, `late` an hour past your usual stop, `manyAgents` with three at work |
    /// | a finish | `gaveUp`, `thirdFailure`, `onARoll` at five wins in a row, `allDone` |
    /// | a working check-in far past your usual turn | `longTurn` |
    /// | an idle beat: an agent waits | `waiting` |
    /// | an idle beat: a musing | `lonely` in that mood, else `quiet` |
    /// | any of these, last, when the mood has just turned | that mood's line |
    public static func kases(_ at: At) -> [Case] {
        moments(at) + (at.movedTo.flatMap(Case.mood).map { [$0] } ?? [])
    }

    /// The likeliest moment an event is, or nil when it's none.
    public static func kase(_ at: At) -> Case? { kases(at).first }

    public static let fails = 3, roll: Int64 = 5, hourMinutes = 60

    static func moments(_ at: At) -> [Case] {
        if at.goodNight { return (at.friday ? [.weekend] : []) + [.night] }
        let days: [Case] = at.slot == .backDays ? [.backDays] : []
        if at.firstToday, at.slot != nil || at.unlock {
            let early = at.minutes.flatMap { now in at.usualFirst.map { now <= $0 - hourMinutes } } ?? false
            return days + (early ? [.early] : []) + [.morning]
        }
        if at.slot == .back || at.slot == .backDays || at.slot == .backMissingYou { return days + [.back] }
        if at.unlock, let away = at.awayMs, away >= breakMs { return [.back] }
        if at.putDown { return [.putDown] }
        if at.pushed { return [.shipped] }
        if at.medal { return [.medal] }
        if at.boop { return [.buddyBoop] }
        switch at.slot {
        case .pickup?: return [.pickedUp]
        case .stroke?, .hold?: return [.stroked]
        case .pokesMany?: return [.poked]
        case .shake?: return [.shaken]
        case .quick?: return [.quickAnswer]
        case .checkFixed?: return [.checksFixed]
        case .gaveUp?: return [.gaveUp]
        default: break
        }
        if let slot = at.slot, prompts.contains(slot) {
            if at.firstPrompt, let project = at.project, let yesterday = at.yesterday {
                return [project == yesterday ? .sameProject : .newProject]
            }
            var out: [Case] = []
            if slot == .promptNamed { out.append(.named) }
            if slot == .promptFrustrated { out.append(.roughPatch) }
            if let now = at.minutes, let stop = at.usualStop, now >= stop + hourMinutes { out.append(.late) }
            if at.working >= many { out.append(.manyAgents) }
            return out
        }
        if let slot = at.slot, finishes.contains(slot) {
            var out: [Case] = []
            if at.failsInARow >= fails { out.append(.thirdFailure) }
            if at.run >= roll { out.append(.onARoll) }
            if at.allQuiet { out.append(.allDone) }
            return out
        }
        if let ms = at.workingMs {
            let far = at.usualTurnMs.map { max($0 * 2, longTurnMs) } ?? longTurnUnknownMs
            return ms >= far ? [.longTurn] : []
        }
        switch at.beat {
        case .waiting?: return [.waiting]
        case .musing?: return [at.lonely ? .lonely : .quiet]
        default: return []
        }
    }

    static let finishes: Set<RulesBrain.Slot> = [.doneVeryShort, .doneShort, .doneLong, .doneVeryLong, .failed, .failedVeryLong]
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
        \(name) is a blob of gel slime with a face and nothing else: no arms, legs, ears, tail or antenna. It can \
        wobble, squish, bounce, lean, puff up and melt a little. \(name) says each line aloud, once, at one moment \
        tomorrow. Write one line for each moment listed, or as many different lines as the moment asks for, in \
        \(name)'s own voice: short, true to WHO, on the person's side, never a nag and never advice. Each line is \
        what a friend would mutter across the desk, in plain spoken words: no slogan, no pep talk, no pun, no \
        greeting-card line, and no "time to", "let's", "another day" or "looks like". The best line could only be \
        said to this person: it names something real from KNOWS or LATELY, such as the project by its name, how \
        late they stayed, how many turns failed, which project kept failing, or that they never touched \(name). \
        \(name) may grumble about it fondly, the way a friend would ("Ugh. <project> again?", "Past midnight \
        twice. Bed.", "<project> failed nine times. Rude."). At least half the lines do this, each with a \
        different fact; the rest stay plain, because a plain line is better than a forced one. Never make up a \
        fact that isn't on the page. FEELING is how \(name) feels tonight, and tomorrow it may \
        feel otherwise: only a line for a turn of mood shows a mood, and no other line says \(name) is cross, sad \
        or happy. Each line is at most \(asked) characters, spaces \
        included: count them, because a longer line is thrown away. Five to seven words is right. Plain ASCII, \
        no emoji, no quotes. Answer with one row per line, exactly as `moment: line`, and nothing else; a moment that \
        asks for three lines has three rows.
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
        page += ["", "MOMENTS"] + moments.map { "- \($0.rawValue)\($0.count > 1 ? " (\($0.count) different lines)" : ""): \($0.moment)" }
        return page.joined(separator: "\n")
    }

    /// A day as the page says it, counts only.
    public static func lately(_ d: DayDigest) -> String {
        var parts = ["\(d.weekday): here \(d.first) to \(d.last)", "\(d.turns) turns"]
        if d.failed > 0 { parts.append("\(d.failed) failed") }
        let projects = d.threads.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(3)
        if !projects.isEmpty { parts.append("on " + projects.map { "\($0.key) (\($0.value) turns)" }.joined(separator: ", ")) }
        if let worst = d.failing.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }), worst.value > 1 {
            parts.append("\(worst.key) kept failing (\(worst.value) times)")
        }
        if let sore = d.frustrated.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }) { parts.append("sounded fed up on \(sore.key)") }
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
    /// one of the cases and whose line may go on a sign, as many for a
    /// moment as it takes (`Case.count`).
    public static func parse(_ reply: String) -> [Case: [String]] {
        var lines: [Case: [String]] = [:]
        for row in reply.split(whereSeparator: \.isNewline) {
            let parts = row.split(separator: ":", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let key = parts[0].trimmingCharacters(in: CharacterSet(charactersIn: " -*`\t"))
            let text = plain(String(parts[1])).trimmingCharacters(in: CharacterSet(charactersIn: " \"`\t"))
            guard let kase = Case(rawValue: key), MemoryPipeline.signIsValid(text) else { continue }
            let kept = lines[kase] ?? []
            if kept.count < kase.count, !kept.contains(text) { lines[kase] = kept + [text] }
        }
        return lines
    }
}

/// The night's lines and what was said, kept in Boop's key-value store. A
/// line is taken once and then gone; a night's write replaces what's left.
/// Touched on the harness's queue only.
public final class LiveLineStore: @unchecked Sendable {
    static let linesKey = "live.lines", saidKey = "live.said", promptKey = "live.prompt", askedKey = "live.asked"
    static let temperamentKey = "live.temperament"
    var temperament = Temperament.cheeky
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

    /// The lines left, each moment's in the order they're said. An older
    /// build kept one line a moment, read as that.
    public var lines: [LiveLines.Case: [String]] {
        // A switch won't play a line in the old voice or trigger a rewrite.
        // Untagged lines came from the original cheeky writer.
        guard (store.string(Self.temperamentKey) ?? Temperament.cheeky.rawValue) == temperament.rawValue else { return [:] }
        let kept: [String: [String]] = read(Self.linesKey) ?? (read(Self.linesKey) as [String: String]?)?.mapValues { [$0] } ?? [:]
        return Dictionary(uniqueKeysWithValues: kept.compactMap { k, v in LiveLines.Case(rawValue: k).map { ($0, v) } })
            .filter { !$0.value.isEmpty }
    }

    public func line(_ kase: LiveLines.Case) -> String? { lines[kase]?.first }

    /// A night's write: these lines, in the place of any left.
    public func keep(_ lines: [LiveLines.Case: [String]]) {
        write(Self.linesKey, Dictionary(uniqueKeysWithValues: lines.map { ($0.key.rawValue, $0.value) }),
              with: [Self.temperamentKey: temperament.rawValue])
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

    /// A line was said at `at`: it counts in its hour, and a case's line is
    /// gone. `free` (your hand on Boop): it counts in no budget, and the
    /// line goes to the back of its moment's, to come round again.
    public func used(_ kase: LiveLines.Case?, at: Int64, free: Bool = false) {
        let before = said, hour = LiveLines.hour(at)
        if !free { write(Self.saidKey, LiveLines.Said(hour: hour, count: (before?.hour == hour ? before?.count ?? 0 : 0) + 1)) }
        guard let kase else { return }
        var left = lines
        left[kase] = left[kase].map { Array($0.dropFirst()) + (free ? Array($0.prefix(1)) : []) }
        LiveLines.goesWith(kase).forEach { left[$0] = nil }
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
