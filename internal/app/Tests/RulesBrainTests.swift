import Foundation
import MellowHarness
import XCTest
@testable import BoopDevKit
@testable import BoopKit

/// The mood map as rules (`MoodRules`): each move one of the pack's mood
/// files names, one test a mood, so a change to the map shows here.
final class MoodMapTests: XCTestCase {
    typealias Cue = MoodRules.Cue

    func move(_ from: String, _ cues: Cue..., level: Int = 1) -> String? { MoodRules.moves(from: from, cues: Set(cues), level: level).first }

    /// Every mood the map moves from or to is one of the pack's seven, and
    /// each of the seven has its moves.
    func testTheMapIsThePacksSevenMoods() {
        let moods = Set(CharacterPack.active.lasting.map(\.id))
        XCTAssertEqual(moods, ["calm", "happy", "focused", "proud", "cross", "sad", "lonely"])
        for m in MoodRules.moves {
            XCTAssertTrue(moods.contains(m.from), m.from)
            XCTAssertTrue(moods.contains(m.to), m.to)
        }
        XCTAssertEqual(Set(MoodRules.moves.map(\.from)), moods)
    }

    /// An event no row names leaves the mood where it is.
    func testWhatNoRowNamesKeepsTheMood() {
        XCTAssertNil(move("calm", .turnDone), "a plain finish")
        XCTAssertNil(move("proud", .checkFailed), "the pride holds through a failed check")
        XCTAssertNil(move("focused", .checkFailed, .frustrated), "focused stays through failures and frustration")
        XCTAssertNil(move("sad", .turnDone), "sad stays through routine turns")
    }

    /// calm.md: kind words, a long turn done, thanks or you back, happy; a
    /// long turn working on or frustration, focused; a check fixed, proud;
    /// a failed check or turn or 3+ pokes, cross; a very long turn
    /// failing, giving up, sad news or rude words, sad; a hush, nothing; back after 20 to
    /// 40 hours, lonely.
    func testCalm() {
        for c: Cue in [.kindWords, .goodNews, .longDone, .thanks, .back] { XCTAssertEqual(move("calm", c), "happy", c.rawValue) }
        for c: Cue in [.longWorking, .frustrated] { XCTAssertEqual(move("calm", c), "focused", c.rawValue) }
        XCTAssertEqual(move("calm", .checkFixed), "happy")
        XCTAssertEqual(move("calm", .checkFixed, .checkFixedAtLast), "proud")
        XCTAssertNil(move("calm", .checkFailed), "one failed check is a face, not a mood")
        for c: Cue in [.checkFailedAgain, .turnFailed, .threePokes] { XCTAssertEqual(move("calm", c), "cross", c.rawValue) }
        XCTAssertNil(move("calm", .hush), "it goes quiet and stays calm")
        for c: Cue in [.veryLongFailed, .gaveUp, .sadNews, .rudeWords] { XCTAssertEqual(move("calm", c), "sad", c.rawValue) }
        XCTAssertEqual(move("calm", .missesYou, .back), "lonely", "missing you wins over a plain hello")
    }

    /// happy.md: a check fixed or a long turn done, proud; a long turn or
    /// frustration, focused; a failed turn, a check failing again or 3+
    /// pokes, cross; the sad four, sad. A good mood is a cushion: one
    /// failed check leaves it be.
    func testHappy() {
        for c: Cue in [.checkFixedAtLast, .longDone] { XCTAssertEqual(move("happy", c), "proud", c.rawValue) }
        for c: Cue in [.longWorking, .frustrated] { XCTAssertEqual(move("happy", c), "focused", c.rawValue) }
        for c: Cue in [.turnFailed, .checkFailedAgain, .threePokes] { XCTAssertEqual(move("happy", c), "cross", c.rawValue) }
        XCTAssertNil(move("happy", .checkFailed), "the cushion")
        for c: Cue in [.veryLongFailed, .gaveUp, .sadNews, .rudeWords] { XCTAssertEqual(move("happy", c), "sad", c.rawValue) }
        XCTAssertNil(move("happy", .thanks), "stays happy through thanks")
    }

    /// focused.md: a check fixed or a long turn done, proud; kind words,
    /// thanks or a very long turn done, happy; a failed turn or 3+ pokes,
    /// cross; the sad four, sad.
    func testFocused() {
        XCTAssertEqual(move("focused", .checkFixed), "proud")
        XCTAssertEqual(move("focused", .turnDone, .longDone), "proud")
        XCTAssertEqual(move("focused", .turnDone, .longDone, .veryLongDone), "proud", "a long turn's hard work done comes first")
        for c: Cue in [.kindWords, .goodNews, .thanks, .veryLongDone] { XCTAssertEqual(move("focused", c), "happy", c.rawValue) }
        for c: Cue in [.turnFailed, .threePokes] { XCTAssertEqual(move("focused", c), "cross", c.rawValue) }
        for c: Cue in [.veryLongFailed, .gaveUp, .sadNews, .rudeWords] { XCTAssertEqual(move("focused", c), "sad", c.rawValue) }
    }

    /// proud.md: frustration, focused; 3+ pokes or a failed turn, cross; a
    /// very long turn failing, giving up, sad news or rude words, sad. It fades into
    /// happy by itself, which is code's.
    func testProud() {
        XCTAssertEqual(move("proud", .frustrated), "focused")
        for c: Cue in [.threePokes, .turnFailed] { XCTAssertEqual(move("proud", c), "cross", c.rawValue) }
        for c: Cue in [.veryLongFailed, .gaveUp, .sadNews, .rudeWords] { XCTAssertEqual(move("proud", c), "sad", c.rawValue) }
    }

    /// cross.md: making up ends it only from the strength its cue is
    /// worth: a stroke, kind words, thanks or a turn done from annoyed, a
    /// check fixed or sorry from grumpy too. Frustration, focused; the sad
    /// four, sad. A failed check makes it dig in, focused, but not at angry.
    func testCross() {
        for c: Cue in [.stroke, .kindWords, .goodNews, .thanks, .turnDone] {
            XCTAssertEqual(move("cross", c, level: 1), "calm", "annoyed: \(c.rawValue) ends it")
            XCTAssertNil(move("cross", c, level: 2), "grumpy: \(c.rawValue) only takes a step off, code's")
            XCTAssertEqual(MoodRules.eased(from: "cross", cues: [c], level: 3)?.to, 2, c.rawValue)
            XCTAssertNil(MoodRules.eased(from: "cross", cues: [c], level: 1), "it ends it there")
        }
        XCTAssertEqual(move("cross", .checkFixed, level: 2), "calm", "a fix is worth two steps, as far as failed checks go")
        XCTAssertEqual(MoodRules.eased(from: "cross", cues: [.checkFixed], level: 3)?.to, 1)
        XCTAssertEqual(move("cross", .sorry, level: 2), "calm", "sorry is worth two steps")
        XCTAssertNil(move("cross", .sorry, level: 3), "and at angry it isn't enough")
        XCTAssertEqual(MoodRules.eased(from: "cross", cues: [.sorry], level: 3)?.to, 1)
        XCTAssertEqual(MoodRules.eased(from: "cross", cues: [.sorry, .stroke], level: 3)?.cue, .sorry, "the cue worth the most")
        XCTAssertEqual(move("cross", .frustrated, level: 3), "focused")
        for level in 1...2 { XCTAssertEqual(move("cross", .checkFailed, level: level), "focused", "it digs in") }
        XCTAssertNil(move("cross", .checkFailed, level: 3), "a very cross Boop isn't calmed by a failure")
        for c: Cue in [.gaveUp, .veryLongFailed, .sadNews, .rudeWords] { XCTAssertEqual(move("cross", c, level: 3), "sad", c.rawValue) }
        XCTAssertNil(move("cross", .threePokes), "stays cross through more pokes")
        XCTAssertNil(MoodRules.eased(from: "cross", cues: [.threePokes], level: 3), "a poke makes nothing up")
        XCTAssertNil(MoodRules.eased(from: "calm", cues: [.stroke], level: 1), "only an upset is made up with")
    }

