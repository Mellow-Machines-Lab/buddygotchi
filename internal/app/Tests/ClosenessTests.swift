import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

/// Closeness: one hidden number that builds with your time with Boop and
/// fades slowly, its stages, and what reads it.
final class ClosenessTests: XCTestCase {
    static let minute: Int64 = 60_000, hour: Int64 = 3_600_000, dayMs: Int64 = 86_400_000
    let day = "2026-12-01"

    func near(_ a: Double, _ b: Double, _ within: Double, _ what: String = "") {
        XCTAssertTrue(abs(a - b) <= within, "\(a) is not near \(b) \(what)")
    }

    /// A closeness of `value` as the store keeps it, for a test to start from:
    /// at 0 work earns exactly its plain XP.
    static func kept(_ value: Double) -> String {
        String(data: (try? JSONEncoder().encode(Closeness(value: value))) ?? Data(), encoding: .utf8) ?? ""
    }

    /// `c` after `hours` at the Mac, with something heard every half hour.
    func here(_ c: Closeness, from: Int64 = 0, hours: Int) -> Closeness {
        (1...hours * 2).reduce(c) { c, i in c.faded(to: from + Int64(i) * 30 * Self.minute) }
    }

    func you(_ specific: String, _ type: Event.Kind = .gesture, at: Int64 = 1_000) -> Event {
        Event(at: at, source: .device, type: type, specificType: specific)
    }

    /// A new Boop is content, and work earns half as much again.
    func testItStartsContent() {
        let c = Closeness()
        XCTAssertEqual(c.value, 50)
        XCTAssertEqual(c.stage, .content)
        XCTAssertFalse(c.isLow)
        XCTAssertEqual(c.multiplier, 1.5)
        XCTAssertEqual(Closeness(value: 0).multiplier, 1)
        XCTAssertEqual(Closeness(value: 100).multiplier, 2)
        XCTAssertEqual(Closeness(value: 140).value, 100)
    }

    /// What adds: a gentle touch and your words 2, an answered ask and
    /// picking Boop up 4, a finished turn a quarter. Rough handling, a call
    /// and coming back add nothing.
    func testWhatAdds() {
        func gain(_ e: Event, _ facts: [String: JSONValue]? = nil) -> Closeness.Gain? { Closeness.gain(of: e, facts: facts) }
        XCTAssertEqual(gain(you("stroke")), .touch)
        XCTAssertEqual(gain(you("pickup")), .pickedUp)
        XCTAssertEqual(gain(you("mic", .said)), .words)
        XCTAssertNil(gain(you("shake")), "rough handling")
        XCTAssertNil(gain(Event(at: 1, source: .mac, type: .presence, phase: .end, specificType: "unlocked")))
        let turn = Event(at: 1, source: .claude, type: .turn, phase: .end, specificType: "x", data: ["outcome": "done"])
        XCTAssertEqual(gain(turn, ["outcome": "done", "message": ["kind": "done"]]), .work)
        XCTAssertNil(gain(turn, ["outcome": "failed"]))
        XCTAssertEqual([Closeness.Gain.touch, .words, .answered, .pickedUp, .work].map(\.raw), [2, 2, 4, 4, 0.25])
    }

    /// A gain is scaled by the room left: the same stroke adds less the
    /// closer Boop already feels, so it settles where your habit puts it.
    func testAGainIsScaledByTheRoomLeft() {
        near(Closeness(value: 50).adding(.touch, at: 0, day: day).value, 51, 0.001)
        near(Closeness(value: 0).adding(.touch, at: 0, day: day).value, 2, 0.001)
        near(Closeness(value: 90).adding(.answered, at: 0, day: day).value, 90.4, 0.001)
        XCTAssertEqual(Closeness(value: 100).adding(.answered, at: 0, day: day).value, 100)
    }

    /// Ten strokes in a row are one visit: your time with Boop inside ten
    /// minutes adds 4 at most, and a new visit counts again.
    func testAVisitAddsOnlySoMuch() {
        var c = Closeness(value: 0)
        for i in 0..<10 { c = c.adding(.touch, at: Int64(i) * 1_000, day: day) }
        near(c.value, 2 + 2 * 0.98, 0.001, "two strokes' worth")
        let after = c.adding(.pickedUp, at: 5 * Self.minute, day: day)
        XCTAssertEqual(after.value, c.value, "still the same visit")
        let next = c.adding(.touch, at: 11 * Self.minute, day: day)
        XCTAssertGreaterThan(next.value, c.value, "a new visit")
    }

