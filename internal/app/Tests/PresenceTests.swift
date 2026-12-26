import Foundation
import MellowHarness
import XCTest
@testable import BoopDevKit
@testable import BoopKit

private let presenceT0: Int64 = 1_790_000_000_000

/// Here and away: the presence detector decides,
/// the view pairs what it decided, and only coming back wakes the brain.
final class PresenceTests: XCTestCase {

    /// A detector ticked once a second, as the runtime does, with the Mac's
    /// idle time counting up from the last input.
    struct Rig {
        var detector: PresenceDetector
        var now = presenceT0
        var lastInput = presenceT0
        var made: [Event] = []

        init(away: Bool = false, offSince: Int64? = nil) { detector = PresenceDetector(away: away, offSince: offSince) }

        mutating func wait(_ ms: Int64) {
            let end = now + ms
            while now < end {
                now = min(end, now + 1000)
                if let e = detector.tick(at: now, idleMs: now - lastInput) { made.append(e) }
            }
        }

        /// A key press, seen on the next tick.
        mutating func touch() {
            lastInput = now
            wait(1000)
        }

        mutating func signal(_ s: PresenceDetector.Signal) {
            // The `lock` events are `LockTests`'.
            made += detector.signal(s, at: now).filter { $0.type == .presence }
        }

        /// What it made, as `start locked` and `end input`.
        var names: [String] { made.map { "\($0.phase?.rawValue ?? "") \($0.specificType)" } }
    }

    /// A lock counts after 10 minutes (`lockAwayMs`), from
    /// when you last touched the Mac; the back comes with your first touch
    /// once it's unlocked, named by the unlock. A shorter lock is nothing:
    /// a minute away, or nine, gets no hello.
    func testALockIsAnAwayOnlyAfterTenMinutes() throws {
        var rig = Rig()
        rig.wait(5000)
        rig.signal(.locked)
        rig.wait(minute)
        rig.signal(.unlocked)
        rig.touch()
        XCTAssertEqual(rig.names, [], "a minute's lock records nothing")
        rig.signal(.locked)
        rig.wait(10 * minute - 1000)
        rig.signal(.unlocked)
        rig.touch()
        XCTAssertEqual(rig.names, [], "nor does one just under 10 minutes")

        rig.wait(3000)
        let lockedAt = rig.now
        rig.signal(.locked)
        rig.wait(10 * minute - 1000)
        XCTAssertEqual(rig.names, [])
        rig.wait(1000)
        XCTAssertEqual(rig.names, ["start locked"])
        let away = try XCTUnwrap(rig.made.first)
        XCTAssertEqual(away.from, .mac)
        XCTAssertEqual(away.type, .presence)
        XCTAssertEqual(away.at, lockedAt + 10 * minute)
        XCTAssertEqual(away["since"]?.int, rig.lastInput, "when you last touched the Mac, not when it was noticed")
        XCTAssertTrue(rig.detector.away)

        rig.wait(minute)
        rig.signal(.unlocked)
        rig.touch()
        XCTAssertEqual(rig.names, ["start locked", "end unlocked"])
        XCTAssertNil(rig.made.last?.data["since"])
        XCTAssertFalse(rig.detector.away)
    }

    /// Idle alone is an away only after 30 minutes
    /// (`idleAwayMs`), starting from the last input; any key or mouse
    /// within 5 s (`backInputMs`) is the back.
    func testIdleIsAnAwayOnlyAfterHalfAnHour() throws {
        var rig = Rig()
        rig.wait(30 * minute - 1000)
        XCTAssertEqual(rig.names, [], "29 minutes of reading is still here")
        rig.wait(1000)
        XCTAssertEqual(rig.names, ["start idle"])
        XCTAssertEqual(rig.made[0]["since"]?.int, presenceT0)

        // Idle for 6 s is not a touch; within 5 s is.
        XCTAssertNil(rig.detector.tick(at: rig.now, idleMs: 6000))
        XCTAssertTrue(rig.detector.away)
        rig.wait(minute)
        rig.touch()
        XCTAssertEqual(rig.names, ["start idle", "end input"])
    }

