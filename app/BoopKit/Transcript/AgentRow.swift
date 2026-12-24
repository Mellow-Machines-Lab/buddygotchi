import AgentHooks
import Foundation
import MellowHarness

/// An agent's rows: `session_start`, `session_end`, `turn_start`,
/// `turn_end`, `tool_start`, `tool_wait`, `tool_end`, `subagent_start` and
/// `subagent_end`. Their fields are agent-hooks' `AgentEvent`, which is the
/// list to read, by the names `AgentEventJSON` gives two of them; and the
/// few Boop adds.
enum AgentRow {
    /// What Boop adds to an agent's row: its text's reading comes next, it
    /// answers for a session another shows, and, for an end the core found
    /// by itself, who says so and why.
    static let added: [String: @Sendable (JSONValue) -> Bool] = [
        PromptIntake.readingFollows: { $0.bool != nil },
        Core.elsewhere: { $0.bool != nil },
        "by": { $0.string != nil },
        "why": { $0.string != nil },
    ]

    static func check(_ e: Event) throws {
        guard e.agent != nil else { throw ShapeProblem("source: \(e.source) is no agent") }
        guard e.session != nil else { throw ShapeProblem("session: missing") }
        guard let read = AgentEvent(e) else { throw ShapeProblem("data: a field has the wrong type") }
        let known = AgentEventJSON.data(read)
        for (key, value) in e.data.sorted(by: { $0.key < $1.key }) where known[key] == nil && value != .null {
            if let fits = added[key] {
                guard fits(value) else { throw ShapeProblem("\(key): has the wrong type") }
                continue
            }
            // What a request asks for, in older transcripts.
            if key == "for", known["asking"] != nil { continue }
            throw ShapeProblem("\(key): no such field, or not one of its values" + Shapes.didYouMean(key, known.keys))
        }
    }
}

/// `signal`, `signal_start` and `signal_end`: something Boop noticed of
/// your day. Its fields are its three labels, its source and the facts its
/// source's entry lists (`Signal.catalog`), so a new source brings its own.
enum SignalRow {
    static func check(_ e: Event) throws {
        guard let report = Signal.Report(e) else { throw ShapeProblem("sort, about or weight: missing, or not one of its values") }
        // The dev line may send a name of its own, with no facts.
        if Signal.catalog[report.name] == nil, report.by == "dev", report.facts.isEmpty { return }
        guard Signal.catalog[report.name]?.entry.part(report.phase) != nil else {
            throw ShapeProblem("specific_type: no source reports \(report.name)" + Shapes.didYouMean(report.name, Signal.catalog.keys))
        }
        for key in report.facts.keys.sorted() where report.allowedFacts[key] == nil {
            throw ShapeProblem("\(key): \(report.name) has no such fact, or not of that kind")
        }
    }
}
