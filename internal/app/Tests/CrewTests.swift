import AgentHooks
import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

final class CrewTests: XCTestCase {
    func testDeskTouchesStayCareWhenARequestArrives() throws {
        let rig = CoreRig()
        rig.send(.turnStart, session: "a")
        rig.send(.turnStart, .codex, session: "b")
        rig.send(.needsYou, session: "a", tool: "AskUserQuestion")
        let desks = rig.core.crew(at: rig.now)
        XCTAssertEqual(desks.waiting, 1)
        XCTAssertEqual(desks.working, 1)
        for row in desks.rows {
            for touch in [Touch.poke, .poke, .poke, .stroke] {
                let step = rig.pipeline.petDesk(row.id, touch: touch, at: rig.now)
                XCTAssertEqual(step.recorded.compactMap { Touch($0) }, [touch])
                XCTAssertTrue(opened(Fx(step)).isEmpty)
                XCTAssertEqual(rig.core.crew(at: rig.now).rows.first?.request, desks.rows.first?.request)
                rig.wait(100)
            }
        }
        XCTAssertEqual(opened(rig.poke()).first?.session, "a", "An ordinary board tap still opens its request")
    }

    func testDeskTouchesCannotActOnAReplacementOrDuringListening() throws {
        let rig = CoreRig()
        rig.send(.turnStart)
        let id = try XCTUnwrap(rig.core.crew(at: rig.now).rows.first?.id)
        func ignored(_ touch: Touch) {
            let step = rig.pipeline.petDesk(id, touch: touch, at: rig.now)
            XCTAssertTrue(step.effects.isEmpty && step.recorded.isEmpty)
        }
        ignored(.swipe)
        rig.talk(true)
        ignored(.poke)
        rig.talk(false)
        rig.wait(Core.replyWaitMs + 1)
        rig.send(.turnEnd)
        let result = rig.pipeline.petDesk(id, touch: .stroke, at: rig.now)
        XCTAssertEqual(result.recorded.compactMap { Touch($0) }, [.stroke])
        XCTAssertTrue(opened(Fx(result)).isEmpty)
        rig.wait(Core.crewFinishMs + 1)
        rig.send(.turnStart, session: "another")
        ignored(.poke)
        ignored(.stroke)
    }

