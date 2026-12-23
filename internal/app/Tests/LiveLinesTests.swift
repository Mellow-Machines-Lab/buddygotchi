import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

/// Full voice: the agent's line said aloud at a finish worth it, and the
/// hour's budget over what's said (`LiveLines`).
final class LiveLinesTests: XCTestCase {
    /// Pins the budget: 30 lines in a clock hour, started again each hour;
    /// two lines close together are fine.
    func testTheHoursBudget() {
        XCTAssertEqual(LiveLines.anHour, 30)
        let hour: Int64 = 3_600_000
        XCTAssertNil(LiveLines.held(nil, at: 0))
        XCTAssertNil(LiveLines.held(LiveLines.Said(hour: 5, count: LiveLines.anHour - 1), at: 5 * hour + 1))
        XCTAssertNotNil(LiveLines.held(LiveLines.Said(hour: 5, count: LiveLines.anHour), at: 5 * hour + 1))
        XCTAssertNil(LiveLines.held(LiveLines.Said(hour: 5, count: LiveLines.anHour), at: 6 * hour), "a new hour")
    }

    /// The rules' measure of a finish, and the pick: the rules' answer is
    /// the first option, and an answer wins over the measure.
    func testThePick() {
        XCTAssertFalse(LiveLines.worth(finish: ["outcome": "done", "length": "short"]))
        XCTAssertTrue(LiveLines.worth(finish: ["outcome": "done", "length": "long"]))
        XCTAssertTrue(LiveLines.worth(finish: ["outcome": "done", "length": "very long"]))
        XCTAssertTrue(LiveLines.worth(finish: ["outcome": "done", "length": "short", "checks_failed": 2]))
        XCTAssertTrue(LiveLines.worth(finish: ["outcome": "done", "length": "short", "wins_in_a_row": 3]))
        XCTAssertTrue(LiveLines.worth(finish: ["outcome": "failed", "length": "short"]))
        XCTAssertEqual(LiveLines.question(worth: true, name: "Boop").options.map(\.name), ["say", "keep"])
        XCTAssertEqual(LiveLines.question(worth: false, name: "Boop").options.map(\.name), ["keep", "say"])
        XCTAssertEqual(LiveLines.question(worth: true, name: "Boop").key, "react.say")
        func says(_ choice: String?, _ worth: Bool) -> Bool {
            LiveLines.says(choice.map { [LiveLines.questionKey: Answer(choice: $0)] } ?? [:], worth: worth)
        }
        XCTAssertTrue(says(nil, true))
        XCTAssertFalse(says(nil, false))
        XCTAssertTrue(says("say", false), "an answer wins over the measure")
        XCTAssertFalse(says("keep", true))
    }

    /// What was said counts in its clock hour.
    func testWhatWasSaidCountsInItsHour() throws {
        let store = LiveLineStore(try KeyValueStore(directory: nil))
        XCTAssertNil(store.said)
        store.used(at: 1)
        store.used(at: 2)
        XCTAssertEqual(store.said, LiveLines.Said(hour: 0, count: 2))
        store.used(at: 3_600_000)
        XCTAssertEqual(store.said, LiveLines.Said(hour: 1, count: 1))
    }

    // MARK: In the Moment

    @MainActor func rig(on: Bool = true, hushed: Bool = false) throws -> (InviteRig, LiveLineStore) {
        let rig = InviteRig()
        let store = LiveLineStore(try KeyValueStore(directory: nil))
        rig.react.live = MomentOutput.Live(on: { on }, hushed: { hushed }, lines: { store })
        return (rig, store)
    }

    static let pickup = Event(at: 400_000, source: .device, type: .gesture, specificType: "pickup")

    /// A touch has no written line: nothing is said aloud and no pick is asked.
    @MainActor func testATouchAsksNoPick() throws {
        try requirePack("boop")
        let (rig, store) = try rig()
        rig.run(Self.pickup, [:])
        XCTAssertNil(rig.sent.first?.aloud)
        XCTAssertNil(store.said)
        XCTAssertTrue(rig.react.questions(now: Self.pickup, log: Transcript.log().view(now: Self.pickup.at)).allSatisfy { $0.key != LiveLines.questionKey })
    }

