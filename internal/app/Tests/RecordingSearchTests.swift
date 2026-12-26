import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

/// The recordings' labels and the search that finds the line to say
/// (`LabelledRecording`, `RecordingSearch`), on Boop's own voice.
final class RecordingSearchTests: XCTestCase {
    /// The faces that speak: the pack's, and the meme faces a skit may show.
    static let faces = CharacterPack.active.moods.map(\.id) + ["smug", "silent_scream", "faint"]

    // MARK: The labels

    /// Every line of the voice has a label, and every label has a line.
    /// `boopdev check` says the same.
    func testEveryRecordingHasALabel() {
        XCTAssertEqual(LabelledRecording.problems(in: .active), [])
    }

    /// The labels are strict: a purpose, a fact or a field nobody knows is
    /// refused, and so is a line that needs nothing.
    func testALabelThatDoesNotFitIsRefused() throws {
        let good = #"{"line": "skit.win", "words": "Done", "purpose": "report", "needs": ["finished"], "say_when": "A task is done."}"#
        func read(_ text: String) throws -> RecordingLabel {
            try RecordingLabel.read(JSONValue(foundation: JSONSerialization.jsonObject(with: Data(text.utf8))).object ?? [:])
        }
        try XCTAssertEqual(read(good).needs, [.finished])
        for (bad, why) in [(#""report""#, #""gloat""#), (#"["finished"]"#, #"["finnished"]"#), (#"["finished"]"#, "[]"),
                           (#""needs""#, #""tone": "dry", "needs""#), (#""A task is done.""#, #""""#)] {
            do {
                _ = try read(good.replacingOccurrences(of: bad, with: why))
                XCTFail("read \(why)")
            } catch {}
        }
    }

    /// Each purpose and fact is used, so none is a word that does nothing.
    func testTheVocabularyIsAllInUse() {
        let labels = LabelledRecording.byFact(.active).values.joined().map(\.label)
        XCTAssertEqual(Set(Purpose.allCases).subtracting(labels.map(\.purpose)), [])
        XCTAssertEqual(Set(Fact.allCases).subtracting(labels.flatMap(\.needs)), [])
        XCTAssertEqual(Set(Subject.allCases).subtracting(labels.compactMap(\.subject)).subtracting([.result]), [])
    }

    // MARK: What it may never say

    /// A nap is only talked of after a break too short for one, and a
    /// problem is only little at a check, never at a turn that failed.
    func testANapAndALittleProblemFitTheirMoment() {
        func said(_ facts: Set<Fact>) -> Set<String> {
            Set(Self.faces.flatMap { RecordingSearch.fitting(Wish(purpose: .greet, length: .long, facts: facts, face: $0), in: .active).map(\.label.words) })
        }
        let naps: Set = ["I almost took a nap", "Another minute and I'd nap", "You beat my yawn"]
        XCTAssertTrue(naps.isSubset(of: said([.youBack, .sameDay, .awayShort])))
        XCTAssertTrue(naps.isDisjoint(with: said([.youBack, .sameDay, .awayHour])))
        let little: Set = ["Hmm. Little problem", "A little snag", "Little hiccup", "Little bump"]
        XCTAssertTrue(little.isSubset(of: said([.checkFailed])))
        XCTAssertTrue(little.isDisjoint(with: said([.failed, .failedLong, .gaveUp])))
        // What it said of your break is in the hello now, never the day's first.
        XCTAssertTrue(said([.youBack, .sameDay]).contains("Better? Welcome back"))
        XCTAssertFalse(said([.youBack]).contains("Better? Welcome back"))
    }

    /// A line is said only where all it needs is true, where it names the
    /// moment's own subject or none, and in the face shown.
    func testNothingUntrueIsEverSaid() {
        let moments: [Set<Fact>] = [[.finished], [.finished, .finishedLong], [.failed], [.checkFailed], [.fixed], [.youBack], [.poked], [.answered],
                                    [.waits, .waitsPlan]]
        for facts in moments {
            for subject in [nil, Subject.tests, .plan] {
                for face in Self.faces {
                    for r in RecordingSearch.fitting(Wish(purpose: .report, length: .long, facts: facts, subject: subject, face: face), in: .active) {
                        XCTAssertTrue(facts.isSuperset(of: r.label.needs), "\(facts): \(r.label.words)")
                        XCTAssertTrue(r.label.subject == nil || r.label.subject == subject, r.label.words)
                        XCTAssertTrue(r.take.moods.contains(face) || Fit.lends[face].map(r.take.moods.contains) == true, r.take.id)
                        XCTAssertNil(r.take.title, "no title nobody asked for")
                        XCTAssertNotEqual(r.take.kind, .swear, "a swear nobody asked for")
                    }
                }
            }
        }
    }

    /// The words that claim a fix or a release need one.
    func testAWordThatClaimsAFixNeedsOne() {
        for r in LabelledRecording.byFact(.active).values.joined() {
            let said = r.label.words.lowercased()
            if said.contains("fixed") || said.contains("green again") { XCTAssertTrue(r.label.needs.contains(.fixed), r.label.words) }
            if said.contains("shipped") { XCTAssertTrue(r.label.needs.contains(.shipped), r.label.words) }
            if said.split(whereSeparator: { !$0.isLetter }).contains(where: { $0 == "test" || $0 == "tests" }) { XCTAssertEqual(r.label.subject, .tests, r.label.words) }
            if r.take.kind == .swear { XCTAssertTrue(r.label.needs.contains(.swears), r.label.words) }
        }
    }

    /// In a low mood (cross, sad, lonely) no line cheers, whatever the face.
    func testALowMoodNeverSaysACheeringTake() {
        let cheers: Set = ["Ta-da", "Hooray", "Victory", "Nailed it", "Yay", "Love you too", "Haha", "Lol", "You're funny",
                           "Happy circuits", "On a roll!", "Cheers", "Success", "We did it"]
        let moments: [Set<Fact>] = [[.finished], [.finished, .finishedLong, .finishedHard], [.fixed], [.youBack], [.failed], [.youSpoke, .praised, .loved],
                                    [.playful, .joked], [.greeted], [.poked], [.answered, .answeredQuick]]
        for mood in ["cross", "sad", "lonely"] {
            for facts in moments {
                for face in Self.faces {
                    for r in RecordingSearch.fitting(Wish(purpose: .cheer, length: .long, facts: facts, face: face, mood: mood), in: .active) {
                        XCTAssertFalse(cheers.contains(r.take.text) || Fit.bright.contains(r.take.moods[0]), "\(mood), \(face): \(r.take.id)")
                        if facts.contains(.finished) { XCTAssertTrue(r.label.needs.contains(.boopLow), "\(mood): a quiet win, not \(r.take.text)") }
                    }
                }
            }
        }
        XCTAssertTrue(Fit.plays(.named("word.celebrate.victory__calm"), face: "sad", mood: "calm"), "a calm mood keeps its lending")
    }

    /// In a low mood a win and a fix are still said, quietly, in every face
    /// the rules show there: a short one in one plain word.
    func testALowMoodStillSaysItsWinsQuietly() throws {
        let wins: [RulesDecision.Slot: Set<Fact>] = [.doneLong: [.finished], .doneVeryLong: [.finished, .finishedLong], .checkFixed: [.fixed]]
        for mood in ["cross", "sad", "lonely"] {
            for (slot, facts) in wins {
                for face in Set(RulesDecision.colour(RulesDecision.faces[slot]! + ["smug"], mood: mood, level: 2, slot: slot)) {
                    var said = Set<String>(), rng = SplitMix64(seed: 3), lately = RecordingSearch.Lately()
                    for _ in 0..<12 {
                        let found = try XCTUnwrap(RecordingSearch.find(Wish(purpose: .report, length: .long, facts: facts, face: face, mood: mood),
                                                                       lately: lately, rng: &rng), "\(mood), \(slot), \(face)")
                        lately.say([found.take])
                        said.insert(found.take.text)
                    }
                    // A fix has two quiet lines that name nothing; the rest name the tests or the build.
                    XCTAssertGreaterThan(said.count, slot == .checkFixed ? 1 : 2, "\(mood), \(slot), \(face): \(said)")
                }
            }
            for face in Set(RulesDecision.colour(RulesDecision.faces[.doneShort]!, mood: mood, level: 2, slot: .doneShort)) {
                var rng = SplitMix64(seed: 3)
                let found = RecordingSearch.find(Wish(purpose: .report, length: .short, atMost: .short, facts: [.finished], face: face, mood: mood), rng: &rng)
                XCTAssertTrue(Fit.plainWins.contains(found?.take.text ?? ""), "\(mood), \(face): \(found?.take.text ?? "nothing")")
            }
        }
    }

    /// "Yes", "no", "I don't know", a hello, an ask and a noticing are
    /// never said for one another, or for anything else.
    func testAStrictPurposeHasNoStandIn() throws {
        let facts: Set<Fact> = [.youSpoke, .praised, .asked, .misheard]
        for purpose in Purpose.allCases {
            for seed in UInt64(0)..<30 {
                var rng = SplitMix64(seed: seed)
                guard let found = RecordingSearch.find(Wish(purpose: purpose, length: .short, facts: facts, face: "happy"), rng: &rng) else { continue }
                if purpose.strict { XCTAssertEqual(found.label.purpose, purpose) }
                if found.label.purpose.strict { XCTAssertEqual(found.label.purpose, purpose) }
                XCTAssertEqual(found.asWished, found.label.purpose == purpose)
            }
        }
        var rng = SplitMix64(seed: 1)
        XCTAssertNil(RecordingSearch.find(Wish(purpose: .yes, length: .long, facts: [.finished], face: "happy"), rng: &rng), "nothing, sooner than wrong")
    }

    // MARK: What it says

    /// A moment, what was wished there, and lines that would be good: this
    /// list is how the search is tuned (`RecordingSearch.Weights`). Add a
    /// row when Boop says something that doesn't fit.
    static let moments: [(what: String, wish: Wish, good: Set<String>)] = [
        ("a long task done", Wish(purpose: .relief, length: .long, facts: [.finished, .finishedLong], face: "proud"),
         ["Phew. Finally done!", "Climbed that mountain", "Long run. Big stretch", "That was a whole journey", "One very big tick"]),
        ("a hard-won win", Wish(purpose: .relief, length: .long, facts: [.finished, .finishedHard], face: "proud"), ["Phew. Quite the puzzle", "Made it through the bumps", "Done, the hard way"]),
        ("a short win", Wish(purpose: .cheer, length: .short, facts: [.finished], face: "happy"), ["Hooray", "Yay", "Huzzah", "Ta-da", "Victory"]),
        ("the tests pass again", Wish(purpose: .relief, length: .long, facts: [.fixed], subject: .tests, face: "proud"),
         ["Finally! The tests pass", "Green again. Phew", "Yes, green"]),
        ("the tests failed", Wish(purpose: .surprise, length: .long, facts: [.checkFailed], subject: .tests, face: "annoyed"),
         ["Uh oh. The tests failed", "Hmm. The tests said no"]),
        ("the build broke", Wish(purpose: .surprise, length: .long, facts: [.checkFailed], subject: .build, face: "annoyed"), ["Uh oh. The build broke"]),
        ("failing again and again, in a soul that swears", Wish(purpose: .complain, length: .long, facts: [.failed, .failedAgain, .swears], face: "grumpy"),
         ["Damn it. Again!"]),
        ("you back after days", Wish(purpose: .greet, length: .long, facts: [.youBack, .awayDays], face: "happy"), ["Whoa. It's been days!", "Long time no boop!"]),
        ("you back in a moment", Wish(purpose: .greet, length: .long, facts: [.youBack, .awayShort], face: "happy"), ["Back already!", "What a tiny break"]),
        ("a plan to look at", Wish(purpose: .ask, length: .long, facts: [.waits, .waitsPlan], subject: .plan, face: "curious"), ["Plan's ready", "My plan's ready"]),
        ("your quick yes", Wish(purpose: .thanks, length: .long, facts: [.answered, .answeredApproval], face: "pleased"), ["Quick! Thanks", "Thanks for jumping in"]),
        ("woken by a poke", Wish(purpose: .surprise, length: .long, facts: [.woken], face: "curious"), ["Mm? I'm up"]),
        ("a high five", Wish(purpose: .cheer, length: .long, facts: [.highFive], face: "excited"), ["Boom!"]),
    ]

    /// Prints, for every row of `moments`, what the search says over twenty
    /// tries, and fails where none of the good lines comes up.
    func testEachMomentGetsAGoodLine() {
        for m in Self.moments {
            var said: [String: Int] = [:], lately = RecordingSearch.Lately(), rng = SplitMix64(seed: 11)
            for _ in 0..<20 {
                guard let found = RecordingSearch.find(m.wish, lately: lately, rng: &rng) else { continue }
                said[found.take.text, default: 0] += 1
                lately.say([found.take])
            }
            XCTAssertFalse(m.good.isDisjoint(with: said.keys), "\(m.what): \(said.keys.sorted())")
        }
    }

    /// The best line for a moment beats one that fits any: a line that
    /// names the check, and a swear where swears are allowed.
    func testTheClosestLineComesFirst() throws {
        var rng = SplitMix64(seed: 2)
        for _ in 0..<20 {
            let tests = try XCTUnwrap(RecordingSearch.find(Wish(purpose: .surprise, length: .long, facts: [.checkFailed], subject: .tests, face: "annoyed"), rng: &rng))
            XCTAssertEqual(tests.label.subject, .tests, tests.take.text)
            let swear = try XCTUnwrap(RecordingSearch.find(Wish(purpose: .complain, length: .short, facts: [.failed, .swears], face: "grumpy"), rng: &rng))
            XCTAssertTrue(swear.label.needs.contains(.swears), swear.take.text)
        }
    }

    /// The line asked for is as long as asked, where the voice has one, and
    /// never longer than the moment allows.
    func testTheLengthIsAWishAndTheMostIsALimit() throws {
        var rng = SplitMix64(seed: 3)
        for (length, kind) in [(Length.sound, Recording.Kind.sound), (.short, .word), (.long, .phrase)] {
            for _ in 0..<10 {
                let found = try XCTUnwrap(RecordingSearch.find(Wish(purpose: .cheer, length: length, facts: [.finished], face: "happy"), rng: &rng))
                XCTAssertEqual(found.take.kind, kind, found.take.text)
            }
        }
        for r in RecordingSearch.fitting(Wish(purpose: .cheer, length: .long, atMost: .short, facts: [.finished], face: "happy", maxMs: 1250), in: .active) {
            XCTAssertTrue(r.length <= .short && r.take.ms <= 1250, r.take.id)
        }
    }

    /// Lines take turns: none comes back while another that fits as well
    /// is still to be said, and two from other languages never come close
    /// together.
    func testLinesTakeTurns() throws {
        var rng = SplitMix64(seed: 4), lately = RecordingSearch.Lately(), said: [Recording] = []
        for _ in 0..<20 {
            let found = try XCTUnwrap(RecordingSearch.find(Wish(purpose: .report, length: .long, facts: [.finished], face: "happy"), lately: lately, rng: &rng))
            said.append(found.take)
            lately.say([found.take])
        }
        XCTAssertEqual(Set(said.map(\.text)).count, 20)
        let borrowed = said.indices.filter { Voice.borrowed(said[$0].id) }
        for (a, b) in zip(borrowed, borrowed.dropFirst()) { XCTAssertGreaterThan(b - a, 6) }
        // With only a few that fit, the one said longest ago.
        lately = .init()
        var few: [String] = []
        for _ in 0..<6 {
            let found = try XCTUnwrap(RecordingSearch.find(Wish(purpose: .ask, length: .long, facts: [.waits, .waitsPlan], subject: .plan, face: "curious"),
                                                           lately: lately, rng: &rng))
            XCTAssertNotEqual(found.take.text, few.last)
            few.append(found.take.text)
            lately.say([found.take])
        }
    }

    /// A line is found among thousands well inside a frame of the board's.
    func testTheSearchIsQuick() {
        var rng = SplitMix64(seed: 5)
        let wish = Wish(purpose: .cheer, length: .long, facts: [.finished, .finishedLong, .finishedHard, .night], face: "happy")
        _ = RecordingSearch.find(wish, rng: &rng)
        let start = Date()
        for _ in 0..<20 { _ = RecordingSearch.find(wish, rng: &rng) }
        XCTAssertLessThan(Date().timeIntervalSince(start) / 20, 0.05)
    }

    /// The meaning ranks the lines that fit, and adds none: a line whose
    /// `say_when` is nearest what happened wins.
    func testMeaningRanksWhatFits() throws {
        struct OneLine: LineVectors {
            func vector(_ text: String) -> [Double]? { text.contains("tired") || text.hasPrefix("A task finished") ? [1, 0] : [0, 1] }
        }
        let match = RecordingMatch(OneLine()), wish = Wish(purpose: .cheer, length: .short, facts: [.finished], face: "happy")
        let fits = RecordingSearch.fitting(wish, in: .active)
        XCTAssertEqual(match.scores(of: Set(fits.map(\.label.sayWhen)), to: wish.happened), [:], "nothing read yet: no wait for it")
        var a = SplitMix64(seed: 6), b = SplitMix64(seed: 6)
        let plain = try XCTUnwrap(RecordingSearch.find(wish, rng: &a)), ranked = try XCTUnwrap(RecordingSearch.find(wish, meaning: match, rng: &b))
        XCTAssertEqual(plain, ranked, "a Mac with no vectors still finds a line")
    }

    /// A word gets a sound before it now and then: the same purpose, the
    /// same mood, in the time there is. Never before a sound or a sentence.
    func testAWordMayGetASoundOfTheSame() throws {
        let player = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../firmware/src/voice/player.h").standardizedFileURL, encoding: .utf8)
        XCTAssertEqual(player.firstMatch(of: /kJoinGapMs = (\d+);/).flatMap { Int($0.1) }, Voice.joinGapMs, "the board's gap")
        var rng = SplitMix64(seed: 6), led = 0, words = 0
        for face in Self.faces {
            let wish = Wish(purpose: .relief, length: .short, facts: [.fixed], face: face)
            for r in RecordingSearch.fitting(wish, in: .active) {
                let found = RecordingSearch.Found(take: r.take, label: r.label, asWished: true)
                let lead = RecordingSearch.lead(before: found, wish, rng: &rng)
                guard r.take.kind == .word else {
                    XCTAssertNil(lead, r.take.id)
                    continue
                }
                words += 1
                guard let lead else { continue }
                led += 1
                XCTAssertEqual(lead.kind, .sound)
                XCTAssertEqual(lead.moods.first, r.take.moods.first, "performed in the same mood")
                XCTAssertLessThanOrEqual(lead.ms + Voice.joinGapMs + r.take.ms, Voice.maxSayMs)
            }
        }
        XCTAssertGreaterThan(led, 0)
        XCTAssertLessThan(led, words)
    }

    /// Every speaking face can call you, name what waits, and point at it
    /// again, without saying the same twice.
    func testEveryFaceCanCallAndPoint() throws {
        var rng = SplitMix64(seed: 7)
        for (fact, subject) in [(Fact.waitsApproval, nil), (.waitsQuestion, Subject.question), (.waitsPlan, .plan), (.pointing, nil), (.patient, nil)] {
            for face in Self.faces {
                var lately = RecordingSearch.Lately(), last: String?
                for _ in 0..<3 {
                    let wish = Wish(purpose: .ask, length: .long, facts: [.waits, fact], subject: subject, face: face, maxMs: 1250)
                    let found = try XCTUnwrap(RecordingSearch.find(wish, lately: lately, rng: &rng), "\(fact) \(face)")
                    XCTAssertTrue(found.label.needs.contains(fact), found.take.text)
                    XCTAssertNotEqual(found.take.text, last)
                    last = found.take.text
                    lately.say([found.take])
                }
            }
        }
    }

    /// Every everyday moment has a line in every speaking face.
    func testEveryFaceHasALine() {
        let moments: [(Purpose, Set<Fact>)] = [
            (.cheer, [.finished]), (.complain, [.failed]), (.relief, [.fixed]), (.greet, [.youBack]), (.thanks, [.answered]),
            (.greet, [.greeted]), (.greet, [.youLeave]), (.complain, [.poked]), (.yes, [.youSpoke]), (.no, [.youSpoke]),
        ]
        for (purpose, facts) in moments {
            for face in Self.faces {
                var rng = SplitMix64(seed: 8)
                XCTAssertNotNil(RecordingSearch.find(Wish(purpose: purpose, length: .long, facts: facts, face: face), rng: &rng), "\(facts) \(face)")
            }
        }
    }
}
