import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

final class ExpressiveVoiceTests: XCTestCase {
    private func answer(_ choice: String) -> Answer { Answer(choice: choice, probabilities: [choice: 1]) }

    func testSpokenRepliesKeepTheirMeaningAndTiming() throws {
        try requirePack("boop")
        var sent: [Moment] = []
        var quiet = false
        let output = MomentOutput(queue: { m, _ in sent.append(m) }, blocked: { nil },
                                  status: { _ in .init(sign: "2 working", show: StatusReply.drawer) },
                                  moment: { _ in ["working"] }, talk: { quiet ? .quiet : .normal }, seed: 42)
        output.temperament = { .provocative }
        let said = Event(at: 10, source: .mic, type: .said, specificType: "device", data: ["words": "how's work?"])
        let log = Transcript.log().view(now: 10)
        func speak(_ reply: String) throws -> Take {
            sent.removeAll()
            _ = output.run(["react.face": answer("focused"), "react.reply": answer(reply)], now: said, log: log)
            let moment = try XCTUnwrap(sent.first)
            let takes = try XCTUnwrap(moment.say?.takes)
            let last = try XCTUnwrap(takes.last)
            XCTAssertEqual(Set(takes.map(\.text)).count, takes.count)
            XCTAssertTrue(takes.allSatisfy { $0.part == .reply && $0.meaning == reply && $0.moods.contains("focused") && $0.kind != .swear })
            XCTAssertLessThanOrEqual(takes.reduce(0) { $0 + $1.ms } + (takes.count - 1) * Voice.joinGapMs, Voice.maxSayMs)
            XCTAssertEqual(moment.loops, last.kind == .phrase ? 3 : 2)
            if reply == "status" {
                XCTAssertEqual(moment.sign, "2 working")
                XCTAssertEqual(moment.show, StatusReply.drawer)
                XCTAssertEqual(takes.count, 1)
                XCTAssertFalse(["Fresh reply", "One reply", "Got something", "Hmm", "Mm-hm"].contains(last.text))
            }
            if quiet || reply == "hush" {
                XCTAssertEqual(last.kind, .word)
                XCTAssertEqual(takes.count, 1)
            }
            return last
        }
        let status = try (0..<40).map { _ in try speak("status") }
        XCTAssertGreaterThan(status.filter { $0.kind == .phrase }.count, 20)
        XCTAssertGreaterThan(Set(status.map(\.text)).count, 6)
        let hello = try (0..<40).map { _ in try speak("hello") }
        XCTAssertEqual(Set(hello.map(\.kind)), [.phrase, .word])
        _ = try speak("hush")
        quiet = true
        for _ in 0..<10 { _ = try speak("status") }
    }

    func testReplyContextExcludesInapplicablePhrases() throws {
        try requirePack("boop")
        var rng = SplitMix64(seed: 39)
        func words(_ reply: String, _ words: String, tags: [String] = []) throws -> Set<String> {
            var recent: [String] = []
            for _ in 0..<40 {
                let take = try XCTUnwrap(Voice.reply(reply, kind: .phrase, face: "happy", strong: false, temperament: .gentle,
                                                      tags: tags, words: words, avoiding: recent, never: [], resting: true,
                                                      in: .active, rng: &rng))
                XCTAssertFalse(Voice.borrowed(take.id))
                recent.insert(take.text, at: 0)
            }
            return Set(recent)
        }
        let sleep: Set<String> = ["Night night", "Rest easy", "Sleep well"]
        try XCTAssertTrue(words("bye", "goodbye", tags: ["day"]).isDisjoint(with: sleep))
        try XCTAssertTrue(words("bye", "goodbye", tags: ["night", "working"]).isDisjoint(with: sleep))
        try XCTAssertFalse(words("bye", "good night").isDisjoint(with: sleep))
        try XCTAssertTrue(words("thanks", "good job").isDisjoint(with: ["Love you too", "Forgiven", "We did it"]))
        try XCTAssertTrue(words("thanks", "sorry").contains("Forgiven"))
        try XCTAssertTrue(words("thanks", "I love you").contains("Love you too"))
        try XCTAssertTrue(words("no", "dance").isDisjoint(with: ["Ask the Mac", "Make me", "Not my job"]))
    }

