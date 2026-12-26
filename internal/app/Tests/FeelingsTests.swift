import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

/// The feelings brain (`Feelings`, `FeelingsNet`): the mood files' plain
/// cases come out of Boop's own net, and what the words promise holds. The
/// numbers are learned again when the words change, so a test here says
/// which way a thing moves Boop, never by how much.
final class FeelingsTests: XCTestCase {
    typealias F = Feelings.Feeling
    typealias H = Feelings.Happening
    static let minute: Int64 = 60_000
    /// Boop's own net, as it ships.
    let net = CharacterPack.active.feelings

    /// What Boop feels after `things`, each ten seconds after the last,
    /// read `after` minutes on.
    func feel(_ things: [H], after: Int64 = 0, standing: Feelings.Standing = Feelings.Standing()) -> Feelings.State {
        let tokens = things.enumerated().map { Feelings.Token($1, at: Int64($0 + 1) * 10_000) }
        return net.feel(tokens, now: Int64(things.count) * 10_000 + after * Self.minute, standing: standing)
    }

    // MARK: The mood files' plain cases

    /// Each thing that happens moves the feeling its mood file names.
    func testEachThingMovesItsFeeling() {
        XCTAssertEqual(feel([.shortDone]).mood, "calm", "a plain moment keeps a plain face")
        XCTAssertTrue(["happy", "proud"].contains(feel([.longDone]).mood))
        XCTAssertEqual(feel([.checkFixed]).mood, "proud")
        XCTAssertEqual(feel([.turnFailed]).mood, "cross", "grumpy sooner than sad at a failure")
        XCTAssertEqual(feel([.veryLongFailed]).mood, "sad", "unless it was very long")
        XCTAssertEqual(feel([.gaveUp]).mood, "sad")
        XCTAssertEqual(feel([.rudeWords]).mood, "sad", "it drops the act where it matters")
        XCTAssertEqual(feel([.sadNews]).mood, "sad")
        XCTAssertEqual(feel([.hush]).mood, "calm", "it goes quiet and stays calm")
        XCTAssertEqual(feel([.kindWords]).mood, "happy")
        XCTAssertGreaterThan(feel([.thanks])[.happy], 0)
        XCTAssertEqual(feel([.praise]).mood, "proud")
        XCTAssertEqual(feel([.back]).mood, "happy")
        XCTAssertEqual(feel([.frustrated]).mood, "focused", "on your side: never cross with you")
        XCTAssertEqual(feel([.longWorking]).mood, "focused")
        XCTAssertEqual(feel([.threePokes]).mood, "cross")
        XCTAssertEqual(feel([.poke]).mood, "calm")
        XCTAssertEqual(feel([.stroke]).mood, "calm")
    }

    /// A good mood is a cushion: one failed check and it stays bright; a
    /// second failure pushes cross past it.
    func testAGoodMoodIsACushion() {
        for small: H in [.checkFailed, .twoPokes] {
            XCTAssertTrue(["happy", "proud"].contains(feel([.veryLongDone, small]).mood), "\(small)")
        }
        XCTAssertEqual(feel([.veryLongDone, .checkFailed, .checkFailedAgain, .turnFailed]).mood, "cross")
    }

    /// Making up brings an upset down, a bit at a time.
    func testMakingUpTakesTime() {
        let upset: [H] = [.threePokes, .threePokes, .turnFailed]
        XCTAssertGreaterThan(feel(upset)[.cross], 0.8, "very cross")
        XCTAssertEqual(feel(upset + [.stroke]).mood, "cross", "one stroke isn't enough")
        for making: H in [.stroke, .sorry, .kindWords] {
            XCTAssertLessThan(feel(upset + [making])[.cross], feel(upset)[.cross], "\(making)")
        }
        XCTAssertLessThan(feel(upset + [.sorry, .sorry])[.cross], feel(upset + [.sorry])[.cross])
        XCTAssertEqual(feel([.turnFailed, .sorry]).mood, "calm", "a small upset ends at once")
    }

    /// Proud is short: it settles by itself.
    func testProudSettles() {
        XCTAssertEqual(feel([.longDone, .checkFixed]).mood, "proud")
        XCTAssertLessThan(feel([.longDone, .checkFixed], after: 30)[.proud], feel([.longDone, .checkFixed])[.proud] * 0.6)
    }

    /// Quiet never lowers a mood: every feeling fades toward none.
    func testQuietFadesTowardCalm() {
        for thing in H.allCases {
            let later = feel([thing], after: 8 * 60)
            XCTAssertEqual(later.mood, "calm", "\(thing)")
            for f in F.allCases { XCTAssertTrue(later[f] < 0.05, "\(thing) \(f)") }
        }
        let s = feel([.veryLongDone]), later = feel([.veryLongDone], after: 20)
        for f in F.allCases { XCTAssertTrue(later[f] <= s[f], "\(f) never grows by itself") }
    }

