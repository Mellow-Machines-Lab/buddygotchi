import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

/// What a buddy holds up on a sign about your prompt (`Signs`): the
/// pack's captions that fit its reading, your words first.
final class SignTests: XCTestCase {
    let lines = TaggedLine.parse("""
        <!-- a comment -->
        - [frustrated] {words} :(
        - [shouting] {WORDS}!!
        - [polite] {words} <3
        - [named] me?!
        - [fix] bug hunt
        - [deploy friday] on a FRIDAY?
        - [cleanup] bye bye code
        - {words}
        - plain caption
        """)

    /// Pins `Signs.maxOffered` and `maxLength`: your words in a tagged
    /// line first, then your words as they are, then the tagged captions,
    /// then the rest; a caption too long for a sign is left out.
    func testYourWordsComeFirst() {
        let reading = PromptReading(length: .sentence, kind: .fix, tone: .frustrated, phrases: ["still broken", "a much longer phrase"])
        XCTAssertEqual(Signs.offered(lines, reading: reading, calendar: []),
                       ["still broken :(", "still broken", "bug hunt", "plain caption"], "a phrase of 20 characters is too long")
        XCTAssertEqual(Signs.maxOffered, 6)
        XCTAssertEqual(Signs.maxLength, 18)
        let shouted = PromptReading(length: .words, tone: .shouting, phrases: ["still broken"])
        XCTAssertEqual(Signs.offered(lines, reading: shouted, calendar: []).first, "STILL BROKEN!!", "{WORDS} in capitals")
    }

    /// Pins `Signs.maxYourWords`: at most three of the six are your words,
    /// so a named or frustrated prompt with two or three phrases still
    /// gets its tagged captions, as the pack's sign-lines/everyday.md fills them.
    func testYourWordsLeaveRoomForTaggedCaptions() {
        let pack = TaggedLine.parse("""
            - [frustrated] {words} :(
            - [frustrated] {words}?!
            - [frustrated] {words}. again.
            - [named] me?!
            - [named] you rang?
            - [fix frustrated] bug, again
            - [fix] bug hunt
            - {words}
            """)
        XCTAssertEqual(Signs.maxYourWords, 3)
        let two = PromptReading(length: .sentence, named: ["Boop"], kind: .fix, tone: .frustrated, phrases: ["still broken", "why"])
        XCTAssertEqual(Signs.offered(pack, reading: two, name: "Boop", calendar: []),
                       ["still broken :(", "why :(", "still broken?!", "me?!", "you rang?", "bug, again"])
        var three = two
        three.phrases = ["still broken", "why", "again"]
        XCTAssertEqual(Signs.offered(pack, reading: three, name: "Boop", calendar: []),
                       ["still broken :(", "why :(", "again :(", "me?!", "you rang?", "bug, again"])
        three.named = []
        XCTAssertEqual(Signs.offered(pack, reading: three, name: "Boop", calendar: []),
                       ["still broken :(", "why :(", "again :(", "bug, again", "bug hunt"], "three of your words at most, whatever's left")
    }

    /// A caption fits only a reading with every one of its tags: your
    /// name said, the kind, and the calendar's (a deploy on a Friday).
    func testTagsNeedTheReadingAndTheCalendar() {
        let named = PromptReading(length: .words, named: ["Pip"], kind: .feature)
        XCTAssertEqual(Signs.offered(lines, reading: named, name: "Pip", calendar: []), ["me?!", "plain caption"])
        XCTAssertEqual(Signs.offered(lines, reading: named, name: "Bo", calendar: []), ["plain caption"], "only its own name")
        let deploy = PromptReading(length: .words, kind: .deploy)
        XCTAssertEqual(Signs.offered(lines, reading: deploy, calendar: ["friday", "day"]), ["on a FRIDAY?", "plain caption"])
        XCTAssertEqual(Signs.offered(lines, reading: deploy, calendar: ["day"]), ["plain caption"])
        XCTAssertEqual(Signs.offered([], reading: deploy, calendar: []), [], "a pack with no sign-lines/everyday.md holds up none")
    }

