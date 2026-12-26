import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

/// What code decides of a Moment, and the brain is never asked (`MomentRule`):
/// its move, its size, and the whole Moment at a working check-in and a
/// boop from the world. Your lock's wave is in `LockTests`.
final class MomentRuleTests: XCTestCase {
    typealias Facts = [String: JSONValue]
    let min: Int64 = 60_000

    func event(_ type: Event.Kind, _ phase: Event.Phase? = nil, _ specific: String = "", data: Facts = [:]) -> Event {
        Event(at: 0, source: .claude, type: type, phase: phase, specificType: specific, data: data)
    }

    /// A finish's facts, as its line gives them.
    func finish(_ outcome: String = "done", minutes: Double = 0.5, tools: Int64 = 3, checksFailed: Int64 = 0, wins: Int64 = 1,
                kind: String? = nil, asks: Bool = false, afterFix: Bool = false, afterPush: Bool = false, lines: Int64 = 0, mode: TurnMode = .work) -> Facts {
        var f: Facts = ["outcome": .string(outcome), "mode": .string(mode.rawValue), "length_ms": .int(Int64(minutes * 60_000)),
                        "tools": .int(tools), "checks_failed": .int(checksFailed), "wins_in_a_row": .int(wins),
                        "reacted_to_fix": .bool(afterFix), "reacted_to_push": .bool(afterPush), "lines_added": .int(lines)]
        if kind != nil || asks { f["message"] = .object((kind.map { ["kind": .string($0)] } ?? [:]).merging(asks ? ["asks": true] : [:]) { a, _ in a }) }
        return f
    }

    /// Pins the move's table: a finish by how its turn ended, what its
    /// last message says and its mode; the wake-up after an hour away (`longAwayMs`);
    /// the notice when your prompt says the buddy's name; else none.
    func testTheMoveFollowsTheEvent() {
        let end = event(.turn, .end, "Stop")
        func move(_ facts: Facts) -> String? { MomentRule.move(end, facts: facts) }
        XCTAssertEqual(move(finish()), "success")
        XCTAssertEqual(move(finish("failed")), "failure")
        XCTAssertNil(move(finish("stopped")), "a stopped turn is just the face")
        XCTAssertEqual(move(finish(kind: "done")), "success")
        XCTAssertEqual(move(finish(kind: "stuck")), "tilt", "done, but it says it couldn't finish: a guess, so no failure")
        XCTAssertEqual(move(finish(kind: "answer")), "relieved nod", "a turn that made nothing only answers")
        XCTAssertEqual(move(finish(kind: "other")), "success")
        // A question back plays no finish, only a tilt of the head at you,
        // in either mode, and names no thread: no pill after work.
        XCTAssertEqual(move(finish(kind: "question")), "tilt")
        XCTAssertEqual(move(finish(kind: "question", mode: .chat)), "tilt")
        XCTAssertEqual(move(finish(minutes: 9, kind: "question")), "tilt", "however long it ran")
        XCTAssertFalse(MomentRule.namesTurn(finish(kind: "question")), "no pill after work")
        XCTAssertEqual(move(finish(minutes: 9, kind: "partly")), "tilt", "part of it isn't working: no win yet, look at it")
        XCTAssertEqual(move(finish("failed", kind: "partly")), "tilt", "nor a failure, though its last check is red")
        XCTAssertEqual(move(finish("failed", kind: "done")), "tilt", "it says done, its last check says no: red before, or left so")
        XCTAssertEqual(move(finish("failed", kind: "other")), "failure", "it claims nothing of the red check")
        XCTAssertEqual(move(finish("failed", asks: true)), "tilt", "a turn that asks is a question first")
        XCTAssertEqual(move(finish("failed", kind: "stuck")), "failure")
        // What the turn did beats what it says: with its checks passing, a
        // footnote takes no win away, only its size. A push proves only the push.
        let passed = finish(minutes: 20, kind: "partly").merging(["topics": ["tests": "passing"]]) { $1 }
        XCTAssertEqual(move(passed), "success")
        XCTAssertEqual(MomentRule.size(end, facts: passed, mood: "calm"), MomentRule.small, "no gold with a part missing")
        XCTAssertEqual(move(finish(minutes: 20, kind: "partly").merging([TranscriptView.pushOutFact: true]) { $1 }), "tilt")
        // What a turn that only looked tells is an answer: a small nod. One
        // that says what it did, or that it's done, is work.
        let looked = finish(minutes: 9).merging(["message": ["length": "words"]]) { $1 }
        XCTAssertEqual(move(looked), "relieved nod")
        XCTAssertEqual(MomentRule.size(end, facts: looked, mood: "calm"), MomentRule.small)
        for kind in ["done", "other"] { XCTAssertEqual(move(finish(minutes: 9, kind: kind)), "success", kind) }
        XCTAssertEqual(move(looked.merging([TranscriptView.pushOutFact: true]) { $1 }), "success", "it pushed")
        XCTAssertEqual(move(finish(kind: "partly").merging(["topics": ["tests": "failing", "build": "passing"]]) { $1 }), "tilt", "the tests are still red")
        XCTAssertEqual(MomentRule.size(end, facts: finish(minutes: 20).merging(["topics": ["tests": "failing"]]) { $1 }, mood: "calm"), MomentRule.small, "red, changed and never run again: no gold")
        XCTAssertEqual(move(finish().merging([TranscriptView.pushFailedFact: true]) { $1 }), "tilt", "its push never went out")
        XCTAssertEqual(move(finish(minutes: 9, kind: "question", lines: 40)), "tilt", "only a question, whatever it edited: it isn't finished")
        // Work that tells what it made and then asks is still its win; the
        // needs-you's soft tap brings the question.
        XCTAssertEqual(move(finish(minutes: 9, asks: true, lines: 40)), "success")
        XCTAssertEqual(move(finish(minutes: 9, asks: true)), "tilt", "it made nothing")
        XCTAssertTrue(MomentRule.namesTurn(finish(minutes: 9, asks: true, lines: 40)))
        XCTAssertTrue(MomentRule.namesTurn(finish("stopped")), "a stopped work turn's face still does")
        // A chat turn done: a nod, however it ends its message, sized by
        // how long it ran; failed, a wince; neither names its
        // thread.
        for kind in [nil, "answer", "done", "other"] {
            XCTAssertEqual(move(finish(minutes: 0.1, kind: kind, mode: .chat)), "nod", kind ?? "no reading")
        }
        XCTAssertEqual(move(finish("failed", mode: .chat)), "wince")
        for chat in [finish(mode: .chat), finish("failed", mode: .chat), finish("stopped", mode: .chat)] {
            XCTAssertFalse(MomentRule.namesTurn(chat), "\(chat)")
        }
        // A line from before chat says no mode: it's work, as it was.
        var old = finish()
        old["mode"] = nil
        XCTAssertEqual(move(old), "success")
        XCTAssertTrue(MomentRule.namesTurn(old))
        XCTAssertEqual(MomentRule.move(event(.lastMessage, nil, "reading"), facts: finish("failed")), "failure", "a finish's reading is the finish")

        XCTAssertEqual(MomentRule.longAwayMs, 60 * min)
        let back = event(.presence, .end, "unlocked")
        XCTAssertEqual(MomentRule.move(back, facts: ["away_ms": .int(60 * min)]), "wake up")
        XCTAssertNil(MomentRule.move(back, facts: ["away_ms": .int(60 * min - 1)]))
        XCTAssertNil(MomentRule.move(event(.presence, .start, "locked"), facts: ["away_ms": .int(90 * min)]))

        let named = event(.prompt, nil, "reading", data: PromptReading(length: .sentence, named: ["Boop"], kind: .feature, tone: nil, phrases: []).facts)
        let plain = event(.prompt, nil, "reading", data: PromptReading(length: .sentence, named: [], kind: .feature, tone: nil, phrases: []).facts)
        XCTAssertEqual(MomentRule.move(named, facts: [:]), "notice")
        XCTAssertNil(MomentRule.move(plain, facts: [:]))
        for e in [event(.poke), event(.said), event(.checkIn, nil, "check_in"), event(.gesture, nil, "stroke"), event(.tool, .end)] {
            XCTAssertNil(MomentRule.move(e, facts: ["result": "failed"]), e.kind)
        }
        XCTAssertEqual(Set(MomentOutput.moves), ["success", "failure", "wake up", "notice", "nod", "fuller nod", "relieved nod", "tilt", "wince"],
                       "every move the rule can pick")
    }

