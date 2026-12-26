import Foundation
import MellowHarness

/// The transcript's events in named groups. A page template says which its
/// rows are made of: `{recent.rows: prompts, finishes}`. Nothing else
/// leaves a row out: the transcript keeps every event, and whatever isn't
/// a page reads them all. An event's group goes by the event alone, never
/// by what came after it: a conversation can't unread a row.
public enum EventGroup: String, CaseIterable, Sendable {
    /// What you asked an agent.
    case prompts
    /// A turn's end, and how a push went.
    case finishes
    /// A check that failed or passed after failing, and calls that keep failing.
    case failures
    /// An agent needing you, and no longer.
    case waits
    /// What you did to Boop by hand, and how its invites ended.
    case touch
    /// What you said to Boop, and what it understood.
    case talk
    /// What Boop did and said, its growth, and what reached it from the world.
    case boop
    /// Your day: you leaving and coming back, a call, mail, the weather, your work kept up.
    case day
    /// Each kind of app in front. Work kept up is `day`'s.
    case apps
    /// Every build and test run, and a push setting off.
    case checks
    /// A turn's start.
    case starts
    /// Boop looking in by itself: an agent still working, or nothing going on.
    case checkins
    /// What has no row: only the log's.
    case unlisted

    /// The group of `e`. Every kind is named, so a new one has to choose.
    init(_ e: Event) {
        self = switch e.type {
        case .prompt: .prompts
        case .turn: e.phase == .start ? .starts : .finishes
        case .lastMessage: .finishes
        case .tool: .failures
        case .act: e.specificType == "push" && e.phase == .end ? .finishes : .checks
        case .needsYou: .waits
        case .poke, .gesture, .press, .invite: .touch
        case .said, .heard: .talk
        case .growth, .world: .boop
        case .presence, .lock: .day
        case .signal: e.specificType == "app" ? .apps : .day
        case .checkIn: .checkins
        case .session, .subagent, .listen, .dream, .memory, .link, .card, .noted: .unlisted
        // The harness's own: what Boop did, and its passes.
        case nil: e.kind == Event.did ? .boop : .unlisted
        }
    }

    /// The fields whose rows a template chooses.
    static let fields = ["recent.rows", "recent.rows_with_boops_words"]

    /// The template `text` with each choice taken out of its field, and the
    /// groups chosen. An unknown group, or rows with none chosen, is an
    /// error that says so.
    static func chosen(in text: String, name: String) throws -> (text: String, groups: Set<EventGroup>) {
        var text = text, groups = Set<EventGroup>()
        for field in fields {
            if text.contains("{\(field)}") { throw ShapeProblem("\(name): {\(field)} names no groups, as in {\(field): prompts, finishes}") }
            while let open = text.range(of: "{\(field):") {
                guard let close = text[open.upperBound...].firstIndex(of: "}") else { throw ShapeProblem("\(name): {\(field): is left open") }
                for word in text[open.upperBound..<close].split(separator: ",", omittingEmptySubsequences: false) {
                    let word = word.trimmingCharacters(in: .whitespaces)
                    guard let group = EventGroup(rawValue: word), group != .unlisted else {
                        let known = allCases.filter { $0 != .unlisted }.map(\.rawValue)
                        throw ShapeProblem("\(name), in {\(field)}: \"\(word)\" is no group" + Shapes.didYouMean(word, known))
                    }
                    groups.insert(group)
                }
                text.replaceSubrange(open.lowerBound...close, with: "{\(field)}")
            }
        }
        return (text, groups)
    }
}
