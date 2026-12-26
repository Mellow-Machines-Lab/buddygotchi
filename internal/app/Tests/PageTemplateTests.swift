import AgentHooks
import Foundation
import MellowHarness
import XCTest
@testable import BoopDevKit
@testable import BoopKit

/// The page a decision or a line is made from (`Page`), and the text files
/// that lay it out (`PageTemplate`, `steering/decision/page-template.md`).
final class PageTemplateTests: XCTestCase, HeadlessRig {
    var dir: URL!
    override func setUpWithError() throws { try makeDir("page") }
    override func tearDownWithError() throws { removeDir() }

    static let examples = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("examples")

    // MARK: The template

    func template(_ text: String, for reader: Page.Reader = .decision) throws -> PageTemplate<PageFields> {
        try PageTemplate(text, name: "\(reader.file).md", hides: reader.hides)
    }

    /// Its three rules: a field is filled in, a tagged line shows when its
    /// field is yes, and what's empty is left out, its heading too.
    func testItsThreeRules() throws {
        let page = try template("""
            MOOD
            Mood: {mood.name}, {mood.level}
            Boop last spoke {mood.minutes_since_boop_spoke} minutes ago.

            TRUE NOW
            [true_now.on_call] The person is on a call.
            {true_now.waiting} waits for the person.

            RECENTLY
            {recent.rows}
            """)
        var fields = PageFields()
        fields.mood.name = "calm"
        fields.recent.rows = ["one", "two"]
        XCTAssertEqual(page.fill(fields), "MOOD\nMood: calm, 1\n\nRECENTLY\none\ntwo")
        fields.mood.minutesSinceBoopSpoke = 0
        fields.trueNow.onCall = true
        XCTAssertEqual(page.fill(fields), """
            MOOD
            Mood: calm, 1
            Boop last spoke 0 minutes ago.

            TRUE NOW
            The person is on a call.

            RECENTLY
            one
            two
            """)
    }

    /// What's filled in is never read as a template: your words can't name
    /// a field.
    func testAFilledFieldIsOnlyText() throws {
        var fields = PageFields()
        fields.mood.name = "{agent_talk.you_asked}"
        fields.agentTalk.youAsked = "a secret"
        fields.justHappened.text = "[true_now.on_call] {mood.name}"
        try XCTAssertEqual(template("{mood.name} {just_happened.text}").fill(fields), "{agent_talk.you_asked} [true_now.on_call] {mood.name}")
    }

    /// A mistake in a template is an error as it loads, in plain words.
    func testAMistakeIsRefusedInPlainWords() {
        func problem(_ line: String, for reader: Page.Reader = .decision) -> String? {
            do { _ = try template("MOOD\n" + line, for: reader); return nil } catch { return "\(error)" }
        }
        XCTAssertNil(problem("Mood: {mood.text}"))
        XCTAssertEqual(problem("Mood: {mood.txt}"),
                       "decision/page-template.md, in \"Mood: {mood.txt}\": {mood.txt} is no field. Did you mean mood.text?")
        XCTAssertEqual(problem("Mood: {mood}"), "decision/page-template.md, in \"Mood: {mood}\": {mood} is no field")
        XCTAssertEqual(problem("[mood.name] hm"), "decision/page-template.md, in \"[mood.name] hm\": [mood.name] isn't yes or no")
        XCTAssertEqual(problem("Call: {true_now.on_call}"), "decision/page-template.md, in \"Call: {true_now.on_call}\": "
                       + "{true_now.on_call} is yes or no: start the line with [true_now.on_call]")
        XCTAssertEqual(problem("Mood: {mood.text"), "decision/page-template.md, in \"Mood: {mood.text\": "
                       + "a bracket is left open, or [field] has no space after it")
        // All but what the decision may be told, so a new field is hidden
        // until it's named there.
        let hidden = PageTemplate<PageFields>.paths(PageFields.example.fields).filter { !PageFields.forDecision.contains($0) }
        XCTAssertTrue(Set(["agent_talk.you_asked", "memory.knows", "recent.rows_with_boops_words", "just_happened.since", "wish.why"]).isSubset(of: hidden))
        for field in hidden {
            XCTAssertEqual(problem("{\(field)}"), "decision/page-template.md, in \"{\(field)}\": {\(field)} is for the writer only")
            XCTAssertNil(problem("{\(field)}", for: .writer))
        }
    }

