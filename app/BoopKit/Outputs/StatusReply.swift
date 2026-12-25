import Foundation

/// What a `status` reply holds up: the one fact about the agents that
/// answers what you said, from what the core and the transcript know,
/// never from the brain. Something waiting on you first, then the work
/// going on and how it's going, then how the last of it came out, else
/// nothing going on. Say an agent's name or a thread's place ("is codex
/// done?", "how's the api going?") and only those sessions count. Name
/// none with several sessions open, or ask how many, and the sign counts
/// them, and with several the board shows them all in its agents' drawer.
/// Ask what it's doing and the work going on says what you asked it for;
/// ask how long you've been at it and the working stretch answers.
public enum StatusReply {
    /// What a status reply holds up, and where the board shows the rest
    /// of it: one of its own screens, or nil for the sign alone.
    public struct Answer: Equatable, Sendable {
        public var sign: String
        public var show: Moment.Screen?

        public init(sign: String, show: Moment.Screen? = nil) {
            self.sign = sign
            self.show = show
        }
    }


    /// One session as status reads it.
    public struct Agent: Equatable, Sendable {
        /// `claude` or `codex`.
        public var desk: Int?
        public var agent: String
        /// What you may call it by: its project, workspace and thread's
        /// name.
        public var places: [String]
        public var needsYou = false
        /// While it works, when its turn started.
        public var workingSince: Int64?
        /// While it rests, since when: its last turn's end, or its last event.
        public var restingSince: Int64?
        public var todo: BoardState.Todo?
        /// The latest thing of its that came out one way or another.
        public var result: Result?
        /// What your latest prompt to it asked for, its reading's kind.
        public var asked: PromptReading.Kind?

        public init(agent: String, places: [String], needsYou: Bool = false, workingSince: Int64? = nil,
                    restingSince: Int64? = nil, todo: BoardState.Todo? = nil, result: Result? = nil,
                    asked: PromptReading.Kind? = nil, desk: Int? = nil) {
            self.desk = desk
            self.agent = agent
            self.restingSince = restingSince
            self.places = places
            self.needsYou = needsYou
            self.workingSince = workingSince
            self.todo = todo
            self.result = result
            self.asked = asked
        }
    }

    /// Something that came out one way or another: a check (its topic,
    /// whatever it checks: tests, a build, a deploy) passing or failing,
    /// or a turn (no topic) done, failed or stopped.
    public struct Result: Equatable, Sendable {
        public var topic: String?
        public var outcome: String
        public var at: Int64

        public init(topic: String?, outcome: String, at: Int64) {
            self.topic = topic
            self.outcome = outcome
            self.at = at
        }

        /// `tests failed`, `build passed`, `done!`, `failed :(`, `stopped`.
        var words: String {
            if let topic { return "\(topic) \(outcome)" }
            switch outcome {
            case "done": return "done!"
            case "failed": return "failed :("
            default: return outcome
            }
        }
    }

    /// The agents whose names you may say.
    public static let agents = ["claude", "codex"]
    /// A result this recent is still news once the work is over.
    public static let recentMs: Int64 = 10 * 60_000
    /// The shortest place name matched in what you said: shorter ones
    /// ("ui", "x") turn up in ordinary words.
    public static let shortestPlace = 3

    /// What a sign calls each kind of prompt, for "what's it doing?"; none
    /// for one it can't say in a word or two.
    static let doing: [PromptReading.Kind: String] = [
        .fix: "a fix", .feature: "new stuff", .cleanup: "cleanup", .refactor: "a refactor", .tests: "tests",
        .deploy: "shipping", .docs: "docs", .question: "a question", .carryOn: "carrying on",
    ]

    // Match complete phrases even with a leading greeting or punctuation.
    // "How are you doing?" is still social and "how many" is fleet-wide.
    static func directWork(_ words: [String]) -> Bool {
        let phrase = " " + words.joined(separator: " ") + " "
        guard ![" all ", " everyone ", " tomorrow ", " tonight ", " later ", " yesterday "].contains(where: phrase.contains) else { return false }
        return ["what are you doing", "what re you doing", "what are you up to", "what re you up to",
                "what are you building", "what are you working on", "what re you working on",
                "are you working", "are you still working", "are you done", "what you working on",
                "what you doing", "whatcha doing", "what s your progress", "your status"]
            .contains { phrase.contains(" " + $0 + " ") }
    }

    static func isWorkQuestion(_ words: String) -> Bool {
        let said = tokens(words)
        let phrase = " " + said.joined(separator: " ") + " "
        return directWork(said) || asksWaiting(said) || asksLimits(said) || phrase.contains(" what needs my input ")
    }

