import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

/// The idle beat (`IdleBeat`): the one thing Boop may hold up at an idle
/// check-in, dealt by code in a fixed order under one cap.
final class IdleBeatTests: XCTestCase {
    let hour: Int64 = 3_600_000

    func candidate(_ kind: IdleBeat.Kind) -> IdleBeat.Candidate { IdleBeat.Candidate(kind, signs: [kind.rawValue]) }

    /// Pins the order it's dealt in: an agent waiting on you, a remembered
    /// line, a musing; the first that has something.
    func testTheOrder() {
        XCTAssertEqual(IdleBeat.Kind.allCases, [.waiting, .remembered, .musing])
        func due(_ has: Set<IdleBeat.Kind>, quiet: Bool = false, room: Bool = true) -> IdleBeat.Kind? {
            IdleBeat.due(room: room, quiet: quiet) { has.contains($0) ? self.candidate($0) : nil }?.kind
        }
        let all = Set(IdleBeat.Kind.allCases)
        XCTAssertEqual(due(all), .waiting)
        XCTAssertEqual(due([.remembered, .musing]), .remembered)
        XCTAssertEqual(due([.musing]), .musing)
        XCTAssertNil(due([]))
        XCTAssertNil(due(all, room: false), "past the cap, nothing")
        XCTAssertEqual(due(all, quiet: true), .waiting, "on Quiet, only an agent waiting on you")
        XCTAssertNil(due(all.subtracting([.waiting]), quiet: true))
        XCTAssertNil(IdleBeat.due(room: true, quiet: false) { IdleBeat.Candidate($0, signs: []) }, "one with no sign isn't one")
    }

    /// Pins the one cap: idle beats an hour and a quarter apart, eight a
    /// Boop day, so a day alone from nine still has one in the evening.
    func testTheOneCap() {
        XCTAssertEqual(IdleBeat.everyMs, hour * 5 / 4)
        XCTAssertEqual(IdleBeat.perDay, 8)
        let noon = 12 * hour, apart = IdleBeat.everyMs
        XCTAssertGreaterThanOrEqual(apart * Int64(IdleBeat.perDay - 1), 8 * hour)
        func room(_ ago: [Int64]) -> Bool { IdleBeat.room(ago.map { noon - $0 }, now: noon, sameDay: { _ in true }) }
        XCTAssertTrue(room([]))
        XCTAssertFalse(room([apart - 1]), "too soon")
        XCTAssertTrue(room((1...7).map { $0 * apart }))
        XCTAssertFalse(room((1...8).map { $0 * apart }), "eight a day")
        XCTAssertTrue(IdleBeat.room((1...8).map { noon - $0 * apart }, now: noon, sameDay: { $0 > noon - 3 * hour }),
                      "yesterday's don't count")
    }

    /// The cap counts what showed, from the transcript: a Moment's record
    /// with the beat's kind.
    func testTheCapCountsWhatShowed() {
        let log = Transcript.log()
        _ = log.append(Event.did("Boop held up a sign", for: nil, action: MomentOutput.outputName, by: "brain", facts: [IdleBeat.fact: "musing"], at: 1000), now: 1000)
        _ = log.append(Event.did("Boop reacted", for: nil, action: MomentOutput.outputName, by: "brain", facts: ["sign": "x"], at: 2000), now: 2000)
        XCTAssertEqual(IdleBeat.shownAt(log.view(now: 3000)), [1000])
    }

