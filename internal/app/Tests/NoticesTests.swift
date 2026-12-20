import Foundation
import MellowHarness
import XCTest
@testable import BoopDevKit
@testable import BoopKit

/// What Boop notices (`Notices`): the rules and rests, each pinned, and that
/// a notice adds to a Moment rather than making a second one. When one
/// comes at an idle check-in is the idle beat's (`IdleBeatTests`).
final class NoticesTests: XCTestCase {
    let time = LocalTime(timeZone: TimeZone(identifier: "UTC")!)
    let minute: Int64 = 60_000, hour: Int64 = 3_600_000
    /// A Wednesday, 15:00 UTC.
    let t0: Int64 = 1_793_804_400_000

    func moment(_ at: Int64? = nil) -> Notices.Moment {
        Notices.Moment(at: at ?? t0, wall: at ?? t0, time: time)
    }

    func idle(_ agent: String = "claude", on place: String = "api", for ms: Int64) -> StatusReply.Agent {
        StatusReply.Agent(agent: agent, places: [place], restingSince: t0 - ms)
    }

    func due(_ m: Notices.Moment) -> Notices.Notice? { Notices.dueWaiting(m) }

    // MARK: Each notice's rule and rest

    /// Pins `waiting`: from 15 min to an hour idle, the longest first, never
    /// during a needs-you, resting per agent for the day.
    func testWaiting() {
        var m = moment()
        m.agents = [idle(for: 14 * minute)]
        XCTAssertNil(due(m), "under 15 min")
        m.agents = [idle(for: 61 * minute)]
        XCTAssertNil(due(m), "past the hour you've moved on")
        m.agents = [idle(for: 17 * minute)]
        let first = due(m)
        XCTAssertEqual(first?.kind, .waiting)
        XCTAssertEqual(first?.fact, "claude has sat idle on \"api\" for 17 min")
        XCTAssertEqual(first?.agent, "claude")
        m.agents.append(StatusReply.Agent(agent: "codex", places: ["blog"], needsYou: true))
        XCTAssertNil(due(m), "never during a needs-you")
        m.agents = [idle(for: 17 * minute), idle("codex", on: "blog", for: 30 * minute)]
        XCTAssertEqual(due(m)?.agent, "codex", "the one that sat longest")
        m.shown = ["waiting:codex": t0 - 2 * hour]
        XCTAssertEqual(due(m)?.agent, "claude", "per agent, not repeating")
        m.shown["waiting:claude"] = t0 - 3 * hour
        XCTAssertNil(due(m), "both have rested today's")
        m.agents = [idle(on: "api, renamed", for: 17 * minute)]
        XCTAssertNil(due(m), "a retitled thread is the same agent")
        m.shown = ["waiting:claude": t0 - 24 * hour]
        m.agents = [idle(for: 17 * minute)]
        XCTAssertNotNil(due(m), "a new day")
    }

    func night(_ day: String, last: String = "01:30") -> DayDigest {
        var d = DayDigest(day: day, weekday: "Monday")
        d.last = last
        return d
    }

    // MARK: Facts on the Moments that exist

    func testFactsOnExistingMoments() {
        XCTAssertNil(Notices.whileAway([]))
        XCTAssertEqual(Notices.whileAway([("claude", "\"api\"", false)]), "While you were away, claude finished on \"api\".")
        XCTAssertEqual(Notices.whileAway([("claude", "\"api\"", false), ("codex", "\"blog\"", true), ("claude", "\"x\"", false)]),
                       "While you were away, claude finished on \"api\", codex failed on \"blog\", 1 more.")
        XCTAssertEqual(Notices.goodnight(turns: 23), "23 turns today.")
        XCTAssertEqual(Notices.goodnight(turns: 1), "1 turn today.")
        XCTAssertNil(Notices.goodnight(turns: 0))

        var old = DayDigest(day: "2026-10-26", weekday: "Monday")
        old.threads = ["api": 3]
        var wall = t0  // Boop's day 2026-11-04
        XCTAssertEqual(Notices.backOn("api", digests: [old], known: false, at: wall, time: time), "First time on \"api\" in 9 days.")
        XCTAssertNil(Notices.backOn("api", digests: [old], known: true, at: wall, time: time), "a turn since the last dream")
        XCTAssertNil(Notices.backOn("blog", digests: [old], known: false, at: wall, time: time), "never: nothing to come back to")
        wall = t0 - 3 * 24 * hour
        XCTAssertNil(Notices.backOn("api", digests: [old], known: false, at: wall, time: time), "under 7 days")
    }

