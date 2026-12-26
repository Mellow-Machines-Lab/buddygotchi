import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

/// What Boop says aloud at a Moment, through the output that queues it for
/// the board (`MomentOutput`, `LineRoom`, `RecordingSearch`). On Boop's own
/// voice.
@MainActor final class SentencesTests: XCTestCase {
    typealias Facts = [String: JSONValue]

    func rig(talk: Talk = .normal, remarks: Bool = false) -> InviteRig {
        let rig = InviteRig()
        rig.talk = talk
        if remarks {
            let normals = RemarksTests.kept
            rig.react.remarking = MomentOutput.Remarking(normals: { normals }, minutes: { Int($0 / 60_000) % 1440 })
        }
        return rig
    }

    /// The one take said at `event`. Each run is rested: a routine moment
    /// speaks again at once (`Asides.routineSays`), so the rotation shows.
    private func said(_ rig: InviteRig, _ event: Event, _ facts: Facts, face: String = "happy") throws -> Recording {
        rig.sent = []
        rig.react.lastRoutineSaidAt = nil
        rig.react.lastSaidAt = nil
        rig.run(event, facts, face: face)
        let takes = rig.sent.flatMap { $0.say?.takes ?? [] }
        XCTAssertEqual(takes.count, 1, "said whole, no sound before it")
        let take = try XCTUnwrap(takes.first)
        XCTAssertTrue(take.moods.contains(face), take.id)
        return take
    }

    static var check: Event { AsidesTests.check }
    func win() -> Facts { AsidesTests().win() }
    func tests(_ result: String, before: Int64, topic: String = "tests") -> Facts { AsidesTests().check(result, before: before, topic: topic) }

    /// A win says a line of its own, whole, and once: with the Mac quiet the
    /// sign has the words instead. The record keeps what was wished.
    func testAWinIsSaidWhole() throws {
        let rig = rig()
        let result = try XCTUnwrap(rig.run(AsidesTests.finish, win(), face: "proud"))
        let said = try XCTUnwrap(rig.sent.first?.say?.takes.first)
        XCTAssertEqual(said.kind, .phrase)
        XCTAssertTrue(said.says(.finished), said.text)
        XCTAssertNil(rig.sent.last?.sign, "said once")
        XCTAssertEqual(result.facts["takes"], .array([.string(said.id)]))
        let wish = try XCTUnwrap(result.facts["wish"]?.string)
        XCTAssertTrue(wish.hasSuffix(", long"), wish)
        let muted = self.rig()
        muted.react.macQuiet = { true }
        muted.run(AsidesTests.finish, win(), face: "proud")
        XCTAssertEqual(muted.sent.flatMap { $0.say?.takes ?? [] }, [])
        XCTAssertNotNil(muted.sent.last?.sign)
    }

    /// The answers choose the kind of line: what it's for and how long. No
    /// answer gets past the room: a short win stays a word.
    func testTheAnswersChooseTheKindOfLine() throws {
        func say(_ purpose: String, _ length: String, _ facts: Facts) -> Recording? {
            let rig = rig()
            rig.facts = facts
            let answers = [MomentOutput.emotionKey: "happy", Decision.purpose.key: purpose, Decision.length.key: length]
            rig.react.run(answers.mapValues { Answer(choice: $0, probabilities: [$0: 1]) }, now: AsidesTests.finish, log: Transcript.log().view(now: 1000))
            return rig.sent.first?.say?.takes.last
        }
        for purpose in [Purpose.cheer, .report, .tease, .brag] {
            let take = try XCTUnwrap(say(purpose.rawValue, "long", win()))
            XCTAssertTrue(LabelledRecording.byFact(.active).values.joined().contains { $0.take == take && $0.label.purpose == purpose }, "\(purpose): \(take.text)")
        }
        XCTAssertEqual(say("cheer", "short", win())?.kind, .word)
        XCTAssertNil(say("nothing", "long", win()), "it may keep quiet")
        XCTAssertNotEqual(say("cheer", "long", AsidesTests().win(minutes: 0))?.kind, .phrase, "a short turn's room is a word")
        XCTAssertNotNil(say("gloat", "enormous", win()), "an answer nobody offered: the rules' own")
    }