    /// The Mac doesn't tick while it sleeps, so the wake
    /// makes the away the sleep was, from when it started, and the first
    /// touch the back, named by the wake. A short sleep is nothing.
    func testSleepingThroughIsAnAwayAtTheWake() throws {
        var rig = Rig()
        rig.signal(.asleep)
        rig.now += 9 * minute  // no ticks while asleep
        rig.signal(.woke)
        rig.touch()
        XCTAssertEqual(rig.names, [], "a sleep under 10 minutes is nothing")

        let asleepAt = rig.now
        rig.signal(.asleep)
        rig.now += 2 * 60 * minute
        rig.signal(.woke)
        XCTAssertEqual(rig.names, ["start asleep"])
        XCTAssertEqual(rig.made[0]["since"]?.int, asleepAt)
        rig.touch()
        XCTAssertEqual(rig.names, ["start asleep", "end woke"])

        // The displays sleeping with the app still ticking: an away after
        // 10 minutes, like a lock.
        rig.signal(.asleep)
        rig.wait(10 * minute)
        XCTAssertEqual(rig.names.last, "start asleep")
    }

    /// One away at a time. More signals while away record
    /// nothing, a touch while still locked isn't a back, and a detector
    /// that starts away (the transcript's last `presence` was a start)
    /// records your first touch as the back, never a second away.
    func testOneAwayAtATime() throws {
        var rig = Rig()
        rig.signal(.locked)
        rig.wait(10 * minute)
        rig.signal(.asleep)
        rig.wait(minute)
        rig.touch()
        XCTAssertEqual(rig.names, ["start locked"], "still locked and asleep")
        rig.signal(.woke)
        rig.touch()
        XCTAssertEqual(rig.names, ["start locked"], "still locked")
        rig.signal(.unlocked)
        rig.touch()
        XCTAssertEqual(rig.names, ["start locked", "end unlocked"], "the last to clear names it")

        var launched = Rig(away: true)
        launched.lastInput -= minute
        launched.wait(10_000)
        XCTAssertEqual(launched.names, [], "nobody touched it yet")
        launched.touch()
        XCTAssertEqual(launched.names, ["end input"])
    }

    /// No app ran for many hours: the launch makes the away nobody saw,
    /// since the last event, and your hand on the Mac the back. A restart
    /// or a lunch makes none.
    func testAnAwayNoAppSaw() {
        let hour = 60 * minute
        var rig = Rig(offSince: presenceT0 - 9 * hour)
        rig.touch()
        rig.touch()
        rig.wait(minute)
        XCTAssertEqual(rig.names, ["start off", "end input"])
        XCTAssertEqual(rig.made.first?["since"]?.int, presenceT0 - 9 * hour)
        var soon = Rig(offSince: presenceT0 - 3 * hour)
        soon.touch()
        soon.touch()
        XCTAssertEqual(soon.names, [])
        var away = Rig(away: true, offSince: presenceT0 - 9 * hour)
        away.touch()
        XCTAssertEqual(away.names, ["end input"], "the away it kept")
    }

