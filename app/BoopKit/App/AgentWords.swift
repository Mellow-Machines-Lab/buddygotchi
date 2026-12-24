import AgentHooks
import Foundation

// What the Mac says of an agent: the same words in the desk window's list,
// on the stack and in the menu bar.
extension SessionSummary {
    /// Which session it is, from launch to launch of its agent's app.
    public var key: String { thread.map { "\($0.agent):\($0.session)" } ?? "\(agent):\(project)/\(name ?? "")" }

    /// What it's called: its thread's name, or its project, or neither.
    public var title: String {
        if let name, !name.isEmpty { return name }
        return project.isEmpty || project == "unknown" ? "Untitled" : project
    }

    /// It waits on you, and you haven't put that off.
    public var needsYou: Bool { status == .waiting && !dismissed }

    /// A turn that ended this long ago still reads as done, not as resting.
    static let doneFor: TimeInterval = 3600

    /// Its last turn is a while ago, or there was none.
    public func isResting(at now: Date = Date()) -> Bool {
        status == .idle && !(finish.map { now.timeIntervalSince($0.at) < Self.doneFor } ?? false)
    }

    /// What it's at, in a few words: "Running the tests", "Done", "Resting",
    /// "Wants to run the tests".
    public func doing(at now: Date = Date()) -> String {
        switch status {
        case .waiting: return ask
        case .working: return (word ?? saying ?? "working").capitalisedFirst
        case .idle:
            guard !isResting(at: now), let finish else { return "Resting" }
            return switch finish.how {
            case .done: finish.said ?? "Done"
            case .failed: finish.said.map { "Stopped: \($0)" } ?? "Stopped"
            case .stopped: "You stopped it"
            case .limit: "Hit its limit"
            }
        }
    }

    /// What it asks of you: "Wants to run the tests".
    public var ask: String {
        switch asks {
        case .question?: "Has a question"
        case .plan?: "Has a plan to read"
        case .approve?, nil: wants.map { "Wants to \($0)" } ?? "Waiting for you"
        }
    }

    /// The same as a headline, which says who: "Checkout needs you".
    public var callsYou: String {
        switch asks {
        case .question?: "\(title) has a question"
        case .plan?: "\(title) has a plan"
        case .approve?, nil: "\(title) needs you"
        }
    }

    /// What goes under that headline: what the headline doesn't say yet,
    /// and where to go when Boop can't take you there.
    public var askLine: String {
        guard target != nil else { return "In \(place): \(ask.lowercasedFirst)" }
        return switch asks {
        case .question?: "Answer it over there"
        case .plan?: "Read it before it starts"
        case .approve?, nil: ask
        }
    }

    /// Where it runs: "boop-website, Claude Code".
    public var place: String {
        let app = Agent(rawValue: agent)?.displayName ?? agent
        return [title == project || project == "unknown" ? nil : project, workspace, app].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// Where a click takes you, if Boop can.
    public var target: ThreadLink.Target? { thread.flatMap(ThreadLink.target) }

    /// Its card's line: "Working for 12 minutes", "Needs you", "Resting for 2 hours".
    public func standing(at now: Date = Date()) -> String {
        if needsYou { return "Needs you" }
        let what = status == .working ? "Working" : status == .waiting ? "Waiting" : "Resting"
        guard let since else { return what }
        let seconds = now.timeIntervalSince(since)
        guard seconds >= 60 else { return status == .working ? "Just started" : what }
        let style = Duration.UnitsFormatStyle(allowedUnits: [.hours, .minutes], width: .wide, maximumUnitCount: 1)
        return "\(what) for \(Duration.seconds(seconds).formatted(style))"
    }

    /// Its finish as news: "Landing page is done", and nil when you
    /// stopped it yourself.
    public var news: String? {
        switch finish?.how {
        case .done?: "\(title) is done"
        case .failed?: "\(title) stopped"
        case .limit?: "\(title) hit its limit"
        case .stopped?, nil: nil
        }
    }

    /// The same with its name cut, for a place with little room: the menu bar.
    func short(_ most: Int = 20) -> SessionSummary {
        guard title.count > most else { return self }
        var s = self
        s.name = title.prefix(most - 1).trimmingCharacters(in: .whitespaces) + "\u{2026}"
        return s
    }

    /// How long it's been so: `now`, `12m`, `3h`, `2d`.
    public func since(at now: Date = Date()) -> String {
        guard let since else { return "" }
        let minutes = Int(max(0, now.timeIntervalSince(since)) / 60)
        if minutes < 1 { return "now" }
        if minutes < 60 { return "\(minutes)m" }
        return minutes < 24 * 60 ? "\(minutes / 60)h" : "\(minutes / (24 * 60))d"
    }

    /// Who comes first: who needs you, who works, who just finished, then
    /// the rest; each kind in the order the core gives it.
    public static func byNeed(_ sessions: [SessionSummary], finished: Set<String> = []) -> [SessionSummary] {
        func rank(_ s: SessionSummary) -> Int {
            switch s.status {
            case .waiting: s.dismissed ? 2 : 0
            case .working: 1
            case .idle: finished.contains(s.key) ? 2 : 3
            }
        }
        return sessions.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }
}

extension String {
    public var capitalisedFirst: String { prefix(1).uppercased() + dropFirst() }
    public var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
    /// A sentence as a label has it.
    public var withoutFullStop: String { hasSuffix(".") ? String(dropLast()) : self }
}

extension Narration {
    /// Its short words for a line that has little room, with no full stop.
    public var short: String { (fact ?? cause).withoutFullStop }
}

/// What the stack shows: up to six places, five Boops and "+N" when there
/// are more agents than that.
public struct StackPlaces: Equatable, Sendable {
    public static let most = 6
    public let shown: [SessionSummary]
    /// The ones folded under the last place.
    public let more: [SessionSummary]