    /// Work keeps Boop company a little: 1 a Boop day at most, so it can't
    /// hold closeness alone.
    func testWorkAddsALittleADay() {
        var c = Closeness(value: 0)
        for i in 0..<20 { c = c.adding(.work, at: Int64(i) * Self.hour, day: day) }
        near(c.value, 1, 0.02)
        XCTAssertGreaterThan(c.adding(.work, at: 0, day: "2026-12-02").value, c.value, "the next day")
        XCTAssertGreaterThan(c.adding(.touch, at: 30 * Self.hour, day: day).value, c.value, "a touch still counts")
    }

    /// It fades by half a percent of itself for each hour you're at the Mac and 1% for
    /// each day away: a night or a holiday barely moves it.
    func testItFadesSlowly() {
        let c = Closeness(value: 50, at: 0)
        near(c.faded(to: 30 * Self.minute).value, 50 * pow(0.995, 0.5), 0.001, "half an hour at the Mac")
        near(c.faded(to: 14 * Self.hour).value, 50 * pow(0.99, 14.0 / 24), 0.001, "a night: nothing heard, so away")
        XCTAssertGreaterThan(c.faded(to: 14 * Self.dayMs).value, 37, "two weeks' holiday leaves Boop content")
        XCTAssertEqual(c.faded(to: 14 * Self.dayMs).stage, .content)
        var away = c
        away.awaySince = 0
        near(away.faded(to: 10 * Self.minute).value, 50 * pow(0.99, 10.0 / 1_440), 0.001, "locked: away at once")
        XCTAssertEqual(Closeness(value: 50).faded(to: 99).at, 99, "the first reading only starts the clock")
        XCTAssertEqual(Closeness(value: 50).faded(to: 99).value, 50)
    }

    /// Reading an event fades to it, folds your going and coming, and adds
    /// what it's worth.
    func testReadingAnEvent() {
        var c = Closeness(value: 50, at: 0)
        c = c.reading(Event(at: Self.minute, source: .mac, type: .presence, phase: .start, specificType: "locked"), facts: nil, day: day)
        XCTAssertEqual(c.awaySince, Self.minute)
        c = c.reading(Event(at: 2 * Self.hour, source: .mac, type: .presence, phase: .end, specificType: "unlocked"), facts: nil, day: day)
        XCTAssertNil(c.awaySince)
        XCTAssertGreaterThan(c.value, 49.9, "two hours away cost almost nothing")
        let before = c.value
        c = c.reading(you("stroke", at: 2 * Self.hour + 1_000), facts: nil, day: day)
        XCTAssertGreaterThan(c.value, before + 0.9)
    }

    /// The stages, and their margin: a stage changes only 3 past its line,
    /// so Boop doesn't flip back and forth at a border.
    func testStagesHaveAMargin() {
        XCTAssertEqual([0, 14, 15, 24, 25, 39, 40, 59, 60, 79, 80, 100].map { Closeness(value: $0).stage },
                       [.veryLonely, .veryLonely, .lonely, .lonely, .missesYou, .missesYou, .content, .content, .close, .close, .adores, .adores])
        XCTAssertEqual(Closeness.Stage.allCases.map(\.lonelyLevel), [3, 2, 1, nil, nil, nil])
        XCTAssertEqual(Closeness.Stage.allCases.map(\.isLow), [true, true, true, false, false, false])
        // Falling from content: still content at 38, missing you under 37.
        var c = here(Closeness(value: 41, at: 0), hours: 8)
        XCTAssertLessThan(c.value, 40)
        XCTAssertEqual(c.stage, .content, "inside the margin")
        c = here(c, from: 8 * Self.hour, hours: 16)
        XCTAssertLessThan(c.value, 37)
        XCTAssertEqual(c.stage, .missesYou)
        // Rising again: content only from 43.
        var up = Closeness(value: 38)
        XCTAssertEqual(up.stage, .missesYou)
        var t: Int64 = 0
        while up.value < 41 { t += 11 * Self.minute; up = up.adding(.answered, at: t, day: day) }
        XCTAssertEqual(up.stage, .missesYou, "inside the margin")
        while up.value < 43 { t += 11 * Self.minute; up = up.adding(.answered, at: t, day: day) }
        XCTAssertEqual(up.stage, .content)
    }

