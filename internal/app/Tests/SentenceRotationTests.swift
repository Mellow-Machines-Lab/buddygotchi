import MellowHarness
import XCTest
@testable import BoopKit

/// The real pack's recorded lines, as the output queues them for the board.
@MainActor final class SentenceRotationTests: XCTestCase {
    func testRecordedReactionMenu() throws {
        try requirePack("boop")
        for kind in Runtime.ReactionPreview.allCases {
            let count = kind == .welcome ? 6 : 4
            var seen = Set<String>()
            for index in 0..<count {
                let m = try XCTUnwrap(kind.moment(at: index, in: .active))
                let take = try XCTUnwrap(m.say?.takes.first)
                XCTAssertTrue(take.moods.contains("happy"))
                XCTAssertTrue(seen.insert(take.id).inserted)
                XCTAssertNil(m.who)
                XCTAssertEqual(m.name, kind == .finish ? "task_complete" : "react")
                if kind != .finish { XCTAssertTrue(m.clip?.hasPrefix(kind == .welcome ? "greet-" : "ack-") == true) }
            }
            XCTAssertEqual(kind.moment(at: count, in: .active), kind.moment(at: 0, in: .active))
        }
    }

    private func sentence(_ rig: InviteRig, _ event: Event, _ facts: [String: JSONValue], face: String = "happy") throws -> String {
        rig.sent = []
        rig.run(event, facts, face: face)
        let takes = rig.sent.flatMap { $0.say?.takes ?? [] }
        XCTAssertEqual(takes.count, 1)
        let take = try XCTUnwrap(takes.first)
        XCTAssertEqual(take.part, .sentence)
        XCTAssertTrue(take.moods.contains(face))
        return take.meaning
    }

    func testTimedHellosRotateWithEverydayOnes() throws {
        try requirePack("boop")
        let plain: Set<String> = ["back.youre-back", "back.there-you-are"]
        let cases: [(Int64, String?)] = [(10, "back.already"), (14, "back.already"), (15, nil), (59, nil),
                                         (60, "back.missed-you"), (1439, "back.missed-you"), (1440, "back.days")]
        for (minutes, special) in cases {
            let rig = InviteRig()
            var facts = RemarksTests().back(minutes: minutes)
            facts[TranscriptView.firstTodayFact] = true  // the first of the day: it says its line (`MomentRule.backSpeaks`)
            let allowed = Asides.pool(RuntimeTests.steering.signs, moment: Asides.back, slot: .back, facts: facts,
                                      mood: "calm", swears: false, quiet: false,
                                      voiced: { Voice.has(.sentence, meaning: $0, face: "happy") })
            let expected = Set(allowed.compactMap(\.take))
            XCTAssertEqual(expected.filter { $0.hasPrefix("back.") }, plain.union(special.map { [$0] } ?? []))
            let words = try (0..<12).map { _ in
                try sentence(rig, RemarksTests.cameBack(), facts)
            }
            XCTAssertTrue(Set(words).isSubset(of: expected), "\(minutes) minutes")
            XCTAssertEqual(Set(words).count, words.count, "\(minutes) minutes")
            XCTAssertEqual(rig.sent.count, 1)
            XCTAssertNil(rig.sent.first?.sign)
        }
    }

    func testARecordedRemarkAndAnAsideShareTheirHistory() throws {
        try requirePack("boop")
        let rig = RemarksTests().rig()
        let event = RemarksTests.cameBack()
        let away = RemarksTests().back(minutes: 150)
        try XCTAssertEqual(try sentence(rig, event, away), "back.missed-you")
        try XCTAssertNotEqual(try sentence(rig, event, away), "back.missed-you")
        XCTAssertEqual(rig.sent.first?.sign, "missed you")
        rig.react.remarking = nil
        try XCTAssertNotEqual(try sentence(rig, event, away), "back.missed-you")
    }

