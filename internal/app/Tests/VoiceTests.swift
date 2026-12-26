import Foundation
import MellowHarness
import XCTest
@testable import BoopKit
import BoopDevKit

extension Recording {
    /// A real take by id, for tests.
    static func named(_ id: String) -> Recording { Recording.all.first { $0.id == id }! }

    /// The takes the voice may say where `fact` is true, by their labels.
    static func saying(_ fact: Fact) -> [Recording] {
        LabelledRecording.byFact(.active).values.joined().filter { $0.label.needs.contains(fact) }.map(\.take)
    }

    /// Whether a label of this take needs `fact`.
    func says(_ fact: Fact) -> Bool { Recording.saying(fact).contains(self) }
}

extension Moment.Say {
    /// Proud's "Done" (word.success.done__happy), the win skit's: a real
    /// take for tests.
    static let done = Moment.Say(takes: [.named("word.success.done__happy")])

    /// A made-up take `ms` long, for tests that time a line.
    static func test(ms: Int) -> Moment.Say {
        .init(takes: [Recording(id: "test", text: "Test", part: .skit, meaning: "win", kind: .word, moods: ["calm"], ms: ms)])
    }
}

/// The recorded voice, Boop's pack's own (characters/CHARACTER.md §8).
final class VoiceTests: XCTestCase {
    /// The faces that speak: the pack's, and the meme faces a skit may
    /// show (`RulesDecision.meme`), which the voice bank's deliveries name
    /// too. Deadpan and side-eye come where nothing speaks.
    let moods = CharacterPack.active.moods.map(\.id) + ["smug", "silent_scream", "faint"]
    private let titles = ["majesty", "boss", "bro", "bruh", "my-man", "master", "captain", "bestie"]

    /// The Japanese "Are?" is a typo to the eye, so it's shown another way,
    /// and the voice's own words, which its version counts, stay.
    func testALineThatLooksLikeATypoReadsAnotherWay() {
        let are = Recording.named("word.globe.huh.ja001__curious"), huh = Recording.named("word.globe.huh.ko001__curious")
        XCTAssertEqual(are.text, "Are?")
        XCTAssertEqual(Moment.Say(takes: [are]).text, "Aré?")
        XCTAssertEqual(huh.shown, huh.text)
    }

