import Foundation
import MellowHarness

/// Why the buddy does what it does, in plain words for the person: the
/// cause of a reaction or a mood, rendered on the Mac from the event the
/// brain answered and its line's facts. The brain never writes it, so it
/// says only what the brain saw. Two lengths: the sentence, for the Mac
/// (the popover, the debug log), and the fact, short enough for the
/// board's lane, or none when the board shows the cause already (a
/// finish's strip) or a sentence is all it has. Every kind of event has a
/// reason or is listed in `silent`, which a test holds to.
public struct Narration: Equatable, Sendable {
    /// What happened, as a sentence: "You stroked it.", "You came back
    /// after 12 hours away."
    public var cause: String
    /// The same for the board, at most `maxFact` characters: "stroked",
    /// "away 12 h". Nil for none.
    public var fact: String?

    /// The longest fact, a sign's width on the board (firmware
    /// `kSignGlyphs`).
    public static let maxFact = Signs.maxLength

    public init(cause: String, fact: String? = nil) {
        self.cause = cause
        self.fact = fact.flatMap { $0.count <= Self.maxFact ? $0 : nil }
    }

    /// Led by Boop's age, on the first time you show up today: "Day 41. Boop
    /// dreamed about Tuesday: …", and with nothing else to say, "Day 41."
    public static func day(_ count: Int, leading why: Narration?) -> Narration {
        let day = "day \(count)"
        let fact = why?.fact.map { "\(day): \($0)" }.flatMap { $0.count <= maxFact ? $0 : nil } ?? day
        return Narration(cause: "Day \(count)." + (why.map { " " + $0.cause } ?? ""), fact: fact)
    }

    /// Why a mood came with a dream, for the Mood card, by the lasting mood
    /// it moved to: how it slept, never what it dreamed of, whose line is
    /// the transcript's, with its days and counts.
    static func slept(_ mood: String) -> Narration {
        let cause = switch mood {
        case "happy": "Slept on it, and woke up lighter."
        case "proud": "Slept on it, and woke up proud of you two."
        case "focused": "Slept on it, and woke up ready to go."
        case "cross": "Slept badly, and woke up a bit cross."
        case "sad": "Had a sad dream, and woke up a little low."
        case MoodOutput.missing: "Dreamed of you, and woke up missing you."
        default: "Slept on it, and woke up calm."
        }
        return Narration(cause: cause)
    }

    /// Why it brings up `note`: "Boop remembers you stay up late on Fridays."
    public static func remembers(_ note: String, name: String) -> String {
        guard note.hasPrefix("You ") else { return "\(name) remembers: \(note)" }
        return "\(name) remembers y" + note.dropFirst()
    }

    /// The sentence for a reaction in `face`: "Boop is happy. You stroked it."
    public func reaction(face: String, name: String) -> String { "\(name) is \(face). \(cause)" }

    /// The sentence for the mood: "Boop is lonely. You came back after a
    /// day away."
    public func mood(_ mood: String, name: String) -> String { "\(name) is \(mood). \(cause)" }

