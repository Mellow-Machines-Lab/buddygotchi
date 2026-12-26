import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

/// Boop's line (`Lines`): one short sentence about what just happened,
/// held low, and said whole when the board has its recorded sentence
/// (`SentencesTests`).
final class AsidesTests: XCTestCase {
    typealias Facts = [String: JSONValue]
    var rows: [TaggedLine] { RuntimeTests.steering.signs }

    static let finish = RemarksTests.finish()
    static var check: Event {
        var e = Event(at: 1000, source: .claude, type: .tool, phase: .end, specificType: "PostToolUse")
        e.seq = 100
        return e
    }
    static let thread: JSONValue = ["name": "buddygotchi", "agent": "claude"]

    func win(minutes: Int64 = 12, checksFailed: Int64 = 0) -> Facts {
        var f = RemarksTests().win(minutes: minutes)
        f["checks_failed"] = .int(checksFailed)
        f["thread"] = Self.thread
        return f
    }
    func failed(minutes: Int64 = 20) -> Facts {
        ["outcome": "failed", "length_ms": .int(minutes * 60_000), "length": .string(Band.length(ms: minutes * 60_000)),
         "tools": 3, "thread": Self.thread]
    }
    func check(_ result: String, before: Int64, topic: String = "tests") -> Facts {
        ["topic": .string(topic), "result": .string(result), "failed_before": .int(before), "thread": Self.thread]
    }

    func pool(_ moment: String, _ slot: RulesDecision.Slot, _ facts: Facts, work: String? = nil, mood: String = "calm",
              swears: Bool = false) -> [String] {
        Asides.pool(rows, moment: moment, slot: slot, facts: facts, work: work, mood: mood, swears: swears, quiet: false).map(\.text)
    }

    /// Pins `Asides.moment`: the skits' but `back`, and a failed check
    /// before its skit.
    func testWhichMomentsHaveAnAside() {
        func skit(_ id: String, swears: Bool = false) -> Skits.Play { Skits.Play(skit: Skit(id: id, slots: []), swears: swears) }
        XCTAssertEqual(Asides.moment(skit: skit("win"), slot: .doneLong), "win")
        XCTAssertEqual(Asides.moment(skit: skit("upset"), slot: .failed), "upset")
        XCTAssertEqual(Asides.moment(skit: skit("upset"), slot: .checkFailing), "upset")
        XCTAssertEqual(Asides.moment(skit: skit("fix"), slot: .checkFixed), "fix")
        XCTAssertNil(Asides.moment(skit: skit("back"), slot: .back), "it only speaks")
        XCTAssertEqual(Asides.moment(skit: nil, slot: .checkFailed), "oops")
        XCTAssertEqual(Asides.moment(skit: nil, slot: .checkFailing), "oops", "the 2nd in a row, before the skit")
        XCTAssertNil(Asides.moment(skit: nil, slot: .doneShort), "a short win: none")
        XCTAssertNil(Asides.moment(skit: nil, slot: .other))
    }

    /// Pins `Asides.work`: what a turn was, the first there is.
    func testWhatATurnWas() {
        XCTAssertEqual(Asides.work(doing: "writing the report", headline: "Fix Safari export", act: "tests", thread: "t", project: "p"),
                       "writing the report", "its status first")
        XCTAssertEqual(Asides.work(doing: nil, headline: "Fix Safari export", act: "tests", thread: "t", project: "p"), "Fix Safari export")
        XCTAssertEqual(Asides.work(doing: " ", headline: "nav overflow fixed", act: "tests", isJob: true, thread: "t", project: "p"), "the tests",
                       "a headline that says how it came out isn't the work")
        XCTAssertEqual(Asides.work(doing: nil, headline: "2.1x faster", act: "push", thread: nil, project: "p"), "the push")
        XCTAssertEqual(Asides.work(doing: nil, headline: nil, act: "tests", thread: "Fix Safari export", project: "p"), "Fix Safari export",
                       "the tests only checked the job")
        XCTAssertEqual(Asides.work(doing: nil, headline: nil, act: "tests", isJob: true, thread: "Fix Safari export", project: "p"), "the tests",
                       "nothing edited: they were the job")
        XCTAssertEqual(Asides.work(doing: nil, headline: nil, act: nil, thread: "Fix Safari export", project: "buddygotchi"), "Fix Safari export")
        XCTAssertEqual(Asides.work(doing: nil, headline: nil, act: nil, thread: nil, project: "buddygotchi"), "buddygotchi")
        XCTAssertEqual(Asides.work(doing: "fixing the nav overflow in Safari", headline: nil, act: nil, thread: nil, project: nil),
                       "fixing the nav overflow", "cut at a word to 24")
    }

    /// Every win and upset row reads well with the three kinds of fill: a
    /// gerund (small inside a sentence, a capital starting one), a noun,
    /// and a name; and each kind leaves a few rows to pick from.
    func testTurnAsidesReadWithEveryKindOfFill() throws {
        for work in ["writing the report", "Writing the report", "the tests", "Fix Safari export"] {
            let wins = pool("win", .doneLong, win(), work: work), upsets = pool("upset", .failed, failed(), work: work)
            XCTAssertGreaterThanOrEqual(wins.count, 5, work)
            XCTAssertGreaterThanOrEqual(upsets.count, 4, work)
            XCTAssertGreaterThanOrEqual(pool("upset", .gaveUp, failed(), work: work).count, 2, work)
            XCTAssertGreaterThanOrEqual(pool("win", .doneVeryLong, win(minutes: 90, checksFailed: 2), work: work).count, 2, work)
            for text in wins + upsets {
                XCTAssertTrue(text.lowercased().contains(work.lowercased()), text)
                XCTAssertFalse(text.contains(" is ") || text.contains(" was "), "no verb that agrees with one kind only: \(text)")
            }
        }
        let gerund = pool("win", .doneLong, win(), work: "Writing the report")
        XCTAssertTrue(gerund.contains("Yay, writing the report, done!"), "\(gerund)")
        XCTAssertTrue(pool("upset", .failed, failed(), work: "writing the report").contains("Aw. Writing the report hit a wall."))
        XCTAssertTrue(pool("win", .doneLong, win(), work: "Fix Safari export").contains("Yay, Fix Safari export, done!"))
        XCTAssertTrue(pool("upset", .failed, failed(), work: "the tests").contains("Ouch. The tests fell apart."))
        // No work: the thread's name.
        XCTAssertTrue(pool("win", .doneLong, win()).contains("Yay, buddygotchi, done!"))
        // A check names the check, whatever the turn's work.
        XCTAssertTrue(pool("oops", .checkFailed, check("failed", before: 0), work: "writing the report").allSatisfy { $0.lowercased().contains("the tests") })
    }

