import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

/// Standard and Lively on one path: the rules decide, the mind writes,
/// asked the same, and the tier picks only what says the line
/// (`Runtime.liveSpeaker`). With no live speech the recorded takes say it
/// (`TakeLadder`): a close match, else a plain line of the moment's, else
/// a sound.
final class TakeLadderTests: XCTestCase {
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

    private func pick(_ line: String, sign: String? = nil, _ bucket: TakeLadder.Bucket?, face: String = "happy", rules: [Take] = [],
                      title: AddressTitle? = nil, match: Bool = true) -> TakeLadder.Pick {
        var rng = SplitMix64(seed: 7)
        return TakeLadder.pick(line: line, sign: sign, bucket: bucket, face: face, rules: rules, title: title,
                               match: match ? TakeMatch(WordVectors()) : nil, rng: &rng)
    }

    /// Puts each line the live tester heard beside the take it was said
    /// by, as near as can be: the take is the nearest of all.
    struct Contrary: LineVectors {
        static let pairs = [["oof! rude", "hilarious!"], ["ow! hey, rude", "heehee!"], ["yay! i missed talking", "i snorted!"]]
        func vector(_ text: String) -> [Double]? {
            guard let i = Self.pairs.firstIndex(where: { $0.contains(text.lowercased()) }) else { return nil }
            return Self.pairs.indices.map { $0 == i ? 1 : 0 }
        }
    }

    /// The take says the line's own feeling: a line that doesn't laugh is
    /// never said by a laugh, however near in meaning the matcher finds it
    /// (the live mind's "oof! rude" was said by "Hilarious!"). With no take
    /// that fits, the plain step or none.
    func testATakeFitsTheLinesFeeling() throws {
        try requirePack("boop")
        for (line, bucket, face) in [("oof! rude", TakeLadder.Bucket.hehe, "amused"), ("ow! hey, rude", .hehe, "pleased"),
                                     ("yay! i missed talking", .thanks, "happy")] {
            var rng = SplitMix64(seed: 7)
            let p = TakeLadder.pick(line: line, bucket: bucket, face: face, match: TakeMatch(Contrary()), rng: &rng)
            XCTAssertNotEqual(p.step, .match, line)
            XCTAssertFalse(p.takes.contains { $0.part == .reply && $0.meaning == "hehe" }, "\(line): \(p.takes.map(\.text))")
        }
        var rng = SplitMix64(seed: 7)
        let laugh = TakeLadder.pick(line: "hehe, oof! rude", bucket: .hehe, face: "amused", match: TakeMatch(Contrary()), rng: &rng)
        XCTAssertFalse(laugh.takes.isEmpty, "a line that laughs may be said by a laugh")
    }

    /// In a low lasting mood the ladder says no cheer, whatever the line or
    /// the face (`Fit`): a win's glum line or a plain one, or nothing.
    func testALowMoodSaysNoCheerForTheMind() throws {
        try requirePack("boop")
        for mood in ["cross", "sad", "lonely"] {
            for (line, bucket) in [("yes! we did it, nailed it", TakeLadder.Bucket.win), ("thanks, love it", .thanks), ("hey, there you are", .back),
                                   ("ow, stop it", .hehe), ("done", .payoff)] {
                for face in ["pleased", "proud", "sad", "grumpy", "lonely"] {
                    var rng = SplitMix64(seed: 3)
                    let p = TakeLadder.pick(line: line, bucket: bucket, face: face, mood: mood, match: TakeMatch(WordVectors()), rng: &rng)
                    for t in p.takes { XCTAssertTrue(Fit.take(t, mood: mood), "\(mood), \(face), \(line): \(t.id)") }
                }
            }
        }
    }

