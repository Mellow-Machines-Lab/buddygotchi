import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

/// What the transcript says of a signal beyond the report (`Derived`):
/// counts today, this hour and in the last 10 minutes, since the last
/// one, how long it lasted, how many in a row, the bands, and the line
/// that says the counts.
final class DerivedTests: XCTestCase {

    /// A made-up report: `name`, `phase`, from source `by`, at `at`.
    func signal(_ name: String, _ phase: Event.Phase? = nil, at: Int64, by: String = "src",
                facts: [String: JSONValue] = [:]) -> Event {
        signalEvent(name, phase, at: at, facts: facts, by: by)
    }

    /// The derived facts of the last of `events`, from the log before it;
    /// the same from a view with it in. `rest`, its end is a rest.
    func derived(_ events: [Event], rest: Bool = false, file: StaticString = #filePath, line: UInt = #line) -> [String: JSONValue] {
        let log = Transcript.log(time: utc)
        let logged = events.map { log.append($0, now: $0.at) }
        let e = logged.last!
        let facts = Derived.facts(e, log.view(before: e), time: utc, rest: rest)?.json ?? [:]
        XCTAssertEqual(Derived.facts(e, log.view(now: e.at), time: utc, rest: rest)?.json, facts, "counted once with it in view", file: file, line: line)
        return facts
    }

    func testCounts() {
        // (what, the earlier events' minutes from the current one, today, hour, recent)
        let cases: [(String, [Int64], Int64, Int64, Int64)] = [
            ("the first", [], 1, 1, 1),
            ("within 10 minutes", [-9, -5], 3, 3, 3),
            ("10 minutes is out of recent", [-10], 2, 2, 1),
            ("59 minutes is in the hour", [-59], 2, 2, 1),
            ("60 minutes is out of the hour", [-60, -61], 3, 1, 1),
            ("hours ago today", [-300, -200], 3, 1, 1),
        ]
        let now = dawn + 8 * 60 * minute
        for (what, ago, today, hour, recent) in cases {
            let f = derived(ago.map { signal("mail", at: now + $0 * minute) } + [signal("mail", at: now)])
            XCTAssertEqual(f["count_today"]?.int, today, what)
            XCTAssertEqual(f["count_hour"]?.int, hour, what)
            XCTAssertEqual(f["count_recent"]?.int, recent, what)
        }
    }

    /// A report with an amount (mail's `new`) counts for it; one without
    /// it counts 1, and in a row counts reports, not amounts.
    func testCountsSumTheAmount() {
        let now = dawn + 8 * 60 * minute
        let f = derived([signal("mail", at: now - 30 * minute, facts: ["new": 4]), signal("mail", at: now - 5 * minute),
                         signal("mail", at: now, facts: ["new": 3])])
        XCTAssertEqual(f["count_today"]?.int, 8)
        XCTAssertEqual(f["count_hour"]?.int, 8)
        XCTAssertEqual(f["count_recent"]?.int, 4)
        XCTAssertEqual(f["in_a_row"]?.int, 3)
        XCTAssertEqual(f["count"]?.string, "several")
        let rain = derived([signal("rain", .start, at: now - 5 * minute), signal("rain", .end, at: now - minute),
                            signal("rain", .start, at: now)])
        XCTAssertEqual(rain["count_today"]?.int, 2, "no amount: each start counts 1")
    }

    /// A Boop day starts at 5:00: before it is yesterday, though in the
    /// hour.
    func testTheBoopDayStartsAt5() {
        let f = derived([signal("mail", at: dawn - 10 * minute), signal("mail", at: dawn + 10 * minute),
                         signal("mail", at: dawn + 30 * minute)])
        XCTAssertEqual(f["count_today"]?.int, 2)
        XCTAssertEqual(f["count_hour"]?.int, 3)
        let night = derived([signal("mail", at: dawn - 120 * minute), signal("mail", at: dawn - 1)])
        XCTAssertEqual(night["count_today"]?.int, 2, "1:00 to 4:59 is still the day before")
    }

    /// Counts count starts or one-offs of the same name, never ends, nor
    /// other names; an end counts none of its own.
    func testWhatCounts() {
        let now = dawn + 3 * 60 * minute
        let start = derived([signal("on_call", .start, at: now - 50 * minute), signal("on_call", .end, at: now - 40 * minute),
                             signal("music", .start, at: now - 30 * minute), signal("on_call", .start, at: now)])
        XCTAssertEqual(start["count_today"]?.int, 2)
        let end = derived([signal("on_call", .start, at: now - 5 * minute), signal("on_call", .end, at: now)])
        XCTAssertEqual(end["count_today"]?.int, 1, "its start")
    }