    /// Lonely is closeness's alone: no event begins it, a touch cheers
    /// Boop for the moment, and lonely stays underneath.
    func testLonelyIsClosenessAlone() {
        for thing in H.allCases { XCTAssertEqual(feel([thing])[.lonely], 0, "\(thing)") }
        var low = Feelings.Standing()
        low.closeness = 10
        XCTAssertGreaterThan(feel([], standing: low)[.lonely], 0)
        let stroked = feel([.stroke, .kindWords], standing: low)
        XCTAssertGreaterThan(stroked[.lonely], 0, "it stays underneath")
        XCTAssertGreaterThan(stroked[.happy], stroked[.lonely])
        var close = Feelings.Standing()
        close.closeness = 60
        XCTAssertEqual(feel([], standing: close)[.lonely], 0)
    }

    /// A day with no touch and no word, counted across days and away, is
    /// lonely once you're there, however recently you came back; a touch
    /// today ends it. Only that day counts: back from a short break after
    /// a stroke this morning, it isn't lonely.
    func testADayUntouchedIsLonely() {
        let hour: Int64 = 3_600_000
        let rig = CoreRig()
        let memory = Memory(store: try! KeyValueStore(directory: nil), time: rig.time)
        func standing(touched: Int64, here: Int64, away: Bool = false) -> Feelings.Standing {
            var t = MemoryReader.Tallies()
            t.touchedAt = rig.now - touched
            t.hereSince = away ? nil : rig.now - here
            t.awaySince = away ? rig.now - here : nil
            memory.runner.begin(at: 0, day: rig.time.boopDay(rig.now), state: t)
            memory.runner.update { $0 = t }
            return Runtime.standing(core: rig.core, remembers: memory, time: rig.time, at: rig.now)
        }
        let back = standing(touched: 30 * hour, here: 5 * 60_000)
        XCTAssertEqual(back.sinceTouchedMs, 30 * hour)
        XCTAssertGreaterThanOrEqual(feel([], standing: back)[.lonely], 2 * Feelings.shows, "back five minutes, untouched since yesterday")
        XCTAssertNil(standing(touched: 30 * hour, here: hour, away: true).sinceTouchedMs, "away, nobody to be lonely at")
        XCTAssertEqual(feel([], standing: standing(touched: 3 * hour, here: 5 * 60_000))[.lonely], 0, "stroked this morning")
    }

    /// You and the day: hours untouched it wants company, and the night tires it.
    func testYouAndTheDay() {
        var s = Feelings.Standing()
        s.untouchedMs = 2 * 3_600_000
        let two = feel([], standing: s)[.company]
        XCTAssertGreaterThan(two, 0)
        s.untouchedMs = 3 * 3_600_000
        let three = feel([], standing: s)[.company]
        XCTAssertGreaterThan(three, two)
        s.untouchedMs = 9 * 3_600_000
        XCTAssertEqual(feel([], standing: s)[.company], three, "no more than three hours' worth")
        s = Feelings.Standing()
        s.minuteOfDay = 14 * 60
        XCTAssertEqual(feel([], standing: s)[.tired], 0)
        s.minuteOfDay = 21 * 60
        let evening = feel([], standing: s)[.tired]
        XCTAssertGreaterThan(evening, 0)
        s.minuteOfDay = 23 * 60
        XCTAssertGreaterThan(feel([], standing: s)[.tired], evening)
    }

    /// The feelings lean on the mood on the screen: that feeling is at
    /// least as strong as its face says.
    func testTheFeelingsLeanOnTheMood() {
        let none = Feelings.State()
        XCTAssertEqual(net.anchored(none, mood: "calm", level: 1), none)
        XCTAssertEqual(net.anchored(none, mood: "cross", level: 1)[.cross], 0.6)
        XCTAssertEqual(net.anchored(none, mood: "cross", level: 3).level(.cross), 3)
        XCTAssertEqual(net.anchored(Feelings.State([.sad: 0.9]), mood: "sad", level: 1)[.sad], 0.9, "never weaker than it is")
    }

    // MARK: The asks

    /// The ask among what's offered for `pose` in `mood` after `things`,
    /// with none: at a toss-up, each it may be.
    func ask(_ pose: Skit.Invite.Pose, _ mood: String, _ things: [H], _ slot: RulesDecision.Slot, level: Int = 1,
             standing: Feelings.Standing = Feelings.Standing()) -> String {
        let skit = Skit(id: "s", slots: [], invite: Skit.Invite(pose: pose, touch: .stroke, payoff: .purr))
        let offered = Actions.offered(at: skit, mood: mood).map(\.id) + [Actions.none]
        let s = net.anchored(feel(things, standing: standing), mood: mood, level: level)
        let x = Feelings.moment(RulesDecision.Read(slot: slot), standing: standing, mood: mood, level: level)
        if ProcessInfo.processInfo.environment["FEELINGS_DUMP"] != nil {
            let all = net.askScores(s, at: x).filter { offered.contains($0.key) }.sorted { $0.value > $1.value }
            FileHandle.standardError.write(Data("\(pose) \(mood) \(things): \(all.map { "\($0.key) \(String(format: "%.2f", $0.value))" })\n".utf8))
        }
        let picks = Set((0..<20).map { net.ask(s, at: x, among: offered, roll: UInt64($0) * 50_000)!.choice })
        return picks.sorted().joined(separator: " or ")
    }

