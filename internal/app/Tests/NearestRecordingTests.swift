import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

/// Lively with a live voice and without on one path: the rules decide, the
/// writer writes, asked the same, and the speech key picks only what says the
/// line (`Runtime.speaksLive`). With no live speech the recorded takes say it
/// (`NearestRecording`): a close match, else the rules' own line, else a sound.
final class NearestRecordingTests: XCTestCase {
    /// Words as numbers, for a test: one place for each word it knows, so
    /// two lines are as near as the words they share.
    struct WordVectors: LineVectors {
        static let words = ["there", "you", "are", "hey", "yes", "finally", "done", "nailed", "no", "oh", "again", "tests", "failed",
                            "build", "broke", "boss", "nice", "one", "stop", "ow", "thanks", "love", "it", "the", "not"]
        func vector(_ text: String) -> [Double]? {
            let said = Set(text.lowercased().split { !$0.isLetter }.map(String.init))
            let v = Self.words.map { said.contains($0) ? 1.0 : 0.0 }
            return v.contains(1) ? v : nil
        }
    }

    private func pick(_ line: String, sign: String? = nil, _ wish: Wish?, rules: [Recording] = [], title: AddressTitle? = nil,
                      match: Bool = true) -> NearestRecording.Pick {
        var rng = SplitMix64(seed: 7)
        return NearestRecording.pick(line: line, sign: sign, wish: wish, rules: rules, title: title,
                                     match: match ? RecordingMatch(WordVectors()) : nil, rng: &rng)
    }

    private func wish(_ purpose: Purpose, _ facts: Set<Fact>, face: String = "happy", mood: String? = nil) -> Wish {
        Wish(purpose: purpose, length: .long, facts: facts, face: face, mood: mood)
    }

    /// In a low mood it says no cheer, whatever the writer's line or the face.
    func testALowMoodSaysNoCheerForTheWriter() throws {
        try requirePack("boop")
        for mood in ["cross", "sad", "lonely"] {
            for (line, purpose, fact) in [("yes! we did it, nailed it", Purpose.cheer, Fact.finished), ("thanks, love it", .thanks, .praised),
                                          ("hey, there you are", .greet, .youBack), ("ow, stop it", .tease, .playful), ("done", .cheer, .highFive)] {
                for face in ["pleased", "proud", "sad", "grumpy", "lonely"] {
                    for t in pick(line, wish(purpose, [fact], face: face, mood: mood)).takes {
                        XCTAssertTrue(Fit.take(t, mood: mood), "\(mood), \(face), \(line): \(t.id)")
                    }
                }
            }
        }
    }

    /// Pins R2C-2: a take says the writer's line only when its words mean
    /// it. The night's Apple-vector scores, from the round-2 coherence
    /// days: five takes that said something else, at 0.58 to 0.70, and
    /// twelve that said the line, from 0.55 up.
    func testAMatchedTakeMeansTheLine() {
        func take(_ text: String) -> Recording {
            Recording(id: "test.\(text)", text: text, part: .sentence, meaning: "test", kind: .phrase, moods: ["calm"], ms: 500)
        }
        let other: [(String, String, Double)] = [
            ("ouch. that one hurt. a stroke would help", "Mm? I'm up", 0.58),
            ("that's four in a row. you're doing this on purpose", "Mm? I'm up", 0.58),
            ("ha, okay, you're relentless. i give up", "Mm? I'm up", 0.65),
            ("mmm... still a little sad", "Mm. A bit better. Still mad", 0.70),
            ("okay, okay, you've got me giggling now", "Easy on me", 0.64),
        ]
        let same: [(String, String, Double)] = [
            ("ouch. that hurt, a little. a pat would help", "That hurt", 0.55),
            ("oh no, the login test broke", "Hmm. The tests said no", 0.64),
            ("third fail in a row. come on", "Failed", 0.68),
            ("yes! finally green", "Yes, green", 0.76),
            ("hehe, boop!", "Wiggle giggle!", 0.77),
            ("ouch! hey, that hurt", "That hurt", 0.81),
            ("mmm... okay, that helps a little", "Mm. That helps a little", 0.85),
            ("you're back! i missed you so much", "You're back! I missed you", 0.90),
            ("yes! finally, the tests pass", "Finally! The tests pass", 0.91),
            ("ouch, that really hurt", "Oh, that hurt", 0.92),
            ("yay, you're back! missed you", "You're back! I missed you", 0.97),
            ("hi, you're back! i missed you", "You're back! I missed you", 1.0),
        ]
        for (line, text, score) in other { XCTAssertFalse(NearestRecording.means(line, take(text), score: score), "\(line) by \(text)") }
        for (line, text, score) in same { XCTAssertTrue(NearestRecording.means(line, take(text), score: score), "\(line) by \(text)") }
        // Under `near`, a shared word is not enough.
        XCTAssertFalse(NearestRecording.means("ouch, that hurt", take("That hurt"), score: 0.5))
    }