    /// A day that ran past midnight keeps its last event when two dreams join.
    func testADigestsLastRunsPastMidnight() {
        let joined = night("2026-11-03", last: "23:50").joined(with: night("2026-11-03", last: "01:30"))
        XCTAssertEqual(joined.last, "01:30")
        XCTAssertTrue(joined.pastOne)
        XCTAssertEqual(night("2026-11-03", last: "01:30").joined(with: night("2026-11-03", last: "23:50")).last, "01:30")
        XCTAssertEqual(night("2026-11-03", last: "09:00").joined(with: night("2026-11-03", last: "18:00")).last, "18:00")
    }

    func testTheLinesFit() throws {
        try requirePack("boop")
        let lines = RuntimeTests.steering.signs
        for kind in Notices.Kind.allCases {
            let pool = Signs.notice(lines, kind.rawValue, agent: "claude")
            XCTAssertGreaterThanOrEqual(pool.count, 3, "\(kind): several lines each")
        }
        XCTAssertTrue(Signs.notice(lines, "waiting").isEmpty, "{agent} needs its agent")
        XCTAssertTrue(lines.filter { $0.tags.first == "notice" }.allSatisfy { !Signs.offered([$0], reading: PromptReading(length: .sentence, kind: .fix, tone: .calm), calendar: []).contains($0.text) },
                      "a prompt's sign never offers one")
        XCTAssertEqual(Signs.replies(RuntimeTests.steering.replies, "bye", calendar: ["night"], turns: 23).contains("23 turns today"), true)
        XCTAssertEqual(Signs.replies(RuntimeTests.steering.replies, "bye", calendar: ["night"], turns: 1).contains { $0.contains("turn") }, false, "under 2")
    }

    // MARK: Through the pipeline