    /// Pins a chat turn's nod by how long the turn ran: one small nod under
    /// 10 s, a fuller one to 30 s, then a relieved one; each a clip of the
    /// pack's over the face, sent as the Moment's reply, as the tilt and the
    /// wince are, and only they.
    func testAChatTurnNodsByItsLength() {
        let end = event(.turn, .end, "Stop")
        func nod(_ seconds: Double) -> String? { MomentRule.move(end, facts: finish(minutes: seconds / 60, mode: .chat)) }
        XCTAssertEqual([MomentRule.fullNodMs, MomentRule.relievedNodMs], [10_000, 30_000])
        XCTAssertEqual([0, 9.9, 10, 29.9, 30, 600].map(nod), ["nod", "nod", "fuller nod", "fuller nod", "relieved nod", "relieved nod"])
        XCTAssertEqual(MomentOutput.replyMoves, ["nod": "nod", "fuller nod": "nod-full", "relieved nod": "nod-relieved", "tilt": "tilt", "wince": "wince"])
        XCTAssertEqual(Set(MomentOutput.replyMoves.keys).union(MomentOutput.scenes.keys), Set(MomentOutput.moves), "each a scene or a reply")
        XCTAssertTrue(Set(MomentOutput.replyMoves.keys).isDisjoint(with: MomentOutput.scenes.keys))
        for clip in MomentOutput.replyMoves.values { XCTAssertTrue(Skit.fits(clip, Skit.clipBytes), "\(clip) reaches the board whole") }
        let pack = CharacterPack.active
        for clip in MomentOutput.replyMoves.values {
            let path = CharacterPackTests.repo.appendingPathComponent("characters/boop/rig/clips/reply-\(clip).json").path
            XCTAssertTrue(FileManager.default.fileExists(atPath: path), "the pack plays reply-\(clip)")
        }
    }

    /// A finish that names no thread (a chat turn's nod or wince, a
    /// question's tilt) is its move alone, in silence: no skit says
    /// anything over it. A work turn's finish keeps its skit.
    func testAChatFinishIsSilent() {
        let skits = [Skit(id: "win", slots: [.doneShort, .chat]), Skit(id: "upset", slots: [.failed])]
        for facts in [finish(mode: .chat), finish("failed", mode: .chat), finish(kind: "question"), finish(kind: "stuck", mode: .chat)] {
            let slot = RulesDecision.finish(facts).slot
            XCTAssertNil(Skits.play(slot: slot, facts: facts, swears: false, in: skits), "\(facts)")
        }
        XCTAssertEqual(Skits.play(slot: .failed, facts: finish("failed"), swears: false, in: skits)?.skit.id, "upset")
    }

