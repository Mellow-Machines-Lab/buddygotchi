import AgentHooks
import Foundation
import MellowHarness
import XCTest
@testable import BoopDevKit
@testable import BoopKit

/// One voice (`Runtime.oneVoice`, `MomentOutput.oneVoice`): where the mind
/// speaks aloud, the rules keep the face, the move and the rest, at once,
/// and leave every word and sound of Boop's voice to the mind, which they
/// wake instead. Off, the rules speak as they always did.
final class OneVoiceTests: XCTestCase {
    typealias Facts = [String: JSONValue]

    /// The react output on its own, in one voice or not, with what it left to the mind.
    @MainActor final class Rig {
        let rig = InviteRig()
        var left: [MomentOutput.Withheld] = []
        var react: MomentOutput { rig.react }

        init(oneVoice: Bool, spoken: Int = 3) {
            rig.inviting()
            var n = Normals.opening(day: "2026-12-24", Normals())
            n.days[0].spoken = spoken
            react.remarking = MomentOutput.Remarking(normals: { n }, minutes: { _ in 0 })
            react.oneVoice = { oneVoice }
            react.toMind = { [unowned self] in left.append($0) }
        }

        @discardableResult
        func run(_ e: Event, _ facts: Facts, face: String = "happy") -> OutputResult? { rig.run(e, facts, face: face) }
        var sent: [Moment] { rig.sent }
    }

    static func takes(_ moments: [Moment]) -> [Take] { moments.flatMap { $0.say?.takes ?? [] } }

    static func poke(_ at: Int64) -> Event { Event(at: at, source: .device, type: .poke, specificType: "input") }

    /// A long win: off, a take and an aside behind the finish; in one
    /// voice, the same finish, face and invite at once, with no take, no
    /// words on the sign and no payoff word, and the mind is woken once.
    @MainActor func testOneVoiceKeepsTheFaceAndLeavesTheWords() throws {
        try requirePack("boop")
        let facts = AsidesTests().win(minutes: 20)
        let off = Rig(oneVoice: false), on = Rig(oneVoice: true)
        off.run(AsidesTests.finish, facts)
        let result = try XCTUnwrap(on.run(AsidesTests.finish, facts))
        XCTAssertFalse(Self.takes(off.sent).isEmpty, "off: the rules speak")
        XCTAssertTrue(off.left.isEmpty)
        XCTAssertEqual(on.sent.count, 1, "no aside queued behind the finish")
        let finish = try XCTUnwrap(on.sent.first), was = try XCTUnwrap(off.sent.first)
        XCTAssertEqual([finish.anim, finish.mood, finish.outcome], [was.anim, was.mood, was.outcome])
        XCTAssertEqual([finish.loops, finish.turn], [was.loops, was.turn])
        XCTAssertEqual(finish.say?.takes, [], "a say with no take, as a reaction always has")
        XCTAssertNil(finish.aloud)
        XCTAssertNil(finish.sign)
        XCTAssertEqual(finish.invite?.pose, .palm, "the high five is still asked")
        XCTAssertNil(finish.invite?.say, "but its payoff says no word")
        XCTAssertEqual(on.left.map(\.routine), [false])
        XCTAssertEqual(on.left.first?.about.seq, AsidesTests.finish.seq)
        XCTAssertEqual(result.facts["takes"], .array([]))
        XCTAssertFalse(result.message.contains("said"), result.message)
    }

    /// A routine win wakes the mind only as the routine rule lets it speak:
    /// the first, not the next within 30 minutes, not on a faded day; a
    /// third failed check always does. None says a word of the rules'.
    @MainActor func testTheRoutineWakesTheMindNowAndThen() throws {
        try requirePack("boop")
        let short = AsidesTests().win(minutes: 3)
        let first = Rig(oneVoice: true)
        let result = first.run(AsidesTests.finish, short)
        XCTAssertEqual(first.left.map(\.routine), [true])
        XCTAssertEqual(result?.facts[MomentOutput.routineSaidFact], true, "the rest starts")
        XCTAssertEqual(first.react.lastRoutineSaidAt, AsidesTests.finish.at)
        XCTAssertEqual(Self.takes(first.sent), [])
        // Ten minutes later: the face only, no wake.
        let resting = Rig(oneVoice: true)
        resting.react.lastRoutineSaidAt = AsidesTests.finish.at - 10 * 60_000
        resting.run(AsidesTests.finish, short)
        XCTAssertEqual(resting.left, [])
        XCTAssertEqual(Self.takes(resting.sent), [], "and not the win's one word either")
        XCTAssertNotNil(resting.sent.first?.anim)
        // A faded day: no wake.
        let faded = Rig(oneVoice: true, spoken: 100_000)
        faded.run(AsidesTests.finish, short)
        XCTAssertEqual(faded.left, [])
        // A third failed check is no routine: it wakes the mind inside the rest.
        let third = Rig(oneVoice: true)
        third.react.lastRoutineSaidAt = AsidesTests.check.at - 60_000
        third.run(AsidesTests.check, AsidesTests().check("failed", before: 2), face: "annoyed")
        XCTAssertEqual(third.left.map(\.routine), [false])
        XCTAssertEqual(Self.takes(third.sent), [])
    }