    /// Every take plays in moods the pack has, is a reply's or a skit's
    /// the pack has, and has a length and text the bubble can show; a take
    /// listed for several is the one recorded take each time.
    func testEveryTakeIsUsable() {
        let skits = Set(CharacterPack.active.skits.map(\.id))
        // The voice file's takes, each listed once for each reply, skit or
        // sentence it's the words of.
        XCTAssertEqual(Set(Recording.all.map(\.id)).count, 4194)
        XCTAssertEqual(Set(Recording.all.map(\.id).filter { !$0.hasPrefix("sentence.address.") }).count, 3666)
        XCTAssertEqual(Set(Recording.all.map { "\($0.id) \($0.part) \($0.meaning)" }).count, Recording.all.count)
        let recorded = Dictionary(Recording.all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let replies = Set(MomentOutput.replies.map(\.name) + ["dunno"])
        for t in Recording.all {
            XCTAssertFalse(t.moods.isEmpty, t.id)
            XCTAssertTrue(Set(t.moods).isSubset(of: moods), "\(t.id) is in \(t.moods)")
            if let own = recorded[t.id] {
                XCTAssertTrue(own.text == t.text && own.kind == t.kind && own.moods == t.moods && own.ms == t.ms,
                              "\(t.id) as \(t.part) \(t.meaning) is the recorded take")
            }
            switch t.part {
            case .nudge:
                XCTAssertTrue(["approve", "question", "plan", "shared"].contains(t.meaning))
                XCTAssertTrue(t.kind == .phrase && t.ms <= 1250)
            case .skit:
                XCTAssertTrue(skits.contains(t.meaning), "\(t.id) is skit \(t.meaning), which the pack hasn't")
            case .reply:
                XCTAssertTrue(replies.contains(t.meaning), "\(t.id) replies \(t.meaning), which no reply is")
                XCTAssertNotEqual(t.kind, .swear, "never a swear at you")
            case .sentence:
                break  // its label is checked (`RecordingSearchTests`)
            }
            // A sentence, said whole, may run a little longer than a word.
            XCTAssertTrue((300...(t.part == .sentence ? 3500 : 3000)).contains(t.ms), "\(t.id) is \(t.ms) ms")
            XCTAssertTrue(!t.text.isEmpty && t.text.utf8.count <= 35 && t.text.allSatisfy { $0.isASCII }, t.text)
        }
        // Swears only as the upset skit's.
        XCTAssertEqual(Set(Recording.all.filter { $0.kind == .swear && $0.part != .sentence }.map { "\($0.part) \($0.meaning)" }), ["skit upset"])
        XCTAssertEqual(Recording.voiceVersion.count, 12)
    }

    /// The same address can have different words on each face. No other
    /// delivery can fill in for a missing recording.
    func testEveryTitleHasThreeSentencesOnEachSpeakingFace() throws {
        let addresses = Recording.all.filter { $0.id.hasPrefix("sentence.address.") }
        XCTAssertEqual(addresses.count, titles.count * 22 * 3)
        let groups = Dictionary(grouping: addresses, by: \.meaning)
        XCTAssertEqual(groups.count, titles.count * 3)
        for title in titles {
            for moment in ["welcome", "thanks", "finish"] {
                let meaning = "address.\(title).\(moment)"
                let rows = try XCTUnwrap(groups[meaning], meaning)
                XCTAssertEqual(rows.count, moods.count, meaning)
                XCTAssertEqual(Set(rows.flatMap(\.moods)), Set(moods), meaning)
                for t in rows {
                    let face = try XCTUnwrap(t.moods.first, t.id)
                    XCTAssertEqual(t.moods, [face], t.id)
                    XCTAssertEqual(t.id, "sentence.\(meaning)__\(face)")
                    XCTAssertEqual(t.part, .sentence, t.id)
                    XCTAssertEqual(t.kind, .phrase, t.id)
                }
            }
        }
    }

    /// Your hello and bye at a lock say the reply's own words, which every
    /// face of the pack has.
    func testEveryFaceCanWave() {
        for reply in ["hello", "bye"] {
            XCTAssertEqual(Set(Recording.all.filter { $0.part == .reply && $0.meaning == reply }.flatMap(\.moods)), Set(moods), reply)
        }
    }

    /// The takes the board plays are the Mac's: voicegen writes both, and
    /// the board reports the pack's version.
    func testThePackHasEveryTake() throws {
        let pack = try Data(contentsOf: CharacterPack.active.directory.appendingPathComponent("voice/voice.bin"))
        XCTAssertEqual(pack.prefix(8), Data("BOOPVOX1".utf8))
        XCTAssertEqual(PackCheck.voiceFileVersion(pack), Recording.voiceVersion, "rerun voicegen")
        func u32(_ at: Int) -> Int { pack[at..<at + 4].enumerated().reduce(0) { $0 | Int($1.1) << (8 * $1.0) } }
        let count = u32(24), size = u32(28), index = u32(32)
        var table = Dictionary(Recording.all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        XCTAssertEqual(count, table.count, "the board and the Mac have the same number of recordings")
        let rate = u32(36)
        XCTAssertGreaterThan(rate, 0)
        for i in 0..<count {
            let start = index + i * size
            let id = String(decoding: pack[start..<(start + 72)].prefix { $0 != 0 }, as: UTF8.self)
            let words = String(decoding: pack[(start + 72)..<(start + 108)].prefix { $0 != 0 }, as: UTF8.self)
            let take = try XCTUnwrap(table.removeValue(forKey: id), id)
            XCTAssertEqual(take.text, words, id)
            XCTAssertEqual(take.ms, u32(start + 112) * 1000 / rate, id)
        }
        XCTAssertTrue(table.isEmpty, "the board has every take the Mac may ask for")
    }

    /// The table's finish column is empty in every row: no take needs a
    /// finish, and Voice reads none. "Passed" is only the fix skit's, which
    /// plays only at a check passing again.
    func testNoTakeNeedsAFinish() throws {
        let table = try String(contentsOf: CharacterPack.active.directory.appendingPathComponent("mac/takes.tsv"), encoding: .utf8)
        let rows = table.split(separator: "\n").filter { !$0.hasPrefix("#") }.dropFirst()
        XCTAssertEqual(rows.count, Recording.all.count)
        for row in rows { XCTAssertEqual(row.split(separator: "\t", omittingEmptySubsequences: false)[6], "", String(row)) }
        XCTAssertEqual(Set(Recording.all.filter { $0.text == "Passed" }.map { "\($0.part) \($0.meaning)" }), ["skit fix"])
    }

    /// A reply's word is as big as the moment: a sound when it's small, a
    /// word medium, a phrase big.
    func testAReplyIsAsBigAsTheMoment() {
        XCTAssertEqual(MomentOutput.sizes.map(\.loops), [1, 2, 3], "small to big hold once to three times")
        XCTAssertEqual(MomentOutput.sizes.map(\.length), [.sound, .short, .long])
        XCTAssertEqual(MomentOutput.size(loops: nil).name, "small", "no hold is a small moment")
        XCTAssertEqual(MomentOutput.size(loops: 3).name, "big")
    }

    /// Two takes on the wire, as the board still takes them.
    func testTwoTakesOnTheWire() {
        let two = Moment.Say(takes: [.named("nonverbal.frustration.tsk__sad"), .named("borrowed.basta__sad")])
        XCTAssertEqual(two.json.json, #"{"take":"nonverbal.frustration.tsk__sad","then":"borrowed.basta__sad"}"#)
        XCTAssertEqual(two.text, "Tsk... Basta")
    }
}