    /// Pins a finish's size: a win by its turn's length (small under 5
    /// minutes, medium to 15, big from there), a hard-won one (`hardFrom`)
    /// a step up from a minute on, however many came in a row; a failure
    /// medium, big from a minute on; one that asks medium at most; small for a
    /// reply, a chat turn, a stopped turn, one just after its fix or its
    /// push but for a big one, and a win in a sad or cross mood.
    func testAFinishIsAsBigAsItsTurn() {
        let end = event(.turn, .end, "Stop")
        func size(_ facts: Facts, mood: String = "calm") -> String { MomentOutput.sizes[MomentRule.size(end, facts: facts, mood: mood)].name }
        XCTAssertEqual(size(finish(minutes: 0.9)), "small")
        XCTAssertEqual(size(finish(minutes: 4.9)), "small")
        XCTAssertEqual(size(finish(minutes: 5)), "medium")
        XCTAssertEqual(size(finish(minutes: 14.9)), "medium")
        XCTAssertEqual(size(finish(minutes: 15)), "big")
        XCTAssertEqual(size(finish(minutes: 40)), "big")
        XCTAssertEqual(size(finish("failed", minutes: 0.5)), "medium", "a failure is a step bigger")
        XCTAssertEqual(size(finish("failed", minutes: 2)), "big")
        XCTAssertEqual(size(finish("failed", minutes: 20)), "big", "big at most")
        XCTAssertEqual(MomentRule.hardFrom, 2)
        XCTAssertEqual(size(finish(minutes: 2, checksFailed: 2)), "medium", "hard-won")
        XCTAssertEqual(size(finish(minutes: 9, checksFailed: 1)), "medium", "one failed check is how work goes")
        XCTAssertEqual(size(finish(minutes: 9, checksFailed: 2)), "big")
        XCTAssertEqual(size(finish(minutes: 9, checksFailed: 2, afterFix: true)), "big", "the fix was the relief, this is the party")
        XCTAssertEqual(size(finish(minutes: 20, afterPush: true)), "big")
        XCTAssertEqual(size(finish(minutes: 9, afterPush: true)), "small", "the push was the win")
        XCTAssertEqual(size(finish(wins: 6)), "small", "a run of quick wins stays small")
        XCTAssertEqual(size(finish(minutes: 40, checksFailed: 3, asks: true, lines: 40)), "medium", "a win that asks")
        XCTAssertEqual(size(finish(minutes: 9, kind: "question")), "small", "a question back")
        XCTAssertEqual(size(finish(minutes: 9, kind: "partly")), "small", "not all of it works")
        XCTAssertEqual(size(finish(minutes: 9).merging([TranscriptView.fedUpFact: true]) { $1 }), "small", "a win you were fed up waiting for")
        XCTAssertEqual(size(finish(minutes: 9, checksFailed: 3).merging([TranscriptView.fedUpFact: true]) { $1 }), "medium", "a long hard one still counts")
        let often: Facts = [TranscriptView.goldsTodayFact: 3]
        XCTAssertEqual(MomentRule.goldsOften, 3)
        XCTAssertEqual(size(finish(minutes: 20).merging(often) { $1 }), "medium", "gold is rare: a day has three")
        XCTAssertEqual(size(finish(minutes: 9, checksFailed: 3).merging(often) { $1 }), "medium")
        XCTAssertEqual(size(finish(minutes: 20).merging([TranscriptView.goldsTodayFact: 2]) { $1 }), "big")
        XCTAssertEqual(size(finish(minutes: 45).merging(often) { $1 }), "medium", "an hour's work too")
        XCTAssertEqual(size(finish(minutes: 20).merging([TranscriptView.pushFailedFact: true]) { $1 }), "small", "its push never went out")
        XCTAssertEqual(size(finish(minutes: 9, mode: .chat)), "small", "a chat turn")
        XCTAssertEqual(size(finish("failed", minutes: 9, mode: .chat)), "small", "a chat turn's failure: a small wince")
        XCTAssertEqual(size(finish("stopped", minutes: 9)), "small")
        XCTAssertEqual(size(finish(minutes: 9, afterFix: true)), "small", "the fix was the win")
        for mood in ["sad", "cross"] {
            XCTAssertEqual(size(finish(minutes: 9), mood: mood), "small", mood)
            XCTAssertEqual(size(finish(minutes: 9, checksFailed: 3), mood: mood), "small", "even hard-won, in \(mood)")
            XCTAssertEqual(size(finish("failed", minutes: 9), mood: mood), "big", "a failure is as big as any, in \(mood)")
        }
        XCTAssertEqual(size(finish(minutes: 9), mood: "lonely"), "medium")
    }