    /// The cause of NOW's event `e`, from its line, `line` (nil when the
    /// line isn't known). One row per kind of event, each a sentence in
    /// the person's words: never the brain's line, which names threads
    /// by their folders and turns by number. A kind with no row, or a row
    /// missing what it needs, gives no reason, and the Mac shows the mood
    /// alone. The board gets a fact only where it adds something the
    /// screen doesn't show.
    public static func of(_ e: Event, line: Line?, untouchedMs: Int64? = nil, name: String = CharacterPack.active.name) -> Narration? {
        func fit(_ options: String...) -> String? { Self.fit(options, name: name) }
        // The board has said so already, in these words (`Touch.Way`).
        func way(_ e: Event) -> Narration? {
            Touch.Way(e).map { Narration(cause: $0.narration.cause, fact: fit($0.narration.fact)) }
        }
        let facts = line?.facts ?? [:]
        // The line that tells the dream: the dream is the reason.
        if let told = facts[TranscriptView.dreamToldFact]?.string { return Narration(cause: told, fact: facts["dream_fact"]?.string) }
        let thread = facts["thread"]?.object
        let agent = thread?["agent"]?.string ?? e.agent?.rawValue ?? "the agent"
        let on = place(thread).map { " on \($0)" } ?? ""
        // A finish, with its last message's reading if it came, whichever
        // event brought it (a turn's end, its reading, or needs you
        // clearing over a finish you missed).
        if let outcome = facts["outcome"]?.string { return finish(outcome, facts, agent: agent, on: on) }
        if TranscriptView.comesBack(e, facts) {
            guard case .int(let ms)? = facts["away_ms"] else { return nil }
            let span = Self.span(ms: ms)
            return Narration(cause: "You came back after \(span.words) away.", fact: fit("you were away \(span.short)", "away \(span.short)"))
        }
        switch e.type {
        case .presence?:
            return Narration(cause: "You stepped away.", fact: fit("you stepped away"))
        case .lock?:
            return e.phase == .start ? Narration(cause: "You locked the Mac.", fact: fit("you locked the Mac", "Mac locked"))
                : Narration(cause: "You unlocked the Mac.", fact: fit("you unlocked it", "Mac unlocked"))
        case .poke?:
            let count = facts["in_a_row"]?.int ?? 1
            if facts["asleep"]?.bool == true { return Narration(cause: "You poked it while it slept.", fact: fit("you woke {name}")) }
            if let way = way(e) { return way }
            return count > 1 ? Narration(cause: "You poked it \(count) times in a row.", fact: fit("poked \(count) times"))
                : Narration(cause: "You poked it.", fact: fit("you poked {name}"))
        case .gesture?:
            if let count = facts["in_a_row"]?.int, count > 1 {
                return Narration(cause: "You shook it \(count) times in a row.", fact: fit("shaken \(count) times"))
            }
            if e.specificType == Core.dismissGesture { return Narration(cause: "You held a finger on the needs-you screen to dismiss it.") }
            if let way = way(e) { return way }
            return Touch(e)?.narration.map { n in Narration(cause: n.cause, fact: n.fact.flatMap { fit($0) }) }
        case .said?:
            // The sign answers what you said: the board needs no fact.
            guard let words = facts["words"]?.string, !words.isEmpty else { return nil }
            return Narration(cause: "You said \"\(Self.keep(words))\".")
        case .growth?:
            guard let level = e["level"]?.int else {
                return Narration(cause: "Today's ring is full. Nice work.", fact: fit("\(Growth.perDay) XP today"))
            }
            return Narration(cause: EventLine.grew(level: Int(level), ring: e["ring"]?.bool == true, name: name), fact: fit("level \(level)!"))
        case .world? where e.specificType == World.leagueKind:
            guard let place = e["place"]?.int, let xp = e["xp"]?.int else { return nil }
            return Narration(cause: "Last week \(name) came \(World.ordinal(Int(place))) in the league, with \(xp) XP.",
                             fact: fit(World.leagueSign(place: Int(place), xp: Int(xp))))
        case .world?:
            let counts = WorldGestures.counts(of: e)
            guard let (kind, count) = counts.first else { return nil }
            return Narration(cause: World.sentence(counts, from: (e["from_region"]?.string).flatMap(World.Region.init(rawValue:)),
                                                   by: e["from_name"]?.string, held: e["held"]?.bool == true, name: name),
                             fact: Self.fit(World.facts(kind, count: count), name: name))
        case .press?:
            return Narration(cause: e.specificType == Core.drawerPick ? "You opened a thread from the list." : "You pressed its button.")
        case .prompt?:
            guard let reading = PromptReading(facts: e.data) else { return nil }
            return Narration(cause: asked(reading, agent: agent, on: on),
                             fact: fit(reading.kind == .carryOn ? "you told \(agent) go" : "you asked \(agent)", "you asked"))
        case .needsYou?:
            return e.phase == .start ? Narration(cause: "\(agent) needs you\(on).") : Narration(cause: "You answered \(agent)\(on).")
        case .turn? where e.phase == .start:
            return Narration(cause: "\(agent) started work\(on).", fact: fit("\(agent) started", "new task"))
        case .session? where e.phase == .end:
            return Narration(cause: "\(agent)'s thread\(on) ended.")
        case .subagent?:
            return e.phase == .start ? Narration(cause: "\(agent) started a helper\(on).") : Narration(cause: "A helper of \(agent)'s finished\(on).")
        case .act?:
            return e.phase == .start ? act(WorkStream.actNamed(e), agent: agent, on: on, name: name)
                : actEnded(WorkStream.actNamed(e), passed: e["passed"]?.bool ?? true, on: on, name: name)
        case .tool?:
            return check(facts, agent: agent, on: on, name: name)
        case .checkIn?:
            if case .int(let ms)? = facts["working_ms"] {
                let span = Self.span(ms: ms)
                return Narration(cause: "\(agent) has been working\(on) for \(span.words).", fact: "working \(span.short)")
            }
            if e.specificType == "check_in", let ms = untouchedMs, ms >= untouchedShownMs {
                // A check-in after hours with no touch or word: how long,
                // from your company (`MemoryReader.Tallies.untouchedMs`).
                let hours = ms / 3_600_000
                return Narration(cause: "You've been here \(hours) hour\(hours == 1 ? "" : "s") and haven't touched it.",
                                 fact: fit("no touch in \(hours) h"))
            }
            if case .int(let minutes)? = facts["idle_minutes"] {
                return Narration(cause: "Nothing has happened for \(Self.span(ms: minutes * 60_000).words).")
            }
            return nil
        default:
            return nil
        }
    }