    /// Each moment's asides, filled from the facts, by what's true.
    func testEachMomentsAsidesSayWhatHappened() throws {
        let w = "writing the report"
        // A huge win, a hard-won one: their own rows.
        let long = pool("win", .doneVeryLong, win(minutes: 90), work: w)
        XCTAssertTrue(long.contains("Phew. Writing the report, done at last!"), "\(long)")
        XCTAssertFalse(long.contains("Yay, writing the report, done!"))
        XCTAssertTrue(pool("win", .doneLong, win(checksFailed: 2), work: w).contains("2 fails, then writing the report: done."))
        // A cross or sad mood doesn't cheer.
        for mood in ["cross", "sad", "lonely"] {
            let glum = pool("win", .doneLong, win(checksFailed: 2), work: w, mood: mood)
            XCTAssertFalse(glum.isEmpty)
            XCTAssertTrue(glum.allSatisfy { !$0.contains("!") && !$0.contains("Yay") }, "\(mood): \(glum)")
        }
        // A part missing: never said to be done, however hard or long it was.
        for mood in ["calm", "sad"] {
            let most = pool("win", .doneVeryLong, win(minutes: 90, checksFailed: 2).merging(["message": ["kind": "partly"], "topics": ["tests": "passing"]]) { $1 }, work: w, mood: mood)
            XCTAssertTrue(most.contains("Writing the report: most of it."), "\(most)")
            XCTAssertFalse(most.contains { $0.contains("done") }, "\(most)")
        }
        // The 3rd failed check in a row: "again".
        let again = pool("upset", .checkFailing, check("failed", before: 2))
        XCTAssertTrue(again.contains("Oh man, the tests failed again."), "\(again)")
        XCTAssertTrue(again.contains("The tests, 3 in a row. Ugh."), "\(again)")
        XCTAssertTrue(pool("upset", .gaveUp, failed(), work: w).contains("Aw. Writing the report: stuck."))
        // A fix, and the 1st and 2nd failed check.
        XCTAssertTrue(pool("fix", .checkFixed, check("ok", before: 1)).contains("Phew. The tests, fixed."))
        XCTAssertTrue(pool("fix", .checkFixed, check("ok", before: 3)).contains("3 fails, then the tests: fixed!"))
        let first = pool("oops", .checkFailed, check("failed", before: 0, topic: "build"))
        XCTAssertTrue(first.contains("Uh oh. The build failed."), "\(first)")
        XCTAssertFalse(first.contains("The build failed again."))
        XCTAssertTrue(pool("oops", .checkFailing, check("failed", before: 1)).contains("The tests failed again."))
        XCTAssertTrue(pool("oops", .checkFailing, check("failed", before: 4)).contains("Still red: the tests. Bold plan."))
    }

    /// A thread's third failed turn in a row, the rules' own line with the
    /// writer off: a row that teases the agent, never you: it names the work and
    /// the count.
    func testAThirdFailedTurnSaysToLook() throws {
        var third = failed(minutes: 3)
        third[TranscriptView.failsInARowFact] = 3
        let w = "writing the report"
        let shown = pool("upset", .failed, third, work: w)
        XCTAssertEqual(shown.count, 5, "\(shown)")
        XCTAssertTrue(shown.contains("Strike 3: writing the report. Go peek."), "\(shown)")
        XCTAssertTrue(shown.allSatisfy { $0.contains("3") && $0.lowercased().contains(w) }, "\(shown)")
        var second = third
        second[TranscriptView.failsInARowFact] = 2
        XCTAssertFalse(pool("upset", .failed, second, work: w).contains { $0.hasPrefix("Strike") }, "not before the third")
    }

    /// A swear row only when the skit swears (Settings' swearing on, and
    /// the failures piled up: `Skits.play`).
    func testASwearOnlyWhenTheSkitSwears() throws {
        let swear = Set(rows.filter { $0.tags.contains("swear") }.map(\.text))
        XCTAssertFalse(swear.isEmpty)
        for (slot, facts) in [(RulesDecision.Slot.failed, failed()), (.checkFailing, check("failed", before: 2))] {
            let mild = Asides.pool(rows, moment: "upset", slot: slot, facts: facts, mood: "calm", swears: false, quiet: false).map(\.row)
            XCTAssertTrue(Set(mild).isDisjoint(with: swear), "\(slot): \(mild)")
            let sworn = Asides.pool(rows, moment: "upset", slot: slot, facts: facts, mood: "calm", swears: true, quiet: false).map(\.row)
            XCTAssertFalse(Set(sworn).isDisjoint(with: swear), "\(slot)")
        }
    }