    /// The brain is asked only whether: the one sign, or nothing; a musing's few
    /// lines to choose among, never the one held up last.
    func testTheQuestionIsHoldThisUpOrNothing() throws {
        var beat = IdleBeat.Candidate(.remembered, signs: ["pet me?"])
        var sent: Moment?
        let react = MomentOutput(queue: { m, _ in sent = m }, blocked: { nil }, speaks: { false },
                                 idleBeat: { _, _, _ in [beat] }, moodFace: { _ in "calm" })
        let checkIn = Event(at: 1000, source: .clock, type: .checkIn, specificType: "check_in")
        let log = Transcript.log().view(now: 1000)
        let question = try XCTUnwrap(react.questions(now: checkIn, log: log).first { $0.key == Signs.questionKey })
        XCTAssertEqual(question.options.map(\.name), ["none", "pet me?"])
        XCTAssertNil(react.run([MomentOutput.emotionKey: Answer(choice: "none"), Signs.questionKey: Answer(choice: "none")], now: checkIn, log: log))
        let result = react.run([MomentOutput.emotionKey: Answer(choice: "none"), Signs.questionKey: Answer(choice: "pet me?")], now: checkIn, log: log)
        XCTAssertEqual(sent?.sign, "pet me?")
        XCTAssertEqual(result?.facts[IdleBeat.fact], "remembered")

        beat = IdleBeat.Candidate(.musing, signs: ["pet me?", "a", "b", "c", "d", "e", "f"])
        XCTAssertEqual(react.questions(now: checkIn, log: log).last?.options.map(\.name), ["none", "a", "b", "c", "d", "e"],
                       "a few musings, without the sign held up last")
        XCTAssertEqual(IdleBeat.mostOffered, 5)

        // A notice has more than one way to say it too.
        beat = IdleBeat.Candidate(.waiting, signs: Signs.notice(RuntimeTests.steering.signs, "waiting", thread: "api"))
        XCTAssertGreaterThan(beat.signs.count, 2)
        XCTAssertEqual(react.questions(now: checkIn, log: log).last?.options.map(\.name), ["none"] + beat.signs)
    }

    /// The musings that fit take turns: half of them rest once shown, the
    /// same event offers the same few, and another starts elsewhere.
    func testTheMusingsTakeTurns() {
        let lines = TaggedLine.parse((0..<20).map { "- [idle] thought \($0)" }.joined(separator: "\n") + "\n- [idle night] owl\n- [remark] no")
        func offered(_ shown: [String] = [], roll: UInt64 = 1) -> [String] { Signs.musings(lines, tags: ["day"], turns: 0, shown: shown, roll: roll) }
        XCTAssertEqual(offered().count, Signs.maxOffered)
        XCTAssertEqual(offered(), offered())
        XCTAssertGreaterThan(Set((1...20).flatMap { offered(roll: $0) }).count, 15, "no line is out of reach")
        var shown: [String] = []
        for roll in 1...30 {
            let next = offered(shown, roll: UInt64(roll))[0]
            XCTAssertFalse(shown.suffix(10).contains(next), next)
            shown = shown.filter { $0 != next } + [next]
        }
        XCTAssertGreaterThan(shown.count, 10)
        XCTAssertEqual(Signs.musings(TaggedLine.parse("- [idle] only"), tags: [], turns: 0, shown: ["only"]), ["only"], "one line can't rest")
    }

    /// Left alone for hours, Boop tries for you with a line that calls you,
    /// and not again for two hours, whatever way it tried: a sign, a look or
    /// an ask for a pet.
    func testItTriesForYouNowAndThen() {
        let lines = TaggedLine.parse("- [idle] boop.\n- [idle missed] psst\n- [idle missed] hi. just me")
        XCTAssertEqual(Signs.musings(lines, tags: ["day"], turns: 0), ["boop."])
        XCTAssertEqual(Set(Signs.musings(lines, tags: ["day", Signs.missedTag], turns: 0)), ["psst", "hi. just me"])
        let hour: Int64 = 3_600_000
        XCTAssertEqual([IdleBeat.missedMs, IdleBeat.reachEveryMs], [2 * hour, 2 * hour])
        let log = Transcript.log()
        _ = log.append(Event.did("", for: nil, action: MomentOutput.outputName, by: "rule", facts: ["sign": "boop."], at: hour), now: hour)
        XCTAssertFalse(IdleBeat.reached(log.view(now: hour), at: hour))
        _ = log.append(Event.did("", for: nil, action: MomentOutput.outputName, by: "rule", facts: [IdleBeat.reachFact: true], at: hour), now: hour)
        XCTAssertTrue(IdleBeat.reached(log.view(now: 3 * hour - 1), at: 3 * hour - 1))
        XCTAssertFalse(IdleBeat.reached(log.view(now: 3 * hour), at: 3 * hour))
        for tag in ["quiet", "look"] {
            XCTAssertEqual(MomentRule.own.way(.ask, [tag, MomentOutput.reachedTag], mood: "lonely"), "no", tag)
            XCTAssertEqual(MomentRule.own.way(.ask, [tag], mood: "lonely"), "yes", tag)
        }
        XCTAssertEqual(MomentRule.own.way(.ask, ["win", MomentOutput.reachedTag], mood: "happy"), "yes", "a win's ask is no try")
    }