    /// Whether `said` asks who, or what, waits on you: "who needs me?",
    /// "what does it want?".
    static func asksWaiting(_ said: [String]) -> Bool {
        let phrase = " " + said.joined(separator: " ") + " "
        return ["who needs me", "anyone need me", "anybody need me", "who s waiting for me", "who is waiting for me",
                "anyone waiting for me", "who needs my input", "who needs my approval", "what does it want", "what does it need",
                "what do they want", "what do they need", "what does claude want", "what does claude need",
                "what does codex want", "what does codex need"]
            .contains { phrase.contains(" " + $0 + " ") }
    }

    /// Whether `said` asks what the work is: "doing", "building", "working
    /// on", "up to", but not "how's it doing?", which asks how it's going.
    static func asksDoing(_ said: [String]) -> Bool {
        (!said.contains("how") && (said.contains("doing") || said.contains("building")))
            || zip(said, said.dropFirst()).contains { $0 == ("working", "on") || $0 == ("up", "to") }
    }

    /// Whether `said` asks how something came out: "did it work?", "what
    /// happened?". The newest result answers it, however many work.
    static func asksOutcome(_ said: [String]) -> Bool {
        let phrase = " " + said.joined(separator: " ") + " "
        return ["did it", "did they", "what happened", "any news"].contains { phrase.contains(" " + $0 + " ") }
    }

    /// Whether `said` asks how long you've been at it: "how long" with you
    /// its subject ("have I", "we've been"), not "how long until we're
    /// done?" or an "I'm curious" beside a question about an agent.
    static func asksStretch(_ said: [String]) -> Bool {
        let pairs = Array(zip(said, said.dropFirst()))
        let you: Set<String> = ["i", "we"], by: Set<String> = ["have", "am", "are"], after: Set<String> = ["been", "ve"]
        return pairs.contains { $0 == ("how", "long") }
            && pairs.contains { (by.contains($0.0) && you.contains($0.1)) || (you.contains($0.0) && after.contains($0.1)) }
    }

    /// Whether `said` asks what's left of a limit: "how much claude is
    /// left?", "what's my usage?", not "how much is left to do?".
    static func asksLimits(_ said: [String]) -> Bool {
        if !["limit", "limits", "usage", "quota"].allSatisfy({ !said.contains($0) }) { return true }
        return zip(said, said.dropFirst()).contains { $0 == ("how", "much") } && said.contains("left") && agents.contains(where: said.contains)
    }

    /// What's left, of the agents you named or of every one Boop knows it of.
    static func left(_ limits: [LimitsSource.Standing], named: [String]) -> Answer {
        let these = limits.filter { named.isEmpty || named.contains($0.agent.rawValue) }
        guard !these.isEmpty else { return Answer(sign: "i can't see that") }
        if these.count == 1 { return Answer(sign: "\(these[0].agent.rawValue): \(these[0].left)% left") }
        return Answer(sign: these.map { "\($0.agent.rawValue) \($0.left)%" }.joined(separator: " "))
    }

    /// Whether `said` asks how many: "how many agents do I have?".
    static func asksCount(_ said: [String]) -> Bool { zip(said, said.dropFirst()).contains { $0 == ("how", "many") } }

    /// Under this long into the working stretch, it has just started.
    public static let justStartedMs: Int64 = 60_000