    /// sad.md: making up ends it in calm, never straight in happy, and
    /// only from the strength its cue is worth: a stroke, kind words,
    /// thanks, a check fixed or a big win from a little sad, sorry from sad too.
    /// 3+ pokes, cross.
    func testSad() {
        for c: Cue in [.kindWords, .goodNews, .thanks, .stroke, .checkFixed, .longDone, .veryLongDone] {
            XCTAssertEqual(move("sad", c, level: 1), "calm", c.rawValue)
            XCTAssertNil(move("sad", c, level: 2), c.rawValue)
            XCTAssertEqual(MoodRules.eased(from: "sad", cues: [c], level: 2)?.to, 1, c.rawValue)
        }
        XCTAssertNil(move("sad", .turnDone), "a plain win doesn't")
        XCTAssertEqual(move("sad", .sorry, level: 2), "calm")
        XCTAssertEqual(MoodRules.eased(from: "sad", cues: [.sorry], level: 3)?.to, 1)
        XCTAssertEqual(move("sad", .threePokes, level: 3), "cross")
        XCTAssertEqual(MoodRules.madeUp(from: "sad"), ["calm"])
        XCTAssertEqual(MoodRules.madeUp(from: "cross"), ["calm"])
    }

    /// The faces the rules show as an upset eases are the pack's levels.
    func testTheRulesKnowThePacksLevels() {
        for id in ["cross", "sad"] {
            let faces = CharacterPack.active.lasting(id)?.faces ?? []
            XCTAssertEqual(faces.count, 3, id)
            XCTAssertEqual((1...3).map { RulesDecision.resting(id, level: $0) }, faces, id)
        }
    }

    /// lonely.md: your touch doesn't end it, only closeness does (code's);
    /// praise or love, happy; a very long turn failing or giving up, sad.
    func testLonely() {
        XCTAssertNil(move("lonely", .stroke), "a stroke cheers the moment, and it stays lonely")
        for c: Cue in [.kindWords, .goodNews] { XCTAssertEqual(move("lonely", c), "happy", c.rawValue) }
        for c: Cue in [.veryLongFailed, .gaveUp] { XCTAssertEqual(move("lonely", c), "sad", c.rawValue) }
    }
}

/// The brain in the box (`RulesDecision`): what it reads of an event, and how
/// it answers the questions the brain is asked.
final class RulesDecisionTests: XCTestCase {
    typealias Facts = [String: JSONValue]

    func event(_ type: Event.Kind, _ phase: Event.Phase? = nil, _ specific: String = "", data: Facts = [:], seq: Int = 1) -> Event {
        var e = Event(at: 0, source: .claude, type: type, phase: phase, specificType: specific, data: data)
        e.seq = seq
        return e
    }

    func finish(_ outcome: String = "done", length: String = "short", kind: String? = nil, tools: Int64 = 3) -> Facts {
        var f: Facts = ["outcome": .string(outcome), "length": .string(length), "tools": .int(tools),
                        "length_ms": .int(length == "very long" ? 600_000 : length == "long" ? 120_000 : 30_000)]
        if let kind { f["message"] = .object(["kind": .string(kind)]) }
        return f
    }

    func read(_ e: Event, _ f: Facts = [:]) -> RulesDecision.Read { RulesDecision.read(e, facts: f) }

    /// The faces a low mood allows (`RulesDecision.colour`), as the mood files
    /// say: cross.md and sad.md, a win pleased or proud, never excited or
    /// happy, a touch or a failure never cheered; lonely.md, faces lean
    /// lonely, a fond one at your touch or a word.
    func testAFaceFitsTheMood() {
        let all = Array(Set(RulesDecision.faces.values.flatMap { $0 } + RulesDecision.variations.values.flatMap { $0 }))
        for slot in RulesDecision.Slot.allCases {
            for mood in ["cross", "sad", "lonely"] {
                for level in 1...3 {
                    for face in RulesDecision.colour(all, mood: mood, level: level, slot: slot) where Fit.bright.contains(face) {
                        let win = [.doneVeryShort, .doneShort, .doneLong, .doneVeryLong, .checkFixed, .shipped, .echo, .wordsNews].contains(slot)
                        let yours = mood == "lonely" && face == "affectionate"
                        XCTAssertTrue(win && ["pleased", "proud"].contains(face) || win && face == "smug" && mood == "cross" || yours, "\(mood) \(level), \(slot): \(face)")
                    }
                }
            }
        }
        XCTAssertEqual(RulesDecision.colour(["happy", "pleased"], mood: "sad", level: 1, slot: .poke), ["sad", "sad"], "no touch cheers it")
        XCTAssertEqual(RulesDecision.colour(["happy"], mood: "sad", level: 3, slot: .doneShort), ["pleased"])
        XCTAssertEqual(RulesDecision.colour(["amused"], mood: "lonely", level: 3, slot: .doneShort), ["pleased"])
        XCTAssertEqual(RulesDecision.colour(["happy"], mood: "lonely", level: 1, slot: .stroke), ["affectionate"])
        XCTAssertEqual(RulesDecision.colour(["happy"], mood: "lonely", level: 1, slot: .idle), ["lonely"])
        XCTAssertEqual(RulesDecision.colour(["happy", "excited"], mood: "calm", level: 1, slot: .doneShort), ["happy", "excited"])
        // An upset never shows the other upset's face at a moment that
        // isn't yours (R2C-1: a failed turn while angry cried, sad).
        let other = ["cross": ["sad", "wounded"], "sad": ["annoyed", "grumpy", "angry"]]
        for slot in RulesDecision.Slot.allCases where !RulesDecision.touchesAndWords.contains(slot) {
            for (mood, faces) in other {
                for level in 1...3 {
                    let shown = RulesDecision.colour(all, mood: mood, level: level, slot: slot)
                    XCTAssertTrue(Set(shown).isDisjoint(with: faces), "\(mood) \(level), \(slot): \(shown)")
                }
            }
        }
        // Nor a milder cross face than the one it rests in.
        XCTAssertEqual(RulesDecision.colour(["grumpy", "annoyed", "sad"], mood: "cross", level: 3, slot: .failed), ["angry", "angry", "angry"])
        XCTAssertEqual(RulesDecision.colour(["annoyed", "angry"], mood: "cross", level: 2, slot: .pokes), ["grumpy", "angry"])
        XCTAssertEqual(RulesDecision.colour(["annoyed", "grumpy"], mood: "calm", level: 1, slot: .pokes), ["annoyed", "grumpy"])
        XCTAssertEqual(RulesDecision.colour(["wounded"], mood: "cross", level: 2, slot: .wordsRude), ["wounded"], "rude words may wound it")
    }

