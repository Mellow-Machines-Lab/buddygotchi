import AgentHooks
import BoopDevKit
import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

/// The hooks the rig sends, by what they mean to the rules: each becomes
/// the raw event its hook does.
enum Hook: String, CaseIterable {
    case sessionStart, turnStart, activity, needsYou, turnEnd, turnFailed, turnStopped, subagentStart, subagentEnd,
         sessionEnd
}

/// What one input did: the core's effects and the view events made. An
/// array literal is effects alone.
struct Fx: Equatable, ExpressibleByArrayLiteral {
    var effects: [CoreEffect] = []
    var views: [ViewEvent] = []

    init(_ step: Pipeline.Step) {
        effects = step.effects
        views = step.views
    }

    init() {}

    init(arrayLiteral effects: CoreEffect...) { self.effects = effects }

    static func + (a: Fx, b: Fx) -> Fx {
        var out = a
        out.effects += b.effects
        out.views += b.views
        return out
    }

    static func += (a: inout Fx, b: Fx) { a = a + b }

    func contains(_ effect: CoreEffect) -> Bool { effects.contains(effect) }
    func contains(where predicate: (CoreEffect) -> Bool) -> Bool { effects.contains(where: predicate) }
}

/// Drives a pipeline (a core and a view) with a virtual clock. Starts
/// 2026-10-14 14:00 UTC, a Wednesday afternoon, with today already started.
final class CoreRig {
    static let start = Scenario.defaultStart
    static let day: Int64 = 24 * 3600 * 1000
    let time = LocalTime(timeZone: TimeZone(identifier: "UTC")!)
    var now: Int64
    let pipeline: Pipeline
    var core: Core { pipeline.core }
    var view: TranscriptView { pipeline.view }
    var log: [CoreEffect] = []
    var views: [ViewEvent] = []

    /// `isRunning` says whether an agent's process runs, for hooks that
    /// name one; the rig's hooks name none unless a test adds it.
    /// `archive` says whether a thread was archived in its app: none was
    /// unless a test says.
    /// The work stream is off unless a test turns it on (`workStream`):
    /// the other rules' tests read whole `state`s.
    init(start: Int64 = CoreRig.start, seed: UInt64 = 1, rules: Personality.Rules = Personality.Rules(),
         workStream: Bool = false, isRunning: @escaping (AgentProcess) -> Bool = AgentProcess.isRunning,
         archive: @escaping (ThreadRef) -> ThreadArchive.State = { _ in .open }) {
        now = start
        var config = Core.Config(time: time)
        config.workStream = workStream
        let core = Core(config: config, isRunning: isRunning, archive: archive)
        pipeline = Pipeline(core: core, view: TranscriptView(rules: rules, seed: seed))
        core.tick(at: start)  // the first snapshot has gone out
    }

    /// The mood output's change, as the runtime hands it on: the core
    /// reads `mood` from now, and publishes it.
    @discardableResult
    func setMood(_ mood: String) -> [CoreEffect] {
        core.mood = { mood }
        return core.stateChanged(at: now)
    }

    /// The raw event a hook of `kind` makes, as the adapter would.
    func event(_ kind: Hook, _ agent: Agent = .claude, session: String = "s1", subagent: String? = nil,
               project: String = "landing", workspace: String? = nil, tool: String? = nil, topic: String? = nil,
               failed: Bool? = nil, notice: Bool? = nil, kind noticeKind: String? = nil, id: String? = nil,
               done: Bool? = nil, error: String? = nil, message: String? = nil, prompt: String? = nil,
               source: String? = nil, mode: String? = nil, app: String? = nil, appSession: String? = nil) -> Event {
        var data: [String: JSONValue] = [:]
        func put(_ key: String, _ value: String?) { if let value { data[key] = .string(value) } }
        put("app", app)
        put("app_session", appSession)
        put("tool", tool)
        put("tool_use_id", id)
        put("topic", topic)
        put("mode", mode)
        let type: Event.Kind
        let phase: Event.Phase
        let specific: String
        switch kind {
        case .sessionStart:
            (type, phase, specific) = (.session, .start, "SessionStart")
            put("source", source)
        case .sessionEnd: (type, phase, specific) = (.session, .end, "SessionEnd")
        case .turnStart:
            (type, phase, specific) = (.turn, .start, "UserPromptSubmit")
            put("prompt", prompt)
        case .turnEnd:
            (type, phase, specific) = (.turn, .end, "Stop")
            data["outcome"] = "done"
            put("message", message)
        case .turnFailed:
            (type, phase, specific) = (.turn, .end, "StopFailure")
            data["outcome"] = "failed"
            put("error", error)
        case .turnStopped:
            // Esc on a call, or Claude's idle notice (`notice: true`).
            (type, phase) = (.turn, .end)
            data["outcome"] = "stopped"
            if notice == true { data["notice"] = .string(noticeKind ?? "idle_prompt") }
            specific = notice == true ? "Notification" : agent == .codex ? "Interrupt" : "PostToolUseFailure"
        case .activity:
            // A result (failed or not) is a finished call: its `PostToolUse`.
            if done ?? (failed != nil) {
                (type, phase) = (.tool, .end)
                specific = failed == true ? "PostToolUseFailure" : "PostToolUse"
                if let failed { data["failed"] = .bool(failed) }
                if failed == true { data["error"] = .string(error ?? "exit_code") }
            } else if tool == nil {
                (type, phase, specific) = (.tool, .end, "ElicitationResult")
            } else {
                (type, phase, specific) = (.tool, .start, "PreToolUse")
            }
        case .needsYou:
            // A tool-less request is Claude's `Notification` unless it says
            // otherwise (`notice: false` is an `Elicitation`).
            (type, phase) = (.tool, .wait)
            let asNotice = notice ?? (tool == nil)
            if asNotice { data["notice"] = .string(noticeKind ?? "permission_prompt") }
            let input = asNotice ? data["notice"]?.string == "elicitation_dialog" : tool == nil
            data["asking"] = .string(input ? "input" : "permission")
            // This rig's needsYou input is a verified human-facing request.
            // Raw Codex permission hooks are tested at the adapter boundary.
            if agent == .codex { data["requires_user_input"] = true }
            specific = asNotice ? "Notification" : tool == nil ? "Elicitation" : "PermissionRequest"
        case .subagentStart: (type, phase, specific) = (.subagent, .start, "SubagentStart")
        case .subagentEnd: (type, phase, specific) = (.subagent, .end, "SubagentStop")
        }
        let cwd = workspace.map { "/rig/\(project)/.worktrees/\($0)" } ?? "/rig/\(project)"
        return Event(at: now, source: Event.Source(agent), type: type, phase: phase, specificType: specific,
                     session: session, subagent: subagent, cwd: cwd, data: data)
    }

    @discardableResult
    func send(_ kind: Hook, _ agent: Agent = .claude, session: String = "s1", subagent: String? = nil,
              project: String = "landing", workspace: String? = nil, tool: String? = nil, topic: String? = nil,
              failed: Bool? = nil, notice: Bool? = nil, kind noticeKind: String? = nil, id: String? = nil,
              done: Bool? = nil, error: String? = nil, message: String? = nil, prompt: String? = nil,
              source: String? = nil, mode: String? = nil, app: String? = nil, appSession: String? = nil) -> Fx {
        send(event(kind, agent, session: session, subagent: subagent, project: project, workspace: workspace, tool: tool,
                   topic: topic, failed: failed, notice: notice, kind: noticeKind, id: id, done: done, error: error,
                   message: message, prompt: prompt, source: source, mode: mode, app: app, appSession: appSession))
    }

    @discardableResult
    func send(_ event: Event) -> Fx {
        sent.append(event)
        return note(Fx(pipeline.agent(event)))
    }

    /// Every event sent, in order.
    var sent: [Event] = []

    /// What the rules did about the first event of `fx`.
    func ruled(_ fx: Fx) -> [String] {
        fx.views.first.map { pipeline.done(about: $0.id).filter { $0.by == "rule" }.map(\.message) } ?? []
    }

    /// A poke from the device.
    @discardableResult
    func poke() -> Fx { note(Fx(pipeline.poke(at: now))) }

    /// A gesture from the device: `dizzy` for a shake.
    @discardableResult
    func gesture(_ kind: String) -> Fx { note(Fx(pipeline.gesture(kind, at: now))) }

    /// What push-to-talk heard, after `by`'s button.
    @discardableResult
    func said(_ words: String, by: Core.Talker = .device) -> Fx { note(Fx(pipeline.said(words, by: by, at: now))) }

    /// The device's BOOT button held for push-to-talk (`talk_on`), or let
    /// go (`talk_off`).
    @discardableResult
    func talk(_ on: Bool) -> Fx {
        note(Fx(pipeline.effects(core.listen(on, by: .device, at: now), at: now)))
    }

    /// A pass is over, about the event `seq`, with a reaction or not: for
    /// push-to-talk's reply.
    @discardableResult
    func passed(about seq: Int? = nil, reacted: Bool) -> Fx {
        note(Fx(pipeline.effects(core.passed(about: seq, reacted: reacted, at: now), at: now)))
    }

    /// Boop starts a reaction, as the harness records one.
    func react() {
        pipeline.record(Event.action(at: now, phase: .start, name: MomentOutput.outputName,
                              data: ["for": .null, "by": "brain", "ok": true, "message": "Boop had a happy moment."]))
    }

    /// Moves the clock, ticking once a second like the app does, or every
    /// `step` ms where a test waits out a day for what only a day does.
    @discardableResult
    func wait(_ ms: Int64, every step: Int64 = 1000) -> Fx {
        var fx = Fx()
        let end = now + ms
        while now < end {
            now = min(end, now + step)
            fx += note(Fx(pipeline.tick(at: now)))
        }
        return fx
    }

    /// A test that hands the core events the log never gets.
    var coreAlone = false

    func note(_ fx: Fx) -> Fx {
        log += fx.effects
        views += fx.views
        if !coreAlone { XCTAssertEqual(pipeline.tablesDiffer, [], "the core's sessions and the view's, at \(now)") }
        return fx
    }

    /// A whole turn in one session: prompt, `ms` of work, finish.
    @discardableResult
    func turn(_ ms: Int64, session: String = "s1", agent: Agent = .claude) -> Fx {
        send(.turnStart, agent, session: session)
        wait(ms)
        return send(.turnEnd, agent, session: session)
    }

    var state: BoardState { core.snapshot(at: now) }
    /// The popover's list, as `[agent, project, status]`.
    var sessions: [[String]] { core.sessionList(at: now).map { [$0.agent, $0.project, $0.status.rawValue] } }
    /// The rule actions recorded, by name, in order.
    var ruleActions: [String] {
        pipeline.transcript.events.filter { $0.isAction && $0["by"]?.string == "rule" }
            .map { $0.actionName + ($0.actionPhase.map { " " + $0.rawValue } ?? "") }
    }
}

extension Pipeline {
    /// How the core's table of sessions, which hears each event as it comes,
    /// differs from the view's, which reads them all from the log: the
    /// rules and the decisions must see the same agents doing the same.
    var tablesDiffer: [String] {
        let ours = core.sessions, theirs = threads
        func says(_ s: SessionTracker.Session?) -> String {
            guard let s else { return "none" }
            return "\(s.project) \(s.workspace ?? "-") turn \(s.turn.number) since \(s.turn.startedAt ?? 0) working \(s.working) "
                + "needs \(s.needsSince ?? 0) pending \(s.pendingSince ?? 0) calls \(s.calls.keys.sorted()) helpers \(s.helpers.sorted())"
        }
        return Set(ours.keys).union(theirs.keys).sorted().compactMap { key in
            let (a, b) = (says(ours[key]), says(theirs[key]))
            return a == b ? nil : "\(key): core \(a); view \(b)"
        }
    }
}

/// The view events made, in order.
func events(_ fx: Fx) -> [ViewEvent] { fx.views }

/// The outcomes of the turn ends that woke the brain, in their own line or
/// their last message's reading's: no rule celebrates a finish, so this
/// is how a finish reaches Boop.
func finished(_ fx: Fx) -> [String] {
    events(fx).filter { ($0.name == "turn end" || $0.type == .lastMessage) && $0.wakesBrain }.compactMap(\.facts["outcome"]?.string)
}

/// The view events that wake the brain, by their lines.
func woke(_ fx: Fx) -> [String] {
    events(fx).filter(\.wakesBrain).map(\.line)
}

/// The view events with a line and no pass, by their lines: a turn's
/// start, which its prompt's reading speaks for.
func lined(_ fx: Fx) -> [String] {
    events(fx).filter { !$0.wakesBrain }.map(\.line)
}

/// Rules for tests that need the working check-in often.
extension Personality.Rules {
    static let often = Personality.Rules(workCheckInMs: 45_000...90_000)
}

/// The working check-ins' lines: no rule mumbles,
/// so this is how a quiet stretch of work reaches the brain.
func workCheckIns(_ fx: Fx) -> [String] {
    events(fx).filter { $0.type == .checkIn && $0.facts["working_ms"] != nil }.map(\.line)
}