    /// `ms` as a sign says it: `25 min`, `1 h 20`, `2 h`.
    static func duration(_ ms: Int64) -> String {
        let m = ms / 60_000
        return m < 60 ? "\(m) min" : m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60)"
    }

    /// The answer to `words`, what you said, about `sessions` at `now`,
    /// with the working stretch's start if one is on: a sign of at most
    /// `Signs.maxLength` characters, naming the agent when it fits; with
    /// nothing named and several sessions, their count and the drawer;
    /// asked how long you've been at it, the stretch, once nothing waits on
    /// you.
    public static func answer(_ sessions: [Agent], words: String, at now: Int64, stretchSince: Int64? = nil,
                              focusedDesk: Int? = nil, limits: [LimitsSource.Standing] = []) -> Answer {
        let said = tokens(words)
        let named = agents.filter { said.contains($0) }
        if asksLimits(said) { return left(limits, named: named) }
        let asked = sessions.filter { s in named.contains(s.agent) || s.places.contains { mentions(said, $0) } }
        if named.isEmpty, asked.isEmpty, !asksCount(said), directWork(said), let focusedDesk {
            guard let target = sessions.first(where: { $0.desk == focusedDesk }) else {
                return Answer(sign: "desk unavailable")
            }
            return Answer(sign: sign([target], said: said, named: [], asked: true, at: now))
        }
        if named.isEmpty, asked.isEmpty, asksStretch(said), let since = stretchSince, !sessions.contains(where: \.needsYou) {
            return Answer(sign: now - since < justStartedMs ? "just started" : "at it \(duration(now - since))")
        }
        // Asked who waits on you, and nobody does.
        if asksWaiting(said), !(asked.isEmpty ? sessions : asked).contains(where: \.needsYou) {
            return Answer(sign: said.contains("who") || said.contains("anyone") || said.contains("anybody") ? "nobody right now" : "nothing right now")
        }
        if named.isEmpty, asked.isEmpty, asksOutcome(said), !sessions.contains(where: \.needsYou),
           let (s, r) = newest(sessions, at: now) {
            return Answer(sign: about(s, r.words))
        }
        if named.isEmpty, asked.isEmpty, sessions.count > 1 || (asksCount(said) && !sessions.isEmpty) {
            return Answer(sign: count(sessions), show: sessions.count > 1 ? .drawer : nil)
        }
        return Answer(sign: sign(asked.isEmpty ? sessions : asked, said: said, named: named, asked: !asked.isEmpty, at: now))
    }

    /// Several sessions, counted: who needs you, else how many work and
    /// how many rest.
    static func count(_ sessions: [Agent]) -> String {
        let waiting = sessions.filter(\.needsYou)
        if waiting.count == 1 { return "\(waiting[0].agent) needs you" }
        if waiting.count > 1 { return "\(waiting.count) need you" }
        let working = sessions.filter { $0.workingSince != nil }.count, resting = sessions.count - working
        if working == 0 { return "\(resting) resting" }
        let both = "\(working) working, \(resting) idle"
        return resting == 0 || both.count > Signs.maxLength ? "\(working) working" : both
    }

    /// The one fact about `these`, the sessions you asked about (`asked`)
    /// or every one, with `said` your words and `named` the agents in them.
    static func sign(_ these: [Agent], said: [String], named: [String], asked: Bool, at now: Int64) -> String {
        // An agent named that isn't here at all.
        if !asked, let missing = named.first { return "no \(missing) around" }

        let waiting = these.filter(\.needsYou)
        if waiting.count == 1 { return "\(waiting[0].agent) needs you" }
        if waiting.count > 1 { return "\(waiting.count) need you" }

        let working = these.filter { $0.workingSince != nil }
        if working.count > 1 {
            // One agent named, several of its sessions at work.
            let theirs = named.count == 1 ? "\(working.count) \(named[0]) working" : ""
            return !theirs.isEmpty && theirs.count <= Signs.maxLength ? theirs : "\(working.count) working"
        }
        if let s = working.first, let since = s.workingSince {
            if asksDoing(said), let kind = s.asked, let what = doing[kind] { return about(s, what) }
            if let r = s.result, r.topic != nil, r.at >= since { return about(s, r.words) }
            if let todo = s.todo { return about(s, "\(todo.text) done") }
            let minutes = (now - since) / 60_000
            return about(s, minutes < 1 ? "just started" : "\(minutes) min in")
        }

        if let (s, r) = newest(these, at: now) { return about(s, r.words) }
        if asked, Set(these.map(\.agent)).count == 1 { return about(these[0], "resting") }
        return "all quiet"
    }

    /// `fact` with whose it is, when both fit a sign.
    static func about(_ s: Agent, _ fact: String) -> String {
        let full = "\(s.agent): \(fact)"
        return full.count <= Signs.maxLength ? full : String(fact.prefix(Signs.maxLength))
    }

    /// The newest result of `these`, if it's recent, and whose it is.
    static func newest(_ these: [Agent], at now: Int64) -> (Agent, Result)? {
        these.compactMap { s in s.result.map { (s, $0) } }.filter { now - $0.1.at < recentMs }.max { $0.1.at < $1.1.at }
    }

    /// `words` as lowercase runs of letters and digits.
    static func tokens(_ words: String) -> [String] {
        words.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// Whether `said`, what you said as `tokens`, names `place`: its own
    /// runs in a row (`my-app` in "is my app done"), or all of them run
    /// together as you might say them in one (`buddy-gotchi` in "is
    /// buddygotchi done", or the other way round).
    static func mentions(_ said: [String], _ place: String) -> Bool {
        let parts = tokens(place)
        let joined = parts.joined()
        guard joined.count >= shortestPlace, !parts.isEmpty else { return false }
        for start in said.indices {
            if said[start...].starts(with: parts) { return true }
            var run = ""
            for t in said[start...] {
                run += t
                if run == joined { return true }
                if run.count >= joined.count { break }
            }
        }
        return false
    }
}
