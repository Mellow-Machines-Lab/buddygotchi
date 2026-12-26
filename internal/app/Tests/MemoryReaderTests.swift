import AgentHooks
import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

/// Boop's memory: its day, the checkpointed readers that run it, the
/// day's tallies, the dream of everything since the last (when it comes,
/// what it covers, its preview), and its telling the first time you show
/// up after it.
final class MemoryReaderTests: XCTestCase {
    let utc = LocalTime(timeZone: TimeZone(identifier: "UTC")!)
    let hour: Int64 = 3_600_000

    func testMemoryAndDreamsShareTheSessionPlaceCache() throws {
        let cached = Place(project: "already-known", workspace: "alpha")
        let places = Places(resolve: { _ in cached })
        let memory = Memory(store: try KeyValueStore(directory: nil), time: utc, places: places)
        XCTAssertEqual(memory.reader.place("/projects/example"), cached)
        XCTAssertEqual(memory.dreamReader.place("/projects/example"), cached)
    }

    func testSlowGitLookupCannotHoldTheReadersOnTheAlertQueue() throws {
        let gate = DispatchSemaphore(value: 0)
        defer { gate.signal() }
        let started = DispatchSemaphore(value: 0)
        let places = Places(background: true, resolve: { _ in
            started.signal()
            _ = gate.wait(timeout: .now() + 3)
            return Place(project: "late")
        })
        let memory = Memory(store: try KeyValueStore(directory: nil), time: utc, places: places)
        XCTAssertEqual(memory.reader.place("/projects/example").project, "example")
        XCTAssertTrue(started.wait(timeout: .now() + 1) == .success)
        XCTAssertEqual(memory.dreamReader.place("/projects/example").project, "example")
    }

