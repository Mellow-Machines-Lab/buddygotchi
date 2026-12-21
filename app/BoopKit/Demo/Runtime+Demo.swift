import AgentHooks
import Dispatch
import Foundation

extension Runtime {
    /// Who a demo's answers and moods are by, in the transcript and the log.
    public static let demoBy = "demo"

    /// After a demo's last step, time for what it starts to play out. A
    /// variable only so a test of the ending needn't wait it out.
    nonisolated(unsafe) public static var demoTail = 6.0

    /// Whether an agent's process still runs: a demo's made-up agent's
    /// always does (`DemoPlayer.agentProcess`).
    static func agentRuns(_ process: AgentProcess) -> Bool {
        process.started == DemoPlayer.madeUpStart || AgentProcess.isRunning(process)
    }

    /// Readies a demo script (`DemoScript`) to play: its steps in order,
    /// each when the one before it has ended, from `start()` on. The
    /// person's steps are a poke and talk as the socket's dev messages make
    /// them, and the brain's are a forced pass, so the outputs keep their
    /// own rules.
    ///
    /// The agent's steps are the only ones that differ. With no agent
    /// (`live` false), the player is the agent: it sends each step's hooks
    /// as the agent would, through the same door as real ones. With a live
    /// one, it waits for the agent's own hooks for each step, so the rest
    /// keeps to the agent's pace however fast or slow it goes; a hook the
    /// script doesn't have passes by. It hears them from now on, so an
    /// agent may start before `start()`, while the device is awaited.
    ///
    /// With `shoot`, the demo is played for a camera: at a touch that's
    /// `real`, it waits for your own finger on the board, however long
    /// that takes, and goes on from there. Without, every touch is made.
    ///
    /// `cursor`, if given, is a file that holds the number of the step
    /// due now (from 0): -1 until `start()`, and the number of steps once
    /// it's over, for whatever keeps a live agent in step. `step` hears
    /// each step as it happens, with the agent's name, and `done` the end,
    /// both on `home`.
    public func demo(_ script: DemoScript, live: Bool = false, shoot: Bool = false, cursor: URL? = nil,
                     step: @escaping @Sendable (DemoScript.Step, _ agent: String) -> Void = { _, _ in },
                     done: @escaping @Sendable () -> Void = {}) -> DemoPlayer {
        let player = DemoPlayer(script: script, live: live, cursor: cursor, runtime: self, heardStep: step, done: done)
        player.shoot = shoot
        demoHeard = live ? { [player] in player.heard($0) } : nil
        demoFelt = shoot ? { [player] in player.felt() } : nil
        player.publish(-1)
        return player
    }

    /// A demo's person back at the Mac after `ms` away: the away the
    /// presence detector would have made, from now, then the clock jumps on
    /// by the time away, as a `wait`'s does, with you away all through it
    /// (no check-in greets an empty chair), then the back; both `demo`'s.
    /// Being away shows nothing, and the Mac's own keys and mouse would end
    /// an away the script left open.
    func cameBack(afterMs ms: Int64) {
        let left = options.clock()
        recordPresence(PresenceDetector.awayEvent(why: Self.demoBy, since: left, at: left))
        advanceClock(ms, who: Self.demoBy)
        recordPresence(PresenceDetector.backEvent(why: Self.demoBy, at: options.clock()))
    }

    /// Readies a demo and plays it at once.
    public func play(_ script: DemoScript, live: Bool = false, cursor: URL? = nil,
                     step: @escaping @Sendable (DemoScript.Step, _ agent: String) -> Void = { _, _ in },
                     done: @escaping @Sendable () -> Void = {}) {
        demo(script, live: live, cursor: cursor, step: step, done: done).start()
    }
}

/// Walks a script's steps in order on the runtime's home queue.
public final class DemoPlayer: @unchecked Sendable {
    let script: DemoScript
    let live: Bool
    let cursor: URL?
    /// Weak: a step waiting to play when its runtime is let go of (a test
    /// ending, the app quitting) does nothing.
    weak var runtimeIfAny: Runtime?
    var runtime: Runtime { runtimeIfAny! }
    let heardStep: @Sendable (DemoScript.Step, String) -> Void
    let done: @Sendable () -> Void
    var index = 0
    /// The agent's hooks since the last one a step was waiting for.
    var hooks: [HookLine] = []
    /// The agent step waiting for its hook, and what to do when it comes.
    var waiting: (matches: (HookLine) -> Bool, then: () -> Void)?
    /// The agent playing the script's: the script's, until a live one's
    /// hooks say who it is.
    lazy var agent = script.agent
    /// The agent a step is about: a live one's, else the script's.
    func agent(of step: DemoScript.Step) -> String { live ? agent : script.agent }