    // MARK: The steps

    /// First: a line a recording says is said by that recording, of those
    /// true at the moment and in the face's mood.
    func testALineATakeSaysIsSaidByIt() throws {
        try requirePack("boop")
        let back = pick("hey, there you are", wish(.greet, [.youBack]))
        XCTAssertEqual(back.step, .match)
        XCTAssertEqual(back.takes.count, 1)
        let take = try XCTUnwrap(back.takes.first)
        XCTAssertTrue(take.text.lowercased().contains("there you are"), take.text)
        XCTAssertTrue(take.moods.contains("happy"))
        XCTAssertGreaterThanOrEqual(back.score ?? 0, NearestRecording.near)
        // The same line at a failure finds nothing of a welcome's.
        let wrong = pick("hey, there you are", wish(.complain, [.failed], face: "annoyed"))
        XCTAssertFalse(wrong.takes.contains { $0.text.lowercased().contains("there you are") })
        // One in your title, only where that's yours.
        XCTAssertFalse(pick("hey boss, there you are", wish(.greet, [.youBack])).takes.contains { $0.title != nil })
    }

    /// Then: a line no recording is near is said by the one the rules chose,
    /// or the search's for the same wish. With no wish (a musing), only the
    /// rules' could be said.
    func testALineNoTakeIsNearGetsTheRulesOwn() throws {
        try requirePack("boop")
        let far = pick("zebra quantum marmalade", wish(.cheer, [.finished]))
        XCTAssertEqual(far.step, .plain)
        XCTAssertNil(far.score)
        try XCTAssertTrue(XCTUnwrap(far.takes.first).says(.finished))
        let ruled = Recording.named("word.success.done__happy")
        XCTAssertEqual(pick("zebra quantum marmalade", wish(.cheer, [.finished]), rules: [ruled]), NearestRecording.Pick(takes: [ruled], step: .plain))
        XCTAssertEqual(pick("hey, there you are", wish(.greet, [.youBack]), match: false).step, .plain, "no matcher on this Mac")
        XCTAssertEqual(pick("thinking, or napping?", nil), NearestRecording.Pick())
        XCTAssertEqual(pick("thinking, or napping?", nil, rules: [ruled]).takes, [ruled])
        XCTAssertEqual(NearestRecording.cleaned("Claude failed 3 times. Ugh, AGAIN"), "failed times. ugh, again", "no agent's name, no number")
    }

    /// The writer may name every face the rules show and the history rows
    /// name (an upset's levels, lonely's), so none it answers is dropped.
    func testTheWriterMayNameEveryFaceTheRulesShow() {
        let rules = Set(RulesDecision.faces.values.flatMap { $0 } + RulesDecision.variations.values.flatMap { $0 })
            .union(["cross", "sad", "lonely"].flatMap { m in (1...3).compactMap { RulesDecision.resting(m, level: $0) } })
        XCTAssertEqual(rules.subtracting(WriterAnswer.faces), [])
    }

    /// The Mac's own vectors, where it has them: a line a take says is
    /// near it, past the limit, and a line about something else isn't.
    func testTheMacsOwnVectorsFindTheTake() throws {
        try requirePack("boop")
        // A Mac with no sentence vectors has no first step: nothing to check.
        guard let vectors = AppleVectors() else { return }
        let match = RecordingMatch(vectors)
        var rng = SplitMix64(seed: 1)
        let near = NearestRecording.pick(line: "there you are!", wish: wish(.greet, [.youBack]), match: match, rng: &rng)
        XCTAssertEqual(near.step, .match, "\(near)")
        XCTAssertTrue(near.takes.first?.text.lowercased().contains("there you are") == true, "\(near)")
        let far = NearestRecording.pick(line: "the changelog shows up in search now, after the index stopped hating dates",
                                        wish: wish(.cheer, [.finished], face: "proud"), match: match, rng: &rng)
        XCTAssertEqual(far.step, .plain, "\(far)")
    }

    // MARK: Through the runtime