    /// Pins that the pack's file decides a finish (`Manners`): the first
    /// row whose tags are all true wins, and another file does otherwise.
    func testThePacksRowsDecideAFinish() {
        let own = MomentRule.own
        XCTAssertEqual(own.way(.card, ["win", "other"], mood: "calm"), "row", "another agent's win is marked in the row")
        XCTAssertEqual(own.way(.card, ["loss", "other"], mood: "calm"), "sign", "its failure is held up")
        XCTAssertEqual(own.way(.ask, ["result"], mood: "calm"), "no", "a result comes next: no high five before it")
        XCTAssertEqual(own.way(.ask, mood: "calm"), "yes")
        for (on, mood) in [(["loss"], "calm"), (["win"], "sad"), (["win", "hard"], "cross")] {
            XCTAssertEqual(own.way(.line, on, mood: mood), "plain", "\(on) \(mood)")
        }
        XCTAssertEqual(own.way(.line, ["win", "hard"], mood: "calm"), "doubtful")
        XCTAssertEqual(own.way(.line, ["win"], mood: "calm"), "any")
        let other = Manners(TaggedLine.parse("- [finish win sad] big\n- [finish] medium"))
        let e = Event(at: 1000, source: .claude, type: .turn, phase: .end, specificType: "Stop")
        XCTAssertEqual(MomentRule.size(e, facts: finish(minutes: 9), mood: "sad", manners: other), MomentRule.big)
        XCTAssertEqual(MomentRule.size(e, facts: finish(minutes: 9), mood: "calm", manners: other), MomentRule.medium)
    }

    /// Pins every other slot's size: your words medium; a touch small,
    /// but for a run it takes as play (`testARunOfPokesIsPlayOrMeant`);
    /// your prompt medium when it sounds like something or says the
    /// buddy's name; you back by how long (`longAwayMs`, `daysMs`); a
    /// check failing small, medium the 2nd and 3rd in a row; a turn's first
    /// fix, a stubborn one's, calls failing in a row and a push's result
    /// medium; the rest small.
    func testEveryOtherSlotHasItsSize() {
        func size(_ e: Event, _ facts: Facts = [:]) -> String { MomentOutput.sizes[MomentRule.size(e, facts: facts, mood: "calm")].name }
        XCTAssertEqual(size(event(.said)), "medium")
        for touch in [event(.poke), event(.gesture, nil, "stroke"), event(.gesture, nil, "shake")] {
            XCTAssertEqual(size(touch, ["in_a_row": 2]), "small")
        }
        func prompt(_ tone: PromptText.Tone?, named: [String] = []) -> Event {
            event(.prompt, nil, "reading", data: PromptReading(length: .sentence, named: named, kind: .fix, tone: tone, phrases: []).facts)
        }
        XCTAssertEqual(size(prompt(nil)), "small")
        XCTAssertEqual(size(prompt(.calm)), "small")
        XCTAssertEqual(size(prompt(.frustrated)), "medium")
        XCTAssertEqual(size(prompt(nil, named: ["Boop"])), "medium")
        let back = event(.presence, .end, "unlocked")
        XCTAssertEqual(MomentRule.daysMs, 24 * 60 * min)
        XCTAssertEqual(size(back, ["away_ms": .int(20 * min)]), "small")
        XCTAssertEqual(size(back, ["away_ms": .int(60 * min)]), "medium")
        XCTAssertEqual(size(back, ["away_ms": .int(24 * 60 * min)]), "big")
        let call = event(.tool, .end, "PostToolUse")
        XCTAssertEqual(size(call, ["result": "failed", "failed_before": 0]), "small", "a first failed check is no drama")
        XCTAssertEqual(size(call, ["result": "failed", "failed_before": 1]), "medium")
        XCTAssertEqual(size(call, ["result": "failed", "failed_before": 2]), "medium")
        XCTAssertEqual(size(call, ["result": "failed", "failed_before": 3]), "small", "the 4th is the same news again")
        XCTAssertEqual(size(call, ["result": "ok", "failed_before": 1, "fixes_before": 0]), "medium", "the turn's first fix")
        XCTAssertEqual(size(call, ["result": "ok", "failed_before": 1, "fixes_before": 1]), "small", "tests first: the next ones are routine")
        XCTAssertEqual(size(call, ["result": "ok", "failed_before": 2, "fixes_before": 1]), "medium", "a stubborn one's fix")
        XCTAssertEqual(size(call, ["failing": 3]), "medium")
        XCTAssertEqual(size(event(.act, .end, "push"), ["act": "push"]), "medium")
        for e in [event(.checkIn, nil, "check_in"), event(.needsYou, .end)] {
            XCTAssertEqual(size(e), "small", e.kind)
        }
    }

    /// Pins the working check-in: a small Moment in silence and no sign;
    /// focused for the first half of its round of 4, determined for the
    /// rest; a sad, cross or lonely mood keeps its own face.
    func testTheWorkingCheckInIsARule() throws {
        XCTAssertEqual(EventLine.round, 4)
        func pick(_ rung: Int, mood: String = "calm", face: String = "calm") -> String {
            MomentRule.checkIn(rung: rung, mood: mood, face: face)
        }
        XCTAssertEqual((1...4).map { pick($0) }, ["focused", "focused", "determined", "determined"])
        XCTAssertEqual(pick(1, mood: "focused", face: "focused"), "focused")
        XCTAssertEqual(pick(3, mood: "happy", face: "happy"), "determined")
        XCTAssertEqual(pick(4, mood: "cross", face: "grumpy"), "grumpy", "cross: its level's face")
        XCTAssertEqual(pick(1, mood: "sad", face: "sad"), "sad")
        XCTAssertEqual(pick(1, mood: "lonely", face: "lonely"), "lonely")

        // As it plays: small, in silence, no sign, no move.
        var queued: [Moment] = []
        let react = MomentOutput(queue: { r, _ in queued.append(r) }, blocked: { nil }, manners: MomentRule.own, moodFace: { _ in "calm" }, moodID: { _ in "calm" })
        let log = Transcript.log().view(now: 0)
        let checkIn = Event(at: 0, source: .clock, type: .checkIn, specificType: "working")
        let ruled = try XCTUnwrap(react.ruled(checkIn, facts: ["check_in": 3, "topic": "tests"], log: log))
        let result = try XCTUnwrap(react.play(ruled, about: checkIn, log: log))
        XCTAssertTrue(result.message.contains("had a determined moment (small)"), result.message)
        XCTAssertEqual(queued.last?.loops, 1)
        XCTAssertNil(queued.last?.sign)
        XCTAssertNil(queued.last?.anim)
        XCTAssertEqual(queued.last?.say?.takes, [], "in silence")
        XCTAssertNil(react.ruled(Event(at: 0, source: .clock, type: .checkIn, specificType: "check_in"), facts: [:], log: log),
                     "the idle check-in is the brain's")
    }

