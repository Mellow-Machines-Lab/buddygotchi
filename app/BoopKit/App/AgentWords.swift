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
    public var needsYou: Bool { status == .waiting && !dismissed || wantsSignIn }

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
            case .signedOut: "Can’t get in"
            }
        }
    }

    /// What it asks of you: "Wants to run the tests".
    public var ask: String {
        if wantsSignIn { return "Its account needs a look" }
        return switch asks {
        case .question?: "Has a question"
        case .plan?: "Has a plan to read"
        case .approve?, nil: wants.map { "Wants to \($0)" } ?? "Waiting for you"
        }
    }

    /// The same as a headline, which says who: "Checkout needs you".
    public var callsYou: String {
        if wantsSignIn { return "\(Agent(rawValue: agent)?.shortName ?? agent) can’t get in" }
        return switch asks {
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
        if wantsSignIn { return "Can’t get in" }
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
        // One of them says so for all, as it needs you.
        case .stopped?, .signedOut?, nil: nil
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

    /// How soon it comes, 0 the first, as `byNeed` has it.
    func need(_ finished: Set<String>) -> Int {
        switch status {
        case .waiting: dismissed ? 2 : 0
        case .working: 1
        case .idle: needsYou ? 0 : finished.contains(key) ? 2 : 3
        }
    }

    /// Who comes first: who needs you, who works, who just finished, then
    /// the rest; each kind in the order the core gives it.
    public static func byNeed(_ sessions: [SessionSummary], finished: Set<String> = []) -> [SessionSummary] {
        return sessions.enumerated().sorted { ($0.element.need(finished), $0.offset) < ($1.element.need(finished), $1.offset) }.map(\.element)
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
/// are more agents than that. Who has a place goes by need; where it stands
/// never does: like tabs, a Boop keeps its place whatever its agent does.
/// One under "+N" that needs you, or works, comes in where one that rests
/// stood, and no other moves.
public struct StackPlaces: Equatable, Sendable {
    public static let most = 6
    /// An agent that has only just come to rest keeps its place this long,
    /// as a turn is often followed by the next, and its finish has to show.
    public static let restsFor: TimeInterval = 60
    public let shown: [SessionSummary]
    /// The ones folded under the last place, who needs you and who works first.
    public let more: [SessionSummary]
    /// The short name under each Boop, by its session's key.
    public let names: [String: String]
    /// When one that has just come to rest gives its place to one under
    /// "+N" that works, with no other news to say so.
    public let changesAt: Date?

    /// `finished` are the ones whose finish you haven't seen yet. With no
    /// agent awake, and none of those, there's nothing to show. `before` is
    /// what the stack showed last, whose places these keep; `held` is the
    /// one under the pointer, and `follows` the one Boop follows: both have a place.
    public init(_ sessions: [SessionSummary], finished: Set<String> = [], before: StackPlaces? = nil, held: String? = nil, follows: String? = nil, at now: Date = Date()) {
        guard sessions.contains(where: { $0.status != .idle || $0.needsYou || finished.contains($0.key) || $0.key == held }) else {
            (shown, more, names, changesAt) = ([], [], [:], nil)
            return
        }
        let keeps = Set([held, follows].compactMap { $0 })
        let row = Self.row(sessions, most: Self.most, finished: finished, before: (before?.shown ?? []).map(\.key), held: keeps, at: now)
        let placed = Set(row.map(\.key))
        (shown, names) = (row, StackNames.of(sessions))
        more = SessionSummary.byNeed(sessions, finished: finished).filter { !placed.contains($0.key) }
        changesAt = more.contains { $0.status == .working }
            ? row.filter { Self.justRested($0, at: now) && !keeps.contains($0.key) }.compactMap(\.since).min()?.addingTimeInterval(Self.restsFor) : nil
    }

    private static func justRested(_ s: SessionSummary, at now: Date) -> Bool {
        s.status == .idle && s.since.map { now.timeIntervalSince($0) < restsFor } == true
    }

    /// Who has a place where there are `most`, one of them "+N"'s when
    /// that's too few, in their order: the one rule of the stack and of the
    /// board's row (`Core.pipOrder`). `before` are the keys of those that had
    /// one, in theirs; `held` always have one.
    static func row(_ sessions: [SessionSummary], most: Int, finished: Set<String>, before: [String], held: Set<String>, at now: Date) -> [SessionSummary] {
        /// How much one with a place needs it: the least gives its up first.
        func holds(_ s: SessionSummary) -> Int {
            held.contains(s.key) ? -1 : justRested(s, at: now) ? min(1, s.need(finished)) : s.need(finished)
        }
        let byNeed = SessionSummary.byNeed(sessions, finished: finished)
        let room = byNeed.count > most ? most - 1 : byNeed.count
        var row = before.compactMap { was in sessions.first { $0.key == was } }
        /// Who gives up a place first: the one that needs it least, of
        /// those the one at rest longest, then the last.
        func least() -> Int? {
            row.indices.max { a, b in
                let (x, y) = (row[a], row[b]), (p, q) = (holds(x), holds(y))
                if p != q { return p < q }
                if x.status == .idle, y.status == .idle, x.since != y.since { return (x.since ?? .distantPast) > (y.since ?? .distantPast) }
                return a < b
            }
        }
        while row.count > room, let i = least() { row.remove(at: i) }
        func waiting() -> [SessionSummary] { byNeed.filter { s in !row.contains { $0.key == s.key } } }
        // The new ones after them, in the order Boop first saw them.
        let new = Set(waiting().prefix(room - row.count).map(\.key))
        row += sessions.enumerated().filter { new.contains($0.element.key) }
            .sorted { ($0.element.number ?? 0, $0.offset) < ($1.element.number ?? 0, $1.offset) }.map(\.element)
        while let next = waiting().first, let i = least(), next.need(finished) < holds(row[i]) { row[i] = next }
        // Those held have a place whatever they do.
        for its in waiting() where held.contains(its.key) { if let i = least() { row[i] = its } }
        return row
    }

    /// Those with a place that need you, the one that has waited longest first.
    public var asking: [SessionSummary] {
        shown.enumerated().filter(\.element.needsYou)
            .sorted { ($0.element.since ?? .distantFuture, $0.offset) < ($1.element.since ?? .distantFuture, $1.offset) }.map(\.element)
    }
}

/// What happened while Boop watched: agents that finished. Each shows for
/// a few seconds, and stays unseen until you look at it. What was so when Boop started is no news.
public struct AgentNews: Equatable, Sendable {
    /// How long a piece of news shows.
    public static let showFor: TimeInterval = 5
    /// And of a limit, which has two lines to read.
    public static let limitFor: TimeInterval = 8

    /// The sessions whose finish you haven't looked at, and when each came.
    private var finishes: [String: Date] = [:]
    private var known: [String: Date]?
    /// The limits told, each once (`LimitsSource.Standing.key`), and when.
    private var limits: [String: Date] = [:]

    public init() {}

    public var unseen: Set<String> { Set(finishes.keys) }

    /// The latest status.
    public mutating func take(_ sessions: [SessionSummary], at time: Date = Date()) {
        let ended = Dictionary(sessions.compactMap { s in s.finish.map { (s.key, $0.at) } }, uniquingKeysWith: { a, _ in a })
        let here = Set(sessions.map(\.key))
        if let known {
            for s in sessions where s.news != nil && ended[s.key] != known[s.key] { finishes[s.key] = time }
        }
        // A finish out of sight for a while, behind a late request, is still
        // the same one when it's back.
        known = (known ?? [:]).filter { here.contains($0.key) }.merging(ended) { _, now in now }
        // Another turn, a session gone: its finish is old news.
        finishes = finishes.filter { ended[$0.key] != nil }
    }

    /// How the agents stand with their limits. An agent that hit its limit
    /// says so itself, by its finish.
    public mutating func take(limits now: [LimitsSource.Standing], at time: Date = Date()) {
        for l in now where Self.isNews(l) && limits[l.key] == nil { limits[l.key] = time }
    }

    static func isNews(_ l: LimitsSource.Standing) -> Bool { l.stage == .low || l.stage == .fast }

    /// The limit to tell of at `time`, the one with least left.
    public func limit(in now: [LimitsSource.Standing], at time: Date = Date()) -> LimitsSource.Standing? {
        now.filter { l in Self.isNews(l) && limits[l.key].map { time.timeIntervalSince($0) < Self.limitFor } == true }.min { $0.left < $1.left }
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

    /// The ones that stopped before they were done, until you look.
    public func stopped(in sessions: [SessionSummary]) -> [SessionSummary] {
        sessions.filter { finishes[$0.key] != nil && $0.finish?.how != .done }
    }

    /// When what shows now stops showing, for whoever draws it.
    public func changes(after time: Date = Date()) -> Date? {
        (finishes.values.map { $0.addingTimeInterval(Self.showFor) } + limits.values.map { $0.addingTimeInterval(Self.limitFor) }).filter { $0 > time }.min()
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
    /// An agent is low on its limit, or will be: said once.
    case limit(LimitsSource.Standing)
    /// The one agent at work, with a short to-do list: a dot for each step.
    case progress(SessionSummary, done: Int, of: Int)

    /// The longest to-do list that gets dots.
    static let mostDots = 6

    /// One at a time, who needs you first. With the stack on, the agents
    /// speak there and the menu bar keeps to its face.
    public static func now(_ sessions: [SessionSummary], news: AgentNews, listening: Bool, thinking: Bool = false, limits: [LimitsSource.Standing] = [], stack: Bool, at time: Date = Date()) -> MenuBarPill? {
        guard !stack else { return nil }
        let asking = sessions.filter(\.needsYou)
        if !asking.isEmpty { return .needsYou(asking) }
        if listening { return .listening }
        if thinking { return .thinking }
        // A finish goes on its own; a stop stays until you look.
        let finished = news.finished(in: sessions, at: time), ended = finished.isEmpty ? news.stopped(in: sessions) : finished
        if !ended.isEmpty { return .done(ended) }
        if let limit = news.limit(in: limits, at: time) { return .limit(limit) }
        let working = sessions.filter { $0.status == .working }
        if working.count == 1, let todo = working[0].todo, (2...mostDots).contains(todo.total) {
            return .progress(working[0], done: todo.done, of: todo.total)
        }
        return nil
    }

    public var words: String {
        switch self {
        case .needsYou(let s): s.count == 1 ? s[0].short().callsYou : "\(s.count) need you"
        // Its bars say it.
        case .listening: ""
        case .thinking: "Thinking"
        case .done(let s): s.count == 1 ? s[0].short().news ?? "" : "\(s.count) agents \(Self.good(s) ? "are done" : "stopped")"
        case .limit(let l): l.title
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
        case .thinking, .limit: .surprised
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