    func testSinceLast() {
        let now = dawn + 3 * 60 * minute
        // (what, events before now, since_last_ms)
        let cases: [(String, [Event], Int64?)] = [
            ("the first", [], nil),
            ("the last one-off", [signal("mail", at: now - 20 * minute), signal("mail", at: now - 7 * minute)], 7 * minute),
            ("another name doesn't count", [signal("mail", at: now - 20 * minute), signal("calendar_alert", at: now - 2 * minute)],
             20 * minute),
            ("yesterday's, still in view", [signal("mail", at: now - 20 * 60 * minute)], 20 * 60 * minute),
        ]
        for (what, before, since) in cases {
            XCTAssertEqual(derived(before + [signal("mail", at: now)])["since_last_ms"]?.int, since, what)
        }
        let start = derived([signal("on_call", .start, at: now - 30 * minute), signal("on_call", .end, at: now - 5 * minute),
                             signal("on_call", .start, at: now)])
        XCTAssertEqual(start["since_last_ms"]?.int, 30 * minute, "a start's last start, not its end")
        let end = derived([signal("on_call", .start, at: now - 90 * minute), signal("on_call", .end, at: now - 60 * minute),
                           signal("on_call", .start, at: now - 10 * minute), signal("on_call", .end, at: now)])
        XCTAssertEqual(end["since_last_ms"]?.int, 60 * minute, "an end's last end, not its start")
    }

    func testLasted() {
        let now = dawn + 3 * 60 * minute
        // (what, events before the end, the end's since, lasted_ms, band)
        let cases: [(String, [Event], Int64?, Int64?, String?)] = [
            ("by its since", [], now - 40 * minute, 40 * minute, "long"),
            ("since wins over a start", [signal("on_call", .start, at: now - 5 * minute)], now - 40 * minute, 40 * minute, "long"),
            ("paired with its start", [signal("on_call", .start, at: now - 70 * minute)], nil, 70 * minute, "very long"),
            ("the last start", [signal("on_call", .start, at: now - 90 * minute), signal("on_call", .end, at: now - 80 * minute),
                                signal("on_call", .start, at: now - 10 * minute)], nil, 10 * minute, "short"),
            ("no start open", [signal("on_call", .start, at: now - 90 * minute), signal("on_call", .end, at: now - 80 * minute)],
             nil, nil, nil),
            ("no start at all", [signal("music", .start, at: now - 9 * minute)], nil, nil, nil),
        ]
        for (what, before, since, ms, band) in cases {
            let end = signal("on_call", .end, at: now, facts: since.map { ["since": .int($0)] } ?? [:])
            let f = derived(before + [end])
            XCTAssertEqual(f["lasted_ms"]?.int, ms, what)
            XCTAssertEqual(f["lasted"]?.string, band, what)
        }
        XCTAssertNil(derived([signal("on_call", .start, at: now)])["lasted_ms"], "a start has none")
        // An end Boop didn't see (`unseen`: a launch, stale) has no
        // length: the last run may have quit long before.
        for why in ["launch", "stale", "asleep"] {
            let closed = signal("on_call", .end, at: now, facts: ["since": .int(now - 18 * 60 * minute), "unseen": .string(why)])
            let f = derived([signal("on_call", .start, at: now - 18 * 60 * minute), closed])
            XCTAssertNil(f["lasted_ms"], why)
            XCTAssertNil(f["lasted"], why)
        }
    }

    /// In a row: the same, back to another report of the same source;
    /// ends and other sources don't break it.
    func testInARow() {
        let now = dawn + 3 * 60 * minute
        func app(_ category: String, _ ago: Int64, _ phase: Event.Phase = .start) -> Event {
            signal("app", phase, at: now - ago * minute, by: "front_app", facts: ["category": .string(category)])
        }
        // (what, events before, in_a_row)
        let cases: [(String, [Event], Int64)] = [
            ("the first", [], 1),
            ("broken by code", [app("social", 30), app("code", 20)], 1),
            ("ends and other sources between", [app("code", 40), app("social", 30), app("social", 25, .end),
                                                 signal("mail", at: now - 20 * minute, by: "badges"),
                                                 app("social", 10), app("social", 5, .end)], 3),
            ("yesterday's don't", [app("social", 4 * 60), app("social", 10)], 2),
        ]
        for (what, before, row) in cases {
            XCTAssertEqual(derived(before + [app("social", 0)])["in_a_row"]?.int, row, what)
        }
    }

