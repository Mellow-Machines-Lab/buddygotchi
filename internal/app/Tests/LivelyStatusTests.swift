import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

/// No actual credentials, network, microphone or output device.
final class LivelyStatusTests: XCTestCase {
    private let dir = FileManager.default.temporaryDirectory.appendingPathComponent("lively-\(UUID().uuidString)")

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    private func runtime(_ tier: Tier = .lively) throws -> Runtime {
        try Runtime.setUp(stateDir: dir, name: "Pip")
        try AppSettings.update(in: dir) { $0.tier = tier }
        var options = Runtime.Options(stateDir: dir, socketPath: dir.appendingPathComponent("unused").path,
                                      link: nil, steering: RuntimeTests.steering)
        options.readJevKey = { $0() }
        options.readSpeechKey = { _ in nil }
        options.liveSpeech = true
        options.brain = { key in
            guard let key else { return nil }
            return ScriptedBrain(id: "stand-in") { state, questions in
                guard state == "The ball is blue.", questions.map(\.key) == ["colour"] else {
                    throw BrainError("unexpected check")
                }
                if key == "rejected" { throw BrainError("private error", status: 401) }
                return ["colour": Answer(choice: "blue")]
            }
        }
        return try Runtime(options)
    }

    private func settle(_ run: Runtime) async throws -> LivelyStatus {
        for _ in 0..<400 {
            let status = run.home.sync { run.lively }
            if !status.checking && !status.reading { return status }
            try await Task.sleep(for: .milliseconds(5))
        }
        throw URLError(.timedOut)
    }

    func testPowerUpOncePerConfirmedSetupEvenAcrossRefreshAndFailures() {
        var gate = LivelyStatus.Activation()
        var status = LivelyStatus()
        let now = Date(timeIntervalSince1970: 12345)
        XCTAssertFalse(gate.update(.lively, status))
        status.jev.used(at: now)
        XCTAssertEqual(status.phase(at: now), .jevActive)
        XCTAssertFalse(gate.update(.lively, status))
        status.speech.record(.rejected, at: now, check: true)
        XCTAssertFalse(gate.update(.lively, status))
        status.speech.record(.success, at: now, check: true)
        status.jev.checking = true
        XCTAssertFalse(gate.update(.lively, status))
        status.jev.checking = false
        status.speech.readingKey = true
        XCTAssertFalse(gate.update(.lively, status))
        status.speech.readingKey = false
        XCTAssertTrue(gate.update(.lively, status))
        status.speech.used(at: now)
        XCTAssertFalse(gate.update(.lively, status))
        status.jev.record(.timeout, at: now)
        XCTAssertFalse(gate.update(.lively, status))
        status.jev.record(.success, at: now.addingTimeInterval(310), check: true)
        XCTAssertFalse(gate.update(.lively, status))
        status.setupRevision += 1
        XCTAssertTrue(gate.update(.lively, status))
        XCTAssertFalse(gate.update(.standard, status))
        XCTAssertTrue(gate.update(.lively, status))
        XCTAssertFalse(gate.update(.lively, status))
    }

    func testPowerUpOnSuccessfulSetupCheckWithoutReportingRecentUse() {
        var gate = LivelyStatus.Activation()
        var status = LivelyStatus()
        let now = Date()
        status.speech.record(.success, at: now, check: true)
        XCTAssertFalse(gate.update(.lively, status))
        status.jev.record(.success, at: now, check: true)
        XCTAssertTrue(gate.update(.lively, status))
        XCTAssertEqual(status.phase(at: now), .ready)
        XCTAssertFalse(gate.update(.lively, status))
        status.jev.used(at: now)
        status.speech.used(at: now)
        XCTAssertEqual(status.phase(at: now), .active)
        XCTAssertFalse(gate.update(.lively, status))
        var firstUse = LivelyStatus.Activation()
        XCTAssertTrue(firstUse.update(.lively, status))
    }

    func testFrontModeAgesEachServiceWithoutAnotherPass() {
        let now = Date(timeIntervalSince1970: 12345)
        var status = LivelyStatus()
        XCTAssertNil(status.nextExpiry(at: now))
        status.speech.record(.success, at: now, check: true)
        status.jev.record(.success, at: now, check: true)
        XCTAssertEqual(status.phase(at: now), .ready)
        XCTAssertNil(status.nextExpiry(at: now))
        status.jev.used(at: now)
        status.speech.used(at: now.addingTimeInterval(10))
        let first = now.addingTimeInterval(300)
        let second = first.addingTimeInterval(10)
        XCTAssertEqual(status.phase(at: now.addingTimeInterval(20)), .active)
        XCTAssertEqual(status.nextExpiry(at: now.addingTimeInterval(20)), first)
        XCTAssertEqual(status.phase(at: first), .speechActive)
        XCTAssertEqual(status.nextExpiry(at: first), second)
        XCTAssertEqual(status.phase(at: second), .ready)
        XCTAssertNil(status.nextExpiry(at: second))
    }