    @MainActor func testVerifiedAnswersUseTheirOwnGestureAndWords() throws {
        var end = Event(at: 5000, source: .boop, type: .needsYou, phase: .end, specificType: Core.needsYou, session: "s1",
                        data: ["agent": "codex", "outcome": "done", "requires_user_input": true])
        end.seq = Self.check.seq
        let cases: [(BoardState.Attention.Kind, String, Set<String>)] = [
            (.approve, "ack-bounce", ["Quick! Thanks", "Thanks for jumping in", "Thanks for the hand!", "Hey, thanks for helping", "Oh, thanks for that!"]),
            (.question, "ack-glow", ["Got it. Thank you!", "Thanks, I see", "I hear you. Thanks", "Thanks for the pointer", "I got your reply"]),
            (.plan, "ack-bow", ["Much appreciated", "Thank you kindly!", "Thanks for getting back", "Right. Thank you"]),
        ]
        for (kind, clip, words) in cases {
            let sample = rig()
            sample.react.address = { .majesty }
            sample.react.addresses = .init(seed: 0, often: 100)
            let facts: Facts = ["quick": true, TranscriptView.answerKindFact: .string(kind.rawValue)]
            sample.run(end, facts, face: "pleased")
            let first = try XCTUnwrap(sample.sent.first)
            let firstText = try XCTUnwrap(first.say?.text)
            XCTAssertEqual(first.clip, clip)
            XCTAssertTrue(words.contains(firstText), firstText)
            // Past the ten minutes a spoken one lasts.
            var later = end
            later.at += 11 * 60_000
            sample.run(later, facts, face: "pleased")
            let second = try XCTUnwrap(sample.sent.last)
            let secondText = try XCTUnwrap(second.say?.text)
            XCTAssertNotEqual(second.clip, clip)
            XCTAssertTrue(words.contains(secondText), secondText)
            XCTAssertNotEqual(firstText, secondText)

            let waiting = rig()
            waiting.blocked = "another request needs you"
            waiting.run(end, facts, face: "pleased")
            XCTAssertTrue(waiting.sent.isEmpty)
        }
    }

    /// On Quiet, no aside.
    func testQuietHasNoAside() throws {
        var rng = SplitMix64(seed: 1)
        XCTAssertNil(Asides.pick(rows, moment: "upset", slot: .failed, facts: failed(), mood: "calm", swears: false, quiet: true, rng: &rng))
        XCTAssertNotNil(Asides.pick(rows, moment: "upset", slot: .failed, facts: failed(), mood: "calm", swears: false, quiet: false, rng: &rng))
    }

    /// Never the same row twice running, while another fits.
    func testNeverTheSameRowTwiceRunning() throws {
        var rng = SplitMix64(seed: 7)
        var last: String?
        for _ in 0..<40 {
            let row = try XCTUnwrap(Asides.pick(rows, moment: "oops", slot: .checkFailed, facts: check("failed", before: 0), mood: "calm",
                                                    swears: false, quiet: false, avoiding: last, rng: &rng)).row
            XCTAssertNotEqual(row, last)
            last = row
        }
    }

    /// Pins `Asides.maxLength` and the low sign's rows: every row of the
    /// pack fits two rows of 26 with a short fill and a two-digit `{n}`,
    /// and a row too long for a long fill is left out, never cut.
    func testEveryAsideFitsTheLowSign() throws {
        XCTAssertEqual(Asides.maxLength, 50)
        XCTAssertEqual(Asides.rowLength, 26)
        XCTAssertEqual(Asides.whatLength, 24)
        let asides = rows.filter { $0.tags.first == "aside" }
        XCTAssertGreaterThan(asides.count, 40)
        let moments: Set<String> = ["win", "upset", "fix", "oops", Asides.stillCross, Asides.stillSad, Asides.madeUp, Asides.cutOff]
        let tags = Set<String>(["long", "hard", "glum", "partly", "check", "stuck", "swear", "again", "more", "night", "tip", "touch", "words", "yours", "cross", "sad"])
            .union(TranscriptView.checks).union(MomentRule.cutOffErrors)
        for aside in asides {
            XCTAssertTrue(moments.contains(aside.tags[1]), aside.text)
            XCTAssertTrue(Set(aside.tags.dropFirst(2)).isSubset(of: tags), aside.text)
            XCTAssertNil(aside.take, "an aside is only shown: \(aside.text)")
            XCTAssertFalse(aside.text.contains("?"), "no questions: \(aside.text)")
            for what in ["the deploy", "writing the report"] {
                XCTAssertNotNil(Asides.filled(aside.text, what: what, n: 10), "\(aside.text) with \(what)")
            }
            if let long = Asides.filled(aside.text, what: String(repeating: "w", count: Asides.whatLength), n: 10) {
                XCTAssertTrue(Asides.fits(long), long)
            }
        }
        // No two rows of a moment read the same once filled, or one shows twice as often.
        for topic in TranscriptView.checks {
            for (moment, slot, before) in [("oops", RulesDecision.Slot.checkFailed, Int64(0)), ("oops", .checkFailing, 1), ("upset", .checkFailing, 2), ("fix", .checkFixed, 1)] {
                let shown = pool(moment, slot, check("failed", before: before, topic: topic))
                XCTAssertEqual(Set(shown).count, shown.count, "\(shown)")
            }
        }
        XCTAssertFalse(Asides.fits(String(repeating: "a", count: 27)))
        // A long thread's name is cut to fit.
        var f = win()
        f["thread"] = ["name": "a-very-long-workspace-name-indeed"]
        XCTAssertFalse(pool("win", .doneLong, f).isEmpty)
    }

    // MARK: In the Moment

    @MainActor func rig(talk: Talk = .normal) -> InviteRig {
        let rig = InviteRig()
        rig.talk = talk
        return rig
    }

    /// A finish says its aside once. Said aloud, the bubble has the
    /// sentence and the board's own sign the name and the XP; with the
    /// volume at 0 the sign has it, and no take plays.
    @MainActor func testAFinishSaysItsAsideOnce() throws {
        for facts in [win(), failed()] {
            let face = facts["outcome"] == "done" ? "proud" : "sad"
            for muted in [false, true] {
                let rig = rig()
                rig.who = Moment.Who(agent: "claude", thread: "buddygotchi")
                rig.react.earned = { _ in (.turns, 7) }
                rig.react.macQuiet = { muted }
                rig.run(Self.finish, facts, face: face)
                XCTAssertEqual(rig.sent.count, 1)
                let m = try XCTUnwrap(rig.sent.first)
                XCTAssertEqual(m.who?.thread, "buddygotchi")
                XCTAssertEqual(m.xp, 7)
                XCTAssertEqual(m.say?.takes.isEmpty, muted, face)
                XCTAssertEqual(m.sign == nil, !muted, "\(face): \(m.sign ?? "-")")
                XCTAssertEqual(m.low, muted)
            }
        }
    }