    func testWorkSoundsFollowTalkHushAndMuteEvenWithoutDeskChanges() throws {
        let rig = CoreRig()
        func snapshot(_ talk: Talk = .normal) -> CrewSnapshot {
            var desks = rig.core.crew(at: rig.now)
            desks.workSoundsAllowed = rig.core.allowsWorkSounds(for: desks, talk: talk, at: rig.now)
            return desks
        }
        XCTAssertFalse(snapshot().workSoundsAllowed)
        rig.send(.turnStart)
        let normal = snapshot()
        XCTAssertTrue(normal.workSoundsAllowed)
        XCTAssertFalse(snapshot(.quiet).workSoundsAllowed)
        let data = try JSONEncoder().encode(normal)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["workSoundsAllowed"] as? Bool, true)
        rig.core.quiet(forMs: 500, at: rig.now)
        XCTAssertEqual(snapshot().rows, normal.rows)
        XCTAssertNotEqual(snapshot(), normal)
        rig.wait(499)
        XCTAssertFalse(snapshot().workSoundsAllowed)
        rig.wait(1)
        XCTAssertTrue(snapshot().workSoundsAllowed)
        _ = rig.core.setVolume(0, at: rig.now)
        XCTAssertFalse(snapshot().workSoundsAllowed)
        _ = rig.core.setVolume(1, at: rig.now)
        XCTAssertTrue(snapshot().workSoundsAllowed)
    }

    func testWorkSoundsPauseForCallsListeningAttentionAndAbsence() {
        let rig = CoreRig()
        func allowed() -> Bool {
            rig.core.allowsWorkSounds(for: rig.core.crew(at: rig.now), talk: .normal, at: rig.now)
        }
        rig.send(.turnStart)
        rig.send(.turnStart, session: "other")
        XCTAssertTrue(allowed())
        rig.core.along.onCall = true
        XCTAssertFalse(allowed())
        rig.core.along.onCall = false
        rig.core.along.speaking = true
        XCTAssertFalse(allowed())
        rig.core.along.speaking = false
        rig.core.screenLocked = true
        XCTAssertFalse(allowed())
        rig.core.screenLocked = false
        rig.core.presence(away: true, at: rig.now)
        XCTAssertFalse(allowed())
        rig.core.presence(away: false, at: rig.now)
        XCTAssertTrue(allowed())
        rig.talk(true)
        XCTAssertFalse(allowed())
        rig.talk(false)
        XCTAssertFalse(allowed(), "Keep quiet while Boop waits for the reply")
        rig.wait(Core.replyWaitMs)
        XCTAssertTrue(allowed())
        rig.send(.needsYou, session: "other", tool: "AskUserQuestion")
        XCTAssertFalse(allowed(), "A second working desk should never compete with an alert")
    }

    func testEachDeskKeepsItsOwnHeldActivity() {
        let rig = CoreRig()
        rig.send(.turnStart, session: "build")
        rig.send(.turnStart, .codex, session: "edit")
        rig.send(.turnStart, session: "chat")
        rig.send(.activity, session: "build", tool: "Read", id: "r")
        rig.send(.activity, session: "build", tool: "Bash", id: "b")
        rig.send(.activity, .codex, session: "edit", tool: "apply_patch", id: "e")
        let working = rig.core.crew(at: rig.now)
        XCTAssertEqual(working.rows.map(\.act), ["terminal", "tool_use", "chat_lean"])
        rig.send(.activity, session: "build", tool: "Bash", id: "b", done: true)
        rig.wait(Core.poseHoldMs - 1)
        XCTAssertEqual(rig.core.crew(at: rig.now), working)
        rig.wait(1)
        XCTAssertEqual(rig.core.crew(at: rig.now).rows.map(\.act), ["analyzing", "tool_use", "chat_wondering"])

        rig.wait(Core.waitingMs + Core.poseHoldMs)
        let quiet = rig.core.crew(at: rig.now)
        XCTAssertEqual(quiet.rows.map(\.act), ["waiting", "waiting", "chat_waiting"])
        XCTAssertEqual(quiet.working, 3)
        XCTAssertEqual(quiet.waiting, 0)
        XCTAssertTrue(quiet.rows.allSatisfy { $0.request == 0 && $0.requestedAt == nil && $0.finishedAt == nil })
        XCTAssertNil(rig.state.attn)
    }

    func testChatsFollowTheirOwnLastActivityAndWorkResumesWithoutAChatPose() {
        let rig = CoreRig()
        rig.send(.turnStart, session: "chat")
        rig.wait(30_000)
        let desktop = CodexLiveTurn(thread: "other", turn: "first", start: rig.now - 40_000,
                                    last: rig.now - 4000, tool: nil, toolAt: nil)
        rig.core.displayCodex([desktop], at: rig.now)
        rig.wait(100)
        let chats = rig.core.crew(at: rig.now)
        XCTAssertEqual(chats.rows.map(\.act), ["chat_bored", "chat_wondering"])
        XCTAssertEqual(chats.rows.first?.act, rig.state.activity)
        rig.atWork(session: "chat")
        XCTAssertEqual(rig.core.crew(at: rig.now).rows.map(\.act), ["working", "chat_wondering"])
        XCTAssertEqual(rig.state.visual, "working")
    }

    func testMomentOwnersMatchOnlyVisibleRowsByAgentAndSession() throws {
        let rig = CoreRig()
        let shared = "private-session"
        rig.send(.turnStart, .codex, session: shared)
        rig.wait(500)
        rig.send(.turnStart, .claude, session: shared)
        let opens = [
            15: ThreadRef(agent: "codex", session: shared),
            16: ThreadRef(agent: "claude", session: shared),
            17: ThreadRef(agent: "other", session: shared),
            18: ThreadRef(agent: "codex", session: "absent")
        ]
        func crew() -> CrewSnapshot { rig.core.crew(at: rig.now, opens: opens) }
        let initial = crew()
        let codex = try XCTUnwrap(initial.rows.first { $0.client == "codex" })
        let claude = try XCTUnwrap(initial.rows.first { $0.client == "claude" })
        XCTAssertEqual(initial.watched, claude.id)
        XCTAssertEqual(initial.owners, [15: codex.id, 16: claude.id])
        rig.wait(500)
        XCTAssertEqual(crew(), initial)
        let data = try JSONEncoder().encode(initial)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains(shared))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["owners"] as? [String: Int], ["15": codex.id, "16": claude.id])
        XCTAssertEqual(json["watched"] as? Int, claude.id)

        rig.core.swipeAgent(by: 1, at: rig.now)
        XCTAssertEqual(crew().watched, codex.id)
        rig.send(.turnEnd, .codex, session: shared)
        XCTAssertEqual(crew().owners, initial.owners)
        rig.wait(Core.crewFinishMs)
        XCTAssertEqual(crew().owners, [16: claude.id])
        XCTAssertNil(crew().watched, "The board still follows the swiped idle thread outside Fleet")
        XCTAssertTrue(rig.core.crew(at: rig.now).owners.isEmpty)
    }

    func testRequestAndResultTimesSurviveTicksAndSerializeOnlyOnTheirDesks() throws {
        let rig = CoreRig()
        rig.send(.turnStart, session: "a")
        rig.send(.turnStart, session: "b")
        let asked = rig.now
        rig.send(.needsYou, session: "a", tool: "AskUserQuestion")
        rig.wait(1500)
        let ended = rig.now
        rig.send(.turnEnd, session: "b")
        let both = rig.core.crew(at: rig.now)
        XCTAssertEqual(both.rows.map(\.status), [.waiting, .done])
        XCTAssertEqual(both.rows.map(\.requestedAt), [asked, nil])
        XCTAssertEqual(both.rows.map(\.finishedAt), [nil, ended])
        rig.wait(3000)
        XCTAssertEqual(rig.core.crew(at: rig.now), both)
        rig.send(.needsYou, session: "a", tool: "AskUserQuestion")
        XCTAssertEqual(rig.core.crew(at: rig.now).rows, both.rows)

        let data = try JSONEncoder().encode(both.rows)
        let rows = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        XCTAssertEqual(rows.first?["requestedAt"] as? Int64, asked)
        XCTAssertNil(rows.first?["finishedAt"])
        XCTAssertEqual(rows.last?["finishedAt"] as? Int64, ended)
        XCTAssertNil(rows.last?["requestedAt"])
        rig.send(.activity, session: "a", tool: "AskUserQuestion", done: true)
        rig.send(.turnStart, session: "b")
        XCTAssertTrue(rig.core.crew(at: rig.now).rows.allSatisfy { $0.requestedAt == nil && $0.finishedAt == nil })
    }

    func testVerifiedCodexWaitStartsAfterGraceEvenIfTheTickIsLate() throws {
        let rig = CoreRig()
        rig.send(.turnStart, .codex)
        // Only this rig's verified input can reach the grace period.
        rig.send(.needsYou, .codex, tool: "shell")
        let pending = try XCTUnwrap(rig.core.crew(at: rig.now).rows.first)
        XCTAssertEqual(pending.status, .working)
        XCTAssertEqual(pending.act, "waiting")
        XCTAssertNil(pending.requestedAt)
        rig.tick(after: SessionTracker.codexGraceMs + 750)
        let shown = try XCTUnwrap(rig.core.crew(at: rig.now).rows.first)
        XCTAssertEqual(shown.status, .waiting)
        XCTAssertEqual(shown.request, rig.state.attn?.id)
        XCTAssertEqual(shown.requestedAt, CoreRig.start + SessionTracker.codexGraceMs)
    }

    func testEachSessionKeepsItsDrawerNumberAsRequestsOverlap() throws {
        let rig = CoreRig(workStream: true)
        for i in 1...10 {
            rig.send(.turnStart, session: "s\(i)", project: "p\(i)")
        }
        rig.send(.sessionStart, session: "idle")
        rig.send(.subagentStart, session: "s1", subagent: "helper")
        let start = rig.core.crew(at: rig.now)
        XCTAssertEqual(start.rows.count, 10)
        XCTAssertEqual(start.working, 10)
        XCTAssertEqual(Set(start.rows.map(\.id)).count, 10)
        XCTAssertFalse(start.rows.contains { $0.id == 0 })
        rig.send(.needsYou, session: "s10", tool: "AskUserQuestion")
        rig.send(.needsYou, session: "s2", tool: "ExitPlanMode")
        let asking = rig.core.crew(at: rig.now)
        XCTAssertEqual([asking.waiting, asking.working, asking.finished], [2, 8, 0])
        XCTAssertEqual(asking.rows.prefix(2).map(\.id), [start.rows[9].id, start.rows[1].id])
        XCTAssertEqual(asking.rows.prefix(2).map(\.kind), ["question", "plan"])
        XCTAssertEqual(asking.rows.first?.request, rig.state.attn?.id)
        XCTAssertEqual(rig.state.attn?.more, 1)
        XCTAssertTrue(rig.state.pips.isEmpty)
        let request = asking.rows[1]
        rig.send(.activity, session: "s10", tool: "AskUserQuestion", failed: false)
        XCTAssertEqual(rig.core.crew(at: rig.now).rows.first, request)
        rig.pipeline.drawer(open: true, at: rig.now)
        XCTAssertEqual(rig.state.list?.first?.id, request.id)
        _ = rig.core.dismiss(request: request.request, at: rig.now)
        XCTAssertFalse(rig.core.crew(at: rig.now).rows.contains { $0.id == request.id })
    }

    func testTwoAskersShareOneDeskAndTheSecondGetsANewRequest() throws {
        let rig = CoreRig()
        rig.send(.turnStart)
        rig.send(.needsYou, subagent: "a", tool: "Bash")
        rig.wait(1000)
        rig.send(.needsYou, subagent: "b", tool: "Edit")
        let before = rig.core.crew(at: rig.now)
        XCTAssertEqual(before.rows.count, 1)
        let first = try XCTUnwrap(before.rows.first)
        rig.send(.activity, subagent: "a", tool: "Bash", failed: false)
        let next = try XCTUnwrap(rig.core.crew(at: rig.now).rows.first)
        XCTAssertEqual(next.status, .waiting)
        XCTAssertEqual(next.id, first.id)
        XCTAssertNotEqual(next.request, first.request)
        XCTAssertEqual(next.request, rig.state.attn?.id)
        XCTAssertEqual(next.requestedAt, CoreRig.start)
    }

    func testFinishesKeepTheirOwnOutcomeAndExpireIndependently() {
        let rig = CoreRig()
        for id in ["a", "b", "c", "d"] { rig.send(.turnStart, session: id) }
        let original = rig.core.crew(at: rig.now)
        rig.send(.turnEnd, session: "a")
        rig.wait(500)
        rig.send(.turnFailed, session: "b")
        rig.send(.turnStopped, session: "c")
        rig.send(.needsYou, session: "d", tool: "Bash")
        let mixed = rig.core.crew(at: rig.now)
        XCTAssertEqual([mixed.waiting, mixed.working, mixed.finished], [1, 0, 3])
        XCTAssertEqual(mixed.rows.map(\.status), [.waiting, .done, .failed, .stopped])
        XCTAssertEqual(mixed.rows[1].id, original.rows[0].id)
        XCTAssertTrue(mixed.rows.dropFirst().allSatisfy { $0.request == 0 && $0.kind.isEmpty })
        rig.send(.turnStart, session: "c")
        rig.wait(Core.crewFinishMs - 500)
        XCTAssertEqual(rig.core.crew(at: rig.now).rows.map(\.status), [.waiting, .working, .failed])
        rig.wait(500)
        XCTAssertEqual(rig.core.crew(at: rig.now).finished, 0)
        XCTAssertTrue(rig.core.crewFinishes.isEmpty)
    }

    func testReplayAndStrayStopsNeverProduceFinishes() {
        let rig = CoreRig()
        rig.core.replay(rig.event(.turnStart))
        rig.core.replay(rig.event(.turnEnd))
        rig.send(.turnEnd)
        XCTAssertTrue(rig.core.crew(at: rig.now).rows.isEmpty)
        rig.send(.turnStart)
        rig.wait(31_000)
        rig.send(.turnStopped, notice: true)
        XCTAssertTrue(rig.core.crew(at: rig.now).rows.isEmpty)
        rig.send(.turnStart)
        rig.send(.turnEnd)
        rig.send(.sessionEnd)
        XCTAssertTrue(rig.core.crew(at: rig.now).rows.isEmpty)
    }

    func testCodexDesktopRecoveryAndUnverifiedPermissionsStayDisplayOnly() throws {
        let rig = CoreRig()
        let t = CodexLiveTurn(thread: "s1", turn: "t", start: rig.now - 2000, last: rig.now,
                              tool: "commandExecution", toolAt: rig.now)
        rig.core.displayCodex([t], at: rig.now)
        rig.wait(100)
        let initial = try XCTUnwrap(rig.core.crew(at: rig.now).rows.first)
        XCTAssertEqual(initial.client, "codex")
        XCTAssertEqual(initial.status, .working)
        XCTAssertEqual(initial.act, "terminal")
        XCTAssertNil(initial.requestedAt)
        XCTAssertNil(initial.finishedAt)
        rig.core.displayCodex([], ended: ["s1": rig.now], at: rig.now)
        rig.wait(100)
        XCTAssertTrue(rig.core.crew(at: rig.now).rows.isEmpty)

        rig.send(.turnStart, .codex)
        var hook = rig.event(.needsYou, .codex, tool: "Bash")
        hook.data["requires_user_input"] = nil
        rig.send(hook)
        rig.wait(5000)
        let crew = rig.core.crew(at: rig.now)
        XCTAssertEqual(crew.rows.map(\.status), [.working])
        XCTAssertEqual(crew.rows.first?.request, 0)
        XCTAssertNil(crew.rows.first?.requestedAt)
        XCTAssertEqual(crew.waiting, 0)
    }

    func testSameIDAcrossClientsAndCJKLabelsStayDistinctAndLocal() throws {
        let rig = CoreRig()
        var e = rig.event(.turnStart, .codex, prompt: "private input")
        e.data["name"] = "跨境结账"
        rig.send(e)
        rig.send(.turnStart, .claude)
        let before = rig.core.snapshot(at: rig.now)
        let crew = rig.core.crew(at: rig.now)
        XCTAssertEqual(crew.rows.map(\.client), ["codex", "claude"])
        XCTAssertEqual(crew.rows.first?.title, "跨境结账")
        XCTAssertEqual(Set(crew.rows.map(\.id)).count, 2)
        let data = try JSONEncoder().encode(crew)
        let json = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(json.contains("private input"))
        XCTAssertFalse(json.contains("s1"))
        XCTAssertEqual(before, rig.core.snapshot(at: rig.now))
    }
}
