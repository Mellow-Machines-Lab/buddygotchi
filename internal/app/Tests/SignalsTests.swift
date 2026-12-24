import Foundation
import MellowHarness
import XCTest
@testable import BoopDevKit
@testable import BoopKit

/// What Boop notices of your day on the Mac (`Signal`): a report is a
/// `signal` event and back, the runtime keeps conditions open across
/// launches, the view gives each its entry's line and wakes no pass for any,
/// and a call, music and speaking start and end as `Along` says.
final class SignalsTests: XCTestCase, HeadlessRig {

    // MARK: The report

    /// A report is a `signal` event from the Mac, its name the specific
    /// type, its labels and source beside its facts, and the same report
    /// read back from it.
    func testAReportIsAnEventAndBack() throws {
        let report = Signal.Report(name: "app", phase: .start, labels: Signal.Labels(.distraction, .you, .small),
                                   facts: ["category": "social"], by: FrontAppSource.name)
        let e = report.event(at: t0)
        XCTAssertEqual(e.kind, "signal_start")
        XCTAssertEqual(e.from, .mac)
        XCTAssertEqual(e.specificType, "app")
        XCTAssertEqual(e["sort"]?.string, "distraction")
        XCTAssertEqual(e["about"]?.string, "you")
        XCTAssertEqual(e["weight"]?.string, "small")
        XCTAssertEqual(e["by"]?.string, "front_app")
        XCTAssertEqual(Signal.Report(e), report)
        let once = try XCTUnwrap(Signal.Report("mail", facts: ["new": 2]))
        XCTAssertEqual(once.event(at: t0).kind, "signal")
        XCTAssertEqual(Signal.Report(once.event(at: t0)), once)
        XCTAssertNil(Signal.Report(Event(at: t0, source: .mac, type: .presence, phase: .start, specificType: "idle")))
        XCTAssertNil(Signal.Report(Event(at: t0, source: .mac, type: .signal, specificType: "mail")), "no labels")
    }

    /// Only the facts a report's entry allows reach the event, each of a
    /// value it allows; any report keeps `unseen` (why, in words), and a
    /// condition's end its `since`; a name the catalog doesn't know keeps
    /// none.
    func testOnlyAllowedFactsReachTheEvent() throws {
        func facts(_ r: Signal.Report?) throws -> [String: JSONValue] { try XCTUnwrap(Signal.Report(XCTUnwrap(r).event(at: t0))).facts }
        try XCTAssertEqual(facts(Signal.Report("app", phase: .start, facts: ["category": "social", "app": "Safari", "title": "x"])),
                       ["category": "social"])
        try XCTAssertEqual(facts(Signal.Report("app", phase: .start, facts: ["category": "Safari"])), [:], "not a category")
        try XCTAssertEqual(facts(Signal.Report("mail", facts: ["new": 3, "count": 3, "from": "Ann"])), ["new": 3])
        try XCTAssertEqual(facts(Signal.Report("mail", facts: ["new": "three"])), [:], "a number is a number")
        try XCTAssertEqual(facts(Signal.Report("music", phase: .start, facts: ["since": .int(t0), "unseen": "first look"])),
                       ["unseen": "first look"], "a start has no since")
        try XCTAssertEqual(facts(Signal.Report("music", phase: .end, facts: ["since": .int(t0), "unseen": "launch"])),
                       ["since": .int(t0), "unseen": "launch"])
        try XCTAssertEqual(facts(Signal.Report("mail", facts: ["new": 1, "unseen": 3])), ["new": 1], "why is words")
        let unknown = Signal.Report(name: "tweet", labels: Signal.Labels(.arrived, .you, .small), facts: ["text": "hi"], by: "dev")
        try XCTAssertEqual(facts(unknown), [:])
    }