    /// Pins a boop from the world: warm and small, with a sign that
    /// answers its kind; a cheer proud and medium; cross, a curious look,
    /// small, the sign still there.
    func testABoopFromTheWorldIsARule() throws {
        func pick(_ kind: String, mood: String = "calm") -> String {
            let p = MomentRule.world(kind: kind, mood: mood)
            return "\(p.face) \(MomentOutput.sizes[p.size].name)"
        }
        XCTAssertEqual(pick("boop"), "happy small")
        XCTAssertEqual(pick("wave"), "happy small")
        XCTAssertEqual(pick("heart"), "affectionate small")
        XCTAssertEqual(pick("cheer"), "proud medium")
        for kind in ["boop", "wave", "heart", "cheer"] { XCTAssertEqual(pick(kind, mood: "cross"), "curious small", kind) }
        XCTAssertEqual(pick("boop", mood: "sad"), "pleased small", "touched, not merry")
        XCTAssertEqual(pick("boop", mood: "lonely"), "affectionate small")
        XCTAssertEqual(pick("cheer", mood: "sad"), "proud medium")
        let faces = Set(CharacterPack.active.faces.map(\.name))
        XCTAssertTrue(Set(["happy", "affectionate", "proud", "curious", "focused", "determined"]).isSubset(of: faces), "faces the pack has")

        var queued: [Moment] = []
        let signs = TaggedLine.parse("""
            - [world boop] boop back!
            - [world cheer] we shipped!
            - [world] hi, world!
            """)
        let react = MomentOutput(queue: { r, _ in queued.append(r) }, blocked: { nil }, signs: signs, manners: MomentRule.own, moodFace: { _ in "calm" }, moodID: { _ in "calm" })
        let log = Transcript.log().view(now: 0)
        let boop = Event(at: 0, source: .world, type: .world, specificType: "boop")
        let ruled = try XCTUnwrap(react.ruled(boop, facts: ["world": "boop", "count": 1], log: log))
        _ = react.play(ruled, about: boop, log: log)
        XCTAssertEqual(queued.last?.mood, "happy")
        XCTAssertTrue(["boop back!", "hi, world!"].contains(queued.last?.sign ?? ""), "its kind's, or any's")
        XCTAssertEqual(queued.last?.loops, 1)
        XCTAssertNil(queued.last?.reply)
        XCTAssertEqual(queued.last?.say?.takes, [], "in silence")
    }

    /// Every row of Boop's manners can happen and says a way there is, each
    /// moment ends in a plain row, and another file does otherwise.
    func testTheMannersAreThePacks() {
        let finishes = ["win", "loss", "stopped", "chat", "question", "minute", "long", "huge", "hard", "fixed", "pushed", "partly", "fedup", "often"]
        let tags: [Manners.Moment: [String]] = [
            .lock: ["hushed", "night", "resting", "working", "stopping", "said", "waved", "evening", "long"], .greet: ["big"], .working: ["later"],
            .world: World.GestureKind.allCases.map(\.rawValue), .thanks: ["bright", "again", "instant"], .idle: ["waiting", "remembered", "musing"],
            .finish: finishes, .card: finishes + ["other"], .line: finishes, .ask: finishes + ["result", "win", "fix", "upset", "back", "quiet", "first", "hours", "look", "reached"],
            .poked: ["more", "acted", "rested", "often", "working"] + Feelings.Feeling.allCases.map { "\($0)" },
            .limit: LimitsSource.Stage.allCases.map(\.rawValue)]
        let faces = Set(CharacterPack.active.faces.map(\.name)), moods = CharacterPack.active.lasting.map(\.id)
        let waves: Set = ["snub", "slight", "wave", "night", "nap"]
        for row in MomentRule.own.rows {
            guard let moment = row.tags.first.flatMap(Manners.Moment.init) else { XCTFail("\(row.tags)"); continue }
            XCTAssertTrue(Set(row.tags.dropFirst()).isSubset(of: (tags[moment] ?? []) + moods + ["low"]), "\(row.tags)")
            let ways: Set<String> = switch moment {
            case .lock, .unlock: waves
            case .hush: Set(moods + ["own"])
            case .poked: ["play", "cross"]
            case .greet: ["slight", "hello", "big", "lonely"]
            case .hello: ["small", "plain"]
            case .working: faces.union(["own"])
            case .world: Set(faces.flatMap { f in MomentOutput.sizes.map { f + " " + $0.name } })
            case .thanks: ["lively", "gentle", "nod", "nothing"]
            case .idle: ["show", "nothing"]
            case .finish: Set(MomentOutput.sizes.map(\.name))
            case .card: ["row", "sign", "nothing"]
            case .line: ["plain", "doubtful", "any"]
            case .ask: ["no", "yes"]
            case .limit: Set((1..<100).map(String.init))
            }
            XCTAssertTrue(ways.contains(row.text), "\(row.tags): \(row.text)")
        }
        for moment in Manners.Moment.allCases {
            XCTAssertEqual(MomentRule.own.rows.last { $0.tags.first == moment.rawValue }?.tags, [moment.rawValue], "a plain row last")
        }
        let kind = Manners(TaggedLine.parse("- [lock sad] snub\n- [lock] wave"))
        XCTAssertEqual(MomentRule.bye(stayedMs: 1, day: [], working: false, mood: "cross", manners: kind), .wave)
        XCTAssertEqual(MomentRule.bye(stayedMs: 1, day: [], working: false, mood: "sad", manners: kind), .snub)
        XCTAssertEqual(MomentRule.bye(stayedMs: nil, day: ["night"], working: false, mood: "calm", manners: Manners()), .slight, "no file: the plainest")
    }

