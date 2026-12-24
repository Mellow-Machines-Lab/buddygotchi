import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

@MainActor final class AddressTests: XCTestCase {
    /// A soul's `calls` is a title the pack has takes for, and Classic,
    /// which Standard talks in, calls you nothing.
    func testTheSoulPicksTheTitle() throws {
        try requirePack("boop")
        let steering = try Steering(directory: CharacterPack.active.directory.appendingPathComponent("steering"))
        XCTAssertNil(steering.soul(nil).calls)
        XCTAssertEqual(steering.soul("gentle").calls, .bestie)
        for soul in steering.souls {
            if let title = soul.calls { XCTAssertTrue(AddressTitle.available.contains(title), soul.id) }
            XCTAssertFalse(soul.sample.isEmpty, soul.id)
            XCTAssertTrue(CharacterPack.active.moods.contains { $0.id == soul.face }, soul.id)
        }
        XCTAssertEqual(AddressTitle.majesty.title, "Your Majesty")
        XCTAssertEqual(AddressTitle.myMan.title, "My Man")
        XCTAssertEqual(AddressTitle.bigDawg.title, "Big Dawg")
    }

    func testAllThreeLinesInEverySpeakingFace() throws {
        try requirePack("boop")
        let faces = CharacterPack.active.moods.map(\.id) + ["smug", "silent_scream", "faint"]
        XCTAssertEqual(AddressTitle.available, [.majesty, .boss, .bro, .bruh, .myMan, .master, .captain, .bestie])
        func line(_ title: AddressTitle, _ purpose: Purpose, _ facts: Set<Fact>, _ face: String) -> Recording? {
            var rng = SplitMix64(seed: 1)
            return RecordingSearch.find(Wish(purpose: purpose, length: .long, facts: facts, face: face, title: title), rng: &rng)?.take
        }
        var ids = Set<String>()
        for title in AddressTitle.available {
            for face in faces {
                for (purpose, facts) in [(Purpose.greet, [Fact.youBack]), (.thanks, [.answered, .answeredQuick]), (.report, [.finished])] {
                    let take = try XCTUnwrap(line(title, purpose, Set(facts), face), "\(title) \(purpose) \(face)")
                    XCTAssertTrue(take.text.contains(title.title), take.text)
                    XCTAssertTrue(ids.insert(take.id).inserted)
                    XCTAssertEqual(take.moods, [face])
                }
            }
        }
        XCTAssertEqual(ids.count, 528)
        XCTAssertNil(line(.chief, .greet, [.youBack], "happy"), "a title it has no takes for")
        XCTAssertNil(line(.boss, .greet, [.youBack], "side_eye"))
    }

    func testItsNowAndThenAndNeverTwiceRunning() throws {
        try requirePack("boop")
        var picker = AddressRotation(seed: 254)
        var last = false, count = 0
        for _ in 0..<100 {
            let hit = picker.uses(.majesty)
            XCTAssertFalse(hit && last)
            last = hit
            if hit { count += 1 }
        }
        XCTAssertTrue((20...45).contains(count))
    }

    func testWholeMomentUsesOneTakeAndKeepsTheOriginalGesture() throws {
        try requirePack("boop")
        let rig = InviteRig()
        rig.react.address = { .majesty }
        rig.react.addresses = .init(seed: 0, often: 100)
        let back = RemarksTests.cameBack(), away = RemarksTests().back(minutes: 90)
        rig.run(back, away, face: "happy")
        XCTAssertEqual(rig.sent.flatMap { $0.say?.takes.map(\.id) ?? [] }, ["sentence.address.majesty.welcome__happy"])
        XCTAssertNotNil(rig.sent.first?.say)
        rig.sent = []
        rig.react.addresses = .init(seed: 0, often: 100)  // each on its own: never twice running
        let end = Event(at: 5000, source: .codex, type: .needsYou, phase: .end, specificType: "needs_you", session: "s1",
                        data: ["agent": "codex", "outcome": "done"])
        rig.run(end, ["quick": true], face: "pleased")
        XCTAssertEqual(rig.sent.first?.say?.takes.first?.id, "sentence.address.majesty.thanks__pleased")
        XCTAssertTrue(rig.sent.first?.clip?.hasPrefix("ack-") == true)
        rig.sent = []
        rig.react.addresses = .init(seed: 0, often: 100)  // each on its own: never twice running
        rig.run(AsidesTests.finish, AsidesTests().win(), face: "proud")
        XCTAssertEqual(rig.sent.flatMap { $0.say?.takes.map(\.id) ?? [] }, ["sentence.address.majesty.finish__proud"])
        XCTAssertEqual(rig.sent.first?.outcome, "success")
        XCTAssertNil(rig.sent.first?.sign, "said once, so the finish keeps its own sign")
    }

    func testQuietCallsFailuresAndDeclinedSpeech() throws {
        try requirePack("boop")
        let rig = InviteRig()
        rig.inviting()
        rig.react.address = { .majesty }
        rig.react.addresses = .init(seed: 0, often: 100)
        rig.talk = .quiet
        rig.run(AsidesTests.finish, AsidesTests().win())
        rig.talk = .normal
        rig.onCall = true
        rig.run(RemarksTests.cameBack(), RemarksTests().back(minutes: 90))
        rig.onCall = false
        rig.run(AsidesTests.finish, AsidesTests().failed())
        rig.blocked = "needs you"
        rig.run(AsidesTests.finish, AsidesTests().win())
        XCTAssertFalse(rig.sent.flatMap { $0.say?.takes ?? [] }.contains { $0.meaning.hasPrefix("address.") })
        let live = InviteRig()
        live.react.macQuiet = { true }
        live.react.address = { .majesty }
        live.react.addresses = .init(seed: 0, often: 100)
        live.run(RemarksTests.cameBack(), RemarksTests().back(minutes: 90))
        XCTAssertFalse(live.sent.flatMap { $0.say?.takes ?? [] }.contains { $0.meaning.hasPrefix("address.") })
    }
}