    /// The events no reason is ever given for, each named as `Event.name`
    /// says it, and why: a new reaction with no reason fails its test unless
    /// it says here why it has none.
    public static let silent: [String: String] = [
        "listen start": "log-only: its own LISTENING shows", "listen wait": "log-only", "listen end": "log-only",
        "link start": "log-only: the board's own screen shows it", "link end": "log-only",
        "dream": "Boop's own, and wakes no pass: the telling has its reason",
        "memory": "Boop's own, and wakes no pass",
        "heard": "the writer's reading of your words, and wakes no pass: its line is the Moment",
        "noted": "log-only: a note for the next dream, and no news now",
        "last_message": "its finish says how the turn went (`outcome`)",
        "tool start": "the work stream: the strip's word, never a Moment",
        "session start": "a thread opening is no news, and has no line",
        "tool wait": "the needs-you screen says it",
        "card start": "log-only: Boop holds the card up, part of Doing", "card end": "log-only: the finish plays, then the card shows",
        "invite": "the board's own: it played the payoff or a shrug, and it wakes no pass",
        "signal": "the rules answer it with a noticing, whose narration says what Boop noticed (`Narration.noticing`)",
        "signal start": "the rules answer it with a noticing (`Narration.noticing`)",
        "signal end": "the rules answer it with a noticing (`Narration.noticing`)",
    ]

    /// Why it holds up something it noticed: "It noticed claude has
    /// sat idle for 20 min."
    public static func noticed(_ fact: String) -> String { "It noticed \(fact)." }

    /// Why a noticing plays (`NoticingRules`), from what it noticed of your
    /// day: "Boop noticed mail arrived: 4 today, 3 in the last 10 minutes."
    public static func noticing(_ what: String, name: String) -> String { "\(name) noticed \(what.lowercasedFirst)" }

    /// With what's noticed at its moment after the cause, on the Mac; the
    /// board's words stay as they were.
    public func noting(_ noticed: String?) -> Narration {
        guard let noticed else { return self }
        return Narration(cause: cause + " " + noticed, fact: fact)
    }

    /// A work act starting: "claude is running the tests on api."
    static func act(_ kind: String, agent: String, on: String, name: String) -> Narration {
        switch kind {
        case "tests": Narration(cause: "\(agent) is running the tests\(on).", fact: fit(["\(agent) runs tests", "tests running"], name: name))
        case "build": Narration(cause: "\(agent) is building\(on).", fact: fit(["\(agent) builds", "building"], name: name))
        case "deploy": Narration(cause: "\(agent) is deploying\(on).", fact: fit(["\(agent) deploys", "deploying"], name: name))
        default: Narration(cause: "\(agent) is pushing\(on).", fact: fit(["\(agent) pushes", "pushing"], name: name))
        }
    }

