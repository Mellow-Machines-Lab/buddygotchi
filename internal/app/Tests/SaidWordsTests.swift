import MellowHarness
import XCTest
@testable import BoopKit

/// What Boop understands of what you say (`steering/words.md`), by real
/// things people say. `examples/words/said.tsv` is what the table was
/// tuned on, with the one reply each gets. `held-out.tsv` was written
/// before the table and is never tuned on: only its score is pinned. A
/// miss there is a miss to live with, or to find again somewhere else.
final class SaidWordsTests: XCTestCase {
    let table = CharacterPack.active.saidWords

    func examples(_ file: String) throws -> [(said: String, replies: [String])] {
        let url = CharacterPackTests.repo.appendingPathComponent("internal/app/Tests/examples/words/\(file).tsv")
        return try String(contentsOf: url, encoding: .utf8).split(separator: "\n").map {
            let row = $0.split(separator: "\t")
            return (String(row[0]), row[1].split(separator: "|").map(String.init))
        }
    }

    func testItUnderstandsWhatPeopleSay() throws {
        let said = try examples("said")
        XCTAssertGreaterThan(said.count, 350)
        for (words, replies) in said { XCTAssertEqual([table.read(words).reply], replies, words) }
    }

    /// The held-out words: how many get a reply that fits. The rest are
    /// nearly all a shrug or an "mm-hm", which hurts nobody.
    func testItUnderstandsWordsItWasNeverTunedOn() throws {
        let held = try examples("held-out")
        let read = held.map { (said: $0.said, reply: table.read($0.said).reply, fits: $0.replies) }.map {
            (said: $0.said, reply: $0.reply == "mood" ? "no" : $0.reply, fits: $0.fits)
        }
        let missed = read.filter { !$0.fits.contains($0.reply) }
        XCTAssertLessThanOrEqual(missed.count, 12, "of \(held.count): \(missed.map(\.said))")
        XCTAssertLessThanOrEqual(missed.filter { !["huh", "listen", "dunno"].contains($0.reply) }.count, 1, "answered as something else")
    }

    /// Every row gives a reply Boop has, and every set it names is there.
    func testTheTableIsWhole() throws {
        let known = Set(MomentOutput.replies.map(\.name)).subtracting(["huh"]).union(["dunno", "listen", "mood"])
        XCTAssertEqual(table.replies, known)
        let file = CharacterPack.active.directory.appendingPathComponent("steering/words.md")
        let rows = TaggedLine.parse(try String(contentsOf: file, encoding: .utf8))
        XCTAssertLessThan(rows.count, 150, "a table to read, not a dictionary")
        let sets = Set(rows.filter { $0.tags.first == "set" }.compactMap(\.tags.last)).union(["filler", "thread"])
        for row in rows where row.tags.first != "set" {
            for word in row.text.split(whereSeparator: { " ?=".contains($0) }) where word.hasPrefix("<") && word.hasSuffix(">") {
                XCTAssertTrue(sets.contains(String(word.dropFirst().dropLast())), "\(word) in \(row.text)")
            }
        }
    }

    /// The general rules: whole words, a "not", parts, and who it's about.
    func testHowAPhraseIsFound() {
        let table = SaidWords(TaggedLine.parse("""
            - [set good] good nice
            - [set bad] bad
            - [set work] tests
            - [opposite] good bad
            - [filler] so really
            - [question] is what do
            - [not] not
            - [break] but
            - [spell] n't = not | 's = is
            - [said] thanks
            - [status] ?is ... <work> ... good
            - [comfort] ugh | <work> ... <bad>
            - [ouch] you are <bad>
            - [thanks] <good> job | =<good> | hug me
            """))
        func reply(_ s: String) -> String { table.read(s).reply }
        XCTAssertEqual(reply("ugh"), "comfort")
        XCTAssertEqual(reply("it works though"), "huh", "a word, not part of one")
        XCTAssertEqual(reply("goooood job!!"), "thanks", "long ones cut")
        XCTAssertEqual(reply("really nice"), "thanks", "fillers skipped")
        XCTAssertEqual(reply("nice weather out here"), "listen", "= is the whole part")
        XCTAssertEqual(reply("not bad"), "thanks", "a not turns a word")
        XCTAssertEqual(reply("the tests aren't good"), "comfort")
        XCTAssertEqual(reply("don't hug me"), "listen", "and undoes a phrase")
        XCTAssertEqual(reply("nice, but the tests are bad"), "comfort", "the first row wins, whatever its part")
        XCTAssertEqual(reply("is the tests job good?"), "status")
        XCTAssertEqual(reply("what is a good job"), "dunno", "a question is no thanks")
    }

