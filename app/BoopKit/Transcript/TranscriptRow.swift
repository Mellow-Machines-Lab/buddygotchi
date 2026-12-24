import Foundation
import MellowHarness

/// One kind of row in the transcript, as a strict shape: the fields its
/// `data` may hold, each with its type, and a made-up `example`. A row is
/// made from its shape (`Event(row:)`), so a misspelled field doesn't
/// compile; and one read back, from a file or an older app, is checked
/// against it (`TranscriptRows.problem`).
///
/// To add a kind: its case in `Event.Kind`, its struct here in
/// `Transcript/`, and its line in `TranscriptRows.shapes`.
public protocol TranscriptRow: CheckedShape {
    /// What it is within its kind, in the transcript's own words.
    associatedtype Specific: RawRepresentable & Codable & Sendable where Specific.RawValue == String
    var specificType: Specific { get }
}

extension Event {
    /// The event a row is: `type` and `phase` are its kind.
    public init(at: Int64, source: Source, type: Kind, phase: Phase? = nil, row: some TranscriptRow) {
        self.init(at: at, source: source.rawValue, kind: Event.kind(type, phase), data: row.fields)
    }
}

/// A word of its own that any text may be: an agent hook's name.
public struct AnyWord: RawRepresentable, Codable, Sendable, Equatable, ExpressibleByStringLiteral {
    public var rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { rawValue = value }
}

/// Every kind of row, by its name in the transcript, and the check it must
/// pass.
public enum TranscriptRows {
    /// The shape of each kind Boop writes itself. The agents' own kinds are
    /// `AgentRow`'s, a signal's facts are its catalog entry's, and what your
    /// words were read as is `Reading`'s.
    static let shapes: [String: any CheckedShape.Type] = [
        "poke": PokeRow.self, "press": PressRow.self, "invite": InviteRow.self,
        "gesture": GestureRow.self, "gesture_end": GestureRow.self,
        "link": LinkRow.self, "link_start": LinkRow.self, "link_end": LinkRow.self,
        "talk": SaidRow.self,
        "presence_start": AwayRow.self, "presence_end": BackRow.self,
        "lock_start": LockRow.self, "lock_end": UnlockRow.self,
        "heartbeat": CheckInRow.self,
        "needs_you_start": NeedsYouRow.self, "needs_you_end": NeedsYouOverRow.self,
        "listen_start": ListenRow.self, "listen_wait": ListenRow.self, "listen_end": ListenRow.self,
        "act_start": ActRow.self, "act_end": ActRow.self,
        "growth": GrowthRow.self, "dream": DreamRow.self, "memory": MemoryRow.self,
        "heard": HeardRow.self, "noted": NotedRow.self,
        "card_start": CardRow.self, "card_end": CardRow.self,
        "did": DidRow.self, "ended": EndedRow.self, "pass": PassRow.self,
    ]

    /// What's wrong with the row `e`, in words that name it and the field,
    /// or nil for one that fits its shape.
    public static func problem(_ e: Event) -> String? { Shapes.problem { try check(e) }.map { "\(e.kind).\($0)" } }

    /// Checks a row just written.
    static func report(_ e: Event, note: (String) -> Void) {
        Shapes.report(problem(e), in: "transcript: a row", note: note)
    }

    /// Checks the rows a launch read back, and notes how many don't fit. A
    /// day's take a while, so nothing waits for it.
    static func checkSaved(_ rows: [Event], note: @escaping @Sendable (String) -> Void) {
        DispatchQueue.global(qos: .utility).async {
            let misfits = rows.compactMap(problem)
            if let first = misfits.first { note("transcript: \(misfits.count) of \(rows.count) saved rows don't fit their shape: \(first)") }
        }
    }

    static func check(_ e: Event) throws {
        if let shape = shapes[e.kind] { return try read(shape, e.data) }
        switch e.type {
        case .session?, .turn?, .tool?, .subagent?: try AgentRow.check(e)
        case .prompt?: try readingRow(PromptReading.self, e)
        case .lastMessage?: try readingRow(MessageReading.self, e)
        case .signal?: try SignalRow.check(e)
        case .world?: try read(e.specificType == World.leagueKind ? LeagueRow.self : WorldRow.self, e.data)
        default: throw ShapeProblem("kind: no such kind" + Shapes.didYouMean(e.kind, shapes.keys))
        }
    }

    /// `data`'s nulls say the field isn't there, as they always did.
    private static func read(_ shape: any CheckedShape.Type, _ data: [String: JSONValue]) throws {
        _ = try shape.read(data.filter { $0.value != .null })
    }

    /// Your prompt's reading or the agent's last message's: its facts are
    /// the reading's own (`Reading.facts`), and the session's.
    private static func readingRow<Of>(_: Reading<Of>.Type, _ e: Event) throws {
        let facts = e.data.filter { !Event.metaKeys.contains($0.key) }
        guard let reading = Reading<Of>(facts: facts) else { throw ShapeProblem("length: missing, or not one of its values") }
        for key in facts.keys.sorted() where reading.facts[key] != facts[key] {
            throw ShapeProblem("\(key): no such field, or not one of its values")
        }
    }
}