    /// `y-m-d h:m` in `zone`, in ms.
    func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int = 0, zone: String = "UTC") -> Int64 {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: zone)!
        return Int64(c.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!.timeIntervalSince1970 * 1000)
    }

    /// LocalTime.boopDayStartHour: Boop's day runs from 5:00 to 5:00, named
    /// for the date it starts on, by the calendar, so the 23- and 25-hour
    /// days of summer time are one day each.
    func testBoopsDayRunsFromFiveToFive() {
        XCTAssertEqual(LocalTime.boopDayStartHour, 5)
        XCTAssertEqual(utc.boopDay(at(2026, 10, 27, 4, 59)), "2026-10-26", "work until before 5:00 is the day before")
        XCTAssertEqual(utc.boopDay(at(2026, 10, 27, 5, 0)), "2026-10-27")
        XCTAssertEqual(utc.boopDay(at(2026, 10, 27, 0, 30)), "2026-10-26", "a night owl's evening stays whole")
        let london = LocalTime(timeZone: TimeZone(identifier: "Europe/London")!)
        // Summer time starts on 29 March 2026 and ends on 25 October.
        XCTAssertEqual(london.boopDay(at(2026, 3, 29, 4, 59, zone: "Europe/London")), "2026-03-28")
        XCTAssertEqual(london.boopDay(at(2026, 3, 29, 5, 0, zone: "Europe/London")), "2026-03-29")
        XCTAssertEqual(london.boopDay(at(2026, 10, 25, 4, 59, zone: "Europe/London")), "2026-10-24")
        XCTAssertEqual(london.boopDay(at(2026, 10, 25, 5, 0, zone: "Europe/London")), "2026-10-25")
        // When it began: the 5:00 before, across a change of the clocks too.
        XCTAssertEqual(utc.boopDayStart(at(2026, 10, 27, 4, 59) + 30_000), at(2026, 10, 26, 5, 0))
        XCTAssertEqual(utc.boopDayStart(at(2026, 10, 27, 5, 0)), at(2026, 10, 27, 5, 0))
        XCTAssertEqual(london.boopDayStart(at(2026, 3, 29, 4, 59, zone: "Europe/London")), at(2026, 3, 28, 5, 0, zone: "Europe/London"))
        XCTAssertEqual(utc.weekday(of: "2026-10-26"), "Monday")
    }

    func poke(_ seq: Int, _ ms: Int64) -> Event {
        Event(seq: seq, at: ms, source: .device, type: .poke, specificType: "input")
    }

    /// Your company: only your touches and words count as touching Boop
    /// (a prompt is yours, but it's to an agent); coming back is kept; all
    /// of it carried across 5:00. How long untouched counts from the later
    /// of your last touch and your coming back, and not while you're away.
    func testTheCompanyCountsOnlyYoursAndCarries() throws {
        let reader = MemoryReader(time: utc)
        var t = reader.open(day: "2026-10-27", carry: nil)
        let morning = at(2026, 10, 27, 9)
        _ = reader.read(Event(seq: 1, at: morning, source: .mac, type: .presence, phase: .end, specificType: "unlocked"), line: nil, into: &t)
        _ = reader.read(Event(seq: 2, at: morning + hour, source: .claude, type: .prompt, specificType: "UserPromptSubmit"), line: nil, into: &t)
        _ = reader.read(Event(seq: 3, at: morning + hour, source: .clock, type: .checkIn, specificType: "check_in"), line: nil, into: &t)
        XCTAssertNil(t.touchedAt, "a prompt or a check-in isn't touching Boop")
        XCTAssertEqual(t.backAt, morning)
        _ = reader.read(Event(seq: 4, at: morning + 2 * hour, source: .device, type: .gesture, specificType: "stroke"), line: nil, into: &t)
        _ = reader.read(Event(seq: 5, at: morning + 2 * hour, source: .device, type: .gesture, specificType: "facedown"), line: nil, into: &t)
        XCTAssertEqual(t.touchedAt, morning + 2 * hour)
        XCTAssertEqual(t.untouchedMs(at: morning + 3 * hour), hour)
        XCTAssertNil(MemoryReader.Tallies().untouchedMs(at: morning), "nothing to count from")
        let next = reader.open(day: "2026-10-28", carry: t)
        XCTAssertEqual([next.touchedAt, next.backAt], [t.touchedAt, t.backAt])
        XCTAssertEqual(next.turns, 0, "the tallies start again")
    }

    /// Checkpointed: in order and once; the day closes before an event of a
    /// later day is read, and on the tick once the wall clock is past it;
    /// the checkpoint, kept in the store, carries on in a new launch, and
    /// follows a transcript that starts again.
    func testACheckpointedReaderReadsInOrderOnceAndClosesItsDays() throws {
        let store = try KeyValueStore(directory: nil)
        let reader = CountingReader()
        let runner = Checkpointed(reader, store: store, time: utc)
        let monday = at(2026, 10, 26, 9)
        runner.feed(poke(1, monday), line: nil)
        runner.feed(poke(2, monday + hour), line: nil)
        runner.feed(poke(2, monday + hour), line: nil)  // again: skipped
        XCTAssertEqual(runner.state, 2)
        XCTAssertEqual(runner.seq, 2)
        runner.feed(poke(3, at(2026, 10, 27, 6)), line: nil)
        XCTAssertEqual(reader.closed, ["2026-10-26 2 live"])
        XCTAssertEqual(runner.day, "2026-10-27")
        runner.tick(wall: at(2026, 10, 28, 4, 59))
        XCTAssertEqual(reader.closed.count, 1, "not yet")
        runner.tick(wall: at(2026, 10, 28, 5))
        XCTAssertEqual(reader.closed.last, "2026-10-27 1 live")
        runner.feed(poke(4, at(2026, 10, 28, 7)), line: nil, live: false)
        // A new launch reads the checkpoint back.
        let again = Checkpointed(CountingReader(), store: store, time: utc)
        XCTAssertEqual(again.seq, 4)
        XCTAssertEqual(again.day, "2026-10-28")
        XCTAssertEqual(again.state, 1)
        again.follow(transcriptAt: 2)
        XCTAssertEqual(again.seq, 2, "the transcript started again: it reads from there")
    }

    func event(_ type: Event.Kind, _ specific: String = "", phase: Event.Phase? = nil, at ms: Int64,
               data: [String: JSONValue] = [:], session: String? = nil, cwd: String? = nil) -> Event {
        Event(at: ms, source: type == .turn ? .claude : .device, type: type, phase: phase, specificType: specific,
              session: session, cwd: cwd, data: data)
    }

    /// The day's tallies count only what's yours (Yours): a check-in, an
    /// agent's turn or BOOT's hand-off is never you; the care gestures are
    /// the allow-list's. An away counts from when it began.
    func testTheTalliesCountWhatsYours() throws {
        let reader = MemoryReader(time: utc)
        var t = reader.open(day: "2026-10-26", carry: nil)
        let nine = at(2026, 10, 26, 9)
        let read = { (e: Event) in _ = reader.read(e, line: nil, into: &t) }
        read(event(.checkIn, "idle", at: nine - hour))
        XCTAssertEqual(t.yours, 0, "a check-in isn't you")
        read(event(.gesture, "stroke", at: nine))
        read(event(.gesture, "stroke", at: nine + 60_000))
        read(event(.gesture, "handoff", at: nine + 120_000))
        read(event(.poke, "input", at: nine + 180_000))
        read(event(.presence, "locked", phase: .start, at: nine + 3 * hour, data: ["since": .int(nine + 2 * hour)]))
        read(event(.presence, "unlocked", phase: .end, at: nine + 4 * hour))
        read(event(.turn, "UserPromptSubmit", phase: .start, at: nine + 4 * hour, session: "s1", cwd: "/x/api"))
        read(event(.turn, "Stop", phase: .end, at: nine + 4 * hour + 40 * 60_000, data: ["outcome": "failed"], session: "s1", cwd: "/x/api"))
        read(event(.prompt, "reading", at: at(2026, 10, 26, 23)))
        XCTAssertEqual(t.strokes, 2)
        XCTAssertEqual(t.touches, 3, "two strokes and a poke; the hand-off isn't care")
        XCTAssertEqual(t.hereMinutes, 160, "from the first stroke to when the away began, then from the back to the last event before the long gap")
        XCTAssertEqual(t.back, 1)
        XCTAssertEqual([t.turns, t.failed, t.longestMinutes], [1, 1, 40])
        XCTAssertEqual(t.thread, "api")
        XCTAssertEqual(t.late, 1)
        XCTAssertEqual(MemoryReader.tags(t), ["fond", "late", "failed", "long"])
        XCTAssertEqual(MemoryReader.sentence(t), "you stroked it 2 times; 1 turn on \"api\", 1 failed")
        XCTAssertEqual(MemoryReader.fact(t), "stroked 2 times")
        var once = t
        once.strokes = 1
        XCTAssertEqual(MemoryReader.fact(once), "stroked once", "the lane's words, never \"x1\"")
        once.strokes = 0
        once.talks = 3
        XCTAssertEqual(MemoryReader.fact(once), "talked 3 times")
        once.talks = 0
        XCTAssertEqual(MemoryReader.fact(once), "a turn failed")
    }

    func stroke(_ seq: Int, _ ms: Int64) -> Event {
        Event(seq: seq, at: ms, source: .device, type: .gesture, specificType: "stroke")
    }

    /// A dream covers exactly the span since the last one, whatever its
    /// length: across 5:00 (the day's tallies start again; the span
    /// doesn't) and across a relaunch (the span's checkpoint is read back);
    /// then the span starts again at the dream.
    func testADreamCoversItsSpanAcrossDaysAndARelaunch() throws {
        let store = try KeyValueStore(directory: nil)
        var memory = Memory(store: store, time: utc)
        let thursday = at(2026, 10, 29, 10)
        memory.heard(poke(1, thursday), line: nil)
        memory.heard(stroke(2, at(2026, 10, 30, 9)), line: nil)
        memory.heard(poke(3, at(2026, 10, 31, 20)), line: nil)
        XCTAssertEqual(memory.span?.tallies.touches, 3, "the span carries across 5:00")
        XCTAssertEqual(memory.today?.touches, 1, "the day's are today's")
        memory = Memory(store: store, time: utc)
        XCTAssertEqual(memory.span?.since, thursday, "read back after a relaunch")
        let night = at(2026, 10, 31, 22)
        memory.dream(at: night, why: "test")
        let dream = try XCTUnwrap(memory.dream)
        XCTAssertEqual(dream.about, "Thursday to Saturday")
        XCTAssertEqual(dream.range, "Thursday 2026-10-29 to Saturday 2026-10-31")
        XCTAssertEqual(dream.sentence, "you stroked it once")
        XCTAssertEqual(memory.span?.since, night, "the span starts again at the dream")
        XCTAssertEqual(memory.span?.new, false)
        memory.heard(poke(4, at(2026, 10, 31, 23)), line: nil)
        memory.dream(at: at(2026, 10, 31, 23, 30), why: "test")
        XCTAssertEqual(memory.dream?.sentence, "you poked it once", "only what came since")
        XCTAssertEqual(memory.dream?.about, "Saturday night")
    }

    /// How the telling says a span (DreamReader.about), in words true
    /// whenever it's told: the part of a day under 8 hours, the day, two
    /// days, a run of them, past a week how many.
    func testTheTellingSaysTheSpan() {
        func about(_ a: Int64, _ b: Int64) -> String { DreamReader.about(since: a, until: b, time: utc) }
        XCTAssertEqual(about(at(2026, 10, 31, 8), at(2026, 10, 31, 11)), "Saturday morning")
        XCTAssertEqual(about(at(2026, 10, 31, 13), at(2026, 10, 31, 17)), "Saturday afternoon")
        XCTAssertEqual(about(at(2026, 10, 31, 18), at(2026, 10, 31, 21)), "Saturday evening")
        XCTAssertEqual(about(at(2026, 10, 31, 22), at(2026, 10, 31, 23)), "Saturday night")
        XCTAssertEqual(about(at(2026, 10, 31, 7), at(2026, 10, 31, 22)), "Saturday")
        XCTAssertEqual(about(at(2026, 10, 30, 22), at(2026, 10, 31, 9)), "Friday and Saturday")
        XCTAssertEqual(about(at(2026, 10, 29, 9), at(2026, 10, 31, 22)), "Thursday to Saturday")
        XCTAssertEqual(about(at(2026, 10, 20, 9), at(2026, 10, 31, 9)), "the 12 days to Saturday")
    }

    /// Pins Memory's trigger asleep and idle: after `nightSleepMs` of it at
    /// night, once a sleep, only with something new, and again only after
    /// waking; while you're away it's one sleep, an agent's turn waking Boop
    /// in it or not.
    func testAsleepAndIdleDreamsOnceASleep() throws {
        let memory = Memory(store: try KeyValueStore(directory: nil), time: utc)
        var sleeping = false, away = false, t = at(2026, 10, 31, 22), seq = 0
        memory.asleep = { sleeping }
        memory.away = { away }
        let sleep = Int(Memory.nightSleepMs / 60_000)
        // Ticks a minute at a time for `minutes`.
        func pass(_ minutes: Int) { for _ in 0..<minutes { t += 60_000; memory.tick(wall: t) } }
        func stroke() { seq += 1; memory.heard(self.stroke(seq, t), line: nil) }
        sleeping = true
        pass(5)
        XCTAssertNil(memory.dream, "asleep with nothing new")
        sleeping = false
        stroke()
        pass(5)
        XCTAssertNil(memory.dream, "awake")
        sleeping = true
        pass(sleep)  // from the first tick asleep: a minute short
        XCTAssertNil(memory.dream, "asleep, not yet settled")
        pass(1)
        let first = try XCTUnwrap(memory.dream)
        XCTAssertEqual(first.sentence, "you stroked it once")
        stroke()
        pass(5)
        XCTAssertEqual(memory.dream, first, "once a sleep")
        stroke()
        sleeping = false
        pass(1)
        sleeping = true
        pass(sleep + 1)
        XCTAssertEqual(memory.dream?.sentence, "you stroked it 2 times", "the next sleep: the strokes since")
        // Away, an agent's turn wakes Boop: still the same sleep.
        sleeping = false
        pass(1)
        stroke()
        away = true
        sleeping = true
        pass(sleep + 1)
        let kept = try XCTUnwrap(memory.dream)
        sleeping = false
        pass(5)
        stroke()
        sleeping = true
        pass(5)
        XCTAssertEqual(memory.dream, kept, "away: an agent woke Boop, but it's the same sleep")
    }

    /// Pins Memory.daySleepMs: by day, a sleep over your lunch dreams nothing,
    /// so a dream is never told at a lunch hello; a long one does, and so
    /// does the night.
    func testALunchDreamsNothing() throws {
        let memory = Memory(store: try KeyValueStore(directory: nil), time: utc)
        var sleeping = false, t = at(2026, 10, 31, 12), seq = 0
        memory.asleep = { sleeping }
        func pass(_ minutes: Int) { for _ in 0..<minutes { t += 60_000; memory.tick(wall: t) } }
        seq += 1
        memory.heard(stroke(seq, t), line: nil)
        sleeping = true
        pass(55)
        XCTAssertNil(memory.dream, "55 min at lunch")
        sleeping = false
        pass(1)
        sleeping = true
        pass(Int(Memory.daySleepMs / 60_000) - 1)
        XCTAssertNil(memory.dream, "not yet a real sleep")
        pass(2)
        XCTAssertNotNil(memory.dream, "a long sleep by day")
        XCTAssertEqual(Memory.daySleepMs, 5 * 3_600_000)
        XCTAssertEqual(Days.dayPart(at: at(2026, 10, 31, 22), time: utc), "night")
    }

    /// Pins Memory.nightSleepMs: a coffee break at 22:05 is night by the
    /// clock, not a sleep, so no dream comes of it to be told at your return.
    func testACoffeeBreakAtNightDreamsNothing() throws {
        let memory = Memory(store: try KeyValueStore(directory: nil), time: utc)
        var sleeping = false, t = at(2026, 10, 31, 22) + 5 * 60_000
        memory.asleep = { sleeping }
        func pass(_ minutes: Int) { for _ in 0..<minutes { t += 60_000; memory.tick(wall: t) } }
        memory.heard(stroke(1, t), line: nil)
        sleeping = true
        pass(25)
        XCTAssertNil(memory.dream, "a coffee break")
        pass(115)
        XCTAssertNotNil(memory.dream, "two hours at night is a sleep")
        XCTAssertEqual(Memory.nightSleepMs, 2 * hour)
    }

    /// Pins the part of the day a dream's gate reads: when the sleep began,
    /// not the hour of the check. A night that ends by day still dreams, and
    /// an evening that runs past 22:00 isn't a night.
    func testTheGateReadsWhenTheSleepBegan() throws {
        func dreams(asleepAt start: Int64, checkAt end: Int64) throws -> Bool {
            let memory = Memory(store: try KeyValueStore(directory: nil), time: utc)
            memory.asleep = { true }
            memory.heard(stroke(1, start), line: nil)
            memory.tick(wall: start)
            memory.tick(wall: end)
            return memory.dream != nil
        }
        func clock(_ hour: Int, _ minute: Int) -> Int64 { at(2026, 10, 31, hour, minute) }
        try XCTAssertTrue(dreams(asleepAt: clock(3, 30), checkAt: clock(8, 0)), "to bed at 3:30, up at 8:00")
        try XCTAssertTrue(dreams(asleepAt: clock(2, 0), checkAt: clock(6, 50)), "the lid shut 2:00 to 6:50: one tick each side")
        try XCTAssertFalse(dreams(asleepAt: clock(20, 0), checkAt: clock(22, 10)), "away 20:00 to 22:10")
        try XCTAssertFalse(dreams(asleepAt: clock(12, 0), checkAt: clock(14, 30)), "a long lunch")
        try XCTAssertTrue(dreams(asleepAt: clock(20, 0), checkAt: at(2026, 11, 1, 1)), "5 h from the evening is a real sleep")
    }

    /// Pins Memory.fallbackMs: two days since the last dream with
    /// something new, it dreams at once, awake or not; 5:00 closes nothing.
    func testTwoDaysWithoutADreamDreamsAndFiveClosesNothing() throws {
        let memory = Memory(store: try KeyValueStore(directory: nil), time: utc)
        memory.asleep = { false }
        let t0 = at(2026, 10, 29, 10)
        memory.heard(stroke(1, t0), line: nil)
        memory.tick(wall: at(2026, 10, 30, 6))
        XCTAssertNil(memory.dream, "5:00 passed: no dream")
        memory.tick(wall: t0 + Memory.fallbackMs - 1)
        XCTAssertNil(memory.dream)
        memory.tick(wall: t0 + Memory.fallbackMs)
        XCTAssertEqual(memory.dream?.about, "Thursday to Saturday")
        XCTAssertEqual(Memory.fallbackMs, 48 * hour)
    }

    /// Pipeline.asleepAndIdle: you away with no agent working, or every
    /// buddy dozed off with agents to watch; never while an agent works,
    /// nor asleep with no agents yet while you're here.
    func testAsleepAndIdleIsAwayOrDozedOffWithNoWork() {
        let rig = CoreRig()
        XCTAssertFalse(rig.pipeline.asleepAndIdle(at: rig.now), "no agents yet, and you're here")
        rig.send(.turnStart, prompt: "fix the tests")
        rig.pipeline.presence(Event(at: rig.now, source: .mac, type: .presence, phase: .start, specificType: "locked",
                                    data: ["since": .int(rig.now)]))
        XCTAssertFalse(rig.pipeline.asleepAndIdle(at: rig.now), "away, but an agent works")
        rig.send(.turnEnd)
        XCTAssertTrue(rig.pipeline.asleepAndIdle(at: rig.now), "away, and no agent works")
        rig.pipeline.presence(Event(at: rig.now, source: .mac, type: .presence, phase: .end, specificType: "unlocked"))
        XCTAssertFalse(rig.pipeline.asleepAndIdle(at: rig.now), "back, and awake")
        rig.wait(2 * hour, every: 60_000)
        XCTAssertTrue(rig.pipeline.asleepAndIdle(at: rig.now), "dozed off")
    }

    /// The preview (`D`) commits nothing: the checkpoint, the key-value
    /// store, MEMORY.md and the transcript are as they were; and the dream
    /// it previews is the one `d` then makes.
    func testThePreviewChangesNothing() async throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("boop-memory-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: dir) }
        let files = try MemoryStore(directory: dir, today: "2026-10-31")
        let store = try KeyValueStore(directory: nil)
        let queue = DispatchQueue(label: "memory-test")
        let memory = Memory(store: store, time: utc,
                            writer: StubWriter.of("## You\n## Your work\n## You and Boop\n- You stroke Boop most mornings.\n## Day\nyou stroked Boop."), prompt: "p",
                            files: files, queue: queue)
        let t0 = at(2026, 10, 31, 9)
        queue.sync { memory.heard(stroke(1, t0), line: nil) }
        let rows = store.prefixed(""), file = files.written().markdown, span = memory.span, seq = memory.dreams.seq
        let (dream, question) = try XCTUnwrap(queue.sync { memory.previewQuestion(at: t0 + hour) })
        let answered = await memory.answer(try XCTUnwrap(question))
        let preview = queue.sync { memory.preview(dream, answered: answered) }
        XCTAssertEqual(preview.dream?.sentence, "you stroked it once")
        XCTAssertEqual(preview.report?.added, [1])
        XCTAssertNotEqual(preview.after, preview.before)
        XCTAssertEqual(store.prefixed(""), rows, "the key-value store")
        XCTAssertEqual(files.written().markdown, file, "MEMORY.md")
        XCTAssertEqual(memory.span, span, "the span")
        XCTAssertEqual(memory.dreams.seq, seq, "the checkpoint")
        XCTAssertNil(memory.dream, "no dream kept")
        queue.sync { memory.dreamNow(at: t0 + hour) }
        for _ in 0..<150 where queue.sync(execute: { memory.dreaming }) { try await Task.sleep(nanoseconds: 20_000_000) }
        XCTAssertEqual(files.written().markdown, preview.after, "d makes what D showed")
    }

    /// A note goes from the transcript into its day's file, by who left
    /// it: the writer's or an agent's `noted`, and what a result card asked
    /// Boop to remember. An agent's tool line is checked again as it's read.
    func testNotesGoIntoTheDaysFile() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("boop-memory-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: dir) }
        let files = try MemoryStore(directory: dir, today: "2026-10-31")
        let memory = Memory(store: try KeyValueStore(directory: nil), time: utc, files: files)
        let t0 = at(2026, 10, 31, 14, 2)
        memory.heard(Event(seq: 1, at: t0, source: .boop, type: .noted, specificType: "", data: ["by": "mind", "text": "You have a demo on Friday."]), line: nil)
        memory.heard(Event(seq: 2, at: t0 + hour, source: .claude, type: .card, phase: .end, specificType: "result",
                           data: ["agent": "claude", "text": "done", "remember": "You want small commits."]), line: nil)
        XCTAssertEqual(files.notes(day: "2026-10-31"), ["14:02 · mind · You have a demo on Friday.", "15:02 · claude · You want small commits."])
        let line = try XCTUnwrap(JSONSerialization.jsonObject(with: CardTool.line(note: "You ship on Fridays.", by: "codex")) as? [String: Any])
        XCTAssertEqual(CardTool.readNote(line)?.by, "codex")
        XCTAssertNil(CardTool.readNote(["note": ["text": "You owe the bank a loan.", "by": "claude"]]), "nothing private")
        XCTAssertEqual(CardTool.readNote(["note": ["text": "You ship on Fridays.", "by": "Cursor Agent!"]])?.by, "cursoragent",
                       "any tool client, its name a plain word")
        XCTAssertEqual(CardTool.readNote(["note": ["text": "You ship on Fridays.", "by": "mind"]])?.by, "agent", "never the mind's")
        XCTAssertTrue(CardTool.tools().contains { $0["name"] as? String == "note" })
    }

    /// MOOD.md: how Boop feels now and a line for each of the last days,
    /// written as the mood moves. The writer's seed gets the days before today.
    func testMoodMdFollowsTheMood() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("boop-memory-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: dir) }
        let files = try MemoryStore(directory: dir, today: "2026-10-31")
        let memory = Memory(store: try KeyValueStore(directory: nil), time: utc, files: files)
        func mood(_ seq: Int, _ at: Int64, _ from: String, _ to: String) {
            var e = Event.did("mood", for: nil, action: MoodOutput.outputName, by: "rules", facts: ["from": .string(from), "to": .string(to)], at: at)
            e.seq = seq
            memory.heard(e, line: nil)
        }
        mood(1, at(2026, 10, 30, 16, 30), "calm", "cross")
        mood(2, at(2026, 10, 31, 9, 5), "cross", "calm")
        mood(3, at(2026, 10, 31, 11), "calm", "happy")
        let text = try String(contentsOf: dir.appendingPathComponent("MOOD.md"), encoding: .utf8)
        XCTAssertTrue(text.contains("Now: happy, since 11:00 on 2026-10-31."))
        XCTAssertTrue(text.contains("- 2026-10-31 · cross, calm from 09:05, happy from 11:00\n- 2026-10-30 · calm, cross from 16:30\n"))
        XCTAssertEqual(memory.moods(before: "2026-10-31"), ["Friday: calm, cross from 16:30"])
    }

    /// A morning stroke is from 5:00 to 11:00: 02:00 is still your night.
    func testAMorningStrokeIsAfterFive() throws {
        let memory = Memory(store: try KeyValueStore(directory: nil), time: utc)
        memory.heard(stroke(1, at(2026, 10, 31, 2)), line: nil)
        XCTAssertNil(memory.span?.tallies.strokesAM, "02:00")
        memory.heard(stroke(2, at(2026, 10, 31, 4, 59)), line: nil)
        XCTAssertNil(memory.span?.tallies.strokesAM, "04:59")
        memory.heard(stroke(3, at(2026, 10, 31, 5)), line: nil)
        XCTAssertEqual(memory.span?.tallies.strokesAM, 1, "05:00")
        memory.heard(stroke(4, at(2026, 10, 31, 11)), line: nil)
        XCTAssertEqual(memory.span?.tallies.strokesAM, 1, "11:00")
    }

    /// A dream's write still being made when you ask Boop to forget doesn't
    /// land: it was asked from what you've just forgotten.
    func testAForgetDuringADreamDropsItsWrite() async throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("boop-memory-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: dir) }
        let files = try MemoryStore(directory: dir, today: "2026-10-31")
        let queue = DispatchQueue(label: "memory-test")
        let gate = WriterGate()
        let memory = Memory(store: try KeyValueStore(directory: nil), time: utc,
                            writer: GatedWriter(gate: gate, reply: "## You\n## Your work\n## You and Boop\n- You stroke Boop most mornings.\n## Day\nyou stroked Boop.").writer, prompt: "p",
                            files: files, queue: queue)
        let t0 = at(2026, 10, 31, 9)
        queue.sync {
            memory.heard(stroke(1, t0), line: nil)
            memory.dreamNow(at: t0 + hour)
        }
        queue.sync { memory.forgetAboutYou() }
        gate.open()
        for _ in 0..<150 where queue.sync(execute: { memory.dreaming }) { try await Task.sleep(nanoseconds: 20_000_000) }
        XCTAssertFalse(queue.sync { memory.dreaming })
        XCTAssertEqual(files.written().notes, [], "the night is dropped")
        XCTAssertEqual(files.written().recently, [])
    }

    /// The page is read on the queue as the dream starts, and its write
    /// takes out only the notes the page held: one left while the model
    /// answers isn't on the page, and waits for the next dream.
    func testANoteLeftWhileTheDreamIsAskedWaits() async throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("boop-memory-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: dir) }
        let files = try MemoryStore(directory: dir, today: "2026-10-31")
        let queue = DispatchQueue(label: "memory-test")
        let gate = WriterGate()
        let memory = Memory(store: try KeyValueStore(directory: nil), time: utc,
                            writer: GatedWriter(gate: gate, reply: "## You\n## Your work\n## You and Boop\n- You stroke Boop most mornings.\n## Day\nyou stroked Boop.").writer, prompt: "p",
                            files: files, queue: queue)
        let t0 = at(2026, 10, 31, 9)
        try queue.sync {
            try files.keep(note: "strokes it first thing", by: "mind", at: "09:00", day: "2026-10-31")
            memory.heard(stroke(1, t0), line: nil)
            memory.dreamNow(at: t0 + hour)
            try files.keep(note: "has a demo on Friday", by: "claude", at: "10:00", day: "2026-10-31")
        }
        gate.open()
        for _ in 0..<150 where queue.sync(execute: { memory.dreaming }) { try await Task.sleep(nanoseconds: 20_000_000) }
        let page = try XCTUnwrap(gate.pages.first)
        XCTAssertTrue(page.contains("strokes it first thing"))
        XCTAssertFalse(page.contains("demo"), "left after the page was read")
        XCTAssertEqual(files.notes(day: "2026-10-31"), ["10:00 · claude · has a demo on Friday"], "unread, so kept")
    }

    /// A dream resets its span at once, so its digest is kept at once: a
    /// quit before the writer answers loses no counts, and the reply adds
    /// only its notes, counting nothing twice.
    func testADreamKeepsItsDigestBeforeTheWriterAnswers() async throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("boop-memory-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: dir) }
        let files = try MemoryStore(directory: dir, today: "2026-10-31")
        let queue = DispatchQueue(label: "memory-test")
        let gate = WriterGate()
        let memory = Memory(store: try KeyValueStore(directory: nil), time: utc,
                            writer: GatedWriter(gate: gate, reply: "## You\n## Your work\n## You and Boop\n- You stroke Boop most mornings.\n## Day\nyou stroked Boop.").writer, prompt: "p",
                            files: files, queue: queue)
        let t0 = at(2026, 10, 31, 9)
        queue.sync {
            memory.heard(stroke(1, t0), line: nil)
            memory.dreamNow(at: t0 + hour)
        }
        XCTAssertEqual(files.days().digests.map(\.strokes), [1], "kept before any answer")
        gate.open()
        for _ in 0..<150 where queue.sync(execute: { memory.dreaming }) { try await Task.sleep(nanoseconds: 20_000_000) }
        XCTAssertEqual(files.days().digests.map(\.strokes), [1], "once")
        XCTAssertEqual(files.written().notes.map(\.text), ["You stroke Boop most mornings."])
    }

    /// The telling offers `sign-lines/dreams.md`'s signs the dream's tags fit, the
    /// tagged ones first in the file's order (the person's first), then
    /// the plain ones; a line whose tags the day lacks never.
    func testTheTellingOffersTheDreamsSigns() throws {
        let lines = TaggedLine.parse("""
            - [fond] dreamt of u
            - [distant] where were u?
            - [failed] bad dream
            - [halloween] spooky dreams
            - had a dream
            """)
        XCTAssertEqual(Signs.dreams(lines, tags: ["fond", "failed"]), ["dreamt of u", "bad dream", "had a dream"])
        XCTAssertEqual(Signs.dreams(lines, tags: ["fond", "halloween"]), ["dreamt of u", "spooky dreams", "had a dream"])
        let poke = Event(at: 0, source: .device, type: .poke, specificType: "input")
        let react = MomentOutput(queue: { _, _ in }, blocked: { nil }, speaks: { false }, dreams: lines, line: { _ in Line("", facts: ["dream_tags": .array([.string("distant")])]) })
        let sign = try XCTUnwrap(react.questions(now: poke, log: Transcript.log().view(now: 0)).first { $0.key == Signs.questionKey })
        XCTAssertEqual(sign.options.map(\.name), ["none", "where were u?", "had a dream"])
        XCTAssertTrue(sign.text.contains("dream"))
    }

    /// The moment that tells the dream starting, for the event `seq`, as
    /// the react output's would; and its end, `failed` why or done.
    private func moment(_ rig: CoreRig, for seq: Int, failed why: String? = nil) {
        let h = rig.pipeline.harness
        let did = h.emit(Event.did("Boop had a happy moment.", for: seq, action: MomentOutput.outputName, by: "brain", open: true, at: rig.now))
        h.emit(Event.ended(did.seq, action: MomentOutput.outputName, by: "brain", failed: why, at: rig.now))
    }

    /// A line counts as shown once its moment has played: one a needs-you cut
    /// is offered again, as a dream that was cut is told again.
    func testALineCountsAsShownOnceItsMomentHasPlayed() throws {
        let rig = CoreRig()
        let memory = Memory(store: try KeyValueStore(directory: nil), time: rig.time)
        memory.attach(to: rig.pipeline)
        let h = rig.pipeline.harness
        func started() -> Event {
            h.emit(Event.did("Boop had a moment.", for: nil, action: MomentOutput.outputName, by: "brain", open: true, facts: ["felt": "You stay up late."], at: rig.now))
        }
        let cut = started()
        XCTAssertEqual(memory.feltShown(), [:], "not yet played")
        h.emit(Event.ended(cut.seq, action: MomentOutput.outputName, by: "brain", failed: "cut short: something needed you", at: rig.now))
        XCTAssertEqual(memory.feltShown(), [:], "a needs-you cut it")
        let played = started()
        h.emit(Event.ended(played.seq, action: MomentOutput.outputName, by: "brain", failed: nil, at: rig.now))
        XCTAssertEqual(memory.feltShown().keys.sorted(), ["You stay up late."])
    }

    /// A note brought up rests 14 days, though the nightly write gives it a
    /// new line, and other words.
    func testANoteBroughtUpRestsWhateverItsLine() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("boop-memory-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: dir) }
        let files = try MemoryStore(directory: dir, today: "2026-10-31")
        let memory = Memory(store: try KeyValueStore(directory: nil), time: utc, files: files)
        func night(_ note: String, _ line: String) throws {
            try files.keep(WrittenMemory.from(notes: ["you · 2026-10-31 · " + note], recently: [])!, day: "2026-10-31")
            var days = files.days()
            days.signs = [note: line]
            memory.keep(days)
        }
        let t0 = at(2026, 10, 31, 9), day = 24 * hour
        try night("You give your agents short asks.", "few words, big asks")
        let felt = try XCTUnwrap(memory.felt(at: t0).first)
        XCTAssertEqual(felt.line, "few words, big asks")
        memory.keepBrought(["felt": .string(felt.note)], at: t0)
        try night("You give your agents short asks.", "three words and go")
        XCTAssertEqual(memory.felt(at: t0 + day), [], "a new line for the same note")
        try night("You give your agents short asks, as usual.", "short asks again")
        XCTAssertEqual(memory.felt(at: t0 + 2 * day), [], "the note reworded")
        try night("You take a walk after lunch.", "walk today?")
        XCTAssertEqual(memory.felt(at: t0 + 2 * day).map(\.line), ["walk today?"])
        try night("You give your agents short asks.", "few words, big asks")
        XCTAssertEqual(memory.felt(at: t0 + 14 * day).count, 1, "after its rest")
    }

    /// TranscriptView.told: the dream is told on your first coming back
    /// of the day after: never an agent's event or while you're away, and
    /// once.
    func testTheDreamIsToldTheFirstTimeYouShowUp() throws {
        let rig = CoreRig()
        let memory = Memory(store: try KeyValueStore(directory: nil), time: rig.time)
        memory.attach(to: rig.pipeline)
        rig.note(Fx(rig.pipeline.gesture("stroke", at: rig.now)))
        rig.turn(60_000)
        rig.pipeline.presence(Event(at: rig.now, source: .mac, type: .presence, phase: .start, specificType: "locked",
                                    data: ["since": .int(rig.now)]))
        rig.wait(22 * hour, every: 60_000)
        let dream = try XCTUnwrap(memory.dream, "away, with no agent working: it dreamed")
        XCTAssertFalse(dream.told)
        let told = { (fx: Fx) in events(fx).compactMap { $0.facts["dream_day"]?.string } }
        XCTAssertEqual(told(rig.turn(60_000)), [], "an agent's turn while you're away tells nothing")
        let back = rig.note(Fx(rig.pipeline.presence(Event(at: rig.now, source: .mac, type: .presence, phase: .end,
                                                               specificType: "unlocked"))))
        XCTAssertEqual(told(back), [dream.day])
        let line = try XCTUnwrap(events(back).first)
        XCTAssertEqual(line.notes.last, "\(rig.pipeline.buddy.name) dreamed about \(dream.about ?? ""): \(dream.sentence).")
        XCTAssertEqual(Narration.of(rig.pipeline.transcript.event(line.seq)!, line: Line(line.line, facts: line.facts))?.fact,
                       dream.fact, "the dream is the reason")
        moment(rig, for: line.seq)
        XCTAssertTrue(memory.dream?.told == true)
        XCTAssertEqual(told(rig.poke()), [], "told once")
    }

    /// With no coming back since the dream (the Mac stayed awake, and Boop
    /// dozed off), your first touch tells it; a prompt or a word to Boop
    /// never does.
    func testWithNoBackTheFirstTouchTellsTheDream() throws {
        let rig = CoreRig()
        let memory = Memory(store: try KeyValueStore(directory: nil), time: rig.time)
        memory.attach(to: rig.pipeline)
        rig.note(Fx(rig.pipeline.gesture("stroke", at: rig.now)))
        rig.turn(60_000)
        rig.wait(22 * hour, every: 60_000)
        let dream = try XCTUnwrap(memory.dream, "dozed off, with no agent working: it dreamed")
        let told = { (fx: Fx) in events(fx).compactMap { $0.facts["dream_day"]?.string } }
        rig.send(.turnStart, prompt: "good morning, fix the tests")
        XCTAssertEqual(told(rig.note(Fx(rig.pipeline.said("morning boop", by: .device, at: rig.now)))), [], "a word to Boop")
        XCTAssertFalse(memory.dream?.told == true, "nor a prompt")
        XCTAssertEqual(told(rig.note(Fx(rig.pipeline.gesture("stroke", at: rig.now)))), [dream.day], "the first touch")
    }

    /// A telling your next poke cut short comes once more: never in the
    /// same run of pokes, nor while Boop is upset.
    func testADreamCutShortIsToldOnceMoreAtACalmTime() throws {
        let rig = CoreRig()
        let memory = Memory(store: try KeyValueStore(directory: nil), time: rig.time)
        memory.attach(to: rig.pipeline)
        var upset = false
        rig.pipeline.view.upset = { upset }
        rig.note(Fx(rig.pipeline.gesture("stroke", at: rig.now)))
        rig.turn(60_000)
        rig.wait(22 * hour, every: 60_000)
        let dream = try XCTUnwrap(memory.dream)
        let told = { (fx: Fx) in events(fx).compactMap { $0.facts["dream_day"]?.string } }
        let cut = "cut short: something newer played"
        let first = rig.poke()
        XCTAssertEqual(told(first), [dream.day])
        moment(rig, for: try XCTUnwrap(events(first).first).seq, failed: cut)
        rig.wait(1_000)
        XCTAssertEqual(told(rig.poke()), [], "the same run")
        upset = true
        rig.wait(TranscriptView.retellAfterMs, every: 60_000)
        XCTAssertEqual(told(rig.poke()), [], "it's cross")
        upset = false
        rig.wait(60_000)
        let again = rig.poke()
        XCTAssertEqual(told(again), [dream.day], "calm again")
        moment(rig, for: try XCTUnwrap(events(again).first).seq, failed: cut)
        rig.wait(TranscriptView.retellAfterMs, every: 60_000)
        XCTAssertEqual(told(rig.poke()), [], "once more only")
    }
}

