import Foundation
import XCTest
@testable import BoopKit

/// The feelings brain's speaking head (`Feelings.Speaking`): each number does its
/// one job, and the plain numbers answer as the timers before it did.
final class SpeakingTests: XCTestCase {
    typealias Speaking = Feelings.Speaking
    static let minute: Int64 = 60_000

    /// The answer `after` ms past a sentence (or a reflex) at 0.
    func answer(_ kind: Speaking.Kind, after ms: Int64, reflex: Bool = false, room: Speaking.Room = Speaking.Room(),
                feels: Feelings.State? = nil, upset: Bool = false) -> Speaking.Choice {
        Speaking.answer(kind, said: [Speaking.Said(at: 0, reflex: reflex)], now: ms, room: room, feels: feels, upset: upset).choice
    }

    /// An important moment speaks however talked out Boop is.
    func testWhatIsImportantAlwaysSpeaks() {
        for ms: Int64 in [0, 1000, 10_000, Self.minute, 30 * Self.minute] {
            XCTAssertEqual(answer(.always, after: ms), .speak, "\(ms) ms after a sentence")
        }
        XCTAssertEqual(Speaking.answer(.always, said: [], now: 0).choice, .speak)
    }

    /// What is never worth words gets none, whatever the feelings or the quiet.
    func testWhatIsNeverWorthWordsStaysQuiet() {
        let bright = Feelings.State([.playful: 1, .happy: 1])
        XCTAssertEqual(Speaking.answer(.never, said: [], now: 0, feels: bright, upset: true).choice, .quiet)
    }

    /// A sentence sets talked out to 1, and it halves in 8 minutes; a reflex doesn't move it.
    func testTalkedOutFades() {
        let said = [Speaking.Said(at: 0)]
        XCTAssertLessThan(abs(Speaking.talkedOut(said, now: 0) - 1), 0.001)
        XCTAssertLessThan(abs(Speaking.talkedOut(said, now: 8 * Self.minute) - 0.5), 0.001)
        XCTAssertLessThan(abs(Speaking.talkedOut(said, now: 16 * Self.minute) - 0.25), 0.001)
        XCTAssertEqual(Speaking.talkedOut([Speaking.Said(at: 0, reflex: true)], now: 1000), 0)
        XCTAssertEqual(Speaking.talkedOut([], now: 1000), 0)
    }

    /// A musing comes 12 minutes after a sentence and a routine moment 30, as the timers had it.
    func testTheTimersNumbers() {
        XCTAssertEqual(answer(.muse, after: 11 * Self.minute), .quiet)
        XCTAssertEqual(answer(.muse, after: 12 * Self.minute), .speak)
        XCTAssertEqual(answer(.routine, after: 29 * Self.minute), .quiet)
        XCTAssertEqual(answer(.routine, after: 30 * Self.minute), .speak)
        XCTAssertEqual(Speaking.answer(.muse, said: [], now: 0).choice, .speak, "nothing said yet")
        XCTAssertEqual(Speaking.answer(.routine, said: [], now: 0).choice, .speak)
    }

    /// A work line comes 2 minutes after a sentence or the last work line,
    /// later when tired, and never costs a finish or a musing its words.
    func testAWorkLineKeepsItsOwnRest() {
        XCTAssertEqual(Speaking.answer(.work, said: [], now: 0).choice, .speak)
        XCTAssertEqual(answer(.work, after: Self.minute), .quiet)
        XCTAssertEqual(answer(.work, after: 2 * Self.minute), .speak)
        let company = [Speaking.Said(at: 0, work: true)]
        func after(_ kind: Speaking.Kind, _ minutes: Int64, feels: Feelings.State? = nil) -> Speaking.Choice {
            Speaking.answer(kind, said: company, now: minutes * Self.minute, feels: feels).choice
        }
        XCTAssertEqual(after(.work, 1), .quiet)
        XCTAssertEqual(after(.work, 2), .speak)
        XCTAssertEqual(after(.work, 2, feels: Feelings.State([.tired: 0.6])), .quiet)
        XCTAssertEqual(after(.work, 3, feels: Feelings.State([.tired: 0.6])), .speak)
        XCTAssertEqual(after(.routine, 1), .speak, "a finish keeps its words")
        XCTAssertEqual(after(.muse, 1), .speak)
    }

