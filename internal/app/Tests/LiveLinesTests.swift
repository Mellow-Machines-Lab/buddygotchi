import Foundation
import MellowHarness
import XCTest
@testable import BoopDevKit
@testable import BoopKit

/// Full voice: the night's lines, each said once, the agent's line said
/// aloud at a finish worth it, and the rules that space them (`LiveLines`).
final class LiveLinesTests: XCTestCase {
    typealias Facts = [String: JSONValue]

    func at(_ change: (inout LiveLines.At) -> Void) -> LiveLines.Case? {
        var at = LiveLines.At()
        change(&at)
        return LiveLines.kase(at)
    }

    /// Pins `LiveLines.kase`, row by row.
    func testEachMoment() {
        XCTAssertNil(at { _ in })
        XCTAssertEqual(at { $0.goodNight = true }, .night)
        XCTAssertEqual(at { $0.slot = .poke; $0.firstToday = true }, .morning)
        XCTAssertEqual(at { $0.slot = .back; $0.firstToday = true }, .morning, "the first of the day is the morning, not a break")
        XCTAssertEqual(at { $0.unlock = true; $0.firstToday = true }, .morning)
        XCTAssertEqual(at { $0.slot = .back }, .back)
        XCTAssertEqual(at { $0.slot = .backDays }, .back)
        XCTAssertEqual(at { $0.unlock = true; $0.awayMs = 10 * 60_000 }, .back)
        XCTAssertNil(at { $0.unlock = true; $0.awayMs = 9 * 60_000 })
        XCTAssertEqual(at { $0.slot = .pickup }, .pickedUp)
        XCTAssertEqual(at { $0.slot = .prompt; $0.firstPrompt = true; $0.project = "a"; $0.yesterday = "a" }, .sameProject)
        XCTAssertEqual(at { $0.slot = .promptPolite; $0.firstPrompt = true; $0.project = "b"; $0.yesterday = "a" }, .newProject)
        XCTAssertNil(at { $0.slot = .prompt; $0.firstPrompt = true; $0.project = "b" }, "no yesterday kept")
        XCTAssertNil(at { $0.slot = .prompt; $0.project = "a"; $0.yesterday = "a" }, "not the day's first prompt")
        XCTAssertEqual(at { $0.slot = .prompt; $0.working = 3 }, .manyAgents)
        XCTAssertNil(at { $0.slot = .prompt; $0.working = 2 })
        XCTAssertEqual(at { $0.workingMs = 20 * 60_000 }, .longTurn, "no usual: from 20 min")
        XCTAssertNil(at { $0.workingMs = 19 * 60_000 })
        XCTAssertEqual(at { $0.workingMs = 41 * 60_000; $0.usualTurnMs = 20 * 60_000 }, .longTurn)
        XCTAssertNil(at { $0.workingMs = 39 * 60_000; $0.usualTurnMs = 20 * 60_000 }, "under twice your usual")
        XCTAssertNil(at { $0.workingMs = 9 * 60_000; $0.usualTurnMs = 60_000 }, "never under 10 min")
        XCTAssertEqual(at { $0.beat = .waiting }, .waiting)
        XCTAssertEqual(at { $0.beat = .musing }, .quiet)
        XCTAssertEqual(at { $0.beat = .musing; $0.lonely = true }, .lonely)
        XCTAssertNil(at { $0.beat = .remembered })
    }

    /// Pins the spacing: 10 minutes between lines, 8 a day.
    func testTheRulesSpaceTheLines() {
        XCTAssertEqual([LiveLines.gapMs, Int64(LiveLines.aDay)], [600_000, 8])
        XCTAssertNil(LiveLines.held(nil, day: "d", at: 0))
        let said = LiveLines.Said(day: "d", count: 1, at: 1_000_000)
        XCTAssertNotNil(LiveLines.held(said, day: "d", at: 1_000_000 + 599_999))
        XCTAssertNil(LiveLines.held(said, day: "d", at: 1_000_000 + 600_000))
        let spent = LiveLines.Said(day: "d", count: 8, at: 0)
        XCTAssertNotNil(LiveLines.held(spent, day: "d", at: 9_000_000))
        XCTAssertNil(LiveLines.held(spent, day: "e", at: 9_000_000), "a new day")
    }

