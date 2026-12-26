import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

final class ExpressiveVoiceTests: XCTestCase {
    private func answer(_ choice: String) -> Answer { Answer(choice: choice, probabilities: [choice: 1]) }

    func testSpokenRepliesKeepTheirMeaningAndTiming() throws {
        var sent: [Moment] = []
        var quiet = false
        let output = MomentOutput(queue: { m, _ in sent.append(m) }, blocked: { nil },
                                  status: { _ in .init(sign: "2 working", show: .drawer) },
                                  moment: { _ in ["working"] }, talk: { quiet ? .quiet : .normal }, seed: 42)
        output.temperament = { .provocative }
        let said = Event(at: 10, source: .mic, type: .said, specificType: "device", data: ["words": "how's work?"])
        let log = Transcript.log().view(now: 10)
        func speak(_ reply: String) throws -> Recording {
            sent.removeAll()
            _ = output.run(["react.face": answer("focused"), "react.reply": answer(reply)], now: said, log: log)
            let moment = try XCTUnwrap(sent.first)
            let takes = try XCTUnwrap(moment.say?.takes)
            let last = try XCTUnwrap(takes.last)
            XCTAssertEqual(Set(takes.map(\.text)).count, takes.count)
            let fact: Fact = switch reply { case "status": .askedStatus; case "hello": .greeted; default: .hushed }
            XCTAssertTrue(takes.allSatisfy { $0.says(fact) && $0.moods.contains("focused") && $0.kind != .swear }, "\(takes.map(\.text))")
            XCTAssertLessThanOrEqual(takes.reduce(0) { $0 + $1.ms } + (takes.count - 1) * Voice.joinGapMs, Voice.maxSayMs)
            XCTAssertEqual(moment.loops, last.kind == .phrase ? 3 : 2)
            if reply == "status" {
                XCTAssertEqual(moment.sign, "2 working")
                XCTAssertEqual(moment.show, .drawer)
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
        let output = MomentOutput(queue: { _, _ in }, blocked: { nil })
        func words(_ reply: String, _ words: String, tags: [String] = []) -> Set<String> {
            let room = output.room(reply: reply, tags: tags + RulesDecision.Words.reading(words).tags, night: false)
            let wish = Wish(purpose: room.purpose!, length: .long, facts: room.facts, face: "happy")
            return Set(RecordingSearch.fitting(wish, in: .active).map(\.take.text))
        }
        let sleep: Set<String> = ["Night night", "Rest easy", "Sleep well"]
        XCTAssertTrue(words("bye", "goodbye", tags: ["day"]).isDisjoint(with: sleep))
        XCTAssertTrue(words("bye", "goodbye", tags: ["night", "working"]).isDisjoint(with: sleep))
        XCTAssertFalse(words("bye", "good night").isDisjoint(with: sleep))
        XCTAssertTrue(words("thanks", "good job").isDisjoint(with: ["Love you too", "Forgiven", "We did it"]))
        XCTAssertTrue(words("thanks", "sorry").contains("Forgiven"))
        XCTAssertTrue(words("thanks", "sorry").isDisjoint(with: ["Yay", "Woo", "Nice", "You made my day"]), "never glad of a sorry")
        for praise in ["good job", "i'm proud of you"] {
            XCTAssertTrue(words("thanks", praise).isDisjoint(with: ["Prego!", "Anytime"]), "no you're welcome for praise")
        }
        XCTAssertTrue(words("thanks", "thank you").contains("Anytime"))
        XCTAssertTrue(words("no", "are you mad at me?").isDisjoint(with: ["Not today", "No can do", "Count me out", "Basta"]), "a question turns nothing down")
        XCTAssertTrue(words("no", "dance").contains("Not today"))
        XCTAssertTrue(words("listen", "the meeting got moved to friday").isSuperset(of: ["Mhm", "Uh-huh"]))
        XCTAssertFalse(words("listen", "the meeting got moved to friday").contains("Yes"), "it agrees to nothing")
        XCTAssertTrue(words("thanks", "I love you").contains("Love you too"))
        XCTAssertFalse(words("no", "dance").contains("Ask the Mac"))
    }

    func testTouchRotationHonoursRestAndQuiet() throws {
        var sent: [Moment] = []
        var tickle = false, quiet = false
        let output = MomentOutput(queue: { m, _ in sent.append(m) }, blocked: { nil }, talk: { quiet ? .quiet : .normal },
                                  line: { _ in Line("") }, seed: 18)
        func poke(_ at: Int64) throws -> [Recording] {
            sent.removeAll()
            let poke = Event(at: at, source: .device, type: .poke, specificType: "input", data: tickle ? ["way": "tickle"] : [:])
            _ = output.run(["react.face": answer("happy")], now: poke, log: Transcript.log().view(now: at))
            let takes = try XCTUnwrap(sent.first?.say?.takes)
            XCTAssertLessThanOrEqual(takes.count, 1)
            XCTAssertTrue(takes.allSatisfy {
                $0.says(tickle ? .playful : .poked) && $0.ms <= 1250 && $0.moods.contains("happy")
            })
            return takes
        }
        let pokes = try (0..<16).map { at in try XCTUnwrap(poke(Int64(at) * 8000).first?.text) }
        XCTAssertGreaterThanOrEqual(Set(pokes).count, 12, "\(pokes)")
        XCTAssertFalse(Set(pokes).isDisjoint(with: ["You rang?", "Who, me?", "Right here", "Hey hey", "It's you!"]), "a short phrase too")
        XCTAssertTrue(zip(pokes, pokes.dropFirst()).allSatisfy { $0 != $1 }, "never the same twice in a row")
        XCTAssertTrue(Set(pokes).isDisjoint(with: ["Ow!", "Ouch", "Oof", "Rude"]), "one poke doesn't hurt")
        tickle = true
        try XCTAssertTrue(poke(15 * 8000 + 1199).isEmpty)
        let laughs = try (16..<22).map { at in try XCTUnwrap(poke(Int64(at) * 8000).first?.text) }
        XCTAssertEqual(Set(laughs).count, 6)
        quiet = true
        try XCTAssertTrue(poke(400_000).isEmpty)
    }

    func testTouchRestSurvivesRelaunch() throws {
        let log = Transcript.log()
        let first = try XCTUnwrap(Voice.recordings(.reply, meaning: "ouch", in: .active).first {
            $0.text == "Hey!" && $0.moods.contains("happy")
        })
        _ = log.append(Event.did("Boop spoke.", for: 1, action: MomentOutput.outputName, by: "brain", ok: true,
                                 facts: ["takes": .array([.string(first.id)]), MomentOutput.touchWordFact: true],
                                 at: 1000), now: 1000)
        var sent: [Moment] = []
        let output = MomentOutput(queue: { m, _ in sent.append(m) }, blocked: { nil })
        for at: Int64 in [3999, 9000] {
            let event = Event(at: at, source: .device, type: .poke, specificType: "input")
            _ = output.run(["react.face": answer("happy")], now: event, log: log.view(now: at))
        }
        XCTAssertEqual(sent.first?.say?.takes, [])
        let next = try XCTUnwrap(sent.last?.say?.takes.first)
        XCTAssertNotEqual(next.text, first.text)
    }

    /// A soul that talks back says "Rude" to a run of pokes now and then; a gentle
    /// one never.
    func testOnlyASoulThatTalksBackSaysRude() throws {
        func sample(_ temperament: Temperament) -> Set<String> {
            var sent: [Moment] = []
            let output = MomentOutput(queue: { m, _ in sent.append(m) }, blocked: { nil },
                                      line: { _ in Line("", facts: ["in_a_row": 2]) }, seed: 4)
            output.temperament = { temperament }
            for i in 1...80 {
                var poke = Event(at: Int64(i) * 20_000, source: .device, type: .poke, specificType: "input")
                poke.seq = i
                _ = output.run(["react.face": answer("grumpy")], now: poke, log: Transcript.log().view(now: poke.at))
            }
            return Set(sent.flatMap { $0.say?.takes.map(\.text) ?? [] })
        }
        let sharp: Set = ["Rude", "Mean"]
        XCTAssertTrue(sample(.gentle).isDisjoint(with: sharp))
        XCTAssertFalse(sample(.provocative).isDisjoint(with: sharp))
    }
}