    /// The third quick poke is play or meant, by the pack's rows; it only
    /// plays while its lasting mood stays well.
    func testARunOfPokesIsPlayOrMeant() {
        func means(_ tags: String..., mood: String = "calm") -> String? { MomentRule.own.way(.poked, tags, mood: mood) }
        XCTAssertEqual(means("rested"), "play")
        XCTAssertEqual(means("rested", "working"), "play", "at work too, but not again soon")
        XCTAssertEqual(means("playful"), "play")
        XCTAssertEqual(means("rested", "lonely", mood: "lonely"), "play", "glad of any hand")
        XCTAssertEqual(means(), "cross", "again within the hour")
        for tags in [["rested", "tired"], ["rested", "acted", "working"], ["working"], ["rested", "tense"], ["playful", "often"], ["acted", "playful"], ["more", "playful"]] {
            XCTAssertEqual(MomentRule.own.way(.poked, tags, mood: "calm"), "cross", "\(tags)")
        }
        for mood in ["cross", "sad"] { XCTAssertEqual(means("rested", mood: mood), "cross", mood) }
        let poke = Event(at: 0, source: .device, type: .poke, specificType: "poke"), run: [String: JSONValue] = ["in_a_row": 3]
        XCTAssertTrue(MomentRule.playActs(poke, facts: run, mood: "calm"))
        XCTAssertFalse(MomentRule.playActs(poke, facts: run, mood: "cross"))
        XCTAssertFalse(MomentRule.playActs(poke, facts: ["in_a_row": 2], mood: "calm"))
        XCTAssertGreaterThan(MomentRule.size(poke, facts: run, mood: "calm"), MomentRule.size(poke, facts: run, mood: "cross"), "a mock huff is the bigger show")
    }

    /// You back while Boop is cross or sad: a slight hello, never a hop or
    /// a bound; lonely's own; any other mood's by its size.
    func testAnUpsetBoopGreetsYouSlightly() {
        for mood in ["cross", "sad"] {
            for size in [MomentRule.small, MomentRule.medium, MomentRule.big] {
                let clips = MomentRule.Greeting.hello(size: size, mood: mood).clips
                XCTAssertTrue(Set(clips).isDisjoint(with: ["hop", "greet-bound", "greet-spin", "greet-big"]), "\(mood): \(clips)")
            }
        }
        XCTAssertEqual(MomentRule.Greeting.hello(size: MomentRule.big, mood: "lonely"), .lonelyHello)
        XCTAssertEqual(MomentRule.Greeting.hello(size: MomentRule.big, mood: "calm"), .bigHello)
        XCTAssertEqual(MomentRule.Greeting.hello(size: MomentRule.small, mood: "happy"), .hello)
    }

    /// The brain's pick of none of the reply's signs is kept, as at a sorry
    /// (`RulesDecisionTests.testAReplysSignFitsTheReply`): no line in its place.
    func testAReplyWithNoSignPickedHoldsUpNone() {
        let react = MomentOutput(queue: { _, _ in }, blocked: { nil }, replies: TaggedLine.parse("- [thanks] we rock"))
        let said = Event(at: 0, source: .mic, type: .said, specificType: "words", data: ["words": "my bad"])
        let log = Transcript.log().view(now: 0)
        XCTAssertNil(react.replySign("thanks", said, [Signs.questionKey: Answer(choice: "facts")], log).sign)
        XCTAssertEqual(react.replySign("thanks", said, [:], log).sign, "we rock", "with no pick, the pack's own")
    }

    /// Cross, sad or lonely, Boop answers with no chirpy sign: a hurt Boop
    /// said "hi hi!".
    func testALowMoodAnswersWithNoChirpySign() throws {
        let lines = TaggedLine.parse("- [hello] hi hi!\n- [hello low] oh. hi.\n- [no] nope")
        let said = Event(at: 0, source: .mic, type: .said, specificType: "words", data: ["words": "hello boop"])
        let log = Transcript.log().view(now: 0)
        for (mood, sign) in [("sad", "oh. hi."), ("cross", "oh. hi."), ("lonely", "oh. hi."), ("calm", "hi hi!"), ("happy", "hi hi!")] {
            let react = MomentOutput(queue: { _, _ in }, blocked: { nil }, replies: lines, moodID: { _ in mood })
            XCTAssertEqual(react.replyCaptions(said, log).filter { $0.replies == ["hello"] }.map(\.text), [sign], mood)
            XCTAssertEqual(react.replySign("hello", said, [:], log).sign, sign, mood)
            XCTAssertEqual(react.replySign("no", said, [:], log).sign, "nope", "a line with no low one of its own stays")
        }
    }