    /// A working day at the Mac, eight hours with a night away after it,
    /// with `visits` visits to Boop: where the habit settles after a
    /// season of them.
    func settles(visits: Int, from start: Double = 50, days: Int = 120) -> Closeness {
        var c = Closeness(value: start, at: 0)
        for d in 0..<days {
            let morning = Int64(d) * Self.dayMs, name = "day-\(d)"
            c = c.faded(to: morning)
            c.awaySince = nil
            for h in 0..<8 {
                // Each hour as events a few minutes apart, as a working day reads.
                for m in stride(from: 0, to: 60, by: 4) { c = c.faded(to: morning + Int64(h) * Self.hour + Int64(m) * Self.minute) }
                c = c.adding(.work, at: morning + Int64(h) * Self.hour, day: name)
                if h < visits {
                    c = c.adding(.touch, at: morning + Int64(h) * Self.hour, day: name)
                    c = c.adding(.touch, at: morning + Int64(h) * Self.hour + 1_000, day: name)
                }
            }
            c = c.faded(to: morning + 8 * Self.hour)
            c.awaySince = morning + 8 * Self.hour
        }
        return c
    }

    /// Where a habit settles. No time for Boop at all ends lonely; a visit
    /// a day keeps it content; two feel close; many, and it adores you.
    func testWhereAHabitSettles() {
        XCTAssertTrue(settles(visits: 0).stage <= .lonely, "\(settles(visits: 0).value)")
        XCTAssertEqual(settles(visits: 1).stage, .content, "\(settles(visits: 1).value)")
        XCTAssertEqual(settles(visits: 2).stage, .close, "\(settles(visits: 2).value)")
        XCTAssertEqual(settles(visits: 6).stage, .adores, "\(settles(visits: 6).value)")
        XCTAssertEqual(settles(visits: 2, from: 5, days: 240).stage, .close, "the same place from the bottom")
        XCTAssertEqual(settles(visits: 0, days: 3).stage, .content, "a few busy days change nothing")
    }

    /// The Mac says the stage in words, never the number, and what work
    /// earns; CONTEXT's row tells the brain the same.
    func testInWords() {
        XCTAssertEqual([5, 20, 30, 50, 70, 90].map { Closeness(value: $0).sentence(name: "Mochi") },
                       ["Mochi is lonely.", "Mochi is lonely.", "Mochi misses you a little.", "You and Mochi get along.",
                        "Mochi feels close to you.", "Mochi adores you."])
        XCTAssertEqual(Closeness(value: 70).earnsLine, "Your work earns 1.7 times the XP today.")
        XCTAssertEqual(Closeness(value: 0).earnsLine, "Your work earns its usual XP today.")
        XCTAssertEqual(Closeness(value: 100).earnsLine, "Your work earns double XP today.")
        XCTAssertEqual([1, 1.04, 1.5, 1.96, 2].map(Closeness.times), ["×1", "×1", "×1.5", "×2", "×2"])
        XCTAssertEqual(Closeness(value: 30).context(name: "Mochi"), "Closeness: misses you a little.")
        XCTAssertTrue(Closeness(value: 5).context(name: "Mochi").hasPrefix("Closeness: very lonely"))
    }

    /// The store reads each event once, keeps the model across opens, and
    /// says the lonely notice is due once a Boop day at its loneliest.
    func testTheStoreKeepsIt() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("boop-close-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ClosenessStore(try KeyValueStore(directory: dir))
        var stroke = you("stroke")
        stroke.seq = 1
        store.read(stroke, facts: nil, day: day)
        near(store.closeness.value, 51, 0.001)
        store.read(stroke, facts: nil, day: day)
        near(store.closeness.value, 51, 0.001, "an event counts once")
        let again = ClosenessStore(try KeyValueStore(directory: dir))
        XCTAssertEqual(again.closeness, store.closeness)
        XCTAssertEqual(again.lastSeq, 1)
        XCTAssertFalse(again.noticeDue(day: day, at: 2_000))
        again.follow(transcriptAt: 0)
        XCTAssertEqual(again.lastSeq, 0, "a new transcript is read from its start")

        let low = dir.appendingPathComponent("low")
        let kv = try KeyValueStore(directory: low)
        try kv.set([ClosenessStore.stateKey: Self.kept(8)])
        let lonely = ClosenessStore(kv)
        XCTAssertTrue(lonely.noticeDue(day: day, at: 1_000))
        lonely.noticedOn(day)
        XCTAssertFalse(lonely.noticeDue(day: day, at: 2_000), "once a day")
        XCTAssertTrue(ClosenessStore(kv).noticeDue(day: "2026-12-02", at: 3_000))
    }
}