    /// Pins R2C-4: you back while Boop misses you is met lonely, however
    /// long you were away: after days too, never the excited hello of a
    /// content Boop (lonely.md: its faces lean lonely).
    func testABackWhileItMissesYouIsLonelyAfterDaysToo() async throws {
        let back = event(.presence, .end)
        for away: Int64 in [90 * 60_000, 2 * 24 * 3_600_000] {
            for (mood, level) in [("calm", 1), ("lonely", 1), ("lonely", 3)] {
                for seed in UInt64(1)...8 {
                    let f: Facts = ["away_ms": .int(away)]
                    let b = RulesDecision(seed: seed, facts: { _ in f }, mood: { _, _ in (mood, level) }, missesYou: { true },
                                       standing: { _ in Feelings.Standing() })
                    let a = try await answers(b, back, [question(MomentOutput.emotionKey, ["none"] + CharacterPack.active.faces.map(\.name))])
                    let face = a[MomentOutput.emotionKey]?.choice ?? "none"
                    XCTAssertTrue(["lonely", "forlorn"].contains(face), "away \(away / 60_000) min, \(mood) \(level), seed \(seed): \(face)")
                }
            }
        }
    }

    /// Pins R2C-6: a turn finishing just after a fix Boop reacted to echoes
    /// the fix's face, not whatever came between (a poke's annoyed face).
    func testAFinishAfterAFixEchoesTheFixsFace() async throws {
        let faces = ["none", "smug"] + CharacterPack.active.faces.map(\.name)
        let fix: Facts = ["topic": "tests", "result": "passed", "failed_before": 1]
        let facts: [Int: Facts] = [1: fix, 2: ["in_a_row": 1], 3: finish().merging(["reacted_to_fix": true]) { a, _ in a }]
        let b = RulesDecision(seed: 3, facts: { facts[$0] }, mood: { _, _ in ("proud", 1) }, standing: { _ in Feelings.Standing() })
        func face(_ e: Event) async throws -> String? {
            try await answers(b, e, [question(MomentOutput.emotionKey, faces)])[MomentOutput.emotionKey]?.choice
        }
        let fixed = try await face(event(.tool, .end, "PostToolUse", seq: 1))
        _ = try await face(event(.poke, seq: 2))
        let echoed = try await face(event(.turn, .end, "Stop", seq: 3))
        XCTAssertEqual(echoed, fixed)
    }

    /// Pokes or shakes that keep coming never get a softer face than the
    /// one before them, whatever the mood they began in.
    func testRoughHandsWearThin() async throws {
        let scale = ["annoyed", "grumpy", "angry"]
        for kind in [event(.poke), event(.gesture, nil, "shake")] {
            for seed in UInt64(1)...12 {
                // The mood climbs with them, as `Runtime.moodRules` has it.
                let moods: [Int: (String, Int)] = [1: ("calm", 1), 2: ("calm", 1), 3: ("cross", 2), 4: ("cross", 3), 5: ("cross", 3)]
                let b = RulesDecision(seed: seed, facts: { ["in_a_row": .int(Int64($0))] }, mood: { _, e in moods[e?.seq ?? 1] ?? ("calm", 1) },
                                   standing: { _ in Feelings.Standing() })
                var last = 0
                for n in 1...5 {
                    var e = kind
                    e.seq = n
                    let face = try await answers(b, e, [question(MomentOutput.emotionKey, ["none"] + CharacterPack.active.faces.map(\.name))])[MomentOutput.emotionKey]?.choice
                    guard n >= 2 else { continue }
                    let at = try XCTUnwrap(scale.firstIndex(of: face ?? ""), "\(kind.type.map(\.rawValue) ?? "") \(n), seed \(seed): \(face ?? "none")")
                    XCTAssertGreaterThanOrEqual(at, n >= 3 ? last : 0, "\(n), seed \(seed): \(face ?? "")")
                    last = n >= 3 ? at : 0
                }
            }
        }
    }

    /// Pins R3A-3: the echo is offered what the Moment offers (the pack's
    /// faces and the echo's meme, smug), never smug forced in; it answers
    /// a face, never "none", so the finish plays with its sign and XP.
    func testAFinishAfterAFixPlaysAFace() async throws {
        let fix: Facts = ["topic": "tests", "result": "passed", "failed_before": 1]
        let won = finish().merging(["reacted_to_fix": true]) { a, _ in a }
        XCTAssertEqual(RulesDecision.meme(read(event(.turn, .end, "Stop"), won), facts: won), "smug")
        let pack = ["none"] + CharacterPack.active.faces.map(\.name)
        let facts: [Int: Facts] = [1: fix, 2: ["in_a_row": 1], 3: won]
        let b = RulesDecision(seed: 3, facts: { facts[$0] }, mood: { _, _ in ("proud", 1) }, standing: { _ in Feelings.Standing() })
        func face(_ e: Event, _ offered: [String]) async throws -> String? {
            try await answers(b, e, [question(MomentOutput.emotionKey, offered)])[MomentOutput.emotionKey]?.choice
        }
        _ = try await face(event(.tool, .end, "PostToolUse", seq: 1), pack + ["smug"])
        _ = try await face(event(.poke, seq: 2), pack)
        let echo = try await face(event(.turn, .end, "Stop", seq: 3), pack + ["smug"])
        XCTAssertEqual(echo, "smug")
        // Its face not offered: pleased, not nothing.
        let b2 = RulesDecision(seed: 3, facts: { facts[$0] }, mood: { _, _ in ("proud", 1) }, standing: { _ in Feelings.Standing() })
        _ = try await answers(b2, event(.tool, .end, "PostToolUse", seq: 1), [question(MomentOutput.emotionKey, pack + ["smug"])])
        let echoed = try await answers(b2, event(.turn, .end, "Stop", seq: 3), [question(MomentOutput.emotionKey, pack)])
        XCTAssertNotEqual(echoed[MomentOutput.emotionKey]?.choice, "none")
    }

