import Foundation
import LinkKit
import MellowHarness
import XCTest
@testable import BoopKit

/// The messages a Moment goes to the board as, and their strict shape
/// (`BoardMoment`). `examples/board-messages.jsonl` has one real message for
/// each kind of moment, with every field in one or another. This app's tests
/// check that the Mac still sends them, and the firmware's
/// (internal/firmware/test/test_device) that the board reads every field in
/// them, so a field changed on one side alone fails a test.
final class BoardMessageTests: XCTestCase {
    static let done = Recording.all.first { $0.id == "word.success.done__happy" }
    static let yes = Recording.all.first { $0.id == "word.talk-yes.yes__happy" }

    /// The made-up moments, each with what happened.
    static var moments: [(when: String, moment: Moment)] {
        var win = Moment(anim: "task_complete", say: .init(takes: [done, yes].compactMap { $0 }), mood: "excited", loops: 3,
                         who: .init(agent: "claude", thread: "shop"), outcome: .success, reason: "30 min of work")
        win.reflex?.xp = 5
        win.thought?.sign = "that was fast"
        win.thought?.low = true
        win.thought?.after = true
        win.thought?.invite = .init(skit: "win", Skit.Invite(pose: .palm, touch: .stroke, payoff: .highfive, times: 2), label: "high five!", ms: 6000, xp: 3)
        win.thought?.invite?.say = "word.talk-yes.yes__happy"
        var line = Moment(say: .init(takes: []), mood: "excited", loops: 2, sign: "that took three tries")
        line.reflex?.low = true
        var reply = Moment(say: .init(takes: [yes].compactMap { $0 }), mood: "happy", loops: 2, sign: "2 at work")
        reply.thought?.reply = "status"
        reply.thought?.show = .drawer
        var morning = Moment(say: .init(takes: []), mood: "happy", loops: 2, sign: "good morning")
        morning.reflex?.greeting = true
        morning.reflex?.clip = "wave"
        var ring = Moment(mood: "proud", loops: 2)
        ring.reflex?.gold = "level 13!"
        ring.reflex?.mark = .ring
        var nudge = Moment(say: .init(takes: [yes].compactMap { $0 }))
        nudge.reflex?.request = 12
        var another = Moment(mood: "pleased", loops: 2, who: .init(agent: "claude", thread: "docs"), outcome: .success)
        another.reflex?.xp = 7
        another.reflex?.inRow = true
        let rings = Moment(reflex: .init(request: 12, ring: true))
        return [("a long task finished, and Boop asks for a high five", win),
                ("a line of the writer's", line),
                ("you asked what the agents are doing", reply),
                ("the first hello of your day", morning),
                ("today's ring closed", ring),
                ("a notice, in one design of the two", Moment(anim: "notice", mood: "curious", loops: 2, variant: 2, sign: "hi!")),
                ("another agent's turn failed", Moment(mood: "sad", loops: 2, who: .init(agent: "codex", thread: "api"), outcome: .failure)),
                ("another agent's turn finished: marked in the row", another),
                ("a request still waits: a word", nudge),
                ("a request still waits: a ring", rings)]
    }

    /// Write the file anew with
    /// `BOOP_GOLDEN_RECORD=1 BOOP_TEST_FILTER=BoardMessage .build/debug/BoopTests`,
    /// then run the firmware's tests.
    func testTheMessagesAreTheOnesTheFirmwareIsTestedWith() throws {
        let file = PageTemplateTests.examples.appendingPathComponent("board-messages.jsonl")
        let lines = Self.moments.enumerated().map { i, m in
            "{\"when\":\(JSON.string(m.when).json),\"sent\":"
                + Wire.do(id: i + 1, name: m.moment.name, play: BoopDevice.play(m.moment), ttl: BoopDevice.ttl(m.moment), args: m.moment.args) + "}"
        }
        let text = lines.joined(separator: "\n") + "\n"
        if ProcessInfo.processInfo.environment["BOOP_GOLDEN_RECORD"] == "1" { try text.write(to: file, atomically: true, encoding: .utf8) }
        try XCTAssertEqual(String(contentsOf: file, encoding: .utf8), text)
    }

    func testEveryMessageFitsAndEveryFieldIsInOne() throws {
        func paths(_ fields: [String: JSONValue], _ at: String = "") -> Set<String> {
            fields.reduce(into: []) { all, field in
                all.formUnion(field.value.object.map { paths($0, at + field.key + ".") } ?? [at + field.key])
            }
        }
        var seen: Set<String> = []
        for (when, moment) in Self.moments {
            XCTAssertNil(BoardMoment.problem(moment.args), when)
            seen.formUnion(paths(moment.args.fields.reduce(into: [:]) { $0[$1.key] = JSONValue($1.value) }))
        }
        XCTAssertEqual(seen, paths(BoardMoment.example.fields), "a new field needs a message here that has it")
        try BoardMoment.example.check()
    }

    func testAMistakeIsToldInPlainWords() {
        for (args, problem) in [
            (["mood": "happy", "loop": 3] as JSONObject, "loop: no such field. Did you mean loops?"),
            (["loops": 9], "loops: must be 1 to 6"),
            (["loops": "3"], "loops: must be a whole number"),
            (["outcome": "finished"], "outcome: finished is not one of its values"),
            (["who": ["agent": "claude"]], "who.thread: missing"),
            (["who": ["agent": "claude", "thred": "shop"]], "who.thred: no such field. Did you mean thread?"),
            (["say": ["then": "word.talk-yes.yes__happy"]], "say.then: needs a take before it"),
            (["ring": true], "ring: needs attn, the request it's for"),
            (["mark": "gold"], "mark: needs gold, the words it goes before"),
        ] {
            XCTAssertEqual(BoardMoment.problem(args), problem)
        }
    }

    /// The app sends a Moment that doesn't fit as before, and says so.
    func testAMomentThatDoesntFitIsNoted() {
        var notes: [String] = []
        BoardMoment.report("react", Moment(mood: "happy", loops: 40).args) { notes.append($0) }
        XCTAssertEqual(notes, ["board: a message doesn't fit its shape: react.loops: must be 1 to 6"])
        XCTAssertEqual(Misfits.taken(), ["react.loops: must be 1 to 6"])
    }
}
