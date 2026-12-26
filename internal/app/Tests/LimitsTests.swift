import AgentHooks
import Foundation
import MellowHarness
import XCTest
@testable import BoopDevKit
@testable import BoopKit

private let hour = 60 * minute, day = 24 * hour
/// 14:00 on Thursday 2026-12-10, UTC.
private let now = dawn + 9 * hour

/// How much an agent has left of its limit: how each stage is worked out,
/// the times in words, what's reported and when, both counts as their
/// tools write them, and where the Mac and Boop say it. Then an agent
/// you're signed out of, and the first line of a reply.
final class LimitsTests: XCTestCase, HeadlessRig {
    var dir: URL!

    override func setUp() async throws { try await MainActor.run { try makeDir("limits") } }
    override func tearDown() async throws { await MainActor.run { removeDir() } }

    typealias Window = LimitsSource.Window
    typealias Reading = LimitsSource.Reading

    func week(_ used: Double, resetsIn ms: Int64) -> Window { Window(used: used, resetsAt: now + ms, lengthMs: 7 * day) }
    func fiveHours(_ used: Double, resetsIn ms: Int64) -> Window { Window(used: used, resetsAt: now + ms, lengthMs: 5 * hour) }
    func stands(_ windows: Window..., carriesOn: Bool = false, at: Int64 = now) -> LimitsSource.Standing? {
        LimitsSource.standing(.claude, Reading(at: now, windows: windows, carriesOn: carriesOn), at: at, time: utc)
    }

    // MARK: The stages

    func testTheStages() {
        // The pace is steady to here: 92% used, 92.8% of the week gone.
        XCTAssertEqual(stands(week(92, resetsIn: 12 * hour))?.stage, .low)
        XCTAssertEqual(stands(week(90, resetsIn: 12 * hour))?.stage, .low, "10% left is low")
        XCTAssertNil(stands(week(89, resetsIn: 18 * hour))?.stage, "11% isn't")
        XCTAssertEqual(stands(week(99.6, resetsIn: 12 * hour))?.left, 1, "never 0 while there's any")
        XCTAssertNil(stands(fiveHours(95, resetsIn: 29 * minute))?.stage, "it starts over in a moment")
        XCTAssertEqual(stands(week(100, resetsIn: day))?.stage, .out)
        XCTAssertNil(stands(week(100, resetsIn: day), carriesOn: true)?.stage, "it pays its way past the limit")
        XCTAssertNil(stands(week(99, resetsIn: day), at: now + day), "started over since: nobody knows")
    }

    func testTheWorstLimitCounts() {
        XCTAssertEqual(stands(fiveHours(93, resetsIn: 2 * hour), week(40, resetsIn: 3 * day))?.left, 7)
        XCTAssertEqual(stands(fiveHours(20, resetsIn: 2 * hour), week(94, resetsIn: 12 * hour))?.left, 6)
        XCTAssertEqual(stands(fiveHours(100, resetsIn: 2 * hour), week(100, resetsIn: day))?.resetsAt, now + day, "back when both are")
        XCTAssertEqual(stands(fiveHours(100, resetsIn: 2 * hour), week(94, resetsIn: day))?.stage, .out)
        XCTAssertEqual(stands(fiveHours(100, resetsIn: -minute), week(20, resetsIn: 3 * day))?.left, 80, "the short one is back")
    }

    /// Out well before it starts over, over a long limit only.
    func testThePace() {
        // 75% in half a week: out in 28 hours, with 84 to go.
        let fast = stands(week(75, resetsIn: 84 * hour))
        XCTAssertEqual(fast?.stage, .fast)
        XCTAssertEqual(fast?.goneAt, now + 28 * hour)
        XCTAssertEqual(fast?.title, "Claude has 25% left")
        XCTAssertEqual(fast?.line, "Out tomorrow at this pace")
        XCTAssertNil(stands(week(45, resetsIn: 6 * day))?.stage, "too soon to say, and over half is left")
        XCTAssertNil(stands(week(49, resetsIn: 100 * hour))?.stage, "over half left is no news")
        XCTAssertNil(stands(week(52, resetsIn: 84 * hour))?.stage, "near enough to last")
        XCTAssertNil(stands(fiveHours(80, resetsIn: 150 * minute))?.stage, "a short one comes back soon")
        XCTAssertNil(stands(week(75, resetsIn: 84 * hour), at: now + 29 * hour)?.stage, "an old count's pace has run out")
    }