    /// A work act's result.
    static func actEnded(_ kind: String, passed: Bool, on: String, name: String) -> Narration {
        switch (kind, passed) {
        case ("tests", true): Narration(cause: "The tests\(on) pass.", fact: fit(["tests pass"], name: name))
        case ("tests", false): Narration(cause: "The tests\(on) failed.", fact: fit(["tests failed"], name: name))
        case ("build", true): Narration(cause: "The build\(on) passes.", fact: fit(["build passes"], name: name))
        case ("build", false): Narration(cause: "The build\(on) failed.", fact: fit(["build failed"], name: name))
        case ("deploy", true): Narration(cause: "The deploy\(on) went out.", fact: fit(["deploy went out", "deployed"], name: name))
        case ("deploy", false): Narration(cause: "The deploy\(on) failed.", fact: fit(["deploy failed"], name: name))
        case (_, true): Narration(cause: "The push\(on) went out.", fact: fit(["push went out", "pushed"], name: name))
        default: Narration(cause: "The push\(on) failed.", fact: fit(["push failed"], name: name))
        }
    }

    /// The board's caption for a mood that really moved, with no other reason
    /// to show: "Boop's grumpy now".
    static func moodMoved(_ mood: String, name: String) -> String? {
        fit(["{name}'s \(mood) now", "\(mood) now"], name: name)
    }

    /// Why Boop went to sleep, by what's true at that moment: no agent open,
    /// the nap, or a quiet that lasted `dozeMs`.
    public static func sleeping(noAgents: Bool, napping: Bool, away: Bool = false, dozeMs: Int64, name: String) -> Narration {
        if noAgents { return Narration(cause: "No agents are open, so \(name) went to sleep.", fact: fit(["no agents open"], name: name)) }
        if napping { return Narration(cause: "\(name) went for a nap, and you haven't been back.") }
        if away { return Narration(cause: "You stepped away, so \(name) went to sleep.", fact: fit(["you stepped away"], name: name)) }
        let long = span(ms: dozeMs)
        let words = dozeMs == 3_600_000 ? "an hour" : long.words
        return Narration(cause: "Nothing's happened for \(words), so \(name) dozed off.", fact: fit(["quiet for \(long.short)"], name: name))
    }

    /// Why Boop woke: an agent got to work.
    static func woken(by agent: String, on: String, name: String) -> Narration {
        Narration(cause: "\(agent) got to work\(on), so \(name) woke up.", fact: fit(["\(agent) woke {name}", "\(agent) woke it"], name: name))
    }

    /// What it's doing to pass the time, for the popover alone, from the pack's
    /// words for what the face says (`CharacterPack.passing`):
    /// "Boop's stretching to pass the time."
    public static func passing(_ id: String, in pack: CharacterPack) -> String? {
        pack.passing[id].map { $0.ofDoing ? "\(pack.name)'s \($0.words)." : "\(pack.name)'s \($0.words) to pass the time." }
    }

