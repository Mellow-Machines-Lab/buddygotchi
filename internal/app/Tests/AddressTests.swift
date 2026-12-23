import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

@MainActor final class AddressTests: XCTestCase {
    func testOldSettingsOffAndTitleSurvivesRelaunch() throws {
        let load = { try JSONDecoder().decode(AppSettings.self, from: Data($0.utf8)) } as (String) throws -> AppSettings
        let old = try load("{}")
        XCTAssertNil(old.addressTitle)
        let bad = try load(#"{"addressTitle":"unknown","addressFrequency":3,"volume":3}"#)
        XCTAssertNil(bad.addressTitle)
        XCTAssertEqual(bad.addressFrequency, .sometimes)
        XCTAssertEqual(bad.volume, 3)
        var s = AppSettings()
        s.addressTitle = .majesty
        s.addressFrequency = .always
        let roundTrip = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(roundTrip, s)
        XCTAssertEqual(s.addressTitle?.title, "Your Majesty")
        XCTAssertEqual(AddressTitle.myMan.title, "My Man")
        XCTAssertEqual(AddressTitle.bigDawg.title, "Big Dawg")
    }

    func testAllThreeLinesInEverySpeakingFace() throws {
        try requirePack("boop")
        let faces = CharacterPack.active.moods.map(\.id) + ["smug", "silent_scream", "faint"]
        var ids = Set<String>()
        XCTAssertEqual(AddressTitle.available, [.majesty, .boss, .bro, .bruh, .myMan, .master, .captain, .bestie])
        XCTAssertNil(Voice.address(.chief, at: .welcome, face: "happy", in: .active))
        for title in AddressTitle.available {
            for face in faces {
                var words = Set<String>()
                for purpose in Voice.AddressMoment.allCases {
                    let line = try XCTUnwrap(Voice.address(title, at: purpose, face: face, in: .active))
                    XCTAssertTrue(line.text.contains(title.title), line.text)
                    XCTAssertTrue(ids.insert(line.id).inserted)
                    XCTAssertTrue(words.insert(line.text).inserted)
                    XCTAssertEqual(line.moods, [face])
                }
            }
        }
        XCTAssertEqual(ids.count, 528)
        XCTAssertNil(Voice.address(.boss, at: .welcome, face: "side_eye", in: .active))
    }

    func testSometimesSpacesAndAlwaysAddresses() throws {
        try requirePack("boop")
        var picker = Voice.AddressRotation(seed: 254)
        var last = false, count = 0
        for _ in 0..<100 {
            let hit = picker.pick(.majesty, frequency: .sometimes, at: .welcome, face: "pleased", in: .active) != nil
            XCTAssertFalse(hit && last)
            last = hit
            if hit { count += 1 }
        }
        XCTAssertTrue((20...45).contains(count))
        for _ in 0..<3 {
            XCTAssertEqual(picker.pick(.bruh, frequency: .always, at: .thanks, face: "happy", in: .active)?.text, "Thanks, Bruh!")
        }
    }

    func testWholeMomentUsesOneTakeAndKeepsTheOriginalGesture() throws {
        try requirePack("boop")
        let rig = InviteRig()
        rig.react.address = { (.majesty, .always) }
        let back = RemarksTests.cameBack(), away = RemarksTests().back(minutes: 90)
        rig.run(back, away, face: "happy")
        XCTAssertEqual(rig.sent.flatMap { $0.say?.takes.map(\.id) ?? [] }, ["sentence.address.majesty.welcome__happy"])
        XCTAssertNil(rig.sent.first?.aloud)
        rig.sent = []
        let end = Event(at: 5000, source: .codex, type: .needsYou, phase: .end, specificType: "needs_you", session: "s1",
                        data: ["agent": "codex", "outcome": "done"])
        rig.run(end, ["quick": true], face: "pleased")
        XCTAssertEqual(rig.sent.first?.say?.takes.first?.id, "sentence.address.majesty.thanks__pleased")
        XCTAssertTrue(rig.sent.first?.clip?.hasPrefix("ack-") == true)
        rig.sent = []
        rig.run(AsidesTests.finish, AsidesTests().win(), face: "proud")
        XCTAssertEqual(rig.sent.flatMap { $0.say?.takes.map(\.id) ?? [] }, ["sentence.address.majesty.finish__proud"])
        XCTAssertEqual(rig.sent.first?.outcome, "success")
        XCTAssertEqual(rig.sent.first?.low, true, "its aside, the finish's own sign")
    }

    func testQuietCallsFailuresAndDeclinedSpeech() throws {
        try requirePack("boop")
        let rig = InviteRig()
        rig.inviting()
        rig.react.address = { (.majesty, .always) }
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
        let (live, _) = try LiveLinesTests().rig(hushed: true)
        live.react.address = { (.majesty, .always) }
        live.run(RemarksTests.cameBack(), RemarksTests().back(minutes: 90))
        XCTAssertFalse(live.sent.flatMap { $0.say?.takes ?? [] }.contains { $0.meaning.hasPrefix("address.") })
    }

    func testPreviewReusesTheRecordedMoment() throws {
        try requirePack("boop")
        for kind in Runtime.ReactionPreview.allCases {
            let normal = try XCTUnwrap(kind.moment(at: 0, in: .active))
            let named = try XCTUnwrap(kind.moment(at: 0, in: .active, address: .majesty))
            XCTAssertEqual(normal.clip, named.clip)
            XCTAssertEqual(normal.anim, named.anim)
            XCTAssertEqual(named.say?.takes.count, 1)
            XCTAssertTrue(named.say?.text?.contains("Your Majesty") == true)
            XCTAssertNil(named.aloud)
        }
    }
}