    /// Hellos fit how long you were away, and take turns.
    func testHellosFitHowLongYouWereAway() throws {
        for (minutes, wrong) in [(10, [Fact.awayHour, .awayDays]), (30, [.awayShort, .awayHour, .awayDays]), (200, [.awayShort, .awayDays]),
                                 (3000, [.awayShort, .awayHour])] as [(Int64, [Fact])] {
            let rig = rig(), facts = RemarksTests().back(minutes: minutes)
            let words = try (0..<8).map { _ in try said(rig, RemarksTests.cameBack(), facts) }
            XCTAssertEqual(Set(words.map(\.text)).count, 8, "\(minutes) minutes")
            for take in words {
                XCTAssertTrue(take.says(.youBack), take.text)
                XCTAssertTrue(wrong.allSatisfy { !take.says($0) }, "\(minutes) minutes: \(take.text)")
            }
            XCTAssertNil(rig.sent.first?.sign)
        }
    }

    /// Wins and hellos in turn: neither says its last line again.
    func testNothingComesBackSoon() throws {
        let rig = rig()
        var all: [String] = []
        for _ in 0..<6 {
            try all.append(said(rig, RemarksTests.cameBack(), RemarksTests().back(minutes: 90)).text)
            try all.append(said(rig, AsidesTests.finish, AsidesTests().win(minutes: 2)).text)
            XCTAssertEqual(rig.sent.first?.outcome, .success)
        }
        XCTAssertEqual(Set(all).count, all.count, "\(all)")
    }

    /// A push that went out has a line of its own, once in half an hour,
    /// and the turn that ends with it says nothing more, even a big one.
    func testAPushIsSaidOnceAndNotAgainAtItsFinish() throws {
        let rig = rig()
        func push(_ minute: Int64) -> [Recording] {
            var e = Event(at: minute * 60_000, source: .claude, type: .act, phase: .end, specificType: "push", data: ["passed": true])
            e.seq = Int(minute) + 1
            rig.sent = []
            rig.run(e, ["act": "push"], face: "proud")
            XCTAssertFalse(rig.sent.isEmpty, "each has its cheer")
            return rig.sent.flatMap { $0.say?.takes ?? [] }
        }
        let said = push(1)
        XCTAssertEqual(said.map { $0.says(.shipped) }, [true])
        rig.sent = []
        var end = AsidesTests.finish
        end.at = 80_000
        rig.run(end, win().merging(["reacted_to_push": true]) { $1 }, face: "proud")
        XCTAssertFalse(rig.sent.isEmpty, "the big finish keeps its party")
        XCTAssertEqual(rig.sent.flatMap { $0.say?.takes ?? [] }, [], "without a second line")
        XCTAssertEqual(push(20), [], "nor does each push shout")
        XCTAssertEqual(push(32).count, 1)
    }

    /// A quick win's one word comes now and then: not within ten minutes of
    /// anything Boop said.
    func testAQuickWinsWordRests() throws {
        let rig = rig()
        var end = AsidesTests.finish
        let words = [1, 4, 8, 12, 15].map { (minute: Int64) -> Int in
            end.at = minute * 60_000
            rig.sent = []
            rig.run(end, AsidesTests().win(minutes: 0), face: "happy")
            return rig.sent.flatMap { $0.say?.takes ?? [] }.count
        }
        XCTAssertEqual(words, [1, 0, 0, 1, 0])
    }

    /// What it said before a launch counts too: no other language again soon.
    func testALaunchKeepsBorrowedPhrasesApart() throws {
        let rig = rig(), log = Transcript.log()
        let first = try XCTUnwrap(Recording.all.first { $0.id.hasPrefix("sentence.globe.back.") && $0.moods.contains("happy") })
        _ = log.append(Event.did("Greeted.", for: nil, action: MomentOutput.outputName, by: "brain",
                                 facts: ["takes": .array([.string(first.id)]), "skit": "back"], at: 100), now: 100)
        rig.react.recall(log.view(now: 200))
        for _ in 0..<5 {
            try XCTAssertFalse(Voice.borrowed(said(rig, RemarksTests.cameBack(), RemarksTests().back(minutes: 20)).id))
        }
    }