    /// A report with a category counts only that category.
    func testTheCategoryNarrows() {
        let now = dawn + 3 * 60 * minute
        func app(_ category: String, _ ago: Int64) -> Event {
            signal("app", .start, at: now - ago * minute, by: "front_app", facts: ["category": .string(category)])
        }
        let f = derived([app("social", 50), app("code", 40), app("social", 30), app("video", 20), app("social", 0)])
        XCTAssertEqual(f["count_hour"]?.int, 3)
        XCTAssertEqual(f["since_last_ms"]?.int, 30 * minute)
        XCTAssertEqual(derived([app("social", 50), signal("app", .start, at: now)])["count_hour"]?.int, 2,
                       "with none, every one of the name")
        // An end the runtime closed: its category's starts, and no length.
        let closed = signal("app", .end, at: now, by: "front_app",
                            facts: ["category": "social", "since": .int(now - 30 * minute), "unseen": "launch"])
        let ended = derived([app("social", 50), app("code", 40), app("social", 30), closed])
        XCTAssertEqual(ended["count_hour"]?.int, 2)
        XCTAssertEqual(ended["since_last_ms"], nil, "no earlier end of it")
        XCTAssertNil(ended["lasted_ms"])
        // Only a fact of one of a few narrows: mail's number doesn't.
        let mail = derived([signal("mail", at: now - 5 * minute, facts: ["new": 2]), signal("mail", at: now, facts: ["new": 1])])
        XCTAssertEqual(mail["count_today"]?.int, 3)
    }

    func testTheBands() {
        let counts: [(Int, String)] = [(0, "none"), (1, "one"), (2, "a few"), (3, "a few"), (4, "several"), (9, "several"),
                                       (10, "many"), (40, "many")]
        for (n, band) in counts { XCTAssertEqual(Band.count(n), band, "\(n)") }
        let lengths: [(Int64, String)] = [(0, "short"), (15 * minute - 1, "short"), (15 * minute, "long"),
                                          (60 * minute - 1, "long"), (60 * minute, "very long"), (600 * minute, "very long")]
        for (ms, band) in lengths { XCTAssertEqual(Band.lasted(ms: ms), band, "\(ms)") }
        let f = derived([signal("mail", at: dawn + minute), signal("mail", at: dawn + 2 * minute)])
        XCTAssertEqual(f["count"]?.string, "a few")
    }

    // MARK: The line

    /// The view's line says the counts where they matter, and carries the
    /// derived facts; never an app's name.
    func testTheLineSaysTheCounts() throws {
        let rig = CoreRig()
        func seen(_ e: Event) throws -> ViewEvent { try XCTUnwrap(rig.pipeline.signal(XCTUnwrap(Signal.Report(e)), at: e.at).views.first) }
        let t = rig.now
        func app(_ category: String, _ phase: Event.Phase, _ at: Int64) -> Event {
            signal("app", phase, at: t + at * minute, by: "front_app", facts: ["category": .string(category)])
        }
        try XCTAssertEqual(seen(signal("mail", at: t)).line, "Mail arrived.")
        try XCTAssertEqual(seen(signal("mail", at: t + 20 * minute)).line, "Mail arrived: 2 today.")
        _ = try seen(signal("mail", at: t + 25 * minute))
        let mail = try seen(signal("mail", at: t + 28 * minute, facts: ["new": 2]))
        XCTAssertEqual(mail.line, "Mail arrived: 5 today, 4 in the last 10 minutes.", "two new messages count as two")
        XCTAssertEqual(mail.facts["count_today"], 5)
        XCTAssertEqual(mail.facts["count"], "several")
        XCTAssertEqual(mail.facts["new"], 2)
        XCTAssertEqual(mail.facts["sort"], "arrived")
        try XCTAssertEqual(seen(app("social", .start, 30)).line, "You switched to something social.")
        _ = try seen(app("social", .end, 32))
        _ = try seen(app("social", .start, 40))
        _ = try seen(app("social", .end, 41))
        let again = try seen(app("social", .start, 50))
        XCTAssertEqual(again.line, "You switched to something social again: 3 times this hour.")
        XCTAssertEqual(again.facts["in_a_row"], 3)
        try XCTAssertEqual(seen(app("social", .start, 200)).line, "You switched to something social again: 4 times today.")
        _ = try seen(signal("on_call", .start, at: t + 300 * minute))
        let ended = try seen(signal("on_call", .end, at: t + 340 * minute))
        XCTAssertEqual(ended.line, "You're off the call after 40 minutes.")
        XCTAssertEqual(ended.facts["lasted"], "long")
        let guessed = try seen(signal("rain", .end, at: t + 350 * minute,
                                      facts: ["since": .int(t + 110 * minute), "unseen": "stale"]))
        XCTAssertEqual(guessed.line, "The rain stopped, as far as Boop knows.", "a closed end's length isn't known")
        XCTAssertNil(guessed.facts["lasted_ms"])
        XCTAssertNil(guessed.facts["lasted"])
        XCTAssertNil(guessed.facts["since"])
        _ = try seen(signal("speaking", .start, at: t + 360 * minute))
        try XCTAssertEqual(seen(signal("speaking", .end, at: t + 360 * minute + 30_000)).line, "You stopped speaking.",
                       "under a minute says no length")
    }