    func testTheWordsForATime() {
        func back(_ ms: Int64) -> String? { stands(week(95, resetsIn: ms))?.back }
        XCTAssertEqual(back(40 * minute), "soon")
        XCTAssertEqual(back(3 * hour), "at 5 pm")
        XCTAssertEqual(back(10 * hour), "at 12 am")
        XCTAssertEqual(back(13 * hour), "tonight", "3:00, the night's own")
        XCTAssertEqual(back(19 * hour), "tomorrow morning")
        XCTAssertEqual(back(34 * hour), "tomorrow night", "midnight is the night before's")
        XCTAssertEqual(back(57 * hour), "Saturday night")
        XCTAssertEqual(back(3 * day), "Sunday afternoon")
        XCTAssertEqual(back(7 * day), "next week")
        XCTAssertEqual(stands(week(95, resetsIn: 57 * hour))?.line, "Back Saturday night")
        // Every word a time can take is one a report may carry.
        for h in 0..<(8 * 24) {
            let at = now + Int64(h) * hour + 30 * minute
            XCTAssertNotNil(LimitsSource.When.words[LimitsSource.When.key(at, from: now, time: utc)], "\(h)")
            XCTAssertNotNil(LimitsSource.When.words[LimitsSource.When.day(at, from: now, time: utc)], "\(h)")
        }
    }

    // MARK: The reports

    func said(_ reports: [Signal.Report]) -> [String] {
        reports.map { r in
            [r.name, r.phase?.rawValue, r.facts["left"]?.int.map { "\($0)" }, r.facts["unseen"] == nil ? nil : "unseen"].compactMap { $0 }.joined(separator: " ")
        }
    }

    func testTheWatch() {
        var w = LimitsSource.Watch()
        let fast = stands(week(75, resetsIn: 84 * hour)), fine = stands(week(60, resetsIn: 60 * hour))
        XCTAssertEqual(said(w.reports(.claude, fine)), [])
        XCTAssertEqual(said(w.reports(.claude, fast)), ["claude_fast start 25"])
        XCTAssertEqual(said(w.reports(.claude, fast)), [], "once")
        XCTAssertEqual(said(w.reports(.claude, fine)), ["claude_fast end"])
        var again = fast!
        again.resetsAt = fast!.resetsAt + 1
        XCTAssertEqual(said(w.reports(.claude, again)), [], "a pace that comes back in the same week is no news")
        var low = again
        (low.stage, low.left) = (.low, 8)
        XCTAssertEqual(said(w.reports(.claude, low)), ["claude_low start 8"])
        var out = low
        (out.stage, out.left) = (.out, 0)
        XCTAssertEqual(said(w.reports(.claude, out)), ["claude_low end", "claude_out start 0"])
        XCTAssertEqual(said(w.reports(.claude, nil)), ["claude_out end"])
        low.resetsAt += 7 * day
        XCTAssertEqual(said(w.reports(.claude, low)), ["claude_low start 8"], "another week")
        XCTAssertEqual(said(w.stop(.claude)), ["claude_low end unseen"])
        XCTAssertEqual(said(w.reports(.claude, low)), ["claude_low start 8 unseen"], "it began before Boop looked")
    }

    /// Every report there can be is one the catalog takes, facts and all.
    func testEveryStageIsASignal() throws {
        for agent in Agent.allCases {
            for stage in LimitsSource.Stage.allCases {
                let r = try XCTUnwrap(Signal.Report(LimitsSource.report(agent, stage), phase: .start,
                                                    facts: ["left": 8, "back": "sat_night", "gone": "fri"]))
                let text = try XCTUnwrap(Signal.catalog[r.name]?.entry.filled("{left} {back} {gone}", r.facts))
                XCTAssertEqual(text, "8 Saturday night Friday")
                XCTAssertEqual(LimitsSource.short(r.name, r.facts), "\(agent.rawValue): 8% left")
            }
        }
    }

    // MARK: The counts