    /// The same rule at a check, a fix and your making up with an upset:
    /// the sentence the bubble says is never on the sign too. What a fix
    /// earned keeps its own sign; with the Mac quiet, the sign has it.
    @MainActor func testNoAsideIsSaidTwice() throws {
        let stroke = Event(at: 0, source: .device, type: .gesture, specificType: "stroke")
        let moments: [(String, Event, InviteTests.Facts, String, MoodOutput.Eased?)] = [
            ("a failed check", Self.check, check("failed", before: 0), "annoyed", nil), ("a fix", Self.check, check("ok", before: 2), "proud", nil),
            ("a made up", stroke, [:], "pleased", MoodOutput.Eased(mood: "cross", left: 0, cue: .stroke, first: false)),
            ("still cross", stroke, [:], "grumpy", MoodOutput.Eased(mood: "cross", left: 1, cue: .stroke, first: false)),
        ]
        for (name, e, facts, face, eased) in moments {
            for muted in [false, true] {
                var sent: [Moment] = []
                let react = MomentOutput(queue: { m, _ in sent.append(m) }, blocked: { nil }, signs: RuntimeTests.steering.signs,
                                         line: { _ in Line("", facts: facts) }, eased: { _, _ in eased })
                if name == "a fix" { react.earned = { _ in (.fixes, 5) } }
                react.macQuiet = { muted }
                _ = react.run([MomentOutput.emotionKey: Answer(choice: face, probabilities: [face: 1])], now: e, log: Transcript.log().view(now: e.at))
                let m = try XCTUnwrap(sent.first, name)
                if muted {
                    XCTAssertEqual(m.say?.takes.isEmpty, true, name)
                    XCTAssertTrue(m.low, name)
                    XCTAssertNotNil(m.sign, name)
                    XCTAssertNotEqual(m.sign, MomentOutput.fixedSign("tests"), name)
                } else {
                    XCTAssertEqual(m.say?.takes.map(\.kind), [.phrase], name)
                    XCTAssertEqual(m.sign, name == "a fix" ? MomentOutput.fixedSign("tests") : nil, name)
                }
                if name == "a fix" { XCTAssertEqual(m.xp, 5) }
            }
        }
    }

    /// A win's aside with no recorded sentence said is the finish's own
    /// sign, held low once its words end, its record's `aside`: one Moment, which still names the turn
    /// and carries its XP, so the board hides the top line for all of it
    /// and the aside stands in for the name's sign, "+7 XP" on it. The
    /// finish keeps its take, and the aside's words never go to HISTORY.
    @MainActor func testAWinsAsideIsItsFinishsSign() throws {
        let rig = rig()
        rig.who = Moment.Who(agent: "claude", thread: "buddygotchi")
        rig.react.earned = { _ in (.turns, 7) }
        // Routine, and one spoke lately: the win's one word, and the aside as text.
        rig.react.lastRoutineSaidAt = Self.finish.at
        let result = try XCTUnwrap(rig.run(Self.finish, win(minutes: 3)))
        XCTAssertEqual(rig.sent.count, 1, "one Moment: the finish and its aside")
        let finish = try XCTUnwrap(rig.sent.first)
        let aside = try XCTUnwrap(finish.sign)
        XCTAssertTrue(aside.lowercased().contains("buddygotchi"), aside)
        XCTAssertEqual(finish.low, true)
        XCTAssertEqual(finish.outcome, .success)
        XCTAssertEqual(finish.who?.thread, "buddygotchi", "it still names the turn")
        XCTAssertEqual(finish.xp, 7, "its XP, on the aside")
        XCTAssertFalse(finish.say?.takes.isEmpty ?? true, "the board plays its take")
        XCTAssertEqual(result.facts["aside"]?.string, aside)
        XCTAssertFalse(result.message.contains(aside), result.message)
    }

    /// Another agent's routine news plays small, under its own name, and the front
    /// agent's top line stays: its win a nod with no words, trophy or
    /// invite, the board's sign naming it with the XP ("✓ docs +7 XP");
    /// its failure a wince, never the crying finish; its checks nothing.
    @MainActor func testAnotherAgentsNewsIsSmallAndNamed() throws {
        let rig = rig()
        rig.inviting()
        rig.who = Moment.Who(agent: "claude", thread: "docs")
        rig.react.front = { _ in false }
        rig.react.earned = { _ in (.turns, 7) }
        let result = try XCTUnwrap(rig.run(Self.finish, win(minutes: 6)))
        XCTAssertEqual(rig.sent.count, 1)
        let won = try XCTUnwrap(rig.sent.first)
        XCTAssertNil(won.anim, "no finish, so no trophy over the top line")
        XCTAssertEqual(won.reply, "nod")
        XCTAssertEqual(won.who?.thread, "docs")
        XCTAssertEqual(won.outcome, .success)
        XCTAssertEqual(won.xp, 7)
        XCTAssertEqual(won.loops, 1)
        XCTAssertNil(won.sign)
        XCTAssertNil(won.invite)
        XCTAssertEqual(won.say?.takes ?? [], [])
        XCTAssertTrue(result.message.contains("docs"), result.message)
        rig.sent = []
        rig.react.earned = { _ in nil }
        rig.run(Self.finish, failed(minutes: 6), face: "sad")
        let lost = try XCTUnwrap(rig.sent.first)
        XCTAssertNil(lost.anim)
        XCTAssertEqual(lost.reply, "wince")
        XCTAssertEqual(lost.outcome, .failure)
        XCTAssertEqual(lost.who?.thread, "docs")
        XCTAssertNotEqual(lost.mood, "sad", "a wince, not the crying finish")
        rig.sent = []
        XCTAssertNil(rig.run(Self.check, check("failed", before: 0), face: "annoyed"))
        XCTAssertNil(rig.run(Self.check, check("ok", before: 2), face: "proud"))
        XCTAssertEqual(rig.sent, [], "its checks show nothing")
    }