    private let dir = URL(fileURLWithPath: "/tmp/boop-tl-\(UUID().uuidString.prefix(8))")

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    /// A runtime that thinks with `stub` in `soul`, with a speech key or
    /// none, its speech written to a folder.
    private func runtime(_ stub: LineWriterTests.Stub, key: Bool = false, soul: String? = nil) throws -> Runtime {
        try Runtime.setUp(stateDir: dir, name: "Pip")
        try AppSettings.update(in: dir) { $0.writer = .claude; $0.soul = soul }
        let steering = try Steering(directory: CharacterPack.active.directory.appendingPathComponent("steering"))
        var options = Runtime.Options(stateDir: dir, socketPath: dir.appendingPathComponent("unused").path, link: nil, steering: steering)
        options.readSpeechKey = { _ in key ? "a-key" : nil }
        options.speechFolder = dir.appendingPathComponent("speech")
        options.writerSession = { _, _, _ in stub }
        options.lineVectors = { WordVectors() }
        return try Runtime(options)
    }

    private func settle(_ run: Runtime) {
        for _ in 0..<12 { run.home.sync {}; Thread.sleep(forTimeInterval: 0.05) }
        run.home.sync {}
    }

    private func writers(_ run: Runtime) -> [Event] {
        run.home.sync { run.harness.log.events.filter { $0.kind == Event.did && $0["by"]?.string == "mind" && $0["message"]?.string?.isEmpty == false } }
    }

