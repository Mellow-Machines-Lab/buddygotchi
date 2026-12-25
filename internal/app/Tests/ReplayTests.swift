import Foundation
import XCTest
@testable import BoopKit

/// Replaying the fixtures prints the expected `state` snapshots
/// and rules' reactions.
final class ReplayTests: XCTestCase {
    /// Each snapshot as `+time base attn waiting`, e.g. `+3.0s idle claude/jetpack 1`,
    /// counting 1 + `attn.more` waiting, with `/act` after the base while
    /// there's one (`+2.0s working/terminal - 0`); each rule's reaction as
    /// `+time name`. The work
    /// stream is off: its tests are `WorkStreamTests`.
    func summary(_ fixture: String, agent: String) throws -> [String] {
        let path = HookFixtures.agentHooks.appendingPathComponent(fixture).path
        var replay = Replay(agent: agent)
        replay.workStream = false
        let lines = replay.run(try Replay.steps(fromFile: path), statesOnly: true)
        return try lines.map { line in
            let parts = line.split(separator: " ", maxSplits: 2).map(String.init)
            let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(parts[2].utf8)) as? [String: Any])
            if parts[1] == "do" {
                let args = object["args"] as? [String: Any] ?? [:]
                XCTAssertNil(args["mood"], "a rule's reaction has no face of the brain's")
                return [parts[0], object["name"] as? String ?? "-"]
                    .joined(separator: " ")
            }
            XCTAssertEqual(parts[1], "state")
            let attn = object["attn"] as? [String: Any]
            let who = attn.map { "\($0["agent"]!)/\($0["project"]!)" } ?? "-"
            let waiting = attn.map { ($0["more"] as! Int) + 1 } ?? 0
            let look = (object["base"] as! String) + ((object["act"] as? String).map { "/" + $0 } ?? "")
            let helpers = (object["helpers"] as? Int).map { " +\($0) helper" + ($0 == 1 ? "" : "s") } ?? ""
            // The tier reached, working's or idle's, which a state is sent
            // for.
            let tiers = Set(Tags.tiers.map(\.tag))
            let tier = (object["when"] as? [String] ?? []).first(where: tiers.contains).map { " " + $0 } ?? ""
            return "\(parts[0]) \(look) \(who) \(waiting)\(helpers)\(tier)"
        }
    }

    /// Claude has no hook for the moment you approve, so
    /// "needs you" clears when the approved two-minute build finishes.
    /// The build shows as a terminal until "needs you"
    /// covers it, and nothing is left of it once it has finished.
    func testClaudePermissionShowsAtOnceAndClearsWhenTheApprovedToolFinishes() throws {
        let got = try summary("claude-code/synthetic/permission.jsonl", agent: "claude")
        XCTAssertEqual(got, [
            "+0.0s idle - 0",
            "+1.0s working/chat_lean - 0",
            "+2.0s working/terminal - 0",
            "+3.0s idle claude/jetpack 1",
            "+125.0s working - 0 tier1",
            "+301.0s working - 0 tier2",
            "+526.0s idle - 0",
        ])
    }

    /// Two parallel subagents in one session; a1 waits on
    /// a permission prompt while a2 keeps reading and editing. "Needs you"
    /// stays until a1's call runs.
    /// The fixture's a2 starts an edit that never ends, which shows once
    /// the request clears; a1's command, which had no `tool_use_id`, ends
    /// its own call, not a2's.
    func testASiblingSubagentKeepsWorkingWhileOneWaits() throws {
        let got = try summary("claude-code/synthetic/subagents.jsonl", agent: "claude")
        XCTAssertEqual(got, [
            "+0.0s idle - 0",
            "+1.0s working/chat_lean - 0",
            "+2.0s working/terminal - 0",
            "+3.0s idle claude/landing 1",
            "+71.0s working/tool_use - 0 tier1",
            "+72.0s idle - 0",
        ])
    }

    /// Two parallel subagents; a1 asks and you deny it, and
    /// it ends without another tool call. a2's end leaves a1's request up,
    /// a1's own `SubagentStop` answers it while the main agent works on,
    /// and a subagent that ends after the turn leaves the session idle.
    /// With no `SubagentStart` in its hooks, the main agent's `Agent`
    /// calls show running, and hold their 3 s; a1's denied command shows nothing more.
    func testADeniedSubagentsEndAnswersItsRequest() throws {
        let got = try summary("claude-code/synthetic/subagent-denied.jsonl", agent: "claude")
        XCTAssertEqual(got, [
            "+0.0s idle - 0",
            "+1.0s working/chat_lean - 0",
            "+2.0s working/terminal - 0",
            "+5.0s idle claude/landing 1",
            "+31.0s working/terminal - 0",
            "+35.0s working - 0",
            "+35.0s idle - 0",
            "+95.0s idle - 0 tier1",
        ])
    }

    /// The tests show as running, through the reviewer's look, which is
    /// over before running has shown its 3 s.
    func testCodexRequestItsReviewerHandlesNeverShows() throws {
        let got = try summary("codex/synthetic/approval-reviewed.jsonl", agent: "codex")
        XCTAssertEqual(got, [
            "+0.0s idle - 0",
            "+1.0s working/chat_lean - 0",
            "+2.0s working/terminal - 0",
            "+7.5s working - 0",
            "+25.5s idle - 0",
        ])
    }

    /// A long gap between the permission hook and the result is not proof
    /// that Codex asked a person. The command keeps its working pose.
    func testSlowCodexPermissionHookKeepsWorkingWithoutAttention() throws {
        let got = try summary("codex/synthetic/approval-asked.jsonl", agent: "codex")
        XCTAssertEqual(got, [
            "+0.0s idle - 0",
            "+1.0s working/chat_lean - 0",
            "+2.0s working/terminal - 0",
            "+17.0s working - 0",
            "+55.0s idle - 0",
        ])
    }

    /// One Claude session through every activity
    /// and every reaction of the rules: chat until its first edit, through
    /// plan mode, a read, a web search and a shell read; then an edit (typing),
    /// failing tests, a helper sent off and back and a build (running),
    /// which goes quiet (waiting), Esc, then a resume and a new task.
    func testAClaudeSessionShowsEveryActivityAndRuleReaction() throws {
        let got = try summary("claude-code/synthetic/states.jsonl", agent: "claude")
        XCTAssertEqual(got, [
            "+0.0s idle - 0",
            "+1.0s working/chat_lean - 0",
            "+10.0s working/chat_wondering - 0",
            "+11.0s working/chat_lean - 0",
            "+15.0s working/chat_wondering - 0",
            "+15.0s working/tool_use - 0",
            "+17.0s working/terminal - 0",
            "+20.0s working/terminal - 0 +1 helper",
            "+23.0s working/terminal - 0",
            "+47.0s working/waiting - 0",
            "+51.0s idle - 0",
            "+53.0s working/chat_lean - 0",
            "+54.0s idle - 0",
        ])
    }

    /// The synthetic Codex session includes a compaction and a read
    /// before its first command. It has no web, helper or failure events.
    func testACodexSessionShowsWhatItsHooksReport() throws {
        let got = try summary("codex/synthetic/states.jsonl", agent: "codex")
        XCTAssertEqual(got, [
            "+0.0s idle - 0",
            "+1.0s working/chat_lean - 0",
            "+7.0s working/chat_wondering - 0",
            "+7.0s working/terminal - 0",
            "+11.0s working - 0",
            "+11.0s working/terminal - 0",
            "+33.0s working/waiting - 0",
            "+37.0s idle - 0",
        ])
    }

    func testRecordedClaudeSession() throws {
        let path = HookFixtures.agentHooks.appendingPathComponent("claude-code/2026-09-08/tenth-try.jsonl").path
        var replay = Replay(agent: "claude")
        replay.gapMs = 5000
        let lines = replay.run(try Replay.steps(fromFile: path))
        let effects = lines.filter { $0.hasPrefix("+") }.map { $0.split(separator: " ", maxSplits: 1)[1] }
        let rules = effects.filter { $0.hasPrefix("do ") && !$0.contains(#""name":"call""#) }
        XCTAssertEqual(rules, [], "the rules play nothing at a start; the finish is the brain's")
        // The test runs are a work act, in `state`.
        XCTAssertTrue(effects.contains { $0.hasPrefix("state") && $0.contains(#""wact":["tests","running tests"]"#) }, "\(effects)")
        XCTAssertTrue(effects.contains(#"view last_message · claude finished turn 1 on "fixture-project": done, a long turn, 10 tool calls."#), "\(effects)")
        let states = effects.filter { $0.hasPrefix("state") }
        // A tier reached mid-run sends a state too: count the runs.
        let testing = states.map { $0.contains(#""wact":["tests","running tests"]"#) }
        XCTAssertEqual(zip([false] + testing, testing).filter { !$0 && $1 }.count, 10, "each of the ten test runs")
        let bases = states.compactMap { line -> String? in
            line.range(of: #""base":"[a-z]+""#, options: .regularExpression).map { String(line[$0]) }
        }
        XCTAssertEqual(bases.reduce(into: [String]()) { if $0.last != $1 { $0.append($1) } },
                       [#""base":"idle""#, #""base":"working""#, #""base":"idle""#])
        XCTAssertFalse(lines.joined().contains("PRIVATE_OUTPUT"), "no tool output")
        XCTAssertFalse(lines.joined().contains("PRIVATE_CLOSING"), "nor the agent's last message: only its reading")
    }

    /// The J1 fixtures carry boopctl e2e checkpoints; replay skips them and
    /// treats a clock jump as time passing.
    func testE2ECheckpointsAreSkipped() throws {
        let path = HookFixtures.e2e.appendingPathComponent("claude/session.jsonl").path
        let steps = try Replay.steps(fromFile: path)
        XCTAssertTrue(steps.contains(.advance(400_000)))
        let lines = Replay(agent: "claude").run(steps)
        XCTAssertFalse(lines.contains { $0.hasPrefix("# skipped") })
        XCTAssertTrue(lines.contains { $0.contains("view last_message") && $0.contains(": done, a ") }, "a finish with a message, in its reading")
        XCTAssertTrue(lines.contains { $0.contains(": stopped, a ") }, "its last turn hit a rate limit: cut off, not failed")
        XCTAssertFalse(lines.contains { $0.contains(#"do {"name":"stopped""#) }, "which has no rule reaction")
    }
}