    /// Another agent's finish that matters plays whole, as the front
    /// agent's would, and only its own name goes on the sign: a long win,
    /// a hard-won one, a third failure in a row, a give-up, and one held
    /// back while an agent needed you.
    @MainActor func testAnotherAgentsFinishThatMattersPlaysWhole() throws {
        var third = failed(minutes: 2)
        third[TranscriptView.failsInARowFact] = 3
        var gaveUp = win(minutes: 2)
        gaveUp["message"] = ["kind": "stuck"]
        gaveUp["outcome"] = "failed"
        var held = win(minutes: 2)
        held[TranscriptView.missedFact] = true
        for (what, facts, outcome) in [("long", win(), "success"), ("hard-won", win(minutes: 3, checksFailed: 2), "success"),
                                       ("third failure", third, "failure"), ("gave up", gaveUp, "failure"), ("held", held, "success")] {
            let rig = rig()
            rig.who = Moment.Who(agent: "claude", thread: "docs")
            rig.react.front = { _ in false }
            rig.react.earned = { _ in outcome == "success" ? (.turns, 7) : nil }
            var card = Card(kind: .result, text: "shipped the nav")
            card.lines = [Card.Line(says: "nav, shipped. nice", feeling: "happy")]
            rig.card = card
            rig.run(Self.finish, facts, face: outcome == "success" ? "proud" : "grumpy")
            XCTAssertEqual(rig.sent.count, 1, "\(what): nothing behind it that names no one")
            let m = try XCTUnwrap(rig.sent.first, what)
            XCTAssertEqual(m.anim, "task_complete", what)
            XCTAssertEqual(m.outcome?.rawValue, outcome, what)
            XCTAssertEqual(m.who?.thread, "docs", what)
            XCTAssertEqual(m.xp, outcome == "success" ? 7 : nil, what)
            XCTAssertNil(m.sign, "\(what): the board's sign names it")
            XCTAssertFalse(m.say?.takes.isEmpty ?? true, "\(what): its words")
        }
    }

    /// The agent's offered line is the aside.
    @MainActor func testTheAgentsLineIsTheAside() throws {
        let rig = rig()
        var card = Card(kind: .result, text: "shipped the nav")
        card.lines = [Card.Line(says: "nav, shipped. nice", feeling: "happy")]
        rig.card = card
        let result = try XCTUnwrap(rig.run(Self.finish, win()))
        XCTAssertEqual(rig.sent.count, 1)
        XCTAssertEqual(rig.sent.last?.sign, "nav, shipped. nice")
        XCTAssertEqual(result.facts["aside"]?.string, "nav, shipped. nice")
        XCTAssertEqual(result.facts["offered_line"], true)
    }

    /// A failed check's aside, not said aloud (the Mac quiet, here), is the
    /// Moment's own low sign, over a fix's;
    /// HISTORY says only that it held one up.
    @MainActor func testACheckHoldsItsAsideLow() throws {
        let rig = rig()
        rig.react.macQuiet = { true }
        let result = try XCTUnwrap(rig.run(Self.check, check("failed", before: 0), face: "annoyed"))
        XCTAssertEqual(rig.sent.count, 1)
        let aside = try XCTUnwrap(rig.sent.first?.sign)
        XCTAssertTrue(aside.lowercased().contains("the tests"), aside)
        XCTAssertEqual(rig.sent.first?.low, true)
        XCTAssertEqual(result.facts["aside"]?.string, aside)
        XCTAssertFalse(result.message.contains(aside), result.message)
        let fixed = try XCTUnwrap(rig.run(Self.check, check("ok", before: 2), face: "proud"))
        XCTAssertNotNil(fixed.facts["aside"])
    }

    /// Pins the day's fade (`Remarks.chance`, `speaks`): no cutoff, the
    /// same answer for the same event, and about the chance over many.
    func testTheDaysSpeechFades() {
        XCTAssertEqual(Remarks.speaksFreely, 4)
        for n in 0..<4 { XCTAssertEqual(Remarks.chance(spokenToday: n), 1) }
        XCTAssertEqual(Remarks.chance(spokenToday: 8), 0.5)
        XCTAssertEqual(Remarks.chance(spokenToday: 16), 0.25)
        XCTAssertGreaterThan(Remarks.chance(spokenToday: 500), 0, "never never")
        XCTAssertEqual(Remarks.speaks(spokenToday: 8, seq: 77), Remarks.speaks(spokenToday: 8, seq: 77))
        let spoke = (0..<1000).filter { Remarks.speaks(spokenToday: 8, seq: $0) }.count
        XCTAssertTrue((430...570).contains(spoke), "\(spoke) of 1000 at one in 2")
    }

    /// The routine rule (`Asides.routineSays`): a routine moment says its
    /// sentence when no routine moment spoke in the last 30 minutes and the
    /// day's speech hasn't faded at it, else it shows its text, and a win
    /// says one word when nothing was said for 10 minutes. What isn't routine speaks whatever came before.
    func testTheRoutineRule() {
        let rest = Asides.routineRestMs
        XCTAssertEqual(rest, 30 * 60_000)
        XCTAssertTrue(Asides.routineSays(sinceLastMs: nil, faded: false), "none yet")
        XCTAssertTrue(Asides.winWordSays(sinceSaidMs: nil, faded: false))
        XCTAssertFalse(Asides.winWordSays(sinceSaidMs: Asides.winWordRestMs - 1, faded: false))
        XCTAssertTrue(Asides.winWordSays(sinceSaidMs: 10 * 60_000, faded: false))
        XCTAssertFalse(Asides.winWordSays(sinceSaidMs: nil, faded: true))
        XCTAssertFalse(Asides.routineSays(sinceLastMs: rest - 1, faded: false), "under 30 min")
        XCTAssertTrue(Asides.routineSays(sinceLastMs: rest, faded: false), "30 min on")
        XCTAssertFalse(Asides.routineSays(sinceLastMs: nil, faded: true), "faded")
        XCTAssertFalse(Asides.routineSays(sinceLastMs: rest, faded: true), "faded")
        func play(_ id: String) -> Skits.Play { Skits.Play(skit: Skit(id: id, slots: []), swears: false) }
        let win = play("win"), back = play("back"), upset = play("upset"), fix = play("fix")
        let routine: [(Skits.Play?, RulesDecision.Slot, Facts, Bool)] = [
            (win, .doneLong, self.win(minutes: 3), true),
            (win, .doneVeryLong, self.win(minutes: 25), false),
            (win, .doneVeryLong, self.win(minutes: 12, checksFailed: 1), true),
            (win, .doneVeryLong, self.win(minutes: 6, checksFailed: 2), false),
            (fix, .checkFixed, ["failed_before": 1], true),
            (fix, .checkFixed, ["failed_before": 2], false),
            (nil, .checkFailed, [:], true),
            (nil, .checkFailing, [:], true),
            (upset, .checkFailing, [:], false),
            (upset, .failed, [:], true),
            (upset, .failed, [TranscriptView.failsInARowFact: 2], true),
            (upset, .failed, [TranscriptView.failsInARowFact: 3], false),
            (back, .back, ["away_ms": .int(10 * 60_000)], true),
            (back, .back, ["away_ms": .int(10 * 60_000), TranscriptView.firstTodayFact: true], false),
            (back, .back, ["away_ms": .int(MomentRule.longAwayMs)], false),
        ]
        for (skit, slot, facts, want) in routine {
            XCTAssertEqual(Asides.routine(skit: skit, slot: slot, facts: facts), want, "\(skit?.skit.id ?? "-") at \(slot)")
        }
    }