    /// The catalog is every source's own entries, each name once; every
    /// part has a sentence whose slots are facts it allows, with words for
    /// each value; no fact is named as a report's own field, a derived
    /// fact (`count`) or the runtime's (`since`, `unseen`); and a
    /// condition starts and ends while anything else just happens.
    func testTheCatalogIsTheSourcesEntries() throws {
        let names = Signal.sources.flatMap { $0.entries.keys }
        XCTAssertEqual(Set(Signal.catalog.keys), Set(names))
        XCTAssertEqual(Signal.catalog.count, names.count, "each name in one source")
        XCTAssertEqual(Set(Signal.sources.map { $0.name }).count, Signal.sources.count)
        let reserved: Set<String> = Signal.ownKeys.union([Signal.sinceFact, Signal.unseenFact, Derived.countToday,
                                                          Derived.countHour, Derived.countRecent, Derived.sinceLast,
                                                          Derived.lastedMs, Derived.inARow, Derived.count, Derived.lasted])
        for source in Signal.sources {
            for (name, entry) in source.entries {
                XCTAssertEqual(Signal.catalog[name]?.source, source.name, name)
                for (key, fact) in entry.facts {
                    XCTAssertFalse(reserved.contains(key), "\(name)'s \(key) is reserved")
                    if case .one(let values, _) = fact {
                        XCTAssertFalse(values.isEmpty, name)
                        XCTAssertFalse(values.values.contains(""), name)
                    }
                }
                let parts = entry.isCondition ? [entry.part(.start), entry.part(.end)] : [entry.part(nil)]
                for part in parts {
                    let sentence = try XCTUnwrap(part?.sentence, name)
                    XCTAssertTrue(sentence.hasSuffix("."), sentence)
                    var rest = sentence
                    for key in entry.facts.keys { rest = rest.replacingOccurrences(of: "{\(key)}", with: "") }
                    XCTAssertFalse(rest.contains("{"), "\(sentence): a slot for a fact it doesn't allow")
                }
                if entry.isCondition {
                    XCTAssertNotNil(Signal.Report(name, phase: .start), name)
                    XCTAssertNotNil(Signal.Report(name, phase: .end), name)
                    XCTAssertNil(Signal.Report(name), "\(name) is a condition")
                    XCTAssertGreaterThan(entry.longestMs ?? 0, 0, name)
                } else {
                    XCTAssertNotNil(Signal.Report(name), name)
                    XCTAssertNil(Signal.Report(name, phase: .start), "\(name) just happens")
                    XCTAssertNil(entry.longestMs, name)
                }
            }
        }
        XCTAssertNil(Signal.Report("tweet"))
        XCTAssertEqual(Signal.Report("on_call", phase: .start)?.by, "along")
        XCTAssertTrue(Signal.Weight.medium < .big && Signal.Weight.small < .medium)
    }

    /// The view's sentence is the entry's, a slot filled with its words;
    /// a name the catalog doesn't know never says its name.
    func testTheSentenceIsTheEntrys() throws {
        func line(_ r: Signal.Report?) throws -> String { EventLine.signal(try XCTUnwrap(r), name: "Pip") }
        try XCTAssertEqual(line(Signal.Report("on_call", phase: .start)), "You're on a call.")
        try XCTAssertEqual(line(Signal.Report("on_call", phase: .end)), "You're off the call.")
        try XCTAssertEqual(line(Signal.Report("app", phase: .end, facts: ["category": "video"])), "You left a video.")
        try XCTAssertEqual(line(Signal.Report("app", phase: .start)), "You switched to something.")
        let tweet = Signal.Report(name: "secret_tweet", phase: .start, labels: Signal.Labels(.arrived, .you, .small), by: "dev")
        try XCTAssertEqual(line(tweet), "Something started.")
        try XCTAssertEqual(line(Signal.Report(name: "secret_tweet", labels: tweet.labels, by: "dev")), "Something happened.")
    }

    // MARK: Open conditions