    /// How hard the pick is asked (`Feelings.askStep`).
    func step(_ pose: Skit.Invite.Pose, _ mood: String, _ things: [H], _ slot: RulesDecision.Slot, asked: Int = 0, lately: Bool = false, palmUp: Bool = false,
              standing: Feelings.Standing = Feelings.Standing()) -> Feelings.Step {
        let skit = Skit(id: "s", slots: [], invite: Skit.Invite(pose: pose, touch: .stroke, payoff: .purr))
        let offered = Actions.offered(at: skit, mood: mood).map(\.id) + [Actions.none]
        let s = net.anchored(feel(things, standing: standing), mood: mood, level: 1)
        var stands = standing
        var ledger = InviteLedger()
        ledger.askedToday = asked
        stands.ledger = ledger
        var x = Feelings.moment(RulesDecision.Read(slot: slot), standing: stands, mood: mood)
        if x[.back] != nil { x[.away] = 1 }
        if lately { x[.askedLately] = 1 }
        if palmUp { x[.offeredLately] = 1 }
        return net.askStep(s, at: x, ask: net.ask(s, at: x, among: offered, roll: 0)!.choice)
    }

    /// Most moments only show; a good one offers; a strong one asks, at
    /// most a few times a day and never two close together.
    func testItAsksInSteps() {
        XCTAssertEqual(step(.palm, "calm", [.shortDone], .doneShort), .show, "a small win: it just beams")
        XCTAssertNotEqual(step(.palm, "happy", [.longDone], .doneLong), .ask, "a good win: a palm at most offered")
        XCTAssertEqual(step(.palm, "proud", [.checkFailed, .checkFixed, .veryLongDone], .doneVeryLong), .ask, "a big one")
        XCTAssertEqual(step(.palm, "proud", [.checkFailed, .checkFixed, .veryLongDone], .doneVeryLong, lately: true), .offer, "it asked this hour")
        XCTAssertEqual(step(.palm, "proud", [.checkFailed, .checkFixed, .veryLongDone], .doneVeryLong, asked: Feelings.asksADay), .offer, "the day's asks are had")
        XCTAssertEqual(step(.palm, "proud", [.checkFailed, .checkFixed, .veryLongDone], .doneVeryLong, palmUp: true), .show,
                       "its palm was up in the last 20 minutes: it leaves you be")
        var busy = Feelings.Standing()
        busy.busy = true
        XCTAssertEqual(step(.palm, "proud", [.veryLongDone], .doneVeryLong, standing: busy), .show, "busy: nothing")
        var alone = Feelings.Standing()
        alone.closeness = 5
        XCTAssertEqual(step(.lean, "lonely", [.back], .backMissingYou, standing: alone), .ask, "you're back, and it missed you")
    }

    /// The plain picks: a win asks for a high five, one that missed you
    /// may ask to be picked up, and a short turn asks nothing.
    func testAPlainMomentsPick() {
        XCTAssertTrue(ask(.palm, "happy", [.longDone], .doneLong).contains("high five"), "but not every time")
        XCTAssertEqual(ask(.palm, "proud", [.veryLongDone], .doneVeryLong), "high five")
        XCTAssertEqual(ask(.palm, "calm", [.shortDone], .doneShort), "none")
        XCTAssertTrue(ask(.lean, "lonely", [.back], .back).contains("pick me up"), "it missed you")
    }