    /// A thread's failed turns in a row are a fact on each finish's line,
    /// which the rules and the writer both read: a failure adds one, any
    /// other finish ends the run.
    func testAFinishSaysItsFailuresInARow() {
        let rig = CoreRig()
        func finish(_ hook: Hook) -> Int64? {
            rig.send(.turnStart)
            rig.wait(60_000)
            rig.send(hook)
            let end = rig.pipeline.transcript.events.last { $0.type == .turn && $0.phase == .end }
            return end.flatMap { rig.pipeline.harness.line($0.seq)?.facts[TranscriptView.failsInARowFact]?.int }
        }
        XCTAssertEqual([finish(.turnFailed), finish(.turnFailed), finish(.turnFailed), finish(.turnEnd), finish(.turnFailed)], [1, 2, 3, 0, 1])
    }

    /// The rule in play: the first routine moment says its sentence, the
    /// next within 30 minutes doesn't (a win one word now and then, a failed check
    /// its text), and one after 30 minutes speaks again. A faded day
    /// silences it too; a third failed check and a big win always speak.
    @MainActor func testARoutineMomentSpeaksNowAndThen() throws {
        typealias Ran = (rig: InviteRig, moments: [Moment], result: OutputResult?)
        func sent(_ spoken: Int, _ e: Event, _ facts: Facts, face: String = "happy", lastRoutine: Int64? = nil) -> Ran {
            let rig = rig()
            var n = Normals.opening(day: "2026-12-24", Normals())
            n.days[0].spoken = spoken
            rig.react.remarking = MomentOutput.Remarking(normals: { n }, minutes: { _ in 0 })
            if let lastRoutine { rig.react.lastRoutineSaidAt = e.at - lastRoutine }
            let result = rig.run(e, facts, face: face)
            return (rig, rig.sent, result)
        }
        func takes(_ moments: [Moment]) -> [String] { moments.flatMap { $0.say?.takes.map(\.id) ?? [] } }
        let late = 100_000, minute: Int64 = 60_000
        XCTAssertFalse(Remarks.speaks(spokenToday: late, seq: Self.check.seq))
        XCTAssertFalse(Remarks.speaks(spokenToday: late, seq: Self.finish.seq))
        // The first routine moment: a first failed check says its sentence and starts the rest.
        let oops = sent(3, Self.check, check("failed", before: 0), face: "annoyed")
        XCTAssertEqual(takes(oops.moments).first.map { Recording.named($0).says(.checkFailed) }, true, "\(takes(oops.moments))")
        XCTAssertEqual(oops.rig.react.lastRoutineSaidAt, Self.check.at)
        XCTAssertEqual(oops.result?.facts[MomentOutput.routineSaidFact], true)
        // Within 30 minutes: a failed check shows its text in silence.
        let again = sent(3, Self.check, check("failed", before: 0), face: "annoyed", lastRoutine: 10 * minute).moments
        XCTAssertEqual(takes(again), [], "resting: in silence")
        XCTAssertNotNil(again.first?.sign, "its text still shows")
        // A routine win within 30 minutes: one word, its text still shows.
        let resting = sent(3, Self.finish, win(minutes: 3), lastRoutine: 10 * minute).moments
        XCTAssertEqual(resting.flatMap { $0.say?.takes ?? [] }.map { $0.says(.finished) }, [true])
        XCTAssertEqual(resting.first?.say?.takes.first?.kind, .word)
        XCTAssertNotNil(resting.last?.sign, "its text still shows")
        // 30 minutes on, a routine win says its sentence again.
        let rested = sent(3, Self.finish, win(minutes: 3), lastRoutine: 30 * minute).moments
        XCTAssertEqual(takes(rested).contains { Recording.named($0).kind == .phrase }, true, "\(takes(rested))")
        // A faded day: its text alone, however long the rest.
        let faded = sent(late, Self.finish, win(minutes: 3)).moments
        XCTAssertEqual(takes(faded), [])
        XCTAssertNotNil(faded.last?.sign, "its text still shows")
        // Not routine: speaks inside the rest and on a faded day, and starts no rest.
        let third = sent(late, Self.check, check("failed", before: 2), face: "annoyed", lastRoutine: minute)
        XCTAssertFalse(takes(third.moments).isEmpty, "a 3rd failed check always speaks")
        XCTAssertEqual(third.rig.react.lastRoutineSaidAt, Self.check.at - minute)
        XCTAssertNil(third.result?.facts[MomentOutput.routineSaidFact])
        XCTAssertFalse(takes(sent(late, Self.finish, win(minutes: 6, checksFailed: 2), lastRoutine: minute).moments).isEmpty,
                       "a big win always speaks")
    }

