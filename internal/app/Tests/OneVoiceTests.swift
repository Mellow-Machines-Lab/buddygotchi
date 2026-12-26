import AgentHooks
import Foundation
import MellowHarness
import XCTest
@testable import BoopDevKit
@testable import BoopKit

/// One voice (`Runtime.oneVoice`, `MomentOutput.oneVoice`): where the writer
/// speaks aloud, the rules keep the face, the move and the rest, at once,
/// and leave every word and sound of Boop's voice to the writer, which they
/// wake instead. Off, the rules speak as they always did.
final class OneVoiceTests: XCTestCase {
    typealias Facts = [String: JSONValue]

    /// The react output on its own, in one voice or not, with what it left to the writer.
    @MainActor final class Rig {
        let rig = InviteRig()
        var left: [MomentOutput.Withheld] = []
        var react: MomentOutput { rig.react }

        /// `asks` false: the feelings only offer the palm, never ask it,
        /// so no win here is a high five worded by the writer.
        init(oneVoice: Bool, spoken: Int = 3, asks: Bool = true) {
            rig.inviting()
            if !asks {
                // Not the very first ask, which is always asked whole.
                rig.ledger?.asked = 1
                react.inviting?.step = { _, _ in .offer }
            }
            var n = Normals.opening(day: "2026-12-24", Normals())
            n.days[0].spoken = spoken
            react.remarking = MomentOutput.Remarking(normals: { n }, minutes: { _ in 0 })
            react.oneVoice = { oneVoice }
            react.toWriter = { [unowned self] in left.append($0) }
        }

        @discardableResult
        func run(_ e: Event, _ facts: Facts, face: String = "happy") -> OutputResult? { rig.run(e, facts, face: face) }
        var sent: [Moment] { rig.sent }
    }

    static func takes(_ moments: [Moment]) -> [Recording] { moments.flatMap { $0.say?.takes ?? [] } }

    static func poke(_ at: Int64) -> Event { Event(at: at, source: .device, type: .poke, specificType: "input") }

    /// A long win: off, a take and an aside on the finish; in one
    /// voice, the same finish, face and invite at once, with no take, no
    /// words on the sign and no payoff word, and the writer is woken once.
    @MainActor func testOneVoiceKeepsTheFaceAndLeavesTheWords() throws {
        let facts = AsidesTests().win(minutes: 20)
        let off = Rig(oneVoice: false), on = Rig(oneVoice: true)
        off.run(AsidesTests.finish, facts)
        let result = try XCTUnwrap(on.run(AsidesTests.finish, facts))
        XCTAssertFalse(Self.takes(off.sent).isEmpty, "off: the rules speak")
        XCTAssertTrue(off.left.isEmpty)
        XCTAssertEqual(on.sent.count, 1, "one Moment")
        let finish = try XCTUnwrap(on.sent.first), was = try XCTUnwrap(off.sent.first)
        XCTAssertEqual([finish.anim, finish.mood, finish.outcome?.rawValue], [was.anim, was.mood, was.outcome?.rawValue])
        XCTAssertEqual(finish.loops, was.loops)
        XCTAssertEqual(finish.say?.takes, [], "a say with no take, as a reaction always has")
        XCTAssertEqual(finish.voice, .nothing)
        XCTAssertNil(finish.sign)
        XCTAssertEqual(finish.invite?.pose, .palm, "the high five is still asked")
        XCTAssertNil(finish.invite?.say, "but its payoff says no word")
        XCTAssertEqual(on.left.map(\.routine), [false])
        XCTAssertEqual(on.left.first?.about.seq, AsidesTests.finish.seq)
        XCTAssertEqual(result.facts["takes"], .array([]))
        XCTAssertFalse(result.message.contains("said"), result.message)
    }

    /// Another agent's finish that matters leaves its words to the writer as
    /// the front agent's does; a routine one is a nod, and wakes nothing.
    @MainActor func testAnotherAgentsFinishThatMattersWakesTheWriter() throws {
        let rig = Rig(oneVoice: true)
        rig.rig.who = Moment.Who(agent: "codex", thread: "docs")
        rig.react.front = { _ in false }
        rig.run(AsidesTests.finish, AsidesTests().win(minutes: 3))
        XCTAssertEqual(rig.left, [])
        XCTAssertNil(rig.sent.last?.anim)
        rig.run(AsidesTests.finish, AsidesTests().win(minutes: 20))
        XCTAssertEqual(rig.left.map(\.routine), [false])
        XCTAssertEqual(rig.sent.last?.anim, "task_complete")
        XCTAssertEqual(rig.sent.last?.who?.thread, "docs")
    }