    /// A turn's end: how it went, by its outcome and what its last
    /// message said. Mostly no fact: the finish's sign names the thread.
    static func finish(_ outcome: String, _ facts: [String: JSONValue], agent: String, on: String) -> Narration {
        let message = facts["message"]?.object?["kind"]?.string.flatMap(MessageReading.Kind.init(rawValue:))
        let length = facts["length_ms"]?.int.map { Band.length(ms: $0) }
        let wins = facts["wins_in_a_row"]?.int ?? 0
        switch MomentRule.cutOff(facts) {
        case MomentRule.signedOutError?: return Narration(cause: "\(agent) can't get into its account\(on).")
        case "rate_limit"?: return Narration(cause: "\(agent) hit its limit\(on).")
        case "overloaded"?: return Narration(cause: "\(agent)'s servers were too busy\(on).")
        case "network"?: return Narration(cause: "\(agent) lost its connection\(on).")
        case "timeout"?: return Narration(cause: "\(agent)'s servers didn't answer\(on).")
        case .some: return Narration(cause: "\(agent)'s servers had an error\(on).")
        case nil: break
        }
        // Its sign names nothing, as it's no win yet, so the lane says why it looks at you.
        if facts[TranscriptView.pushFailedFact]?.bool == true, outcome == "done" { return Narration(cause: "\(agent)'s push\(on) didn't go out.", fact: "the push didn't go") }
        // Read from its words, which may be read wrong: this is true either way.
        if message == .stuck, outcome == "done" { return Narration(cause: "\(agent) stopped there\(on).", fact: "stopped there") }
        if MomentRule.doneOverRed(facts) { return Narration(cause: "\(agent) is done\(on), with a check still red.", fact: "a check is red") }
        if message == .partly, MomentRule.partly(facts) { return Narration(cause: "\(agent) got only part of it working\(on).", fact: "not all done yet") }
        switch outcome {
        case "failed" where MomentRule.finish(facts) == .failure: return Narration(cause: "\(agent)'s turn\(on) failed.")
        case "stopped": return Narration(cause: "\(agent)'s turn\(on) was stopped.")
        default: break
        }
        if message == .question { return Narration(cause: "\(agent) has a question for you\(on).") }
        if let topic = facts["comeback"]?.string { return Narration(cause: "\(agent) got the \(topic) passing\(on).") }
        if wins > 1 { return Narration(cause: "\(agent) finished \(wins) quick turns in a row\(on).") }
        if length == "very long" { return Narration(cause: "\(agent) finished a long turn\(on).") }
        if length == "very short" { return Narration(cause: "\(agent) answered you\(on).") }
        return Narration(cause: "\(agent) finished a turn\(on).")
    }

    /// A tool call worth a line: a check failing or passing again, or the
    /// agent's calls failing again and again.
    static func check(_ facts: [String: JSONValue], agent: String, on: String, name: String) -> Narration? {
        func fit(_ options: String...) -> String? { Self.fit(options, name: name) }
        if case .int(let rung)? = facts["failing"] {
            return Narration(cause: "\(agent)'s calls\(on) keep failing: \(rung) times in \(WorkStream.ladderMs / 60_000) minutes.",
                             fact: fit("calls keep failing"))
        }
        guard let topic = facts["topic"]?.string, TranscriptView.checks.contains(topic) else { return nil }
        let before = facts["failed_before"]?.int ?? 0
        let subject = topic == "tests" ? "The tests\(on)" : "The \(topic)\(on)"
        switch facts["result"]?.string {
        case "failed"?:
            // The lane's words: "tests failed again", then "still failing",
            // the check's name first where it fits (CLAUDE.md, The UI's words).
            return before > 0 ? Narration(cause: "\(subject) failed again: \(before + 1) times in a row.",
                                          fact: before == 1 ? fit("\(topic) failed again", "failed again") : fit("\(topic) still failing", "still failing"))
                : Narration(cause: "\(subject) failed.", fact: fit("\(topic) failed"))
        case "ok"? where before > 0:
            return Narration(cause: "\(subject) \(topic == "tests" ? "pass" : "passes") again.", fact: fit(topic == "tests" ? "tests pass again" : "\(topic) passes again", "\(topic) passes"))
        case "ok"?:
            return Narration(cause: "\(subject) \(topic == "tests" ? "pass" : "passes").", fact: fit(topic == "tests" ? "tests pass" : "\(topic) passes"))
        default:
            return nil
        }
    }

    /// Your prompt, from its reading alone: what you asked for and how
    /// you sounded, never your words.
    static func asked(_ r: PromptReading, agent: String, on: String) -> String {
        let what: String
        switch r.kind {
        case .question?: what = "You asked \(agent) a question\(on)"
        case .carryOn?: what = "You told \(agent) to carry on\(on)"
        case let kind?: what = "You asked \(agent) \(kind.words)\(on)"
        case nil: what = "You wrote to \(agent)\(on)"
        }
        let how: String
        switch r.tone {
        case .calm?, nil: how = ""
        case .frustrated?: how = ", sounding frustrated"
        case .shouting?: how = ", shouting"
        case let tone?: how = ", " + (tone.words ?? "")
        }
        return what + how + "."
    }