    func testInterleavedWinsAndHellosKeepTheirOwnHistory() throws {
        try requirePack("boop")
        let rig = InviteRig()
        let away = RemarksTests().back(minutes: 90)
        var greetings: Set<String> = []
        for _ in 0..<3 {
            greetings.insert(try sentence(rig, RemarksTests.cameBack(), away))
            var wins: [String] = []
            for _ in 0...MomentOutput.recentSays {
                // A very long win: a routine one never says a sentence (`Asides.routine`).
                let word = try sentence(rig, AsidesTests.finish, AsidesTests().win(minutes: 20))
                XCTAssertTrue(RuntimeTests.steering.signs.contains {
                    $0.tags.starts(with: ["aside", "win"]) && $0.take == word
                })
                XCTAssertEqual(rig.sent.first?.outcome, "success")
                XCTAssertEqual(rig.sent.last?.behindFinish, true)
                XCTAssertTrue(rig.sent.last?.sign?.lowercased().contains("buddygotchi") == true)
                XCTAssertNotEqual(word, wins.last)
                wins.append(word)
            }
            XCTAssertGreaterThan(Set(wins).count, 1)
        }
        XCTAssertEqual(greetings.count, 3)
    }

    func testWinsKeepTheRemarkButRotateAfterHearingIt() throws {
        try requirePack("boop")
        let rig = RemarksTests().rig()
        let facts = AsidesTests().win(minutes: 2)
        let first = try sentence(rig, AsidesTests.finish, facts)
        XCTAssertEqual(first, "win.quick")
        rig.sent = []
        rig.run(AsidesTests.finish, facts, face: "proud")
        let next = try XCTUnwrap(rig.sent.first?.say?.takes.last)
        XCTAssertNotEqual(next.meaning, "win.quick")
        XCTAssertTrue(next.moods.contains("proud"))
        XCTAssertEqual(rig.sent.last?.sign, "that was fast")

        var late = RemarksTests.kept
        late.days[late.days.count - 1].spoken = 100_000
        let faded = RemarksTests().rig(late)
        faded.run(AsidesTests.finish, facts)
        XCTAssertEqual(faded.sent.first?.say?.takes.map(\.meaning), ["win"], "the recorded remark gives way to a short word")
        XCTAssertEqual(faded.sent.last?.sign, "that was fast")
    }

    func testLiftedAndWokenRotateOnlyAmongTheFacesRecordings() throws {
        try requirePack("boop")
        let rig = InviteRig()
        for asleep in [false, true] {
            var phrases: Set<String> = []
            for i in 0..<8 {
                let t = Int64(i + (asleep ? 10 : 1)) * 3_700_000
                let pickup = Event(at: t, source: .device, type: .gesture, specificType: "pickup")
                let id = try sentence(rig, pickup, ["asleep": .bool(asleep)], face: "curious")
                let moment = asleep ? Asides.woken : Asides.lifted
                XCTAssertTrue(RuntimeTests.steering.signs.contains { $0.tags == ["aside", moment] && $0.take == id })
                XCTAssertTrue(phrases.insert(id).inserted)
            }
        }
    }

    func testSelectionsAcrossLaunchesKeepBorrowedPhrasesApart() throws {
        try requirePack("boop")
        let rig = InviteRig(), log = Transcript.log()
        let first = try XCTUnwrap(Take.all.first { $0.id.hasPrefix("sentence.globe.back.") && $0.moods.contains("happy") })
        let past = Event.did("Greeted.", for: nil, action: MomentOutput.outputName, by: "brain",
                             facts: ["takes": .array([.string(first.id)]), "skit": "back"], at: 100)
        _ = log.append(past, now: 100)
        rig.react.recall(log.view(now: 200))
        for i in 0..<6 {
            let id = i.isMultiple(of: 2)
                ? try sentence(rig, RemarksTests.cameBack(), RemarksTests().back(minutes: 20).merging([TranscriptView.firstTodayFact: true]) { a, _ in a })
                : try sentence(rig, AsidesTests.finish, AsidesTests().win(minutes: 20))
            XCTAssertTrue(Voice.ordinary(id))
            for take in rig.sent.flatMap({ $0.say?.takes ?? [] }) {
                XCTAssertFalse(Voice.borrowed(take.id))
            }
        }
        var rng = SplitMix64(seed: 15)
        for _ in 0..<40 {
            let word = try XCTUnwrap(Voice.take(.reply, meaning: "no", kind: .word, face: "annoyed", resting: true, rng: &rng))
            XCTAssertFalse(Voice.borrowed(word.id))
            if let lead = Voice.lead(before: word, face: "annoyed", resting: true, rng: &rng) {
                XCTAssertFalse(Voice.borrowed(lead.id))
            }
        }
    }