    /// Good night, as you stop for the day (`MomentRule.stopping`): the
    /// bye's wave says the recorded sentence whole, in its word's place.
    @MainActor func testGoodNightSaysItsSentence() throws {
        let rig = rig()
        var n = Normals.opening(day: "2026-12-24", Normals())
        n.days = (1...5).map { day -> Normals.Day in
            var d = Normals.Day(day: "2026-12-1\(day)")
            d.lastLockAt = 600 * 60_000
            return d
        } + n.days
        rig.react.remarking = MomentOutput.Remarking(normals: { n }, minutes: { Int($0 / 60_000) % 1440 })
        let lock = PresenceDetector.lockEvent(at: 600 * 60_000), log = Transcript.log().view(now: lock.at)
        let ruled = try XCTUnwrap(rig.react.ruled(lock, facts: ["since_last_ms": .int(Int64(5 * 60_000))], log: log))
        XCTAssertTrue(ruled.night)
        _ = try XCTUnwrap(rig.react.play(ruled, about: lock, log: log))
        XCTAssertTrue(MomentRule.Greeting.night.clips.contains(rig.sent.last?.reply ?? ""))
        XCTAssertEqual(rig.sent.last?.say?.takes.last?.says(.night), true, rig.sent.last?.say?.text ?? "-")
        // A lock for lunch, hours before: the slight wave, in silence.
        let lunch = PresenceDetector.lockEvent(at: 420 * 60_000)
        let slight = try XCTUnwrap(rig.react.ruled(lunch, facts: ["since_last_ms": .int(Int64(5 * 60_000))], log: log))
        XCTAssertFalse(slight.night)
    }

    /// Pins a touch's word (`MomentRule.touchWord`): the table, and its rest.
    func testWhatATouchSays() {
        XCTAssertEqual(MomentRule.touchWordRestMs, 8000)
        func word(_ t: Touch, _ facts: Facts = [:], hello: Bool = false, last: (Int64, Fact?)? = nil, way: Touch.Way? = nil, lift: Int64? = nil) -> Fact? {
            MomentRule.touchWord(t, facts: facts, hello: hello, last: last, way: way, sinceLiftMs: lift).flatMap { $0.sound ? nil : $0.fact }
        }
        XCTAssertEqual(word(.poke), .poked)
        XCTAssertEqual(word(.poke, ["tickles": 2], way: .tickle), .tickled)
        XCTAssertEqual(word(.poke, ["tickles": 3], last: (1500, .tickled), way: .tickle), .tickledLots, "enough, laughing")
        XCTAssertEqual(word(.stroke, way: .ruffle), .ruffled)
        XCTAssertEqual(word(.poke, ["asleep": true], way: .tickle), .woken, "waking comes first")
        XCTAssertEqual(word(.pickup), .lifted, "the first pick-up")
        XCTAssertNil(word(.pickup, lift: 3_599_999), "moving it about: the body answers")
        XCTAssertEqual(word(.pickup, lift: 3_600_000), .lifted, "the first in an hour")
        XCTAssertEqual(word(.pickup, ["asleep": true], lift: 60_000), .woken, "a pick-up that wakes it")
        for quiet in [Touch.stroke, .hold, .thump, .swipe, .facedown] { XCTAssertNil(word(quiet), "\(quiet)") }
        XCTAssertNil(word(.poke, last: (7999, .poked)), "the same word again, too soon")
        XCTAssertNotNil(word(.poke, last: (8000, .poked)))
        // A run wears on it, and each step gets its word at once.
        XCTAssertEqual([1, 2, 3, 4].map { word(.poke, ["in_a_row": .int($0)]) }, [.poked, .pokedAgain, .pokedLots, .pokedLots])
        XCTAssertEqual([1, 2, 3].map { word(.shake, ["in_a_row": .int($0)]) }, [.pokedAgain, .pokedAgain, .pokedLots])
        XCTAssertEqual(word(.poke, ["in_a_row": 2], last: (500, .poked)), .pokedAgain)
        XCTAssertEqual(word(.poke, ["in_a_row": 3], last: (500, .pokedAgain)), .pokedLots)
        XCTAssertNil(word(.poke, ["in_a_row": 4], last: (500, .pokedLots)), "fed up is as far as it goes")
        // While its word rests, a sound now and then, or a giggle for each tickle.
        func sound(_ n: Int, last: Int64, heard: Int64, way: Touch.Way? = nil) -> Bool? {
            MomentRule.touchWord(.poke, facts: ["in_a_row": .int(Int64(n)), "tickles": .int(Int64(n))], last: (last, nil), heardAgo: heard, way: way)?.sound
        }
        XCTAssertEqual(sound(1, last: 4000, heard: 4000), true)
        XCTAssertNil(sound(1, last: 4000, heard: 2999))
        XCTAssertEqual(sound(1, last: 8000, heard: 3000), false, "then a word again")
        XCTAssertEqual(sound(1, last: 1500, heard: 1500, way: .tickle), true)
        // The day's first touch gets a hello, but a shake or a thump is none.
        XCTAssertEqual([Touch.poke, .stroke, .hold, .pickup].map { word($0, hello: true) }, Array(repeating: .greeted, count: 4))
        XCTAssertEqual(word(.poke, ["asleep": true], hello: true), .woken)
        XCTAssertEqual(word(.shake, hello: true), .pokedAgain)
        XCTAssertNil(word(.thump, hello: true))
    }