    /// On a special day's hello the pack's `[special]` lines say what Boop
    /// may hold up, by its mood: Boop's own let the day go by in a low one,
    /// and a pack with other lines does otherwise, with no code of its own.
    func testTheLinesSayHowASpecialDayIsGreeted() throws {
        let poke = Event(at: 0, source: .device, type: .poke, specificType: "input"), log = Transcript.log().view(now: 0)
        func held(_ mood: String, _ signs: [TaggedLine]) -> String? {
            var sent: Moment?
            let facts: [String: JSONValue] = [TranscriptView.firstTodayFact: true, TranscriptView.daySignFact: "happy holidays!"]
            let react = MomentOutput(queue: { m, _ in sent = m }, blocked: { nil }, speaks: { false }, signs: signs,
                                     line: { _ in Line("", facts: facts) }, moodID: { _ in mood })
            var answers: Answers = [MomentOutput.emotionKey: Answer(choice: "curious")]
            // The rules take any line offered: "none" is there for a model.
            if let q = react.questions(now: poke, log: log).first(where: { $0.key == Signs.questionKey }) {
                XCTAssertEqual(q.options.first?.name, "none")
                answers[Signs.questionKey] = Answer(choice: q.options[1].name)
            }
            _ = react.run(answers, now: poke, log: log)
            XCTAssertEqual(sent?.greeting, true, "\(mood): still the day's hello")
            return sent?.sign
        }
        let own = try Steering(directory: CharacterPackTests.repo.appendingPathComponent("characters/boop/steering")).signs
        for mood in ["calm", "happy", "proud", "focused"] { XCTAssertEqual(held(mood, own), "happy holidays!", mood) }
        for mood in ["sad", "cross", "lonely"] {
            XCTAssertNil(held(mood, own), mood)
            XCTAssertEqual(held(mood, TaggedLine.parse("- [special] {day}")), "happy holidays!", "no low line: the plain one")
            XCTAssertEqual(held(mood, TaggedLine.parse("- [special] {day}\n- [special low] oh. today.")), "oh. today.")
        }
        XCTAssertNil(held("calm", []), "a pack with no line for it")
    }