    /// With no agent: whether the agent's main thread's turn is going
    /// (`""`).
    var turnOpen: Set<String> = []
    /// The named sessions started so far.
    var sessions: Set<String> = []
    /// The reviewers sent off and not yet back, by session,
    /// each by its `agent_id`, the first sent the first back.
    var reviewers: [String: [String]] = [:]
    var calls = 0
    /// Played for a camera: a `real` touch waits for your own.
    var shoot = false
    /// What to do when your own finger comes, while a `real` touch waits.
    var onTouch: (() -> Void)?
    /// The runtime's labeler before the script's went in front of it.
    var labelerBefore: (any PromptLabeler)?

    init(script: DemoScript, live: Bool, cursor: URL?, runtime: Runtime,
         heardStep: @escaping @Sendable (DemoScript.Step, String) -> Void, done: @escaping @Sendable () -> Void) {
        self.script = script
        self.live = live
        self.cursor = cursor
        self.runtimeIfAny = runtime
        self.heardStep = heardStep
        self.done = done
    }

    /// Plays the script, on `home`.
    public func start() {
        runtime.options.log("demo: \(script.steps.count) steps\(live ? ", with a live agent" : "")")
        // The script's prompts read as it says, on any Mac.
        let readings = Dictionary(script.steps.compactMap { step -> (String, PromptReading.Labels)? in
            guard case .agent(let a) = step.what, let text = a.text, let reading = a.reading else { return nil }
            return (Scrubber.scrub(text), reading)
        }, uniquingKeysWith: { first, _ in first })
        // In front of the app's own labeler until the demo is over.
        labelerBefore = runtime.labeler
        runtime.playingDemo = true
        if !readings.isEmpty { runtime.labeler = ScriptLabeler(readings: readings, otherwise: labelerBefore) }
        if !live {
            send("SessionStart") { $0.source = "startup" }
        }
        next()
    }

    var home: DispatchQueue { runtime.home }
    func later(_ seconds: Double, _ work: @escaping () -> Void) {
        home.asyncAfter(deadline: .now() + max(0, seconds)) { [weak self] in
            guard self?.runtimeIfAny != nil else { return }
            work()
        }
    }

    func publish(_ n: Int) {
        guard let cursor else { return }
        try? "\(n)\n".write(to: cursor, atomically: true, encoding: .utf8)
    }

    /// The next step, `after` the one before ended; the end, after the last.
    func next() {
        guard index < script.steps.count else {
            publish(script.steps.count)
            later(Runtime.demoTail) { [self] in
                runtime.options.log("demo: over")
                runtime.demoHeard = nil
                runtime.demoFelt = nil
                runtime.labeler = labelerBefore
                runtime.playingDemo = false
                runtime.playGrowthDue(at: runtime.options.clock())
                done()
            }
            return
        }
        let step = script.steps[index]
        // A live agent's step is due at once: the agent keeps its own pace.
        let wait: Double = if case .agent = step.what, live { 0 } else { step.after }
        later(wait) { [self] in
            publish(index)
            perform(step) { [self] in
                index += 1
                next()
            }
        }
    }

    /// The board felt a touch of your own.
    func felt() {
        guard let go = onTouch else { return }
        onTouch = nil
        go()
    }