    func testTouchRotationHonoursRestAndQuiet() throws {
        try requirePack("boop")
        var sent: [Moment] = []
        var tickle = false, quiet = false
        let output = MomentOutput(queue: { m, _ in sent.append(m) }, blocked: { nil }, talk: { quiet ? .quiet : .normal },
                                  line: { _ in Line("", facts: ["tickle": .bool(tickle)]) }, seed: 18)
        func poke(_ at: Int64) throws -> [Take] {
            sent.removeAll()
            let poke = Event(at: at, source: .device, type: .poke, specificType: "input")
            _ = output.run(["react.face": answer("happy")], now: poke, log: Transcript.log().view(now: at))
            let takes = try XCTUnwrap(sent.first?.say?.takes)
            XCTAssertLessThanOrEqual(takes.count, 1)
            XCTAssertTrue(takes.allSatisfy {
                $0.meaning == (tickle ? "hehe" : "ouch") && $0.ms <= 1250 && $0.moods.contains("happy")
                    && ($0.kind == .sound || $0.kind == .word)
            })
            return takes
        }
        let pokes = try (0..<4).map { at in try XCTUnwrap(poke(Int64(at) * 20_000).first?.text) }
        XCTAssertEqual(Set(pokes).count, 4)
        tickle = true
        try XCTAssertTrue(poke(79_999).isEmpty)
        let laughs = try (4..<10).map { at in try XCTUnwrap(poke(Int64(at) * 20_000).first?.text) }
        XCTAssertEqual(Set(laughs).count, 6)
        quiet = true
        try XCTAssertTrue(poke(200_000).isEmpty)
    }

    func testTouchRestSurvivesRelaunch() throws {
        try requirePack("boop")
        let log = Transcript.log()
        let first = try XCTUnwrap(Voice.recordings(.reply, meaning: "ouch", in: .active).first {
            $0.text == "Hey!" && $0.moods.contains("happy")
        })
        _ = log.append(Event.did("Boop spoke.", for: 1, action: MomentOutput.outputName, by: "brain", ok: true,
                                 facts: ["takes": .array([.string(first.id)]), MomentOutput.touchWordFact: true],
                                 at: 1000), now: 1000)
        var sent: [Moment] = []
        let output = MomentOutput(queue: { m, _ in sent.append(m) }, blocked: { nil })
        for at: Int64 in [20_999, 21_000] {
            let event = Event(at: at, source: .device, type: .poke, specificType: "input")
            _ = output.run(["react.face": answer("happy")], now: event, log: log.view(now: at))
        }
        XCTAssertEqual(sent.first?.say?.takes, [])
        let next = try XCTUnwrap(sent.last?.say?.takes.first)
        XCTAssertNotEqual(next.text, first.text)
    }

    func testStrongFeelingsAndTemperamentLeanOnCompatibleTakes() throws {
        try requirePack("boop")
        func sample(_ temperament: Temperament, strong: Bool) throws -> [Take] {
            var rng = SplitMix64(seed: 4)
            return try (0..<100).map { _ in
                try XCTUnwrap(Voice.touch("ouch", first: nil, face: "grumpy", strong: strong, temperament: temperament,
                                          avoiding: [], never: ["Hey!"], resting: true, in: .active, rng: &rng))
            }
        }
        let gentle = try sample(.gentle, strong: false)
        let blunt = try sample(.provocative, strong: false)
        let strong = try sample(.provocative, strong: true)
        let sharp = ["Rude", "Mean"]
        XCTAssertFalse(gentle.contains { sharp.contains($0.text) })
        XCTAssertGreaterThan(blunt.filter { sharp.contains($0.text) }.count, 35)
        XCTAssertGreaterThan(strong.filter { $0.moods.first == "grumpy" }.count, blunt.filter { $0.moods.first == "grumpy" }.count)
        XCTAssertTrue((gentle + blunt + strong).allSatisfy {
            $0.moods.contains("grumpy") && !Voice.borrowed($0.id) && $0.text != "Hey!" && $0.kind != .swear
        })
    }
}
