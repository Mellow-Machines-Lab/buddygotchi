import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

/// Every lock and unlock of the Mac: the detector makes the events, the view
/// their lines, and the rule picks a wave, a snub or the nap (`MomentRule.bye`, `hello`).
final class LockTests: XCTestCase {

    /// Every lock and unlock is an event, once however many of the Mac's
    /// notifications say so, and a lock too short to be an away is one too.
    func testEveryLockAndUnlockIsAnEventOnce() {
        var d = PresenceDetector()
        XCTAssertEqual(d.signal(.locked, at: t0).map(\.kind), ["lock_start"])
        XCTAssertEqual(d.signal(.locked, at: t0 + 1), [], "a fast-user-switch's notification says so again")
        let unlock = d.signal(.unlocked, at: t0 + minute)
        XCTAssertEqual(unlock.map(\.kind), ["lock_end"])
        XCTAssertEqual(unlock.first?["since"]?.int, t0)
        XCTAssertEqual(d.signal(.unlocked, at: t0 + minute + 1), [])
        XCTAssertFalse(d.away)
    }

    /// The away's 10 minutes are unchanged by the lock's events: an unlock
    /// past them with no tick seen makes the away first, then the unlock.
    func testALongLockStaysAnAwayAfterTenMinutes() {
        XCTAssertEqual(PresenceDetector.Config().lockAwayMs, 10 * minute)
        var d = PresenceDetector()
        _ = d.signal(.locked, at: t0)
        XCTAssertEqual(d.signal(.unlocked, at: t0 + 10 * minute - 1).map(\.kind), ["lock_end"])
        _ = d.signal(.locked, at: t0 + 20 * minute)
        XCTAssertEqual(d.signal(.unlocked, at: t0 + 30 * minute).map(\.kind), ["presence_start", "lock_end"])
    }

    /// The lines give facts only: a lock says how long since the last, in
    /// hours from `lockWhileMs` and in minutes under it, and an unlock how long it was
    /// locked.
    func testTheLinesSayHowLong() {
        XCTAssertEqual(EventLine.lockWhileMs, 180 * minute)
        XCTAssertEqual(EventLine.locked(sinceLastMs: nil), "You locked the Mac, first time in a while.")
        XCTAssertEqual(EventLine.locked(sinceLastMs: 3 * 60 * minute), "You locked the Mac, first time in 3 h.")
        XCTAssertEqual(EventLine.locked(sinceLastMs: 59 * minute), "You locked the Mac again, 59 min after the last time.")
        XCTAssertEqual(EventLine.locked(sinceLastMs: 1000), "You locked the Mac again, under a minute after the last time.")
        XCTAssertEqual(EventLine.unlocked(afterMs: 2 * minute), "You unlocked the Mac after 2 min.")
    }

    /// Each short lock and unlock has a line and no pass: the rules answer
    /// it. One reaction at a long unlock: the unlock ending an away has no
    /// line, so no wave, and the back is the only one, which wakes a pass.
    func testALongUnlockIsOneReaction() throws {
        let rig = CoreRig()
        func lock(_ e: Event) -> [ViewEvent] { events(rig.note(Fx(rig.pipeline.lock(e)))) }
        let first = try XCTUnwrap(lock(PresenceDetector.lockEvent(at: rig.now)).first)
        XCTAssertEqual(first.line, "You locked the Mac, first time in a while.")
        XCTAssertEqual(first.name, "lock start")
        XCTAssertFalse(first.wakesBrain, "the rules' own")
        let locked = rig.now
        rig.now += 2 * minute
        let short = try XCTUnwrap(lock(PresenceDetector.unlockEvent(since: locked, at: rig.now)).first)
        XCTAssertEqual(short.line, "You unlocked the Mac after 2 min.")

        rig.now += 3 * minute
        let again = rig.now
        XCTAssertEqual(lock(PresenceDetector.lockEvent(at: again)).first?.line, "You locked the Mac again, 5 min after the last time.")
        rig.now += 3 * 60 * minute
        rig.note(Fx(rig.pipeline.presence(PresenceDetector.awayEvent(why: "locked", since: again, at: again + 10 * minute))))
        XCTAssertEqual(lock(PresenceDetector.unlockEvent(since: again, at: rig.now)), [], "the unlock ending an away has no line of its own")
        rig.now += 1000
        let back = events(rig.note(Fx(rig.pipeline.presence(PresenceDetector.backEvent(why: "unlocked", at: rig.now)))))
        XCTAssertEqual(back.map(\.line), ["You came back to the Mac after 3 hours away."])
        XCTAssertTrue(back[0].wakesBrain)
    }