    /// The writer is told whose finish it is when that agent isn't in front,
    /// and nothing more when it is.
    func testTheWriterIsToldWhichAgentFinished() throws {
        let clock = VirtualClock(harnessT0)
        let stub = LineWriterTests.Stub([.success(#"{"say": ""}"#), .success(#"{"say": ""}"#), .success(#"{"say": ""}"#)])
        let run = try runtime(stub, speech: true, clock: clock)
        defer { run.stop() }
        try start(run, speech: true)
        func send(_ session: String, _ hook: String, tool: String? = nil) {
            run.hook(HookLine(agent: "claude", hook: hook, session: session, cwd: "/tmp/" + session, tool: tool,
                              prompt: hook == "UserPromptSubmit" ? "next one" : nil, ts: clock.now), received: clock.now)
        }
        run.home.sync {
            send("docs", "UserPromptSubmit")
            send("docs", "PostToolUse", tool: "Edit")
            clock.now += 19 * 60_000
            send("infra", "UserPromptSubmit")
            send("infra", "PostToolUse", tool: "Edit")
            clock.now += 60_000
            send("docs", "Stop")
        }
        settle(run)
        XCTAssertTrue(stub.texts.last?.contains(WriterAnswer.another(agent: "claude", thread: "docs")) == true, stub.texts.last ?? "")
        clock.now += 60_000
        run.home.sync { send("infra", "PostToolUse", tool: "Edit") }
        clock.now += 15 * 60_000
        let woken = stub.texts.count
        run.home.sync { send("infra", "Stop") }
        settle(run)
        XCTAssertGreaterThan(stub.texts.count, woken)
        XCTAssertFalse(stub.texts.last?.contains("not the agent on the screen") == true, stub.texts.last ?? "")
    }

    /// A win Boop cheers at leaves its words to the writer each time, inside
    /// the routine rest and on a faded day too, and starts no rest: the
    /// speaking head paces it. A small win is routine, by the routine rule;
    /// a third failed check always wakes. None says a word of the rules'.
    /// (Its palm is only offered: a high five asked is never routine.)
    @MainActor func testACheerWakesTheWriterAndTheRoutineNowAndThen() throws {
        let cheer = AsidesTests().win(minutes: 6), small = AsidesTests().win(minutes: 0)
        for spoken in [3, 100_000] {
            let on = Rig(oneVoice: true, spoken: spoken, asks: false)
            on.react.lastRoutineSaidAt = AsidesTests.finish.at - 10 * 60_000
            let result = on.run(AsidesTests.finish, cheer)
            XCTAssertEqual(on.left.map(\.routine), [false], "\(spoken) said today")
            XCTAssertNotEqual(result?.facts[MomentOutput.routineSaidFact], true)
            XCTAssertEqual(Self.takes(on.sent), [], "no word of the rules'")
            XCTAssertNotNil(on.sent.first?.anim)
        }
        // A small win ten minutes after a routine one: the face only, no wake.
        let resting = Rig(oneVoice: true, asks: false)
        resting.react.lastRoutineSaidAt = AsidesTests.finish.at - 10 * 60_000
        resting.run(AsidesTests.finish, small)
        XCTAssertEqual(resting.left, [])
        XCTAssertEqual(Self.takes(resting.sent), [], "and not the win's one word either")
        // Only a small win that will get words starts the rest: one the
        // speaking head keeps quiet at mustn't silence the next.
        for speaks in [true, false] {
            let first = Rig(oneVoice: true, asks: false)
            first.react.writerSpeaks = { _, _ in speaks }
            let result = first.run(AsidesTests.finish, small)
            XCTAssertEqual(first.left.map(\.routine), [true])
            XCTAssertEqual(result?.facts[MomentOutput.routineSaidFact] == true, speaks)
        }
        // A third failed check is no routine: it wakes the writer inside the rest.
        let third = Rig(oneVoice: true)
        third.react.lastRoutineSaidAt = AsidesTests.check.at - 60_000
        third.run(AsidesTests.check, AsidesTests().check("failed", before: 2), face: "annoyed")
        XCTAssertEqual(third.left.map(\.routine), [false])
        XCTAssertEqual(Self.takes(third.sent), [])
    }

    /// Your answer to an agent's request is no routine moment: in one
    /// voice it wakes the writer for its thanks even inside the routine's
    /// rest, with the thanks take the rules picked (Standard's line), and
    /// the wake keeps the thanks short. It starts no routine rest.
    @MainActor func testInOneVoiceYourAnswerGetsItsThanks() throws {
        var end = Event(at: 5000, source: .claude, type: .needsYou, phase: .end, specificType: "PermissionRequest", session: "s1",
                        data: ["agent": "claude", "outcome": "done"])
        end.seq = AsidesTests.check.seq
        let on = Rig(oneVoice: true)
        on.react.lastRoutineSaidAt = end.at - 10 * 60_000
        let result = on.run(end, ["quick": true], face: "pleased")
        XCTAssertNotNil(on.sent.first?.clip, "the nod or bow still plays")
        XCTAssertEqual(Self.takes(on.sent), [], "its words are the writer's")
        XCTAssertEqual(on.left.map(\.routine), [false], "an answer is no routine")
        XCTAssertEqual(on.left.first?.takes.count, 1, "with the thanks take the rules picked")
        XCTAssertNotEqual(result?.facts[MomentOutput.routineSaidFact], true)
        XCTAssertEqual(on.react.lastRoutineSaidAt, end.at - 10 * 60_000)
        let wake = WriterAnswer.voiced(end, facts: ["quick": true], name: "Pip", routine: false)
        XCTAssertEqual(wake, "the person just answered an agent that was waiting on them. " + WriterAnswer.thanks)
        let slow = WriterAnswer.voiced(end, facts: ["quick": false, TranscriptView.waitedFact: 360_000], name: "Pip", routine: false)
        XCTAssertEqual(slow, "the person just answered an agent that was waiting on them, after 6 minutes. " + WriterAnswer.thanks)
    }

    /// A poke: off, "Hey!"; in one voice, the face alone and a wake, then
    /// the touch's own rest holds the next.
    @MainActor func testAPokeIsAReflexForTheWriter() throws {
        let off = Rig(oneVoice: false)
        off.run(Self.poke(1000), [:], face: "curious")
        XCTAssertEqual(Self.takes(off.sent).map { $0.says(.poked) }, [true])
        let on = Rig(oneVoice: true)
        on.run(Self.poke(1000), [:], face: "curious")
        XCTAssertEqual(Self.takes(on.sent), [])
        XCTAssertEqual(on.sent.count, 1, "the face still plays")
        XCTAssertEqual(on.left.count, 1)
        on.run(Self.poke(5000), [:], face: "curious")
        XCTAssertEqual(on.left.count, 1, "a run of pokes is one moment")
        let wake = WriterAnswer.voiced(Self.poke(1000), facts: [:], name: "Pip", routine: false)
        XCTAssertEqual(wake, "the person poked Pip, once, to say hi. " + WriterAnswer.reflex)
    }

    /// The poke that turns a run, into play or into fed up, says its
    /// recorded word at once, as it does with no writer.
    @MainActor func testThePokeThatTurnsARunSpeaksAtOnce() throws {
        for (mood, fact) in [("calm", Fact.pokedPlay), (MomentRule.cross, .pokedLots)] {
            let on = Rig(oneVoice: true)
            on.rig.mood = mood
            for n in 1...4 {
                on.run(Self.poke(Int64(n) * 700), ["in_a_row": .int(Int64(n)), "seconds": .int(Int64(n))], face: "grumpy")
            }
            let said = on.sent.map { Self.takes([$0]) }
            XCTAssertEqual(said.map(\.isEmpty), [true, true, false, true], mood)
            XCTAssertTrue(said[2].contains { $0.says(fact) }, "\(mood): \(said[2].map(\.text))")
            XCTAssertFalse(on.left.contains { $0.about.at == 2100 }, "and its words aren't left to the writer")
        }
    }

    /// The wake at a run says which it is, so the line fits the face.
    func testAWakeSaysWhetherTheRunIsPlay() {
        let poke = Self.poke(1000), third: Facts = ["in_a_row": 3]
        XCTAssertEqual(WriterAnswer.run(poke, facts: third, mood: "calm", name: "Pip"), "Pip only plays at being hurt: it is a game to it")
        XCTAssertEqual(WriterAnswer.run(poke, facts: third, mood: MomentRule.cross, name: "Pip"), "Pip means it: it has had enough")
        XCTAssertNil(WriterAnswer.run(poke, facts: ["in_a_row": 2], mood: "calm", name: "Pip"))
        XCTAssertNil(WriterAnswer.run(AsidesTests.finish, facts: [:], mood: "calm", name: "Pip"))
    }

    /// A status sign isn't Boop's words: a fix's "fixed" with its XP stays.
    @MainActor func testAStatusSignStays() throws {
        let on = Rig(oneVoice: true)
        on.react.earned = { _ in (.fixes, 5) }
        on.run(AsidesTests.check, AsidesTests().check("ok", before: 2))
        XCTAssertEqual(on.sent.first?.sign, MomentOutput.fixedSign("tests"))
        XCTAssertEqual(on.sent.first?.xp, 5)
        XCTAssertEqual(Self.takes(on.sent), [])
        XCTAssertEqual(on.left.count, 1, "a fix spoke, so the writer is woken")
    }

    /// A resting writer (after trouble) is no voice:
    /// the rules keep theirs meanwhile.
    func testAWriterAtRestIsNoVoice() {
        let writer = LineWriter(tool: .claude, writer: LineWriterTests.writer { _ in nil })
        XCTAssertFalse(writer.resting(at: 0))
        let done = DispatchSemaphore(value: 0)
        writer.wake(at: 0, LineWriterTests.prompt()) { _ in done.signal() }
        XCTAssertEqual(done.wait(timeout: .now() + 5), .success)
        XCTAssertTrue(writer.resting(at: 1000), "no tool found: it rests")
        XCTAssertFalse(writer.resting(at: LineWriter.restMs + 1))
    }

    // MARK: Through the runtime

    private let dir = URL(fileURLWithPath: "/tmp/boop-ov-\(UUID().uuidString.prefix(8))")

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    /// A Lively runtime that thinks with `stub`, its speech written to a
    /// folder: with `speech`, a key, so the writer's line is said in live
    /// speech; with none, the recorded takes say it. One voice either way.
    private func runtime(_ stub: any WriterSession, speech: Bool, clock: VirtualClock, link: FakeTransport? = nil, log: Lines? = nil,
                         readiness: (@Sendable (WriterTool) -> WriterReadiness?)? = nil, tier: Tier = .lively) throws -> Runtime {
        try Runtime.setUp(stateDir: dir, name: "Pip")
        try AppSettings.update(in: dir) { $0.writer = tier == .lively ? .claude : nil }
        let steering = try Steering(directory: CharacterPack.active.directory.appendingPathComponent("steering"))
        var options = Runtime.Options(stateDir: dir, socketPath: dir.appendingPathComponent("unused").path, link: link, steering: steering)
        options.readSpeechKey = { _ in speech ? "a-key" : nil }
        options.speechFolder = dir.appendingPathComponent("speech")
        options.writerSession = { _, _, _ in stub }
        options.writerReadiness = readiness
        options.lineVectors = { nil }
        options.clock = { clock.now }
        options.wallClock = { clock.now }
        if let log { options.log = { log.add($0) } }
        return try Runtime(options)
    }

    /// The speech service, answered from here: a line's audio is a few
    /// bytes, written to the folder, and nothing leaves the Mac.
    final class Speech: URLProtocol, @unchecked Sendable {
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: [:])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data("mp3".utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
        override func stopLoading() {}
    }

    /// Starts `run` with its speech answered from here (`Speech`).
    private func start(_ run: Runtime, speech: Bool) throws {
        try run.start()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [Speech.self]
        let session = URLSession(configuration: config), card = try VoiceCard.load(steering: CharacterPack.active.directory.appendingPathComponent("steering"))
        run.home.sync { run.player.speaker = LiveSpeaker(card: card, key: { speech ? "a-key" : nil }, session: session) }
        settle(run)
    }

    private func settle(_ run: Runtime) {
        for _ in 0..<12 { run.home.sync {}; Thread.sleep(forTimeInterval: 0.05) }
        run.home.sync {}
    }

    /// Settles once no answer of the writer's is on its way: on a busy Mac
    /// one can take longer than a settle, and then lands after the test's
    /// clock has moved on, as if said later.
    private func answered(_ run: Runtime) {
        let answering = { run.home.sync { run.lineWriter }?.held(at: 0) == LineWriter.answering }
        repeat {
            eventually("the writer's answer", timeout: 10) { !answering() }
            settle(run)
        } while answering()
    }

    /// The rules' Moment for `e`: its record.
    private func ruled(_ run: Runtime, about e: Event?) -> Event? {
        run.home.sync {
            run.harness.log.events.last {
                $0.kind == Event.did && $0.action == MomentOutput.outputName && $0["by"]?.string != "mind" && $0["for"]?.int == e.map { Int64($0.seq) }
            }
        }
    }

    /// With no agent at work a poke wakes a sleeping Boop: an agent's
    /// prompt keeps it awake, so a poke is a plain poke.
    private func awake(_ run: Runtime, _ clock: VirtualClock) {
        run.home.sync {
            run.hook(HookLine(agent: "claude", hook: "UserPromptSubmit", session: "s1", cwd: "/tmp/proj", prompt: "carry on",
                              ts: clock.now), received: clock.now)
        }
        settle(run)
        clock.now += 1000
    }

    private func picked(_ run: Runtime, _ clock: VirtualClock) -> Event? {
        run.home.sync { run.run(run.pipeline.gesture("pickup", at: clock.now)) }
        settle(run)
        return run.home.sync { run.harness.log.events.last { $0.type == .gesture } }
    }

    /// You ask what is going on, in Lively: the face alone at once, the
    /// fact told to the writer, and its line the one answer. With no line, the
    /// status card shows after all, once. In Standard the card shows at once.
    func testAStatusQuestionGetsOneAnswer() throws {
        for (tier, answer) in [(Tier.lively, #"{"say": "babysitting claude", "face": "amused"}"#), (.lively, #"{"say": ""}"#), (.standard, #"{"say": ""}"#)] {
            try? FileManager.default.removeItem(at: dir)
            let clock = VirtualClock(harnessT0), stub = LineWriterTests.Stub([.success(answer), .success(answer), .success(answer)])
            let run = try runtime(stub, speech: true, clock: clock, tier: tier)
            defer { run.stop() }
            try start(run, speech: true)
            awake(run, clock)
            answered(run)
            clock.now += 20_000
            run.home.sync { run.run(run.pipeline.said("what are you working on right now", by: .app, at: clock.now)) }
            answered(run)
            let dids = run.home.sync { () -> [Event] in
                let said = run.harness.log.events.last { $0.type == .said }
                return run.harness.log.events.filter { $0.kind == Event.did && $0.about == said?.seq && $0.action == MomentOutput.outputName }
            }
            let cards = dids.filter { $0["sign"] != nil && $0["by"]?.string != "mind" }
            let writers = dids.filter { $0["by"]?.string == "mind" }
            if tier == .standard {
                XCTAssertEqual(cards.map { $0["by"]?.string }, ["brain"], "Standard's card, at once")
                continue
            }
            XCTAssertTrue(stub.texts.last?.contains("They ask what is going on. The fact: ") == true, stub.texts.last ?? "")
            if answer.contains("babysitting") {
                XCTAssertEqual(cards.count, 0, "no card beside the line")
                XCTAssertEqual(writers.map { $0["message"]?.string }, ["babysitting claude"])
            } else {
                XCTAssertEqual(cards.map { $0["by"]?.string }, ["rule"], "the card, since no line came")
                XCTAssertEqual(writers.count, 0)
            }
        }
    }

    /// The same with the Mac at volume 0, whatever you say: the writer's line
    /// is on the sign, so the rules' own sign ("no idea!") waits, and shows
    /// only when no line comes. A hush is answered at once.
    func testMutedYourWordsGetOneAnswer() throws {
        for (words, line) in [("what's your name?", "mochi. obviously"), ("what's your name?", ""), ("shh", "fine")] {
            try? FileManager.default.removeItem(at: dir)
            let answer = Result<String, WriterError>.success(#"{"say": "\#(line)"}"#)
            let clock = VirtualClock(harnessT0), stub = LineWriterTests.Stub([answer, answer, answer])
            let run = try runtime(stub, speech: true, clock: clock, tier: .lively)
            defer { run.stop() }
            try start(run, speech: true)
            run.change { $0.volume = 0 }
            awake(run, clock)
            answered(run)
            clock.now += 20_000
            run.home.sync { run.run(run.pipeline.said(words, by: .app, at: clock.now)) }
            let signs = { (by: Set<String>) in
                run.home.sync { () -> [String] in
                    let said = run.harness.log.events.last { $0.type == .said }
                    return run.harness.log.events.filter {
                        $0.kind == Event.did && $0.about == said?.seq && $0.action == MomentOutput.outputName && by.contains($0["by"]?.string ?? "")
                    }.compactMap { $0["sign"]?.string }
                }
            }
            settle(run)
            if words == "shh" {
                XCTAssertEqual(signs(["brain"]).count, 1, "at once")
                continue
            }
            XCTAssertEqual(signs(["brain"]), [], "no sign of the rules' first")
            answered(run)
            XCTAssertEqual(signs(["rule"]).count, line.isEmpty ? 1 : 0, "theirs only when no line came")
            let writers = run.home.sync { run.harness.log.events.filter { $0.kind == Event.did && $0["by"]?.string == "mind" && $0["message"]?.string == line } }
            XCTAssertEqual(writers.count, line.isEmpty ? 0 : 1)
        }
    }

    /// A turn of `minutes` on the thread s1, from its prompt to its end.
    private func turn(_ run: Runtime, _ clock: VirtualClock, minutes: Int64) {
        run.home.sync {
            run.hook(HookLine(agent: "claude", hook: "UserPromptSubmit", session: "s1", cwd: "/tmp/proj", prompt: "next one", ts: clock.now),
                     received: clock.now)
            run.hook(HookLine(agent: "claude", hook: "PostToolUse", session: "s1", cwd: "/tmp/proj", tool: "Edit", ts: clock.now), received: clock.now)
            clock.now += minutes * 60_000
            run.hook(HookLine(agent: "claude", hook: "Stop", session: "s1", cwd: "/tmp/proj", ts: clock.now), received: clock.now)
        }
        settle(run)
    }

    /// One voice on: a pick-up plays its face with no take and wakes the
    /// writer as a reflex; the next touch inside 30 s doesn't, one after does.
    func testInOneVoiceYourHandIsAReflexEvery30Seconds() throws {
        let clock = VirtualClock(harnessT0)
        let stub = LineWriterTests.Stub([.success(#"{"say": "whoa!"}"#), .success(#"{"say": ""}"#), .success(#"{"say": ""}"#)])
        let run = try runtime(stub, speech: true, clock: clock)
        defer { run.stop() }
        try start(run, speech: true)
        XCTAssertTrue(run.home.sync { run.oneVoice })
        awake(run, clock)
        let woken = stub.texts.count
        let first = picked(run, clock)
        XCTAssertEqual(ruled(run, about: first)?["takes"], .array([]), "the face, and no take")
        XCTAssertEqual(stub.texts.count, woken + 1)
        XCTAssertTrue(stub.texts.last?.contains("NOW: the person just picked Pip up. \(WriterAnswer.reflex).") == true, stub.texts.last ?? "")
        let line = run.home.sync { run.harness.log.events.last { $0["by"]?.string == "mind" } }
        XCTAssertEqual(line?["message"]?.string, "whoa!")
        XCTAssertEqual(line?[MomentOutput.touchWordFact]?.bool, true, "a touch's answer: not the day's speech")
        // The brain was asked whether the moment gets words, and the rules answered.
        let pass = run.home.sync { run.harness.log.events.last { $0.kind == Event.pass && $0.about == first?.seq } }
        XCTAssertEqual(pass?["answers"]?.object?[Feelings.Speaking.questionKey]?.object?["choice"]?.string, "reflex")
        clock.now += 1000
        _ = picked(run, clock)
        XCTAssertEqual(stub.texts.count, woken + 1, "while the last reflex is heard")
        clock.now += 3000
        _ = picked(run, clock)
        XCTAssertEqual(stub.texts.count, woken + 2, "your hand nearly always gets an answer")
    }

    /// One voice off (muted, so a line only shows): a touch's line on the
    /// sign is a musing's, 12 minutes after the last, and a silence the
    /// writer chose counts as said.
    func testMutedYourHandWakesTheWriterAsAMusing() throws {
        let clock = VirtualClock(harnessT0)
        let stub = LineWriterTests.Stub([.success(#"{"say": ""}"#), .success(#"{"say": ""}"#)])
        let run = try runtime(stub, speech: false, clock: clock)
        defer { run.stop() }
        try start(run, speech: false)
        XCTAssertTrue(run.home.sync { run.oneVoice }, "no key is still one voice: the takes say the line")
        run.change { $0.volume = 0 }
        settle(run)
        XCTAssertFalse(run.home.sync { run.oneVoice })
        awake(run, clock)
        let woken = stub.texts.count
        _ = picked(run, clock)
        XCTAssertEqual(stub.texts.count, woken + 1)
        let silence = run.home.sync { run.harness.log.events.last { $0.action == Feelings.Speaking.silence } }
        XCTAssertEqual(silence?["by"]?.string, "mind", "the silence it chose is kept, and counts as said")
        clock.now += 31_000
        _ = picked(run, clock)
        XCTAssertEqual(stub.texts.count, woken + 1, "twelve minutes between, with the line only shown")
    }

    /// Boop dozes off with an idle agent open and you at the Mac: an idle
    /// check-in then wakes no writer, so nothing talks with its eyes shut.
    func testNoMusingWhileItDozes() throws {
        let clock = VirtualClock(harnessT0)
        let stub = LineWriterTests.Stub((0..<20).map { .success("{\"say\": \"thought number \($0)\"}") })
        let run = try runtime(stub, speech: true, clock: clock)
        defer { run.stop() }
        try start(run, speech: true)
        turn(run, clock, minutes: 2)
        answered(run)
        var checks = 0, seen = 0
        for _ in 0..<(120 * 3) {
            let before = stub.texts.count
            clock.now += 20_000
            let (dozes, count) = run.home.sync { () -> (Bool, Int) in
                run.core.along.music = true
                run.tick()
                return (run.core.dozes(at: clock.now), run.harness.log.events.filter { MomentOutput.isCheckIn($0) }.count)
            }
            guard count > seen else { continue }
            seen = count
            settle(run)
            guard dozes else { continue }
            checks += 1
            XCTAssertEqual(stub.texts.count, before, "asleep, it muses about nothing")
        }
        XCTAssertGreaterThan(checks, 0, "a check-in came while it dozed")
    }

    /// Works on the thread s1 with `tool`, ticking, until the writer is asked
    /// for a work line, or `minutes` have passed.
    @discardableResult
    private func company(_ run: Runtime, _ clock: VirtualClock, _ stub: LineWriterTests.Stub, minutes: Int, tool: String = "Edit") -> Bool {
        let asked = { stub.texts.filter { $0.contains(WriterAnswer.workTalk) }.count }, before = asked()
        for i in 0..<(minutes * 6) {
            run.home.sync {
                run.hook(HookLine(agent: "claude", hook: i % 2 == 0 ? "PreToolUse" : "PostToolUse", session: "s1", cwd: "/tmp/proj", tool: tool,
                                  toolUseID: "e", ts: clock.now), received: clock.now)
                clock.now += 10_000
                run.tick()
            }
            run.home.sync {}
            // A wake goes out off `home`: at a check-in's face, wait for it.
            let face = run.home.sync { run.harness.log.events.suffix(4).contains { $0[MomentOutput.checkInFaceFact] != nil } }
            if face { settle(run) }
            if asked() > before { return true }
        }
        return false
    }

    private func begins(_ run: Runtime, _ clock: VirtualClock) {
        run.home.sync {
            run.hook(HookLine(agent: "claude", hook: "UserPromptSubmit", session: "s1", cwd: "/tmp/proj", prompt: "next one", ts: clock.now),
                     received: clock.now)
        }
    }

    private func workLines(_ run: Runtime) -> [Event] {
        run.home.sync { run.harness.log.events.filter { $0[MomentOutput.workLineFact]?.bool == true } }
    }

    /// While the front agent works, a working check-in wakes the writer with
    /// the kind of work alone; its line is said live and kept as a work
    /// line, which isn't the day's speech, and the next one rests.
    func testInOneVoiceAWorkLineIsTheWriters() throws {
        let clock = VirtualClock(harnessT0)
        let stub = LineWriterTests.Stub((0..<20).map { .success("{\"say\": \"\($0) taps and counting\"}") })
        let run = try runtime(stub, speech: true, clock: clock)
        defer { run.stop() }
        try start(run, speech: true)
        XCTAssertTrue(run.home.sync { run.workLinesWriters })
        begins(run, clock)
        XCTAssertTrue(company(run, clock, stub, minutes: 25), "a working check-in asks for a line")
        answered(run)
        let text = try XCTUnwrap(stub.texts.last)
        XCTAssertTrue(text.contains("NOW: claude on proj, the agent on the screen, is coding now. \(WriterAnswer.workTalk)"), text)
        let line = try XCTUnwrap(workLines(run).last)
        XCTAssertTrue(line["message"]?.string?.contains("taps and counting") == true)
        XCTAssertEqual(line[MomentOutput.writerAloudFact]?.bool, true)
        let n = Normals.adding(line, line: nil, to: Normals.opening(day: "2026-12-24", Normals()))
        XCTAssertEqual(n.days.last?.spoken, 0)
        XCTAssertFalse(company(run, clock, stub, minutes: 1), "the next one rests")
        XCTAssertTrue(company(run, clock, stub, minutes: 25), "and comes again")
    }

    /// The writer's work lines rest 8 to 12 minutes, never at one fixed gap,
    /// and none comes in a turn's first 5: most work is quiet company.
    func testWorkLinesRestAndLeaveATurnsStartAlone() throws {
        let clock = VirtualClock(harnessT0)
        let stub = LineWriterTests.Stub((0..<40).map { .success("{\"say\": \"\($0) taps and counting\"}") })
        let run = try runtime(stub, speech: true, clock: clock)
        defer { run.stop() }
        try start(run, speech: true)
        let began = clock.now
        begins(run, clock)
        for _ in 0..<10 {
            XCTAssertTrue(company(run, clock, stub, minutes: 25))
            answered(run)
        }
        let at = workLines(run).map(\.at)
        XCTAssertGreaterThanOrEqual((at.first ?? 0) - began, Feelings.Speaking.companyAfterMs)
        let gaps = zip(at.dropFirst(), at).map { Int($0 - $1) / 1000 }
        print("work line gaps, s: \(gaps)")
        XCTAssertGreaterThanOrEqual(gaps.count, 8)
        XCTAssertGreaterThanOrEqual(gaps.min() ?? 0, 470)
        XCTAssertLessThanOrEqual(gaps.sorted()[gaps.count / 2], 1080, "the usual gap")
        XCTAssertGreaterThan(Set(gaps).count, 2, "not like a clock")
    }

    /// Signed out at launch, the popover hears of it before a moment is
    /// lost, the rules keep the voice, and signing in brings the writer back.
    func testSignedOutShowsAndSigningInBringsTheWriterBack() throws {
        final class Tool: @unchecked Sendable {
            let lock = NSLock()
            var on = false, asked = 0
            func ask() -> Bool { lock.withLock { asked += 1; return on } }
        }
        let clock = VirtualClock(harnessT0), tool = Tool()
        let stub = LineWriterTests.Stub([])
        let run = try runtime(stub, speech: true, clock: clock, readiness: { _ in tool.ask() ? .ready : .signedOut })
        defer { run.stop() }
        try start(run, speech: true)
        eventually("said") { run.home.sync { run.lineWriter?.status == .trouble(.signedOut) } }
        XCTAssertFalse(run.home.sync { run.oneVoice })
        XCTAssertEqual(stub.texts, [], "found with no question asked")
        let asked = tool.lock.withLock { tool.asked }
        run.home.sync { clock.now += 5000; run.tick() }
        settle(run)
        XCTAssertEqual(tool.lock.withLock { tool.asked }, asked, "not at every tick")
        tool.lock.withLock { tool.on = true }
        run.home.sync { clock.now += Runtime.writerCheckMs; run.tick() }
        eventually("back") { run.home.sync { run.lineWriter?.status == .idle } }
        XCTAssertTrue(run.home.sync { run.oneVoice })
    }

    /// A work line whose work ended while the writer thought is dropped.
    func testAWorkLineAfterTheWorkIsDropped() throws {
        let clock = VirtualClock(harnessT0)
        let stub = LineWriterTests.Stub((0..<20).map { _ in .success(#"{"say": "still at it, huh"}"#) })
        let run = try runtime(stub, speech: true, clock: clock)
        defer { run.stop() }
        try start(run, speech: true)
        begins(run, clock)
        settle(run)
        let gate = DispatchSemaphore(value: 0)
        stub.gate = gate
        defer { for _ in 0..<20 { gate.signal() } }
        XCTAssertTrue(company(run, clock, stub, minutes: 25))
        run.home.sync {
            run.hook(HookLine(agent: "claude", hook: "Stop", session: "s1", cwd: "/tmp/proj", ts: clock.now), received: clock.now)
        }
        stub.gate = nil
        gate.signal()
        answered(run)
        XCTAssertEqual(workLines(run).count, 0)
    }

    /// Said with the recorded takes, the recorded work lines go on,
    /// and the writer isn't asked for one.
    func testWithNoLiveSpeechTheRecordedWorkLinesGoOn() throws {
        let clock = VirtualClock(harnessT0)
        let stub = LineWriterTests.Stub((0..<20).map { _ in .success(#"{"say": ""}"#) })
        let run = try runtime(stub, speech: false, clock: clock)
        defer { run.stop() }
        try start(run, speech: false)
        XCTAssertTrue(run.home.sync { run.oneVoice })
        XCTAssertFalse(run.home.sync { run.workLinesWriters })
        begins(run, clock)
        XCTAssertFalse(company(run, clock, stub, minutes: 25))
    }

    /// Hushed, nothing wakes the writer for words, not a long turn's win;
    /// with the hush over, the next long win does.
    func testAHushLeavesNoRoomForWords() throws {
        let clock = VirtualClock(harnessT0)
        let stub = LineWriterTests.Stub([.success(#"{"say": "finally!"}"#)])
        let run = try runtime(stub, speech: true, clock: clock)
        defer { run.stop() }
        try start(run, speech: true)
        run.quietForAWhile()
        settle(run)
        let woken = stub.texts.count
        turn(run, clock, minutes: 12)
        XCTAssertEqual(stub.texts.count, woken, "a long win, and you asked for quiet")
        run.quietForAWhile(false)
        settle(run)
        clock.now += 60_000
        turn(run, clock, minutes: 12)
        XCTAssertEqual(stub.texts.count, woken + 1)
    }

    /// One voice on: an ordinary turn's win, which the rules would have
    /// voiced, wakes the writer as a cheer and asks for words; a quick one a
    /// minute later doesn't, one 6 minutes later does; none plays a take.
    func testInOneVoiceACheerAsksTheWriterForWords() throws {
        let clock = VirtualClock(harnessT0)
        let stub = LineWriterTests.Stub([.success(#"{"say": ""}"#), .success(#"{"say": ""}"#), .success(#"{"say": ""}"#)])
        let run = try runtime(stub, speech: true, clock: clock)
        defer { run.stop() }
        try start(run, speech: true)
        let woken = stub.texts.count
        turn(run, clock, minutes: 6)
        XCTAssertEqual(stub.texts.count, woken + 1)
        XCTAssertTrue(stub.texts.last?.contains("NOW: an agent's turn just finished. \(WriterAnswer.cheer).") == true,
                      stub.texts.last ?? "")
        turn(run, clock, minutes: 1)
        XCTAssertEqual(stub.texts.count, woken + 1, "too soon after the last")
        turn(run, clock, minutes: 6)
        XCTAssertEqual(stub.texts.count, woken + 2, "no 30 minute rest")
        let rules = run.home.sync { run.harness.log.events.filter { $0.kind == Event.did && $0.action == MomentOutput.outputName && $0["by"]?.string != "mind" } }
        XCTAssertFalse(rules.contains { $0["takes"]?.array?.isEmpty == false }, "no take of the rules'")
    }

    /// One voice on: a push wakes the writer, and neither the long win that
    /// ends right after it nor the next push within half an hour does.
    func testInOneVoiceAPushIsSaidOnce() throws {
        let clock = VirtualClock(harnessT0)
        let stub = LineWriterTests.Stub(Array(repeating: .success(#"{"say": ""}"#), count: 4))
        let run = try runtime(stub, speech: true, clock: clock)
        defer { run.stop() }
        try start(run, speech: true)
        func work(_ minutes: Int64) {
            run.home.sync {
                func hook(_ name: String, tool: String? = nil, program: String? = nil) {
                    run.hook(HookLine(agent: "claude", hook: name, session: "s1", cwd: "/tmp/proj", tool: tool, program: program, ts: clock.now), received: clock.now)
                }
                hook("UserPromptSubmit")
                clock.now += minutes * 60_000
                hook("PreToolUse", tool: "Bash", program: "git push")
                clock.now += 5000
                hook("PostToolUse", tool: "Bash", program: "git push")
            }
            settle(run)
        }
        let woken = stub.texts.count
        work(20)
        XCTAssertEqual(stub.texts.count, woken + 1)
        XCTAssertTrue(stub.texts.last?.contains("a push just went out") == true, stub.texts.last ?? "")
        run.home.sync {
            let end = Event(at: clock.now + 10_000, source: .claude, type: .turn, phase: .end, specificType: "Stop", session: "claude/s1")
            run.writerConsider(end, facts: ["outcome": "done", "length": "very long", "length_ms": 1_200_000, "tools": 3, "reacted_to_push": true], left: nil)
        }
        settle(run)
        XCTAssertEqual(stub.texts.count, woken + 1, "the push spoke for the finish")
        work(12)
        XCTAssertEqual(stub.texts.count, woken + 1, "a push spoke a while ago")
    }

    /// A thread's finish with the Mac locked is shown and never said, in live
    /// speech or by a recording; unlocked, the next is said again.
    func testWithTheMacLockedAThreadsLineOnlyShows() throws {
        for speech in [true, false] {
            try? FileManager.default.removeItem(at: dir)
            let clock = VirtualClock(harnessT0)
            let stub = LineWriterTests.Stub((0..<9).map { .success(#"{"say": "", "sign": "the price page is number \#($0)"}"#) })
            let run = try runtime(stub, speech: speech, clock: clock)
            defer { run.stop() }
            try start(run, speech: speech)
            for locked in [true, false] {
                run.home.sync { run.core.screenLocked = locked }
                turn(run, clock, minutes: 12)
                answered(run)
                let page = try XCTUnwrap(stub.texts.last)
                XCTAssertEqual(page.contains("on the sign only"), locked, page)
                let line = try XCTUnwrap(run.home.sync { run.harness.log.events.last { PageBuilder.wrote($0) != nil } })
                let heard = line[MomentOutput.writerAloudFact]?.bool == true || line[NearestRecording.stepFact] != nil
                XCTAssertEqual(heard, !locked, "\(line)")
                clock.now += 60 * 60_000
            }
        }
    }

    /// The day's first hello is given one thing to be about: a big day you
    /// spoke of, dreamt of or not, while it's close; else the last time.
    func testTheHelloHasOneThingToBringUp() throws {
        let clock = VirtualClock(harnessT0)
        let run = try runtime(LineWriterTests.Stub([]), speech: false, clock: clock)
        defer { run.stop() }
        try start(run, speech: false)
        let back = Event(at: clock.now, source: .mac, type: .presence, phase: .end, specificType: "")
        let news = { run.home.sync { run.writerNews(back, facts: [:]) } }
        XCTAssertNil(news())
        XCTAssertTrue(WriterAnswer.hello(about: nil, name: "Pip").contains("odd little thing Pip did"))
        let today = run.home.sync { run.options.time.boopDay(clock.now) }, number = try XCTUnwrap(LocalTime.dayNumber(today))
        let days = (0..<4).compactMap { back in (0..<40).map { run.options.time.boopDay(clock.now - Int64($0) * 43_200_000) }.first { LocalTime.dayNumber($0) == number - back } }
        let store = run.memory
        try store.keep(note: "You have a demo on \(days[0]) at 9.", by: "mind", at: "21:46", day: days[1])
        XCTAssertEqual(news()?.hasPrefix("You have a demo on \(today) (today) at 9, and it is "), true, news() ?? "none")
        // With no big day, what an agent finished after you left.
        try? FileManager.default.removeItem(at: dir.appendingPathComponent(MemoryStore.notesDir))
        let left = clock.now
        turn(run, clock, minutes: 12)
        var after = Event(at: clock.now + 60_000, source: .mac, type: .presence, phase: .end, specificType: "")
        after.seq = .max
        let missed = { (away: Int64) in run.home.sync { run.writerNews(after, facts: ["away_ms": .int(away)]) } }
        XCTAssertEqual(missed(after.at - left)?.hasPrefix("claude finished \"proj\", which they haven't seen"), true, missed(after.at - left) ?? "none")
        XCTAssertNil(missed(30_000), "you saw it finish")
        // Only what is close, and came since you were last here.
        let notes = ["You launched on \(days[3])."]
        XCTAssertEqual(LiveLines.near(notes, last: nil, today: today), notes[0])
        XCTAssertNil(LiveLines.near(notes, last: days[2], today: today), "you were here since")
        XCTAssertEqual(LocalTime.dated("a 2026-12-17 b 2026-12-24", today: "2026-12-23"), "a 2026-12-17 (6 days ago) b 2026-12-24 (tomorrow)")
        // The last time: your words, else the work.
        var d = DayDigest(day: "2026-12-16", weekday: "Wednesday")
        (d.last, d.threads, d.failed) = ("23:50", ["landing": 9, "docs": 1], 6)
        XCTAssertNil(LiveLines.lastSaid(d))
        XCTAssertEqual(LiveLines.lastWork(d), "Wednesday, their work was on landing until 23:50, and it failed 6 times")
        d.said = [.init(at: "17:28", words: "my eyes hurt"), .init(at: "09:00", words: "hi")]
        XCTAssertEqual(LiveLines.lastSaid(d), #"Wednesday, the last they said to the pet: "hi", "my eyes hurt""#)
    }

    /// A hand that came late to a high five gave it: the page no longer says
    /// that you didn't.
    func testALateHighFiveWasGiven() throws {
        let clock = VirtualClock(harnessT0)
        let stub = LineWriterTests.Stub((0..<9).map { _ in .success(#"{"say": ""}"#) })
        let run = try runtime(stub, speech: true, clock: clock)
        defer { run.stop() }
        try start(run, speech: true)
        let page = { () -> String in
            clock.now += 20_000
            run.said("hello there")
            self.settle(run)
            self.answered(run)
            return stub.texts.last ?? ""
        }
        let ends = { (dids: [String]) in
            for did in dids {
                clock.now += 2000
                run.home.sync {
                    run.harness.emit(Event.did("", for: nil, action: MomentOutput.outputName, by: "rule",
                                               facts: [InviteLedger.askedFact: "palm", InviteLedger.offerFact: true], at: clock.now))
                    run.device(#"{"t":"ev","kind":"invite","did":"\#(did)","data":{"skit":"win","touch":"tap","ms":1300}}"#)
                }
            }
        }
        ends(["missed", "late"])
        let gave = page()
        XCTAssertTrue(gave.contains("and you gave it, late"), gave)
        XCTAssertFalse(gave.contains("and you didn't"), gave)
        ends(["missed"])
        XCTAssertTrue(page().contains("and you didn't"))
    }

    /// A writer that answers too late gives the moment no voice: no line, and
    /// no recorded take played late in its place.
    func testALateAnswerLeavesTheMomentSilent() throws {
        let clock = VirtualClock(harnessT0)
        let gate = DispatchSemaphore(value: 0)
        let stub = LineWriterTests.Stub([.success(#"{"say": "whoa!"}"#)], gate: gate)
        let run = try runtime(stub, speech: true, clock: clock)
        defer { run.stop() }
        try start(run, speech: true)
        awake(run, clock)
        let woken = stub.texts.count
        let first = picked(run, clock)
        XCTAssertEqual(stub.texts.count, woken + 1)
        clock.now += Runtime.writerFreshMs + 1
        gate.signal()
        settle(run)
        let events = run.home.sync { Array(run.harness.log.events) }
        XCTAssertNil(events.last { $0["by"]?.string == "mind" }, "too late: dropped")
        let rules = events.filter { $0.kind == Event.did && $0.action == MomentOutput.outputName && $0["by"]?.string != "mind" }
        XCTAssertFalse(rules.contains { $0["takes"]?.array?.isEmpty == false }, "no take, then or later")
        XCTAssertNotNil(ruled(run, about: first))
    }

    /// Your words `words` said to a Lively Boop whose writer answers
    /// `answers`: how often it was asked, and what Boop said of them.
    private func saying(_ words: String, _ answers: [Result<String, WriterError>]) throws -> (asked: Int, lines: [String], signs: [String], takes: Int, told: [String?]) {
        try? FileManager.default.removeItem(at: dir)
        let clock = VirtualClock(harnessT0), told = Told()
        let stub = LineWriterTests.Stub([.success(#"{"say": ""}"#)] + answers)
        let run = try runtime(stub, speech: true, clock: clock)
        defer { run.stop() }
        try start(run, speech: true)
        awake(run, clock)
        answered(run)
        clock.now += 20_000
        // Whatever woke the writer before has had its answer.
        while stub.texts.isEmpty { _ = picked(run, clock); answered(run); clock.now += 40_000 }
        let before = stub.texts.count
        run.home.sync {
            run.onAnswer = { told.add($0) }
            run.typed(words)
        }
        settle(run)
        answered(run)
        settle(run)
        let events = run.home.sync { Array(run.harness.log.events) }
        let said = try XCTUnwrap(events.last { $0.type == .said })
        let dids = events.filter { $0.kind == Event.did && $0.about == said.seq && $0.action == MomentOutput.outputName }
        return (stub.texts.count - before, dids.filter { $0["by"]?.string == "mind" }.compactMap { $0["message"]?.string },
                dids.filter { $0["by"]?.string == "rule" }.compactMap { $0["sign"]?.string },
                dids.reduce(0) { $0 + ($1["takes"]?.array?.count ?? 0) }, told.all)
    }

    private final class Told: @unchecked Sendable {
        private let lock = NSLock()
        private var said: [String?] = []
        func add(_ s: String?) { lock.withLock { said.append(s) } }
        var all: [String?] { lock.withLock { said } }
    }

    /// Your words whose answer is late are asked once more; with none then
    /// either, Boop says so in the pack's words, never with a recorded take,
    /// which would read as its answer.
    func testYourWordsAreAskedAgainThenOwnedUp() throws {
        let lost = try XCTUnwrap(Signs.lost(RuntimeTests.steering.signs))
        let again = try saying("any features you have", [.failure(.late), .success(#"{"say": "i hum. loudly"}"#)])
        XCTAssertEqual(again.asked, 2)
        XCTAssertEqual([again.lines, again.signs], [["i hum. loudly"], []])
        XCTAssertEqual(again.takes, 0)
        let none = try saying("any features you have", [.failure(.late), .failure(.late), .success(#"{"say": "a third"}"#)])
        XCTAssertEqual(none.asked, 2, "no third")
        XCTAssertEqual([none.lines, none.signs], [[], [lost]])
        XCTAssertEqual(none.takes, 0, "no recorded word")
        XCTAssertEqual(none.told, [lost, nil], "the window shows it, and then the wait is over")
        let broken = try saying("any features you have", [.failure(.failed("gone")), .success(#"{"say": "too soon"}"#)])
        XCTAssertEqual([broken.lines, broken.signs], [[], [lost]], "a writer that rests isn't asked again")
        let silent = try saying("any features you have", [.success(#"{"say": ""}"#)])
        XCTAssertEqual(silent.signs, [])
        XCTAssertEqual(silent.told, [nil], "its face alone: the wait is over, once")
    }

    /// Owning up keeps the face the rules chose for your words, not a happy
    /// mood's laugh, even when another moment's words were left to the
    /// writer meanwhile (`writerHas`).
    func testOwningUpHasNoLaugh() throws {
        let clock = VirtualClock(harnessT0), gate = DispatchSemaphore(value: 0), sent = Lines()
        let stub = LineWriterTests.Stub([.failure(.late), .failure(.late)], gate: gate)
        let run = try runtime(stub, speech: true, clock: clock)
        defer { run.stop() }
        try start(run, speech: true)
        run.home.sync {
            run.forceMood("happy", by: Runtime.forcedBy)
            run.player.boardless = { sent.add($0) }
            run.typed("any features you have")
        }
        settle(run)
        let face = try XCTUnwrap(run.home.sync { run.talkWait?.face }, "the rules' face is kept")
        XCTAssertNotEqual(face, run.home.sync { run.core.mood() })
        run.home.sync { run.writerHas = nil }
        gate.signal()
        eventually("asked again") { stub.texts.count == 2 }
        gate.signal()
        answered(run)
        let lost = try XCTUnwrap(Signs.lost(RuntimeTests.steering.signs))
        let line = try XCTUnwrap(sent.all.last { $0.contains(lost) }, "\(sent.all)")
        XCTAssertTrue(line.contains("\"mood\":\"\(face)\""), line)
    }

    /// Words said while the writer is late with the first ones wait their
    /// turn and get their own answer: the first are past, and get none.
    func testWordsAfterALateAnswerGetTheirOwn() throws {
        let clock = VirtualClock(harnessT0), gate = DispatchSemaphore(value: 0)
        let stub = LineWriterTests.Stub([.failure(.late), .success(#"{"say": "yep. slow brain day"}"#), .success(#"{"say": "stale"}"#)], gate: gate)
        let run = try runtime(stub, speech: true, clock: clock)
        defer { run.stop() }
        try start(run, speech: true)
        let told = Told()
        run.home.sync { run.onAnswer = { told.add($0) } }
        run.home.sync { run.typed("any features you have") }
        settle(run)
        XCTAssertEqual(stub.texts.count, 1)
        clock.now += Runtime.talkPassMs
        run.home.sync { run.talkSettled(at: clock.now) }
        XCTAssertEqual(told.all, [], "still thinking, however long, while an answer is on its way")
        clock.now -= Runtime.talkPassMs
        clock.now += 5000
        run.home.sync { run.typed("oh timed out?") }
        settle(run)
        XCTAssertEqual(stub.texts.count, 1, "it waits its turn")
        // Longer than any other moment would wait.
        clock.now += Runtime.writerFreshMs + 1000
        gate.signal()
        eventually("the second asked") { stub.texts.count == 2 }
        gate.signal()
        answered(run)
        let events = run.home.sync { Array(run.harness.log.events) }, said = events.filter { $0.type == .said }
        XCTAssertEqual(stub.texts.count, 2, "the first isn't asked again")
        XCTAssertTrue(stub.texts[1].contains("oh timed out?"))
        let lines = events.filter { $0.kind == Event.did && $0["by"]?.string == "mind" }
        XCTAssertEqual(lines.compactMap { $0["message"]?.string }, ["yep. slow brain day"])
        XCTAssertEqual(lines.first?.about, said.last?.seq)
        XCTAssertEqual(told.all, ["yep. slow brain day", nil])
        XCTAssertFalse(events.contains { $0["by"]?.string == "rule" && $0["sign"] != nil })
    }

    /// Pins R2C-7: a line whose moment is over, a newer Moment of another
    /// kind having played meanwhile (a poke after the pick-up it was
    /// woken for), is dropped, fresh or not; one of the same kind is not.
    func testALineWhoseMomentIsOverIsDropped() throws {
        let clock = VirtualClock(harnessT0)
        let gate = DispatchSemaphore(value: 0), log = Lines()
        let stub = LineWriterTests.Stub([.success(#"{"say": "whee, up!"}"#)], gate: gate)
        let run = try runtime(stub, speech: true, clock: clock, log: log)
        defer { run.stop() }
        try start(run, speech: true)
        awake(run, clock)
        let woken = stub.texts.count
        _ = picked(run, clock)
        XCTAssertEqual(stub.texts.count, woken + 1)
        clock.now += 2000
        run.home.sync { run.run(run.pipeline.poke(at: clock.now)) }
        settle(run)
        let poke = run.home.sync { run.harness.log.events.last { $0.type == .poke } }
        XCTAssertNotNil(ruled(run, about: poke), "the poke's Moment played")
        gate.signal()
        settle(run)
        let events = run.home.sync { Array(run.harness.log.events) }
        XCTAssertNil(events.last { $0["by"]?.string == "mind" && $0.action == MomentOutput.outputName }, "its moment is over: dropped")
        XCTAssertTrue(log.all.contains("writer: a newer moment has played, so its line is dropped"), log.all.filter { $0.hasPrefix("mind:") }.joined(separator: "\n"))
    }

    /// So is a line for a poke whose run has turned meanwhile: the third said
    /// its own word. The second alone changed nothing.
    func testALineForAPokeIsPastOnceTheRunTurns() throws {
        let clock = VirtualClock(harnessT0)
        let run = try runtime(LineWriterTests.Stub([]), speech: true, clock: clock)
        defer { run.stop() }
        try start(run, speech: true)
        awake(run, clock)
        let poke = { () throws -> Event in
            clock.now += 700
            run.home.sync { run.run(run.pipeline.poke(at: clock.now)) }
            self.settle(run)
            return try XCTUnwrap(run.home.sync { run.harness.log.events.last { $0.type == .poke } })
        }
        let first = try poke()
        _ = try poke()
        XCTAssertFalse(run.home.sync { run.writerMomentOver(first) })
        let third = try poke()
        XCTAssertTrue(run.home.sync { run.writerMomentOver(first) })
        XCTAssertFalse(run.home.sync { run.writerMomentOver(third) }, "its own word doesn't end it")
    }

    /// You answer an agent while the writer thinks about your words: a line
    /// that names that agent read a page where it still waited, so it's dropped.
    func testALineForARequestAnsweredMeanwhileIsDropped() throws {
        let clock = VirtualClock(harnessT0), gate = DispatchSemaphore(value: 0)
        let stub = LineWriterTests.Stub([.success(#"{"heard": "plain", "at": "boop", "say": "claude still needs you", "sign": "claude still needs you"}"#),
                                         .success(#"{"heard": "plain", "at": "boop", "say": "look at you go", "sign": "look at you go"}"#)], gate: gate)
        let run = try runtime(stub, speech: true, clock: clock)
        defer { run.stop() }
        try start(run, speech: true)
        awake(run, clock)
        let hook = { (name: String, tool: String?) in
            run.home.sync { run.hook(HookLine(agent: "claude", hook: name, session: "s1", cwd: "/tmp/proj", tool: tool, ts: clock.now), received: clock.now) }
        }
        hook("PermissionRequest", "Bash")
        clock.now += 1000
        run.home.sync { run.run(run.pipeline.said("yes yes i'm looking", by: .app, at: clock.now)) }
        settle(run)
        clock.now += 1000
        hook("PostToolUse", "Bash")
        settle(run)
        for _ in 0..<4 { gate.signal() }
        settle(run)
        let lines = run.home.sync { run.harness.log.events.filter { $0["by"]?.string == "mind" }.compactMap { $0["message"]?.string } }
        XCTAssertFalse(lines.contains("claude still needs you"), "\(lines)")
        XCTAssertTrue(lines.contains("look at you go"), "the answer's own line is said: \(lines)")
    }

    // MARK: A reminder of a request that waits on you

    /// A writer that answers a reminder's wake with `line` (after `gate`,
    /// when set) and every other wake with silence, at once.
    final class Minder: WriterSession, @unchecked Sendable {
        let id = "minder"
        private let lock = NSLock()
        private var asked: [String] = []
        let line: String
        let gate: DispatchSemaphore?
        var turns: Int { lock.withLock { asked.count } }
        var texts: [String] { lock.withLock { asked } }

        init(line: String, gate: DispatchSemaphore? = nil) {
            self.line = line
            self.gate = gate
        }

        func ask(_ text: String, within seconds: TimeInterval) async -> Result<String, WriterError> {
            lock.withLock { asked.append(text) }
            guard text.contains(WriterAnswer.alert) else { return .success(#"{"say": ""}"#) }
            hold()
            return .success(#"{"say": "\#(line)"}"#)
        }

        private func hold() { gate?.wait() }

        func close() {}
    }

    /// A claude request for a Bash call on "jetpack", in one voice, on a
    /// board that rings and speaks reminders.
    private func waiting(_ writer: Minder, speech: Bool = true) throws -> (Runtime, FakeTransport, VirtualClock) {
        let clock = VirtualClock(harnessT0), transport = FakeTransport()
        let run = try runtime(writer, speech: speech, clock: clock, link: transport)
        try start(run, speech: speech)
        transport.onConnection?(true)
        eventually("the device's hello") { run.home.sync { run.link.hello != nil } }
        run.home.sync {
            run.device(String(FakeTransport.hello.dropLast()) + #","nudge":2}"#)
            for hook in ["UserPromptSubmit", "PermissionRequest"] {
                run.hook(HookLine(agent: "claude", hook: hook, session: "build", cwd: "/tmp/jetpack",
                                  tool: hook == "PermissionRequest" ? "Bash" : nil, ts: clock.now), received: clock.now)
            }
        }
        settle(run)
        return (run, transport, clock)
    }

    private func ticks(_ run: Runtime, _ clock: VirtualClock, _ seconds: Int) {
        for _ in 0..<seconds {
            clock.now += 1000
            run.home.sync { run.tick() }
            settle(run)
        }
    }

    /// What was recorded for the request's reminders.
    private func reminders(_ run: Runtime) -> [Event] {
        run.home.sync { run.harness.log.events.filter { $0.kind == Event.did && $0["nudge"] != nil && $0["ring"] == nil } }
    }

    /// In one voice the first reminder wakes the writer with who waits,
    /// where, for how long and which reminder it is; its line is said, and
    /// no recorded take plays.
    func testInOneVoiceAReminderIsTheMindsLine() throws {
        let writer = Minder(line: "claude wants a yes on jetpack")
        let (run, transport, clock) = try waiting(writer)
        defer { run.stop() }
        XCTAssertTrue(run.home.sync { run.oneVoice })
        ticks(run, clock, 4)
        let wake = try XCTUnwrap(writer.texts.last { $0.contains(WriterAnswer.alert) })
        XCTAssertTrue(wake.contains("NOW: claude on jetpack just started waiting for the person's OK. Reminder 1 of 3. "), wake)
        XCTAssertTrue(wake.contains("May speak: yes, out loud."), wake)
        ticks(run, clock, 10)
        let said = reminders(run)
        XCTAssertEqual(said.count, 1)
        XCTAssertEqual(said.first?["by"]?.string, "mind")
        XCTAssertEqual(said.first?["message"]?.string, "claude wants a yes on jetpack")
        XCTAssertEqual(said.first?["nudge"]?.int, 1)
        XCTAssertEqual(said.first?[MomentOutput.writerAloudFact]?.bool, true)
        let cues = transport.dos("react").filter { $0.contains(#""attn":"#) }
        XCTAssertFalse(cues.contains { $0.contains(#""take":"#) }, "no recorded nudge: \(cues)")
    }

    /// A writer too slow for the reminder: its recorded nudge plays at
    /// `writerRemindMs`, and the line that comes after is dropped.
    func testALateReminderFallsBackToTheRecordedOneOnce() throws {
        let gate = DispatchSemaphore(value: 0)
        let writer = Minder(line: "hey, claude is waiting", gate: gate)
        let (run, transport, clock) = try waiting(writer)
        defer { run.stop() }
        ticks(run, clock, 4)
        XCTAssertNotNil(writer.texts.last { $0.contains(WriterAnswer.alert) })
        XCTAssertEqual(reminders(run).count, 0, "the writer has a few seconds")
        ticks(run, clock, Int(Runtime.writerRemindMs / 1000))
        let fallback = reminders(run)
        XCTAssertEqual(fallback.count, 1)
        XCTAssertEqual(fallback.first?["by"]?.string, "rule")
        XCTAssertEqual(fallback.first?["takes"]?.array?.count, 1)
        XCTAssertTrue(transport.dos("react").contains { $0.contains(#""attn":"#) && $0.contains(#""take":"#) })
        gate.signal()
        ticks(run, clock, 2)
        XCTAssertEqual(reminders(run).count, 1, "the late line is dropped: one voice")
        XCTAssertFalse(run.home.sync { run.harness.log.events.contains { $0["message"]?.string == "hey, claude is waiting" } })
    }

    /// With no live speech (no key, or Standard) the recorded nudge is the
    /// reminder's line, at once, and the writer is never woken for it: the
    /// nudge says who needs what, which no nearer take would.
    func testWithNoLiveSpeechTheRecordedReminderPlays() throws {
        let writer = Minder(line: "never said")
        let (run, _, clock) = try waiting(writer, speech: false)
        defer { run.stop() }
        XCTAssertTrue(run.home.sync { run.oneVoice && !run.speaksLive })
        ticks(run, clock, 4)
        XCTAssertNil(writer.texts.last { $0.contains(WriterAnswer.alert) })
        let said = reminders(run)
        XCTAssertEqual(said.count, 1)
        XCTAssertEqual(said.first?["by"]?.string, "rule")
        XCTAssertEqual(said.first?["takes"]?.array?.count, 1)
    }

    /// In the core: one voice leaves each round's line to the writer (rings
    /// stay, the pointer of a pair goes; the Mac window's check-in stays, as
    /// the next test shows), at most three; `reminded` plays
    /// the line or the take while the request waits, and nothing after.
    func testTheCoreLeavesEachRoundsLineToTheWriter() throws {
        let rig = CoreRig()
        rig.core.oneVoice = { true }
        rig.core.nudgeTalk = { .normal }
        rig.core.canRing = { true }
        rig.send(.turnStart)
        rig.send(.needsYou, tool: "Bash")
        let id = try XCTUnwrap(rig.state.attn?.id)
        let fx = rig.wait(200_000)
        let asked = fx.effects.compactMap { if case .remind(let r) = $0 { r } else { nil } }
        XCTAssertEqual(asked.map(\.nth), [1, 2, 3])
        XCTAssertTrue(asked.allSatisfy { $0.request == id && $0.agent == "claude" && $0.thread == "landing" && $0.kind == .approve })
        XCTAssertLessThan(asked[0].waitedMs, 10_000)
        XCTAssertGreaterThan(asked[2].waitedMs, asked[1].waitedMs)
        let cues = moments(fx).filter { $0.request != nil }
        XCTAssertTrue(cues.allSatisfy { $0.say == nil }, "no take of the rules': only rings")
        XCTAssertEqual(cues.filter(\.ring).count, 2)
        let line = rig.core.reminded(asked[0], line: "claude waits on landing", at: rig.now)
        XCTAssertEqual(moments(line).first?.voice, .line(SpokenLine(words: "claude waits on landing", feeling: ""), nil))
        XCTAssertEqual(moments(line).first?.request, id)
        let take = rig.core.reminded(asked[0], line: nil, at: rig.now)
        XCTAssertEqual(moments(take).first?.say?.takes, [asked[0].take])
        rig.send(.activity, tool: "Bash", done: true)
        XCTAssertNil(rig.state.attn)
        XCTAssertEqual(rig.core.reminded(asked[0], line: "too late", at: rig.now), [], "answered: nothing plays")
    }

    /// On the Mac window the opening pair's second slot is a patient
    /// check-in at 8 s. In one voice it stays: the writer's first, patient
    /// reminder, with the recorded check-in as its
    /// fallback, which plays at once where the line is said by takes.
    func testInOneVoiceTheMacWindowsCheckInIsAPatientReminder() throws {
        let rig = CoreRig()
        rig.core.oneVoice = { true }
        rig.core.onScreen = { true }
        rig.core.nudgeTalk = { .normal }
        rig.core.canRing = { true }
        rig.send(.turnStart)
        rig.send(.needsYou, tool: "Bash")
        let since = rig.now
        let fx = rig.wait(200_000)
        let asked = fx.effects.compactMap { if case .remind(let r) = $0 { r } else { nil } }
        XCTAssertEqual(asked.map(\.patient), [false, true, false, false])
        XCTAssertEqual(asked.map(\.nth), [1, 1, 2, 3])
        let checkIn = asked[1]
        XCTAssertEqual(checkIn.at - since, Core.Nudges.checkInMs)
        let wake = WriterAnswer.reminder(checkIn)
        XCTAssertTrue(wake.contains(WriterAnswer.checkIn), wake)
        XCTAssertFalse(wake.contains("harder"), wake)
        XCTAssertFalse(WriterAnswer.reminder(asked[0]).contains(WriterAnswer.checkIn))
        // Every reminder is patient, the last as the first.
        for r in asked {
            XCTAssertTrue(WriterAnswer.reminder(r).contains("never pressing"), WriterAnswer.reminder(r))
            XCTAssertFalse(WriterAnswer.reminder(r).contains("harder"), WriterAnswer.reminder(r))
        }
        let take = rig.core.reminded(checkIn, line: nil, at: rig.now)
        XCTAssertEqual(moments(take).first?.say?.takes, [checkIn.take])
    }

    /// A reminder's line that comes late (the writer's, or the take at 8 s)
    /// plays only as a reminder would at that moment: with you away too,
    /// and not while the screen follows another agent.
    func testALateReminderLineReachesYouAwayAndWaitsForTheFront() throws {
        let rig = CoreRig()
        rig.core.oneVoice = { true }
        rig.core.nudgeTalk = { .normal }
        rig.core.canRing = { true }
        rig.send(.turnStart)
        rig.send(.needsYou, tool: "Bash")
        let fx = rig.wait(5000)
        let r = try XCTUnwrap(fx.effects.compactMap { if case .remind(let r) = $0 { r } else { nil } }.first)
        rig.core.screenLocked = true
        XCTAssertFalse(moments(rig.core.reminded(r, line: "claude waits", at: rig.now)).isEmpty, "locked: it plays")
        rig.core.screenLocked = false
        rig.send(.turnStart, session: "other")
        rig.core.swipeAgent(by: 1, at: rig.now)
        XCTAssertNil(rig.core.frontAsker(at: rig.now), "the screen follows the other agent")
        XCTAssertEqual(rig.core.reminded(r, line: "claude waits", at: rig.now), [], "another agent in front: nothing plays")
    }

    /// An unverified Codex permission hook is no request: in one voice it
    /// wakes no writer and plays nothing.
    func testAnUnverifiedCodexRequestGetsNoSpeech() throws {
        let rig = CoreRig()
        rig.core.oneVoice = { true }
        rig.core.nudgeTalk = { .normal }
        rig.core.canRing = { true }
        rig.send(.turnStart, .codex)
        rig.send(.activity, .codex, tool: "Bash", id: "running")
        let event = try XCTUnwrap(Adapter.event(from: HookLine(agent: "codex", hook: "PermissionRequest", session: "s1", tool: "Bash", ts: rig.now)))
        rig.send(event)
        let fx = rig.wait(120_000)
        XCTAssertNil(rig.state.attn)
        XCTAssertFalse(fx.effects.contains { if case .remind = $0 { true } else { false } })
        XCTAssertTrue(moments(fx).filter { $0.request != nil }.isEmpty)
    }

    // MARK: The high five

    /// A high five asked at a win, in one voice: the writer is told to word
    /// the ask, even where the routine rest keeps a routine win quiet, and
    /// the palm waits the longer wait; off, the payoff's recorded word rides
    /// the invite.
    @MainActor func testAHighFiveAskIsTheWritersToWord() throws {
        let facts = AsidesTests().win(minutes: 20)
        let off = Rig(oneVoice: false), on = Rig(oneVoice: true)
        off.run(AsidesTests.finish, facts)
        on.run(AsidesTests.finish, facts)
        let asked = try XCTUnwrap(off.sent.compactMap(\.invite).first)
        XCTAssertEqual(asked.payoff, .highfive)
        XCTAssertNotNil(asked.say, "off: the payoff's recorded word")
        XCTAssertEqual(on.left.map(\.highFive), [true])
        let palm = try XCTUnwrap(on.sent.compactMap(\.invite).first)
        XCTAssertNil(palm.say)
        XCTAssertEqual(palm.ms, MomentOutput.oneVoiceAskMs)
        // An offer, the pose with no word, wakes nothing of its own.
        let offered = Rig(oneVoice: true, asks: false)
        offered.react.lastRoutineSaidAt = AsidesTests.finish.at - 10 * 60_000
        offered.run(AsidesTests.finish, AsidesTests().win(minutes: 3))
        XCTAssertFalse(offered.left.contains(where: \.highFive))
    }

    /// A palm held up is never wordless: the ask is a moment that always
    /// speaks, however lately Boop spoke, where a plain finish can be quiet.
    func testAPalmHeldUpAlwaysGetsItsWords() throws {
        let clock = VirtualClock(harnessT0)
        let run = try runtime(Minder(line: ""), speech: true, clock: clock)
        defer { run.stop() }
        try start(run, speech: true)
        let facts = AsidesTests().win(minutes: 3)
        var e = AsidesTests.finish
        e.data["session"] = "s"
        let kinds: [Feelings.Speaking.Kind] = run.home.sync {
            [false, true].map { run.writerKind(e, facts: facts, left: .init(about: e, routine: false, highFive: $0)) }
        }
        XCTAssertNotEqual(kinds.first, .always)
        XCTAssertEqual(kinds.last, .always)
        // The writer has no line for it: the rules' own take asks. Where no
        // palm is up, its silence stands.
        let take = try XCTUnwrap(Recording.all(in: run.core.config.pack).first)
        for palm in [true, false] {
            clock.now += 60_000
            let seq: Int = run.home.sync {
                run.harness.emit(e)
                let about = run.harness.log.events.last!
                run.writerVoiced(.init(about: about, routine: false, highFive: palm, takes: [take]))
                return about.seq
            }
            answered(run)
            let said = run.home.sync { run.harness.log.events.filter { $0.about == seq && $0["by"]?.string == "rule" && $0.action == MomentOutput.outputName } }
            XCTAssertEqual(said.count, palm ? 1 : 0, "palm \(palm)")
        }
    }

    /// The high five's end, in one voice: your hand wakes the writer for the
    /// payoff, a miss for a small line or silence; an offer, a cut or
    /// another pose wakes nothing. Off (muted), nothing wakes.
    func testTheHighFivesEndWakesTheWriterInOneVoice() throws {
        for speech in [true, false] {
            let clock = VirtualClock(harnessT0)
            let writer = Minder(line: "")
            let run = try runtime(writer, speech: speech, clock: clock)
            try start(run, speech: speech)
            if !speech {
                run.change { $0.volume = 0 }
                settle(run)
            }
            func end(_ did: String, pose: String = "palm", offer: Bool = false) -> String? {
                clock.now += 20_000
                let before = writer.texts.count
                run.home.sync {
                    var facts: [String: JSONValue] = [InviteLedger.askedFact: .string(pose)]
                    if offer { facts[InviteLedger.offerFact] = true }
                    run.harness.emit(Event.did("", for: nil, action: MomentOutput.outputName, by: "rule", facts: facts, at: clock.now))
                    run.device(#"{"t":"ev","kind":"invite","did":"\#(did)","data":{"skit":"win","touch":"tap","ms":1300}}"#)
                }
                settle(run)
                return writer.texts.count > before ? writer.texts.last : nil
            }
            let answered = end("answered"), missed = end("missed"), cut = end("cut")
            let offered = end("answered", offer: true), lean = end("answered", pose: "lean")
            run.stop()
            try? FileManager.default.removeItem(at: dir)
            guard speech else {
                XCTAssertEqual([answered, missed, cut, offered, lean].compactMap { $0 }, [], "off: the board's payoff alone")
                continue
            }
            XCTAssertTrue(answered?.contains("NOW: " + WriterAnswer.highFive(.answered, name: "Pip")!) == true, answered ?? "no wake")
            XCTAssertTrue(missed?.contains("NOW: " + WriterAnswer.highFive(.missed, name: "Pip")!) == true, missed ?? "no wake")
            XCTAssertNil(cut)
            XCTAssertNil(offered)
            XCTAssertNil(lean)
        }
    }


    // MARK: What Boop notices

    /// In one voice a noticing (`NoticingRules`) keeps its face, clip and
    /// size, with no take and no sign of its words, and its words are the
    /// writer's: the writer is woken with what it noticed, facts only, as a
    /// musing (news) or the routine (small talk), and its record says the
    /// writer has its words (`NoticingRules.writerWordsFact`), so the speaking
    /// head counts the writer's line, not the face. Its facts still count it
    /// against its limits. Off, the same noticing speaks as it always did.
    func testInOneVoiceANoticingsWordsAreTheWriters() throws {
        let take = "noticing.app-first-design-1"
        let faces = ["curious", "happy", "excited", "surprised", "pleased", "calm", "mischievous", "affectionate", "amused"]
        let face = try XCTUnwrap(faces.first { face in Voice.recordings(.sentence, meaning: take, in: .active).contains { $0.moods.contains(face) } }, "a recorded face")
        // Small talk (routine), then the same as news.
        for small in [true, false] {
            let line = NoticingRules.Line(row: "ooh, design time", text: "ooh, design time", take: take)
            let n = NoticingRules.Noticing(report: "app", pattern: .first, face: face, clip: "look-around", line: line,
                                       what: "You switched to design.", weigh: small ? NoticingRules.Weigh() : nil)
            var e = checkInEvent(at: harnessT0)
            e.seq = (1...500).first { Remarks.speaks(spokenToday: 0, seq: $0) } ?? 1
            let log = Transcript.log().view(now: e.at)
            func play(oneVoice: Bool) throws -> (Moment, OutputResult?, [MomentOutput.Withheld]) {
                var sent: [Moment] = [], left: [MomentOutput.Withheld] = []
                let react = MomentOutput(queue: { m, _ in sent.append(m) }, blocked: { nil }, speaks: { true },
                                         idleBeat: { _, _, _ in [] }, moodFace: { _ in "calm" })
                react.noticing = { _, _ in n }
                react.oneVoice = { oneVoice }
                react.toWriter = { left.append($0) }
                let ruled = try XCTUnwrap(react.ruled(e, facts: [:], log: log))
                let result = react.play(ruled, about: e, log: log)
                return (try XCTUnwrap(sent.last), result, left)
            }
            let (was, wasResult, wasLeft) = try play(oneVoice: false)
            XCTAssertEqual(was.sign, "ooh, design time", "off: its words on the sign")
            XCTAssertEqual(was.say?.takes.map(\.meaning), [take], "off: its sentence")
            XCTAssertEqual(wasLeft, [], "off: nothing for the writer")
            XCTAssertNil(wasResult?.facts[NoticingRules.writerWordsFact])
            let (m, result, left) = try play(oneVoice: true)
            XCTAssertEqual([m.mood, m.clip], [was.mood, was.clip], "the face and clip stay")
            XCTAssertEqual(m.loops, was.loops)
            XCTAssertEqual(m.say?.takes ?? [], [], "no sentence")
            XCTAssertNotEqual(m.voice.map { if case .line = $0 { true } else { false } }, true)
            XCTAssertNil(m.sign, "no words of Boop's on the sign")
            XCTAssertEqual(left.count, 1, "the writer is woken for its words")
            XCTAssertEqual(left.first?.kind, small ? .routine : .muse)
            XCTAssertEqual(left.first?.routine, small)
            let moment = try XCTUnwrap(left.first?.noticed)
            XCTAssertTrue(moment.contains("noticed something of the person's day: You switched to design"), moment)
            XCTAssertFalse(moment.contains("ooh, design time"), "never the pack's line")
            XCTAssertEqual(left.first?.reserve, "ooh, design time", "which shows only if the writer has none")
            XCTAssertEqual(result?.facts[MomentOutput.routineSaidFact] != nil, small, "small talk starts the routine rest")
            XCTAssertEqual(result?.facts[NoticingRules.fact], wasResult?.facts[NoticingRules.fact], "it counts against its limits")
            XCTAssertEqual(result?.facts[NoticingRules.writerWordsFact], true)
            XCTAssertEqual(result?.facts["takes"], .array([]))
        }
        // The head counts the writer's line or silence, never the face.
        let log = Log()
        _ = log.append(Event.did("", for: nil, action: MomentOutput.outputName, by: "rule",
                                 facts: [NoticingRules.fact: "app first", NoticingRules.writerWordsFact: true], at: 2000), now: 2000)
        _ = log.append(Event.did("", for: nil, action: NoticingRules.askedAction, by: "rule",
                                 facts: [NoticingRules.fact: "mail_alert asked", NoticingRules.askedFact: true, NoticingRules.writerWordsFact: true],
                                 at: 2600), now: 2600)
        XCTAssertEqual(Feelings.Speaking.said(log.view(now: 3000)), [])
    }

    /// Through the runtime in one voice, by a dev line: a prompt signal's
    /// noticing plays at once with no take, and wakes the writer through the
    /// speaking head with what it noticed, facts only; no row of the
    /// signal goes on the writer's page. The writer's line plays as its own; with
    /// none, the pack's shows.
    func testInOneVoiceANoticingWakesTheWriterWithItsFacts() throws {
        for says in ["ooh, rain", ""] {
            try? FileManager.default.removeItem(at: dir)
            let clock = VirtualClock(harnessT0)
            let stub = LineWriterTests.Stub([.success(#"{"say": "\#(says)"}"#), .success(#"{"say": ""}"#), .success(#"{"say": ""}"#)])
            let run = try runtime(stub, speech: true, clock: clock)
            defer { run.stop() }
            try start(run, speech: true)
            XCTAssertTrue(run.home.sync { run.oneVoice })
            awake(run, clock)
            run.home.sync { run.dev(Data(#"{"dev":"presence","idle_ms":0,"key_idle_ms":0}"#.utf8)) }
            answered(run)
            clock.now += 2 * 60_000
            answered(run)
            let woken = stub.texts.count
            run.home.sync { run.dev(Data(#"{"dev":"signal","name":"rain","phase":"start"}"#.utf8)) }
            let noticed = { run.home.sync { run.harness.log.events.last { $0.kind == Event.did && $0[NoticingRules.fact] != nil } } }
            eventually("the noticing", timeout: 10) { noticed() != nil }
            answered(run)
            let played = noticed()
            XCTAssertEqual(played?[NoticingRules.fact]?.string, "rain started", "the noticing played")
            XCTAssertEqual(played?["takes"], .array([]), "its face, with no take")
            XCTAssertNil(played?["sign"])
            XCTAssertEqual(played?[NoticingRules.writerWordsFact], true)
            XCTAssertEqual(stub.texts.count, woken + 1, "the writer is woken for its words")
            let wake = stub.texts.last ?? ""
            XCTAssertTrue(wake.contains("NOW: Pip noticed something of the person's day: It started raining."), wake)
            XCTAssertFalse(wake.contains("] It started raining"), "no row of the signal: \(wake)")
            if says.isEmpty {
                // A face over nothing said means nothing.
                let own = Set(RuntimeTests.steering.signs.filter { $0.tags.prefix(2) == ["noticing", "rain"] }.map(\.text))
                eventually("the pack's own line", timeout: 10) {
                    run.home.sync { run.harness.log.events.contains { $0.kind == Event.did && own.contains($0["sign"]?.string ?? "") } }
                }
                continue
            }
            let said = run.home.sync { run.harness.log.events.last { $0["by"]?.string == "mind" } }
            XCTAssertEqual(said?["message"]?.string, "ooh, rain", "the writer's line plays")
        }
    }

    /// In one voice a remembered line reaches the writer at a quiet moment,
    /// as the note it's from. It rests its 14 days once the writer brings it
    /// up; when the writer says nothing, it isn't used up unseen.
    func testInOneVoiceARememberedLineIsTheWritersToBringUp() throws {
        let note = "You keep a cactus named Bob on the desk.", line = "how is bob the cactus"
        for says in [true, false] {
            try? FileManager.default.removeItem(at: dir)
            let clock = VirtualClock(harnessT0)
            let stub = LineWriterTests.Stub((0..<40).map { .success(says ? #"{"say": "number \#($0) on my mind"}"# : #"{"say": ""}"#) })
            let run = try runtime(stub, speech: true, clock: clock)
            defer { run.stop() }
            let store = try MemoryStore(directory: dir)
            try store.keep(WrittenMemory(notes: [WrittenMemory.Note(id: 1, section: .you, days: ["2026-09-20"], text: note)]), day: "2026-09-20")
            var days = MemoryStore.Days()
            days.signs[note] = line
            try store.keep(days)
            try start(run, speech: true)
            run.home.sync { run.dev(Data(#"{"dev":"presence","idle_ms":0,"key_idle_ms":0}"#.utf8)) }
            let due = { run.home.sync { run.remembers?.felt(at: clock.now).map(\.line) ?? [] } }
            XCTAssertEqual(due(), [line])
            let told = { stub.texts.contains { $0.contains("NOW: a quiet moment. Pip remembers: \(note)") } }
            turn(run, clock, minutes: 1)
            // Music on, and a poke now and then, so it stays awake.
            for i in 1...(4 * 60 * 6) where !told() {
                clock.now += 10_000
                run.home.sync {
                    run.core.along.music = true
                    run.tick()
                    if i % 360 == 0 { run.run(run.pipeline.poke(at: clock.now)) }
                }
                let asked: Bool = run.home.sync { run.harness.log.events.last?.type == .checkIn || run.lineWriter?.held(at: 0) == LineWriter.answering }
                if asked { answered(run) }
            }
            answered(run)
            XCTAssertTrue(told(), "the writer is told the note: \(stub.texts.compactMap { $0.split(separator: "\n").last { $0.hasPrefix("NOW") } })")
            XCTAssertEqual(due(), says ? [] : [line], "says: \(says)")
            let brought = run.home.sync { run.harness.log.events.last { $0.kind == Event.did && $0["felt"] != nil } }
            XCTAssertEqual(brought?["by"]?.string, says ? "mind" : nil, "only the line that said it says so")
            XCTAssertEqual(brought?[IdleBeat.fact]?.string, says ? "remembered" : nil, "and counts against the cap")
        }
    }

    /// The writer's page has what a next line needs to be unlike the last and
    /// to answer a short question: its own last lines, each agent at work by
    /// name, and no guess of the rules' at what your words want.
    func testTheWriterReadsItsLastLinesAndEveryAgentsName() throws {
        let clock = VirtualClock(harnessT0)
        let stub = LineWriterTests.Stub((0..<9).map { .success(#"{"say": "number \#($0) on my mind"}"#) })
        let run = try runtime(stub, speech: true, clock: clock)
        defer { run.stop() }
        try start(run, speech: true)
        run.home.sync {
            for session in ["docs", "infra"] {
                for (hook, tool) in [("UserPromptSubmit", nil), ("PostToolUse", "Edit")] {
                    run.hook(HookLine(agent: "claude", hook: hook, session: session, cwd: "/tmp/" + session, tool: tool,
                                      prompt: tool == nil ? "next one" : nil, ts: clock.now), received: clock.now)
                }
            }
        }
        for words in ["what's everybody up to", "and the other one?", "are you sure?"] {
            clock.now += 20_000
            run.said(words)
            settle(run)
        }
        let page = try XCTUnwrap(stub.texts.last)
        XCTAssertTrue(page.contains("work on \"infra\", and claude on \"docs\".") || page.contains("work on \"docs\", and claude on \"infra\"."), page)
        XCTAssertNotNil(page.range(of: #"last lines: ("number \d on my mind" ?)+ This one opens another way"#, options: .regularExpression), page)
        XCTAssertFalse(stub.texts.contains { $0.contains("The line wanted") }, page)
    }

    /// A finish the writer had its line about is old news at a quiet moment:
    /// it muses instead. One it said nothing about is told.
    func testAFinishAlreadyToldIsNotToldAgain() throws {
        for says in [true, false] {
            try? FileManager.default.removeItem(at: dir)
            let clock = VirtualClock(harnessT0)
            let stub = LineWriterTests.Stub((0..<40).map { .success(says ? #"{"say": "number \#($0) on my mind"}"# : #"{"say": ""}"#) })
            let run = try runtime(stub, speech: true, clock: clock)
            defer { run.stop() }
            try start(run, speech: true)
            run.home.sync { run.dev(Data(#"{"dev":"presence","idle_ms":0,"key_idle_ms":0}"#.utf8)) }
            turn(run, clock, minutes: 12)
            answered(run)
            let quiet = { stub.texts.filter { $0.contains("NOW: a quiet moment") } }
            for i in 1...360 where quiet().isEmpty {
                clock.now += 10_000
                run.home.sync {
                    run.core.along.music = true
                    run.tick()
                    if i % 180 == 0 { run.run(run.pipeline.poke(at: clock.now)) }
                }
                let asked: Bool = run.home.sync { run.harness.log.events.last?.type == .checkIn || run.lineWriter?.held(at: 0) == LineWriter.answering }
                if asked { answered(run) }
            }
            let now = try XCTUnwrap(quiet().first)
            XCTAssertEqual(now.contains("nobody has been back to it"), !says, now)
        }
    }

    /// In one voice the speaking head decides whether a noticing gets words,
    /// not whether it plays: a mail burst two minutes after a line of the
    /// writer's plays its reflex at the next check-in, a face and a caption
    /// with no words, and the writer isn't woken for it.
    func testInOneVoiceANoticingWithNoWordsPlaysItsReflex() throws {
        let clock = VirtualClock(harnessT0)
        let stub = LineWriterTests.Stub(Array(repeating: .success(#"{"say": "mail party"}"#), count: 30))
        let lines = Lines()
        let run = try runtime(stub, speech: true, clock: clock, log: lines)
        defer { run.stop() }
        try start(run, speech: true)
        XCTAssertTrue(run.home.sync { run.oneVoice })
        awake(run, clock)
        run.home.sync { run.dev(Data(#"{"dev":"presence","idle_ms":0,"key_idle_ms":0}"#.utf8)) }
        // A line of the writer's, then two minutes on, three mails.
        let spoke = clock.now
        run.home.sync { run.run([.record(Event.did("hi there", for: nil, action: "mind", by: "mind", at: clock.now))]) }
        clock.now += 2 * 60_000
        for _ in 0..<3 {
            run.home.sync { run.dev(Data(#"{"dev":"signal","name":"mail"}"#.utf8)) }
            clock.now += 5000
            settle(run)
        }
        let noticed = { run.home.sync { run.harness.log.events.first { $0.kind == Event.did && $0[NoticingRules.fact]?.string == "mail burst" } } }
        var minutes = 0
        while noticed() == nil, minutes < 40 {
            run.home.sync { run.dev(Data(#"{"dev":"presence","idle_ms":0,"key_idle_ms":0}"#.utf8)) }
            clock.now += 60_000
            run.home.sync { run.tick() }
            settle(run)
            eventually("the pass") { run.home.sync { run.harness.idle } }
            minutes += 1
        }
        let did = try XCTUnwrap(noticed(), "it plays: \(lines.all)")
        XCTAssertLessThan(did.at - spoke, 11 * 60_000, "while the head is still talked out")
        XCTAssertEqual(did[NoticingRules.writerWordsFact], true, "it said nothing itself")
        XCTAssertNil(did[NoticingRules.lineFact], "its line isn't spent")
        XCTAssertFalse(stub.texts.contains { $0.contains("noticed something of the person's day") }, "no wake")
        XCTAssertFalse(run.home.sync { run.harness.log.events.contains { $0["by"]?.string == "mind" && $0.at >= did.at } })
    }

    /// Your alert in one voice: the card answers that its words are the
    /// writer's (so the Mac plays no recorded take), its record says so, and
    /// the writer is woken through the speaking head with the alert's facts
    /// alone, "a meeting in 5 minutes". With its voice off in the alerts'
    /// settings, no wake. Off one voice, the card's take is the voice.
    func testInOneVoiceAnAlertsWordsAreTheWriters() throws {
        let clock = VirtualClock(harnessT0)
        let stub = LineWriterTests.Stub([.success(#"{"say": "five minutes, go go"}"#), .success(#"{"say": ""}"#)])
        let run = try runtime(stub, speech: true, clock: clock)
        defer { run.stop() }
        try start(run, speech: true)
        XCTAssertTrue(run.home.sync { run.oneVoice })
        let report = try XCTUnwrap(Signal.Alert.report("calendar_alert", addressed: false, ["kind": "meeting", "minutes": 5, "items": 1]))
        let answered = DispatchSemaphore(value: 0)
        let box = Lines()
        run.alert(report, key: "k1", answer: { shows, writerWords in
            box.add("\(shows) \(writerWords)")
            answered.signal()
        })
        XCTAssertEqual(answered.wait(timeout: .now() + 5), .success)
        XCTAssertEqual(box.all, ["true true"], "it shows, and its words are the writer's")
        let woken = stub.texts.count
        run.alertShown(report, key: "k1", writerWords: true, spoken: true)
        settle(run)
        let did = run.home.sync { run.harness.log.events.last { $0.action == NoticingRules.askedAction } }
        XCTAssertEqual(did?[NoticingRules.writerWordsFact], true)
        XCTAssertEqual(stub.texts.count, woken + 1)
        let wake = stub.texts.last ?? ""
        XCTAssertTrue(wake.contains("NOW: the person's own notice just showed on the Mac: a meeting in 5 minutes."), wake)
        let said = run.home.sync { run.harness.log.events.last { $0["by"]?.string == "mind" } }
        XCTAssertEqual(said?["message"]?.string, "five minutes, go go")
        // Its voice off in the alerts' settings: the card alone, told at
        // once that no line is owed.
        clock.now += 60 * 60_000
        let before = stub.texts.count
        let next = try XCTUnwrap(Signal.Alert.report("calendar_alert", addressed: false, ["kind": "reminder", "items": 1]))
        let settled = Lines()
        run.alertShown(next, key: "k2", writerWords: true, spoken: false, settled: { settled.add("settled") })
        settle(run)
        XCTAssertEqual(settled.all, ["settled"])
        XCTAssertEqual(run.home.sync { run.harness.log.events.filter { $0.action == NoticingRules.askedAction }.count }, 2)
        XCTAssertEqual(stub.texts.count, before, "no wake with the alerts' voice off")
    }

    /// Told by Boop on the board, in one voice: the writer is asked once,
    /// from the facts, with no card spoken of; and with no line of its, the
    /// pack's own shows after all.
    func testInOneVoiceAnAlertToldOnTheBoardIsNeverLost() throws {
        let clock = VirtualClock(harnessT0)
        let stub = LineWriterTests.Stub([.success(#"{"say": "five minutes, go go"}"#), .success(#"{"say": ""}"#)])
        let run = try runtime(stub, speech: true, clock: clock)
        defer { run.stop() }
        try start(run, speech: true)
        let report = try XCTUnwrap(Signal.Alert.report("calendar_alert", addressed: false, ["kind": "meeting", "minutes": 5, "items": 1]))
        let woken = stub.texts.count
        run.alertTold(report, key: "k1")
        settle(run)
        XCTAssertEqual(stub.texts.count, woken + 1)
        let wake = stub.texts.last ?? ""
        XCTAssertTrue(wake.contains("tells them of now: a meeting in 5 minutes."), wake)
        XCTAssertFalse(wake.contains("its card has the rest"), wake)
        let signs = { run.home.sync { run.harness.log.events.filter { $0.action == MomentOutput.outputName && $0.kind == Event.did }.compactMap { $0["sign"]?.string } } }
        XCTAssertEqual(signs(), [], "the words are the writer's")
        clock.now += 20 * 60_000
        run.alertTold(report, key: "k2")
        settle(run)
        ticks(run, clock, Int(Runtime.writerRemindMs / 1000) + 1)
        let own = ["a meeting's coming up", "meeting in 5 min. ready?", "5 min till your meeting"]
        XCTAssertEqual(signs().count, 1, "the pack's line, with none of the writer's: \(signs())")
        XCTAssertTrue(signs().allSatisfy(own.contains), "\(signs())")
        // Not out loud: the sign alone, and the writer isn't asked.
        clock.now += 20 * 60_000
        let before = stub.texts.count
        run.alertTold(report, key: "k3", spoken: false)
        settle(run)
        XCTAssertEqual(stub.texts.count, before)
        XCTAssertEqual(signs().count, 2, "\(signs())")
        XCTAssertTrue(signs().allSatisfy(own.contains), "\(signs())")
    }

    /// Your alert's words in one voice are the writer's, but never lost:
    /// where the writer fails them (no line, no answer, none in time) the
    /// card's recorded take plays instead, once, and a line that comes
    /// after it is dropped. A line said plays no take.
    func testInOneVoiceAnAlertTheWriterFailsPlaysItsTake() throws {
        let clock = VirtualClock(harnessT0)
        let gate = DispatchSemaphore(value: 0)
        let lines = Lines()
        let stub = LineWriterTests.Stub([.success(#"{"say": "meeting, go"}"#), .success(#"{"say": ""}"#),
                                       .success(#"{"say": "too slow"}"#), .failure(.late)])
        let run = try runtime(stub, speech: true, clock: clock, log: lines)
        defer { run.stop() }
        try start(run, speech: true)
        XCTAssertTrue(run.home.sync { run.oneVoice })
        let fell = Lines(), told = Lines()
        var n = 0
        func show(_ kind: String) throws {
            n += 1
            clock.now += 20 * 60_000
            let report = try XCTUnwrap(Signal.Alert.report("calendar_alert", addressed: false, ["kind": .string(kind), "minutes": 5, "items": 1]))
            let take = "take \(n)"
            let said = "said \(n)"
            run.alertShown(report, key: "k\(n)", writerWords: true, spoken: true, fallback: { fell.add(take) }, settled: { told.add(said) })
            settle(run)
        }
        // A line said: no take, and the card is told its line came, so
        // it keeps its band up while the line plays (`AgendaController`).
        try show("meeting")
        XCTAssertEqual(run.home.sync { run.harness.log.events.last { $0["by"]?.string == "mind" }?["message"]?.string }, "meeting, go")
        XCTAssertEqual(fell.all, [])
        XCTAssertEqual(told.all, ["said 1"])
        // No line: the take at once.
        try show("reminder")
        XCTAssertEqual(fell.all, ["take 2"])
        // None in time: the take at `writerRemindMs`, once, and the late line dropped.
        stub.gate = gate
        try show("meeting")
        XCTAssertEqual(fell.all, ["take 2"], "the writer has a few seconds")
        ticks(run, clock, Int(Runtime.writerRemindMs / 1000))
        XCTAssertEqual(fell.all, ["take 2", "take 3"])
        gate.signal()
        settle(run)
        ticks(run, clock, 2)
        XCTAssertEqual(fell.all, ["take 2", "take 3"], "once")
        XCTAssertFalse(run.home.sync { run.harness.log.events.contains { $0["message"]?.string == "too slow" } }, "the late line is dropped")
        XCTAssertTrue(lines.all.contains("writer: its line about your alert came after the recorded one, so it's dropped"), "\(lines.all)")
        // No answer at all: the take.
        stub.gate = nil
        try show("invitation")
        XCTAssertEqual(fell.all, ["take 2", "take 3", "take 4"])
        XCTAssertEqual(told.all, ["said 1"], "a take that fell back tells the card itself")
    }

    /// What the writer is told of a noticing is made of its facts alone,
    /// even where a report's facts held more than the catalog allows (a
    /// title, an app, a bundle id, a mail's subject, a city): each source
    /// and pattern, built with them planted. The card's words and the
    /// readers' never reach it by type: a card's title lives in
    /// `AgendaController` alone, and a reader hands on only a
    /// `Signal.Report`, which `WriterAnswer.yourAlert` reads by kind, minutes
    /// and items.
    func testWhatTheWriterIsToldOfANoticingIsItsFactsAlone() throws {
        let planted: [String: JSONValue] = ["title": "Secret Board Review", "app": "Slack", "bundle": "com.tinyspeck.slackmacgap",
                                            "subject": "Your invoice from Acme", "city": "Reykjavik", "heading": "Dentist at 3",
                                            "name": "Dr Who"]
        let at = harnessT0
        var told: [String] = []
        for (name, phase, own) in [("rain", Event.Phase.start, [:]), ("app", .start, ["category": "code"]), ("mail", nil, ["new": 3]),
                                   ("hot", .start, ["degrees": 33]), ("meeting", .end, [:]), ("break", .end, [:]),
                                   ("stretch", .start, [:])] as [(String, Event.Phase?, [String: JSONValue])] {
            let facts = planted.merging(own) { _, new in new }
            guard let labels = Signal.catalog[name]?.entry.labels(phase, facts: facts) else { continue }
            var d = Derived.Facts()
            d.today = 4
            d.recent = 3
            d.hour = 3
            d.lastedMs = 70 * 60_000
            for kind in [NoticingRules.Seen.Kind.signal(seq: 9), .open(since: at - 70 * 60_000), .day(ranMs: 5 * 3_600_000)] {
                let seen = NoticingRules.Seen(kind, name: name, phase: phase, labels: labels, facts: facts, derived: d, at: at)
                for p in NoticingRules.Pattern.allCases {
                    let n = NoticingRules.Noticing(report: name, pattern: p, face: "curious", clip: "look-around",
                                               line: NoticingRules.Line(row: "", text: "", take: nil),
                                               what: NoticingRules.what(seen, name: "Pip"), short: NoticingRules.short(p, seen))
                    told.append(WriterAnswer.noticed(n, name: "Pip"))
                }
            }
        }
        XCTAssertGreaterThan(told.count, 50)
        let page = told.joined(separator: "\n")
        for value in planted.values.compactMap(\.string) {
            XCTAssertFalse(page.contains(value), "\(value) told to the writer")
        }
        XCTAssertTrue(page.contains("It started raining"), page)
    }

    /// The writer's page in one voice never holds what a card, an app or a
    /// message says, nor your weather city, whatever a source or a dev
    /// line plants in a report: only the facts the catalog allows reach
    /// the transcript, and the writer is told only what a noticing's or an
    /// alert's facts say.
    func testTheWritersPageHoldsNoTitleAppMailOrCity() throws {
        let clock = VirtualClock(harnessT0)
        let stub = LineWriterTests.Stub(Array(repeating: .success(#"{"say": ""}"#), count: 20))
        let logged = Lines()
        let run = try runtime(stub, speech: true, clock: clock, log: logged)
        defer { run.stop() }
        run.home.sync { run.saveSettings { $0.weatherCity = "Reykjavik" } }
        try start(run, speech: true)
        XCTAssertTrue(run.home.sync { run.oneVoice })
        // No whim at a check-in (the rules' roll, seeded by the clock on the
        // wall): one would hold the first noticing back for a minute.
        run.home.sync { run.rules = nil }
        awake(run, clock)
        run.home.sync { run.dev(Data(#"{"dev":"presence","idle_ms":0,"key_idle_ms":0}"#.utf8)) }
        let planted: [String: JSONValue] = ["title": "Secret Board Review", "app": "Slack", "bundle": "com.tinyspeck.slackmacgap",
                                            "subject": "Your invoice from Acme", "city": "Reykjavik", "heading": "Dentist at 3"]
        let lines = [
            #"{"dev":"signal","name":"rain","phase":"start","facts":PLANT}"#,
            #"{"dev":"signal","name":"app","phase":"start","facts":PLANT_CODE}"#,
            #"{"dev":"signal","name":"mail","facts":PLANT_MAIL}"#,
            #"{"dev":"signal","name":"hot","phase":"start","facts":PLANT_HOT}"#,
            #"{"dev":"signal","name":"calendar_alert","facts":PLANT_ALERT}"#,
            #"{"dev":"signal","name":"mail_alert","facts":PLANT}"#,
        ]
        let json = { (extra: [String: JSONValue]) -> String in
            let data = try! JSONSerialization.data(withJSONObject: planted.merging(extra) { _, new in new }.mapValues(\.foundation))
            return String(decoding: data, as: UTF8.self)
        }
        for line in lines {
            clock.now += 25 * 60_000
            let text = line.replacingOccurrences(of: "PLANT_CODE", with: json(["category": "code"]))
                .replacingOccurrences(of: "PLANT_MAIL", with: json(["new": 3]))
                .replacingOccurrences(of: "PLANT_HOT", with: json(["degrees": 33]))
                .replacingOccurrences(of: "PLANT_ALERT", with: json(["kind": "meeting", "minutes": 5, "addressed": "no"]))
                .replacingOccurrences(of: "PLANT", with: json([:]))
            awake(run, clock)
            run.home.sync { run.dev(Data(#"{"dev":"presence","idle_ms":0,"key_idle_ms":0}"#.utf8)) }
            let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
            let report = try XCTUnwrap(Runtime.report(object), text)
            if report.labels.sort == .alert {
                // As the card shows, the way the Mac window tells it.
                run.alertShown(report, key: "\(report.name) \(clock.now)", writerWords: true)
            } else {
                run.home.sync { run.dev(Data(text.utf8)) }
            }
            answered(run)
            // A moment that came while an answer was on its way goes at a tick.
            clock.now += 5000
            run.home.sync { run.tick() }
            answered(run)
        }
        let page = stub.texts.joined(separator: "\n")
        // The noticings that reached it, by their facts alone: rain, the
        // mail, the heat (an app's start is small talk, for a check-in).
        for what in ["noticed something of the person's day: It started raining.", "noticed something of the person's day: Mail arrived: 3 today.",
                     "noticed something of the person's day: It's hot out."] {
            XCTAssertTrue(page.contains(what), "\(what) reached the writer: \(page)")
        }
        XCTAssertTrue(page.contains("a meeting in 5 minutes"), "the alert reached the writer: \(page)")
        XCTAssertTrue(page.contains("new mail. Their own notice"), "the mail alert reached the writer: \(page)")
        for value in planted.values.compactMap(\.string) {
            XCTAssertFalse(page.contains(value), "\(value) on the writer's page")
        }
        // Nor anywhere in the transcript.
        let transcript = run.home.sync { run.harness.log.events.map { "\($0.data)" }.joined(separator: "\n") }
        for value in planted.values.compactMap(\.string) {
            XCTAssertFalse(transcript.contains(value), "\(value) in the transcript")
        }
    }
}