    /// An upset asks nothing playful, by its weight alone:
    /// sad, or cross past its first level, at every moment an ask may come,
    /// over many days' worth of feelings and ledgers and every roll of a
    /// toss-up, no high five, nose or pick me up is picked, though all are
    /// on the table. Cross at its first level still may, as a win makes up
    /// with it, and so may lonely.
    func testAnUpsetNeverPlays() {
        let playful: Set = [Actions.highFive.id, Actions.nose.id, Actions.pickUp.id]
        let slots: [RulesDecision.Slot] = [.doneShort, .doneLong, .doneVeryLong, .checkFixed, .back, .backDays, .backMissingYou, .idle, .failed]
        var rng = SplitMix64(seed: 7)
        func any() -> Double { Double(rng.next() % 1001) / 1000 }
        func picks(_ mood: String, _ level: Int) -> Set<String> {
            var out: Set<String> = []
            for _ in 0..<4000 {
                var s = Feelings.State()
                // Half of them all or nothing: the corners.
                let corner = rng.next() % 2 == 0
                for f in F.allCases { s[f] = corner ? any().rounded() : any() }
                var x = Feelings.moment(RulesDecision.Read(slot: slots[Int(rng.next() % UInt64(slots.count))]), standing: Feelings.Standing(),
                                        mood: mood, level: level)
                for m: Feelings.Moment in [.long, .missedPalm, .missedLean, .missedBack, .missedNose, .missedUp, .answeredPalm, .answeredLean,
                                           .answeredNose, .answeredUp] { x[m] = corner ? any().rounded() : any() }
                let feels = net.anchored(s, mood: mood, level: level)
                let p = net.ask(feels, at: x, among: Actions.all.map(\.id) + [Actions.none], roll: 0)!.p
                // Each choice with a share of the roll is one some roll picks.
                out.formUnion(p.keys)
            }
            return out
        }
        for (mood, level) in [("sad", 1), ("sad", 2), ("sad", 3), ("cross", 2), ("cross", 3)] {
            let picked = picks(mood, level)
            XCTAssertEqual(picked.intersection(playful), [], "\(mood) \(level)")
            XCTAssertGreaterThanOrEqual(picked.intersection([Actions.pet.id, Actions.back.id, Actions.grumpy.id]).count, 2, "\(mood) \(level): \(picked)")
        }
        XCTAssertEqual(picks("cross", 1).intersection(playful), playful, "a little cross still may")
        XCTAssertTrue(picks("lonely", 2).contains(Actions.pickUp.id), "lonely keeps its asks")
    }

    /// In the middle of work it asks nothing, whatever the moment.
    func testBusyAsksNothing() {
        var busy = Feelings.Standing()
        busy.busy = true
        XCTAssertEqual(ask(.palm, "happy", [.veryLongDone], .doneVeryLong, standing: busy), "none")
        XCTAssertEqual(ask(.back, "cross", [.turnFailed], .failed, standing: busy), "none")
        XCTAssertEqual(ask(.lean, "lonely", [.back], .back, standing: busy), "none")
    }

    /// What the table can't say: the mix of feelings and the day move the pick.
    func testTheMixMovesThePick() {
        // You back after hours untouched: it wants you near, a pet before a game.
        var away = Feelings.Standing()
        away.untouchedMs = 3 * 3_600_000
        let near = ask(.lean, "happy", [.back], .back, standing: away)
        XCTAssertTrue(near.contains("pet") && !near.contains("nose"), near)
        // Asks that keep going by: it stops asking that one.
        var ignored = Feelings.Standing()
        var ledger = InviteLedger()
        ledger.poses[Skit.Invite.Pose.palm.rawValue, default: InviteLedger.Pose()].missedInARow = 3
        ignored.ledger = ledger
        XCTAssertNotEqual(ask(.palm, "calm", [.shortDone], .doneShort, standing: ignored), "high five")
    }

    // MARK: Your day, as Boop notices it

    /// A signal's event, as the rules read it with its line's `facts`.
    func signalRead(_ name: String, _ phase: Event.Phase? = nil, sort: Signal.Sort? = nil, weight: Signal.Weight? = nil,
                    facts: [String: JSONValue] = [:]) -> RulesDecision.Read {
        var r = Signal.Report(name, phase: phase)!
        if let sort { r.labels.sort = sort }
        if let weight { r.labels.weight = weight }
        return RulesDecision.read(r.event(at: 0), facts: facts)
    }

    /// Each label combination is one happening, never by the report's
    /// name; most are nothing.
    func testWhatASignalIs() {
        XCTAssertEqual(Feelings.happenings(signalRead("mail")), [.arrival])
        XCTAssertEqual(Feelings.happenings(signalRead("free", .start, sort: .arrived)), [.arrival], "any arrival")
        XCTAssertEqual(Feelings.happenings(signalRead("calendar_alert")), [], "your alert moves nothing")
        XCTAssertEqual(Feelings.happenings(signalRead("app", .start, sort: .distraction)), [.distraction])
        XCTAssertEqual(Feelings.happenings(signalRead("focus", .start)), [.workStarted], "a start about your work")
        XCTAssertEqual(Feelings.happenings(signalRead("focus", .start, facts: ["count_hour": 3])), [], "back and forth isn't a new start")
        XCTAssertEqual(Feelings.happenings(signalRead("on_call", .start)), [], "a start about others")
        XCTAssertEqual(Feelings.happenings(signalRead("meeting", .end, facts: ["lasted_ms": .int(60 * Self.minute)])), [.longEnded])
        XCTAssertEqual(Feelings.happenings(signalRead("meeting", .end, facts: ["lasted_ms": .int(59 * Self.minute)])), [])
        XCTAssertEqual(Feelings.happenings(signalRead("stretch", .end, facts: ["lasted_ms": .int(90 * Self.minute)])), [.longEnded],
                       "your work's")
        XCTAssertEqual(Feelings.happenings(signalRead("rain", .end, facts: ["lasted_ms": .int(90 * Self.minute)])), [],
                       "a long rain about you isn't a long one ended")
        XCTAssertEqual(Feelings.happenings(signalRead("rain", .start, sort: .wentWell)), [.wentWell])
        XCTAssertEqual(Feelings.happenings(signalRead("rain", .start, sort: .wentBadly)), [.wentBadly])
    }