    /// A poke: off, "Hey!"; in one voice, the face alone and a wake, then
    /// the touch's own rest holds the next.
    @MainActor func testAPokeIsAReflexForTheMind() throws {
        try requirePack("boop")
        let off = Rig(oneVoice: false)
        off.run(Self.poke(1000), [:], face: "curious")
        XCTAssertEqual(Self.takes(off.sent).map(\.text), ["Hey!"])
        let on = Rig(oneVoice: true)
        on.run(Self.poke(1000), [:], face: "curious")
        XCTAssertEqual(Self.takes(on.sent), [])
        XCTAssertEqual(on.sent.count, 1, "the face still plays")
        XCTAssertEqual(on.left.count, 1)
        on.run(Self.poke(5000), [:], face: "curious")
        XCTAssertEqual(on.left.count, 1, "a run of pokes is one moment")
        let wake = MindPage.voiced(Self.poke(1000), facts: [:], name: "Pip", routine: false)
        XCTAssertEqual(wake, "the person poked Pip. " + MindPage.reflex)
    }

    /// A status sign isn't Boop's words: a fix's "fixed" with its XP stays.
    @MainActor func testAStatusSignStays() throws {
        try requirePack("boop")
        let on = Rig(oneVoice: true)
        on.react.earned = { _ in (.fixes, 5) }
        on.run(AsidesTests.check, AsidesTests().check("ok", before: 2))
        XCTAssertEqual(on.sent.first?.sign, MomentOutput.fixedSign)
        XCTAssertEqual(on.sent.first?.xp, 5)
        XCTAssertEqual(Self.takes(on.sent), [])
        XCTAssertEqual(on.left.count, 1, "a fix spoke, so the mind is woken")
    }

    /// A resting mind (trouble, or the hour's wakes spent) is no voice:
    /// the rules keep theirs meanwhile.
    func testAMindAtRestIsNoVoice() {
        let mind = LiveMind(tool: .claude, make: { _ in nil }, seed: { "S" })
        XCTAssertFalse(mind.resting(at: 0))
        let done = DispatchSemaphore(value: 0)
        mind.wake(at: 0, day: "d", heart: "h", moment: "m", words: false, maySpeak: true) { _ in done.signal() }
        XCTAssertEqual(done.wait(timeout: .now() + 5), .success)
        XCTAssertTrue(mind.resting(at: 1000), "no tool found: it rests")
        XCTAssertFalse(mind.resting(at: LiveMind.restMs + 1))
    }

    // MARK: Through the runtime

    private let dir = URL(fileURLWithPath: "/tmp/boop-ov-\(UUID().uuidString.prefix(8))")

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    /// A runtime that thinks with `stub`, its speech written to a folder:
    /// with `speech`, a key, so the mind speaks aloud and one voice is on.
    private func runtime(_ stub: LiveMindTests.Stub, speech: Bool, clock: VirtualClock) throws -> Runtime {
        try Runtime.setUp(stateDir: dir, name: "Pip")
        try AppSettings.update(in: dir) { $0.mind = .claude }
        let steering = try Steering(directory: CharacterPack.active.directory.appendingPathComponent("steering"))
        var options = Runtime.Options(stateDir: dir, socketPath: dir.appendingPathComponent("unused").path, link: nil, steering: steering)
        options.readSpeechKey = { _ in speech ? "a-key" : nil }
        options.speechFolder = dir.appendingPathComponent("speech")
        options.mindSession = { _, _, _ in stub }
        options.clock = { clock.now }
        options.wallClock = { clock.now }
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
        let session = URLSession(configuration: config), folder = dir.appendingPathComponent("speech")
        run.home.sync { run.speaker = LiveSpeaker(key: { speech ? "a-key" : nil }, session: session, folder: folder) }
        settle(run)
    }

