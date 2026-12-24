import MellowHarness
import XCTest
@testable import BoopKit

/// The transcript's rows and their strict shapes (`TranscriptRow`). That
/// every row the app writes fits its own is checked on every test
/// (`RowMisfits`).
final class TranscriptRowsTests: XCTestCase {
    /// Each shape's made-up example, with every field filled in, is a row
    /// that fits, comes back as it was, and says no more than its fields.
    func testEveryExampleFitsAndComesBack() throws {
        for (kind, shape) in TranscriptRows.shapes.sorted(by: { $0.key < $1.key }) {
            let fields = shape.example.fields
            XCTAssertFalse(fields.isEmpty, kind)
            XCTAssertNil(TranscriptRows.problem(Event(at: 1, source: "self", kind: kind, data: fields)), kind)
            let back = try shape.read(fields).fields
            XCTAssertEqual(back, fields, kind)
            for child in Mirror(reflecting: shape.example).children where Mirror(reflecting: child.value).displayStyle == .optional {
                XCTAssertFalse(Mirror(reflecting: child.value).children.isEmpty, "\(kind)'s example leaves out \(child.label ?? "")")
            }
        }
    }

    /// Every kind Boop's events have is one the check knows.
    func testEveryKindHasAShape() {
        for type in Event.Kind.allCases {
            let kinds = [type.rawValue] + ["start", "wait", "end"].map { "\(type.rawValue)_\($0)" }
            XCTAssertTrue(kinds.contains { kind in
                TranscriptRows.problem(Event(at: 1, source: "claude", kind: kind))?.contains("no such kind") != true
            }, "\(type.rawValue) has no shape")
        }
    }

    /// A row that doesn't fit is refused, in words that name what's wrong.
    func testABadRowIsRefusedInPlainWords() {
        func problem(_ kind: String, _ data: [String: JSONValue], source: String = "device") -> String? {
            TranscriptRows.problem(Event(at: 1, source: source, kind: kind, data: data))
        }
        XCTAssertEqual(problem("poke", ["specific_type": "input", "asked": true]), nil)
        XCTAssertEqual(problem("poke", ["specific_type": "input", "aslep": true]), "poke.aslep: no such field. Did you mean asleep?")
        XCTAssertEqual(problem("poke", ["specific_type": "input", "asleep": "yes"]), "poke.asleep: must be yes or no")
        XCTAssertEqual(problem("press", ["specific_type": "knob"]), "press.specific_type: knob is not one of its values")
        XCTAssertEqual(problem("press", [:]), "press.specific_type: missing")
        XCTAssertEqual(problem("gesture", ["specific_type": "lick"]), "gesture.specific_type: lick is not a touch")
        XCTAssertEqual(problem("invite", ["specific_type": "answered", "skit": "high_five", "ms": "soon"]), "invite.ms: must be a whole number")
        XCTAssertEqual(problem("pok", ["specific_type": "input"]), "pok.kind: no such kind. Did you mean poke?")
        XCTAssertEqual(problem("ended", ["action": "react", "by": "rule", "for": 3, "outcome": "done", "why": "busy"], source: "self"),
                       "ended.why: only one that failed has it")
        XCTAssertEqual(problem("card_start", ["specific_type": "status", "session": "s", "agent": "claude", "text": "hi", "step": 1], source: "claude"),
                       "card_start.of: missing")
    }

    /// An agent's rows are agent-hooks' own shape, and a signal's facts its
    /// source's.
    func testAnAgentsRowsAndASignals() throws {
        var tool = Event(at: 1, source: .claude, type: .tool, phase: .start, specificType: "PreToolUse", session: "s", data: ["tool": "Bash"])
        XCTAssertNil(TranscriptRows.problem(tool))
        tool.data["command"] = "ls"
        XCTAssertEqual(TranscriptRows.problem(tool), "tool_start.command: no such field, or not one of its values")
        let mail = try XCTUnwrap(Signal.Report("mail", facts: ["new": 3])).event(at: 1)
        XCTAssertNil(TranscriptRows.problem(mail))
        var extra = mail
        extra.data["from"] = "Ann"
        XCTAssertEqual(TranscriptRows.problem(extra), "signal.from: mail has no such fact, or not of that kind")
    }

    /// Your prompt's reading may hold only a reading's facts: never the
    /// prompt.
    func testAReadingHoldsNoWordsOfYours() {
        let facts = PromptReading(counting: "please fix the tests").facts
        func row(_ more: [String: JSONValue]) -> Event {
            Event(at: 1, source: .claude, type: .prompt, specificType: "reading", session: "s", data: facts.merging(more) { $1 })
        }
        XCTAssertNil(TranscriptRows.problem(row([:])))
        XCTAssertEqual(TranscriptRows.problem(row(["text": "please fix the tests"])), "prompt.text: no such field, or not one of its values")
    }
}
