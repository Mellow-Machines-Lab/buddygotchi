import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

/// What code does to the mood, never the brain (`Runtime.moodRules`): a mood
/// fades on the clock by its pack's `fade`, and cross's level is counted
/// from what provokes it. Each is a change of the mood in the transcript,
/// by `rule`. Boop's pack: its numbers are pinned here.
final class MoodRulesTests: XCTestCase {
    private let minute: Int64 = 60_000

    private func rig() throws -> (rig: CoreRig, harness: Harness, mood: Choice) {
        let rig = CoreRig()
        let (harness, mood) = Runtime.harness(pipeline: rig.pipeline, steering: RuntimeTests.steering, queue: { _, _ in })
        rig.wait(1000)  // the pipeline's clock is its inputs': one, so a change is logged at the rig's time
        return (rig, harness, mood)
    }

    private func changes(_ harness: Harness) -> [Event] {
        harness.log.events.filter { $0.kind == Event.did && $0.action == MoodOutput.outputName }
    }

    /// character.json's fades, long enough to be seen when you look up:
    /// happy settles into calm after 30 minutes, a little sad after 10, proud into
    /// happy after 15; calm never fades. The fade is the mood's change in
    /// the transcript, by `rule`, for no event.
    func testAMoodFadesByTheClock() throws {
        let (rig, harness, mood) = try rig()
        func now() -> String { MoodOutput.value(mood, harness.log.view(now: rig.now)) }
        func set(_ to: String) { harness.force(mood, by: Runtime.forcedBy) { MoodOutput.change(mood, to: to, log: harness.log.view(now: rig.now)) } }
        rig.wait(3 * 60 * minute, every: minute)
        XCTAssertEqual(changes(harness).count, 0, "calm never fades")
        set("happy")
        rig.wait(30 * minute - 1000)
        XCTAssertEqual(now(), "happy", "not before its 30 minutes")
        rig.wait(1000)
        XCTAssertEqual(now(), "calm")
        let fade = try XCTUnwrap(changes(harness).last)
        XCTAssertEqual(fade["message"]?.string, "\(creature)'s mood settled: happy → calm.")
        XCTAssertEqual(fade["by"]?.string, "rule")
        XCTAssertEqual(fade[MoodOutput.fadeFact], true)
        XCTAssertNil(fade.about, "for no event")
        XCTAssertEqual(MoodOutput.reason(mood, harness.log.view(now: rig.now), line: { _ in nil })?.cause, "It settled by itself after a while.")

        set("proud")
        rig.wait(15 * minute)
        XCTAssertEqual(now(), "happy", "proud is shorter: into happy after 15 minutes")
        rig.wait(30 * minute)
        XCTAssertEqual(now(), "calm", "and happy into calm after its own 30")

        set("sad")
        rig.wait(10 * minute - 1000)
        XCTAssertEqual(now(), "sad")
        rig.wait(1000)
        XCTAssertEqual(now(), "calm")
    }

    /// Focused lasts while an agent works: its 3 minutes count from the
    /// turn's end.
    func testAFadeWaitsForWhatHoldsIt() throws {
        let (rig, harness, mood) = try rig()
        func now() -> String { MoodOutput.value(mood, harness.log.view(now: rig.now)) }
        func set(_ to: String) { harness.force(mood, by: Runtime.forcedBy) { MoodOutput.change(mood, to: to, log: harness.log.view(now: rig.now)) } }
        rig.send(.turnStart)
        set("focused")
        rig.wait(40 * minute, every: 30_000)
        XCTAssertEqual(now(), "focused", "while the turn works")
        rig.send(.turnEnd)
        rig.wait(3 * minute - 1000)
        XCTAssertEqual(now(), "focused", "3 minutes from the turn's end")
        rig.wait(1000)
        XCTAssertEqual(now(), "calm")
    }