    /// The brain is asked for neither, nor what Boop says: no question's key or
    /// text names a move, a size or a `say`.
    func testNeitherIsAsked() {
        let react = MomentOutput(queue: { _, _ in }, blocked: { nil })
        let log = Transcript.log().view(now: 0)
        for e in [event(.poke), event(.turn, .end, "Stop"), event(.said, nil, "device", data: ["words": "hi"]), event(.checkIn, nil, "check_in")] {
            let keys = react.questions(now: e, log: log).map(\.key)
            XCTAssertFalse(keys.contains("react.move") || keys.contains("react.intensity"), "\(keys)")
            XCTAssertEqual(keys.filter { $0 != "react.reply" && $0 != Signs.questionKey }, ["react.face"])
        }
    }

    /// Pins `MomentRule.hello`, the whole table: an unlock's is the rule's,
    /// a slight wave, or a snub when cross; a back's is the brain's, small, medium
    /// with the wake-up after an hour, big after a day; a touch is a hello
    /// only as the day's first show-up or with a dream to tell. The first
    /// of the day, and the telling, play whole; and one extra comes with it.
    func testAHelloIsOneRule() {
        let unlock = event(.lock, .end, "screen"), back = event(.presence, .end, "unlocked"), stroke = event(.gesture, nil, "stroke")
        XCTAssertEqual(MomentRule.hello(unlock, facts: [:], mood: "calm"),
                       MomentRule.Hello(size: MomentRule.small, move: nil, wave: .slight, whole: false, extra: nil, asksBrain: false))
        XCTAssertEqual(MomentRule.hello(unlock, facts: [:], mood: "cross")?.wave, .snub)
        func hello(_ e: Event, _ facts: Facts) -> MomentRule.Hello? { MomentRule.hello(e, facts: facts, mood: "calm") }
        XCTAssertEqual(hello(back, ["away_ms": .int(20 * min)]),
                       MomentRule.Hello(size: MomentRule.small, move: nil, wave: nil, whole: false, extra: nil, asksBrain: true))
        XCTAssertEqual(hello(back, ["away_ms": .int(60 * min)])?.move, "wake up")
        XCTAssertEqual(hello(back, ["away_ms": .int(60 * min)])?.size, MomentRule.medium)
        XCTAssertEqual(hello(back, ["away_ms": .int(24 * 60 * min)])?.size, MomentRule.big)
        XCTAssertNil(hello(back, ["away_ms": .int(24 * 60 * min)])?.move, "after a day its hello is its own, both hands up")
        // Its ways to greet: never the same twice running, where it has another.
        for kind in MomentRule.Greeting.allCases {
            var last: String?
            for roll in UInt64(0)..<12 {
                let clip = kind.clip(avoiding: last, roll: roll)
                let quiet = kind.clip(avoiding: last, roll: roll, quiet: true)
                XCTAssertFalse(["greet-peek", "greet-bob", "greet-sway", "greet-bound", "greet-spin", "greet-reach"].contains(quiet))
                XCTAssertTrue(kind.clips.contains(clip))
                if kind.clips.count > 1 { XCTAssertNotEqual(clip, last, "\(kind)") }
                XCTAssertLessThan(clip.utf8.count, 16, "the board's name for it holds 15")
                last = clip
            }
        }
        XCTAssertEqual(MomentRule.Greeting.hello(size: MomentRule.big, mood: "calm"), .bigHello)
        XCTAssertEqual(MomentRule.Greeting.hello(size: MomentRule.big, mood: MoodOutput.missing), .lonelyHello, "a lonely Boop's is its own")
        XCTAssertEqual(MomentRule.Greeting.hello(size: MomentRule.small, mood: "happy"), .hello)
        XCTAssertEqual(hello(back, ["away_ms": .int(20 * min), TranscriptView.firstTodayFact: true])?.whole, true, "the first of Boop's day")
        XCTAssertEqual(hello(back, ["away_ms": .int(20 * min), "dream_tags": .array([.string("fond")])]),
                       MomentRule.Hello(size: MomentRule.small, move: nil, wave: nil, whole: true, extra: .telling(tags: ["fond"]), asksBrain: true))
        XCTAssertEqual(hello(back, ["away_ms": .int(20 * min), TranscriptView.noticedFact: "While you were away…"])?.extra, .whileAway("While you were away…"))
        XCTAssertEqual(hello(back, ["away_ms": .int(20 * min), TranscriptView.firstTodayFact: true, TranscriptView.daySignFact: "Day 50!"])?.extra,
                       .day(sign: "Day 50!"))
        // Closeness shows in it: the day's first is a size bigger while Boop
        // feels close to you, and a lonely Boop's is always small.
        let close: Facts = ["away_ms": .int(20 * min), TranscriptView.firstTodayFact: true, TranscriptView.closeFact: true]
        XCTAssertEqual(hello(back, close)?.size, MomentRule.medium)
        XCTAssertEqual(hello(back, ["away_ms": .int(24 * 60 * min), TranscriptView.firstTodayFact: true, TranscriptView.closeFact: true])?.size, MomentRule.big)
        XCTAssertEqual(hello(stroke, [TranscriptView.firstTodayFact: true, TranscriptView.closeFact: true])?.size, MomentRule.medium)
        XCTAssertEqual(hello(stroke, [TranscriptView.firstTodayFact: true])?.size, MomentRule.small)
        XCTAssertEqual(MomentRule.hello(back, facts: ["away_ms": .int(24 * 60 * min)], mood: "lonely")?.size, MomentRule.small)
        XCTAssertNil(hello(stroke, [:]), "a touch is only a touch")
        XCTAssertEqual(hello(stroke, [TranscriptView.firstTodayFact: true])?.whole, true, "but for the day's first show-up")
        XCTAssertNil(hello(event(.prompt, nil, "reading"), [TranscriptView.firstTodayFact: true]), "never a prompt")
        XCTAssertNil(hello(event(.lock, .start, "screen"), [:]), "a lock is a bye")
    }

