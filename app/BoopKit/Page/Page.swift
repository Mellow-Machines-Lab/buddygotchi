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
        /// Why this reader may not have the field `path`, or nil when it may.
        func hides(_ path: String) -> String? { self == .writer || PageFields.forDecision.contains(path) ? nil : "for the writer only" }
    }

    /// The pack's templates, checked as they're read.
    public struct Templates: Sendable {
        var all: [Reader: PageTemplate<PageFields>] = [:]
        /// The groups of events each reader's rows are made of.
        var groups: [Reader: Set<EventGroup>] = [:]

        public init(_ steering: Steering) throws {
            for reader in Reader.allCases {
                guard let text = steering.files[reader.file] else { throw ShapeProblem("\(reader.file).md is missing") }
                let (page, chosen) = try EventGroup.chosen(in: text, name: "\(reader.file).md")
                groups[reader] = chosen
                all[reader] = try PageTemplate(page, name: "\(reader.file).md", hides: reader.hides)
            }
        }
    }

    /// The page in words.
    public internal(set) var fields = PageFields()
    var templates: Templates?

    /// The writer's rows of the day, oldest first, each with where in the
    /// transcript it was settled, and how far into it this page goes.
    struct Row: Sendable { var seq: Int, text: String }
    var rows: [Row] = [], end = 0

    // MARK: In numbers

    let event: Event
    /// The time it was made at, on the transcript's clock.
    let now: Int64
    /// The event's line's facts, and what the rules read in it.
    let facts: [String: JSONValue]
    let read: RulesDecision.Read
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

    /// How much of the day a conversation has read: the last row it got,
    /// and the lasting parts as it got them.
    struct Read { var row = 0, parts: [Int: String] = [:] }

    /// The most rows one page carries: the newest.
    static let rowsMost = 40

    /// The page for a reader that keeps what it `read` before: only the
    /// rows since, and a part that lasts (`PageFields.lasting`) only when
    /// it's new or has changed. Takes this page as read.
    func text(for reader: Reader, after read: inout Read) -> String {
        guard let template = templates?.all[reader] else { return "" }
        var fields = fields
        fields.show(rows.filter { $0.seq > read.row }, around: event.seq)
        read.row = max(read.row, end)
        return template.filled(fields).filter { part in
            guard !part.fields.isEmpty, part.fields.allSatisfy(PageFields.lasting.contains) else { return true }
            defer { read.parts[part.place] = part.text }
            return read.parts[part.place] != part.text
        }.map(\.text).joined(separator: "\n\n")
    }
}