    func perform(_ step: DemoScript.Step, then: @escaping () -> Void) {
        if shoot, step.real {
            // Your own finger does it, and the board and the app take it
            // as they take any touch: the script only waits for it.
            runtime.options.log("demo: waiting for your touch (line \(step.number))")
            onTouch = { [self] in
                heardStep(step, agent(of: step))
                then()
            }
            return
        }
        switch step.what {
        case .poke:
            heardStep(step, agent(of: step))
            runtime.tapped(who: Runtime.demoBy)
            then()
        case .press:
            heardStep(step, agent(of: step))
            runtime.pressed(who: Runtime.demoBy)
            then()
        case .gesture(let kind):
            // The board reacts to it by itself, as it does to a finger; the
            // app hears what it was.
            heardStep(step, agent(of: step))
            runtime.gestured(kind, who: Runtime.demoBy)
            then()
        case .hold:
            // The board tells the Mac once the finger has been down its
            // hold; the demo's finger stays a little longer.
            heardStep(step, agent(of: step))
            later(DemoScript.holdSeconds) { [self] in
                runtime.gestured(Core.dismissGesture, who: Runtime.demoBy)
                then()
            }
        case .wait(let ms):
            heardStep(step, agent(of: step))
            runtime.advanceClock(ms, who: Runtime.demoBy)
            then()
        case .talk(let words, let hold):
            heardStep(step, agent(of: step))
            runtime.listen(true, who: Runtime.demoBy)
            later(hold) { [self] in
                // Let go, the mic goes off and hears the words, as it does
                // for a person: a reply to them may play, the mic being off.
                runtime.wordsOnRelease = words
                runtime.listen(false, who: Runtime.demoBy)
                if runtime.wordsOnRelease != nil {
                    // The mic was already off: the words are heard all the same.
                    runtime.wordsOnRelease = nil
                    runtime.heard(words, by: .app, who: Runtime.demoBy)
                }
                then()
            }
        case .back(let ms):
            heardStep(step, agent)
            runtime.cameBack(afterMs: ms)
            then()
        case .accept(let pose):
            // A finger put on the device itself, which ends its invite
            // and tells the app, as it does for yours.
            heardStep(step, agent(of: step))
            runtime.touchDevice(DemoScript.accepts[pose] ?? "", who: Runtime.demoBy)
            then()
        case .mac(let m):
            heardStep(step, agent(of: step))
            switch m.does {
            case .type:
                runtime.keys(idleMs: 0, who: Runtime.demoBy)
                later(m.seconds) { [self] in runtime.keys(idleMs: Runtime.handsStillMs, who: Runtime.demoBy) }
            case .scroll:
                runtime.alongLine(["scroll_idle_ms": NSNumber(value: 0), "scroll": m.down ? "down" : "up"])
                later(m.seconds) { [self] in runtime.alongLine(["scroll_idle_ms": NSNumber(value: Runtime.handsStillMs)]) }
            case .dictate:
                runtime.alongLine(["mic": true])
                later(m.seconds) { [self] in runtime.alongLine(["mic": false]) }
            case .music: runtime.alongLine(["sound": m.on])
            case .call: runtime.alongLine(["camera": m.on])
            case .lock: runtime.presenceSignal(.locked)
            case .unlock: runtime.presenceSignal(.unlocked)
            }
            then()
        case .film:
            heardStep(step, agent(of: step))
            then()
        case .brain(let answers, let mood):
            // A brain step stands in for a brain: with one given
            // (`--brain rules`), it answers, and the step passes by.
            if runtime.options.brain.map({ $0() != nil }) ?? true {
                runtime.options.log("demo: the brain answers; the script's brain step passes by")
                return then()
            }
            if !answers.isEmpty { runtime.forcePass(answers, by: Runtime.demoBy, who: Runtime.demoBy) }
            if let mood { runtime.forceMood(mood, by: Runtime.demoBy, who: Runtime.demoBy) }
            then()
        case .agent(let a):
            if live {
                waitFor(endOf(a)) { [self] in
                    heardStep(step, agent(of: step))
                    then()
                }
            } else {
                act(a, step: step, then: then)
            }
        }
    }

    // MARK: A live agent

    /// The hook that ends an agent step: its turn's start, a tool's end of
    /// the right kind, the reviewer's start or report, the session's start
    /// once its context is compacted, or the turn's end.
    func endOf(_ a: DemoScript.Step.Agent) -> (HookLine) -> Bool {
        func toolEnd(_ kinds: Set<ToolKind>) -> (HookLine) -> Bool {
            { Mapping.kind(of: $0).map { $0 == (.tool, .end) } == true && kinds.contains(ToolKind.of($0.tool ?? "")) }
        }
        switch a.does {
        case .prompt: return { $0.hook == "UserPromptSubmit" }
        // Codex reads with a shell command.
        case .read: return { toolEnd([.read])($0) || ($0.agent == "codex" && toolEnd([.shell])($0)) }
        case .edit: return toolEnd([.edit])
        // A request that waits ends its step as it's asked.
        case .run where a.waits: return { Mapping.kind(of: $0).map { $0 == (.tool, .wait) } == true }
        case .run: return toolEnd([.shell])
        case .review: return { $0.hook == "SubagentStart" }
        // Claude's `SessionStart` with the source `compact`, Codex's `PostCompact`.
        case .compact: return { Mapping.event(from: $0)?.source == Mapping.compacted }
        // A whole list (Claude's TodoWrite, Codex's update_plan), or one
        // of Claude's tasks.
        case .todo: return { $0.todosTotal != nil || $0.todoID != nil }
        case .reply: return a.byReviewer ? { $0.hook == "SubagentStop" } : { $0.hook == "Stop" }
        }
    }