    /// Lonely is closeness's mood. While closeness is low, a mood fades to
    /// lonely where it would to calm, and lonely never fades. Its face
    /// follows the stage: lonely, then forlorn at the loneliest. A poke or
    /// a stroke doesn't level it. It ends, to calm, only once closeness is
    /// no longer low.
    func testLonelyFollowsCloseness() throws {
        let (rig, harness, mood) = try rig()
        func log() -> LogView { harness.log.view(now: rig.now) }
        func now() -> String { MoodOutput.value(mood, log()) }
        func face() -> String { MoodOutput.face(mood, log()) }
        func set(_ to: String) { harness.force(mood, by: Runtime.forcedBy) { MoodOutput.change(mood, to: to, log: log()) } }
        var value = 30.0
        rig.pipeline.core.closeness = { Closeness(value: value) }

        set("happy")
        rig.wait(30 * minute)
        XCTAssertEqual(now(), "lonely", "happy settles into lonely while closeness is low")
        XCTAssertEqual(changes(harness).last?["message"]?.string, "\(creature)'s mood settled: happy → lonely.")
        XCTAssertEqual(face(), "lonely")
        XCTAssertEqual(MoodOutput.level(mood, log()), 1)
        rig.wait(6 * 60 * minute, every: minute)
        XCTAssertEqual(now(), "lonely", "it never fades by the clock")

        value = 20
        rig.wait(minute)
        XCTAssertEqual(MoodOutput.level(mood, log()), 2)
        XCTAssertEqual(face(), "lonely")
        value = 8
        rig.wait(minute)
        XCTAssertEqual(MoodOutput.level(mood, log()), 3)
        XCTAssertEqual(face(), "forlorn", "the loneliest stage has its own face")
        rig.gesture("stroke")
        XCTAssertEqual(face(), "forlorn", "one stroke doesn't level it")
        rig.poke()
        rig.wait(1000)
        rig.poke()
        XCTAssertEqual(face(), "forlorn", "nor do pokes")

        value = 30
        rig.wait(minute)
        XCTAssertEqual(face(), "lonely", "it follows closeness back up")
        value = 45
        rig.wait(minute)
        XCTAssertEqual(now(), "calm", "it ends once closeness is no longer low")
        let end = try XCTUnwrap(changes(harness).last)
        XCTAssertEqual(end[MoodOutput.closerFact], true)
        XCTAssertEqual(end["by"]?.string, "rule")
        XCTAssertEqual(MoodOutput.reason(mood, log(), line: { _ in nil })?.cause, "You two have had time together again.")

        // Set while closeness isn't low, or with none kept, it ends at once.
        set("lonely")
        XCTAssertEqual(now(), "calm")
        rig.pipeline.core.closeness = { nil }
        set("lonely")
        XCTAssertEqual(now(), "calm")
    }

    /// Cross has three levels, which code counts and the brain never picks: its
    /// face is annoyed, then grumpy, then angry. In it, a poke in a row, a
    /// shake, a failed check or a failed turn takes it a level up; a stroke
    /// takes it one down; and it cools a level every 6 minutes, then to calm.
    func testCrossIsCountedALevelAtATime() throws {
        let (rig, harness, mood) = try rig()
        func log() -> LogView { harness.log.view(now: rig.now) }
        func face() -> String { MoodOutput.face(mood, log()) }
        func set(_ to: String) { harness.force(mood, by: Runtime.forcedBy) { MoodOutput.change(mood, to: to, log: log()) } }
        set("cross")
        XCTAssertEqual(MoodOutput.level(mood, log()), 1)
        XCTAssertEqual(face(), "annoyed")
        rig.poke()
        XCTAssertEqual(face(), "annoyed", "one poke provokes nothing")
        rig.wait(1000)
        rig.poke()
        XCTAssertEqual(face(), "grumpy", "the second in a row")
        let up = try XCTUnwrap(changes(harness).last)
        XCTAssertEqual(up["message"]?.string, "\(creature) is more cross: grumpy now.")
        XCTAssertEqual([up["from"]?.string, up["to"]?.string, up["by"]?.string], ["cross", "cross", "rule"])
        XCTAssertEqual(up["level"]?.int, 2)
        XCTAssertNotNil(up.about, "for the poke that did it")
        XCTAssertEqual(MoodOutput.value(mood, log()), "cross", "the mood is the same")
        rig.wait(1000)
        rig.poke()
        XCTAssertEqual(face(), "angry")
        rig.wait(1000)
        rig.poke()
        XCTAssertEqual(face(), "angry", "never past its last face")

        rig.gesture("stroke")
        XCTAssertEqual(face(), "grumpy", "a stroke soothes it a level")
        XCTAssertEqual(changes(harness).last?["message"]?.string, "\(creature) is less cross: grumpy now.")
        rig.gesture("shake")
        XCTAssertEqual(face(), "angry", "a shake provokes it")

        // It cools a level every 6 minutes since its last change, then to calm.
        rig.wait(6 * minute - 1000)
        XCTAssertEqual(face(), "angry")
        rig.wait(1000)
        XCTAssertEqual(face(), "grumpy")
        XCTAssertEqual(changes(harness).last?[MoodOutput.fadeFact], true)
        rig.wait(6 * minute)
        XCTAssertEqual(face(), "annoyed")
        rig.wait(6 * minute)
        XCTAssertEqual(MoodOutput.value(mood, log()), "calm")
        XCTAssertEqual(changes(harness).last?["message"]?.string, "\(creature)'s mood settled: cross → calm.")

        // A long away is one tick of the clock (a Mac asleep, a demo's
        // jump): it still takes a step for every 6 minutes in it.
        func angry() {
            set("cross")
            for _ in 0..<3 { rig.wait(1000); rig.poke() }
            XCTAssertEqual(face(), "angry")
        }
        angry()
        rig.wait(13 * minute, every: 13 * minute)
        XCTAssertEqual(face(), "annoyed", "two steps in 13 minutes")
        angry()
        rig.wait(5 * 60 * minute, every: 5 * 60 * minute)
        XCTAssertEqual(MoodOutput.value(mood, log()), "calm", "all of it in 5 hours")

        // A failed check and a failed turn provoke it too; at annoyed, a
        // stroke leaves the level be: only the brain or the fade ends it.
        set("cross")
        rig.send(.turnStart)
        rig.send(.activity, tool: "Bash", topic: "tests", failed: true)
        XCTAssertEqual(face(), "grumpy", "a failed check")
        rig.send(.turnFailed)
        XCTAssertEqual(face(), "angry", "a failed turn")
        rig.gesture("stroke")
        rig.gesture("swipe")
        rig.gesture("stroke")
        XCTAssertEqual(face(), "annoyed")
        XCTAssertEqual(MoodOutput.value(mood, log()), "cross")
    }