    /// `finished` are the ones whose finish you haven't seen yet. With no
    /// agent awake, and none of those, there's nothing to show.
    public init(_ sessions: [SessionSummary], finished: Set<String> = []) {
        guard sessions.contains(where: { $0.status != .idle || finished.contains($0.key) }) else {
            (shown, more) = ([], [])
            return
        }
        let all = SessionSummary.byNeed(sessions, finished: finished)
        let room = all.count > Self.most ? Self.most - 1 : all.count
        (shown, more) = (Array(all.prefix(room)), Array(all.dropFirst(room)))
    }
}

/// What happened while Boop watched: agents that finished, a level
/// reached. Each shows for a few seconds; a finish also stays unseen until
/// you look at it. What was so when Boop started is no news.
public struct AgentNews: Equatable, Sendable {
    /// How long a piece of news shows.
    public static let showFor: TimeInterval = 6

    /// The sessions whose finish you haven't looked at, and when each came.
    private var finishes: [String: Date] = [:]
    private var grown: Date?
    /// The agents that work again after their limit, and since when.
    private var backs: [String: Date] = [:]
    private var limited: Set<String> = []
    private var known: [String: Date]?
    private var level: Int?

    public init() {}

    public var unseen: Set<String> { Set(finishes.keys) }

    /// The latest status.
    public mutating func take(_ sessions: [SessionSummary], level now: Int?, at time: Date = Date()) {
        let ended = Dictionary(sessions.compactMap { s in s.finish.map { (s.key, $0.at) } }, uniquingKeysWith: { a, _ in a })
        let here = Set(sessions.map(\.key))
        if let known {
            for s in sessions where s.news != nil && ended[s.key] != known[s.key] { finishes[s.key] = time }
        }
        // A finish out of sight for a while, behind a late request, is still
        // the same one when it's back.
        known = (known ?? [:]).filter { here.contains($0.key) }.merging(ended) { _, now in now }
        // Trying again isn't being back: a call that ran is.
        for s in sessions where limited.contains(s.key) && (s.status == .waiting || s.status == .working && (s.word ?? "thinking") != "thinking") {
            backs[s.agent] = time
            limited.remove(s.key)
        }
        limited.formUnion(sessions.filter { $0.finish?.how == .limit }.map(\.key))
        limited.formIntersection(here)
        // Another turn, a session gone: its finish is old news.
        finishes = finishes.filter { ended[$0.key] != nil }
        if let now, let level, now > level { grown = time }
        if let now { level = now }
    }

    /// You looked at it, or went there.
    public mutating func saw(_ key: String) { finishes[key] = nil }
    /// You looked at them all.
    public mutating func sawAll() { finishes = [:] }

