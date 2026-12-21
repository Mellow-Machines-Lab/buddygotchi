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

        /// `asks` false: the feelings only offer the palm, never ask it,
        /// so no win here is a high five worded by the mind.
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
    /// (Its palm is only offered: a high five asked is never routine.)
    @MainActor func testTheRoutineWakesTheMindNowAndThen() throws {
        try requirePack("boop")
        let short = AsidesTests().win(minutes: 3)
        let first = Rig(oneVoice: true, asks: false)
        let result = first.run(AsidesTests.finish, short)
        XCTAssertEqual(first.left.map(\.routine), [true])
        XCTAssertEqual(result?.facts[MomentOutput.routineSaidFact], true, "the rest starts")
        XCTAssertEqual(first.react.lastRoutineSaidAt, AsidesTests.finish.at)
        XCTAssertEqual(Self.takes(first.sent), [])
        // Ten minutes later: the face only, no wake.
        let resting = Rig(oneVoice: true, asks: false)
        resting.react.lastRoutineSaidAt = AsidesTests.finish.at - 10 * 60_000
        resting.run(AsidesTests.finish, short)
        XCTAssertEqual(resting.left, [])
        XCTAssertEqual(Self.takes(resting.sent), [], "and not the win's one word either")
        XCTAssertNotNil(resting.sent.first?.anim)
        // A faded day: no wake.
        let faded = Rig(oneVoice: true, spoken: 100_000, asks: false)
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

    /// A resting mind (after trouble) is no voice:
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
    private func runtime(_ stub: any MindSession, speech: Bool, clock: VirtualClock, link: FakeTransport? = nil) throws -> Runtime {
        try Runtime.setUp(stateDir: dir, name: "Pip")
        try AppSettings.update(in: dir) { $0.mind = .claude }
        let steering = try Steering(directory: CharacterPack.active.directory.appendingPathComponent("steering"))
        var options = Runtime.Options(stateDir: dir, socketPath: dir.appendingPathComponent("unused").path, link: link, steering: steering)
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

    /// One voice off (no speech key): a touch's line on the sign is a
    /// musing's, 12 minutes after the last, and a silence the mind chose
    /// counts as said.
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
        let silence = run.home.sync { run.harness.log.events.last { $0.action == Feelings.Speaking.silence } }
        XCTAssertEqual(silence?["by"]?.string, "mind", "the silence it chose is kept, and counts as said")
        clock.now += 31_000
        _ = picked(run, clock)
        XCTAssertEqual(stub.texts.count, woken + 1, "twelve minutes between, with the line only shown")
    }

    /// Hushed, nothing wakes the mind for words, not a long turn's win;
    /// with the hush over, the next long win does.
    func testAHushLeavesNoRoomForWords() throws {
        try requirePack("boop")
        let clock = VirtualClock(harnessT0)
        let stub = LiveMindTests.Stub([.success(#"{"say": "finally!"}"#)])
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

    // MARK: A reminder of a request that waits on you

    /// A mind that answers a reminder's wake with `line` (after `gate`,
    /// when set) and every other wake with silence, at once.
    final class Minder: MindSession, @unchecked Sendable {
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

        func ask(_ text: String, within seconds: TimeInterval) async -> Result<String, MindError> {
            lock.withLock { asked.append(text) }
            guard text.contains(MindPage.alert) else { return .success(#"{"say": ""}"#) }
            hold()
            return .success(#"{"say": "\#(line)"}"#)
        }

        private func hold() { gate?.wait() }

        func close() {}
    }

    /// A claude request for a Bash call on "jetpack", in one voice, on a
    /// board that rings and speaks reminders.
    private func waiting(_ mind: Minder, speech: Bool = true) throws -> (Runtime, FakeTransport, VirtualClock) {
        let clock = VirtualClock(harnessT0), transport = FakeTransport()
        let run = try runtime(mind, speech: speech, clock: clock, link: transport)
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

    /// In one voice the first reminder wakes the mind with who waits,
    /// where, for how long and which reminder it is; its line is said, and
    /// no recorded take plays.
    func testInOneVoiceAReminderIsTheMindsLine() throws {
        try requirePack("boop")
        let mind = Minder(line: "claude wants a yes on jetpack")
        let (run, transport, clock) = try waiting(mind)
        defer { run.stop() }
        XCTAssertTrue(run.home.sync { run.oneVoice })
        ticks(run, clock, 4)
        let wake = try XCTUnwrap(mind.texts.last { $0.contains(MindPage.alert) })
        XCTAssertTrue(wake.contains("NOW: claude on jetpack just started waiting for the person's OK. Reminder 1 of 3. "), wake)
        XCTAssertTrue(wake.contains("May speak: yes, out loud."), wake)
        ticks(run, clock, 10)
        let said = reminders(run)
        XCTAssertEqual(said.count, 1)
        XCTAssertEqual(said.first?["by"]?.string, "mind")
        XCTAssertEqual(said.first?["message"]?.string, "claude wants a yes on jetpack")
        XCTAssertEqual(said.first?["nudge"]?.int, 1)
        XCTAssertEqual(said.first?[MomentOutput.mindAloudFact]?.bool, true)
        let cues = transport.dos("react").filter { $0.contains(#""attn":"#) }
        XCTAssertFalse(cues.contains { $0.contains(#""take":"#) }, "no recorded nudge: \(cues)")
    }

    /// A mind too slow for the reminder: its recorded nudge plays at
    /// `mindRemindMs`, and the line that comes after is dropped.
    func testALateReminderFallsBackToTheRecordedOneOnce() throws {
        try requirePack("boop")
        let gate = DispatchSemaphore(value: 0)
        let mind = Minder(line: "hey, claude is waiting", gate: gate)
        let (run, transport, clock) = try waiting(mind)
        defer { run.stop() }
        ticks(run, clock, 4)
        XCTAssertNotNil(mind.texts.last { $0.contains(MindPage.alert) })
        XCTAssertEqual(reminders(run).count, 0, "the mind has a few seconds")
        ticks(run, clock, Int(Runtime.mindRemindMs / 1000))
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

    /// Off (no speech key, so no one voice): the recorded nudge plays, and
    /// the mind is never woken for it.
    func testWithTheMindOffTheRecordedReminderPlays() throws {
        try requirePack("boop")
        let mind = Minder(line: "never said")
        let (run, _, clock) = try waiting(mind, speech: false)
        defer { run.stop() }
        XCTAssertFalse(run.home.sync { run.oneVoice })
        ticks(run, clock, 4)
        XCTAssertNil(mind.texts.last { $0.contains(MindPage.alert) })
        let said = reminders(run)
        XCTAssertEqual(said.count, 1)
        XCTAssertEqual(said.first?["by"]?.string, "rule")
        XCTAssertEqual(said.first?["takes"]?.array?.count, 1)
    }

    /// In the core: one voice leaves each round's line to the mind (rings
    /// stay, the pointer of a pair goes), at most three; `reminded` plays
    /// the line or the take while the request waits, and nothing after.
    func testTheCoreLeavesEachRoundsLineToTheMind() throws {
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
        let cues = moments(fx).filter { $0.attentionID != nil }
        XCTAssertTrue(cues.allSatisfy { $0.say == nil }, "no take of the rules': only rings")
        XCTAssertEqual(cues.filter(\.ring).count, 2)
        let line = rig.core.reminded(asked[0], line: "claude waits on landing", at: rig.now)
        XCTAssertEqual(moments(line).first?.aloud, "claude waits on landing")
        XCTAssertEqual(moments(line).first?.attentionID, id)
        let take = rig.core.reminded(asked[0], line: nil, at: rig.now)
        XCTAssertEqual(moments(take).first?.say?.takes, [asked[0].take])
        rig.send(.activity, tool: "Bash", done: true)
        XCTAssertNil(rig.state.attn)
        XCTAssertEqual(rig.core.reminded(asked[0], line: "too late", at: rig.now), [], "answered: nothing plays")
    }

    /// An unverified Codex permission hook is no request: in one voice it
    /// wakes no mind and plays nothing.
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
        XCTAssertTrue(moments(fx).filter { $0.attentionID != nil }.isEmpty)
    }

    // MARK: The high five

    /// A high five asked at a win, in one voice: the mind is told to word
    /// the ask, even where the routine rest keeps a routine win quiet, and
    /// the palm waits the longer wait; off, the payoff's recorded word rides
    /// the invite.
    @MainActor func testAHighFiveAskIsTheMindsToWord() throws {
        try requirePack("boop")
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

    /// The high five's end, in one voice: your hand wakes the mind for the
    /// payoff, a miss for a small line or silence; an offer, a cut or
    /// another pose wakes nothing. Off, nothing wakes.
    func testTheHighFivesEndWakesTheMindInOneVoice() throws {
        try requirePack("boop")
        for speech in [true, false] {
            let clock = VirtualClock(harnessT0)
            let mind = Minder(line: "")
            let run = try runtime(mind, speech: speech, clock: clock)
            try start(run, speech: speech)
            func end(_ did: String, pose: String = "palm", offer: Bool = false) -> String? {
                clock.now += 20_000
                let before = mind.texts.count
                run.home.sync {
                    var facts: [String: JSONValue] = [InviteLedger.askedFact: .string(pose)]
                    if offer { facts[InviteLedger.offerFact] = true }
                    run.harness.emit(Event.did("", for: nil, action: MomentOutput.outputName, by: "rule", facts: facts, at: clock.now))
                    run.device(#"{"t":"ev","kind":"invite","did":"\#(did)","data":{"skit":"win","touch":"tap","ms":1300}}"#)
                }
                settle(run)
                return mind.texts.count > before ? mind.texts.last : nil
            }
            let answered = end("answered"), missed = end("missed"), cut = end("cut")
            let offered = end("answered", offer: true), lean = end("answered", pose: "lean")
            run.stop()
            try? FileManager.default.removeItem(at: dir)
            guard speech else {
                XCTAssertEqual([answered, missed, cut, offered, lean].compactMap { $0 }, [], "off: the board's payoff alone")
                continue
            }
            XCTAssertTrue(answered?.contains("NOW: " + MindPage.highFive(.answered, name: "Pip")!) == true, answered ?? "no wake")
            XCTAssertTrue(missed?.contains("NOW: " + MindPage.highFive(.missed, name: "Pip")!) == true, missed ?? "no wake")
            XCTAssertNil(cut)
            XCTAssertNil(offered)
            XCTAssertNil(lean)
        }
    }
}
