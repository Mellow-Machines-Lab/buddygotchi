import AgentHooks
import Foundation
import MellowHarness
import os
import LinkKit
import XCTest
@testable import BoopDevKit
@testable import BoopKit

/// The runtime end to end in-process: real hook socket, real core, the
/// harness with a scripted brain, and memory in a temporary state
/// directory; a fake device. Jev's key is never read from the Keychain, and
/// nothing reaches Jev.
final class RuntimeTests: XCTestCase {
    var dir: URL!
    /// What the runtime opened on the Mac, as `open`'s arguments: never for
    /// real in a test.
    let opened = Lines()

    override func setUpWithError() throws {
        // Unix socket paths must stay under 104 bytes.
        dir = URL(fileURLWithPath: "/tmp/boop-rt-\(UUID().uuidString.prefix(8))")
    }

    override func tearDownWithError() throws {
        if let dir { try? FileManager.default.removeItem(at: dir) }
    }

    static let steeringDir = CharacterPack.active.directory.appendingPathComponent("steering")
    static let steering = try! Steering(directory: steeringDir)
    /// The name the runtime's buddy is given at setup, which it goes by.
    static let name = "Pip"

    /// A runtime whose brain is `brain` alone once the key reads, or none.
    func options(_ transport: FakeTransport?, brain: ScriptedBrain = .pipelineCheck,
                 readJevKey: @escaping @Sendable (() -> String?) -> String? = { _ in "k" }) throws -> Runtime.Options {
        try Runtime.setUp(stateDir: dir, name: Self.name)
        var options = Runtime.Options(stateDir: dir, socketPath: socketPath, link: transport, steering: Self.steering)
        options.devLines = true
        options.readJevKey = readJevKey
        options.brain = { key in key.map { _ in brain } }
        options.alone = true
        let opened = self.opened
        options.open = { opened.add($0.arguments.joined(separator: " ")); return true }
        return options
    }

    /// Wednesday 21 October 2026, noon UTC: no holiday, no milestone.
    nonisolated static let ordinaryDay: TimeInterval = 1_792_584_000

    func makeRuntime(_ transport: FakeTransport, brain: ScriptedBrain = .pipelineCheck,
                     readJevKey: @escaping @Sendable (() -> String?) -> String? = { _ in "k" }) throws -> Runtime {
        try Runtime(options(transport, brain: brain, readJevKey: readJevKey))
    }

    /// A demo's `done` runs on `home` and stops the runtime there, as a
    /// `--demo` run's last act. Stopping on `home` must not wait on `home`.
    func testStopsFromItsOwnQueue() throws {
        let runtime = try makeRuntime(FakeTransport())
        try runtime.start()
        let finished = DispatchSemaphore(value: 0)
        runtime.home.async {
            runtime.stop()
            finished.signal()
        }
        XCTAssertEqual(finished.wait(timeout: .now() + 5), .success)
        runtime.stop()  // and from anywhere else, twice
    }

