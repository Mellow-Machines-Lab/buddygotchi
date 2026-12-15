import AgentHooks
import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

final class CodexAttentionTests: XCTestCase {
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