    /// An open thread's name is the work's, and a question about it is about it.
    func testTheThreadsYouHaveOpenAreTheWork() {
        func reply(_ s: String, _ names: Set<String> = ["checkout"]) -> String { table.read(s, names: names).reply }
        for said in ["how's the checkout going", "is the checkout one done?", "what about checkout?", "why is checkout so big?"] {
            XCTAssertEqual(reply(said), "status", said)
        }
        XCTAssertNotEqual(reply("why is checkout so big?", []), "status", "not when it's no thread of yours")
        XCTAssertEqual(reply("i love the checkout song"), "listen", "said of it, not asked")
        let rig = CoreRig()
        rig.send(.turnStart, .claude, session: "s1", workspace: "checkout-flow", prompt: "fix it")
        let step = rig.pipeline.said("how is the checkout flow going", by: .device, at: rig.now)
        let facts = step.recorded.first.flatMap { rig.pipeline.harness.line($0.seq)?.facts } ?? [:]
        XCTAssertEqual(facts[RulesDecision.Words.namesFact]?.array?.compactMap(\.string), ["checkout", "flow"])
        XCTAssertNil(facts[RulesDecision.Words.waitsFact])
    }

    /// While an agent waits for you, a yes or a no is for the agent, which
    /// Boop never answers for, and "not now" puts it off.
    func testAYesWhileAnAgentWaitsIsntBoops() {
        let waits: [String: JSONValue] = [RulesDecision.Words.waitsFact: true]
        for said in ["yes", "ok", "sure", "go ahead", "no", "approve it", "allow it", "approved", "press the button for me", "nope, don't do that"] {
            let read = RulesDecision.Words.read(said, facts: waits)
            XCTAssertEqual(read.reply, "no", said)
            XCTAssertTrue(RulesDecision.Words.reading(said, facts: waits).tags.contains("agent"), said)
            XCTAssertFalse(read.putOff, said)
        }
        XCTAssertEqual(RulesDecision.Words.read("yes").reply, "yes", "with nothing waiting it's yours")
        for said in ["not now", "i'm busy", "stop knocking", "later", "in a minute", "ok i'm looking at it", "gimme five minutes", "stop bugging me"] {
            let read = RulesDecision.Words.read(said, facts: waits)
            XCTAssertTrue(read.putOff, said)
            XCTAssertEqual(read.reply, "yes", said)
            XCTAssertTrue(RulesDecision.Words.reading(said, facts: waits).tags.contains(MomentOutput.silentTag), said)
            XCTAssertFalse(RulesDecision.Words.read(said).putOff, said)
        }
        for said in ["what?", "yes?", "what do you want", "what's he want now", "ok what do i do", "what was i supposed to do again", "what's it about?",
                     "who's asking?", "what's the hold up"] {
            XCTAssertEqual(RulesDecision.Words.read(said, facts: waits).reply, "status", said)
            XCTAssertNotEqual(RulesDecision.Words.read(said).reply, "status", said)
        }
        // What comes after the "ok" is what you said; a yes with nothing else in it isn't Boop's.
        for (said, reply) in [("ok shh", "hush"), ("okay okay stop yelling", "hush"), ("sure, i love you", "thanks"), ("ok thanks", "thanks"), ("ok good boy", "thanks"),
                              ("ok i'm back", "hello"), ("ok you can talk now", "yes"), ("yeah yeah", "yes"), ("which one is asking", "status"), ("who's that", "status"),
                              ("yes, approve it", "no"), ("yes, do it", "no"), ("ok ship it", "no"), ("yes, ship it", "no"), ("sure, run it", "no"), ("yeah go ahead", "no"),
                              ("yes it's safe", "no"), ("yes that one", "no"), ("yeah it's ok", "no"), ("ok fine", "no"), ("yes thanks", "no")] {
            XCTAssertEqual(RulesDecision.Words.read(said, facts: waits).reply, reply, said)
        }
        XCTAssertEqual(RulesDecision.Words.read("ok i approved it", facts: waits).reply, "yes")
        XCTAssertFalse(RulesDecision.Words.read("ok i approved it", facts: waits).putOff, "answered, not put off")
        XCTAssertTrue(RulesDecision.Words.reading("which one now?", facts: waits).tags.contains("waiting"))
        XCTAssertTrue(RulesDecision.Words.reading("which one?").tags.contains("outcome"), "with nothing waiting, the one that just finished")
        XCTAssertEqual(RulesDecision.Words.read("which one is done?", facts: waits).reply, "status")
        XCTAssertFalse(RulesDecision.Words.reading("which one is done?", facts: waits).tags.contains("waiting"), "asked of another")
    }