    /// The narration's two rows, and the board's words for them fit a sign.
    func testTheNarration() {
        let lock = Narration.of(PresenceDetector.lockEvent(at: t0), line: nil), unlock = Narration.of(PresenceDetector.unlockEvent(since: t0, at: t0 + 1), line: nil)
        XCTAssertEqual(lock?.cause, "You locked the Mac.")
        XCTAssertEqual(unlock?.cause, "You unlocked the Mac.")
        XCTAssertEqual(lock?.fact, "you locked the Mac")
        XCTAssertEqual(unlock?.fact, "you unlocked it")
    }

    let lines = [TaggedLine(tags: ["bye"], text: "see ya!"), TaggedLine(tags: ["bye", "night"], text: "nite nite"), TaggedLine(tags: ["bye", "working"], text: "i got this"),
                 TaggedLine(tags: ["hello"], text: "oh, hi!")]

    /// Pins `MomentRule.bye` and an unlock's `hello`, the whole table: a
    /// snub when cross; good night and the nap at a night lock with no
    /// agent working, once; a real wave from the evening on, and after a stay of
    /// 3 hours or more (`longStayMs`), but not twice in an hour; a slight wave at
    /// any other lock, and at every unlock.
    func testTheWaveIsARule() {
        XCTAssertEqual(MomentRule.longStayMs, 180 * minute)
        XCTAssertEqual(MomentRule.wavedMs, 60 * minute)
        let unlock = Event(at: 0, source: .mac, type: .lock, phase: .end, specificType: "screen")
        func wave(lock: Bool = true, stayed: Int64? = nil, _ part: String = "day", working: Bool = false, mood: String = "calm", waved: Bool = false) -> MomentRule.Wave? {
            lock ? MomentRule.bye(stayedMs: stayed, day: [part], working: working, mood: mood, waved: waved)
                : MomentRule.hello(unlock, facts: [:], mood: mood)?.wave
        }
        XCTAssertEqual(MomentRule.hello(unlock, facts: [:], mood: "calm")?.asksBrain, false, "an unlock's hello is the rule's")
        XCTAssertEqual(wave(stayed: 90 * minute, "morning"), .slight, "the morning's first coffee is no goodbye")
        XCTAssertEqual(wave(stayed: 180 * minute), .wave, "a long stay")
        XCTAssertEqual(wave(stayed: 180 * minute - 1), .slight)
        XCTAssertEqual(wave(), .slight, "nobody saw you come")
        XCTAssertEqual(wave(stayed: 30 * minute, "evening"), .wave, "the day's end, whatever lock came before it")
        XCTAssertEqual(wave(stayed: 2 * minute, "evening", waved: true), .slight, "two goodbyes in an hour are one too many")
        XCTAssertEqual(wave(lock: false), .slight, "an unlock is routine")
        XCTAssertEqual(wave(lock: false, "night"), .slight, "an unlock never naps")
        XCTAssertEqual(wave(stayed: minute, "night"), .nap, "a night lock naps, however soon after the last")
        XCTAssertEqual(MomentRule.bye(stayedMs: minute, day: ["night"], working: false, mood: "calm", said: true, manners: MomentRule.own), .slight, "good night is said once")
        XCTAssertEqual(wave("night", working: true, waved: true), .slight, "it keeps watching")
        XCTAssertEqual(wave("night", working: true), .wave)
        for mood in ["cross"] {
            XCTAssertEqual(wave(mood: mood), .snub)
            XCTAssertEqual(wave(lock: false, mood: mood), .snub)
            XCTAssertEqual(wave("night", mood: mood), .snub, "no nap in a huff")
        }
        XCTAssertEqual(wave("evening", mood: "sad"), .wave, "only cross snubs")
        // You stopping for the day: good night, an agent working or not, and no nap but the night's.
        func stop(_ part: String = "day", working: Bool = false, mood: String = "calm") -> MomentRule.Wave {
            MomentRule.bye(stayedMs: minute, day: [part], working: working, mood: mood, stopping: true)
        }
        XCTAssertEqual(stop(), .night, "however soon after the last")
        XCTAssertEqual(stop(working: true), .night)
        XCTAssertEqual(stop("night", working: true), .night)
        XCTAssertEqual(stop("night"), .nap, "the night's nap is still its")
        XCTAssertEqual(stop(mood: "cross"), .snub)
        // Told to hush: slight at any lock, and still a snub when cross.
        for part in ["evening", "night"] {
            XCTAssertEqual(MomentRule.bye(stayedMs: nil, day: [part], working: false, mood: "calm", stopping: true, hushed: true), .slight)
            XCTAssertEqual(MomentRule.bye(stayedMs: nil, day: [part], working: false, mood: "cross", hushed: true), .snub)
        }
    }

