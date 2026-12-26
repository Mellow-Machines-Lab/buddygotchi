import AgentHooks
import Foundation
import MellowHarness
import XCTest
@testable import BoopDevKit
@testable import BoopKit

/// The writer with a stand-in session: no agent tool runs, and nothing leaves the Mac.
final class LineWriterTests: XCTestCase {
    /// Answers each wake with the next of `answers`, and keeps what it was asked.
    final class Stub: WriterSession, @unchecked Sendable {
        let id = "stub"
        private let lock = NSLock()
        private var answers: [Result<String, WriterError>]
        private(set) var asked: [String] = []
        private(set) var closed = false
        /// When set, each answer waits for a signal: the answer on its way.
        var gate: DispatchSemaphore? {
            get { lock.withLock { gated } }
            set { lock.withLock { gated = newValue } }
        }
        private var gated: DispatchSemaphore?
        var turns: Int { lock.withLock { asked.count } }

        init(_ answers: [Result<String, WriterError>], gate: DispatchSemaphore? = nil) {
            self.answers = answers
            gated = gate
        }

        func ask(_ text: String, within seconds: TimeInterval) async -> Result<String, WriterError> {
            lock.withLock { asked.append(text) }
            hold()
            return lock.withLock { answers.isEmpty ? .failure(.late) : answers.removeFirst() }
        }

        private func hold() { gate?.wait() }
        func close() { lock.withLock { closed = true } }
        var texts: [String] { lock.withLock { asked } }
    }

    /// A conversation opened by `open`, and a page at `at` with `rows` of the
    /// day before it: what a writer is asked, with no runtime.
    nonisolated static func writer(_ open: @escaping @Sendable (String) -> WriterSession?) -> ConversationWriter { ConversationWriter(id: "test", open: open) }

    static func prompt(_ rows: [String] = [], just: String = "it happened", seq: Int = 1000, system: String = "S", day: String = "d1",
                       mood: String = "", wish: PageFields.Wish = WriterAnswer.wish("m", words: false, maySpeak: true)) -> Prompt {
        var event = Event(at: 0, source: .device, type: .poke, specificType: "input")
        event.seq = seq
        var fields = PageFields()
        fields.trueNow.today = day
        fields.mood.name = "calm"
        fields.mood.text = mood
        fields.justHappened.text = just
        fields.wish = wish
        var page = Page(event: event, now: 0, facts: [:], read: RulesDecision.read(event, facts: [:]), mood: "calm", level: 1, temperament: nil,
                        standing: nil, feelings: nil, said: [], askedLately: false, offeredLately: false)
        page.templates = try! Page.Templates(RuntimeTests.steering)
        page.rows = rows.enumerated().map { Page.Row(seq: $0.offset + 1, text: $0.element) }
        page.end = seq
        page.fields = fields
        page.fields.show(page.rows, around: seq)
        return Prompt(system: system, page: page)
    }

    // MARK: The sign-in

    /// The tools' own words for signed in and out; anything else says nothing.
    func testTheToolsSayWhetherYouAreSignedIn() {
        XCTAssertEqual(WriterTool.claude.readStatus("{\n  \"loggedIn\": false,\n  \"authMethod\": \"none\"\n}", exit: 1), false)
        XCTAssertEqual(WriterTool.claude.readStatus("{\"loggedIn\": true}", exit: 0), true)
        XCTAssertNil(WriterTool.claude.readStatus("error: unknown command 'auth'", exit: 1), "an older tool: no guess")
        XCTAssertEqual(WriterTool.codex.readStatus("Not logged in\n", exit: 1), false)
        XCTAssertEqual(WriterTool.codex.readStatus("Logged in using ChatGPT\n", exit: 0), true)
        XCTAssertNil(WriterTool.codex.readStatus("", exit: 1))
    }

    /// Signed out, the writer rests; signed in again, it's back at once. A
    /// tool that never said it was out keeps its session's rest.
    func testSigningInAgainEndsTheRest() {
        let writer = LineWriter(tool: .claude, writer: Self.writer { _ in nil })
        writer.checked(.signedOut, at: 0)
        XCTAssertEqual(writer.status, .trouble(.signedOut))
        XCTAssertTrue(writer.resting(at: 1000))
        writer.checked(.ready, at: 2000)
        XCTAssertEqual(writer.status, .idle)
        XCTAssertFalse(writer.resting(at: 2000))
        let stub = Stub([.failure(.signedOut)])
        let other = LineWriter(tool: .claude, writer: Self.writer { _ in stub })
        other.checked(.ready, at: 0)
        let answered = DispatchSemaphore(value: 0)
        other.wake(at: 1, Self.prompt()) { _ in answered.signal() }
        XCTAssertEqual(answered.wait(timeout: .now() + 5), .success)
        other.checked(.ready, at: 2000)
        XCTAssertEqual(other.status, .trouble(.signedOut), "its session says otherwise, so it keeps its rest")
        XCTAssertTrue(other.resting(at: 2000))
    }

    /// An npm install is a script that needs `node` from the PATH, which an
    /// app opened from the Finder doesn't have: Boop finds the tool and its
    /// Node in the usual places, and says so when there's no Node at all.
    func testAnNpmInstallStartsFromTheFinder() async throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("npm-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        func put(_ path: String, _ script: String) throws -> String {
            let url = home.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            XCTAssertTrue(FileManager.default.createFile(atPath: url.path, contents: Data(script.utf8), attributes: [.posixPermissions: 0o755]))
            return url.path
        }
        let finder = "/usr/bin:/bin:/usr/sbin:/sbin"
        // `boop-node` stands in for `node`, so the Mac's own is never found.
        let tool = "#!/usr/bin/env boop-node\n", node = "#!/bin/sh\necho '{\"loggedIn\": true}'\n"
        let old = try put(".nvm/versions/node/v9.1.0/bin/claude", tool)
        let new = try put(".nvm/versions/node/v22.3.0/bin/claude", tool)
        XCTAssertEqual(WriterTool.claude.executables(home: home, path: finder, systemBins: [], apps: []), [new, old], "the newest Node first")

        let env = WriterTool.environment(for: new, home: home, base: ["PATH": finder], systemBins: [])
        XCTAssertEqual(WriterTool.claude.readiness(of: new, environment: env), .cantStart, "no Node anywhere")
        _ = try put(".nvm/versions/node/v22.3.0/bin/boop-node", node)
        XCTAssertEqual(WriterTool.claude.readiness(of: new, environment: ["PATH": finder]), .cantStart, "the Finder's PATH alone")
        XCTAssertEqual(WriterTool.claude.readiness(of: new, environment: env), .ready)