    /// Only sad news and a low you make Boop sad; cross words about the
    /// work put it on your side; a plain statement moves nothing.
    func testWhatYourWordsDoToTheMood() {
        func cues(_ s: String) -> Set<MoodRules.Cue> { RulesDecision.Words.read(s).cues }
        for said in ["my grandma died", "i'm so sad today"] { XCTAssertEqual(cues(said), [.sadNews], said) }
        for said in ["ugh, this is so frustrating", "this bug is so annoying", "the tests failed again", "fuck", "i hate claude"] {
            XCTAssertEqual(cues(said), [.frustrated], said)
        }
        for said in ["i'm tired", "it works though, i think", "that was a tough one", "i moved the meeting to friday", "enough"] {
            XCTAssertTrue(cues(said).isDisjoint(with: [.sadNews, .rudeWords, .frustrated]), said)
        }
        XCTAssertEqual(cues("you're not useless"), cues("you're great"))
    }

    /// What the pack's signs say to it: none that reads wrong.
    func testTheSignFitsWhatYouSaid() throws {
        let lines = try Steering(directory: CharacterPack.active.directory.appendingPathComponent("steering")).replies
        func signs(_ words: String, mood: String = "calm", moment: [String] = ["working"]) -> Set<String> {
            let said = Event(at: 0, source: .mic, type: .said, specificType: "device", data: ["words": .string(words)])
            let react = MomentOutput(queue: { _, _ in }, blocked: { nil }, replies: lines, moment: { _ in moment }, moodID: { _ in mood })
            let reply = MomentOutput.played(RulesDecision.Words.read(words).reply ?? "huh", as: RulesDecision.Words.reading(words))
            return Set(react.replyCaptions(said, Transcript.log().view(now: 0)).filter { $0.replies.contains(reply) }.map(\.text))
        }
        for said in ["my grandma died", "i got fired today"] {
            XCTAssertTrue(signs(said).isDisjoint(with: ["u got this", "we'll fix it", "bed time?", "ugh. rude code"]), said)
        }
        XCTAssertEqual(signs("the tests failed again"), ["u got this", "we'll fix it"])
        XCTAssertEqual(signs("approve it"), ["ask them!", "that's ur job"])
        XCTAssertTrue(signs("are you a robot?", moment: ["waiting"]).isDisjoint(with: ["ask them!", "that's ur job", "make me"]))
        XCTAssertEqual(signs("how are you?"), ["good, u?", "all good! u?"])
        XCTAssertEqual(signs("who are you?"), ["i'm boop!"])
        XCTAssertFalse(signs("good morning").contains("good, u?"))
        XCTAssertTrue(signs("good morning").contains("good morning 2 u!"))
        XCTAssertFalse(signs("i gotta go").contains { $0.hasSuffix("2 u!") })
        XCTAssertTrue(signs("sorry boop").contains("it's ok <3"))
        XCTAssertTrue(signs("sorry boop").isDisjoint(with: signs("thank you").union(signs("good job"))), "a sorry isn't thanks")
        XCTAssertTrue(signs("thank you").isDisjoint(with: ["love u too", "we rock"]))
        XCTAssertTrue(signs("i love you").contains("love u too"))
        XCTAssertEqual(signs("we shipped it!", mood: "cross"), ["ok, nice", "good for you"])
        XCTAssertTrue(signs("the meeting got moved to friday").contains("mm-hm"))
        XCTAssertTrue(signs("tell me a joke").isDisjoint(with: ["lol", "hehe"]))
    }

