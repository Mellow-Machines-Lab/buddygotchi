import Foundation

/// What a `status` reply holds up: the one fact about the agents that
/// answers what you said, from what the core and the transcript know,
/// never from the brain. Something waiting on you first, then the work
/// going on and how far it is, then how the last of it came out, else
/// nothing going on. Say an agent's name, a thread's place or a word of
/// its own ("is codex done?", "how's the checkout going?" of
/// `checkout-form`) and only those sessions count. Name
/// none with several sessions open, or ask how many, and the sign counts
/// them, and with several the board shows them all in its agents' drawer.
/// What else you ask is the table's to say, by the tags of its `status`
/// rows (`steering/words.md`, `SaidWords`): who waits, which one failed,
/// how many are done, how long you've been at it.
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
        /// Its row's name, which a sign says where the agent's would fit several.
        public var name: String?
        /// What you may call it by: its project, workspace and thread's
        /// name.
        public var places: [String]
        public var needsYou = false
        /// Its last turn ended with a question for you.
        public var askedYou = false
        /// While it works, when its turn started.
        public var workingSince: Int64?
        /// While it rests, since when: its last turn's end, or its last event.
        public var restingSince: Int64?
        public var todo: BoardState.Todo?
        /// The latest thing of its that came out one way or another.
        public var result: Result?
        /// The latest result of each check of its, by topic.
        public var checks: [String: Result] = [:]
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
    /// A check asked for by name is news for longer.
    public static let checkMs: Int64 = 60 * 60_000
    /// The shortest place name matched in what you said: shorter ones
    /// ("ui", "x") turn up in ordinary words. And the shortest word that
    /// may name a place of several.
    public static let shortestPlace = 3, shortestWord = 4

    /// What a sign calls each kind of prompt, for "what's it doing?"; none
    /// for one it can't say in a word or two.
    static let doing: [PromptReading.Kind: String] = [
        .fix: "a fix", .feature: "new stuff", .cleanup: "cleanup", .refactor: "a refactor", .tests: "tests",
        .deploy: "shipping", .docs: "docs", .question: "a question", .carryOn: "carrying on",
    ]

    /// What's left, of the agents you named or of every one Boop knows it of.
    static func left(_ limits: [LimitsSource.Standing], named: [String]) -> Answer {
        let these = limits.filter { named.isEmpty || named.contains($0.agent.rawValue) }
        guard !these.isEmpty else { return Answer(sign: "i can't see that") }
        if these.count == 1 { return Answer(sign: "\(these[0].agent.rawValue): \(these[0].left)% left") }
        return Answer(sign: these.map { "\($0.agent.rawValue) \($0.left)%" }.joined(separator: " "))
    }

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
    /// nothing named and several sessions, their count and the drawer.
    public static func answer(_ sessions: [Agent], words: String, at now: Int64, stretchSince: Int64? = nil,
                              focusedDesk: Int? = nil, limits: [LimitsSource.Standing] = [],
                              table: SaidWords = CharacterPack.active.saidWords) -> Answer {
        let said = tokens(words), named = agents.filter { said.contains($0) }
        let places = sessions.flatMap(\.places), whole = places.contains { mentions(said, $0) }
        func mentioned(_ s: Agent) -> Bool { s.places.contains { whole ? mentions(said, $0) : !ownWords(said, $0, table).isEmpty } }
        let read = table.read(words, names: naming(words, places, table))
        let asks = read.reply == "status" ? read.tags : []
        if asks.contains("limits") { return left(limits, named: named) }
        // Where several are the same agent's, or you said its name, a sign
        // says the thread.
        let sessions = sessions.map { s in
            var s = s
            if sessions.filter({ $0.agent == s.agent }).count < 2, !mentioned(s) { s.name = nil }
            return s
        }
        let asked = sessions.filter { s in named.contains(s.agent) || mentioned(s) }
        let these = asked.isEmpty ? sessions : asked, anyNamed = !named.isEmpty || !asked.isEmpty
        if let (s, check) = check(of: these, said, at: now), asks.isDisjoint(with: ["count", "waiting", "doing", "stretch"]) {
            return Answer(sign: about(s, check.words))
        }
        // How many, or which, came out so: just that.
        if !these.isEmpty, let wanted = ["broke": "failed", "done": "done"].first(where: { asks.contains($0.key) })?.value {
            return came(out: wanted, these, count: asks.contains("count"), at: now)
        }
        if !anyNamed, asks.contains("you"), let focusedDesk {
            guard let target = sessions.first(where: { $0.desk == focusedDesk }) else {
                return Answer(sign: "desk unavailable")
            }
            return Answer(sign: sign([target], asks: asks, named: [], asked: true, at: now))
        }
        let waits = these.contains(where: \.needsYou)
        if !anyNamed, asks.contains("stretch"), let since = stretchSince, !waits {
            return Answer(sign: now - since < justStartedMs ? "just started" : "at it \(duration(now - since))")
        }
        // Asked who waits on you, and no request does: a question left at
        // a turn's end, or nobody. "What should I look at?" goes on to the news.
        if asks.contains("waiting"), !waits {
            if let s = these.first(where: \.askedYou) { return Answer(sign: fitted(s, " asked you")) }
            if !asks.contains("next") { return Answer(sign: "nobody right now") }
        }
        if !anyNamed, asks.contains("outcome") || asks.contains("next"), !waits, let (s, r) = newest(sessions, at: now) {
            return Answer(sign: about(s, r.words))
        }
        if !anyNamed, sessions.count > 1 || (asks.contains("count") && !sessions.isEmpty) {
            return Answer(sign: count(sessions), show: sessions.count > 1 ? .drawer : nil)
        }
        return Answer(sign: sign(these, asks: asks, named: named, asked: !asked.isEmpty, at: now))
    }

    /// The latest check you asked for by its name ("did the tests pass?")
    /// in `these`, and whose it is.
    private static func check(of these: [Agent], _ said: [String], at now: Int64) -> (Agent, Result)? {
        func same(_ word: String, _ topic: String) -> Bool { word == topic || word + "s" == topic || word == topic + "s" }
        return these.flatMap { s in s.checks.values.map { (s, $0) } }
            .filter { _, r in now - r.at < checkMs && r.topic.map { t in said.contains { same($0, t) } } == true }
            .max { $0.1.at < $1.1.at }
    }

    /// Those of `these` whose last result is `wanted` and still news: how
    /// many, or the latest.
    private static func came(out wanted: String, _ these: [Agent], count: Bool, at now: Int64) -> Answer {
        // One still at work isn't done, whatever its last check says.
        let these = wanted == "done" ? these.filter { $0.workingSince == nil } : these
        let results = these.filter { s in s.result.map { ($0.outcome == wanted || (wanted == "done" && $0.outcome == "passed")) && now - $0.at < recentMs } == true }
        let show: Moment.Screen? = results.count > 1 ? .drawer : nil
        guard let (latest, r) = newest(results, at: now) else { return Answer(sign: wanted == "done" ? "none done yet" : "nothing failed") }
        if count || results.count > 1 { return Answer(sign: "\(results.count) \(wanted)", show: show) }
        return Answer(sign: about(latest, r.words))
    }

    /// Who waits on you of `waiting`: the one, or how many.
    private static func needs(_ waiting: [Agent]) -> String? {
        waiting.isEmpty ? nil : waiting.count == 1 ? fitted(waiting[0], " needs you") : "\(waiting.count) need you"
    }

    /// Several sessions, counted: who needs you, else how many work and
    /// how many rest.
    static func count(_ sessions: [Agent]) -> String {
        if let needs = needs(sessions.filter(\.needsYou)) { return needs }
        let working = sessions.filter { $0.workingSince != nil }.count, resting = sessions.count - working
        if working == 0 { return "\(resting) resting" }
        let both = "\(working) working, \(resting) idle"
        return resting == 0 || both.count > Signs.maxLength ? "\(working) working" : both
    }

    /// The one fact about `these`, the sessions you asked about (`asked`)
    /// or every one, with what your words ask and `named` the agents in them.
    static func sign(_ these: [Agent], asks: Set<String>, named: [String], asked: Bool, at now: Int64) -> String {
        // An agent named that isn't here at all.
        if !asked, let missing = named.first { return "no \(missing) around" }
        if let needs = needs(these.filter(\.needsYou)) { return needs }

        let working = these.filter { $0.workingSince != nil }
        if working.count > 1 {
            // One agent named, several of its sessions at work.
            let theirs = named.count == 1 ? "\(working.count) \(named[0]) working" : ""
            return !theirs.isEmpty && theirs.count <= Signs.maxLength ? theirs : "\(working.count) working"
        }
        if let s = working.first, let since = s.workingSince {
            if asks.contains("doing"), let kind = s.asked, let what = doing[kind] { return about(s, what) }
            // How a check came out is no answer to how far it is.
            if asks.contains("outcome"), let r = s.result, r.topic != nil, r.at >= since { return about(s, r.words) }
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
        let full = "\(s.name ?? s.agent): \(fact)"
        if full.count <= Signs.maxLength { return full }
        return s.name == nil ? String(fact.prefix(Signs.maxLength)) : fitted(s, ": \(fact)", least: fact)
    }

    /// Whose it is with `rest` after it: a name too long is cut at a word
    /// of its own (`landing-page` as `landing`), else it's the agent's, or `least`.
    private static func fitted(_ s: Agent, _ rest: String, least: String? = nil) -> String {
        var short = s.name ?? ""
        while short.count + rest.count > Signs.maxLength, let cut = short.lastIndex(where: { !$0.isLetter && !$0.isNumber }) { short = String(short[..<cut]) }
        if !short.isEmpty, short.count + rest.count <= Signs.maxLength { return short + rest }
        return least.map { String($0.prefix(Signs.maxLength)) } ?? s.agent + rest
    }

    /// The newest result of `these`, if it's recent, and whose it is.
    static func newest(_ these: [Agent], at now: Int64) -> (Agent, Result)? {
        these.compactMap { s in s.result.map { (s, $0) } }.filter { now - $0.1.at < recentMs }.max { $0.1.at < $1.1.at }
    }

    /// The words in `said` that name one of `places`: a whole place where
    /// you said one, else a word of one's own.
    static func naming(_ said: String, _ places: [String], _ table: SaidWords = CharacterPack.active.saidWords) -> Set<String> {
        let words = tokens(said)
        let whole = places.reduce(into: Set<String>()) { names, place in names.formUnion(run(words, place).map { words[$0] } ?? []) }
        return whole.isEmpty ? places.reduce(into: []) { $0.formUnion(ownWords(words, $1, table)) } : whole
    }

    /// The words of `said` that `place` has and an ordinary sentence
    /// doesn't (`SaidWords.common`): "checkout" for `checkout-form`.
    private static func ownWords(_ said: [String], _ place: String, _ table: SaidWords) -> Set<String> {
        Set(said).intersection(tokens(place)).filter { $0.count >= shortestWord && !table.common.contains($0) }
    }

    /// `words` as lowercase runs of letters and digits.
    static func tokens(_ words: String) -> [String] {
        words.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// Whether `said`, what you said as `tokens`, names `place`: its own
    /// runs in a row (`my-app` in "is my app done"), or all of them run
    /// together as you might say them in one (`buddy-gotchi` in "is
    /// buddygotchi done", or the other way round).
    static func mentions(_ said: [String], _ place: String) -> Bool { run(said, place) != nil }

    private static func run(_ said: [String], _ place: String) -> Range<Int>? {
        let parts = tokens(place)
        let joined = parts.joined()
        guard joined.count >= shortestPlace, !parts.isEmpty else { return nil }
        for start in said.indices {
            if said[start...].starts(with: parts) { return start..<(start + parts.count) }
            var run = ""
            for (i, t) in said.enumerated().dropFirst(start) {
                run += t
                if run == joined { return start..<(i + 1) }
                if run.count >= joined.count { break }
            }
        }
        return nil
    }
}
