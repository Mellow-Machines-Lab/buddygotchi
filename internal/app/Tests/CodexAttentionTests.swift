import AgentHooks
import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

final class CodexAttentionTests: XCTestCase {
    private let call = "call_testABC"

    /// Exercise both sides of the socket with text collection enabled.
    private func hook(_ rig: CoreRig, _ hook: String, _ fields: [String: Any] = [:]) throws {
        var json = fields
        json["session_id"] = "s1"
        json["hook_event_name"] = hook
        json["cwd"] = "/rig/landing"
        let payload = try JSONSerialization.data(withJSONObject: json)
        var line = try XCTUnwrap(HookLine.extract(agent: "codex", payload: payload, ts: rig.now,
                                                  env: ["__CFBundleIdentifier": "com.openai.codex"], keepText: true))
        line.name = "Checkout"
        let wire = line.encoded()
        let decoded = try XCTUnwrap(HookLine.decode(wire))
        let event = try XCTUnwrap(Adapter.event(from: decoded))
        for text in [String(decoding: wire, as: UTF8.self), event.jsonLine] {
            XCTAssertFalse(text.contains("Test?") || text.contains("\"yes\"") || text.contains("send_user_message_question_reply"))
        }
        rig.send(event)
    }

    private func ask(_ rig: CoreRig, result: String = #"{"accepted":true}"#) throws {
        try hook(rig, "UserPromptSubmit")
        var tool: [String: Any] = ["tool_name": "request_user_input_async", "tool_use_id": call,
                                   "tool_input": ["questions": [["question": "Test?"]]]]
        try hook(rig, "PreToolUse", tool)
        XCTAssertNil(rig.state.attn)
        rig.wait(29)
        tool["tool_response"] = result
        try hook(rig, "PostToolUse", tool)
    }