    /// Pins the one counter (`InARow`): each kind's break, and the one way
    /// a line says it.
    func testInARowIsOneCounter() {
        XCTAssertEqual([InARow.Kind.pokes, .shakes, .quickWins].map(\.gapMs), [3000, 4000, 10 * min])
        XCTAssertEqual(InARow.Kind.failedCalls.spanMs, WorkStream.ladderMs)
        XCTAssertNil(InARow.Kind.failedChecks.gapMs)
        var pokes = InARow()
        XCTAssertEqual([0, 1000, 3999].map { pokes.add(.pokes, at: $0) }, [1, 2, 3])
        XCTAssertEqual(pokes.seconds, 4)
        XCTAssertEqual(pokes.add(.pokes, at: 6999), 1, "3 s after the last starts over")
        var calls = InARow()
        XCTAssertEqual([0, 60_000, 119_000, 125_000].map { calls.add(.failedCalls, at: $0) }, [1, 2, 3, 3], "only those within the ladder's span")
        var checks = InARow()
        XCTAssertEqual([0, 3_600_000].map { checks.add(.failedChecks, at: $0) }, [1, 2], "no gap breaks it: only a pass does")
        checks.reset()
        XCTAssertEqual(checks.count, 0)
        XCTAssertEqual([1, 2, 3, 4, 11, 12, 13, 21, 22, 23].map(EventLine.nth), ["1st", "2nd", "3rd", "4th", "11th", "12th", "13th", "21st", "22nd", "23rd"])
        XCTAssertEqual(EventLine.inARow(1), "")
        XCTAssertEqual(EventLine.inARow(3), ", the 3rd in a row")
        XCTAssertEqual(EventLine.inARow(3, "quick win"), ", the 3rd quick win in a row")
        XCTAssertEqual(EventLine.poke(inARow: 3, name: "Boop"), "You poked Boop, the 3rd in a row.")
        XCTAssertEqual(EventLine.shake(inARow: 2, name: "Boop"), "You shook Boop, the 2nd in a row.")
        XCTAssertEqual(EventLine.check(agent: "claude", topic: "tests", thread: "\"api\"", failed: true, inARow: 3), "claude's tests failed on \"api\", the 3rd in a row.")
        XCTAssertTrue(EventLine.failing(agent: "claude", thread: "\"api\"", count: 3, name: "Boop").hasPrefix("claude's commands keep failing on \"api\", the 3rd in a row, "))
    }

    /// What wakes the brain, all of it: a turn's start, your lock and unlock, a
    /// boop from the world, a session's start, Boop's growth, the writer's
    /// reading of your words and an invite's end have lines at most, and never a pass; nor has the
    /// working check-in; nor has a signal, however big (`SignalsTests`).
    func testWhatWakesTheBrain() {
        XCTAssertEqual(Set(TranscriptView.wakes.keys),
                       ["prompt", "turn_end", "last_message", "tool_end", "poke", "talk", "presence_end", "heartbeat", "needs_you_end",
                        "gesture", "act_start", "act_end"])
        XCTAssertEqual(Set(TranscriptView.quiet),
                       ["turn_start", "presence_start", "needs_you_start", "press", "growth", "invite", "heard", "signal", "signal_start",
                        "signal_end", "lock_start", "lock_end", "world"])
        let view = TranscriptView()
        let log = Transcript.log().view(now: 0)
        let working = Event(at: 0, source: .clock, type: .checkIn, specificType: "working")
        XCTAssertEqual(view.hold(working, log, needsYou: { nil }), "the rules answer a working check-in")
        XCTAssertNil(view.held(working, log, needsYou: { nil }), "and nothing holds their Moment back")
        XCTAssertNil(view.hold(Event(at: 0, source: .clock, type: .checkIn, specificType: "check_in"), log, needsYou: { nil }))
        XCTAssertTrue(TranscriptView.isRuled(working))
        XCTAssertFalse(TranscriptView.isRuled(Event(at: 0, source: .clock, type: .checkIn, specificType: "check_in")))
    }
}

/// The rules by Boop's own manners, as the app plays them.
@MainActor extension MomentRule {
    static var own: Manners { RuntimeTests.steering.manners }
    static func size(_ e: Event, facts: [String: JSONValue], mood: String?) -> Int { size(e, facts: facts, mood: mood, manners: own) }
    static func hello(_ e: Event, facts: [String: JSONValue], mood: String?) -> Hello? { hello(e, facts: facts, mood: mood, manners: own) }
    static func bye(stayedMs: Int64?, day: [String], working: Bool, mood: String?, stopping: Bool = false, hushed: Bool = false, waved: Bool = false) -> Wave {
        bye(stayedMs: stayedMs, day: day, working: working, mood: mood, stopping: stopping, hushed: hushed, waved: waved, manners: own)
    }
    static func checkIn(rung: Int, mood: String?, face: String) -> String { checkIn(rung: rung, mood: mood, face: face, manners: own) }
    static func world(kind: String, mood: String?) -> (face: String, size: Int) { world(kind: kind, mood: mood, manners: own) }
}
@MainActor extension MomentRule.Greeting {
    static func hello(size: Int, mood: String?) -> Self { hello(size: size, mood: mood, manners: MomentRule.own) }
}
