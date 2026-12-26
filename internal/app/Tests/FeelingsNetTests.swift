import Foundation
import XCTest
@testable import BoopKit

/// The feelings' net (`FeelingsNet`): the app reads the table as the
/// trainer wrote it, every name in it is one Boop has, and what is never
/// learned holds.
final class FeelingsNetTests: XCTestCase {
    static let steering = CharacterPack.active.directory.appendingPathComponent("steering")

    func net() throws -> FeelingsNet { try XCTUnwrap(try FeelingsNet(steering: Self.steering)) }

    /// Moments the trainer scored (`internal/tools/net/race.py --write`),
    /// come out the same here: the feelings, and each question's shares.
    func testItAnswersAsTheTrainerDoes() throws {
        let net = try net()
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("feelings-net-examples.jsonl")
        let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
        XCTAssertGreaterThan(lines.count, 20)
        for line in lines {
            let s = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
            func num(_ k: String) -> Double { (s[k] as? NSNumber)?.doubleValue ?? 0 }
            func ms(_ minutes: Double) -> Int64 { 1_000_000_000 + Int64((minutes * 60_000).rounded()) }
            let tokens = try (s["tokens"] as? [[Any]] ?? []).map {
                Feelings.Token(try XCTUnwrap(Feelings.Happening(rawValue: $0[0] as? String ?? "")), at: ms(($0[1] as? NSNumber)?.doubleValue ?? 0),
                               weight: ($0[2] as? NSNumber)?.doubleValue ?? 1)
            }
            var stand = Feelings.Standing()
            stand.untouchedMs = Int64(num("untouched") * 60_000)
            stand.hereMs = Int64(num("here") * 60_000)
            stand.sinceTouchedMs = Int64(num("since_touched") * 60_000)
            stand.closeness = num("closeness")
            stand.minuteOfDay = Int(num("minute"))
            let style = Temperament(rawValue: s["temperament"] as? String ?? "")
            let alone = net.feel(tokens, now: ms(num("now")), standing: stand, temperament: style)
            let id = s["id"] as? String ?? ""
            for (f, x) in s["feel"] as? [String: Double] ?? [:] {
                let got = alone[try XCTUnwrap(FeelingsNet.feeling(f))]
                XCTAssertLessThan(abs(got - x), 0.002, "\(id) \(f): \(got), not \(x)")
            }
            let feels = net.anchored(alone, mood: s["mood"] as? String ?? "", level: Int(num("level")))
            let x = try FeelingsNet.named(s["moment"] as? [String: Double] ?? [:]) { name in Feelings.Moment.allCases.first { "\($0)" == name } }
            let scored = s["scores"] as? [String: [String: Double]] ?? [:]
            for (question, rows) in ["ask": net.asks, "whim": net.whims, "say": net.notices, "face": net.faces] {
                for (choice, score) in scored[question] ?? [:] {
                    try XCTAssertLessThan(abs( XCTUnwrap(rows[choice]).score(feels, x, style) - score), 0.02, "\(id) \(question) \(choice)")
                }
            }
        }
    }

    /// A row for every choice there is, and none for one there isn't.
    func testEveryChoiceHasARow() throws {
        let net = try net()
        XCTAssertEqual(Set(net.whims.keys), Set(Whims.all.map(\.id) + [Actions.none]))
        XCTAssertEqual(Set(net.asks.keys), Set(Actions.all.map(\.id) + [Actions.none]))
        XCTAssertEqual(Set(net.notices.keys), [NoticingRules.say, NoticingRules.keep])
        for face in net.faces.keys { XCTAssertTrue(CharacterPack.active.isFace(face), face) }
        let shown = Set(RulesDecision.faces.values.flatMap { $0 } + RulesDecision.variations.values.flatMap { $0 })
        XCTAssertEqual(shown.subtracting(net.faces.keys), [], "every face a slot may show has a row")
    }

    /// Whatever it feels: no ask in the middle of work, and an upset asks
    /// nothing playful.
    func testWhatIsNeverLearnedHolds() throws {
        let net = try net()
        var rng = SplitMix64(seed: 5)
        func unit() -> Double { Double(rng.next() % 1000) / 999 }
        let asks = Actions.all.map(\.id) + [Actions.none]
        for _ in 0..<4000 {
            var s = Feelings.State()
            for f in Feelings.Feeling.allCases { s[f] = unit() }
            var x: [Feelings.Moment: Double] = [:]
            for m in Feelings.Moment.allCases where rng.next() % 3 == 0 { x[m] = unit() }
            let style = ([nil] + Temperament.allCases)[Int(rng.next() % 5)]
            x[.upset] = 0.8
            x[.busy] = nil
            let p = try XCTUnwrap(net.ask(s, at: x, among: asks, roll: 0, temperament: style)).p
            for playful in [Actions.highFive.id, Actions.nose.id, Actions.pickUp.id] { XCTAssertNil(p[playful], playful) }
            x[.upset] = nil
            x[.busy] = 1
            XCTAssertEqual(net.ask(s, at: x, among: asks, roll: 0, temperament: style)?.choice, Actions.none)
        }
    }

    /// `liveliness` makes doing nothing likelier or less, and nothing else:
    /// livelier, it does more, and the limits still hold.
    func testLivelinessLeansFromDoingNothing() throws {
        let was = try net()
        var rng = SplitMix64(seed: 9), did = [0, 0, 0]
        let asks = Actions.all.map(\.id) + [Actions.none], whims = Array(was.whims.keys).sorted()
        for _ in 0..<600 {
            var s = Feelings.State()
            for f in Feelings.Feeling.allCases { s[f] = Double(rng.next() % 1000) / 999 }
            let roll = rng.next()
            for (i, lively) in [-1.0, 0, 1].enumerated() {
                var net = was
                net.liveliness = FeelingsNet.Row(bias: lively)
                did[i] += net.ask(s, at: [:], among: asks, roll: roll)?.choice == Actions.none ? 0 : 1
                did[i] += net.whim(s, at: [:], among: whims, roll: roll)?.choice == Actions.none ? 0 : 1
                XCTAssertEqual(net.ask(s, at: [.busy: 1], among: asks, roll: roll)?.choice, Actions.none)
                XCTAssertNil(net.ask(s, at: [.palmsDone: 1], among: asks, roll: roll)?.p[Actions.highFive.id])
            }
        }
        XCTAssertLessThan(did[0], did[1])
        XCTAssertLessThan(did[1], did[2])
    }

    /// It leans at a moment too: the owner picked the calmer Boop late at
    /// night and on a lonely day, and wants it calmer while an agent works.
    func testLivelinessIsCalmerAtWorkLateAndLonely() throws {
        let net = try net()
        func lively(_ x: [Feelings.Moment: Double]) -> Double { net.liveliness.score(Feelings.State(), x, nil) }
        for m in [Feelings.Moment.busy, .late, .shownLonely] { XCTAssertLessThan(lively([m: 1]), lively([:]), "\(m)") }
    }

    /// A name nobody knows is an error, never a number that does nothing.
    func testAWrongNameIsAnError() throws {
        let text = try String(contentsOf: Self.steering.appendingPathComponent(FeelingsNet.file), encoding: .utf8)
        let wrong = Data(text.replacingOccurrences(of: "\"happy\"", with: "\"hapy\"").utf8)
        XCTAssertNil(try? JSONDecoder().decode(FeelingsNet.self, from: wrong))
    }
}