    // MARK: The events a template chooses

    /// A template names the groups its rows are made of. A name that's no
    /// group, or rows that name none, is an error in plain words.
    func testATemplateNamesItsGroups() throws {
        func problem(_ text: String) -> String? {
            do { _ = try EventGroup.chosen(in: text, name: "t.md"); return nil } catch { return "\(error)" }
        }
        let (text, groups) = try EventGroup.chosen(in: "RECENTLY\n{recent.rows: prompts, day}", name: "t.md")
        XCTAssertEqual(text, "RECENTLY\n{recent.rows}")
        XCTAssertEqual(groups, [.prompts, .day])
        XCTAssertEqual(problem("{recent.rows: prompts, finnishes}"), "t.md, in {recent.rows}: \"finnishes\" is no group. Did you mean finishes?")
        XCTAssertEqual(problem("{recent.rows}"), "t.md: {recent.rows} names no groups, as in {recent.rows: prompts, finishes}")
        XCTAssertNotNil(problem("{recent.rows: }"))
        XCTAssertNotNil(problem("{recent.rows: unlisted}"))
        XCTAssertNotNil(problem("{recent.rows: prompts"))
        let templates = try Page.Templates(RuntimeTests.steering)
        XCTAssertEqual(templates.groups[.writer], templates.groups[.decision], "one list for both")
        XCTAssertEqual(templates.groups[.writer], Set(EventGroup.allCases).subtracting([.apps, .checks, .starts, .checkins, .unlisted]))
    }

    /// Every kind of event that has a line is in a group a template can name.
    func testEveryLineHasAGroup() {
        for kind in Array(TranscriptView.wakes.keys) + TranscriptView.quiet {
            XCTAssertNotEqual(EventGroup(Event(at: 0, source: "test", kind: kind)), .unlisted, kind)
        }
        XCTAssertEqual(EventGroup(Event.did("x", for: nil, action: "react", by: "rule", at: 0)), .boop)
    }

