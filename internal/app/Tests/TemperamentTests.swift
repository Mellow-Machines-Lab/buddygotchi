import Foundation
import MellowHarness
import XCTest
@testable import BoopDevKit
@testable import BoopKit

/// No socket, Keychain, agent tool or hosted model. Only reloadBrain's
/// synthetic saved value reaches the stand-in, never a startup read.
final class TemperamentTests: XCTestCase {
    private let dir = FileManager.default.temporaryDirectory.appendingPathComponent("boop-profile-\(UUID().uuidString)")

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func runtime(tier: Tier? = nil, voice: Bool = false, local: Bool = false) throws -> Runtime {
        try Runtime.setUp(stateDir: dir, name: "Pip")
        try AppSettings.update(in: dir) { $0.tier = tier }
        let steering = try Steering(directory: CharacterPack.active.directory.appendingPathComponent("steering"))
        var options = Runtime.Options(stateDir: dir, socketPath: dir.appendingPathComponent("unused").path,
                                      link: nil, steering: steering)
        options.readJevKey = { saved in saved() }
        options.readSpeechKey = { _ in nil }
        options.brain = { key in
            guard !local, key != nil else { return nil }
            return ScriptedBrain(id: "stand-in", always: [:])
        }
        options.liveSpeech = voice
        return try Runtime(options)
    }

    func testSavedChoiceAndCompatibility() throws {
        for json in ["{}", #"{"temperament":"unknown","personality":"old"}"#, #"{"temperament":1}"#] {
            let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
            XCTAssertEqual(settings.temperament, .cheeky)
        }
        for choice in Temperament.allCases {
            var settings = AppSettings()
            settings.temperament = choice
            let data = try JSONEncoder().encode(settings)
            let back = try JSONDecoder().decode(AppSettings.self, from: data)
            XCTAssertEqual(back, settings)
            XCTAssertFalse(back.swearing)
            XCTAssertNil(back.tier)
        }
    }

    func testExplicitStandardAndKeyRemovalKeepTheChoiceInactive() throws {
        let run = try runtime(tier: .standard)
        defer { run.stop() }
        run.reloadBrain(jevKey: "test")
        run.setTemperament(.grumpy)
        run.home.sync {
            XCTAssertEqual(run.tier, .standard)
            XCTAssertNil(run.effectiveTemperament)
            XCTAssertEqual(run.harness.brain?.id, "rules")
            XCTAssertEqual(run.settings.temperament, .cheeky)
        }
        run.setTier(.lively)
        run.setTemperament(.gentle)
        run.home.sync {
            XCTAssertEqual(run.effectiveTemperament, .gentle)
            XCTAssertEqual(run.rules?.temperament(), .gentle)
        }
        run.reloadBrain(jevKey: nil)
        run.setTemperament(.provocative)
        run.home.sync {
            XCTAssertNil(run.effectiveTemperament)
            XCTAssertNil(run.rules?.temperament())
            XCTAssertEqual(run.harness.brain?.id, "rules")
            XCTAssertTrue(run.briefPersonality.contains("Pip is cheeky"))
        }
        XCTAssertEqual(AppSettings.load(from: dir).temperament, .gentle)
        run.reloadBrain(jevKey: "test")
        run.home.sync { XCTAssertEqual(run.effectiveTemperament, .gentle) }
        run.setTier(.standard)
        run.home.sync { XCTAssertNil(run.effectiveTemperament) }
        run.setTier(.lively)
        run.home.sync { XCTAssertEqual(run.effectiveTemperament, .gentle) }
    }

    func testLocalBrainCannotEnableAProfile() throws {
        let run = try runtime(tier: .lively, local: true)
        defer { run.stop() }
        run.reloadBrain(jevKey: "test")
        run.setTemperament(.grumpy)
        run.home.sync {
            XCTAssertNil(run.effectiveTemperament)
            XCTAssertEqual(run.settings.temperament, .cheeky)
        }
    }