/// A reader that counts what it reads, and remembers its closes. Not
/// nested in a test: the shim's runner generator would take it for the
/// test class.
final class CountingReader: TranscriptReader {
    let name = "count"
    var closed: [String] = []
    func open(day: String, carry: Int?) -> Int { 0 }
    func read(_ e: Event, line: Line?, into n: inout Int) -> Bool {
        n += 1
        return true
    }
    func close(day: String, state: Int, live: Bool) { closed.append("\(day) \(state) \(live ? "live" : "catching up")") }
}

final class WriterGate: @unchecked Sendable {
    private let lock = NSLock()
    private var isOpen = false
    private var asked: [String] = []
    func open() { lock.withLock { isOpen = true } }
    var opened: Bool { lock.withLock { isOpen } }
    /// The pages the writer was asked, in order.
    var pages: [String] { lock.withLock { asked } }
    func ask(_ page: String) { lock.withLock { asked.append(page) } }
}

/// A writer that answers once the test lets it.
struct GatedWriter: DreamModel {
    let gate: WriterGate, reply: String
    func run(_ text: String) async -> String? {
        gate.ask(text)
        while !gate.opened { try? await Task.sleep(nanoseconds: 2_000_000) }
        return reply
    }
    var writer: @Sendable () -> DreamModel? { { self } }
}