    /// The finishes to show at `time`, the newest first.
    public func finished(in sessions: [SessionSummary], at time: Date = Date()) -> [SessionSummary] {
        sessions.filter { s in finishes[s.key].map { time.timeIntervalSince($0) < Self.showFor } == true }
            .sorted { finishes[$0.key]! > finishes[$1.key]! }
    }

    /// The level it reached a moment ago.
    public func grew(at time: Date = Date()) -> Int? {
        grown.flatMap { time.timeIntervalSince($0) < Self.showFor ? level : nil }
    }

    /// The agent that has its limit behind it, a moment ago.
    public func back(at time: Date = Date()) -> Agent? {
        backs.first { time.timeIntervalSince($0.value) < Self.showFor }.flatMap { Agent(rawValue: $0.key) }
    }

    /// When what shows now stops showing, for whoever draws it.
    public func changes(after time: Date = Date()) -> Date? {
        (Array(finishes.values) + backs.values + [grown].compactMap { $0 }).map { $0.addingTimeInterval(Self.showFor) }.filter { $0 > time }.min()
    }
}

/// The one thing the menu bar says now, beside Boop's face; nil for its
/// face alone.
public enum MenuBarPill: Equatable, Sendable {
    /// One or more agents need you, the one that has waited longest first.
    case needsYou([SessionSummary])
    case listening
    /// It has heard you, and makes up its mind.
    case thinking
    case done([SessionSummary])
    case grew(Int)
    /// An agent's limit is over.
    case back(Agent)
    /// The one agent at work, with a short to-do list: a dot for each step.
    case progress(SessionSummary, done: Int, of: Int)

    /// The longest to-do list that gets dots.
    static let mostDots = 6

    /// One at a time, who needs you first. With the stack on, the agents
    /// speak there and the menu bar keeps to its face.
    public static func now(_ sessions: [SessionSummary], news: AgentNews, listening: Bool, thinking: Bool = false, stack: Bool, at time: Date = Date()) -> MenuBarPill? {
        guard !stack else { return nil }
        let asking = sessions.filter(\.needsYou)
        if !asking.isEmpty { return .needsYou(asking) }
        if listening { return .listening }
        if thinking { return .thinking }
        let finished = news.finished(in: sessions, at: time)
        if !finished.isEmpty { return .done(finished) }
        if let level = news.grew(at: time) { return .grew(level) }
        if let agent = news.back(at: time) { return .back(agent) }
        let working = sessions.filter { $0.status == .working }
        if working.count == 1, let todo = working[0].todo, (2...mostDots).contains(todo.total) {
            return .progress(working[0], done: todo.done, of: todo.total)
        }
        return nil
    }

    public var words: String {
        switch self {
        case .needsYou(let s): s.count == 1 ? s[0].short().callsYou : "\(s.count) agents need you"
        case .listening: "Listening"
        case .thinking: "Thinking"
        case .back(let agent): "\(agent == .claude ? "Claude" : agent.displayName) is back"
        case .done(let s): s.count == 1 ? s[0].short().news ?? "" : "\(s.count) agents \(Self.good(s) ? "are done" : "stopped")"
        case .grew(let level): "Level \(level)"
        case .progress(let s, _, _): s.short().title
        }
    }

    /// How far its to-do list is, a dot a step.
    public var dots: [Bool] {
        if case .progress(_, let done, let of) = self { (0..<of).map { $0 < done } } else { [] }
    }

    private static func good(_ s: [SessionSummary]) -> Bool { s.allSatisfy { $0.finish?.how == .done } }

    /// The face the menu bar wears with it.
    public var face: MenuBarFace {
        switch self {
        case .needsYou: .curious
        case .listening, .progress: .open
        case .grew, .back: .glad
        case .thinking: .surprised
        case .done(let s):
            Self.good(s) ? .glad : s.contains { $0.finish?.how == .failed } ? .sad : .crossed
        }
    }
}

/// Boop's face in the menu bar: a flat dome in one colour with its eyes
/// cut out.
public enum MenuBarFace: String, CaseIterable, Sendable {
    /// Agents at work, or resting.
    case open
    /// No agents: an outline, with its eyes shut.
    case asleep
    /// Hushed: a line through it.
    case hushed
    case curious, glad, sad, surprised
    /// It can't go on: a limit reached, or Boop couldn't start.
    case crossed
}