/// A new, empty directory under the system's temporary one, named
/// `<prefix>-<UUID>`. The test removes it.
func tempDir(_ prefix: String) -> URL {
    let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("\(prefix)-\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

func states(_ fx: Fx) -> [BoardState] { states(fx.effects) }

/// The threads the rules opened on the Mac.
func opened(_ fx: Fx) -> [ThreadRef] {
    fx.effects.compactMap { if case .open(let t) = $0 { return t } else { return nil } }
}

func states(_ fx: [CoreEffect]) -> [BoardState] {
    fx.compactMap { if case .state(let s) = $0 { return s } else { return nil } }
}

/// The rules' reactions sent.
func moments(_ fx: Fx) -> [Moment] { moments(fx.effects) }

func moments(_ fx: [CoreEffect]) -> [Moment] {
    fx.compactMap { if case .reaction(let m) = $0 { return m } else { return nil } }
}

/// The rule reactions' animations, for short checks.
func reactionNames(_ fx: Fx) -> [String] {
    moments(fx).map { $0.anim ?? "-" }
}

// MARK: - Agent work

final class CoreAgentWorkTests: XCTestCase {
    func testSendingAPromptMakesBaseWorking() {
        let rig = CoreRig()
        rig.send(.sessionStart)
        XCTAssertEqual(rig.state.doing, "idle")
        let fx = rig.send(.turnStart)
        XCTAssertEqual(states(fx).last?.doing, "working")
        XCTAssertEqual(states(fx).last?.working, 1)
        XCTAssertEqual(lined(fx), [#"claude started turn 1 on "landing"."#])
        XCTAssertEqual(woke(fx), [], "a turn's start is a line, never a pass")
        XCTAssertEqual(rig.ruled(fx), [], "a turn start's reaction is in the log, not HISTORY")
    }

    /// No rule celebrates a finish, whatever its length.
    /// It goes idle, and the brain hears of it with no rule reaction, so
    /// whether it's celebrated is the brain's call.
    func testAFinishedTurnReachesTheBrainWithNoRuleReaction() {
        for ms: Int64 in [29_000, 300_000, 1_199_000] {
            let rig = CoreRig()
            XCTAssertEqual(finished(rig.turn(ms)), ["done"], "\(ms) ms")
            XCTAssertEqual(rig.state.doing, "idle")
        }
        let rig = CoreRig()
        let fx = rig.turn(1_200_000)
        XCTAssertEqual(finished(fx), ["done"], "one size")
        XCTAssertEqual(woke(fx), [#"claude finished turn 1 on "landing": done, a very long turn, no tool calls."#])
        XCTAssertEqual(rig.ruled(fx), [], "no rule cheers")
        XCTAssertEqual(events(fx).first?.facts["length_ms"], .int(1_200_000))
    }

    func testAFinishReachesTheBrainWhileOthersKeepWorking() {
        let rig = CoreRig()
        rig.send(.turnStart, session: "a")
        rig.send(.turnStart, session: "b")
        rig.wait(10_000)
        XCTAssertEqual(finished(rig.send(.turnEnd, session: "a")), ["done"])
        XCTAssertEqual(rig.state.doing, "working")
    }

    /// Each finish reaches the brain on its own.
    func testSeveralFinishingAtOnceEachReachTheBrain() {
        let rig = CoreRig()
        for s in ["a", "b", "c"] { rig.send(.turnStart, session: s) }
        rig.wait(400_000)
        XCTAssertEqual(finished(rig.send(.turnEnd, session: "a")), ["done"])
        rig.wait(1000)
        XCTAssertEqual(finished(rig.send(.turnEnd, session: "b")), ["done"])
        XCTAssertEqual(finished(rig.send(.turnEnd, session: "c")), ["done"])
    }

    /// A turn you interrupt ends without `Stop`, so the
    /// interrupt (or Claude sitting at its prompt) ends it: idle at once,
    /// with no rule reaction, no working check-in after, and the brain
    /// hears of a stopped turn.
    func testAnInterruptedTurnGoesIdleQuietly() {
        let rig = CoreRig()
        rig.send(.turnStart)
        rig.send(.activity, tool: "Bash", topic: "tests")
        let fx = rig.send(.turnStopped, tool: "Bash")
        XCTAssertEqual(reactionNames(fx), [])
        XCTAssertEqual(rig.state.doing, "idle")
        XCTAssertEqual(rig.sessions, [["claude", "landing", "idle"]])
        XCTAssertEqual(events(fx).map { $0.facts["outcome"] }, ["stopped"])
        XCTAssertEqual(workCheckIns(rig.wait(10 * 60_000)), [], "no working check-in")

        rig.send(.turnStart, session: "s2")
        rig.send(.needsYou, session: "s2", tool: "Bash")
        rig.send(.turnStopped, session: "s2", tool: "Bash")
        XCTAssertNil(rig.state.attn, "an interrupted call answers it, as any event does")
        XCTAssertEqual(rig.state.doing, "idle")
    }

    /// Esc on Claude's permission prompt sends no hook, and
    /// Claude's idle notice about a minute later means it sits at its own
    /// prompt with the turn over, which never happens while a prompt is up,
    /// a subagent's included. So the notice answers every asker: the main
    /// agent, a Notification alone, or subagents. Before,
    /// a subagent's request stayed, and the notice restarted the safety
    /// net's ten minutes, so Boop stayed amber about 11 minutes after Esc.
    func testClaudesIdleNoticeAnswersEveryRequest() {
        for asker in ["main agent", "notification alone"] {
            let rig = CoreRig(rules: .often)
            rig.send(.turnStart)
            rig.send(.needsYou, tool: asker == "main agent" ? "Bash" : nil)
            rig.wait(61_000)
            XCTAssertNotNil(rig.state.attn, asker)
            let fx = rig.send(.turnStopped)
            XCTAssertNil(states(fx).last?.attn, asker)
            XCTAssertEqual(rig.state.doing, "idle", asker)
            XCTAssertEqual(rig.sessions, [["claude", "landing", "idle"]], asker)
            XCTAssertEqual(woke(fx), [#"claude finished turn 1 on "landing": stopped, a very short turn, no tool calls."#],
                           "\(asker): the minute it waited was no work, and the notice answered the request before the stop applied")
            XCTAssertEqual(workCheckIns(rig.wait(10 * 60_000)), [], "\(asker): no working check-in")
        }
        for askers in [["a1"], ["", "a1"], ["a1", "a2"]] {
            let rig = CoreRig()
            rig.send(.turnStart)
            rig.send(.activity, tool: "Agent")
            for a in askers { rig.send(.needsYou, subagent: a.isEmpty ? nil : a, tool: "Bash") }
            rig.wait(60_000)
            let fx = rig.send(.turnStopped, notice: true)
            XCTAssertNil(states(fx).last?.attn, "\(askers)")
            XCTAssertEqual(rig.state.doing, "idle", "\(askers)")
            XCTAssertEqual(events(fx).map { $0.facts["outcome"] }, ["stopped"], "\(askers)")
        }
    }

    /// A turn that stopped or ended stays over when the
    /// result of a call that started before then lands just after it: Esc
    /// as a parallel call finished, a subagent's call racing the interrupt,
    /// or Codex's aborted command after its `Interrupt`. The result still
    /// counts, but the session stays idle, with no working check-in, and only one
    /// stopped turn is recorded. A call that starts afterwards works again.
    func testALateResultDoesntRestartAStoppedTurn() {
        let rig = CoreRig(rules: .often)
        rig.send(.turnStart)
        rig.send(.activity, tool: "Read", id: "r")
        rig.send(.activity, tool: "Bash", id: "b")
        rig.wait(500)
        XCTAssertEqual(events(rig.send(.turnStopped, tool: "Bash")).map { $0.facts["outcome"] }, ["stopped"])
        rig.now += 50
        rig.send(.activity, tool: "Read", failed: false, id: "r")
        XCTAssertEqual(rig.state.doing, "idle", "the parallel Read's result")
        XCTAssertEqual(workCheckIns(rig.wait(60_000)), [], "no working check-in")
        XCTAssertEqual(events(rig.send(.turnStopped, notice: true)), [], "one stopped turn, not two")

        rig.send(.turnStart)
        rig.send(.activity, tool: "Agent", id: "ta")
        rig.send(.activity, tool: "Agent", id: "tb")
        rig.send(.activity, subagent: "A", tool: "Bash", id: "a1")
        rig.send(.activity, subagent: "B", tool: "Bash", id: "b1")
        rig.wait(1000)
        var ends = events(rig.send(.turnStopped, subagent: "A", tool: "Bash"))
        ends += events(rig.send(.activity, subagent: "B", tool: "Bash", failed: false, id: "b1"))
        ends += events(rig.send(.turnStopped, tool: "Agent"))
        ends += events(rig.send(.turnStopped, tool: "Agent"))
        XCTAssertEqual(ends.map { $0.facts["outcome"] }, ["stopped"])
        XCTAssertEqual(rig.state.doing, "idle")

        rig.send(.turnStart, .codex, session: "c")
        rig.send(.activity, .codex, session: "c", tool: "shell", id: "c1")
        rig.wait(500)
        rig.send(.turnStopped, .codex, session: "c")  // Interrupt
        rig.now += 50
        rig.send(.activity, .codex, session: "c", tool: "shell", id: "c1", done: true)
        XCTAssertEqual(rig.state.doing, "idle", "Codex has no idle notice to put it right")
        rig.wait(600_000)
        XCTAssertEqual(rig.state.doing, "idle")

        rig.send(.activity, .codex, session: "c", tool: "shell", id: "c2")
        XCTAssertEqual(rig.state.doing, "working", "a call that starts afterwards")
    }

    /// The safety net clears a request after ten silent
    /// minutes and makes the session idle, but its turn is still open: you
    /// may have approved (which sends no hook) and the command run on. So
    /// an interrupt after it still ends that turn as stopped, and the
    /// brain hears of it, and the aborted call's
    /// result is then a late one that doesn't start the turn again. Before,
    /// the stop was dropped for a session no longer working, and the late
    /// result made it work, with working check-ins, for up to an hour.
    func testAStopAfterTheSafetyNetEndsTheOpenTurn() {
        let rig = CoreRig(rules: .often)
        rig.send(.turnStart, .codex, session: "c")
        rig.send(.activity, .codex, session: "c", tool: "shell", id: "c1")
        rig.send(.needsYou, .codex, session: "c", tool: "shell")
        rig.wait(3000)
        XCTAssertNotNil(rig.state.attn)
        rig.wait(660_000)
        XCTAssertNil(rig.state.attn, "the safety net")
        XCTAssertEqual(rig.state.doing, "idle")
        let fx = rig.send(.turnStopped, .codex, session: "c")  // Interrupt
        XCTAssertEqual(woke(fx), [#"codex finished turn 1 on "landing": stopped, a very long turn, no tool calls."#])
        rig.now += 50
        rig.send(.activity, .codex, session: "c", tool: "shell", id: "c1", done: true)
        XCTAssertEqual(rig.state.doing, "idle", "the aborted command's result is late")
        XCTAssertEqual(workCheckIns(rig.wait(30 * 60_000)), [], "no working check-in")
        XCTAssertEqual(rig.state.doing, "idle")

        // Claude: a subagent asks, the safety net clears it, and Esc
        // interrupts the subagent's call while a sibling's result races it;
        // or Claude's idle notice comes instead.
        for stop in ["interrupt", "idle notice"] {
            let rig = CoreRig(rules: .often)
            rig.send(.turnStart)
            rig.send(.activity, tool: "Task", id: "t")
            rig.send(.activity, subagent: "a1", tool: "Bash", id: "b")
            rig.send(.needsYou, subagent: "a1", tool: "Bash")
            rig.send(.needsYou)
            rig.send(.activity, subagent: "a2", tool: "Grep", id: "g")
            rig.wait(12 * 60_000 + 30_000)
            XCTAssertNil(rig.state.attn, stop)
            let fx = stop == "interrupt" ? rig.send(.turnStopped, subagent: "a1", tool: "Bash")
                : rig.send(.turnStopped, notice: true)
            XCTAssertEqual(events(fx).map { $0.facts["outcome"] }, ["stopped"], stop)
            rig.send(.activity, subagent: "a2", tool: "Grep", failed: false, id: "g")
            XCTAssertEqual(rig.state.doing, "idle", stop)
            XCTAssertEqual(events(rig.send(.turnStopped, notice: true)), [], "\(stop): one stopped turn, not two")
        }
    }

    /// A stop with no turn open is never an event,
    /// and a finish is the same: a `Stop` after the turn stopped, a second
    /// `Stop`, or one from a session Boop has only now seen (launched, or
    /// forgotten after a day, partway through) finishes nothing Boop saw.
    /// It gets no event. Before, each read "done, a short turn"
    /// (turn 0 for a new session).
    func testAFinishWithNoTurnOpenIsNothing() {
        let rig = CoreRig()
        rig.send(.turnStart, .codex, session: "c")
        rig.send(.activity, .codex, session: "c", tool: "shell")
        rig.wait(2000)
        XCTAssertEqual(events(rig.send(.turnStopped, .codex, session: "c")).count, 1)  // Interrupt
        var fx = rig.send(.turnEnd, .codex, session: "c")
        fx += rig.send(.turnFailed, .codex, session: "c")
        XCTAssertEqual(events(fx), [], "after the stop")

        rig.send(.turnStart)
        rig.wait(20_000)
        XCTAssertEqual(finished(rig.send(.turnEnd)), ["done"])
        rig.wait(3000)
        fx = rig.send(.turnEnd)
        XCTAssertEqual(events(fx), [], "a second Stop")

        for kind in [Hook.turnEnd, .turnFailed] {
            let fx = rig.send(kind, session: "new-\(kind.rawValue)")
            XCTAssertEqual(events(fx), [], "\(kind.rawValue) from a session never seen")
        }
        rig.send(.turnStart, session: "old")
        rig.wait(25 * 3600 * 1000, every: 60_000)  // forgotten
        fx = rig.send(.turnEnd, session: "old")
        XCTAssertEqual(events(fx), [], "a session forgotten mid-turn")
        XCTAssertEqual(rig.state.doing, "idle")
    }

    /// A session Boop first sees partway through a turn (it launched, or
    /// forgot the session, meanwhile) works from its first call, but Boop
    /// never saw the turn start, so it can't say how long it ran or what
    /// it did: its end tells the brain nothing, whether done, failed or
    /// stopped, as a stop already didn't, and nothing
    /// celebrates it. Before, it was "turn 0", timed
    /// from the first hook Boop saw.
    func testATurnBoopJoinedPartwayEndsWithoutAnEvent() {
        let rig = CoreRig()
        rig.send(.activity, tool: "Bash", failed: false)
        XCTAssertEqual(rig.state.doing, "working")
        rig.wait(5000)
        rig.send(.activity, tool: "Read")
        rig.send(.activity, tool: "Read", failed: false)
        var fx = rig.send(.turnEnd)
        XCTAssertEqual(events(fx), [], "it just goes idle")
        XCTAssertEqual(rig.state.doing, "idle")

        rig.send(.activity, session: "f", tool: "Bash")
        rig.wait(5000)
        fx = rig.send(.turnFailed, session: "f")
        XCTAssertEqual(events(fx), [], "failed")
        XCTAssertEqual(rig.state.doing, "idle")

        rig.send(.turnStart, session: "f")
        XCTAssertEqual(woke(rig.send(.turnEnd, session: "f")), [#"claude finished turn 1 on "landing": done, a very short turn, no tool calls."#],
                       "the next turn, which Boop saw start, is reported")
    }

    /// A turn the main agent's call opens with no prompt (Claude carrying
    /// on after another hook blocked its `Stop`) counts its own tool calls
    /// and topics, from that call: `tools` are the turn's.
    func testATurnACallOpensCountsItsOwnTools() {
        let rig = CoreRig()
        rig.send(.turnStart)
        rig.send(.activity, tool: "Bash", topic: "tests", id: "t")
        rig.wait(20_000)
        rig.send(.activity, tool: "Bash", topic: "tests", failed: false, id: "t")
        XCTAssertEqual(woke(rig.send(.turnEnd)),
                       [#"claude finished turn 1 on "landing": done, a short turn, 1 tool call."#])
        rig.wait(1000)
        rig.send(.activity, tool: "Edit", id: "e")
        rig.wait(30_000)
        rig.send(.activity, tool: "Edit", failed: false, id: "e")
        let second = events(rig.send(.turnEnd))
        XCTAssertEqual(second.map(\.line), [#"claude finished turn 1 on "landing": done, a short turn, 1 tool call, the 2nd quick win in a row."#],
                       "a second finish on the thread within 10 minutes")
        XCTAssertEqual(second.first?.facts["tools"], .int(1), "its own call only")
        XCTAssertEqual(second.first?.facts["topics"], .object([:]), "none of the last turn's topics")
        XCTAssertEqual(second.first?.facts["length_ms"], .int(30_000), "from that call")
        rig.wait(1000)
        XCTAssertEqual(events(rig.send(.turnEnd)), [], "no turn open")
    }

    /// Claude's idle notice means it has sat at its prompt
    /// for a minute, so one that lands less than 30 s after a turn started
    /// is from before it: you typed a new prompt just as the minute after
    /// an Esc ran out. It's ignored, and the new turn goes on working.
    func testAStaleIdleNoticeDoesntStopANewTurn() {
        let rig = CoreRig()
        rig.send(.turnStart)
        rig.send(.needsYou, tool: "Bash")
        rig.wait(59_500)  // Esc on the prompt: no hook
        rig.send(.turnStart)
        rig.now += 10
        let fx = rig.send(.turnStopped, notice: true)
        XCTAssertEqual(events(fx), [])
        XCTAssertEqual(rig.state.doing, "working")
        rig.wait(30_000)
        rig.send(.turnStopped, notice: true)  // no stale notice waits this long
        XCTAssertEqual(rig.state.doing, "idle")

        rig.send(.turnStart, .codex, session: "c")
        rig.now += 10
        rig.send(.turnStopped, .codex, session: "c")  // Codex's Interrupt is never stale
        XCTAssertEqual(rig.state.doing, "idle")

        // A turn a call started had no prompt to race: the main agent's
        // call 50 s after its Stop (another hook blocked it), and the idle
        // notice 10 s later, is a real one.
        rig.send(.turnStart, session: "d")
        rig.send(.turnEnd, session: "d")
        rig.wait(50_000)
        rig.send(.activity, session: "d", tool: "Read")
        XCTAssertEqual(rig.state.doing, "working")
        rig.wait(10_000)
        XCTAssertEqual(finished(rig.send(.turnStopped, session: "d", notice: true)), ["stopped"], "the notice counts")
        XCTAssertEqual(rig.state.doing, "idle")
    }

    /// Only the main agent's call
    /// opens a turn. A background helper that works on after the main
    /// agent's `Stop` shows working, and its results count, but it's no
    /// turn: no working check-in, and Claude's idle notice finishes
    /// nothing and plays no `stopped`. Its end, with no call left running,
    /// makes the session idle. Before, its first call opened a turn that
    /// its end left working, check-ins and all, until the idle notice
    /// stopped that turn with a `stopped` nobody caused.
    func testABackgroundHelperIsNoTurn() {
        let rig = CoreRig(rules: .often)
        rig.send(.turnStart)
        rig.send(.activity, tool: "Task", id: "tk")
        rig.send(.subagentStart, subagent: "a1")
        rig.send(.activity, tool: "Task", failed: false, id: "tk")
        XCTAssertEqual(finished(rig.send(.turnEnd)), ["done"])
        rig.wait(1000)
        rig.send(.activity, subagent: "a1", tool: "Bash", topic: "tests", id: "b")
        XCTAssertEqual(rig.state.doing, "working")
        XCTAssertEqual(rig.state.activity, "terminal")
        XCTAssertEqual(workCheckIns(rig.wait(5 * 60_000)), [], "no working check-in")
        let failed = rig.send(.activity, subagent: "a1", tool: "Bash", topic: "tests", failed: true, id: "b")
        XCTAssertEqual(woke(failed), [#"claude's tests failed on "landing"."#])
        XCTAssertEqual(rig.state.doing, "working")
        rig.send(.subagentEnd, subagent: "a1")
        XCTAssertEqual(rig.state.doing, "idle", "the helper is done")
        rig.wait(60_000)
        let notice = rig.send(.turnStopped, notice: true)
        XCTAssertEqual(moments(notice), [], "nothing stopped")
        XCTAssertEqual(finished(notice), [])
    }

    /// A turn's outcome is its own last check. A
    /// background helper's tests that fail after the main agent's `Stop`
    /// aren't carried into the turn the main agent's next call opens with
    /// no prompt (another hook blocked its `Stop`), which ran none: that
    /// turn is done. Before, it finished failed.
    func testAHelpersCheckAfterStopIsntTheNextTurns() {
        let rig = CoreRig()
        rig.send(.turnStart)
        rig.send(.activity, tool: "Task", id: "tk")
        rig.send(.subagentStart, subagent: "a1")
        rig.send(.activity, tool: "Task", failed: false, id: "tk")
        XCTAssertEqual(finished(rig.send(.turnEnd)), ["done"])
        rig.wait(1000)
        rig.send(.activity, subagent: "a1", tool: "Bash", topic: "tests", id: "b")
        rig.send(.activity, subagent: "a1", tool: "Bash", topic: "tests", failed: true, id: "b")
        rig.send(.subagentEnd, subagent: "a1")
        rig.wait(1000)
        rig.send(.activity, tool: "Edit", id: "e")
        rig.send(.activity, tool: "Edit", failed: false, id: "e")
        XCTAssertEqual(finished(rig.send(.turnEnd)), ["done"])
    }

    /// Claude gives a subagent's hooks its parent's session, and the hooks
    /// that end, fail or start a turn say so with the subagent's
    /// `agent_id` when one sends them. They're that subagent's: they
    /// answer its own request, as its end does, and leave the session's
    /// turn and everyone else's requests alone.
    func testASubagentsTurnLevelHooksAreItsOwn() {
        for kind in [Hook.turnFailed, .turnEnd, .sessionStart, .turnStart, .sessionEnd] {
            let rig = CoreRig()
            rig.send(.turnStart)
            rig.send(.activity, tool: "Agent")
            rig.send(.needsYou, subagent: "A", tool: "Bash")
            let fx = rig.send(kind, subagent: "B")
            XCTAssertNotNil(rig.state.attn, "\(kind.rawValue): A's prompt is still up")
            XCTAssertEqual(events(fx), [], kind.rawValue)
            rig.send(kind, subagent: "A")
            XCTAssertNil(rig.state.attn, "\(kind.rawValue): A's own answers it")
            XCTAssertEqual(rig.sessions, [["claude", "landing", "working"]], "\(kind.rawValue): the turn goes on")
        }
    }

    func testFailedTurnPlaysNoReactionAndGoesIdle() {
        let rig = CoreRig()
        rig.send(.turnStart)
        rig.send(.activity, tool: "Bash", topic: "tests")
        rig.wait(60_000)
        let fx = rig.send(.turnFailed)
        XCTAssertEqual(rig.state.doing, "idle")
        XCTAssertEqual(woke(fx), [#"claude finished turn 1 on "landing": failed, a long turn, no tool calls."#])
        XCTAssertEqual(rig.ruled(fx), [], "the rules did nothing")
    }

    /// A turn whose last test, build or deploy command failed is a failed
    /// turn: no finish, and the brain hears it as failed. Looking around
    /// after it changes nothing. Work after it does: the red is old news.
    func testATurnThatLeavesItsTestsFailingFails() {
        let rig = CoreRig()
        rig.send(.turnStart)
        rig.send(.activity, tool: "Bash", topic: "tests", failed: false)
        rig.send(.activity, tool: "Bash", topic: "tests", failed: true)
        rig.send(.activity, tool: "Read", failed: false)
        rig.send(.activity, tool: "Bash", topic: "tests")  // no result: PreToolUse, or Codex
        rig.wait(60_000)
        var fx = rig.send(.turnEnd)
        XCTAssertEqual(woke(fx), [#"claude finished turn 1 on "landing": failed, a long turn, 3 tool calls, after a failed check."#])
        XCTAssertEqual(events(fx).first?.facts["topics"], .object(["tests": "failing"]))
        XCTAssertEqual(events(fx).first?.facts["tools_failed"], .int(1))
        rig.send(.turnStart)
        rig.send(.activity, tool: "Bash", topic: "tests", failed: true)
        rig.send(.activity, tool: "Edit", topic: "docs", failed: false)
        rig.wait(60_000)
        fx = rig.send(.turnEnd)
        XCTAssertEqual(woke(fx), [#"claude finished turn 2 on "landing": done, a long turn, 2 tool calls, after a failed check."#])
        XCTAssertEqual(events(fx).first?.facts["topics"], .object(["tests": "failing", "docs": "edited"]), "still told, so the win is small")
    }

    func testATurnWhoseLastCheckPassedCheers() {
        let rig = CoreRig()
        rig.send(.turnStart)
        rig.send(.activity, tool: "Bash", topic: "build", failed: true)
        rig.send(.activity, tool: "Bash", topic: "tests", failed: true)
        rig.send(.activity, tool: "Bash", topic: "tests", failed: false)
        rig.wait(60_000)
        XCTAssertEqual(finished(rig.send(.turnEnd)), ["done"])
        // The next turn starts clean: a failure in the last one doesn't count.
        rig.wait(5000)
        rig.send(.turnStart)
        rig.send(.activity, tool: "Bash", topic: "deploy", failed: true)
        rig.send(.turnEnd)
        rig.wait(5000)
        rig.send(.turnStart)
        rig.wait(1000)
        XCTAssertEqual(finished(rig.send(.turnEnd)), ["done"])
    }

    func testTheErrorClassReachesTheEvent() {
        let rig = CoreRig()
        rig.send(.turnStart)
        rig.send(.activity, tool: "Bash", topic: "tests")
        rig.send(.activity, tool: "Read")
        rig.wait(3000)
        let fx = rig.send(.turnFailed, error: "rate_limit")
        let failed = events(fx).first
        XCTAssertEqual(failed?.line, #"claude finished turn 1 on "landing": stopped, a very short turn, no tool calls."#, "a limit cut it off: it didn't fail")
        XCTAssertEqual(failed?.facts["outcome"], "stopped")
        XCTAssertEqual(failed?.facts["error"], "rate_limit")
    }
}

// MARK: - Something needs you

final class CoreNeedsYouTests: XCTestCase {
    func testClaudeNeedsYouShowsImmediately() {
        let rig = CoreRig()
        rig.send(.turnStart, project: "jetpack")
        let fx = rig.send(.needsYou, project: "jetpack", tool: "Bash")
        let attn = states(fx).last?.attn
        XCTAssertEqual(attn, BoardState.Attention(agent: "claude", project: "jetpack", more: 0, id: 1, kind: .approve))
        XCTAssertEqual(states(fx).last?.waiting, 1)
        XCTAssertEqual(rig.sessions, [["claude", "jetpack", "waiting"]])
        XCTAssertEqual(woke(fx), [], "needs you never wakes the brain")
        XCTAssertEqual(events(fx).map(\.line), [#"claude needs you on "jetpack"."#], "the brain hears of it")
    }

    /// Codex's request waits 2 s before it shows; in
    /// that grace the look is waiting.
    func testCodexWaitsTwoSeconds() {
        XCTAssertEqual(SessionTracker.codexGraceMs, 2000)
        let rig = CoreRig()
        rig.send(.turnStart, .codex)
        XCTAssertEqual(states(rig.send(.needsYou, .codex, tool: "shell")).map(\.visual), ["waiting"])
        XCTAssertNil(rig.state.attn)
        rig.wait(1000)
        XCTAssertNil(rig.state.attn)
        let fx = rig.wait(1000)
        XCTAssertEqual(states(fx).last?.attn?.agent, "codex")
    }

    func testCodexRequestHandledByItsReviewerNeverShows() {
        let rig = CoreRig()
        rig.send(.turnStart, .codex)
        rig.send(.needsYou, .codex, tool: "shell")
        rig.wait(1500)
        rig.send(.activity, .codex, tool: "shell")
        rig.wait(10_000)
        XCTAssertNil(rig.state.attn)
        XCTAssertTrue(rig.log.allSatisfy { if case .state(let s) = $0 { return s.attn == nil } else { return true } })
    }

    /// A Codex request shows on the tick after its grace.
    /// One the session's next event answers before that tick never showed,
    /// so it's never recorded as needing you either: no `needs_you` event
    /// for HISTORY, no `state` with `attn`. Another request from the
    /// session, which answers nothing, shows it then, dated 2 s after it
    /// arrived.
    func testACodexRequestAnsweredBeforeATickShowsItIsNeverRecorded() {
        for answer in [Hook.activity, .turnEnd, .turnStopped] {
            let rig = CoreRig()
            rig.send(.turnStart, .codex)
            rig.send(.needsYou, .codex, tool: "shell")
            rig.now += 2050  // past the grace, before the next tick
            let fx = rig.send(answer, .codex, tool: answer == .activity ? "shell" : nil)
            XCTAssertEqual(events(fx).filter { $0.name == "tool wait" }.map(\.line), [], "\(answer)")
            XCTAssertTrue(rig.log.allSatisfy { if case .state(let s) = $0 { return s.attn == nil } else { return true } },
                          "\(answer)")
        }
        let rig = CoreRig()
        rig.send(.turnStart, .codex, session: "a")
        rig.send(.needsYou, .codex, session: "a", tool: "shell")
        rig.now += 2500
        let fx = rig.send(.needsYou, .codex, session: "a", tool: "shell")
        XCTAssertEqual(states(fx).last?.attn?.agent, "codex")
        XCTAssertEqual(events(fx).map(\.line), [#"codex needs you on "landing"."#])
        rig.now += 100
        rig.send(.needsYou, session: "b", project: "jetpack", tool: "Bash")
        XCTAssertEqual(rig.state.attn?.project, "landing", "it has waited since 2 s after it arrived")
    }

    func testAnyLaterEventClearsIt() {
        for clearing in [Hook.activity, .turnStart, .turnEnd, .turnFailed, .sessionEnd, .sessionStart] {
            let rig = CoreRig()
            rig.send(.turnStart)
            rig.send(.needsYou, tool: "Bash")
            rig.wait(4000)
            let fx = rig.send(clearing)
            XCTAssertNil(states(fx).last?.attn, clearing.rawValue)
            XCTAssertNotNil(states(fx).last, clearing.rawValue)
        }
    }

    func testApprovingGoesBackToWork() {
        let rig = CoreRig()
        rig.send(.turnStart)
        rig.send(.needsYou, tool: "Bash")
        XCTAssertEqual(rig.state.doing, "idle")
        let fx = rig.send(.activity, tool: "Bash")
        XCTAssertEqual(states(fx).last?.doing, "working")
    }

    /// Claude has no hook for the moment you approve, so a
    /// request clears only when the approved tool finishes. A long command
    /// keeps "needs you" up until then, and one that runs past the safety
    /// net leaves the session idle until it finishes.
    func testAnApprovedLongCommandKeepsNeedsYouUntilItFinishes() {
        let rig = CoreRig()
        rig.send(.turnStart)
        rig.send(.activity, tool: "Bash", topic: "tests")  // PreToolUse comes before the permission check
        rig.send(.needsYou, tool: "Bash")
        rig.send(.needsYou)  // its Notification
        rig.wait(120_000)  // approved at once; the tests take two minutes
        XCTAssertNotNil(rig.state.attn, "nothing says you approved")
        XCTAssertEqual(states(rig.send(.activity, tool: "Bash", topic: "tests", failed: false)).last?.doing, "working")
        XCTAssertNil(rig.state.attn)

        rig.send(.activity, tool: "Bash", topic: "build")
        rig.send(.needsYou, tool: "Bash")
        rig.wait(SessionFold.safetyNetMs)
        XCTAssertNil(rig.state.attn, "the safety net")
        XCTAssertEqual(rig.state.doing, "idle", "though the approved build still runs")
        XCTAssertEqual(states(rig.send(.activity, tool: "Bash", topic: "build", failed: false)).last?.doing, "working")
    }

    func testDuplicateWhileWaitingIsIgnored() {
        let rig = CoreRig()
        rig.send(.turnStart)
        rig.send(.needsYou, tool: "Bash")
        rig.wait(3000)
        let fx = rig.send(.needsYou)  // the matching Notification
        XCTAssertEqual(states(fx), [])
        XCTAssertEqual(rig.state.attn?.more, 0)
    }

    func testALateNotificationAfterAQuickApprovalIsIgnored() {
        let rig = CoreRig()
        rig.send(.turnStart)
        rig.send(.needsYou, tool: "Bash")
        rig.send(.activity, tool: "Bash")
        rig.wait(1000)
        rig.send(.needsYou)  // Notification, no tool
        XCTAssertNil(rig.state.attn)
        rig.wait(10_000)
        rig.send(.needsYou, tool: "Bash")  // a real new request
        XCTAssertNotNil(rig.state.attn)
    }

    /// Claude gives a subagent's hooks its parent's session.
    /// A sibling's tool calls don't answer another agent's request; only the
    /// asker's own next event, or a turn-level one, does.
    func testASiblingSubagentsToolsDontAnswerTheRequest() {
        let rig = CoreRig()
        rig.send(.turnStart)
        rig.send(.activity, subagent: "a1", tool: "Bash")
        rig.send(.needsYou, subagent: "a1", tool: "Bash")
        XCTAssertNotNil(rig.state.attn)
        rig.wait(500)
        rig.send(.activity, subagent: "a2", tool: "Read")
        rig.send(.activity, tool: "Agent")  // the main agent: another subagent came back
        XCTAssertNotNil(rig.state.attn, "a sibling kept working")
        rig.wait(5500)
        XCTAssertEqual(states(rig.send(.needsYou)), [], "its Notification is the same request")
        rig.wait(60_000)
        rig.send(.activity, subagent: "a2", tool: "Read")
        XCTAssertNotNil(rig.state.attn)
        let fx = rig.send(.activity, subagent: "a1", tool: "Bash")  // approved
        XCTAssertNil(states(fx).last?.attn)
        XCTAssertEqual(states(fx).last?.doing, "working")
    }

    /// An agent can have calls running alongside the one
    /// that asks: Claude runs read-only calls in parallel, and the main
    /// agent's Agent call runs while it asks. The result of one of those,
    /// for another tool, isn't the asking call's answer; the asking call's
    /// own result, or the agent starting a new call, is. An `Elicitation`
    /// asks for no tool, so no result answers it: its `ElicitationResult`
    /// does, or the agent's next call.
    func testAParallelCallsResultDoesntAnswerTheRequest() {
        let rig = CoreRig()
        rig.send(.turnStart)
        rig.send(.activity, subagent: "A", tool: "WebFetch", id: "a1")
        rig.send(.activity, subagent: "A", tool: "Grep", id: "a2")
        rig.send(.needsYou, subagent: "A", tool: "WebFetch")
        rig.send(.needsYou)
        rig.send(.activity, subagent: "A", tool: "Grep", failed: false, id: "a2")
        XCTAssertNotNil(rig.state.attn, "the Grep's result")
        rig.send(.activity, subagent: "A", tool: "WebFetch", failed: false, id: "a1")
        XCTAssertNil(rig.state.attn, "its own result")

        rig.send(.activity, tool: "Agent", id: "ta")
        rig.send(.activity, tool: "WebFetch", id: "tw")
        rig.send(.needsYou, tool: "WebFetch")
        rig.send(.activity, subagent: "B", tool: "Read", id: "b1")
        rig.send(.activity, subagent: "B", tool: "Read", failed: false, id: "b1")
        rig.send(.activity, tool: "Agent", failed: false, id: "ta")
        XCTAssertNotNil(rig.state.attn, "the Agent call's result")
        rig.send(.activity, tool: "Bash", id: "tb")
        XCTAssertNil(rig.state.attn, "a new call: it moved on")

        for answer in ["ElicitationResult", "next call"] {
            rig.send(.activity, subagent: "C", tool: "mcp__jira__create", id: "c1")
            rig.send(.activity, subagent: "C", tool: "Read", id: "c2")
            rig.send(.needsYou, subagent: "C", notice: false)  // the MCP tool's Elicitation
            rig.send(.activity, subagent: "C", tool: "Read", failed: false, id: "c2")
            XCTAssertNotNil(rig.state.attn, "\(answer): the parallel Read's result")
            rig.send(.activity, subagent: "C", tool: answer == "next call" ? "Grep" : nil, id: answer == "next call" ? "c3" : nil)
            XCTAssertNil(rig.state.attn, answer)
            rig.send(.activity, subagent: "C", tool: "mcp__jira__create", failed: false, id: "c1")
        }
    }

    /// Two subagents asking at once: "needs you" stays until both are
    /// answered, and a turn-level event answers everyone.
    func testEveryAskerMustBeAnswered() {
        let rig = CoreRig()
        rig.send(.turnStart)
        rig.send(.needsYou, subagent: "a1", tool: "Bash")
        rig.send(.needsYou, subagent: "a2", tool: "Edit")
        XCTAssertEqual(rig.state.attn?.more, 0, "one session")
        rig.send(.activity, subagent: "a1", tool: "Bash")
        XCTAssertNotNil(rig.state.attn, "a2 still waits")
        rig.send(.activity, subagent: "a2", tool: "Edit")
        XCTAssertNil(rig.state.attn)
        for turnLevel in [Hook.turnEnd, .turnFailed, .sessionEnd] {
            rig.send(.turnStart)
            rig.send(.needsYou, subagent: "a1", tool: "Bash")
            rig.send(.activity, subagent: "a2", tool: "Read")
            XCTAssertNotNil(rig.state.attn, turnLevel.rawValue)
            rig.send(turnLevel)
            XCTAssertNil(rig.state.attn, turnLevel.rawValue)
        }
    }

    /// A Notification repeats the request its agent's own
    /// hook makes, so one with nothing waiting is the late copy of the
    /// request that last cleared if it comes within 5 s of the clear, or
    /// before any tool call has started since: a new request always follows
    /// a new call. Here the turn has ended and it comes 5.5 s late.
    func testALateNotificationAfterTheTurnEndedIsIgnored() {
        let rig = CoreRig()
        rig.send(.turnStart)
        rig.send(.activity, tool: "Bash")
        rig.send(.needsYou, tool: "Bash")
        rig.wait(500)
        rig.send(.activity, tool: "Bash", failed: false)  // approved
        rig.send(.turnEnd)
        rig.wait(5500)
        XCTAssertEqual(rig.send(.needsYou), [], "no call since the clear")
        XCTAssertNil(rig.state.attn)
        rig.wait(60_000)
        XCTAssertNil(rig.state.attn)

        rig.send(.turnStart)
        rig.send(.activity, tool: "Bash")
        rig.wait(6000)
        rig.send(.needsYou)  // a request whose own hook never came
        XCTAssertNotNil(rig.state.attn, "a call started since the clear")
    }

    /// An `Elicitation` is a request of its own, never a late
    /// copy, however soon after a clear it comes: approved, then an MCP
    /// tool asks you something; or Esc, the idle notice, a new prompt and
    /// the MCP tool at once.
    func testAnElicitationRightAfterAClearShows() {
        let rig = CoreRig()
        rig.send(.turnStart)
        rig.send(.activity, tool: "Bash")
        rig.send(.needsYou, tool: "Bash")
        rig.wait(300)
        rig.send(.activity, tool: "Bash", failed: false)
        rig.now += 500
        rig.send(.activity, tool: "mcp__jira__create")
        rig.now += 500
        let fx = rig.send(.needsYou, notice: false)
        XCTAssertNotNil(states(fx).last?.attn)
        XCTAssertEqual(events(fx).map(\.line), [#"claude needs you on "landing"."#])
        XCTAssertEqual(states(rig.send(.needsYou)), [], "its Notification is the same request")
        rig.send(.activity)  // ElicitationResult
        XCTAssertNil(rig.state.attn)

        rig.now += 1000
        XCTAssertEqual(rig.send(.needsYou, kind: "elicitation_dialog"), [], "the Elicitation's own, late")

        rig.send(.needsYou, tool: "Bash")
        rig.wait(60_000)
        rig.send(.turnStopped)  // Esc on it; Claude's idle notice
        rig.send(.turnStart)
        rig.send(.activity, tool: "mcp__srv__deploy")
        XCTAssertNotNil(states(rig.send(.needsYou, notice: false)).last?.attn)

        // A dialog's Notification whose own hook was lost isn't taken for
        // a permission prompt's copy: only a late copy of the same kind is.
        rig.send(.activity)
        rig.send(.activity, tool: "Bash")
        rig.send(.needsYou, tool: "Bash")
        rig.wait(500)
        rig.send(.activity, tool: "Bash", failed: false)
        rig.now += 1500
        XCTAssertNotNil(states(rig.send(.needsYou, kind: "elicitation_dialog")).last?.attn)
    }

    /// A Notification that lands before its own request's
    /// hook starts a request from "anyone"; the hook, which names who asked,
    /// then takes it over, so a sibling's tool call doesn't answer it.
    func testANotificationBeforeItsRequestBecomesThatRequest() {
        let rig = CoreRig()
        rig.send(.turnStart)
        rig.send(.activity, subagent: "a1", tool: "Bash")
        rig.send(.needsYou)  // the Notification, first
        rig.send(.needsYou, subagent: "a1", tool: "Bash")
        rig.send(.activity, subagent: "a2", tool: "Read")
        XCTAssertNotNil(rig.state.attn, "a sibling's call")
        rig.send(.activity, subagent: "a1", tool: "Bash", failed: false)
        XCTAssertNil(rig.state.attn)
    }

    /// An `Elicitation` names who asked, as a tool request
    /// does, so it's answered by that agent's next event or a turn-level
    /// one: a sibling's call doesn't hide the dialog, answering it doesn't
    /// hide a sibling's prompt, and one that comes while a sibling's request
    /// waits joins it.
    func testASubagentsElicitationIsItsOwn() {
        let rig = CoreRig()
        rig.send(.turnStart)
        rig.send(.activity, subagent: "b", tool: "mcp__x__ask")
        rig.send(.needsYou, subagent: "b", notice: false)
        rig.send(.activity, subagent: "a", tool: "Read")
        XCTAssertNotNil(rig.state.attn, "b's dialog is still up")
        rig.send(.activity, subagent: "b")  // ElicitationResult
        XCTAssertNil(rig.state.attn)

        rig.send(.needsYou, subagent: "a", tool: "Bash")
        rig.send(.needsYou, subagent: "b", notice: false)
        rig.send(.activity, subagent: "b")
        XCTAssertNotNil(rig.state.attn, "a's prompt is still up")
        rig.send(.needsYou, subagent: "b", notice: false)
        rig.send(.activity, subagent: "a", tool: "Bash", failed: false)
        XCTAssertNotNil(rig.state.attn, "b's dialog is still up")
        rig.send(.activity, subagent: "b")
        XCTAssertNil(rig.state.attn)
    }

    /// A request that came as a Notification alone doesn't
    /// say who asked, so any event from the session answers it, as before
    /// subagents; but a call answers it only from its second second on.
    /// Before, a sibling's call landing between a Notification and its own
    /// hook answered it, and the hook showed it again: amber flickered, and
    /// the device announced one prompt twice.
    func testANotificationAloneIsAnsweredByAnyEventButNotACallAtOnce() {
        XCTAssertEqual(SessionTracker.noticeFirstMs, 1000)
        let rig = CoreRig()
        rig.send(.turnStart)
        rig.send(.activity, subagent: "a1", tool: "Bash")
        var fx = rig.send(.needsYou)
        rig.now += 300
        fx += rig.send(.activity, subagent: "a2", tool: "Read")
        rig.now += 300
        fx += rig.send(.needsYou, subagent: "a1", tool: "Bash")
        let needs = fx.effects.compactMap { effect -> Event? in
            guard case .record(let e) = effect, e.specificType == Core.needsYou else { return nil }
            return e
        }
        XCTAssertEqual(needs.map(\.phase), [.start], "one request, whose own hook took it over")

        rig.send(.activity, subagent: "a1", tool: "Bash", failed: false)
        rig.send(.turnEnd)
        rig.wait(6000)
        rig.send(.turnStart)
        rig.send(.activity, subagent: "a1", tool: "Bash")
        rig.send(.needsYou)  // its own hook never comes
        XCTAssertNotNil(rig.state.attn)
        rig.now += SessionTracker.noticeFirstMs - 1
        rig.send(.activity, subagent: "a2", tool: "Read")
        XCTAssertNotNil(rig.state.attn, "its own hook may still come")
        rig.now += 1
        rig.send(.activity, subagent: "a2", tool: "Read")
        XCTAssertNil(rig.state.attn)
    }

    /// A subagent you deny carries on, and one that then
    /// ends without another tool call sends only `SubagentStop`. Its end
    /// answers its own request and nobody else's, and the main agent's turn
    /// goes on working. The brain hears only that you answered.
    func testASubagentsEndAnswersOnlyItsOwnRequest() {
        let rig = CoreRig()
        rig.send(.turnStart)
        rig.send(.activity, tool: "Agent")
        rig.send(.activity, subagent: "a1", tool: "Bash")
        rig.send(.needsYou, subagent: "a1", tool: "Bash")
        rig.send(.needsYou, subagent: "a2", tool: "Edit")
        rig.wait(20_000)  // both denied: no hook says so
        XCTAssertEqual(states(rig.send(.subagentEnd, subagent: "a3")), [], "a sibling's end")
        XCTAssertEqual(states(rig.send(.subagentEnd)), [], "an end that names no subagent")
        let first = rig.state.attn?.id
        XCTAssertEqual(states(rig.send(.subagentEnd, subagent: "a1")).count, 1, "a2's prompt is shown now")
        XCTAssertNotNil(rig.state.attn, "a2 still waits")
        XCTAssertNotEqual(rig.state.attn?.id, first)
        let fx = rig.send(.subagentEnd, subagent: "a2")
        XCTAssertNil(states(fx).last?.attn)
        XCTAssertEqual(states(fx).last?.doing, "working", "the main agent's turn goes on")
        XCTAssertEqual(rig.sessions, [["claude", "landing", "working"]])
        XCTAssertEqual(events(fx).map(\.line), [#"You answered claude on "landing"."#], "you denied it, and nothing else")
        rig.send(.activity, tool: "Agent", failed: false)
        XCTAssertEqual(finished(rig.send(.turnEnd)), ["done"])
    }

    /// It answers nobody else: not the main agent, and not a request that
    /// came as a Notification alone, which doesn't say who asked (a1's own
    /// hook comes more than 5 s later, so it's another request). The end of
    /// a subagent that never asked leaves either one up.
    func testASubagentsEndLeavesOtherAskersWaiting() {
        for asker in ["main agent", "notification alone"] {
            let rig = CoreRig()
            rig.send(.turnStart)
            rig.send(.needsYou, tool: asker == "main agent" ? "Bash" : nil)
            let shown = rig.state.attn
            XCTAssertNotNil(shown, asker)
            XCTAssertEqual(states(rig.send(.subagentEnd, subagent: "a2")), [], "\(asker): a2 never asked")
            XCTAssertEqual(rig.state.attn, shown, asker)
            rig.wait(6000)
            rig.send(.needsYou, subagent: "a1", tool: "Bash")
            rig.send(.subagentEnd, subagent: "a1")
            XCTAssertNotNil(rig.state.attn, asker)
            rig.send(.activity, tool: "Bash")
            XCTAssertNil(rig.state.attn, asker)
        }
    }

    /// A subagent's end isn't activity. One that comes
    /// after its session's turn has ended (a background subagent finishing
    /// late) leaves the session idle, one from a session Boop hasn't seen
    /// creates it idle, and a turn gone stale stays stale. A request that
    /// came while no turn was going leaves the session idle when it clears.
    func testASubagentsEndNeverMakesASessionWork() {
        let rig = CoreRig(rules: .often)
        rig.turn(5000)
        XCTAssertEqual(states(rig.send(.subagentEnd, subagent: "a1")), [])
        XCTAssertEqual(rig.sessions, [["claude", "landing", "idle"]])
        XCTAssertEqual(workCheckIns(rig.wait(10 * 60_000)), [], "no working check-in")

        rig.send(.subagentEnd, session: "s2", subagent: "a1")
        XCTAssertEqual(rig.sessions, [["claude", "landing", "idle"], ["claude", "landing", "idle"]])

        rig.send(.turnStart, session: "s3")
        rig.wait(SessionFold.staleWorkMs)
        // Resting an hour, it has dozed off too (`Core.dozeOffMs`).
        XCTAssertEqual(rig.state.doing, "asleep", "an hour without events")
        XCTAssertEqual(states(rig.send(.subagentEnd, session: "s3", subagent: "a1")), [])
        XCTAssertEqual(rig.state.doing, "asleep", "still stale")

        rig.send(.needsYou, session: "s4", subagent: "a1", tool: "Bash")
        XCTAssertNotNil(rig.state.attn)
        let fx = rig.send(.subagentEnd, session: "s4", subagent: "a1")
        XCTAssertNil(states(fx).last?.attn)
        XCTAssertEqual(states(fx).last?.doing, "idle", "no turn was going")
    }

    /// The strip names where the request was made.
    /// While it waits, a sibling subagent's calls from another folder don't
    /// move the session's project, so the strip doesn't flip between them,
    /// and no new `state` goes out for a request that hasn't changed.
    func testAWaitingSessionKeepsItsProject() {
        let rig = CoreRig()
        rig.send(.turnStart, project: "alpha")
        rig.send(.needsYou, subagent: "a1", project: "alpha", tool: "Bash")
        var fx = Fx()
        for p in ["web", "alpha", "web"] { fx += rig.send(.activity, subagent: "a2", project: p, tool: "Bash") }
        XCTAssertEqual(states(fx), [])
        XCTAssertEqual(rig.state.attn?.project, "alpha")
        XCTAssertEqual(rig.sessions, [["claude", "alpha", "waiting"]])
        rig.send(.activity, subagent: "a1", project: "alpha", tool: "Bash")  // approved
        rig.send(.activity, subagent: "a2", project: "web", tool: "Bash")
        XCTAssertEqual(rig.sessions, [["claude", "web", "working"]], "then it follows its events again")
    }

    /// The sign shows the thread's name
    /// in the project's place, cut at a word to the sign's 47 bytes. The session keeps
    /// the last name an event brought, and one with none sends no `name`.
    func testTheStripNamesTheThreadThatAsks() {
        let rig = CoreRig()
        var ask = rig.event(.needsYou, project: "landing", tool: "Bash")
        ask.data["name"] = "Thread name on \"needs you\" screen, with a sign on it"
        rig.send(ask)
        XCTAssertEqual(rig.state.attn?.name, "Thread name on \"needs you\" screen, with a…")
        XCTAssertTrue(rig.state.jsonLine.contains(#""project":"landing","name":"Thread name on \"needs you\" screen, with a…","more":0"#))
        XCTAssertEqual(rig.core.sessionList(at: rig.now).first?.name, "Thread name on \"needs you\" screen, with a sign on it",
                       "the popover shows it whole")
        rig.send(.activity, tool: "Bash")  // approved
        rig.send(.needsYou, tool: "Edit")  // a request that brings no name
        XCTAssertEqual(rig.state.attn?.name, "Thread name on \"needs you\" screen, with a…", "the session keeps it")
        rig.send(.needsYou, session: "s2", project: "jetpack", tool: "Bash")
        rig.send(.activity)  // s1 answered: s2 is shown
        XCTAssertEqual(rig.state.attn?.project, "jetpack")
        XCTAssertEqual(rig.state.attn?.name, "")
        XCTAssertFalse(rig.state.jsonLine.contains("\"name\""))
    }

    /// Every event can bring the thread's name, so the
    /// popover and a cheer name a thread before it ever asks, and follow a
    /// rename at its next event.
    func testAThreadIsNamedBeforeItAsks() {
        let rig = CoreRig()
        var prompt = rig.event(.turnStart, project: "landing")
        prompt.data["name"] = "Fix the nav"
        rig.send(prompt)
        XCTAssertEqual(rig.core.sessionList(at: rig.now).first?.name, "Fix the nav")
        XCTAssertEqual(rig.view.who(about: SessionFold.key(.claude, "s1"), rig.pipeline.transcript.view(now: rig.now))?.thread,
                       "Fix the nav", "a cheer names it")
        rig.send(.activity, tool: "Bash")  // an event with no name keeps it
        XCTAssertEqual(rig.core.sessionList(at: rig.now).first?.name, "Fix the nav")
        var renamed = rig.event(.activity, tool: "Edit")
        renamed.data["name"] = "Nav bar fix"
        rig.send(renamed)
        XCTAssertEqual(rig.core.sessionList(at: rig.now).first?.name, "Nav bar fix")
    }

    func testMoreThanOneShowsTheOldestWithACount() {
        let rig = CoreRig()
        rig.send(.needsYou, .claude, session: "a", project: "jetpack", tool: "Bash")
        rig.wait(1000)
        rig.send(.needsYou, .claude, session: "b", project: "landing", tool: "Edit")
        XCTAssertEqual(rig.state.attn, BoardState.Attention(agent: "claude", project: "jetpack", more: 1, id: 1, kind: .approve))
        rig.send(.activity, session: "a")
        XCTAssertEqual(rig.state.attn, BoardState.Attention(agent: "claude", project: "landing", more: 0, id: 2, kind: .approve))
    }

    /// "a different request becomes the one shown: one
    /// more chirp". The device can only tell by `attn.id`, the request's
    /// number: two worktrees of one repo have the same
    /// agent and project. The number stays while more requests come and go
    /// behind it, and a new one is shown when the first is answered.
    func testTheRequestShownHasItsOwnNumber() {
        let rig = CoreRig()
        rig.send(.turnStart, session: "a")
        rig.send(.turnStart, session: "b")
        rig.send(.needsYou, session: "a", tool: "Bash")
        let first = rig.state.attn?.id
        rig.wait(400)
        rig.send(.needsYou, session: "b", tool: "Bash")
        XCTAssertEqual(rig.state.attn?.more, 1)
        XCTAssertEqual(rig.state.attn?.id, first, "still a's")
        rig.wait(400)
        rig.send(.activity, session: "a", tool: "Bash", failed: false)
        XCTAssertEqual(rig.state.attn?.project, "landing")
        XCTAssertNotEqual(rig.state.attn?.id, first, "b's is shown now")
        XCTAssertEqual(rig.state.attn?.more, 0)
    }

    /// The same inside one session: when one of two subagents asking is
    /// answered, the other's prompt is the one Claude shows, so it's a
    /// different request. A sibling asking too, or the hook of a request
    /// its Notification started, isn't.
    func testASecondAskerAnsweredShowsAnotherRequest() {
        let rig = CoreRig()
        rig.send(.turnStart)
        rig.send(.needsYou, subagent: "a1", tool: "Bash")
        let first = rig.state.attn?.id
        rig.send(.needsYou)  // its Notification
        rig.send(.needsYou, subagent: "a2", tool: "Edit")
        XCTAssertEqual(rig.state.attn?.id, first)
        rig.send(.activity, subagent: "a1", tool: "Bash", failed: false)
        XCTAssertNotNil(rig.state.attn)
        XCTAssertNotEqual(rig.state.attn?.id, first)

        rig.send(.turnEnd)
        rig.wait(6000)
        rig.send(.turnStart)
        rig.send(.activity, subagent: "a3", tool: "Bash")
        rig.send(.needsYou)  // a Notification first
        let second = rig.state.attn?.id
        XCTAssertNotNil(second)
        rig.send(.needsYou, subagent: "a3", tool: "Bash")
        XCTAssertEqual(rig.state.attn?.id, second, "its own hook")
    }

    /// `attn` names the session that has waited longest.
    /// Two requests in the same millisecond keep the order they arrived
    /// in, not the order the sessions were first seen.
    func testRequestsInTheSameMillisecondKeepTheirOrder() {
        let rig = CoreRig()
        rig.send(.turnStart, session: "s1", project: "jetpack")
        rig.send(.turnStart, session: "s2", project: "landing")
        rig.send(.needsYou, session: "s2", project: "landing", tool: "Bash")
        let first = rig.state.attn
        let fx = rig.send(.needsYou, session: "s1", project: "jetpack", tool: "Bash")
        XCTAssertEqual(states(fx).map { $0.attn?.project }, ["landing"])
        XCTAssertEqual(rig.state.attn?.id, first?.id)
        XCTAssertEqual(rig.state.attn?.more, 1)
        XCTAssertEqual(rig.sessions.map { $0[1] }, ["landing", "jetpack"])
    }

    /// After 10 minutes with no events "needs you" clears,
    /// and the session goes idle rather than back to working: no sweat drop
    /// and no working check-in while the agent may still be waiting on its prompt.
    func testSafetyNetClearsAfterTenQuietMinutes() {
        XCTAssertEqual(SessionFold.safetyNetMs, 600_000)
        let rig = CoreRig(rules: .often)
        rig.send(.turnStart)
        rig.send(.needsYou, tool: "Bash")
        rig.wait(599_000)
        XCTAssertNotNil(rig.state.attn)
        rig.wait(1000)
        XCTAssertNil(rig.state.attn)
        XCTAssertEqual(rig.state.doing, "idle")
        XCTAssertEqual(rig.sessions, [["claude", "landing", "idle"]])
        XCTAssertEqual(workCheckIns(rig.wait(600_000)), [], "no working check-in")
        XCTAssertEqual(states(rig.send(.activity, tool: "Bash")).last?.doing, "working", "until the agent acts again")
    }

    /// The safety net also covers a Codex request no tick
    /// saw through its 2 s grace, as when the Mac sleeps right after Codex
    /// asks: the session goes idle rather than staying at work.
    func testSafetyNetCoversACodexRequestStillInItsGrace() {
        let rig = CoreRig(rules: .often)
        rig.send(.turnStart, .codex)
        rig.send(.activity, .codex, tool: "shell", topic: "deploy")
        rig.send(.needsYou, .codex, tool: "shell")
        rig.now += SessionFold.safetyNetMs  // one tick, on waking
        let fx = rig.note(Fx(rig.pipeline.tick(at: rig.now)))
        XCTAssertEqual(states(fx).last?.doing, "idle")
        XCTAssertNil(rig.state.attn)
        XCTAssertEqual(events(fx), [], "it never showed")
        XCTAssertEqual(rig.sessions, [["codex", "landing", "idle"]])
        XCTAssertEqual(workCheckIns(rig.wait(600_000)), [], "no working check-in")
    }

    func testWhileSomethingNeedsYouNothingWakesTheBrain() {
        let rig = CoreRig()
        rig.send(.turnStart, session: "a")
        rig.send(.turnStart, session: "b")
        rig.wait(5000)
        rig.send(.needsYou, session: "a", tool: "Bash")
        rig.wait(60_000)
        let ended = rig.send(.turnEnd, session: "b")
        XCTAssertEqual(woke(ended), [])
        XCTAssertEqual(events(ended).count, 1, "it still comes, for HISTORY")
    }

    /// An event that answers the last asker clears the
    /// request before it applies, so the event it makes is judged with
    /// nothing needing you, whichever kind it is:
    /// tests that fail right after you approved them, the turn Claude's
    /// idle notice stops after Esc on its prompt, and Codex's `Interrupt`.
    func testAnEventThatAnswersTheRequestWakesTheBrain() {
        let rig = CoreRig()
        rig.send(.turnStart)
        rig.send(.activity, tool: "Bash", topic: "tests")
        rig.send(.needsYou, tool: "Bash")
        rig.wait(2000)
        XCTAssertEqual(woke(rig.send(.activity, tool: "Bash", topic: "tests", failed: true)),
                       [#"claude's tests failed on "landing"."#])

        rig.send(.turnStart)
        rig.send(.needsYou, tool: "Bash")
        rig.wait(61_000)
        XCTAssertEqual(woke(rig.send(.turnStopped)).count, 1, "the stopped turn")

        rig.send(.turnStart, .codex, session: "c")
        rig.send(.needsYou, .codex, session: "c", tool: "shell")
        rig.wait(3000)
        XCTAssertNotNil(rig.state.attn)
        XCTAssertEqual(woke(rig.send(.turnStopped, .codex, session: "c")).count, 1, "Codex's Interrupt")
        XCTAssertNil(rig.state.attn)
    }

    /// Attention wins, so a turn
    /// that finishes while something needs you is recorded but wakes no
    /// brain, and nothing celebrates it. A turn whose `Stop` answers its
    /// own request reaches the brain, since nothing needs you by then.
    func testAFinishWhileSomethingNeedsYouWakesNothing() {
        let rig = CoreRig()
        rig.send(.turnStart, session: "a", project: "jetpack")
        rig.send(.turnStart, session: "b")
        rig.wait(3000)
        rig.send(.needsYou, session: "a", project: "jetpack", tool: "Bash")
        let fx = rig.send(.turnEnd, session: "b")
        XCTAssertEqual(events(fx).map { $0.facts["outcome"] }, ["done"])
        XCTAssertEqual(finished(fx), [], "recorded, but the brain isn't woken")
        rig.send(.activity, session: "a", project: "jetpack", tool: "Bash")  // approved
        let next = rig.send(.turnEnd, session: "a", project: "jetpack")
        XCTAssertEqual(finished(next), ["done"], "nothing needs you now")

        rig.send(.turnStart, session: "b")
        rig.send(.needsYou, session: "b", tool: "Bash")
        let own = rig.send(.turnEnd, session: "b")
        XCTAssertEqual(finished(own), ["done"], "its own Stop answered its request first")
    }
}

// MARK: - You and Boop

final class CoreYouAndBoopTests: XCTestCase {

    /// BOOT is the Mac's to judge: with nobody in line a press is a poke,
    /// and with an agent idle it opens that agent.
    func testAPressOpensTheNextOneOrPokes() {
        let rig = CoreRig()
        let alone = rig.note(Fx(rig.pipeline.press(at: rig.now)))
        XCTAssertEqual(opened(alone), [])
        XCTAssertEqual(rig.ruleActions, ["wiggle"], "nobody in line: a poke")
        rig.wait(5000)
        rig.send(.turnStart)
        rig.send(.turnEnd)
        rig.wait(1000)
        let before = rig.ruleActions
        XCTAssertEqual(opened(rig.note(Fx(rig.pipeline.press(at: rig.now)))).count, 1, "the idle agent opens")
        XCTAssertEqual(rig.ruleActions, before, "and no poke")
    }

    /// The `state` message carries a to-do list, as counts, while nothing
    /// needs you: the front agent's alone (`watched`), as the top line
    /// names it; with no front, the longest turn's, one whose turn's start
    /// isn't known (a helper working on after its turn) last. The working tier counts from the start of
    /// the agents' working stretch, which a helper working on carries.
    func testTheStateCarriesTheLongestTurnsToDos() {
        let rig = CoreRig()
        func list(_ done: Int, _ total: Int, session: String) {
            var e = rig.event(.activity, session: session, tool: "TodoWrite")
            e.data["todos_done"] = .int(Int64(done))
            e.data["todos_total"] = .int(Int64(total))
            rig.send(e)
        }
        rig.send(.turnStart, session: "a")
        XCTAssertNil(rig.state.todo)
        rig.wait(1000)
        rig.send(.turnStart, session: "b")
        list(1, 4, session: "b")
        XCTAssertEqual(rig.state.todo, BoardState.Todo(done: 1, total: 4), "b's, the front agent's (prompted last)")
        list(3, 7, session: "a")
        XCTAssertEqual(rig.state.todo, BoardState.Todo(done: 1, total: 4), "a's turn is longer, but not in front (R3A-1)")
        XCTAssertTrue(rig.state.jsonLine.contains(#""todo":{"done":1,"total":4}"#), rig.state.jsonLine)
        rig.send(.needsYou, session: "b", tool: "Bash")
        XCTAssertNil(rig.state.todo, "not while something needs you")
        rig.send(.turnEnd, session: "b")
        rig.send(.turnEnd, session: "a")
        // c's list, then its turn ends and a helper works on.
        rig.send(.turnStart, session: "c")
        list(2, 5, session: "c")
        rig.send(.turnEnd, session: "c")
        rig.send(.activity, session: "c", subagent: "h1", tool: "Bash")
        XCTAssertEqual(rig.state.working, 1, "its helper works on")
        XCTAssertEqual(rig.state.todo, BoardState.Todo(done: 2, total: 5), "though its turn's start isn't known")
        rig.wait(9 * 60_000, every: 60_000)
        rig.send(.turnStart, session: "d")
        XCTAssertNil(rig.state.todo, "d, in front, has no list; c's is not its (R3A-1)")
        XCTAssertTrue(rig.state.when.contains("tier2"), "the stretch, c's turn and its helper's, has run 9 minutes")
        rig.wait(6 * 60_000, every: 60_000)
        XCTAssertTrue(rig.state.when.contains("tier3"))
    }

    /// A turn whose end never came (the hook lost, or an interrupt that
    /// sent none) stops working after a silent hour, though its agent's
    /// process runs: the busy count and the to-do list go, its tier is
    /// idle's from its last word, and the view's working check-ins stop.
    func testATurnWhoseEndWasLostStopsWorkingAfterAnHour() {
        let rig = CoreRig(isRunning: { _ in true })
        var start = rig.event(.turnStart)
        start.data["process"] = .object(["pid": 4242, "started": 1])
        rig.send(start)
        var list = rig.event(.activity, tool: "TodoWrite")
        list.data["todos_done"] = 1
        list.data["todos_total"] = 3
        rig.send(list)
        rig.wait(30 * 60_000, every: 60_000)
        XCTAssertTrue(rig.state.when.contains("tier3"))
        XCTAssertEqual(rig.state.working, 1)
        XCTAssertNotNil(rig.state.todo)
        XCTAssertTrue(rig.view.isWorking(at: rig.now, rig.pipeline.transcript.view(now: rig.now)))
        rig.wait(SessionFold.staleWorkMs - 30 * 60_000, every: 60_000)
        // Its last word an hour ago, it has dozed off (`Core.dozeOffMs`).
        XCTAssertEqual(rig.state.doing, "asleep", "an hour silent")
        XCTAssertEqual(rig.state.working, 0)
        XCTAssertNil(rig.state.todo)
        XCTAssertTrue(rig.state.when.contains("tier3"), "idle's now: its turn's last word was an hour ago")
        XCTAssertFalse(rig.view.isWorking(at: rig.now, rig.pipeline.transcript.view(now: rig.now)), "no more check-ins")
        let beats = rig.wait(2 * 3600 * 1000, every: 60_000).views.filter { $0.name == "heartbeat" && $0.facts["working_ms"] != nil }
        XCTAssertEqual(beats.count, 0, "none all night")
    }

    /// A finger held on the sign dismisses the request that shows: the
    /// sign goes, the session counts as idle and stays first in BOOT's
    /// line, a tap is a poke again, and the brain may wake. Nothing answers
    /// the agent, and its next request shows again.
    /// A request says what it asks of you, so the card can say how long it
    /// will take: a plan to read when Claude asks to leave plan mode, a
    /// question when it asks for input, else a call to allow.
    func testARequestSaysWhatItAsks() {
        typealias Kind = BoardState.Attention.Kind
        XCTAssertEqual(Kind.of(asking: "permission", tools: ["Bash"]), .approve)
        XCTAssertEqual(Kind.of(asking: "permission", tools: ["ExitPlanMode"]), .plan)
        XCTAssertEqual(Kind.of(asking: "input", tools: [""]), .question)
        XCTAssertEqual(Kind.of(asking: "permission", tools: ["AskUserQuestion"]), .question)
        XCTAssertEqual(Kind.of(asking: nil, tools: []), .approve)
        XCTAssertTrue(Kind.allCases.map(\.words).allSatisfy { $0.count <= 16 }, "the board's card holds 16 characters")
        let rig = CoreRig()
        rig.send(.turnStart, session: "a")
        rig.send(.needsYou, session: "a", tool: "ExitPlanMode")
        XCTAssertEqual(rig.state.attn?.kind, .plan)
        XCTAssertEqual(rig.state.fields["attn"]?.object?["kind"], "plan", "the board is told it")
    }

    func testHoldingTheSignDismissesItsRequest() {
        let rig = CoreRig()
        rig.send(.turnStart, session: "a")
        rig.send(.needsYou, session: "a", tool: "Bash")
        XCTAssertNotNil(rig.state.attn)
        XCTAssertNotNil(rig.core.needsYouBlock)
        let fx = rig.note(Fx(rig.pipeline.gesture(Core.dismissGesture, request: rig.state.attn?.id, at: rig.now)))
        XCTAssertNil(rig.state.attn, "the sign goes")
        XCTAssertNil(rig.core.needsYouBlock, "the brain may wake")
        XCTAssertEqual(rig.state.idle, 1, "it waits on you as an idle session does")
        let ended = fx.effects.compactMap { effect -> Event? in
            guard case .record(let e) = effect, e.specificType == Core.needsYou, e.phase == .end else { return nil }
            return e
        }
        XCTAssertEqual(ended.map { $0["why"]?.string }, [Core.Why.dismissed.rawValue])
        XCTAssertEqual(rig.sessions.first?.last, "waiting", "the popover still lists it as waiting")
        rig.wait(1000)
        XCTAssertEqual(opened(rig.poke()), [], "a tap is a poke again")
        XCTAssertEqual(opened(rig.note(Fx(rig.pipeline.press(at: rig.now)))).map(\.session), ["a"], "first in BOOT's line")
        rig.wait(1000)
        rig.send(.activity, session: "a", tool: "Bash", failed: false)
        rig.send(.needsYou, session: "a", tool: "Bash")
        XCTAssertNotNil(rig.state.attn, "its next request shows")
    }

    /// The popover's Dismiss on the request its card shows, the first
    /// waiting session's.
    func dismissCard(_ rig: CoreRig) {
        guard let attn = rig.state.attn, let s = rig.core.groups(at: rig.now).shown.first else { return }
        rig.note(Fx(rig.pipeline.dismiss(s.key, request: attn.id, at: rig.now)))
    }

    /// The popover lists the request that shows before one you dismissed,
    /// so its needs-you card (the first waiting) names the sign's; BOOT's
    /// line puts it first too. A dismissed request rests as an idle
    /// session does, from when you dismissed it, so idle's tier counts
    /// from the latest dismissal.
    func testADismissedRequestComesAfterTheOneThatShows() {
        let rig = CoreRig()
        rig.send(.turnStart, session: "c", project: "docs")
        rig.send(.turnEnd, session: "c", project: "docs")
        rig.wait(6 * 60_000)
        XCTAssertTrue(rig.state.when.contains("tier2"))
        rig.send(.needsYou, session: "a", project: "api", tool: "Bash")
        rig.wait(1000)
        rig.send(.needsYou, session: "b", project: "web", tool: "Bash")
        dismissCard(rig)
        XCTAssertEqual(rig.state.attn?.project, "web")
        XCTAssertEqual(rig.sessions, [["claude", "web", "waiting"], ["claude", "api", "waiting"], ["claude", "docs", "idle"]])
        XCTAssertEqual(rig.core.line(at: rig.now).map(\.id), ["b", "a", "c"])
        XCTAssertEqual(rig.core.sessionList(at: rig.now).map(\.dismissed), [false, true, false],
                       "the popover's row says which request you put away")
        rig.wait(1000)
        dismissCard(rig)
        XCTAssertNil(rig.state.attn)
        XCTAssertEqual(rig.state.idle, 3)
        XCTAssertFalse(rig.state.when.contains { $0.hasPrefix("tier") }, "b was dismissed just now")
        rig.wait(60_000)
        XCTAssertTrue(rig.state.when.contains("tier1"), "a minute after the last dismissal")
    }

    /// A desk whose only session waits on a request you dismissed rests
    /// from the dismissal: its tiers come, the last one too, as an idle desk
    /// does.
    func testADeskWithOnlyADismissedRequestRestsFromTheDismissal() {
        let rig = CoreRig(isRunning: { _ in true })
        rig.send(.turnStart)
        var ask = rig.event(.needsYou, tool: "Bash")
        ask.data["process"] = .object(["pid": 4242, "started": 1])
        rig.send(ask)
        rig.wait(20 * 60_000, every: 60_000)
        XCTAssertNotNil(rig.state.attn, "its agent waits")
        XCTAssertEqual(rig.state.when.filter { $0.hasPrefix("tier") }, [], "no tier while it shows")
        dismissCard(rig)
        XCTAssertEqual(rig.state.doing, "idle")
        XCTAssertEqual(rig.state.idle, 1)
        rig.wait(60_000)
        XCTAssertTrue(rig.state.when.contains("tier1"))
        rig.wait(15 * 60_000, every: 60_000)
        XCTAssertTrue(rig.state.when.contains("tier3"), "a quarter of an hour after the dismissal")
    }

    /// The board's hold names the request its sign showed (`attn.id`): one
    /// that took the sign as the first was answered during the hold isn't
    /// dismissed unseen, and a hold that names none dismisses nothing.
    func testAHoldDismissesOnlyTheRequestItsSignShowed() {
        let rig = CoreRig()
        rig.send(.turnStart, session: "a", project: "api")
        rig.send(.needsYou, session: "a", project: "api", tool: "Bash")
        rig.wait(1000)
        rig.send(.needsYou, session: "b", project: "web", tool: "Bash")
        let held = rig.state.attn?.id
        XCTAssertEqual(rig.state.attn?.project, "api")
        rig.send(.activity, session: "a", tool: "Bash", failed: false)
        XCTAssertEqual(rig.state.attn?.project, "web", "a's answered within the hold, and b's takes the sign")
        rig.note(Fx(rig.pipeline.gesture(Core.dismissGesture, request: held, at: rig.now)))
        XCTAssertEqual(rig.state.attn?.project, "web", "b's wasn't the one held")
        rig.note(Fx(rig.pipeline.gesture(Core.dismissGesture, at: rig.now)))
        XCTAssertEqual(rig.state.attn?.project, "web", "a hold naming no request")
        rig.note(Fx(rig.pipeline.gesture(Core.dismissGesture, request: rig.state.attn?.id, at: rig.now)))
        XCTAssertNil(rig.state.attn)
    }

    /// A Claude app thread whose agent's process ends while it waits or
    /// works stops: the core, the only one that asks the OS, records its
    /// turn stopping in the transcript (`Core.agentGone`), and the request
    /// ends saying why. The thread stays, idle, as the app keeps it. The
    /// view, which never asks, stops it from that record, now and in a fold
    /// of the transcript later, whatever runs then; it tells the brain
    /// nothing, and no rule plays the stop.
    func testAnAgentGoneIsRecordedAsItsTurnStopping() throws {
        final class Running { var value = true }
        let running = Running()
        let rig = CoreRig(isRunning: { _ in running.value })
        let app = "local_3d70f836-1432-467b-b6b6-06fb9829a5b6"
        rig.send(.turnStart, appSession: app)
        var ask = rig.event(.needsYou, tool: "Bash", appSession: app)
        ask.data["process"] = .object(["pid": 4242, "started": 1])
        rig.send(ask)
        rig.wait(60_000)
        XCTAssertNotNil(rig.state.attn, "its process runs: it waits")
        running.value = false
        let fx = rig.wait(SessionTracker.liveCheckMs)
        let records = fx.effects.compactMap { effect -> Event? in if case .record(let e) = effect { e } else { nil } }
        let stop = records.first { $0.specificType == Core.agentGone }
        XCTAssertEqual(stop?.type, .turn)
        XCTAssertEqual(stop?.phase, .end)
        XCTAssertEqual(stop?["outcome"]?.string, "stopped")
        XCTAssertEqual(stop?.session, "s1")
        XCTAssertEqual(stop?["why"]?.string, "its agent's process ended")
        XCTAssertEqual(records.filter { $0.specificType == Core.needsYou }.map { $0["why"]?.string }, ["its agent's process ended"])
        XCTAssertNil(rig.state.attn)
        XCTAssertEqual(rig.state.idle, 1, "the session stays, idle")
        XCTAssertEqual(rig.sessions, [["claude", "landing", "idle"]])
        XCTAssertEqual(moments(fx), [], "nobody stopped it")
        XCTAssertEqual(woke(fx), [], "nothing for the brain")
        let thread = rig.pipeline.threads["claude/s1"]
        XCTAssertNotNil(thread, "the view keeps it")
        XCTAssertNil(thread?.needsSince)
        XCTAssertEqual(thread?.working, false)
        let refold = TranscriptView().sessions(rig.pipeline.transcript.view(now: rig.now))["claude/s1"]
        XCTAssertNotNil(refold, "and so does a fold later")
        XCTAssertNil(refold?.needsSince)
        XCTAssertEqual(refold?.working, false)
        // A core that heard the same turn plays no stop for the record.
        let other = CoreRig(isRunning: { _ in true })
        other.send(.turnStart)
        var heard = try XCTUnwrap(stop)
        heard.seq = 99
        XCTAssertEqual(moments(other.core.handle(heard)), [])
        XCTAssertEqual(other.state.working, 0)
    }

    /// A session that's gone with no `SessionEnd` ends: its process ended
    /// while it waited (a terminal closed, a Remote Control session
    /// archived on claude.ai), or, once idle, it was archived in its app.
    /// The core, the only one that asks, records its end, with why
    /// (`Core.sessionGone`), and a request ends saying why; the view ends
    /// it from that record, now and in a fold later. Its next prompt brings
    /// it back.
    func testASessionGoneIsRecordedAsItsEnd() throws {
        final class World {
            var running = true
            var archived = false
        }
        let world = World()
        let rig = CoreRig(isRunning: { _ in world.running }, archive: { _ in world.archived ? .archived : .open })
        func send(_ kind: Hook, tool: String? = nil) {
            var e = rig.event(kind, tool: tool)
            e.data["process"] = .object(["pid": 4242, "started": 1])
            rig.send(e)
        }
        send(.turnStart)
        send(.needsYou, tool: "Bash")
        rig.wait(60_000)
        XCTAssertNotNil(rig.state.attn)
        let active = rig.view.fold.lastActivityAt
        world.running = false
        let fx = rig.wait(SessionTracker.liveCheckMs)
        XCTAssertEqual(rig.view.fold.lastActivityAt, active, "nobody did anything: the idle check-ins keep their count")
        let records = fx.effects.compactMap { effect -> Event? in if case .record(let e) = effect { e } else { nil } }
        let end = records.first { $0.specificType == Core.sessionGone }
        XCTAssertEqual(end?.type, .session)
        XCTAssertEqual(end?.phase, .end)
        XCTAssertEqual(end?.session, "s1")
        XCTAssertEqual(end?["why"]?.string, "process")
        XCTAssertNil(records.first { $0.specificType == Core.agentGone }, "an end, not a stopped turn")
        XCTAssertEqual(records.filter { $0.specificType == Core.needsYou }.map { $0["why"]?.string }, ["its agent's process ended"])
        XCTAssertNil(rig.state.attn)
        XCTAssertEqual(rig.sessions, [], "the session is gone")
        XCTAssertEqual(moments(fx).filter { $0.anim != nil }, [], "a caption says why it sleeps, and nothing plays")
        XCTAssertEqual(woke(fx), [], "nothing for the brain")
        XCTAssertNil(rig.pipeline.threads["claude/s1"], "the view ends it")
        XCTAssertNil(TranscriptView().sessions(rig.pipeline.transcript.view(now: rig.now))["claude/s1"], "and so does a fold later")

        world.running = true
        send(.turnStart)
        XCTAssertEqual(rig.sessions, [["claude", "landing", "working"]], "its next prompt brings it back")
        send(.turnEnd)
        world.archived = true
        let archived = rig.wait(SessionTracker.liveCheckMs).effects.compactMap { effect -> Event? in
            if case .record(let e) = effect { e } else { nil }
        }
        XCTAssertEqual(archived.filter { $0.specificType == Core.sessionGone }.map { $0["why"]?.string }, ["archived"])
        XCTAssertEqual(rig.sessions, [])
        XCTAssertNil(rig.pipeline.threads["claude/s1"])
    }

    /// The popover's Dismiss names the request its card showed and its
    /// session, and dismisses it only while both match: a request that
    /// took the card's place between drawing and the click isn't
    /// dismissed unseen, nor another session's with that number. The next
    /// that needs you shows.
    func testThePopoversDismissNamesTheRequestItsCardShowed() throws {
        let rig = CoreRig()
        rig.send(.turnStart, session: "a", project: "api")
        rig.send(.needsYou, session: "a", project: "api", tool: "Bash")
        rig.wait(1000)
        rig.send(.needsYou, session: "b", project: "web", tool: "Bash")
        XCTAssertEqual(rig.state.attn?.project, "api")
        XCTAssertEqual(rig.state.attn?.more, 1)
        let card = try XCTUnwrap(rig.state.attn?.id)
        let a = SessionFold.key(.claude, "a"), b = SessionFold.key(.claude, "b")
        rig.note(Fx(rig.pipeline.dismiss(b, request: card, at: rig.now)))
        XCTAssertEqual(rig.state.attn?.more, 1, "b's isn't the card's request")
        // A subagent asks too, then the main agent's request is answered:
        // a new request of a's takes the card before the click.
        rig.send(.needsYou, session: "a", subagent: "h1", project: "api", tool: "Edit")
        rig.send(.activity, session: "a", project: "api", tool: "Bash", done: true)
        XCTAssertEqual(rig.state.attn?.project, "api")
        XCTAssertNotEqual(rig.state.attn?.id, card, "another request")
        rig.note(Fx(rig.pipeline.dismiss(a, request: card, at: rig.now)))
        XCTAssertEqual(rig.state.attn?.project, "api", "the click was for the request before it")
        dismissCard(rig)
        XCTAssertEqual(rig.state.attn?.project, "web")
        XCTAssertEqual(rig.state.attn?.more, 0)
        dismissCard(rig)
        XCTAssertNil(rig.state.attn)
    }

    /// Face down is do not disturb until it's turned back up: nothing
    /// wakes the brain in between. Turning it up is face down's end, with
    /// no line of its own; what comes after wakes the brain again.
    func testFaceDownHoldsTheBrainUntilItsTurnedUp() {
        let rig = CoreRig()
        rig.send(.turnStart)
        XCTAssertEqual(woke(rig.note(Fx(rig.pipeline.gesture("facedown", at: rig.now)))), [])
        rig.wait(60_000)
        XCTAssertEqual(woke(rig.send(.turnEnd)), [], "a finished turn while it lies face down")
        XCTAssertEqual(woke(rig.gesture("dizzy")), [], "a shake, which the board feels face down too")
        XCTAssertEqual(woke(rig.note(Fx(rig.pipeline.press(at: rig.now)))), [], "BOOT's poke, pressed face down")
        XCTAssertEqual(woke(rig.said("you there?")).count, 1, "what you say still wakes it")
        rig.wait(5000)
        XCTAssertEqual(events(rig.note(Fx(rig.pipeline.gesture("peekaboo", at: rig.now)))), [], "the board's peekaboo: face down's end")
        rig.wait(5000)
        rig.send(.turnStart)
        rig.wait(60_000)
        XCTAssertEqual(woke(rig.send(.turnEnd)).count, 1, "face up again")
    }

    /// What the board senses only face up ends face down whatever the Mac
    /// last heard: a pick-up and its put-down, and a finger on the screen,
    /// which lies against the desk face down.
    func testAPickUpOrAFingerOnTheScreenEndsFaceDown() {
        for (kind, wakes) in [("pickup", true), ("putdown", false), ("stroke", true), ("lean", true), ("swipe", true)] {
            let rig = CoreRig()
            rig.gesture("facedown")
            rig.wait(60_000)
            XCTAssertEqual(woke(rig.gesture(kind)).count, wakes ? 1 : 0, kind)
            rig.wait(60_000)
            XCTAssertEqual(woke(rig.gesture("dizzy")).count, 1, "after \(kind), no longer face down")
        }
        let rig = CoreRig()
        rig.send(.sessionStart)  // awake
        rig.gesture("facedown")
        rig.wait(60_000)
        XCTAssertEqual(woke(rig.poke()).count, 1, "a poke on the screen")
    }

    /// The board's link coming up or dropping, or its hello, and the Mac no
    /// longer knows which way up it lies: face down is forgotten, and the
    /// board says it again if it still lies face down.
    func testANewLinkForgetsFaceDown() {
        for (what, link) in [("a drop", { (p: Pipeline, at: Int64) in p.link(up: false, at: at) }),
                             ("a connect", { p, at in p.link(up: true, at: at) }),
                             ("a hello", { p, at in p.hello(at: at) })] {
            let rig = CoreRig()
            rig.gesture("facedown")
            rig.wait(60_000)
            XCTAssertEqual(events(rig.note(Fx(link(rig.pipeline, rig.now)))), [], "\(what) has no line")
            XCTAssertEqual(woke(rig.gesture("dizzy")).count, 1, what)
            rig.gesture("facedown")
            XCTAssertEqual(woke(rig.gesture("dizzy")), [], "the board said it again after \(what)")
        }
    }

    /// Face down with no end heard is forgotten at the first event past
    /// half a day, and the app's log says so once.
    func testFaceDownIsForgottenAfterHalfADay() {
        XCTAssertEqual(TranscriptView.faceDownForgetMs, 12 * 3600 * 1000)
        let rig = CoreRig()
        var notes: [String] = []
        rig.view.note = { notes.append($0) }
        rig.gesture("facedown")
        rig.now += TranscriptView.faceDownForgetMs
        XCTAssertEqual(woke(rig.gesture("dizzy")), [], "12 h: still face down")
        rig.now += 1
        XCTAssertEqual(woke(rig.gesture("dizzy")).count, 1, "past 12 h")
        rig.now += 5000
        rig.gesture("dizzy")
        XCTAssertEqual(notes.count, 1, "once")
        XCTAssertTrue(notes.first?.hasPrefix("view: face down since 2026-10-1") == true, "\(notes)")
        XCTAssertTrue(notes.first?.hasSuffix(", over 12 h with no end heard: forgotten") == true, "\(notes)")
    }

    /// A quick swipe across the board is a stroke to the brain: the board's
    /// `swipe` has a line that says so, and wakes it as a stroke's does.
    func testASwipeWakesTheBrainAsAStrokeDoes() {
        let rig = CoreRig()
        XCTAssertEqual(woke(rig.note(Fx(rig.pipeline.gesture("stroke", at: rig.now)))), ["You stroked \(creature)."])
        rig.wait(60_000)
        XCTAssertEqual(woke(rig.note(Fx(rig.pipeline.gesture("swipe", at: rig.now)))), ["You swiped \(creature), a quick stroke."])
    }

    /// A poke is the rules' alone to react to: they
    /// record the device's wiggle as an action under it, and the brain
    /// hears of it. While something needs you, the device only squashes,
    /// and the tap opens the thread instead: no wiggle, and the brain
    /// isn't woken.
    func testAPokeWigglesByRuleAndReachesTheBrain() {
        let rig = CoreRig()
        let fx = rig.poke()
        XCTAssertEqual(woke(fx), ["You poked \(creature) while it slept."], "no session is open")
        XCTAssertEqual(rig.ruleActions, ["wiggle"])
        XCTAssertEqual(states(fx).map(\.energy), ["bright"],
                       "the rules add no reaction (the device has already wiggled): only the day's first showing up, bright")
        XCTAssertEqual(opened(fx), [])
        rig.wait(5000)
        rig.send(.turnStart)
        rig.send(.needsYou, tool: "Bash")
        let needed = rig.poke()
        XCTAssertEqual(woke(needed), [], "the tap opens the thread; it doesn't wake the brain")
        XCTAssertEqual(rig.ruleActions, ["wiggle", "needs_you start", "open_thread"], "no wiggle")
    }

    /// A tap while something needs you opens the thread
    /// the sign names, the one that has waited longest, in the app it runs
    /// in, as the last event said.
    func testATapWhileSomethingNeedsYouOpensTheOldestWaitingThread() {
        let rig = CoreRig()
        rig.send(.turnStart, session: "a", app: "com.mitchellh.ghostty")
        rig.send(.turnStart, session: "b", app: "com.anthropic.claudefordesktop", appSession: "local_b")
        rig.send(.needsYou, session: "b", tool: "Bash")
        rig.wait(1000)
        rig.send(.needsYou, session: "a", tool: "Edit")
        XCTAssertEqual(opened(rig.poke()), [ThreadRef(agent: "claude", session: "b", app: "com.anthropic.claudefordesktop",
                                                      appSession: "local_b")])
        rig.send(.activity, session: "b", tool: "Bash", done: true)
        XCTAssertEqual(opened(rig.poke()), [ThreadRef(agent: "claude", session: "a", app: "com.mitchellh.ghostty")],
                       "b was answered: a is next")
        rig.send(.activity, session: "a", tool: "Edit", done: true)
        let after = rig.poke()
        XCTAssertEqual(opened(after), [], "nothing waits: a poke")
        XCTAssertEqual(rig.ruleActions.suffix(3), ["open_thread", "needs_you end", "wiggle"])
    }

    /// An agent event is recorded without the name, app, app session,
    /// mode, process and terminal its session already has, which the core
    /// carries on, so the transcript doesn't repeat them on every line. The
    /// first event of a session the core doesn't hold (after a launch, its
    /// end, or a day's silence it forgets, even with no tick between, as
    /// when the Mac slept) carries them all, so a tap still opens the
    /// thread in its app, and so do a session's first event each day and
    /// every request, so a launch that reads back only the day since knows
    /// a waiting agent's process and where it opens.
    func testTheTranscriptLeavesOutWhatTheSessionAlreadyHas() {
        let rig = CoreRig(isRunning: { _ in true })
        let constants = ["name", "app", "app_session", "app_thread", "mode", "process", "terminal"]
        func recorded(_ kind: Hook, tool: String? = nil, done: Bool? = nil, mode: String = "plan") -> [String] {
            var event = rig.event(kind, tool: tool, done: done, mode: mode, app: "com.anthropic.claudefordesktop",
                                  appSession: "local_s1")
            event.data["name"] = "Fix the nav"
            event.data["app_thread"] = "chan_1/cmsg_1"
            event.data["process"] = .object(["pid": 4242, "started": 1])
            event.data["terminal"] = .object(["program": "ghostty", "tty": "/dev/ttys003"])
            rig.send(event)
            let data = rig.pipeline.transcript.events.last { $0.from == .claude }!.data
            return constants.filter { data[$0] != nil }
        }
        XCTAssertEqual(recorded(.turnStart), constants, "a session the core doesn't hold yet")
        XCTAssertEqual(recorded(.activity, tool: "Bash"), [], "nothing changed")
        XCTAssertEqual(recorded(.needsYou, tool: "Bash"), constants, "a request")
        XCTAssertEqual(rig.core.sessions["claude/s1"]?.terminal?.tty, "/dev/ttys003")
        XCTAssertEqual(rig.core.sessions["claude/s1"]?.process, AgentProcess(pid: 4242, started: 1))
        XCTAssertEqual(recorded(.activity, tool: "Bash", done: true, mode: "default"), ["mode"], "out of plan mode")
        XCTAssertEqual(recorded(.activity, tool: "Edit", mode: "acceptEdits"), [], "still not plan mode")
        XCTAssertEqual(rig.core.sessions["claude/s1"]?.name, "Fix the nav")
        rig.now += 10 * 3600 * 1000  // midnight
        XCTAssertEqual(recorded(.activity, tool: "Edit", done: true, mode: "default"), constants, "the day's first")
        XCTAssertEqual(recorded(.activity, tool: "Edit", mode: "default"), [])
        rig.now += SessionFold.forgetMs
        XCTAssertEqual(recorded(.activity, tool: "Bash"), constants, "the core forgets it before this event")
        XCTAssertEqual(recorded(.needsYou, tool: "Bash"), constants)
        XCTAssertEqual(opened(rig.poke()), [ThreadRef(agent: "claude", session: "s1", app: "com.anthropic.claudefordesktop",
                                                      appSession: "local_s1", appThread: "chan_1/cmsg_1",
                                                      terminal: TerminalTab(program: "ghostty", tty: "/dev/ttys003"))])
        XCTAssertEqual(recorded(.sessionEnd), [])
        XCTAssertEqual(recorded(.sessionStart), constants, "a new session")
    }

    /// While `listening` shows, a tap only dips the face, even while
    /// something needs you: nothing opens.
    func testATapWhileListeningOpensNothing() {
        let rig = CoreRig()
        rig.send(.turnStart)
        rig.send(.needsYou, tool: "Bash")
        rig.talk(true)
        XCTAssertEqual(opened(rig.poke()), [])
    }

    /// Holding BOOT turns the Mac's mic on, and letting
    /// go turns it off; it's never on longer than 30 s. Once it's off, the
    /// device holds `listening` for the reply, 8 s at most. While the mic
    /// is on no mumble plays, and while `listening` shows a poke doesn't
    /// wiggle. The app's button works the same, but a dropped link stops
    /// only the device's.
    func testPushToTalk() {
        let rig = CoreRig()
        XCTAssertEqual(Core.listenLimitMs, 30_000)
        XCTAssertEqual(Core.replyWaitMs, 8000)
        XCTAssertTrue(rig.talk(true).contains(.listen(true, by: .device)))
        XCTAssertEqual(rig.core.reactionBlock, "the mic is on")
        XCTAssertEqual(rig.talk(true), Fx(), "already on")
        rig.poke()
        XCTAssertEqual(rig.ruleActions, [], "no wiggle while listening")
        XCTAssertFalse(rig.wait(29_000).contains(where: { if case .listen = $0 { true } else { false } }))
        XCTAssertTrue(rig.wait(1000).contains(.listen(false, by: .device)), "off at 30 s")
        XCTAssertNil(rig.core.reactionBlock)
        XCTAssertTrue(rig.core.showsListening(at: rig.now), "held for the reply")
        XCTAssertEqual(rig.talk(false), Fx(), "the release after the limit does nothing")
        rig.wait(8000)
        XCTAssertFalse(rig.core.showsListening(at: rig.now), "8 s at most")
        rig.poke()
        XCTAssertEqual(rig.ruleActions, ["wiggle"])

        rig.talk(true)
        rig.wait(2000)
        XCTAssertTrue(rig.talk(false).contains(.listen(false, by: .device)))
        rig.passed(reacted: true)
        XCTAssertFalse(rig.core.showsListening(at: rig.now), "the reply went out")

        let app = rig.core.listen(true, at: rig.now)
        XCTAssertTrue(app.contains(.listen(true, by: .app)))
        XCTAssertEqual(moments(app).map(\.name), ["listening"], "the device is told to show it")
        XCTAssertEqual(BoopDevice.play(Moment(anim: BoopDevice.listening)), .now, "at once")
        XCTAssertEqual(BoopDevice.play(Moment(anim: BoopDevice.stopListening)), .ifFree)
        XCTAssertFalse(rig.core.linkDown(at: rig.now).contains(.listen(false, by: .app)), "the app's button carries on")
        XCTAssertTrue(rig.core.listen(false, at: rig.now).contains(.listen(false, by: .app)))
        rig.talk(true)
        XCTAssertTrue(rig.core.linkDown(at: rig.now).contains(.listen(false, by: .device)), "its release can't arrive")
    }

    /// Every step of push-to-talk is the core's, and each is recorded by
    /// rule for whose button it was: the mic on (`listen_start`), off with
    /// the reply still to come and why (`listen_wait`), and `listening` over
    /// and why (`listen_end`). They make no line, so the brain hears none
    /// of them. `stop_listening` goes out where no reply is coming; a
    /// reaction is the reply, which the device ends `listening` for itself.
    func testPushToTalkIsRecorded() throws {
        let rig = CoreRig()
        func listens() -> [String] {
            rig.pipeline.transcript.events.filter { $0.type == .listen }.map {
                [$0.kind, $0.specificType, $0["why"]?.string].compactMap { $0 }.joined(separator: " ")
            }
        }
        func run(_ fx: [CoreEffect]) -> Fx { rig.note(Fx(rig.pipeline.effects(fx, at: rig.now))) }
        func stops(_ fx: Fx) -> Bool { moments(fx).map(\.name) == [BoopDevice.stopListening] }

        XCTAssertEqual(rig.talk(true).views, [], "no line")
        XCTAssertTrue(rig.pipeline.transcript.events.filter { $0.type == .listen }.allSatisfy { $0["by"] == "rule" })
        rig.talk(false)
        let said = rig.said("are the tests passing?")
        let seq = try XCTUnwrap(said.views.first?.seq)
        XCTAssertFalse(stops(run(rig.core.heard(replyTo: seq, at: rig.now))), "the reply may come")
        XCTAssertFalse(stops(rig.passed(about: seq - 1, reacted: false)), "a pass on something older")
        XCTAssertTrue(stops(rig.passed(about: seq, reacted: false)), "no reply")
        XCTAssertEqual(listens(), ["listen_start device", "listen_wait device released", "listen_end device no reply"])

        run(rig.core.listen(true, by: .app, at: rig.now))
        rig.wait(Core.listenLimitMs)
        XCTAssertFalse(stops(rig.passed(reacted: true)), "a reaction is the reply")
        XCTAssertEqual(listens().suffix(3), ["listen_start app", "listen_wait app limit", "listen_end app replied"])

        rig.talk(true)
        XCTAssertTrue(stops(run(rig.core.micFailed("no mic", at: rig.now))))
        XCTAssertEqual(rig.core.pushToTalk.trouble, "no mic")
        XCTAssertEqual(rig.pipeline.transcript.events.last { $0.type == .listen }?["trouble"], "no mic")
        rig.talk(true)
        XCTAssertNil(rig.core.pushToTalk.trouble, "until the next try")
        run(rig.core.linkDown(at: rig.now))
        rig.wait(Core.replyWaitMs)
        XCTAssertFalse(rig.core.showsListening(at: rig.now))
        XCTAssertEqual(listens().suffix(5), ["listen_start device", "listen_end device mic failed", "listen_start device",
                                             "listen_wait device link down", "listen_end device timed out"])
        XCTAssertTrue(stops(run(rig.core.heardNothing(at: rig.now))), "stop_listening ends nothing else")
        XCTAssertEqual(listens().count, 11, "nothing more to record")
        XCTAssertTrue(stops(run(rig.core.heard(replyTo: nil, at: rig.now))), "nothing to wake: no reply")
        XCTAssertEqual(listens().count, 11)
    }

    /// Every poke wakes the brain, with no limit; the
    /// line counts the ones in a row, each within 3 s of the last.
    func testPokesInARow() {
        let rig = CoreRig()
        rig.send(.sessionStart)  // awake: with no session, a run's first poke finds Boop asleep
        var lines: [String] = []
        for _ in 0..<4 {
            lines += woke(rig.poke())
            rig.wait(900)
        }
        XCTAssertEqual(lines, ["You poked \(creature).", "You poked \(creature), the 2nd in a row.", "You poked \(creature), the 3rd in a row.",
                               "You poked \(creature), the 4th in a row."])
        rig.wait(2100)
        XCTAssertEqual(woke(rig.poke()), ["You poked \(creature)."], "3 s after the last: a new run")
        var fx = Fx()
        for _ in 0..<20 { fx += rig.poke() }
        XCTAssertEqual(woke(fx).count, 20, "no limit")
    }

    /// Timers run on the steady time the core is
    /// given, and days and times of day on the wall clock the app reports.
    /// Setting the Mac's clock back an hour doesn't stretch the working
    /// check-in's wait; moving it past midnight starts a new day.
    func testTimersFollowTheSteadyClockAndDaysTheWallClock() {
        let rig = CoreRig(seed: 7, rules: .often)
        rig.send(.turnStart)
        rig.wait(1000)
        rig.core.setWallClock(rig.now - 3_600_000, at: rig.now)  // the Mac's clock set back an hour
        XCTAssertFalse(workCheckIns(rig.wait(120_000)).isEmpty, "the working check-in, on time")
        rig.core.setWallClock(rig.now + CoreRig.day, at: rig.now)
        XCTAssertEqual(rig.core.config.time.day(rig.core.wall(rig.now)), "2026-10-15")
    }

    /// The runtime's steady clock starts at the wall clock's time and never
    /// goes back.
    func testTheSteadyClockStartsAtTheWallClockAndNeverStepsBack() {
        let wall = Int64(Date().timeIntervalSince1970 * 1000)
        let clock = Runtime.steadyClock()
        var last = clock()
        XCTAssertLessThan(abs(last - wall), 100)
        for _ in 0..<1000 {
            let now = clock()
            XCTAssertGreaterThanOrEqual(now, last)
            last = now
        }
    }

    /// Nothing about a new day reaches the brain (the reflection was
    /// removed on 2026-09-26).
    func testANewDayReachesNoBrain() {
        let rig = CoreRig()
        rig.send(.sessionStart)
        rig.wait(24 * 3600 * 1000, every: 60_000)
        let fx = rig.send(.turnStart)
        XCTAssertEqual(events(fx).map(\.name), ["turn start"])
    }
}

// MARK: - Personalities

final class CorePersonalityTests: XCTestCase {
    /// The gaps between working check-ins over two working hours.
    func beatGaps(_ rig: CoreRig) -> [Int64] {
        rig.send(.turnStart)
        var times: [Int64] = []
        for _ in 0..<7200 {
            if !workCheckIns(rig.wait(1000)).isEmpty { times.append(rig.now) }
            rig.send(.activity)  // keep it working
        }
        return zip(times, times.dropFirst()).map { $1 - $0 }
    }

    /// The working check-in keeps the
    /// personality's pace, or never comes.
    func testTheWorkingCheckInKeepsThePersonalitysPace() {
        let fast = beatGaps(CoreRig(seed: 7, rules: Personality.Rules(workCheckInMs: 30_000...60_000)))
        XCTAssertGreaterThan(fast.count, 100)
        for gap in fast { XCTAssertTrue((30_000...61_000).contains(gap), "\(gap)") }
        let usual = beatGaps(CoreRig(seed: 7))
        XCTAssertGreaterThan(usual.count, 25)
        for gap in usual { XCTAssertTrue((90_000...181_000).contains(gap), "\(gap)") }
        XCTAssertEqual(beatGaps(CoreRig(seed: 7, rules: Personality.Rules(workCheckInMs: nil))), [])
    }

    /// The working check-in waits from Boop's last
    /// reaction, not from the last event that woke the brain. Quick turns
    /// on another thread every 30 s don't hold off a long turn's check-ins
    /// (45–90 s here); a reaction every 30 s does.
    func testTheWorkingCheckInWaitsFromBoopsLastReaction() {
        func beats(reacting: Bool) -> Int {
            let rig = CoreRig(seed: 7, rules: .often)
            rig.send(.turnStart, session: "long")
            var n = 0
            for _ in 0..<20 {
                n += workCheckIns(rig.wait(15_000)).count
                rig.send(.turnStart, session: "quick")
                n += workCheckIns(rig.wait(15_000)).count
                rig.send(.turnEnd, session: "quick")
                if reacting { rig.react() }
            }
            return n
        }
        XCTAssertGreaterThanOrEqual(beats(reacting: false), 6, "10 minutes of other threads' events")
        XCTAssertEqual(beats(reacting: true), 0, "a reaction every 30 s")
    }

    /// A personality file's front matter, and its
    /// defaults for anything missing or unreadable.
    func testFrontMatter() {
        let chatter = Personality.Rules(frontMatter: "working_heartbeat: 30-60\ntool_uses: all")
        XCTAssertEqual(chatter, Personality.Rules(workCheckInMs: 30_000...60_000), "tool_uses is no longer read")
        XCTAssertEqual(Personality.Rules(frontMatter: "working_heartbeat: none").workCheckInMs, nil)
        XCTAssertEqual(Personality.Rules(frontMatter: "working_heartbeat: 60-30\ntool_uses: loud"), Personality.Rules())
        XCTAssertEqual(Personality.Rules(frontMatter: "chatter: 30-60"), Personality.Rules(),
                       "an older file's chatter is ignored: no rule mumbles")
    }
}

// MARK: - The working check-in, screen and inputs

final class CoreRulesTests: XCTestCase {
    /// Onboarding's greeting is a rule's reaction: it plays, and the
    /// transcript records it as a `did` by the rules for no event, which
    /// wakes no brain; and as the rules' others, it never plays while
    /// something needs you.
    func testOnboardingsGreetingIsARulesReactionInTheTranscript() {
        let rig = CoreRig()
        let wake = Moment(anim: "wake_up")
        let step = rig.pipeline.effects(rig.core.greet(wake, at: rig.now), at: rig.now)
        XCTAssertEqual(moments(step.effects), [wake])
        let did = step.recorded.filter { $0.kind == Event.did }
        XCTAssertEqual(did.map(\.action), ["wake_up"])
        XCTAssertEqual(did.map { [$0["by"], $0["for"], $0["ok"]] }, [[.string("rule"), .null, .bool(true)]])
        XCTAssertTrue(rig.pipeline.harness.log.events.contains { $0.seq == did.first?.seq }, "in the transcript")
        XCTAssertEqual(step.waking, [], "no brain wakes")
        rig.send(.turnStart)
        rig.send(.needsYou, tool: "Bash")
        XCTAssertEqual(rig.core.greet(Moment(anim: "task_complete", outcome: .success), at: rig.now), [])
    }

    /// Asleep with no sessions, whatever the time; a session's start
    /// wakes it, even late at night.
    func testAsleepOnlyWithNoSessionsEvenLateAtNight() {
        let rig = CoreRig(start: CoreRig.start + 9 * 3600 * 1000)  // 23:00
        XCTAssertEqual(rig.state.doing, "asleep")
        rig.send(.sessionStart)
        XCTAssertEqual(rig.state.doing, "idle")
        rig.send(.turnStart)
        XCTAssertEqual(rig.state.doing, "working")
    }

    /// Falling asleep and waking say why on the board, a caption with nothing
    /// played, with no line for the brain: a `react` of only a reason.
    func testSleepingAndWakingSayWhy() {
        func notes(_ fx: Fx) -> [String] { moments(fx).filter { $0.anim == nil }.compactMap(\.reason) }
        func dids(_ fx: Fx) -> Int {
            fx.effects.filter { if case .record(let e) = $0 { e.type == nil } else { false } }.count
        }
        let day = CoreRig()
        let started = day.send(.turnStart)
        XCTAssertEqual(moments(started).compactMap(\.reason), ["claude woke Boop"])
        day.send(.turnEnd)
        let dozed = day.wait(Core.dozeOffMs, every: 60_000)
        XCTAssertEqual(day.state.doing, "asleep")
        XCTAssertEqual(notes(dozed), ["quiet for 1 h"])
        XCTAssertEqual(dids(dozed), 0, "the brain hears nothing new")
        XCTAssertEqual(day.core.doingReason(at: day.now)?.cause, "Nothing's happened for an hour, so Boop dozed off.")
        XCTAssertEqual(notes(day.send(.turnStart)), ["claude woke Boop"])

        let night = CoreRig(start: CoreRig.start + 9 * 3600 * 1000)
        night.send(.turnStart)
        night.send(.turnEnd)
        XCTAssertEqual(notes(night.wait(Core.dozeOffNightMs, every: 60_000)), ["quiet for 10 min"])

        let closed = CoreRig()
        closed.send(.sessionStart)
        XCTAssertEqual(notes(closed.send(.sessionEnd)), ["no agents open"])
        XCTAssertEqual(closed.core.doingReason(at: closed.now)?.fact, "no agents open")
    }

    /// With sessions left open and resting, nothing waiting on you, Boop
    /// dozes off: at night after 10 minutes (`Core.dozeOffNightMs`), by day after an hour (`Core.dozeOffMs`). Work wakes it.
    func testItDozesOffWithSessionsLeftOpen() {
        let night = CoreRig(start: CoreRig.start + 9 * 3600 * 1000)  // 23:00
        night.send(.turnStart)
        night.send(.turnEnd)
        night.wait(Core.dozeOffNightMs - 1000, every: 60_000)
        XCTAssertEqual(night.state.doing, "idle")
        night.wait(1000)
        XCTAssertEqual(night.state.doing, "asleep")
        XCTAssertTrue(night.state.when.contains("tier2"))
        night.send(.turnStart)
        XCTAssertEqual(night.state.doing, "working", "work wakes it")

        let day = CoreRig()  // 14:00
        day.send(.turnStart)
        day.send(.turnEnd)
        day.wait(Core.dozeOffMs - 60_000, every: 60_000)
        XCTAssertEqual(day.state.doing, "idle")
        day.wait(60_000)
        XCTAssertEqual(day.state.doing, "asleep")

        // Not while an agent waits on you, its process running.
        let waiting = CoreRig(start: CoreRig.start + 9 * 3600 * 1000, isRunning: { _ in true })
        waiting.send(.turnStart)
        waiting.send(.turnEnd)
        var ask = waiting.event(.needsYou, session: "s2", tool: "Bash")
        ask.data["process"] = .object(["pid": 4242, "started": 1])
        waiting.send(ask)
        waiting.wait(Core.dozeOffNightMs * 2, every: 60_000)
        XCTAssertNotNil(waiting.state.attn)
        XCTAssertNotEqual(waiting.state.doing, "asleep")
    }

    /// Dozed off with sessions open, Boop wakes when you show up: you come
    /// back, unlock, touch it or talk to it. Left alone it dozes off again
    /// after the same quiet (lane 4's L4-6: it answered you asleep).
    func testYouShowingUpWakesItWithSessionsOpen() {
        for how in ["back", "unlock", "poke"] {
            let rig = CoreRig(start: CoreRig.start + 9 * 3600 * 1000)  // 23:00
            rig.send(.turnStart)
            rig.send(.turnEnd)
            rig.wait(Core.dozeOffNightMs, every: 60_000)
            XCTAssertEqual(rig.state.doing, "asleep", how)
            switch how {
            case "back":
                rig.pipeline.presence(PresenceDetector.awayEvent(why: "idle", since: rig.now - 60_000, at: rig.now - 1))
                rig.pipeline.presence(PresenceDetector.backEvent(why: "input", at: rig.now))
            case "unlock":
                rig.pipeline.lock(PresenceDetector.lockEvent(at: rig.now - 1))
                rig.pipeline.lock(PresenceDetector.unlockEvent(since: rig.now - 1, at: rig.now))
            default:
                rig.poke()
            }
            XCTAssertEqual(rig.state.doing, "idle", "\(how) wakes it")
            rig.wait(Core.dozeOffNightMs - 60_000, every: 60_000)
            XCTAssertEqual(rig.state.doing, "idle", how)
            rig.wait(60_000)
            XCTAssertEqual(rig.state.doing, "asleep", "\(how): left alone, it dozes off again")
        }
    }

    /// Music keeps Boop awake: with it on, being still its doze time
    /// doesn't send it to sleep, agents open and resting or none, and a nap
    /// ends as it starts. Away or locked, it still sleeps. The fact only
    /// moves Doing: no event, no line, no Moment (`Core.along`).
    func testMusicKeepsItAwake() {
        var music = Along.Now()
        music.music = true
        let night = CoreRig(start: CoreRig.start + 9 * 3600 * 1000)  // 23:00
        night.send(.turnStart)
        night.send(.turnEnd)
        night.core.along = music
        let fx = night.wait(Core.dozeOffNightMs * 3, every: 60_000)
        XCTAssertEqual(night.state.doing, "idle", "sessions resting, music on")
        XCTAssertTrue(fx.views.isEmpty && !fx.effects.contains { if case .record = $0 { true } else { false } }, "nothing in the transcript")
        night.core.along = Along.Now()
        night.wait(60_000)
        XCTAssertEqual(night.state.doing, "asleep", "music off: it dozes")
        night.core.nap(at: night.now)
        night.core.along = music
        XCTAssertEqual(night.state.doing, "idle", "music ends the nap")

        let alone = CoreRig(start: CoreRig.start + 9 * 3600 * 1000)
        alone.core.lastInputAt = alone.now
        alone.core.along = music
        alone.wait(Core.dozeOffNightMs * 2, every: 60_000)
        XCTAssertEqual(alone.state.doing, "idle", "no agent open, still at the Mac, music on")
        alone.core.lock(true, at: alone.now)
        XCTAssertEqual(alone.state.doing, "asleep", "locked, it sleeps")
        alone.core.lock(false, at: alone.now)
        alone.core.awayFromMac = true
        XCTAssertEqual(alone.state.doing, "asleep", "away, it sleeps")
        // Back after a day: awake, before the Mac's own idle time says so.
        alone.wait(24 * 3600 * 1000, every: 3600 * 1000)
        alone.core.along.music = false
        alone.core.presence(away: false, at: alone.now)
        XCTAssertEqual(alone.state.doing, "idle", "you're back: it's awake")
    }

    func testNoSessionsIsAsleep() {
        XCTAssertEqual(CoreRig().state.doing, "asleep")
    }

    /// Every 1.5–3 minutes of quiet
    /// work, day or night, the brain hears how long the thread working
    /// longest has worked, and on what.
    func testTheWorkingCheckInEveryOneAndAHalfToThreeMinutesOfQuietWork() {
        for start in [CoreRig.start, CoreRig.start + 9 * 3600 * 1000 + 1_800_000] {  // 14:00 and 23:30
            let rig = CoreRig(start: start, seed: 7)
            rig.send(.turnStart)
            rig.send(.activity, tool: "Bash", topic: "tests")
            var times: [Int64] = []
            var said: [String] = []
            for _ in 0..<3600 {
                let fx = rig.wait(1000)
                rig.send(.activity)  // keep it working
                for m in workCheckIns(fx) {
                    times.append(rig.now)
                    said.append(m)
                }
            }
            XCTAssertGreaterThan(times.count, 12)
            for (a, b) in zip(times, times.dropFirst()) {
                XCTAssertGreaterThanOrEqual(b - a, 90_000)
                XCTAssertLessThanOrEqual(b - a, 181_000)
            }
            XCTAssertTrue(said.allSatisfy { $0.hasPrefix(#"claude is still working on "landing", a "#) && $0.hasSuffix(" turn, running tests.") })
        }
    }

    /// The wait counts from Boop's last reaction. An
    /// event that wakes the brain doesn't start it again, so a failure Boop
    /// didn't react to leaves the check-in due on time; one it reacted to
    /// starts the wait again.
    func testAReactionRestartsTheWorkingCheckInAndAnEventAloneDoesnt() {
        let rig = CoreRig(seed: 7, rules: Personality.Rules(workCheckInMs: 60_000...60_000))
        rig.send(.turnStart)
        rig.wait(1000)  // the wait starts: due in 60 s
        rig.wait(50_000)
        XCTAssertEqual(woke(rig.send(.activity, tool: "Bash", topic: "tests", failed: true)).count, 1, "a failure wakes it")
        XCTAssertEqual(workCheckIns(rig.wait(20_000)).count, 1, "60 s after work started, with no reaction")
        rig.wait(50_000)
        rig.send(.activity, tool: "Bash", topic: "tests", failed: true)
        rig.react()
        XCTAssertEqual(workCheckIns(rig.wait(20_000)), [], "not 60 s after the last check-in: Boop reacted")
        XCTAssertEqual(workCheckIns(rig.wait(60_000)).count, 1, "60 s after the reaction")
    }

    func testNoWorkingCheckInWhenIdle() {
        let rig = CoreRig()
        rig.send(.sessionStart)
        XCTAssertEqual(workCheckIns(rig.wait(600_000)), [])
    }

    /// The `state` message carries the busy and idle counts,
    /// the oldest session that needs you, watched, and every agent's pip,
    /// what needs you first; the list is the popover's.
    func testSnapshotShapeAndSessionList() {
        let rig = CoreRig()
        rig.send(.sessionStart, .claude, session: "a", project: "notes")
        rig.send(.turnStart, .codex, session: "b", project: "buddygotchi")
        rig.send(.turnStart, .claude, session: "c", project: "jetpack")
        rig.send(.needsYou, .claude, session: "d", project: "landing", tool: "Bash")
        let s = rig.state
        XCTAssertEqual(rig.sessions, [["claude", "landing", "waiting"], ["codex", "buddygotchi", "working"],
                                      ["claude", "jetpack", "working"], ["claude", "notes", "idle"]])
        XCTAssertEqual([s.working, s.waiting], [2, 1])
        let when = s.when.map { "\"\($0)\"" }.joined(separator: ",")
        XCTAssertEqual(s.jsonLine, #"{"t":"state","base":"working","mood":"calm","attn":{"agent":"claude","project":"landing","more":0,"id":1,"kind":"approve"},"busy":2,"idle":1,"vol":6,"when":["# + when + #"],"pips":"i0w1w2n3","watch":3,"who":"landing","pipn":["notes","buddygotchi","jetpack",""],"pipi":[1,2,3,4]}"#)
        XCTAssertNotNil(try? JSONSerialization.jsonObject(with: Data(s.jsonLine.utf8)))
    }

    /// The `state` message carries the idle count, so a second idle
    /// session goes out as a new snapshot, and so does its end; with
    /// nothing changed, nothing goes out.
    func testAnIdleSessionShowsInTheState() {
        let rig = CoreRig()
        XCTAssertEqual(states(rig.send(.sessionStart, session: "a", project: "notes")).map(\.idle), [1])
        XCTAssertEqual(states(rig.send(.sessionStart, session: "b", project: "jetpack")).map(\.idle), [2])
        XCTAssertEqual(states(rig.send(.sessionEnd, session: "b", project: "jetpack")).map(\.idle), [1])
        XCTAssertEqual(rig.wait(5000).effects, [], "nothing changed")
        XCTAssertEqual(rig.state.waiting, 0)
    }

    /// Every `state` carries Boop's mood, calm (the
    /// resting mood) until the mood output says otherwise, and a new mood
    /// goes out at once.
    func testANewMoodGoesOutInTheNextState() {
        let rig = CoreRig()
        XCTAssertEqual(rig.state.mood, "calm")
        let fx = rig.setMood("determined")
        guard case .state(let s)? = fx.first, fx.count == 1 else {
            XCTFail("\(fx)")
            return
        }
        XCTAssertEqual(s.mood, "determined")
        XCTAssertEqual(rig.state.mood, "determined", "and every state after it")
    }

    func testNamesAreClippedToTheDevicesFields() {
        let rig = CoreRig()
        rig.send(.needsYou, session: "s", project: "a-really-long-project-name-number-1-for-the-sign-too", tool: "Bash")
        // A cut project name ends in "…", within the sign's 47 bytes.
        XCTAssertEqual(rig.state.attn?.project, "a-really-long-project-name-number-1-for-the-…")
        XCTAssertEqual(rig.state.attn?.project.utf8.count, 47)
        XCTAssertEqual(rig.sessions.first?[1], "a-really-long-project-name-number-1-for-the-sign-too", "the popover shows it whole")
        XCTAssertLessThanOrEqual(rig.state.jsonLine.utf8.count, 512, "a line is at most 512 bytes (linkkit/SPEC.md §2)")
        XCTAssertEqual(BoardState.clip("ünïcödé-ünïcödé-ünïcödé"), "ünïcödé-ünïcödé")
        XCTAssertEqual(BoardState.clip("ünïcödé-ünïcödé-ünïcödé", marked: true), "ünïcödé-ünïcö…")
        XCTAssertEqual(BoardState.clip("a-23-byte-project-name!", marked: true), "a-23-byte-project-name!", "one that fits isn't marked")
        // What goes to the board is what its fonts draw: curly quotes, dashes
        // plain, a last ellipsis as one glyph, emoji (with their joiners) left out, never "?".
        XCTAssertEqual(BoardState.clip("Don\u{2019}t break it \u{2014} again\u{2026}", marked: true, max: 47),
                       "Don't break it - again…")
        XCTAssertEqual(BoardState.clip("\u{2728} Fix nav \u{1F469}\u{200D}\u{1F4BB} now \u{2714}\u{FE0F}", marked: true), "Fix nav now")
        XCTAssertEqual(BoardState.clip("v2 #3 * 10", marked: true), "v2 #3 * 10", "digits and marks below U+2000 stay")
        // Finder names folders decomposed (e and U+0301), which the device
        // draws as "e?": the Mac sends names precomposed, before measuring
        // them. Swift's == can't tell the two apart.
        let finder = CoreRig()
        finder.send(.needsYou, project: "cafe\u{301}", tool: "Bash")
        XCTAssertEqual(finder.state.attn.map { Array($0.project.utf8) }, [0x63, 0x61, 0x66, 0xC3, 0xA9])
        XCTAssertEqual(finder.sessions.first?[1], "cafe\u{301}", "the popover shows it as it came")
        let resume = "re\u{301}sume\u{301}-re\u{301}sume\u{301}-re\u{301}sume\u{301}"
        XCTAssertEqual(Array(BoardState.clip(resume, marked: true).utf8), Array("r\u{E9}sum\u{E9}-r\u{E9}sum\u{E9}-r…".utf8), "22 bytes")
    }

    /// A cut name is cut where the board cuts its own text (render::cutAt,
    /// pinned with these examples in the firmware's test_face): at the end
    /// of its last word within the room, after the last "·", when that
    /// keeps at least half the room, else mid-word; never ending on a space
    /// or a "·"; and "…", within the bytes.
    func testACutNameEndsAtAWordAsTheBoardsTextDoes() {
        // Cut to the room of `most` characters: their bytes, then "…".
        func cut(_ text: String, _ most: Int) -> String {
            BoardState.clip(text, marked: true, max: String(text.prefix(most)).utf8.count + 3)
        }
        XCTAssertEqual(cut("still broken after all", 16), "still broken…")
        XCTAssertEqual(cut("what does the turn do", 14), "what does the…", "no space before the …")
        XCTAssertEqual(cut("a supercalifragilistic", 16), "a supercalifragi…", "\"a\" is under half: mid-word")
        XCTAssertEqual(cut("claude · a-very-long-project", 16), "claude · a-very-…", "not \"claude…\"")
        XCTAssertEqual(cut("claude · Make the device answer", 17), "claude · Make the…")
        XCTAssertEqual(cut("hello · world", 7), "hello…", "not \"hello ·…\"")
        XCTAssertEqual(cut("anything", 0), "…")
        // As the Mac sends a thread's name: at a word, within the sign's 47 bytes.
        let thread = BoardState.clip("Make the device answer when something needs you right away", marked: true,
                                        max: BoardState.maxSignBytes)
        XCTAssertEqual(thread, "Make the device answer when something needs…")
        XCTAssertLessThanOrEqual(thread.utf8.count, BoardState.maxSignBytes)
    }

    func testSnapshotsGoOutOnlyWhenSomethingChanged() {
        let rig = CoreRig()
        rig.send(.sessionStart)
        XCTAssertEqual(states(rig.wait(5000)), [])
        XCTAssertEqual(states(rig.send(.activity)).count, 1)
        XCTAssertEqual(states(rig.send(.activity)).count, 0)
    }

    func testStaleWorkGoesIdleAndOldSessionsAreForgotten() {
        let rig = CoreRig()
        rig.send(.turnStart)
        rig.wait(3_600_000)
        XCTAssertEqual(rig.sessions, [["claude", "landing", "idle"]])
        XCTAssertEqual(rig.state.doing, "asleep", "dozed off, an hour since its last word")
        rig.wait(24 * 3_600_000, every: 60_000)
        XCTAssertEqual(rig.sessions, [])
    }

    func testSessionEndRemovesIt() {
        let rig = CoreRig()
        rig.send(.sessionStart)
        rig.send(.sessionEnd)
        XCTAssertEqual(rig.sessions, [])
        XCTAssertEqual(rig.state.doing, "asleep")
    }

    /// A session that ended stays ended until it starts
    /// again (`session_start`, or a prompt). A hook of its that lands after
    /// its `SessionEnd` landed late: a permission `Notification` when you
    /// quit at the prompt, a background subagent's result or end, the
    /// command Codex's `Interrupt` aborted, a `Stop`. Before, each brought
    /// the session back: amber for 10 minutes that silenced every other
    /// session, working for an hour, or idle (awake at full backlight) for
    /// a day, and a late `Stop` cheered.
    func testALateHookAfterSessionEndDoesntBringItBack() {
        let rig = CoreRig(rules: .often)
        rig.send(.turnStart)
        rig.send(.activity, tool: "Bash", id: "b")
        rig.send(.needsYou, tool: "Bash")
        rig.send(.sessionEnd)
        XCTAssertEqual(rig.state.doing, "asleep")
        rig.now += 50
        XCTAssertEqual(rig.send(.needsYou).effects, [], "the late Notification")
        XCTAssertNil(rig.state.attn)

        rig.send(.turnStart, session: "bg")
        rig.send(.activity, session: "bg", tool: "Agent", id: "a")
        rig.send(.activity, session: "bg", subagent: "x", tool: "Bash", id: "x1")
        rig.send(.sessionEnd, session: "bg")
        var fx = rig.send(.activity, session: "bg", subagent: "x", tool: "Bash", failed: false, id: "x1")
        fx += rig.send(.subagentEnd, session: "bg", subagent: "x")
        fx += rig.send(.turnEnd, session: "bg")
        fx += rig.send(.turnStopped, session: "bg", notice: true)
        fx += rig.send(.activity, session: "bg", tool: "Read")
        XCTAssertEqual(events(fx), [])
        XCTAssertEqual(rig.state.doing, "asleep")

        rig.send(.turnStart, .codex, session: "c")
        rig.send(.activity, .codex, session: "c", tool: "shell", id: "c1")
        rig.send(.turnStopped, .codex, session: "c")  // Interrupt
        rig.send(.sessionEnd, .codex, session: "c")
        rig.send(.activity, .codex, session: "c", tool: "shell", id: "c1", done: true)
        XCTAssertEqual(rig.state.doing, "asleep")
        XCTAssertEqual(workCheckIns(rig.wait(30 * 60_000)), [], "no working check-in")
        XCTAssertEqual(rig.sessions, [])

        // Another session is untouched: its finish wakes the brain.
        rig.send(.turnStart, session: "j", project: "jetpack")
        rig.send(.needsYou, session: "s1")
        XCTAssertNil(rig.state.attn)
        XCTAssertEqual(finished(rig.send(.turnEnd, session: "j", project: "jetpack")), ["done"])

        // Starting again brings it back: resumed, or a new prompt.
        rig.send(.sessionStart)
        XCTAssertEqual(rig.sessions, [["claude", "jetpack", "idle"], ["claude", "landing", "idle"]])
        XCTAssertEqual(lined(rig.send(.turnStart, session: "bg")), [#"claude started turn 1 on "landing"."#])
        XCTAssertEqual(rig.state.doing, "working")

        // The mark lasts as long as a silent session is kept: a day.
        rig.wait(25 * 3_600_000, every: 60_000)
        rig.send(.activity, .codex, session: "c", tool: "shell")
        XCTAssertEqual(rig.state.doing, "working", "a day on, it's a session Boop hasn't seen")
    }
}

// MARK: - The record and the screen agree

final class CoreFuzzTests: XCTestCase {
    /// Random hook traffic from three sessions, Claude with subagents and
    /// Codex, with ticks and clock jumps between, checked after every call
    /// against what the screen and HISTORY must agree on:
    /// - a `needs_you` event is for a session the core shows waiting
    ///   (one answered before it showed isn't recorded);
    /// - no event that wakes the brain while something needs you;
    /// - the state sent is the snapshot, and one request's number never
    ///   changes its agent or project;
    /// - a subagent's end, or a turn-level hook from inside a subagent,
    ///   answers only that subagent's request, isn't activity, and makes
    ///   the session work again only while its turn goes on;
    ///   a subagent's start changes none of that;
    /// - `act` only in the working look, the variant one of the visual's,
    ///   and the rules' reactions never while something needs you or with
    ///   an `id`, the error one at most every 30 s.
    func testRandomTrafficKeepsTheRecordAndTheScreenInStep() {
        var rng = SplitMix64(seed: 20260928)
        let rig = CoreRig()
        let sessions: [(Agent, String, String)] = [(.claude, "a", "landing"), (.claude, "b", "landing"),
                                                   (.codex, "c", "jetpack")]
        let tools = ["Bash", "Read", "Agent", "mcp__x__ask"]
        var lastAttn: BoardState.Attention?
        var calls = 0, shown = 0, finishes = 0, acts = 0, shots = 0
        var trail: [String] = []  // the last calls, for a failure's message
        for step in 0..<20_000 {
            var fx = Fx()
            let sentBefore = rig.sent.count
            let before = rig.core.sessions
            let roll = rng.int(in: 0...99)
            if roll < 10 {
                rig.now += Int64(rng.int(in: 1...(roll < 2 ? 700_000 : 3000)))
                fx = rig.note(Fx(rig.pipeline.tick(at: rig.now)))
            } else {
                rig.now += Int64(rng.int(in: 0...400))
                let (agent, session, project) = sessions[rng.int(in: 0...2)]
                let claude = agent == .claude
                let subagent = claude && rng.chance(40) ? ["a1", "a2"][rng.int(in: 0...1)] : nil
                let tool = tools[rng.int(in: 0...(claude ? 3 : 0))]
                let id = "t\(rng.int(in: 0...5))"
                switch rng.int(in: 0...14) {
                case 0: fx = rig.send(.turnStart, agent, session: session, project: project,
                                      mode: claude ? ["plan", "default", nil][rng.int(in: 0...2)] : nil)
                case 1, 2: fx = rig.send(.activity, agent, session: session, subagent: subagent, project: project, tool: tool, id: id)
                case 3, 4: fx = rig.send(.activity, agent, session: session, subagent: subagent, project: project, tool: tool,
                                         failed: claude ? rng.chance(20) : nil, id: id, done: true)
                case 5, 6: fx = rig.send(.needsYou, agent, session: session, subagent: subagent, project: project, tool: tool)
                case 7: fx = rig.send(.needsYou, agent, session: session, subagent: subagent, project: project,
                                      notice: claude ? rng.chance(70) : false,
                                      kind: rng.chance(50) ? "permission_prompt" : "elicitation_dialog")
                case 8: fx = rig.send(.turnEnd, agent, session: session, project: project)
                case 9: fx = rig.send(.turnStopped, agent, session: session, subagent: subagent, project: project,
                                      tool: rng.chance(50) ? tool : nil, notice: claude && rng.chance(50))
                case 10: fx = claude ? rig.send(.subagentEnd, agent, session: session, subagent: subagent ?? "a1", project: project) : Fx()
                case 11: fx = rig.send(.turnFailed, agent, session: session, subagent: subagent, project: project)
                case 12: fx = rig.send(.activity, agent, session: session, subagent: subagent, project: project)
                case 13: fx = rig.send(.sessionStart, agent, session: session, subagent: subagent, project: project,
                                       source: ["startup", "resume", "clear", "compact"][rng.int(in: 0...3)])
                default: fx = claude ? rig.send(.subagentStart, agent, session: session, subagent: subagent ?? "a2", project: project) : Fx()
                }
            }
            calls += 1
            trail = Array((trail + ["\(step): " + (roll < 10 ? "tick" : lastSent(rig))]).suffix(12))
            let why = trail.joined(separator: "\n")
            let now = rig.core.snapshot(at: rig.now)
            let showing = rig.core.needsYouShowing
            if rig.sent.count > sentBefore, let e = rig.sent.last, AgentEvent(e).map(SessionFold.step) == .subagentStart, let agent = e.agent,
               let session = e.session, let b = before[SessionFold.key(agent, session)] {
                let a = rig.core.sessions[SessionFold.key(agent, session)]
                XCTAssertEqual(a?.lastEventAt, b.lastEventAt, "a subagent's start isn't activity\n\(why)")
                XCTAssertEqual(a?.working, b.working, why)
                XCTAssertEqual(a?.needsSince, b.needsSince, why)
                XCTAssertEqual(a?.askers, b.askers, why)
            }
            if rig.sent.count > sentBefore, let e = rig.sent.last, let id = e.subagent, let step = AgentEvent(e).map(SessionFold.step),
               step == .subagentEnd || SessionFold.turnLevel.contains(step), let agent = e.agent, let session = e.session {
                let key = SessionFold.key(agent, session)
                // Only when no timer of the session's could have acted first.
                if let b = before[key], rig.now - b.lastEventAt < SessionFold.safetyNetMs, let a = rig.core.sessions[key] {
                    XCTAssertEqual(a.lastEventAt, b.lastEventAt, "a subagent's end isn't activity\n\(why)")
                    XCTAssertEqual(a.turn.startedAt, b.turn.startedAt, why)
                    XCTAssertEqual(a.askers, b.askers.filter { $0.key != id }, "it answers \(id) alone\n\(why)")
                    if b.askers[id] == nil {
                        XCTAssertEqual(a.needsSince, b.needsSince, "\(id) never asked\n\(why)")
                        // A helper working on with no turn open is done once none of its calls runs.
                        let helperDone = step == .subagentEnd && a.turn.startedAt == nil && a.calls.isEmpty
                            && a.pendingSince == nil
                        XCTAssertEqual(a.working, b.working && !helperDone, why)
                    } else if a.needsSince == nil {
                        XCTAssertEqual(a.working, b.turn.startedAt != nil, "working again only while its turn goes on\n\(why)")
                    }
                } else if before[key] == nil, let a = rig.core.sessions[key] {
                    XCTAssertFalse(a.working || a.needsSince != nil, "a session first seen this way is idle\n\(why)")
                }
            }
            for event in events(fx) {
                if event.name == "tool wait" {
                    shown += 1
                    XCTAssertNotNil(event.about.flatMap { rig.core.sessions[$0]?.needsSince }, "\(event.line) never showed\n\(why)")
                }
                if event.wakesBrain { XCTAssertFalse(showing, "\(event.line) woke the brain\n\(why)") }
            }
            finishes += finished(fx).count
            for reaction in moments(fx) {
                shots += 1
                XCTAssertFalse(showing, "\(reaction.name) \(reaction.args) while something needs you\n\(why)")
                XCTAssertNil(reaction.mood, why)
                // A caption saying why Boop slept or woke.
                XCTAssertTrue(reaction.anim == nil && reaction.reason != nil, why)
            }
            for sent in states(fx) {
                XCTAssertTrue(sent.activity == nil || (sent.doing == "working" && sent.attn == nil), "\(sent.jsonLine)\n\(why)")
                XCTAssertTrue(sent.when.allSatisfy(Tags.all.contains), why)
                if sent.activity != nil { acts += 1 }
            }
            if let sent = states(fx).last {
                XCTAssertEqual(sent, now, why)
                if let a = sent.attn, let b = lastAttn, a.id == b.id {
                    XCTAssertEqual([a.agent, a.project], [b.agent, b.project], "one request, one place\n\(why)")
                }
                lastAttn = sent.attn ?? lastAttn
            }
        }
        XCTAssertGreaterThan(shown, 500, "the traffic asks often")
        XCTAssertGreaterThan(finishes, 100, "and finishes often")
        XCTAssertGreaterThan(acts, 500, "and shows what it's doing")
        print("  \(calls) calls, \(shown) requests shown, \(finishes) finishes, \(acts) activities, \(shots) rule reactions")
    }
}

/// The last event `rig` sent, on one line.
func lastSent(_ rig: CoreRig) -> String {
    guard let e = rig.sent.last else { return "-" }
    return "\(e.subagent.map { "(" + $0 + ") " } ?? "")\(e.summary)"
}