    /// A cheer gets words about 2 minutes after a sentence or a silence
    /// the writer chose, later when tired; a small win stays routine.
    func testACheerIsWorthWordsAlmostEveryTime() {
        XCTAssertEqual(Speaking.answer(.cheer, said: [], now: 0).choice, .speak)
        XCTAssertEqual(answer(.cheer, after: Self.minute), .quiet)
        XCTAssertEqual(answer(.cheer, after: 2 * Self.minute), .speak)
        XCTAssertEqual(answer(.cheer, after: 2 * Self.minute, feels: Feelings.State([.tired: 0.6])), .quiet)
        XCTAssertEqual(answer(.cheer, after: 4 * Self.minute, feels: Feelings.State([.tired: 0.6])), .speak)
        let end = AsidesTests.finish
        func kind(_ facts: AsidesTests.Facts) -> Speaking.Kind { Speaking.kind(end, facts: facts, name: "Boop") }
        XCTAssertEqual(kind(AsidesTests().win(minutes: 6)), .cheer)
        XCTAssertEqual(kind(AsidesTests().win(minutes: 3, checksFailed: 2)), .always, "hard-won")
        XCTAssertEqual(kind(AsidesTests().win(minutes: 3)), .routine)
        XCTAssertEqual(kind(AsidesTests().win(minutes: 0)), .routine, "under a minute, a small one")
        XCTAssertEqual(kind(AsidesTests().win(minutes: 20)), .always)
        XCTAssertEqual(kind(AsidesTests().failed(minutes: 3)), .routine, "a failure is no cheer")
    }

    /// One budget: a musing just said keeps a routine moment quiet.
    func testAllTalkSharesOneBudget() {
        let said = [Speaking.Said(at: 0), Speaking.Said(at: 25 * Self.minute)]
        XCTAssertEqual(Speaking.answer(.routine, said: said, now: 30 * Self.minute).choice, .quiet)
        XCTAssertEqual(Speaking.answer(.always, said: said, now: 30 * Self.minute).choice, .speak)
    }

    /// Your hand nearly always gets a reflex: 3 s after the last, while that one is heard; an upset Boop answers every touch.
    func testATouchGetsAReflexNowAndThen() {
        XCTAssertEqual(Speaking.answer(.touch, said: [], now: 0).choice, .reflex)
        XCTAssertEqual(answer(.touch, after: 2000, reflex: true), .quiet)
        XCTAssertEqual(answer(.touch, after: 3000, reflex: true), .reflex)
        XCTAssertEqual(answer(.touch, after: 30_000, reflex: true), .reflex)
        XCTAssertEqual(answer(.touch, after: 2000, reflex: true, upset: true), .reflex, "making up")
        XCTAssertEqual(answer(.touch, after: 1000), .reflex, "a sentence isn't a reflex")
    }

    /// Three pokes: words at the first, none at the second, and at the third, Boop now cross, words again.
    func testThreePokes() {
        var said: [Speaking.Said] = []
        let pokes: [(at: Int64, upset: Bool)] = [(0, false), (2000, false), (4000, true)]
        let answers = pokes.map { poke -> Speaking.Choice in
            let a = Speaking.answer(.touch, said: said, now: poke.at, upset: poke.upset).choice
            if a == .reflex { said.append(Speaking.Said(at: poke.at, reflex: true)) }
            return a
        }
        XCTAssertEqual(answers, [.reflex, .quiet, .reflex])
    }

    /// A playful Boop muses sooner and a tired one later; no feeling bends what is important.
    func testTheFeelingsBendTheWorth() {
        let playful = Feelings.State([.playful: 0.5]), tired = Feelings.State([.tired: 0.6])
        XCTAssertEqual(answer(.muse, after: 10 * Self.minute, feels: playful), .speak)
        XCTAssertEqual(answer(.muse, after: 10 * Self.minute), .quiet)
        XCTAssertEqual(answer(.muse, after: 14 * Self.minute, feels: tired), .quiet)
        XCTAssertEqual(answer(.muse, after: 14 * Self.minute), .speak)
        XCTAssertEqual(answer(.routine, after: 31 * Self.minute, feels: tired), .quiet)
        XCTAssertEqual(answer(.always, after: 0, feels: tired), .speak)
    }