    /// The agent's line at a win of a minute or more is said aloud, and the
    /// finish plays no take; at a quick win it only shows.
    @MainActor func testTheAgentsLineIsSaidAtALongWin() throws {
        try requirePack("boop")
        var card = Card(kind: .result, text: "shipped the nav")
        card.lines = [Card.Line(says: "third try. it stuck.", feeling: "happy")]
        let (rig, store) = try rig()
        rig.card = card
        rig.run(AsidesTests.finish, AsidesTests().win(minutes: 20))
        XCTAssertEqual(rig.sent.first?.aloud, "third try. it stuck.")
        XCTAssertTrue(rig.sent.first?.say?.takes.isEmpty ?? true)
        XCTAssertEqual(rig.sent.last?.sign, "third try. it stuck.")
        XCTAssertEqual(rig.react.following?.facts[LiveLines.fact]?.string, LiveLines.agentLine)
        XCTAssertEqual(store.said?.count, 1)

        let (quick, _) = try self.rig()
        quick.card = card
        var short = AsidesTests().win(minutes: 0)
        short["length"] = "short"
        quick.run(AsidesTests.finish, short)
        XCTAssertNil(quick.sent.first?.aloud)
        XCTAssertEqual(quick.sent.last?.sign, "third try. it stuck.")
    }

    /// With no key that works nothing can say the line: it shows, and the
    /// finish keeps its recorded take, so a win is never silent for it.
    @MainActor func testWithNoLiveSpeechAWinKeepsItsTake() throws {
        try requirePack("boop")
        var card = Card(kind: .result, text: "shipped the nav")
        card.lines = [Card.Line(says: "third try. it stuck.", feeling: "happy")]
        let (rig, store) = try rig()
        rig.react.live?.speaks = { false }
        rig.card = card
        rig.run(AsidesTests.finish, AsidesTests().win(minutes: 20))
        XCTAssertNil(rig.sent.first?.aloud)
        XCTAssertFalse(rig.sent.first?.say?.takes.isEmpty ?? true)
        XCTAssertEqual(rig.sent.last?.sign, "third try. it stuck.")
        XCTAssertEqual(store.said?.count ?? 0, 0)
    }

    /// In one voice the mind is Boop's only voice: the agent's line is never
    /// said, so no pick is asked for it (`Feelings.Speaking` decides the
    /// mind's words).
    @MainActor func testOneVoiceAsksNoPick() throws {
        try requirePack("boop")
        var card = Card(kind: .result, text: "shipped the nav")
        card.lines = [Card.Line(says: "third try. it stuck.", feeling: "happy")]
        let (rig, _) = try rig()
        rig.card = card
        rig.facts = AsidesTests().win(minutes: 20)
        let log = Transcript.log().view(now: AsidesTests.finish.at)
        XCTAssertTrue(rig.react.questions(now: AsidesTests.finish, log: log).contains { $0.key == LiveLines.questionKey })
        rig.react.oneVoice = { true }
        XCTAssertFalse(rig.react.questions(now: AsidesTests.finish, log: log).contains { $0.key == LiveLines.questionKey })
    }

    /// The request is the bank's own recipe, with the feeling as its tag.
    func testTheSpeechRequest() throws {
        let speaker = LiveSpeaker(key: { "k" })
        let r = try XCTUnwrap(speaker.request("third try. it stuck.", feeling: "happy", key: "k"))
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
        let speaker = LiveSpeaker(key: { box.reads += 1; return box.key }, trouble: { box.troubles.append($0) }, now: { box.at })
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
        XCTAssertEqual(LiveSpeaker.Refusal(status: 401, body: quota), .outOfCredits)
        let bad = Data(#"{"detail":{"status":"invalid_api_key"}}"#.utf8)
        XCTAssertEqual(LiveSpeaker.Refusal(status: 401, body: bad), .badKey)
        XCTAssertEqual(LiveSpeaker.Refusal(status: 500, body: Data()), .other(500))
        XCTAssertNotNil(LiveSpeaker.Refusal.outOfCredits.words)
        XCTAssertNil(LiveSpeaker.Refusal.other(500).words, "a passing failure isn't shown")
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