    /// Where a thread works, as the person knows it: its workspace (a
    /// branch or a worktree) when that's a name, else its project. Nil
    /// for none.
    static func place(_ thread: [String: JSONValue]?) -> String? {
        guard let thread else { return nil }
        return place(workspace: thread["workspace"]?.string, project: thread["project"]?.string ?? "")
    }
    static func place(workspace: String?, project: String) -> String? {
        if let w = workspace, !w.isEmpty, !looksLikeAnID(w) { return w }
        return project == "unknown" || project.isEmpty ? nil : project
    }

    /// Whether a name reads as an id, not a name: a part of it, split at
    /// dashes, underscores and dots, eight characters or more with a digit
    /// in it (`bridge-cse-01357dh6…`, `agent-a3ff514bdd7c3721f`).
    static func looksLikeAnID(_ name: String) -> Bool {
        name.split(whereSeparator: { "-_./".contains($0) })
            .contains { $0.count >= 8 && $0.contains(where: \.isNumber) }
    }

    /// The most of what you said that a reason quotes, in characters: a
    /// reason says why, so a few lines of your words make the point.
    public static let maxQuote = 160

    /// `words` on one line, at most `maxQuote` characters and a "…", ending
    /// at a word (the board's rule for its own text, `BoardState.cutAt`).
    static func keep(_ words: String) -> String {
        let flat = Array(words.split(whereSeparator: \.isWhitespace).joined(separator: " "))
        guard flat.count > maxQuote else { return String(flat) }
        return String(flat[..<BoardState.cutAt(flat, maxQuote)]) + "…"
    }

    /// The board's caption: the first of `options`, longest first, that
    /// fits a sign's width with `{name}` the buddy's name, else with "it";
    /// nil when none does.
    static func fit(_ options: [String], name: String) -> String? {
        for o in options {
            for who in [name, "it"] {
                let s = o.replacingOccurrences(of: "{name}", with: who)
                if s.count <= maxFact { return s }
            }
        }
        return nil
    }

    /// How long untouched before a check-in says so.
    public static let untouchedShownMs: Int64 = 60 * 60_000

    /// A span of `ms` in words and as the board's few characters: "25
    /// minutes" and "25 min", "12 hours" and "12 h", "2 days" and "2 d".
    static func span(ms: Int64) -> (words: String, short: String) {
        let minutes = max(1, ms / 60_000)
        if minutes < 60 { return ("\(minutes) minute\(minutes == 1 ? "" : "s")", "\(minutes) min") }
        let hours = minutes / 60
        if hours < 48 { return ("\(hours) hour\(hours == 1 ? "" : "s")", "\(hours) h") }
        let days = hours / 24
        return ("\(days) days", "\(days) d")
    }
}

extension Narration {
    /// While music plays (`BoardState.music`), for the popover and the
    /// menu bar: what the board's jam shows.
    public static let music = "Likes your music"

    /// Boop's energy in a few warm words for the popover, under its mood,
    /// when it isn't normal (`Energy`, the `state`'s `energy`): what the
    /// board's lids and tempo show.
    public static func energy(_ energy: String?) -> String? {
        switch energy.flatMap(Energy.init(rawValue:)) {
        case .tired?: "Getting sleepy"
        case .bright?: "Wide awake"
        default: nil
        }
    }
}

extension Narration {
    /// What Boop is celebrating today, for the popover: every special day.
    /// Only the popover says it: the gel wears nothing for one and has
    /// nothing in the air.
    public struct Celebrating: Equatable, Sendable, Identifiable {
        /// `Pip is 50 days old today`.
        public var why: String
        public var id: String { why }

        public init(why: String) {
            self.why = why
        }

        /// The reasons on for today's `specialDays`.
        public static func now(specialDays: [Days.SpecialDay]) -> [Narration.Celebrating] {
            specialDays.map { Narration.Celebrating(why: $0.why) }
        }
    }
}