    /// With no speech key nothing reaches the speech service. The writer is
    /// asked out loud all the same, with one line of steering for the
    /// recorded voice; its line is shown, and a recorded take says
    /// it, which the record keeps with the step.
    func testWithNoKeyATakeSaysTheWritersLine() throws {
        try requirePack("boop")
        let stub = LineWriterTests.Stub([.success(#"{"heard": "thanks", "at": "boop", "say": "nice one! love it", "sign": "nice one, demo luck", "face": "happy"}"#)])
        let run = try runtime(stub)
        defer { run.stop() }
        try run.start()
        settle(run)
        run.home.sync {
            XCTAssertFalse(run.speaksLive)
            XCTAssertTrue(run.oneVoice && run.writerAloud)
        }
        run.said("thank you boop, you are the best")
        settle(run)
        let wake = try XCTUnwrap(stub.texts.last)
        XCTAssertTrue(wake.contains(WriterAnswer.recorded), wake)
        let said = try XCTUnwrap(writers(run).last)
        XCTAssertEqual(said["message"]?.string, "nice one! love it")
        XCTAssertNil(said[MomentOutput.writerAloudFact], "not said in live speech")
        XCTAssertEqual(said["takes"]?.array?.count, 1)
        XCTAssertEqual(said[NearestRecording.stepFact]?.string, NearestRecording.Step.match.rawValue)
        let id = try XCTUnwrap(said["takes"]?.array?.first?.string)
        XCTAssertTrue(Recording.all(in: .active).first { $0.id == id }?.text.lowercased().contains("nice") == true, id)
        XCTAssertEqual((try? FileManager.default.contentsOfDirectory(atPath: dir.appendingPathComponent("speech").path)) ?? [], [],
                       "no line's audio was made")
    }

    /// With a key and the same answer: the same question but for that one
    /// line, and the line is said in live speech.
    func testWithAKeyTheSameLineIsLiveSpeech() throws {
        try requirePack("boop")
        let stub = LineWriterTests.Stub([.success(#"{"heard": "thanks", "at": "boop", "say": "thanks! love it", "face": "happy"}"#)])
        let run = try runtime(stub, key: true)
        defer { run.stop() }
        try run.start()
        // The service is played by a script: a test never asks a real one.
        run.home.sync { run.player.speaker = LiveSpeaker(card: .example, key: { "a-key" }, model: MomentPlayerTests.Scripted()) }
        settle(run)
        run.home.sync {
            XCTAssertNotNil(run.liveSpeaker)
            XCTAssertTrue(run.speaksLive && run.oneVoice)
        }
        run.said("thank you boop, you are the best")
        settle(run)
        let wake = try XCTUnwrap(stub.texts.last)
        XCTAssertTrue(wake.contains("May speak: yes, out loud. Two short sentences at most"), wake)
        let said = try XCTUnwrap(writers(run).last)
        XCTAssertEqual(said[MomentOutput.writerAloudFact]?.bool, true)
        XCTAssertNil(said[NearestRecording.stepFact])
        XCTAssertNil(said["takes"])
    }

    /// What goes wrong with a line's voice, and what you get: credits run
    /// out and the nearest recording says it; a voice that's late leaves
    /// the sign; and each record says how the line was said.
    func testWhatSaysTheLineWhenItsVoiceFails() throws {
        try requirePack("boop")
        let line = #"{"heard": "thanks", "at": "boop", "say": "nice one! love it", "sign": "nice one, demo luck", "face": "happy"}"#
        func said(_ speech: MomentPlayerTests.Scripted) throws -> Event {
            defer { try? FileManager.default.removeItem(at: dir) }
            let run = try runtime(LineWriterTests.Stub([.success(line)]), key: true)
            defer { run.stop() }
            try run.start()
            run.home.sync { run.player.speaker = LiveSpeaker(card: .example, key: { "a-key" }, model: speech, deadline: 0.2) }
            settle(run)
            run.said("thank you boop, you are the best")
            settle(run)
            return try XCTUnwrap(writers(run).last)
        }
        let spoken = try said(.init())
        XCTAssertEqual(spoken[MomentOutput.saidByFact]?.string, "scripted/one")
        let broke = try said(.init(refusal: .outOfCredits))
        XCTAssertEqual(broke[MomentOutput.saidByFact]?.string, MomentOutput.SaidBy.recording)
        XCTAssertEqual(broke["takes"]?.array?.count, 1)
        let late = try said(.init(after: 2))
        XCTAssertEqual(late[MomentOutput.saidByFact]?.string, MomentOutput.SaidBy.sign)
        XCTAssertNil(late["takes"])
        XCTAssertNil(late[MomentOutput.writerAloudFact])
        for e in [spoken, broke, late] { XCTAssertEqual(e["message"]?.string, "nice one! love it") }
    }

    /// The two wakes differ in that one line and nothing else: one path.
    func testBothVoicesAskTheSameQuestion() {
        let ask = { LineWriterTests.prompt(["a row"], wish: WriterAnswer.wish("m", words: true, maySpeak: true, aloud: true, recorded: $0)).page.text(for: .writer) }
        let standard = ask(true), lively = ask(false)
        let a = standard.components(separatedBy: "\n"), b = lively.components(separatedBy: "\n")
        XCTAssertEqual(a.count, b.count)
        XCTAssertEqual(zip(a, b).filter { $0 != $1 }.count, 1)
        XCTAssertEqual(a.last, "HEARD? AT? SAY? FACE?")
        // Kept quiet or muted, the voice changes nothing at all.
        for (speak, aloud) in [(false, true), (true, false)] {
            XCTAssertEqual(WriterAnswer.wish("m", words: false, maySpeak: speak, aloud: aloud, recorded: true),
                           WriterAnswer.wish("m", words: false, maySpeak: speak, aloud: aloud))
        }
    }

    /// What the soul calls you is on the writer's page, and only its own.
    func testTheWriterIsToldWhatToCallYou() throws {
        try requirePack("boop")
        let run = try runtime(LineWriterTests.Stub([]), soul: "gentle")
        defer { run.stop() }
        try run.start()
        run.said("hi")
        settle(run)
        func page() throws -> String {
            try run.home.sync {
                let e = try XCTUnwrap(run.harness.log.events.last)
                return run.writerPrompt(e, WriterAnswer.wish("m", words: false, maySpeak: true), at: run.options.clock()).page.text(for: .writer)
            }
        }
        let told = try page()
        XCTAssertTrue(told.contains(#"Pip calls the person "Bestie" now and then"#), told)
        run.change { $0.soul = nil }
        settle(run)
        try XCTAssertFalse(page().contains("calls the person"))
    }

    /// Whether Boop swears is the soul's: Menace does, and the others'
    /// words tell the writer not to, at all.
    func testOnlyASoulThatSwearsSwears() throws {
        try requirePack("boop")
        let stub = LineWriterTests.Stub([])
        let run = try runtime(stub)
        defer { run.stop() }
        try run.start()
        settle(run)
        XCTAssertFalse(run.home.sync { run.swears })
        run.change { $0.soul = "feral" }
        settle(run)
        XCTAssertTrue(run.home.sync { run.swears })
        for soul in try Steering(directory: CharacterPack.active.directory.appendingPathComponent("steering")).souls {
            XCTAssertEqual(soul.swears, soul.id == "feral", soul.id)
            XCTAssertEqual(soul.voice.split(whereSeparator: \.isWhitespace).joined(separator: " ").contains("not even damn or hell"), !soul.swears, soul.id)
        }
    }
}