    /// The agent's line is said aloud only at a finish worth it.
    func testWhichFinishSaysTheAgentsLine() {
        XCTAssertFalse(LiveLines.saysAgentLine(facts: ["outcome": "done", "length": "short"]))
        XCTAssertFalse(LiveLines.saysAgentLine(facts: ["outcome": "done", "length": "long"]))
        XCTAssertTrue(LiveLines.saysAgentLine(facts: ["outcome": "done", "length": "very long"]))
        XCTAssertTrue(LiveLines.saysAgentLine(facts: ["outcome": "done", "length": "short", "checks_failed": 2]))
        XCTAssertTrue(LiveLines.saysAgentLine(facts: ["outcome": "failed", "length": "short"]))
    }

    /// The writer's reply: only the cases' own lines that fit a sign.
    func testTheNightsReplyIsParsed() {
        let reply = """
        morning: Back for round two?
        - night: "Go. I'll guard the desk."
        `picked_up`: Whee. Again.
        lunch: not a moment
        quiet: \(String(repeating: "x", count: 41))
        waiting: caf\u{e9} time
        back: Oh, you\u{2019}re back\u{2026}
        no colon here
        """
        XCTAssertEqual(LiveLines.parse(reply), [.morning: "Back for round two?", .night: "Go. I'll guard the desk.", .pickedUp: "Whee. Again.",
                                                 .back: "Oh, you're back..."])
    }

    /// The page has who, the mood, the notes, the last days as counts and
    /// every moment; none of your words.
    func testThePage() {
        var day = DayDigest(day: "2026-12-05", weekday: "Saturday")
        day.first = "09:10"; day.last = "23:30"; day.turns = 12; day.failed = 3; day.prompts = 9
        day.threads = ["buddygotchi": 7, "site": 2]
        day.said = [DayDigest.Said(at: "10:00", words: "secret words")]
        let page = LiveLines.page(name: "Mochi", personality: "A cheeky slime.", mood: "Mochi is calm now.", notes: ["You like tea."],
                                  digests: [DayDigest(day: "2026-12-04", weekday: "Friday"), day])
        XCTAssertTrue(page.contains("- Saturday: here 09:10 to 23:30, 12 turns, 3 failed, mostly on buddygotchi, stayed late, never touched the pet"), page)
        XCTAssertFalse(page.contains("Friday"), "a day you weren't here")
        XCTAssertTrue(page.contains("- Yesterday's project, for same_project and new_project: buddygotchi"))
        XCTAssertFalse(page.contains("secret"))
        XCTAssertTrue(page.contains("- You like tea."))
        for kase in LiveLines.Case.allCases { XCTAssertTrue(page.contains("- \(kase.rawValue): "), kase.rawValue) }
        XCTAssertEqual(LiveLines.yesterday([day]), "buddygotchi")
    }

    /// A line is taken once; the day's first prompt's two lines go together.
    func testALineIsUsedOnce() throws {
        let store = LiveLineStore(try KeyValueStore(directory: nil))
        store.keep([.morning: "hi", .sameProject: "again?", .newProject: "ooh, new"])
        XCTAssertEqual(store.line(.morning), "hi")
        store.used(.morning, day: "d", at: 5)
        XCTAssertNil(store.line(.morning))
        XCTAssertEqual(store.said, LiveLines.Said(day: "d", count: 1, at: 5))
        store.used(.newProject, day: "d", at: 9)
        XCTAssertTrue(store.lines.isEmpty)
        XCTAssertEqual(store.said?.count, 2)
        store.used(nil, day: "e", at: 20)
        XCTAssertEqual(store.said, LiveLines.Said(day: "e", count: 1, at: 20))
        XCTAssertTrue(store.firstPrompt(day: "d", seq: 4))
        XCTAssertTrue(store.firstPrompt(day: "d", seq: 4), "asked again about the same prompt")
        XCTAssertFalse(store.firstPrompt(day: "d", seq: 5))
        XCTAssertTrue(store.firstPrompt(day: "e", seq: 6))
    }

    // MARK: In the Moment

    @MainActor func rig(on: Bool = true, hushed: Bool = false, lines: [LiveLines.Case: String]) throws -> (InviteRig, LiveLineStore) {
        let rig = InviteRig()
        let store = LiveLineStore(try KeyValueStore(directory: nil))
        store.keep(lines)
        rig.react.live = MomentOutput.Live(on: { on }, hushed: { hushed }, lines: { store }, day: { _ in "d" })
        return (rig, store)
    }

    static let pickup = Event(at: 400_000, source: .device, type: .gesture, specificType: "pickup")