    /// What else was going on, by labels only: a start's others about the
    /// same whom open, an end's since another about the same whom ended,
    /// and while it was open, the conditions about other people and the
    /// distractions started.
    func testWhatElseWasGoingOn() throws {
        let t = dawn + 8 * 60 * minute
        func e(_ name: String, _ phase: Event.Phase?, at: Int64, about: Signal.About = .you, sort: Signal.Sort = .started,
               facts: [String: JSONValue] = [:]) -> Event {
            signalEvent(name, phase, at: at, sort: sort, about: about, facts: facts)
        }
        let work = derived([e("stretch", .start, at: t, about: .work), e("focus", .start, at: t + minute, about: .work)])
        XCTAssertEqual(work[Derived.alikeOpen]?.int, 1)
        XCTAssertNil(derived([e("stretch", .start, at: t, about: .work), e("music", .start, at: t + minute)])[Derived.alikeOpen],
                     "about someone else: none, and none shown")
        let ends = derived([e("stretch", .start, at: t, about: .work), e("focus", .start, at: t, about: .work),
                            e("stretch", .end, at: t + 90 * minute, about: .work, sort: .ended),
                            e("focus", .end, at: t + 90 * minute + 10_000, about: .work, sort: .ended)])
        XCTAssertEqual(ends[Derived.sinceAlikeEnd]?.int, 10_000)
        // A break with a call open as it began, and a feed in it.
        let since: JSONValue = .int(t + 10 * minute)
        let rest = derived([e("on_call", .start, at: t, about: .others), e("break", .start, at: t + 10 * minute),
                            e("on_call", .end, at: t + 20 * minute, about: .others, sort: .ended),
                            e("app", .start, at: t + 30 * minute, sort: .distraction, facts: ["category": "social"]),
                            e("break", .end, at: t + 40 * minute, sort: .ended, facts: ["since": since])], rest: true)
        XCTAssertEqual(rest[Derived.othersDuring]?.int, 1)
        XCTAssertEqual(rest[Derived.distractionsDuring]?.int, 1)
        let calm = derived([e("on_call", .start, at: t, about: .others), e("on_call", .end, at: t + 5 * minute, about: .others, sort: .ended),
                            e("break", .start, at: t + 10 * minute), e("break", .end, at: t + 40 * minute, sort: .ended, facts: ["since": since])], rest: true)
        XCTAssertNil(calm[Derived.othersDuring], "the call was over before the break")
        XCTAssertNil(calm[Derived.distractionsDuring])
        let worked = derived([e("stretch", .start, at: t + 10 * minute, about: .work), e("on_call", .start, at: t + 20 * minute, about: .others),
                            e("stretch", .end, at: t + 40 * minute, about: .work, sort: .ended, facts: ["since": since])])
        XCTAssertNil(worked[Derived.othersDuring], "only for a rest")
        let told = derived([e("on_call", .start, at: t, about: .others), e("break", .start, at: t + 10 * minute),
                            e("break", .end, at: t + 40 * minute, sort: .ended, facts: ["since": since])])
        XCTAssertNil(told[Derived.othersDuring], "only where the caller says it's a rest")
    }
}
