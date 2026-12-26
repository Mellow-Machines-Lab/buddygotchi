import Foundation

/// What a `status` reply holds up: the one fact about the agents that
/// answers what you said, from what the core and the transcript know,
/// never from the brain. Something waiting on you first, then the work
/// going on and how far it is, then how the last of it came out, else
/// nothing going on. Say an agent's name, a thread's place or a word of
/// its own ("is codex done?", "how's the checkout going?" of
/// `checkout-form`) and only those sessions count, of several that share
/// it the ones with the most of your words ("the checkout form"). Name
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
        /// What Boop calls it everywhere (`Session.called`), which a sign says
        /// with several open.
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
    /// A result this recent is still news once the work is over; one that came
    /// while you were gone, this long from your return (`Away`).
    public static let recentMs: Int64 = 10 * 60_000
    /// When you last left the Mac, and came back.
    public struct Away: Equatable, Sendable {
        public var left: Int64, back: Int64

        public init(left: Int64, back: Int64) { (self.left, self.back) = (left, back) }

        func covers(_ at: Int64) -> Bool { left <= at && at <= back }
    }
    static func isNews(_ r: Result, at now: Int64, away: Away?, for ms: Int64 = recentMs) -> Bool {
        now - (away?.covers(r.at) == true ? away!.back : r.at) < ms
    }
    /// The longest answer, in columns: a row of the low sign's, which any
    /// over `Signs.maxLength` is held on.
    static let maxLength = Asides.rowLength
    /// A check asked for by name is news for longer, and so is what came out
    /// when you ask just that ("did it work?", "which ones finished?"): the
    /// list and the Mac window say "done" as long.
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
    /// `maxLength` characters, naming the thread when it fits; with
    /// nothing named and several sessions, their count and the drawer.
    public static func answer(_ sessions: [Agent], words: String, at now: Int64, stretchSince: Int64? = nil,
                              focusedDesk: Int? = nil, away: Away? = nil, limits: [LimitsSource.Standing] = [],
                              table: SaidWords = CharacterPack.active.saidWords) -> Answer {
        let said = tokens(words), named = agents.filter { said.contains($0) }
        // Of several you may mean, those that share the most of your words;
        // a whole name breaks a tie.
        let matches = sessions.map { matched(said, $0.places, table) }.filter { $0.words > 0 }
        let best = matches.max { ($0.words, $0.whole) < ($1.words, $1.whole) }
        func mentioned(_ s: Agent) -> Bool { best.map { $0 == matched(said, s.places, table) } == true }
        let read = table.read(words, names: naming(words, sessions.flatMap(\.places), table))
        let asks = read.reply == "status" ? read.tags : []
        if asks.contains("limits") { return left(limits, named: named) }
        // With several open, a sign says the thread, but where you said the
        // agent and it's the only one.
        let sessions = sessions.map { s in
            var s = s
            let alone = sessions.count < 2 || (named.contains(s.agent) && sessions.filter { $0.agent == s.agent }.count < 2)
            if alone, !mentioned(s) { s.name = nil }
            return s
        }
        let names = sessions.compactMap(\.name)
        let asked = sessions.filter { s in named.contains(s.agent) || mentioned(s) }
        let these = asked.isEmpty ? sessions : asked, anyNamed = !named.isEmpty || !asked.isEmpty
        if let (s, check) = check(of: these, said, at: now), asks.isDisjoint(with: ["count", "waiting", "doing", "stretch"]) {
            return Answer(sign: about(s, check.words, among: names))
        }
        // How many, or which, came out so: just that.
        if !these.isEmpty, let wanted = ["broke": "failed", "done": "done"].first(where: { asks.contains($0.key) })?.value {
            return came(out: wanted, these, among: names, count: asks.contains("count"), at: now, away: away)
        }
        if !anyNamed, asks.contains("you"), let focusedDesk {
            guard let target = sessions.first(where: { $0.desk == focusedDesk }) else {
                return Answer(sign: "desk unavailable")
            }
            return Answer(sign: sign([target], among: names, asks: asks, named: [], asked: true, at: now, away: away))
        }
        let waits = these.contains(where: \.needsYou)
        if !anyNamed, asks.contains("stretch"), let since = stretchSince, !waits {
            return Answer(sign: now - since < justStartedMs ? "just started" : "at it \(duration(now - since))")
        }
        // Asked who waits on you, and no request does: a question left at
        // a turn's end, or nobody. "What should I look at?" goes on to the news.
        if asks.contains("waiting"), !waits {
            let asked = these.filter(\.askedYou)
            if let sign = who(asked, "asked you", "asked you", among: names) { return Answer(sign: sign, show: asked.count > 2 ? .drawer : nil) }
            if !asks.contains("next") { return Answer(sign: "nobody right now") }
        }
        if !anyNamed, asks.contains("outcome") || asks.contains("next"), !waits, let (s, r) = newest(sessions, at: now, away: away, for: asks.contains("outcome") ? checkMs : recentMs) {
            // Several came while you were gone: the list has the rest.
            let missed = sessions.filter { $0.result.map { away?.covers($0.at) == true && isNews($0, at: now, away: away) } == true }
            return Answer(sign: about(s, r.words, among: names), show: missed.count > 1 ? .drawer : nil)
        }
        if !anyNamed, sessions.count > 1 || (asks.contains("count") && !sessions.isEmpty) {
            return Answer(sign: count(sessions, among: names), show: sessions.count > 1 ? .drawer : nil)
        }
        return Answer(sign: sign(these, among: names, asks: asks, named: named, asked: !asked.isEmpty, at: now, away: away))
    }

    /// The latest check you asked for by its name ("did the tests pass?")
    /// in `these`, and whose it is.
    private static func check(of these: [Agent], _ said: [String], at now: Int64) -> (Agent, Result)? {
        func same(_ word: String, _ topic: String) -> Bool { word == topic || word + "s" == topic || word == topic + "s" }
        // In steps: as one expression, CI's older compiler gives up on it.
        func asked(_ r: Result) -> Bool {
            guard now - r.at < checkMs, let topic = r.topic else { return false }
            return said.contains { same($0, topic) }
        }
        let checks: [(Agent, Result)] = these.flatMap { s in s.checks.values.filter(asked).map { (s, $0) } }
        return checks.max { $0.1.at < $1.1.at }
    }

    /// Those of `these` whose last result is `wanted` and still news: how
    /// many, or the latest; with none, the last that came out so.
    private static func came(out wanted: String, _ these: [Agent], among names: [String], count: Bool, at now: Int64, away: Away?) -> Answer {
        // One still at work isn't done, whatever its last check says.
        let these = wanted == "done" ? these.filter { $0.workingSince == nil } : these
        let all = these.filter { s in s.result.map { $0.outcome == wanted || (wanted == "done" && $0.outcome == "passed") } == true }
        let results = all.filter { isNews($0.result!, at: now, away: away, for: checkMs) }
        let show: Moment.Screen? = results.count > 1 ? .drawer : nil
        guard let (latest, r) = newest(results, at: now, away: away, for: checkMs) else {
            // Asked what failed, one cut off is worth a word too.
            let last = all + (wanted == "failed" ? these.filter { $0.result?.outcome == "stopped" } : [])
            if !count, let s = last.filter({ $0.workingSince == nil }).max(by: { $0.result!.at < $1.result!.at }) {
                return Answer(sign: about(s, s.result!.words, among: names))
            }
            return Answer(sign: wanted == "done" ? "none done yet" : "nothing failed")
        }
        if count || results.count > 1 {
            // Asked which, two or three go by name.
            let which = count || results.count > 3 ? nil : listed(results, "\(wanted): ", among: names)
            return Answer(sign: which ?? "\(results.count) \(wanted)", show: show)
        }
        return Answer(sign: about(latest, r.words, among: names))
    }

    /// Who of `some` does something: the one ("needs you"), two by name, or
    /// how many ("need you").
    private static func who(_ some: [Agent], _ does: String, _ `do`: String, among names: [String]) -> String? {
        guard let first = some.first else { return nil }
        if some.count == 1 { return fitted(first, " " + does, among: names) }
        let both = some.compactMap(\.name), rest = " " + `do`
        guard some.count == 2, both.count == 2, both[0] != both[1] else { return "\(some.count)\(rest)" }
        // In the low sign's two rows, whose room is in bytes: a "…" is three.
        let bytes = (Asides.maxLength - rest.count - " and ".count) / 2
        return both.map { Core.shortName($0, among: names, columns: bytes - 2, max: bytes) }.joined(separator: " and ") + rest
    }
    /// `lead` and the names of `some`, cut to fit the low sign's two rows;
    /// nil where two read alike or they don't fit.
    private static func listed(_ some: [Agent], _ lead: String, among names: [String]) -> String? {
        let bytes = (Asides.maxLength - lead.count - 2 * (some.count - 1)) / some.count
        let cut = some.compactMap(\.name).map { Core.shortName($0, among: names, columns: bytes - 2, max: bytes) }
        let sign = lead + cut.joined(separator: ", ")
        return Set(cut).count == some.count && Asides.fits(sign) ? sign : nil
    }
    private static func needs(_ waiting: [Agent], among names: [String]) -> String? { who(waiting, "needs you", "need you", among: names) }

    /// Several sessions, counted: who needs you, else how many work and
    /// how many rest.
    static func count(_ sessions: [Agent], among names: [String]) -> String {
        if let needs = needs(sessions.filter(\.needsYou), among: names) { return needs }
        let working = sessions.filter { $0.workingSince != nil }.count, resting = sessions.count - working
        if working == 0 { return "\(resting) resting" }
        let both = "\(working) working, \(resting) idle"
        return resting == 0 || both.count > maxLength ? "\(working) working" : both
    }

    /// The one fact about `these`, the sessions you asked about (`asked`)
    /// or every one, with what your words ask and `named` the agents in them.
    static func sign(_ these: [Agent], among names: [String], asks: Set<String>, named: [String], asked: Bool, at now: Int64, away: Away?) -> String {
        // An agent named that isn't here at all.
        if !asked, let missing = named.first { return "no \(missing) around" }
        if let needs = needs(these.filter(\.needsYou), among: names) { return needs }
        func about(_ s: Agent, _ fact: String) -> String { Self.about(s, fact, among: names) }

        let working = these.filter { $0.workingSince != nil }
        if working.count > 1 {
            // One agent named, several of its sessions at work.
            let theirs = named.count == 1 ? "\(working.count) \(named[0]) working" : ""
            return !theirs.isEmpty && theirs.count <= maxLength ? theirs : "\(working.count) working"
        }
        if let s = working.first, let since = s.workingSince {
            if asks.contains("doing"), let kind = s.asked, let what = doing[kind] { return about(s, what) }
            // How a check came out is no answer to how far it is.
            if asks.contains("outcome"), let r = s.result, r.topic != nil, r.at >= since { return about(s, r.words) }
            if let todo = s.todo { return about(s, "\(todo.text) done") }
            let minutes = (now - since) / 60_000
            return about(s, minutes < 1 ? "just started" : "\(minutes) min in")
        }

        if let (s, r) = newest(these, at: now, away: away, for: asks.contains("outcome") ? checkMs : recentMs) { return about(s, r.words) }
        if asked, Set(these.map(\.agent)).count == 1 { return about(these[0], "resting") }
        return "all quiet"
    }

    /// `fact` with whose it is, when both fit a sign.
    static func about(_ s: Agent, _ fact: String, among names: [String]) -> String {
        fitted(s, ": \(fact)", among: names, least: fact)
    }

    /// Whose it is with `rest` after it: a name too long is cut as the row
    /// cuts it, apart from the others' (`Core.shortName`), where there is
    /// room for a word of it, else it's `least`, or the agent's.
    private static func fitted(_ s: Agent, _ rest: String, among names: [String], least: String? = nil) -> String {
        let name = s.name ?? s.agent, room = maxLength - rest.count
        if name.count <= room || room >= shortestName { return Core.shortName(name, among: names, columns: room) + rest }
        return least.map { String($0.prefix(maxLength)) } ?? s.agent + rest
    }
    /// The fewest columns a name is cut to.
    static let shortestName = 8

    /// The newest result of `these`, if it's news, and whose it is.
    static func newest(_ these: [Agent], at now: Int64, away: Away?, for ms: Int64 = recentMs) -> (Agent, Result)? {
        these.compactMap { s in s.result.map { (s, $0) } }.filter { isNews($0.1, at: now, away: away, for: ms) }.max { $0.1.at < $1.1.at }
    }

    /// The words in `said` that name one of `places`: a whole place where
    /// you said one, else a word of one's own.
    static func naming(_ said: String, _ places: [String], _ table: SaidWords = CharacterPack.active.saidWords) -> Set<String> {
        let words = tokens(said)
        let whole = places.reduce(into: Set<String>()) { names, place in names.formUnion(run(words, place).map { words[$0] } ?? []) }
        return whole.isEmpty ? places.reduce(into: []) { $0.formUnion(ownWords(words, $1, table)) } : whole
    }

    /// How well `said` names a session by its `places`: how many of your
    /// words they have, and whether one is a whole name (0 or 1). None
    /// unless one is, or has a word of its own; then an ordinary word counts
    /// too, as "tests" tells `pricing-tests` from `pricing-copy`.
    private static func matched(_ said: [String], _ places: [String], _ table: SaidWords) -> (words: Int, whole: Int) {
        var words: Set<String> = [], whole = 0
        for place in places {
            let run = run(said, place)
            guard run != nil || !ownWords(said, place, table).isEmpty else { continue }
            if let run { (words, whole) = (words.union(said[run]), 1) }
            words.formUnion(Set(said).intersection(tokens(place)).filter { $0.count >= shortestPlace && !table.grammar.contains($0) })
        }
        return (words.count, whole)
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
