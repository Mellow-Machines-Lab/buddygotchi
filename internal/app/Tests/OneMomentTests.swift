@testable import BoopKit
import BoopDevKit
import MellowHarness
import XCTest

/// One thing that happened gets one Moment, in two parts (`Moment`): the
/// rules' reflex, and the decisions' thought on top of it.
final class OneMomentTests: XCTestCase {
    /// The thought's face and sign win, and the facts are the reflex's; with
    /// no thought the reflex plays alone, its own face and sign with it.
    func testTheThoughtGoesOnTopOfTheReflex() {
        var reflex = Moment.Reflex(anim: "task_complete", outcome: .success, loops: 3, face: "proud", sign: "shipped")
        reflex.low = true
        reflex.xp = 5
        var m = Moment(about: 7, reflex: reflex)
        XCTAssertEqual(m.args.json, #"{"outcome":"success","sign":"shipped","low":true,"xp":5,"mood":"proud","loops":3}"#)
        m.thought = .init(face: "smug", voice: .nothing, sign: "that took three tries")
        XCTAssertEqual(m.args.json, #"{"outcome":"success","sign":"that took three tries","xp":5,"say":{},"mood":"smug","loops":3}"#)
        XCTAssertNil(m.args["about"], "not sent")
    }

    /// One Moment and one late thought to each event; one about no event
    /// always may play.
    func testASecondMomentIsTurnedAway() {
        let reactions = Reactions()
        let first = Moment(about: 7, reflex: .init(face: "proud")), late = Moment(about: 7, thought: .init(face: "smug"))
        XCTAssertTrue(reactions.admits(first))
        XCTAssertFalse(reactions.admits(first), "a second one")
        XCTAssertTrue(reactions.admits(late), "its words, late")
        XCTAssertFalse(reactions.admits(late), "but once")
        XCTAssertTrue(reactions.admits(Moment(about: 8, reflex: .init(face: "proud"))))
        XCTAssertTrue(reactions.admits(Moment(mood: "calm")))
        XCTAssertTrue(reactions.admits(Moment(mood: "calm")))
    }

    /// A turn's end and the reading of its last message are one thing.
    func testATurnsEndAndItsLastMessageAreOne() {
        let log = Transcript.log()
        func add(_ type: Event.Kind, _ phase: Event.Phase? = nil, session: String = "s1") -> Event {
            var e = Event(at: 1000, source: .claude, type: type, phase: phase, specificType: "x", session: session)
            e.seq = log.append(e, now: e.at).seq
            return e
        }
        _ = add(.turn, .start)
        let end = add(.turn, .end)
        _ = add(.turn, .start, session: "s2")
        let read = add(.lastMessage)
        XCTAssertEqual(TranscriptView.key(end, log.view(now: 2000)), end.seq)
        XCTAssertEqual(TranscriptView.key(read, log.view(now: 2000)), end.seq)
    }

    /// The decisions failing leaves the reflex: a finish still plays its
    /// move, its facts and the rules' face, with no words, as the rule's.
    func testTheReflexPlaysAloneWhenTheDecisionsFail() async throws {
        struct Broken: Brain {
            let id = "broken"
            func answer(state: String, questions: [Question], deadline: Duration) async throws -> Answers { throw BrainError("no network") }
        }
        final class Sent: @unchecked Sendable { var all: [Moment] = [] }
        let sent = Sent()
        var eval = Eval(brain: Broken(), steering: RuntimeTests.steering)
        eval.onMoment = { _, m in sent.all.append(m) }
        let days = try Scenario.load(directory: try EvalTests.scenarios())
        let result = try await eval.run(try XCTUnwrap(days.first { $0.file == "10-run-of-wins.json" }))
        XCTAssertTrue(result.timeline.contains { $0.dropped != nil })
        let finishes = sent.all.filter { $0.anim == "task_complete" }
        XCTAssertGreaterThan(finishes.count, 1)
        for m in finishes {
            XCTAssertEqual(m.outcome, .success)
            XCTAssertNotNil(m.who)
            XCTAssertNotNil(m.mood)
            XCTAssertEqual(m.voice, .nothing)
            XCTAssertNil(m.sign)
            XCTAssertNil(m.invite)
        }
    }

    /// What has had a Moment in a run, or a late thought, and what got a second.
    final class Had: @unchecked Sendable {
        private(set) var all = 0, twice: [Int] = []
        private var had: Set<Int> = [], late: Set<Int> = []

        func take(_ m: Moment) {
            all += 1
            guard let about = m.about else { return }
            let first = m.reflex == nil ? late.insert(about).inserted : had.insert(about).inserted
            if !first { twice.append(about) }
        }
    }

    /// Whole days played through the pipeline as the app runs them, with the
    /// rules deciding, never make two Moments about one thing, whether a
    /// rule's or a decision's. (`EvalTests` holds every scenario to it.)
    func testNoEventGetsTwoMoments() async throws {
        for scenario in try Scenario.load(directory: try EvalTests.scenarios())
            where ["173-a-workday.json", "152-the-idle-beat.json", "10-run-of-wins.json"].contains(scenario.file) {
            var eval = Eval(brain: ExpectBrain(), steering: RuntimeTests.steering)
            eval.rules = true
            let had = Had()
            eval.onMoment = { _, m in had.take(m) }
            _ = try await eval.run(scenario)
            XCTAssertGreaterThan(had.all, 3, scenario.file)
            XCTAssertEqual(had.twice, [], scenario.file)
        }
    }
}