    /// Only a prompt's reading gets the sign question, and the sign the brain
    /// picks rides on the reaction (`do`'s `sign`) and in HISTORY's line;
    /// a caption it wasn't offered is dropped.
    func testReactAsksForASignOnlyForAPrompt() throws {
        var queued: [Moment] = []
        let react = MomentOutput(queue: { r, _ in queued.append(r) }, blocked: { nil }, speaks: { false }, signs: lines)
        let log = Transcript.log().view(now: 0)
        let reading = Event(at: 0, source: .claude, type: .prompt, specificType: "reading", session: "s1",
                            data: PromptReading(length: .sentence, kind: .cleanup).facts)
        let poke = Event(at: 0, source: .device, type: .poke, specificType: "input")
        XCTAssertNil(react.questions(now: poke, log: log).first { $0.key == Signs.questionKey })
        let sign = try XCTUnwrap(react.questions(now: reading, log: log).first { $0.key == Signs.questionKey })
        XCTAssertEqual(sign.options.map { $0.name }, ["none", "bye bye code", "plain caption"])
        func answer(_ choices: [String: String]) -> OutputResult? {
            react.run(choices.mapValues { Answer(choice: $0, probabilities: [$0: 1]) }, now: reading, log: log)
        }
        let did = try XCTUnwrap(answer(["react.face": "happy", Signs.questionKey: "bye bye code"])).message
        XCTAssertTrue(did.contains(#"holding up a sign: "bye bye code""#), did)
        XCTAssertEqual(queued.last?.sign, "bye bye code")
        XCTAssertEqual(queued.last?.args.json, #"{"sign":"bye bye code","say":{},"mood":"happy","loops":1}"#)
        _ = answer(["react.face": "happy", Signs.questionKey: "something else"])
        XCTAssertNil(queued.last?.sign, "only an offered caption")
    }

    /// Every caption in Boop's sign-lines/everyday.md fits a sign once filled in
    /// with a short phrase, in the board's fonts (printable ASCII), and
    /// its tags are ones a reading or the calendar can have: the calendar
    /// signs hear is `Core.calendar`, never the board's or the tiers' tags,
    /// an invite's touch and a remark's id.
    func testThePacksSignsFit() throws {
        let pack = "boop"
        var tags: [String] = PromptReading.Kind.allCases.map(\.rawValue)
        tags += PromptReading.Tone.allCases.map(\.rawValue)
        tags += PromptReading.Length.allCases.map(\.rawValue) + ["named", "idle", "quiet", "busy", "world", "notice", "special"] + MomentOutput.momentTags
        tags += Notices.Kind.allCases.map(\.rawValue) + World.GestureKind.allCases.map(\.rawValue)
        tags += ["invite", "asked", Signs.missedTag] + Skit.Invite.Touch.allCases.map(\.rawValue) + ["remark"]
        tags += Remarks.all + Days.calendarTags
        let known = Set(tags)
        let file = CharacterPackTests.repo.appendingPathComponent("characters/\(pack)/steering/sign-lines/everyday.md")
        let signs = TaggedLine.parse(try String(contentsOf: file, encoding: .utf8))
        XCTAssertGreaterThan(signs.count, 10, pack)
        // Boop's asides (`[aside …]`) and noticings (`[noticing …]`) are held
        // low, up to 40: `AsidesTests` and `NoticingsTests` check them. So is
        // the `[lost]` line, which `Signs.lost` gives only if it fits.
        XCTAssertNotNil(Signs.lost(signs), "your words with no answer are told so")
        XCTAssertNil(Signs.lost([TaggedLine(tags: ["lost"], text: String(repeating: "x", count: LiveLines.asked + 1))]))
        for line in signs where !["aside", "lost", NoticingRules.fact].contains(line.tags.first) {
            let filled = line.text.replacingOccurrences(of: "{words}", with: "ok").replacingOccurrences(of: "{WORDS}", with: "OK")
                .replacingOccurrences(of: "{day}", with: "happy valentine's").replacingOccurrences(of: "{agent}", with: "claude").replacingOccurrences(of: "{n}", with: "10")
            XCTAssertLessThanOrEqual(filled.count, Signs.maxLength, "\(pack): \(line.text)")
            XCTAssertTrue(filled.unicodeScalars.allSatisfy { (32...126).contains($0.value) }, "\(pack): \(line.text)")
            XCTAssertTrue(Set(line.tags).isSubset(of: known), "\(pack): \(line.tags)")
        }
    }

    /// Pins `Signs.maxPhrase`: every line of Boop's `sign-lines/replies.md` fits a
    /// sign in the board's fonts once filled with the longest phrase of
    /// what you said, its first tag a reply (not `status`, which holds up
    /// the agents' facts; `dunno` and `listen` too, which a huh plays as), any
    /// more the calendar's, the moment's or a tag of `words.md`'s.
    func testThePacksRepliesFit() throws {
        let replies = Set(MomentOutput.replies.map(\.name)).subtracting(["status"]).union(["dunno", "listen"])
        let file = CharacterPackTests.repo.appendingPathComponent("characters/boop/steering/sign-lines/replies.md")
        let lines = TaggedLine.parse(try String(contentsOf: file, encoding: .utf8))
        XCTAssertEqual(Set(lines.compactMap(\.tags.first)), replies, "a line or more for every reply")
        XCTAssertEqual(Signs.maxPhrase, 12)
        let known = CharacterPack.active.saidWords.tags.union(Days.calendarTags + MomentOutput.momentTags)
        let longest = String(repeating: "x", count: Signs.maxPhrase)
        for line in lines {
            let filled = line.text.replacingOccurrences(of: "{words}", with: longest).replacingOccurrences(of: "{turns}", with: "123")
            XCTAssertLessThanOrEqual(filled.count, Signs.maxLength, line.text)
            XCTAssertNotNil(Signs.drawn(filled), line.text)
            XCTAssertFalse(filled.contains("{"), "only {words} and {turns}: \(line.text)")
            XCTAssertTrue(Set(line.tags.dropFirst()).isSubset(of: known), "\(line.tags)")
        }
    }

    /// A demo's prompt carries its reading, which plays the same on any
    /// Mac, and its brain may hold up any sign that fits a sign.
    func testADemoCarriesAReadingAndASign() throws {
        let prompt = try DemoScript(#"{"agent": "prompt", "text": "still broken", "reading": {"kind": "fix", "phrases": ["still broken"]}}"#)
        guard case .agent(let a) = prompt.steps[0].what else {
            XCTFail("not an agent step")
            return
        }
        XCTAssertEqual(a.reading, .init(kind: .fix, phrases: ["still broken"]))
        try XCTAssertThrowsError(try DemoScript(#"{"agent": "reply", "text": "ok", "reading": {"kind": "fix"}}"#))
        try XCTAssertEqual(try DemoScript(#"{"brain": {"react.face": "happy", "react.sign": "still broken :("}}"#).problems(), [])
        try XCTAssertEqual(try DemoScript(#"{"brain": {"react.sign": "a sign that is far too long"}}"#).problems().count, 1)
    }
}