    /// What the feelings read in the report `name` at `phase` at `at`,
    /// taken by `open` and logged in `log` as the runtime does.
    func add(_ name: String, _ phase: Event.Phase, facts: [String: JSONValue] = [:], at: Int64, open: inout OpenConditions,
             log: Log) throws -> [Feelings.Happening] {
        let r = try XCTUnwrap(open.take(XCTUnwrap(Signal.Report(name, phase: phase, facts: facts)), at: at))
        let e = log.append(r.event(at: at), now: at)
        let f = try XCTUnwrap(Derived.facts(e, log.view(before: e), time: LocalTime())).json
        return Feelings.happenings(RulesDecision.read(e, facts: f))
    }

    /// One sit-down, one start: focus settling in while the stretch is
    /// already open is no new start of your work; of long ones of your
    /// work ending together, the first is the long one ended; and what
    /// Boop didn't see happen moves nothing. Through the log, as the
    /// runtime keeps them.
    func testOneSitDownOneStart() throws {
        let log = Transcript.log()
        var open = OpenConditions()
        let t: Int64 = 1_796_860_800_000 + 10 * 60 * Self.minute
        func add(_ name: String, _ phase: Event.Phase, at: Int64, facts: [String: JSONValue] = [:]) throws -> [Feelings.Happening] {
            try self.add(name, phase, facts: facts, at: at, open: &open, log: log)
        }
        try XCTAssertEqual(add("stretch", .start, at: t), [.workStarted])
        try XCTAssertEqual(add("focus", .start, at: t + Self.minute, facts: ["category": "code"]), [], "already under way")
        try XCTAssertEqual(add("stretch", .end, at: t + 90 * Self.minute), [.longEnded])
        try XCTAssertEqual(add("focus", .end, at: t + 90 * Self.minute + 10_000, facts: ["category": "code"]), [], "the same sit-down's end")
        try XCTAssertEqual(add("stretch", .start, at: t + 3 * 60 * Self.minute, facts: ["unseen": "first look"]), [], "unseen")
    }

    /// Focus counts as one thing whichever of your work opened it: the
    /// third start in an hour is no new start of your work, across code,
    /// the terminal and writing alike.
    func testWorkStartsDampByGroup() throws {
        let log = Transcript.log()
        var open = OpenConditions()
        let t: Int64 = 1_796_860_800_000 + 10 * 60 * Self.minute
        func add(_ phase: Event.Phase, _ category: String, at: Int64) throws -> [Feelings.Happening] {
            try self.add("focus", phase, facts: ["category": .string(category)], at: at, open: &open, log: log)
        }
        var at = t
        for (i, category) in ["code", "terminal", "writing"].enumerated() {
            try XCTAssertEqual(add(.start, category, at: at), i < 2 ? [.workStarted] : [], category)
            _ = try add(.end, category, at: at + 10 * Self.minute)
            at += 15 * Self.minute
        }
    }

    /// A signal pushes as its weight says: a small one less, a big one more.
    func testASignalWeighsByItsWeight() {
        func playful(_ weight: Signal.Weight) -> Double {
            net.feel(Feelings.tokens(signalRead("mail", weight: weight), at: 1000), now: 1000)[.playful]
        }
        XCTAssertGreaterThan(playful(.small), 0)
        XCTAssertGreaterThan(playful(.medium), playful(.small))
        XCTAssertGreaterThan(playful(.big), playful(.medium))
        XCTAssertGreaterThan(feel([.workStarted])[.focused], 0)
        XCTAssertGreaterThan(feel([.wentBadly])[.sad], 0)
    }

    /// The moment's signal inputs: an arrival, a distraction, and your
    /// work open an hour.
    func testTheMomentOfASignal() {
        let none = Feelings.Standing()
        XCTAssertEqual(Feelings.moment(signalRead("mail"), standing: none)[.arrival], 1)
        XCTAssertEqual(Feelings.moment(signalRead("app", .start, sort: .distraction), standing: none)[.distraction], 1)
        var open = Feelings.Standing()
        open.open = ["stretch": .init(since: 0)]
        XCTAssertNil(Feelings.moment(nil, standing: open, at: 59 * Self.minute)[.long])
        XCTAssertEqual(Feelings.moment(nil, standing: open, at: 60 * Self.minute)[.long], 1)
        var notWork = Feelings.Standing()
        notWork.open = ["rain": .init(since: 0), "on_call": .init(since: 0), "break": .init(since: 0)]
        XCTAssertNil(Feelings.moment(nil, standing: notWork, at: 90 * Self.minute)[.long], "only your work's")
        XCTAssertNil(Feelings.moment(nil, standing: open)[.long], "no time, no length")
        // A long stretch leans to a pet and a pick-up, and the stretch whim.
        let s = Feelings.State()
        let long = Feelings.moment(nil, standing: open, at: 90 * Self.minute), plain = Feelings.moment(nil, standing: none)
        for row in [Actions.pet.id, Actions.pickUp.id] {
            XCTAssertGreaterThan(net.askScores(s, at: long)[row]!, net.askScores(s, at: plain)[row]!, row)
        }
        XCTAssertGreaterThan(net.whims["stretch"]!.score(s, long, nil), net.whims["stretch"]!.score(s, plain, nil))
    }

