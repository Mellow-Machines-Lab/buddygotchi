import AgentHooks
import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

/// What Boop replies to what you said on push-to-talk: the reply the brain
/// picks, and what's looked up from it, the board's clip, the takes and the
/// sign, the agents' facts for a question about them (`StatusReply`).
final class ReplyTests: XCTestCase {
    static let log = Transcript.log().view(now: 0)
    func a(_ choice: String, _ p: Double = 0.9) -> Answer { Answer(choice: choice, probabilities: [choice: p]) }
    let said = Event(at: 0, source: .mic, type: .said, specificType: "device", data: ["words": "is claude done yet?"])
    let poke = Event(at: 0, source: .device, type: .poke, specificType: "input")
    let lines = TaggedLine.parse("""
        - [hello] hi hi!
        - [hello] oh, hi!
        - [bye] bye bye
        - [bye night] nite nite
        - [yes] yep!
        - [night bye] not first
        """)

    /// The eleven replies, in the order the question offers them; what
    /// you said is asked the same face as anything, but never none, and
    /// its reply after it.
    func testWhatYouSaidIsAskedForAReply() {
        XCTAssertEqual(MomentOutput.replies.map(\.name),
                       ["yes", "no", "huh", "hello", "bye", "thanks", "ouch", "comfort", "hehe", "status", "hush"])
        let react = MomentOutput(queue: { _, _ in }, blocked: { nil })
        XCTAssertEqual(react.questions(now: said, log: Self.log).map(\.key),
                       [MomentOutput.emotionKey, MomentOutput.replyKey])
        XCTAssertEqual(react.questions(now: said, log: Self.log)[1].options.map(\.name), MomentOutput.replies.map(\.name), "no none: talk gets a reply")
        XCTAssertEqual(react.questions(now: said, log: Self.log)[0].options.map(\.name), CharacterPack.active.moods.map(\.id), "and a face, never none")
        XCTAssertEqual(react.questions(now: poke, log: Self.log).map(\.key), askedKeys.filter { $0 != MoodOutput.outputName })
        for reply in MomentOutput.replies where ["yes", "no"].contains(reply.name) {
            XCTAssertTrue(reply.notFor?.contains("status") == true, "yes and no are never about the agents")
        }
        let yes = try! XCTUnwrap(MomentOutput.replies.first { $0.name == "yes" })
        XCTAssertTrue(yes.notFor?.contains("which is no") == true, "and yes is never a promise to do something")
    }

    /// A pass forced from outside (a demo's) is about what you said when
    /// that's the latest thing, push-to-talk's listening after it aside.
    func testAForcedPassAfterWhatYouSaidAsksForAReply() {
        let log = Transcript.log()
        log.append(said, now: 1)
        log.append(Event(at: 1, source: .boop, type: .listen, phase: .end, specificType: "device"), now: 1)
        let react = MomentOutput(queue: { _, _ in }, blocked: { nil })
        let move = { (now: Int64) in react.questions(now: nil, log: log.view(now: now)).first { $0.key == MomentOutput.replyKey } }
        XCTAssertTrue(move(1)?.options.contains { $0.name == "status" } == true)
        log.append(poke, now: 2)
        XCTAssertFalse(move(2)?.options.contains { $0.name == "status" } == true)
    }

    /// Pins `replyFloor`: a missing pick, one below the floor or
    /// one that isn't a reply is `huh`, never silence or a guess; and a
    /// `huh` plays as a shrug at a question (`dunno`) and as an "mm-hm" at
    /// something you told it (`listen`).
    func testAnUnsureReplyIsHuh() {
        XCTAssertEqual(MomentOutput.reply(["react.reply": a("thanks")]), "thanks")
        XCTAssertEqual(MomentOutput.reply(["react.reply": a("thanks", 0.3)]), "huh", "below the floor of 0.35")
        XCTAssertEqual(MomentOutput.reply(["react.reply": a("success")]), "huh")
        XCTAssertEqual(MomentOutput.reply([:]), "huh")
        func played(_ reply: String, _ words: String) -> String { MomentOutput.played(reply, as: RulesDecision.Words.reading(words)) }
        XCTAssertEqual(played("huh", "will it rain tomorrow?"), "dunno")
        XCTAssertEqual(played("huh", "what's the capital of France"), "dunno", "a question word")
        XCTAssertEqual(played("huh", "glorp fizzle banana sprocket"), "huh")
        XCTAssertEqual(played("huh", "the meeting got moved to Friday"), "listen", "something it was told")
        XCTAssertEqual(played("huh", "good job"), "huh", "the brain's own huh")
        XCTAssertEqual(played("thanks", "do you love me?"), "thanks", "only huh shrugs")
    }