    /// A start opens a condition and its end closes it, with when it
    /// started; a start again, or an end of one not open, changes nothing;
    /// what's open is kept in the key-value store.
    func testOpenConditionsStartEndAndAreKept() throws {
        let store = try KeyValueStore(directory: nil)
        var open = OpenConditions()
        let start = try XCTUnwrap(Signal.Report("on_call", phase: .start)), end = try XCTUnwrap(Signal.Report("on_call", phase: .end))
        XCTAssertEqual(open.take(start, at: t0), start)
        XCTAssertNil(open.take(start, at: t0 + minute), "already open")
        let music = try XCTUnwrap(Signal.Report("music", phase: .end))
        XCTAssertNil(open.take(music, at: t0), "never opened")
        XCTAssertEqual(open.since, ["on_call": t0])
        try open.save(to: store)
        XCTAssertNotNil(store.string(OpenConditions.key))
        var read = OpenConditions.load(from: store)
        XCTAssertEqual(read, open)
        XCTAssertEqual(read.take(end, at: t0 + 5 * minute)?.facts["since"]?.int, t0)
        XCTAssertTrue(read.open.isEmpty)
        try read.save(to: store)
        XCTAssertNil(store.string(OpenConditions.key), "none open: the key goes")
        XCTAssertEqual(OpenConditions.load(from: store), OpenConditions())
        let mail = try XCTUnwrap(Signal.Report("mail"))
        XCTAssertEqual(read.take(mail, at: t0), mail, "not a condition: as it is")
        XCTAssertTrue(read.open.isEmpty)
    }

    /// An open condition keeps its start's allowed facts, kept across a
    /// relaunch, and its end carries them: one the runtime closes too.
    func testAConditionKeepsItsFacts() throws {
        let store = try KeyValueStore(directory: nil)
        var open = OpenConditions()
        let code = try XCTUnwrap(Signal.Report("app", phase: .start, facts: ["category": "code", "title": "secret.swift"]))
        _ = open.take(code, at: t0)
        XCTAssertEqual(open.open["app"], .init(since: t0, facts: ["category": "code"]), "only what the entry allows")
        try open.save(to: store)
        var read = OpenConditions.load(from: store)
        XCTAssertEqual(read, open)
        let end = try XCTUnwrap(read.take(XCTUnwrap(Signal.Report("app", phase: .end)), at: t0 + minute))
        XCTAssertEqual(end.facts["category"], "code")
        _ = read.take(code, at: t0 + 2 * minute)
        XCTAssertEqual(read.atLaunch().first?.facts["category"], "code", "a launch's end says what ended")
        // Its labels are its start's for its facts: a video is a distraction.
        XCTAssertEqual(OpenConditions.Open(since: t0, facts: ["category": "video"]).labels(of: "app"), Signal.Labels(.distraction, .you, .small))
        XCTAssertEqual(OpenConditions.Open(since: t0, facts: ["category": "code"]).labels(of: "app"), Signal.Labels(.started, .you, .small))
        // An end is about whom its start was, in every entry: the runtime's
        // ends need nothing kept for it.
        for (name, known) in Signal.catalog where known.entry.isCondition {
            XCTAssertEqual(known.entry.labels(.end)?.about, known.entry.labels(.start)?.about, name)
        }
    }

    /// At a launch every condition left open ends (`unseen`: `launch`); a
    /// condition open past its longest believable length ends as stale.
    func testLaunchAndStaleCloseConditions() throws {
        var open = OpenConditions(open: ["on_call": .init(since: t0), "music": .init(since: t0 + minute)])
        let ends = open.atLaunch()
        XCTAssertEqual(ends.map(\.name), ["music", "on_call"])
        XCTAssertEqual(ends.map(\.phase), [.end, .end])
        XCTAssertEqual(ends.map { $0.facts["unseen"]?.string }, ["launch", "launch"])
        XCTAssertEqual(ends.last?.facts["since"]?.int, t0)
        XCTAssertTrue(open.open.isEmpty)

        let hour = 60 * minute
        open = OpenConditions(open: ["speaking": .init(since: t0), "music": .init(since: t0)])
        XCTAssertEqual(open.stale(at: t0 + hour), [], "an hour is believable speaking")
        let stale = open.stale(at: t0 + hour + 1)
        XCTAssertEqual(stale.map(\.name), ["speaking"])
        XCTAssertEqual(stale.first?.facts["unseen"]?.string, "stale")
        XCTAssertEqual(open.since, ["music": t0])
    }

    // MARK: The view