    /// Making up takes as much as the upset: in cross or sad, each cue the
    /// map makes up by takes its steps off while the upset is too strong
    /// for it to end, sorry two. The step is the mood's change in the
    /// transcript, by `rule`, and says what made up and the strength
    /// before. At its first level the step is the brain's, which ends it.
    func testMakingUpTakesAStepAtATime() throws {
        let (rig, harness, mood) = try rig()
        func log() -> LogView { harness.log.view(now: rig.now) }
        func face() -> String { MoodOutput.face(mood, log()) }
        func set(_ to: String, level: Int) {
            harness.force(mood, by: Runtime.forcedBy) { MoodOutput.change(mood, to: to, log: log()) }
            if let result = MoodOutput.levelled(mood, to: level, log: log(), pack: .active) {
                harness.did(result.message, for: nil, action: mood.name, facts: result.facts)
            }
        }
        set("cross", level: 3)
        XCTAssertEqual(face(), "angry")
        let stroke = try XCTUnwrap(rig.pipeline.gesture("stroke", at: rig.now).recorded.first { $0.type == .gesture })
        XCTAssertEqual(face(), "grumpy")
        let step = try XCTUnwrap(changes(harness).last)
        XCTAssertEqual(step["message"]?.string, "\(creature) is less cross: grumpy now.")
        XCTAssertEqual([step[MoodOutput.easedFact]?.string, step["by"]?.string], ["stroke", "rule"])
        XCTAssertEqual(step[MoodOutput.wasFact]?.int, 3)
        XCTAssertEqual(step.about, stroke.seq, "for the stroke that did it")
        XCTAssertEqual(MoodOutput.level(mood, log(), before: stroke), 3, "as the stroke came")
        XCTAssertEqual(MoodOutput.eased(mood, log(), at: stroke, pack: .active),
                       MoodOutput.Eased(mood: "cross", left: 2, cue: .stroke, first: true))
        rig.wait(1000)
        let again = try XCTUnwrap(rig.pipeline.gesture("stroke", at: rig.now).recorded.first { $0.type == .gesture })
        XCTAssertEqual(MoodOutput.eased(mood, log(), at: again, pack: .active),
                       MoodOutput.Eased(mood: "cross", left: 1, cue: .stroke, first: false), "the tip comes once an upset")

        set("calm", level: 1)
        set("cross", level: 3)
        rig.said("sorry buddy")
        XCTAssertEqual(face(), "annoyed", "sorry is worth two steps")
        XCTAssertEqual(MoodOutput.value(mood, log()), "cross")

        // Sad has the same three steps, and its own faces.
        set("calm", level: 1)
        set("sad", level: 3)
        XCTAssertEqual(face(), "wounded")
        rig.said("good boy")
        XCTAssertEqual(MoodOutput.level(mood, log()), 2)
        XCTAssertEqual(face(), "sad")
        XCTAssertEqual(changes(harness).last?["message"]?.string, "\(creature) is less sad: sad now.")
        rig.wait(1000)
        rig.poke()
        rig.wait(1000)
        rig.poke()
        XCTAssertEqual(MoodOutput.level(mood, log()), 2, "pokes provoke cross, never sad")
        // It lifts a step every 10 minutes, then to calm.
        rig.wait(10 * minute)
        XCTAssertEqual(MoodOutput.level(mood, log()), 1)
        rig.wait(10 * minute)
        XCTAssertEqual(MoodOutput.value(mood, log()), "calm")
    }

