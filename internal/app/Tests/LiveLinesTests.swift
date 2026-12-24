import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

/// Written lines: an agent's line only shows, live speech's request and
/// key, and the last days as the writers read them (`LiveLines`).
final class LiveLinesTests: XCTestCase {
    /// The agent's line at a finish shows after it and is never said, even
    /// at a long win: the finish keeps its recorded take.
    @MainActor func testTheAgentsLineOnlyShows() throws {
        try requirePack("boop")
        var card = Card(kind: .result, text: "shipped the nav")
        card.lines = [Card.Line(says: "third try. it stuck.", feeling: "happy")]
        let rig = InviteRig()
        rig.card = card
        rig.run(AsidesTests.finish, AsidesTests().win(minutes: 20))
        XCTAssertTrue(rig.sent.allSatisfy { { if case .line = $0.voice { false } else { true } }($0) })
        XCTAssertFalse(rig.sent.first?.say?.takes.isEmpty ?? true)
        XCTAssertEqual(rig.sent.last?.sign, "third try. it stuck.")
    }

    /// The pack's voice card.
    static func card() throws -> VoiceCard { try VoiceCard.load(steering: CharacterPack.active.directory.appendingPathComponent("steering")) }

    /// The request is the bank's own recipe, with the feeling as its tag.
    func testTheSpeechRequest() throws {
        let r = try XCTUnwrap(ElevenLabsSpeech.request(SpokenLine(words: "third try. it stuck.", feeling: "happy"), as: Self.card(), key: "k"))
        XCTAssertEqual(r.url?.absoluteString, "https://api.elevenlabs.io/v1/text-to-speech/N2lVS1w4EtoT3dr4eOWO?output_format=mp3_44100_128")
        XCTAssertEqual(r.value(forHTTPHeaderField: "xi-api-key"), "k")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(r.httpBody)) as? [String: Any])
        XCTAssertEqual(body["text"] as? String, "[happy] third try. it stuck.")
        XCTAssertEqual(body["model_id"] as? String, "eleven_v4")
        XCTAssertEqual(body["seed"] as? Int, 42)
    }

    /// The key: the environment's, else the one saved in Settings, else
    /// the developer's file.
    func testTheSpeechKeyOrder() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("speech-key-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        let folder = home.appendingPathComponent(".config/boop")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "file-key\n".write(to: folder.appendingPathComponent("elevenlabs.key"), atomically: true, encoding: .utf8)
        XCTAssertEqual(LiveSpeaker.key(environment: ["ELEVENLABS_API_KEY": "env-key"], home: home, saved: { "saved" }), "env-key")
        XCTAssertEqual(LiveSpeaker.key(environment: [:], home: home, saved: { " saved\n" }), "saved")
        XCTAssertEqual(LiveSpeaker.key(environment: [:], home: home, saved: { "" }), "file-key")
        XCTAssertNil(LiveSpeaker.key(environment: [:], home: home.appendingPathComponent("none"), saved: { nil }))
    }

    /// ElevenLabs answers 401 both for no credits left and for a wrong
    /// key: the body tells them apart, and Settings says which.
    /// Whether a line can be said is asked at every wake: the key is read
    /// again only after `keyEverySeconds`, and a new key has no trouble yet.
    func testTheKeyIsReadNowAndThen() {
        final class Box: @unchecked Sendable {
            var reads = 0, key: String? = "k", at = Date(timeIntervalSince1970: 0), troubles: [String?] = []
        }
        let box = Box()
        let speaker = LiveSpeaker(card: .example, key: { box.reads += 1; return box.key }, trouble: { box.troubles.append($0) }, now: { box.at })
        XCTAssertTrue(speaker.ready)
        XCTAssertTrue(speaker.ready)
        XCTAssertEqual(box.reads, 1)
        box.key = nil
        box.at += LiveSpeaker.keyEverySeconds
        XCTAssertFalse(speaker.ready)
        XCTAssertEqual(box.reads, 2)
        XCTAssertEqual(box.troubles, [nil], "the key changed: its trouble is not known yet")
    }

    func testWhyTheSpeechServiceSaidNo() {
        let quota = Data(#"{"detail":{"type":"invalid_request","code":"quota_exceeded","status":"quota_exceeded"}}"#.utf8)
        XCTAssertEqual(ElevenLabsSpeech.refusal(status: 401, body: quota), .outOfCredits)
        let bad = Data(#"{"detail":{"status":"invalid_api_key"}}"#.utf8)
        XCTAssertEqual(ElevenLabsSpeech.refusal(status: 401, body: bad), .badKey)
        XCTAssertEqual(ElevenLabsSpeech.refusal(status: 402, body: Data()), .outOfCredits)
        XCTAssertEqual(ElevenLabsSpeech.refusal(status: 500, body: Data()), .other(500))
        XCTAssertNotNil(SpeechRefusal.outOfCredits.words)
        XCTAssertNil(SpeechRefusal.other(500).words, "a passing failure isn't shown")
    }

    /// A day as the page says it reads aloud: one turn is "1 turn", and a
    /// project named like an id (a cloud session's folder) is left out,
    /// since the agent may say the line.
    func testADayReadsAloud() {
        var d = DayDigest(day: "2026-12-19", weekday: "Saturday")
        (d.first, d.last, d.turns, d.strokes) = ("12:43", "13:10", 1, 1)
        d.threads = ["bridge-cse-01357dh5wbstfk1hqqwhn53s": 1]
        XCTAssertEqual(LiveLines.lately(d), "Saturday: here 12:43 to 13:10, 1 turn, touched the pet once")
        d.turns = 5
        d.threads = ["landing": 4, "bridge-cse-01357dh4phexxvt1zkjtnxil": 1, "api": 1]
        d.strokes = 3
        XCTAssertEqual(LiveLines.lately(d), "Saturday: here 12:43 to 13:10, 5 turns, on landing (4 turns), api (1 turn), touched the pet 3 times")
        XCTAssertFalse(LiveLines.looksLikeAnID("buddygotchi-landing-page-redesign-v2"))
        XCTAssertFalse(LiveLines.looksLikeAnID("claude/very-long-branch-name-for-the-hero-section"))
        XCTAssertTrue(LiveLines.looksLikeAnID("550e8400-e29b-41d4-a716-446655440000"))
    }
}