    /// Each signal has a plain line, the category only for the app in
    /// front, and its labels and facts; none wakes the brain, a big one
    /// included: the rules answer signals.
    func testTheLineAndNoPass() throws {
        let rig = CoreRig()
        func view(_ r: Signal.Report) throws -> ViewEvent {
            try XCTUnwrap(rig.pipeline.signal(r, at: rig.now).views.first)
        }
        let call = try view(XCTUnwrap(Signal.Report("on_call", phase: .start)))
        XCTAssertEqual(call.line, "You're on a call.")
        XCTAssertEqual(call.name, "signal start")
        XCTAssertEqual(call.facts["sort"], "started")
        XCTAssertEqual(call.facts["about"], "other_people")
        XCTAssertEqual(call.facts["weight"], "medium")
        XCTAssertFalse(call.wakesBrain)
        let ended = try view(XCTUnwrap(Signal.Report("on_call", phase: .end, facts: ["since": .int(rig.now - 5 * minute)])))
        XCTAssertEqual(ended.line, "You're off the call after 5 minutes.")
        XCTAssertNil(ended.facts["since"], "an epoch time never reaches the brain")
        XCTAssertEqual(ended.facts["lasted_ms"], .int(5 * minute))
        let mail = try view(XCTUnwrap(Signal.Report("mail", facts: ["new": 4])))
        XCTAssertEqual(mail.line, "Mail arrived: 4 today.", "the count sums its new messages")
        XCTAssertEqual(mail.facts["new"], 4)
        XCTAssertEqual(mail.facts["count_today"], 4, "and the derived facts (DerivedTests)")
        XCTAssertFalse(mail.wakesBrain)
        let social = Signal.Report(name: "app", phase: .start, labels: Signal.Labels(.distraction, .you, .small),
                                   facts: ["category": "social"], by: FrontAppSource.name)
        let switched = try view(social)
        XCTAssertEqual(switched.line, "You switched to something social.")
        var big = try XCTUnwrap(Signal.Report("rain", phase: .start))
        big.labels.weight = .big
        let soon = try view(big)
        XCTAssertEqual(soon.line, "It started raining.")
        XCTAssertFalse(soon.wakesBrain, "a big one wakes no pass either, prompt or not")
    }

    /// The daily counts, the memory's tallies, the dream and your usual
    /// read nothing of a signal.
    func testTheReadersReadNoSignal() throws {
        let counts = CountsReader(time: LocalTime(), keep: { _ in })
        var state = counts.open(day: "2026-12-13", carry: nil)
        let e = try XCTUnwrap(Signal.Report("on_call", phase: .start)).event(at: t0)
        XCTAssertFalse(counts.read(e, line: nil, into: &state))
        XCTAssertNil(state.lastAt as Int64?)
        let memory = MemoryReader(time: LocalTime())
        var tallies = memory.open(day: "2026-12-13", carry: nil)
        XCTAssertFalse(memory.read(e, line: nil, into: &tallies))
        XCTAssertNil(tallies.lastEvent)
        let dream = DreamReader(time: LocalTime())
        var span = dream.open(day: "2026-12-13", carry: nil)
        XCTAssertFalse(dream.read(e, line: nil, into: &span))
        XCTAssertEqual(span, DreamReader.Span())
        let usual = Normals.opening(day: "2026-12-13", Normals())
        let line = Line("You're on a call.", facts: ["sort": "started", "count_today": 1])
        XCTAssertEqual(Normals.adding(e, line: line, to: usual), usual)
    }

    /// A signal is the background (`Event.isBackground`): never the
    /// newest event a pass is about, and never the end of a run of pokes.
    func testASignalIsTheBackground() throws {
        let log = Transcript.log(time: LocalTime())
        let poke = log.append(Event(at: t0, source: .device, type: .poke, specificType: ""), now: t0)
        let mail = try XCTUnwrap(Signal.Report("mail")).event(at: t0 + 1000)
        XCTAssertTrue(mail.isBackground)
        XCTAssertFalse(poke.isBackground)
        XCTAssertFalse(TranscriptView.stopsThePokes(mail, log.view(now: t0 + 1000)))
        log.append(mail, now: t0 + 1000)
        XCTAssertEqual(MomentOutput.about(nil, log.view(now: t0 + 1000))?.seq, poke.seq)
    }