    func testItReadsFinishes() {
        let end = event(.turn, .end, "Stop")
        XCTAssertEqual(read(end, finish(length: "long")).slot, .doneLong)
        XCTAssertEqual(read(end, finish(length: "long")).cues, [.turnDone, .longDone])
        XCTAssertEqual(read(end, finish(length: "very long")).cues, [.turnDone, .longDone, .veryLongDone])
        XCTAssertEqual(read(end, finish().merging(["reacted_to_fix": true]) { a, _ in a }).cues, [.turnDone], "no new win, but done")
        // A big one has its own cheer even then, and a push it reacted to
        // echoes a smaller win, which still lifts the mood.
        let huge: Facts = ["length_ms": 1_200_000], push: Facts = ["reacted_to_push": true]
        XCTAssertEqual(read(end, finish(length: "very long").merging(["reacted_to_fix": true]) { $1 }.merging(huge) { $1 }).slot, .doneVeryLong)
        XCTAssertEqual(read(end, finish(length: "long").merging(push) { $1 }), RulesDecision.Read(slot: .echo, cues: [.turnDone, .longDone]))
        XCTAssertEqual(read(end, finish("failed")).cues, [.turnFailed])
        XCTAssertEqual(read(end, finish("failed", length: "very long")).cues, [.veryLongFailed])
        XCTAssertEqual(read(end, finish("failed", kind: "stuck")).cues, [.gaveUp], "its last check red, and it says it couldn't finish")
        XCTAssertEqual(read(end, finish(kind: "stuck")), RulesDecision.Read(slot: .chat), "words alone, which may be read wrong, move no mood")
        XCTAssertEqual(read(end, finish(kind: "question")).slot, .chat)
        XCTAssertEqual(read(event(.act, .end, "push", data: ["passed": true]), [:]), RulesDecision.Read(slot: .shipped))
        XCTAssertEqual(read(event(.act, .end, "push", data: ["passed": true]), ["failed_before": 1]).cues, [.checkFixed], "out at last, as a check fixed")
        XCTAssertEqual(read(event(.act, .end, "push", data: ["passed": false]), [:]).slot, .checkFailed)
    }

    func testARequestClearingCanCarryAnotherThreadsFinish() {
        let clear = event(.needsYou, .end)
        XCTAssertEqual(read(clear, ["quick": true]).slot, .quick)
        XCTAssertEqual(read(clear, ["outcome": "done"]).slot, .other)
        for work in [finish(), finish(length: "long"), finish("failed"), finish(kind: "question")] {
            var held = work
            held[TranscriptView.missedFact] = true
            let original = read(event(.turn, .end), work)
            XCTAssertEqual(read(clear, held).slot, original.slot)
            XCTAssertEqual(read(clear, held).cues, original.cues)
        }
    }

    func testItReadsChecksPokesAndComingBack() {
        let tool = event(.tool, .end, "PostToolUse")
        XCTAssertEqual(read(tool, ["topic": "tests", "result": "failed", "failed_before": 0]).slot, .checkFailed)
        XCTAssertEqual(read(tool, ["topic": "tests", "result": "failed", "failed_before": 2]).slot, .checkFailing)
        XCTAssertEqual(read(tool, ["topic": "tests", "result": "passed", "failed_before": 1]).cues, [.checkFixed])
        XCTAssertEqual(read(tool, ["topic": "tests", "result": "failed", "failed_before": 1, "elsewhere": true]).cues, [], "another agent's: the row says it")
        XCTAssertEqual(read(tool, ["topic": "tests", "result": "failed", "failed_before": 2, "elsewhere": true]).slot, .checkFailing, "its third takes the stage")
        XCTAssertEqual(read(tool, ["topic": "tests", "result": "passed", "failed_before": 2]).cues, [.checkFixed, .checkFixedAtLast])
        XCTAssertEqual(read(tool, ["topic": "tests", "result": "passed", "failed_before": 1, "elsewhere": true]).cues, [])
        let poke = event(.poke)
        for n: Int64 in [1, 2] { XCTAssertEqual(read(poke, ["in_a_row": .int(n)]).cues, [], "a habit: no mood") }
        XCTAssertEqual(read(poke, ["in_a_row": 3]).cues, [.threePokes])
        let shake = event(.gesture, nil, "shake")
        XCTAssertEqual([1, 2, 3].map { read(shake, ["in_a_row": .int($0)]).cues }, [[], [], [.threePokes]], "as pokes")
        let back = event(.presence, .end)
        XCTAssertEqual(read(back, ["away_ms": .int(3_600_000)]).cues, [.back])
        XCTAssertEqual(read(back, ["away_ms": .int(Int64(25 * 3_600_000))]).cues, [.back], "a day away is no reason to be lonely")
    }

    /// A signal: one slot, its labels and the derived facts the feelings
    /// go by, never its name; no cue, so the mood map never moves on one.
    func testItReadsASignal() throws {
        let start = try XCTUnwrap(Signal.Report("app", phase: .start, facts: ["category": "social"])).event(at: 0)
        let r = read(start, ["count_hour": 3, "in_a_row": 2, "category": "social"])
        XCTAssertEqual(r.slot, .signal)
        XCTAssertEqual(r.cues, [])
        XCTAssertEqual(r.signal, RulesDecision.SignalRead(Signal.Labels(.distraction, .you, .small), phase: .start, countHour: 3))
        let end = try XCTUnwrap(Signal.Report("on_call", phase: .end)).event(at: 0)
        XCTAssertEqual(read(end, ["lasted_ms": .int(70 * 60_000)]).signal?.lastedMs, 70 * 60_000)
        XCTAssertEqual(read(end).signal?.labels.weight, .medium)
    }