    /// Pins `MomentRule.stopping`: a lock from 45 minutes before the hour
    /// you usually stop, the median of your days' last locks with 5 kept,
    /// and only the first such lock of the day.
    func testStoppingForTheDay() {
        XCTAssertEqual(MomentRule.stopEarlyMinutes, 45)
        var u = Normals.Usual()
        u.stopMinutes = [780, 800, 780, 760, 780]
        XCTAssertEqual(u.stop, 780)
        XCTAssertTrue(MomentRule.stopping(minutes: 735, usual: u))
        XCTAssertFalse(MomentRule.stopping(minutes: 734, usual: u), "a lock for lunch")
        XCTAssertTrue(MomentRule.stopping(minutes: 1000, usual: u))
        u.lockedToday = 400
        XCTAssertTrue(MomentRule.stopping(minutes: 740, usual: u), "an earlier lock today was before it")
        u.lockedToday = 740
        XCTAssertFalse(MomentRule.stopping(minutes: 760, usual: u), "good night was said: once a day")
        u.lockedToday = nil
        u.stopMinutes = [780, 780, 780, 780]
        XCTAssertFalse(MomentRule.stopping(minutes: 780, usual: u), "4 days kept: no usual hour yet")
    }

    /// The wave as it plays, with no pass: a slight one is the slighter
    /// motion in silence with no sign; a real one the `bye` with a word and
    /// one of the pack's bye lines for the moment; a snub the mood's face
    /// and nothing else; the nap a real wave, and it sleeps.
    func testTheWaveAsItPlays() throws {
        var queued: [Moment] = [], napped: [Int64] = []
        var tags = ["day"], moment: [String] = [], mood = "calm", stayed: Int64? = 180 * minute
        let react = MomentOutput(queue: { r, _ in queued.append(r) }, blocked: { nil }, manners: MomentRule.own, calendar: { _ in tags }, replies: lines,
                                 moment: { _ in moment }, nap: { napped.append($0) },
                                 moodFace: { _ in mood == "cross" ? "grumpy" : "calm" }, moodID: { _ in mood },
                                 moodLevel: { _ in mood == "cross" ? 2 : 1 })
        let log = Transcript.log().view(now: t0)
        let lock = PresenceDetector.lockEvent(at: t0), unlock = PresenceDetector.unlockEvent(since: t0, at: t0 + 1)
        func play(_ e: Event) throws -> String {
            let facts: [String: JSONValue] = stayed.map { [TranscriptView.stayedFact: .int($0)] } ?? [:]
            let ruled = try XCTUnwrap(react.ruled(e, facts: facts, log: log))
            return try XCTUnwrap(react.play(ruled, about: e, log: log)?.message)
        }
        let real = try play(lock)
        XCTAssertTrue(MomentRule.Greeting.bye.clips.contains(queued.last?.reply ?? ""))
        XCTAssertEqual(queued.last?.sign, "see ya!")
        XCTAssertEqual(queued.last?.loops, 2, "medium")
        XCTAssertEqual(queued.last?.mood, "calm", "in the mood's own face")
        XCTAssertNil(queued.last?.anim, "no move but the wave")
        XCTAssertTrue(real.contains("moment (medium), waving, holding up a sign: \"see ya!\""), real)
        if !Recording.all.isEmpty { XCTAssertEqual(queued.last?.say?.takes.isEmpty, false, "with a word") }

        stayed = 5 * minute
        let slight = try play(lock)
        XCTAssertTrue(MomentRule.Greeting.slightBye.clips.contains(queued.last?.reply ?? ""))
        XCTAssertEqual(queued.last?.say?.takes, [], "in silence")
        XCTAssertNil(queued.last?.sign)
        XCTAssertEqual(queued.last?.loops, 1)
        XCTAssertTrue(slight.hasSuffix("(small), waving."), slight)
        _ = try play(unlock)
        XCTAssertTrue(MomentRule.Greeting.slightHello.clips.contains(queued.last?.reply ?? ""), "an unlock's is slight")
        XCTAssertNil(queued.last?.sign)
        // An unlock after a while greets as a hello does, still small and in silence.
        let later = try XCTUnwrap(react.ruled(unlock, facts: ["locked_ms": .int(20 * minute)], log: log))
        _ = react.play(later, about: unlock, log: log)
        XCTAssertTrue(MomentRule.Greeting.hello.clips.contains(queued.last?.reply ?? ""), queued.last?.reply ?? "none")
        XCTAssertEqual(queued.last?.loops, 1)
        XCTAssertNil(queued.last?.sign)

        moment = ["working"]
        stayed = 180 * minute
        _ = try play(lock)
        XCTAssertEqual(queued.last?.sign, "i got this", "it keeps watching")
        XCTAssertEqual(napped, [])

        moment = []
        tags = ["night"]
        let night = try play(lock)
        XCTAssertTrue(MomentRule.Greeting.night.clips.contains(queued.last?.reply ?? ""), "good night is a real wave")
        XCTAssertTrue(["see ya!", "nite nite"].contains(queued.last?.sign ?? ""), "\(String(describing: queued.last?.sign))")
        XCTAssertEqual(napped, [t0], "and it sleeps")
        XCTAssertTrue(night.contains(", waving, and going to sleep"), night)

        // You stopping for the day, in the afternoon with an agent at work:
        // good night's wave and one of the night's signs, and no nap.
        var kept = Normals.opening(day: "2026-11-07", Normals())
        kept.days = (1...5).map { Normals.Day(day: "2026-11-0\($0)") } + kept.days
        for i in 0..<5 { kept.days[i].lastLockAt = 600 * minute }
        react.remarking = MomentOutput.Remarking(normals: { kept }, minutes: { Int($0 / 60_000) % 1440 })
        tags = ["day"]
        moment = ["working"]
        napped = []
        stayed = 5 * minute
        let stopLock = PresenceDetector.lockEvent(at: 600 * minute)
        let stopped = try play(stopLock)
        XCTAssertTrue(MomentRule.Greeting.night.clips.contains(queued.last?.reply ?? ""), "good night is a real wave")
        XCTAssertEqual(queued.last?.sign, "nite nite", "the night's sign, at any hour")
        XCTAssertEqual(queued.last?.loops, 2)
        XCTAssertEqual(napped, [], "an agent may still work: no sleep")
        XCTAssertTrue(stopped.contains("moment (medium), waving, holding up a sign"), stopped)
        react.remarking = nil
        moment = []
        tags = ["night"]

        mood = "cross"
        napped = []
        _ = try play(lock)
        XCTAssertNil(queued.last?.reply, "a snub: no wave")
        XCTAssertNil(queued.last?.sign, "and no sign")
        XCTAssertEqual(queued.last?.say?.takes, [], "nor a word")
        XCTAssertEqual(queued.last?.mood, "grumpy", "its cross face")
        XCTAssertEqual(napped, [], "nor the nap")
    }