    /// Picked up, or woken: a sentence of its own, never the same twice.
    func testLiftedAndWokenHaveTheirOwnLines() throws {
        let rig = rig()
        for asleep in [false, true] {
            var phrases: Set<String> = []
            for i in 0..<6 {
                let pickup = Event(at: Int64(i + (asleep ? 10 : 1)) * 3_700_000, source: .device, type: .gesture, specificType: "pickup")
                let take = try said(rig, pickup, ["asleep": .bool(asleep)], face: "curious")
                XCTAssertTrue(take.says(asleep ? .woken : .lifted), take.text)
                XCTAssertTrue(phrases.insert(take.text).inserted, take.text)
            }
        }
    }

    /// A line that names a check is said only for that check. A first or
    /// second failed check is routine: within 30 minutes of a routine
    /// moment that spoke, its aside shows in silence.
    func testACheckSaysItsOwnLine() throws {
        for (topic, other) in [("tests", Subject.build), ("build", .tests)] {
            let rig = rig()
            let take = try said(rig, Self.check, tests("failed", before: 0, topic: topic), face: "determined")
            XCTAssertTrue(take.says(.checkFailed), take.text)
            XCTAssertFalse(LabelledRecording.byFact(.active).values.joined().contains { $0.take == take && $0.label.subject == other }, take.text)
            XCTAssertNil(rig.sent.first?.sign, "said once, in the bubble")
            rig.sent = []
            rig.run(Self.check, tests("failed", before: 0, topic: topic), face: "determined")
            XCTAssertEqual(rig.sent.first?.say?.takes ?? [], [], "\(topic), resting: text only")
            XCTAssertNotNil(rig.sent.first?.sign)
            XCTAssertEqual(rig.sent.first?.low, true)
        }
        let rig = rig()
        rig.run(Self.check, tests("failed", before: 0, topic: "build"), face: "happy")
        XCTAssertEqual(rig.sent.first?.say?.takes ?? [], [], "a bright face's failure: text only")
        XCTAssertNotNil(rig.sent.first?.sign)
    }

    /// A remark whose line names a recorded sentence says it, then not again
    /// soon: its text is held up instead. On a faded day it gives way
    /// to a short word.
    func testARemarkSaysItsSentence() throws {
        let rig = rig(remarks: true), facts = AsidesTests().win(minutes: 2)
        try XCTAssertEqual(said(rig, AsidesTests.finish, facts).meaning, "win.quick")
        XCTAssertNil(rig.sent.last?.sign, "said once, in the bubble: the sign names the turn")
        rig.sent = []
        rig.react.lastRoutineSaidAt = nil
        rig.run(AsidesTests.finish, facts, face: "proud")
        XCTAssertNotEqual(rig.sent.first?.say?.takes.last?.meaning, "win.quick")
        XCTAssertEqual(rig.sent.last?.sign, "that was fast")
        var late = RemarksTests.kept
        late.days[late.days.count - 1].spoken = 100_000
        let faded = RemarksTests().rig(late)
        faded.run(AsidesTests.finish, facts)
        XCTAssertEqual(faded.sent.first?.say?.takes.map(\.id) ?? [], [], "the remark gives way to its sign")
        XCTAssertEqual(faded.sent.last?.sign, "that was fast")
    }

    /// Short work gets one word, with no high five, and not the same again.
    func testShortWorkGetsOneWordWithoutInvitingOrRepeating() throws {
        let rig = rig()
        rig.inviting()
        rig.react.address = { .majesty }
        rig.react.addresses = .init(seed: 0, often: 100)
        var words = Set<String>()
        for ms: Int64 in [1000, 9999, 10_000, 59_999] {
            var facts = AsidesTests().win(minutes: 0)
            facts["length_ms"] = .int(ms)
            facts["length"] = .string(Band.length(ms: ms))
            rig.sent = []
            rig.react.lastSaidAt = nil
            let record = try XCTUnwrap(rig.run(AsidesTests.finish, facts, face: "none"))
            XCTAssertEqual(rig.sent.count, 1)
            let finish = try XCTUnwrap(rig.sent.first)
            XCTAssertEqual(finish.outcome, .success)
            XCTAssertNil(finish.invite)
            XCTAssertNil(record.facts["skit"])
            let word = try XCTUnwrap(finish.say?.takes.first)
            XCTAssertEqual(finish.say?.takes.count, 1)
            XCTAssertTrue(word.says(.finished) && word.kind == .word, word.id)
            try XCTAssertTrue(word.moods.contains(XCTUnwrap(finish.mood)))
            XCTAssertTrue(words.insert(word.text).inserted)
            XCTAssertEqual(record.facts["takes"], .array([.string(word.id)]))
        }
    }