    /// A touch's Moment says its word, then rests; the record says it was
    /// a touch's, so the day's speech doesn't count it.
    @MainActor func testATouchSpeaks() throws {
        let rig = rig()
        func poke(_ at: Int64, _ facts: Facts = [:], way: Touch.Way? = nil, face: String = "curious") -> (said: [Recording]?, touch: Bool) {
            let result = rig.run(Event(at: at, source: .device, type: .poke, specificType: "input", data: way.map { ["way": .string($0.rawValue)] } ?? [:]), facts, face: face)
            return (rig.sent.last?.say?.takes, result?.facts[MomentOutput.touchWordFact]?.bool == true)
        }
        XCTAssertEqual(poke(1000).said?.map { $0.says(.poked) }, [true])
        XCTAssertTrue(poke(100_000).touch)
        XCTAssertEqual(poke(102_000).said, [], "too soon after the last")
        XCTAssertFalse(poke(102_900).touch)
        XCTAssertEqual(poke(105_000).said?.map(\.kind), [.sound], "its word rests: a sound")
        XCTAssertEqual(poke(200_000, ["tickles": 1], way: .tickle).said?.map { $0.says(.playful) }, [true])
        XCTAssertEqual(poke(300_000, ["asleep": true]).said?.map { $0.says(.woken) }, [true])
        rig.run(Event(at: 400_000, source: .device, type: .gesture, specificType: "pickup"), [:], face: "happy")
        XCTAssertEqual(rig.sent.last?.say?.takes.map { $0.says(.lifted) }, [true])
        rig.run(Event(at: 500_000, source: .device, type: .gesture, specificType: "stroke"), [:], face: "affectionate")
        XCTAssertEqual(rig.sent.last?.say?.takes, [], "a stroke: the body answers")
        // On Quiet a touch is a small moment: nothing.
        let quiet = self.rig(talk: .quiet)
        quiet.run(Event(at: 1000, source: .device, type: .poke, specificType: "input"), [:], face: "curious")
        XCTAssertEqual(quiet.sent.last?.say?.takes, [])
        // The day's speech doesn't count a touch's word.
        var n = Normals.opening(day: "2026-12-24", Normals())
        let record = Event.did("Boop said Hey!", for: 1, action: MomentOutput.outputName, by: "brain", ok: true,
                               facts: ["takes": .array(["a"]), MomentOutput.touchWordFact: true], at: 1000)
        n = Normals.adding(record, line: nil, to: n)
        XCTAssertEqual(n.days.last?.spoken, 0)
    }

    /// You answer an agent that needed you within a minute: Boop thanks
    /// you, shortening its response as the day's speech fades.
    @MainActor func testAQuickAnswerIsThanked() throws {
        XCTAssertEqual(MomentRule.quickMs, 60_000)
        var end = Event(at: 5000, source: .claude, type: .needsYou, phase: .end, specificType: "PermissionRequest", session: "s1",
                        data: ["agent": "claude", "outcome": "done"])
        end.seq = Self.check.seq
        XCTAssertEqual(RulesDecision.read(end, facts: ["quick": true]).slot, .quick)
        XCTAssertEqual(RulesDecision.read(end, facts: ["quick": false]).slot, .other)
        func said(_ spoken: Int, quick: Bool, face: String = "none") -> Moment? {
            let rig = rig()
            var n = Normals.opening(day: "2026-12-24", Normals())
            n.days[0].spoken = spoken
            rig.react.remarking = MomentOutput.Remarking(normals: { n }, minutes: { _ in 0 })
            rig.run(end, ["quick": .bool(quick)], face: face)
            return rig.sent.first
        }
        let samples = rig()
        var words: [String] = [], motions: [String] = []
        for i in 0..<8 {
            end.at += 11 * 60_000  // past the ten minutes a spoken one lasts
            samples.sent = []
            samples.run(end, ["quick": true], face: "pleased")
            let m = try XCTUnwrap(samples.sent.last)
            let clip = try XCTUnwrap(m.clip)
            let word = try XCTUnwrap(m.say?.takes.first)
            XCTAssertTrue(MomentRule.acknowledgements.contains(clip))
            XCTAssertTrue(word.moods.contains("pleased"))
            if i > 0 {
                XCTAssertNotEqual(motions.last, clip)
                XCTAssertNotEqual(words.last, word.text)
            }
            words.append(word.text)
            motions.append(clip)
        }
        for word in words { XCTAssertTrue(Recording.saying(.answered).contains { $0.text == word }, word) }
        XCTAssertEqual(Set(words).count, 8, "the whole quick pool rotates, not just the first sentence")
        let quiet = rig(talk: .quiet)
        quiet.run(end, ["quick": true], face: "pleased")
        XCTAssertNil(quiet.sent.first?.clip)
        XCTAssertTrue(quiet.sent.first?.say?.takes.isEmpty ?? true)
        XCTAssertEqual(said(0, quick: true)?.mood, "pleased", "the rule's own face")
        XCTAssertNil(said(0, quick: false), "no verified answer")
        XCTAssertNotNil(said(100_000, quick: true)?.say?.text)
        end.data["requires_user_input"] = true
        let late = try XCTUnwrap(said(0, quick: false))
        let text = try XCTUnwrap(late.say?.text)
        XCTAssertFalse(text.lowercased().contains("quick"))
        XCTAssertTrue(MomentRule.acknowledgements.prefix(2).contains(late.clip ?? ""))
        end.data["outcome"] = "failed"
        XCTAssertNil(said(0, quick: false), "nothing for a cancellation")
    }

    /// On Quiet, no aside.
    @MainActor func testQuietShowsNoAside() throws {
        let rig = rig(talk: .quiet)
        rig.run(Self.check, check("failed", before: 0), face: "annoyed")
        XCTAssertNil(rig.sent.first?.sign)
    }

    /// A finished turn's aside says what the agent said it was doing: its
    /// last status card this turn, before the thread's name.
    @MainActor func testAFinishSaysWhatTheAgentWasDoing() throws {
        let log = Transcript.log()
        _ = log.append(Event(at: 100, source: .claude, type: .turn, phase: .start, specificType: "UserPromptSubmit", session: "s1"), now: 100)
        _ = log.append(Event(at: 200, source: .claude, type: .card, phase: .start, specificType: "status", session: "s1",
                             data: ["agent": "claude", "text": "drafting the outline"]), now: 200)
        _ = log.append(Event(at: 300, source: .claude, type: .card, phase: .start, specificType: "status", session: "s1",
                             data: ["agent": "claude", "text": "Writing the report"]), now: 300)
        var finish = Event(at: 1000, source: .claude, type: .turn, phase: .end, specificType: "Stop", session: "s1")
        finish = log.append(finish, now: 1000)
        let rig = rig()
        rig.react.macQuiet = { true }
        rig.facts = win()
        rig.react.run([MomentOutput.emotionKey: Answer(choice: "happy", probabilities: ["happy": 1])], now: finish, log: log.view(now: 1000))
        let aside = try XCTUnwrap(rig.sent.last?.sign)
        XCTAssertTrue(aside.lowercased().contains("writing the report"), aside)
    }
}