    private func reply(_ rig: CoreRig, to id: String) throws {
        let prompt = #"""
        <send_user_message_question_reply>
        [{"questionItemId":"[\"request_user_input_async\",\"\#(id)\",0]","question":"Test?","answer":"yes"}]
        </send_user_message_question_reply>
        """#
        try hook(rig, "UserPromptSubmit", ["prompt": prompt + "\n"])
    }

    func testAcceptedQuestionStaysWithItsDeskUntilMatchingReply() throws {
        let rig = CoreRig()
        rig.send(.turnStart, .codex, session: "other", project: "research")
        let start = rig.now
        try ask(rig)
        let card = try XCTUnwrap(rig.state.attn)
        XCTAssertEqual(card.kind, .question)
        XCTAssertEqual(card.name, "Checkout")
        let owners = [17: ThreadRef(agent: "codex", session: "s1"), 18: ThreadRef(agent: "codex", session: "other")]
        let crew = rig.core.crew(at: rig.now, opens: owners)
        XCTAssertEqual([crew.waiting, crew.working], [1, 1])
        let desk = try XCTUnwrap(crew.rows.first { $0.id == crew.owners[17] })
        XCTAssertEqual(desk.title, "Checkout")
        XCTAssertEqual(desk.status, .waiting)
        XCTAssertEqual(desk.kind, "question")
        XCTAssertEqual(desk.request, card.id)
        XCTAssertEqual(crew.rows.first { $0.id == crew.owners[18] }?.status, .working)

        rig.wait(4000)
        let web = ["tool_name": "web_search", "tool_use_id": "call_web"]
        try hook(rig, "PreToolUse", web)
        try hook(rig, "PermissionRequest", web)
        try hook(rig, "PostToolUse", web)
        try hook(rig, "PostCompact")
        try reply(rig, to: "call_unrelated")
        rig.wait(108_000)
        XCTAssertEqual(rig.state.attn?.id, card.id)
        XCTAssertEqual(rig.core.crew(at: rig.now, opens: owners).owners[17], desk.id)
        try reply(rig, to: call)
        XCTAssertNil(rig.state.attn)
        XCTAssertEqual(rig.core.sessions[SessionFold.key(.codex, "s1")]?.turn.startedAt, start)
        XCTAssertEqual(rig.core.crew(at: rig.now).working, 2)
        let events = rig.pipeline.transcript.events.filter { $0.session == "s1" }
        XCTAssertEqual(events.filter { $0.type == .turn && $0.phase == .start }.count, 1)
        let needs = events.filter { $0.type == .needsYou }
        XCTAssertEqual(needs.compactMap(\.phase), [.start, .end])
        XCTAssertEqual(needs.last?["outcome"]?.string, "done")
        XCTAssertEqual(needs.last?["requires_user_input"]?.bool, true)
        XCTAssertEqual(rig.views.compactMap { $0.facts["quick"]?.bool }, [false], "one late answer")
        XCTAssertEqual(rig.views.compactMap { $0.facts[TranscriptView.answerKindFact]?.string }, ["question"])
        let log = events.map(\.jsonLine).joined()
        XCTAssertFalse(log.contains("Test?") || log.contains("\"yes\"") || log.contains("send_user_message_question_reply"))
    }

    func testOnlyTheFrontQuestionRingsAndSpeaksDespiteTraffic() throws {
        let rig = CoreRig()
        rig.core.nudgeTalk = { .normal }
        rig.core.canRing = { true }
        try ask(rig)
        let id = try XCTUnwrap(rig.state.attn?.id)
        XCTAssertTrue(moments(rig.wait(2199)).isEmpty)
        let cue = try XCTUnwrap(moments(rig.wait(1)).first)
        XCTAssertEqual(cue.attentionID, id)
        XCTAssertEqual(Set(cue.args.keys), ["attn", "say"])
        XCTAssertEqual(cue.say?.takes.count, 1)
        rig.send(.turnStart, session: "other")
        rig.send(.needsYou, session: "other", tool: "ExitPlanMode")
        try reply(rig, to: "call_unrelated")
        let group = [cue] + moments(rig.wait(165_000)).filter { $0.attentionID != nil }
        XCTAssertTrue(group.allSatisfy { $0.name == "react" && $0.attentionID == id })
        let rings = group.filter { $0.ring }
        XCTAssertEqual(rings.count, 2, "the board already rang on arrival")
        XCTAssertTrue(rings.allSatisfy { Set($0.args.keys) == ["attn", "ring"] && $0.say == nil })
        let sent = rig.pipeline.transcript.events.filter { $0["nudge"] != nil }
        for n in 1...3 {
            let events = sent.filter { $0["nudge"]?.int == Int64(n) }
            let spoken = events.filter { $0["takes"] != nil }
            XCTAssertTrue((1...2).contains(spoken.count))
            XCTAssertTrue(events.allSatisfy { $0["request_kind"]?.string == "question" })
            let words = group.compactMap { $0.say?.takes.first }.filter { take in
                spoken.contains { $0["takes"]?.array?.first?.string == take.id }
            }
            XCTAssertEqual(words.map(\.meaning), spoken.count == 1 ? ["question"] : ["question", "shared"])
            XCTAssertTrue(spoken.allSatisfy { $0["takes"]?.array?.count == 1 && $0["message"] == nil })
            if n > 1 { XCTAssertEqual(events.first?["ring"]?.bool, true) }
        }
        let texts = group.compactMap { $0.say?.text }
        XCTAssertEqual(Set(texts).count, texts.count)
        XCTAssertTrue(moments(rig.wait(45_000)).filter { $0.attentionID != nil }.isEmpty)
        try reply(rig, to: call)
        let next = try XCTUnwrap(rig.state.attn?.id)
        XCTAssertNotEqual(next, id)
        XCTAssertEqual(rig.state.attn?.kind, .plan)
        XCTAssertTrue(moments(rig.wait(2199)).isEmpty)
        let handoff = try XCTUnwrap(moments(rig.wait(1)).first)
        XCTAssertEqual(handoff.attentionID, next)
        XCTAssertEqual(handoff.say?.takes.first?.meaning, "plan")
        _ = rig.core.dismiss(request: next, at: rig.now)
        XCTAssertTrue(moments(rig.wait(120_000)).filter { $0.attentionID != nil }.isEmpty)
    }

    func testScreenCheckInIsOneSharedLineOwnedByTheFrontRequest() throws {
        let rig = CoreRig()
        rig.core.onScreen = { true }
        rig.core.canRing = { true }
        rig.core.nudgeTalk = { .normal }
        try ask(rig)
        let id = try XCTUnwrap(rig.state.attn?.id)
        let start = rig.now
        rig.send(.turnStart, session: "other")
        rig.send(.needsYou, session: "other", tool: "ExitPlanMode")
        let rows = rig.core.crew(at: rig.now).rows
        XCTAssertEqual(rows.compactMap(\.checkInAt), [start + 8000])
        XCTAssertEqual(rows.first?.request, id)
        let first = moments(rig.wait(7999)).filter { $0.attentionID != nil }
        XCTAssertEqual(first.count, 1)
        XCTAssertEqual(first.first?.say?.takes.first?.meaning, "question")
        let follow = try XCTUnwrap(moments(rig.wait(1)).first { $0.attentionID != nil })
        XCTAssertEqual(follow.attentionID, id)
        XCTAssertFalse(follow.ring)
        XCTAssertEqual(follow.say?.takes.first?.meaning, "shared")
        XCTAssertEqual(follow.say?.takes.count, 1)
        XCTAssertEqual(rig.core.nudges.round, 1)
        try reply(rig, to: call)
        let next = try XCTUnwrap(rig.state.attn?.id)
        XCTAssertNotEqual(id, next)
        XCTAssertEqual(rig.core.crew(at: rig.now).rows.compactMap(\.checkInAt), [rig.now + 8000])
        let second = moments(rig.wait(8000)).filter { $0.attentionID != nil }
        XCTAssertEqual(second.map(\.attentionID), [next, next])
        XCTAssertEqual(second.compactMap { $0.say?.takes.first?.meaning }, ["plan", "shared"])
    }

    func testScreenCheckInStopsOnReplyAndRespectsSilence() throws {
        for why in ["reply", "mute", "quiet", "lock", "call", "switch"] {
            let rig = CoreRig()
            rig.core.onScreen = { true }
            rig.core.nudgeTalk = { .normal }
            try ask(rig)
            rig.wait(7999)
            switch why {
            case "reply": try reply(rig, to: call)
            case "mute": _ = rig.core.setVolume(0, at: rig.now)
            case "quiet": rig.core.nudgeTalk = { .quiet }
            case "lock": rig.core.screenLocked = true
            case "call": rig.core.along.onCall = true
            default: rig.core.onScreen = { false }
            }
            XCTAssertTrue(moments(rig.wait(4000)).filter { $0.attentionID != nil }.isEmpty, why)
            if ["reply", "lock", "call"].contains(why) {
                XCTAssertTrue(rig.core.crew(at: rig.now).rows.compactMap(\.checkInAt).isEmpty, why)
            }
        }
    }

    func testFastAnswerLetsTheNextDeskSpeakAfterTheGap() throws {
        let rig = CoreRig()
        rig.core.nudgeTalk = { .normal }
        try ask(rig)
        rig.send(.turnStart, session: "other")
        rig.send(.needsYou, session: "other", tool: "ExitPlanMode")
        XCTAssertEqual(moments(rig.wait(2200)).first?.say?.takes.first?.meaning, "question")
        try reply(rig, to: call)
        let next = try XCTUnwrap(rig.state.attn?.id)
        XCTAssertTrue(moments(rig.wait(3499)).filter { $0.attentionID != nil }.isEmpty)
        let cue = try XCTUnwrap(moments(rig.wait(1)).first { $0.attentionID != nil })
        XCTAssertEqual(cue.attentionID, next)
        XCTAssertEqual(cue.say?.takes.first?.meaning, "plan")
    }

    func testSameRequestKindCorrectionDoesNotRestartTheOpeningOrRenewTheBudget() {
        var schedule = Core.Nudges()
        func due(_ kind: StateSnapshot.Attention.Kind, _ t: Int64) -> Core.Nudges.Cue? {
            schedule.due(3, kind: kind, at: t, absent: false, audible: true)
        }
        XCTAssertNil(due(.approve, 0))
        XCTAssertNil(due(.question, 1500))
        XCTAssertEqual(due(.question, 2200), .call)
        XCTAssertNil(due(.plan, 2500))
        let early = stride(from: Int64(3000), through: 54_000, by: 250).compactMap { due(.plan, $0) }
        XCTAssertTrue(early.isEmpty)
        let rest = stride(from: Int64(54_250), through: 200_000, by: 250).compactMap { due(.plan, $0) }
        XCTAssertEqual(rest.filter { $0 == .ring }.count, 2)
        XCTAssertNil(due(.approve, 201_000))
        XCTAssertNil(due(.approve, 203_200))
        XCTAssertEqual(schedule.round, 3)
    }

    func testRandomPairsAndIncreasingIntervalsStayBounded() {
        checkIntervals(.approve, first: 26_000...30_000, second: 50_000...65_000)
        checkIntervals(.question, first: 45_000...60_000, second: 70_000...90_000)
        checkIntervals(.plan, first: 55_000...70_000, second: 90_000...110_000)
    }

    private func checkIntervals(_ kind: StateSnapshot.Attention.Kind, first: ClosedRange<Int>, second: ClosedRange<Int>) {
        var sizes = Set<Int>()
        for id in 1...64 {
            var schedule = Core.Nudges()
            var starts = [0], calls = [0, 0, 0]
            for t in stride(from: 0, through: 210_000, by: 250) {
                guard let cue = schedule.due(id, kind: kind, at: Int64(t), absent: false, audible: true) else { continue }
                XCTAssertFalse((19_000...25_000).contains(t))
                if cue == .ring { starts.append(t); continue }
                guard starts.count <= 3 else { XCTFail("extra reminder") }
                XCTAssertEqual(cue == .call, calls[starts.count - 1] == 0)
                calls[starts.count - 1] += 1
            }
            XCTAssertEqual(starts.count, 3)
            guard starts.count == 3 else { return }
            XCTAssertTrue(first.contains(starts[1]))
            XCTAssertTrue(second.contains(starts[2] - starts[1]))
            sizes.formUnion(calls)
        }
        XCTAssertEqual(sizes, [1, 2])
    }

    func testIdleKeepsTheCardAndResumesOnlyOnceAfterFreshInput() throws {
        let rig = CoreRig()
        rig.core.nudgeTalk = { .normal }
        rig.core.canRing = { true }
        rig.core.lastInputAt = rig.now - Core.Nudges.idleMs
        try ask(rig)
        let id = try XCTUnwrap(rig.state.attn?.id)
        XCTAssertEqual(rig.state.fields["vol"]?.int, 0)
        XCTAssertTrue(moments(rig.wait(140_000)).filter { $0.attentionID != nil }.isEmpty)
        rig.core.lastInputAt = rig.now
        rig.core.stateChanged(at: rig.now)
        XCTAssertEqual(rig.state.attn?.id, id)
        XCTAssertEqual(rig.state.fields["vol"]?.int, rig.core.config.volume)
        XCTAssertTrue(moments(rig.wait(4999)).isEmpty)
        let cue = try XCTUnwrap(moments(rig.wait(1)).first)
        XCTAssertTrue(cue.ring)
        XCTAssertEqual(cue.attentionID, id)
        try reply(rig, to: call)
        XCTAssertTrue(moments(rig.wait(120_000)).filter { $0.attentionID != nil }.isEmpty)
    }

    func testAbsenceDuringAPairDropsTheTailAndKeepsTheCap() {
        var schedule = Core.Nudges()
        func due(_ t: Int64, away: Bool = false) -> Core.Nudges.Cue? {
            schedule.due(2, kind: .approve, at: t, absent: away, audible: true)
        }
        XCTAssertNil(due(0))
        XCTAssertEqual(due(2200), .call)
        XCTAssertNil(due(3000, away: true))
        XCTAssertNil(due(6000, away: true))
        XCTAssertNil(due(15_000))
        XCTAssertNil(due(20_000), "do not interrupt the climb")
        XCTAssertEqual(due(26_000), .ring)
        XCTAssertNil(due(26_100, away: true))
        XCTAssertNil(due(50_000))
        XCTAssertEqual(due(55_000), .ring)
        XCTAssertNil(due(55_200, away: true))
        XCTAssertNil(due(60_000))
        XCTAssertNil(due(65_000), "no fourth round")
        schedule = Core.Nudges()
        XCTAssertNil(due(0))
        XCTAssertNil(due(2150, away: true))
        XCTAssertNil(due(30_000))
        XCTAssertEqual(due(35_000), .ring)
        XCTAssertEqual(schedule.round, 2, "the opening ding already played")
    }

    func testNoLateNudgeAfterAnswerCancellationReplayOrClockJump() throws {
        for end in ["answered", "cancelled", "replayed", "late"] {
            let rig = CoreRig()
            rig.core.nudgeTalk = { .normal }
            try ask(rig)
            switch end {
            case "answered": try reply(rig, to: call)
            case "cancelled": try hook(rig, "Interrupt")
            case "replayed":
                let copy = CoreRig()
                copy.core.nudgeTalk = { .normal }
                for event in rig.pipeline.transcript.events { copy.core.replay(event) }
                copy.now = rig.now
                XCTAssertTrue(moments(copy.wait(135_000)).isEmpty)
                XCTAssertNotNil(copy.state.attn)
                continue
            default:
                rig.now += 60_000
                XCTAssertTrue(moments(rig.wait(2000)).filter { $0.attentionID != nil }.isEmpty)
                continue
            }
            XCTAssertTrue(moments(rig.wait(135_000)).filter { $0.attentionID != nil }.isEmpty, end)
        }
    }

    func testRespectSilenceAndNeverCatchUpOnMissedSpeech() throws {
        for why in ["quiet", "hush", "mute", "call", "speaking", "mic", "lock", "away", "offline"] {
            let rig = CoreRig()
            rig.core.nudgeTalk = { .normal }
            rig.core.canRing = { true }
            try ask(rig)
            switch why {
            case "quiet": rig.core.nudgeTalk = { .quiet }
            case "hush": rig.core.quiet(at: rig.now)
            case "mute": _ = rig.core.setVolume(0, at: rig.now)
            case "call": rig.core.along.onCall = true
            case "speaking": rig.core.along.speaking = true
            case "mic": rig.talk(true)
            case "lock": rig.core.screenLocked = true
            case "away": rig.core.presence(away: true, at: rig.now)
            default: rig.core.nudgeTalk = { nil }
            }
            // Push-to-talk expires at 30 s. Start a second hold to cover
            // the question's first reminder window (45–60 s) as well.
            XCTAssertTrue(moments(rig.wait(40_000)).filter { $0.attentionID != nil }.isEmpty, why)
            if why == "mic" { rig.talk(true) }
            XCTAssertTrue(moments(rig.wait(28_000)).filter { $0.attentionID != nil }.isEmpty, why)
            XCTAssertNotNil(rig.state.attn)
            rig.core.nudgeTalk = { .normal }
            rig.core.endQuiet()
            rig.core.along.onCall = false
            rig.core.along.speaking = false
            rig.core.screenLocked = false
            rig.core.presence(away: false, at: rig.now)
            _ = rig.core.setVolume(4, at: rig.now)
            XCTAssertTrue(moments(rig.wait(4000)).filter { $0.attentionID != nil }.isEmpty, why)
        }
    }

    func testEndingATurnDoesNotAnswerItsOutstandingQuestion() throws {
        for stop in ["Stop", "Interrupt"] {
            let rig = CoreRig()
            try ask(rig)
            XCTAssertEqual(rig.state.attn?.kind, .question)
            try hook(rig, stop)
            XCTAssertNil(rig.state.attn)
            let ends = rig.pipeline.transcript.events.filter { $0.type == .needsYou && $0.phase == .end }
            XCTAssertEqual(ends.count, 1)
            XCTAssertNotEqual(ends.first?["outcome"]?.string, "done")
            XCTAssertFalse(rig.views.contains { $0.facts["quick"]?.bool == true })
        }
    }

    func testReplayOfAnOpenQuestionAndItsReply() throws {
        let first = CoreRig()
        try ask(first)
        let resumed = CoreRig()
        for event in first.pipeline.transcript.events { resumed.core.replay(event) }
        resumed.now = first.now + 3000
        resumed.wait(1)
        XCTAssertEqual(resumed.state.attn?.kind, .question)
        try reply(resumed, to: call)
        XCTAssertNil(resumed.state.attn)
        let closed = CoreRig()
        for event in first.pipeline.transcript.events { closed.core.replay(event) }
        for event in resumed.pipeline.transcript.events { closed.core.replay(event) }
        closed.now = resumed.now + 1000
        closed.wait(1)
        XCTAssertNil(closed.state.attn)
    }

    func testUnacceptedQuestionDoesNotAlert() throws {
        for result in [#"{"accepted":false}"#, #"{"accepted":true,"isError":true}"#] {
            let rig = CoreRig()
            rig.core.nudgeTalk = { .normal }
            try ask(rig, result: result)
            rig.wait(4000)
            XCTAssertNil(rig.state.attn)
            XCTAssertFalse(rig.pipeline.transcript.events.contains { $0.type == .needsYou })
        }
    }

    private func sample(_ rig: CoreRig, _ visible: [String: Bool], from targets: [Core.ApprovalTarget]? = nil) {
        let current = targets ?? rig.core.approvalTargets(at: rig.now)
        rig.core.displayApprovals(current, visible: visible, at: rig.now)
        rig.core.stateChanged(at: rig.now)
    }

    func testDesktopApprovalUsesSameDeskAndNudgeWithoutAnInventedAnswer() throws {
        let rig = CoreRig()
        rig.core.nudgeTalk = { .normal }
        rig.core.canRing = { true }
        try hook(rig, "UserPromptSubmit")
        let original = try XCTUnwrap(rig.core.crew(at: rig.now).rows.first?.id)
        sample(rig, ["s1": true])
        XCTAssertNil(rig.state.attn)
        rig.wait(1000)
        sample(rig, ["s1": true])
        let card = try XCTUnwrap(rig.state.attn)
        XCTAssertEqual(card.kind, .approve)
        XCTAssertTrue(rig.core.needsYouShowing)
        let desk = try XCTUnwrap(rig.core.crew(at: rig.now).rows.first)
        XCTAssertEqual(desk.id, original)
        XCTAssertEqual(desk.request, card.id)
        XCTAssertEqual(desk.kind, "approve")
        XCTAssertEqual(desk.status, .waiting)
        XCTAssertEqual(rig.core.crew(at: rig.now).working, 0)
        XCTAssertEqual(rig.core.sessionList(at: rig.now).first?.status, .waiting)
        XCTAssertEqual(rig.core.status(at: rig.now, results: [:], forLocalReply: true).first?.needsYou, true)
        XCTAssertEqual(rig.core.status(at: rig.now, results: [:]).first?.needsYou, false)
        XCTAssertTrue(rig.core.tracker.grouped(at: rig.now).waiting.isEmpty)
        rig.wait(1000)
        try hook(rig, "PostCompact")
        sample(rig, ["s1": true])
        XCTAssertEqual(rig.state.attn?.id, card.id)
        let speech = try XCTUnwrap(moments(rig.wait(1200)).first)
        XCTAssertEqual(speech.attentionID, card.id)
        XCTAssertEqual(speech.say?.takes.count, 1)
        sample(rig, ["s1": false])
        XCTAssertNil(rig.state.attn)
        XCTAssertFalse(rig.core.needsYouShowing)
        XCTAssertEqual(rig.core.crew(at: rig.now).working, 1)
        XCTAssertTrue(moments(rig.wait(30_000)).filter { $0.attentionID != nil }.isEmpty)
        XCTAssertFalse(rig.pipeline.transcript.events.contains { $0.type == .needsYou || $0["nudge"] != nil })
        XCTAssertTrue(rig.views.compactMap { $0.facts["quick"] }.isEmpty)
    }

    func testVisibleBadgeOnlyForSameActiveDesktopTurnAndExpiresWithoutEvidence() throws {
        let rig = CoreRig()
        rig.send(.turnStart, .codex, session: "cli")
        rig.send(.turnStart, .claude, session: "other")
        try hook(rig, "UserPromptSubmit")
        let first = rig.core.approvalTargets(at: rig.now)
        XCTAssertEqual(first.map(\.thread), ["s1"])
        sample(rig, ["s1": true])
        rig.wait(1000)
        sample(rig, ["s1": false])
        XCTAssertNil(rig.state.attn, "a transient badge must not ring")
        sample(rig, ["s1": true])
        rig.wait(1000)
        sample(rig, ["s1": true])
        XCTAssertNotNil(rig.state.attn)
        rig.wait(5000)
        XCTAssertNil(rig.state.attn)
        XCTAssertFalse(rig.core.needsYouShowing)
        rig.send(.turnEnd, .codex)
        rig.wait(1000)
        try hook(rig, "UserPromptSubmit")
        sample(rig, ["s1": true], from: first)
        rig.wait(1000)
        sample(rig, ["s1": true], from: first)
        XCTAssertNil(rig.state.attn)
        sample(rig, ["s1": true])
        rig.wait(1000)
        sample(rig, ["s1": true])
        XCTAssertNotNil(rig.state.attn)
        rig.send(.turnEnd, .codex)
        XCTAssertNil(rig.state.attn)
        XCTAssertTrue(rig.core.desktopApprovals.isEmpty)
    }

    func testApprovalDismissalSurvivesScrollAndOtherRequestsKeepTheirIDs() throws {
        let rig = CoreRig()
        try hook(rig, "UserPromptSubmit")
        rig.send(.turnStart, .codex, session: "two", app: HostApp.codex)
        for _ in 0..<2 {
            rig.wait(1000)
            sample(rig, ["s1": true, "two": true])
        }
        let first = try XCTUnwrap(rig.state.attn)
        XCTAssertEqual(first.more, 1)
        rig.core.dismiss(request: first.id, at: rig.now)
        let second = try XCTUnwrap(rig.state.attn)
        XCTAssertNotEqual(first.id, second.id)
        sample(rig, ["two": true])
        rig.wait(6000)
        XCTAssertNil(rig.state.attn)
        sample(rig, ["s1": true])
        rig.wait(1000)
        sample(rig, ["s1": true])
        XCTAssertNil(rig.state.attn)
        sample(rig, ["s1": false])
        sample(rig, ["s1": true])
        rig.wait(1000)
        sample(rig, ["s1": true])
        let third = try XCTUnwrap(rig.state.attn)
        XCTAssertNotEqual(third.id, first.id)
        rig.core.dismiss(request: first.id, at: rig.now)
        XCTAssertEqual(rig.state.attn?.id, third.id)
    }

    func testApprovalDoesNotOverrideAnInputQuestionOrClaudePermission() throws {
        let rig = CoreRig()
        try ask(rig)
        let question = try XCTUnwrap(rig.state.attn)
        rig.wait(1000)
        rig.send(.turnStart, session: "other")
        rig.send(.needsYou, session: "other", tool: "Bash")
        for _ in 0..<2 {
            rig.wait(1000)
            sample(rig, ["s1": true])
        }
        XCTAssertEqual(rig.state.attn?.id, question.id)
        XCTAssertEqual(rig.state.attn?.kind, .question)
        XCTAssertEqual(rig.state.attn?.more, 1)
        try reply(rig, to: call)
        let claude = try XCTUnwrap(rig.state.attn)
        XCTAssertEqual(claude.kind, .approve)
        for _ in 0..<2 {
            rig.wait(1000)
            sample(rig, ["s1": true])
        }
        XCTAssertEqual(rig.state.attn?.id, claude.id)
        XCTAssertEqual(rig.state.attn?.more, 1)
        rig.send(.turnEnd, session: "other")
        XCTAssertEqual(rig.state.attn?.agent, "codex")
        XCTAssertEqual(rig.state.attn?.kind, .approve)
        sample(rig, ["s1": false])
        XCTAssertNil(rig.state.attn)
        XCTAssertEqual(rig.views.compactMap { $0.facts[TranscriptView.answerKindFact]?.string }, ["question"])
    }

    func testApprovalBadgeRequiresExactUniqueIndexedTitleAndDistinctStatus() throws {
        typealias Row = CodexApprovalSidebar.Row
        let index = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: index) }
        let id = UUID().uuidString.lowercased(), other = UUID().uuidString.lowercased()
        func line(_ id: String, _ name: String) -> String {
            "{\"id\":\"\(id)\",\"thread_name\":\"\(name)\"}\n"
        }
        let title = "Desk 研究", badge = Row(title: title, status: "Needs approval")
        let records = line(id, "Before rename") + line(id, title) + line(other, "Needs approval")
        try Data(records.utf8).write(to: index)
        func read(_ rows: [Row]) -> [String: Bool]? { CodexApprovalReader.statuses(rows, index: index) }
        XCTAssertEqual(read([badge, Row(title: "Needs approval", status: "Working")]), [id: true, other: false])
        XCTAssertEqual(read([Row(title: title, status: "Needs input")]), [id: false])
        XCTAssertEqual(read([Row(title: title, status: "待审批")]), [id: true])
        XCTAssertEqual(read([Row(title: title, status: nil)]), [:])
        XCTAssertEqual(read([Row(title: "Before rename", status: "Needs approval")]), [:])
        XCTAssertEqual(read([badge, badge]), [:])
        try Data((records + line(other, title)).utf8).write(to: index)
        XCTAssertEqual(read([badge]), [:])
        for bad in [records + "{", records + "bad\n", String(repeating: "x", count: 8 * 1024 * 1024) + "\n"] {
            try Data(bad.utf8).write(to: index)
            XCTAssertNil(read([badge]))
        }
    }

    func testApprovalReadingRequiresSeparateConsent() throws {
        let decoder = JSONDecoder()
        var settings = try decoder.decode(AppSettings.self, from: Data(#"{"codexDesktopRecovery":true}"#.utf8))
        XCTAssertFalse(settings.codexApprovalAlerts)
        settings.codexDesktopRecovery = false
        settings.codexApprovalAlerts = true
        let saved = try decoder.decode(AppSettings.self, from: JSONEncoder().encode(settings))
        XCTAssertTrue(saved.codexApprovalAlerts)
        XCTAssertFalse(saved.codexDesktopRecovery)
    }

    func testRawCodexPermissionHookDoesNotAlertOrThankThePerson() throws {
        for delay: Int64 in [500, 5000, 120_000] {
            let rig = CoreRig()
            rig.send(.turnStart, .codex)
            rig.send(.activity, .codex, tool: "Bash", id: "running")
            let line = HookLine(agent: "codex", hook: "PermissionRequest", session: "s1", tool: "Bash", ts: rig.now)
            let event = try XCTUnwrap(Adapter.event(from: line))
            XCTAssertNil(event["requires_user_input"], "the hook has no post-routing proof")
            rig.send(event)
            rig.wait(delay)
            XCTAssertNil(rig.state.attn, "elapsed time must not invent an approval prompt")
            rig.send(.activity, .codex, tool: "Bash", id: "running", done: true)
            let needs = rig.log.compactMap { effect -> Event? in
                guard case .record(let e) = effect, e.type == .needsYou else { return nil }
                return e
            }
            XCTAssertTrue(needs.isEmpty, "no alert, answer or quick-thanks trigger")
        }
    }

    func testLegacyUnverifiedCodexAlertDoesNotReturnAfterRestart() {
        let rig = CoreRig()
        rig.core.replay(rig.event(.turnStart, .codex))
        var hook = rig.event(.needsYou, .codex, tool: "Bash")
        hook.data["requires_user_input"] = nil  // the previous build's record
        rig.core.replay(hook)
        let old = Event(at: rig.now + 3000, source: .boop, type: .needsYou, phase: .start,
                        specificType: Core.needsYou, session: "s1", data: ["agent": "codex"])
        rig.core.replay(old)
        rig.now += 5000
        let fx = rig.wait(0)
        XCTAssertNil(rig.state.attn)
        XCTAssertFalse(fx.effects.contains { effect in
            if case .record(let e) = effect { return e.type == .needsYou }
            return false
        }, "a stale inferred request must not generate a new end or thanks")
        var ended = old
        ended.kind = "needs_you_end"
        ended.data["outcome"] = "done"
        XCTAssertNil(rig.view.needs(old))
        XCTAssertNil(rig.view.needs(ended))
    }

    /// Only the test rig supplies a proven approval. A same-name tool
    /// result from a sibling must not clear it or consume a queued question.
    func testVerifiedPermissionAndQuestionKeepSeparateCallIDs() throws {
        let rig = CoreRig()
        rig.send(.turnStart, .codex)
        rig.send(.activity, .codex, tool: "shell", id: "call_a")
        rig.send(.activity, .codex, tool: "shell", id: "call_b")
        rig.send(.needsYou, .codex, tool: "shell", id: "call_a")
        rig.wait(SessionTracker.codexGraceMs + 500)
        let approval = try XCTUnwrap(rig.state.attn?.id)
        XCTAssertEqual(rig.state.attn?.kind, .approve)
        try hook(rig, "PreToolUse", ["tool_name":"request_user_input_async", "tool_use_id":call])
        try hook(rig, "PostToolUse", ["tool_name":"request_user_input_async", "tool_use_id":call,
                                      "tool_response":#"{"accepted":true}"#])
        rig.send(.activity, .codex, tool: "shell", id: "call_b", done: true)
        XCTAssertEqual(rig.state.attn?.id, approval)
        rig.send(.activity, .codex, tool: "shell", id: "call_a", done: true)
        let question = try XCTUnwrap(rig.state.attn?.id)
        XCTAssertNotEqual(question, approval)
        XCTAssertEqual(rig.state.attn?.kind, .question)
        try reply(rig, to: call)
        XCTAssertNil(rig.state.attn)
    }

    func testVerifiedAttentionSurvivesEventRoundTrip() throws {
        let e = AgentEvent(agent: .codex, kind: .tool, phase: .wait, hook: "VerifiedAttention",
                           session: "s1", at: 10, asking: .permission, requiresUserInput: true)
        let decoded = try XCTUnwrap(AgentEvent(Event(e)))
        XCTAssertEqual(decoded.requiresUserInput, true)
    }
}