    /// A run with the expect brain, and what it read at each pass.
    func run(_ json: String) async throws -> (result: Eval.Result, states: [String]) {
        try requirePack("boop")
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("notice-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("s.json")
        try #"{"name":"n","case":"c","why":"w","checks":{"reactions":"0-"},\#(json)}"#.write(to: file, atomically: true, encoding: .utf8)
        let states = Lines()
        final class Seeing: Brain, ScenarioBrain, @unchecked Sendable {
            let id = "seeing"
            let inner = ExpectBrain()
            let states: Lines
            init(_ states: Lines) { self.states = states }
            func willRun(_ step: Scenario.Step?) { inner.willRun(step) }
            func answer(state: String, questions: [Question], deadline: Duration) async throws -> Answers {
                states.add(state)
                return try await inner.answer(state: state, questions: questions, deadline: deadline)
            }
        }
        var eval = Eval(brain: Seeing(states), steering: RuntimeTests.steering)
        eval.debugLog = nil
        let result = try await eval.run(try Scenario(file: file))
        return (result, states.all)
    }

    static let turn = #"{"event":"session started","at":"0s"},{"event":"turn started","at":"1m","prompt":"tidy","reading":{"kind":"docs","tone":"calm"}},{"event":"turn finished","at":"3m","message":"Done.","reading":{"kind":"done","tone":"calm"}}"#

    /// Pins what a doze holds up: an idle agent doesn't wake a sleeping Boop.
    func testADozeHoldsUpWaiting() {
        var m = moment()
        m.agents = [idle(for: 20 * minute)]
        XCTAssertEqual(Notices.dueWaiting(m)?.kind, .waiting)
        m.dozing = true
        XCTAssertNil(Notices.dueWaiting(m), "a doze holds up waiting")
    }

    /// An agent sat idle is held up at an idle check-in: it comes first.
    func testWaitingComesAtAnIdleCheckIn() async throws {
        let steps = #""start":"2026-11-04T14:00","steps":[\#(Self.turn),{"event":"wait","at":"35m","brain":{"react.sign":"claude's waiting"}}]"#
        let open = try await run(steps)
        XCTAssertEqual(open.result.timeline.last?.sign, "claude's waiting")
        XCTAssertFalse(open.states.contains { $0.contains("Noticed:") }, "the question offers it; CONTEXT has no row for it")
    }

    /// Pins how a notice plays, so it's no quiet face: it looks up at you
    /// first, with its sign and its short reason for the board, and with no
    /// face of the brain's in the mood's, small.
    func testANoticePlaysALookAndItsReason() throws {
        func play(_ kind: Notices.Kind, _ fact: String, sign: String = "noticed it", face: String = "pleased") -> Moment? {
            var played: Moment?
            let n = Notices.Notice(kind: kind, key: kind.rawValue, fact: fact, short: "short why")
            let beat = IdleBeat.Candidate(.waiting, signs: ["noticed it"], notice: n)
            let react = MomentOutput(queue: { r, _ in played = r }, blocked: { nil }, who: { _ in Moment.Who(agent: "claude", thread: "api") },
                                     idleBeat: { _, _, _ in [beat] }, moodFace: { _ in "calm" })
            let checkIn = Event(at: 0, source: .clock, type: .checkIn, specificType: "check_in")
            let log = Transcript.log().view(now: 0)
            XCTAssertEqual(react.questions(now: checkIn, log: log).last?.options.map(\.name), ["none", "noticed it"], "hold this up, or nothing")
            _ = react.run([MomentOutput.emotionKey: Answer(choice: face), Signs.questionKey: Answer(choice: sign)],
                          now: checkIn, log: log)
            return played
        }
        let sign = try XCTUnwrap(play(.waiting, "claude sat"))
        XCTAssertEqual(sign.anim, "notice")
        XCTAssertEqual(sign.sign, "noticed it")
        XCTAssertEqual(sign.reason, "short why")
        XCTAssertFalse(sign.low, "a low sign would hide the reason on the board")
        XCTAssertNil(sign.who, "no finish, whose thread would take the sign's place")
        XCTAssertNil(play(.waiting, "claude sat", sign: "none", face: "none"), "nothing: the brain said the moment is wrong")
        XCTAssertNil(play(.waiting, "claude sat", sign: "another line", face: "none")?.sign, "only the one dealt")
        let faceless = try XCTUnwrap(play(.waiting, "claude sat", face: "none"))
        XCTAssertEqual(faceless.mood, "calm", "held up with no face: the mood's")
        XCTAssertEqual(faceless.loops, 1, "small")
    }

    /// Never during a needs-you: nothing of Boop's own comes then. (On
    /// Quiet only an agent waiting on you comes: `IdleBeatTests`.)
    func testNeverOverANeedsYou() async throws {
        let waits = try await run(#""start":"2026-11-04T14:00","steps":[\#(Self.turn),{"event":"needs you","at":"5m","session":"s2"},{"event":"wait","at":"60m"}]"#)
        XCTAssertFalse(waits.result.timeline.contains { $0.sign != nil && $0.atMs > 5 * minute }, "a needs-you")
    }

    /// A notice adds to a Moment that exists: your coming back has one pass,
    /// its fact in CONTEXT and its sentence on the Mac, and a finish while
    /// you were away has no Moment of its own later.
    func testANoticeMakesNoSecondMoment() async throws {
        let back = try await run(#""start":"2026-11-04T12:00","steps":[{"event":"session started","at":"0s"},{"event":"turn started","at":"1m","prompt":"go","reading":{"kind":"other","tone":"calm"}},{"event":"command","at":"2m"},{"event":"away","at":"5m"},{"event":"turn finished","at":"20m","message":"Done.","reading":{"kind":"done","tone":"calm"}},{"event":"back","at":"25m"}]"#)
        let atBack = back.result.timeline.filter { $0.atMs == 25 * minute }
        XCTAssertEqual(atBack.count, 1, "one Moment at your coming back")
        XCTAssertTrue(back.states.last?.contains("Noticed: While you were away, claude finished on \"landing\".") == true, back.states.last ?? "")
        XCTAssertFalse(back.states.dropLast().contains { $0.contains("Noticed:") }, "only there")

        let prompt = try await run(#""start":"2026-11-04T10:00","days":[{"day":"2026-10-26","weekday":"Monday","threads":{"landing":6}}],"steps":[{"event":"session started","at":"0s"},{"event":"turn started","at":"1m","prompt":"on we go","reading":{"kind":"carry_on","tone":"calm"}},{"event":"turn finished","at":"3m","message":"Done.","reading":{"kind":"done","tone":"calm"}},{"event":"turn started","at":"4m","prompt":"more","reading":{"kind":"carry_on","tone":"calm"}}]"#)
        XCTAssertEqual(prompt.states.filter { $0.contains("Noticed: First time on \"landing\" in 9 days.") }.count, 1, "your first prompt on it today, once")
        XCTAssertEqual(prompt.result.timeline.filter { $0.atMs == minute }.count, 1, "one Moment at that prompt")
    }

    /// Your goodnight says the day's turns, on the board's lane.
    func testGoodnightSaysTheTurns() async throws {
        let turns = (0..<3).map { i in #"{"event":"turn started","at":"\#(1 + i * 4)m","prompt":"x","reading":{"kind":"other","tone":"calm"}},{"event":"turn finished","at":"\#(3 + i * 4)m","message":"Done.","reading":{"kind":"done","tone":"calm"}}"# }.joined(separator: ",")
        let r = try await run(#""start":"2026-11-04T22:30","steps":[{"event":"session started","at":"0s"},\#(turns),{"event":"lock","at":"20m"}]"#)
        XCTAssertEqual(r.result.timeline.last?.narration, "3 turns today")
    }

    /// CONTEXT's row, in place, within the section's ceiling.
    func testTheRow() {
        let s = ContextSection.section(company: nil, agents: [], noticed: "23 turns today.", at: t0, name: "Boop")
        XCTAssertEqual(s, ContextSection.heading + "\nNoticed: 23 turns today.")
    }
}