    /// A reply rides on the reaction as `reply`, which the board plays its
    /// pack's clip for, holds up its line, says its own words in the
    /// face's mood, and says so in HISTORY's line; a status reply holds up
    /// the agents' facts.
    func testAReplyPlaysItsClipSignAndTakes() throws {
        var queued: [Moment] = []
        let react = MomentOutput(queue: { r, _ in queued.append(r) }, blocked: { nil }, replies: lines,
                                status: { e in
                                    StatusReply.Answer(sign: "facts for \(e["words"]?.string ?? "")".prefix(18).description, show: .drawer)
                                })
        func run(_ answers: [String: String], _ now: Event) -> String? {
            react.run(answers.mapValues { a($0) }, now: now, log: Self.log)?.message
        }
        let hello = try XCTUnwrap(run(["react.face": "happy", "react.reply": "hello"], said))
        XCTAssertTrue(hello.hasPrefix("\(creature) had a happy moment (medium), replying hello, holding up a sign: "), hello)
        XCTAssertEqual(queued.last?.reply, "hello")
        XCTAssertEqual(queued.last?.loops, 2)
        XCTAssertNil(queued.last?.anim, "it plays over the face")
        XCTAssertTrue(["hi hi!", "oh, hi!"].contains(queued.last?.sign ?? ""), "its line")
        XCTAssertTrue(queued.last?.args.json.contains(#""reply":"hello""#) == true)
        if !Recording.all.isEmpty {
            let takes = try XCTUnwrap(queued.last?.say?.takes)
            XCTAssertEqual(Set(takes.map(\.meaning)), ["hello"], "its own words")
            XCTAssertTrue(takes.allSatisfy { $0.moods.contains("happy") })
        }
        _ = run(["react.face": "focused", "react.reply": "status"], said)
        XCTAssertEqual(queued.last?.sign, "facts for is claud", "the status closure's, about what you said")
        XCTAssertEqual(queued.last?.show, .drawer, "and where the board shows the rest")
        XCTAssertTrue(queued.last?.args.json.contains(#""show":"drawer""#) == true)
        XCTAssertTrue(queued.last?.say?.takes.allSatisfy { $0.part == .reply && $0.meaning == "status" } ?? false, "its own words, if any")
        _ = run(["react.face": "curious", "react.reply": "huh"], said)
        XCTAssertNil(queued.last?.sign, "a reply with no line holds up nothing")
        XCTAssertEqual(queued.last?.reply, "dunno", "a huh to a question shrugs")
        XCTAssertNil(queued.last?.show, "only status shows the drawer")
        _ = run(["react.face": "happy", "react.reply": "yes"], poke)
        XCTAssertNil(queued.last?.reply, "only what you said gets a reply")
    }

    /// Pins a reply's sign by the moment: a comfort while an agent works,
    /// and a no while something waits on you, each its own line when the
    /// pack has one.
    func testAReplysSignKnowsTheMoment() throws {
        var queued: [Moment] = []
        var moment: [String] = []
        let lines = TaggedLine.parse("""
            - [comfort] there there
            - [comfort working] u got this
            - [no] nope
            - [no waiting] that's ur job
            """)
        let react = MomentOutput(queue: { r, _ in queued.append(r) }, blocked: { nil }, replies: lines, moment: { _ in moment })
        func reply(_ move: String, at: Int64 = 0) -> String? {
            let e = Event(at: at, source: .mic, type: .said, specificType: "device", data: ["words": "hey"])
            _ = react.run(["react.face": a("happy"), "react.reply": a(move)], now: e, log: Self.log)
            return queued.last?.sign
        }
        XCTAssertEqual(reply("comfort"), "there there")
        moment = ["working"]
        XCTAssertEqual(reply("comfort"), "u got this")
        moment = ["waiting", "working"]
        XCTAssertEqual(reply("no"), "that's ur job")
        moment = []
        XCTAssertEqual(reply("no"), "nope")
    }

    /// Pins `Signs.reply`: only lines whose first tag is the reply, the
    /// most of the moment's tags that fit first, the calendar's among the
    /// plain ones, never the last one shown while another fits.
    func testAReplysSign() {
        var rng = SplitMix64(seed: 3)
        XCTAssertEqual(Signs.replies(lines, "bye", calendar: ["night"]), ["bye bye", "nite nite"], "the night's joins the plain one")
        let moments = TaggedLine.parse("""
            - [comfort] there there
            - [comfort night] bed time?
            - [no] nope
            - [no working] after this
            """)
        XCTAssertEqual(Signs.replies(moments, "comfort", calendar: ["night", "working"]), ["there there", "bed time?"],
                       "not bed time alone all night, at work too")
        XCTAssertEqual(Signs.replies(moments, "no", calendar: ["night", "working"]), ["after this"], "the moment's beats the plain one")
        XCTAssertEqual(Signs.reply(lines, "bye", calendar: ["day"], rng: &rng), "bye bye")
        XCTAssertNil(Signs.reply(lines, "ouch", calendar: [], rng: &rng))
        for _ in 0..<10 {
            let first = Signs.reply(lines, "hello", calendar: [], rng: &rng)
            XCTAssertNotEqual(Signs.reply(lines, "hello", calendar: [], avoiding: first, rng: &rng), first)
        }
        XCTAssertEqual(Signs.reply(lines, "yes", calendar: [], avoiding: "yep!", rng: &rng), "yep!", "the only one, again")
        for _ in 0..<10 {
            XCTAssertNotEqual(Signs.reply(lines, "bye", calendar: ["night"], rng: &rng), "not first", "its reply comes first")
        }
    }

    /// What Boop says isn't said again while another word fits: a happy
    /// face's thanks go round before any comes back. On Quiet, so no sound
    /// before a word ("Aww...") keeps a word of the same text back.
    func testItDoesntRepeatItselfSoon() throws {
        guard !Recording.all.isEmpty else { return }
        var queued: [Moment] = []
        let react = MomentOutput(queue: { r, _ in queued.append(r) }, blocked: { nil }, talk: { .quiet })
        var said: [String] = []
        for _ in 0..<12 {
            _ = react.run(["react.face": a("happy"), "react.reply": a("thanks")], now: self.said, log: Self.log)
            said.append(try XCTUnwrap(queued.last?.say?.takes.last?.text))
        }
        for i in 4..<said.count { XCTAssertFalse(said[(i - 4)..<i].contains(said[i]), "\(said)") }
    }

    /// Pins the fix for "Measure" every first failed test: a launch doesn't
    /// replay the last one's order. Each writer has its own seed, and the same
    /// order comes only from the same seed, which only evals and tests give.
    func testALaunchDoesntReplayTheLastOnesWords() throws {
        guard !Recording.all.isEmpty else { return }
        func words(seed: UInt64) -> [String] {
            var queued: [Moment] = []
            let react = MomentOutput(queue: { r, _ in queued.append(r) }, blocked: { nil }, seed: seed)
            for _ in 0..<8 {
                _ = react.run(["react.face": a("happy"), "react.reply": a("thanks")], now: said, log: Self.log)
            }
            return queued.compactMap { $0.say?.takes.last?.text }
        }
        XCTAssertEqual(words(seed: 7), words(seed: 7))
        XCTAssertNotEqual(words(seed: 7), words(seed: 8))
        let writers = (0..<8).map { _ in Runtime.BuddySetup.launchSeed() }
        XCTAssertGreaterThan(Set(writers).count, 1, "a launch's seed is its own")
    }

    /// What it said and held up before a launch is read back from the log.
    func testALaunchRemembersWhatItSaid() throws {
        guard let take = Recording.all.first(where: { $0.part == .reply && $0.meaning == "thanks" && $0.moods.contains("happy") && $0.kind == .word }) else { return }
        let log = Transcript.log()
        _ = log.append(Event.did("Boop had a happy moment.", for: nil, action: MomentOutput.outputName, by: "brain",
                                 facts: ["takes": .array([.string(take.id)]), "sign": "had a dream"], at: 10), now: 10)
        var queued: [Moment] = []
        let react = MomentOutput(queue: { r, _ in queued.append(r) }, blocked: { nil })
        _ = react.run(["react.face": a("happy"), "react.reply": a("thanks")], now: said, log: log.view(now: 20))
        XCTAssertEqual(react.lastSign, "had a dream")
        XCTAssertEqual(react.lately.words.last, take.text)
        XCTAssertNotEqual(queued.last?.say?.takes.last?.text, take.text)
        XCTAssertEqual(MomentOutput.unrepeated(["a", "b"], last: "a"), ["b"], "not the last sign while another fits")
        XCTAssertEqual(MomentOutput.unrepeated(["a"], last: "a"), ["a"])
    }

    /// A reply to what you said plays while something needs you (the
    /// board shows its face and sign over the needs-you screen): "tell
    /// claude yes" gets its "that's ur job". Nothing else does, and the mic
    /// still on blocks a reply too.
    func testAReplyShowsOverNeedsYou() {
        var queued: [Moment] = []
        var mic: String?
        let react = MomentOutput(queue: { r, _ in queued.append(r) }, blocked: { "something needs you" }, replyBlocked: { mic })
        let answers = ["react.face": a("annoyed"), "react.reply": a("no")]
        _ = react.run(answers, now: poke, log: Self.log)
        XCTAssertEqual(queued.count, 0, "not a poke's")
        _ = react.run(answers, now: said, log: Self.log)
        XCTAssertEqual(queued.last?.reply, "no", "the reply plays")
        mic = "the mic is on"
        _ = react.run(answers, now: said, log: Self.log)
        XCTAssertEqual(queued.count, 1, "not while the mic is on")
        // A status reply holds up its count, but asks for no drawer: the
        // board opens none over the needs-you screen.
        let status = MomentOutput(queue: { r, _ in queued.append(r) }, blocked: { "something needs you" }, replyBlocked: { nil },
                                 status: { _ in .init(sign: "2 need you", show: .drawer) })
        _ = status.run(["react.face": a("focused"), "react.reply": a("status")], now: said, log: Self.log)
        XCTAssertEqual(queued.last?.sign, "2 need you")
        XCTAssertNil(queued.last?.show)
    }

    /// Talked to, Boop says the reply's own words, with nothing asked of
    /// the brain; with none of them in the face, nothing: never a feeling it
    /// borrows, nor a topic. On Quiet too, as your words are a medium moment.
    func testTalkedToItSaysTheRepliesOwnWords() throws {
        guard !Recording.all.isEmpty else { return }
        var queued: [Moment] = []
        var talk = Talk.normal
        let speaking = MomentOutput(queue: { r, _ in queued.append(r) }, blocked: { nil }, talk: { talk })
        // What it says, as each take's part and meaning: a sound before a
        // word is of the same, so each says one thing.
        func meanings(_ move: String, face: String = "happy") -> [String] {
            _ = speaking.run(["react.face": a(face), "react.reply": a(move)], now: said, log: Self.log)
            return Set(queued.last?.say?.takes.map { "\($0.part) \($0.meaning)" } ?? []).sorted()
        }
        XCTAssertEqual(meanings("hello"), ["reply hello"], "the reply's own words")
        XCTAssertEqual(meanings("thanks"), ["reply thanks"])
        for (reply, face) in [("no", "happy"), ("comfort", "grumpy")] {
            let has = Recording.all.contains { $0.part == .reply && $0.meaning == reply && $0.moods.contains(face) }
            XCTAssertEqual(meanings(reply, face: face), has ? ["reply \(reply)"] : [], "\(reply) in \(face): its own or nothing")
        }
        talk = .quiet
        XCTAssertEqual(meanings("thanks"), ["reply thanks"])
    }

    /// A reply says its own words wherever it has some in the face, as big
    /// as the moment: "roll over" gets a no ("Tsk", "Not quite"), never an
    /// upset word ("Failed", "Broken").
    func testAReplySaysItsOwnWords() throws {
        guard !Recording.all.isEmpty else { return }
        var queued: [Moment] = []
        let react = MomentOutput(queue: { r, _ in queued.append(r) }, blocked: { nil })
        let rollOver = Event(at: 0, source: .mic, type: .said, specificType: "device", data: ["words": "roll over"])
        for reply in MomentOutput.replies.map(\.name) where reply != "huh" {
            for face in CharacterPack.active.moods.map(\.id) where Recording.all.contains(where: { $0.part == .reply && $0.meaning == reply && $0.moods.contains(face) }) {
                _ = react.run(["react.face": a(face), "react.reply": a(reply)], now: rollOver, log: Self.log)
                let takes = try XCTUnwrap(queued.last?.say?.takes)
                XCTAssertFalse(takes.isEmpty, "\(reply) in \(face) says something")
                XCTAssertTrue(takes.allSatisfy { $0.part == .reply && $0.meaning == reply && $0.moods.contains(face) },
                              "\(reply) in \(face): \(takes.map(\.id))")
            }
        }
        // The owner's example.
        for _ in 0..<60 {
            _ = react.run(["react.face": a("annoyed"), "react.reply": a("no")], now: rollOver, log: Self.log)
            XCTAssertTrue(Set(queued.last?.say?.takes.map(\.text) ?? []).isDisjoint(with: ["Failed", "Broken", "Trouble"]))
        }
        // Every reply has words of its own.
        let has = Set(Recording.all.filter { $0.part == .reply }.map(\.meaning))
        XCTAssertEqual(Set(MomentOutput.replies.map(\.name) + ["dunno"]).subtracting(has), [])
    }

    /// Pins how a reply's sign answers what you said: every reply's
    /// captions are offered (`react.sign`), with your words played back,
    /// and of those for the reply it makes, a caption two replies share
    /// counting for both, the brain's likeliest is held up; with none of them liked, one of its lines at random, never your
    /// words.
    func testAReplysSignAnswersWhatYouSaid() throws {
        XCTAssertEqual(Signs.phrases(of: "Hello!", name: "Boop"), ["hello"])
        XCTAssertEqual(Signs.phrases(of: "thanks, Boop", name: "Boop"), ["thanks"])
        XCTAssertEqual(Signs.phrases(of: "good night boop", name: "Boop"), ["good night"])
        XCTAssertEqual(Signs.phrases(of: "Hey how are you today", name: "Boop"), [], "too long to play back")
        XCTAssertEqual(Signs.phrases(of: "why? why!", name: "Boop"), ["why why", "why"], "the whole, then its parts, each once")

        let lines = TaggedLine.parse("""
            - [hello greet] hi hi!
            - [hello greet] good, u?
            - [hello greet] {words} 2 u!
            - [hello asked] good, u?
            - [dunno] no idea!
            - [dunno] {words}? idk
            - [huh] huh?
            - [yes] yep!
            - [bye] {words} 2 u!
            - [bye] good, u?
            """)
        var queued: [Moment] = []
        let react = MomentOutput(queue: { r, _ in queued.append(r) }, blocked: { nil }, replies: lines)
        let hello = Event(at: 0, source: .mic, type: .said, specificType: "device", data: ["words": "Hello!"])
        let sign = try XCTUnwrap(react.questions(now: hello, log: Self.log).first { $0.key == Signs.questionKey })
        XCTAssertEqual(sign.options.map(\.name), ["facts", "yep!", "huh?", "no idea!", "hello? idk", "hi hi!", "good, u?", "hello 2 u!"])
        XCTAssertEqual(sign.options[6].what, "With a hello or bye reply.", "one caption, both its replies")
        XCTAssertEqual(sign.options.last?.what, "With a hello reply.", "a hello played back is no bye")
        XCTAssertEqual(sign.options[3].what, "With a dunno reply (dunno, a huh to a question).")
        XCTAssertNil(react.questions(now: poke, log: Self.log).first { $0.key == Signs.questionKey }, "a poke holds up no reply")
        let asked = Event(at: 0, source: .mic, type: .said, specificType: "words", data: ["words": "how are you?"])
        let offered = react.questions(now: asked, log: Self.log).first { $0.key == Signs.questionKey }?.options.map(\.name) ?? []
        XCTAssertTrue(offered.contains("good, u?") && offered.contains("how are you? idk"), "\(offered)")
        XCTAssertFalse(offered.contains("how are you 2 u!"), "your question is no greeting to hand back")
        let back = Event(at: 0, source: .mic, type: .said, specificType: "words", data: ["words": "I'm back!"])
        let backs = react.questions(now: back, log: Self.log).first { $0.key == Signs.questionKey }?.options.map(\.name) ?? []
        XCTAssertFalse(backs.contains("i'm back 2 u!"), "nor is what you say of yourself")

        func held(_ move: String, _ p: [String: Double], _ e: Event? = nil) -> String? {
            let pick = p.max { $0.value < $1.value }?.key ?? "facts"
            _ = react.run(["react.face": a("happy"), "react.reply": a(move), Signs.questionKey: Answer(choice: pick, probabilities: p)],
                          now: e ?? hello, log: Self.log)
            return queued.last?.sign
        }
        XCTAssertEqual(held("hello", ["hello 2 u!": 0.6, "good, u?": 0.3]), "hello 2 u!", "your words, played back")
        XCTAssertEqual(held("hello", ["good, u?": 0.4, "yep!": 0.5]), "good, u?", "the likeliest of the reply's own")
        XCTAssertEqual(held("hello", ["yep!": 0.9]), "hi hi!", "none of the reply's: a line at random, not the last one")
        XCTAssertEqual(held("bye", ["good, u?": 0.7]), "good, u?", "a caption bye shares")
        let why = Event(at: 0, source: .mic, type: .said, specificType: "device", data: ["words": "why?"])
        XCTAssertEqual(held("huh", ["why? idk": 0.8], why), "why? idk", "a huh to a question shrugs with dunno's")
    }

    // MARK: - The agents' facts

    typealias Agent = StatusReply.Agent
    typealias Result = StatusReply.Result
    let min: Int64 = 60_000

    /// Pins the order: something waiting on you, then the work going on
    /// (its to-do list, else how long; the latest check of its turn only
    /// where you ask how it came out), then how the last of it came out within `recentMs`, else all quiet.
    func testTheFactThatAnswers() {
        let now: Int64 = 100 * min
        let working = Agent(agent: "claude", places: ["landing"], workingSince: now - 4 * min)
        func sign(_ s: [Agent], _ words: String = "how's it going?") -> String { StatusReply.answer(s, words: words, at: now).sign }
        XCTAssertEqual(sign([working]), "claude: 4 min in")
        XCTAssertEqual(sign([Agent(agent: "claude", places: [], workingSince: now - 20_000)]), "claude: just started")
        var checked = working
        checked.result = Result(topic: "build", outcome: "failed", at: now - min)
        XCTAssertEqual(sign([checked], "did it work?"), "claude: build failed", "a result of its turn, whatever it checks")
        checked.result?.outcome = "passed"
        for words in ["is claude done?", "is it finished?", "did it finish?", "how much longer?", "is it stuck?", "how long has it been running?"] {
            XCTAssertEqual(sign([checked], words), "claude: 4 min in", "\(words): a passed check isn't a yes")
        }
        XCTAssertEqual(sign([checked], "who is done?"), "none done yet")
        checked.result = Result(topic: "tests", outcome: "failed", at: now - 5 * min)
        XCTAssertEqual(sign([checked], "did claude make it?"), "claude: 4 min in", "a check from before its turn isn't its own")
        var listed = working
        listed.todo = BoardState.Todo(done: 3, total: 5)
        XCTAssertEqual(sign([listed]), "claude: 3/5 done")
        let waiting = Agent(agent: "codex", places: ["api"], needsYou: true)
        XCTAssertEqual(sign([working, waiting], "how's the landing going?"), "claude: 4 min in")
        XCTAssertEqual(sign([working, waiting], "is anyone on landing or api?"), "codex needs you", "waiting on you comes first")
        XCTAssertEqual(sign([waiting, waiting], "how's the api?"), "2 need you")
        let more = Agent(agent: "claude", places: ["api"], workingSince: now)
        XCTAssertEqual(sign([working, more], "is claude done?"), "2 claude working", "the agent you named, counted")

        XCTAssertEqual(StatusReply.recentMs, 10 * min)
        let done = Agent(agent: "claude", places: [], result: Result(topic: nil, outcome: "done", at: now - 9 * min))
        XCTAssertEqual(sign([done]), "claude: done!")
        var failed = done
        failed.result = Result(topic: nil, outcome: "failed", at: now - 2 * min)
        XCTAssertEqual(sign([done, failed], "is claude done?"), "claude: failed :(", "the latest")
        var old = done
        old.result?.at = now - 10 * min
        XCTAssertEqual(sign([old]), "all quiet", "ten minutes on, it's no news")
        XCTAssertEqual(sign([]), "all quiet")
    }

    /// Name no agent or place with several sessions open and the answer
    /// counts them and shows them all in the board's drawer: who needs you,
    /// else how many work and how many rest. Asked how many, one session is
    /// counted too, with no drawer; else one session, or a name, gets one
    /// fact and no drawer.
    func testAQuestionAboutThemAllShowsTheDrawer() {
        let now: Int64 = 100 * min
        let working = Agent(agent: "claude", places: ["landing"], workingSince: now - 4 * min)
        let done = Agent(agent: "claude", places: ["api"], result: Result(topic: nil, outcome: "done", at: now - min))
        let idle = Agent(agent: "codex", places: ["nav"])
        func answer(_ s: [Agent], _ words: String = "how many agents are running?") -> StatusReply.Answer {
            StatusReply.answer(s, words: words, at: now)
        }
        XCTAssertEqual(answer([done, idle]), StatusReply.Answer(sign: "2 resting", show: .drawer), "a count, not the last result")
        XCTAssertEqual(answer([working, done, idle]).sign, "1 working, 2 idle")
        XCTAssertEqual(answer([working, working]).sign, "2 working")
        var waiting = idle
        waiting.needsYou = true
        XCTAssertEqual(answer([working, waiting]).sign, "codex needs you")
        XCTAssertEqual(answer([waiting, waiting, working]).sign, "2 need you")
        XCTAssertEqual(answer([working]), StatusReply.Answer(sign: "1 working"), "asked how many: one session, counted")
        XCTAssertEqual(answer([done], "how many agents do I have"), StatusReply.Answer(sign: "1 resting"))
        XCTAssertEqual(answer([working], "are the agents working?"), StatusReply.Answer(sign: "claude: 4 min in"),
                       "one session: its fact is the answer")
        XCTAssertEqual(answer([]), StatusReply.Answer(sign: "all quiet"))
        XCTAssertNil(answer([working, done, idle], "is codex done?").show, "named: its fact alone")
        XCTAssertNil(answer([working, done, idle], "how's the api going?").show)
        XCTAssertEqual(answer([working, done, idle], "is codex done?").sign, "codex: resting")
        let many = (0..<120).map { Agent(agent: "claude", places: [], workingSince: $0 < 100 ? now : nil) }
        XCTAssertLessThanOrEqual(answer(many).sign.count, StatusReply.maxLength)
        XCTAssertEqual(answer(many).sign, "100 working, 20 idle")
    }

    /// Say an agent or a place and only those sessions count, the places
    /// matched as you'd say them; an agent that isn't there says so; and
    /// every sign fits `StatusReply.maxLength`.
    func testNamingAnAgentOrAPlace() {
        let now: Int64 = 100 * min
        let claude = Agent(agent: "claude", places: ["landing-page"], workingSince: now - 4 * min)
        let codex = Agent(agent: "codex", places: ["api", "fix-nav"], result: Result(topic: nil, outcome: "done", at: now - min))
        func sign(_ words: String) -> String { StatusReply.answer([claude, codex], words: words, at: now).sign }
        XCTAssertEqual(sign("is codex done?"), "codex: done!")
        XCTAssertEqual(sign("Is Claude done yet?"), "claude: 4 min in")
        XCTAssertEqual(sign("how's the api going"), "codex: done!")
        XCTAssertEqual(sign("how's the landing page coming along"), "claude: 4 min in", "its words in a row")
        XCTAssertEqual(sign("is landingpage done"), "claude: 4 min in", "run together")
        XCTAssertEqual(sign("is fix nav done"), "codex: done!")
        XCTAssertEqual(sign("how's it going"), "1 working, 1 idle", "nothing named: all of them, counted")
        XCTAssertEqual(sign("did it work?"), "codex: done!", "asked how it came out: the newest result")
        XCTAssertEqual(StatusReply.answer([claude, Agent(agent: "codex", places: [])], words: "what happened?", at: now).sign, "1 working, 1 idle",
                       "with no result yet, the count")
        XCTAssertEqual(StatusReply.answer([claude], words: "what about codex?", at: now).sign, "no codex around")
        XCTAssertEqual(StatusReply.answer([Agent(agent: "codex", places: ["api"])], words: "is codex busy?", at: now).sign, "codex: resting")
        XCTAssertEqual(StatusReply.shortestPlace, 3)
        XCTAssertFalse(StatusReply.mentions(StatusReply.tokens("a b c"), "ab"), "too short to match")
        XCTAssertFalse(StatusReply.mentions(StatusReply.tokens("rapid"), "api"), "a word, not part of one")
        let long = Agent(agent: "claude", places: [], workingSince: now, result: Result(topic: "accessibility", outcome: "passed", at: now))
        XCTAssertLessThanOrEqual(StatusReply.answer([long], words: "did it work?", at: now).sign.count, StatusReply.maxLength)
        XCTAssertEqual(StatusReply.answer([long], words: "did it work?", at: now).sign, "accessibility passed", "the agent left off when it won't fit")
    }

    /// A thread is named by a word of its own too, never by an ordinary
    /// one, and a whole name wins over a word.
    func testAWordOfItsOwnNamesAThread() {
        let now: Int64 = 100 * min
        func thread(_ name: String, _ since: Int64) -> Agent {
            var s = Agent(agent: "claude", places: ["shop", name], workingSince: now - since * min)
            s.name = name
            return s
        }
        let form = thread("checkout-form", 2), docs = thread("docs-page", 5)
        func sign(_ words: String, _ s: [Agent]) -> String { StatusReply.answer(s, words: words, at: now).sign }
        XCTAssertEqual(sign("how's the checkout going?", [form, docs]), "checkout-form: 2 min in")
        XCTAssertEqual(sign("is the docs one done?", [form, docs]), "docs-page: 5 min in")
        XCTAssertEqual(sign("does the page work?", [form, docs]), "2 working", "ordinary words name none")
        XCTAssertEqual(StatusReply.naming("does the page work?", ["docs-page"]), [])
        XCTAssertEqual(StatusReply.naming("what about the form", ["checkout-form"]), ["form"])
        XCTAssertEqual(sign("how's checkout?", [form, thread("checkout", 9)]), "checkout: 9 min in")
        XCTAssertEqual(sign("how's checkout?", [form, thread("checkout-api", 9)]), "2 working", "both have it")
        XCTAssertEqual(StatusReply.shortestWord, 4)
    }

    /// Ask what it's doing and the work going on says what you asked it
    /// for; ask how long you've been at it and the working stretch
    /// answers; something waiting on you still comes first.
    func testWhatItsDoingAndHowLongYouveBeenAtIt() {
        let now: Int64 = 100 * min
        let fixing = Agent(agent: "claude", places: ["api"], workingSince: now - 4 * min, asked: .fix)
        XCTAssertEqual(StatusReply.answer([fixing], words: "what's claude doing?", at: now).sign, "claude: a fix")
        XCTAssertEqual(StatusReply.answer([fixing], words: "what is it working on", at: now).sign, "claude: a fix")
        XCTAssertEqual(StatusReply.answer([fixing], words: "what are you building", at: now).sign, "claude: a fix")
        XCTAssertEqual(StatusReply.answer([fixing], words: "is claude done?", at: now).sign, "claude: 4 min in", "not asked what")
        var other = fixing
        other.asked = .other
        XCTAssertEqual(StatusReply.answer([other], words: "what's claude doing?", at: now).sign, "claude: 4 min in", "nothing to say it in")
        XCTAssertEqual(StatusReply.answer([fixing], words: "how long have I been at it?", at: now, stretchSince: now - 80 * min).sign, "at it 1 h 20")
        XCTAssertEqual(StatusReply.answer([fixing], words: "how long have we been working", at: now, stretchSince: now - 25 * min).sign, "at it 25 min")
        XCTAssertEqual(StatusReply.answer([fixing], words: "how long have I been at it?", at: now, stretchSince: now - 20_000).sign, "just started")
        // Under a minute in, it has just started (`justStartedMs`).
        XCTAssertEqual(StatusReply.justStartedMs, 60_000)
        XCTAssertEqual(StatusReply.answer([fixing], words: "how long have I been at it?", at: now,
                                          stretchSince: now - StatusReply.justStartedMs + 1).sign, "just started")
        XCTAssertEqual(StatusReply.answer([fixing], words: "how long have I been at it?", at: now,
                                          stretchSince: now - StatusReply.justStartedMs).sign, "at it 1 min")
        XCTAssertEqual(StatusReply.answer([fixing], words: "how long've we been coding", at: now, stretchSince: now - 25 * min).sign, "at it 25 min")
        XCTAssertEqual(StatusReply.answer([fixing], words: "how long has claude been going? I'm curious", at: now, stretchSince: now - 80 * min).sign,
                       "claude: 4 min in", "you're not its subject")
        XCTAssertEqual(StatusReply.answer([fixing], words: "how long until we're done?", at: now, stretchSince: now - 80 * min).sign,
                       "claude: 4 min in", "about the work, not you")
        XCTAssertEqual(StatusReply.answer([fixing], words: "how's claude doing?", at: now).sign, "claude: 4 min in", "how it's going, not what")
        XCTAssertEqual(StatusReply.answer([fixing], words: "how long has claude been going?", at: now, stretchSince: now - 80 * min).sign,
                       "claude: 4 min in", "about the agent, not you")
        XCTAssertEqual(StatusReply.answer([fixing], words: "how long have I been at it?", at: now).sign, "claude: 4 min in", "no stretch on")
        let waiting = Agent(agent: "codex", places: [], needsYou: true)
        XCTAssertEqual(StatusReply.answer([fixing, waiting], words: "how long have I been at it?", at: now, stretchSince: now - min).sign,
                       "codex needs you")
        let resting = Agent(agent: "codex", places: [])
        XCTAssertEqual(StatusReply.answer([fixing, resting], words: "how long have I been at it?", at: now, stretchSince: now - 80 * min),
                       .init(sign: "at it 1 h 20"), "about you, so no count and no drawer")
        XCTAssertEqual(StatusReply.duration(2 * 60 * min), "2 h")
    }

    /// Several threads of one agent: a sign says the thread's name, cut at
    /// a word where it won't fit; and which one, or how many, failed, is
    /// done or asked you something is answered as asked.
    func testSeveralThreadsAreToldApart() {
        let now: Int64 = 100 * min
        func thread(_ name: String, _ outcome: String? = nil, ago: Int64 = 1) -> Agent {
            var s = Agent(agent: "claude", places: [name], result: outcome.map { Result(topic: nil, outcome: $0, at: now - ago * min) })
            s.name = name
            return s
        }
        var working = thread("search")
        working.workingSince = now - 4 * min
        let docs = thread("docs", "done", ago: 2), mobile = thread("mobile", "failed", ago: 3)
        var billing = thread("billing")
        func sign(_ s: [Agent], _ words: String) -> String { StatusReply.answer(s, words: words, at: now).sign }
        let all = [working, docs, mobile, billing]
        XCTAssertEqual(sign(all, "is the docs one done?"), "docs: done!")
        XCTAssertEqual(sign(all, "how's the search going"), "search: 4 min in")
        XCTAssertEqual(sign(all, "which one failed?"), "mobile: failed :(")
        XCTAssertEqual(sign(all, "how many failed?"), "1 failed")
        XCTAssertEqual(sign([working, docs], "did anything fail?"), "nothing failed")
        XCTAssertEqual(sign(all, "who just finished?"), "docs: done!")
        XCTAssertEqual(sign([working], "who's done?"), "none done yet")
        XCTAssertEqual(sign(all, "what should i look at?"), "docs: done!", "nothing waits: the latest")
        XCTAssertEqual(sign(all, "who needs me?"), "nobody right now")
        billing.askedYou = true
        XCTAssertEqual(sign([working, docs, billing], "does anyone need me?"), "billing asked you", "its turn ended with a question")
        billing.needsYou = true
        XCTAssertEqual(sign([working, docs, billing], "which one needs me?"), "billing needs you")
        XCTAssertEqual(sign([working, docs, billing], "what should i look at?"), "billing needs you")
        var long = thread("landing-page-redesign")
        long.needsYou = true
        XCTAssertEqual(sign([working, long], "who needs me?"), "landing-page-re\u{2026} needs you")
        // Two that start alike read apart, and two that ask are both named.
        var tests = thread("Refactor payment tests"), hooks = thread("Refactor payment webhooks")
        tests.needsYou = true
        XCTAssertEqual(sign([tests, hooks], "who needs me?"), "Refactor\u{2026}tests needs you")
        hooks.needsYou = true
        XCTAssertEqual(sign([tests, hooks], "who needs me?"), "Refactor\u{2026}tests and Refacto\u{2026}webhooks need you")
        XCTAssertEqual(sign([tests, hooks, billing], "who needs me?"), "3 need you")
        XCTAssertLessThanOrEqual(sign([tests, hooks], "who needs me?").utf8.count, Asides.maxLength)
        XCTAssertEqual(sign([long], "who needs me?"), "claude needs you", "the only one: its agent's name will do")
    }

    /// What came while you were gone is news from your return, as in the row;
    /// and "did anything fail?" never forgets one that did.
    func testWhatYouMissedIsNewsWhenYouReturn() {
        let now: Int64 = 100 * min
        func thread(_ name: String, _ outcome: String, ago: Int64) -> Agent {
            var s = Agent(agent: "claude", places: [name], result: Result(topic: nil, outcome: outcome, at: now - ago * min))
            s.name = name
            return s
        }
        let these = [thread("docs", "done", ago: 30), thread("nav", "failed", ago: 25)]
        func answer(_ words: String, _ away: StatusReply.Away?) -> StatusReply.Answer {
            StatusReply.answer(these, words: words, at: now, away: away)
        }
        let away = StatusReply.Away(left: now - 40 * min, back: now - min)
        XCTAssertEqual(answer("what did i miss?", away), .init(sign: "nav: failed :(", show: .drawer))
        XCTAssertEqual(answer("which ones finished?", away).sign, "docs: done!")
        XCTAssertEqual(answer("how many finished?", away).sign, "1 done")
        XCTAssertEqual(answer("how many finished?", nil).sign, "1 done", "here all along: an hour")
        let old = [thread("docs", "done", ago: 61), thread("nav", "failed", ago: 62)]
        XCTAssertEqual(StatusReply.answer(old, words: "how many finished?", at: now).sign, "none done yet", "old news")
        XCTAssertEqual(answer("did anything fail?", nil).sign, "nav: failed :(", "old, and still the answer")
        let cut = [thread("docs", "done", ago: 3), thread("nav", "stopped", ago: 5)]
        XCTAssertEqual(StatusReply.answer(cut, words: "did anything fail?", at: now).sign, "nav: stopped", "cut off, so not nothing")
        XCTAssertEqual(StatusReply.answer(cut, words: "how many failed?", at: now).sign, "nothing failed")
        XCTAssertEqual(StatusReply.answer(old, words: "how many finished?", at: now, away: .init(left: now - 70 * min, back: now - 50 * min)).sign, "1 done", "an hour from your return")
        XCTAssertEqual(StatusReply.answer(cut + [thread("api", "done", ago: 16)], words: "did it work?", at: now).sign, "docs: done!")
        XCTAssertEqual(StatusReply.answer([thread("docs", "done", ago: 20), thread("api", "done", ago: 16)], words: "did it work?", at: now).sign,
                       "api: done!", "asked how it came out: the last hour")
        XCTAssertEqual(StatusReply.answer([thread("docs", "done", ago: 20), thread("api", "done", ago: 16)], words: "how's it going?", at: now).sign, "2 resting")
    }

    /// Of threads that share a word, the one with the most of yours, a
    /// thread's name before your plan's limits; asked which, two or three
    /// go by name.
    func testTheThreadWithTheMostOfYourWords() {
        let now: Int64 = 100 * min
        func thread(_ name: String, _ outcome: String? = nil) -> Agent {
            var s = Agent(agent: "claude", places: ["web", name], workingSince: outcome == nil ? now - 3 * min : nil,
                          result: outcome.map { Result(topic: nil, outcome: $0, at: now - min) })
            s.name = name
            return s
        }
        let names = ["Login redirect loop", "Login rate limit", "Login form errors", "Pricing page copy", "Pricing page tests"]
        func sign(_ words: String, _ s: [Agent]? = nil) -> String { StatusReply.answer(s ?? names.map { thread($0) }, words: words, at: now).sign }
        XCTAssertEqual(sign("how's the login redirect going?"), sign("how's the redirect loop?"))
        XCTAssertTrue(sign("how's the login redirect going?").hasSuffix(": 3 min in"))
        XCTAssertEqual(sign("how's the rate limit going?"), "Login rate limit: 3 min in")
        XCTAssertEqual(sign("how much of my limit is left?"), "i can't see that", "your plan's")
        XCTAssertTrue(sign("how are the pricing tests?").contains("tests"))
        XCTAssertEqual(sign("how's the web login form?"), sign("is the form done?"), "a project's name adds nothing")
        XCTAssertEqual(sign("how's login?"), "3 working")
        XCTAssertEqual(sign("how's web going?"), "5 working")
        let done = names.map { thread($0, "done") }
        XCTAssertEqual(sign("which ones finished?", Array(done[1...2])), "done: Login rate limit, Login form errors")
        XCTAssertEqual(sign("how many finished?", Array(done[1...2])), "2 done")
        XCTAssertEqual(sign("which ones finished?", done), "5 done")
        XCTAssertTrue(Asides.fits(sign("which ones finished?", Array(done[0...2]))))
    }

    /// A check asked for by its name is answered by it, with other agents
    /// at work and its turn since over.
    func testDidTheTestsPassIsAboutTheTests() {
        let now: Int64 = 100 * min
        var api = Agent(agent: "claude", places: ["api"], result: Result(topic: nil, outcome: "done", at: now - min))
        api.checks = ["tests": Result(topic: "tests", outcome: "failed", at: now - 3 * min), "build": Result(topic: "build", outcome: "passed", at: now - 2 * min)]
        let other = Agent(agent: "codex", places: ["web"], workingSince: now - min)
        func sign(_ words: String) -> String { StatusReply.answer([api, other], words: words, at: now).sign }
        XCTAssertEqual(sign("did the tests pass?"), "claude: tests failed")
        XCTAssertEqual(sign("is the build green?"), "claude: build passed")
        XCTAssertEqual(sign("is codex done?"), "codex: 1 min in")
        XCTAssertEqual(sign("how many are working?"), "1 working, 1 idle")
    }

    /// The transcript keeps each session's latest check or finished turn,
    /// and the core hands status its sessions: what a status reply reads
    /// in the app.
    func testTheCoreAndTheTranscriptKnowTheFacts() throws {
        let rig = CoreRig()
        func status() -> [Agent] {
            rig.core.status(at: rig.now, results: rig.view.results(rig.pipeline.transcript.view(now: rig.now)))
        }
        rig.send(.turnStart, .claude, session: "s1", workspace: "fix-nav", prompt: "fix it")
        rig.wait(4 * min)
        var s = try XCTUnwrap(status().first)
        XCTAssertEqual(s.agent, "claude")
        XCTAssertEqual(Set(s.places), ["landing", "fix-nav"])
        XCTAssertEqual(StatusReply.answer([s], words: "", at: rig.now).sign, "claude: 4 min in")
        rig.send(.activity, .claude, session: "s1", workspace: "fix-nav", tool: "Bash", topic: "tests", id: "t1")
        rig.send(.activity, .claude, session: "s1", workspace: "fix-nav", tool: "Bash", topic: "tests", failed: true, id: "t1", done: true,
                 error: "exit_code")
        s = try XCTUnwrap(status().first)
        XCTAssertEqual(s.result?.topic, "tests")
        XCTAssertEqual(s.result?.outcome, "failed")
        rig.send(.turnEnd, .claude, session: "s1", workspace: "fix-nav", message: "Done.")
        s = try XCTUnwrap(status().first)
        XCTAssertNil(s.workingSince)
        XCTAssertEqual(s.result, Result(topic: nil, outcome: "failed", at: rig.now), "a turn whose last check failed failed")
    }
}