    /// Every take that may answer `words`, in any of its faces.
    private func takes(_ words: String) -> Set<String> {
        let read = RulesDecision.Words.reading(words)
        let room = MomentOutput(queue: { _, _ in }, blocked: { nil }).room(reply: read.reply, tags: read.tags.sorted(), night: false)
        return Set(["sad", "affectionate", "calm", "determined", "annoyed", "curious", "happy"].flatMap { face in
            RecordingSearch.fitting(Wish(purpose: room.purpose ?? .comfort, length: .short, facts: room.facts, face: face), in: .active).map(\.take.text)
        })
    }

    /// A word to slow down is for a tired you, never a loss, and cross
    /// work gets a grumble, never a lullaby.
    func testComfortFitsWhatIsWrong() {
        let pacing: Set = ["Slowly", "Slow and steady", "Little steps", "Steady now", "No rush"]
        for words in ["my dog died", "i feel so lonely", "i lost my wallet"] {
            XCTAssertTrue(takes(words).isDisjoint(with: pacing), words)
            XCTAssertTrue(takes(words).contains("I'm here"), words)
        }
        for words in ["i'm exhausted", "i'm so stressed"] { XCTAssertFalse(takes(words).isDisjoint(with: pacing), words) }
        for words in ["the build is broken again", "claude gave up on me"] {
            XCTAssertTrue(takes(words).isDisjoint(with: pacing.union(["Hush hush...", "Softly", "Hug", "Tiny hug"])), words)
            XCTAssertTrue(takes(words).isSuperset(of: ["Ugh...", "I'm here"]), words)
        }
    }

    /// "Maybe" answers a yes or no question alone, and a welcome a hello.
    func testATakeAnswersWhatWasAsked() {
        XCTAssertFalse(takes("what time is it?").contains("Perhaps?"))
        XCTAssertTrue(takes("will it rain tomorrow?").isSuperset(of: ["Perhaps?", "No idea"]))
        XCTAssertFalse(takes("how's your day going?").contains("Welcome!"))
        XCTAssertTrue(takes("hi there!").contains("Welcome!"))
    }

    /// A goodbye never says Boop has it while an agent waits for you.
    func testAGoodbyeWhileAnAgentWaits() throws {
        let lines = try Steering(directory: CharacterPack.active.directory.appendingPathComponent("steering")).replies
        XCTAssertEqual(RulesDecision.Words.read("ok, see you tomorrow", facts: [RulesDecision.Words.waitsFact: true]).reply, "bye", "no yes to the agent")
        for moment in [["waiting"], ["waiting", "working"]] {
            XCTAssertEqual(Signs.replies(lines, "bye", calendar: moment), ["psst, one waits"], "\(moment)")
        }
    }

    /// Asked what it is, Boop has an answer of its own on the sign, and
    /// giggles: never "good one", as if you'd told a joke.
    func testItsOwnAnswersAboutItself() throws {
        let rows = TaggedLine.parse(try String(contentsOf: CharacterPack.active.directory.appendingPathComponent("steering/words.md"), encoding: .utf8))
        let lines = try Steering(directory: CharacterPack.active.directory.appendingPathComponent("steering")).replies
        for row in rows where row.tags.contains("about") {
            XCTAssertTrue(lines.contains { $0.tags == row.tags }, "no sign for \(row.tags)")
        }
        let react = MomentOutput(queue: { _, _ in }, blocked: { nil })
        XCTAssertFalse(react.room(reply: "hehe", tags: ["about", "food"], night: false).facts.contains(.joked))
    }

    /// "I'm on a call" is answered by the sign alone, "shh" with a whisper.
    func testAHushForACallIsSilent() throws {
        var sent: [Moment] = []
        let react = MomentOutput(queue: { m, _ in sent.append(m) }, blocked: { nil }, replies: TaggedLine.parse("- [hush] ok, shh"))
        func run(_ words: String) -> Moment? {
            let said = Event(at: 0, source: .mic, type: .said, specificType: "device", data: ["words": .string(words)])
            _ = react.run(["react.face": .sure("calm"), "react.reply": .sure("hush")], now: said, log: Transcript.log().view(now: 0))
            return sent.last
        }
        XCTAssertEqual(run("i'm on a call")?.say?.takes.count ?? 0, 0)
        XCTAssertEqual(sent.last?.sign, "ok, shh")
        XCTAssertGreaterThan(run("shh")?.say?.takes.count ?? 0, 0)
    }
}