    /// The two events as the transcript keeps them, the
    /// example the spec shows.
    func testThePresenceEventsShape() {
        var detector = PresenceDetector()
        _ = detector.signal(.locked, at: 1_790_000_000_000)
        var away = detector.tick(at: 1_790_000_600_000, idleMs: 600_000)!
        away.seq = 40
        _ = detector.signal(.unlocked, at: 1_790_003_599_000)
        var back = detector.tick(at: 1_790_003_600_000, idleMs: 1000)!
        back.seq = 41
        XCTAssertEqual(away.jsonLine, #"{"seq":40,"at":1790000600000,"source":"mac","kind":"presence_start","data":{"since":1790000000000,"specific_type":"locked"}}"#)
        XCTAssertEqual(back.jsonLine, #"{"seq":41,"at":1790003600000,"source":"mac","kind":"presence_end","data":{"specific_type":"unlocked"}}"#)
        XCTAssertEqual(Event(jsonLine: away.jsonLine), away)
    }

    /// The view keeps both. The away never wakes the
    /// brain; the back does, with the break's band from the away's
    /// `since`, and comes from both events. A back with no away seen makes
    /// no view event, and the core never hears of either.
    func testTheViewPairsAnAwayWithItsBack() throws {
        let rig = CoreRig()
        func away(since: Int64) -> [ViewEvent] {
            events(rig.note(Fx(rig.pipeline.presence(Event(at: rig.now, source: .mac, type: .presence, phase: .start,
                                                            specificType: "locked", data: ["since": .int(since)])))))
        }
        func back() -> [ViewEvent] {
            events(rig.note(Fx(rig.pipeline.presence(Event(at: rig.now, source: .mac, type: .presence, phase: .end,
                                                            specificType: "unlocked")))))
        }

        XCTAssertEqual(back(), [], "a back with no away")
        let left = rig.now
        rig.now += 30_000
        let a = try XCTUnwrap(away(since: left).first)
        XCTAssertEqual(a.line, "You stepped away from the Mac.")
        XCTAssertEqual(a.name, "presence start")
        XCTAssertFalse(a.wakesBrain)
        XCTAssertEqual(a.facts["why"], "locked")
        XCTAssertTrue(rig.pipeline.away)

        rig.now = left + 3 * 60 * minute
        let b = try XCTUnwrap(back().first)
        XCTAssertEqual(b.line, "You came back to the Mac after 3 hours away.")
        XCTAssertEqual(b.name, "presence end")
        XCTAssertTrue(b.wakesBrain)
        XCTAssertNil(b.about)
        XCTAssertEqual(b.facts["away"], "very long")
        XCTAssertEqual(b.facts["away_ms"]?.int, 3 * 60 * minute, "from when you left, not from the away's event")
        XCTAssertEqual(b.from, [a.seq, rig.pipeline.transcript.events.last!.seq])
        XCTAssertFalse(rig.pipeline.away)
        XCTAssertEqual(rig.log.filter { if case .record = $0 { false } else { true } }.count, 0, "the core never hears of it")
    }

    /// `Band.away`, short under 15 minutes, long under 2
    /// hours, very long from 2 hours.
    func testTheBreaksBands() {
        XCTAssertEqual(Band.away(ms: 15 * minute - 1), "short")
        XCTAssertEqual(Band.away(ms: 15 * minute), "long")
        XCTAssertEqual(Band.away(ms: 120 * minute - 1), "long")
        XCTAssertEqual(Band.away(ms: 120 * minute), "very long")
        XCTAssertEqual(EventLine.back(ms: 5 * minute), "You came back to the Mac after a short break.")
    }

    /// Away 20 hours is a day, more than a night's sleep, which stays very
    /// long; 40 is days, a weekend: lonely's cue is a day, never a night.
    func testADayAwayIsMoreThanANight() {
        XCTAssertEqual(Band.away(ms: 10 * 60 * minute), "very long", "a night")
        XCTAssertEqual(Band.away(ms: 20 * 60 * minute - 1), "very long")
        XCTAssertEqual(Band.away(ms: 20 * 60 * minute), "a day")
        XCTAssertEqual(Band.away(ms: 40 * 60 * minute), "days")
        XCTAssertEqual(EventLine.back(ms: 26 * 60 * minute), "You came back to the Mac after 26 hours away.")
        XCTAssertEqual(EventLine.back(ms: 3 * 24 * 60 * minute), "You came back to the Mac after 3 days away.")
    }

    /// The back line says how long in numbers past a short break
    /// (EventLine.shortBreakMs, 15 min): minutes under 2 hours, hours under
    /// 2 days, then days. What that means is the steering's.
    func testTheBackLineSaysHowLong() {
        XCTAssertEqual(EventLine.shortBreakMs, 15 * minute)
        XCTAssertEqual(EventLine.back(ms: 15 * minute - 1), "You came back to the Mac after a short break.")
        XCTAssertEqual(EventLine.back(ms: 119 * minute), "You came back to the Mac after 119 min away.")
        XCTAssertEqual(EventLine.back(ms: 11 * 60 * minute), "You came back to the Mac after 11 hours away.")
        XCTAssertEqual(EventLine.back(ms: 48 * 60 * minute), "You came back to the Mac after 2 days away.")
        XCTAssertEqual(EventLine.back(ms: 30 * minute), "You came back to the Mac after 30 min away.")
    }

    /// A back whose away the log no longer holds (a relaunch during a long
    /// absence) pairs with the start the runtime kept, its `since`.
    func testABackAfterARelaunchPairsWithTheKeptAway() {
        let rig = CoreRig()
        let left = rig.now
        rig.now = left + 26 * 60 * minute
        var back = PresenceDetector.backEvent(why: "unlocked", at: rig.now)
        back.data["since"] = .int(left)
        let lines = events(rig.note(Fx(rig.pipeline.presence(back))))
        XCTAssertEqual(lines.first?.line, "You came back to the Mac after 26 hours away.")
        XCTAssertEqual(lines.first?.facts["away_ms"]?.int, 26 * 60 * minute)
    }

    /// You coming back is the `back` skit's, whose takes are all
    /// greetings, four or more in every face: a small hello is a sound or
    /// the nearest, a greeting in a happy face.
    func testEveryFaceCanSayHello() throws {
        let greetings: Set = ["Hello", "Hey", "Hi", "Howdy", "Salut", "Hello hello", "Oh, hello", "Hey hey", "Hullo"]
        XCTAssertEqual(CharacterPack.active.skits.first { $0.slots.contains(.back) }?.id, "back")
        let hello = Recording.all.filter { $0.part == .skit && $0.meaning == "back" }
        let ordinary = hello.filter { !$0.id.contains(".mix.") && !$0.id.contains(".globe.") }
        XCTAssertEqual(Set(ordinary.map(\.text)), greetings)
        let happySounds = Set(hello.filter { $0.kind == .sound && $0.moods.contains("happy") }.map(\.id))
        XCTAssertGreaterThan(happySounds.count, 1)
        for mood in CharacterPack.active.moods.map(\.id) {
            XCTAssertGreaterThanOrEqual(hello.filter { $0.moods.contains(mood) }.count, 4, mood)
        }
        var rng = SplitMix64(seed: 1)
        for _ in 0..<20 {
            let found = RecordingSearch.find(Wish(purpose: .greet, length: .sound, facts: [.youBack], face: "happy"), rng: &rng)
            XCTAssertTrue(happySounds.contains(found?.take.id ?? ""), "\(found?.take.text ?? "nothing")")
        }
    }

    /// Coming back is activity, so the idle check-in counts
    /// its wait from the back, not from the last agent event.
    func testComingBackRestartsTheIdleCheckIn() {
        let rig = CoreRig(rules: Personality.Rules(frontMatter: "idle_heartbeat: 1800-1800"))
        rig.poke()
        rig.wait(30 * minute)
        rig.pipeline.presence(Event(at: rig.now, source: .mac, type: .presence, phase: .start, specificType: "idle",
                                    data: ["since": .int(rig.now - 30 * minute)]))
        rig.pipeline.presence(Event(at: rig.now + 1000, source: .mac, type: .presence, phase: .end, specificType: "input"))
        let beats = { (fx: Fx) in events(fx).filter { $0.type == .checkIn } }
        XCTAssertEqual(beats(rig.wait(29 * minute)), [], "an hour since the poke, but not half since you came back")
        XCTAssertEqual(beats(rig.wait(2 * minute)).map(\.line), ["Nothing has happened for 30 min; no agents are open."])
    }
}

/// The runtime's side: headless reads none of the
/// Mac's signals, so dev lines stand in, and a relaunch picks up an away
/// from the transcript.
final class PresenceRuntimeTests: XCTestCase, HeadlessRig {
    var dir: URL!

    override func setUpWithError() throws { try makeDir("presence") }
    override func tearDownWithError() throws { removeDir() }

    /// The `presence` events in the transcript's files, as `start locked`.
    func presence(_ runtime: Runtime) -> [String] {
        runtime.home.sync {}
        let folder = dir.appendingPathComponent(Transcript.folderName)
        let files = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
        return files.flatMap { name -> [Event] in
            let text = (try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)) ?? ""
            return text.split(separator: "\n").compactMap { Event(jsonLine: $0) }
        }
        .filter { $0.type == .presence }.map { "\($0.phase?.rawValue ?? "") \($0.specificType)" }
    }

    /// Pins `Hands`: typing until 2 s after the last key, scrolling until
    /// 1.5 s after the last scroll, reading until 20 s after the last input
    /// of any kind, then nothing to say; typing beats scrolling, which
    /// beats reading.
    func testYourHandsFromTwoIdleTimes() {
        XCTAssertEqual([Hands.typingMs, Hands.scrollingMs, Hands.readingMs], [2000, 1500, 20_000])
        XCTAssertEqual(Hands.now(keyIdleMs: 5000, scrollIdleMs: 0, idleMs: 0), .scrolling)
        XCTAssertEqual(Hands.now(keyIdleMs: 5000, scrollIdleMs: 1499, idleMs: 1499), .scrolling)
        XCTAssertEqual(Hands.now(keyIdleMs: 5000, scrollIdleMs: 1500, idleMs: 1500), .reading, "a pause in the scrolling")
        XCTAssertEqual(Hands.now(keyIdleMs: 100, scrollIdleMs: 0, idleMs: 0), .typing, "typing beats scrolling")
        XCTAssertEqual(Hands.now(keyIdleMs: 0, idleMs: 0), .typing)
        XCTAssertEqual(Hands.now(keyIdleMs: 1999, idleMs: 1999), .typing)
        XCTAssertEqual(Hands.now(keyIdleMs: 2000, idleMs: 2000), .reading, "a pause")
        XCTAssertEqual(Hands.now(keyIdleMs: 600_000, idleMs: 500), .reading, "the mouse moves, no keys")
        XCTAssertEqual(Hands.now(keyIdleMs: 19_999, idleMs: 19_999), .reading)
        XCTAssertNil(Hands.now(keyIdleMs: 20_000, idleMs: 20_000), "still too long to say")
        XCTAssertEqual(Tags.hands, ["typing", "reading"])
        XCTAssertEqual(Tags.macSides, ["macleft", "macright"])
    }

    /// Your hands reach the board as a tag and nothing else: a `state` when
    /// they change, no event in the transcript and no pass. None while the
    /// screen is locked or with the setting off, and none until the Mac
    /// says a key time at all. The Mac's side is a tag once you choose it.
    func testYourHandsAreATagAndNothingElse() throws {
        let clock = VirtualClock(presenceT0)
        let runtime = try makeRuntime(clock: clock)
        func when() -> [String] { runtime.home.sync { runtime.core.snapshot(at: clock.now).when } }
        func logged() -> Int { runtime.home.sync { runtime.harness.log.view(now: clock.now).events.count } }
        dev(runtime, #"{"dev":"advance","ms":1000}"#)
        XCTAssertFalse(when().contains { Tags.hands.contains($0) }, "no key time yet: no hands")
        let before = logged()
        dev(runtime, #"{"dev":"presence","idle_ms":0,"key_idle_ms":0}"#)
        XCTAssertTrue(when().contains("typing"))
        dev(runtime, #"{"dev":"presence","idle_ms":3000,"key_idle_ms":3000}"#)
        XCTAssertTrue(when().contains("reading") && !when().contains("typing"))
        dev(runtime, #"{"dev":"presence","idle_ms":60000,"key_idle_ms":60000}"#)
        XCTAssertFalse(when().contains { Tags.hands.contains($0) })
        XCTAssertEqual(logged(), before, "nothing in the transcript")

        dev(runtime, #"{"dev":"presence","idle_ms":0,"key_idle_ms":0}"#)
        dev(runtime, #"{"dev":"presence","signal":"locked"}"#)
        dev(runtime, #"{"dev":"advance","ms":1000}"#)
        XCTAssertFalse(when().contains("typing"), "locked")
        dev(runtime, #"{"dev":"presence","signal":"unlocked"}"#)
        dev(runtime, #"{"dev":"advance","ms":1000}"#)
        XCTAssertTrue(when().contains("typing"))

        XCTAssertFalse(when().contains { Tags.macSides.contains($0) }, "no side until Boop is shown where it sits")
        let display = Anchor.Rect(x: 0, y: 0, width: 1500, height: 1000)
        runtime.setAnchor(Anchor(x: 0, y: 900, display: display))
        runtime.home.sync {}
        XCTAssertTrue(when().contains("macright"), "Boop on the screen's left: the Mac on its right")
        runtime.setAnchor(Anchor(x: 1500, y: 900, display: display))
        runtime.home.sync {}
        XCTAssertTrue(when().contains("macleft") && !when().contains("macright"))
        runtime.home.sync {}
        XCTAssertEqual(AppSettings.load(from: dir).anchor?.side, .left, "kept")
    }

    /// Awake while you're at the Mac, with no agent open: idle once the Mac
    /// says you're here; asleep while the screen is locked and once you're
    /// away; awake again as you come back. With nothing saying you're here
    /// (the evals), asleep with no agent open, as before. Still at the Mac
    /// past the doze time: asleep, and your next touch of the board wakes it.
    func testAwakeWhileYoureAtTheMacWithNoAgent() throws {
        let clock = VirtualClock(presenceT0)
        let runtime = try makeRuntime(clock: clock)
        func doing() -> String { runtime.home.sync { runtime.core.snapshot(at: clock.now).doing } }
        dev(runtime, #"{"dev":"advance","ms":1000}"#)
        XCTAssertEqual(doing(), "asleep", "nothing says you're here yet")
        dev(runtime, #"{"dev":"presence","idle_ms":0}"#)
        dev(runtime, #"{"dev":"advance","ms":1000}"#)
        XCTAssertEqual(doing(), "idle", "you're at the Mac: awake with no agent open")
        dev(runtime, #"{"dev":"presence","signal":"locked"}"#)
        XCTAssertEqual(doing(), "asleep", "locked")
        dev(runtime, #"{"dev":"presence","signal":"unlocked"}"#)
        XCTAssertEqual(doing(), "idle")
        dev(runtime, #"{"dev":"presence","idle_ms":1900000}"#)
        dev(runtime, #"{"dev":"advance","ms":1000}"#)
        XCTAssertTrue(runtime.home.sync { runtime.core.awayFromMac })
        XCTAssertEqual(doing(), "asleep", "away")
        dev(runtime, #"{"dev":"presence","idle_ms":0}"#)
        dev(runtime, #"{"dev":"advance","ms":1000}"#)
        XCTAssertEqual(doing(), "idle", "back")
        // Still at the Mac past the doze time: asleep; a poke wakes it.
        runtime.home.sync {
            let core = runtime.core, now = clock.now
            core.lastInputAt = now - core.dozeMs(at: now)
            XCTAssertEqual(core.snapshot(at: now).doing, "asleep")
            core.poke(at: now)
            XCTAssertEqual(core.snapshot(at: now).doing, "idle")
            core.lastInputAt = nil
            XCTAssertEqual(core.snapshot(at: now).doing, "asleep", "nothing says you're here: as before")
        }
    }

    /// The world's gestures wait while the screen is locked, from the lock
    /// itself, not only once it's an away 10 minutes on: nobody is there to
    /// see them.
    func testALockedScreenIsQuietForTheWorld() throws {
        // A fixed UTC instant can already be night on this Mac. Isolate the lock.
        let noon = try XCTUnwrap(Calendar(identifier: .gregorian).date(
            from: DateComponents(year: 2026, month: 9, day: 21, hour: 12)))
        let clock = VirtualClock(Int64(noon.timeIntervalSince1970 * 1000))
        let runtime = try makeRuntime(clock: clock)
        XCTAssertFalse(runtime.home.sync { runtime.worldQuiet(at: clock.now) })
        dev(runtime, #"{"dev":"presence","signal":"locked"}"#)
        dev(runtime, #"{"dev":"advance","ms":1000}"#)
        XCTAssertTrue(runtime.home.sync { runtime.worldQuiet(at: clock.now) }, "a second into the lock")
        dev(runtime, #"{"dev":"presence","signal":"unlocked"}"#)
        XCTAssertFalse(runtime.home.sync { runtime.worldQuiet(at: clock.now) })
    }

    /// A lock from a dev line becomes an away 10 minutes later, on the tick; the
    /// unlock and the next tick the back, which the view keeps as waking.
    /// Relaunched while away, the next touch is the back, not a second
    /// away. Idle set by a dev line makes the idle away.
    func testDevLinesDriveTheDetectorAndARelaunchPicksUpTheAway() throws {
        let clock = VirtualClock(presenceT0)
        do {
            let first = try makeRuntime(clock: clock)
            dev(first, #"{"dev":"presence","signal":"locked"}"#)
            dev(first, #"{"dev":"advance","ms":599000}"#)
            XCTAssertEqual(presence(first), [])
            dev(first, #"{"dev":"advance","ms":1000}"#)
            XCTAssertEqual(presence(first), ["start locked"])
            first.stop()
        }

        let runtime = try makeRuntime(clock: clock)
        XCTAssertTrue(runtime.home.sync { runtime.pipeline.away }, "read back from the transcript")
        dev(runtime, #"{"dev":"presence","idle_ms":3600000}"#)
        dev(runtime, #"{"dev":"advance","ms":3600000}"#)
        XCTAssertEqual(presence(runtime), ["start locked"], "not back until touched")
        dev(runtime, #"{"dev":"presence","signal":"unlocked"}"#)
        dev(runtime, #"{"dev":"presence","idle_ms":0}"#)
        dev(runtime, #"{"dev":"advance","ms":1000}"#)
        XCTAssertEqual(presence(runtime), ["start locked", "end unlocked"])
        let back = try XCTUnwrap(runtime.home.sync { runtime.pipeline.views.last { $0.type == .presence } })
        XCTAssertEqual(back.line, "You came back to the Mac after 70 min away.")
        XCTAssertTrue(back.wakesBrain == false, "gated: headless here has no brain")

        dev(runtime, #"{"dev":"presence","idle_ms":1800000}"#)
        dev(runtime, #"{"dev":"advance","ms":1000}"#)
        XCTAssertEqual(presence(runtime).last, "start idle")
        dev(runtime, #"{"dev":"presence","idle_ms":0}"#)
        dev(runtime, #"{"dev":"advance","ms":1000}"#)
        XCTAssertEqual(presence(runtime).last, "end input")
        runtime.stop()
    }

    /// Boop restarted while the screen was locked: the unlock ends that
    /// lock, seen or not. One that came while no app ran is shown by your
    /// hand on the Mac, so with no agent open Boop doesn't sleep on.
    func testALaunchDuringALockSeesItEnd() throws {
        for seen in [true, false] {
            let clock = VirtualClock(presenceT0)
            do {
                let first = try makeRuntime(clock: clock)
                dev(first, #"{"dev":"presence","signal":"locked"}"#)
                first.stop()
            }
            clock.now += 3 * 60_000
            let runtime = try makeRuntime(clock: clock)
            XCTAssertTrue(runtime.home.sync { runtime.core.screenLocked }, "as the last launch left it")
            dev(runtime, #"{"dev":"presence","idle_ms":180000}"#)
            dev(runtime, #"{"dev":"advance","ms":1000}"#)
            XCTAssertTrue(runtime.home.sync { runtime.core.screenLocked }, "nobody has touched the Mac")
            if seen { dev(runtime, #"{"dev":"presence","signal":"unlocked"}"#) }
            dev(runtime, #"{"dev":"presence","idle_ms":0}"#)
            dev(runtime, #"{"dev":"advance","ms":1000}"#)
            dev(runtime, #"{"dev":"advance","ms":1000}"#)
            XCTAssertFalse(runtime.home.sync { runtime.core.screenLocked }, "seen: \(seen)")
            XCTAssertEqual(runtime.home.sync { runtime.harness.log.events.filter { $0.type == .lock && $0.phase == .end }.count }, 1, "one unlock")
            // A lock this launch sees itself holds, whatever you touch.
            dev(runtime, #"{"dev":"presence","signal":"locked"}"#)
            dev(runtime, #"{"dev":"advance","ms":1000}"#)
            XCTAssertTrue(runtime.home.sync { runtime.core.screenLocked })
            runtime.stop()
            try? FileManager.default.removeItem(at: dir)
        }
    }

    /// Through the runtime, after a night and after a week, whose events
    /// are in the files alone: your coming back, with how long.
    func testALaunchAfterANightSaysHello() throws {
        for hours in [9, 7 * 24] {
            let clock = VirtualClock(presenceT0)
            do {
                let first = try makeRuntime(clock: clock)
                dev(first, #"{"dev":"said","words":"hello"}"#)
                // A Moment cut by the quit, which the launch ends.
                var cut = Event.did("Boop waved", for: nil, action: MomentOutput.outputName, by: "rule", at: clock.now)
                cut.data["open"] = true
                first.home.sync { first.run([.record(cut)]) }
                first.stop()
            }
            clock.now += Int64(hours) * 60 * minute
            let runtime = try makeRuntime(clock: clock)
            for _ in 0..<2 {
                dev(runtime, #"{"dev":"presence","idle_ms":0}"#)
                dev(runtime, #"{"dev":"advance","ms":1000}"#)
            }
            XCTAssertEqual(presence(runtime).suffix(2), ["start off", "end input"], "\(hours) h")
            let back = runtime.home.sync { runtime.pipeline.views.last { $0.type == .presence } }
            XCTAssertEqual(back?.facts["away_ms"]?.int.map { $0 / (60 * minute) }, Int64(hours))
            runtime.stop()
            try? FileManager.default.removeItem(at: dir)
        }
    }

    /// A quit logs no away: the next launch ends your time at the Mac, so
    /// what the checkpoint kept can't make a stretch of the hours between.
    func testALaunchEndsYourTimeAtTheMac() throws {
        let clock = VirtualClock(presenceT0)
        do {
            let first = try makeRuntime(clock: clock)
            dev(first, #"{"dev":"said","words":"hello"}"#)
            XCTAssertNotNil(first.home.sync { first.remembers?.today?.hereSince })
            first.stop()
        }
        clock.now += 4 * 60 * 60_000
        let runtime = try makeRuntime(clock: clock)
        XCTAssertNil(runtime.home.sync { runtime.remembers?.today?.hereSince })
        runtime.stop()
    }

    /// A demo's `back` is a break of its length at once: the away the
    /// detector would have made that long before, and the back, both the
    /// demo's. The view hears the break's band, as from a real one.
    func testADemosBackIsABreakOfItsLength() throws {
        let clock = VirtualClock(presenceT0)
        let runtime = try makeRuntime(clock: clock)
        let script = try DemoScript(#"{"you": "back", "minutes": 600, "after": 0}"#)
        runtime.home.sync { runtime.demo(script, live: true).start() }
        for _ in 0..<20 where presence(runtime).count < 2 { Thread.sleep(forTimeInterval: 0.05) }
        XCTAssertEqual(presence(runtime), ["start demo", "end demo"])
        let back = try XCTUnwrap(runtime.home.sync { runtime.pipeline.views.last { $0.type == .presence } })
        XCTAssertEqual(back.line, "You came back to the Mac after 10 hours away.")
        XCTAssertFalse(runtime.home.sync { runtime.pipeline.away }, "back, not away")
        XCTAssertNil(back.about, "a back is about no thread, so a wake-up for it names nobody's turn")
        runtime.stop()
    }
}