    /// Told to hush, Boop's bye and hello stay silent: a slight wave, small,
    /// in a calm face, with no sign and no word, even where the
    /// lock or the unlock would get a real wave in a happy mood. Your words
    /// end it, and the real wave is back.
    func testTheHushKeepsTheByeAndTheHelloSilent() throws {
        var queued: [Moment] = [], hushed = true
        let react = MomentOutput(queue: { r, _ in queued.append(r) }, blocked: { nil }, manners: MomentRule.own, calendar: { _ in ["day"] },
                                 replies: lines, hushed: { _ in hushed }, talk: { hushed ? .quiet : .normal }, moodFace: { _ in "happy" }, moodID: { _ in "happy" })
        let log = Transcript.log()
        let lock = PresenceDetector.lockEvent(at: t0), unlock = PresenceDetector.unlockEvent(since: t0 - 2 * 3_600_000, at: t0)
        let stayed: [String: JSONValue] = [TranscriptView.stayedFact: .int(MomentRule.longStayMs)]
        for (e, facts, clips) in [(lock, stayed, MomentRule.Greeting.slightBye.clips),
                                  (unlock, ["locked_ms": .int(2 * 3_600_000)], MomentRule.Greeting.slightHello.clips)] {
            let ruled = try XCTUnwrap(react.ruled(e, facts: facts, log: log.view(now: t0)))
            let result = react.play(ruled, about: e, log: log.view(now: t0))
            let said = try XCTUnwrap(result?.message, "\(String(describing: result)) \(ruled)")
            XCTAssertTrue(clips.contains(queued.last?.reply ?? ""), "a slight wave: \(queued.last?.reply ?? "none")")
            XCTAssertNil(queued.last?.sign, "no sign")
            XCTAssertEqual(queued.last?.say?.takes ?? [], [], "no word")
            XCTAssertEqual(queued.last?.loops, 1, "small")
            XCTAssertEqual(queued.last?.mood, "calm", "the hush's calm face, not a happy one")
            XCTAssertTrue(said.hasSuffix("(small), waving."), said)
        }
        // Your words end the hush: a lock after a long stay waves for real.
        hushed = false
        let later = PresenceDetector.lockEvent(at: t0 + 2000)
        let ruled = try XCTUnwrap(react.ruled(later, facts: stayed, log: log.view(now: t0 + 2000)))
        _ = react.play(ruled, about: later, log: log.view(now: t0 + 2000))
        XCTAssertEqual(queued.last?.sign, "see ya!")
        XCTAssertEqual(queued.last?.mood, "happy")
    }

