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
        let log = events.map(\.jsonLine).joined()
        XCTAssertFalse(log.contains("Test?") || log.contains("\"yes\"") || log.contains("send_user_message_question_reply"))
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
            try ask(rig, result: result)
            rig.wait(4000)
            XCTAssertNil(rig.state.attn)
            XCTAssertFalse(rig.pipeline.transcript.events.contains { $0.type == .needsYou })
        }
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

    func testVerifiedAttentionSurvivesEventRoundTrip() throws {
        let e = AgentEvent(agent: .codex, kind: .tool, phase: .wait, hook: "VerifiedAttention",
                           session: "s1", at: 10, asking: .permission, requiresUserInput: true)
        let decoded = try XCTUnwrap(AgentEvent(Event(e)))
        XCTAssertEqual(decoded.requiresUserInput, true)
    }
}
