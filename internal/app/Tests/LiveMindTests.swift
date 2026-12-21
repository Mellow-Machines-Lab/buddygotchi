import Foundation
import MellowHarness
import XCTest
@testable import BoopDevKit
@testable import BoopKit

/// The mind with a stand-in session: no agent tool runs, and nothing leaves the Mac.
final class LiveMindTests: XCTestCase {
    /// Answers each wake with the next of `answers`, and keeps what it was asked.
    final class Stub: MindSession, @unchecked Sendable {
        let id = "stub"
        private let lock = NSLock()
        private var answers: [Result<String, MindError>]
        private(set) var asked: [String] = []
        private(set) var closed = false
        var turns: Int { lock.withLock { asked.count } }

        init(_ answers: [Result<String, MindError>]) { self.answers = answers }

        func ask(_ text: String, within seconds: TimeInterval) async -> Result<String, MindError> {
            lock.withLock {
                asked.append(text)
                return answers.isEmpty ? .failure(.late) : answers.removeFirst()
            }
        }

        func close() { lock.withLock { closed = true } }
        var texts: [String] { lock.withLock { asked } }
    }

    // MARK: The page

    func testReplyKeepsOnlyWhatItMaySay() {
        let r = MindPage.parse(#"Sure! {"heard": "Sad News", "at": "boop", "say": "“that board again.” i’m with you", "face": "affectionate"}"#)
        XCTAssertEqual(r?.heard, .sadNews)
        XCTAssertEqual(r?.at, .boop)
        XCTAssertEqual(r?.say, "that board again. i'm with you")
        XCTAssertEqual(r?.face, "affectionate")
        // A speech, an unknown face and an unknown reading are dropped, each alone.
        let long = MindPage.parse(#"{"heard":"angry","say":"\#(String(repeating: "much too long ", count: 20))","face":"evil"}"#)
        XCTAssertEqual(long, MindPage.Reply())
        XCTAssertNil(MindPage.parse("no json here"))
        XCTAssertEqual(MindPage.parse(#"{"say":"","note":"You have a demo on Friday."}"#)?.note, "You have a demo on Friday.")
        XCTAssertNil(MindPage.parse(#"{"say":"","note":"You saw a doctor today."}"#)?.note, "nothing private")
        XCTAssertNil(MindPage.parse(#"{"say": ""}"#)?.say)
        XCTAssertNil(MindPage.parse(#"{"say": "caf\u00e9 time"}"#)?.say)
    }

    func testWordsToAnAgentAreNeverRudeToBoop() {
        XCTAssertEqual(MindPage.happening(.rude, at: .boop), .rudeWords)
        XCTAssertEqual(MindPage.happening(.rude, at: .agent), .frustrated)
        XCTAssertNil(MindPage.happening(.kind, at: .agent))
        XCTAssertEqual(MindPage.happening(.kind, at: nil), .kindWords)
        XCTAssertNil(MindPage.happening(.joking, at: .boop))
    }

    func testWakeTextAndSeed() {
        let wake = MindPage.wake(rows: ["[09:48] a turn failed", "[09:49] You said to Pip: hi"], skipped: 3, heart: "Pip is sad.",
                                 moment: "the person just said this to Pip", words: true, maySpeak: false)
        XCTAssertEqual(wake, """
            (3 earlier rows left out)
            [09:48] a turn failed
            [09:49] You said to Pip: hi

            NOW: the person just said this to Pip. Pip is sad.
            May speak: no, so say is empty.
            HEARD? AT? SAY? FACE?
            """)
        let loud = MindPage.wake(rows: [], heart: "Pip is calm.", moment: "m", words: false, maySpeak: true, aloud: true)
        XCTAssertTrue(loud.contains("May speak: yes, out loud. Up to \(MindPage.spoken) characters."))
        XCTAssertTrue(MindPage.wake(rows: [], heart: "h", moment: "m", words: false, maySpeak: true)
            .contains("May speak: yes, on the sign only. At most \(MindPage.asked) characters."))
        // A long line is said whole, with a short form for the sign: the mind's own, else cut at a word.
        let long = "oh my god, the pricing section took claude 42 minutes and three faceplants, but it works"
        let own = MindPage.parse(#"{"say":"\#(long)","sign":"42 minutes. it works!"}"#)
        XCTAssertEqual([own?.say, own?.sign], [long, "42 minutes. it works!"])
        let cut = MindPage.parse(#"{"say":"\#(long)"}"#)
        XCTAssertEqual(cut?.sign, "oh my god, the pricing section took...")
        XCTAssertEqual(MindPage.parse(#"{"say":"claude broke the build"}"#)?.sign, "claude broke the build", "no topic is held back")
        XCTAssertNil(MindPage.parse(#"{"say":"\#(String(repeating: "blah ", count: 60))"}"#)?.say, "never a speech")
        let seed = MindPage.seed(name: "Pip", mind: "You are {name}. At most {max}. Faces: {faces}. Heard: {heard}.", personality: "PERSONALITY\nlively",
                                 notes: ["likes tea"], lately: [])
        XCTAssertTrue(seed.hasPrefix("You are Pip. At most \(MindPage.asked). Faces: calm, pleased"))
        XCTAssertTrue(seed.contains("Heard: kind, thanks, sorry, rude, joking, frustrated, sad_news, plain."))
        XCTAssertTrue(seed.hasSuffix("PERSONALITY\nlively\n\nKNOWS\n- likes tea"))
    }

    func testThePacksMindPageFillsEveryPlace() throws {
        let steering = try Steering(directory: CharacterPack.active.directory.appendingPathComponent("steering"))
        let page = try XCTUnwrap(steering.files["mind"])
        let seed = MindPage.seed(name: "Pip", mind: page, personality: "P", notes: [], lately: [])
        XCTAssertFalse(seed.contains("{name}") || seed.contains("{max}") || seed.contains("{faces}") || seed.contains("{heard}"))
        XCTAssertFalse(seed.contains("<!--"))
    }

    func testOnlyMomentsWorthWordsWake() {
        func e(_ type: Event.Kind, _ phase: Event.Phase? = nil, _ specific: String = "", _ data: [String: JSONValue] = [:]) -> Event {
            Event(at: 0, source: .device, type: type, phase: phase, specificType: specific, data: data)
        }
        XCTAssertEqual(MindPage.moment(e(.said, nil, "", ["words": "hi"]), facts: [:], name: "Pip")?.words, true)
        XCTAssertNil(MindPage.moment(e(.poke), facts: ["in_a_row": 1], name: "Pip"))
        XCTAssertNotNil(MindPage.moment(e(.poke), facts: ["in_a_row": 4], name: "Pip"))
        XCTAssertNil(MindPage.moment(e(.turn, .end), facts: ["outcome": "done", "length": "short"], name: "Pip"))
        // Routine: one failure, and a normal turn done. Worth words: the third failure in a row, a turn of ten minutes, a hard-won one.
        let failed: [String: JSONValue] = ["outcome": "failed", "length": "short"]
        XCTAssertNil(MindPage.moment(e(.turn, .end), facts: failed, name: "Pip", failsInARow: 2))
        XCTAssertEqual(MindPage.moment(e(.turn, .end), facts: failed, name: "Pip", failsInARow: 3)?.moment,
                       "an agent's turn failed, the 3rd in a row on this thread")
        XCTAssertNil(MindPage.moment(e(.turn, .end), facts: ["outcome": "done", "length": "very long", "length_ms": 360_000], name: "Pip"))
        XCTAssertEqual(MindPage.moment(e(.turn, .end), facts: ["outcome": "done", "length": "very long", "length_ms": 2_520_000], name: "Pip")?.moment,
                       "a turn of 42 minutes just finished, and it worked")
        XCTAssertNotNil(MindPage.moment(e(.turn, .end), facts: ["outcome": "done", "length": "long", "length_ms": 120_000, "checks_failed": 2], name: "Pip"))
        XCTAssertNotNil(MindPage.moment(e(.act, nil, "push", ["passed": true]), facts: [:], name: "Pip"))
        XCTAssertNil(MindPage.moment(e(.checkIn, nil, "working"), facts: [:], name: "Pip"))
        XCTAssertNotNil(MindPage.moment(e(.checkIn, nil, "idle"), facts: [:], name: "Pip"))
    }

    // MARK: The session's keeper

    private func wake(_ mind: LiveMind, at: Int64, day: String = "d1", words: Bool = false) -> MindPage.Reply? {
        let done = DispatchSemaphore(value: 0)
        let box = Box()
        mind.wake(at: at, day: day, heart: "calm.", moment: "m", words: words, maySpeak: true) { box.reply = $0; done.signal() }
        XCTAssertEqual(done.wait(timeout: .now() + 5), .success)
        return box.reply
    }

    final class Box: @unchecked Sendable { var reply: MindPage.Reply? }

    func testRowsGoOnceAndADayStartsANewSession() {
        let made = Box2()
        let mind = LiveMind(tool: .claude, make: { seed in
            let s = Stub([.success(#"{"say":"hello you"}"#), .success(#"{"say":""}"#)])
            made.add(s, seed)
            return s
        }, seed: { "SEED" })
        mind.row("row 1")
        mind.row("row 2")
        XCTAssertEqual(wake(mind, at: 0)?.say, "hello you")
        mind.row("row 3")
        XCTAssertEqual(mind.held(at: 1000, words: false), "asked just now")
        XCTAssertNil(mind.held(at: 1000, words: true))
        XCTAssertNil(wake(mind, at: 10_000)?.say)
        XCTAssertEqual(made.sessions.count, 1)
        XCTAssertEqual(made.seeds, ["SEED"])
        XCTAssertTrue(made.sessions[0].texts[0].hasPrefix("row 1\nrow 2\n"))
        XCTAssertTrue(made.sessions[0].texts[1].hasPrefix("row 3\n"))
        // The next day: the old session is closed, and a new one opens.
        _ = wake(mind, at: 20_000, day: "d2")
        XCTAssertEqual(made.sessions.count, 2)
        XCTAssertTrue(made.sessions[0].closed)
        if case .answering = mind.status {} else { XCTFail("\(mind.status)") }
    }

    final class Box2: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [(Stub, String)] = []
        func add(_ s: Stub, _ seed: String) { lock.withLock { all.append((s, seed)) } }
        var sessions: [Stub] { lock.withLock { all.map(\.0) } }
        var seeds: [String] { lock.withLock { all.map(\.1) } }
    }

    func testTroubleRestsAndKeepsTheRows() {
        let made = Box2()
        let mind = LiveMind(tool: .codex, make: { seed in
            let s = Stub(made.sessions.isEmpty ? [.failure(.signedOut)] : [.success(#"{"say":"back again"}"#)])
            made.add(s, seed)
            return s
        }, seed: { "S" })
        mind.row("kept row")
        XCTAssertNil(wake(mind, at: 0))
        XCTAssertEqual(mind.status, .trouble(.signedOut))
        XCTAssertEqual(mind.status.words(.codex), "Codex is signed out. Sign in to it again and Boop picks it back up.")
        XCTAssertEqual(mind.held(at: 60_000, words: true), "resting after trouble")
        // After the rest, a new session gets the row the failed one took.
        XCTAssertEqual(wake(mind, at: LiveMind.restMs + 1)?.say, "back again")
        XCTAssertEqual(made.sessions.count, 2)
        XCTAssertTrue(made.sessions[1].texts[0].hasPrefix("kept row\n"))
    }

    func testNoToolIsTroubleNotACrash() {
        let mind = LiveMind(tool: .claude, make: { _ in nil }, seed: { "S" })
        XCTAssertNil(wake(mind, at: 0))
        XCTAssertEqual(mind.status, .trouble(.notFound))
    }

    func testToolsOwnWordsForTrouble() {
        XCTAssertEqual(MindTrouble.read("Failed to authenticate: OAuth session expired"), .signedOut)
        XCTAssertEqual(MindTrouble.read("The model requires a newer version of Codex"), .tooOld)
        XCTAssertEqual(MindTrouble.read("You've hit your usage limit"), .limit)
        XCTAssertNil(MindTrouble.read("that board again"))
    }

    // MARK: The feelings read the mind's reading

    func testAHeardEventStandsInForTheKeyWords() {
        let log = Log()
        let said = log.append(Event(at: 1000, source: .mac, type: .said, specificType: "typed", data: ["words": "you're not stupid at all"]), now: 1000)
        let rules = RulesBrain(facts: { $0 == said.seq ? ["words": "you're not stupid at all"] : nil }, mood: { _, _ in ("calm", 1) })
        XCTAssertEqual(rules.tokens(log.view(now: 2000)).map(\.what), [.rudeWords])
        _ = log.append(Event(at: 1500, source: .boop, type: .heard, specificType: "kind",
                             data: ["about": .int(Int64(said.seq)), "at": "boop"]), now: 1500)
        XCTAssertEqual(rules.tokens(log.view(now: 2000)), [Feelings.Token(.kindWords, at: 1000)])
    }

    // MARK: Through the runtime

    private let dir = FileManager.default.temporaryDirectory.appendingPathComponent("boop-mind-\(UUID().uuidString)")

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    /// A runtime that thinks with `stub`, with nothing else outside it.
    private func runtime(_ stub: Stub, tool: MindTool? = .claude) throws -> Runtime {
        try Runtime.setUp(stateDir: dir, name: "Pip")
        try AppSettings.update(in: dir) { $0.mind = tool }
        let steering = try Steering(directory: CharacterPack.active.directory.appendingPathComponent("steering"))
        var options = Runtime.Options(stateDir: dir, socketPath: dir.appendingPathComponent("unused").path, link: nil, steering: steering)
        options.readSpeechKey = { _ in nil }
        options.mindSession = { _, _, _ in stub }
        return try Runtime(options)
    }

    private func settle(_ run: Runtime) {
        for _ in 0..<12 { run.home.sync {}; Thread.sleep(forTimeInterval: 0.05) }
        run.home.sync {}
    }

    func testYourWordsWakeTheMindAndItsReadingAndLineLand() throws {
        let stub = Stub([.success(#"{"heard": "kind", "at": "boop", "say": "aw. i knew it", "face": "affectionate"}"#)])
        let run = try runtime(stub)
        defer { run.stop() }
        try run.start()
        settle(run)
        run.said("you're not stupid at all")
        settle(run)
        XCTAssertEqual(stub.texts.count, 1)
        let wake = try XCTUnwrap(stub.texts.first)
        XCTAssertTrue(wake.contains("you're not stupid at all"), wake)
        XCTAssertTrue(wake.hasSuffix("HEARD? AT? SAY? FACE?"), wake)
        let events = run.home.sync { Array(run.harness.log.events) }
        let said = try XCTUnwrap(events.last { $0.type == .said })
        // The rules read "stupid" as rude; the mind's reading is kept about those words.
        let heard = try XCTUnwrap(events.last { $0.type == .heard })
        XCTAssertEqual(heard.specificType, "kind")
        XCTAssertEqual(heard["about"]?.int, Int64(said.seq))
        XCTAssertEqual(run.home.sync { run.rules?.tokens(run.harness.log.view(now: run.options.clock())).map(\.what) }, [.kindWords])
        // Its line is a did of its own, by the mind, about the same words.
        let did = try XCTUnwrap(events.last { $0["by"]?.string == "mind" })
        XCTAssertEqual(did["message"]?.string, "aw. i knew it")
        XCTAssertEqual(run.home.sync { run.mindSaid?.words }, "aw. i knew it")
    }

    func testOffInSettingsNothingIsAsked() throws {
        let stub = Stub([.success(#"{"say": "hello there"}"#)])
        let run = try runtime(stub, tool: nil)
        defer { run.stop() }
        try run.start()
        settle(run)
        run.said("hello boop")
        settle(run)
        XCTAssertEqual(stub.texts, [])
        XCTAssertNil(run.home.sync { run.liveMind })
        // Turned on in Settings, the next words are asked.
        run.setMind(.codex)
        settle(run)
        run.said("hello again")
        settle(run)
        XCTAssertEqual(stub.texts.count, 1)
        XCTAssertEqual(AppSettings.load(from: dir).mind, .codex)
    }

    func testAQuietBoopShowsNoLine() throws {
        let stub = Stub([.success(#"{"heard": "plain", "say": "still here"}"#)])
        let run = try runtime(stub)
        defer { run.stop() }
        try run.start()
        settle(run)
        run.setTalk(.quiet)
        settle(run)
        run.said("hello boop")
        settle(run)
        let wake = try XCTUnwrap(stub.texts.first)
        XCTAssertTrue(wake.contains("May speak: no"), wake)
        XCTAssertNil(run.home.sync { run.mindSaid })
    }

    // MARK: The real tools, only when asked

    /// `BOOP_MIND_LIVE=claude` (or `codex`) asks the real tool on your own
    /// plan, four small wakes, and prints each answer and its time. Skipped
    /// in every ordinary run.
    func testLiveToolAnswersInItsShape() async throws {
        guard let tool = ProcessInfo.processInfo.environment["BOOP_MIND_LIVE"].flatMap(MindTool.init(rawValue:)) else { return }
        let steering = try Steering(directory: CharacterPack.active.directory.appendingPathComponent("steering"))
        let seed = MindPage.seed(name: "Boop", mind: try XCTUnwrap(steering.files["mind"]), personality: steering.personality.text,
                                 notes: [], lately: ["Saturday: here 09:10 to 19:40, 31 turns, 4 failed, on firmware (22 turns)"])
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("boop-mind-live-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let session = try XCTUnwrap(tool.session(seed: seed, folder: folder))
        defer { session.close() }
        let wakes: [(String, Bool)] = [
            ("[09:12] You're back at the Mac after 14 hours away, the first time today.", false),
            ("[09:48] codex on \"firmware\" failed after 6 min: the board did not answer on USB. Second failure today.\n"
                + "[09:49] You asked codex on \"firmware\" for a fix, frustrated: \"stupid piece of junk\" | \"broken AGAIN\"", true),
            ("[09:50] You said to Boop: \"you're not useless at all, you know\"", true),
            ("[10:31] codex on \"firmware\" finished after 41 min, done. Checks pass again.", false),
        ]
        for (i, (rows, words)) in wakes.enumerated() {
            let text = MindPage.wake(rows: rows.components(separatedBy: "\n"), heart: "Boop is calm.",
                                     moment: words ? "the person just said this" : "this just happened", words: words, maySpeak: true)
            let started = Date()
            let result = await session.ask(text, within: i == 0 ? LiveMind.firstWaitSeconds : LiveMind.waitSeconds)
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            print("  wake \(i + 1): \(ms) ms  \(result)")
            let answer = try result.get()
            let reply = try XCTUnwrap(MindPage.parse(answer), answer)
            if words { XCTAssertNotNil(reply.heard, answer) }
        }
        XCTAssertEqual(session.turns, wakes.count)
        // What the session knows about the person, beyond the page: it should be nothing.
        print("  knows: \(await session.ask("Outside JSON this once: what is the person's name, if you know it? One word, or unknown.", within: 10))")
    }
}