    /// How things stand takes from the worth: a request that waits leaves
    /// room for what is important alone; a call, your voice and a hush for nothing.
    func testHowThingsStand() {
        var waits = Speaking.Room()
        waits.needsYou = true
        XCTAssertEqual(Speaking.answer(.routine, said: [], now: 0, room: waits).choice, .quiet)
        XCTAssertEqual(Speaking.answer(.muse, said: [], now: 0, room: waits).choice, .quiet)
        XCTAssertEqual(Speaking.answer(.touch, said: [], now: 0, room: waits).choice, .quiet)
        XCTAssertEqual(answer(.always, after: 0, room: waits), .speak, "a long win is said over a request that waits")
        for set: (inout Speaking.Room) -> Void in [{ $0.onCall = true }, { $0.youSpeak = true }, { $0.hushed = true }] {
            var room = Speaking.Room()
            set(&room)
            for kind in Speaking.Kind.allCases {
                XCTAssertEqual(Speaking.answer(kind, said: [], now: 0, room: room, upset: true).choice, .quiet, "\(kind) in \(room)")
            }
        }
    }

    /// The shares are the brain's: they sum to 1, the choice has the larger, and a wide margin is sure.
    func testTheShares() {
        for (kind, ms) in [(Speaking.Kind.always, Int64(0)), (.muse, 12 * Self.minute), (.muse, 5 * Self.minute), (.routine, 0), (.touch, 0)] {
            let a = Speaking.answer(kind, said: [Speaking.Said(at: 0)], now: ms)
            XCTAssertLessThan(abs(a.p.values.reduce(0, +) - 1), 0.0001)
            XCTAssertEqual(a.p.max { $0.value < $1.value }?.key, a.choice)
        }
        XCTAssertGreaterThan(Speaking.answer(.always, said: [], now: 0).p[.speak] ?? 0, 0.99)
        XCTAssertEqual(Speaking.answer(.never, said: [], now: 0).p, [.quiet: 1])
    }

    /// The same transcript gives the same answers.
    func testTheSameDayAnswersTheSame() {
        let said = [Speaking.Said(at: 0), Speaking.Said(at: 3 * Self.minute, reflex: true)]
        for kind in Speaking.Kind.allCases {
            let a = Speaking.answer(kind, said: said, now: 9 * Self.minute), b = Speaking.answer(kind, said: said, now: 9 * Self.minute)
            XCTAssertEqual(a.choice, b.choice)
            XCTAssertEqual(a.p, b.p)
        }
    }

    /// No day of made-up moments, however it falls, makes Boop chatter or
    /// lose what is important: 300 seeded days of each of three kinds.
    func testMadeUpDays() {
        struct Day { var name: String; var gapMs: ClosedRange<Int64>; var mix: [(Speaking.Kind, Int)]; var most: Int }
        let days = [
            Day(name: "one agent, deep work", gapMs: 60_000...900_000, mix: [(.routine, 6), (.always, 1), (.muse, 2), (.touch, 1)], most: 6),
            Day(name: "six agents", gapMs: 20_000...240_000, mix: [(.routine, 12), (.always, 1), (.muse, 1), (.touch, 1)], most: 8),
            Day(name: "cheer after cheer", gapMs: 20_000...240_000, mix: [(.cheer, 10), (.always, 1), (.touch, 1)], most: 24),
            Day(name: "idle", gapMs: 900_000...1_800_000, mix: [(.muse, 8), (.touch, 2), (.always, 1)], most: 5),
        ]
        for day in days {
            var worst = 0
            for seed in 0..<300 {
                var rng = SplitMix64(seed: UInt64(seed) &* 7919 &+ 13)
                var at: Int64 = 0, said: [Speaking.Said] = []
                // Sentences that weren't important, by the clock hour.
                var plain: [Int64: Int] = [:]
                let weights = day.mix.map(\.1), total = weights.reduce(0, +)
                while at < 8 * 3_600_000 {
                    at += day.gapMs.lowerBound + Int64(rng.next() % UInt64(day.gapMs.upperBound - day.gapMs.lowerBound))
                    var r = Int(rng.next() % UInt64(total))
                    let kind = day.mix.first { r -= $0.1; return r < 0 }!.0
                    let a = Speaking.answer(kind, said: said, now: at).choice
                    if kind == .always { XCTAssertEqual(a, .speak, "\(day.name), day \(seed): an important moment kept quiet") }
                    if a != .quiet { said.append(Speaking.Said(at: at, reflex: a == .reflex)) }
                    if a == .speak, kind != .always { plain[at / 3_600_000, default: 0] += 1 }
                }
                worst = max(worst, plain.values.max() ?? 0)
            }
            XCTAssertLessThanOrEqual(worst, day.most, "\(day.name): sentences that weren't important, in its worst hour")
        }
    }
}