    /// Sad at your own bad news, Boop has nothing to make up with you: a
    /// stroke eases it with no "I feel better". Rude words are another
    /// matter.
    func testYourSadNewsIsNoQuarrel() throws {
        for (words, quarrel) in [("my dog died", false), ("you are stupid", true)] {
            let (rig, harness, mood) = try rig()
            func log() -> LogView { harness.log.view(now: rig.now) }
            let said = rig.pipeline.said(words, by: .app, at: rig.now).recorded.first { $0.type == .said }
            harness.emit(Event.did("", for: said?.seq, action: mood.name, by: "brain", facts: ["from": "calm", "to": "sad"]))
            XCTAssertEqual(MoodOutput.level(mood, log()), quarrel ? 2 : 1, words)
            rig.wait(5000)
            let stroke = try XCTUnwrap(rig.pipeline.gesture("stroke", at: rig.now).recorded.first { $0.type == .gesture })
            if !quarrel {
                harness.emit(Event.did("", for: stroke.seq, action: mood.name, by: "brain", facts: ["from": "sad", "to": "calm"]))
            }
            let eased = MoodOutput.eased(mood, log(), at: stroke, cues: [.stroke], pack: .active)
            XCTAssertEqual(eased != nil, quarrel, words)
        }
    }

    /// Another agent's failed check shows in the row alone, so it's marked
    /// as it is logged and moves nothing; the front agent's provokes.
    func testAnotherAgentsCheckProvokesNothing() throws {
        let (rig, harness, _) = try rig()
        for id in ["a", "b"] { rig.send(.turnStart, session: id, project: id) }
        rig.wait(5000)
        let front = try XCTUnwrap(rig.core.watched(at: rig.now))
        for id in ["a", "b"] {
            rig.send(.activity, session: id, project: id, tool: "Bash", topic: "tests", failed: true, id: "t\(id)")
            let e = try XCTUnwrap(harness.log.events.last { $0.type == .tool && $0.phase == .end })
            let facts = try XCTUnwrap(harness.line(e.seq)?.facts), isFront = front.hasSuffix(id)
            XCTAssertEqual(facts[Core.elsewhere]?.bool == true, !isFront, id)
            XCTAssertEqual(MoodOutput.provocation(e, facts: facts) != nil, isFront, id)
            XCTAssertEqual(RulesDecision.read(e, facts: facts).cues.isEmpty, !isFront, id)
        }
    }