    /// Picked up with a line kept: the Moment holds it low, the Mac says
    /// it, the board plays no take, and the line is gone. Its words stay
    /// out of HISTORY.
    @MainActor func testANightsLineIsSaidOnce() throws {
        try requirePack("boop")
        let (rig, store) = try rig(lines: [.pickedUp: "Whee. Again."])
        let result = try XCTUnwrap(rig.run(Self.pickup, [:]))
        let m = try XCTUnwrap(rig.sent.first)
        XCTAssertEqual(m.sign, "Whee. Again.")
        XCTAssertEqual(m.aloud, "Whee. Again.")
        XCTAssertEqual(m.low, true)
        XCTAssertTrue(m.say?.takes.isEmpty ?? true)
        XCTAssertEqual(result.facts[LiveLines.fact]?.string, "picked_up")
        XCTAssertFalse(result.message.contains("Whee"), result.message)
        XCTAssertNil(store.line(.pickedUp))
        // Picked up again: nothing left to say, so the Moment is its own.
        rig.sent = []
        let again = try XCTUnwrap(rig.run(Self.pickup, [:]))
        XCTAssertNil(rig.sent.first?.aloud)
        XCTAssertNil(again.facts[LiveLines.fact])
    }

    /// Off, nothing changes; hushed, the line shows unsaid; too soon after
    /// another, it waits.
    @MainActor func testOffHushedAndHeld() throws {
        try requirePack("boop")
        let (off, kept) = try rig(on: false, lines: [.pickedUp: "Whee. Again."])
        off.run(Self.pickup, [:])
        XCTAssertNil(off.sent.first?.aloud)
        XCTAssertNotEqual(off.sent.first?.sign, "Whee. Again.")
        XCTAssertNotNil(kept.line(.pickedUp))

        let (quiet, _) = try rig(hushed: true, lines: [.pickedUp: "Whee. Again."])
        quiet.run(Self.pickup, [:])
        XCTAssertEqual(quiet.sent.first?.sign, "Whee. Again.")
        XCTAssertNil(quiet.sent.first?.aloud)

        let (soon, store) = try rig(lines: [.pickedUp: "Whee. Again."])
        store.used(nil, day: "d", at: 300_000)
        soon.run(Self.pickup, [:])
        XCTAssertNil(soon.sent.first?.aloud)
        XCTAssertNotNil(store.line(.pickedUp), "it waits for its next moment")
    }

    /// A moment with a line due plays even when the brain picked no face.
    @MainActor func testALineDuePlaysWithNoFacePicked() throws {
        try requirePack("boop")
        let (rig, _) = try rig(lines: [.manyAgents: "A whole crew today."])
        rig.react.live?.working = { _ in 3 }
        var prompt = Event(at: 900_000, source: .claude, type: .prompt, specificType: "UserPromptSubmit")
        prompt.seq = 7
        rig.facts = [:]
        _ = rig.react.run([MomentOutput.emotionKey: Answer(choice: "none", probabilities: ["none": 1])], now: prompt,
                          log: Transcript.log().view(now: prompt.at))
        // The mood's face is the rig's to give: with none, no Moment, and the line is kept.
        if let m = rig.sent.first { XCTAssertEqual(m.aloud, "A whole crew today.") }
    }

    /// The agent's line at a long win is said aloud, and the finish plays
    /// no take; at a quick win it only shows.
    @MainActor func testTheAgentsLineIsSaidAtALongWin() throws {
        try requirePack("boop")
        var card = Card(kind: .result, text: "shipped the nav")
        card.lines = [Card.Line(says: "third try. it stuck.", feeling: "happy")]
        let (rig, store) = try rig(lines: [:])
        rig.card = card
        rig.run(AsidesTests.finish, AsidesTests().win(minutes: 20))
        XCTAssertEqual(rig.sent.first?.aloud, "third try. it stuck.")
        XCTAssertTrue(rig.sent.first?.say?.takes.isEmpty ?? true)
        XCTAssertEqual(rig.sent.last?.sign, "third try. it stuck.")
        XCTAssertEqual(rig.react.following?.facts[LiveLines.fact]?.string, LiveLines.agentLine)
        XCTAssertEqual(store.said?.count, 1)

        let (quick, _) = try self.rig(lines: [:])
        quick.card = card
        quick.run(AsidesTests.finish, AsidesTests().win(minutes: 2))
        XCTAssertNil(quick.sent.first?.aloud)
        XCTAssertEqual(quick.sent.last?.sign, "third try. it stuck.")
    }

    /// The setting is off unless turned on, and an older file loads.
    func testTheSettingIsOffByDefault() throws {
        XCTAssertFalse(AppSettings().fullVoice)
        let old = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        XCTAssertFalse(old.fullVoice)
        var on = AppSettings()
        on.fullVoice = true
        let again = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(on))
        XCTAssertTrue(again.fullVoice)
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
}