    /// Pins R2C-2: a take says the mind's line only when its words mean
    /// it. The night's Apple-vector scores, from the round-2 coherence
    /// days: five takes that said something else, at 0.58 to 0.70, and
    /// twelve that said the line, from 0.55 up.
    func testAMatchedTakeMeansTheLine() {
        func take(_ text: String) -> Take {
            Take(id: "test.\(text)", text: text, part: .sentence, meaning: "test", kind: .phrase, moods: ["calm"], ms: 500)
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
        for (line, text, score) in other { XCTAssertFalse(TakeLadder.means(line, take(text), score: score), "\(line) by \(text)") }
        for (line, text, score) in same { XCTAssertTrue(TakeLadder.means(line, take(text), score: score), "\(line) by \(text)") }
        // Under `near`, a shared word is not enough.
        XCTAssertFalse(TakeLadder.means("ouch, that hurt", take("That hurt"), score: 0.5))
    }

    // MARK: The ladder

    /// Step 1: a line a take says is said by that take, of the moment's
    /// own and in the face's mood.
    func testALineATakeSaysIsSaidByIt() throws {
        try requirePack("boop")
        let back = pick("hey, there you are", .back)
        XCTAssertEqual(back.step, .match)
        XCTAssertEqual(back.takes.count, 1)
        let take = try XCTUnwrap(back.takes.first)
        XCTAssertTrue(take.text.lowercased().contains("there you are"), take.text)
        XCTAssertTrue(take.moods.contains("happy"))
        XCTAssertGreaterThanOrEqual(back.score ?? 0, TakeLadder.near)
        // The same line at a failure finds nothing of a welcome's.
        let wrong = pick("hey, there you are", .upset, face: "annoyed")
        XCTAssertFalse(wrong.takes.contains { $0.text.lowercased().contains("there you are") })
    }

    /// Step 2: a line no take is near gets a plain line of the moment's
    /// own, which names nothing; the rules' own take first, where they
    /// chose one. Step 3: with no words for the face, a sound.
    func testALineNoTakeIsNearGetsAPlainOne() throws {
        try requirePack("boop")
        let far = pick("zebra quantum marmalade", .win)
        XCTAssertEqual(far.step, .plain)
        XCTAssertNil(far.score)
        let take = try XCTUnwrap(far.takes.first)
        XCTAssertEqual(take.part, .skit)
        XCTAssertEqual(take.meaning, "win")
        XCTAssertTrue(TakeLadder.named(take.text).isEmpty, take.text)
        // The rules' take stands in the second step.
        let ruled = try XCTUnwrap(Voice.recordings(.skit, meaning: "win", in: .active).first { $0.kind == .word })
        XCTAssertEqual(pick("zebra quantum marmalade", .win, rules: [ruled]), TakeLadder.Pick(takes: [ruled], step: .plain))
        // No matcher on this Mac: the ladder starts at its second step.
        XCTAssertEqual(pick("hey, there you are", .back, match: false).step, .plain)
        // No bucket (a musing): only the rules' take could be said.
        XCTAssertEqual(pick("thinking, or napping?", nil), TakeLadder.Pick())
        XCTAssertEqual(pick("thinking, or napping?", nil, rules: [ruled]).takes, [ruled])
    }

    /// The mind may name every face the rules show and the history rows
    /// name (an upset's levels, lonely's), so none it answers is dropped.
    func testTheMindMayNameEveryFaceTheRulesShow() {
        let rules = Set(RulesBrain.faces.values.flatMap { $0 } + RulesBrain.variations.values.flatMap { $0 })
            .union(["cross", "sad", "lonely"].flatMap { m in (1...3).compactMap { RulesBrain.resting(m, level: $0) } })
        XCTAssertEqual(rules.subtracting(MindPage.faces), [])
    }

    /// Every bucket has a plain line or a sound in every face the mind may
    /// name, and none of them names a fact: a default never says what
    /// didn't happen.
    func testEveryBucketHasASafeDefaultThatNamesNothing() throws {
        try requirePack("boop")
        for bucket in TakeLadder.Bucket.allCases {
            var spoke = 0
            for face in MindPage.faces {
                var rng = SplitMix64(seed: 3)
                let plain = TakeLadder.core(bucket, face: face, sound: false, avoiding: [], in: .active, rng: &rng)
                let sound = TakeLadder.core(bucket, face: face, sound: true, avoiding: [], in: .active, rng: &rng)
                if plain != nil || sound != nil { spoke += 1 }
                if let plain {
                    XCTAssertTrue(TakeLadder.named(plain.text).isEmpty, "\(bucket) \(face): \(plain.text)")
                    XCTAssertFalse(Voice.borrowed(plain.id), plain.id)
                    XCTAssertLessThanOrEqual(plain.ms, Voice.maxSayMs)
                }
            }
            XCTAssertGreaterThan(spoke, 0, "\(bucket) has a default in some face")
        }
        // The everyday ones speak in every face.
        for bucket in [TakeLadder.Bucket.win, .upset, .back] {
            for face in MindPage.faces {
                var rng = SplitMix64(seed: 3)
                XCTAssertNotNil(TakeLadder.core(bucket, face: face, sound: false, avoiding: [], in: .active, rng: &rng)
                    ?? TakeLadder.core(bucket, face: face, sound: true, avoiding: [], in: .active, rng: &rng), "\(bucket) \(face)")
            }
        }
    }

    /// A take that names a fact plays only for a line that names it too,
    /// no take is borrowed from another language, and a title is only
    /// your own.
    func testATakeNeverSaysWhatTheLineDoesNot() throws {
        try requirePack("boop")
        for (bucket, face) in [(TakeLadder.Bucket.upset, "annoyed"), (.win, "happy"), (.back, "happy")] {
            let bare = TakeLadder.pool(bucket, face: face, has: [], swears: false, title: nil, in: .active)
            XCTAssertFalse(bare.isEmpty, "\(bucket)")
            for take in bare {
                XCTAssertTrue(TakeLadder.named(take.text).isEmpty, take.text)
                XCTAssertFalse(Voice.borrowed(take.id), take.id)
                XCTAssertFalse(take.meaning.hasPrefix("address."), take.id)
                XCTAssertNotEqual(take.kind, .swear)
                XCTAssertTrue(take.moods.contains(face))
            }
        }
        let tests = TakeLadder.pool(.upset, face: "annoyed", has: TakeLadder.named("the tests failed again"), swears: false, title: nil, in: .active)
        XCTAssertTrue(tests.contains { !TakeLadder.named($0.text).isEmpty }, "a line that names the tests may get a take that does")
        XCTAssertTrue(tests.allSatisfy { TakeLadder.named($0.text).isSubset(of: ["test", "again"]) })
        // Your title's takes join the moment they fit, and no other's.
        let title = try XCTUnwrap(AddressTitle.available.first)
        let called = TakeLadder.pool(.win, face: "happy", has: [], swears: false, title: title, in: .active)
        XCTAssertTrue(called.contains { $0.meaning == "address.\(title.rawValue).finish" })
        XCTAssertFalse(called.contains { $0.meaning.hasPrefix("address.") && !$0.meaning.hasPrefix("address.\(title.rawValue).") })
        XCTAssertFalse(TakeLadder.pool(.upset, face: "annoyed", has: [], swears: false, title: title, in: .active)
            .contains { $0.meaning.hasPrefix("address.") })
        // What is matched has no agent's name and no number.
        XCTAssertEqual(TakeLadder.cleaned("Claude failed 3 times. Ugh, AGAIN"), "failed times. ugh, again")
    }

    /// The moment's bucket: a hand is welcome or not by the face, and
    /// your words by how the mind read them.
    func testTheBucketIsTheMomentAndTheFace() {
        XCTAssertEqual(TakeLadder.bucket(.doneLong, face: "proud"), .win)
        XCTAssertEqual(TakeLadder.bucket(.checkFixed, face: "proud"), .fix)
        XCTAssertEqual(TakeLadder.bucket(.failed, face: "annoyed"), .upset)
        XCTAssertEqual(TakeLadder.bucket(.backDays, face: "excited"), .back)
        XCTAssertEqual(TakeLadder.bucket(.poke, face: "amused"), .hehe)
        XCTAssertEqual(TakeLadder.bucket(.poke, face: "annoyed"), .ouch)
        XCTAssertEqual(TakeLadder.bucket(.stroke, face: "grumpy"), .cross)
        XCTAssertEqual(TakeLadder.bucket(.stroke, face: "affectionate"), .hehe)
        XCTAssertEqual(TakeLadder.bucket(.words, face: "happy", heard: .thanks), .thanks)
        XCTAssertEqual(TakeLadder.bucket(.words, face: "sad", heard: .sadNews), .comfort)
        XCTAssertNil(TakeLadder.bucket(.words, face: "calm", heard: .plain))
        XCTAssertNil(TakeLadder.bucket(.idle, face: "calm"))
        XCTAssertNil(TakeLadder.bucket(.signal, face: "calm"))
    }

    /// The Mac's own vectors, where it has them: a line a take says is
    /// near it, past the limit, and a line about something else isn't.
    func testTheMacsOwnVectorsFindTheTake() throws {
        try requirePack("boop")
        // A Mac with no sentence vectors has no first step: nothing to check.
        guard let vectors = AppleVectors() else { return }
        let match = TakeMatch(vectors)
        var rng = SplitMix64(seed: 1)
        let near = TakeLadder.pick(line: "there you are!", bucket: .back, face: "happy", match: match, rng: &rng)
        XCTAssertEqual(near.step, .match, "\(near)")
        XCTAssertTrue(near.takes.first?.text.lowercased().contains("there you are") == true, "\(near)")
        let far = TakeLadder.pick(line: "the changelog shows up in search now, after the index stopped hating dates",
                                  bucket: .win, face: "proud", match: match, rng: &rng)
        XCTAssertEqual(far.step, .plain, "\(far)")
    }

    // MARK: Through the runtime

    private let dir = URL(fileURLWithPath: "/tmp/boop-tl-\(UUID().uuidString.prefix(8))")

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    /// A runtime that thinks with `stub` in `tier`, a speech key saved
    /// either way, its speech written to a folder.
    private func runtime(_ stub: LiveMindTests.Stub, tier: Tier?, title: AddressTitle? = nil) throws -> Runtime {
        try Runtime.setUp(stateDir: dir, name: "Pip")
        try AppSettings.update(in: dir) { $0.mind = .claude; $0.tier = tier; $0.addressTitle = title }
        let steering = try Steering(directory: CharacterPack.active.directory.appendingPathComponent("steering"))
        var options = Runtime.Options(stateDir: dir, socketPath: dir.appendingPathComponent("unused").path, link: nil, steering: steering)
        options.readSpeechKey = { _ in "a-key" }
        options.speechFolder = dir.appendingPathComponent("speech")
        options.mindSession = { _, _, _ in stub }
        options.lineVectors = { WordVectors() }
        return try Runtime(options)
    }

    private func settle(_ run: Runtime) {
        for _ in 0..<12 { run.home.sync {}; Thread.sleep(forTimeInterval: 0.05) }
        run.home.sync {}
    }

    private func minds(_ run: Runtime) -> [Event] {
        run.home.sync { run.harness.log.events.filter { $0.kind == Event.did && $0["by"]?.string == "mind" && $0["message"]?.string?.isEmpty == false } }
    }

    /// Standard with a speech key saved: nothing reaches the speech
    /// service. The mind is asked out loud all the same, with Standard's
    /// one line of steering; its line is shown, and a recorded take says
    /// it, which the record keeps with the ladder's step.
    func testStandardSaysTheMindsLineWithATakeAndNeverLiveSpeech() throws {
        try requirePack("boop")
        let stub = LiveMindTests.Stub([.success(#"{"heard": "thanks", "at": "boop", "say": "thanks! love it", "sign": "aw, thanks for the demo luck", "face": "happy"}"#)])
        let run = try runtime(stub, tier: .standard)
        defer { run.stop() }
        try run.start()
        settle(run)
        run.home.sync {
            XCTAssertNotNil(run.speaker, "a key is saved, and this run could make speech")
            XCTAssertNil(run.liveSpeaker, "but Standard has no live speaker")
            XCTAssertFalse(run.speaksLive)
            XCTAssertTrue(run.oneVoice && run.mindAloud)
        }
        run.said("thank you boop, you are the best")
        settle(run)
        let wake = try XCTUnwrap(stub.texts.last)
        XCTAssertTrue(wake.contains(MindPage.recorded), wake)
        let said = try XCTUnwrap(minds(run).last)
        XCTAssertEqual(said["message"]?.string, "thanks! love it")
        XCTAssertNil(said[MomentOutput.mindAloudFact], "not said in live speech")
        XCTAssertEqual(said["takes"]?.array?.count, 1)
        XCTAssertEqual(said[TakeLadder.stepFact]?.string, TakeLadder.Step.match.rawValue)
        let id = try XCTUnwrap(said["takes"]?.array?.first?.string)
        XCTAssertTrue(Take.all(in: .active).first { $0.id == id }?.text.lowercased().contains("thank") == true, id)
        XCTAssertEqual((try? FileManager.default.contentsOfDirectory(atPath: dir.appendingPathComponent("speech").path)) ?? [], [],
                       "no line's audio was made")
    }

    /// Lively with the same key and the same answer: the same question
    /// but for Standard's one line, and the line is said in live speech.
    func testLivelySaysTheSameLineInLiveSpeech() throws {
        try requirePack("boop")
        let stub = LiveMindTests.Stub([.success(#"{"heard": "thanks", "at": "boop", "say": "thanks! love it", "face": "happy"}"#)])
        let run = try runtime(stub, tier: .lively)
        defer { run.stop() }
        try run.start()
        settle(run)
        run.home.sync {
            XCTAssertNotNil(run.liveSpeaker)
            XCTAssertTrue(run.speaksLive && run.oneVoice)
        }
        run.said("thank you boop, you are the best")
        settle(run)
        let wake = try XCTUnwrap(stub.texts.last)
        XCTAssertTrue(wake.contains("May speak: yes, out loud. Short is best"), wake)
        let said = try XCTUnwrap(minds(run).last)
        XCTAssertEqual(said[MomentOutput.mindAloudFact]?.bool, true)
        XCTAssertNil(said[TakeLadder.stepFact])
        XCTAssertNil(said["takes"])
    }

    /// The two wakes differ in that one line and nothing else: one path.
    func testTheTiersAskTheSameQuestion() {
        let standard = MindPage.wake(rows: ["a row"], heart: "Pip is calm.", moment: "m", words: true, maySpeak: true, aloud: true, recorded: true)
        let lively = MindPage.wake(rows: ["a row"], heart: "Pip is calm.", moment: "m", words: true, maySpeak: true, aloud: true)
        let a = standard.components(separatedBy: "\n"), b = lively.components(separatedBy: "\n")
        XCTAssertEqual(a.count, b.count)
        XCTAssertEqual(zip(a, b).filter { $0 != $1 }.count, 1)
        XCTAssertEqual(a.last, "HEARD? AT? SAY? FACE?")
        // Kept quiet or muted, the tier changes nothing at all.
        for (speak, aloud) in [(false, true), (true, false)] {
            XCTAssertEqual(MindPage.wake(rows: [], heart: "h", moment: "m", words: false, maySpeak: speak, aloud: aloud, recorded: true),
                           MindPage.wake(rows: [], heart: "h", moment: "m", words: false, maySpeak: speak, aloud: aloud))
        }
    }

    /// What you asked to be called is on the mind's page, and a change
    /// starts a session that reads it.
    func testTheMindIsToldWhatToCallYou() throws {
        try requirePack("boop")
        let stub = LiveMindTests.Stub([])
        let run = try runtime(stub, tier: .standard, title: .boss)
        defer { run.stop() }
        try run.start()
        settle(run)
        let page = run.home.sync { run.mindSeed("PAGE") }
        XCTAssertTrue(page.contains(#"CALL ME: the person asked Pip to call them "Boss". Use it now and then"#), page)
        run.setAddress(.captain, frequency: .always)
        settle(run)
        let next = run.home.sync { run.mindSeed("PAGE") }
        XCTAssertTrue(next.contains(#"call them "Captain". Use it in most lines"#), next)
        run.setAddress(nil, frequency: .sometimes)
        settle(run)
        XCTAssertFalse(run.home.sync { run.mindSeed("PAGE") }.contains("CALL ME"))
    }

    /// Settings' Swearing is on the mind's page: off, no swear words in
    /// any soul; on, the soul's own level. A change starts a session that
    /// reads it.
    func testTheMindIsToldTheSwearingSetting() throws {
        try requirePack("boop")
        let stub = LiveMindTests.Stub([])
        let run = try runtime(stub, tier: .standard)
        defer { run.stop() }
        try run.start()
        settle(run)
        let off = run.home.sync { run.mindSeed("PAGE") }
        XCTAssertTrue(off.contains(MindPage.swearing(false)), off)
        XCTAssertFalse(off.contains(MindPage.swearing(true)), off)
        run.setSwearing(true)
        settle(run)
        let on = run.home.sync { run.mindSeed("PAGE") }
        XCTAssertTrue(on.contains(MindPage.swearing(true)), on)
        XCTAssertFalse(on.contains(MindPage.swearing(false)), on)
        XCTAssertNotEqual(MindPage.swearing(true), MindPage.swearing(false))
        XCTAssertTrue(MindPage.swearing(false).contains("whatever the soul"))
    }
}