    func testChecksUseInstalledBrainWithoutARealPass() async throws {
        let run = try runtime()
        defer { run.stop() }
        run.reloadBrain(jevKey: "test")
        var status = try await settle(run)
        XCTAssertNil(status.jev.result)
        XCTAssertEqual(status.speech.result, .noKey)
        let before = run.home.sync { run.harness.log.lastSeq }
        run.checkLively()
        status = try await settle(run)
        XCTAssertEqual(status.jev.result, .success)
        XCTAssertTrue(status.jev.fromCheck)
        XCTAssertNil(status.jev.usedAt)
        XCTAssertEqual(status.phase(at: run.livelyNow), .partial)
        XCTAssertEqual(run.home.sync { run.harness.log.lastSeq }, before)
        run.reloadBrain(jevKey: "rejected")
        XCTAssertNil(run.home.sync { run.lively.jev.result })
        run.checkLively()
        status = try await settle(run)
        XCTAssertEqual(status.jev.result, .rejected)
        XCTAssertEqual(status.phase(at: run.livelyNow), .fallback)
        XCTAssertNil(run.home.sync { run.trouble })
    }

    func testSeparateCheckAnswerAndUse() throws {
        let run = try runtime()
        defer { run.stop() }
        run.reloadBrain(jevKey: "test")
        run.home.sync {
            run.lively.speech = .configured()
            XCTAssertEqual(run.lively.phase(at: run.livelyNow), .unverified)
            run.lively.speech.record(.success, at: run.livelyNow, check: true)
            run.lively.jev.record(.success, at: run.livelyNow, check: true)
            XCTAssertEqual(run.lively.phase(at: run.livelyNow), .ready)
            run.jevAnswered(nil, use: run.brainUses)
            XCTAssertNil(run.lively.jev.usedAt)
            var pass = Harness.Pass(event: nil, line: nil, seq: 7, answers: [:], dropped: nil, held: nil,
                                    latencyMs: 10, brain: "rules+stand-in:mood", by: nil, prompt: nil,
                                    questions: [], seen: 0, outputs: [], error: nil, current: false)
            run.observeJev(pass)
            pass.current = true
            pass.dropped = "late"
            run.observeJev(pass)
            pass.dropped = nil
            pass.brain = "rules"
            run.observeJev(pass)
            XCTAssertNil(run.lively.jev.usedAt)
            pass.brain = "rules+stand-in:mood"
            run.observeJev(pass)
            XCTAssertNotNil(run.lively.jev.usedAt)
            XCTAssertEqual(run.lively.phase(at: run.livelyNow), .jevActive)
            run.speechFinished(.success, use: run.speechUse)
            XCTAssertEqual(run.lively.phase(at: run.livelyNow), .active)
            XCTAssertEqual(run.lively.phase(at: run.livelyNow.addingTimeInterval(301)), .ready)
            run.speechFinished(.noCredit, use: run.speechUse)
            XCTAssertEqual(run.lively.phase(at: run.livelyNow), .partial)
            run.jevAnswered(BrainError("offline"), use: run.brainUses)
            XCTAssertEqual(run.lively.phase(at: run.livelyNow), .fallback)
            run.jevAnswered(nil, use: run.brainUses)
            run.speechFinished(.success, use: run.speechUse)
            XCTAssertEqual(run.lively.phase(at: run.livelyNow), .speechActive)
            run.observeJev(pass)
            XCTAssertEqual(run.lively.phase(at: run.livelyNow), .active)
        }
    }

    func testKeyAndTierChangesDiscardOutstandingResults() async throws {
        let run = try runtime()
        defer { run.stop() }
        run.reloadBrain(jevKey: "test")
        _ = try await settle(run)
        let use = run.home.sync { run.speechUse }
        let id = try run.home.sync {
            run.beginCheck(\.jev) { try? await Task.sleep(for: .seconds(2)); return .success }
            XCTAssertEqual(run.lively.phase(at: run.livelyNow), .checking)
            return try XCTUnwrap(run.livelyChecks[\.jev]?.id)
        }
        run.checkLively()
        run.home.sync { XCTAssertEqual(run.livelyChecks[\.jev]?.id, id) }
        run.reloadBrain(jevKey: nil)
        run.reloadSpeechKey()
        run.home.sync {
            run.endCheck(\.jev, id: id, result: .success)
            run.speechFinished(.success, use: use)
            XCTAssertEqual(run.lively.jev.result, .noKey)
            XCTAssertNil(run.lively.speech.usedAt)
            XCTAssertTrue(run.livelyChecks.isEmpty)
        }
        run.setTier(.standard)
        run.reloadBrain(jevKey: "test")
        run.checkLively()
        run.home.sync {
            XCTAssertTrue(run.livelyChecks.isEmpty)
            XCTAssertEqual(run.lively.jev.result, .disabled)
            XCTAssertEqual(run.lively.speech.result, .disabled)
            XCTAssertNil(run.lively.jev.usedAt)
        }
    }

    func testCheckRefusesMalformedRepliesAndClassifiesFailures() async {
        let missing = await Runtime.checkJev(ScriptedBrain { _, _ in [:] })
        XCTAssertEqual(missing, .invalidResponse)
        let wrong = await Runtime.checkJev(ScriptedBrain(always: ["colour": Answer(choice: "red")]))
        XCTAssertEqual(wrong, .invalidResponse)
        let cases: [(Int, LivelyResult)] = [(401, .rejected), (403, .rejected), (402, .noCredit),
                                           (429, .busy), (504, .timeout), (500, .unavailable)]
        for (code, expected) in cases {
            let response = await Runtime.checkJev(ScriptedBrain { _, _ in
                throw BrainError("details stay private", status: code)
            })
            XCTAssertEqual(response, expected)
        }
        XCTAssertEqual(LivelyResult.jev(BrainError("late: no answer within 1200 ms")), .timeout)
    }
}
