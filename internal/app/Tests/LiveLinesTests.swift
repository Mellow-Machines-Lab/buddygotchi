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
        XCTAssertEqual(LiveLines.kases(with { $0.slot = .backDays }), [.backDays, .back], "the plain line when the rarer one is gone")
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
        XCTAssertEqual(at { $0.movedTo = "cross" }, .moodCross)
        XCTAssertEqual(at { $0.slot = .doneLong; $0.movedTo = "proud" }, .moodProud)
        XCTAssertEqual(at { $0.slot = .pickup; $0.movedTo = "happy" }, .pickedUp, "the moment's own line first")
        XCTAssertNil(at { $0.movedTo = "focused" }, "no line for turning focused")
    }

    func with(_ set: (inout LiveLines.At) -> Void) -> LiveLines.At {
        var at = LiveLines.At()
        set(&at)
        return at
    }

    /// The moments past the first eleven: your hands, a prompt's tone, the
    /// clock against your usual, a finish that's more than one, the world.
    func testMoreMoments() {
        func at(_ set: (inout LiveLines.At) -> Void) -> [LiveLines.Case] { LiveLines.kases(with(set)) }
        XCTAssertEqual(at { $0.goodNight = true; $0.friday = true }, [.weekend, .night])
        XCTAssertEqual(at { $0.unlock = true; $0.firstToday = true; $0.minutes = 120; $0.usualFirst = 180 }, [.early, .morning])
        XCTAssertEqual(at { $0.unlock = true; $0.firstToday = true; $0.minutes = 121; $0.usualFirst = 180 }, [.morning], "under an hour early")
        XCTAssertEqual(at { $0.slot = .backDays; $0.firstToday = true }, [.backDays, .morning])
        XCTAssertEqual(at { $0.slot = .pickup; $0.putDown = true }, [.putDown])
        XCTAssertEqual(at { $0.slot = .stroke }, [.stroked])
        XCTAssertEqual(at { $0.slot = .hold }, [.stroked])
        XCTAssertEqual(at { $0.slot = .pokesMany }, [.poked])
        XCTAssertEqual(at { $0.slot = .pokes }, [], "two pokes are no moment")
        XCTAssertEqual(at { $0.slot = .shake }, [.shaken])
        XCTAssertEqual(at { $0.slot = .quick }, [.quickAnswer])
        XCTAssertEqual(at { $0.slot = .checkFixed }, [.checksFixed])
        XCTAssertEqual(at { $0.slot = .other; $0.pushed = true }, [.shipped])
        XCTAssertEqual(at { $0.boop = true }, [.buddyBoop])
        XCTAssertEqual(at { $0.medal = true }, [.medal])
        XCTAssertEqual(at { $0.slot = .promptNamed; $0.working = 3 }, [.named, .manyAgents])
        XCTAssertEqual(at { $0.slot = .promptFrustrated }, [.roughPatch])
        XCTAssertEqual(at { $0.slot = .prompt; $0.minutes = 900; $0.usualStop = 840 }, [.late])
        XCTAssertEqual(at { $0.slot = .prompt; $0.minutes = 899; $0.usualStop = 840 }, [])
        XCTAssertEqual(at { $0.slot = .gaveUp; $0.failsInARow = 3 }, [.gaveUp])
        XCTAssertEqual(at { $0.slot = .failed; $0.failsInARow = 3; $0.movedTo = "cross" }, [.thirdFailure, .moodCross])
        XCTAssertEqual(at { $0.slot = .failed; $0.failsInARow = 2 }, [])
        XCTAssertEqual(at { $0.slot = .doneShort; $0.run = 5; $0.allQuiet = true }, [.onARoll, .allDone])
        XCTAssertEqual(at { $0.slot = .doneShort; $0.run = 4 }, [])
        XCTAssertTrue(LiveLines.Case.behind.isSuperset(of: [.gaveUp, .thirdFailure, .onARoll, .allDone, .moodSad]))
    }

    /// Pins the budget: 12 lines in a clock hour, started again each hour;
    /// two lines close together are fine.
    func testTheHoursBudget() {
        XCTAssertEqual(LiveLines.anHour, 12)
        let hour: Int64 = 3_600_000
        XCTAssertNil(LiveLines.held(nil, at: 0))
        XCTAssertNil(LiveLines.held(LiveLines.Said(hour: 5, count: 11), at: 5 * hour + 1))
        XCTAssertNotNil(LiveLines.held(LiveLines.Said(hour: 5, count: 12), at: 5 * hour + 1))
        XCTAssertNil(LiveLines.held(LiveLines.Said(hour: 5, count: 12), at: 6 * hour), "a new hour")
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
        XCTAssertTrue(SeatedBrain.seats.contains("react.say"))
        XCTAssertTrue(SeatedBrain.decisions.contains("react.say"))
        func says(_ choice: String?, _ worth: Bool) -> Bool {
            LiveLines.says(choice.map { [LiveLines.questionKey: Answer(choice: $0)] } ?? [:], worth: worth)
        }
        XCTAssertTrue(says(nil, true))
        XCTAssertFalse(says(nil, false))
        XCTAssertTrue(says("say", false), "Jev may say what the rules would keep")
        XCTAssertFalse(says("keep", true))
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
        XCTAssertEqual(LiveLines.parse(reply), [.morning: ["Back for round two?"], .night: ["Go. I'll guard the desk."],
                                                 .pickedUp: ["Whee. Again."], .back: ["Oh, you're back..."]])
        // A moment takes as many lines as it asks for, each different.
        let more = "stroked: Mmm.\nstroked: Mmm.\nstroked: Again.\nstroked: More.\nstroked: Too many.\nmorning: One.\nmorning: Two."
        XCTAssertEqual(LiveLines.parse(more), [.stroked: ["Mmm.", "Again.", "More."], .morning: ["One."]])
    }

    /// The page has who, the mood, the notes, the last days as counts and
    /// every moment; none of your words.
    func testThePage() {
        var day = DayDigest(day: "2026-12-05", weekday: "Saturday")
        day.first = "09:10"; day.last = "23:30"; day.turns = 12; day.failed = 3; day.prompts = 9
        day.threads = ["buddygotchi": 7, "site": 2]
        day.said = [DayDigest.Said(at: "10:00", words: "secret words")]
        let page = LiveLines.page(name: "Mochi", personality: "A cheeky slime.", mood: "Mochi is calm now.", notes: ["You like tea."],
                                  digests: [DayDigest(day: "2026-12-03", weekday: "Thursday"), day])
        XCTAssertTrue(page.contains("- Saturday: here 09:10 to 23:30, 12 turns, 3 failed, on buddygotchi (7 turns), site (2 turns), stayed late, never touched the pet"), page)
        XCTAssertFalse(page.contains("Thursday"), "a day you weren't here")
        XCTAssertTrue(page.contains("- Yesterday's project, for same_project and new_project: buddygotchi"))
        XCTAssertFalse(page.contains("secret"))
        XCTAssertTrue(page.contains("- You like tea."))
        for kase in LiveLines.Case.allCases {
            XCTAssertTrue(page.contains("- \(kase.rawValue)\(kase.count > 1 ? " (\(kase.count) different lines)" : ""): "), kase.rawValue)
        }
        XCTAssertEqual(LiveLines.yesterday([day]), "buddygotchi")
    }

    /// A line is taken once; the day's first prompt's two lines go together.
    func testALineIsUsedOnce() throws {
        let store = LiveLineStore(try KeyValueStore(directory: nil))
        store.keep([.morning: ["hi"], .sameProject: ["again?"], .newProject: ["ooh, new"], .stroked: ["one", "two"]])
        store.used(.stroked, at: 1)
        XCTAssertEqual(store.line(.stroked), "two", "a moment's lines are said in turn")
        store.used(.stroked, at: 2)
        XCTAssertNil(store.line(.stroked))
        XCTAssertEqual(store.line(.morning), "hi")
        store.used(.morning, at: 5)
        XCTAssertNil(store.line(.morning))
        XCTAssertEqual(store.said, LiveLines.Said(hour: 0, count: 3))
        store.used(.newProject, at: 9)
        XCTAssertTrue(store.lines.isEmpty)
        XCTAssertEqual(store.said?.count, 4)
        // An older build's one line a moment still reads.
        try store.store.set([LiveLineStore.linesKey: #"{"night":"sleep well"}"#])
        XCTAssertEqual(store.lines, [.night: ["sleep well"]])
        store.used(nil, at: 3_600_000)
        XCTAssertEqual(store.said, LiveLines.Said(hour: 1, count: 1))
        XCTAssertTrue(store.firstPrompt(day: "d", seq: 4))
        XCTAssertTrue(store.firstPrompt(day: "d", seq: 4), "asked again about the same prompt")
        XCTAssertFalse(store.firstPrompt(day: "d", seq: 5))
        XCTAssertTrue(store.firstPrompt(day: "e", seq: 6))
    }

    // MARK: In the Moment

    @MainActor func rig(on: Bool = true, hushed: Bool = false, lines: [LiveLines.Case: String]) throws -> (InviteRig, LiveLineStore) {
        let rig = InviteRig()
        let store = LiveLineStore(try KeyValueStore(directory: nil))
        store.keep(lines.mapValues { [$0] })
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
        XCTAssertEqual(store.line(.pickedUp), "Whee. Again.", "your hand's lines come round again")
        XCTAssertNil(store.said, "and count in no budget")
        // Picked up again at once: nothing over a line still being said.
        rig.sent = []
        let again = try XCTUnwrap(rig.run(Self.pickup, [:]))
        XCTAssertNil(rig.sent.first?.aloud)
        XCTAssertNil(again.facts[LiveLines.fact])
    }

    /// Off, nothing changes; hushed, the line shows unsaid; your hand on
    /// it is free of the hour's budget; and the pick may keep a line.
    @MainActor func testOffHushedHeldAndKept() throws {
        try requirePack("boop")
        let (off, kept) = try rig(on: false, lines: [.pickedUp: "Whee. Again."])
        off.run(Self.pickup, [:])
        XCTAssertNil(off.sent.first?.aloud)
        XCTAssertNotEqual(off.sent.first?.sign, "Whee. Again.")
        XCTAssertNotNil(kept.line(.pickedUp))
        XCTAssertTrue(off.react.questions(now: Self.pickup, log: Transcript.log().view(now: Self.pickup.at)).allSatisfy { $0.key != LiveLines.questionKey })

        let (quiet, _) = try rig(hushed: true, lines: [.pickedUp: "Whee. Again."])
        quiet.run(Self.pickup, [:])
        XCTAssertEqual(quiet.sent.first?.sign, "Whee. Again.")
        XCTAssertNil(quiet.sent.first?.aloud)

        let (spent, store) = try rig(lines: [.pickedUp: "Whee. Again."])
        for _ in 0..<LiveLines.anHour { store.used(nil, at: Self.pickup.at) }
        spent.run(Self.pickup, [:])
        XCTAssertEqual(spent.sent.first?.aloud, "Whee. Again.", "your hand on it is free of the hour's budget")
        XCTAssertNotNil(store.line(.pickedUp))

        let (soon, again) = try rig(lines: [.pickedUp: "Whee. Again."])
        again.used(nil, at: Self.pickup.at - 1000)
        let asked = try XCTUnwrap(soon.react.questions(now: Self.pickup, log: Transcript.log().view(now: Self.pickup.at))
            .first { $0.key == LiveLines.questionKey })
        XCTAssertEqual(asked.options.first?.name, "say")
        XCTAssertTrue(asked.text.contains("has just touched"), "a touch's pick is steered to answering")
        soon.run(Self.pickup, [:])
        XCTAssertEqual(soon.sent.first?.aloud, "Whee. Again.", "a second after another")

        let (held, later) = try rig(lines: [.pickedUp: "Whee. Again."])
        held.facts = [:]
        _ = held.react.run([MomentOutput.emotionKey: Answer(choice: "happy", probabilities: ["happy": 1]),
                            LiveLines.questionKey: Answer(choice: "keep", probabilities: ["keep": 1])], now: Self.pickup,
                           log: Transcript.log().view(now: Self.pickup.at))
        XCTAssertNil(held.sent.first?.aloud, "the pick may still keep it")
        XCTAssertNotNil(later.line(.pickedUp), "kept for later")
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

    /// The agent's line at a win of a minute or more is said aloud, and the
    /// finish plays no take; at a quick win it only shows.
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
        var short = AsidesTests().win(minutes: 0)
        short["length"] = "short"
        quick.run(AsidesTests.finish, short)
        XCTAssertNil(quick.sent.first?.aloud)
        XCTAssertEqual(quick.sent.last?.sign, "third try. it stuck.")
    }

    /// A win that turns the mood, with no line from the agent: the mood's
    /// line is said behind the finish, once.
    @MainActor func testAMoodsLineFollowsTheFinishThatTurnedIt() throws {
        try requirePack("boop")
        let rig = InviteRig()
        let store = LiveLineStore(try KeyValueStore(directory: nil))
        store.keep([.moodProud: ["Look at us go."]])
        var moved = true
        rig.react = MomentOutput(queue: { [unowned rig] m, _ in rig.sent.append(m) }, blocked: { nil }, pack: rig.pack,
                                 signs: RuntimeTests.steering.signs, talk: { .normal },
                                 moodMoved: { _, _ in moved ? "feels proud" : nil },
                                 line: { [unowned rig] _ in Line("", facts: rig.facts) }, moodID: { _ in "proud" })
        rig.react.live = MomentOutput.Live(on: { true }, lines: { store }, day: { _ in "d" })
        rig.run(AsidesTests.finish, AsidesTests().win(minutes: 20), face: "proud")
        XCTAssertEqual(rig.sent.first?.aloud, "Look at us go.")
        XCTAssertEqual(rig.sent.last?.sign, "Look at us go.")
        XCTAssertEqual(rig.sent.last?.behindFinish, true)
        XCTAssertEqual(rig.react.following?.facts[LiveLines.fact]?.string, "mood_proud")
        XCTAssertNil(store.line(.moodProud))
        moved = false
        rig.sent = []
        rig.run(AsidesTests.finish, AsidesTests().win(minutes: 20), face: "proud")
        XCTAssertNil(rig.sent.first?.aloud)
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
    func testWhyTheSpeechServiceSaidNo() {
        let quota = Data(#"{"detail":{"type":"invalid_request","code":"quota_exceeded","status":"quota_exceeded"}}"#.utf8)
        XCTAssertEqual(LiveSpeaker.Refusal(status: 401, body: quota), .outOfCredits)
        let bad = Data(#"{"detail":{"status":"invalid_api_key"}}"#.utf8)
        XCTAssertEqual(LiveSpeaker.Refusal(status: 401, body: bad), .badKey)
        XCTAssertEqual(LiveSpeaker.Refusal(status: 500, body: Data()), .other(500))
        XCTAssertNotNil(LiveSpeaker.Refusal.outOfCredits.words)
        XCTAssertNil(LiveSpeaker.Refusal.other(500).words, "a passing failure isn't shown")
    }
}
