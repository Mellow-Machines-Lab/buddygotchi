import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

/// Lively with a live voice and without on one path: the rules decide, the
/// writer writes, asked the same, and the speech key picks only what says the
/// line (`Runtime.speaksLive`). With no live speech the recorded takes say it
/// (`NearestRecording`): one that means it, else a little sound.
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

    private func pick(_ line: String, sign: String? = nil, _ wish: Wish, words: Bool = false, heard: WriterAnswer.Heard? = nil, gentle: Bool = false, title: AddressTitle? = nil,
                      lately: RecordingSearch.Lately = .init(), match: Bool = true) -> NearestRecording.Pick {
        var rng = SplitMix64(seed: 7)
        return NearestRecording.pick(line: line, sign: sign, wish: wish, words: words, heard: heard, gentle: gentle, title: title, lately: lately,
                                     match: match ? RecordingMatch(WordVectors()) : nil, rng: &rng)
    }

    private func wish(_ purpose: Purpose, _ facts: Set<Fact>, face: String = "happy", mood: String? = nil) -> Wish {
        Wish(purpose: purpose, length: .long, facts: facts, face: face, mood: mood)
    }

    /// A take thanks you, laughs or pities only when the writer read your
    /// words so, or a laugh when its face laughs.
    func testAnAnswerThanksOnlyForKindWords() {
        XCTAssertFalse(NearestRecording.meant(.plain, face: "calm").contains(.praised))
        XCTAssertTrue(NearestRecording.meant(.thanks, face: "calm").contains(.praised))
        XCTAssertFalse(NearestRecording.meant(.plain, face: "curious").contains(.playful))
        XCTAssertTrue(NearestRecording.meant(.plain, face: "amused").contains(.playful), "its own joke may laugh")
        XCTAssertTrue(NearestRecording.meant(.frustrated, face: "sad").contains(.personSad))
        XCTAssertFalse(NearestRecording.meant(.plain, face: "sad").contains(.personSad))
    }

    /// In a low mood it says no cheer, whatever the writer's line or the face.
    func testALowMoodSaysNoCheerForTheWriter() throws {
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

    /// Then: a line no recording is near goes with a little sound for its
    /// face, never with a take that says something else.
    func testALineNoTakeIsNearGetsASound() throws {
        for face in WriterAnswer.faces {
            for gentle in [false, true] {
                let far = pick("zebra quantum marmalade", wish(.cheer, [.finished], face: face), gentle: gentle)
                XCTAssertEqual(far.step, .sound, face)
                XCTAssertNil(far.score)
                try XCTAssertEqual(XCTUnwrap(far.takes.first, face).kind, .sound, face)
            }
        }
        XCTAssertEqual(pick("hey hey, look who it is", wish(.greet, [.youBack]), match: false).step, .sound, "no matcher on this Mac")
        XCTAssertEqual(NearestRecording.cleaned("Claude failed 3 times. Ugh, AGAIN"), "failed times. ugh, again", "no agent's name, no number")
    }

    /// The writer reads a few recordings that are true at the moment, and
    /// the one it copies is said, whatever the vectors think.
    func testTheWriterPicksFromWhatItIsShown() throws {
        var rng = SplitMix64(seed: 3)
        let failed = NearestRecording.offer(wish(.complain, [.failed], face: "annoyed"), words: false, rng: &rng)
        XCTAssertTrue((4...NearestRecording.offered).contains(failed.count), "\(failed)")
        XCTAssertEqual(Set(failed).count, failed.count)
        var said = 0
        for text in failed {
            let it = pick(text, sign: "codex tripped on its own feet", wish(.complain, [.failed], face: "annoyed"), match: false)
            if it.step == .match { said += 1; XCTAssertEqual(it.takes.first?.text, text) }
        }
        XCTAssertGreaterThanOrEqual(said, failed.count / 2, "most have a voice for an annoyed face: \(failed)")
        // Your words may mean anything, so all their answers are shown, but
        // never one that fits the rules' own answer alone.
        let words = NearestRecording.offer(wish(.report, [.youSpoke, .askedStatus]), words: true, rng: &rng)
        XCTAssertFalse(words.isEmpty || words.contains("Take a look!"), "\(words)")
    }

    /// What was just said rests: the same line again gets another take, or a sound.
    func testATakeJustSaidRests() throws {
        let first = try XCTUnwrap(pick("hey, there you are", wish(.greet, [.youBack])).takes.first)
        var lately = RecordingSearch.Lately()
        lately.say([first])
        XCTAssertNotEqual(pick("hey, there you are", wish(.greet, [.youBack]), lately: lately).takes.first?.text, first.text)
        XCTAssertNotEqual(pick(first.text, wish(.greet, [.youBack]), lately: lately).takes.first?.text, first.text)
    }

    /// A no and a yes about one thing are near by the vectors, never one line.
    func testANoIsNeverSaidByAYes() {
        XCTAssertTrue(NearestRecording.disagree("not done yet", "Done"))
        XCTAssertTrue(NearestRecording.disagree("that wasn't it", "That was it"))
        XCTAssertFalse(NearestRecording.disagree("no, not again", "Not again!"))
        XCTAssertFalse(NearestRecording.disagree("finally done", "Done"))
        XCTAssertTrue(NearestRecording.contradict("robot? nope. a pet", "Yep"))
        XCTAssertFalse(NearestRecording.contradict("yes! no secrets, sorry", "Yes"))
        // Nor when the writer picked it itself: a sound goes with the sign.
        XCTAssertEqual(pick("Yep", sign: "a robot? nope", wish(.yes, [.youSpoke]), words: true, match: false).step, .sound)
        XCTAssertEqual(pick("Yep", sign: "a pet? of course", wish(.yes, [.youSpoke]), words: true, match: false).step, .match)
    }

    /// The writer may name every face the rules show and the history rows
    /// name (an upset's levels, lonely's), so none it answers is dropped.
    func testTheWriterMayNameEveryFaceTheRulesShow() {
        let rules = Set(RulesDecision.faces.values.flatMap { $0 } + RulesDecision.variations.values.flatMap { $0 })
            .union(["cross", "sad", "lonely"].flatMap { m in (1...3).compactMap { RulesDecision.resting(m, level: $0) } })
        XCTAssertEqual(rules.subtracting(WriterAnswer.faces), ["faint"], "but a meme face, the rules' own joke")
    }

    /// The Mac's own vectors, where it has them: a line a take says is
    /// near it, past the limit, and a line about something else isn't.
    func testTheMacsOwnVectorsFindTheTake() throws {
        // A Mac with no sentence vectors has no first step: nothing to check.
        guard let vectors = AppleVectors() else { return }
        let match = RecordingMatch(vectors)
        var rng = SplitMix64(seed: 1)
        let near = NearestRecording.pick(line: "there you are!", wish: wish(.greet, [.youBack]), match: match, rng: &rng)
        XCTAssertEqual(near.step, .match, "\(near)")
        XCTAssertTrue(near.takes.first?.text.lowercased().contains("there you are") == true, "\(near)")
        let far = NearestRecording.pick(line: "the changelog shows up in search now, after the index stopped hating dates",
                                        wish: wish(.cheer, [.finished], face: "proud"), match: match, rng: &rng)
        XCTAssertEqual(far.step, .sound, "\(far)")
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
        let stub = LineWriterTests.Stub([.success(#"{"heard": "thanks", "at": "boop", "say": "nice one! love it", "sign": "nice one, demo luck", "face": "happy"}"#)])
        let run = try runtime(stub)
        defer { run.stop() }
        try run.start()
        settle(run)
        run.home.sync {
            XCTAssertFalse(run.speaksLive)
            XCTAssertTrue(run.oneVoice && run.writerAloud)
        }
        run.said("you are the best, boop")
        settle(run)
        let wake = try XCTUnwrap(stub.texts.last)
        XCTAssertTrue(wake.contains(WriterAnswer.recorded), wake)
        let said = try XCTUnwrap(writers(run).last)
        XCTAssertEqual(said["message"]?.string, "nice one, demo luck", "its line is the sign's")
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
        XCTAssertEqual([spoken, broke, late].map { $0["message"]?.string }, ["nice one! love it", "nice one, demo luck", "nice one! love it"])
    }

    /// The two wakes differ in that line, and in the answer, whose sign
    /// comes first: written after a recording, it only said that again.
    func testBothVoicesAskTheSameQuestion() {
        let ask = { LineWriterTests.prompt(["a row"], wish: WriterAnswer.wish("m", words: true, maySpeak: true, aloud: true, recorded: $0)).page.text(for: .writer) }
        let standard = ask(true), lively = ask(false)
        let a = standard.components(separatedBy: "\n"), b = lively.components(separatedBy: "\n")
        XCTAssertEqual(a.count, b.count)
        XCTAssertEqual(zip(a, b).filter { $0 != $1 }.count, 2)
        XCTAssertEqual([a.last, b.last], ["HEARD? AT? SIGN, 7 words at most? SAY? FACE?", "HEARD? AT? SAY? FACE?"])
        // The recordings it may pick from are on that same line.
        XCTAssertTrue(WriterAnswer.wish("m", words: true, maySpeak: true, aloud: true, recorded: true, takes: ["Yay!", "Oh no"]).goesOut
            .hasSuffix(" \"Yay!\" \"Oh no\""))
        // Kept quiet or muted, the voice changes nothing at all.
        for (speak, aloud) in [(false, true), (true, false)] {
            XCTAssertEqual(WriterAnswer.wish("m", words: false, maySpeak: speak, aloud: aloud, recorded: true),
                           WriterAnswer.wish("m", words: false, maySpeak: speak, aloud: aloud))
        }
    }

    /// What the soul calls you is on the writer's page, and only its own.
    /// It rests while a line that used it is one of the last few.
    func testTheWriterIsToldWhatToCallYou() throws {
        func told(_ soul: String?, after line: String) throws -> String {
            defer { try? FileManager.default.removeItem(at: dir) }
            let run = try runtime(LineWriterTests.Stub([.success(#"{"say": "\#(line)", "face": "happy"}"#)]), soul: soul)
            defer { run.stop() }
            try run.start()
            settle(run)
            run.said("hi")
            settle(run)
            XCTAssertEqual(writers(run).last?["message"]?.string, line)
            return try run.home.sync {
                let e = try XCTUnwrap(run.harness.log.events.last)
                return run.writerPrompt(e, WriterAnswer.wish("m", words: false, maySpeak: true), at: run.options.clock()).page.text(for: .writer)
            }
        }
        let may = try told("gentle", after: "oh, hello you")
        XCTAssertTrue(may.contains(#"Pip calls the person "Bestie" now and then: this line may"#), may)
        try XCTAssertTrue(told("gentle", after: "oh, hello bestie").contains("this line calls them nothing"))
        try XCTAssertFalse(told(nil, after: "oh, hello you").contains("calls the person"))
    }

    /// Whether Boop swears is the soul's: Menace does, and the others'
    /// words tell the writer not to, at all.
    func testOnlyASoulThatSwearsSwears() throws {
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