    // MARK: The whims

    /// The whim after `things`, as things stand, of them all, or none: at
    /// a toss-up, each it may be.
    func whim(_ things: [H], after: Int64 = 0, mood: String = "calm", working: Bool = false, still: Double = 0,
              standing: Feelings.Standing = Feelings.Standing()) -> String {
        let s = net.anchored(feel(things, after: after, standing: standing), mood: mood, level: 1)
        var x = Feelings.moment(nil, standing: standing, working: working)
        if !working { x[.quiet] = 1 }
        x[.still] = still
        let offered = Whims.all.map(\.id) + [Actions.none]
        if ProcessInfo.processInfo.environment["FEELINGS_DUMP"] != nil {
            let all = net.whims.mapValues { $0.score(s, x, nil) }.sorted { $0.value > $1.value }.prefix(4)
            FileHandle.standardError.write(Data("whim \(mood) \(things): \(all.map { "\($0.key) \(String(format: "%.2f", $0.value))" })\n".utf8))
        }
        let picks = Set((0..<20).map { net.whim(s, at: x, among: offered, roll: UInt64($0) * 50_000)!.choice })
        return picks.sorted().joined(separator: " or ")
    }

    /// It moved a moment ago: nothing. It has sat still an hour: some small
    /// thing, with no feeling needed, at work too.
    func testStillnessBringsAWhim() {
        XCTAssertEqual(whim([]), "none")
        XCTAssertEqual(whim([.shortDone]), "none")
        XCTAssertEqual(whim([.shortDone], working: true), "none")
        for working in [false, true] { XCTAssertFalse(whim([], working: working, still: 1).contains("none")) }
    }

    /// Which whim comes from the feeling that's strong.
    func testAWhimComesFromAFeeling() {
        XCTAssertTrue(whim([.longWorking, .longWorking, .longWorking, .longWorking], mood: "focused", working: true, still: 1).contains("chin"),
                      "a long wait: it thinks the work over")
        XCTAssertTrue(whim([.threePokes, .turnFailed], after: 20, mood: "cross", still: 0.33).contains("drum"))
        var night = Feelings.Standing()
        night.minuteOfDay = 23 * 60 + 30
        XCTAssertTrue(whim([], still: 1, standing: night).contains("yawn"), "late")
        var low = Feelings.Standing()
        low.closeness = 5
        let missing = whim([], mood: "lonely", still: 1, standing: low)
        XCTAssertTrue(missing.contains("hopeful") || missing.contains("search"), "it looks for you: \(missing)")
    }

    // MARK: Small talk

    /// Saying's lead over keeping, for the feelings `s` at small talk weighed by `w`, as things `stand`.
    func lead(_ s: Feelings.State = Feelings.State(), _ w: NoticingRules.Weigh = NoticingRules.Weigh(),
              stand: Feelings.Standing = Feelings.Standing()) -> Double {
        let x = Feelings.moment(nil, standing: stand, at: 0).merging(Feelings.moment(w)) { _, b in b }
        let scores = net.notices.mapValues { $0.score(s, x, nil) }
        return scores[NoticingRules.say]! - scores[NoticingRules.keep]!
    }