    // MARK: The runtime

    var dir: URL!

    override func setUpWithError() throws { try makeDir("signals") }
    override func tearDownWithError() throws { removeDir() }

    func signals(_ runtime: Runtime, _ clock: VirtualClock) -> [Event] { logged(runtime, clock) { $0.type == .signal } }

    /// `{"dev":"signal"}` logs a report, its labels the catalog's unless
    /// it gives its own; a line with a phase its name hasn't, or no labels
    /// for a name the catalog doesn't know, is refused.
    func testTheDevLine() throws {
        let clock = VirtualClock(t0)
        let runtime = try makeRuntime(clock: clock)
        dev(runtime, #"{"dev":"signal","name":"mail","facts":{"new":3,"count":3}}"#)
        dev(runtime, #"{"dev":"signal","name":"rain","phase":"start","weight":"small"}"#)
        dev(runtime, #"{"dev":"signal","name":"mail","phase":"start"}"#)
        dev(runtime, #"{"dev":"signal","name":"tweet"}"#)
        dev(runtime, #"{"dev":"signal","name":"tweet","sort":"arrived","about":"you","weight":"small"}"#)
        let logged = signals(runtime, clock).compactMap(Signal.Report.init)
        XCTAssertEqual(logged.map { $0.name }, ["mail", "rain", "tweet"])
        XCTAssertEqual(logged[0].facts, ["new": 3], "only the facts mail allows")
        XCTAssertEqual(logged[0].labels, Signal.Labels(.arrived, .others, .small))
        XCTAssertEqual(logged[1].labels, Signal.Labels(.started, .you, .small))
        XCTAssertEqual(logged[1].by, "weather")
        XCTAssertEqual(logged[2].by, "dev")
        XCTAssertEqual(runtime.home.sync { runtime.openConditions.open.keys.sorted() }, ["rain"])
        XCTAssertEqual(Runtime.report(["name": "rain", "phase": "wait"]), nil)
        XCTAssertEqual(Runtime.report(["name": "rain", "phase": "start", "weight": "huge"]), nil)
        XCTAssertEqual(Runtime.report(["name": "rain", "phase": "start", "weight": 3]), nil)
        XCTAssertEqual(Runtime.report(["name": "rain", "phase": "start"])?.labels, Signal.Labels(.started, .you, .medium))
    }

    /// A call, music and speaking each log one start and one end as
    /// `Along` says them, however many readings come between; one on at
    /// the first reading that decides it is `first look`; locked,
    /// nothing flips and what's open stays open; your hands and the
    /// pointer log nothing.
    func testAlongFlipsAreOneStartAndOneEnd() throws {
        let clock = VirtualClock(t0)
        let runtime = try makeRuntime(clock: clock)
        // The work stretch, which the idle time drives too, aside.
        func alongs() -> [Event] { signals(runtime, clock).filter { $0["by"]?.string == AlongSource.name } }
        func names() -> [String] { alongs().map { "\($0.specificType) \($0.phase?.rawValue ?? "")" } }
        dev(runtime, #"{"dev":"presence","idle_ms":0,"key_idle_ms":0}"#)
        dev(runtime, #"{"dev":"along","camera":true,"pointer":[700,500]}"#)
        for _ in 0..<4 { dev(runtime, #"{"dev":"advance","ms":2000}"#) }
        dev(runtime, #"{"dev":"along","pointer":[900,500]}"#)
        dev(runtime, #"{"dev":"advance","ms":2000}"#)
        XCTAssertEqual(names(), ["on_call start"])
        dev(runtime, #"{"dev":"along","camera":false}"#)
        for _ in 0..<4 { dev(runtime, #"{"dev":"advance","ms":2000}"#) }
        XCTAssertEqual(names(), ["on_call start", "on_call end"])
        XCTAssertEqual(alongs().last?["since"]?.int, t0 + 6000, "the call began at the reading 6 s in")
        dev(runtime, #"{"dev":"along","mic":true}"#)
        dev(runtime, #"{"dev":"advance","ms":1000}"#)
        dev(runtime, #"{"dev":"along","mic":false}"#)
        dev(runtime, #"{"dev":"advance","ms":2000}"#)
        XCTAssertEqual(names().suffix(2), ["speaking start", "speaking end"])
        dev(runtime, #"{"dev":"along","sound":true}"#)
        dev(runtime, #"{"dev":"advance","ms":45000}"#)
        XCTAssertEqual(names().last, "music start")
        dev(runtime, #"{"dev":"presence","signal":"locked"}"#)
        for _ in 0..<30 { dev(runtime, #"{"dev":"advance","ms":2000}"#) }
        XCTAssertEqual(names().count, 5, "locked: nothing flips")
        XCTAssertEqual(runtime.home.sync { runtime.openConditions.open.keys.sorted() }, ["music"], "the stretch ended at the lock")
        let logged = alongs()
        let lines = runtime.home.sync { logged.compactMap { runtime.harness.line($0.seq)?.text } }
        XCTAssertEqual(lines.prefix(2), ["You're on a call, before Pip looked.", "You're off the call."],
                       "on at the first reading that decides it: it was on before Boop looked")
        XCTAssertEqual(logged.first?["unseen"]?.string, "first look")
        XCTAssertNil(logged.last?["unseen"], "the music started while Boop looked")
    }

    /// The hands tick as the runtime runs it (`Runtime.handsTick`): `Along`
    /// read every 250 ms while Boop looks, started again while it doesn't
    /// (`facts` nil), and the watch's reports, as "name phase [unseen]".
    struct Ticks {
        var along = Along(), watch = AlongSource.Watch(), t = t0
        var said: [String] = []

        mutating func run(_ ms: Int64, _ facts: Along.Facts?) {
            for _ in 0..<(ms / 250) {
                var reading: Along.Now?
                if let facts { reading = along.read(facts, anchor: nil, at: t) } else { along = Along() }
                said += watch.reports(reading).map { r in
                    ([r.name, r.phase?.rawValue ?? ""] + (r.facts[Signal.unseenFact] == nil ? [] : ["unseen"])).joined(separator: " ")
                }
                t += 250
            }
        }
    }

    static func facts(sound: Bool = false, camera: Bool = false, scrolling: Bool = false) -> Along.Facts {
        var f = Along.Facts()
        f.keyIdleMs = 60_000
        f.idleMs = 0
        if scrolling { f.scrollIdleMs = 0 }
        f.sound = sound
        f.camera = camera
        return f
    }

    /// While Boop isn't looking nothing flips. When it looks again, each
    /// of a call, music and speaking is compared once its hold knows
    /// what's on, so a flip in the first moments is neither doubled nor
    /// lost: what's still on flips nothing, however it shows (at once, a
    /// tick late, or only once you stop scrolling a feed's sound away); a
    /// real start is one start; and an end found then is marked unseen.
    func testTheWatchFlipsOnlyWhileLooking() {
        let music = Self.facts(sound: true), silent = Self.facts()
        func musicOn() -> Ticks {
            var ticks = Ticks()
            ticks.run(Along.soundOnMs + 250, music)
            XCTAssertEqual(ticks.said, ["music start unseen"], "on at the first reading that decides it")
            ticks.run(minute, nil)
            ticks.said = []
            return ticks
        }
        // (what, the readings after looking again, what's said)
        let cases: [(String, [(Int64, Along.Facts)], [String])] = [
            ("still on", [(2 * minute, music)], []),
            ("the sound a tick late", [(250, silent), (2 * minute, music)], []),
            ("scrolling straight away", [(20_000, Self.facts(sound: true, scrolling: true)), (2 * minute, music)], []),
            ("stopped while away", [(2 * minute, silent)], ["music end unseen"]),
            ("stops once Boop is back", [(2 * minute, music), (Along.soundOffMs + 250, silent)], ["music end"]),
            ("a call that starts as Boop looks", [(2 * minute, Self.facts(sound: true, camera: true))], ["on_call start"]),
        ]
        for (what, readings, said) in cases {
            var ticks = musicOn()
            for (ms, f) in readings { ticks.run(ms, f) }
            XCTAssertEqual(ticks.said, said, what)
        }
        var away = musicOn()
        away.run(10 * minute, nil)
        XCTAssertEqual(away.said, [], "not looking: nothing flips")
        // Undecided, each reads false: the board isn't told it's on.
        var fresh = Along()
        let first = fresh.read(music, anchor: nil, at: t0)
        XCTAssertEqual(first.undecided, Set(Along.Hold.allCases))
        XCTAssertFalse(first.musicHeard)
        let later = fresh.read(music, anchor: nil, at: t0 + Along.speakOffMs)
        XCTAssertEqual(later.undecided, [.call, .music], "nothing recorded for long enough: not speaking")

        var on = Along.Now()
        on.music = true
        on.musicHeard = true
        var call = on
        call.onCall = true
        call.music = false
        var watch = AlongSource.Watch()
        XCTAssertEqual(watch.reports(on).map(\.name), ["music"])
        XCTAssertEqual(watch.reports(call).map(\.name), ["on_call"], "music plays on through a call")
        var along = Along()
        var f = Along.Facts()
        f.sound = true
        f.camera = true
        var now = Along.Now()
        for t in stride(from: t0, through: t0 + 50_000, by: 250) { now = along.read(f, anchor: nil, at: t) }
        XCTAssertTrue(now.onCall && now.musicHeard && !now.music)
        XCTAssertFalse(now.tags.contains("music"))
    }

    /// A condition left open by the last run ends at the next launch,
    /// marked so.
    func testALaunchEndsWhatTheLastRunLeftOpen() throws {
        let clock = VirtualClock(t0)
        var runtime: Runtime? = try makeRuntime(clock: clock)
        dev(runtime!, #"{"dev":"signal","name":"meeting","phase":"start"}"#)
        runtime!.home.sync {}
        runtime = nil
        clock.now += minute
        let again = try makeRuntime(clock: clock)
        XCTAssertEqual(again.home.sync { again.openConditions.since }, ["meeting": t0])
        again.home.sync { again.closeConditionsLeftOpen() }
        let end = try XCTUnwrap(signals(again, clock).last)
        XCTAssertEqual(end.kind, "signal_end")
        XCTAssertEqual(end["unseen"]?.string, "launch")
        XCTAssertEqual(end["since"]?.int, t0)
        XCTAssertEqual(again.home.sync { again.harness.line(end.seq)?.text }, "The meeting ended, as far as Pip knows.",
                       "how long isn't known: the last run may have quit long before")
        XCTAssertNil(again.home.sync { again.harness.line(end.seq)?.facts["lasted_ms"] })
        XCTAssertTrue(again.home.sync { again.openConditions.open.isEmpty })
        let kept = try KeyValueStore(directory: dir).string(OpenConditions.key)
        XCTAssertNil(kept)
    }

    /// A reader that reports what it's told to, as the app's do.
    final class FakeReader: ReadingSource, @unchecked Sendable {
        let source: any SignalSource.Type = BadgesSource.self
        var report: (@Sendable (Signal.Report) -> Void)?
        var stopped = false
        var reading = true

        func start(report: @escaping @Sendable (Signal.Report) -> Void) { self.report = report }
        func stop() { stopped = true }
        /// Each tick's look it was handed (`ReadingSource.look`).
        var looks: [MacNow] = []
        func look(_ mac: MacNow) -> [Signal.Report] {
            looks.append(mac)
            return []
        }
    }

    /// Each tick, once your idle time is known (a dev line's here, the
    /// Mac's in the app), is one look at you at the Mac for every watch
    /// that goes by it: the work stretch's, and each reader's. A lock is
    /// a look at once, and what it ends Boop didn't see end.
    func testTheTickLooksAtTheMac() throws {
        let clock = VirtualClock(t0)
        let reader = FakeReader()
        let runtime = try makeRuntime(clock: clock, sources: [reader])
        try runtime.start()
        defer { runtime.stop() }
        dev(runtime, #"{"dev":"advance","ms":1000}"#)
        XCTAssertEqual(reader.looks, [], "no idle time known: no look")
        func stretch() -> [String] {
            signals(runtime, clock).filter { $0.specificType == "stretch" || $0.specificType == "break" }.map {
                [$0.specificType, $0.phase?.rawValue ?? "", $0[Signal.unseenFact]?.string ?? ""].joined(separator: " ")
                    .trimmingCharacters(in: .whitespaces)
            }
        }
        dev(runtime, #"{"dev":"presence","idle_ms":0}"#)
        dev(runtime, #"{"dev":"advance","ms":1000}"#)
        XCTAssertEqual(reader.looks.last, MacNow(at: clock.now, idleMs: 0))
        XCTAssertEqual(stretch(), ["stretch start first look"])
        for _ in 0..<61 { dev(runtime, #"{"dev":"advance","ms":60000}"#) }
        dev(runtime, #"{"dev":"presence","signal":"locked"}"#)
        XCTAssertEqual(reader.looks.last?.locked, true)
        XCTAssertEqual(stretch(), ["stretch start first look", "stretch end locked", "break start"], "an hour, then a lock")
        dev(runtime, #"{"dev":"presence","signal":"unlocked"}"#)
        dev(runtime, #"{"dev":"advance","ms":1000}"#)
        XCTAssertEqual(stretch().suffix(2), ["break end", "stretch start"], "back")
    }

    /// The app's readers start at launch, after what the last run left
    /// open is closed; each report is logged on `home`; the names of
    /// those that read are what runs, since when they read with no break
    /// (`BuddySetup.running`: a quiet day is news only from a source that has
    /// read for hours); and they stop at quit, and a report after is
    /// dropped.
    func testASourceRunsFromLaunchToQuit() throws {
        let clock = VirtualClock(t0)
        let reader = FakeReader()
        let runtime = try makeRuntime(clock: clock, sources: [reader])
        XCTAssertNil(reader.report, "not before launch")
        try runtime.start()
        defer { runtime.stop() }
        runtime.home.sync {}
        XCTAssertEqual(runtime.home.sync { runtime.sourcesRunning }, ["badges": clock.now], "with when it started")
        try XCTUnwrap(reader.report)(XCTUnwrap(Signal.Report("mail", facts: ["new": 2])))
        runtime.home.sync {}
        let mail = try XCTUnwrap(signals(runtime, clock).last)
        XCTAssertEqual(mail.specificType, "mail")
        XCTAssertEqual(mail["by"]?.string, "badges")
        reader.reading = false
        dev(runtime, #"{"dev":"advance","ms":60000}"#)
        XCTAssertEqual(runtime.home.sync { runtime.sourcesRunning }, [:], "not reading: no badge read")
        reader.reading = true
        dev(runtime, #"{"dev":"advance","ms":60000}"#)
        XCTAssertEqual(runtime.home.sync { runtime.sourcesRunning }, ["badges": clock.now], "reading again, from now")
        runtime.stop()
        XCTAssertTrue(reader.stopped)
        XCTAssertEqual(runtime.home.sync { runtime.sourcesRunning }, [:])
        let count = signals(runtime, clock).count
        try XCTUnwrap(reader.report)(XCTUnwrap(Signal.Report("mail", facts: ["new": 1])))
        runtime.home.sync {}
        XCTAssertEqual(signals(runtime, clock).count, count, "none after stop")
    }

    /// Signals reach nothing the world gets.
    func testTheWorldSeesNoSignal() throws {
        let clock = VirtualClock(t0)
        let runtime = try makeRuntime(clock: clock)
        let before = runtime.home.sync { runtime.worldNow(at: clock.now) }
        dev(runtime, #"{"dev":"signal","name":"on_call","phase":"start","weight":"big"}"#)
        dev(runtime, #"{"dev":"signal","name":"mail","facts":{"new":40}}"#)
        dev(runtime, #"{"dev":"signal","name":"app","phase":"start","facts":{"category":"game"}}"#)
        XCTAssertEqual(signals(runtime, clock).count, 3)
        XCTAssertEqual(runtime.home.sync { runtime.worldNow(at: clock.now) }, before)
    }
}
