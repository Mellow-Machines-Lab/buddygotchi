import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

/// One transcript, one spectrum. All decisions here use seeded local brains.
final class SpectrumTests: XCTestCase {
    private func brain(_ seed: UInt64 = 77, style: Temperament? = nil) -> RulesBrain {
        RulesBrain(seed: seed, facts: { _ in nil }, mood: { _, _ in ("calm", 1) },
                   standing: { _ in Feelings.Standing() }, temperament: { style })
    }

    func testSensitivityAndDecayAreSeparateFromTheHappening() {
        let series = [Feelings.Token(.poke, at: 100), .init(.twoPokes, at: 400), .init(.threePokes, at: 700)]
        let normal = Feelings.feel(series, now: 700)
        let gentle = Feelings.feel(series, now: 700, temperament: .gentle)
        let grumpy = Feelings.feel(series, now: 700, temperament: .grumpy)
        XCTAssertLessThan(gentle[.cross], normal[.cross])
        XCTAssertGreaterThan(grumpy[.cross], normal[.cross])
        XCTAssertGreaterThan(Feelings.feel(series, now: 700, temperament: .cheeky)[.playful], normal[.playful])
        let later: Int64 = 15 * 60_000
        XCTAssertLessThan(Feelings.faded(normal, by: later, temperament: .gentle)[.cross], Feelings.faded(normal, by: later)[.cross])
        XCTAssertGreaterThan(Feelings.faded(normal, by: later, temperament: .grumpy)[.cross], Feelings.faded(normal, by: later)[.cross])
        for t in Temperament.allCases {
            XCTAssertEqual(Feelings.feel(series, now: 701 + Feelings.windowMs, temperament: t), Feelings.State())
            XCTAssertEqual(Feelings.feel([.init(.sadNews, at: 70)], now: 70, temperament: t),
                           Feelings.feel([.init(.sadNews, at: 70)], now: 70))
        }
    }

    func testWeightedPokesKeepTheirMeaningWithoutAlternatingTwoFaces() {
        let local = brain()
        var picks = Set<String>(), last: String?
        for _ in 0..<100 {
            let face = local.pickFace(.init(slot: .poke), mood: "calm", level: 1, feelings: .init())
            XCTAssertNotEqual(last, face)
            if let face { picks.insert(face) }
            last = face
        }
        XCTAssertTrue(picks.count >= 5)
        XCTAssertTrue(picks.allSatisfy { CharacterPack.active.isFace($0) })
        func irritated(_ state: Feelings.State, _ style: Temperament?) -> Int {
            (1...400).filter { i in
                brain(UInt64(i)).pickFace(.init(slot: .poke), mood: "calm", level: 1,
                                         feelings: state, style: style) == "annoyed"
            }.count
        }
        let ordinary = irritated(.init(), nil)
        XCTAssertGreaterThan(irritated(.init([.cross: 0.8, .tense: 0.5]), nil), ordinary * 2)
        XCTAssertGreaterThan(irritated(.init(), .grumpy), irritated(.init(), .gentle) * 2)
        for t in Temperament.allCases {
            let b = brain(style: t)
            for _ in 0..<50 {
                let face = b.pickFace(.init(slot: .failed), mood: "sad", level: 2,
                                      feelings: .init([.happy: 1, .playful: 1]), style: t) ?? ""
                XCTAssertTrue(["sad", "annoyed", "grumpy"].contains(face))
            }
        }
    }

    func testFoldedSpectrumReachesTheDisplayWithoutAKey() throws {
        let b = brain()
        var poke = Event(at: 100, source: .device, type: .poke, specificType: "input")
        poke.seq = 1
        _ = b.reading(now: poke, log: Log().view(now: 100))
        let recent = try XCTUnwrap(b.recentFeeling(after: 99, through: 101, style: nil))
        XCTAssertGreaterThan(recent.state[.playful], 0)
        XCTAssertNil(b.recentFeeling(after: 100, through: 102, style: nil))
        XCTAssertNil(b.recentFeeling(after: 99, through: 102, style: .grumpy))
        func json(_ profile: Temperament?) throws -> [String: Any] {
            let data = try JSONEncoder().encode(CrewSnapshot.Spectrum(recent.state, temperament: profile))
            return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        }
        let local = try json(nil), lively = try json(.gentle)
        XCTAssertEqual(local.count, 10)
        XCTAssertNil(local["temperament"])
        XCTAssertEqual(lively["temperament"] as? String, "gentle")
    }