    /// You say bye, Boop waves you off, and you lock the Mac: one goodbye,
    /// then a small wave. A lock long after your bye waves for real again,
    /// and at night it still sleeps.
    func testALockAfterYourByeIsNoSecondGoodbye() throws {
        for (after, second) in [(Int64(10_000), false), (10 * minute, true)] {
            let rig = CoreRig()
            var queued: [Moment] = []
            let writer = Runtime.BuddySetup(buddy: rig.pipeline.buddy, steering: RuntimeTests.steering, reactions: Reactions(),
                                    queue: { r, p in queued.append(r); p.finish(.done) }, speaks: { false }, talk: { .normal })
            _ = Runtime.brain(rig.pipeline, writer)
            stay(rig)
            rig.pipeline.harness.emit(Event.did("Boop replied bye", for: nil, action: MomentOutput.outputName, by: "brain", facts: ["reply": "bye"], at: rig.now))
            rig.now += after
            rig.pipeline.lock(PresenceDetector.lockEvent(at: rig.now))
            let clips = second ? MomentRule.Greeting.bye.clips : MomentRule.Greeting.slightBye.clips
            XCTAssertTrue(clips.contains(queued.last?.reply ?? ""), "\(after) ms after: \(queued.last?.reply ?? "-")")
            XCTAssertEqual(queued.last?.sign == nil, !second)
        }
    }

    /// You came to the Mac, and stay for `MomentRule.longStayMs`.
    private func stay(_ rig: CoreRig) {
        rig.pipeline.lock(PresenceDetector.unlockEvent(since: rig.now - minute, at: rig.now))
        rig.now += MomentRule.longStayMs
        rig.wait(1000)  // the harness's clock is its inputs'
    }