    /// Each input moves the say-it-or-keep-it row its own way: playful,
    /// chattier; low, cross, tired or focused,
    /// quieter; and quieter for each comment made today, one made lately,
    /// the same thing over and over, your work under way, an agent busy.
    func testSmallTalkMovesTheRightWay() {
        let plain = lead()
        XCTAssertGreaterThan(plain, 0, "a calm Boop that said nothing yet leans to saying")
        XCTAssertGreaterThan(lead(Feelings.State([.playful: 0.6])), plain)
        for f in [F.tired, .cross, .sad, .focused] { XCTAssertLessThan(lead(Feelings.State([f: 0.6])), plain, f.name) }
        XCTAssertLessThan(lead(Feelings.State(), NoticingRules.Weigh(saidToday: 1)), plain, "said today")
        XCTAssertLessThan(lead(Feelings.State(), NoticingRules.Weigh(saidToday: 2)), lead(Feelings.State(), NoticingRules.Weigh(saidToday: 1)))
        XCTAssertLessThan(lead(Feelings.State(), NoticingRules.Weigh(sinceLastMs: 10 * Self.minute)),
                          lead(Feelings.State(), NoticingRules.Weigh(sinceLastMs: 90 * Self.minute)), "one said lately")
        XCTAssertEqual(lead(Feelings.State(), NoticingRules.Weigh(sinceLastMs: 3 * 60 * Self.minute)), plain, "long ago is no matter")
        XCTAssertLessThan(lead(Feelings.State(), NoticingRules.Weigh(sameToday: 8)), lead(Feelings.State(), NoticingRules.Weigh(sameToday: 2)),
                          "the same thing again and again")
        var work = Feelings.Standing()
        work.open = ["focus": .init(since: 0, facts: ["category": "code"])]
        XCTAssertLessThan(lead(stand: work), plain, "your work under way")
        var busy = Feelings.Standing()
        busy.busy = true
        XCTAssertLessThan(lead(stand: busy), plain, "an agent busy")
        XCTAssertLessThan(lead(Feelings.State([.playful: 0.6]), NoticingRules.Weigh(saidToday: 3, sinceLastMs: 20 * Self.minute, sameToday: 13)),
                          -Feelings.tossUp, "after a chatty day, even a bright Boop keeps it")
    }

    /// The same small talk at the same event gets the same answer: the
    /// roll comes from the event and the noticing (`NoticingRules.roll`).
    func testSmallTalkReplaysTheSame() {
        let line = NoticingRules.Line(row: "ooh", text: "ooh", take: nil)
        let n = NoticingRules.Noticing(report: "app", pattern: .first, face: "curious", clip: "look-around", line: line, what: "")
        XCTAssertEqual(NoticingRules.roll(42, n), NoticingRules.roll(42, n))
        XCTAssertNotEqual(NoticingRules.roll(42, n), NoticingRules.roll(43, n))
        func picks(_ w: NoticingRules.Weigh) -> [Bool] {
            (0..<200).map { net.speaks(Feelings.State(), at: Feelings.moment(w), roll: NoticingRules.roll($0, n)).say }
        }
        var rolled = false
        for said in 0..<4 {
            for same in 1..<10 {
                let w = NoticingRules.Weigh(saidToday: said, sameToday: Int64(same)), all = picks(w)
                XCTAssertEqual(all, picks(w))
                rolled = rolled || (all.contains(true) && all.contains(false))
            }
        }
        XCTAssertTrue(rolled, "close scores: the roll picks")
    }

    /// Every whim has a clip the board keeps whole
    /// and the pack's rig has, and a face of the pack's.
    func testEveryWhimCanPlay() throws {
        let clips = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../characters/boop/rig/clips")
        for w in Whims.all {
            XCTAssertTrue(Skit.fits(w.clip, Skit.clipBytes), w.clip)
            XCTAssertTrue(FileManager.default.fileExists(atPath: clips.appendingPathComponent(w.clip + ".json").path), w.clip)
            XCTAssertTrue(CharacterPack.active.isFace(w.face), w.face)
        }
    }

    /// When a whim may play: one in a quarter of an hour, `perDay` a Boop
    /// day, never one of the last `restCount` again.
    func testTheWhimsCap() {
        let log = Transcript.log()
        func play(_ id: String, at: Int64) {
            _ = log.append(Event.did("Boop hopped", for: nil, action: MomentOutput.outputName, by: "rule", facts: [Whims.fact: .string(id)], at: at),
                           now: at)
        }
        func offered(at: Int64) -> [String] { Whims.offered(at: at, log: log.view(now: at), day: { _ in "today" }).map(\.id) }
        XCTAssertEqual(offered(at: 0).count, Whims.all.count)
        play("hop", at: 1000)
        XCTAssertEqual(offered(at: 1000 + Whims.everyMs - 1), [], "one in a quarter of an hour")
        XCTAssertFalse(offered(at: 1000 + Whims.everyMs).contains("hop"), "never the last one again")
        XCTAssertEqual(offered(at: 1000 + Whims.everyMs).count, Whims.all.count - 1)
        XCTAssertEqual(Whims.offered(at: 1000 + Whims.everyMs, log: log.view(now: 1000 + Whims.everyMs), mayLook: false, day: { _ in "today" }).filter(\.looks), [],
                       "it just tried for you")
        XCTAssertEqual(Whims.all.filter(\.looks).map(\.id), ["hopeful", "peek", "search"])
        XCTAssertEqual(Whims.restCount, 5)
        for (i, id) in ["peek", "look", "yawn", "stretch", "rock"].enumerated() { play(id, at: 1000 + Int64(i + 1) * Whims.everyMs) }
        let sixth = offered(at: 1000 + 6 * Whims.everyMs)
        XCTAssertTrue(sixth.contains("hop"), "five others since: its turn may come again")
        XCTAssertTrue(Set(sixth).isDisjoint(with: ["peek", "look", "yawn", "stretch", "rock"]))
        for i in 6..<Whims.perDay { play("yawn", at: 1000 + Int64(i) * Whims.everyMs) }
        XCTAssertEqual(offered(at: 1000 + Int64(Whims.perDay + 1) * Whims.everyMs), [], "the day has had its whims")
    }