        // A tool that never runs: the session says why, and neither it nor
        // the dream takes Boop down with it.
        let broken = try put("bin/claude", "#!/usr/bin/env boop-no-such-node\n")
        let session = ClaudeWriter(executable: broken, seed: "S", folder: home.appendingPathComponent("mind"))
        guard case .failure(let error) = await session.ask("hi", within: 10) else { XCTFail("it can't answer"); return }
        XCTAssertEqual(error, .cantStart)
        let codex = CodexWriter(executables: [broken], seed: "S", folder: home.appendingPathComponent("mind"))
        guard case .failure(let other) = await codex.ask("hi", within: 10) else { XCTFail("it can't answer"); return }
        XCTAssertEqual(other, .cantStart)
        let dream = await AgentToolModel(tool: .claude, executable: broken, folder: home).run(String(repeating: "page ", count: 100_000))
        XCTAssertNil(dream)
    }

    /// A tool that won't start is said in Settings, and comes back by itself.
    func testAToolThatWontStartComesBack() {
        let writer = LineWriter(tool: .codex, writer: Self.writer { _ in nil })
        writer.checked(.cantStart, at: 0)
        XCTAssertEqual(writer.status.words(.codex), "Codex is on this Mac but won't start. Install it again and Boop picks it back up.")
        XCTAssertTrue(writer.resting(at: 1000))
        writer.checked(.signedOut, at: 2000)
        XCTAssertEqual(writer.status, .trouble(.signedOut), "it runs, and says you're out")
        writer.checked(.ready, at: 3000)
        XCTAssertEqual(writer.status, .idle)
        XCTAssertFalse(writer.resting(at: 3000))
    }

    // MARK: The page

    func testReplyKeepsOnlyWhatItMaySay() {
        let r = WriterAnswer.parse(#"Sure! {"heard": "Sad News", "at": "boop", "say": "“that board again.” i’m with you", "face": "affectionate"}"#)
        XCTAssertEqual(r?.heard, .sadNews)
        XCTAssertEqual(r?.at, .boop)
        XCTAssertEqual(r?.say, "that board again. i'm with you")
        XCTAssertEqual(r?.face, "affectionate")
        // An unknown face and an unknown reading are dropped, each alone.
        XCTAssertEqual(WriterAnswer.parse(#"{"heard":"angry","say":"","face":"evil"}"#), WriterAnswer.Reply())
        XCTAssertNil(WriterAnswer.parse("no json here"))
        XCTAssertEqual(WriterAnswer.parse(#"{"say":"","note":"You have a demo on Friday."}"#)?.note, "You have a demo on Friday.")
        XCTAssertNil(WriterAnswer.parse(#"{"say":"","note":"You saw a doctor today."}"#)?.note, "nothing private")
        XCTAssertNil(WriterAnswer.parse(#"{"say": ""}"#)?.say)
        // A real answer on the sign only: the line in sign, say left empty. It is still the line.
        let signed = WriterAnswer.parse(#"{"say": "", "sign": "codex finally got api green!", "face": "pleased"}"#)
        XCTAssertEqual([signed?.say, signed?.sign], ["codex finally got api green!", "codex finally got api green!"])
        // Said out loud, any letters; the sign only what a sign draws: the writer's own, else the line cut, else none.
        XCTAssertEqual(WriterAnswer.parse(#"{"say": "caf\u00e9 time"}"#)?.say, "café time")
        XCTAssertNil(WriterAnswer.parse(#"{"say": "caf\u00e9 time"}"#)?.sign)
        let cjk = WriterAnswer.parse(#"{"say": "codex finally shipped \u7f51\u7ad9, took long enough", "sign": "codex shipped it!"}"#)
        XCTAssertEqual([cjk?.say, cjk?.sign], ["codex finally shipped 网站, took long enough", "codex shipped it!"])
        XCTAssertTrue(WriterAnswer.mayBeSaid("codex shipped 网站", most: 40, aloud: true))
        XCTAssertFalse(WriterAnswer.mayBeSaid("codex shipped 网站", most: 40), "shown, it must be drawn")
    }

    /// A speech is cut at a sentence, else at a word with three dots, or
    /// mid-word when there's no space.
    func testTheShortForm() {
        let forty = String(repeating: "abcd ", count: 8).trimmingCharacters(in: .whitespaces) + "e"
        let short = { WriterAnswer.short($0, most: 40) }
        XCTAssertEqual(short(forty), forty)
        XCTAssertEqual(short(forty + "f"), "abcd abcd abcd abcd abcd abcd abcd...")
        XCTAssertEqual(short(String(repeating: "a", count: 50)), String(repeating: "a", count: 37) + "...")
        XCTAssertEqual(short("no agents, no pets, just me. pat the desk?"), "no agents, no pets, just me.")
        // No comma, one-letter word or little word left hanging before the dots.
        XCTAssertEqual(short("claude broke landing again, and a quick look would help"), "claude broke landing again...")
        XCTAssertEqual(short("codex's webhook tests finally pass on api!"), "codex's webhook tests finally pass...")
        XCTAssertEqual(short("oh wow. claude finally fixed the yearly toggle on pricing"), "oh wow. claude finally fixed...",
                       "a first sentence too short to stand alone")
    }

    /// A line over the sign's room keeps its joke, which comes last, and what
    /// isn't done; with neither whole, no sign at all. All but the last two
    /// are the real model's (the night of 2026-12-25).
    func testTheSignKeepsThePoint() {
        for (line, sign) in [
            ("codex finally passed! webhooks behaving", "codex finally passed! webhooks behaving"),
            ("dark mode SHIPPED. invoice PDF still white-on-white", "invoice PDF still white-on-white"),
            ("one zip with everyone's notes. the customer is SAFE", "the customer is SAFE"),
            ("claude's churn chart failed three times. a chart, not a cliff", "a chart, not a cliff"),
            ("calculator failed three times. 0.1 + 0.2 is winning", "0.1 + 0.2 is winning"),
            ("looked round the room. no enemies. the mug is watching me", "no enemies. the mug is watching me"),
            ("claude lost the seating chart to a test. three times", "claude lost the seating chart to a test."),
            ("claude's seating chart keeps seating the same people twice", nil),
            ("the invoice PDF is still white on white. dark mode SHIPPED", "the invoice PDF is still white on white."),
            ("all the invoices went out this morning. but not the one for Lisbon", nil),
        ] as [(String, String?)] {
            XCTAssertEqual(WriterAnswer.fitted(line), sign, line)
        }
    }

    func testWordsToAnAgentAreNeverRudeToBoop() {
        XCTAssertEqual(WriterAnswer.happening(.rude, at: .boop), .rudeWords)
        XCTAssertEqual(WriterAnswer.happening(.rude, at: .agent), .frustrated)
        XCTAssertNil(WriterAnswer.happening(.kind, at: .agent))
        XCTAssertEqual(WriterAnswer.happening(.kind, at: nil), .kindWords)
        XCTAssertNil(WriterAnswer.happening(.joking, at: .boop))
    }

    /// How the line asked for is said on the page, and the whole of a
    /// writer's page by the pack's template.
    func testTheLineAskedFor() {
        let quiet = WriterAnswer.wish("the person just said this to Pip", words: true, maySpeak: false)
        XCTAssertTrue(Self.prompt(["[09:48] a turn failed"], just: "You said to Pip: hi", wish: quiet).page.text(for: .writer).hasSuffix("""
            RECENTLY
            [09:48] a turn failed

            JUST HAPPENED
            You said to Pip: hi

            NOW: the person just said this to Pip.
            May speak: no, so say is empty.
            HEARD? AT? SAY? FACE?
            """))
        XCTAssertEqual(WriterAnswer.wish("m", kind: (.brag, .long), words: false, maySpeak: true, aloud: true).kind,
                       "brag, a short sentence.")
        XCTAssertNil(WriterAnswer.wish("m", kind: (.brag, .long), words: false, maySpeak: false).kind)
        XCTAssertEqual(WriterAnswer.wish("m", words: false, maySpeak: true, aloud: true).goesOut,
                       "May speak: yes, out loud. Two short sentences at most, \(WriterAnswer.spoken) characters in all.")
        XCTAssertEqual(WriterAnswer.wish("m", words: false, maySpeak: true).goesOut,
                       "May speak: yes, on the sign only, not out loud. say is about six words, at most \(LiveLines.asked) characters, no sign.")
    }

    /// A long line is said whole, with a short form for the sign: the
    /// writer's own, else what stands alone of it, or none. A speech is cut, and the answer is
    /// found whatever the model wrote around it.
    func testAnAnswerIsMadeToFit() {
        let long = "oh my god, the pricing section took claude 42 minutes and three faceplants, but it works"
        let own = WriterAnswer.parse(#"{"say":"\#(long)","sign":"42 minutes. it works!"}"#)
        XCTAssertEqual([own?.say, own?.sign], [long, "42 minutes. it works!"])
        let cut = WriterAnswer.parse(#"{"say":"\#(long)"}"#)
        XCTAssertEqual(cut?.say, long)
        XCTAssertNil(cut?.sign, "never a part of a sentence")
        XCTAssertEqual(WriterAnswer.parse(#"{"say":"claude broke the build"}"#)?.sign, "claude broke the build", "no topic is held back")
        let speech = WriterAnswer.parse(#"{"say":"\#(String(repeating: "blah ", count: 60))"}"#)?.say ?? ""
        XCTAssertTrue(speech.count <= WriterAnswer.spokenMost && speech.hasSuffix("blah..."), speech)
        let around = WriterAnswer.parse("Sure {here you go}! {\"say\": \"safari fixed\", \"face\": \"starry\"} Anything else? :}")
        XCTAssertEqual(around?.say, "safari fixed")
        XCTAssertNil(around?.face, "a face it doesn't know")
        XCTAssertNil(WriterAnswer.parse("safari fixed"))
    }

    func testTheInstructionsAreFilledIn() throws {
        let short = WriterAnswer.instructions("You are {name}. At most {max}. Faces: {faces}. Heard: {heard}.", name: "Pip")
        XCTAssertTrue(short.hasPrefix("You are Pip. At most \(LiveLines.asked). Faces: calm, pleased"))
        XCTAssertTrue(short.hasSuffix("Heard: kind, thanks, sorry, rude, joking, frustrated, sad_news, plain."))
        let page = WriterAnswer.instructions(try XCTUnwrap(RuntimeTests.steering.files["writer/instructions"]), name: "Pip", voice: "V", examples: "E")
        XCTAssertFalse(page.contains("{name}") || page.contains("{max}") || page.contains("{faces}") || page.contains("{heard}")
                       || page.contains("{soul}") || page.contains("{examples}"))
        XCTAssertFalse(page.contains("<!--"))
    }

    /// While a low mood holds, the feelings lead with it, and the bright
    /// ones it damps aren't told: a cross Boop isn't "playful 1.0".
    func testALowMoodLeadsTheFeelings() {
        for (mood, feeling) in [("cross", Feelings.Feeling.cross), ("sad", .sad), ("lonely", .lonely)] {
            for level in 1...3 {
                let felt = Feelings.inWords(CharacterPack.active.feelings.anchored(Feelings.State([.playful: 1, .happy: 0.9, .proud: 0.8, .tense: 1]), mood: mood, level: level),
                                            mood: mood)
                XCTAssertTrue(felt.hasPrefix("\(feeling.name) "), felt)
                for bright in ["playful", "happy", "proud"] { XCTAssertFalse(felt.contains(bright), felt) }
                XCTAssertTrue(felt.contains("tense"), "what fits it is still told: \(felt)")
            }
        }
        XCTAssertEqual(Feelings.inWords(Feelings.State([.playful: 1, .happy: 0.6]), mood: "happy"), "playful 1.0, happy 0.6", "a good mood is told as it is")
    }

    func testOnlyMomentsWorthWordsWake() {
        func e(_ type: Event.Kind, _ phase: Event.Phase? = nil, _ specific: String = "", _ data: [String: JSONValue] = [:]) -> Event {
            Event(at: 0, source: .device, type: type, phase: phase, specificType: specific, data: data)
        }
        XCTAssertEqual(WriterAnswer.moment(e(.said, nil, "", ["words": "hi"]), facts: [:], name: "Pip")?.words, true)
        XCTAssertNil(WriterAnswer.moment(e(.poke), facts: ["in_a_row": 1], name: "Pip"))
        XCTAssertNotNil(WriterAnswer.moment(e(.poke), facts: ["in_a_row": 4], name: "Pip"))
        XCTAssertNil(WriterAnswer.moment(e(.turn, .end), facts: ["outcome": "done", "length": "short"], name: "Pip"))
        // Routine: one failure, and a normal turn done. Worth words: the third failure in a row, a turn of ten minutes, a hard-won one.
        func failed(_ minutes: Int64, inARow: Int64) -> [String: JSONValue] {
            ["outcome": "failed", "length": .string(Band.length(ms: minutes * 60_000)), "length_ms": .int(minutes * 60_000),
             TranscriptView.failsInARowFact: .int(inARow)]
        }
        XCTAssertNil(WriterAnswer.moment(e(.turn, .end), facts: failed(2, inARow: 2), name: "Pip"))
        XCTAssertEqual(WriterAnswer.moment(e(.turn, .end), facts: failed(2, inARow: 3), name: "Pip")?.moment,
                       "an agent's turn failed, the 3rd in a row on this thread. Say who and on what, with a jab only Pip would make, one that fits that work and no other: the count alone is no line. Never why")
        // A failed turn of 5 to 10 minutes is routine too; one of ten or more, or the third in a row, isn't.
        XCTAssertNil(WriterAnswer.moment(e(.turn, .end), facts: failed(7, inARow: 1), name: "Pip"))
        XCTAssertEqual(WriterAnswer.moment(e(.turn, .end), facts: failed(12, inARow: 1), name: "Pip")?.moment,
                       "an agent's turn failed after 12 minutes of work")
        XCTAssertEqual(WriterAnswer.moment(e(.turn, .end), facts: failed(7, inARow: 4), name: "Pip")?.moment,
                       "an agent's turn failed, the 4th in a row on this thread. Say who and on what, with a jab only Pip would make, one that fits that work and no other: the count alone is no line. Never why")
        // Work that came out only in part: from five minutes on, what is left is worth a line.
        let partly = { (ms: Int64) -> [String: JSONValue] in
            ["outcome": "done", "length": .string(Band.length(ms: ms)), "length_ms": .int(ms), "message": .object(["kind": .string("partly")])]
        }
        XCTAssertNil(WriterAnswer.moment(e(.turn, .end), facts: partly(120_000), name: "Pip"))
        XCTAssertEqual(WriterAnswer.moment(e(.turn, .end), facts: partly(720_000), name: "Pip")?.moment,
                       "a turn of 12 minutes just finished, but part of it isn't working. Say only what still doesn't work, not what does: no cheer")
        // A hard-won win (two failed checks) of any length over a minute.
        XCTAssertNotNil(WriterAnswer.moment(e(.turn, .end), facts: ["outcome": "done", "length": "very long", "length_ms": 420_000, "checks_failed": 2],
                                        name: "Pip"))
        XCTAssertNil(WriterAnswer.moment(e(.turn, .end), facts: ["outcome": "done", "length": "very long", "length_ms": 360_000], name: "Pip"))
        XCTAssertEqual(WriterAnswer.moment(e(.turn, .end), facts: ["outcome": "done", "length": "very long", "length_ms": 2_520_000], name: "Pip")?.moment,
                       "a turn of 42 minutes just finished. " + WriterAnswer.made("Pip"), "that it ended is all the rules know")
        // Just after the fix that had its line, a big win tells what the fix didn't, and a lesser one says nothing.
        let echo = { (ms: Int64) -> [String: JSONValue] in
            ["outcome": "done", "length": "very long", "length_ms": .int(ms), "checks_failed": 2, "reacted_to_fix": true]
        }
        XCTAssertEqual(WriterAnswer.moment(e(.turn, .end), facts: echo(1_080_000), name: "Pip")?.moment.contains("Not a word of the checks again"), true)
        XCTAssertNil(WriterAnswer.moment(e(.turn, .end), facts: echo(90_000), name: "Pip"))
        XCTAssertEqual(Feelings.Speaking.kind(e(.turn, .end), facts: echo(90_000), name: "Pip"), .never, "its fix had the line")
        // The third red check in a row has words of its own, the fourth is the everyday.
        func red(_ before: Int64) -> [String: JSONValue] { ["result": "failed", "topic": "tests", "failed_before": .int(before)] }
        let check = e(.tool, .end, "Bash", ["topic": "tests", "failed": true])
        XCTAssertNil(WriterAnswer.moment(check, facts: red(1), name: "Pip"))
        XCTAssertNotNil(WriterAnswer.moment(check, facts: red(2), name: "Pip"))
        XCTAssertNil(WriterAnswer.moment(check, facts: red(3), name: "Pip"))
        XCTAssertNotNil(WriterAnswer.moment(e(.turn, .end), facts: ["outcome": "done", "length": "long", "length_ms": 120_000, "checks_failed": 2], name: "Pip"))
        XCTAssertNotNil(WriterAnswer.moment(e(.act, nil, "push", ["passed": true]), facts: [:], name: "Pip"))
        XCTAssertNil(WriterAnswer.moment(e(.checkIn, nil, "working"), facts: [:], name: "Pip"))
        XCTAssertNotNil(WriterAnswer.moment(e(.checkIn, nil, "idle"), facts: [:], name: "Pip"))
    }

    // MARK: The session's keeper

    private func wake(_ writer: LineWriter, at: Int64 = 0, _ prompt: Prompt = prompt()) -> WriterAnswer.Reply? {
        let done = DispatchSemaphore(value: 0)
        let box = Box()
        writer.wake(at: at, prompt) { box.reply = $0; done.signal() }
        XCTAssertEqual(done.wait(timeout: .now() + 5), .success)
        return box.reply
    }

    final class Box: @unchecked Sendable { var reply: WriterAnswer.Reply? }

    final class Box2: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [(Stub, String)] = []
        func add(_ s: Stub, _ seed: String) { lock.withLock { all.append((s, seed)) } }
        var sessions: [Stub] { lock.withLock { all.map(\.0) } }
        var seeds: [String] { lock.withLock { all.map(\.1) } }
        /// A conversation's writer that opens a stub for each, answering `answers`.
        func writer(_ answers: @escaping @Sendable (Int) -> [Result<String, WriterError>]) -> ConversationWriter {
            LineWriterTests.writer { [self] system in
                let s = Stub(answers(sessions.count))
                add(s, system)
                return s
            }
        }
    }

    /// A conversation gets each row once. A new day, or another soul, is a
    /// new conversation, which gets the day's rows from the start.
    func testAConversationReadsEachRowOnce() {
        let made = Box2()
        let writer = LineWriter(tool: .claude, writer: made.writer { _ in [.success(#"{"say":"hello you"}"#), .success(#"{"say":""}"#)] })
        XCTAssertEqual(wake(writer, Self.prompt(["row 1", "row 2"], seq: 3))?.say, "hello you")
        XCTAssertNil(writer.held(at: 1000), "no gap between wakes")
        XCTAssertNil(wake(writer, Self.prompt(["row 1", "row 2", "it happened", "row 4"], seq: 5))?.say)
        XCTAssertEqual(made.seeds, ["S"])
        let texts = made.sessions[0].texts
        XCTAssertTrue(texts[0].contains("RECENTLY\nrow 1\nrow 2\n\nJUST HAPPENED\nit happened\n"), texts[0])
        XCTAssertTrue(texts[1].contains("RECENTLY\nrow 4\n\nJUST HAPPENED\nit happened\n"), texts[1])
        _ = wake(writer, Self.prompt(["dawn"], day: "d2"))
        XCTAssertEqual(made.sessions.count, 2)
        XCTAssertTrue(made.sessions[0].closed)
        _ = wake(writer, Self.prompt(["dawn", "noon"], system: "another soul", day: "d2"))
        XCTAssertEqual(made.seeds, ["S", "S", "another soul"])
        XCTAssertTrue(made.sessions[2].texts[0].contains("RECENTLY\ndawn\nnoon"), "a new conversation has read nothing")
        if case .answering = writer.status {} else { XCTFail("\(writer.status)") }
    }

    /// A writer with no memory gets the instructions and the whole page
    /// each time.
    func testAWriterWithNoMemoryGetsTheWholePage() {
        let asked = Lines()
        let writer = LineWriter(tool: .claude, writer: WholePageWriter(id: "local") { system, page in
            asked.add(system + "\n" + page)
            return #"{"say":"hm"}"#
        })
        let calm = "Calm. Pip is settled."
        for seq in [3, 5] { XCTAssertEqual(wake(writer, Self.prompt(["row 1", "row 2"], seq: seq, mood: calm))?.say, "hm") }
        XCTAssertEqual(asked.all.count, 2)
        XCTAssertEqual(asked.all[0], asked.all[1])
        XCTAssertTrue(asked.all[1].hasPrefix("S\n") && asked.all[1].contains("row 1\nrow 2") && asked.all[1].contains("MOOD\n" + calm))
    }

    /// A conversation is told how Boop is in its mood once, and again when
    /// the mood changes, never on every page. A new one is told again.
    func testAMoodIsToldOnceToEachConversation() {
        let made = Box2()
        let writer = LineWriter(tool: .claude, writer: made.writer { _ in Array(repeating: .success(#"{"say":"hm"}"#), count: 4) })
        let cross = "Cross. Pip is put out.", calm = "Calm. Pip is settled."
        for (i, mood) in [calm, calm, cross, cross, calm].enumerated() {
            _ = wake(writer, Self.prompt(seq: i + 1, day: i == 4 ? "d2" : "d1", mood: mood))
        }
        let texts = made.sessions.map(\.texts)
        XCTAssertTrue(texts[0][0].contains("MOOD\n" + calm), texts[0][0])
        XCTAssertFalse(texts[0][1].contains("MOOD"))
        XCTAssertTrue(texts[0][2].contains("MOOD\n" + cross))
        XCTAssertFalse(texts[0][3].contains("MOOD"))
        XCTAssertTrue(texts[1][0].contains(calm), "a new conversation knows no mood yet")
        XCTAssertTrue(texts[0].allSatisfy { $0.contains("JUST HAPPENED\nit happened") && $0.contains("NOW: m.") }, "the moment is always told, however alike")
    }

    /// After trouble the writer rests, and the next conversation reads the
    /// day from the start. A late answer is no trouble, but ends its
    /// conversation too.
    func testTroubleRestsAndTheNextConversationStartsOver() {
        let made = Box2()
        let writer = LineWriter(tool: .codex, writer: made.writer { n in
            switch n {
            case 0: [.failure(.late)]
            case 1: [.failure(.signedOut)]
            default: [.success(#"{"say":"back again"}"#)]
            }
        })
        XCTAssertNil(wake(writer, Self.prompt(["row 1"], seq: 2)))
        XCTAssertFalse(writer.resting(at: 1))
        XCTAssertNil(wake(writer, at: 1, Self.prompt(["row 1", "it happened", "row 3"], seq: 4)))
        XCTAssertEqual(made.sessions.count, 2)
        XCTAssertTrue(made.sessions[0].closed, "a late one is over")
        XCTAssertTrue(made.sessions[1].texts[0].contains("row 1"), "a new one has read nothing")
        XCTAssertEqual(writer.status, .trouble(.signedOut))
        XCTAssertEqual(writer.status.words(.codex), "Codex is signed out. Sign in to it again and Boop picks it back up.")
        XCTAssertEqual(writer.held(at: 60_000), "resting after trouble")
        XCTAssertEqual(wake(writer, at: LineWriter.restMs + 2, Self.prompt(["row 1", "it happened", "row 3"], seq: 6))?.say, "back again")
        XCTAssertEqual(made.sessions.count, 3)
        XCTAssertTrue(made.sessions[2].texts[0].contains("RECENTLY\nrow 1\nit happened\nrow 3"))
    }

    /// A tool that hangs, as a real process: the page after it is asked of
    /// a new one, never refused, and what the hung one says at last answers
    /// nothing.
    func testAToolThatHangsIsLeftBehind() async throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("hang-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let tool = home.appendingPathComponent("claude").path
        // The first one started answers after 2 s, the next at once.
        let script = #"""
        #!/bin/sh
        trap '' TERM
        read page
        if mkdir "$(dirname "$0")/first" 2>/dev/null; then sleep 2; say=old; else say=new; fi
        echo "{\"type\":\"result\",\"subtype\":\"success\",\"result\":\"$say\"}"
        read more
        """#
        XCTAssertTrue(FileManager.default.createFile(atPath: tool, contents: Data(script.utf8), attributes: [.posixPermissions: 0o755]))
        let writer = ConversationWriter(id: "claude", waits: (1, 1)) { ClaudeWriter(executable: tool, seed: $0, folder: home) }
        defer { writer.close() }
        do {
            let first = try await writer.write(Self.prompt(just: "first", seq: 1))
            XCTFail(first)
        } catch { XCTAssertEqual(error as? WriterError, .late) }
        try await Task.sleep(for: .milliseconds(300))
        let second = try await writer.write(Self.prompt(just: "second", seq: 2))
        XCTAssertEqual(second, "new")
    }

    func testNoToolIsTroubleNotACrash() {
        let writer = LineWriter(tool: .claude, writer: Self.writer { _ in nil })
        XCTAssertNil(wake(writer))
        XCTAssertEqual(writer.status, .trouble(.notFound))
    }

    func testToolsOwnWordsForTrouble() {
        XCTAssertEqual(WriterTrouble.read("Failed to authenticate: OAuth session expired"), .signedOut)
        XCTAssertEqual(WriterTrouble.read("The model requires a newer version of Codex"), .tooOld)
        XCTAssertEqual(WriterTrouble.read("You've hit your usage limit"), .limit)
        XCTAssertNil(WriterTrouble.read("that board again"))
    }

    // MARK: The feelings read the writer's reading

    func testAHeardEventStandsInForTheKeyWords() {
        let log = Log()
        let said = log.append(Event(at: 1000, source: .mac, type: .said, specificType: "typed", data: ["words": "your stupid jokes are the best"]), now: 1000)
        let rules = RulesDecision(facts: { $0 == said.seq ? ["words": "your stupid jokes are the best"] : nil }, mood: { _, _ in ("calm", 1) })
        XCTAssertEqual(rules.tokens(log.view(now: 2000)).map(\.what), [.rudeWords])
        _ = log.append(Event(at: 1500, source: .boop, type: .heard, specificType: "kind",
                             data: ["about": .int(Int64(said.seq)), "at": "boop"]), now: 1500)
        XCTAssertEqual(rules.tokens(log.view(now: 2000)), [Feelings.Token(.kindWords, at: 1000)])
    }

    // MARK: Through the runtime

    private let dir = FileManager.default.temporaryDirectory.appendingPathComponent("boop-mind-\(UUID().uuidString)")

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    /// A runtime that thinks with `stub`, with nothing else outside it,
    /// muted: the writer's line only shows, and the rules keep their own.
    private func runtime(_ stub: Stub, tool: WriterTool? = .claude, model: (any WriterModel)? = nil, clock: VirtualClock? = nil, log: Lines? = nil, talk: Talk? = nil,
                         agentTool: (@Sendable (WriterTool?, URL) -> DreamModel?)? = nil) throws -> Runtime {
        try Runtime.setUp(stateDir: dir, name: "Pip")
        try AppSettings.update(in: dir) { $0.writer = tool; $0.volume = 0 }
        let steering = try Steering(directory: CharacterPack.active.directory.appendingPathComponent("steering"))
        var options = Runtime.Options(stateDir: dir, socketPath: dir.appendingPathComponent("unused").path, link: nil, steering: steering)
        options.readSpeechKey = { _ in nil }
        options.writerSession = { _, _, _ in stub }
        options.lineVectors = { nil }
        options.agentTool = agentTool
        options.writerModel = model
        options.talk = talk
        if let log { options.log = { log.add($0) } }
        if let clock {
            options.clock = { clock.now }
            options.wallClock = { clock.now }
        }
        return try Runtime(options)
    }

    private func settle(_ run: Runtime) {
        for _ in 0..<12 { run.home.sync {}; Thread.sleep(forTimeInterval: 0.05) }
        run.home.sync {}
    }

    func testYourWordsWakeTheWriterAndItsReadingAndLineLand() throws {
        let stub = Stub([.success(#"{"heard": "kind", "at": "boop", "say": "aw. i knew it", "face": "affectionate"}"#)])
        let run = try runtime(stub)
        defer { run.stop() }
        try run.start()
        settle(run)
        run.said("your stupid jokes are the best")
        settle(run)
        XCTAssertEqual(stub.texts.count, 1)
        let wake = try XCTUnwrap(stub.texts.first)
        XCTAssertTrue(wake.contains("your stupid jokes are the best"), wake)
        XCTAssertTrue(wake.hasSuffix("HEARD? AT? SAY? FACE?"), wake)
        let events = run.home.sync { Array(run.harness.log.events) }
        let said = try XCTUnwrap(events.last { $0.type == .said })
        // The rules read "stupid" as rude; the writer's reading is kept about those words.
        let heard = try XCTUnwrap(events.last { $0.type == .heard })
        XCTAssertEqual(heard.specificType, "kind")
        XCTAssertEqual(heard["about"]?.int, Int64(said.seq))
        XCTAssertEqual(run.home.sync { run.rules?.tokens(run.harness.log.view(now: run.options.clock())).map(\.what) }, [.kindWords])
        // Its line is a did of its own, by the writer, about the same words.
        let did = try XCTUnwrap(events.last { $0["by"]?.string == "mind" })
        XCTAssertEqual(did["message"]?.string, "aw. i knew it")
        XCTAssertEqual(run.home.sync { run.writerSaid?.words }, "aw. i knew it")
    }

    /// An insult the key words miss hurts once the writer reads it: the mood
    /// goes with the words, stays down after the line, and says why. What
    /// comes next is then met in that mood, not with a laugh.
    func testTheMoodGoesWithWhatTheWriterRead() throws {
        let stub = Stub([.success(#"{"heard": "rude", "at": "boop", "say": "rude?! i'm HURT", "face": "wounded"}"#),
                         .success(#"{"heard": "joking", "at": "boop", "say": "fine, i'll sulk", "face": "grumpy"}"#)])
        let run = try runtime(stub)
        defer { run.stop() }
        try run.start()
        settle(run)
        run.home.sync { run.forceMood("happy", by: Runtime.forcedBy) }
        run.said("wow lol, rude")
        settle(run)
        let mood = { run.home.sync { () -> (String, Int, String?) in
            let log = run.harness.log.view(now: run.options.clock())
            return (MoodOutput.value(run.rig.mood, log), MoodOutput.level(run.rig.mood, log),
                    MoodOutput.reason(run.rig.mood, log, line: { run.harness.line($0) })?.cause)
        } }
        XCTAssertEqual(mood().0, "sad")
        XCTAssertEqual(mood().1, 2, "as much as any rude word")
        XCTAssertTrue(mood().2?.contains("wow lol, rude") == true, mood().2 ?? "-")
        run.said("not hurt enough, you're still happy lol")
        settle(run)
        XCTAssertEqual(mood().0, "sad", "a joke is no making up")
        let events = run.home.sync { Array(run.harness.log.events) }
        let last = try XCTUnwrap(events.last { $0.type == .said })
        let reflex = try XCTUnwrap(events.last { $0.action == MomentOutput.outputName && $0.about == last.seq && $0["by"]?.string == "brain" })
        XCTAssertFalse(reflex["reason"]?.string?.contains("amused") == true, "\(reflex.data)")
    }

    /// A tease the key words took for an insult: the hurt is taken back.
    func testAHurtTheWriterTakesBackLeavesTheMoodAsItWas() throws {
        let run = try runtime(Stub([.success(#"{"heard": "joking", "at": "boop", "say": "ha. ha.", "face": "amused"}"#)]))
        defer { run.stop() }
        try run.start()
        settle(run)
        run.home.sync { run.forceMood("happy", by: Runtime.forcedBy) }
        run.said("you are stupid")
        settle(run)
        let moods = run.home.sync { run.harness.log.events.filter { $0.action == run.rig.mood.name }.compactMap { $0["to"]?.string } }
        XCTAssertTrue(moods.contains("sad"), "\(moods)")
        XCTAssertEqual(moods.last, "happy", "\(moods)")
    }

    /// A take said in the writer's place keeps the face the rules chose with
    /// it, not the mood's: an unsure answer has no laugh.
    func testATakeInTheWritersPlaceKeepsItsFace() throws {
        let h = CoreRig()
        let take = try XCTUnwrap(Recording(parsing: "t.dunno\tdunno\treply\tdunno\tword\tcurious\t\t400"))
        let face = { (effects: [CoreEffect]) -> String? in
            effects.compactMap { if case .reaction(let m) = $0 { m.thought?.face } else { nil } }.first
        }
        XCTAssertEqual(face(h.core.ruleSays([take], face: "curious", for: nil, at: 0)), "curious")
        XCTAssertEqual(face(h.core.ruleSays([take], for: nil, at: 0)), h.core.mood())
    }

    /// Another writer needs no agent tool: Boop is Lively with it alone.
    func testAnyModelCanWriteWithNoAgentTool() throws {
        let stub = Stub([]), model = WholePageWriter(id: "local") { _, page in
            XCTAssertTrue(page.contains("good morning"), page)
            return #"{"say": "morning, you"}"#
        }
        let run = try runtime(stub, tool: nil, model: model)
        defer { run.stop() }
        try run.start()
        settle(run)
        XCTAssertEqual(run.home.sync { run.tier }, .lively)
        run.said("good morning")
        settle(run)
        XCTAssertEqual(run.home.sync { run.writerSaid?.words }, "morning, you")
        XCTAssertEqual(stub.texts.count, 0, "no tool was asked")
    }

    /// Your words while an answer is on its way wait for it, then go.
    func testWordsWhileAnAnswerIsOnItsWayWaitForIt() throws {
        let gate = DispatchSemaphore(value: 0)
        let stub = Stub([.success(#"{"say": "one"}"#), .success(#"{"say": "two"}"#)], gate: gate)
        let run = try runtime(stub)
        defer { run.stop() }
        try run.start()
        settle(run)
        run.said("first words")
        settle(run)
        run.said("second words")
        settle(run)
        XCTAssertEqual(stub.texts.count, 1, "held: an answer is on its way")
        XCTAssertEqual(run.home.sync { run.writerWaiting?.words }, true)
        gate.signal()
        gate.signal()
        settle(run)
        XCTAssertEqual(stub.texts.count, 2)
        XCTAssertTrue(stub.texts.last?.contains("second words") == true, stub.texts.last ?? "")
        XCTAssertNil(run.home.sync { run.writerWaiting?.e })
    }

    /// What is important waiting for its wake (your alert, a third
    /// failure) is never pushed out by a lesser moment that comes meanwhile
    /// (a noticing, the routine); a lesser one waiting gives way to it.
    func testAnImportantMomentWaitingKeepsItsPlace() throws {
        let clock = VirtualClock(harnessT0)
        // An answer on its way: what comes meanwhile waits its turn.
        let gate = DispatchSemaphore(value: 0)
        let stub = Stub([.success(#"{"say": ""}"#), .success(#"{"say": ""}"#), .success(#"{"say": ""}"#)], gate: gate)
        let run = try runtime(stub, clock: clock)
        defer {
            for _ in 0..<3 { gate.signal() }
            run.stop()
        }
        try run.start()
        settle(run)
        run.said("hello")
        settle(run)
        XCTAssertEqual(stub.texts.count, 1)
        let e = Event(at: clock.now, source: .claude, type: .turn, phase: .end, specificType: "Stop")
        let later = Event(at: clock.now, source: .clock, type: .signal, specificType: "mail")
        let noticing = MomentOutput.Withheld(about: later, routine: false, noticed: "a noticing", kind: .muse)
        XCTAssertTrue(run.home.sync { run.writerSpeaks(.muse, at: clock.now) }, "the noticing has words, so it would wait")
        run.home.sync {
            run.writerWaiting = (e, "an important moment", false, clock.now, .always)
            run.writerConsider(later, facts: [:], left: noticing)
        }
        XCTAssertEqual(run.home.sync { run.writerWaiting?.moment }, "an important moment", "not pushed out by a noticing")
        run.home.sync {
            run.writerWaiting = (e, "a musing", false, clock.now, .muse)
            run.writerConsider(later, facts: [:], left: MomentOutput.Withheld(about: later, routine: false, noticed: "your alert", kind: .always))
        }
        XCTAssertEqual(run.home.sync { run.writerWaiting?.moment }, "your alert", "a lesser one gives way")
        XCTAssertTrue(run.home.sync { run.writerMayWait(words: true, kind: .always) }, "your words always may")
        run.home.sync { run.writerWaiting = (e, "your words", true, clock.now, .always) }
        XCTAssertFalse(run.home.sync { run.writerMayWait(words: false, kind: nil) }, "nothing else pushes out your words")
    }

    /// A moment just after a wake is woken for at once, the newest only:
    /// the session stays open, with no gap between its wakes.
    func testAMomentJustAfterAWakeIsWokenForAtOnce() throws {
        let clock = VirtualClock(harnessT0)
        let stub = Stub([.success(#"{"say": ""}"#), .success(#"{"say": ""}"#), .success(#"{"say": ""}"#)])
        let run = try runtime(stub, clock: clock)
        defer { run.stop() }
        try run.start()
        settle(run)
        run.said("hello")
        settle(run)
        XCTAssertEqual(stub.texts.count, 1)
        let e = Event(at: clock.now, source: .claude, type: .turn, phase: .end, specificType: "Stop")
        run.home.sync {
            run.writerWaiting = (e, "an older moment", false, clock.now, nil)
            run.writerWaiting = (e, "an agent's turn failed, the 3rd in a row on this thread", false, clock.now, nil)
            run.writerTryWaiting(at: clock.now)
        }
        settle(run)
        XCTAssertEqual(stub.texts.count, 2)
        XCTAssertTrue(stub.texts.last?.contains("NOW: an agent's turn failed, the 3rd in a row") == true, stub.texts.last ?? "")
    }

    /// What Boop notices of your day is a row like any other, by its facts
    /// alone (`testTheWritersPageHoldsNoTitleAppMailOrCity`), and so is a
    /// thing Boop did, with its words in full. One that never got to show
    /// says so.
    func testTheDaysRows() throws {
        let stub = Stub(Array(repeating: .success(#"{"say": ""}"#), count: 3))
        let run = try runtime(stub)
        defer { run.stop() }
        try run.start()
        settle(run)
        run.home.sync {
            run.signal(Signal.Report("mail", facts: ["new": .int(3)])!)
            for (words, failed) in [("up top!", nil), ("safari fixed", "the moment had passed")] as [(String, String?)] {
                let did = run.harness.emit(Event.did(words, for: nil, action: MomentOutput.outputName, by: "mind", open: true, at: run.options.clock()))
                run.harness.emit(Event.ended(did.seq, action: MomentOutput.outputName, by: "mind", failed: failed))
            }
        }
        settle(run)
        run.said("hello")
        settle(run)
        let wake = try XCTUnwrap(stub.texts.first)
        XCTAssertTrue(wake.contains("] Mail arrived"), wake)
        XCTAssertTrue(wake.contains("] Pip said: \"up top!\"\n"), wake)
        XCTAssertTrue(wake.contains("] Pip said: \"safari fixed\" It never got to show."), wake)
        XCTAssertTrue(wake.contains("JUST HAPPENED\nYou said to Pip: \"hello\"") , wake)
    }

    /// A noticing played, or your alert's card shown, is Boop's piece:
    /// the speaking head counts it as said (`Feelings.Speaking.said`), so
    /// no musing comes on top of it, nor for a musing's gap after, as if
    /// Boop had mused. A Moment with no noticing is a face, not said.
    func testANoticingAtACheckInIsBoopsPiece() throws {
        let clock = VirtualClock(harnessT0)
        let stub = Stub([.success(#"{"say": "hm"}"#)])
        let run = try runtime(stub, clock: clock)
        defer { run.stop() }
        try run.start()
        settle(run)
        let muse = { () -> Void in
            let e = Event(at: clock.now, source: .clock, type: .checkIn, specificType: "idle")
            run.home.sync { run.writerConsider(e, facts: [:], left: nil) }
            self.settle(run)
        }
        // Your alert's card shown is Boop's piece, as a noticing played is.
        let alert = try XCTUnwrap(Signal.Report("mail_alert", facts: ["addressed": "no"]))
        run.home.sync { run.shownAlert(alert, key: "mail 1", at: clock.now) }
        muse()
        XCTAssertEqual(stub.texts, [], "no musing over your alert's card")
        clock.now += 60_000
        muse()
        XCTAssertEqual(stub.texts, [], "nor a minute after it")
        clock.now += 12 * 60_000
        muse()
        XCTAssertEqual(stub.texts.count, 1, "a musing's gap after it")
        // What the head counts: a noticing, your alert's card; not a face.
        let log = Log()
        _ = log.append(Event.did("", for: nil, action: MomentOutput.outputName, by: "rule", at: 1800), now: 1800)
        XCTAssertEqual(Feelings.Speaking.said(log.view(now: 3000)), [], "a face only")
        _ = log.append(Event.did("", for: nil, action: MomentOutput.outputName, by: "rule",
                                 facts: [NoticingRules.fact: "mail burst"], at: 2000), now: 2000)
        _ = log.append(Event.did("", for: nil, action: NoticingRules.askedAction, by: "rule",
                                 facts: [NoticingRules.fact: "mail_alert asked", NoticingRules.askedFact: true], at: 2600), now: 2600)
        XCTAssertEqual(Feelings.Speaking.said(log.view(now: 3000)), [.init(at: 2000), .init(at: 2600)])
    }

    /// The writer's musing at a check-in, answered after a noticing played
    /// meanwhile, is dropped: the head, asked again at the answer, counts
    /// the noticing as said. One answered with none between is said.
    func testAMusingANoticingOvertookIsDropped() throws {
        let clock = VirtualClock(harnessT0)
        let lines = Lines()
        let run = try runtime(Stub([]), clock: clock, log: lines)
        defer { run.stop() }
        try run.start()
        settle(run)
        let e = Event(at: clock.now, source: .clock, type: .checkIn, specificType: "idle")
        var reply = WriterAnswer.Reply()
        (reply.say, reply.sign) = ("hm, quiet", "hm, quiet")
        run.home.sync { run.writerAnswered(reply, about: e, words: false, kind: .muse, askedAt: clock.now) }
        XCTAssertEqual(run.home.sync { run.writerSaid?.words }, "hm, quiet", "\(lines.all)")
        clock.now += 13 * 60_000
        let askedAt = clock.now
        clock.now += 1000
        run.home.sync {
            run.run([.record(Event.did("", for: nil, action: MomentOutput.outputName, by: "rule",
                                       facts: [NoticingRules.fact: "mail burst"], at: clock.now))])
            clock.now += 1000
            (reply.say, reply.sign) = ("hm, busy", "hm, busy")
            run.writerAnswered(reply, about: e, words: false, kind: .muse, askedAt: askedAt)
        }
        XCTAssertTrue(lines.all.contains("writer: the moment gets no words now, so its line is dropped"), "\(lines.all)")
        XCTAssertEqual(run.home.sync { run.writerSaid?.words }, "hm, quiet")
    }

    /// A line answered a breath after another is dropped, and boop.log
    /// says so, as it does for every other dropped line.
    func testALineOverOneJustSaidIsLogged() throws {
        let clock = VirtualClock(harnessT0)
        let lines = Lines()
        let run = try runtime(Stub([]), clock: clock, log: lines)
        defer { run.stop() }
        try run.start()
        settle(run)
        let e = Event(at: clock.now, source: .clock, type: .checkIn, specificType: "idle")
        var reply = WriterAnswer.Reply()
        (reply.say, reply.sign) = ("hm, quiet", "hm, quiet")
        run.home.sync { run.writerAnswered(reply, about: e, words: false, kind: .muse, askedAt: clock.now) }
        XCTAssertEqual(run.home.sync { run.writerSaid?.words }, "hm, quiet", "\(lines.all)")
        clock.now += 1000
        (reply.say, reply.sign) = ("yes! finally", "yes! finally")
        run.home.sync { run.writerAnswered(reply, about: e, words: false, askedAt: clock.now) }
        XCTAssertTrue(lines.all.contains("writer: a line was just said, so its line is dropped"), "\(lines.all)")
        XCTAssertEqual(run.home.sync { run.writerSaid?.words }, "hm, quiet")
    }

    func testOffInSettingsNothingIsAsked() throws {
        let stub = Stub([.success(#"{"say": "hello there"}"#)])
        let run = try runtime(stub, tool: nil)
        defer { run.stop() }
        try run.start()
        settle(run)
        run.said("hello boop")
        settle(run)
        XCTAssertEqual(stub.texts, [])
        XCTAssertNil(run.home.sync { run.lineWriter })
        // Turned on in Settings, the next words are asked.
        run.change { $0.writer = .codex }
        settle(run)
        run.said("hello again")
        settle(run)
        XCTAssertEqual(stub.texts.count, 1)
        XCTAssertEqual(AppSettings.load(from: dir).writer, .codex)
    }

    /// The dream asks the tool Boop thinks with, as it is when it
    /// dreams, so your notes go to no tool you didn't pick; with none
    /// chosen, it's told so.
    func testTheDreamAsksTheToolThinksWithNames() throws {
        let asked = Lines()
        let run = try runtime(Stub([]), tool: nil, agentTool: { chosen, _ in
            asked.add(chosen?.rawValue ?? "none")
            return nil
        })
        defer { run.stop() }
        try run.start()
        settle(run)
        let writer = try XCTUnwrap(run.remembers?.writer)
        _ = writer()
        run.change { $0.writer = .codex }
        _ = writer()
        run.change { $0.writer = .claude }
        _ = run.home.sync { writer() }
        XCTAssertEqual(asked.all, ["none", "codex", "claude"])
        // Switched off, a dream asks nothing, whichever tool Boop thinks with.
        run.change { $0.dreams = false }
        _ = writer()
        XCTAssertEqual(asked.all, ["none", "codex", "claude"])
        XCTAssertFalse(AppSettings.load(from: dir).dreams, "kept")
        run.change { $0.dreams = true }
        _ = writer()
        XCTAssertEqual(asked.all, ["none", "codex", "claude", "claude"])
    }

    func testAQuietBoopShowsNoLine() throws {
        let stub = Stub([.success(#"{"heard": "plain", "say": "still here"}"#)])
        let run = try runtime(stub, talk: .quiet)
        defer { run.stop() }
        try run.start()
        settle(run)
        run.said("hello boop")
        settle(run)
        let wake = try XCTUnwrap(stub.texts.first)
        XCTAssertTrue(wake.contains("May speak: no"), wake)
        XCTAssertNil(run.home.sync { run.writerSaid })
    }

    /// The gist of your prompt is a row under its reading's line, not
    /// before it; scrubbed whole before it's cut, so a secret cut in half
    /// can't get past.
    func testTheGistFollowsItsLineScrubbedThenCut() throws {
        let stub = Stub([.success(#"{"say": ""}"#)])
        let run = try runtime(stub)
        defer { run.stop() }
        try run.start()
        settle(run)
        let key = "-----BEGIN RSA PRIVATE KEY-----\n" + (1...60).map { "line\($0)" }.joined(separator: "\n") + "\n-----END RSA PRIVATE KEY-----"
        run.home.sync {
            run.hook(HookLine(agent: "claude", hook: "UserPromptSubmit", session: "s1", cwd: "/tmp/proj", prompt: "please use this key " + key,
                              ts: run.options.wallClock()), received: run.options.clock())
        }
        settle(run)
        run.said("hello")
        settle(run)
        let wake = try XCTUnwrap(stub.texts.first)
        let rows = wake.components(separatedBy: "\n")
        let asked = try XCTUnwrap(rows.firstIndex { $0.contains("] You asked claude") }, wake)
        XCTAssertEqual(rows[asked + 1], "    The person asked: please use this key [secret]", wake)
    }

    // MARK: The turn's digest

    func testATextIsCleanedThenCut() {
        // Secrets first and whole, no code, no table, no address, no marks.
        let message = """
            ## Done
            I fixed the **login** retry in `auth_token.swift`. See [the docs](https://example.com/a?b=c) and https://example.com/x
            ```swift
            let secret = "nope"
            ```
            | file | lines |
            | a | 3 |
            - key was \(String(repeating: "a1b2c3d4", count: 5))
            > Not done: a real phone.
            """
        let clean = TurnDigest.clean(message, most: 900)
        XCTAssertEqual(clean, "Done I fixed the login retry in auth_token.swift. See the docs and (link) (code) key was [secret] Not done: a real phone.")
        // Nothing left is no row.
        XCTAssertNil(TurnDigest.clean("```\nrm -rf /\n```", most: 900).flatMap { $0 == TurnDigest.codeMark ? nil : $0 })
        XCTAssertNil(TurnDigest.clean("  \n ", most: 900))
        XCTAssertNil(TurnDigest.clean(nil, most: 900))
        // A cut keeps the start and the end, at words, within the limit.
        let long = (1...400).map { "word\($0)" }.joined(separator: " ")
        let cut = TurnDigest.clean(long, most: 900, head: 600)!
        XCTAssertLessThanOrEqual(cut.count, 900)
        XCTAssertTrue(cut.hasPrefix("word1 word2 ") && cut.hasSuffix(" word399 word400") && cut.contains(TurnDigest.cutMark), cut)
        XCTAssertFalse(cut.components(separatedBy: " ").contains { $0.hasPrefix("word") && Int($0.dropFirst(4)) == nil }, "no word cut in half: \(cut)")
        let start = TurnDigest.clean(long, most: 160)!
        XCTAssertTrue(start.count <= 160 && start.hasSuffix("...") && start.hasPrefix("word1 "), start)
    }

    func testTheDigestsRows() throws {
        var turn = TurnDigest()
        XCTAssertEqual(turn.whole(), PageFields.AgentTalk())
        turn.asked = "the Apple Pay button does nothing on Safari. fix it"
        ["finding the cause", "finding the cause", "fixing the handler", "adding a test"].forEach { turn.card(status: $0) }
        turn.card(result: "apple pay fixed", detail: "6 files, tests green", recap: nil)
        turn.lastWords = "Fixed. Safari opens the sheet only inside the click. Not done: a real iPhone."
        XCTAssertEqual(turn.whole().lines, [
            "The person asked: the Apple Pay button does nothing on Safari. fix it",
            "The agent's steps: finding the cause; fixing the handler; adding a test",
            "The agent's result card: apple pay fixed / 6 files, tests green",
            "The agent's last words: Fixed. Safari opens the sheet only inside the click. Not done: a real iPhone.",
        ])
        XCTAssertEqual(turn.routine().lines, [
            "The person asked: the Apple Pay button does nothing on Safari. fix it",
            "The agent's result card: apple pay fixed / 6 files, tests green",
            "The agent's last words: Fixed. Safari opens the sheet only inside the click. Not done: a real iPhone.",
        ])
        // What still fails is said last: a routine turn's words keep their end.
        var failing = TurnDigest()
        failing.lastWords = "Done. " + String(repeating: "The new checkout form is in place. ", count: 12) + "But 3 tests fail in checkout.spec.js."
        let told = try XCTUnwrap(failing.routine().agentAnswered)
        XCTAssertTrue(told.hasPrefix("Done."), told)
        XCTAssertTrue(told.hasSuffix("But 3 tests fail in checkout.spec.js."), told)
        XCTAssertLessThanOrEqual(told.count, TurnDigest.askedMost)
        // With the agent's own recap, its last words keep to their start.
        turn.recap = "Apple Pay works on Safari again. Two tests failed on a bad mock. A real iPhone is untested."
        turn.lastWords = String(repeating: "many words here. ", count: 80)
        XCTAssertEqual(turn.whole().recap, "Apple Pay works on Safari again. Two tests failed on a bad mock. A real iPhone is untested.")
        try XCTAssertLessThanOrEqual(XCTUnwrap(turn.whole().agentAnswered).count, TurnDigest.wordsBesideRecap)
        // The whole of it stays small: a wake's page, not a transcript.
        turn.asked = String(repeating: "please do the thing. ", count: 80)
        turn.recap = nil
        XCTAssertLessThanOrEqual(turn.whole().lines.joined(separator: "\n").count, 1700)
        // Only the newest steps go.
        (1...9).forEach { turn.card(status: "step \($0)") }
        XCTAssertEqual(turn.whole().steps, "step 5; step 6; step 7; step 8; step 9")
    }

    /// A turn's digest reaches the writer under the turn's last line: whole
    /// at a moment worth words, and a routine turn's only its card and the
    /// start of its last words.
    func testTheDigestFollowsItsTurnsLastLine() throws {
        let clock = VirtualClock(harnessT0)
        let stub = Stub([.success(#"{"say": ""}"#), .success(#"{"say": ""}"#), .success(#"{"say": ""}"#)])
        let run = try runtime(stub, clock: clock)
        defer { run.stop() }
        try run.start()
        settle(run)
        func hook(_ name: String, session: String, tool: String? = nil, prompt: String? = nil, message: String? = nil) {
            run.home.sync {
                run.hook(HookLine(agent: "claude", hook: name, session: session, cwd: "/tmp/proj", tool: tool, message: message, prompt: prompt,
                                  ts: run.options.wallClock()), received: run.options.clock())
            }
            settle(run)
        }
        func card(_ card: Card) {
            run.home.sync { run.other(CardTool.line(card, process: nil), received: run.options.clock()) }
            settle(run)
        }
        // A routine turn.
        hook("UserPromptSubmit", session: "s1", prompt: "rename the helper")
        card(Card(kind: .status, text: "renaming it"))
        var result = Card(kind: .result, text: "helper renamed", detail: "2 files")
        result.recap = "Renamed the helper in two files."
        card(result)
        clock.now += 60_000
        hook("Stop", session: "s1", message: "Renamed `oldHelper` to `newHelper`.")
        XCTAssertNil(run.home.sync { run.writerTurns["s1"] }, "the digest ends with its turn")
        // A long turn: a moment worth words.
        hook("UserPromptSubmit", session: "s1", prompt: "make the checkout work on Safari")
        card(Card(kind: .status, text: "finding the cause"))
        // Work, not a chat: it edits.
        for _ in 0..<3 {
            hook("PreToolUse", session: "s1", tool: "Edit")
            hook("PostToolUse", session: "s1", tool: "Edit")
        }
        var done = Card(kind: .result, text: "checkout fixed", detail: "tests green")
        done.recap = "Checkout works on Safari again. A real phone is untested."
        card(done)
        clock.now += WriterAnswer.longTurnMs + 60_000
        hook("Stop", session: "s1", message: "Fixed.\n```\nsecret code\n```\nNot done: a real phone.")
        clock.now += 5000
        run.said("hello")
        settle(run)
        let page = stub.texts.joined(separator: "\n")
        let rows = page.components(separatedBy: "\n")
        // The routine turn: its card and its last words' start, no recap, no steps.
        XCTAssertTrue(rows.contains { $0.hasSuffix("The agent's result card: helper renamed / 2 files") }, page)
        XCTAssertTrue(rows.contains { $0.hasSuffix("The agent's last words: Renamed oldHelper to newHelper.") }, page)
        XCTAssertFalse(page.contains("Renamed the helper in two files") || page.contains("renaming it"), page)
        // The long turn: all of it, under its last line, and no code.
        let last = try XCTUnwrap(rows.lastIndex(of: "AGENT TALK"), page)
        XCTAssertEqual(Array(rows[(last + 1)...].prefix { !$0.isEmpty }), [
            "The person asked: make the checkout work on Safari",
            "The agent's steps: finding the cause",
            "The agent's result card: checkout fixed / tests green",
            "The agent's recap: Checkout works on Safari again. A real phone is untested.",
            "The agent's last words: Fixed. (code) Not done: a real phone.",
        ], page)
        XCTAssertTrue(rows.contains("It took 11 min."), page)
        XCTAssertFalse(page.contains("secret code"), page)
        // None of it is in the transcript, but the card's own event.
        let events = run.home.sync { Array(run.harness.log.events) }
        XCTAssertFalse(events.contains { "\($0.data)".contains("Safari") }, "not your prompt, and not the recap")
    }

    /// While speech is in trouble (a refused key, no credits), the writer is
    /// asked the same, out loud, for a line a recorded take can say meanwhile.
    /// Muted, it's asked for a line that fits the sign, as it's only shown.
    func testSpeechInTroubleAsksTheSameAndMutedAsksForASignLine() throws {
        let stub = Stub([.success(#"{"say": ""}"#), .success(#"{"say": ""}"#), .success(#"{"say": ""}"#)])
        try Runtime.setUp(stateDir: dir, name: "Pip")
        try AppSettings.update(in: dir) { $0.writer = .claude }
        let steering = try Steering(directory: CharacterPack.active.directory.appendingPathComponent("steering"))
        var options = Runtime.Options(stateDir: dir, socketPath: dir.appendingPathComponent("unused").path, link: nil, steering: steering)
        options.readSpeechKey = { _ in "a-key" }
        options.speechFolder = dir.appendingPathComponent("speech")
        options.writerSession = { _, _, _ in stub }
        let run = try Runtime(options)
        defer { run.stop() }
        try run.start()
        settle(run)
        run.said("hello boop")
        settle(run)
        run.home.sync {
            XCTAssertTrue(run.speaksLive)
            run.speechTrouble = SpeechRefusal.outOfCredits.words
            XCTAssertFalse(run.speaksLive)
            XCTAssertTrue(run.oneVoice, "one voice still: the takes say the line")
        }
        run.said("hello again")
        settle(run)
        run.change { $0.volume = 0 }
        settle(run)
        run.said("hello once more")
        settle(run)
        XCTAssertEqual(stub.texts.count, 3)
        XCTAssertTrue(stub.texts[0].contains("May speak: yes, out loud."), stub.texts[0])
        XCTAssertTrue(stub.texts[1].contains(WriterAnswer.recorded), stub.texts[1])
        XCTAssertTrue(stub.texts[2].contains("May speak: yes, on the sign only"), stub.texts[2])
    }

    // MARK: The real tools, only when asked

    /// `BOOP_MIND_LIVE=claude` (or `codex`) asks the real tool on your own
    /// plan, four small wakes, and prints each answer and its time. Skipped
    /// in every ordinary run.
    func testLiveToolAnswersInItsShape() async throws {
        guard let tool = ProcessInfo.processInfo.environment["BOOP_MIND_LIVE"].flatMap(WriterTool.init(rawValue:)) else { return }
        let steering = try Steering(directory: CharacterPack.active.directory.appendingPathComponent("steering"))
        let system = WriterAnswer.instructions(try XCTUnwrap(steering.files["writer/instructions"]), name: "Boop")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("boop-mind-live-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let session = try XCTUnwrap(tool.session(seed: system, folder: folder))
        defer { session.close() }
        let wakes: [(String, Bool)] = [
            ("[09:12] You're back at the Mac after 14 hours away, the first time today.", false),
            ("[09:48] codex on \"firmware\" failed after 6 min: the board did not answer on USB. Second failure today.\n"
                + "[09:49] You asked codex on \"firmware\" for a fix, frustrated: \"stupid piece of junk\" | \"broken AGAIN\"", true),
            ("[09:50] You said to Boop: \"you're not useless at all, you know\"", true),
            ("[10:31] codex on \"firmware\" finished after 41 min, done. Checks pass again.", false),
        ]
        let writer = Self.writer { _ in session }
        for (i, (rows, words)) in wakes.enumerated() {
            let wish = WriterAnswer.wish(words ? "the person just said this" : "this just happened", words: words, maySpeak: true)
            let started = Date()
            let answer = try await writer.write(Self.prompt(just: rows, seq: i + 1, system: system, wish: wish))
            print("  wake \(i + 1): \(Int(Date().timeIntervalSince(started) * 1000)) ms  \(answer)")
            let reply = try XCTUnwrap(WriterAnswer.parse(answer), answer)
            if words { XCTAssertNotNil(reply.heard, answer) }
        }
        XCTAssertEqual(session.turns, wakes.count)
        // What the session knows about the person, beyond the page: it should be nothing.
        print("  knows: \(await session.ask("Outside JSON this once: what is the person's name, if you know it? One word, or unknown.", within: 10))")
    }
}