    /// The Mac's mirror of the first board hears exactly what the board is
    /// sent, the link's keepalive included, and the board's taps and
    /// push-to-talk as what it did by itself. It never finishes a
    /// reaction: only the device's `ended` does.
    func testTheMirrorHearsWhatTheBoardIsSent() throws {
        let transport = FakeTransport()
        let runtime = try makeRuntime(transport)
        runtime.home.sync {
            var mirrored: [String] = [], taps: [Bool] = [], listened = 0, ends: [Pending.End] = []
            runtime.onBoardLine = { mirrored.append($0) }
            runtime.onBoardTap = { taps.append($0) }
            runtime.onBoardListening = { listened += 1 }
            let before = transport.sent.count
            runtime.show(sampleSnapshot(busy: 1))
            runtime.connection(true)
            runtime.device(FakeTransport.hello)
            let pending = Pending()
            pending.bind { ends.append($0) }
            runtime.queue(Moment(anim: "task_complete", mood: "happy", loops: 2, outcome: "success"), pending)
            runtime.playRule(Moment(anim: "wake_up"))
            runtime.link.tick(now: runtime.options.clock() + DeviceLink.keepaliveMs)
            XCTAssertEqual(mirrored, Array(transport.sent.dropFirst(before)), "the board's lines, each as sent")
            XCTAssertEqual(transport.dos.count, 2)
            XCTAssertEqual(mirrored.last, runtime.link.state.map(Wire.state), "the keepalive")
            XCTAssertTrue(ends.isEmpty)
            runtime.device(FakeTransport.ended(FakeTransport.id(transport.dos("task_complete")[0]), "done"))
            XCTAssertEqual(ends, [.done])
            runtime.device(#"{"t":"ev","kind":"tap","did":"poked","data":{"src":"screen"}}"#)
            runtime.device(#"{"t":"ev","kind":"tap","did":"handoff","data":{"src":"button"}}"#)
            XCTAssertEqual(taps, [false, true], "the screen's, then BOOT's")
            runtime.device(#"{"t":"ev","kind":"talk_on","did":"listening"}"#)
            XCTAssertEqual(listened, 1)
        }
    }

    /// A touch is always answered: the brain's answer to a poke or a
    /// gesture goes `now`, cutting a long Moment that plays rather than
    /// waiting behind it to be skipped late; behind a finish in flight it
    /// waits its turn (`next`), as any reaction does, until the finish ends.
    /// The rest go `next`, as before.
    func testATouchIsAnsweredAtOnce() throws {
        let transport = FakeTransport()
        let runtime = try makeRuntime(transport)
        runtime.home.sync {
            runtime.connection(true)
            runtime.device(FakeTransport.hello)
            var touch = Moment(mood: "curious", loops: 1)
            touch.answersTouch = true
            func play(_ m: Moment) -> String? {
                runtime.queue(m, Pending())
                return transport.dos.last?.firstMatch(of: /"play":"(\w+)"/).map { String($0.1) }
            }
            XCTAssertEqual(play(Moment(mood: "happy", loops: 3, sign: "yay")), "next", "a reaction waits its turn")
            XCTAssertEqual(play(touch), "now", "a touch's answer cuts it")
            XCTAssertEqual(play(Moment(anim: "task_complete", mood: "happy", loops: 2, outcome: "success")), "next")
            XCTAssertEqual(play(touch), "next", "never over a finish")
            runtime.device(FakeTransport.ended(FakeTransport.id(transport.dos("task_complete")[0]), "done"))
            XCTAssertEqual(play(touch), "now", "the finish is over")
        }
    }

    /// The Moment the brain makes at a poke or a gesture answers a touch;
    /// one at anything else doesn't.
    func testAPokesMomentAnswersATouch() {
        var sent: [Moment] = []
        let react = MomentOutput(queue: { m, _ in sent.append(m) }, blocked: { nil }, speaks: { false })
        let log = Transcript.log().view(now: 1000)
        for (e, touch) in [(Event(at: 1000, source: .device, type: .poke, specificType: "poke"), true),
                           (Event(at: 1000, source: .device, type: .gesture, specificType: "stroke"), true),
                           (Event(at: 1000, source: .clock, type: .checkIn, specificType: "check_in"), false)] {
            _ = react.run([MomentOutput.emotionKey: Answer(choice: "curious")], now: e, log: log)
            XCTAssertEqual(sent.last?.answersTouch, touch, "\(e.type?.rawValue ?? "")")
        }
    }

    /// Every face draws every mood (characters/CHARACTER.md §9), so the
    /// hello's reply and every reconnect carry the mood itself, whatever
    /// face the hello says.
    func testEveryHelloGetsTheMoodItself() throws {
        let transport = FakeTransport()
        let runtime = try makeRuntime(transport)
        let logical = StateSnapshot(doing: "idle", mood: "surprised", attn: nil, working: 0, vol: 6)
        let gelHello = FakeTransport.hello.dropLast() + #","face":"gel"}"#
        runtime.home.sync {
            runtime.show(logical)
            runtime.connection(true)
            for hello in [String(gelHello), FakeTransport.hello] {
                let before = transport.sent.count
                runtime.device(hello)
                let replies = transport.sent.dropFirst(before).filter { $0.hasPrefix(#"{"t":"state""#) }
                XCTAssertFalse(replies.isEmpty, hello)
                XCTAssertTrue(replies.allSatisfy { $0.contains(#""mood":"surprised""#) }, hello)
            }
            runtime.connection(false)
            runtime.connection(true)
            XCTAssertEqual(runtime.link.state?["mood"]?.string, "surprised")
        }
    }

    /// Jev's key is read off `home`, since a Keychain
    /// prompt would stall every event, and no event wakes the brain until it
    /// arrives; a key Settings saves or clears takes over at once. The read
    /// starts with `start`, once the callbacks are set, so it never races
    /// the app setting them. The status says whether it's been read, so the
    /// popover never asks for a key that's still being read.
    func testJevsKeyIsReadOffHome() throws {
        let prompt = DispatchSemaphore(value: 0)
        let reads = Lines()
        // The first read is the start's, whose `saved` is the Keychain's;
        // Settings' come after, with the key it saved.
        let runtime = try makeRuntime(FakeTransport(), brain: ScriptedBrain(id: "jev-test", always: [:])) { saved in
            reads.add("read")
            guard reads.all.count == 1 else { return saved() }
            prompt.wait()  // as a Keychain prompt waits for an answer
            return "k"
        }
        Thread.sleep(forTimeInterval: 0.1)
        XCTAssertEqual(reads.all, [], "not before start")
        var statuses: [Runtime.Status] = []  // on `home`
        runtime.onChange = { statuses.append($0) }
        try runtime.start()
        defer { runtime.stop() }
        eventually("home answers while the key is read") { runtime.home.sync { statuses.last?.brain == "none" } }
        prompt.signal()
        eventually("the brain once it's read") { runtime.home.sync { statuses.last?.brain == "jev-test" } }
        XCTAssertTrue(runtime.home.sync { runtime.pipeline.brain })
        runtime.reloadBrain(jevKey: nil)
        eventually("none when Settings clears it") { runtime.home.sync { statuses.last?.brain == "none" } }
        XCTAssertFalse(runtime.home.sync { runtime.pipeline.brain }, "so no event wakes it")
        runtime.reloadBrain(jevKey: "k2")
        eventually("the brain when Settings saves one") { runtime.home.sync { statuses.last?.brain == "jev-test" } }
    }

    /// Saving a key while the startup read waits
    /// wins outright. Its late result must not rebuild the active brain
    /// and invalidate a pass that already uses the saved key.
    func testALateStartupKeyReadDoesNotReplaceSettingsBrain() throws {
        let prompt = DispatchSemaphore(value: 0)
        let returned = DispatchSemaphore(value: 0)
        let reads = Lines(), built = Lines()
        var options = try options(FakeTransport()) { saved in
            reads.add("read")
            guard reads.all.count == 1 else { return saved() }
            prompt.wait()
            returned.signal()
            return "startup-key"
        }
        options.brain = { key in
            built.add(key ?? "none")
            return key.map { ScriptedBrain(id: $0, always: [:]) }
        }
        let runtime = try Runtime(options)
        try runtime.start()
        defer { runtime.stop() }
        eventually("the startup read waits") { reads.all.count == 1 }
        runtime.reloadBrain(jevKey: "settings-key")
        eventually("Settings builds its brain") { built.all == ["settings-key"] }
        prompt.signal()
        XCTAssertEqual(returned.wait(timeout: .now() + 1), .success)
        Thread.sleep(forTimeInterval: 0.1)
        runtime.home.sync {}
        XCTAssertEqual(built.all, ["settings-key"], "a late read must not rebuild the brain")
        XCTAssertEqual(runtime.home.sync { runtime.harness.brain?.id }, "settings-key")
    }

    /// The transport says the device connected, and the device says hello
    /// when the app first speaks: `home` has heard both, so a `do` goes out.
    func connect(_ transport: FakeTransport, _ runtime: Runtime) {
        transport.onConnection?(true)
        eventually("the device's hello") { runtime.home.sync { runtime.link.hello != nil } }
    }

    /// A hook's line. A turn's start alone wakes no pass: `prompt` gives
    /// it one, whose reading does.
    func hook(_ hook: String, tool: String? = nil, prompt: String? = nil) -> Data {
        HookLine(agent: "claude", hook: hook, session: "s1", cwd: "/tmp/jetpack", tool: tool, prompt: prompt,
                 ts: Int64(Date().timeIntervalSince1970 * 1000)).encoded()
    }

    func testSimulatorPublishesTheFrontRequestAndPlaysOneWaitingLine() throws {
        let transport = FakeTransport()
        transport.name = "simulator"
        var options = try options(transport)
        let clock = VirtualClock(harnessT0)
        options.clock = { clock.now }
        options.wallClock = { clock.now }
        options.advance = { clock.now += $0 }
        let runtime = try Runtime(options)
        try runtime.start()
        defer { runtime.stop() }
        connect(transport, runtime)
        try runtime.home.sync {
            var roster: CrewSnapshot?
            runtime.onCrew = { roster = $0 }
            runtime.device(String(FakeTransport.hello.dropLast()) + #","nudge":2}"#)
            for hook in ["UserPromptSubmit", "PermissionRequest"] {
                runtime.hook(HookLine(agent: "claude", hook: hook, session: "build", cwd: "/tmp/jetpack",
                                      tool: hook == "PermissionRequest" ? "Bash" : nil, ts: clock.now), received: clock.now)
            }
            let id = try XCTUnwrap(runtime.latest?.attn?.id)
            // The window receives a coalesced update on the home queue.
            // Drive the next tick before reading its roster on that same queue.
            runtime.tick()
            let row = try XCTUnwrap(roster?.rows.first)
            XCTAssertEqual(row.request, id)
            XCTAssertEqual(roster?.watched, row.id, "the asking agent is the front one")
            for _ in 0..<8 { clock.now += 1000; runtime.tick() }
            let cues = transport.dos("react").filter { $0.contains(#""attn":"#) }
            XCTAssertEqual(cues.count, 2)
            let line = try XCTUnwrap(cues.last)
            let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
            let args = try XCTUnwrap(object["args"] as? [String: Any])
            XCTAssertEqual(args["attn"] as? Int, id)
            XCTAssertNil(args["ring"])
            let take = try XCTUnwrap((args["say"] as? [String: String])?["take"])
            XCTAssertEqual(Voice.recorded(take, in: .active)?.meaning, "shared")
        }
    }

    func testRequestSpeechNegotiatesTheCardAndFollowsTheState() throws {
        let transport = FakeTransport()
        var options = try options(transport)
        let clock = VirtualClock(harnessT0)
        options.clock = { clock.now }
        options.wallClock = { clock.now }
        options.advance = { clock.now += $0 }
        let runtime = try Runtime(options)
        try runtime.start()
        defer { runtime.stop() }
        connect(transport, runtime)
        let hello = String(FakeTransport.hello.dropLast()) + #","nudge":1}"#
        try runtime.home.sync {
            XCTAssertNil(runtime.core.nudgeTalk(), "older firmware")
            runtime.device(hello.replacingOccurrences(of: Take.voiceVersion, with: "none"))
            XCTAssertNil(runtime.core.nudgeTalk(), "unavailable card")
            runtime.device(hello)
            XCTAssertEqual(runtime.core.nudgeTalk(), .normal)
            XCTAssertFalse(runtime.core.canRing(), "voice-only firmware")
            runtime.device(String(FakeTransport.hello.dropLast()) + #","nudge":2}"#)
            XCTAssertTrue(runtime.core.canRing())
            for hook in ["UserPromptSubmit", "PermissionRequest"] {
                runtime.hook(HookLine(agent: "claude", hook: hook, session: "build", cwd: "/tmp/jetpack",
                                      tool: hook == "PermissionRequest" ? "Bash" : nil, ts: clock.now), received: clock.now)
            }
            let id = try XCTUnwrap(runtime.latest?.attn?.id)
            clock.now += 3000
            runtime.tick()
            let cues = transport.dos("react").filter { $0.contains(#""attn":"#) }
            XCTAssertEqual(cues.count, 1)
            let cue = try XCTUnwrap(cues.first)
            let obj = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(cue.utf8)) as? [String: Any])
            XCTAssertEqual(obj["play"] as? String, "if_free")
            let args = try XCTUnwrap(obj["args"] as? [String: Any])
            XCTAssertEqual(args["attn"] as? Int, id)
            let spoken = try XCTUnwrap((args["say"] as? [String: String])?["take"])
            XCTAssertTrue(Voice.recordings(.nudge, meaning: "approve", in: .active).contains { $0.id == spoken })
            runtime.presenceSignal(.asleep)
            XCTAssertEqual(runtime.latest?.fields["vol"]?.int, 0)
            for _ in 0..<40 { clock.now += 1000; runtime.tick() }
            XCTAssertEqual(transport.dos("react").filter { $0.contains(#""attn":"#) }.count, 1)
            runtime.presenceSignal(.woke)
            XCTAssertEqual(runtime.latest?.attn?.id, id)
            XCTAssertEqual(runtime.latest?.fields["vol"]?.int, runtime.core.config.volume)
            for _ in 0..<4 { clock.now += 1000; runtime.tick() }
            XCTAssertFalse(transport.dos("react").contains { $0.contains(#""ring":true"#) })
            clock.now += 1000
            runtime.tick()
            let rings = transport.dos("react").filter { $0.contains(#""ring":true"#) }
            XCTAssertEqual(rings.count, 1)
            let ring = try XCTUnwrap(rings.first)
            XCTAssertTrue(ring.contains(#""play":"if_free""#))
            XCTAssertTrue(ring.contains(#""attn":\#(id)"#))
            XCTAssertFalse(ring.contains(#""say":"#))
        }
    }

    /// The rule brain must send the finish to the desk that did the work,
    /// even though the event waking it is another desk's answer.
    func testHeldWorkSpeaksOnceOnItsOwnDeskAfterAnotherAgentClears() throws {
        let transport = FakeTransport()
        var options = try options(transport, readJevKey: { _ in nil })
        options.alone = false
        let clock = VirtualClock(harnessT0)
        options.clock = { clock.now }
        options.wallClock = { clock.now }
        options.advance = { clock.now += $0 }
        let runtime = try Runtime(options)
        try runtime.start()
        defer { runtime.stop() }
        connect(transport, runtime)
        eventually("the local rules") { runtime.home.sync { runtime.harness.brain?.id == "rules" } }
        func send(_ agent: String, _ session: String, _ name: String, _ tool: String? = nil) {
            let line = HookLine(agent: agent, hook: name, session: session, cwd: "/tmp/" + session,
                                tool: tool, ts: clock.now)
            runtime.hook(line, received: clock.now)
        }
        runtime.home.sync {
            send("claude", "review", "UserPromptSubmit")
            send("claude", "review", "PreToolUse", "Bash")
            send("claude", "review", "PermissionRequest", "Bash")
            XCTAssertNotNil(runtime.latest?.attn)
            send("codex", "build", "UserPromptSubmit")
            send("codex", "build", "PreToolUse", "apply_patch")
            clock.now += 23_000
            send("codex", "build", "PostToolUse", "apply_patch")
            send("codex", "build", "Stop")
            send("claude", "chat", "UserPromptSubmit")
            send("claude", "chat", "Stop")
            XCTAssertTrue(transport.dos("task_complete").isEmpty)
            send("claude", "review", "PostToolUse", "Bash")
            XCTAssertNil(runtime.latest?.attn)
        }
        eventually("the held work finish") { !transport.dos("task_complete").isEmpty }
        let finishes = transport.dos("task_complete")
        XCTAssertEqual(finishes.count, 1)
        let finish = try XCTUnwrap(finishes.first)
        XCTAssertTrue(finish.contains(#""agent":"codex""#), finish)
        XCTAssertTrue(finish.contains(#""outcome":"success""#), finish)
        XCTAssertTrue(finish.contains(#""say":{"take":"#), finish)
        XCTAssertFalse(transport.dos("react").contains { $0.contains("ack-") })
    }

    func testHooksReachTheDeviceAndInputsComeBack() throws {
        let transport = FakeTransport()
        let runtime = try makeRuntime(transport)
        try runtime.start()
        defer { runtime.stop() }
        eventually("first state on start") { transport.types().contains("state") }
        connect(transport, runtime)

        XCTAssertTrue(HookSocket.send(hook("SessionStart"), to: socketPath))
        XCTAssertTrue(HookSocket.send(hook("UserPromptSubmit"), to: socketPath))
        eventually("working") { transport.sent.contains { $0.contains("\"base\":\"working\"") } }
        XCTAssertTrue(HookSocket.send(hook("PermissionRequest", tool: "Bash"), to: socketPath))
        eventually("needs you") { transport.sent.contains { $0.contains("\"attn\":{\"agent\":\"claude\",\"project\":\"jetpack\"") } }

        // The device's hello gets a state back.
        let before = transport.types().filter { $0 == "state" }.count
        transport.onLine?(FakeTransport.hello)
        eventually("state after hello") { transport.types().filter { $0 == "state" }.count > before }
        XCTAssertEqual(runtime.home.sync { runtime.link.hello?.id }, "b00p-54fe")

        // A finished turn clears "needs you", and the brain plays its
        // finish (no rule does).
        XCTAssertTrue(HookSocket.send(hook("PostToolUse", tool: "Bash"), to: socketPath))
        XCTAssertTrue(HookSocket.send(hook("Stop"), to: socketPath))
        eventually("the brain's finish") {
            transport.dos("task_complete").contains {
                $0.contains(#""play":"next","ttl":15000,"args":{"outcome":"success","#) && $0.contains(#""say":"#)
                    && $0.contains(#""mood":"excited""#)
            }
        }
        XCTAssertEqual(AppSettings.load(from: dir).talk, .default)
    }

    /// The agents' work earns XP as it happens, which
    /// reaches the popover's status and is kept in boop.sqlite; the next
    /// launch's read-back doesn't count it again.
    func testWorkEarnsXPThatOutlivesTheApp() throws {
        let transport = FakeTransport()
        let options = try options(transport)
        // Well inside ×1.6, so a moment's fade can't change the rounding.
        try KeyValueStore(directory: dir).set([ClosenessStore.stateKey: ClosenessTests.kept(60)])
        var runtime: Runtime? = try Runtime(options)
        var statuses: [Runtime.Status] = []  // on `home`
        runtime!.onChange = { statuses.append($0) }
        try runtime!.start()
        XCTAssertTrue(HookSocket.send(hook("UserPromptSubmit"), to: socketPath))
        XCTAssertTrue(HookSocket.send(hook("PostToolUse", tool: "Bash"), to: socketPath))
        XCTAssertTrue(HookSocket.send(hook("Stop"), to: socketPath))
        eventually("XP for a finished turn, at ×1.6, none for its call") { runtime!.home.sync { statuses.last?.growth?.xp == 8 } }
        XCTAssertEqual(runtime!.home.sync { statuses.last?.growth?.level }, 1)
        runtime!.stop()
        runtime!.home.sync {}
        runtime = nil

        let again = try Runtime(options)
        var after: [Runtime.Status] = []
        again.onChange = { after.append($0) }
        try again.start()
        defer { again.stop() }
        eventually("a status") { again.home.sync { !after.isEmpty } }
        XCTAssertEqual(again.home.sync { after.last?.growth }, Growth(xp: 8, today: 8))
    }

    /// A hook that earns XP and changes what the board shows is one `state`,
    /// with both: the XP doesn't go out alone a moment ahead of the rest.
    func testXPAndTheChangeItCameWithAreOneState() throws {
        let transport = FakeTransport()
        let runtime = try makeRuntime(transport)
        try runtime.start()
        defer { runtime.stop() }
        func states() -> [String] { transport.sent.filter { $0.hasPrefix(#"{"t":"state""#) } }
        XCTAssertTrue(HookSocket.send(hook("UserPromptSubmit"), to: socketPath))
        eventually("working") { states().last?.contains(#""base":"working""#) == true }
        let before = states().count, xp = states().last ?? ""
        XCTAssertTrue(HookSocket.send(hook("Stop"), to: socketPath))
        eventually("idle") { states().last?.contains(#""base":"idle""#) == true }
        runtime.home.sync {}
        let after = states().dropFirst(before)
        XCTAssertTrue(after.allSatisfy { $0.contains(#""base":"idle""#) }, "\(xp) then \(after)")
    }

    /// From the popover: a note forgotten is gone for good, a pinned one
    /// stays pinned, and forgetting what Boop learned about you empties
    /// You, Your work and Recently, while You and Boop stays. The status
    /// carries the notes and Recently for the popover.
    func testThePersonControlsTheWrittenMemory() throws {
        let runtime = try makeRuntime(FakeTransport())
        let files = try MemoryStore(directory: dir)
        try files.keep(WrittenMemory.parse(WrittenMemoryTests.file), day: "2026-10-31")
        var statuses: [Runtime.Status] = []  // on `home`
        runtime.onChange = { statuses.append($0) }
        try runtime.start()
        defer { runtime.stop() }
        runtime.forgetNote(12)
        runtime.pinNote(3, true)
        eventually("the note forgotten, the other pinned") {
            let m = files.written()
            return !m.notes.contains { $0.id == 12 } && m.notes.first { $0.id == 3 }?.pinned == true
        }
        runtime.forgetAboutYou()
        eventually("only You and Boop left") {
            let m = files.written()
            return m.notes.allSatisfy { $0.section == .boop } && m.notes.count == 2 && m.recently.isEmpty
        }
        eventually("the status carries the notes") { runtime.home.sync { statuses.last?.notes.count == 2 } }
    }

    /// With their own timer, your hands are read on it alone, 4 a second:
    /// the 1 s tick doesn't read them again.
    func testYourHandsAreReadOnTheirOwnTimerAlone() throws {
        var options = try options(FakeTransport())
        let reads = Lines()
        options.readsHandsOften = true
        options.along = { reads.add("read"); return Along.Facts() }
        let runtime = try Runtime(options)
        try runtime.start()
        defer { runtime.stop() }
        let before = runtime.home.sync { for _ in 0..<3 { runtime.tick() }; return reads.all.count }
        XCTAssertEqual(before, 0, "the hands' timer starts a second in, and the tick leaves them to it")
        eventually("the hands' timer reads them") { !reads.all.isEmpty }
    }

    /// A burst of changes, as a board's lines and an agent's calls make,
    /// builds one status, within `statusEveryMs`; opening the popover asks
    /// for one at once.
    func testABurstOfChangesBuildsOneStatus() throws {
        XCTAssertEqual(Runtime.statusEveryMs, 100)
        let runtime = try makeRuntime(FakeTransport())
        var statuses = 0  // on `home`
        try runtime.start()
        defer { runtime.stop() }
        Thread.sleep(forTimeInterval: 0.3)
        runtime.home.sync { runtime.onChange = { _ in statuses += 1 } }
        runtime.home.sync { for _ in 0..<20 { runtime.changed() } }
        XCTAssertEqual(runtime.home.sync { statuses }, 0, "not yet")
        eventually("one status") { runtime.home.sync { statuses == 1 } }
        Thread.sleep(forTimeInterval: 0.3)
        XCTAssertEqual(runtime.home.sync { statuses }, 1, "one for all twenty")
        runtime.refresh()
        XCTAssertEqual(runtime.home.sync { statuses }, 2, "the popover's, at once")
    }

    /// Why the link can't look for the device
    /// (Bluetooth off), its cause and its words, reaches the popover's
    /// status by the next tick, and leaves it the same way.
    func testTheLinksTroubleReachesTheStatus() throws {
        let transport = FakeTransport()
        let runtime = try makeRuntime(transport)
        var statuses: [Runtime.Status] = []  // on `home`
        runtime.onChange = { statuses.append($0) }
        try runtime.start()
        defer { runtime.stop() }
        let off = TransportTrouble(.off, "Bluetooth is off.")
        transport.lock.withLock { transport.why = off }
        runtime.home.sync { runtime.tick() }
        eventually("the trouble") { runtime.home.sync { statuses.last?.linkTrouble == off } }
        transport.lock.withLock { transport.why = nil }
        runtime.home.sync { runtime.tick() }
        eventually("none") { runtime.home.sync { statuses.last?.linkTrouble == nil } }
    }

    /// linkkit/SPEC.md §6: firmware too old for the kit (a `hello` with
    /// no `kit`). The popover says its firmware is older, boop.log says whose firmware it is and
    /// a bug report why it gets no `do`; the device still gets its `state`,
    /// and a reaction fails at once instead of going to it; its taps are
    /// left out. The status names it, for its firmware update to match.
    func testFirmwareThatDoesntFitIsThePopoversTrouble() throws {
        let transport = FakeTransport()
        let old = #"{"t":"hello","app":"boop","id":"b00p-7f3a","fw":"0.3.1","does":["react"]}"#
        transport.greeting = old
        let lines = Lines()
        var options = try options(transport)
        options.log = { lines.add($0) }
        let runtime = try Runtime(options)
        var statuses: [Runtime.Status] = []  // on `home`
        runtime.onChange = { statuses.append($0) }
        try runtime.start()
        defer { runtime.stop() }
        transport.onConnection?(true)
        eventually("the trouble") { runtime.home.sync { statuses.last?.deviceTrouble != nil } }
        XCTAssertEqual(runtime.home.sync { statuses.last?.deviceTrouble }, "its firmware is older than this app's")
        XCTAssertNil(runtime.home.sync { statuses.last?.device })
        XCTAssertEqual(runtime.home.sync { statuses.last?.misfit }, "b00p-7f3a")
        XCTAssertEqual(runtime.home.sync { statuses.last?.connected }, true)
        runtime.home.sync { _ = runtime.harness.force(["react.face": "happy"], by: Runtime.forcedBy) }
        XCTAssertEqual(transport.dos, [], "no do")
        XCTAssertEqual(runtime.home.sync { self.recorded().last { $0.actionPhase == .end && $0.actionName == "react" }.map(Self.end) },
                       .failed("the device's firmware doesn't fit this app"))
        transport.onLine?(#"{"t":"ev","kind":"tap","did":"poked"}"#)
        runtime.home.sync {}
        XCTAssertFalse(runtime.home.sync { self.recorded().contains { $0.type == .poke } }, "its taps are left out")
        XCTAssertEqual(Set(transport.types()), ["hello", "state"], "the ask on connect, then only state")
        transport.onLine?(old)
        runtime.home.sync {}
        XCTAssertEqual(lines.all.filter { $0.hasPrefix("device link: b00p-7f3a firmware 0.3.1: ") }.count, 1, "whose it is, once")
        let saved = Lines()
        runtime.saveReport { saved.add($0?.path ?? "none") }
        eventually("the report") { !saved.all.isEmpty }
        let about = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: saved.all[0])
            .appendingPathComponent("about.json"))) as? [String: Any])
        XCTAssertEqual(about["device_trouble"] as? String, DeviceLink.Trouble.tooOld.description)
        XCTAssertEqual(about["connected"] as? Bool, true)
    }

    /// The rule: `running` is in the state directory from `start` to
    /// `stop`, so a run that stopped leaves none and the next launch has no
    /// notice, and one still there (a crash, or a kill) makes the next
    /// launch say so until the notice is closed.
    func testALaunchAfterACrashSaysSo() throws {
        let marker = dir.appendingPathComponent(Runtime.runningFile)
        var runtime: Runtime? = try makeRuntime(FakeTransport())
        let options = runtime!.options
        try runtime!.start()
        XCTAssertTrue(FileManager.default.fileExists(atPath: marker.path), "running while it runs")
        runtime!.stop()
        runtime!.home.sync {}
        runtime = nil
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path), "gone once it stopped")

        var clean: Runtime? = try Runtime(options)
        XCTAssertEqual(clean!.home.sync { clean!.uncleanExit }, false)
        clean = nil

        // A run that never stopped.
        FileManager.default.createFile(atPath: marker.path, contents: nil)
        let crashed = try Runtime(options)
        var statuses: [Runtime.Status] = []  // on `home`
        crashed.onChange = { statuses.append($0) }
        try crashed.start()
        defer { crashed.stop() }
        eventually("a status") { crashed.home.sync { !statuses.isEmpty } }
        XCTAssertEqual(crashed.home.sync { statuses.last?.uncleanExit }, true)
        crashed.dismissUncleanExit()
        eventually("dismissed") { crashed.home.sync { statuses.last?.uncleanExit == false } }
    }

    /// A start that fails (the hook socket can't listen) leaves no
    /// `running`: the next launch isn't told Boop crashed.
    func testAStartThatFailsIsntACrash() throws {
        var options = try options(FakeTransport())
        options.socketPath = "/tmp/" + String(repeating: "x", count: 120) + ".sock"  // past a socket path's 103 bytes
        let runtime = try Runtime(options)
        try XCTAssertThrowsError(try runtime.start())
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent(Runtime.runningFile).path))
    }

    /// A runtime whose start failed lets go of the folder's lock once it's
    /// dropped, so the popover's "Try again" can open the folder again.
    func testAFailedStartFreesTheLockForTryAgain() throws {
        var options = try options(FakeTransport())
        options.socketPath = "/tmp/" + String(repeating: "x", count: 120) + ".sock"
        weak var failed: Runtime?
        try autoreleasepool {
            let runtime = try Runtime(options)
            failed = runtime
            try XCTAssertThrowsError(try runtime.start())
        }
        XCTAssertNil(failed, "a runtime that failed to start is still held")
        options.socketPath = socketPath
        _ = try Runtime(options)  // throws `locked` if the failed one still held it
    }

    /// A bug report copies the newest of macOS's crash reports for Boop
    /// from the last `reportCrashDays`, at most `reportCrashes` of them,
    /// and no other app's, and says what ran on which Mac.
    func testABugReportKeepsBoopsRecentCrashReports() throws {
        let crashes = dir.appendingPathComponent("DiagnosticReports")
        try FileManager.default.createDirectory(at: crashes, withIntermediateDirectories: true)
        let now = Date()
        func report(_ name: String, daysAgo: Double) throws {
            let url = crashes.appendingPathComponent(name)
            try Data("{}".utf8).write(to: url)
            try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-daysAgo * 86_400)], ofItemAtPath: url.path)
        }
        try report("Boop-2026-10-22-010000.ips", daysAgo: 0.1)
        try report("Boop-2026-10-21-010000.ips", daysAgo: 1)
        try report("Boop-2026-10-20-010000.ips", daysAgo: 2)
        try report("Boop-2026-10-19-010000.ips", daysAgo: 3)  // the fourth: left out
        try report("Boop-2026-10-01-010000.ips", daysAgo: 21)  // too old
        try report("Safari-2026-10-22-010000.ips", daysAgo: 0.1)  // another app's
        var options = try options(FakeTransport())
        options.crashReports = crashes
        let runtime = try Runtime(options)
        let saved = Lines()
        runtime.saveReport { saved.add($0?.path ?? "none") }
        eventually("the report") { !saved.all.isEmpty }
        let folder = URL(fileURLWithPath: saved.all[0])
        let copied = try FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent("crashes").path).sorted()
        XCTAssertEqual(copied, ["Boop-2026-10-20-010000.ips", "Boop-2026-10-21-010000.ips", "Boop-2026-10-22-010000.ips"])
        let about = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("about.json"))) as? [String: Any])
        XCTAssertEqual(about["crashes"] as? Int, 3)
        XCTAssertEqual(about["build"] as? String, "dev")
        XCTAssertEqual(about["macos"] as? String, AboutThisMac.macOS)
        XCTAssertNotNil(about["mac"] as? String)
        XCTAssertEqual(about["unclean_exit"] as? Bool, false)
    }

    /// The rule: over Bluetooth, the first board that fits and is tapped
    /// (onboarding's pairing tap, or any later, its screen or its button)
    /// is the one Boop takes from then on: it's saved, and the transport
    /// narrowed to its advertised name. Its hello alone remembers nothing,
    /// since any board in range says one. Another board's tap later
    /// changes nothing. Forgetting it saves none, and widens the transport
    /// again. Over anything but Bluetooth nothing is remembered.
    func testBoopRemembersTheFirstBoardTappedOverBluetoothUntilForgotten() throws {
        let transport = FakeTransport()
        transport.name = "ble"
        var options = try options(transport)
        let chosen = Lines()
        options.chooseBoard = { chosen.add($0 ?? "any") }
        let runtime = try Runtime(options)
        var statuses: [Runtime.Status] = []  // on `home`
        runtime.onChange = { statuses.append($0) }
        runtime.home.sync {
            runtime.connection(true)
            runtime.device(FakeTransport.hello)
        }
        XCTAssertNil(AppSettings.load(from: dir).board, "a hello isn't enough")
        XCTAssertEqual(chosen.all, [])
        runtime.home.sync { runtime.device(Self.press) }
        XCTAssertEqual(AppSettings.load(from: dir).board, "b00p-54fe")
        XCTAssertEqual(chosen.all, ["Boop-54FE"])
        eventually("the board") { runtime.home.sync { statuses.last?.board == "b00p-54fe" } }
        runtime.home.sync {
            runtime.device(FakeTransport.hello.replacingOccurrences(of: "b00p-54fe", with: "b00p-0001"))
            runtime.device(Self.tap)
        }
        XCTAssertEqual(AppSettings.load(from: dir).board, "b00p-54fe", "the first one stays")
        XCTAssertEqual(chosen.all, ["Boop-54FE"])
        runtime.forgetBoard()
        runtime.home.sync {}
        XCTAssertNil(AppSettings.load(from: dir).board)
        XCTAssertEqual(chosen.all, ["Boop-54FE", "any"])
        eventually("no board") { runtime.home.sync { statuses.last != nil && statuses.last?.board == nil } }
    }

    func testNothingIsRememberedOverUSB() throws {
        var options = try options(FakeTransport())
        let chosen = Lines()
        options.chooseBoard = { chosen.add($0 ?? "any") }
        let runtime = try Runtime(options)
        runtime.home.sync {
            runtime.connection(true)
            runtime.device(FakeTransport.hello)
            runtime.device(Self.tap)
        }
        XCTAssertNil(AppSettings.load(from: dir).board)
        XCTAssertEqual(chosen.all, [])
    }

    /// A tap on the screen, and a press of BOOT, as the board says them.
    static let tap = #"{"t":"ev","kind":"tap","did":"poked"}"#
    static let press = #"{"t":"ev","kind":"tap","did":"poked","data":{"src":"button"}}"#

    /// The rule: a running Boop's report carries what the person wrote
    /// and what Boop keeps: its memory, its kept values, a list of its
    /// folder, and which board it has.
    func testABugReportCarriesTheNoteAndWhatBoopKeeps() throws {
        let transport = FakeTransport()
        let runtime = try makeRuntime(transport)
        try runtime.start()
        defer { runtime.stop() }
        connect(transport, runtime)
        let saved = Lines()
        runtime.saveReport(note: "The face froze", contact: "Sam") { saved.add($0?.path ?? "none") }
        eventually("the report") { !saved.all.isEmpty }
        let report = URL(fileURLWithPath: saved.all[0])
        let about = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: report.appendingPathComponent("about.json"))) as? [String: Any])
        XCTAssertEqual(about["note"] as? String, "The face froze")
        XCTAssertEqual(about["contact"] as? String, "Sam")
        XCTAssertEqual(about["running"] as? Bool, true)
        XCTAssertEqual(about["report"] as? Int, 2)
        XCTAssertEqual(about["connected"] as? Bool, true)
        XCTAssertNotNil(about["firmware"] as? String)
        XCTAssertNotNil(about["utc_offset"] as? Int)
        try XCTAssertEqual(String(contentsOf: report.appendingPathComponent(Runtime.reportNoteFile), encoding: .utf8), "The face froze\n\nSam\n")
        let fm = FileManager.default
        for name in [MemoryStore.longTermFile, "values.json", "files.txt", DebugLog.fileName] {
            XCTAssertTrue(fm.fileExists(atPath: report.appendingPathComponent(name).path), name)
        }
        try XCTAssertTrue(String(contentsOf: report.appendingPathComponent("files.txt"), encoding: .utf8).contains("\t\(KeyValueStore.fileName)\n"))
    }

    /// The rule: bug-reports/ keeps the newest `reportsKept` reports;
    /// saving one more deletes the oldest past that.
    func testBugReportsAreCappedAtTheNewest() throws {
        let reports = dir.appendingPathComponent(Runtime.reportsDir)
        // 21 old ones, named as saveReport names them, a second in one second among them.
        var names = (1...20).map { String(format: "2026-01-01-0000%02d", $0) }
        names.insert("2026-01-01-000001.2", at: 1)
        for name in names { try FileManager.default.createDirectory(at: reports.appendingPathComponent(name), withIntermediateDirectories: true) }
        let runtime = try makeRuntime(FakeTransport())
        let saved = Lines()
        runtime.saveReport { saved.add($0?.lastPathComponent ?? "none") }
        eventually("the report") { !saved.all.isEmpty }
        let kept = try FileManager.default.contentsOfDirectory(atPath: reports.path)
        XCTAssertEqual(kept.count, Runtime.reportsKept)
        XCTAssertTrue(kept.contains(saved.all[0]), "the new one stays")
        XCTAssertFalse(kept.contains("2026-01-01-000001"), "the oldest goes")
        XCTAssertFalse(kept.contains("2026-01-01-000001.2"))
        XCTAssertTrue(kept.contains("2026-01-01-000002"), "the third oldest stays: 21 old and the new one, 20 kept")
    }

    /// Onboarding listens to the runtime: a tap on the board, saying
    /// whether it was the screen or BOOT, what push-to-talk heard, words
    /// or nothing, and the first agent hook that becomes an event; and it
    /// greets on the board with a rule's reaction: the found board's
    /// beckon holding up "Tap me!", waking, and a celebration.
    func testOnboardingHearsTapsTalkAndHooksAndGreetsOnTheBoard() throws {
        let transport = FakeTransport()
        // An ordinary day: on a holiday the hook, the day's first agent
        // event, would add the day's own greeting.
        var options = try options(transport)
        let started = Date(), day = Self.ordinaryDay
        options.wallClock = { Int64((day + Date().timeIntervalSince(started)) * 1000) }
        let runtime = try Runtime(options)
        let taps = Lines(), agents = Lines(), heard = Lines()
        runtime.onTap = { button, _ in taps.add(button ? "button" : "screen") }
        runtime.onAgentHook = { agents.add($0) }
        runtime.onHeard = { heard.add($0 ?? "nothing") }
        try runtime.start()
        defer { runtime.stop() }
        eventually("first state on start") { transport.types().contains("state") }
        connect(transport, runtime)
        transport.onLine?(Self.tap)
        transport.onLine?(Self.press)
        eventually("the tap and the press") { taps.all == ["screen", "button"] }
        // With no Mac mic (onListen unset), BOOT's push-to-talk hears nothing.
        transport.onLine?(#"{"t":"ev","kind":"talk_on","did":"listening"}"#)
        transport.onLine?(#"{"t":"ev","kind":"talk_off"}"#)
        eventually("nothing heard") { heard.all == ["nothing"] }
        runtime.said("hi Boop")
        eventually("the words") { heard.all == ["nothing", "hi Boop"] }
        XCTAssertTrue(HookSocket.send(hook("UserPromptSubmit"), to: socketPath))
        eventually("the hook") { agents.all == ["claude"] }
        runtime.greet(.beckon)
        runtime.greet(.wake)
        runtime.greet(.hello)
        eventually("all three greetings") {
            transport.dos("notice").count == 1 && transport.dos("wake_up").count == 1 && transport.dos("task_complete").count == 1
        }
        XCTAssertTrue(transport.dos("notice")[0].contains(#""sign":"Tap me!""#), "the found board holds up the sign the window names")
        XCTAssertTrue(transport.dos("task_complete")[0].contains(#""outcome":"success""#))
        // The first hook's finish stands out, held twice.
        XCTAssertTrue(transport.dos("task_complete")[0].contains(#""loops":2"#))
        let greetings = runtime.home.sync {
            runtime.harness.log.events.filter { $0.kind == Event.did && $0["by"]?.string == "rule" && $0.about == nil }.map(\.action)
        }
        XCTAssertEqual(greetings, ["notice", "wake_up", "task_complete"], "in the transcript, as the rules' reactions are")
    }

    /// settings.json has two writers: onboarding's window saves its act
    /// straight there while the runtime runs, and the runtime saves its
    /// own settings on its queue. Each reads the file, changes its part
    /// and writes it back, so neither undoes the other's change.
    func testOnboardingsSaveAndTheRuntimesKeepEachOther() throws {
        let runtime = try makeRuntime(FakeTransport())
        try runtime.start()
        defer { runtime.stop() }
        try Onboarding.save(.agents, stateDir: dir)
        runtime.setVolume(3)
        runtime.home.sync {}
        XCTAssertEqual(AppSettings.load(from: dir).onboarding, .agents, "the runtime's save keeps onboarding's")
        XCTAssertEqual(AppSettings.load(from: dir).volume, 3)
        try Onboarding.save(nil, stateDir: dir)
        XCTAssertNil(AppSettings.load(from: dir).onboarding)
        XCTAssertEqual(AppSettings.load(from: dir).volume, 3, "and onboarding's keeps the runtime's")
    }

    /// A device that doesn't see the link drop still counts the app as
    /// there, and says no `hello` unasked (linkkit/device's kit): an app
    /// relaunched within 30 s over USB, the socket's write timeout or
    /// Settings' Reconnect, or a relaunched app taking over the Bluetooth
    /// link macOS kept. The link asks for one on every connect, so the
    /// reactions go out at once, not only after the device's next hello,
    /// up to 60 s later.
    func testAReconnectTheDeviceDidntSeeStillGetsItsHello() throws {
        let transport = FakeTransport()
        transport.seesDrops = false
        var options = try options(transport)
        let clock = VirtualClock(harnessT0)
        options.clock = { clock.now }
        let runtime = try Runtime(options)
        try runtime.start()
        defer { runtime.stop() }
        func connection(_ up: Bool) {
            transport.onConnection?(up)
            runtime.home.sync {}
            runtime.home.sync {}
        }
        connection(true)
        XCTAssertNotNil(runtime.home.sync { runtime.link.hello })
        connection(false)
        XCTAssertNil(runtime.home.sync { runtime.link.hello })
        clock.now += 1000
        connection(true)
        XCTAssertEqual(runtime.home.sync { runtime.link.hello?.id }, "b00p-54fe", "asked, and answered")
        let before = transport.dos.count
        runtime.home.sync { _ = runtime.harness.force(["react.face": "happy"], by: Runtime.forcedBy) }
        XCTAssertEqual(transport.dos.count, before + 1, "the reaction goes out")
        XCTAssertEqual(transport.sent.filter { $0 == Wire.hello }.count, 2, "one ask a connect")
    }

    /// An event that wakes the brain gets a pass;
    /// the answers become a reaction on the device, and the mood output's
    /// change reaches the transcript, the device's state, and the next
    /// pass's MOOD.
    func testAPassMumblesAndChangesTheMood() throws {
        try requireVoice()
        let transport = FakeTransport()
        let lines = DebugLines()
        var options = try options(transport, brain: ScriptedBrain(id: "scripted", always: [
            "mood": Answer(choice: "focused", probabilities: ["focused": 0.7]),
            "react.face": Answer(choice: "grumpy", probabilities: ["grumpy": 0.6]),
        ]))
        options.debug = true
        options.log = { line in lines.lock.withLock { lines.log.append(line) } }
        let runtime = try Runtime(options)
        var statuses: [Runtime.Status] = []  // on `home`
        runtime.onChange = { statuses.append($0) }
        try runtime.start()
        defer { runtime.stop() }
        connect(transport, runtime)
        eventually("the brain") { runtime.home.sync { statuses.last?.brain == "scripted" } }
        XCTAssertTrue(HookSocket.send(hook("UserPromptSubmit", prompt: "go"), to: socketPath))
        eventually("a mumble") { transport.dos("react").contains { $0.contains(#""say":"#) } }
        eventually("focused") { runtime.home.sync { runtime.moodNow == "focused" } }
        eventually("the device hears it") { transport.sent.contains { $0.hasPrefix(#"{"t":"state""#) && $0.contains(#""mood":"focused""#) } }
        XCTAssertTrue(runtime.home.sync { runtime.harness.log.events.contains { $0.action == MoodOutput.outputName && $0["to"] == "focused" } },
                      "the mood is its latest change in the log")
        eventually("the log line") { lines.lock.withLock { lines.log.contains { $0.hasPrefix("brain prompt ") && $0.hasSuffix("→ mood, react") } } }
        XCTAssertTrue(HookSocket.send(hook("Stop"), to: socketPath))
        let debugLog = dir.appendingPathComponent(DebugLog.fileName)
        func logged(_ kind: String) -> [Substring] {
            ((try? String(contentsOf: debugLog, encoding: .utf8)) ?? "").split(separator: "\n").filter { $0.hasPrefix("{\"\(kind)\":") }
        }
        func passes() -> [Substring] { logged("pass") }
        eventually("the second pass") { passes().count == 2 }
        // The state's head is logged again only when it changes.
        let heads = logged("head")
        XCTAssertEqual(heads.count, 2)
        // A mood file's first line, after its MOOD heading.
        func opening(_ mood: String) -> String { String(Self.steering.mood(mood).split(separator: "\n")[1].prefix(24)) }
        XCTAssertTrue(heads[0].contains(opening("calm")), "the first pass read calm")
        XCTAssertTrue(heads[1].contains(opening("focused")), "the next reads the new mood's file")
        XCTAssertTrue(passes()[1].contains("\(Self.name) had a grumpy moment (small)."), "HISTORY shows what the outputs did")
        XCTAssertFalse(lines.lock.withLock { lines.log.contains { $0.contains("PERSONALITY") } }, "the state stays out of boop.log")
    }

    /// A bug report, debug mode or not, holds this
    /// launch's debug lines (the passes' states included), the log's end,
    /// the settings, and the status, the mood included, in `about.json`.
    func testABugReportKeepsEverythingOutsideDebugMode() throws {
        let transport = FakeTransport()
        let runtime = try Runtime(options(transport, brain: ScriptedBrain(id: "scripted", always: [
            "react.face": Answer(choice: "grumpy", probabilities: ["grumpy": 1]),
        ])))
        try Data("an old line\n".utf8).write(to: dir.appendingPathComponent("boop.log"))
        var statuses: [Runtime.Status] = []  // on `home`
        runtime.onChange = { statuses.append($0) }
        try runtime.start()
        defer { runtime.stop() }
        connect(transport, runtime)
        eventually("the brain") { runtime.home.sync { statuses.last?.brain == "scripted" } }
        XCTAssertTrue(HookSocket.send(hook("UserPromptSubmit", prompt: "go"), to: socketPath))
        eventually("a mumble") { transport.dos("react").contains { $0.contains(#""say":"#) } }
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent(DebugLog.fileName).path),
                       "no debug.jsonl outside debug mode")
        let saved = Lines()
        runtime.saveReport { saved.add($0?.path ?? "none") }
        eventually("the report") { !saved.all.isEmpty }
        let report = URL(fileURLWithPath: saved.all[0])
        XCTAssertEqual(report.deletingLastPathComponent().lastPathComponent, Runtime.reportsDir)
        let lines = try String(contentsOf: report.appendingPathComponent(DebugLog.fileName), encoding: .utf8).split(separator: "\n")
        XCTAssertTrue(lines[0].hasPrefix(#"{"questions":"#), "the questions first")
        XCTAssertTrue(lines.contains { $0.hasPrefix(#"{"head":"#) && $0.contains("PERSONALITY") }, "the state's head")
        XCTAssertTrue(lines.contains { $0.hasPrefix(#"{"pass":"#) && $0.contains("HISTORY (") }, "a pass with the rest of its state")
        XCTAssertTrue(lines.contains { $0.hasPrefix(#"{"sent":"#) }, "the lines sent to the device")
        XCTAssertTrue(lines.contains { $0.hasPrefix(#"{"status":"#) }, "the status")
        try XCTAssertEqual(String(contentsOf: report.appendingPathComponent("boop.log"), encoding: .utf8), "an old line\n")
        let about = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: report.appendingPathComponent("about.json"))) as? [String: Any])
        XCTAssertEqual(about["brain"] as? String, "scripted")
        XCTAssertEqual(about["connected"] as? Bool, true)
    }

    /// Each report gets a new folder even when
    /// the wall clock hasn't advanced. Earlier files remain a consistent
    /// snapshot of the settings and logs saved at that time.
    func testBugReportsInTheSameSecondKeepSeparateFiles() throws {
        var options = try options(nil)
        options.wallClock = { harnessT0 }
        let runtime = try Runtime(options)
        let saved = Lines()
        for volume in [3, 9, 6] {
            var settings = AppSettings()
            settings.volume = volume
            try settings.save(to: dir)
            try Data("volume \(volume)\n".utf8).write(to: dir.appendingPathComponent("boop.log"))
            runtime.saveReport { saved.add($0?.path ?? "none") }
            runtime.home.sync {}
        }
        XCTAssertEqual(Set(saved.all).count, 3)
        for (path, volume) in zip(saved.all, [3, 9, 6]) {
            let report = URL(fileURLWithPath: path)
            XCTAssertEqual(AppSettings.load(from: report).volume, volume)
            try XCTAssertEqual(String(contentsOf: report.appendingPathComponent("boop.log"), encoding: .utf8), "volume \(volume)\n")
        }
    }

    /// The report's lines are capped at
    /// `DebugLog.Recent.maxBytes`, the oldest let go first, and kept as
    /// their bytes alone, with at most an eighth more let go but not yet
    /// dropped. The launch's `questions` line and the latest `head` line
    /// let go still start the report.
    func testRecentLinesAreCapped() throws {
        let recent = DebugLog.Recent()
        XCTAssertEqual(DebugLog.Recent.maxBytes, 8 << 20)
        recent.add(#"{"questions":[],"received_at_ms":1}"#)
        recent.add(DebugLog.head("old", at: 2))
        recent.add(DebugLog.head("new", at: 3))
        for n in 0..<(DebugLog.Recent.maxBytes / 1024 + 5000) { recent.add(String(format: "%07d", n) + String(repeating: "x", count: 1016)) }
        recent.add("last")
        let lines = recent.bytes.split(separator: 0x0A)
        XCTAssertEqual(lines.last.map { String(decoding: $0, as: UTF8.self) }, "last")
        XCTAssertLessThanOrEqual(recent.bytes.count, DebugLog.Recent.maxBytes)
        XCTAssertGreaterThan(lines.count, DebugLog.Recent.maxBytes / 1024 - 2)
        XCTAssertEqual(String(decoding: lines[1].prefix(7), as: UTF8.self), String(format: "%07d", Int(String(decoding: lines[0].prefix(7), as: UTF8.self))! + 1),
                       "whole lines, in order")
        XCTAssertLessThanOrEqual(recent.text.count, DebugLog.Recent.maxBytes / 8 * 9 + 1024)
        XCTAssertLessThanOrEqual(recent.text.capacity, DebugLog.Recent.maxBytes / 8 * 9 + (32 << 10), "its room was never grown")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("recent.jsonl")
        try Runtime.write(recent.pieces, to: url)
        let written = try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
        XCTAssertEqual(Array(written.prefix(2)), [#"{"questions":[],"received_at_ms":1}"#, #"{"head":"new","received_at_ms":3}"#])
        XCTAssertEqual(written.count, lines.count + 2)
    }

    /// Debug mode logs every hook with what it became
    /// and every line to the device, starts debug.jsonl afresh with every
    /// entry (keeping the last launch's as debug.1.jsonl), and prints them
    /// readably, but Jev's state stays out of boop.log.
    func testDebugModePrintsEverythingAndStartsItsLogAfresh() throws {
        let lines = DebugLines()
        var options = try options(FakeTransport())
        let debugLog = dir.appendingPathComponent(DebugLog.fileName)
        try Data("{\"seq\":1}\n".utf8).write(to: debugLog)
        func file() -> Int? { (try? FileManager.default.attributesOfItem(atPath: debugLog.path))?[.systemFileNumber] as? Int }
        let lastLaunch = try XCTUnwrap(file())
        options.debug = true
        options.log = { line in lines.lock.withLock { lines.log.append(line) } }
        options.debugPrint = { line in lines.lock.withLock { lines.printed.append(line) } }
        let runtime = try Runtime(options)
        try runtime.start()
        defer { runtime.stop() }
        let fresh = try String(contentsOf: debugLog, encoding: .utf8)
        XCTAssertTrue(fresh.hasPrefix(#"{"questions":"#) && !fresh.contains(#"{"seq":1}"#),
                      "each launch starts afresh, with the questions first")
        XCTAssertEqual(file(), lastLaunch, "in place, so the dashboard following it sees it start again")
        try XCTAssertEqual(String(contentsOf: DebugLog.kept(1, of: debugLog), encoding: .utf8), "{\"seq\":1}\n",
                       "the last launch's lines are kept as debug.1.jsonl")

        XCTAssertTrue(HookSocket.send(hook("SessionStart"), to: socketPath))
        XCTAssertTrue(HookSocket.send(hook("PreToolUse", tool: "Bash"), to: socketPath))
        eventually("the brain") { runtime.home.sync { runtime.harness.brain != nil } }
        XCTAssertTrue(HookSocket.send(hook("UserPromptSubmit", prompt: "go"), to: socketPath))
        eventually("the pass in debug.jsonl") {
            self.debugLines().contains {
                let e = $0["event"] as? [String: Any]
                return e?["kind"] as? String == "did" && (e?["data"] as? [String: Any])?["by"] as? String == "brain"
            }
        }
        let log = lines.lock.withLock { lines.log }
        let printed = lines.lock.withLock { lines.printed }
        XCTAssertTrue(log.contains("hook: claude SessionStart s1 → session start SessionStart claude s1"), "\(log)")
        XCTAssertTrue(log.contains("hook: claude PreToolUse s1 → tool start PreToolUse claude s1 · tool Bash"), "\(log)")
        XCTAssertTrue(log.contains { $0.hasPrefix("link rules → ") })
        XCTAssertFalse(log.contains { $0.contains("How to read HISTORY") }, "the state stays out of boop.log")
        XCTAssertTrue(printed.contains { $0.hasPrefix("▸ ") && $0.contains(" turn start (no pass): claude started turn 1") }, "\(printed)")
        XCTAssertTrue(printed.contains { $0.hasPrefix("▸ ") && $0.contains(" prompt: You asked claude") }, "\(printed)")
        let pass = try XCTUnwrap(printed.first { $0.hasPrefix("  pass scripted") })
        XCTAssertTrue(pass.contains("react.face excited 1.00"), pass)
        XCTAssertTrue(pass.contains("    │ You are the mind of \(creature)"), "the first state in full")
        let started = try XCTUnwrap(printed.first { $0.hasPrefix("  … react: \(Self.name) had an excited moment (small)") }, "\(printed)")
        XCTAssertFalse(started.contains("said"), "a prompt is no skit: in silence")
        XCTAssertTrue(printed.contains { $0.hasPrefix("  ✗ react (") && $0.hasSuffix(") didn't happen: no device connected") },
                      "the fake device never connected: \(printed)")
        let p = try XCTUnwrap(debugLines().compactMap { $0["pass"] as? [String: Any] }.first)
        XCTAssertTrue(["HISTORY (", "CONTEXT ("].contains { (p["state"] as? String)?.hasPrefix($0) == true }, "the pass's own part")
        XCTAssertTrue((debugLines().first { $0["head"] != nil }?["head"] as? String)?.hasPrefix("You are the mind of \(creature)") == true)
        XCTAssertEqual(p["questions"] as? [String], askedKeys)

        // A bug report in debug mode copies the file's lines: none are kept
        // in memory beside it.
        XCTAssertTrue(runtime.home.sync { runtime.recent.bytes.isEmpty })
        let saved = Lines()
        runtime.saveReport { saved.add($0?.path ?? "none") }
        eventually("the report") { !saved.all.isEmpty }
        let copied = try String(contentsOf: URL(fileURLWithPath: saved.all[0]).appendingPathComponent(DebugLog.fileName), encoding: .utf8)
        XCTAssertTrue(copied.hasPrefix(#"{"questions":"#) && copied.contains(#""pass":"#), copied)
        let whole = try String(contentsOf: debugLog, encoding: .utf8)
        XCTAssertTrue(whole.hasPrefix(copied))
        let short = dir.appendingPathComponent("lines.jsonl")
        try Data("one\ntwo\nthree\n".utf8).write(to: short)
        XCTAssertEqual(Runtime.end(of: short, bytes: 8), Data("three\n".utf8), "the end of a longer file starts at a line")
        XCTAssertEqual(Runtime.end(of: short, bytes: 14), Data("one\ntwo\nthree\n".utf8))
        XCTAssertNil(Runtime.end(of: dir.appendingPathComponent("none"), bytes: 8))
        // A longer launch's report starts with its questions line and the
        // head in force where its lines start, as `recent`'s does.
        let big = dir.appendingPathComponent("big.jsonl")
        let questions = #"{"questions":[],"received_at_ms":1}"# + "\n", head = DebugLog.head("new", at: 3) + "\n"
        try Data((questions + DebugLog.head("old", at: 2) + "\n" + head
                  + String(repeating: String(repeating: "x", count: 1023) + "\n", count: DebugLog.Recent.maxBytes / 1024 + 10)).utf8).write(to: big)
        let pieces = Runtime.debugLines(big)
        XCTAssertEqual(pieces.map { String(decoding: $0.prefix(40), as: UTF8.self) }, [questions, head, String(repeating: "x", count: 40)])
        XCTAssertEqual(pieces[2].count, DebugLog.Recent.maxBytes / 1024 * 1024)
        XCTAssertEqual(Runtime.debugLines(short).count, 1, "all of a short file, as it is")
    }

    /// The questions line is debug.jsonl's first
    /// even when the launch ends a reaction the last one left in progress,
    /// so `boopctl day` doesn't count those ends as a launch of their own.
    func testTheQuestionsComeFirstWhenALaunchEndsWhatTheLastLeftOpen() throws {
        var options = try options(FakeTransport())
        options.debug = true
        let now = options.clock()
        let last = Pipeline(core: Core(config: .init()), view: TranscriptView(),
                            transcript: Transcript.log(folder: dir.appendingPathComponent(Transcript.folderName)))
        let line = HookLine(agent: "claude", hook: "UserPromptSubmit", session: "s1", cwd: "/tmp/jetpack", ts: now - 1000)
        let prompt = try XCTUnwrap(last.agent(XCTUnwrap(Adapter.event(from: line, receivedAt: now - 1000))).recorded.first)
        last.record(Event.action(at: now - 900, phase: .start, name: "react",
                          data: ["for": .int(Int64(prompt.seq)), "by": "brain", "ok": true, "message": "Boop smiled."]))
        let runtime = try Runtime(options)
        try runtime.start()
        defer { runtime.stop() }
        let lines = debugLines()
        XCTAssertNotNil(lines.first?["questions"], "\(lines.first ?? [:])")
        let end = try XCTUnwrap(lines.compactMap { ($0["event"] as? [String: Any]).flatMap(Event.init(json:)) }.first)
        XCTAssertEqual(end.data["why"], .string(Harness.restarted))
    }

    /// Transcript files older than 14 days go at
    /// each new day, not only at launch, for an app left running for weeks.
    /// The day the app opened isn't a new day: its launch pruned already.
    func testANewDayDeletesTranscriptFilesPastFourteenDays() throws {
        var options = try options(nil)
        let clock = VirtualClock(harnessT0)
        options.clock = { clock.now }
        options.wallClock = { clock.now }
        let runtime = try Runtime(options)
        let folder = dir.appendingPathComponent(Transcript.folderName)
        let time = LocalTime()
        func file(_ daysAgo: Int64) -> URL { folder.appendingPathComponent(time.day(clock.now - daysAgo * 86_400_000) + ".jsonl") }
        func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }
        func hook() {
            runtime.home.sync {
                runtime.hook(HookLine(agent: "claude", hook: "UserPromptSubmit", session: "s1", cwd: "/tmp/jetpack", ts: clock.now),
                             received: clock.now)
            }
        }
        let old = file(14), kept = file(12)
        try Data("{}\n".utf8).write(to: old)
        try Data("{}\n".utf8).write(to: kept)
        XCTAssertEqual(Transcript.keptDays, 14)
        hook()
        XCTAssertTrue(exists(old), "the day the app opened isn't a new day")
        clock.now += 86_400_000
        hook()
        XCTAssertFalse(exists(old), "past 14 days, today included")
        XCTAssertTrue(exists(kept))
    }

    /// The agent's to-do list reaches the transcript as its counts.
    func testToDoCountsReachTheTranscript() throws {
        var options = try options(nil)
        let clock = VirtualClock(harnessT0)
        options.clock = { clock.now }
        options.wallClock = { clock.now }
        let runtime = try Runtime(options)
        var line = HookLine(agent: "claude", hook: "PreToolUse", session: "s1", cwd: "/tmp/jetpack", tool: "TodoWrite", ts: clock.now)
        line.todosDone = 2
        line.todosTotal = 5
        runtime.home.sync { runtime.hook(line, received: clock.now) }
        let folder = dir.appendingPathComponent(Transcript.folderName)
        let kept = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .map { try String(contentsOf: $0, encoding: .utf8) }.joined()
        XCTAssertTrue(kept.contains(#""todos_done":2"#) && kept.contains(#""todos_total":5"#), kept)
    }

    /// The 10 s keepalive's `state`, the same as the
    /// last one sent, is in debug.jsonl (the dashboard's sign that the app
    /// is running) but not in boop.log, which names each change once.
    func testTheKeepaliveStaysOutOfBoopLog() throws {
        let lines = DebugLines()
        var options = try options(nil)
        let clock = VirtualClock(harnessT0)
        options.clock = { clock.now }
        options.debug = true
        options.log = { line in lines.lock.withLock { lines.log.append(line) } }
        let runtime = try Runtime(options)
        try runtime.start()
        defer { runtime.stop() }
        func states() -> (sent: Int, logged: Int) {
            (debugLines().filter { ($0["sent"] as? [String: Any])?["t"] as? String == "state" }.count,
             lines.lock.withLock { lines.log.filter { $0.hasPrefix(#"link rules → {"t":"state""#) }.count })
        }
        eventually("the first state") { runtime.home.sync { states().sent == 1 } }
        for _ in 0..<2 {
            clock.now += DeviceLink.keepaliveMs
            runtime.home.sync { runtime.tick() }
        }
        XCTAssertEqual(runtime.home.sync { states().sent }, 3)
        XCTAssertEqual(runtime.home.sync { states().logged }, 1)
    }

    /// Outside debug mode too, a `state` that changed only its pointer goes
    /// to the board and never to a bug report's lines: they keep no
    /// timeline of your mouse.
    func testABugReportKeepsNoTimelineOfThePointer() throws {
        let transport = FakeTransport()
        var options = try options(transport)
        let clock = VirtualClock(harnessT0)
        options.clock = { clock.now }
        options.wallClock = { clock.now }
        options.advance = { clock.now += $0 }
        let runtime = try Runtime(options)
        try runtime.start()
        defer { runtime.stop() }
        func dev(_ json: String) { runtime.home.sync { runtime.dev(Data(json.utf8)) } }
        func reported() -> Int {
            runtime.home.sync {
                String(decoding: runtime.recent.bytes, as: UTF8.self).split(separator: "\n")
                    .filter { $0.hasPrefix(#"{"sent":{"t":"state""#) }.count
            }
        }
        transport.onConnection?(true)
        eventually("connected") { runtime.home.sync { runtime.link.hello != nil } }
        dev(#"{"dev":"anchor","at":[0,500]}"#)
        dev(#"{"dev":"along","pointer":[700,500],"display":[0,0,1500,1000]}"#)
        dev(#"{"dev":"advance","ms":250}"#)
        let before = (reported(), transport.sent.count)
        for y in [100, 900, 300] {
            dev(#"{"dev":"along","pointer":[700,\#(y)]}"#)
            dev(#"{"dev":"advance","ms":250}"#)
        }
        let moved = transport.sent.dropFirst(before.1).filter { $0.hasPrefix(#"{"t":"state""#) && $0.contains(#""ptr":"#) }
        XCTAssertGreaterThanOrEqual(Set(moved).count, 3, "the board follows the pointer")
        XCTAssertEqual(reported(), before.0, "the report doesn't")
    }

    /// Each launch keeps the last one's lines as
    /// debug.1.jsonl and moves the older ones up, keeping 10 launches in
    /// all; an empty file (a launch that wrote nothing) isn't kept.
    func testDebugModeKeepsTheLastTenLaunches() throws {
        let debugLog = dir.appendingPathComponent(DebugLog.fileName)
        XCTAssertEqual(DebugLog.keptLaunches, 10)
        XCTAssertEqual(DebugLog.kept(3, of: debugLog).lastPathComponent, "debug.3.jsonl")
        func text(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for launch in 1...12 {
            try Data("launch \(launch)\n".utf8).write(to: debugLog)
            DebugLog.start(debugLog)
            XCTAssertEqual(text(debugLog), "", "launch \(launch) starts afresh")
        }
        for n in 1...10 { XCTAssertEqual(text(DebugLog.kept(n, of: debugLog)), "launch \(13 - n)\n", "debug.\(n).jsonl") }
        XCTAssertNil(text(DebugLog.kept(11, of: debugLog)), "the oldest is let go")
        DebugLog.start(debugLog)
        XCTAssertEqual(text(DebugLog.kept(1, of: debugLog)), "launch 12\n", "an empty file isn't kept")
    }

    /// The lines of this runtime's debug.jsonl, as JSON objects.
    func debugLines() -> [[String: Any]] {
        let text = (try? String(contentsOf: dir.appendingPathComponent(DebugLog.fileName), encoding: .utf8)) ?? ""
        return text.split(separator: "\n").compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
    }

    /// Every line `runtime`'s link sends from now on, with no transport
    /// too, beside the runtime's own `onSend`.
    func collectSent(_ runtime: Runtime) -> Lines {
        let lines = Lines()
        let emit = runtime.link.onSend
        runtime.link.onSend = { lines.add($0); emit?($0, $1) }
        return lines
    }

    /// Every event this runtime's transcript recorded, from its files: it
    /// keeps none in memory.
    func recorded() -> [Event] {
        let folder = dir.appendingPathComponent(Transcript.folderName)
        return ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted().flatMap { name in
            ((try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)) ?? "")
                .split(separator: "\n").compactMap { Event(jsonLine: $0) }
        }
    }

    /// The actions this runtime's debug.jsonl recorded, as events.
    func debugActions() -> [Event] {
        debugLines().compactMap { ($0["event"] as? [String: Any]).flatMap(Event.init(json:)) }.filter { $0.isAction }
    }

    var socketPath: String { dir.appendingPathComponent("boop.sock").path }

    func dev(_ json: String) {
        XCTAssertTrue(HookSocket.send(Data((json + "\n").utf8), to: socketPath))
    }

    /// A tap on the board while something needs you
    /// opens the waiting thread on the Mac, in its app; a click on a
    /// session in the popover opens that one. `{"dev":"tap"}` stands in for
    /// the board.
    func testATapOrAClickOpensTheThread() throws {
        let transport = FakeTransport()
        let runtime = try makeRuntime(transport)
        try runtime.start()
        defer { runtime.stop() }
        connect(transport, runtime)
        var ask = HookLine(agent: "claude", hook: "PermissionRequest", session: "s1", cwd: "/tmp/jetpack", tool: "Bash",
                           app: HostApp.claude, appSession: "local_7db5", ts: 1)
        XCTAssertTrue(HookSocket.send(ask.encoded(), to: socketPath))
        ask.agent = "codex"
        ask.session = "01a0e6fd-587d"
        ask.app = nil
        ask.appSession = nil
        XCTAssertTrue(HookSocket.send(ask.encoded(), to: socketPath))
        eventually("needs you") { runtime.home.sync { runtime.core.needsYouShowing } }
        transport.onLine?(#"{"t":"ev","kind":"tap","did":"poked"}"#)
        eventually("the oldest opened") { opened.all == ["claude://code/continue?session=local_7db5"] }
        dev(#"{"dev":"tap"}"#)
        eventually("the dev line taps too") { opened.all.count == 2 }
        let codex = try XCTUnwrap(runtime.home.sync { runtime.core.sessionList(at: runtime.options.clock()) }
            .first { $0.agent == "codex" }?.thread)
        runtime.openThread(codex)
        eventually("a click opens its own") { opened.all.last == "codex://threads/01a0e6fd-587d" }
    }

    /// The board's agents' drawer over the wire: opened (`ev drawer`
    /// `open`), the board's next state lists the sessions; a row picked
    /// (`pick`, its number) opens that session's thread, as the popover's
    /// row does.
    func testTheDrawerListsAndOpensOverTheWire() throws {
        let transport = FakeTransport()
        let runtime = try makeRuntime(transport)
        try runtime.start()
        defer { runtime.stop() }
        connect(transport, runtime)
        var start = HookLine(agent: "codex", hook: "UserPromptSubmit", session: "01a0e6fd-587d", cwd: "/tmp/jetpack", ts: 1)
        XCTAssertTrue(HookSocket.send(start.encoded(), to: socketPath))
        start.agent = "claude"
        start.session = "s1"
        start.app = HostApp.claude
        start.appSession = "local_7db5"
        XCTAssertTrue(HookSocket.send(start.encoded(), to: socketPath))
        eventually("two working") { runtime.home.sync { runtime.core.sessionList(at: runtime.options.clock()).count == 2 } }
        transport.onLine?(#"{"t":"ev","kind":"drawer","did":"open"}"#)
        eventually("the rows go to the board") {
            transport.sent.contains { $0.hasPrefix(#"{"t":"state""#) && $0.contains(#""list":[["#) }
        }
        let row = try XCTUnwrap(runtime.home.sync { runtime.core.snapshot(at: runtime.options.clock()).list }?
            .first { $0.agent == "codex" })
        transport.onLine?(#"{"t":"ev","kind":"drawer","did":"pick","data":{"id":\#(row.id)}}"#)
        eventually("its thread opens") { opened.all == ["codex://threads/01a0e6fd-587d"] }
        transport.onLine?(#"{"t":"ev","kind":"drawer","did":"closed"}"#)
        eventually("the rows stop") { runtime.home.sync { runtime.core.snapshot(at: runtime.options.clock()).list == nil } }
    }

    /// The board's taps on agents over the wire: `ev agent watch` with an
    /// agent's number makes the screen follow it, and its next state says
    /// so; `open` opens its thread, as a drawer's pick did, and onboarding's
    /// tour hears it. A number no agent has does nothing.
    func testTheBoardWatchesAndOpensAgentsOverTheWire() throws {
        let transport = FakeTransport()
        let runtime = try makeRuntime(transport)
        let drawer = Lines()
        runtime.onDrawer = { drawer.add($0) }
        try runtime.start()
        defer { runtime.stop() }
        connect(transport, runtime)
        var start = HookLine(agent: "codex", hook: "UserPromptSubmit", session: "01a0e6fd-587d", cwd: "/tmp/jetpack", ts: 1)
        XCTAssertTrue(HookSocket.send(start.encoded(), to: socketPath))
        start.agent = "claude"
        start.session = "s1"
        start.cwd = "/tmp/landing"
        start.app = HostApp.claude
        start.appSession = "local_7db5"
        XCTAssertTrue(HookSocket.send(start.encoded(), to: socketPath))
        eventually("two working") { runtime.home.sync { runtime.core.sessionList(at: runtime.options.clock()).count == 2 } }
        eventually("the claude one watched") { transport.sent.last { $0.hasPrefix(#"{"t":"state""#) }?.contains(#""who":"landing""#) == true }
        let codex = try XCTUnwrap(runtime.home.sync {
            runtime.core.sessions.values.first { $0.agent == .codex }.flatMap { runtime.core.rows[$0.key] }
        })
        transport.onLine?(#"{"t":"ev","kind":"agent","did":"watch","data":{"id":1999999999}}"#)
        transport.onLine?(#"{"t":"ev","kind":"agent","did":"watch","data":{"id":\#(codex)}}"#)
        eventually("the codex one watched") { transport.sent.last { $0.hasPrefix(#"{"t":"state""#) }?.contains(#""who":"jetpack""#) == true }
        transport.onLine?(#"{"t":"ev","kind":"agent","did":"open","data":{"id":1999999999}}"#)
        transport.onLine?(#"{"t":"ev","kind":"agent","did":"open","data":{"id":\#(codex)}}"#)
        eventually("its thread opens") { opened.all == ["codex://threads/01a0e6fd-587d"] }
        eventually("onboarding heard a thread opened") { drawer.all == ["pick"] }
    }

    /// Onboarding's tour over the wire: its cheer is a finish naming the
    /// thread, held twice, and a tap on it opens that thread and tells
    /// onboarding it was on a finish; the drawer opening and a row picked
    /// reach onboarding too, and shutting doesn't.
    func testOnboardingsCheerOpensItsThreadAndHearsTheDrawer() throws {
        let transport = FakeTransport()
        let runtime = try makeRuntime(transport)
        let taps = Lines(), drawer = Lines()
        runtime.onTap = { _, onFinish in taps.add(onFinish ? "finish" : "poke") }
        runtime.onDrawer = { drawer.add($0) }
        try runtime.start()
        defer { runtime.stop() }
        connect(transport, runtime)
        let thread = ThreadRef(agent: "claude", session: "s1", app: HostApp.claude, appSession: "local_7db5")
        runtime.cheer(Moment.Who(agent: "claude", thread: "jetpack", opens: thread))
        eventually("the cheer") { transport.dos("task_complete").count == 1 }
        let cheer = transport.dos("task_complete")[0]
        XCTAssertTrue(cheer.contains(#""who":{"agent":"claude","thread":"jetpack"}"#), cheer)
        XCTAssertTrue(cheer.contains(#""loops":2"#), cheer)
        transport.onLine?(#"{"t":"ev","kind":"tap","did":"dip","data":{"on":\#(FakeTransport.id(cheer))}}"#)
        eventually("its thread opened") { opened.all == ["claude://code/continue?session=local_7db5"] }
        eventually("onboarding heard a tap on a finish") { taps.all == ["finish"] }
        transport.onLine?(Self.tap)
        eventually("then a poke") { taps.all == ["finish", "poke"] }
        transport.onLine?(#"{"t":"ev","kind":"drawer","did":"open"}"#)
        transport.onLine?(#"{"t":"ev","kind":"drawer","did":"closed"}"#)
        transport.onLine?(#"{"t":"ev","kind":"drawer","did":"pick","data":{"id":7}}"#)
        eventually("the drawer, open and a pick") { drawer.all == ["open", "pick"] }
    }

    /// Debug mode also writes the
    /// dashboard's lines, with no `seq`: every output's questions first at
    /// launch, and again only when they change (not here: the scripted
    /// brain keeps the mood, whose options would change with it), every
    /// line sent to the device verbatim with who sent it (`brain` for the
    /// brain's reactions, `rule` for the rest), and a status line whenever
    /// the mood, brain, sessions or connection change.
    func testDebugModeWritesTheDashboardsLines() throws {
        let transport = FakeTransport()
        var options = try options(transport)
        options.debug = true
        let runtime = try Runtime(options)
        let sentLines = collectSent(runtime)
        try runtime.start()
        defer { runtime.stop() }
        connect(transport, runtime)
        eventually("the brain") { runtime.home.sync { runtime.harness.brain != nil } }
        XCTAssertTrue(HookSocket.send(hook("UserPromptSubmit", prompt: "go"), to: socketPath))
        eventually("a mumble") { runtime.home.sync { sentLines.all.contains { $0.contains(#""say":"#) } } }
        eventually("the brain's status") { debugLines().contains { ($0["status"] as? [String: Any])?["brain"] as? String == "scripted" } }
        // The status that lists the session is written a moment after the
        // brain's: on a slow machine the last one had none yet.
        eventually("the session's status") {
            debugLines().contains { !((($0["status"] as? [String: Any])?["sessions"] as? [[String: String]]) ?? []).isEmpty }
        }
        runtime.home.sync {}

        let text = try String(contentsOf: dir.appendingPathComponent(DebugLog.fileName), encoding: .utf8)
        let raw = text.split(separator: "\n").map(String.init)
        let lines = debugLines()
        let questions = try XCTUnwrap(lines.first?["questions"] as? [[String: Any]], "the questions come first")
        XCTAssertEqual(lines.filter { $0["questions"] != nil }.count, 1, "once: nothing changed them")
        XCTAssertEqual((questions[0]["options"] as? [[String: Any]])?.compactMap { $0["name"] as? String },
                       MoodOutput.options(from: "calm", mayMiss: false).map(\.name), "staying calm, then every other mood but lonely")
        XCTAssertEqual(questions.map { $0["key"] as? String }, askedKeys)
        XCTAssertEqual(questions.map { $0["action"] as? String }, askedKeys.map { $0 == "mood" ? "mood" : "react" })
        XCTAssertEqual(questions[1]["text"] as? String, "How should \(Self.name) react to NOW, if at all? A moment: it shows one emotion in this mood's way.")
        let none = try XCTUnwrap((questions[1]["options"] as? [[String: Any]])?.first)
        XCTAssertEqual(none["name"] as? String, "none")
        XCTAssertEqual(none["what"] as? String, "Stay quiet: most check-ins where nothing has happened; nothing in NOW is worth a moment, "
                       + "or HISTORY shows \(Self.name) still having the one it calls for, about the same thing (in progress).")
        XCTAssertEqual(none["not_for"] as? String, "Something new said to \(Self.name), which always gets a moment of its own, even while one plays; "
                       + "a turn that finished done or failed, which always gets a moment; "
                       + "or anything PERSONALITY reacts to that \(Self.name) isn't already doing.")
        XCTAssertTrue((questions[0]["options"] as? [[String: Any]])?.first?["not_for"] is NSNull)

        // Sent: every line the link sent, verbatim and in order, and by whom.
        let sentBy = raw.filter { $0.hasPrefix(#"{"sent":"#) }.map { line in
            let by = line.range(of: #",\"by\":\"(brain|rule)\",\"received_at_ms\":\d+\}$"#, options: .regularExpression)
            return (line: String(line[line.index(line.startIndex, offsetBy: #"{"sent":"#.count)..<(by?.lowerBound ?? line.endIndex)]),
                    by: by.map { String(line[$0]).contains(#""brain""#) ? "brain" : "rule" })
        }
        let sent = sentBy.map(\.line)
        XCTAssertEqual(sent, runtime.home.sync { sentLines.all })
        XCTAssertTrue(sent.contains { $0.hasPrefix(#"{"t":"state""#) } && sent.contains { $0.hasPrefix(#"{"t":"do""#) })
        // The scripted brain's reactions carry a mood; the rules' lines don't.
        for (line, by) in sentBy {
            XCTAssertEqual(by, line.hasPrefix(#"{"t":"do""#) && line.contains(#""mood":"#) ? "brain" : "rule", line)
        }
        XCTAssertTrue(sentBy.contains { $0.by == "brain" }, "the brain's reaction")

        // Status: only the facts the device lines and CONTEXT don't carry,
        // and only changes; the mood's reason once something moved it.
        let statuses = lines.compactMap { $0["status"] as? [String: Any] }
        XCTAssertFalse(statuses.isEmpty)
        XCTAssertEqual(Set(statuses[0].keys), ["brain", "sessions", "connected", "level", "xp", "today_xp", "today_cap"], "a state carries the mood")
        XCTAssertEqual(statuses[0]["today_xp"] as? Int, 0)
        XCTAssertEqual(statuses[0]["today_cap"] as? Int, 100)
        XCTAssertEqual(statuses.last?["brain"] as? String, "scripted")
        XCTAssertEqual(statuses.last?["connected"] as? Bool, true)
        let sessions = try XCTUnwrap(statuses.last?["sessions"] as? [[String: String]])
        XCTAssertEqual(sessions, [["agent": "claude", "project": "jetpack", "status": "working"]])
        for (a, b) in zip(statuses, statuses.dropFirst()) { XCTAssertFalse(NSDictionary(dictionary: a).isEqual(to: b), "only changes") }
        for line in lines where line["seq"] == nil {
            let extra: Set<String> = line["sent"] != nil ? ["received_at_ms", "by"] : ["received_at_ms"]
            XCTAssertEqual(Set(line.keys).subtracting(extra).count, 1, "one kind, and no seq: \(line)")
            XCTAssertNotNil(line["received_at_ms"] as? Int64)
        }
    }

    /// A second idle session reaches the device as its idle count, and
    /// debug.jsonl's `status`, which the dashboard counts idle sessions
    /// from, and the popover hear of it too.
    func testASecondIdleSessionReachesTheStatusAndTheDevice() throws {
        var options = try options(nil)
        options.debug = true
        let runtime = try Runtime(options)
        let sentLines = collectSent(runtime)
        try runtime.start()
        defer { runtime.stop() }
        func sessions() -> [[String: String]] {
            debugLines().compactMap { $0["status"] as? [String: Any] }.last?["sessions"] as? [[String: String]] ?? []
        }
        XCTAssertTrue(HookSocket.send(hook("SessionStart"), to: socketPath))
        eventually("the first session") { sessions().count == 1 }
        func states(_ lines: [String]) -> [String] { lines.filter { $0.hasPrefix(#"{"t":"state""#) } }
        let sent = runtime.home.sync { sentLines.all }
        XCTAssertTrue(states(sent).last?.contains(#""base":"idle""#) == true, "\(sent)")
        let second = HookLine(agent: "claude", hook: "SessionStart", session: "s2", cwd: "/tmp/notes",
                              ts: Int64(Date().timeIntervalSince1970 * 1000)).encoded()
        XCTAssertTrue(HookSocket.send(second, to: socketPath))
        eventually("the second session") { sessions().count == 2 }
        XCTAssertEqual(sessions().map { $0["status"] }, ["idle", "idle"])
        eventually("a state with both idle") { states(runtime.home.sync { sentLines.all }).last?.contains(#""idle":2"#) == true }
    }

    /// The mood lives only in the log: a change reaches the device in a
    /// `state` at once, as the mood output logs it, with no tick between
    /// (the runtime doesn't poll the log for it), and the core reads it
    /// from the log every time after.
    func testAMoodChangeReachesTheDeviceWithoutATick() throws {
        let transport = FakeTransport()
        let runtime = try makeRuntime(transport)
        func moods() -> [String] {
            transport.sent.compactMap { line in
                guard let o = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any], o["t"] as? String == "state"
                else { return nil }
                return o["mood"] as? String
            }
        }
        // Not started: no timer, so nothing ticks in this test but the first.
        runtime.home.sync {
            transport.start(onLine: { _ in }, onConnection: { _ in })
            transport.onConnection?(true)
            runtime.connection(true)
            runtime.run(runtime.core.tick(at: runtime.options.clock()))
        }
        XCTAssertEqual(moods().last, "calm")
        runtime.home.sync { runtime.forceMood("cross", by: Runtime.forcedBy) }
        XCTAssertEqual(moods().last, "annoyed", "the change's own state, in the face cross rests in")
        XCTAssertEqual(runtime.home.sync { runtime.core.snapshot(at: runtime.options.clock()).mood }, "annoyed")
    }

    /// The dashboard's dev lines. A forced pass needs no
    /// brain and reacts as Jev's would; a forced mood changes as Jev's
    /// does, device included; each is recorded for no event, by the
    /// dashboard.
    func testTheDashboardsDevLines() throws {
        try requireVoice()
        let transport = FakeTransport()
        var options = try options(transport, readJevKey: { _ in nil })
        options.debug = true
        let runtime = try Runtime(options)
        try runtime.start()
        defer { runtime.stop() }
        connect(transport, runtime)
        eventually("no brain") { runtime.home.sync { runtime.jevKey != nil } }
        XCTAssertTrue(HookSocket.send(hook("UserPromptSubmit", prompt: "go"), to: socketPath))

        dev(#"{"dev":"answer","answers":{"react.face":"grumpy"}}"#)
        eventually("a face with no brain") { transport.dos("react").contains { $0.contains(#""mood":"grumpy""#) } }
        dev(#"{"dev":"mood","mood":"grumpy"}"#)
        eventually("cross, the mood a grumpy face is of") { runtime.home.sync { runtime.moodNow == "cross" } }
        dev(#"{"dev":"mood","mood":"happy"}"#)
        eventually("happy, off the graph") { runtime.home.sync { runtime.moodNow == "happy" } }
        dev(#"{"dev":"answer","answers":{"mood":"proud"}}"#)
        eventually("proud, straight from happy") { runtime.home.sync { runtime.moodNow == "proud" } }

        let lines = debugLines()
        let pass = try XCTUnwrap(lines.compactMap { $0["pass"] as? [String: Any] }.first)
        XCTAssertTrue(pass["for"] is NSNull)
        XCTAssertEqual(pass["by"] as? String, "dashboard")
        XCTAssertEqual(pass["questions"] as? [String], ["react.face"])
        XCTAssertEqual((pass["answers"] as? [String: [String: Any]])?["react.face"]?["p"] as? [String: Double], ["grumpy": 1])
        let actions = debugActions().filter { $0.actionPhase != .end && $0["by"] == "dashboard" }
        let worked = try XCTUnwrap(actions.first?["message"]?.string)
        XCTAssertEqual(worked, "\(Self.name) had a grumpy moment (small).")
        XCTAssertEqual(actions.dropFirst().map { $0["message"]?.string }, ["\(Self.name)'s mood changed: calm → cross.",
                                                              "\(Self.name)'s mood changed: cross → happy.",
                                                              "\(Self.name)'s mood changed: happy → proud."])
        XCTAssertEqual(actions.map(\.actionName), ["react", "mood", "mood", "mood"])
        for action in actions { XCTAssertEqual(action["for"], .null) }
        let moods = lines.compactMap { ($0["sent"] as? [String: Any])?["mood"] as? String }
        XCTAssertEqual(moods.reduce(into: [String]()) { if $0.last != $1 { $0.append($1) } }, ["calm", "annoyed", "happy", "proud"],
                       "the device hears each change in a state")
        // One `questions` line, the launch's; a pass whose options differ
        // from it names the ones it asked, such as the mood's moves once it
        // has moved.
        XCTAssertEqual(lines.filter { $0["questions"] is [[String: Any]] }.count, 1, "once a launch")
        let passes = lines.compactMap { $0["pass"] as? [String: Any] }
        XCTAssertNil(passes[0]["options"], "the launch's options, calm's")
        let moved = try XCTUnwrap(passes.last?["options"] as? [String: [String]])
        XCTAssertEqual(moved, ["mood": MoodOutput.options(from: "happy", mayMiss: false).map(\.name)])
    }

    /// `{"dev":"dream_now"}`, the dashboard's `d`: Boop dreams now of
    /// everything since the last dream, the dream logged at once for the
    /// next coming back or touch to tell; with nothing new since, no dream.
    /// `{"dev":"dream_preview"}`, its `D`: one `dream_preview` line in
    /// debug.jsonl and nothing else. The status line carries what CONTEXT
    /// lacks: the XP, and today's against the ring (`Growth.perDay`).
    func testDreamingNowAndItsPreview() throws {
        let transport = FakeTransport()
        var options = try options(transport, readJevKey: { _ in nil })
        options.debug = true
        let runtime = try Runtime(options)
        try runtime.start()
        defer { runtime.stop() }
        connect(transport, runtime)
        XCTAssertTrue(HookSocket.send(hook("UserPromptSubmit"), to: socketPath))
        dev(#"{"dev":"tap"}"#)
        eventually("the tap read") { runtime.home.sync { runtime.remembers?.span?.new } == true }
        let dreams = { self.debugLines().compactMap { $0["event"] as? [String: Any] }.filter { $0["kind"] as? String == "dream" } }

        dev(#"{"dev":"dream_preview"}"#)
        eventually("the preview's line") { self.debugLines().contains { $0["dream_preview"] != nil } }
        let preview = try XCTUnwrap(debugLines().compactMap { $0["dream_preview"] as? [String: Any] }.last)
        XCTAssertNotNil(preview["dream"] as? [String: Any])
        XCTAssertEqual(dreams().count, 0, "the preview dreams nothing")
        XCTAssertTrue(runtime.home.sync { runtime.remembers?.span?.new } == true, "nor moves the checkpoint")

        dev(#"{"dev":"dream_now"}"#)
        eventually("the dream, logged at once") { dreams().count == 1 }
        let day = try XCTUnwrap((dreams().first?["data"] as? [String: Any])?["day"] as? String)
        XCTAssertEqual(runtime.home.sync { runtime.remembers?.dream?.day }, day)
        XCTAssertTrue(runtime.home.sync { runtime.remembers?.span?.new } == false, "the span starts again")
        dev(#"{"dev":"dream_now"}"#)
        dev(#"{"dev":"tap"}"#)
        eventually("the next touch tells it") {
            self.debugLines().contains { (($0["view"] as? [String: Any])?["facts"] as? [String: Any])?["dream_day"] as? String == day }
        }
        XCTAssertEqual(dreams().count, 1, "nothing new since: no second dream")
        XCTAssertFalse(runtime.home.sync { runtime.remembers?.dream?.told } == true, "no moment played it")

        let status = try XCTUnwrap(debugLines().compactMap { $0["status"] as? [String: Any] }.last)
        XCTAssertNotNil(status["xp"] as? Int)
        XCTAssertNotNil(status["today_xp"] as? Int)
        XCTAssertEqual(status["today_cap"] as? Int, 100, "the dashboard shows today against the ring")
    }

    /// DebugLog.status: the level, the XP, today's ring against its cap and
    /// the mood's reason, which the dashboard shows beside CONTEXT; a line
    /// only when something changed.
    func testTheStatusLineCarriesWhatContextLacks() throws {
        var status = Runtime.Status(name: "Pip", snapshot: StateSnapshot(doing: "idle", mood: "lonely", attn: nil, working: 0, vol: 6),
                                    sessions: [], connected: true, device: nil, brain: "jev", growth: Growth(xp: 1234, today: 18))
        status.moodReason = Narration(cause: "You came back after 26 hours away.")
        var last: String?
        let line = try XCTUnwrap(DebugLog.status(status, at: 5, last: &last))
        let o = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
        let fields = try XCTUnwrap(o["status"] as? [String: Any])
        XCTAssertEqual(fields["mood_reason"] as? String, "Pip is lonely. You came back after 26 hours away.")
        XCTAssertEqual(fields["xp"] as? Int, 1234)
        XCTAssertEqual(fields["level"] as? Int, 3)
        XCTAssertEqual(fields["today_xp"] as? Int, 18)
        XCTAssertEqual(fields["today_cap"] as? Int, 100)
        XCTAssertNil(DebugLog.status(status, at: 6, last: &last), "unchanged")
        status.growth = Growth(xp: 1235, today: 19)
        XCTAssertNotNil(DebugLog.status(status, at: 7, last: &last), "XP earned")
    }

    /// BOOT held and let go turns the mic on and off; with
    /// no mic (headless) it hears nothing, so `listening` ends at once with
    /// `stop_listening`, if nothing plays. What the mic heard is recorded
    /// and wakes the brain: a reaction is the reply, and a pass that reacts
    /// with none (a brain that answers nothing) ends `listening` too. The app's button tells the device to
    /// show it at once.
    func testWhatYouSayGetsAReplyOrEndsListening() throws {
        for (brain, replies) in [(ScriptedBrain.pipelineCheck, true), (ScriptedBrain { _, _ in [:] }, false)] {
            try? FileManager.default.removeItem(at: dir)
            let transport = FakeTransport()
            var options = try options(transport, brain: brain)
            options.debug = true
            let runtime = try Runtime(options)
            try runtime.start()
            connect(transport, runtime)
            eventually("the brain") { runtime.home.sync { runtime.pipeline.brain } }
            let stop = #","name":"stop_listening","play":"if_free"}"#
            transport.onLine?(#"{"t":"ev","kind":"talk_on","did":"listening"}"#)
            eventually("listening") { runtime.home.sync { runtime.core.listening?.by == .device } }
            transport.onLine?(#"{"t":"ev","kind":"talk_off"}"#)
            eventually("heard nothing") { transport.dos.contains { $0.hasSuffix(stop) } }
            XCTAssertEqual(runtime.home.sync { self.recorded().filter { $0.type == .said }.count }, 0)
            func listens() -> [String] {
                runtime.home.sync { self.recorded().filter { $0.type == .listen }.map { $0.kind + " " + ($0["why"]?.string ?? "") } }
            }
            XCTAssertEqual(listens(), ["listen_start ", "listen_wait released", "listen_end heard nothing"],
                           "each step in the transcript")

            let before = transport.sent.count
            dev(#"{"dev":"said","words":"are the tests passing?","by":"device"}"#)
            eventually("the pass") { self.debugLines().contains { ($0["pass"] as? [String: Any]) != nil } }
            runtime.home.sync {}
            let after = Array(transport.sent.dropFirst(before)).filter { $0.hasPrefix(#"{"t":"do""#) }
            if replies {
                XCTAssertEqual(after.count, 1, "\(after)")
                XCTAssertTrue(after.first?.contains(#""name":"react","play":"next","ttl":5000,"args":{"#) == true,
                              "the reaction is the reply")
                XCTAssertTrue(after.first?.contains(#""reply":"yes""#) == true, "with the reply the brain picked, its first: \(after)")
                XCTAssertTrue(after.first?.contains(#""say":"#) == true, "\(after)")
            } else {
                XCTAssertEqual(after.count, 1, "\(after)")
                XCTAssertTrue(after.first?.hasSuffix(stop) == true, "no reply: listening ends")
            }
            let talk = try XCTUnwrap(runtime.home.sync { self.recorded().last { $0.type == .said } })
            XCTAssertEqual(talk["words"], "are the tests passing?")
            XCTAssertEqual(listens().count, 3, "listening had ended: nothing more to record")

            dev(#"{"dev":"listen","on":true}"#)
            eventually("the app's button") { transport.dos.contains { $0.hasSuffix(#","name":"listening","play":"now"}"#) } }
            XCTAssertTrue(runtime.home.sync { runtime.core.listening?.by == .app })
            XCTAssertEqual(listens().last, "listen_start ")
            runtime.stop()
        }
    }

    /// A forced react keeps its own rules, so it's refused
    /// while something needs you, and the refusal is recorded.
    func testAForcedReactStillRefusesWhileSomethingNeedsYou() throws {
        let transport = FakeTransport()
        var options = try options(transport)
        options.debug = true
        let runtime = try Runtime(options)
        try runtime.start()
        defer { runtime.stop() }
        XCTAssertTrue(HookSocket.send(hook("PermissionRequest", tool: "Bash"), to: socketPath))
        eventually("needs you") { transport.sent.contains { $0.contains(#""attn":"#) } }
        dev(#"{"dev":"answer","answers":{"react.face":"happy"}}"#)
        eventually("the refusal") { self.debugActions().contains { $0["message"] == "something needs you" } }
        let action = try XCTUnwrap(debugActions().last { $0.actionName == "react" })
        XCTAssertEqual(action["ok"], false)
        XCTAssertFalse(transport.sent.contains { $0.contains(#""say":"#) })
    }

    /// Without `--debug` or `--headless` the socket takes no dev lines, so
    /// Boop.app can't be driven.
    func testDevLinesAreIgnoredWithoutThem() throws {
        let transport = FakeTransport()
        var options = try options(transport)
        options.devLines = false
        let runtime = try Runtime(options)
        try runtime.start()
        defer { runtime.stop() }
        dev(#"{"dev":"mood","mood":"grumpy"}"#)
        dev(#"{"dev":"answer","answers":{"react.face":"grumpy"}}"#)
        XCTAssertTrue(HookSocket.send(hook("UserPromptSubmit"), to: socketPath))
        eventually("the hook after them") { transport.sent.contains { $0.contains(#""base":"working""#) } }
        runtime.home.sync {}
        XCTAssertEqual(runtime.home.sync { runtime.moodNow }, "calm")
        XCTAssertFalse(transport.sent.contains { $0.contains("task_complete\"") })
        XCTAssertFalse(runtime.home.sync { runtime.harness.log.events.contains { $0.action == MoodOutput.outputName && $0["ok"]?.bool == true } })
    }

    /// While the doctor has armed the app it logs every
    /// hook, and an arm lasts 10 minutes, so one never confirmed doesn't
    /// keep hooks in boop.log for good.
    func testTheDoctorsArmLastsTenMinutes() throws {
        let lines = DebugLines()
        var options = try options(FakeTransport())
        options.log = { line in lines.lock.withLock { lines.log.append(line) } }
        let runtime = try Runtime(options)
        try runtime.start()
        defer { runtime.stop() }
        let arm = dir.appendingPathComponent(Runtime.doctorArm)
        func logged(_ session: String) -> Bool { lines.lock.withLock { lines.log.contains("hook: claude Stop \(session)") } }
        func send(_ session: String) {
            XCTAssertTrue(HookSocket.send(HookLine(agent: "claude", hook: "Stop", session: session, cwd: "/tmp/jetpack",
                                                   ts: Int64(Date().timeIntervalSince1970 * 1000)).encoded(), to: socketPath))
            runtime.home.sync {}
        }

        try Data("0\n".utf8).write(to: arm)
        send("armed")
        eventually("an armed app logs hooks") { logged("armed") }

        XCTAssertEqual(Runtime.doctorArmSeconds, 600)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-9 * 60 - 50)], ofItemAtPath: arm.path)
        send("nine-fifty")
        eventually("still armed just under 10 minutes") { logged("nine-fifty") }
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-10 * 60 - 1)], ofItemAtPath: arm.path)
        send("expired")
        send("after")
        eventually("an expired arm is removed") { !FileManager.default.fileExists(atPath: arm.path) }
        Thread.sleep(forTimeInterval: 0.2)
        XCTAssertFalse(logged("expired"))
        XCTAssertFalse(logged("after"))
    }

    func testStopRemovesTheSocketAndReleasesTheLock() throws {
        let runtime = try makeRuntime(FakeTransport())
        try runtime.start()
        XCTAssertTrue(FileManager.default.fileExists(atPath: socketPath))
        try XCTAssertThrowsError(try Runtime(runtime.options)) // one app per state directory
        runtime.stop()
        runtime.home.sync {}
        XCTAssertFalse(FileManager.default.fileExists(atPath: socketPath))
        XCTAssertFalse(HookSocket.send(hook("Stop"), to: socketPath))
    }

    func testNotSetUpIsAnError() throws {
        let options = Runtime.Options(stateDir: dir, socketPath: socketPath, link: nil, steering: Self.steering)
        try XCTAssertThrowsError(try Runtime(options)) { XCTAssertEqual("\($0)", "\(Runtime.OpenError.notSetUp)") }
    }

    /// characters/boop/steering/ has the guide, a file per mood, the personality, the dream's
    /// signs, the signs' captions, the replies' signs and the asks; no talk files, the Talk setting
    /// being code's. The static parts stay within their budgets, and the personality's settings,
    /// with each talk's pace laid over them (`Talk.pace`), are the ones below.
    func testTheSteeringFitsItsBudgetsAndSettings() throws {
        try requirePack("boop")  // its personality, its talk and its steering
        let files = try XCTUnwrap(FileManager.default.subpaths(atPath: Self.steeringDir.path)).filter { $0.hasSuffix(".md") }.sorted()
        XCTAssertEqual(files, (["dreams.md", "guide.md"] + MoodOutput.moods.map { "mood/\($0.name).md" }
                               + ["personality.md", "replies.md", "signs.md"]).sorted())
        XCTAssertEqual(Self.steering.overBudget(), [])
        XCTAssertGreaterThanOrEqual(Self.steering.dreams.count, 10, "a sign for every kind of day")
        let boop = Personality.Rules(workCheckInMs: 240_000...360_000, idleCheckInMs: 900_000...1_800_000)
        XCTAssertEqual(Self.steering.personality.rules, boop)
        XCTAssertEqual(Self.steering.rules(talk: .normal), boop, "normal keeps the personality's pace")
        // Quiet looks in less often.
        XCTAssertEqual(Self.steering.rules(talk: .quiet),
                       Personality.Rules(workCheckInMs: 480_000...720_000, idleCheckInMs: 1_800_000...3_600_000))
        XCTAssertNil(Personality.Rules(frontMatter: "working_heartbeat: 90-180").idleCheckInMs, "no idle check-ins unless a personality asks")
        XCTAssertNil(Personality.Rules(frontMatter: "idle_heartbeat: none").idleCheckInMs)
        XCTAssertNil(Personality.Rules(frontMatter: "idle_heartbeat: 30-10").idleCheckInMs, "unreadable keeps the default")
        XCTAssertFalse(Self.steering.guide.contains("<!--"), "comments are left out")
        XCTAssertTrue(Self.steering.personality.text.hasPrefix("PERSONALITY\n"))
        XCTAssertTrue(Self.steering.mood("cross").hasPrefix("MOOD\nCross."))
    }

    /// Settings from before the personalities and the 2026-09-26 cut still
    /// load, as boop; the keys that went are ignored and aren't written back.
    func testOldSettingsStartAsBoop() throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let old = #"{"mode":"calm","brain":"jev","classifier":"rules","writer":"none","volume":3,"focus":true,"away":true,"awaySince":"2026-09-20","finished":148,"projects":["jetpack"]}"#
        try Data(old.utf8).write(to: dir.appendingPathComponent(AppSettings.file))
        let settings = AppSettings.load(from: dir)
        XCTAssertEqual(settings.volume, 3)
        try settings.save(to: dir)
        let text = try String(contentsOf: dir.appendingPathComponent(AppSettings.file), encoding: .utf8)
        for key in ["mode", "brain", "classifier", "writer", "focus", "away", "finished", "projects"] {
            XCTAssertFalse(text.contains("\"\(key)\""), key)
        }
    }

    /// Boop's body, its board or the simulator on the screen, is kept from
    /// launch to launch: the board unless the simulator was chosen, and
    /// written only when it was.
    func testSettingsKeepTheSimulatorAsTheBody() throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: dir.appendingPathComponent(AppSettings.file))
        XCTAssertFalse(AppSettings.load(from: dir).simulator, "the board by default")
        try AppSettings.update(in: dir) { $0.simulator = true }
        XCTAssertTrue(AppSettings.load(from: dir).simulator)
        try AppSettings.update(in: dir) { $0.simulator = false }
        let text = try String(contentsOf: dir.appendingPathComponent(AppSettings.file), encoding: .utf8)
        XCTAssertFalse(text.contains("simulator"), "the board is the default, so it isn't written")
    }

    /// Hand-edited volumes obey the same 0–10
    /// range as Settings, including at launch before the slider is used.
    func testSavedVolumesStayWithinTheSettingsRange() throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for (saved, expected) in [(-1, 0), (0, 0), (6, 6), (10, 10), (11, 10), (Int.max, 10)] {
            try Data("{\"volume\":\(saved)}".utf8).write(to: dir.appendingPathComponent(AppSettings.file))
            XCTAssertEqual(AppSettings.load(from: dir).volume, expected)
        }
    }

    /// How much it says is saved; a missing or unknown one is the default,
    /// and a key from an older version is ignored.
    func testSettingsKeepTheTalk() throws {
        try requirePack("boop")  // its steering
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let cases: [(String, Talk)] = [(#"{"personality":"chatter"}"#, .normal), (#"{"personality":"loud","talk":"loud"}"#, .normal),
                                       (#"{"talk":"quiet"}"#, .quiet), (#"{}"#, .normal)]
        for (json, t) in cases {
            try Data(json.utf8).write(to: dir.appendingPathComponent(AppSettings.file))
            XCTAssertEqual(AppSettings.load(from: dir).talk, t, json)
        }
        var saved = AppSettings()
        saved.talk = .quiet
        try saved.save(to: dir)
        XCTAssertEqual(AppSettings.load(from: dir), saved)
    }

    /// How much it says takes effect from the next event, its check-ins'
    /// pace included, and is saved.
    func testANewTalkTakesEffectAtOnce() throws {
        try requirePack("boop")  // its personality's pace
        let runtime = try makeRuntime(FakeTransport())
        var statuses: [Runtime.Status] = []  // on `home`
        runtime.onChange = { statuses.append($0) }
        try runtime.start()
        defer { runtime.stop() }
        eventually("started normal") { runtime.home.sync { statuses.last?.talk == .normal } }
        runtime.setTalk(.quiet)
        eventually("quiet now") { runtime.home.sync { statuses.last?.talk == .quiet } }
        XCTAssertEqual(runtime.home.sync { runtime.view.rules.workCheckInMs }, 480_000...720_000)
        XCTAssertEqual(AppSettings.load(from: dir).talk, .quiet)
    }

    /// A pass forced from outside (a demo's brain step, the dashboard's
    /// answer) names the idle beat it holds up itself, whatever the order
    /// and the cap (`IdleBeat.every`): the pack's musing goes on the wire.
    func testAForcedPassNamesItsIdleBeat() throws {
        try requirePack("boop")  // its signs.md
        let transport = FakeTransport()
        var options = try options(transport)
        let skew = VirtualClock(0)
        options.clock = { Int64(Date().timeIntervalSince1970 * 1000) + skew.now }
        options.advance = { skew.now += $0 }
        let runtime = try Runtime(options)
        try runtime.start()
        defer { runtime.stop() }
        connect(transport, runtime)
        eventually("the brain") { runtime.home.sync { runtime.harness.brain != nil } }
        XCTAssertTrue(HookSocket.send(hook("SessionStart"), to: socketPath))
        eventually("a session") { transport.sent.contains { $0.contains("\"base\":\"idle\"") } }
        XCTAssertTrue(HookSocket.send(Data(#"{"dev":"advance","ms":4200000}"#.utf8), to: socketPath))
        eventually("clock moved") { skew.now == 4_200_000 }
        dev(#"{"dev":"answer","answers":{"react.face":"curious","react.sign":"quiet day..."}}"#)
        eventually("the musing", timeout: 4) { transport.dos("react").contains { $0.contains(#""sign":"quiet day...""#) } }
    }

    /// A long turn, finished after `{"dev":"advance"}`: no rule plays its
    /// finish; the brain's reaction does, as one `do` with the finish, its
    /// outcome, its face and what it says. A tap on
    /// it (`data.on`) opens that thread and isn't a poke that wakes the
    /// brain; a tap naming a finish the app didn't send is a poke.
    func testTheBrainJudgesAFinish() throws {
        let transport = FakeTransport()
        var options = try options(transport)
        let skew = VirtualClock(0)
        options.clock = { Int64(Date().timeIntervalSince1970 * 1000) + skew.now }
        options.advance = { skew.now += $0 }
        let runtime = try Runtime(options)
        try runtime.start()
        defer { runtime.stop() }
        connect(transport, runtime)

        eventually("the brain") { runtime.home.sync { runtime.harness.brain != nil } }
        let prompt = HookLine(agent: "claude", hook: "UserPromptSubmit", session: "s1", cwd: "/tmp/jetpack", prompt: "go",
                              app: HostApp.claude, appSession: "local_7db5", ts: Int64(Date().timeIntervalSince1970 * 1000))
        XCTAssertTrue(HookSocket.send(prompt.encoded(), to: socketPath))
        eventually("working") { transport.sent.contains { $0.contains("\"base\":\"working\"") } }
        eventually("the start's reaction") { transport.dos("react").contains { $0.contains("\"say\"") } }
        XCTAssertTrue(transport.dos("task_complete").isEmpty && transport.dos("reply_ready").isEmpty, "a start gets no finish")
        XCTAssertTrue(transport.dos("starting").isEmpty, "and no card: the board no longer lists `starting`")
        transport.endDos()  // the device says each has played
        eventually("the start's reaction has played") {
            runtime.home.sync { self.recorded().contains { $0.actionPhase == .end && $0.actionName == "react" } }
        }
        XCTAssertTrue(HookSocket.send(Data(#"{"dev":"advance","ms":30000}"#.utf8), to: socketPath))
        eventually("clock moved") { skew.now == 30_000 }
        // It did something: a turn under a minute with no call and no claim
        // only answered, which is a reply's finish (`MomentRule.move`).
        XCTAssertTrue(HookSocket.send(hook("PreToolUse", tool: "Edit"), to: socketPath))
        XCTAssertTrue(HookSocket.send(hook("PostToolUse", tool: "Edit"), to: socketPath))
        eventually("the call") { runtime.home.sync { self.recorded().contains { $0.kind == "tool_end" } } }
        XCTAssertTrue(HookSocket.send(hook("Stop"), to: socketPath))
        eventually("the brain's finish", timeout: 4) { !transport.dos("task_complete").isEmpty }
        let finish = transport.dos("task_complete")[0]
        XCTAssertTrue(finish.contains(#","name":"task_complete","play":"next","ttl":15000,"args":{"outcome":"success","#),
                      "one do, a variation for its outcome: \(finish)")
        XCTAssertTrue(finish.contains(#""who":{"agent":"claude","thread":"jetpack"},"say":"#), "names whose turn: \(finish)")
        XCTAssertTrue(finish.hasSuffix(#","mood":"excited","loops":1}}"#), "in its face, held once: \(finish)")
        XCTAssertEqual(transport.dos("task_complete").count + transport.dos("reply_ready").count, 1, "no rule finish besides")

        let id = FakeTransport.id(finish)
        transport.onLine?(#"{"t":"ev","kind":"tap","did":"dip","data":{"on":\#(id)}}"#)
        eventually("the finished thread opened") { opened.all == ["claude://code/continue?session=local_7db5"] }
        let action = try XCTUnwrap(recorded().last { $0.actionName == Core.openThread })
        XCTAssertEqual(action["message"]?.string, Core.openedFinished(by: Self.name))
        let poke = try XCTUnwrap(runtime.home.sync { runtime.pipeline.views.last })
        XCTAssertEqual(poke.type, .poke)
        XCTAssertFalse(poke.wakesBrain, "it doesn't wake the brain")
        transport.onLine?(#"{"t":"ev","kind":"tap","did":"dip","data":{"on":1}}"#)  // a finish the app didn't send: a poke
        eventually("a poke") { recorded().contains { $0.actionName == Core.pokeAnswer } }
        XCTAssertEqual(opened.all.count, 1)
    }

    /// linkkit/SPEC.md §4–5: a reaction is in
    /// progress until the device says how its `do` ended: it goes out at
    /// once with the link's next id, and the device's `ended` for that id
    /// ends it, done, cut short (and by what) or skipped. With no device it
    /// didn't happen, and nothing goes out; nor did one the device never
    /// reported by its ttl plus 60 s, or one waiting when the device
    /// dropped. An `ended` for an id the app isn't waiting on changes
    /// nothing. The device connects, answers and drops through the
    /// transport, as it does in the app.
    func testAReactionEndsWhenTheDeviceSaysSo() throws {
        let transport = FakeTransport()
        var options = try options(transport)
        let clock = VirtualClock(harnessT0)
        options.clock = { clock.now }
        let runtime = try Runtime(options)
        try runtime.start()
        defer { runtime.stop() }
        /// The transport says the device connected or dropped; `home` hears
        /// it, and the hello the device says when the app speaks.
        func connection(_ up: Bool) {
            transport.onConnection?(up)
            runtime.home.sync {}
            runtime.home.sync {}
        }
        /// The device sends a line; `home` hears it.
        func device(_ line: String) {
            transport.onLine?(line)
            runtime.home.sync {}
        }
        /// A forced reaction: its `action` entry's seq, and the `do` sent
        /// for it, if one was.
        func react() throws -> (seq: Int, id: Int?) {
            try runtime.home.sync {
                let before = transport.dos.count
                XCTAssertEqual(runtime.harness.force(["react.face": "happy"], by: Runtime.forcedBy).map(\.name), ["react"])
                let seq = try XCTUnwrap(self.recorded().last { $0.isAction && $0.actionName == "react" && $0.actionPhase != .end }?.seq)
                return (seq, transport.dos.count > before ? transport.dos.last.map(FakeTransport.id) : nil)
            }
        }
        func end(of seq: Int) -> Pending.End? {
            runtime.home.sync {
                self.recorded().first { $0.actionPhase == .end && $0["for"] == .int(Int64(seq)) }.map(Self.end)
            }
        }

        let alone = try react()
        XCTAssertEqual(end(of: alone.seq), .failed("no device connected"))
        XCTAssertNil(alone.id, "nothing goes out, and nothing waits")

        clock.now += 10_000
        connection(true)
        let played = try react()
        let id = try XCTUnwrap(played.id)
        XCTAssertTrue(transport.dos.last!.hasSuffix(#","name":"react","play":"next","ttl":5000,"args":{"say":{},"mood":"happy","loops":1}}"#),
                      transport.dos.last!)
        runtime.home.sync { runtime.tick() }
        XCTAssertNil(end(of: played.seq), "the device hasn't said")
        device(FakeTransport.ended(id, "done"))
        XCTAssertEqual(end(of: played.seq), .done)

        let tapped = try react()
        let tappedId = try XCTUnwrap(tapped.id)
        XCTAssertEqual(tappedId, id == Wire.maxId ? 1 : id + 1, "this launch's ids count up")
        device(FakeTransport.ended(tappedId == 1 ? 2 : tappedId - 1, "done"))
        XCTAssertNil(end(of: tapped.seq), "another id: ignored")
        device(FakeTransport.ended(tappedId, "cut", "tap"))
        XCTAssertNil(end(of: tapped.seq), "your tap cut it: in progress while the pokes go on")
        device(FakeTransport.ended(tappedId, "done"))
        XCTAssertNil(end(of: tapped.seq), "only the first end counts")
        runtime.home.sync {  // anything but another poke, and nothing that wakes the brain
            runtime.run(runtime.pipeline.presence(Event(at: clock.now, source: .mac, type: .presence, phase: .start,
                                                        specificType: "locked", data: ["since": .int(clock.now)])))
        }
        XCTAssertEqual(end(of: tapped.seq), .done, "you saw it begin: done once something else happens")

        let skipped = try react()
        device(FakeTransport.ended(try XCTUnwrap(skipped.id), "skipped"))
        XCTAssertEqual(end(of: skipped.seq), .failed("skipped"))

        let silent = try react()
        let giveUp = clock.now + Int64(BoopDevice.reactionTTL) + DeviceLink.answerGraceMs
        clock.now = giveUp - 1
        runtime.home.sync { runtime.tick() }
        XCTAssertNil(end(of: silent.seq), "still waiting")
        clock.now = giveUp
        runtime.home.sync { runtime.tick() }
        XCTAssertEqual(end(of: silent.seq), .failed("the device never said it ended"))
        device(FakeTransport.ended(try XCTUnwrap(silent.id), "done"))
        XCTAssertEqual(end(of: silent.seq), .failed("the device never said it ended"), "too late: ignored")

        let dropped = try react()
        XCTAssertNil(end(of: dropped.seq), "waiting")
        connection(false)
        XCTAssertEqual(end(of: dropped.seq), .failed("the device disconnected"))
    }

    /// How each `ended`, and each
    /// way the link fails a `do`, reads in HISTORY; a cut by your tap is
    /// held until the pokes stop.
    func testWhatTheDevicesEndedMeans() {
        let end = { (how: Ended.How, why: String?) in Reactions.end(.ended(Ended(id: 1, how: how, why: why))) }
        XCTAssertEqual(end(.done, nil), .done)
        XCTAssertNil(end(.cut, "tap"), "held")
        XCTAssertEqual(end(.cut, "now"), .failed("cut short: something newer played"))
        XCTAssertEqual(end(.cut, "needs_you"), .failed("cut short: something needed you"))
        XCTAssertEqual(end(.cut, "mic_on"), .failed("cut short: the mic went on"))
        XCTAssertEqual(end(.cut, "facedown"), .failed("cut short: it was put face down"))
        XCTAssertEqual(end(.cut, "reset"), .failed("cut short"))
        XCTAssertEqual(end(.cut, nil), .failed("cut short"))
        XCTAssertEqual(end(.skipped, "late"), .failed("waited too long"))
        XCTAssertEqual(end(.skipped, "mic_on"), .failed("the mic went on"))
        // The board's own refusals (its behaviour's admit), each in true words.
        XCTAssertEqual(end(.skipped, "needs_you"), .failed("something needed you"))
        XCTAssertEqual(end(.skipped, "listening"), .failed("it was listening to you"))
        XCTAssertEqual(end(.skipped, "not_listening"), .failed("it wasn't listening"))
        XCTAssertEqual(end(.skipped, "no_app"), .failed("the board hadn't heard from the Mac"))
        XCTAssertEqual(end(.skipped, "nothing"), .failed("it had nothing it could play"))
        XCTAssertEqual(end(.skipped, nil), .failed("skipped"))
        XCTAssertEqual(end(.skipped, "busy"), .failed("skipped: busy"))
        XCTAssertEqual(Reactions.end(.failed(.disconnected)), .failed("the device disconnected"))
        XCTAssertEqual(Reactions.end(.failed(.notConnected)), .failed("no device connected"))
        XCTAssertEqual(Reactions.end(.failed(.noAnswer)), .failed("the device never said it ended"))
        XCTAssertEqual(Reactions.end(.failed(.noHello)), .failed("the device hasn't said hello"))
        XCTAssertEqual(Reactions.end(.failed(.incompatible)), .failed("the device's firmware doesn't fit this app"))
        XCTAssertEqual(Reactions.end(.failed(.unknownName)), .failed("the device doesn't play that"))
        XCTAssertEqual(Reactions.end(.failed(.tooLong)), .failed("the line is too long"))
        XCTAssertEqual(BoopDevice.reactionTTL, 5000, "a reaction waits 5 s in the queue")
    }

    /// Where a tap on the brain's finish opens its
    /// thread is kept until the link would have given up on it (its ttl
    /// plus 60 s), past its `ended`, since the device names it as it
    /// lingers after; a reaction your tap cut is held until the pokes stop.
    func testReactionsKeepWhereATapOpens() {
        let reactions = Reactions()
        let thread = ThreadRef(agent: "claude", session: "s1")
        reactions.sent(7, opens: thread, ttl: 5000, now: 1000)
        reactions.sent(8, opens: thread, ttl: 5000, now: 1000)
        XCTAssertEqual(reactions.opens(finish: 7), thread)
        XCTAssertNil(reactions.opens(finish: 9))
        reactions.tick(now: 1000 + 5000 + DeviceLink.answerGraceMs - 1)
        XCTAssertEqual(reactions.opens(finish: 8), thread)
        reactions.tick(now: 1000 + 5000 + DeviceLink.answerGraceMs)
        XCTAssertNil(reactions.opens(finish: 8), "given up on")
        XCTAssertNil(reactions.opens(finish: 7))

        var ends: [Pending.End] = []
        let cut = Pending()
        cut.bind { ends.append($0) }
        XCTAssertNil(reactions.read(.ended(Ended(id: 8, how: .cut, why: "tap")), cut), "held")
        XCTAssertEqual(reactions.read(.ended(Ended(id: 9, how: .skipped, why: "late")), Pending()), .failed("waited too long"))
        XCTAssertTrue(ends.isEmpty)
        XCTAssertEqual(reactions.cutByTap.count, 1)
        reactions.pokesStopped()
        XCTAssertEqual(ends, [.done])
        XCTAssertTrue(reactions.cutByTap.isEmpty)
    }

    /// linkkit/SPEC.md §5: a
    /// reaction held longest, in the design with the longest loop of any of
    /// the moods and any look, or with the longest line inside that loop
    /// and its bubble, ends on the device before the link
    /// gives up on its `ended` (60 s after it could start playing at the
    /// latest), and the link gives up before the harness's ceiling would
    /// end it. The loops are the gel's recipes (`gelLongestLoopMs`), and a
    /// take starts inside a loop, at its reveal, so a new recipe with a long
    /// loop fails here rather than in HISTORY.
    func testAReactionEndsBeforeTheHarnessCeiling() throws {
        let held = Int64(MomentOutput.sizes.map(\.loops).max() ?? 0)
        let longestLoop = try FirmwareTables.gelLongestLoopMs()
        // A reaction says one take, or a sound and a word within maxSayMs.
        let longestLine = Int64(max(Take.all.map(\.ms).max() ?? 0, Voice.maxSayMs))
        // The bubble stays up after the take (firmware `Behaviour::kBubbleReadMs`).
        let bubbleRead = try FirmwareTables.bubbleReadMs()
        XCTAssertEqual(bubbleRead, 1200)
        let longestPlay = max(held * longestLoop, longestLoop + longestLine + bubbleRead)
        XCTAssertGreaterThan(longestPlay, 15_000)
        XCTAssertLessThan(longestPlay, DeviceLink.answerGraceMs)
        XCTAssertLessThan(Int64(BoopDevice.reactionTTL) + DeviceLink.answerGraceMs, MomentOutput.openForMs)
    }

    /// The rules' reaction goes to the device right
    /// after the `state` of the same hook, to play only if nothing plays
    /// on the device (`if_free`), and no reaction waits on it: how it ended
    /// is only logged.
    func testARuleReactionFollowsItsState() throws {
        let transport = FakeTransport()
        let lines = Lines()
        var options = try options(transport, brain: ScriptedBrain(id: "jev-test", always: [:]))
        options.log = { lines.add($0) }
        let runtime = try Runtime(options)
        try runtime.start()
        defer { runtime.stop() }
        connect(transport, runtime)
        XCTAssertTrue(HookSocket.send(hook("UserPromptSubmit", prompt: "go"), to: socketPath))
        eventually("the start") { !transport.dos("react").isEmpty }
        let sent = transport.sent
        let start = try XCTUnwrap(sent.firstIndex { $0.contains(#""name":"react""#) })
        XCTAssertTrue(sent[start - 1].hasPrefix(#"{"t":"state""#) && sent[start - 1].contains(#""base":"working""#),
                      "\(sent)")
        XCTAssertTrue(sent[start].contains(#","name":"react","play":"if_free","#)
                      && sent[start].hasSuffix(#"{"reason":"claude woke Pip"}}"#), sent[start])
        let id = FakeTransport.id(sent[start])
        transport.endDos("skipped", why: "busy")
        eventually("its end logged") { lines.all.contains("device: do \(id) ended skipped (busy)") }
        XCTAssertFalse(runtime.home.sync { self.recorded().contains { $0.actionPhase == .end } }, "no reaction waited on it")
    }

    /// linkkit/SPEC.md §4: the device decides what
    /// plays when, so the Mac sends each reaction at once, however many are
    /// still playing or waiting there, each to wait in the queue for up to 5 s
    /// (`next`), and each ends as the device says. A link that drops fails
    /// every one still waiting for its `ended`, and with no device a
    /// reaction fails at once.
    func testEveryReactionGoesOutAtOnce() throws {
        let transport = FakeTransport()
        var options = try options(transport)
        let clock = VirtualClock(harnessT0)
        options.clock = { clock.now }
        let runtime = try Runtime(options)
        try runtime.start()
        defer { runtime.stop() }
        connect(transport, runtime)
        func react(_ mood: String) {
            runtime.home.sync { _ = runtime.harness.force(["react.face": mood], by: Runtime.forcedBy) }
        }
        func device(_ line: String) {
            transport.onLine?(line)
            runtime.home.sync {}
        }
        func ends() -> [Pending.End] {
            runtime.home.sync {
                self.recorded().filter { $0.actionPhase == .end && $0.actionName == "react" }.map(Self.end)
            }
        }

        react("proud")
        clock.now += 300
        react("happy")
        react("excited")
        let sent = transport.dos("react")
        XCTAssertEqual(sent.count, 3, "none waits on the Mac")
        XCTAssertTrue(sent.allSatisfy { $0.contains(#""play":"next","ttl":5000,"#) && $0.hasSuffix(#""loops":1}}"#) }, "\(sent)")
        let ids = sent.map(FakeTransport.id)
        device(FakeTransport.ended(ids[0], "done"))
        device(FakeTransport.ended(ids[1], "cut", "tap"))
        XCTAssertEqual(ends(), [.done], "the tap's cut is in progress while the pokes go on")
        react("sad")
        XCTAssertEqual(transport.dos("react").count, 4)

        transport.onConnection?(false)
        runtime.home.sync {}
        XCTAssertEqual(ends(), [.done, .failed("the device disconnected"), .failed("the device disconnected")],
                       "the two it was waiting on didn't happen; the tap's cut waits for the pokes to stop")
        react("happy")
        XCTAssertEqual(ends().last, .failed("no device connected"))
        XCTAssertEqual(transport.dos("react").count, 4, "nothing went out")
    }

    /// linkkit/SPEC.md §5: each tick gives up on a reaction whose `ended`
    /// hasn't come by its ttl plus 60 s, before the harness's ceiling could
    /// end it, however far the clock jumped.
    func testATickGivesUpOnAnEndedThatNeverCame() throws {
        let transport = FakeTransport()
        var options = try options(transport, brain: ScriptedBrain(always: [:]))
        let clock = VirtualClock(harnessT0)
        options.clock = { clock.now }
        let runtime = try Runtime(options)
        try runtime.start()
        defer { runtime.stop() }
        connect(transport, runtime)
        var ends: [Pending.End] = []
        let pending = Pending()
        pending.bind { ends.append($0) }
        runtime.home.sync { runtime.queue(Moment(say: .test(ms: 100), mood: "sad"), pending) }
        XCTAssertEqual(transport.dos("react").count, 1)
        clock.now += 70_000  // the clock jumps
        runtime.home.sync { runtime.tick() }
        XCTAssertEqual(ends, [.failed("the device never said it ended")])
    }

    /// A link that drops for a
    /// moment (the USB bridge reconnecting, or a Bluetooth blip) doesn't
    /// stop what the device plays, so a tap on the brain's finish still
    /// playing once the link is back still opens its thread, though HISTORY
    /// already says it didn't happen. After the device says it ended, a
    /// tap it names still opens it, as the board names the finish while it
    /// lingers (`Behaviour::kFinishLingerMs`); one it doesn't name is a
    /// poke.
    func testALinkBlipKeepsATapOnTheFinishPlaying() throws {
        let transport = FakeTransport()
        var options = try options(transport)
        let clock = VirtualClock(harnessT0)
        options.clock = { clock.now }
        let runtime = try Runtime(options)
        try runtime.start()
        defer { runtime.stop() }
        func connection(_ up: Bool) {
            transport.onConnection?(up)
            runtime.home.sync {}
            runtime.home.sync {}
        }
        func device(_ line: String) {
            transport.onLine?(line)
            runtime.home.sync {}
        }
        connection(true)
        let thread = ThreadRef(agent: "claude", session: "s1", app: "com.anthropic.claudefordesktop", appSession: "local_7db5")
        var ends: [Pending.End] = []
        let pending = Pending()
        pending.bind { ends.append($0) }
        runtime.home.sync {
            runtime.queue(Moment(anim: "task_complete", say: .init(takes: []), mood: "proud",
                                       who: .init(agent: "claude", thread: "jetpack", opens: thread), outcome: "success"), pending)
        }
        let id = FakeTransport.id(try XCTUnwrap(transport.dos("task_complete").first))
        clock.now += 600
        connection(false)
        XCTAssertEqual(ends, [.failed("the device disconnected")])
        clock.now += 1000
        connection(true)
        device(#"{"t":"ev","kind":"tap","did":"dip","data":{"on":\#(id)}}"#)
        eventually("the finished thread opened") { opened.all == ["claude://code/continue?session=local_7db5"] }
        device(FakeTransport.ended(id, "done"))
        XCTAssertFalse(runtime.home.sync { self.recorded().contains { $0.actionName == Core.pokeAnswer } })
        device(#"{"t":"ev","kind":"tap","did":"dip","data":{"on":\#(id)}}"#)
        eventually("lingering, it opens again") { opened.all.count == 2 }
        XCTAssertFalse(runtime.home.sync { self.recorded().contains { $0.actionName == Core.pokeAnswer } })
        device(#"{"t":"ev","kind":"tap","did":"poked"}"#)
        XCTAssertEqual(opened.all.count, 2, "over")
        XCTAssertTrue(runtime.home.sync { self.recorded().contains { $0.actionName == Core.pokeAnswer } }, "a poke")
    }

    /// How an action's `end` event says it went.
    static func end(_ e: Event) -> Pending.End {
        e["outcome"] == "done" ? .done : .failed(e["why"]?.string ?? "")
    }

    /// A turn's length is the time between its
    /// prompt and its end as the transcript has them, the time the Mac
    /// slept included.
    func testATurnsLengthCountsTheTimeTheMacSlept() throws {
        var options = try options(nil)
        let clock = VirtualClock(harnessT0)
        options.clock = { clock.now }
        options.advance = { clock.now += $0 }
        let runtime = try Runtime(options)
        func hook(_ name: String) {
            runtime.home.sync {
                runtime.hook(HookLine(agent: "claude", hook: name, session: "s1", cwd: "/tmp/jetpack", ts: clock.now),
                             received: clock.now)
            }
        }
        func lastLine() -> String? { runtime.home.sync { runtime.pipeline.views.last?.line } }
        hook("UserPromptSubmit")
        clock.now += 60_000
        clock.now += 8 * 3_600_000  // the lid closed overnight
        hook("Stop")
        XCTAssertEqual(lastLine(), #"claude finished turn 1 on "jetpack": done, a very long turn, no tool calls."#)
        hook("UserPromptSubmit")
        clock.now += 30_000
        runtime.home.sync { runtime.dev(Data(#"{"dev":"advance","ms":10800000}"#.utf8)) }
        clock.now += 10_000
        hook("Stop")
        XCTAssertEqual(lastLine(), #"claude finished turn 2 on "jetpack": done, a very long turn, no tool calls."#)
    }

    /// A failing test wakes the brain while the
    /// prompt's pass runs, and waits; a permission request comes before
    /// that pass ends. The waiting pass doesn't start under the amber.
    func testNoWaitingPassStartsWhileSomethingNeedsYou() throws {
        let gate = DispatchSemaphore(value: 0)
        let asked = Lines()
        var options = try options(nil)
        let clock = VirtualClock(harnessT0)
        options.clock = { clock.now }
        let brain = ScriptedBrain { state, _ in
            asked.add(String(state.split(separator: "\n").reversed()[1]))
            gate.wait()
            return [:]
        }
        options.brain = { _ in brain }
        options.debug = true
        let runtime = try Runtime(options)
        try runtime.start()
        defer { runtime.stop() }
        eventually("the brain") { runtime.home.sync { runtime.harness.brain != nil } }
        func hook(_ name: String, tool: String? = nil, topic: String? = nil, failed: Bool = false, prompt: String? = nil) {
            var line = HookLine(agent: "claude", hook: name, session: "s1", cwd: "/tmp/jetpack", tool: tool, prompt: prompt, ts: clock.now)
            line.topic = topic
            line.toolError = failed ? "exit_code" : nil
            runtime.home.sync { runtime.hook(line, received: clock.now) }
        }
        hook("UserPromptSubmit", prompt: "go")
        eventually("the prompt's pass") { asked.all.count == 1 }
        hook("PreToolUse", tool: "Bash", topic: "tests")
        hook("PostToolUseFailure", tool: "Bash", topic: "tests", failed: true)
        hook("PreToolUse", tool: "Edit")
        hook("PermissionRequest", tool: "Edit")
        gate.signal()
        eventually("the waiting pass is dropped") {
            runtime.home.sync { runtime.harness.idle }
        }
        XCTAssertEqual(asked.all.count, 1, "\(asked.all)")
        let logged = try String(contentsOf: runtime.debugLogURL, encoding: .utf8)
        let held = logged.split(separator: "\n").compactMap { line -> String? in
            let o = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any]
            return (o?["pass"] as? [String: Any])?["held"] as? String
        }
        XCTAssertEqual(held, ["something needs you"], "held back when its turn came, so the brain wasn't asked")
        XCTAssertTrue(logged.contains(#""brain":"scripted","dropped":null,"for":"#) && logged.contains(#""held":"something needs you""#),
                      "with the brain it would have asked, apart from the passes the brain dropped")
    }

    /// A check's failure is news for the brain though it ends a work act,
    /// whose own record is held: the act's end is logged before the call's
    /// (`Pipeline.agent`), so the harness doesn't pass the call over for it.
    func testACheckFailingWakesTheBrainThoughItsActEnds() throws {
        let asked = Lines()
        var options = try options(nil)
        let clock = VirtualClock(harnessT0)
        options.clock = { clock.now }
        let brain = ScriptedBrain { state, _ in
            asked.add(String(state.split(separator: "\n").reversed()[1]))
            return [:]
        }
        options.brain = { _ in brain }
        let runtime = try Runtime(options)
        try runtime.start()
        defer { runtime.stop() }
        eventually("the brain") { runtime.home.sync { runtime.harness.brain != nil } }
        func hook(_ name: String, tool: String? = nil, failed: Bool = false, prompt: String? = nil) {
            var line = HookLine(agent: "claude", hook: name, session: "s1", cwd: "/tmp/jetpack", tool: tool, prompt: prompt, ts: clock.now)
            if tool != nil { (line.topic, line.program) = ("tests", "pytest") }
            line.toolError = failed ? "exit_code" : nil
            runtime.home.sync { runtime.hook(line, received: clock.now) }
        }
        hook("UserPromptSubmit", prompt: "go")
        eventually("the prompt's pass") { asked.all.count == 1 }
        clock.now += 3000
        hook("PreToolUse", tool: "Bash")
        clock.now += 3000
        hook("PostToolUseFailure", tool: "Bash", failed: true)
        eventually("the failed check's pass") { asked.all.count == 2 }
        XCTAssertTrue(asked.all[1].contains("tests failed"), "\(asked.all)")
        let kinds = runtime.home.sync { runtime.harness.log.events.map(\.kind).filter { $0 == "act_end" || $0 == "tool_end" } }
        XCTAssertEqual(kinds, ["act_end", "tool_end"], "the act's end is logged first, so the call's line is the newest")
    }

    /// The board is busy for the core's shows from a Moment's `do` until
    /// its `ended` (`Core.boardBusy`, `Runtime.openDos`).
    func testTheBoardIsBusyWhileAMomentPlays() throws {
        let transport = FakeTransport()
        let runtime = try makeRuntime(transport)
        try runtime.start()
        defer { runtime.stop() }
        connect(transport, runtime)
        XCTAssertFalse(runtime.home.sync { runtime.core.boardBusy })
        XCTAssertTrue(HookSocket.send(hook("UserPromptSubmit", prompt: "go"), to: socketPath))
        eventually("a reaction is out") { !transport.dos("react").isEmpty }
        XCTAssertTrue(runtime.home.sync { runtime.core.boardBusy })
        runtime.home.sync { for line in transport.dos { runtime.device(FakeTransport.ended(FakeTransport.id(line), "done")) } }
        eventually("every do ended") { runtime.home.sync { !runtime.core.boardBusy } }
    }

    /// `do` ids start somewhere random at every launch and
    /// count up, so an earlier launch's call still on the device can't
    /// share one (linkkit/SPEC.md §3; LinkKit's own tests pin the rest).
    func testDoIdsDifferEachLaunch() {
        let firsts = Set((0..<8).map { _ -> Int in
            let link = BoopDevice.link(FakeTransport())
            link.connection(true, now: 0)
            link.receive(FakeTransport.hello, now: 0)
            return link.do("react", now: 0) { _ in } ?? 0
        })
        XCTAssertGreaterThan(firsts.count, 1, "random")
        XCTAssertTrue(firsts.allSatisfy { (1...Wire.maxId).contains($0) })
    }

    /// A launch numbers its requests from somewhere random,
    /// as the link does its `do`s, so a relaunched app's first request can't
    /// share `attn.id` with the one the device still shows from the last
    /// launch: with the same agent and project, a new request would carry
    /// on the amber with no chirp. The numbers wrap to
    /// 1, never 0, within the device's 32 bits.
    func testRequestNumbersDifferEachLaunch() throws {
        var firsts: Set<Int> = []
        for _ in 0..<4 {
            dir = URL(fileURLWithPath: "/tmp/boop-rt-\(UUID().uuidString.prefix(8))")
            defer { try? FileManager.default.removeItem(at: dir) }
            let runtime = try makeRuntime(FakeTransport())
            firsts.insert(runtime.core.tracker.lastRequest)
        }
        XCTAssertGreaterThan(firsts.count, 1, "random")
        XCTAssertTrue(firsts.allSatisfy { (0..<Int(Int32.max)).contains($0) })
        var config = Core.Config()
        config.firstAsk = Int(Int32.max)
        let core = Core(config: config)
        core.handle(Event(at: 1000, source: .claude, type: .tool, phase: .wait, specificType: "PermissionRequest",
                          session: "s", cwd: "/w/landing", data: ["tool": "Bash", "asking": "permission"]))
        XCTAssertEqual(core.snapshot(at: 1000).attn?.id, 1, "back to 1, never 0")
    }

    /// The popover says Jev isn't helping at once for a status only the
    /// key's owner can fix (401, 402, 403), and for anything else after 3
    /// failed passes in a row. Jev answering in time clears it, a report
    /// from the brain before a new key says nothing, and a new key starts
    /// over.
    func testBrainTroubleShowsAtOnceForTheAccountAndAfterThreeInARowElse() throws {
        XCTAssertEqual(BrainTrouble.showAfter, 3)
        let runtime = try Runtime(options(nil))
        func jev(_ status: Int?, earlier: Bool = false) -> BrainTrouble? {
            runtime.home.sync {
                runtime.jevAnswered(status.map { BrainError("jev: HTTP \($0)", status: $0) },
                                    use: runtime.brainUses - (earlier ? 1 : 0))
                return runtime.trouble
            }
        }
        XCTAssertEqual(jev(402), BrainTrouble(kind: .credit, why: "jev: HTTP 402", inARow: 1))
        XCTAssertNil(jev(nil))
        XCTAssertEqual(jev(401)?.kind, .key)
        XCTAssertEqual(jev(403)?.kind, .key)
        XCTAssertNil(jev(nil))
        XCTAssertNil(jev(503))
        XCTAssertNil(jev(503))
        XCTAssertEqual(jev(503), BrainTrouble(kind: .failing, why: "jev: HTTP 503", inARow: 3))
        XCTAssertEqual(jev(401, earlier: true)?.kind, .failing, "a report from the brain before a new key says nothing")
        runtime.home.sync { runtime.useBrain() }
        XCTAssertNil(runtime.home.sync { runtime.trouble }, "a new key starts over")
    }

    /// As every real launch runs: the rules answer every pass, and Jev
    /// only takes their seats, at a decision point. A Jev out of credit is
    /// the popover's notice once it's asked, at your words, and the poke
    /// before them still gets its face, the rules'.
    func testWithTheRulesJevFailingIsANoticeNeverASilentBoop() throws {
        try seatedPoke(key: "k", trouble: .credit)
    }

    /// With no key the poke gets its face too, and nothing is said of Jev.
    func testWithNoKeyTheRulesAnswerAndNothingIsSaidOfJev() throws {
        try seatedPoke(key: nil, trouble: nil)
    }

    /// Standard or Lively is the one switch for Jev: Standard, a key gives
    /// Jev no seat; Lively, it sits; and back again.
    func testJevSitsOnlyWhenBoopIsLively() throws {
        var options = try options(FakeTransport(), readJevKey: { _ in "k" })
        options.alone = false
        options.brain = { key in key.map { _ in ScriptedBrain(id: "jev-test", always: [:]) } }
        try AppSettings.update(in: dir) { $0.tier = .standard }
        let runtime = try Runtime(options)
        var statuses: [Runtime.Status] = []  // on `home`
        runtime.onChange = { statuses.append($0) }
        try runtime.start()
        defer { runtime.stop() }
        eventually("the key is read") { runtime.home.sync { runtime.jevKey != nil } }
        XCTAssertEqual(runtime.home.sync { runtime.harness.brain?.id }, "rules", "Standard: the rules alone, key or no key")
        XCTAssertEqual(AppSettings.load(from: dir).tier, .standard, "a choice made is kept")
        runtime.setTier(.lively)
        eventually("Lively seats Jev") { runtime.home.sync { statuses.last?.brain == "jev-test" && statuses.last?.tier == .lively } }
        XCTAssertEqual(AppSettings.load(from: dir).tier, .lively)
        runtime.setTier(.standard)
        eventually("Standard again") { runtime.home.sync { statuses.last?.brain == "rules" && statuses.last?.tier == .standard } }
    }

    /// Before anybody chose: a key from before the choice makes Boop Lively,
    /// once, and no key leaves it Standard with nothing written.
    func testAKeyFromBeforeTheChoiceMakesBoopLively() throws {
        try beforeTheChoice(key: "k")
    }

    func testNoKeyBeforeTheChoiceLeavesBoopStandard() throws {
        try beforeTheChoice(key: nil)
    }

    func beforeTheChoice(key: String?) throws {
        var options = try options(FakeTransport(), readJevKey: { _ in key })
        options.alone = false
        options.brain = { key in key.map { _ in ScriptedBrain(id: "jev-test", always: [:]) } }
        let runtime = try Runtime(options)
        try runtime.start()
        defer { runtime.stop() }
        eventually("the key is read") { runtime.home.sync { runtime.jevKey != nil } }
        XCTAssertEqual(runtime.home.sync { runtime.harness.brain?.id }, key == nil ? "rules" : "jev-test")
        XCTAssertEqual(AppSettings.load(from: dir).tier, key == nil ? nil : .lively)
    }

    /// A poke, then your words, on a runtime as every real launch runs it,
    /// Jev's key `key` and Jev out of credit: a face plays, and after your
    /// words the popover's notice is `trouble`.
    func seatedPoke(key: String?, trouble: BrainTrouble.Kind?) throws {
        let transport = FakeTransport()
        var options = try options(transport, readJevKey: { _ in key })
        options.alone = false
        options.brain = { key in key.map { _ in ScriptedBrain(id: "jev-test") { _, _ in throw BrainError("jev: HTTP 402", status: 402) } } }
        let runtime = try Runtime(options)
        var statuses: [Runtime.Status] = []  // on `home`
        runtime.onChange = { statuses.append($0) }
        try runtime.start()
        defer { runtime.stop() }
        connect(transport, runtime)
        eventually("the brain") { runtime.home.sync { runtime.jevKey != nil && statuses.last?.brain == (key == nil ? "rules" : "jev-test") } }
        dev(#"{"dev":"tap"}"#)
        eventually("the poke's face, the rules'") { transport.dos("react").contains { $0.contains(#""mood":"#) } }
        // A poke is no decision point: Jev isn't asked, so it has no trouble yet.
        runtime.home.sync {}
        XCTAssertNil(runtime.home.sync { statuses.last?.brainTrouble }, "a poke asks Jev nothing")
        // Your words are one: Jev is asked for the reply, and fails.
        dev(#"{"dev":"said","words":"hello there","by":"device"}"#)
        if let trouble {
            eventually("Jev's trouble") { runtime.home.sync { statuses.last?.brainTrouble?.kind == trouble } }
        } else {
            runtime.home.sync {}
            XCTAssertNil(runtime.home.sync { statuses.last?.brainTrouble }, "nothing to say")
        }
    }

    /// HISTORY closes with `mood`'s time in a mood
    /// other than calm, the resting mood, and nothing
    /// else; the harness only places it.
    func testHistoryClosesWithTheMoodsTime() throws {
        let clock = VirtualClock(1_790_000_000_000)
        let pipeline = Pipeline(core: Core(config: .init()), view: TranscriptView(), clock: Harness.Clock(now: { clock.now }))
        let (harness, mood) = Runtime.harness(pipeline: pipeline, steering: Self.steering, queue: { _, _ in })
        func log() -> LogView { harness.log.view(now: clock.now) }
        func closing() -> String? { MoodOutput.sinceLine(mood, log(), at: clock.now) }
        func change(_ to: String) { harness.force(mood, by: Runtime.forcedBy) { MoodOutput.change(mood, to: to, log: log()) } }
        XCTAssertNil(closing(), "calm says nothing")
        change("cross")
        clock.now += 30_000
        XCTAssertEqual(closing(), "\(creature) has been cross for under a minute.")
        clock.now += 2 * 60_000
        XCTAssertEqual(closing(), "\(creature) has been cross for 2 min.", "whole minutes, as HISTORY's")
        let relaunched = Pipeline(core: Core(config: .init()), view: TranscriptView(), transcript: harness.log,
                                  clock: Harness.Clock(now: { clock.now }))
        let (_, again) = Runtime.harness(pipeline: relaunched, steering: Self.steering, queue: { _, _ in })
        XCTAssertEqual(MoodOutput.sinceLine(again, log(), at: clock.now), "\(creature) has been cross for 2 min.",
                       "the mood and its time are the log's, so a relaunch keeps both")
        change("happy")
        XCTAssertEqual(closing(), "\(creature) has been happy for under a minute.", "happy is a mood like any other")
        change("calm")
        XCTAssertNil(closing(), "back to calm")
    }
    /// A live demo keeps to the agent: an agent step waits for the agent's
    /// own hook for it, however long that takes, and the person's and the
    /// brain's steps after it wait too. A hook the script doesn't have
    /// passes by. The step due is in the cursor file, then the step count.
    /// The script's readings stand in front of the runtime's labeler
    /// until it's over.
    func testALiveDemoKeepsToTheAgent() throws {
        let tail = Runtime.demoTail
        Runtime.demoTail = 0.3
        defer { Runtime.demoTail = tail }
        let runtime = try makeRuntime(FakeTransport())
        let script = try DemoScript("""
            {"agent": "prompt", "text": "Go", "reading": {"kind": "carry_on"}}
            {"brain": {"react.face": "curious"}, "after": 0}
            {"you": "poke", "after": 0}
            {"agent": "run", "cmd": "npm test", "fails": true}
            {"brain": {"react.face": "annoyed"}, "after": 0}
            """)
        let cursor = dir.appendingPathComponent("demo-cursor")
        let over = Lines()
        runtime.home.sync { runtime.play(script, live: true, cursor: cursor, done: { over.add("over") }) }
        func settle() { runtime.home.sync {}; Thread.sleep(forTimeInterval: 0.1); runtime.home.sync {} }
        func due() -> String? { (try? String(contentsOf: cursor, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) }
        func forced() -> [String] {
            runtime.home.sync {
                runtime.harness.log.events.filter { $0.kind == Event.pass && $0["by"]?.string == Runtime.demoBy }
                    .compactMap { $0["answers"]?.object?["react.face"]?.object?["choice"]?.string }
            }
        }
        func hook(_ name: String, _ tool: String? = nil) {
            runtime.home.sync {
                runtime.hook(HookLine(agent: "claude", hook: name, session: "s1", cwd: "/tmp/notes", tool: tool, ts: 0), received: 0)
            }
            settle()
        }
        settle()
        XCTAssertEqual(due(), "0", "the prompt is due")
        XCTAssertEqual(forced(), [], "nothing before the agent's prompt")
        XCTAssertTrue(runtime.home.sync { runtime.labeler is ScriptLabeler }, "the script's readings")
        hook("SessionStart")  // not in the script: it passes by
        hook("UserPromptSubmit")
        XCTAssertEqual(forced(), ["curious"])
        XCTAssertEqual(due(), "3", "the brain's answer and the poke are done; the run is due")
        hook("PreToolUse", "Read")
        hook("PostToolUse", "Read")  // a read, where the script has a run: it passes by
        XCTAssertEqual(forced(), ["curious"], "still waiting for the run")
        hook("PreToolUse", "Bash")
        hook("PostToolUseFailure", "Bash")
        XCTAssertEqual(forced(), ["curious", "annoyed"])
        XCTAssertEqual(due(), "5", "over: the step count")
        for _ in 0..<Int((Runtime.demoTail + 2) * 10) where over.all.isEmpty { Thread.sleep(forTimeInterval: 0.1) }
        XCTAssertEqual(over.all, ["over"], "it ends after its tail")
        XCTAssertNil(runtime.home.sync { runtime.labeler }, "the runtime's own labeler again, none here")
    }


    /// When the agent leaves a step out (one it skipped, or a call it
    /// was refused), the next agent step's hook moves the script on to it,
    /// without the steps between, rather than wait for good.
    func testALiveDemoGoesOnWhenTheAgentLeavesAStepOut() throws {
        let runtime = try makeRuntime(FakeTransport())
        let script = try DemoScript("""
            {"agent": "prompt", "text": "Go"}
            {"agent": "run", "cmd": "git diff --stat", "by": "reviewer"}
            {"brain": {"react.face": "curious"}, "after": 0}
            {"agent": "reply", "text": "Looks good.", "by": "reviewer"}
            {"brain": {"react.face": "happy"}, "after": 0}
            """)
        let cursor = dir.appendingPathComponent("demo-cursor")
        runtime.home.sync { runtime.play(script, live: true, cursor: cursor) }
        func settle() { runtime.home.sync {}; Thread.sleep(forTimeInterval: 0.1); runtime.home.sync {} }
        func hook(_ name: String) {
            runtime.home.sync { runtime.hook(HookLine(agent: "claude", hook: name, session: "s1", cwd: "/tmp/notes", ts: 0), received: 0) }
            settle()
        }
        settle()
        hook("UserPromptSubmit")
        hook("SubagentStop")  // the reviewer's command never ran
        let forced = runtime.home.sync {
            runtime.harness.log.events.filter { $0.kind == Event.pass && $0["by"]?.string == Runtime.demoBy }
                .compactMap { $0["answers"]?.object?["react.face"]?.object?["choice"]?.string }
        }
        XCTAssertEqual(forced, ["happy"], "the left-out step's answer is left out too")
        XCTAssertEqual((try? String(contentsOf: cursor, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines), "5")
    }

    /// A live demo hears the agent from when it's readied, while its device
    /// is awaited: a prompt sent before it starts is its first step. Its
    /// cursor says -1 until then.
    func testALiveDemoKeepsTheHooksFromBeforeItStarts() throws {
        let runtime = try makeRuntime(FakeTransport())
        let script = try DemoScript("""
            {"agent": "prompt", "text": "Go"}
            {"brain": {"react.face": "curious"}, "after": 0}
            """)
        let cursor = dir.appendingPathComponent("demo-cursor")
        runtime.home.sync {
            let player = runtime.demo(script, live: true, cursor: cursor)
            XCTAssertEqual((try? String(contentsOf: cursor, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines), "-1",
                           "not started")
            runtime.hook(HookLine(agent: "claude", hook: "UserPromptSubmit", session: "s1", cwd: "/tmp/notes", ts: 0), received: 0)
            player.start()
        }
        runtime.home.sync {}; Thread.sleep(forTimeInterval: 0.2); runtime.home.sync {}
        let forced = runtime.home.sync {
            runtime.harness.log.events.filter { $0.kind == Event.pass && $0["by"]?.string == Runtime.demoBy }
                .compactMap { $0["answers"]?.object?["react.face"]?.object?["choice"]?.string }
        }
        XCTAssertEqual(forced, ["curious"])
    }

    /// With no agent, a compact sends what each agent sends once it has
    /// compacted its context: Claude's `SessionStart` with the source
    /// `compact`, Codex's `PostCompact`. Either is a session start whose
    /// context was compacted, while the turn goes on working.
    func testADemoWithNoAgentCompactsAsClaudeDoes() throws { try compactsWithNoAgent("claude") }
    func testADemoWithNoAgentCompactsAsCodexDoes() throws { try compactsWithNoAgent("codex") }

    /// characters/DEMOS.md: with no agent, each `session` a script names is
    /// a session of its own, started before its first step, a thread
    /// beside the first: two working at once, then one failing.
    func testADemoWithNoAgentRunsSeveralSessions() throws {
        let transport = FakeTransport()
        let runtime = try makeRuntime(transport)
        try runtime.start()
        defer { runtime.stop() }
        connect(transport, runtime)
        let script = try DemoScript("""
            {"demo": 1, "title": "Two"}
            {"agent": "prompt", "text": "Go", "after": 0}
            {"agent": "prompt", "text": "And you", "session": "docs", "after": 0}
            {"agent": "reply", "text": "Oops", "fails": true, "session": "docs", "after": 0, "takes": 0.1}
            """)
        runtime.home.sync { runtime.play(script) }
        eventually("both sessions, and the failure") {
            runtime.home.sync { runtime.harness.log.events.contains { $0.specificType == "StopFailure" } }
        }
        let sessions = runtime.home.sync { Set(runtime.harness.log.events.compactMap(\.session)) }
        XCTAssertEqual(sessions, ["demo", "demo-docs"])
        XCTAssertEqual(runtime.home.sync { runtime.core.snapshot(at: runtime.options.clock()).working }, 1, "the first still works")
    }

    /// characters/DEMOS.md, with no agent: a todo sends the list's counts;
    /// a wait moves the clock on where it can be moved (headless), here
    /// past a long turn's 8 minutes; a run that `waits` lets the next steps
    /// play while its request waits; and a hold, a second on, dismisses
    /// that request on Boop.
    func testADemoTicksOffItsListWaitsAndHolds() throws {
        let transport = FakeTransport()
        var options = try options(transport)
        let skew = OSAllocatedUnfairLock(initialState: Int64(0))
        let clock = options.clock
        options.clock = { clock() + skew.withLock { $0 } }
        options.advance = { ms in skew.withLock { $0 += ms } }
        let runtime = try Runtime(options)
        try runtime.start()
        defer { runtime.stop() }
        connect(transport, runtime)
        let script = try DemoScript("""
            {"agent": "prompt", "text": "Go", "after": 0}
            {"agent": "todo", "todos": "2/4", "after": 0, "takes": 0}
            {"you": "wait", "minutes": 8, "after": 0}
            {"agent": "run", "cmd": "npm install", "ask": 30, "waits": true, "after": 0}
            {"you": "hold", "after": 0}
            """)
        runtime.home.sync { runtime.play(script) }
        eventually("the hold") { runtime.home.sync { runtime.harness.log.events.contains { $0.specificType == Core.dismissGesture } } }
        let hooks = runtime.home.sync { runtime.harness.log.events.filter { $0.agent != nil && $0.type == .tool }.map(\.specificType) }
        XCTAssertEqual(hooks.suffix(2), ["PreToolUse", "PermissionRequest"], "still waiting: nobody allowed it")
        let states = transport.sent.filter { $0.hasPrefix(#"{"t":"state""#) }
        XCTAssertTrue(states.contains { $0.contains(#""tier2""#) && $0.contains(#""todo":{"done":2,"total":4}"#) }, "\(states)")
        XCTAssertTrue(states.contains { $0.contains(#""attn""#) })
        runtime.home.sync {
            let now = runtime.core.snapshot(at: runtime.options.clock())
            XCTAssertNil(now.attn, "dismissed")
            XCTAssertEqual(now.idle, 1)
        }
    }

    func compactsWithNoAgent(_ agent: String) throws {
        let transport = FakeTransport()
        let runtime = try makeRuntime(transport)
        try runtime.start()
        defer { runtime.stop() }
        connect(transport, runtime)
        let script = try DemoScript("""
            {"demo": 1, "title": "The wall", "agent": "\(agent)"}
            {"agent": "prompt", "text": "Go", "after": 0}
            {"agent": "compact", "summary": "Where it was.", "after": 0, "takes": 0.1}
            {"agent": "reply", "text": "Done.", "after": 30}
            """)
        runtime.home.sync { runtime.play(script) }
        eventually("\(agent): the compaction") {
            runtime.home.sync { runtime.harness.log.events.filter { $0.kind == Event.kind(.session, .start) }.count == 2 }
        }
        let starts = runtime.home.sync {
            runtime.harness.log.events.filter { $0.kind == Event.kind(.session, .start) }
                .map { "\($0.specificType) \($0["source"]?.string ?? "")" }
        }
        XCTAssertEqual(starts, ["SessionStart startup", agent == "claude" ? "SessionStart compact" : "PostCompact compact"], agent)
        XCTAssertEqual(runtime.home.sync { runtime.core.snapshot(at: runtime.options.clock()).doing }, "working",
                       "\(agent): the turn goes on")
    }

    /// A live demo's compact waits for the agent to say it compacted: a
    /// session start that isn't one passes by.
    func testALiveDemoWaitsForClaudesCompaction() throws { try waitsForTheCompaction("claude", ("SessionStart", "compact")) }
    func testALiveDemoWaitsForCodexsCompaction() throws { try waitsForTheCompaction("codex", ("PostCompact", nil)) }

    func waitsForTheCompaction(_ agent: String, _ compacted: (hook: String, source: String?)) throws {
        let runtime = try makeRuntime(FakeTransport())
        let script = try DemoScript("""
            {"agent": "prompt", "text": "Go"}
            {"agent": "compact", "summary": "Where it was."}
            {"brain": {"react.face": "curious"}, "after": 0}
            {"agent": "reply", "text": "Done."}
            """)
        let cursor = dir.appendingPathComponent("demo-cursor-\(agent)")
        runtime.home.sync { runtime.play(script, live: true, cursor: cursor) }
        func settle() { runtime.home.sync {}; Thread.sleep(forTimeInterval: 0.1); runtime.home.sync {} }
        func due() -> String? { (try? String(contentsOf: cursor, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) }
        func hook(_ name: String, source: String? = nil) {
            runtime.home.sync {
                var line = HookLine(agent: agent, hook: name, session: "s1", cwd: "/tmp/notes", ts: 0)
                line.source = source
                runtime.hook(line, received: 0)
            }
            settle()
        }
        settle()
        hook("UserPromptSubmit")
        XCTAssertEqual(due(), "1", "\(agent): the compact is due")
        hook("SessionStart", source: "resume")
        XCTAssertEqual(due(), "1", "\(agent): a session start that isn't a compaction passes by")
        hook(compacted.hook, source: compacted.source)
        XCTAssertEqual(due(), "3", "\(agent): compacted, and the brain's answer done")
        let forced = runtime.home.sync {
            runtime.harness.log.events.filter { $0.kind == Event.pass && $0["by"]?.string == Runtime.demoBy }
                .compactMap { $0["answers"]?.object?["react.face"]?.object?["choice"]?.string }
        }
        XCTAssertEqual(forced, ["curious"], agent)
    }

    /// The only buddy goes by the name you gave it at setup (`long-term.md`,
    /// here Pip): your prompt saying it counts as saying its name, and the
    /// brain hears it by that name.
    func testTheOnlyBuddyGoesByTheNameYouGaveIt() throws {
        let runtime = try makeRuntime(FakeTransport())
        func prompt(_ text: String) -> (facts: [String: JSONValue], line: String?) {
            runtime.home.sync {
                var line = HookLine(agent: "claude", hook: "UserPromptSubmit", session: "s1", cwd: "/tmp/jetpack", ts: 0)
                line.prompt = text
                runtime.hook(line, received: runtime.options.clock())
                return (runtime.harness.log.events.last { $0.type == .prompt }?.data ?? [:], runtime.pipeline.views.last?.line)
            }
        }
        let pip = prompt("thanks pip!")
        XCTAssertEqual(pip.facts["named"], .array(["Pip"]))
        XCTAssertTrue(pip.line?.hasSuffix("and said Pip's name.") == true, pip.line ?? "")
        let own = prompt("thanks \(creature)!")
        XCTAssertNotNil(own.facts["length"])
        XCTAssertNil(own.facts["named"], "the pack's name isn't its name")
        runtime.home.sync {
            XCTAssertEqual(runtime.buddy.name, "Pip")
            let log = runtime.harness.log.view(now: runtime.options.clock())
            XCTAssertEqual(runtime.mood.questions(now: nil, log: log).first?.text, "After NOW, what is Pip's mood?")
            let state = runtime.harness.prompt(for: runtime.harness.log.events.last { $0.type == .prompt }!)
            XCTAssertTrue(state.contains("\n\(creature) goes by Pip here: the name the person gave it.\nHow to read HISTORY"),
                          "the pack's words use its own name, so the guide says who that is")
            XCTAssertTrue(state.contains("NOW (") && state.contains("and said Pip's name."))
        }
    }

    /// A reading that comes once its session moved on (a slow labeler takes
    /// up to `AppleIntelligenceLabeler.timeout`) is dropped: a prompt's
    /// once its turn ended, as the brain heard the turn end; a last
    /// message's once the next turn started. One that comes in time is
    /// logged.
    func testAReadingAfterItsTurnIsDropped() throws {
        struct Slow: PromptLabeler {
            func label<Of: ReadingText>(_ text: String, as: Of.Type) async -> Reading<Of>.Labels? {
                try? await Task.sleep(for: .milliseconds(200))
                return try? .init(json: ["kind": Of.self == MessageText.self ? "answer" : "fix"])
            }
        }
        var options = try options(nil)
        let logged = Lines()
        options.log = { logged.add($0) }
        options.labeler = Slow()
        let runtime = try Runtime(options)
        func hook(_ name: String, prompt: String? = nil, message: String? = nil) {
            runtime.home.sync {
                var line = HookLine(agent: "claude", hook: name, session: "s1", cwd: "/tmp/jetpack", ts: 0)
                line.prompt = prompt
                line.message = message
                runtime.hook(line, received: runtime.options.clock())
            }
        }
        func readings(_ kind: Event.Kind = .prompt) -> [Event] { runtime.home.sync { runtime.harness.log.events.filter { $0.type == kind } } }
        hook("UserPromptSubmit", prompt: "fix the login")
        hook("Stop")
        eventually("the late reading came") { logged.all.contains { $0.hasPrefix("prompt: claude's session s1 moved on before its reading") } }
        XCTAssertEqual(readings().count, 0, "dropped")
        hook("UserPromptSubmit", prompt: "now the docs")
        eventually("the reading in time") { readings().count == 1 }
        XCTAssertEqual(readings().first?["kind"], "fix")
        hook("Stop", message: "The docs are in.")
        hook("UserPromptSubmit")
        eventually("the late message's reading came") {
            logged.all.contains { $0.hasPrefix("last_message: claude's session s1 moved on before its reading") }
        }
        XCTAssertEqual(readings(.lastMessage).count, 0, "dropped")
        hook("Stop", message: "It's in the README.")
        eventually("the message's reading in time") { readings(.lastMessage).count == 1 }
        XCTAssertEqual(readings(.lastMessage).first?["kind"], "answer")
        XCTAssertFalse(runtime.home.sync { runtime.harness.log.events.contains { $0.agent != nil && $0["message"] != nil } }, "no message logged")
    }
}

/// What a runtime in debug mode logged and printed. Not nested in a test:
/// the shim's runner generator would take it for the test class.
final class DebugLines: @unchecked Sendable {
    let lock = NSLock()
    var log: [String] = []
    var printed: [String] = []
}

/// Lines gathered from any thread, for tests.
final class Lines: @unchecked Sendable {
    let lock = NSLock()
    var all: [String] { lock.withLock { stored } }
    private var stored: [String] = []
    func add(_ line: String) { lock.withLock { stored.append(line) } }
}

/// Waits up to `timeout` for `condition`, checking every 20 ms, then checks
/// it: how every test waits on another thread.
func eventually(_ what: String, timeout: TimeInterval = 3, _ condition: () -> Bool) {
    let deadline = Date().addingTimeInterval(timeout)
    while !condition() && Date() < deadline { Thread.sleep(forTimeInterval: 0.02) }
    XCTAssertTrue(condition(), what)
}