    /// Pins the gate at a working check-in (`IdleBeat.atWork`): a working
    /// stretch of 5 minutes or more (tier2), Boop free to start something
    /// of its own (no Moment in the last minute among it: the runtime's
    /// one guard), not Quiet.
    func testTheGateAtWork() {
        let minute: Int64 = 60_000
        XCTAssertEqual(IdleBeat.workStretchMs, 5 * minute)
        XCTAssertEqual(IdleBeat.afterMomentMs, minute)
        func gate(_ stretch: Int64? = 5 * 60_000, mayStart: Bool = true, quiet: Bool = false) -> Bool {
            IdleBeat.atWork(stretchMs: stretch, mayStart: mayStart, quiet: quiet)
        }
        XCTAssertTrue(gate())
        XCTAssertFalse(gate(5 * minute - 1), "under 5 minutes of work")
        XCTAssertFalse(gate(nil), "no working stretch")
        XCTAssertFalse(gate(mayStart: false), "away, something needs you, listening, asleep, or a Moment in the last minute")
        XCTAssertFalse(gate(quiet: true))
    }

    /// At work the same order, under the same cap, but no musing: an idle
    /// thought is wrong over work. Quiet never gets that far.
    func testAtWorkNoMusing() {
        func due(_ has: Set<IdleBeat.Kind>) -> IdleBeat.Kind? {
            IdleBeat.due(room: true, quiet: false, atWork: true) { has.contains($0) ? self.candidate($0) : nil }?.kind
        }
        XCTAssertEqual(IdleBeat.Kind.allCases.filter(\.atWork), [.waiting, .remembered])
        XCTAssertEqual(due(Set(IdleBeat.Kind.allCases)), .waiting)
        XCTAssertEqual(due([.remembered, .musing]), .remembered)
        XCTAssertNil(due([.musing]))
        XCTAssertNil(IdleBeat.due(room: false, quiet: false, atWork: true) { self.candidate($0) }, "the one cap")
    }

    /// At a working check-in the rules hold up the beat due on their own
    /// Moment, in the mood's face, with no pass: the
    /// Moment's record counts against the cap. With none due, the check-in
    /// is its face in silence, as ever.
    func testAWorkingCheckInHoldsUpTheBeat() throws {
        var beats = [IdleBeat.Candidate(.remembered, signs: ["pet me?"])]
        var sent: Moment?
        let react = MomentOutput(queue: { m, _ in sent = m }, blocked: { nil }, speaks: { false },
                                 idleBeat: { _, _, _ in beats }, moodFace: { _ in "calm" })
        let checkIn = Event(at: 1000, source: .clock, type: .checkIn, specificType: "working")
        let log = Transcript.log().view(now: 1000)
        let ruled = try XCTUnwrap(react.ruled(checkIn, facts: ["check_in": 1], log: log))
        XCTAssertEqual(ruled.sign, "pet me?")
        let result = react.play(ruled, about: checkIn, log: log)
        XCTAssertEqual(sent?.sign, "pet me?")
        XCTAssertEqual(result?.facts[IdleBeat.fact], "remembered")
        beats = []
        let plain = try XCTUnwrap(react.ruled(checkIn, facts: ["check_in": 1], log: log))
        XCTAssertNil(plain.sign)
        XCTAssertNil(plain.beat)
        XCTAssertEqual(plain.face, "focused")
    }
}
