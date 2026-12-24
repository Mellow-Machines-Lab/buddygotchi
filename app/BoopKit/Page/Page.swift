import Foundation
import MellowHarness

/// One page of context, made once for an event (`PageBuilder`). Whoever
/// decides or writes about that event reads this and nothing else: a model
/// reads it as text (`text(for:)`), by the pack's template for that reader,
/// and the rules read its numbers.
public struct Page: Sendable {
    /// Who a page is written for. Each has its template in the pack's
    /// `steering/`, `decision/page-template.md`.
    public enum Reader: String, CaseIterable, Sendable {
        case decision, writer

        var file: String { rawValue + "/page-template" }
        var hidden: [String: String] {
            self == .writer ? [:] : Dictionary(uniqueKeysWithValues: PageFields.writerOnly.map { ($0, "for the writer only") })
        }
    }

    /// The pack's templates, checked as they're read.
    public struct Templates: Sendable {
        var all: [Reader: PageTemplate<PageFields>] = [:]

        public init(_ steering: Steering) throws {
            for reader in Reader.allCases {
                guard let text = steering.files[reader.file] else { throw ShapeProblem("\(reader.file).md is missing") }
                all[reader] = try PageTemplate(text, name: "\(reader.file).md", hidden: reader.hidden)
            }
        }
    }

    /// The page in words.
    public internal(set) var fields = PageFields()
    var templates: Templates?

    // MARK: In numbers

    let event: Event
    /// The time it was made at, on the transcript's clock.
    let now: Int64
    /// The event's line's facts, and what the rules read in it.
    let facts: [String: JSONValue]
    let read: RulesBrain.Read
    /// The lasting mood as the event came, and an upset's strength.
    let mood: String, level: Int
    let temperament: Temperament?
    /// How things stand, and what Boop feels after the event, before any
    /// mood on the screen leans on it; nil with no feelings brain.
    let standing: Feelings.Standing?
    let feelings: Feelings.State?
    /// What Boop said lately, and whether it asked you for something.
    let said: [Feelings.Speaking.Said]
    let askedLately: Bool, offeredLately: Bool

    /// The page as text for `reader`: its template, filled in. Empty with
    /// no templates.
    public func text(for reader: Reader) -> String { templates?.all[reader]?.fill(fields) ?? "" }
}