    func testCodexsCount() throws {
        let line = #"{"timestamp":"2026-12-10T14:00:00.312Z","ordinal":9,"type":"event_msg","payload":{"type":"token_count","info":null,"rate_limits":{"limit_id":"codex","primary":{"used_percent":92.5,"window_minutes":10080,"resets_at":1797000000},"secondary":{"used_percent":4,"window_minutes":300,"resets_at":1796900000},"credits":{"has_credits":false,"unlimited":false}}}}"#
        let r = try XCTUnwrap(CodexLimits.reading(Data(line.utf8)))
        XCTAssertEqual(r.windows, [Window(used: 92.5, resetsAt: 1_797_000_000_000, lengthMs: 7 * day), Window(used: 4, resetsAt: 1_796_900_000_000, lengthMs: 5 * hour)])
        XCTAssertFalse(r.carriesOn)
        XCTAssertEqual(CodexLimits.reading(Data(line.replacingOccurrences(of: #""has_credits":false"#, with: #""has_credits":true"#).utf8))?.carriesOn, true)
        XCTAssertNil(CodexLimits.reading(Data(line.replacingOccurrences(of: #""limit_id":"codex""#, with: #""limit_id":"codex_other""#).utf8)), "one model's own")

        // The newest count of the newest logs, whatever else they hold.
        let folder = dir.appendingPathComponent("sessions/2026/12/10")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let older = line.replacingOccurrences(of: "T14:00", with: "T13:00").replacingOccurrences(of: "92.5", with: "50")
        let quoted = #"{"timestamp":"2026-12-10T15:00:00Z","type":"response_item","payload":{"text":"\"type\":\"event_msg\",\"payload\":{\"type\":\"token_count\""}}"#
        try [older, line, quoted, ""].joined(separator: "\n").write(to: folder.appendingPathComponent("rollout-a.jsonl"), atomically: true, encoding: .utf8)
        try older.write(to: folder.appendingPathComponent("rollout-b.jsonl"), atomically: true, encoding: .utf8)
        XCTAssertEqual(CodexLimits.newest(in: dir.appendingPathComponent("sessions")), r)
        XCTAssertNil(CodexLimits.newest(in: dir.appendingPathComponent("none")))
    }

    func testClaudesCount() throws {
        let line = #"{"type":"control_response","response":{"subtype":"success","request_id":"limits","response":{"rate_limits_available":true,"rate_limits":{"five_hour":null,"seven_day":{"utilization":76,"resets_at":"2026-12-27T07:00:00+00:00"},"seven_day_opus":{"utilization":99,"resets_at":"2026-12-27T07:00:00+00:00"},"extra_usage":{"is_enabled":false}}}}}"#
        let r = try XCTUnwrap(ClaudeLimits.answer(line)?.reading)
        XCTAssertEqual(r.windows, [Window(used: 76, resetsAt: 1_798_354_800_000, lengthMs: 7 * day)], "the plan's own, not one model's")
        XCTAssertNil(ClaudeLimits.answer(#"{"type":"control_response","response":{"request_id":"start","response":{}}}"#), "another answer")
        let none = ClaudeLimits.answer(#"{"type":"control_response","response":{"request_id":"limits","response":{"rate_limits_available":false}}}"#)
        XCTAssertNotNil(none)
        XCTAssertNil(none?.reading, "an API key has no limit to tell")
    }

    /// Live, only with `BOOP_LIVE_LIMITS=1`: each agent on this Mac, asked
    /// as the app asks it. It prints percents and times, nothing else.
    func testLiveLimits() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["BOOP_LIVE_LIMITS"] == "1", "live only")
        final class Heard: @unchecked Sendable { var reading: Reading? }
        let asks: [(Agent, LimitsReader.Ask)] = [(.codex, CodexLimits.ask(home: URL(fileURLWithPath: ThreadName.codexHome))),
                                                 (.claude, ClaudeLimits.ask(folder: dir.appendingPathComponent("limits")))]
        for (agent, ask) in asks {
            let heard = Heard(), done = DispatchSemaphore(value: 0), began = Date()
            ask { heard.reading = $0; done.signal() }
            XCTAssertEqual(done.wait(timeout: .now() + LimitsReader.timeout + 5), .success)
            let at = Int64(Date().timeIntervalSince1970 * 1000)
            let s = heard.reading.flatMap { LimitsSource.standing(agent, $0, at: at) }
            print("\(agent.rawValue): \(s.map { "\($0.left)% left, back \($0.back), \($0.stage?.rawValue ?? "fine")" } ?? "no count now"), counted "
                + "\(heard.reading.map { "\((at - $0.at) / minute) min ago" } ?? "never"), in \(String(format: "%.1f", Date().timeIntervalSince(began))) s")
        }
    }

    // MARK: The reader

    /// Asked when it starts, then only while it works and once after.
    func testWhenItAsks() {
        final class Box: @unchecked Sendable { var now: Int64 = 0, asked = 0, reading: Reading?, stands: [LimitsSource.Standing] = [], reports: [Signal.Report] = [] }
        let box = Box()
        box.now = now
        box.reading = Reading(at: now, windows: [week(50, resetsIn: 3 * day)])
        let reader = LimitsReader(asks: [.claude: { done in box.asked += 1; done(box.reading) }], log: { _ in }, time: utc, wall: { box.now })
        defer { reader.stop() }
        reader.start { box.reports.append($0) }
        func tell(working: Bool, on: Bool = true) {
            reader.tell(.init(on: on ? [.claude] : [], working: working ? [.claude] : [])) { box.stands = $0 }
        }
        func look(after ms: Int64) -> Int { box.now += ms; reader.lookNow(); reader.lookNow(); return box.asked }
        XCTAssertEqual(look(after: 0), 0, "nothing until it may")
        tell(working: false)
        XCTAssertEqual(look(after: 0), 1)
        XCTAssertEqual(look(after: 3 * hour), 1, "nothing works, so nothing changes")
        XCTAssertEqual(box.stands.map(\.left), [50])
        tell(working: true)
        XCTAssertEqual(look(after: 0), 2)
        XCTAssertEqual(look(after: 9 * minute), 2)
        XCTAssertEqual(look(after: minute), 3)
        tell(working: false)
        XCTAssertEqual(look(after: 10 * minute), 4, "once after")
        XCTAssertEqual(look(after: hour), 4)
        // Its turn hits the limit: asked at once, and again as it starts over.
        box.reading = Reading(at: box.now, windows: [Window(used: 100, resetsAt: box.now + 2 * hour, lengthMs: 5 * hour)])
        reader.hurry(.claude)
        XCTAssertEqual(look(after: 0), 5)
        XCTAssertEqual(box.stands.map(\.stage), [.out])
        XCTAssertEqual(look(after: hour), 5)
        box.reading = Reading(at: box.now, windows: [week(50, resetsIn: 3 * day)])
        XCTAssertEqual(look(after: hour + minute), 6)
        XCTAssertEqual(said(box.reports), ["claude_out start 0", "claude_out end"])
        tell(working: false, on: false)
        reader.lookNow()
        XCTAssertEqual(box.stands, [], "off, it knows nothing")
        XCTAssertFalse(reader.reading)
    }

    /// Codex's is read unless you say no; Claude's once Boop runs your
    /// Claude Code anyway, or you say so.
    func testWhoseLimitsAreRead() throws {
        var s = AppSettings()
        XCTAssertTrue(s.readsLimits(.codex))
        XCTAssertFalse(s.readsLimits(.claude))
        s.writer = .claude
        XCTAssertTrue(s.readsLimits(.claude))
        s.setReadsLimits(.claude, false)
        s.setReadsLimits(.codex, false)
        let back = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(s))
        XCTAssertFalse(back.readsLimits(.claude))
        XCTAssertFalse(back.readsLimits(.codex))
    }

    // MARK: Where it's said

    func testBoopAnswersHowMuchIsLeft() {
        let claude = stands(week(92, resetsIn: 12 * hour))!
        var codex = claude
        (codex.agent, codex.left, codex.stage) = (.codex, 60, nil)
        func ask(_ words: String, _ limits: [LimitsSource.Standing]) -> String? { StatusReply.answer([], words: words, at: now, limits: limits).sign }
        XCTAssertEqual(ask("how much claude is left?", [claude, codex]), "claude: 8% left")
        XCTAssertEqual(ask("what's my usage?", [claude, codex]), "claude 8% codex 60%")
        XCTAssertEqual(ask("what's the codex limit", [claude]), "i can't see that")
        for words in ["how much claude is left?", "what's my usage?"] { XCTAssertEqual(RulesDecision.Words.reading(words), .init(reply: "status", tags: ["limits"], miss: "dunno"), words) }
        XCTAssertFalse(RulesDecision.Words.reading("how much is left to do?").tags.contains("limits"))
    }

    func testTheNewsOfALimitShowsOnce() {
        let low = stands(week(92, resetsIn: 12 * hour))!, t = Date(timeIntervalSince1970: 1_797_000_000)
        var news = AgentNews(), out = low
        out.stage = .out
        news.take(limits: [low], at: t)
        XCTAssertEqual(MenuBarPill.now([], news: news, listening: false, limits: [low], stack: false, at: t)?.words, "Claude has 8% left")
        XCTAssertNil(MenuBarPill.now([], news: news, listening: false, limits: [low], stack: true, at: t), "the stack says it")
        var later = low
        (later.left, later.resetsAt) = (7, low.resetsAt + 1000)
        news.take(limits: [later], at: t.addingTimeInterval(AgentNews.limitFor))
        XCTAssertNil(news.limit(in: [later], at: t.addingTimeInterval(AgentNews.limitFor)))
        news.take(limits: [out], at: t)
        XCTAssertNil(news.limit(in: [out], at: t), "the turn that hit it has said so")
    }

    // MARK: Signed out

    @MainActor func testSignedOutIsSaidOnceForAll() throws {
        let rig = CoreRig()
        for id in ["a", "b"] { rig.send(.turnStart, session: id) }
        for id in ["a", "b"] { rig.send(.turnFailed, session: id, error: "auth") }
        func list() -> [SessionSummary] { rig.core.sessionList(at: rig.now) }
        XCTAssertEqual(list().filter(\.needsYou).count, 1)
        let one = try XCTUnwrap(list().first(where: \.needsYou))
        XCTAssertEqual(one.callsYou, "Claude can’t get in")
        XCTAssertEqual(one.ask, "Its account needs a look")
        XCTAssertNil(one.news)
        XCTAssertEqual(StackPlaces(list()).shown.first?.key, one.key)
        XCTAssertEqual(MenuBarPill.now(list(), news: AgentNews(), listening: false, stack: false)?.words, "Claude can’t get in")
        rig.core.putOffSignIn(.claude)
        XCTAssertEqual(list().filter(\.needsYou).count, 0)
        XCTAssertEqual(list().map { $0.doing(at: one.finish!.at) }, ["Can’t get in", "Can’t get in"])
        rig.send(.turnStart, session: "b")
        rig.send(.turnFailed, session: "b", error: "auth")
        XCTAssertEqual(list().filter(\.needsYou).count, 0, "put off")
        rig.send(.turnStart, session: "b")
        rig.send(.turnEnd, session: "b")
        rig.send(.turnStart, session: "b")
        rig.send(.turnFailed, session: "b", error: "auth")
        XCTAssertEqual(list().filter(\.needsYou).count, 1, "in, and out again")
        XCTAssertEqual(rig.core.endings.values.map(\.kind).filter { $0 == "f" }, [], "stopped, on the board too: nothing failed")
    }

    /// On the board it looks at you and says who, with no upset in it.
    @MainActor func testSignedOutIsNoFailureOnTheBoard() throws {
        let rig = InviteRig()
        let finish = Event(at: 0, source: .claude, type: .turn, phase: .end, specificType: "StopFailure", data: ["outcome": "failed", "error": "auth"])
        let facts: [String: JSONValue] = ["outcome": "stopped", "error": "auth", "mode": "work", "length_ms": .int(minute), "length": "short"]
        rig.who = Moment.Who(agent: "claude", thread: "checkout")
        rig.run(finish, facts, face: "sad")
        let m = try XCTUnwrap(rig.sent.first)
        XCTAssertEqual(rig.sent.count, 1)
        XCTAssertEqual(m.mood, "curious")
        XCTAssertEqual(m.sign, "Claude can't get in")
        XCTAssertNil(m.who)
        XCTAssertNil(m.outcome)
        XCTAssertNil(m.anim)
        XCTAssertEqual(m.say?.takes ?? [], [])
        XCTAssertNil(MoodOutput.provocation(finish, facts: facts))
        XCTAssertEqual(Narration.finish("stopped", facts, agent: "Claude", on: " on checkout").cause, "Claude can't get into its account on checkout.")
    }

    /// Pins `MomentRule.cutOff`: a limit, a busy server or a lost line is
    /// a sorry face for a moment, its own sign and caption, and no upset.
    @MainActor func testCutOffIsNoFailureOnTheBoard() throws {
        let finish = Event(at: 0, source: .claude, type: .turn, phase: .end, specificType: "StopFailure", data: ["outcome": "failed"])
        for (error, sign, cause) in [("rate_limit", "Claude hit its limit", "Claude hit its limit on checkout."),
                                     ("overloaded", "Claude: too busy. Aw.", "Claude's servers were too busy on checkout."),
                                     ("api_error", "Claude got cut off. Aw.", "Claude's servers had an error on checkout."),
                                     ("timeout", "Claude heard nothing back", "Claude's servers didn't answer on checkout."),
                                     ("network", "Claude lost the line", "Claude lost its connection on checkout.")] {
            let rig = InviteRig()
            let facts: [String: JSONValue] = ["outcome": "stopped", "error": .string(error), "mode": "work", "length_ms": .int(40 * minute), "length": "very long"]
            rig.run(finish, facts, face: "grumpy")
            let m = try XCTUnwrap(rig.sent.first, error)
            XCTAssertEqual(m.mood, "sad", error)
            XCTAssertEqual(m.sign, sign)
            XCTAssertNil(m.anim, error)
            XCTAssertEqual(m.say?.takes ?? [], [], error)
            XCTAssertNil(MoodOutput.provocation(finish, facts: facts), error)
            XCTAssertEqual(Narration.finish("stopped", facts, agent: "Claude", on: " on checkout").cause, cause)
        }
        XCTAssertNil(MomentRule.cutOff(["outcome": "failed", "error": "context_limit"]), "the agent's own")
        XCTAssertNil(MomentRule.cutOff(["result": "failed", "error": "timeout"]), "a command's error, not a turn's")
    }

    // MARK: The first line of the reply

    func testTheFirstLine() {
        XCTAssertEqual(TurnDigest.firstLine("## Summary\n\n**Paying** works again, and `cart.ts` has a test.\nMore."), "Paying works again, and cart.ts has a test.")
        XCTAssertEqual(TurnDigest.firstLine("```\nlet x = 1\n```\n| a | b |\nIt builds."), "It builds.")
        XCTAssertEqual(TurnDigest.firstLine("# All done"), "All done")
        XCTAssertNil(TurnDigest.firstLine("```\ncode\n```"))
        let secret = "sk-ant-api03-" + String(repeating: "aB3", count: 20)
        XCTAssertFalse(TurnDigest.firstLine("The key is \(secret) now")?.contains(secret) ?? true)
    }

    @MainActor func testTheAgentsOwnCardComesFirst() {
        let rig = CoreRig()
        rig.send(.turnStart)
        rig.send(.turnEnd)
        let key = rig.core.sessions.keys.first!
        rig.core.lastWords("Paying works again.", of: key)
        XCTAssertEqual(rig.core.sessionList(at: rig.now)[0].finish?.said, "Paying works again.")
        rig.core.lastWords("Another.", of: key)
        XCTAssertEqual(rig.core.sessionList(at: rig.now)[0].finish?.said, "Paying works again.", "the first words stand")
    }

    /// With no writer, a hook's last message still gets its line, which
    /// stays out of the transcript.
    @MainActor func testTheFirstLineComesFromTheHook() throws {
        let clock = VirtualClock(now)
        let runtime = try makeRuntime(clock: clock)
        try runtime.start()
        defer { runtime.stop() }
        func hook(_ name: String, message: String? = nil) throws {
            var line = HookLine(agent: "claude", hook: name, session: "s1", ts: clock.now)
            line.message = message
            if name == "UserPromptSubmit" { line.prompt = "fix the checkout" }
            runtime.home.sync { runtime.hook(line, received: clock.now) }
            clock.now += 5000
        }
        try hook("UserPromptSubmit")
        try hook("Stop", message: "Checkout takes cards again.\nAnd more.")
        XCTAssertEqual(runtime.home.sync { runtime.core.sessionList(at: clock.now).first?.finish?.said }, "Checkout takes cards again.")
        let kept = logged(runtime, clock) { (e: Event) -> Bool in String(describing: e.data).contains("takes cards") }
        XCTAssertEqual(kept.count, 0)
    }
}