    /// Your words, by plain matching, and the reply each gets.
    func testItReadsYourWords() {
        func words(_ s: String) -> RulesDecision.Read { RulesDecision.Words.read(s) }
        XCTAssertEqual(words("sorry buddy").reply, "thanks")
        XCTAssertTrue(words("sorry buddy").cues.contains(.sorry))
        XCTAssertEqual(words("you're so stupid").reply, "ouch")
        XCTAssertTrue(words("you're so stupid").cues.contains(.rudeWords))
        XCTAssertEqual(words("i've been pretty sad").reply, "comfort")
        XCTAssertEqual(words("how is claude doing").reply, "status")
        XCTAssertEqual(words("how is it going").reply, "status", "spelled out, as TESTPASS L12 asks it")
        XCTAssertEqual(words("hey, how's it going?").reply, "hello", "a greeting first is a hello")
        XCTAssertEqual(words("hello how are you").reply, "hello")
        XCTAssertEqual(words("good night boop").reply, "bye")
        XCTAssertEqual(words("roll over").reply, "no")
        XCTAssertEqual(words("shh").reply, "hush")
        XCTAssertEqual(words("the weather is purple").reply, "huh")
        for w in ["it's ok, we'll fix it tomorrow", "don't worry about it", "nice one boop"] {
            XCTAssertEqual(words(w).reply, "thanks", w)
            XCTAssertTrue(words(w).cues.contains(.kindWords), w)
        }
        for w in ["my grandma is in hospital", "i got fired today"] { XCTAssertEqual(words(w).reply, "comfort", w) }
        for w in ["what's your name?", "who are you", "I'm back!"] { XCTAssertEqual(words(w).reply, "hello", w) }
        for w in ["nice", "I missed you", "give me a hug"] {
            XCTAssertEqual(words(w).reply, "thanks", w)
            XCTAssertTrue(words(w).cues.contains(.kindWords), w)
        }
        // Your news is no kind word to Boop: it makes nothing up.
        for w in ["I got the job!", "yay", "it works now!", "wish me luck", "merry christmas"] {
            XCTAssertEqual(words(w).reply, "thanks", w)
            XCTAssertEqual(words(w).cues, [.goodNews], w)
        }
        for w in ["brb", "I'll be right back", "going to lunch"] { XCTAssertEqual(words(w).reply, "bye", w) }
        for w in ["let's go", "wait", "did you miss me?", "wake up"] { XCTAssertEqual(words(w).reply, "yes", w) }
        XCTAssertEqual(words("how old are you?").reply, "hehe", "an answer of its own")
        for w in ["never mind", "be nice", "i missed the bus", "it's nice outside"] { XCTAssertEqual(words(w).reply, "huh", w) }
        for w in ["did it work?", "what happened?"] { XCTAssertEqual(words(w).reply, "status", w) }
        // Hard words for a thing aren't for Boop.
        for w in ["this bug is so annoying", "stupid test", "this sucks", "fuck", "ugh"] { XCTAssertEqual(words(w).reply, "comfort", w) }
        for w in ["you suck", "useless", "Boop, you're so annoying", "fuck you, you stupid blob"] { XCTAssertEqual(words(w).reply, "ouch", w) }
        for w in ["stop", "Stop it!", "please stop"] { XCTAssertEqual(words(w).reply, "hush", w) }
        XCTAssertNotEqual(words("stop the tests").reply, "hush")
        for w in ["what does it want?", "what does claude need", "who needs me?"] { XCTAssertEqual(words(w).reply, "status", w) }
        XCTAssertEqual(words("are you mad at me?").moodAsked, ["cross"])
        XCTAssertEqual(words("why are you sad").moodAsked, ["sad", "lonely"])
        for w in ["you're not sad, i'm sad", "are you done with the sad tests i wrote for claude", "are you there?", "i am so mad"] {
            XCTAssertNil(words(w).moodAsked, w)
        }
    }

    /// Words it doesn't know may be bad news: it looks curious or calm, never happy.
    func testAHuhNeverBeams() async throws {
        let said = event(.said, data: ["words": "the weather is purple"])
        for mood in ["calm", "happy", "proud"] {
            let brain = brain(mood: mood, facts: ["words": "the weather is purple"])
            for _ in 0..<6 {
                let a = try await answers(brain, said, [question(MomentOutput.emotionKey, ["none", "curious", "calm", "happy", "pleased"])])
                XCTAssertTrue(["curious", "calm"].contains(a[MomentOutput.emotionKey]?.choice ?? ""), mood)
            }
        }
    }

    /// Asked about its mood, it says how it is: "are you mad at me?" is no
    /// from a calm Boop and yes from a cross one.
    func testAskedAboutItsMoodItTellsTheTruth() async throws {
        let said = event(.said, data: ["words": "are you mad at me?"])
        for (mood, reply) in [("calm", "no"), ("happy", "no"), ("sad", "no"), ("cross", "yes")] {
            let a = try await answers(brain(mood: mood, facts: ["words": "are you mad at me?"]), said, [question(MomentOutput.replyKey, ["yes", "no", "huh"])])
            XCTAssertEqual(a[MomentOutput.replyKey]?.choice, reply, mood)
        }
    }

    func brain(mood: String = "calm", level: Int = 1, facts: Facts) -> RulesDecision {
        RulesDecision(seed: 7, facts: { _ in facts }, mood: { _, _ in (mood, level) })
    }

    func answers(_ b: RulesDecision, _ e: Event, _ questions: [Question]) async throws -> Answers {
        try await b.reading(now: e, log: Log().view(now: 0)).answer(state: "", questions: questions, deadline: .seconds(1))
    }

    func question(_ key: String, _ names: [String]) -> Question {
        Question(key: key, text: "?", about: "the NOW section", judgeBy: "x", options: names.map { Option($0, $0) })
    }

    var faces: [String] { ["none"] + CharacterPack.active.faces.map(\.name) }

    /// A failed turn never gets a proud or happy face, in any mood.
    func testAFailedTurnIsNeverProud() async throws {
        for mood in ["calm", "happy", "focused", "proud", "cross", "sad"] {
            for _ in 0..<5 {
                let b = brain(mood: mood, facts: finish("failed", length: "long"))
                let a = try await answers(b, event(.turn, .end, "Stop"), [question(MomentOutput.emotionKey, faces)])
                let face = try XCTUnwrap(a[MomentOutput.emotionKey]?.choice)
                XCTAssertFalse(["proud", "happy", "excited", "pleased"].contains(face), "\(mood): \(face)")
            }
        }
    }

    /// The mood question: a move the map names when it's offered, else stay.
    func testTheMoodFollowsTheMap() async throws {
        let moods = ["calm", "happy", "focused", "proud", "cross", "sad"]
        let a = try await answers(brain(mood: "calm", facts: finish(length: "long")), event(.turn, .end, "Stop"), [question("mood", moods)])
        XCTAssertEqual(a["mood"]?.choice, "happy", "calm: a long turn's hard work done, happy")
        let b = try await answers(brain(mood: "calm", facts: finish()), event(.turn, .end, "Stop"), [question("mood", moods)])
        XCTAssertEqual(b["mood"]?.choice, "calm", "a plain finish: stay")
        let c = try await answers(brain(mood: "calm", facts: ["away_ms": .int(Int64(25 * 3_600_000))]), event(.presence, .end),
                                  [question("mood", moods)])
        XCTAssertEqual(c["mood"]?.choice, "happy", "lonely not offered: the next move, you back, happy")
    }

    /// Never the same face twice running for a slot while another fits.
    func testFacesDontRepeat() async throws {
        let b = brain(facts: finish(length: "short"))
        var last: String?
        for _ in 0..<12 {
            let a = try await answers(b, event(.turn, .end, "Stop"), [question(MomentOutput.emotionKey, faces)])
            let face = a[MomentOutput.emotionKey]?.choice
            XCTAssertNotEqual(face, last)
            last = face
        }
    }

    /// Every answer is one of its question's options, at 1.
    func testAnswersAreOptions() async throws {
        let qs = [question(MomentOutput.emotionKey, ["none", "calm"]), question(MomentOutput.replyKey, ["huh", "yes"]),
                  question("mood", ["calm", "happy"]), question(Signs.questionKey, ["none", "yay!"]), question("other", ["a", "b"])]
        let a = try await answers(brain(facts: finish(length: "long")), event(.turn, .end, "Stop"), qs)
        for q in qs {
            let pick = try XCTUnwrap(a[q.key])
            XCTAssertTrue(q.options.map(\.name).contains(pick.choice), q.key)
            XCTAssertEqual(pick.p, 1)
        }
    }