    func testTouchRecordsOnlyTheCosmeticFaceAlreadyPerformed() async throws {
        let r = CoreRig()
        r.send(.turnStart)
        let id = try XCTUnwrap(r.core.crew(at: r.now).rows.first?.id)
        let b = brain()
        for touch in [Touch.poke, .stroke] {
            let faces = touch == .poke ? RulesBrain.deskPokes : RulesBrain.deskStrokes
            for face in faces.sorted() {
                XCTAssertTrue(CharacterPack.active.isFace(face))
                let step = r.pipeline.petDesk(id, touch: touch, at: r.now, face: face)
                let e = try XCTUnwrap(step.recorded.first)
                XCTAssertEqual(e["desk_face"]?.string, face)
                let q = Question(key: MomentOutput.emotionKey, text: "?", about: "NOW", judgeBy: "x",
                                 options: [Option(face, face), Option("none", "none")])
                let call = b.reading(now: e, log: Log().view(now: r.now))
                let result = try await call.answer(state: "", questions: [q], deadline: .seconds(1))
                XCTAssertEqual(result[q.key]?.choice, face)
                XCTAssertTrue(opened(Fx(step)).isEmpty)
            }
        }
        let bad = r.pipeline.petDesk(id, touch: .stroke, at: r.now, face: "approve")
        XCTAssertNil(bad.recorded.first?["desk_face"])
    }

    func testWorkQuestionsUseTheSelectedDeskAndNeverOverrideNamedOrFleetRequests() throws {
        let peers = [StatusReply.Agent(agent: "codex", places: ["Front End"], workingSince: 10, asked: .tests, desk: 7),
                     .init(agent: "claude", places: ["Site"], needsYou: true, desk: 9)]
        func answer(_ words: String, id: Int? = 7) -> String {
            StatusReply.answer(peers, words: words, at: 60_000, focusedDesk: id).sign
        }
        for words in ["What are you doing?", "Hey, what are you working on?", "What’re you up to?"] {
            XCTAssertEqual(RulesBrain.Words.read(words).reply, "status")
            XCTAssertEqual(answer(words), "codex: tests")
        }
        XCTAssertEqual(answer("What are you doing?", id: 99), "desk unavailable")
        XCTAssertEqual(answer("What are you doing?", id: nil), "claude needs you")
        XCTAssertEqual(answer("What are you doing on Site?"), "claude needs you")
        XCTAssertEqual(answer("Who needs me?"), "claude needs you")
        XCTAssertEqual(answer("How many are working?"), "claude needs you")
        XCTAssertEqual(RulesBrain.Words.read("How are you doing?").reply, "hello")
        XCTAssertEqual(RulesBrain.Words.read("Tell Codex what are you doing").reply, "no")
        XCTAssertEqual(RulesBrain.Words.read("Hey, be quiet, are you working?").reply, "hush")
        XCTAssertEqual(RulesBrain.Words.read("I'm sad. What are you doing?").reply, "comfort")
        XCTAssertFalse(StatusReply.isWorkQuestion("What are you doing tomorrow?"))
    }

    func testSpeechTargetIsBoundToTheSpokenEvent() throws {
        let r = CoreRig()
        r.send(.turnStart, session: "first")
        r.send(.turnStart, .codex, session: "second")
        let id = try XCTUnwrap(r.core.crew(at: r.now).rows.first?.id)
        XCTAssertTrue(r.core.status(at: r.now, results: [:]).contains { $0.desk == id })
        r.core.listeningDesk = id
        let step = r.pipeline.said("what are you doing?", by: .device, at: r.now)
        let seq = try XCTUnwrap(step.recorded.first?.seq)
        XCTAssertNil(r.core.listeningDesk)
        XCTAssertEqual(r.core.deskForReply(to: seq), id)
        XCTAssertNil(r.core.deskForReply(to: seq + 1))
        _ = r.pipeline.said("hello", by: .app, at: r.now)
        XCTAssertNil(r.core.deskForReply(to: seq))
    }

    func testJevCannotReplaceALocalStatusWithYes() async throws {
        let seated = SeatedBrain(rules: brain(), jev: SeatedBrainTests.last)
        let e = Event(at: 10, source: .mic, type: .said, specificType: "app", data: ["words": "What are you doing?"])
        let q = Question(key: MomentOutput.replyKey, text: "?", about: "NOW", judgeBy: "x",
                         options: [Option("status", "status"), Option("yes", "yes")])
        let answer = try await seated.reading(now: e, log: Log().view(now: 10))
            .answer(state: "", questions: [q], deadline: .seconds(1))
        XCTAssertEqual(answer[q.key]?.choice, "status")
    }
}