    func testFreshKeyAndProfileUpdateThePromptBriefAndRulesTogether() throws {
        let run = try runtime()
        defer { run.stop() }
        run.reloadBrain(jevKey: " \n ")
        run.home.sync {
            XCTAssertNil(run.settings.tier)
            XCTAssertNil(run.effectiveTemperament)
        }
        run.reloadBrain(jevKey: "test")
        let uses = run.home.sync { run.brainUses }
        for choice in Temperament.allCases {
            run.setTemperament(choice)
            run.home.sync {
                XCTAssertEqual(run.effectiveTemperament, choice)
                XCTAssertEqual(run.rules?.temperament(), choice)
                XCTAssertEqual(run.brainUses, uses)
                XCTAssertFalse(run.settings.swearing)
                let said = Event(at: run.options.clock(), source: .mic, type: .said, specificType: "app", data: ["words": "hi"])
                let prompt = run.harness.prompt(for: said)
                let stock = run.rig.steering.personality.text
                XCTAssertTrue(prompt.contains(choice.personality(stock)))
                XCTAssertEqual(choice.personality(stock) == stock, choice == .cheeky)
                XCTAssertLessThanOrEqual(Steering.tokens(choice.personality(stock)), Steering.Budget.personality)
                XCTAssertEqual(prompt.components(separatedBy: "At heart Boop is ").count, 2)
                XCTAssertTrue(prompt.contains("At heart Boop is \(choice.rawValue)"))
                XCTAssertTrue(prompt.contains("does anything for an agent."))
                XCTAssertTrue(prompt.contains("the reply answers what you meant."))
                let brief = AgentBrief.read(server: dir.appendingPathComponent("bin/boop-cards").path, environment: [:])
                XCTAssertEqual(brief?.personality, run.briefPersonality)
                XCTAssertTrue(run.briefPersonality.contains("At heart Pip is \(choice.rawValue)"))
                if choice != .cheeky {
                    XCTAssertFalse(choice.personality(stock).contains("cheeky"))
                    XCTAssertFalse(run.briefPersonality.contains("cheeky"))
                }
            }
        }
        XCTAssertEqual(AppSettings.load(from: dir).tier, .lively)
        XCTAssertEqual(AppSettings.load(from: dir).temperament, .provocative)
    }

    private struct Writer: MemoryModel {
        let answer: @Sendable (String, String) -> String
        func text(_ instructions: String, _ prompt: String, tokens: Int) async -> String? { answer(instructions, prompt) }
        func yes(_ instructions: String, _ prompt: String) async -> Bool? { nil }
    }

    func testPreparedLinesStayWithTheirPersonality() async throws {
        let run = try runtime(tier: .lively, voice: true)
        defer { run.stop() }
        run.reloadBrain(jevKey: "test")
        run.setTemperament(.provocative)
        await run.writeLiveLines(Writer { instructions, page in
            XCTAssertFalse(instructions.contains("cheeky"))
            XCTAssertTrue(page.contains("At heart Pip is provocative"))
            return "morning: Trouble again?"
        }, only: [.morning])
        run.home.sync { XCTAssertEqual(run.liveLines?.line(.morning), "Trouble again?") }
        run.setTemperament(.gentle)
        run.home.sync { XCTAssertNil(run.liveLines?.line(.morning)) }
        await run.writeLiveLines(Writer { _, page in
            XCTAssertTrue(page.contains("At heart Pip is gentle"))
            run.setTemperament(.grumpy)
            run.home.sync {}
            return "morning: Hello friend."
        }, only: [.morning])
        run.home.sync {
            XCTAssertEqual(run.effectiveTemperament, .grumpy)
            XCTAssertNil(run.liveLines?.line(.morning))
        }
        run.setTemperament(.provocative)
        run.home.sync { XCTAssertEqual(run.liveLines?.line(.morning), "Trouble again?") }
    }
}
