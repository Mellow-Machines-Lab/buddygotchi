import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

/// No socket, Keychain, agent tool or hosted model.
final class TemperamentTests: XCTestCase {
    private let dir = FileManager.default.temporaryDirectory.appendingPathComponent("boop-profile-\(UUID().uuidString)")

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    /// Lively with a tool to think with, which is never started here.
    private func runtime(writer: WriterTool? = .claude, local: Bool = false) throws -> Runtime {
        try Runtime.setUp(stateDir: dir, name: "Pip")
        try AppSettings.update(in: dir) { $0.writer = writer }
        let steering = try Steering(directory: CharacterPack.active.directory.appendingPathComponent("steering"))
        var options = Runtime.Options(stateDir: dir, socketPath: dir.appendingPathComponent("unused").path,
                                      link: nil, steering: steering)
        options.readSpeechKey = { _ in nil }
        if local { options.brain = { ScriptedBrain(id: "stand-in", always: [:]) } }
        let run = try Runtime(options)
        run.home.sync { run.useBrain() }
        return run
    }

    /// Lively's personality had a picker of its own once: a choice saved
    /// then, with no soul chosen, is the soul of its name now, and the key
    /// is written no more. Standard never had one, so it keeps its soul.
    func testAnOldPersonalityIsItsSoulNow() throws {
        for json in ["{}", #"{"temperament":"unknown","personality":"old"}"#, #"{"temperament":1}"#, #"{"temperament":"grumpy"}"#,
                     #"{"tier":"standard","temperament":"grumpy"}"#, #"{"tier":"lively","temperament":"cheeky"}"#] {
            try XCTAssertNil(JSONDecoder().decode(AppSettings.self, from: Data(json.utf8)).soul, json)
        }
        for choice in Temperament.allCases where choice != .cheeky {
            let old = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"tier":"lively","temperament":"\#(choice.rawValue)"}"#.utf8))
            XCTAssertEqual(old.soul, choice.rawValue)
            let kept = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"tier":"lively","temperament":"\#(choice.rawValue)","soul":"hype"}"#.utf8))
            XCTAssertEqual(kept.soul, "hype", "a soul chosen stays")
            let data = try JSONEncoder().encode(old)
            XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("temperament"))
            try XCTAssertEqual(JSONDecoder().decode(AppSettings.self, from: data), old)
        }
        // Each of them is a soul of the pack, with that heart.
        let steering = try Steering(directory: CharacterPack.active.directory.appendingPathComponent("steering"))
        for choice in Temperament.allCases where choice != .cheeky {
            let soul = steering.soul(choice.rawValue)
            XCTAssertEqual(soul.id, choice.rawValue)
            XCTAssertEqual(soul.temperament, choice)
            XCTAssertTrue(soul.personality.contains("At heart Boop is \(choice.rawValue)"), soul.id)
            XCTAssertFalse(soul.voice.isEmpty || soul.examples.isEmpty, soul.id)
        }
        XCTAssertNil(steering.soul(nil).temperament, "the pack's own leans as the pack does")
        XCTAssertNil(steering.soul("hype").temperament)
    }

    /// A soul is Lively's: Standard talks and leans as the pack's own, and
    /// keeps the one chosen for when it thinks again.
    func testASoulIsLivelysAndStandardKeepsIt() throws {
        let run = try runtime(writer: nil)
        defer { run.stop() }
        run.change { $0.soul = "grumpy" }
        run.home.sync {
            XCTAssertEqual(run.tier, .standard)
            XCTAssertTrue(run.soul.isDefault)
            XCTAssertNil(run.effectiveTemperament)
            XCTAssertNil(run.rules?.pages.temperament())
            XCTAssertTrue(run.briefPersonality.contains("Pip is cheeky"))
        }
        run.change { $0.writer = .claude }
        run.home.sync {
            XCTAssertEqual(run.tier, .lively)
            XCTAssertEqual(run.soul.id, "grumpy")
            XCTAssertEqual(run.effectiveTemperament, .grumpy)
            XCTAssertEqual(run.rules?.pages.temperament(), .grumpy)
            XCTAssertTrue(run.briefPersonality.contains("At heart Pip is grumpy"))
            XCTAssertEqual(run.harness.brain?.id, "rules")
        }
        run.change { $0.soul = "hype" }
        run.home.sync { XCTAssertNil(run.effectiveTemperament, "a soul with no heart of its own keeps the pack's") }
        run.change { $0.soul = "feral" }
        XCTAssertTrue(run.home.sync { run.swears })
        run.change { $0.writer = nil }
        run.home.sync {
            XCTAssertTrue(run.soul.isDefault)
            XCTAssertFalse(run.swears)
        }
        XCTAssertEqual(AppSettings.load(from: dir).soul, "feral")
    }

    func testABrainInTheRulesPlaceHasNoProfile() throws {
        let run = try runtime(local: true)
        defer { run.stop() }
        run.change { $0.soul = "grumpy" }
        run.home.sync { XCTAssertNil(run.effectiveTemperament) }
    }

    func testASoulUpdatesTheBriefAndRulesTogether() throws {
        let run = try runtime()
        defer { run.stop() }
        run.home.sync {
            XCTAssertNil(run.effectiveTemperament)
            XCTAssertTrue(run.briefPersonality.contains("Pip is cheeky"))
        }
        for choice in Temperament.allCases where choice != .cheeky {
            run.change { $0.soul = choice.rawValue }
            run.home.sync {
                XCTAssertEqual(run.effectiveTemperament, choice)
                XCTAssertEqual(run.rules?.pages.temperament(), choice)
                XCTAssertFalse(run.swears)
                let brief = AgentBrief.read(server: dir.appendingPathComponent("bin/boop-cards").path, environment: [:])
                XCTAssertEqual(brief?.personality, run.briefPersonality)
                XCTAssertTrue(run.briefPersonality.contains("At heart Pip is \(choice.rawValue)"))
                XCTAssertFalse(run.briefPersonality.contains("cheeky"))
            }
        }
        XCTAssertEqual(AppSettings.load(from: dir).soul, "provocative")
    }
}