    /// Setup's lessons ask you for a tap, a press, and a tap on the practice
    /// request: each pleases Boop, however close together. Between them you
    /// may "tap a lot and I get grumpy", as the first one's card says, and
    /// a press too short to talk never counts.
    func testOnlyThePokesSetupAsksForNeverWear() throws {
        let (rig, harness, _) = try rig()
        var setup = Onboarding.Progress(act: .body)
        setup.body = .looking
        /// Pokes `count` times, as the board and the window would, and says
        /// whether each was asked for.
        func poke(button: Bool = false, _ count: Int = 1) throws -> [Bool] {
            var all: [Bool] = []
            for _ in 0..<count {
                rig.wait(2000)
                rig.core.asksForPokes = (setup.asks(button: false), setup.asks(button: true))
                rig.pipeline.poke(at: rig.now, touch: !button)
                _ = setup.tapped(boardFound: true, button: button)
                let e = try XCTUnwrap(harness.log.events.last { $0.type == .poke }), facts = try XCTUnwrap(harness.line(e.seq)?.facts)
                let read = RulesDecision.read(e, facts: facts), asked = facts["asked"]?.bool == true
                if asked {
                    XCTAssertNil(MoodOutput.provocation(e, facts: facts))
                    XCTAssertEqual(read.cues, [])
                    let brain = RulesDecision(seed: UInt64(rig.now), facts: { _ in facts }, mood: { _, _ in ("calm", 1) })
                    let face = try XCTUnwrap(brain.pickFace(read, mood: "calm", level: 1))
                    XCTAssertTrue(RulesDecision.glad.contains(face), face)
                }
                all.append(asked)
            }
            return all
        }
        func inARow() throws -> Int64? {
            let e = try XCTUnwrap(harness.log.events.last { $0.type == .poke })
            return harness.line(e.seq)?.facts["in_a_row"]?.int
        }
        var pokes = try poke()
        XCTAssertEqual(pokes, [true], "the tap that pairs it, the first lesson too")
        setup.move(to: .howTo)
        pokes = try poke(button: true)
        XCTAssertEqual(pokes, [true], "the second lesson")
        pokes = try poke(button: true)
        XCTAssertEqual(pokes, [true], "again, a moment before the practice request shows")
        setup.practiceUp = true
        pokes = try poke()
        XCTAssertEqual(pokes, [true], "the third")
        XCTAssertEqual(setup.lessons, [.tap, .button, .amber])
        pokes = try poke(button: true, 3)
        XCTAssertEqual(pokes, [true, true, true], "too short to talk")
        pokes = try poke(4)
        XCTAssertEqual(pokes, [false, false, false, false], "a lot of taps, that no lesson asked for")
        let row = try inARow()
        XCTAssertEqual(row, 4, "none of setup's own counted")
        XCTAssertTrue(setup.talked(heardWords: true))
        pokes = try poke(button: true)
        XCTAssertEqual(pokes, [false], "every lesson done")

        var again = Onboarding.Progress(act: .body)
        again.body = .looking
        _ = again.tapped(boardFound: true, button: false)
        again.move(to: .howTo)
        XCTAssertFalse(again.asks(button: false), "its card's words: tap a lot and I get grumpy")
        XCTAssertTrue(again.asks(button: true))
        again.move(to: .agents)
        XCTAssertFalse(again.asks(button: true))
    }

    /// Sad starts as strong as what hurt: rude words, an agent giving up
    /// or a very long turn failing at 2, anything else at 1. While an
    /// upset is above its first level, the mood question offers no way
    /// out but the map's.
    func testSadStartsAsStrongAsWhatHurt() throws {
        let said = { (words: String) in Event(at: 0, source: .device, type: .said, specificType: "said", data: ["words": .string(words)]) }
        XCTAssertEqual(MoodOutput.hurt(said("you are stupid"), facts: [:]), 2)
        XCTAssertEqual(MoodOutput.hurt(said("shh"), facts: [:]), 1)
        XCTAssertEqual(MoodOutput.hurt(said("my cat died"), facts: [:]), 1)
        let pack = CharacterPack.active
        XCTAssertEqual(MoodOutput.held(from: "cross", level: 1, cues: [], pack: pack), [])
        XCTAssertEqual(MoodOutput.held(from: "cross", level: 3, cues: [.stroke], pack: pack), ["calm", "happy", "focused", "proud"])
        XCTAssertEqual(MoodOutput.held(from: "cross", level: 2, cues: [.sorry], pack: pack), ["happy", "focused", "proud"], "sorry ends grumpy")
        XCTAssertEqual(MoodOutput.held(from: "cross", level: 2, cues: [.checkFailed], pack: pack), ["calm", "happy", "proud"])
        XCTAssertEqual(MoodOutput.held(from: "cross", level: 3, cues: [.checkFailed], pack: pack), ["calm", "happy", "focused", "proud"], "very cross, a failure is no way out")
        XCTAssertEqual(MoodOutput.held(from: "happy", level: 1, cues: [], pack: pack), [])
        let offered = MoodOutput.options(from: "sad", in: pack, held: MoodOutput.held(from: "sad", level: 3, cues: [.stroke], pack: pack))
        XCTAssertEqual(offered.map(\.name), ["sad", "cross", "lonely"])
        // What the Mac calls each level, and what it says to do.
        XCTAssertEqual((1...3).map { pack.title("cross", level: $0) }, ["A little cross", "Cross", "Very cross"])
        XCTAssertEqual((1...3).map { pack.title("sad", level: $0) }, ["A little sad", "Sad", "Hurt"])
        XCTAssertEqual(pack.title("happy"), "Happy")
        // The popover's header says the card's word, not the face's, which is what the status holds.
        XCTAssertEqual(["annoyed", "grumpy", "angry"].enumerated().map { pack.title($1, level: $0 + 1) }, ["A little cross", "Cross", "Very cross"])
        XCTAssertEqual([pack.title("wounded", level: 3), pack.title("calm")], ["Hurt", "Calm"])
        XCTAssertEqual(pack.named("Bob").hint("cross", level: 3, eased: true), "That helped a little. Keep going, or say sorry")
        XCTAssertNotEqual(pack.hint("cross", level: 1), pack.hint("cross", level: 3))
        XCTAssertEqual(pack.hint("happy", level: 1), pack.hint("happy"))
    }

