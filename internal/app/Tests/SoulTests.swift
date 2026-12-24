import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

/// The souls (`Soul`): the pack's own, `souls/classic.md`, and the others in
/// `steering/souls/`; the one chosen fills the writer's page and opens the
/// agents' brief, and a new one starts the writer over in it. The memory and
/// the rules never read it.
final class SoulTests: XCTestCase {
    static var steering: Steering {
        get throws { try Steering(directory: CharacterPack.active.directory.appendingPathComponent("steering")) }
    }

    private let dir = FileManager.default.temporaryDirectory.appendingPathComponent("boop-soul-\(UUID().uuidString)")

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    // MARK: The pack's souls

    /// The pack's own first, then Feral, each whole: a name, a line about
    /// it, a PERSONALITY with its heart, a VOICE and EXAMPLES. The rules
    /// read only the pack's own PERSONALITY, as before there were souls.
    func testThePacksSoulsAreItsOwnFirstThenFeral() throws {
        try requirePack("boop")
        let steering = try Self.steering
        XCTAssertEqual(steering.souls.map(\.id), [Soul.defaultID, "feral", "gentle", "grumpy", "hype", "provocative", "sergeant"])
        XCTAssertEqual(steering.souls.map(\.name), ["Classic", "Menace", "Softie", "Grump", "Hype Man", "Smart Mouth", "Drill Sergeant"])
        let own = steering.soul(nil), feral = steering.soul("feral")
        XCTAssertTrue(own.isDefault)
        XCTAssertEqual(own.name, "Classic")
        XCTAssertEqual(feral.name, "Menace")
        XCTAssertFalse(own.about.isEmpty || feral.about.isEmpty)
        XCTAssertTrue(feral.about.lowercased().contains("swears"), "it says plainly that it swears")
        for soul in [own, feral] {
            XCTAssertTrue(soul.personality.hasPrefix("PERSONALITY\n"), soul.id)
            XCTAssertTrue(soul.personality.contains("At heart Boop is "), soul.id)
            XCTAssertFalse(soul.personality.contains("\nVOICE\n") || soul.personality.contains("{\"say\""), soul.id)
            XCTAssertFalse(soul.voice.isEmpty || soul.examples.isEmpty, soul.id)
            XCTAssertTrue(soul.examples.hasPrefix("TRUE NOW\n"), "EXAMPLES is worked pages: \(soul.id)")
        }
        // The pack's own talks as the writer's page did before there were souls.
        XCTAssertTrue(own.voice.hasPrefix("A quirky, cheeky, silly little pet"))
        XCTAssertTrue(own.examples.contains("codex ate the login test"))
        XCTAssertTrue(feral.voice.contains("fuck") && feral.voice.contains("No slurs, ever"))
        XCTAssertFalse(own.voice.contains("fuck") || own.examples.contains("fuck"))
        // The rules' PERSONALITY is souls/classic.md's alone, its words for the writer left out.
        XCTAssertEqual(steering.personality.text, own.personality)
        XCTAssertFalse(steering.personality.text.contains("A quirky, cheeky"))
        XCTAssertTrue(steering.personality.text.hasSuffix(#"→ grumpy, replies no"#))
        // Its brief: the opening and the heart, as the default's always was.
        let brief = AgentBrief.personality(from: feral.personality)
        XCTAssertTrue(brief.hasPrefix("Boop is loud, foul-mouthed and always on the person's side"), brief)
        XCTAssertTrue(brief.contains("At heart Boop is feral:") && brief.contains("never degrades"), brief)
        XCTAssertFalse(brief.contains("Where it"), brief)
    }

    /// A soul the pack doesn't have (a file taken out since it was chosen)
    /// is the pack's own; so is none.
    func testAnUnknownSoulIsThePacksOwn() throws {
        try requirePack("boop")
        let steering = try Self.steering
        XCTAssertTrue(steering.soul("gone").isDefault)
        XCTAssertTrue(steering.soul(nil).isDefault)
        // A pack with no souls/ folder has its own only, named by its front matter or the pack.
        let bare = Steering(files: [Steering.soul: "PERSONALITY\nPip is calm.\nAt heart Pip is sweet."], frontMatter: [:])
        XCTAssertEqual(bare.souls.map(\.id), [Soul.defaultID])
        XCTAssertEqual(bare.souls[0].voice, "")
        XCTAssertEqual(bare.personality.text, "PERSONALITY\nPip is calm.\nAt heart Pip is sweet.")
    }

    func testAFilesThreeSections() {
        let parts = Soul.sections("PERSONALITY\nP\n\nVOICE\nV1\nV2\n\nEXAMPLES\nE")
        XCTAssertEqual(parts.personality, "PERSONALITY\nP")
        XCTAssertEqual(parts.voice, "V1\nV2")
        XCTAssertEqual(parts.examples, "E")
        let soul = Soul(id: "x", text: "PERSONALITY\nP", frontMatter: "name: Xeno\nabout: Odd.\nworking_heartbeat: 1-2")
        XCTAssertEqual([soul.name, soul.about], ["Xeno", "Odd."])
    }

    /// The setting keeps a soul other than the pack's own, and nothing for it.
    func testTheSettingKeepsTheSoul() throws {
        var settings = AppSettings()
        let empty = String(decoding: try JSONEncoder().encode(settings), as: UTF8.self)
        XCTAssertFalse(empty.contains("soul"))
        settings.soul = "feral"
        let back = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
        XCTAssertEqual(back.soul, "feral")
    }

    // MARK: The writer's page

    /// The page has the chosen soul at its top and in its examples, and
    /// nothing of the other.
    func testTheSeedCarriesTheChosenSoulAndNotTheOther() throws {
        try requirePack("boop")
        let steering = try Self.steering
        let text = try XCTUnwrap(steering.files["writer/instructions"])
        func seed(_ soul: Soul) -> String {
            var prompt = LineWriterTests.prompt()
            prompt.page.fields.personality.text = AgentBrief.personality(from: soul.personality)
            prompt.page.fields.memory.knows = ["You like tea."]
            return WriterAnswer.instructions(text, name: "Pip", voice: soul.voice, examples: soul.examples) + "\n\n" + prompt.page.text(for: .writer)
        }
        let own = seed(steering.soul(nil)), feral = seed(steering.soul("feral"))
        for page in [own, feral] {
            XCTAssertFalse(page.contains("{soul}") || page.contains("{examples}") || page.contains("{name}"))
            XCTAssertTrue(page.contains("YOUR ANSWER") && page.contains("THE MOMENTS"), "the format and the moments are every soul's")
            XCTAssertTrue(page.contains("\n\nKNOWS\nYou like tea.\n\n"))
        }
        XCTAssertTrue(own.contains("WHO Pip IS\nA quirky, cheeky, silly little pet"))
        XCTAssertTrue(own.contains("my grandma ships faster"))
        XCTAssertFalse(own.contains("foul-mouthed") || own.contains("fuck"))
        XCTAssertTrue(feral.contains("WHO Pip IS\nA tiny, feral, foul-mouthed gremlin"))
        XCTAssertTrue(feral.contains("shit the bed"))
        XCTAssertTrue(feral.contains("is loud, foul-mouthed and always on the person's side"), "its PERSONALITY")
        XCTAssertFalse(feral.contains("A quirky, cheeky") || feral.contains("my grandma ships") || feral.contains("i missed you"))
    }

    /// Every example answer of every soul reads as the writer's answer must:
    /// a line it may say, a sign a board draws, a face it knows.
    func testEverySoulsExamplesAreAnswersTheWriterTakes() throws {
        try requirePack("boop")
        for soul in try Self.steering.souls {
            let answers = soul.examples.split(separator: "\n").filter { $0.hasPrefix("{\"") }
            XCTAssertGreaterThanOrEqual(answers.count, 10, soul.id)
            for answer in answers {
                let reply = try XCTUnwrap(WriterAnswer.parse(String(answer)), "\(soul.id): \(answer)")
                XCTAssertNotNil(reply.face, "\(soul.id): \(answer)")
                let said = answer.contains(#""say": """#) ? nil : answer
                if let said { XCTAssertNotNil(reply.say, "\(soul.id): \(said)") }
                XCTAssertLessThanOrEqual(reply.say?.count ?? 0, WriterAnswer.spoken, "\(soul.id): a thought and a twist, no longer: \(answer)")
                if let sign = reply.sign { XCTAssertLessThanOrEqual(sign.count, LiveLines.asked, "\(soul.id): \(sign)") }
            }
        }
    }

    /// The examples' wakes say what a wake says today: a reminder's words
    /// are `WriterAnswer.alert`'s, and a finished turn never says it worked,
    /// since that it ended is all the rules know.
    func testTheExamplesWakesSayWhatAWakeSays() throws {
        try requirePack("boop")
        for soul in try Self.steering.souls {
            let wakes = soul.examples.split(separator: "\n").filter { $0.hasPrefix("NOW: ") }
            let alerts = wakes.filter { $0.contains("An alert") }
            XCTAssertEqual(alerts.count, 1, soul.id)
            XCTAssertTrue(alerts.allSatisfy { $0.contains(WriterAnswer.alert) }, "\(soul.id): \(alerts)")
            XCTAssertFalse(wakes.contains { $0.contains("it worked") }, soul.id)
        }
    }

    // MARK: Switching

    /// Makes a session for each seed, the next of `stubs`, and keeps the seeds.
    final class Sessions: @unchecked Sendable {
        private let lock = NSLock()
        private var made: [String] = []
        private var left: [LineWriterTests.Stub]
        init(_ stubs: [LineWriterTests.Stub]) { left = stubs }
        var seeds: [String] { lock.withLock { made } }
        func make(_ seed: String) -> WriterSession? {
            lock.withLock {
                made.append(seed)
                return left.isEmpty ? nil : left.removeFirst()
            }
        }
    }

    private func runtime(_ sessions: Sessions, soul: String? = nil) throws -> Runtime {
        try Runtime.setUp(stateDir: dir, name: "Pip")
        try AppSettings.update(in: dir) {
            $0.writer = .claude
            $0.soul = soul
        }
        var options = Runtime.Options(stateDir: dir, socketPath: dir.appendingPathComponent("unused").path, link: nil, steering: try Self.steering)
        options.readSpeechKey = { _ in nil }
        options.writerSession = { _, seed, _ in sessions.make(seed) }
        options.lineVectors = { nil }
        return try Runtime(options)
    }

    private func settle(_ run: Runtime) {
        for _ in 0..<12 { run.home.sync {}; Thread.sleep(forTimeInterval: 0.05) }
        run.home.sync {}
    }

    /// The memory as it is on disk: every file the memory store keeps.
    private func memory() throws -> [String: String] {
        var out: [String: String] = [:]
        for name in ["IDENTITY.md", "MEMORY.md", "MOOD.md"] {
            out[name] = try? String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8)
        }
        let days = dir.appendingPathComponent("memory")
        for file in (try? FileManager.default.contentsOfDirectory(atPath: days.path)) ?? [] {
            out["memory/" + file] = try String(contentsOf: days.appendingPathComponent(file), encoding: .utf8)
        }
        return out
    }

    /// A new soul ends the writer's session and its line on the way, and the
    /// next wake starts a new session from a fresh seed in the new soul,
    /// without the rows the old one read. The memory doesn't change, and
    /// the agents' brief is in the new soul at once.
    func testANewSoulStartsTheWriterOverAndLeavesTheMemory() throws {
        try requirePack("boop")
        let gate = DispatchSemaphore(value: 0)
        let old = LineWriterTests.Stub([.success(#"{"say": "a line in the old voice", "face": "happy"}"#)], gate: gate)
        let new = LineWriterTests.Stub([.success(#"{"say": "", "face": "happy"}"#)])
        let sessions = Sessions([old, new])
        let run = try runtime(sessions)
        defer {
            gate.signal()
            run.stop()
        }
        try run.start()
        settle(run)
        run.said("tell me about the yearly toggle")
        settle(run)
        XCTAssertEqual(old.texts.count, 1, "the old session's answer is on its way")
        let first = try XCTUnwrap(run.home.sync { run.lineWriter })
        let before = try memory()
        XCTAssertFalse(before.isEmpty)

        run.change { $0.soul = "feral" }
        settle(run)
        XCTAssertEqual(run.settings.soul, "feral")
        XCTAssertEqual(run.home.sync { run.soul.id }, "feral")
        XCTAssertTrue(old.closed, "the old session ended")
        XCTAssertFalse(run.home.sync { run.lineWriter } === first, "a new mind")
        let brief = try String(contentsOf: dir.appendingPathComponent(AgentBrief.file), encoding: .utf8)
        XCTAssertTrue(brief.contains("At heart Pip is feral"), brief)
        let after = try memory()
        XCTAssertEqual(after, before, "a soul changes none of the memory")

        // The old session's line comes: it's dropped, in the voice Boop no longer has.
        gate.signal()
        settle(run)
        let said = run.home.sync { run.harness.log.events.filter { $0["by"]?.string == "mind" } }
        XCTAssertFalse(said.contains { $0["message"]?.string == "a line in the old voice" })
        XCTAssertNil(run.home.sync { run.writerSaid })

        // The next wake: a new session, seeded fresh in the new soul.
        run.said("ok what now")
        settle(run)
        XCTAssertEqual(sessions.seeds.count, 2)
        let (was, now) = (sessions.seeds[0], sessions.seeds[1])
        XCTAssertTrue(was.contains("A quirky, cheeky, silly little pet") && !was.contains("foul-mouthed gremlin"))
        XCTAssertTrue(now.contains("A tiny, feral, foul-mouthed gremlin") && !now.contains("A quirky, cheeky"))
        let wake = try XCTUnwrap(new.texts.first)
        XCTAssertTrue(wake.contains("ok what now"), wake)
        XCTAssertTrue(wake.contains("yearly toggle"), "it reads the day from the start")
        XCTAssertTrue(wake.contains("At heart Pip is feral"), wake)
        let later = try memory()
        XCTAssertEqual(later.filter { $0.key != "MOOD.md" }, before.filter { $0.key != "MOOD.md" })

        // The same soul again changes nothing.
        run.change { $0.soul = "feral" }
        settle(run)
        XCTAssertEqual(sessions.seeds.count, 2)
    }

    /// A forgotten note is gone everywhere at once: from the brief your
    /// agents read, and from the writer, whose session starts over without it
    /// and drops the line on its way. So with everything about you; You and
    /// Boop stays. Pinning one leaves the session be.
    func testForgettingReachesTheAgentsBriefAndTheWriter() throws {
        try requirePack("boop")
        let gate = DispatchSemaphore(value: 0)
        let old = LineWriterTests.Stub([.success(#"{"say": "how is the api", "face": "happy"}"#)], gate: gate)
        let quiet = { LineWriterTests.Stub([.success(#"{"say": "", "face": "happy"}"#)]) }
        let (next, last) = (quiet(), quiet())
        let sessions = Sessions([old, next, last])
        try MemoryStore(directory: dir).keep(WrittenMemory.parse(WrittenMemoryTests.file), day: "2026-10-31")
        let run = try runtime(sessions)
        defer {
            gate.signal()
            run.stop()
        }
        let brief = { try String(contentsOf: self.dir.appendingPathComponent(AgentBrief.file), encoding: .utf8) }
        let api = "the test failures that ran all week", late = "You work late most nights", ours = "You stroke Boop when you sit down"
        try run.start()
        settle(run)
        run.said("hello")
        settle(run)
        for text in [api, late, ours] {
            XCTAssertTrue(old.texts[0].contains(text), text)
            try XCTAssertTrue(brief().contains(text), text)
        }
        let first = try XCTUnwrap(run.home.sync { run.lineWriter })
        run.pinNote(3, true)
        run.home.sync {}
        XCTAssertTrue(run.home.sync { run.lineWriter } === first, "nothing forgotten")

        run.forgetNote(12)
        run.home.sync {}
        try XCTAssertFalse(brief().contains(api), "at once, not at the next mood")
        try XCTAssertTrue(brief().contains(late))
        XCTAssertTrue(old.closed, "the session that knew it ended")
        gate.signal()
        settle(run)
        XCTAssertNil(run.home.sync { run.writerSaid }, "its line on the way is dropped")
        run.said("hello again")
        settle(run)
        XCTAssertEqual(sessions.seeds.count, 2)
        XCTAssertFalse(next.texts.first?.contains(api) ?? true)

        run.forgetAboutYou()
        run.home.sync {}
        try XCTAssertFalse(brief().contains(late))
        try XCTAssertTrue(brief().contains(ours), "You and Boop stays")
        XCTAssertTrue(next.closed)
        run.said("still here")
        settle(run)
        XCTAssertEqual(sessions.seeds.count, 3)
        XCTAssertFalse(last.texts.first?.contains(late) ?? true)
        XCTAssertTrue(last.texts.first?.contains(ours) ?? false)
        XCTAssertFalse(last.texts.first?.contains("hello again") ?? true, "nor what was said to the session before")
    }

    /// A stored soul the pack doesn't have is the pack's own, in the seed
    /// and in Settings.
    func testAStoredSoulThePackLacksIsItsOwn() throws {
        try requirePack("boop")
        let sessions = Sessions([LineWriterTests.Stub([.success(#"{"say": ""}"#)])])
        let run = try runtime(sessions, soul: "gone")
        defer { run.stop() }
        try run.start()
        settle(run)
        XCTAssertTrue(run.home.sync { run.soul.isDefault })
        XCTAssertEqual(run.home.sync { run.soul.id }, Soul.defaultID)
        run.said("hi")
        settle(run)
        XCTAssertTrue(sessions.seeds.first?.contains("A quirky, cheeky") == true)
    }
}