    func testAddedRecordingsDoNotCrowdOutOrdinarySigns() throws {
        let signs = [TaggedLine(tags: ["aside", "win"], text: "Done."),
                     TaggedLine(tags: ["aside", "win"], text: "Again.", take: "mix.win.a"),
                     TaggedLine(tags: ["aside", "win"], text: "Again.", take: "globe.win.b")]
        func pool(_ rows: [TaggedLine], voiced: Bool) -> [String] {
            Asides.pool(rows, moment: "win", slot: .doneLong, facts: [:], mood: "happy", swears: false,
                        quiet: false, voiced: { _ in voiced }).map(\.text)
        }
        XCTAssertEqual(pool(signs, voiced: false), ["Done."])
        XCTAssertEqual(pool(signs, voiced: true), ["Again.", "Again."])
        XCTAssertEqual(pool([signs[1]], voiced: false), ["Again."])
    }

    func testShortWorkGetsOneWordWithoutInvitingOrRepeating() throws {
        try requirePack("boop")
        let rig = InviteRig()
        rig.inviting()
        rig.react.address = { (.majesty, .always) }
        var words = Set<String>()
        for ms: Int64 in [1000, 9999, 10_000, 59_999] {
            var facts = AsidesTests().win(minutes: 0)
            facts["length_ms"] = .int(ms)
            facts["length"] = .string(Band.length(ms: ms))
            rig.sent = []
            let record = try XCTUnwrap(rig.run(AsidesTests.finish, facts, face: "none"))
            XCTAssertEqual(rig.sent.count, 1)
            let finish = try XCTUnwrap(rig.sent.first)
            XCTAssertEqual(finish.outcome, "success")
            XCTAssertNil(finish.invite)
            XCTAssertNil(record.facts["skit"])
            let word = try XCTUnwrap(finish.say?.takes.first)
            XCTAssertEqual(finish.say?.takes.count, 1)
            XCTAssertEqual(word.meaning, "win")
            XCTAssertEqual(word.kind, .word)
            let face = try XCTUnwrap(finish.mood)
            XCTAssertTrue(word.moods.contains(face))
            XCTAssertTrue(words.insert(word.text).inserted)
            XCTAssertEqual(record.facts["takes"], .array([.string(word.id)]))
        }
    }

    func testShortWorkHonoursSilenceAndBlockedReactions() throws {
        try requirePack("boop")
        let rig = InviteRig(), short = AsidesTests().win(minutes: 0)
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
        try requirePack("boop")
        let rig = InviteRig()
        let cases: [[String: JSONValue]] = [["outcome": "failed"], ["outcome": "stopped"], ["mode": "chat"],
                                            ["message": ["kind": "question"]], ["message": ["kind": "stuck"]],
                                            ["reacted_to_fix": true]]
        for changes in cases {
            rig.sent = []
            let facts = AsidesTests().win().merging(changes) { _, new in new }
            rig.run(AsidesTests.finish, facts)
            XCTAssertFalse(rig.sent.flatMap { $0.say?.takes ?? [] }.contains {
                $0.meaning.hasPrefix("win.") || $0.meaning.contains(".win.") || $0.meaning == "win"
            })
        }
        rig.talk = .quiet
        rig.sent = []
        rig.run(AsidesTests.finish, AsidesTests().win())
        rig.run(RemarksTests.cameBack(), RemarksTests().back(minutes: 60))
        XCTAssertTrue(rig.sent.flatMap { $0.say?.takes ?? [] }.isEmpty)
    }
}