    /// The brain turning it cross at something that provokes it starts it as cross
    /// as that was: the third poke in a row, at grumpy. Rude words, as its
    /// reply says they were, take it a level up.
    func testCrossStartsAsCrossAsWhatCausedIt() throws {
        let (rig, harness, mood) = try rig()
        func log() -> LogView { harness.log.view(now: rig.now) }
        var poke: Event?
        for _ in 0..<3 {
            poke = rig.pipeline.poke(at: rig.now).recorded.first { $0.type == .poke }
            rig.wait(1000)
        }
        XCTAssertEqual(MoodOutput.level(mood, log()), 1, "calm has no level")
        harness.emit(Event.did("\(creature)'s mood changed: calm → cross.", for: poke?.seq, action: mood.name, by: "brain",
                               facts: ["from": "calm", "to": "cross"]))
        XCTAssertEqual(MoodOutput.face(mood, log()), "grumpy")
        harness.emit(Event.did("", for: nil, action: MomentOutput.outputName, by: "brain", facts: ["reply": .string(MomentOutput.rudeReply)]))
        XCTAssertEqual(MoodOutput.face(mood, log()), "angry", "rude words")
    }

    /// The count each thing that provokes it carries, and the level it
    /// makes: pokes from the second in a row, shakes from the first, a
    /// check failing in a row, a failed turn.
    func testWhatProvokesAndHowMuch() {
        let poke = Event(at: 0, source: .device, type: .poke, specificType: "input")
        let shake = Event(at: 0, source: .device, type: .gesture, specificType: "shake")
        let check = Event(at: 0, source: .claude, type: .tool, phase: .end, specificType: "PostToolUseFailure")
        let failed = Event(at: 0, source: .claude, type: .turn, phase: .end, specificType: "StopFailure")
        XCTAssertNil(MoodOutput.provocation(poke, facts: ["in_a_row": 1]))
        XCTAssertEqual([2, 3, 4, 9].map { MoodOutput.provocation(poke, facts: ["in_a_row": .int($0)]) }, [1, 2, 3, 8])
        XCTAssertEqual([1, 2, 3, 4].map { MoodOutput.provocation(shake, facts: ["in_a_row": .int($0)]) }, [1, 1, 2, 3], "one shake counts, then as pokes")
        XCTAssertEqual([4, 5, 6].map { MoodOutput.provocation(poke, facts: ["in_a_row": .int($0)], played: 3) }, [1, 2, 3], "what it took as play counts for nothing")
        XCTAssertEqual(MoodOutput.provocation(shake, facts: ["in_a_row": 4], played: 3), 1)
        let red: [String: JSONValue] = ["result": "failed", "topic": "tests", "failed_before": 2]
        XCTAssertEqual(MoodOutput.provocation(check, facts: red), 2, "failed checks alone make it grumpy")
        XCTAssertEqual(MoodOutput.provocation(check, facts: red, level: 1), 2)
        XCTAssertNil(MoodOutput.provocation(check, facts: red, level: 2), "never angry, so the fix ends it")
        XCTAssertNil(MoodOutput.provocation(check, facts: ["result": "ok", "topic": "tests", "failed_before": 2]), "a pass")
        XCTAssertNil(MoodOutput.provocation(check, facts: ["result": "failed", "topic": "docs"]), "not a check")
        XCTAssertEqual(MoodOutput.provocation(failed, facts: ["outcome": "failed"]), 1)
        XCTAssertNil(MoodOutput.provocation(failed, facts: ["outcome": "done"]))
        // Entering: the count itself. In it: a level up, or the count if more.
        XCTAssertEqual([1, 2, 3, 8].map { MoodOutput.provoked(nil, by: $0, of: 3) }, [1, 2, 3, 3])
        XCTAssertEqual([1, 2, 3].map { MoodOutput.provoked($0, by: 1, of: 3) }, [2, 3, 3])
        XCTAssertEqual(MoodOutput.provoked(1, by: 3, of: 3), 3)
        XCTAssertEqual(Touch.allCases.filter(\.soothes), [.stroke, .hold, .swipe])
    }
}