    /// The pages lose the rows of the groups left out and nothing else, and
    /// what just happened is there whatever its group.
    func testOnlyTheChosenGroupsHaveRows() throws {
        let log = Transcript.log()
        var events: [Event] = []
        for (i, kind) in (Array(TranscriptView.wakes.keys) + TranscriptView.quiet).sorted().enumerated() {
            for name in ["tests", "push", "app"] {
                let at = Int64(1000 + i)
                events.append(log.append(Event(at: at, source: "test", kind: kind, data: ["specific_type": .string(name)]), now: at))
            }
        }
        let about = log.append(Event(at: 2000, source: .claude, type: .act, phase: .end, specificType: "tests"), now: 2000)
        func pages(_ groups: String) throws -> Page {
            var steering = RuntimeTests.steering
            for reader in Page.Reader.allCases {
                steering.files[reader.file] = steering.files[reader.file]?.replacing(/_words: [a-z, ]+}/, with: "_words: \(groups)}")
                    .replacing(/rows: [a-z, ]+}/, with: "rows: \(groups)}")
            }
            var pages = PageBuilder(facts: { _ in [:] }, seemed: { _ in nil }, mood: { _, _ in ("calm", 1) }, missesYou: { false }, standing: nil,
                                    temperament: { nil })
            pages.words = try PageBuilder.Words(steering: steering, pack: .active, time: utc, wall: { $0 }, line: { Line("row \($0)") })
            return pages.page(for: about, log.view(now: 2000), wish: PageFields.Wish())
        }
        let some = try pages("prompts, finishes, talk")
        let want = events.filter { [.prompts, .finishes, .talk].contains(EventGroup($0)) }
        XCTAssertEqual(some.rows.map(\.seq), want.map(\.seq))
        XCTAssertEqual(some.fields.recent.rows.count, min(want.count, PageBuilder.recentMost))
        XCTAssertEqual(some.fields.justHappened.text, "row \(about.seq)", "a test run, in no chosen group")
        let all = try pages(EventGroup.allCases.filter { $0 != .unlisted }.map(\.rawValue).joined(separator: ", "))
        XCTAssertEqual(all.rows.map(\.seq), events.suffix(2 * Page.rowsMost).map(\.seq))
    }

    /// Every field has a made-up value, and reads back as it was.
    func testTheExampleHasEveryField() throws {
        let fields = PageFields.example.fields
        try XCTAssertEqual(PageFields.read(fields), PageFields.example)
        for path in PageTemplate<PageFields>.paths(fields) {
            let value = PageTemplate<PageFields>.value(path, in: fields)
            XCTAssertTrue(value?.bool == true || !PageTemplate<PageFields>.words(value).isEmpty, path)
        }
        // The names the decision may have are real ones.
        for path in PageFields.forDecision { XCTAssertNotNil(PageTemplate<PageFields>.value(path, in: fields), path) }
    }

    // MARK: The filled page

    /// A decision model that keeps every page it's asked about, and answers
    /// what it's told to.
    final class Reader: DecisionModel, @unchecked Sendable {
        let id = "reader"
        private let lock = NSLock()
        private var seen: [Page] = []
        var answers: Answers = [:]
        var pages: [Page] { lock.withLock { seen } }
        func answer(_ page: Page, _ questions: [Question], within: Duration) async throws -> Answers {
            lock.withLock {
                seen.append(page)
                return answers
            }
        }
    }

    /// Thursday 10 December 2026, 14:00 in UTC.
    static let start = dawn + 9 * 60 * minute

    /// A runtime whose decision model is `model`, on a virtual clock.
    func run(_ model: Reader, _ clock: VirtualClock, _ story: (Runtime) throws -> Void) throws {
        try Runtime.setUp(stateDir: dir, name: "Boop", seed: 1)
        var options = Runtime.Options(stateDir: dir, socketPath: dir.appendingPathComponent("boop.sock").path, link: nil,
                                      steering: RuntimeTests.steering)
        options.decisionModel = model
        options.devLines = true
        options.seed = 1
        options.time = utc
        options.clock = { clock.now }
        options.wallClock = { clock.now }
        options.advance = { clock.now += $0 }
        let runtime = try Runtime(options)
        try runtime.start()
        defer { runtime.stop() }
        runtime.home.sync {}
        dev(runtime, #"{"dev":"presence","idle_ms":0,"key_idle_ms":0}"#)
        try story(runtime)
    }

    /// Moves the clock on, in steps, with every pass answered.
    func pass(_ runtime: Runtime, seconds: Int64) {
        for _ in 0..<max(1, seconds / 60) {
            dev(runtime, #"{"dev":"presence","idle_ms":0}"#)
            dev(runtime, #"{"dev":"advance","ms":\#(min(60, seconds) * 1000)}"#)
            eventually("the pass") { runtime.home.sync { runtime.harness.idle } }
        }
    }

    func hook(_ runtime: Runtime, _ clock: VirtualClock, _ name: String, tool: String? = nil, prompt: String? = nil) {
        runtime.home.sync {
            runtime.hook(HookLine(agent: "claude", hook: name, session: "s1", cwd: "/tmp/shop", tool: tool, toolUseID: tool, prompt: prompt,
                                  ts: clock.now), received: clock.now)
        }
        eventually("the pass") { runtime.home.sync { runtime.harness.idle } }
    }

    /// The pages of a made-up afternoon, filled in, as the files in
    /// `examples/filled-pages/` have them, so an edit to a template or a soul
    /// shows there as a change of text. Write them anew with
    /// `BOOP_GOLDEN_RECORD=1 BOOP_TEST_FILTER=PageTemplate .build/debug/BoopTests`.
    func testThePagesOfAnAfternoon() throws {
        let reader = Reader(), clock = VirtualClock(Self.start)
        let secret = "the zebra invoice"
        var written = ""
        try run(reader, clock) { runtime in
            dev(runtime, #"{"dev":"signal","name":"mail"}"#)
            pass(runtime, seconds: 60)
            hook(runtime, clock, "UserPromptSubmit", prompt: "Please fix \(secret), thank you")
            hook(runtime, clock, "PreToolUse", tool: "Edit")
            pass(runtime, seconds: 120)
            hook(runtime, clock, "PostToolUse", tool: "Edit")
            dev(runtime, #"{"dev":"signal","name":"rain","phase":"start"}"#)
            // Under four minutes in all: a working check-in comes at a random one after.
            pass(runtime, seconds: 60)
            hook(runtime, clock, "Stop")
            // The writer's page of the same moment, as the runtime makes it.
            written = try runtime.home.sync {
                let e = try XCTUnwrap(runtime.harness.log.events.last { $0.type == .turn && $0.phase == .end })
                runtime.writerTalk[e.seq] = PageFields.AgentTalk(youAsked: "Fix the checkout total.", agentAnswered: "Fixed: the tax was added twice.")
                return runtime.writerPrompt(e, WriterAnswer.wish("a turn just finished", kind: (.cheer, .short), words: false, maySpeak: true, aloud: true),
                                          at: clock.now).page.text(for: .writer)
            }
            pass(runtime, seconds: 60)
            dev(runtime, #"{"dev":"tap"}"#)
            pass(runtime, seconds: 10)
            dev(runtime, #"{"dev":"said","words":"good job, buddy"}"#)
            pass(runtime, seconds: 10)
        }
        func page(_ type: Event.Kind, _ phase: Event.Phase? = nil) throws -> Page {
            try XCTUnwrap(reader.pages.last { $0.event.type == type && $0.event.phase == phase }, "\(type.rawValue) of \(reader.pages.map(\.event.kind))")
        }
        let finished = try page(.turn, .end)
        let filled = ["turn-finished.decision": finished.text(for: .decision), "turn-finished.writer": written,
                      "talked-to.decision": try page(.said).text(for: .decision)]
        for page in reader.pages {
            XCTAssertFalse(page.text(for: .decision).isEmpty)
            XCTAssertFalse(page.text(for: .decision).contains("zebra"), "what you ask an agent never goes to a decision model")
        }
        try XCTAssertFalse(XCTUnwrap(filled["turn-finished.decision"]).contains("checkout total"))
        try XCTAssertTrue(XCTUnwrap(filled["turn-finished.writer"]).contains("The person asked: Fix the checkout total."))
        let folder = Self.examples.appendingPathComponent("filled-pages")
        let record = ProcessInfo.processInfo.environment["BOOP_GOLDEN_RECORD"] == "1"
        for (name, text) in filled {
            let file = folder.appendingPathComponent(name + ".txt")
            if record {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try (text + "\n").write(to: file, atomically: true, encoding: .utf8)
            }
            try XCTAssertEqual(text + "\n", String(contentsOf: file, encoding: .utf8), "\(name) changed: record it")
        }
    }

    /// Boop's own words are left out of the decision's page, whoever wrote
    /// them, and are whole on the writer's.
    func testBoopsWordsAreTheWritersOnly() {
        func did(_ message: String, by: String, action: String = MomentOutput.outputName) -> (plain: String, full: String) {
            PageBuilder.did(Event.did(message, for: nil, action: action, by: by, at: 1), message, name: "Boop")
        }
        XCTAssertEqual(did("tests \"again\"? bold.", by: "mind").plain, "Boop said something.")
        XCTAssertEqual(did("tests again? bold.", by: "mind").full, "Boop said: \"tests again? bold.\"")
        let rules = did("Boop had a happy moment (small), holding up a sign: \"we \"rock\"\", and said \"yay\", then held out a palm.", by: "brain")
        XCTAssertEqual(rules.plain, "Boop had a happy moment (small), holding up a sign, then held out a palm.")
        XCTAssertEqual(did("Boop had a happy moment (small), and said \"yay\".", by: "brain").plain,
                       "Boop had a happy moment (small), and said something.")
        XCTAssertEqual(did("Boop's mood went from calm to happy.", by: "brain", action: "mood").plain, "Boop's mood went from calm to happy.")
    }

    // MARK: Another decision model

    /// A model in the rules' place has its answers used, and the rules
    /// stand in for each it leaves out or that wasn't offered, and for all
    /// of them when it fails or is late.
    func testAnotherModelDecidesWithTheRulesBehindIt() async throws {
        struct Broken: DecisionModel {
            let id = "broken"
            var late = false
            func answer(_ page: Page, _ questions: [Question], within: Duration) async throws -> Answers {
                // Doesn't stop when it's told to.
                if late { await Task.detached { try? await Task.sleep(for: .milliseconds(1500)) }.value } else { throw BrainError("no network") }
                return ["mood": Answer(choice: "happy")]
            }
        }
        let log = Transcript.log(), poke = log.append(Event(at: 1000, source: .device, type: .poke, specificType: "input"), now: 1000)
        let questions = [Question(key: "mood", text: "?", about: "x", judgeBy: "x", options: ["calm", "happy"].map { Option($0, $0) }),
                         Question(key: MomentOutput.emotionKey, text: "?", about: "x", judgeBy: "x",
                                  options: ["none", "mischievous", "curious", "surprised", "amused", "pleased"].map { Option($0, $0) })]
        func ask(_ model: any DecisionModel) async throws -> Answers {
            let rules = RulesDecision(seed: 7, facts: { _ in [:] }, mood: { _, _ in ("calm", 1) })
            return try await PageBrain(model, rules: rules).reading(now: poke, log: log.view(now: 1000))
                .answer(state: "", questions: questions, deadline: .milliseconds(400))
        }
        let rules = try await RulesDecision(seed: 7, facts: { _ in [:] }, mood: { _, _ in ("calm", 1) }).reading(now: poke, log: log.view(now: 1000))
            .answer(state: "", questions: questions, deadline: .seconds(1))
        XCTAssertEqual(rules["mood"]?.choice, "calm")
        let reader = Reader()
        reader.answers = ["mood": Answer(choice: "happy"), MomentOutput.emotionKey: Answer(choice: "furious")]
        let mixed = try await ask(reader)
        XCTAssertEqual(mixed["mood"]?.choice, "happy", "the model's")
        XCTAssertEqual(mixed[MomentOutput.emotionKey]?.choice, rules[MomentOutput.emotionKey]?.choice, "a face that wasn't offered: the rules'")
        let failed = try await ask(Broken()), begun = ContinuousClock.now, late = try await ask(Broken(late: true))
        XCTAssertEqual(failed, rules)
        XCTAssertEqual(late, rules)
        XCTAssertLessThan(ContinuousClock.now - begun, .milliseconds(1000), "it doesn't wait for a late one")
    }

    /// A text model, such as a hosted one, gets the filled template and
    /// nothing else.
    func testATextModelReadsTheDecisionsPage() async throws {
        let log = Transcript.log(), poke = log.append(Event(at: 1000, source: .device, type: .poke, specificType: "input"), now: 1000)
        var pages = PageBuilder(facts: { _ in [:] }, seemed: { _ in nil }, mood: { _, _ in ("calm", 1) }, missesYou: { false }, standing: nil,
                                temperament: { nil })
        pages.words = try PageBuilder.Words(steering: RuntimeTests.steering, pack: .active, time: utc, wall: { $0 }, line: { _ in Line("You poked Boop.") })
        let page = pages.page(for: poke, log.view(now: 1000))
        let text = page.text(for: .decision)
        XCTAssertTrue(text.hasSuffix("JUST HAPPENED\nYou poked Boop."), text)
        let model = TextDecisionModel(ScriptedBrain { state, _ in state == text ? ["mood": Answer(choice: "calm")] : [:] })
        let answers = try await model.answer(page, [], within: .seconds(1))
        XCTAssertEqual(answers["mood"]?.choice, "calm")
    }
}