    func testShortWorkHonoursSilenceAndBlockedReactions() throws {
        let rig = rig(), short = AsidesTests().win(minutes: 0)
        rig.inviting()
        rig.blocked = "needs you"
        rig.run(AsidesTests.finish, short)
        XCTAssertTrue(rig.sent.isEmpty)
        rig.blocked = nil
        rig.onCall = true
        rig.run(AsidesTests.finish, short)
        rig.onCall = false
        rig.talk = .quiet
        rig.run(AsidesTests.finish, short)
        XCTAssertEqual(rig.sent.count, 2)
        XCTAssertTrue(rig.sent.flatMap { $0.say?.takes ?? [] }.isEmpty)
    }

    func testNoWinForChatQuestionsErrorsOrEchoes() throws {
        let rig = rig()
        let cases: [Facts] = [["outcome": "failed"], ["outcome": "stopped"], ["mode": "chat"], ["message": ["kind": "question"]],
                              ["message": ["kind": "stuck"]], ["reacted_to_fix": true]]
        for changes in cases {
            rig.sent = []
            rig.run(AsidesTests.finish, win().merging(changes) { _, new in new })
            XCTAssertFalse(rig.sent.flatMap { $0.say?.takes ?? [] }.contains { $0.says(.finished) }, "\(changes)")
        }
        rig.talk = .quiet
        rig.sent = []
        rig.run(AsidesTests.finish, win())
        rig.run(RemarksTests.cameBack(), RemarksTests().back(minutes: 60))
        XCTAssertTrue(rig.sent.flatMap { $0.say?.takes ?? [] }.isEmpty)
    }

    /// You back in the middle of the day, after a short away, is routine:
    /// its line now and then, the move alone in between.
    func testARoutineBackGreetsInSilence() throws {
        let facts = RemarksTests().back(minutes: 20)
        XCTAssertFalse(MomentRule.backSpeaks(facts))
        let rig = rig()
        try XCTAssertTrue(said(rig, RemarksTests.cameBack(), facts).says(.youBack), "rested: its line")
        rig.sent = []
        rig.run(RemarksTests.cameBack(), facts, face: "happy")
        XCTAssertEqual(rig.sent.first?.say?.takes ?? [], [], "resting: it greets, and says nothing")
        XCTAssertTrue(MomentRule.backSpeaks(["away_ms": .int(MomentRule.longAwayMs)]), "after a long away it says so")
    }

    /// Quiet, a call (the board keeps quiet) and swearing gate as ever.
    func testTheGatesHold() throws {
        let quiet = rig(talk: .quiet)
        quiet.run(Self.check, tests("failed", before: 0), face: "determined")
        XCTAssertEqual(quiet.sent.first?.say?.takes ?? [], [])
        XCTAssertNil(quiet.sent.first?.sign)
        let call = rig()
        call.react = MomentOutput(queue: { m, _ in call.sent.append(m) }, blocked: { nil }, speaks: { false }, pack: call.pack,
                                  signs: RuntimeTests.steering.signs, line: { _ in Line("", facts: call.facts) })
        call.run(AsidesTests.finish, win(), face: "happy")
        XCTAssertTrue(call.sent.allSatisfy { $0.say?.takes.isEmpty ?? true }, "a board that doesn't speak says nothing")
        // No swear: an upset sentence, never a swear row's.
        let upset = rig()
        upset.run(AsidesTests.finish, AsidesTests().failed(), face: "sad")
        let said = try XCTUnwrap(upset.sent.first?.say?.takes.first)
        XCTAssertTrue(said.says(.failed) && said.kind != .swear && !said.says(.swears), said.id)
        XCTAssertNil(upset.sent.last?.sign, "said once, in the bubble")
    }

    /// A settings file from the spoken modes still loads: their keys are
    /// ignored, and nothing else changes.
    func testOldSettingsWithAVoiceStillLoad() throws {
        let old = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"talk":"quiet","volume":3,"voice":"cloud","cloudVoice":{"voice":"nova"}}"#.utf8))
        XCTAssertEqual(old.tier, .standard)
        XCTAssertEqual(old.volume, 3)
        let written = String(decoding: try JSONEncoder().encode(old), as: UTF8.self)
        XCTAssertFalse(written.contains("oice"))
    }
}
