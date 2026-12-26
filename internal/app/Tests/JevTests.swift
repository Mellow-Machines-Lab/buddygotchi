import AgentHooks
import Foundation
import MellowHarness
import XCTest
@testable import BoopDevKit
@testable import BoopKit

/// Jev as the decision model (`JevDecision`), with a made-up server in the
/// network's place: what goes out, what comes back, and what stays the
/// rules' when it's late, down or unsure (`PageBrain`).
final class JevTests: XCTestCase, HeadlessRig {
    var dir: URL!
    override func setUpWithError() throws { try makeDir("jev") }
    override func tearDownWithError() throws { removeDir() }

    /// A made-up server: keeps what it's sent, and answers each question
    /// with `picks`, else its first choice, all at `p`.
    final class Server: @unchecked Sendable {
        private let lock = NSLock()
        private var kept: [URLRequest] = []
        var picks: [String: String] = [:], p = 0.9, status = 200, waits: Duration = .zero
        var requests: [URLRequest] { lock.withLock { kept } }
        var bodies: [[String: JSONValue]] { requests.map { Shapes.fields($0.httpBody ?? Data()) ?? [:] } }

        func jev(_ told: @escaping @Sendable (JevDecision.Request) -> Void = { _ in }) -> JevDecision {
            JevDecision(key: "made-up", send: { request in
                self.lock.withLock { self.kept.append(request) }
                if self.waits > .zero { try await Task.sleep(for: self.waits) }
                guard self.status == 200 else { return (Data(#"{"detail":"PRIVATE"}"#.utf8), self.status) }
                let asked = Shapes.fields(request.httpBody ?? Data())?["questions"]?.object ?? [:]
                let answers = asked.mapValues { q -> Any in
                    let options = (q.object?["criteria"]?.object ?? [:]).keys.sorted()
                    return ["type": "choice", "choice": options[0], "confidence": self.p, "probabilities": [options[0]: self.p]] as [String: Any]
                }.merging(self.picks.filter { asked[$0.key] != nil }.mapValues {
                    ["type": "choice", "choice": $0, "confidence": self.p, "probabilities": [$0: self.p]] as [String: Any]
                }) { $1 }
                let reply: [String: Any] = ["model": "jev-1.16.0", "answers": answers, "usage": ["input_tokens": 1200, "output_tokens": 9]]
                return (try JSONSerialization.data(withJSONObject: reply), 200)
            }, told: told)
        }
    }

    static let log = Transcript.log()

    /// The questions of a moment, and what the rules and `model` make of them.
    func ask(_ brain: PageBrain, _ e: Event, _ questions: [Question], deadline: Duration = .milliseconds(1500)) async throws -> (answers: Answers, by: String) {
        let call = brain.reading(now: e, log: Self.log.view(now: e.at))
        let answers = try await call.answer(state: "", questions: questions, deadline: deadline)
        return (answers, call.id)
    }

    func rules(_ line: String = "You poked Boop.") throws -> RulesDecision {
        let words = try PageBuilder.Words(steering: RuntimeTests.steering, pack: .active, time: utc, wall: { $0 }, line: { _ in Line(line) })
        return RulesDecision(seed: 7, facts: { _ in [:] }, mood: { _, _ in ("calm", 1) }, words: words)
    }

    func event(_ type: Event.Kind, _ name: String, _ data: [String: JSONValue] = [:]) -> Event { DecisionTests.event(type, nil, name, data) }

    static let mood = Question(key: "mood", text: "Which mood?", about: "x", judgeBy: "y", options: [Option("calm", "At rest."), Option("happy", "Up.", notFor: "A loss.")])
    static func reply(_ names: [String] = ["yes", "no", "huh", "thanks", "status", "hush"]) -> Question {
        Question(key: MomentOutput.replyKey, text: "What reply?", about: "x", judgeBy: "y", options: names.map { Option($0, $0) })
    }

    /// The request asks for one version by name, with the decision's page
    /// and the questions; the answer is used, and says who gave it.
    func testJevAnswersFromThePage() async throws {
        let server = Server(), told = Kept<JevDecision.Request>()
        server.picks = ["mood": "happy"]
        let got = try await ask(PageBrain(server.jev { told.add($0) }, rules: rules()), event(.poke, "tap"), [Self.mood])
        XCTAssertEqual(got.answers["mood"]?.choice, "happy")
        XCTAssertEqual(got.by, "rules+jev:jev-1.16.0:mood")
        XCTAssertEqual(server.requests.count, 1)
        let request = try XCTUnwrap(server.requests.first), body = try XCTUnwrap(server.bodies.first)
        XCTAssertEqual(request.url?.absoluteString, "https://api.typesafe.ai/v1/systemone")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer made-up")
        XCTAssertEqual(Set(body.keys), ["model", "questions", "state"])
        XCTAssertEqual(body["model"]?.string, "jev-1.16.0")
        XCTAssertTrue(body["state"]?.string?.hasSuffix("JUST HAPPENED\nYou poked Boop.") == true)
        XCTAssertEqual(body["questions"]?.object?["mood"]?.object?["criteria"]?.object?["happy"], ["what": "Up.", "not_for": "A loss."])
        XCTAssertEqual(told.all.map(\.model), ["jev-1.16.0"])
        XCTAssertEqual(told.all.map(\.tokens), [1200])
    }

    /// Less sure than the decision needs (`Decision.floor`), the rule's
    /// answer stands; a decision with no floor takes any.
    func testAGuessLeavesTheRulesAnswer() async throws {
        let server = Server(), said = event(.said, "said", ["words": "good job, buddy"])
        server.picks = [MomentOutput.replyKey: "no", "mood": "happy"]
        server.p = 0.3
        let brain = try PageBrain(server.jev(), rules: rules())
        let guess = try await ask(brain, said, [Self.mood, Self.reply()])
        XCTAssertEqual(guess.answers[MomentOutput.replyKey]?.choice, "thanks", "the rules'")
        XCTAssertEqual(guess.answers["mood"]?.choice, "happy")
        XCTAssertEqual(guess.by, "rules+jev:jev-1.16.0:mood")
        server.p = 0.6
        let sure = try await ask(brain, said, [Self.reply()])
        XCTAssertEqual(sure.answers[MomentOutput.replyKey]?.choice, "no")
    }

    /// A question about the agents and a hush are the rules' to answer, and a
    /// check-in's sign, which may be a note from memory, never goes out.
    func testWhatIsTheRulesAloneIsNeverAsked() async throws {
        let server = Server()
        server.picks = [MomentOutput.replyKey: "yes"]
        let brain = try PageBrain(server.jev(), rules: rules())
        for (words, reply) in [("how are the tests?", "status"), ("be quiet", "hush")] {
            let got = try await ask(brain, event(.said, "said", ["words": .string(words)]), [Self.reply()])
            XCTAssertEqual(got.answers[MomentOutput.replyKey]?.choice, reply, words)
            XCTAssertEqual(got.by, "rules")
        }
        XCTAssertEqual(server.requests.count, 0, "nothing to ask, so nothing is sent")
        let sign = Question(key: Signs.questionKey, text: "Hold it up?", about: "x", judgeBy: "y",
                            options: [Option("none", "No."), Option("dentist at 4?", "Something it remembers: You see the dentist at 4.")])
        _ = try await ask(brain, event(.checkIn, "check_in"), [Self.mood, sign])
        XCTAssertEqual(server.bodies.map { $0["questions"]?.object?.keys.sorted() }, [["mood"]])
        let sent = try XCTUnwrap(server.requests.first?.httpBody)
        XCTAssertFalse(String(decoding: sent, as: UTF8.self).contains("dentist"))
    }

    /// Whether now is a time to ask you anything is the rules'. Where they
    /// would ask, the model picks which ask; where they wouldn't, it isn't asked.
    func testTheRulesSayWhetherToAsk() throws {
        let done = DecisionTests.event(.turn, .end, "Stop", ["outcome": "done"])
        let q = Question(key: Actions.questionKey, text: "Ask?", about: "x", judgeBy: "y",
                         options: [Option(Actions.none, "No."), Option("high five", "A high five.")])
        // Free, a big win asks on some rolls and not on others; busy, on none.
        for (busy, some) in [(false, Set([true, false])), (true, [true])] {
            let kept = Set((UInt64(0)..<40).map { seed -> Bool in
                let rules = RulesDecision(seed: seed, facts: { _ in ["outcome": "done", "length": "long", "length_ms": 720_000, "tools": 40] },
                                          mood: { _, _ in ("proud", 1) }, standing: { _ in var s = Feelings.Standing(); s.busy = busy; return s })
                let page = rules.pages.page(for: done, Self.log.view(now: done.at)), call = rules.call(page)
                let keeps = Decision.ask.rulesOnly(q, page, call)
                if Decision.ask.rule(call, q)?.choice == Actions.none { XCTAssertTrue(keeps, "the rules ask nothing, so nobody does") }
                return keeps
            })
            XCTAssertEqual(kept, some, busy ? "busy" : "free")
        }
    }

    /// Late, refused or broken, it costs nothing but its answer, and nothing
    /// of what a server says is kept but the status.
    func testLateOrFailingTheRulesStand() async throws {
        let rules = try await rules().reading(now: event(.poke, "tap"), log: Self.log.view(now: 1)).answer(state: "", questions: [Self.mood], deadline: .seconds(1))
        for (status, waits) in [(200, 2000), (500, 0), (401, 0)] {
            let server = Server(), notes = Kept<String>()
            server.status = status
            server.waits = .milliseconds(waits)
            let begun = ContinuousClock.now
            let got = try await ask(PageBrain(server.jev(), rules: self.rules(), log: { notes.add($0) }), event(.poke, "tap"), [Self.mood], deadline: .milliseconds(500))
            XCTAssertEqual(got.answers["mood"], rules["mood"])
            XCTAssertEqual(got.by, "rules")
            XCTAssertLessThan(ContinuousClock.now - begun, .milliseconds(500), "in time for the pass")
            XCTAssertEqual(notes.all.count, 1)
            XCTAssertFalse(notes.all.joined().contains("PRIVATE"))
        }
    }

    /// Down, it isn't asked at every moment: three failures in a row, or one
    /// refusal, and it rests for five minutes; then it's tried again.
    func testAModelThatIsDownRests() async throws {
        let server = Server(), clock = Kept<Duration>(), start = ContinuousClock.now
        let brain = try PageBrain(server.jev(), rules: rules(), now: { start + clock.all.reduce(.zero, +) })
        func poke() async throws -> String { try await ask(brain, event(.poke, "tap"), [Self.mood], deadline: .milliseconds(500)).by }
        server.status = 400
        for _ in 1...5 { _ = try await poke() }
        XCTAssertEqual(server.requests.count, 3, "three failures, then none")
        clock.add(.seconds(301))
        _ = try await poke()
        _ = try await poke()
        XCTAssertEqual(server.requests.count, 4, "still down: one try, and it rests again")
        server.status = 200
        clock.add(.seconds(301))
        for _ in 1...2 { let by = try await poke(); XCTAssertEqual(by, "rules+jev:jev-1.16.0:mood") }
        server.status = 401
        for _ in 1...3 { _ = try await poke() }
        XCTAssertEqual(server.requests.count, 7, "a key that's refused is refused once")
    }

    /// Nothing private is in a request, whole: the page and each choice. What
    /// you say to Boop is, and the project's folder name.
    func testNothingPrivateGoesOut() async throws {
        let server = Server(), clock = VirtualClock(PageTemplateTests.start)
        try Runtime.setUp(stateDir: dir, name: "Boop", seed: 1)
        var options = Runtime.Options(stateDir: dir, socketPath: dir.appendingPathComponent("b.sock").path, link: nil, steering: RuntimeTests.steering)
        options.decisionModel = server.jev()
        options.devLines = true
        options.seed = 1
        options.time = utc
        options.clock = { clock.now }
        options.wallClock = { clock.now }
        options.advance = { clock.now += $0 }
        let runtime = try Runtime(options)
        try runtime.start()
        defer { runtime.stop() }
        func hook(_ name: String, tool: String? = nil, prompt: String? = nil, message: String? = nil) {
            runtime.home.sync {
                runtime.hook(HookLine(agent: "claude", hook: name, session: "s1", cwd: "/Users/zebra/src/shop", tool: tool, toolUseID: tool,
                                      message: message, prompt: prompt, ts: clock.now), received: clock.now)
            }
            eventually("the pass") { runtime.home.sync { runtime.harness.idle } }
        }
        dev(runtime, #"{"dev":"presence","idle_ms":0,"key_idle_ms":0}"#)
        hook("UserPromptSubmit", prompt: "This is still broken!! Fix the zebra invoice in zebra.swift")
        hook("PreToolUse", tool: "Bash")
        dev(runtime, #"{"dev":"advance","ms":300000}"#)
        hook("PostToolUse", tool: "Bash")
        hook("Stop", message: "I fixed the zebra total. Shall I push?")
        dev(runtime, #"{"dev":"said","words":"what a lovely day"}"#)
        eventually("the pass") { runtime.home.sync { runtime.harness.idle } }
        let sent = server.requests.map { String(decoding: $0.httpBody ?? Data(), as: UTF8.self) }
        XCTAssertGreaterThan(sent.count, 2)
        for body in sent { XCTAssertFalse(body.contains("zebra"), "a prompt, a file, an agent's words or your user name went out") }
        XCTAssertTrue(sent.contains { $0.contains("what a lovely day") }, "your words to Boop do")
    }

    func testTheKeyComesFromTheEnvironmentAlone() {
        XCTAssertNil(JevDecision.key(environment: [:]))
        XCTAssertNil(JevDecision.key(environment: ["BOOP_JEV_KEY": " \n"]))
        XCTAssertEqual(JevDecision.key(environment: ["BOOP_JEV_KEY": " k\n"]), "k")
    }

    /// Not wired in: no launch has a decision model but the rules.
    func testNoLaunchHasJev() {
        XCTAssertNil(Runtime.Options(stateDir: dir, socketPath: "", link: nil, steering: RuntimeTests.steering).decisionModel)
    }
}

/// What a test's closures were told, in order.
final class Kept<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var kept: [T] = []
    func add(_ value: T) { lock.withLock { kept.append(value) } }
    var all: [T] { lock.withLock { kept } }
}