    /// A reply's sign is one of the lines for the reply it makes; a status
    /// reply holds up the agents' facts.
    func testAReplysSignFitsTheReply() async throws {
        let sign = Question(key: Signs.questionKey, text: "?", about: "x", judgeBy: "x",
                            options: [Option("facts", "With a status reply."), Option("hi!", "With a hello reply."),
                                      Option("nope", "With a no reply.")])
        let said = event(.said, data: ["words": "hello there"])
        let a = try await answers(brain(facts: ["words": "hello there"]), said, [sign])
        XCTAssertEqual(a[Signs.questionKey]?.choice, "hi!")
        let s = try await answers(brain(facts: ["words": "is claude done"]), event(.said, data: ["words": "is claude done"]), [sign])
        XCTAssertEqual(s[Signs.questionKey]?.choice, "facts")
    }

    /// The owner's rule, owned whole: "we don't get into states where the
    /// mood is sad or something, but the character yells out happy
    /// things." Every kind of moment the rules know, in every low mood and
    /// level, over many seeds: the face the brain shows and what Voice says
    /// in it, both as the Moment picks them. No cheering take, no happy
    /// face; pleased or proud only at a win; lonely's fond face only at your
    /// touch or words. A moment that makes up (the mood it leaves isn't low)
    /// is the one exception. The reverse spot check: a good mood at a win
    /// never sulks.
    func testALowMoodNeverCheersAtAnyMoment() async throws {
        let cheers: Set = ["Ta-da", "Hooray", "Victory", "Nailed it", "Yay", "Love you too", "Haha", "Lol", "You're funny", "Happy circuits",
                           "On a roll!", "Cheers", "Success", "We did it", "Woohoo", "Look at us go!", "Quick! Thanks", "Thanks for the hand!"]
        let tool = event(.tool, .end, "PostToolUse"), end = event(.turn, .end, "Stop")
        func said(_ w: String) -> (String, Event, Facts) { ("you said \"\(w)\"", event(.said, data: ["words": .string(w)]), ["words": .string(w)]) }
        func gesture(_ k: String) -> (String, Event, Facts) { ("a \(k)", event(.gesture, nil, k), [:]) }
        let moments: [(String, Event, Facts)] = [
            ("a very short win", end, finish(length: "very short")), ("a routine win", end, finish()),
            ("a long win", end, finish(length: "long")), ("a very long win", end, finish(length: "very long")),
            ("a fix", tool, ["topic": "tests", "result": "passed", "failed_before": 1]),
            ("a failed check", tool, ["topic": "tests", "result": "failed", "failed_before": 0]),
            ("a failed turn", end, finish("failed")), ("the agent giving up", end, finish("failed", kind: "stuck")),
            ("a poke", event(.poke), ["in_a_row": 1]), ("two pokes", event(.poke), ["in_a_row": 2]), ("four pokes", event(.poke), ["in_a_row": 4]),
            gesture("stroke"), gesture("hold"), gesture("shake"), gesture("pickup"),
            said("thank you"), said("I love you"), said("haha you're silly"), said("hello boop"), said("bye bye"),
            said("what's the capital of France?"), said("glorp fizzle"), said("shh"), said("you rock, great job"), said("sorry, I didn't mean it"),
            ("you back", event(.presence, .end), ["away_ms": .int(3_600_000)]),
            ("you back after days", event(.presence, .end), ["away_ms": .int(Int64(30 * 3_600_000))]),
            ("a quick answer", event(.needsYou, .end), ["quick": true]), ("a check-in", event(.checkIn), [:]),
        ]
        let allFaces = ["none"] + CharacterPack.active.faces.map(\.name)
        // Every line the voice might say there: what's true at the moment
        // and in what you said, in the face and the mood.
        func says(_ e: Event, _ f: Facts, face: String, mood: String) -> [Recording] {
            let react = MomentOutput(queue: { _, _ in }, blocked: { nil }, signs: RuntimeTests.steering.signs, swears: { false }, line: { _ in Line("", facts: f) },
                                     moodID: { _ in mood })
            let read = RulesDecision.read(e, facts: f), log = Transcript.log().view(now: e.at)
            let room = read.reply.map { react.room(reply: $0, tags: RulesDecision.Words.reading(f["words"]?.string ?? "").tags.sorted(), night: false) }
                ?? react.room(e, react.reading(e, now: e, ruled: nil), log: log)
            guard let room else { return [] }
            return RecordingSearch.fitting(Wish(purpose: .report, length: .long, facts: room.facts, subject: room.subject, face: face, mood: mood), in: .active)
                .map(\.take)
        }
        for (name, e, f) in moments {
            for (mood, levels) in [("cross", 1...3), ("sad", 1...3), ("lonely", 1...3)] {
                for level in levels {
                    let read = RulesDecision.read(e, facts: f)
                    let after = MoodRules.moves(from: mood, cues: read.cues, level: level).first { $0 != MoodOutput.missing } ?? mood
                    guard Fit.low(after) else { continue }  // the making up
                    for seed in UInt64(1)...12 {
                        let b = RulesDecision(seed: seed, facts: { _ in f }, mood: { _, _ in (mood, level) }, standing: { _ in Feelings.Standing() })
                        let a = try await answers(b, e, [question(MomentOutput.emotionKey, allFaces)])
                        guard let face = a[MomentOutput.emotionKey]?.choice, face != "none" else { continue }
                        let win = RulesDecision.wins.contains(read.slot)
                        let fond = after == "lonely" && face == "affectionate" && RulesDecision.touchesAndWords.contains(read.slot)
                        let grudging = win && (["pleased", "proud"].contains(face) || (face == "smug" && after == "cross"))
                        XCTAssertTrue(!Fit.bright.contains(face) || grudging || fond, "\(name), \(after) \(level), seed \(seed): face \(face)")
                        for t in says(e, f, face: face, mood: after) {
                            XCTAssertFalse(cheers.contains(t.text) || Fit.bright.contains(t.moods[0]),
                                           "\(name), \(after) \(level), seed \(seed): face \(face), take \(t.id) \"\(t.text)\"")
                        }
                    }
                }
            }
        }
        // The reverse: a good mood at a win never sulks.
        for mood in ["happy", "calm", "proud"] {
            for seed in UInt64(1)...12 {
                let b = RulesDecision(seed: seed, facts: { _ in self.finish(length: "long") }, mood: { _, _ in (mood, 1) }, standing: { _ in Feelings.Standing() })
                let a = try await answers(b, end, [question(MomentOutput.emotionKey, allFaces)])
                let face = a[MomentOutput.emotionKey]?.choice ?? "none"
                XCTAssertFalse(Fit.lowFaces.contains(face), "a long win, \(mood), seed \(seed): face \(face)")
                let takes = says(end, finish(length: "long"), face: face, mood: mood)
                XCTAssertFalse(takes.isEmpty, "a long win, \(mood), seed \(seed): nothing to say in \(face)")
                for t in takes { XCTAssertFalse(Fit.lowFaces.contains(t.moods[0]), "a long win, \(mood): a sulking take \(t.id)") }
            }
        }
        // In a soul that doesn't swear, no moment in any mood swears, even
        // where the failures piled up (R2C-9): no explicit take, no swear
        // sign, in whatever face the brain picked (silent_scream too).
        let thread: Facts = ["thread": "t1", "checks_failed": 3]
        let piled: [(String, Event, Facts)] = moments + [
            ("the 3rd failed check", tool, ["topic": "tests", "result": "failed", "failed_before": 2, "thread": "t1"]),
            ("a failed turn after failed checks", end, finish("failed").merging(thread) { a, _ in a }),
            ("giving up after failed checks", end, finish("failed", kind: "stuck").merging(thread) { a, _ in a }),
        ]
        let swearWord = try NSRegularExpression(pattern: #"\b(shit|fuck|damn|dammit|crap)"#, options: .caseInsensitive)
        func swears(_ text: String) -> Bool { swearWord.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil }
        for (name, e, f) in piled {
            for (mood, level) in [("calm", 1), ("happy", 1), ("cross", 3), ("sad", 3), ("lonely", 3)] {
                let read = RulesDecision.read(e, facts: f)
                let play = Skits.play(slot: read.slot, facts: f, swears: false, in: CharacterPack.active.skits)
                XCTAssertNotEqual(play?.swears, true, "\(name): the skit swears in a soul that doesn't")
                for seed in UInt64(1)...6 {
                    let b = RulesDecision(seed: seed, facts: { _ in f }, mood: { _, _ in (mood, level) }, standing: { _ in Feelings.Standing() })
                    let a = try await answers(b, e, [question(MomentOutput.emotionKey, allFaces)])
                    let face = a[MomentOutput.emotionKey]?.choice ?? "none"
                    for t in says(e, f, face: face, mood: mood) {
                        XCTAssertFalse(t.id.hasPrefix("explicit.") || t.kind == .swear || swears(t.text),
                                       "\(name), \(mood) \(level), seed \(seed): face \(face), take \(t.id)")
                    }
                    if let moment = Asides.moment(skit: play, slot: read.slot) {
                        for sign in Asides.pool(RuntimeTests.steering.signs, moment: moment, slot: read.slot, facts: f, mood: mood,
                                                swears: play?.swears ?? false, quiet: false) {
                            XCTAssertFalse(swears(sign.text),
                                           "\(name), \(mood) \(level): sign \"\(sign.text)\"")
                        }
                    }
                }
            }
        }
    }

    /// Every face the first poke can get in a good mood is a friendly one.
    func testTheFirstPokeIsFriendly() {
        let faces = Set((RulesDecision.faces[.poke] ?? []) + (RulesDecision.variations[.poke] ?? []))
        XCTAssertEqual(faces, ["mischievous", "curious", "surprised", "amused", "pleased"])
    }

    /// A wish for luck and good news get a cheer, on the sign and aloud,
    /// and praise still gets a thank-you.
    func testLuckAndNewsGetACheer() throws {
        func tags(_ said: String) -> Set<String> { RulesDecision.Words.reading(said).tags }
        XCTAssertEqual(tags("wish me luck!"), ["luck"])
        for said in ["we shipped it!", "I got the job", "good news, I passed"] { XCTAssertTrue(tags(said).contains("news"), said) }
        for said in ["good job", "thank you", "you're cute", "is it shipped?", "hello"] { XCTAssertTrue(tags(said).isDisjoint(with: ["luck", "news"]), said) }
        let lines = try Steering(directory: CharacterPack.active.directory.appendingPathComponent("steering")).replies
        XCTAssertEqual(Set(Signs.replies(lines, "thanks", calendar: ["luck"])), ["good luck!", "go go go!", "you got this!"])
        XCTAssertEqual(Set(Signs.replies(lines, "thanks", calendar: ["news"])), ["yay!!", "woohoo!", "go you!"])
        XCTAssertFalse(Signs.replies(lines, "thanks", calendar: []).contains("good luck!"))
        XCTAssertTrue(RulesDecision.Words.reading("happy halloween!").tags.contains("holiday"))
        XCTAssertEqual(Set(Signs.replies(lines, "thanks", calendar: ["holiday", "halloween"])), ["to u too!", "u too!!"], "the day's greeting, back")
        let react = MomentOutput(queue: { _, _ in }, blocked: { nil })
        var rng = SplitMix64(seed: 5)
        for tag in ["luck", "news", "holiday"] {
            let room = react.room(reply: "thanks", tags: [tag], night: false)
            for face in ["affectionate", "happy", "pleased"] {
                let wish = Wish(purpose: try XCTUnwrap(room.purpose), length: .short, facts: room.facts, face: face)
                let found = try XCTUnwrap(RecordingSearch.find(wish, rng: &rng), "\(tag) \(face)")
                XCTAssertTrue(found.asWished, "\(tag) \(face): \(found.take.text)")
                XCTAssertTrue(["Yay", "Woo", "Nice", "Nice one", "Good stuff"].contains(found.take.text), found.take.text)
            }
        }
    }

    /// A poke never gets "Aua!", and a lonely Boop never the cheeriest hellos.
    func testAPokeSaysOwAndALonelyHelloIsSoft() {
        func texts(_ facts: Set<Fact>, face: String, mood: String?) -> [String] {
            RecordingSearch.fitting(Wish(purpose: .greet, length: .long, facts: facts, face: face, mood: mood), in: .active).map(\.take.text)
        }
        for face in ["surprised", "annoyed", "grumpy", "wounded"] {
            XCTAssertFalse(texts([.poked], face: face, mood: nil).isEmpty, face)
            XCTAssertFalse(texts([.poked], face: face, mood: nil).contains("Aua!"), face)
        }
        let lonely = texts([.youBack, .awayDays], face: "lonely", mood: "lonely"), happy = texts([.youBack, .awayDays], face: "excited", mood: "happy")
        XCTAssertFalse(lonely.isEmpty, "a softer one is there")
        for id in ["mix.back.en052", "mix.back.en108", "mix.back.en110"] {
            let text = Voice.recordings(.sentence, meaning: id, in: .active)[0].text
            XCTAssertFalse(lonely.contains(text), text)
            XCTAssertTrue(happy.contains(text), text)
        }
    }

    /// "Shh" leaves the mood alone, and its reply's face says so: calm, or
    /// a low mood's own face, never curious or happy.
    func testAHushIsMetCalmly() async throws {
        let shh = event(.said, data: ["words": "shh, be quiet for a bit"])
        for mood in ["calm", "sad"] {
            let b = brain(mood: mood, facts: ["words": "shh, be quiet for a bit"])
            for _ in 0..<4 {
                let a = try await answers(b, shh, [question(MomentOutput.emotionKey, faces)])
                XCTAssertEqual(a[MomentOutput.emotionKey]?.choice, mood)
            }
        }
    }

    /// The idle beat is asked about and held up, but in the moods the pack's
    /// manners say nothing in.
    func testTheIdleBeatWaitsOutCrossAndSad() async throws {
        let checkIn = event(.checkIn, nil, "check_in"), log = Transcript.log().view(now: 0)
        func held(_ mood: String, _ manners: Manners) async throws -> String? {
            let react = MomentOutput(queue: { _, _ in }, blocked: { nil }, manners: manners,
                                     idleBeat: { _, _, _ in [IdleBeat.Candidate(.musing, signs: ["quiet day..."])] }, moodID: { _ in mood })
            guard let q = react.questions(now: checkIn, log: log).first(where: { $0.key == Signs.questionKey }) else { return nil }
            return try await answers(brain(mood: mood, facts: [:]), checkIn, [q])[Signs.questionKey]?.choice
        }
        let own = MomentRule.own
        for mood in ["calm", "lonely"] { let sign = try await held(mood, own); XCTAssertEqual(sign, "quiet day...", mood) }
        for mood in ["cross", "sad"] { let sign = try await held(mood, own); XCTAssertNil(sign, mood) }
        let other = try await held("cross", Manners(TaggedLine.parse("- [idle calm] nothing\n- [idle] show")))
        XCTAssertEqual(other, "quiet day...", "another file, another Boop")
    }

    /// The meme faces, each at its one rare moment (`RulesDecision.meme`), and
    /// none at the moments beside them: the 1st failed check, the 4th, a
    /// plain finish, a failed turn after one failed check.
    func testTheMemeFacesHaveTheirMoments() {
        func meme(_ e: Event, _ f: Facts, mood: String? = nil) -> String? { RulesDecision.meme(read(e, f), facts: f, mood: mood) }
        let tool = event(.tool, .end, "PostToolUse"), end = event(.turn, .end, "Stop")
        func check(_ result: String, before: Int64) -> Facts { ["topic": "tests", "result": .string(result), "failed_before": .int(before)] }
        func after(_ f: Facts, checks: Int64) -> Facts { f.merging(["checks_failed": .int(checks)]) { _, new in new } }
        XCTAssertNil(meme(tool, check("failed", before: 0)))
        XCTAssertEqual(meme(tool, check("failed", before: 1)), "deadpan", "the 2nd failed check in a row")
        XCTAssertEqual(meme(tool, check("failed", before: 2)), "silent_scream", "the 3rd, as the upset skit swears")
        XCTAssertNil(meme(tool, check("failed", before: 3)))
        XCTAssertEqual(meme(tool, ["tool": "shell", "result": "failed", "failing": 3]), "side_eye", "calls failing in a row")
        XCTAssertEqual(read(tool, ["tool": "shell", "result": "failed", "failing": 3]).slot, .failing)
        XCTAssertEqual(meme(tool, check("ok", before: 2)), "smug", "a check passing after it failed")
        XCTAssertEqual(meme(end, after(finish(length: "long"), checks: 1)), "smug", "a hard-won win")
        XCTAssertNil(meme(end, finish(length: "long")))
        XCTAssertNil(meme(end, after(finish("failed"), checks: 1)))
        XCTAssertEqual(meme(end, after(finish("failed"), checks: 2)), "silent_scream", "failures piled up")
        XCTAssertEqual(meme(end, finish("failed", length: "very long")), "faint")
        XCTAssertEqual(meme(end, after(finish("failed", length: "very long"), checks: 3)), "faint", "a very long turn faints first")
        XCTAssertEqual(meme(end, finish("failed", kind: "stuck")), "faint", "the agent gave up")
        XCTAssertNil(meme(tool, check("ok", before: 1), mood: "sad"), "sad is never smug")
        XCTAssertEqual(meme(tool, check("ok", before: 1), mood: "cross"), "smug", "cross may be: it knew it")
        XCTAssertEqual(Set(CharacterPack.active.boardFaces.map(\.id)).subtracting(["squint"]),
                       ["deadpan", "side_eye", "smug", "silent_scream", "faint"], "every meme face but squint has a moment")
    }

    /// The rules show the meme face where it's offered, never twice
    /// running; offered nothing past the 18, they keep to the slot's faces.
    func testTheRulesShowAMemeFace() async throws {
        let tool = event(.tool, .end, "PostToolUse")
        let second: Facts = ["topic": "tests", "result": "failed", "failed_before": 1]
        let b = brain(facts: second)
        let offered = question(MomentOutput.emotionKey, faces + ["deadpan"])
        let first = try await answers(b, tool, [offered])
        XCTAssertEqual(first[MomentOutput.emotionKey]?.choice, "deadpan")
        let again = try await answers(b, tool, [offered])
        XCTAssertNotEqual(again[MomentOutput.emotionKey]?.choice, "deadpan", "not twice running")
        let plain = try await answers(brain(facts: second), tool, [question(MomentOutput.emotionKey, faces)])
        XCTAssertTrue(["determined", "grumpy"].contains(plain[MomentOutput.emotionKey]?.choice ?? ""), "\(String(describing: plain[MomentOutput.emotionKey]))")
    }

    /// Through the pipeline, with the rules brain: the emotion question
    /// offers a meme face at its moment alone, and the Moment shows it, as
    /// the board draws it. A failed check, then a 2nd (deadpan), a 3rd
    /// (the upset skit, a silent scream), the fix (smug) and the turn done
    /// after it, the fix's echo.
    func testAMemeFaceReachesTheMoment() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("memes-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("memes.json")
        try Data(#"""
            {"name": "memes", "case": "the meme faces", "why": "each at its moment",
             "steps": [{"event": "turn started", "at": "0s", "workspace": "memes"},
              {"event": "command", "at": "1m", "topic": "tests", "failed": true},
              {"event": "command", "at": "2m", "topic": "tests", "failed": true},
              {"event": "command", "at": "3m", "topic": "tests", "failed": true, "expect": {"said": "some"}},
              {"event": "command", "at": "4m", "topic": "tests", "failed": false}]}
            """#.utf8).write(to: file)
        let records = try await SkitTests.records(try Scenario(file: file), swears: true, steering: RuntimeTests.steering)
        let faces = records.map { $0.components(separatedBy: " | ")[1] }.map { m in
            ["deadpan", "silent scream", "smug"].first { m.contains("a \($0) moment") || m.contains("an \($0) moment") } ?? "-"
        }
        XCTAssertEqual(faces, ["-", "deadpan", "silent scream", "smug"], records.joined(separator: "\n"))
        XCTAssertFalse(records[2].components(separatedBy: " | ")[3].isEmpty, "the upset skit still speaks: \(records[2])")
    }
}

extension Fit {
    /// The faces of a low mood: what a long win never shows.
    static let lowFaces: Set<String> = ["sad", "wounded", "lonely", "forlorn", "faint", "annoyed", "grumpy", "angry", "silent_scream"]
}