    // MARK: In the rules brain

    typealias Facts = [String: JSONValue]

    /// The rules brain reads the feelings off the transcript: what
    /// happened lately, by each event's line, and keeps them in the pass
    /// beside the mood.
    func testTheRulesFeelTheTranscript() async throws {
        let log = Transcript.log()
        var facts: [Int: Facts] = [:]
        func add(_ e: Event, _ f: Facts) -> Event {
            let kept = log.append(e, now: e.at)
            facts[kept.seq] = f
            return kept
        }
        let check: Facts = ["topic": "tests", "result": "failed", "failed_before": 0]
        _ = add(Event(at: 1000, source: .claude, type: .tool, phase: .end, specificType: ""), check)
        _ = add(Event(at: 2000, source: .claude, type: .tool, phase: .end, specificType: ""), ["topic": "tests", "result": "failed", "failed_before": 1])
        let done = add(Event(at: 3000, source: .claude, type: .turn, phase: .end, specificType: ""), ["outcome": "failed", "length": "short"])
        let brain = RulesDecision(seed: 7, facts: { facts[$0] }, mood: { _, _ in ("calm", 1) }, standing: { _ in Feelings.Standing() })
        XCTAssertEqual(brain.tokens(log.view(now: 3000)).map(\.what), [.checkFailed, .checkFailedAgain, .turnFailed])
        XCTAssertEqual(brain.tokens(log.view(now: 3000), before: done.seq).map(\.what), [.checkFailed, .checkFailedAgain])
        let felt = try XCTUnwrap(brain.feels(log.view(now: 3000)))
        XCTAssertEqual(felt.alone.mood, "cross")
        let q = Question(key: MoodOutput.outputName, text: "?", about: "x", judgeBy: "x", options: ["calm", "cross"].map { Option($0, $0) })
        let answers = try await brain.reading(now: done, log: log.view(now: 3000)).answer(state: "", questions: [q], deadline: .seconds(1))
        XCTAssertEqual(answers[MoodOutput.outputName]?.choice, "cross", "the map's mood")
        XCTAssertEqual(answers[RulesDecision.feelsKey]?.choice, "cross", "the feelings' own, beside it")
        XCTAssertEqual(answers[RulesDecision.feelsKey]?.probabilities.count, F.allCases.count)
        // With no feelings brain, the pass has none.
        let plain = RulesDecision(seed: 7, facts: { facts[$0] }, mood: { _, _ in ("calm", 1) })
        let without = try await plain.reading(now: done, log: log.view(now: 3000)).answer(state: "", questions: [q], deadline: .seconds(1))
        XCTAssertNil(without[RulesDecision.feelsKey])
        XCTAssertTrue(plain.whim(log.view(now: 3000), among: Whims.all.map(\.id), working: false) == nil)
    }

    /// A whim plays as a Moment of the rules': small, its clip over the
    /// face, in silence, with its record for the cap. At a working
    /// check-in it takes the check-in's place; with none, the check-in is
    /// its face as ever.
    func testAWhimPlaysAtACheckIn() throws {
        var sent: Moment?
        var has: Whims.Whim? = Whims.whim("stretch")
        let react = MomentOutput(queue: { m, _ in sent = m }, blocked: { nil }, speaks: { true },
                                 idleBeat: { _, _, _ in [] }, moodFace: { _ in "calm" })
        react.whim = { _, _ in has }
        let checkIn = Event(at: 1000, source: .clock, type: .checkIn, specificType: "working")
        let log = Transcript.log().view(now: 1000)
        let ruled = try XCTUnwrap(react.ruled(checkIn, facts: ["check_in": 1], log: log))
        XCTAssertEqual(ruled.whim?.id, "stretch")
        let result = react.play(ruled, about: checkIn, log: log)
        XCTAssertEqual(sent?.clip, "stretch")
        XCTAssertEqual(sent?.mood, "calm")
        XCTAssertEqual(sent?.loops, 1)
        XCTAssertNil(sent?.sign)
        XCTAssertNil(sent?.invite)
        XCTAssertEqual(sent?.say?.takes.count, 0, "in silence")
        XCTAssertEqual(result?.facts[Whims.fact], "stretch")
        has = nil
        let plain = try XCTUnwrap(react.ruled(checkIn, facts: ["check_in": 1], log: log))
        XCTAssertTrue(plain.whim == nil)
    }
}

private extension Feelings.State {
    /// An upset's strength, 1 to 3, read off the strength in thirds.
    func level(_ f: Feelings.Feeling) -> Int { max(1, min(3, Int((self[f] * 3).rounded(.up)))) }
}