    func waitFor(_ matches: @escaping (HookLine) -> Bool, then: @escaping () -> Void) {
        if let i = hooks.firstIndex(where: matches) {
            hooks.removeFirst(i + 1)
            return then()
        }
        waiting = (matches, then)
    }

    /// A hook from the live agent: the end of the step waiting for one, or
    /// kept until a step does. If it ends one of the next agent steps
    /// instead, the agent left out the ones before it (a step it skipped,
    /// or a call it was refused): the script goes on from there, without
    /// what came between, rather than wait for good.
    func heard(_ hook: HookLine) {
        agent = hook.agent
        guard let w = waiting else { return hooks.append(hook) }
        if w.matches(hook) {
            waiting = nil
            hooks.removeAll()
            return w.then()
        }
        let ahead = script.steps.indices.dropFirst(index + 1).filter {
            if case .agent = script.steps[$0].what { true } else { false }
        }.prefix(Self.lookahead)
        guard let j = ahead.first(where: { j in
            if case .agent(let a) = script.steps[j].what { return endOf(a)(hook) }
            return false
        }) else { return hooks.append(hook) }
        runtime.options.log("demo: the agent left out steps \(script.steps[index].number)–\(script.steps[j - 1].number); going on")
        waiting = nil
        hooks.removeAll()
        index = j
        publish(index)
        heardStep(script.steps[j], agent(of: script.steps[j]))
        index += 1
        next()
    }

    /// How many agent steps ahead a hook may end, for the script to skip to it.
    static let lookahead = 3

    /// The process the player's agent is in the session `session`, on every
    /// hook it sends, as a real agent's hooks say theirs: one to each
    /// session, as a Remote Control thread has its own, so a newer session
    /// doesn't take an older one's process (`Lifetime`). It runs as long as
    /// the demo does (`Runtime.agentRuns`), so a request waits however long
    /// the demo's clock jumps.
    public static func agentProcess(for session: String) -> AgentProcess {
        AgentProcess(pid: 4242 + Int32(session.utf8.reduce(0) { ($0 &* 31 &+ Int($1)) % 50_000 }), started: madeUpStart)
    }
    /// When a made-up agent's process started: no real one started 1 ms
    /// into 1970.
    public static let madeUpStart: Int64 = 1

    // MARK: No agent: the player is it

    /// Sends a hook as the agent would, in its session `session` (nil for
    /// its first), with `set`'s fields. Each session is its own thread, in a
    /// folder of its own.
    func send(_ hook: String, session name: String? = nil, _ set: (inout HookLine) -> Void = { _ in }) {
        let tail = name.map { "-\($0)" } ?? ""
        let session = "demo" + tail
        let cwd = "/demo/\(slug)" + tail
        var line = HookLine(agent: script.agent, hook: hook, session: session, cwd: cwd,
                            process: Self.agentProcess(for: session), ts: runtime.options.wallClock())
        set(&line)
        runtime.hook(line, received: runtime.options.clock())
    }

    var slug: String {
        let s = script.title.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" }
        return String(s).split(separator: "-").joined(separator: "-").ifEmpty("project")
    }

