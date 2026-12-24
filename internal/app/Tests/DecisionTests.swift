import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

/// The decisions (`Decisions.all`), each against made-up moments: no two
/// with one name, and a rule that always answers with a choice on offer.
/// And that adding one takes a file and its name in the list, no more.
final class DecisionTests: XCTestCase {
    /// A made-up decision: how big the celebration is.
    static let size = Decision(
        key: "react.size",
        asks: { at in
            guard at.about?.type == .turn else { return nil }
            return Question(key: "react.size", text: "How big is the celebration?", about: "x", judgeBy: "x",
                            options: [Option("small", "A quick or routine win."), Option("big", "A long or hard win.")])
        },
        rule: { call, _ in .sure(call.read.slot == .doneLong ? "big" : "small") },
        fills: { choice, moment in moment.loops = choice == "big" ? 5 : 1 })

    static func event(_ type: Event.Kind, _ phase: Event.Phase? = nil, _ name: String, _ data: [String: JSONValue] = [:]) -> Event {
        var e = Event(at: 1_790_000_000_000, source: .claude, type: type, phase: phase, specificType: name, data: data)
        e.seq = 1
        return e
    }

    static let events: [(Event, [String: JSONValue])] = [
        (event(.turn, .end, "Stop"), ["outcome": "done", "length": "long", "tools": 9, "length_ms": 120_000]),
        (event(.turn, .end, "Stop"), ["outcome": "failed", "length": "short", "tools": 3, "length_ms": 30_000]),
        (event(.said, nil, "said", ["words": "good job, buddy"]), ["words": "good job, buddy"]),
        (event(.said, nil, "said", ["words": "how are the tests?"]), ["words": "how are the tests?"]),
        (event(.said, nil, "said", ["words": "sorry"]), ["words": "sorry"]),
        (event(.checkIn, nil, "check_in"), [:]),
        (event(.poke, nil, "tap"), [:]),
        (event(.prompt, nil, "UserPromptSubmit", ["tone": "polite", "phrases": .array(["thank you"])]), [:]),
    ]

    /// What's wrong with `decisions`, over the made-up moments, in words.
    static func problems(_ decisions: [Decision]) -> [String] {
        var found = Dictionary(grouping: decisions, by: \.key).filter { $1.count > 1 }.map { "\($0.key): two decisions have this name" }
        for (e, facts) in events {
            let react = MomentOutput(queue: { _, _ in }, blocked: { nil }, signs: TaggedLine.parse("- thanks! [polite]"),
                                     replies: TaggedLine.parse("- yay! [thanks]\n- hm? [huh]"), line: { _ in Line("x", facts: facts) })
            let at = Decision.Asking(react: react, now: e, about: MomentOutput.about(e, Transcript.log().view(now: e.at)), log: Transcript.log().view(now: e.at))
            for mood in ["calm", "cross"] {
                let call = RulesDecision(seed: 3, facts: { _ in facts }, mood: { _, _ in (mood, 1) }).reading(now: e, log: at.log) as! RulesDecision.Call
                for decision in decisions {
                    guard let q = decision.asks(at) else { continue }
                    if q.key != decision.key { found.append("\(decision.key): asks \(q.key)") }
                    let answer = decision.rule(call, q)?.choice ?? "nothing"
                    if !q.options.contains(where: { $0.name == answer }) { found.append("\(decision.key): the rule answers \"\(answer)\", which is not a choice") }
                }
            }
        }
        return Array(Set(found)).sorted()
    }

    func testEveryRuleAnswersWithAChoice() {
        XCTAssertEqual(Self.problems(Decisions.all + [Self.size]), [])
    }

    func testAMistakeIsToldInPlainWords() {
        let yess = Decision(key: "wave", asks: { _ in Question(key: "wave", text: "?", about: "x", judgeBy: "x", options: [Option("yes", "x")]) },
                            rule: { _, _ in .sure("yess") })
        XCTAssertEqual(Self.problems([Self.size, Self.size, yess]),
                       ["react.size: two decisions have this name", "wave: the rule answers \"yess\", which is not a choice"])
    }

    /// The questions name the page's parts as the page does.
    func testTheQuestionsReadThePageAsItIs() {
        let old = try! NSRegularExpression(pattern: #"\b(CONTEXT|HISTORY|(?<!TRUE )NOW)\b"#)
        let pack = CharacterPack.active
        var asked: [Question] = [Feelings.Speaking.question(name: "Boop")] + ["calm", "cross"].compactMap {
            Actions.question(at: Skits.quiet, mood: $0, name: "Boop")
        }
        for (e, facts) in Self.events {
            let react = MomentOutput(queue: { _, _ in }, blocked: { nil }, line: { _ in Line("x", facts: facts) })
            asked += react.questions(now: e, log: Transcript.log().view(now: e.at))
        }
        asked.append(Question(key: "mood", text: "?", about: "x", judgeBy: "x", options: MoodOutput.options(from: "calm", in: pack)))
        for q in asked {
            for text in [q.text, q.about, q.judgeBy] + q.options.flatMap({ [$0.what, $0.notFor ?? ""] }) {
                XCTAssertNil(old.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), "\(q.key): \(text)")
            }
        }
    }

    /// Added to the list, it's asked, answered and in the Moment, with no
    /// other change; and out of it, gone.
    func testADecisionAddedToTheListReachesTheMoment() async throws {
        let (e, facts) = Self.events[0]
        let log = Transcript.log().view(now: e.at)
        for (decisions, loops) in [(Decisions.all + [Self.size], 5), (Decisions.all, 2)] {
            var sent: [Moment] = []
            let react = MomentOutput(queue: { m, _ in sent.append(m) }, blocked: { nil }, speaks: { false },
                                     line: { _ in Line("x", facts: facts) })
            react.decisions = decisions
            let rules = RulesDecision(seed: 3, facts: { _ in facts }, mood: { _, _ in ("calm", 1) })
            rules.decisions = decisions
            let questions = react.questions(now: e, log: log)
            XCTAssertEqual(questions.contains { $0.key == Self.size.key }, decisions.count > Decisions.all.count)
            let answers = try await rules.reading(now: e, log: log).answer(state: "", questions: questions, deadline: .seconds(1))
            _ = react.run(answers, now: e, log: log)
            let moment = try XCTUnwrap(sent.first)
            XCTAssertEqual(moment.loops, loops)
            XCTAssertEqual(moment.mood, answers[MomentOutput.emotionKey]?.choice)
            XCTAssertNil(BoardMoment.problem(moment.args))
        }
    }
}