    /// Through the pipeline, as the app runs: a lock plays its wave with
    /// no brain at all, recorded as the rule's, under the lock's line.
    func testALockPlaysWithNoBrain() throws {
        let rig = CoreRig()
        var queued: [Moment] = []
        let writer = Runtime.BuddySetup(buddy: rig.pipeline.buddy, steering: RuntimeTests.steering, reactions: Reactions(),
                                queue: { r, p in queued.append(r); p.finish(.done) }, speaks: { false }, talk: { .normal })
        _ = Runtime.brain(rig.pipeline, writer)
        rig.pipeline.brain = false
        stay(rig)
        queued = []
        let step = rig.pipeline.lock(PresenceDetector.lockEvent(at: rig.now))
        XCTAssertEqual(queued.count, 1)
        XCTAssertTrue(MomentRule.Greeting.bye.clips.contains(queued.last?.reply ?? ""), "after a long stay: a real wave")
        let did = try XCTUnwrap(step.recorded.first { $0.kind == Event.did && $0.action == MomentOutput.outputName })
        XCTAssertEqual(did["by"]?.string, "rule")
        XCTAssertEqual(step.views.map(\.wakesBrain), [false], "and no pass")
        rig.now += 2 * minute
        rig.pipeline.lock(PresenceDetector.unlockEvent(since: rig.now - 2 * minute, at: rig.now))
        XCTAssertTrue(MomentRule.Greeting.slightHello.clips.contains(queued.last?.reply ?? ""), "the unlock: a slight one")
        // Hushed (`Core.quiet`), a lock that would wave for real is slight, and calm.
        rig.now += 2 * MomentRule.lockWhileMs
        rig.core.quiet(at: rig.now)
        rig.pipeline.lock(PresenceDetector.lockEvent(at: rig.now))
        XCTAssertTrue(MomentRule.Greeting.slightBye.clips.contains(queued.last?.reply ?? ""), "hushed: a slight one")
        XCTAssertEqual(queued.last?.mood, "calm")
        // Something needs you: the screen is its, and nothing plays.
        rig.send(.needsYou, tool: "Bash")
        rig.now += minute
        rig.pipeline.lock(PresenceDetector.lockEvent(at: rig.now))
        XCTAssertEqual(queued.count, 3)
    }

    /// The nap sleeps at once with an agent's session open; work or a request
    /// shows over it; and you showing up ends it.
    func testTheNapSleepsUntilYouShowUp() {
        let rig = CoreRig()
        let doing = { rig.core.snapshot(at: rig.now).doing }
        rig.note(Fx(rig.pipeline.agent(Event(at: rig.now, source: .claude, type: .session, phase: .start, specificType: "SessionStart", session: "s"))))
        XCTAssertEqual(doing(), "idle")
        rig.core.nap(at: rig.now)
        XCTAssertEqual(doing(), "asleep")
        rig.now += 1000
        rig.pipeline.poke(at: rig.now)
        XCTAssertEqual(doing(), "idle", "a touch wakes it")
        rig.core.nap(at: rig.now)
        rig.pipeline.lock(PresenceDetector.unlockEvent(since: rig.now, at: rig.now))
        XCTAssertEqual(doing(), "idle", "an unlock wakes it")
        rig.core.nap(at: rig.now)
        rig.pipeline.presence(PresenceDetector.backEvent(why: "input", at: rig.now))
        XCTAssertEqual(doing(), "idle", "and so does your coming back")
        rig.core.nap(at: rig.now)
        XCTAssertTrue(rig.pipeline.asleepAndIdle(at: rig.now), "the dream follows by itself")
        rig.pipeline.said("hey", by: .device, at: rig.now)
        XCTAssertEqual(doing(), "idle", "and your words")
        // BOOT with someone in the line is you showing up too: once they're
        // answered it stays awake, not back to its nap.
        rig.send(.needsYou, tool: "Bash")
        rig.core.nap(at: rig.now)
        XCTAssertFalse(rig.core.line(at: rig.now).isEmpty)
        rig.pipeline.press(at: rig.now)
        XCTAssertFalse(rig.core.napping, "and BOOT")
    }
}