    private func settle(_ run: Runtime) {
        for _ in 0..<12 { run.home.sync {}; Thread.sleep(forTimeInterval: 0.05) }
        run.home.sync {}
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
    /// mind as a reflex; the next touch inside 30 s doesn't, one after does.
    func testInOneVoiceYourHandIsAReflexEvery30Seconds() throws {
        try requirePack("boop")
        let clock = VirtualClock(harnessT0)
        let stub = LiveMindTests.Stub([.success(#"{"say": "whoa!"}"#), .success(#"{"say": ""}"#), .success(#"{"say": ""}"#)])
        let run = try runtime(stub, speech: true, clock: clock)
        defer { run.stop() }
        try start(run, speech: true)
        XCTAssertTrue(run.home.sync { run.oneVoice })
        awake(run, clock)
        let woken = stub.texts.count
        let first = picked(run, clock)
        XCTAssertEqual(ruled(run, about: first)?["takes"], .array([]), "the face, and no take")
        XCTAssertEqual(stub.texts.count, woken + 1)
        XCTAssertTrue(stub.texts.last?.contains("NOW: the person just picked Pip up. \(MindPage.reflex).") == true, stub.texts.last ?? "")
        let line = run.home.sync { run.harness.log.events.last { $0["by"]?.string == "mind" } }
        XCTAssertEqual(line?["message"]?.string, "whoa!")
        XCTAssertEqual(line?[MomentOutput.touchWordFact]?.bool, true, "a touch's answer: not the day's speech")
        clock.now += Runtime.mindTouchOneVoiceMs - 5000
        _ = picked(run, clock)
        XCTAssertEqual(stub.texts.count, woken + 1, "inside 30 s of the last touch's wake")
        clock.now += 5000
        _ = picked(run, clock)
        XCTAssertEqual(stub.texts.count, woken + 2)
    }

    /// One voice off (no speech key): a touch wakes the mind once in ten
    /// minutes, as before.
    func testWithNoSpeechYourHandWakesTheMindAsBefore() throws {
        try requirePack("boop")
        let clock = VirtualClock(harnessT0)
        let stub = LiveMindTests.Stub([.success(#"{"say": ""}"#), .success(#"{"say": ""}"#)])
        let run = try runtime(stub, speech: false, clock: clock)
        defer { run.stop() }
        try start(run, speech: false)
        XCTAssertFalse(run.home.sync { run.oneVoice })
        awake(run, clock)
        let woken = stub.texts.count
        _ = picked(run, clock)
        XCTAssertEqual(stub.texts.count, woken + 1)
        clock.now += Runtime.mindTouchOneVoiceMs + 1000
        _ = picked(run, clock)
        XCTAssertEqual(stub.texts.count, woken + 1, "ten minutes between, with the line only shown")
    }

    /// One voice on: an ordinary turn's win, which the rules would have
    /// voiced, wakes the mind as routine, and the next within 30 minutes
    /// doesn't; neither plays a take.
    func testInOneVoiceARoutineWinWakesTheMindNowAndThen() throws {
        try requirePack("boop")
        let clock = VirtualClock(harnessT0)
        let stub = LiveMindTests.Stub([.success(#"{"say": ""}"#), .success(#"{"say": ""}"#)])
        let run = try runtime(stub, speech: true, clock: clock)
        defer { run.stop() }
        try start(run, speech: true)
        let woken = stub.texts.count
        turn(run, clock, minutes: 3)
        XCTAssertEqual(stub.texts.count, woken + 1)
        XCTAssertTrue(stub.texts.last?.contains("NOW: an agent's turn just finished, and it worked. \(MindPage.routine).") == true,
                      stub.texts.last ?? "")
        clock.now += 60_000
        turn(run, clock, minutes: 3)
        XCTAssertEqual(stub.texts.count, woken + 1, "the routine rests 30 minutes")
        let rules = run.home.sync { run.harness.log.events.filter { $0.kind == Event.did && $0.action == MomentOutput.outputName && $0["by"]?.string != "mind" } }
        XCTAssertFalse(rules.contains { $0["takes"]?.array?.isEmpty == false }, "no take of the rules'")
    }

    /// A mind that answers too late gives the moment no voice: no line, and
    /// no recorded take played late in its place.
    func testALateAnswerLeavesTheMomentSilent() throws {
        try requirePack("boop")
        let clock = VirtualClock(harnessT0)
        let gate = DispatchSemaphore(value: 0)
        let stub = LiveMindTests.Stub([.success(#"{"say": "whoa!"}"#)], gate: gate)
        let run = try runtime(stub, speech: true, clock: clock)
        defer { run.stop() }
        try start(run, speech: true)
        awake(run, clock)
        let woken = stub.texts.count
        let first = picked(run, clock)
        XCTAssertEqual(stub.texts.count, woken + 1)
        clock.now += Runtime.mindFreshMs + 1
        gate.signal()
        settle(run)
        let events = run.home.sync { Array(run.harness.log.events) }
        XCTAssertNil(events.last { $0["by"]?.string == "mind" }, "too late: dropped")
        let rules = events.filter { $0.kind == Event.did && $0.action == MomentOutput.outputName && $0["by"]?.string != "mind" }
        XCTAssertFalse(rules.contains { $0["takes"]?.array?.isEmpty == false }, "no take, then or later")
        XCTAssertNotNil(ruled(run, about: first))
    }
}