    func act(_ a: DemoScript.Step.Agent, step: DemoScript.Step, then: @escaping () -> Void) {
        calls += 1
        let codex = script.agent == "codex"
        // A session the script hasn't used yet starts first, as an agent's would.
        let key = a.session ?? ""
        if let name = a.session, !sessions.contains(key) {
            sessions.insert(key)
            self.send("SessionStart", session: name) { $0.source = "startup" }
        }
        func send(_ hook: String, _ set: (inout HookLine) -> Void = { _ in }) { self.send(hook, session: a.session, set) }
        let open = key
        let id = "t\(calls)"
        let finish = { [self] in heardStep(step, agent(of: step)); then() }
        // A request that `waits` ends the step as it's asked: the steps
        // after it play while it waits, and you allow it `ask` seconds on.
        func tool(_ name: String, topic: String? = nil, fails: Bool = false, ask: Double? = nil, waits: Bool = false,
                  size: (added: Int, removed: Int)? = nil, program: String? = nil) {
            let call = { (l: inout HookLine) in
                l.tool = name; l.toolUseID = id; l.topic = topic; l.program = program
                l.linesAdded = size?.added; l.linesRemoved = size?.removed
            }
            send("PreToolUse", call)
            let ends = { [self] in
                later(step.takes) { [self] in
                    send(fails && !codex ? "PostToolUseFailure" : "PostToolUse") {
                        call(&$0)
                        if fails { $0.toolError = "exit_code" }
                    }
                    if !waits { finish() }
                }
            }
            guard let ask else { return ends() }
            later(0.2) { [self] in
                send("PermissionRequest") { $0.tool = name; $0.toolUseID = id }
                if waits { finish() }
                later(ask, ends)
            }
        }
        // A turn ended (the reviewer's report starts a new one).
        if a.does != .prompt, !a.byReviewer, !turnOpen.contains(open) {
            send("UserPromptSubmit")
            turnOpen.insert(open)
        }
        switch a.does {
        case .prompt:
            send("UserPromptSubmit") { $0.prompt = a.text ?? "" }
            turnOpen.insert(open)
            finish()
        case .read: tool(codex ? "Bash" : "Read")
        case .edit:
            // Its size, as agent-hook counts it from the edit's old and new text.
            let input: [String: Any] = ["file_path": a.file ?? "", "old_string": a.old ?? "", "new_string": a.new ?? ""]
            tool(codex ? "apply_patch" : "Edit", size: codex ? nil : EditSize.of(tool: "Edit", input: input))
        case .run:
            // Its topic and program as agent-hook tags them: a check's topic, or
            // `inspect` for one that only looks, and its program's word.
            tool("Bash", topic: a.cmd.flatMap { Topic.tag(tool: "Bash", input: ["command": $0]) }, fails: a.fails, ask: a.ask,
                 waits: a.waits, program: a.cmd.flatMap { Program.word(command: $0) })
        case .todo:
            // The whole list, as Claude's TodoWrite and Codex's update_plan
            // give it: the counts, never the items.
            let list = { (l: inout HookLine) in l.tool = codex ? "update_plan" : "TodoWrite"; l.toolUseID = id }
            send("PreToolUse") {
                list(&$0)
                $0.todosDone = a.todos?.done
                $0.todosTotal = a.todos?.total
            }
            later(step.takes) { [self] in
                send("PostToolUse", list)
                finish()
            }
        case .review:
            send("PreToolUse") { $0.tool = "Agent"; $0.toolUseID = id }
            reviewers[key, default: []].append("reviewer-\(id)")
            later(0.2) { [self] in
                send("SubagentStart") { $0.agentID = "reviewer-\(id)" }
                send("PostToolUse") { $0.tool = "Agent"; $0.toolUseID = id }
                finish()
            }
        case .compact:
            // What each agent sends once it has compacted, its compaction
            // taking the step's seconds.
            later(step.takes) { [self] in
                if codex {
                    send("PostCompact")
                } else {
                    send("SessionStart") { $0.source = Mapping.compacted }
                }
                finish()
            }
        case .reply:
            later(step.takes) { [self] in
                if a.byReviewer {
                    let reviewer = reviewers[key]?.isEmpty == false ? reviewers[key]!.removeFirst() : nil
                    send("SubagentStop") { $0.agentID = reviewer }
                } else if a.fails, !codex {
                    // Codex has no hook for a failed turn.
                    send("StopFailure") { $0.error = "api_error" }
                    turnOpen.remove(open)
                } else {
                    send("Stop") { $0.message = a.text ?? "" }
                    turnOpen.remove(open)
                }
                finish()
            }
        }
    }
}

private extension String {
    func ifEmpty(_ other: String) -> String { isEmpty ? other : self }
}

/// A demo's readings: each prompt step's own, by its scrubbed text, and
/// the labeler it stands in front of for any other prompt and every
/// message.
struct ScriptLabeler: PromptLabeler {
    let readings: [String: PromptReading.Labels]
    let otherwise: (any PromptLabeler)?

    func label<Of: ReadingText>(_ text: String, as: Of.Type) async -> Reading<Of>.Labels? {
        if let reading = readings[text] as? Reading<Of>.Labels { return reading }
        return await otherwise?.label(text, as: Of.self)
    }
}
