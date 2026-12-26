import AgentHooks
import Foundation
import MellowHarness
import XCTest
@testable import BoopDevKit
@testable import BoopKit

/// 14:00 on 2026-12-10, UTC.
private let afternoon = dawn + 9 * 60 * minute

/// Boop notices you (`NoticingRules`): the patterns from labels and derived
/// facts, the pack's lines, the face and clip, the limits; and a
/// noticing as the rules' Moment, at once for a prompt signal and at a
/// check-in for the rest.
final class NoticingsTests: XCTestCase, HeadlessRig {

    /// A signal seen, of `name` at `phase`, its labels the catalog's but
    /// `sort`, with `facts` and the derived facts given.
    func signal(_ name: String, _ phase: Event.Phase? = nil, sort: Signal.Sort? = nil, facts: [String: JSONValue] = [:],
                today: Int64 = 1, hour: Int64 = 1, recent: Int64 = 1, lasted: Int64? = nil, at: Int64 = afternoon,
                seq: Int = 1) -> NoticingRules.Seen {
        var labels = Signal.catalog[name]!.entry.labels(phase, facts: facts)!
        if let sort { labels.sort = sort }
        var d = Derived.Facts()
        d.today = today
        d.hour = hour
        d.recent = recent
        d.lastedMs = lasted
        return NoticingRules.Seen(.signal(seq: seq), name: name, phase: phase, labels: labels, facts: facts, derived: d, at: at)
    }

    /// Logs the report `r` at `at` in `log`.
    @discardableResult
    func add(_ r: Signal.Report?, at: Int64, to log: Log) throws -> Event { log.append(try XCTUnwrap(r).event(at: at), now: at) }

    func open(_ name: String, for ms: Int64, facts: [String: JSONValue] = [:]) -> NoticingRules.Seen {
        NoticingRules.Seen(.open(since: afternoon - ms), name: name, phase: .start, labels: Signal.catalog[name]!.entry.labels(.start, facts: facts)!,
                       facts: facts, at: afternoon)
    }

    /// Its patterns at a check-in whose check-in before was at `after`,
    /// by default none: all of it fresh.
    func patterns(_ s: NoticingRules.Seen, after: Int? = nil) -> [String] {
        NoticingRules.patterns(s, freshAfter: after, minute: { utc.minuteOfDay($0) }).map(\.rawValue)
    }

    // MARK: The patterns

    /// One row per pattern: each fits by labels and counts alone, earlier first.
    func testThePatterns() {
        XCTAssertEqual(patterns(signal("mail", recent: 3)), ["burst", "arrived"])
        XCTAssertEqual(patterns(signal("mail", recent: 2)), ["arrived"], "two isn't a burst")
        XCTAssertEqual(patterns(signal("app", .start, sort: .distraction, facts: ["category": "social"], today: 3, hour: 3)), ["again", "started"])
        XCTAssertEqual(patterns(signal("app", .start, facts: ["category": "code"], today: 3, hour: 3)), ["started"], "work isn't a distraction")
        XCTAssertEqual(patterns(signal("app", .start, at: dawn + 18 * 60 * minute)), ["late", "first", "started"], "23:00")
        XCTAssertEqual(patterns(signal("app", .start, at: dawn - 61 * minute)), ["late", "first", "started"], "3:59 is still late")
        XCTAssertEqual(patterns(signal("app", .start, at: dawn - 60 * minute)), ["first", "started"], "4:00 isn't")
        XCTAssertEqual(patterns(signal("app", .start, facts: ["category": "code"], today: 2)), ["started"], "the second today isn't first")
        XCTAssertEqual(patterns(signal("app", .start, sort: .distraction, facts: ["category": "social"], today: 1, hour: 3)),
                       ["again", "first", "started"], "again ranks above first")
        XCTAssertEqual(patterns(signal("app", .end, at: dawn + 18 * 60 * minute)), ["ended"], "an end is never late")
        XCTAssertEqual(patterns(signal("meeting", .end, lasted: 60 * minute)), ["ended_long", "ended"])
        XCTAssertEqual(patterns(signal("meeting", .end, facts: ["unseen": "stale"])), [], "an end the runtime made says nothing")
        XCTAssertEqual(patterns(signal("meeting", .end, facts: ["unseen": "stale"], today: 4)), [], "not even many")
        XCTAssertEqual(patterns(signal("rain", .end, today: 10)), ["many", "ended"], "10 by default")
        XCTAssertEqual(patterns(signal("calendar_alert", sort: .alert, today: 10)), [], "your alert is its card's")
        XCTAssertEqual(patterns(signal("rain", .start, today: 10)), ["started"], "a start is never many: its end is")
        XCTAssertEqual(patterns(signal("mail", today: 14)), ["arrived"], "mail's override: 15")
        XCTAssertEqual(patterns(signal("mail", today: 15)), ["many", "arrived"])
        XCTAssertEqual(patterns(signal("mail", today: 16, recent: 16)), ["many", "burst", "arrived"], "the day's many ranks above a burst")
        XCTAssertEqual(patterns(signal("mail", recent: 3, at: dawn + 18 * 60 * minute)), ["late", "burst", "arrived"], "and the hour too")
        XCTAssertEqual(patterns(signal("meeting", .end, today: 4)), ["many", "ended"], "meeting's: 4")
        XCTAssertEqual(patterns(open("stretch", for: 119 * minute)), ["long"])
        XCTAssertEqual(patterns(open("stretch", for: 120 * minute)), ["longer"], "from two hours only longer")
        XCTAssertEqual(patterns(open("stretch", for: 59 * minute)), [])
        func day(_ today: Int64, at: Int64, ran: Int64 = 5 * 60 * minute) -> [String] {
            var d = Derived.Facts()
            d.today = today
            return patterns(NoticingRules.Seen(.day(ranMs: ran), name: "mail", phase: nil, labels: Signal.catalog["mail"]!.entry.labels(nil)!,
                                           derived: d, at: at))
        }
        XCTAssertEqual(day(0, at: dawn + 10 * 60 * minute), ["quiet"], "15:00, none today")
        XCTAssertEqual(day(0, at: dawn + 10 * 60 * minute - 1), [], "before 15:00")
        XCTAssertEqual(day(1, at: dawn + 11 * 60 * minute), [])
        XCTAssertEqual(day(0, at: dawn + 11 * 60 * minute, ran: 4 * 60 * minute - 1), [], "its source ran under 4 hours today")
    }

    /// What's news only while it's new is fresh when it came after the
    /// check-in before; the day's count, a long one ended and a late one
    /// go back the half hour.
    func testFreshness() {
        XCTAssertEqual(patterns(signal("mail", recent: 3), after: 0), ["burst", "arrived"])
        XCTAssertEqual(patterns(signal("mail", recent: 3), after: 1), [], "that check-in could have noticed it")
        XCTAssertEqual(patterns(signal("app", .start, sort: .distraction, facts: ["category": "social"], hour: 3), after: 1), [])
        XCTAssertEqual(patterns(signal("mail", today: 15), after: 1), ["many"])
        XCTAssertEqual(patterns(signal("meeting", .end, lasted: 60 * minute), after: 1), ["ended_long"])
        XCTAssertEqual(patterns(signal("app", .start, at: dawn + 18 * 60 * minute), after: 1), ["late"])
    }

    /// What's news only right away is noticed as it comes, never at a
    /// check-in after: rain and snow starting and
    /// stopping. Its weight is only how much it matters.
    func testNewsRightAway() {
        let prompt = Signal.catalog.flatMap { name, known in
            [Event.Phase.start, .end, nil].compactMap { phase in known.entry.part(phase)?.prompt == true ? "\(name) \(phase?.rawValue ?? "")" : nil }
        }
        let limits = ["claude", "codex"].flatMap { ["\($0)_fast start", "\($0)_low start", "\($0)_out end"] }
        XCTAssertEqual(Set(prompt), Set(["rain start", "rain end", "snow start", "snow end"] + limits))
        for (name, phase) in [("rain", .start), ("break", .end), ("meeting", .end), ("free", .start),
                              ("hot", .start)] as [(String, Event.Phase?)] {
            XCTAssertEqual(Signal.catalog[name]?.entry.labels(phase)?.weight, .medium, name)
        }
        XCTAssertEqual(Signal.catalog["hot"]?.entry.labels(.end)?.weight, .small, "heat letting up has no line")
    }

    /// `{n}` is the count the pattern counts, else the report's own number.
    func testTheNumber() {
        let s = signal("mail", facts: ["new": 2], today: 16, hour: 5, recent: 3)
        XCTAssertEqual(NoticingRules.number(.burst, s), 3)
        XCTAssertEqual(NoticingRules.number(.many, s), 16)
        XCTAssertEqual(NoticingRules.number(.again, s), 5)
        XCTAssertEqual(NoticingRules.number(.started, signal("hot", .start, facts: ["degrees": 34])), 34)
        XCTAssertNil(NoticingRules.number(.started, signal("rain", .start)))
    }

    /// The face and clip by the pattern where it has its own, else the
    /// sort; every one the pack's face and the rig's clip.
    func testTheLook() throws {
        func look(_ p: NoticingRules.Pattern, _ s: NoticingRules.Seen) -> String { "\(NoticingRules.face(p, s)) \(NoticingRules.clip(p, s))" }
        XCTAssertEqual(look(.burst, signal("mail")), "surprised look-around")
        XCTAssertEqual(look(.again, signal("app", .start, sort: .distraction)), "mischievous think-peek")
        XCTAssertEqual(look(.started, signal("rain", .start)), "curious look-around")
        XCTAssertEqual(look(.ended, signal("rain", .end)), "pleased melt")
        XCTAssertEqual(look(.started, signal("rain", .start, sort: .wentWell)), "happy hop")
        XCTAssertEqual(look(.started, signal("rain", .start, sort: .wentBadly)), "sad think-sink")
        XCTAssertEqual(look(.late, signal("app", .start, sort: .distraction)), "affectionate hopeful", "the pattern over the sort")
        XCTAssertEqual(look(.long, open("stretch", for: 70 * minute)), "affectionate stretch")
        XCTAssertEqual(look(.longer, open("stretch", for: 130 * minute)), "determined think-twiddle")
        XCTAssertEqual(look(.quiet, signal("mail")), "calm think-rock")
        let clips = Set(Whims.all.map(\.clip))
        for face in Array(NoticingRules.faceBySort.values) + Array(NoticingRules.faceByPattern.values) {
            XCTAssertTrue(CharacterPack.active.isFace(face), face)
        }
        for clip in Array(NoticingRules.clipBySort.values) + Array(NoticingRules.clipByPattern.values) { XCTAssertTrue(clips.contains(clip), clip) }
        for name in NoticingRules.overrides.keys {
            XCTAssertNotNil(Signal.catalog[name], "\(name): a report the catalog knows")
        }
    }

    // MARK: The lines

    let rows = TaggedLine.parse("""
        - [noticing focus long code take=noticing.app-long-1] deep in the code today
        - [noticing focus long] you're really in it
        - [noticing mail burst] {n} messages, just now!
        - [noticing mail burst take=noticing.mail-burst-1] someone really wants you
        - [noticing mail many] {n} messages today. popular!
        - [noticing hot started] {n} degrees outside. stay cozy
        - [noticing rain started] a line far too long to fit on the low sign in two rows
        """)

    func lines(_ s: NoticingRules.Seen, _ p: NoticingRules.Pattern, used: Set<String> = [], voiced: Set<String> = []) -> [String] {
        NoticingRules.lines(rows, s, p, n: NoticingRules.number(p, s), used: used, voiced: voiced.contains).map(\.text)
    }

    /// A row's extra tags must be the report's facts' values, and the rows
    /// with the most tags win; `{n}` is filled, or the row left out; a
    /// row used today is left out; one the board can say wins.
    func testTheLines() {
        let code = open("focus", for: 70 * minute, facts: ["category": "code"])
        XCTAssertEqual(lines(code, .long), ["deep in the code today"])
        XCTAssertEqual(lines(code, .long, used: ["deep in the code today"]), ["you're really in it"], "the next best")
        XCTAssertEqual(lines(open("focus", for: 70 * minute, facts: ["category": "writing"]), .long), ["you're really in it"])
        XCTAssertEqual(lines(signal("mail", recent: 4), .burst), ["4 messages, just now!", "someone really wants you"])
        XCTAssertEqual(lines(signal("mail", recent: 4), .burst, voiced: ["noticing.mail-burst-1"]), ["someone really wants you"])
        XCTAssertEqual(lines(signal("hot", .start, facts: ["degrees": 35]), .started), ["35 degrees outside. stay cozy"])
        XCTAssertEqual(lines(signal("hot", .start), .started), [], "{n} with no number")
        XCTAssertEqual(lines(signal("rain", .start), .started), [], "too long for the low sign")
        XCTAssertEqual(lines(signal("mail"), .arrived), [], "no row, no noticing")
    }

    /// Every `[noticing …]` row of Boop's pack is a known report and
    /// pattern, its extra tags values of the report's facts, and fits the
    /// low sign filled with a big number, in the board's fonts.
    func testThePacksLines() throws {
        let file = CharacterPackTests.repo.appendingPathComponent("characters/boop/steering/sign-lines/everyday.md")
        let all = TaggedLine.parse(try String(contentsOf: file, encoding: .utf8)).filter { $0.tags.first == NoticingRules.fact }
        XCTAssertGreaterThan(all.count, 40)
        var takes: [String: String] = [:]
        for row in all {
            XCTAssertGreaterThanOrEqual(row.tags.count, 3, row.text)
            let entry = try XCTUnwrap(Signal.catalog[row.tags[1]]?.entry, row.text)
            XCTAssertNotNil(NoticingRules.Pattern(rawValue: row.tags[2]), row.text)
            let values = entry.facts.values.flatMap { fact -> [String] in
                if case .one(let v, _) = fact { return Array(v.keys) }
                return []
            }
            XCTAssertTrue(Set(row.tags.dropFirst(3)).isSubset(of: values), row.text)
            let filled = row.text.replacingOccurrences(of: "{n}", with: "100").replacingOccurrences(of: "{gone}", with: "Wednesday")
            XCTAssertTrue(Asides.fits(filled), row.text)
            XCTAssertEqual(Signs.drawn(filled), filled, row.text)
            // Your alerts' board lines aren't recorded: the sign has them.
            // Nor are a limit's, which have a number or an agent's name in them.
            if row.tags[2] == NoticingRules.Pattern.asked.rawValue || LimitsSource.entries[row.tags[1]] != nil {
                XCTAssertNil(row.take, row.text)
                continue
            }
            // A break reminder rests for days, so it has more lines than takes.
            if row.take == nil, NoticingRules.Pattern(rawValue: row.tags[2])?.reminds == true { continue }
            // Not recorded yet: the sign has them.
            if row.take == nil, ["agents", "browser"].contains(row.tags.last) { continue }
            let take = try XCTUnwrap(row.take, row.text)
            XCTAssertTrue(take.hasPrefix("noticing."), take)
            // Two patterns may say the same words: a day's limit goes by the words.
            XCTAssertEqual(takes[take, default: row.text], row.text, "one sentence per take: \(take)")
            takes[take] = row.text
        }
    }

    // MARK: The decision and its limits

    func now(_ at: Int64 = afternoon) -> NoticingRules.Now {
        NoticingRules.Now(at: at, time: utc)
    }

    func played(_ key: String, _ row: String, at: Int64, kind: NoticingRules.Played.Kind = .noticing) -> NoticingRules.Played {
        NoticingRules.Played(key: key, row: row, at: at, kind: kind)
    }

    /// What's due among `seen`, in short (`describe`), with `rows` (by
    /// default the class's) and small talk said or kept by `speak`.
    func due(_ seen: [NoticingRules.Seen], played: [NoticingRules.Played] = [], now: NoticingRules.Now? = nil, rows: [TaggedLine]? = nil,
             speak: (NoticingRules.Noticing) -> Bool = { _ in true }) -> String {
        describe(NoticingRules.due(seen, played: played, rows: rows ?? self.rows, now: now ?? self.now(), roll: 0, speak: speak))
    }

    /// An outcome in short: "plays mail burst: 3 messages, just now!",
    /// small talk marked "(small)"; "held mail burst: why"; "nothing".
    func describe(_ outcome: NoticingRules.Outcome) -> String {
        switch outcome {
        case .plays(let n): return "plays \(n.key)\(n.small ? " (small)" : ""): \(n.speaks ? n.line.text : "its reflex")"
        case .held(let n, let why): return "held \(n.key): \(why)"
        case .nothing: return "nothing"
        }
    }

    /// The first thing seen with a line wins; one already noticed is
    /// passed over, and a condition's pattern plays once while it's open.
    func testTheFirstWithALineWins() {
        let burst = signal("mail", recent: 3, at: afternoon - 31 * minute, seq: 7)
        let code = open("focus", for: 70 * minute, facts: ["category": "code"])
        XCTAssertEqual(due([signal("mail", recent: 1, seq: 8), burst, code]), "plays mail burst: 3 messages, just now!")
        XCTAssertEqual(due([burst, code], played: [played("mail burst", "x", at: afternoon - 30 * minute)]),
                       "plays focus long: deep in the code today", "the burst was noticed")
        XCTAssertEqual(due([code], played: [played("focus long", "x", at: afternoon - 30 * minute)]), "nothing",
                       "noticed since it opened")
        XCTAssertEqual(due([code], played: [played("focus long", "x", at: afternoon - 80 * minute)]),
                       "plays focus long: deep in the code today", "noticed before this one opened")
        XCTAssertEqual(due([signal("rain", .start)]), "nothing", "no line that fits")
        let longer = open("focus", for: 130 * minute, facts: ["category": "code"])
        XCTAssertEqual(due([longer], played: [played("focus longer", "x", at: afternoon - 30 * minute)]), "nothing",
                       "never long after longer while it's open")
    }

    /// One situation once: a signal is passed over once a noticing of its
    /// report played since it came (of it, or of a later one); an earlier
    /// one's, or another report's, doesn't count.
    func testOneSituationOnce() {
        let many = signal("mail", today: 15, at: afternoon - 21 * minute, seq: 7)
        XCTAssertEqual(due([many]), "plays mail many: 15 messages today. popular!")
        XCTAssertEqual(due([many], played: [played("mail burst", "x", at: afternoon - 20 * minute)]), "nothing")
        XCTAssertEqual(due([many], played: [played("mail burst", "x", at: afternoon - 30 * minute)]),
                       "plays mail many: 15 messages today. popular!", "an earlier one's")
        XCTAssertEqual(due([many], played: [played("rain started", "x", at: afternoon - 20 * minute)]),
                       "plays mail many: 15 messages today. popular!", "another report's")
    }

    /// A start is news only while what started is still on: a late film
    /// that already ended says nothing at the check-in.
    func testAStartOnlyWhileItsOpen() throws {
        let rows = TaggedLine.parse("- [noticing app late video] late show. scoot over")
        let log = Transcript.log(time: utc)
        let at = dawn + 18 * 60 * minute, facts: [String: JSONValue] = ["category": "video"]
        _ = log.append(try XCTUnwrap(Signal.Report("app", phase: .start, facts: facts)).event(at: at), now: at)
        let checkIn = checkInEvent(at: at + 5 * minute)
        func due(_ open: [String: OpenConditions.Open]) -> String {
            let seen = NoticingRules.seen(at: checkIn, log: log.view(now: checkIn.at), open: open, running: [:], time: utc)
            return self.due(seen, now: now(checkIn.at), rows: rows)
        }
        XCTAssertEqual(due(["app": .init(since: at, facts: facts)]), "plays app late: late show. scoot over")
        XCTAssertEqual(due([:]), "nothing", "it ended before the check-in")
        XCTAssertEqual(due(["app": .init(since: at + minute, facts: facts)]), "nothing", "another opening since")
    }

    /// What Boop didn't see begin is no news: a start already true at its
    /// source's first look (`unseen`), after a relaunch.
    func testAnUnseenStartIsNoNews() {
        XCTAssertEqual(patterns(signal("rain", .start, facts: ["unseen": "first look"])), [])
        XCTAssertEqual(patterns(signal("stretch", .end, facts: ["unseen": "first look"], lasted: 90 * minute)), [], "nor an unseen end")
    }

    /// At a check-in, what came since the check-in before is fresh,
    /// however old: a small mail between two idle check-ins half an hour
    /// apart isn't missed.
    func testFreshSinceTheCheckInBefore() {
        let old = signal("mail", recent: 3, at: afternoon - 25 * minute)
        XCTAssertEqual(patterns(old), ["burst", "arrived"], "no check-in before")
        XCTAssertEqual(patterns(old, after: 0), ["burst", "arrived"], "after the check-in before")
        XCTAssertEqual(patterns(old, after: 1), [], "that check-in could have noticed it")
    }

    /// A 3-mail burst, at two check-ins 20 minutes apart, through the log:
    /// noticed at the first, as the day's count it brought to 15 (which
    /// ranks above the burst), and nothing of it at the second.
    func testABurstIsNoticedOnce() throws {
        let log = Transcript.log(time: utc)
        var last: Event?
        for (k, at) in (Array(repeating: afternoon - 3 * 60 * minute, count: 12) + [afternoon - 3 * minute, afternoon - 2 * minute,
                                                                                  afternoon - minute]).enumerated() {
            last = log.append(try XCTUnwrap(Signal.Report("mail")).event(at: at + Int64(k)), now: at + Int64(k))
        }
        func check(at: Int64, played: [NoticingRules.Played]) -> NoticingRules.Outcome {
            let checkIn = checkInEvent(at: at)
            let seen = NoticingRules.seen(at: checkIn, log: log.view(now: at), open: [:], running: [:], time: utc)
            return NoticingRules.due(seen, played: played, rows: rows, now: now(at), roll: 0)
        }
        guard case .plays(let first) = check(at: afternoon, played: []) else {
            XCTFail("the first plays")
            return
        }
        XCTAssertEqual(first.key, "mail many")
        XCTAssertEqual(first.what, "Mail arrived: 15 today, 3 in the last 10 minutes.", "the newest")
        let then = NoticingRules.Played(key: first.key, row: first.line.row, at: afternoon)
        XCTAssertNotNil(last)
        XCTAssertEqual(check(at: afternoon + 20 * minute, played: [then]), .nothing)
    }

    /// The first time in a category today, through the log, at check-ins
    /// 20 minutes apart: code, then something social, then a call app,
    /// each plays its first line once; code's second start today plays
    /// nothing, and neither does an opening that already ended. Every
    /// category but `other` has three rows.
    func testTheFirstTimeInACategoryToday() throws {
        let file = CharacterPackTests.repo.appendingPathComponent("characters/boop/steering/sign-lines/everyday.md")
        let pack = TaggedLine.parse(try String(contentsOf: file, encoding: .utf8))
        let firsts = pack.filter { $0.tags.starts(with: [NoticingRules.fact, "app", "first"]) }
        XCTAssertEqual(Dictionary(grouping: firsts, by: { $0.tags.dropFirst(3).first ?? "" }).mapValues(\.count),
                       FrontAppSource.kinds.mapValues { _ in 3 })
        let log = Transcript.log(time: utc)
        var played: [NoticingRules.Played] = []
        var open = OpenConditions()
        // As the runtime keeps them: an end carries its start's facts.
        func take(_ name: String, _ phase: Event.Phase, _ facts: [String: JSONValue] = [:], at: Int64) throws {
            guard let r = open.take(try XCTUnwrap(Signal.Report(name, phase: phase, facts: facts)), at: at) else { return }
            _ = log.append(r.event(at: at), now: at)
        }
        func start(_ category: String, at: Int64) throws {
            try take("app", .end, at: at)
            try take("app", .start, ["category": .string(category)], at: at)
        }
        func check(at: Int64, speak: (NoticingRules.Noticing) -> Bool = { _ in true }) -> String {
            let seen = NoticingRules.seen(at: checkInEvent(at: at), log: log.view(now: at), open: open.open, running: [:], time: utc)
            var stands = now(at)
            stands.open = open.open
            let outcome = NoticingRules.due(seen, played: played, rows: pack, now: stands, roll: 0, speak: speak)
            guard case .plays(let n) = outcome else { return describe(outcome) }
            played.append(NoticingRules.Played(key: n.key, row: n.line.row, at: at, kind: n.small ? .small : .noticing))
            return "\(n.key) \(n.line.row)"
        }
        var at = afternoon
        try start("code", at: at)
        XCTAssertEqual(check(at: at + minute, speak: { _ in false }), "nothing", "kept: the brain said not now")
        let code = check(at: at + minute)
        XCTAssertTrue(code.hasPrefix("app first "), code)
        XCTAssertTrue(firsts.contains { $0.text == code.dropFirst("app first ".count) && $0.tags.contains("code") }, code)
        at += 20 * minute
        try start("social", at: at)
        XCTAssertEqual(check(at: at + minute).prefix(9), "app first", "social's first")
        at += 20 * minute
        try start("code", at: at)
        XCTAssertEqual(check(at: at + minute), "nothing", "code's second today")
        at += 20 * minute
        try start("meeting", at: at)
        XCTAssertEqual(check(at: at + minute).prefix(9), "app first", "a call app has its lines; on a call Boop keeps quiet anyway")
        try take("on_call", .start, at: at + 2 * minute)
        try start("mail", at: at + 3 * minute)
        XCTAssertEqual(check(at: at + 25 * minute), "held app first: you're on a call or speaking")
        try take("on_call", .end, at: at + 26 * minute)
        try start("chat", at: at + 30 * minute)
        try take("app", .end, at: at + 30 * minute + 1)
        XCTAssertEqual(check(at: at + 31 * minute), "nothing", "chat ended before the check-in")
    }

    /// A day of ten hours in the Claude app, the terminal and a browser, back
    /// and forth all day with a check-in every 5 minutes: small talk stays
    /// within its three, and an hour of focus is remarked on once.
    func testADayWithAgentsStaysWithinTheLimits() throws {
        let file = CharacterPackTests.repo.appendingPathComponent("characters/boop/steering/sign-lines/everyday.md")
        let pack = TaggedLine.parse(try String(contentsOf: file, encoding: .utf8))
        let log = Transcript.log(time: utc), start = dawn + 4 * 60 * minute
        var watch = FrontAppSource.Watch(), open = OpenConditions(), played: [NoticingRules.Played] = [], last: Int?
        for step in 0..<(10 * 60 * 4) {
            let at = start + Int64(step) * 15 * second
            let category = ["agents", "browser", "agents", "terminal"][step / (4 * 4) % 4]
            for r in watch.reports(step == 0 ? FrontAppSource.other : category, MacNow(at: at, idleMs: 0, locked: false)) {
                if let kept = open.take(r, at: at) { _ = log.append(kept.event(at: at), now: at) }
            }
            guard step % 20 == 19 else { continue }
            let checkIn = log.append(checkInEvent(at: at), now: at)
            let seen = NoticingRules.seen(at: checkIn, log: log.view(now: at), open: open.open, running: [:], time: utc)
            var stands = now(at)
            stands.open = open.open
            stands.lastCheckIn = last
            last = checkIn.seq
            if case .plays(let n) = NoticingRules.due(seen, played: played, rows: pack, now: stands, roll: UInt64(step)) {
                played.append(NoticingRules.Played(key: n.key, row: n.line.row, at: at, kind: n.small ? .small : .noticing))
            }
        }
        let keys = played.map(\.key)
        XCTAssertLessThanOrEqual(keys.filter { $0 == "app first" }.count, NoticingRules.smallPerDay, "\(keys)")
        XCTAssertTrue(keys.contains("app first"), "\(keys)")
        XCTAssertEqual(keys.filter { $0 != "app first" }, ["focus long"], "\(keys)")
    }

    /// Late beats first, as again does (`testThePatterns`): a film at 23:00,
    /// the first today, plays the late line where the pack has one.
    func testLateRanksAboveFirst() throws {
        let rows = TaggedLine.parse("- [noticing app late video] late show. scoot over\n- [noticing app first video] ooh, a show")
        let s = signal("app", .start, facts: ["category": "video"], at: dawn + 18 * 60 * minute)
        guard case .plays(let n) = NoticingRules.due([s], played: [], rows: rows, now: now(s.at), roll: 0) else {
            XCTFail("plays")
            return
        }
        XCTAssertEqual(n.key, "app late")
        XCTAssertNil(n.weigh, "late is news by the hour, never small talk")
        XCTAssertEqual(NoticingRules.due([s], played: [], rows: rows, now: now(s.at), roll: 0, speak: { _ in false }), .plays(n),
                       "the brain isn't asked")
        let firstOnly = TaggedLine.parse("- [noticing app first video] ooh, a show")
        guard case .plays(let first) = NoticingRules.due([s], played: [], rows: firstOnly, now: now(s.at), roll: 0) else {
            XCTFail("plays")
            return
        }
        XCTAssertEqual(first.key, "app first")
        XCTAssertNotNil(first.weigh, "small talk")
        XCTAssertEqual(NoticingRules.due([s], played: [], rows: firstOnly, now: now(s.at), roll: 0, speak: { _ in false }), .nothing)
    }

    /// The limits: six a Boop day, twenty minutes apart, a line once a
    /// Boop day; never on Quiet, nor on a call or while you speak, open or
    /// seen this moment.
    func testTheLimits() {
        let burst = [signal("mail", recent: 3, seq: 50)]
        let six = (0..<6).map { played("rain started", "r\($0)", at: dawn + Int64($0) * 30 * minute) }
        XCTAssertEqual(due(burst, played: Array(six.prefix(5))), "plays mail burst: 3 messages, just now!")
        XCTAssertEqual(due(burst, played: six), "held mail burst: 6 today already")
        let yesterday = six.map { played($0.key, $0.row, at: $0.at - 24 * 60 * minute) }
        XCTAssertEqual(due(burst, played: yesterday), "plays mail burst: 3 messages, just now!", "yesterday's don't count")
        XCTAssertEqual(due(burst, played: [played("rain started", "r", at: afternoon - 19 * minute)]), "held mail burst: one played 19 min ago")
        XCTAssertEqual(due(burst, played: [played("rain started", "r", at: afternoon - 20 * minute)]), "plays mail burst: 3 messages, just now!")
        XCTAssertEqual(due(burst, played: [played("mail burst", "{n} messages, just now!", at: dawn)]),
                       "plays mail burst: someone really wants you", "a line once a day")
        XCTAssertEqual(due(burst, played: [played("mail burst", "{n} messages, just now!", at: dawn),
                                           played("mail burst", "someone really wants you", at: dawn + minute)]), "nothing")
        var n = now()
        n.quiet = true
        XCTAssertEqual(due(burst, now: n), "held mail burst: Talk is quiet")
        n = now()
        n.open = ["on_call": .init(since: dawn)]
        XCTAssertEqual(due(burst, now: n), "held mail burst: you're on a call or speaking")
        n.open = ["speaking": .init(since: dawn)]
        XCTAssertEqual(due(burst, now: n), "held mail burst: you're on a call or speaking")
        n.open = ["music": .init(since: dawn)]
        XCTAssertEqual(due(burst, now: n), "plays mail burst: 3 messages, just now!", "music isn't a call")
        let many = [signal("mail", today: 16, seq: 60)]
        let rows = TaggedLine.parse("- [noticing mail many] busy day\n- [noticing mail many] so much mail")
        XCTAssertEqual(NoticingRules.due(many, played: [played("mail many", "busy day", at: dawn)], rows: rows, now: now(), roll: 0),
                       .nothing, "the day's patterns once a day")
    }

    /// How long you've been at something is a break reminder: one a day,
    /// whatever it's about, in a line that rests for days, and never a
    /// reason for the news to wait.
    func testABreakReminder() {
        let long = open("stretch", for: 70 * minute), longer = open("stretch", for: 4 * 60 * minute)
        let rows = TaggedLine.parse("- [noticing stretch long] up, up\n- [noticing stretch long] wiggle\n- [noticing stretch longer] still going?\n- [noticing mail burst] mail!")
        let reminded = played("stretch long", "up, up", at: afternoon - 5 * minute, kind: .reminder)
        XCTAssertEqual(due([longer], rows: rows), "plays stretch longer: still going?")
        XCTAssertEqual(due([longer], played: [reminded], rows: rows), "nothing", "one a day")
        XCTAssertEqual(due([signal("mail", recent: 3, seq: 50)], played: [reminded], rows: rows), "plays mail burst: mail!", "news doesn't wait for it")
        XCTAssertEqual(due([longer], played: [played("mail burst", "mail!", at: afternoon - 5 * minute)], rows: rows),
                       "held stretch longer: one played 5 min ago", "it waits for the news")
        for (rested, plays) in [("up, up", "plays stretch long: wiggle"), ("wiggle", "plays stretch long: up, up")] {
            var n = now()
            n.rested = [rested]
            XCTAssertEqual(due([long], now: n, rows: rows), plays, "its line rests")
        }
        XCTAssertEqual(NoticingRules.reminderRestDays, 5)
        XCTAssertTrue(NoticingRules.reminds("stretch longer"))
        XCTAssertFalse(NoticingRules.reminds("rain started"))
    }

    /// A line of the writer's is Boop just speaking: a noticing waits
    /// `spokeHoldMs` after it, as after an alert's card, never `everyMs`,
    /// so musings every 12 minutes never starve the noticings; and the
    /// writer's lines spend none of the six.
    func testTheWritersLineHoldsTheNoticingsAWhile() {
        let burst = [signal("mail", recent: 3, seq: 50)]
        let writer = { (at: Int64) in NoticingRules.Played(key: "", row: "", at: at, kind: .writer) }
        XCTAssertEqual(NoticingRules.spokeHoldMs, 5 * minute)
        XCTAssertEqual(due(burst, played: [writer(afternoon - 2 * minute)]), "held mail burst: Boop spoke 2 min ago")
        XCTAssertEqual(due(burst, played: [writer(afternoon - 5 * minute)]), "plays mail burst: 3 messages, just now!",
                       "five minutes on: no twenty minutes")
        let musings = (1...4).map { writer(afternoon - Int64($0) * 12 * minute + 5 * minute) }
        XCTAssertEqual(due(burst, played: musings), "plays mail burst: 3 messages, just now!", "musings every 12 minutes")
        let rain = [signal("rain", .start, seq: 51)]
        XCTAssertEqual(due(rain, played: [writer(afternoon - 3 * minute)], rows: TaggedLine.parse("- [noticing rain started] rain!")),
                       "held rain started: Boop spoke 3 min ago", "news right away waits for a line of the writer's too")
        let noticing = NoticingRules.Played(key: "stretch long", row: "r", at: afternoon - 10 * minute)
        XCTAssertEqual(due(burst, played: [noticing, writer(afternoon - 8 * minute)]), "held mail burst: one played 10 min ago",
                       "a noticing still starts the twenty minutes")
        let many = (0..<8).map { writer(dawn + Int64($0) * 30 * minute) }
        XCTAssertEqual(due(burst, played: many), "plays mail burst: 3 messages, just now!", "none of the six")
        let log = Transcript.log()
        _ = log.append(Event.did("hm", for: nil, action: "mind", by: "mind", at: 1000), now: 1000)
        XCTAssertEqual(NoticingRules.played(log.view(now: 2000)), [writer(1000)])
        // A silence the writer chose said nothing: it holds nothing.
        _ = log.append(Event.did("", for: nil, action: Feelings.Speaking.silence, by: "mind", at: 1500), now: 1500)
        XCTAssertEqual(NoticingRules.played(log.view(now: 2000)), [writer(1000)])
    }

    /// In one voice the speaking head alone spaces the noticings: no "Boop
    /// just spoke" hold, no twenty minutes and no say-or-keep. With no words
    /// from the head, news plays its reflex, twenty minutes apart, and
    /// small talk waits. The day's budgets stay as ceilings.
    func testInOneVoiceTheSpeakingHeadSpacesThem() {
        let burst = [signal("mail", recent: 3, seq: 50)]
        let writer = NoticingRules.Played(at: afternoon - 2 * minute, kind: .writer)
        let alert = NoticingRules.Played(key: "calendar_alert asked", at: afternoon - 1 * minute, kind: .asked)
        let noticing = NoticingRules.Played(key: "stretch long", row: "r", at: afternoon - 10 * minute)
        var asked: [Feelings.Speaking.Kind] = []
        var head: String? = nil
        var voice = now()
        voice.words = { asked.append($0.wordsKind); return head }
        XCTAssertEqual(due(burst, played: [writer]), "held mail burst: Boop spoke 2 min ago", "off one voice, as before")
        XCTAssertEqual(due(burst, played: [alert]), "held mail burst: your alert showed 1 min ago")
        XCTAssertEqual(due(burst, played: [noticing]), "held mail burst: one played 10 min ago")
        XCTAssertTrue(asked.isEmpty, "off one voice the head isn't asked here")
        XCTAssertEqual(due(burst, played: [writer], now: voice), "plays mail burst: 3 messages, just now!")
        XCTAssertEqual(due(burst, played: [alert], now: voice), "plays mail burst: 3 messages, just now!")
        XCTAssertEqual(due(burst, played: [noticing], now: voice), "plays mail burst: 3 messages, just now!", "no twenty minutes")
        XCTAssertEqual(asked, [.muse, .muse, .muse], "news is a musing's worth")
        head = "no words for it now"
        XCTAssertEqual(due(burst, played: [writer], now: voice), "plays mail burst: its reflex", "the head is quiet: no words")
        XCTAssertEqual(due(burst, played: [noticing], now: voice), "held mail burst: no words for it now, and one played 10 min ago")
        let start = [signal("app", .start, facts: ["category": "video"], seq: 9)], show = TaggedLine.parse("- [noticing app first video] ooh, a show")
        XCTAssertEqual(due(start, now: voice, rows: show), "held app first: no words for it now", "small talk has no reflex")
        let six = (0..<NoticingRules.perDay).map { NoticingRules.Played(key: "rain started", row: "r\($0)", at: dawn + Int64($0) * minute) }
        head = nil
        asked = []
        XCTAssertEqual(due(burst, played: six, now: voice), "held mail burst: \(NoticingRules.perDay) today already", "the six stay a ceiling")
        XCTAssertTrue(asked.isEmpty, "a ceiling holds it before the head is asked")
        // Small talk: the head is asked of the routine, and the feelings'
        // say-or-keep isn't asked at all.
        let rows = TaggedLine.parse("- [noticing app first video] ooh, a show")
        let video = [signal("app", .start, facts: ["category": "video"], seq: 9)]
        var kept = 0
        XCTAssertEqual(self.due(video, now: voice, rows: rows) { _ in kept += 1; return false }, "plays app first (small): ooh, a show")
        XCTAssertEqual(kept, 0)
        XCTAssertEqual(asked, [.routine])
        let three = (0..<NoticingRules.smallPerDay).map { i in
            NoticingRules.Played(key: "app first", row: "s\(i)", at: dawn + Int64(i) * minute, kind: .small)
        }
        XCTAssertEqual(self.due(video, played: three, now: voice, rows: rows), "held app first: \(NoticingRules.smallPerDay) small ones today already")
    }

    /// Small talk (a first, a start, an end, an arrival) comes after
    /// everything else seen, and only it is weighed by the brain: one it
    /// keeps keeps its whole signal, never falling to `started`. It has a
    /// budget of its own, apart from the six, and starts no wait for news
    /// that's news only right away: a busy morning of firsts still lets
    /// an hour of work and rain starting play.
    func testSmallTalkNeverCrowdsOutTheRest() throws {
        let rows = TaggedLine.parse("""
            - [noticing app first video] ooh, a show
            - [noticing app started] new app
            - [noticing stretch long] an hour, no break
            - [noticing rain started] rain!
            """)
        var asked: [NoticingRules.Noticing] = []
        func due(_ seen: [NoticingRules.Seen], played: [NoticingRules.Played] = [], at: Int64 = afternoon, says: Bool = true) -> String {
            self.due(seen, played: played, now: now(at), rows: rows) { asked.append($0); return says }
        }
        let video = signal("app", .start, facts: ["category": "video"], seq: 9)
        let stretch = open("stretch", for: 70 * minute)
        XCTAssertEqual(due([video, stretch]), "plays stretch long: an hour, no break", "small talk last, after what's open")
        XCTAssertTrue(asked.isEmpty, "the brain weighs small talk alone")
        XCTAssertEqual(due([video]), "plays app first (small): ooh, a show")
        XCTAssertEqual(due([video], says: false), "nothing", "kept whole: no `started` after a kept `first`")
        // What it's weighed by.
        let small = { (at: Int64) in NoticingRules.Played(key: "app first", row: "x\(at)", at: at, kind: .small) }
        asked = []
        _ = due([video], played: [small(afternoon - 30 * minute)])
        let w = try XCTUnwrap(asked.first?.weigh)
        XCTAssertEqual(w, NoticingRules.Weigh(saidToday: 1, sinceLastMs: 30 * minute, sameToday: 1), "a first is the first of the same")
        asked = []
        _ = due([signal("app", .start, facts: ["category": "video"], today: 4, seq: 11)])
        XCTAssertEqual(asked.first?.weigh?.sameToday, 4, "the same report with the same facts, not every app")
        // A morning of small talk: its own budget is spent...
        let morning = [small(dawn + 4 * 60 * minute), small(dawn + 4 * 60 * minute + 25 * minute), small(afternoon - 5 * minute)]
        XCTAssertEqual(due([video], played: morning), "held app first: 3 small ones today already")
        // ...and the rest still play: news right away at once, the rest
        // once the twenty minutes are up.
        XCTAssertEqual(due([signal("rain", .start, seq: 10)], played: morning), "plays rain started: rain!")
        XCTAssertEqual(due([stretch], played: morning), "held stretch long: one played 5 min ago")
        XCTAssertEqual(due([stretch], played: morning, at: afternoon + 15 * minute), "plays stretch long: an hour, no break")
        let six = (0..<6).map { NoticingRules.Played(key: "app first", row: "y\($0)", at: dawn + Int64($0) * 30 * minute, kind: .small) }
        XCTAssertEqual(due([stretch], played: six), "plays stretch long: an hour, no break",
                       "small talk counts against its own budget, not the six")
    }

    /// The mirror: the rest never crowds out small talk. Once the six are
    /// spent, what they hold back waits while small talk, on a budget of
    /// its own, still plays; it's the outcome only when no small talk
    /// does. Small talk is a small signal's alone: hot out, medium, is
    /// noticed as the rest are, under the six.
    func testTheRestNeverCrowdsOutSmallTalk() {
        let rows = TaggedLine.parse("""
            - [noticing app first video] ooh, a show
            - [noticing stretch long] an hour, no break
            - [noticing hot started] toasty
            """)
        func due(_ seen: [NoticingRules.Seen], played: [NoticingRules.Played] = [], says: Bool = true) -> String {
            self.due(seen, played: played, rows: rows) { _ in says }
        }
        let six = (0..<6).map { played("rain started", "r\($0)", at: dawn + Int64($0) * 30 * minute) }
        let video = signal("app", .start, facts: ["category": "video"], seq: 9)
        let stretch = open("stretch", for: 70 * minute)
        XCTAssertEqual(due([stretch, video], played: six), "plays app first (small): ooh, a show", "the six spent hold the hour, not small talk")
        XCTAssertEqual(due([stretch, video], played: six, says: false), "held stretch long: 6 today already",
                       "no small talk plays: what the six held is the outcome")
        XCTAssertEqual(due([stretch], played: six), "held stretch long: 6 today already")
        XCTAssertEqual(due([stretch, video]), "plays stretch long: an hour, no break", "with room, the rest still comes first")
        let hot = signal("hot", .start, seq: 12)
        XCTAssertEqual(due([hot], says: false), "plays hot started: toasty", "medium: always said, never weighed")
        XCTAssertEqual(due([hot], played: six), "held hot started: 6 today already", "and under the six")
    }

    /// Three days replayed (`Feel`), each through the feelings: a quiet
    /// day of your own work, the same with an agent busy most of it, and a
    /// day of many switches. Small talk lands in a band per day: two or
    /// three on a quiet day, no more on an agent day, and never over its
    /// budget, which every one said reaches. The same each replay, and the
    /// rest of the day's noticings still play.
    func testTheReplayKeepsSmallTalkToItsRate() throws {
        let h = 60 * minute
        /// A day from 9:00: each app in front from its minute, a check-in
        /// every 25 minutes, and an agent's turns open over `busy`.
        func day(_ apps: [(at: Int64, category: String)], busy: [(from: Int64, to: Int64)] = []) throws -> URL {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("boop-feel-test-\(UUID().uuidString)")
            let log = Transcript.log(folder: dir, time: utc)
            let nine = dawn + 4 * h
            var events: [Event] = []
            var was: String?
            for (i, app) in apps.enumerated() {
                let at = nine + app.at + Int64(i)
                if let was { events.append(try XCTUnwrap(Signal.Report("app", phase: .end, facts: ["category": .string(was)])).event(at: at)) }
                events.append(try XCTUnwrap(Signal.Report("app", phase: .start, facts: ["category": .string(app.category)])).event(at: at))
                was = app.category
            }
            for turn in busy {
                events.append(Event(at: nine + turn.from, source: .claude, type: .turn, phase: .start, specificType: "UserPromptSubmit", session: "s1"))
                events.append(Event(at: nine + turn.to, source: .claude, type: .turn, phase: .end, specificType: "Stop", session: "s1"))
            }
            for k in 0..<22 { events.append(checkInEvent(at: nine + Int64(k) * 25 * minute + 2 * minute)) }
            events.append(try XCTUnwrap(Signal.Report("rain", phase: .end)).event(at: nine + 8 * h + 10 * minute))
            for e in events.sorted(by: { $0.at < $1.at }) { _ = log.append(e, now: e.at) }
            return dir
        }
        let mine: [(at: Int64, category: String)] = [(0, "code"), (3 * h, "writing"), (5 * h + 30 * minute, "music"), (7 * h + 30 * minute, "chat")]
        let quiet = try day(mine)
        let agent = try day(mine, busy: [(0, 4 * h), (4 * h + 30 * minute, 8 * h + 30 * minute)])
        // An app every few minutes, round and round the day's kinds.
        let kinds = ["code", "chat", "terminal", "mail", "code", "music", "writing", "video", "code", "calendar", "social", "design"]
        let switches = try day((0..<100).map { (Int64($0) * 5 * minute + Int64($0 % 3) * minute, kinds[$0 % kinds.count]) })
        defer { for dir in [quiet, agent, switches] { try? FileManager.default.removeItem(at: dir) } }
        var rates: [String: Int] = [:]
        for (name, dir, band) in [("quiet", quiet, 2...3), ("agent", agent, 0...1), ("switches", switches, 1...3)] {
            let first = try Feel.run(transcript: dir, steering: RuntimeTests.steering, time: utc)
            XCTAssertLessThanOrEqual(first.everyOne.filter(\.small).count, NoticingRules.smallPerDay, "\(name): every one said, its budget at most")
            let said = first.weighed.filter(\.small).count
            rates[name] = said
            XCTAssertTrue(band.contains(said), "\(name): \(said) small talk, not in \(band)")
            XCTAssertTrue(first.weighed.contains { $0.key == "rain ended" }, "\(name): the rest still play")
            let again = try Feel.run(transcript: dir, steering: RuntimeTests.steering, time: utc)
            XCTAssertEqual(again.weighed.map(\.key), first.weighed.map(\.key), "\(name): a replay answers the same")
            XCTAssertEqual(again.kept.map(\.at), first.kept.map(\.at))
        }
        XCTAssertLessThan(rates["agent"] ?? 0, rates["quiet"] ?? 0, "an agent at work: quieter")
    }

    /// The face as the mood colours it: a sad Boop isn't mischievous.
    func testTheMoodColoursTheFace() throws {
        var n = now()
        n.mood = "sad"
        let rows = TaggedLine.parse("- [noticing app again] scrolling again, huh")
        let s = signal("app", .start, sort: .distraction, facts: ["category": "social"], hour: 3)
        n.open = ["app": .init(since: s.at, facts: s.facts)]
        guard case .plays(let noticing) = NoticingRules.due([s], played: [], rows: rows, now: n, roll: 0) else {
            XCTFail("plays")
            return
        }
        XCTAssertEqual(noticing.face, "sad")
        XCTAssertEqual(noticing.clip, "think-peek")
    }

    // MARK: What it looks at

    /// At a prompt signal, that signal alone; at another, nothing; at a
    /// check-in, the last half hour's other signals newest first, then the
    /// open conditions, then the day of each arrival whose source runs.
    func testWhatItLooksAt() throws {
        let log = Transcript.log(time: utc)
        func add(_ r: Signal.Report?, at: Int64) throws -> Event { try self.add(r, at: at, to: log) }
        let old = try add(Signal.Report("mail"), at: afternoon - 40 * minute)
        let first = try add(Signal.Report("mail"), at: afternoon - 20 * minute)
        let rain = try add(Signal.Report("rain", phase: .start), at: afternoon - 15 * minute)
        let second = try add(Signal.Report("mail"), at: afternoon - 10 * minute)
        let view = log.view(now: afternoon)
        let checkIn = checkInEvent(at: afternoon)
        let open: [String: OpenConditions.Open] = ["app": .init(since: afternoon - 90 * minute, facts: ["category": "code"])]
        let seen = NoticingRules.seen(at: checkIn, log: view, open: open, running: [BadgesSource.name: afternoon - 5 * 60 * minute],
                                  time: utc)
        XCTAssertEqual(seen.map(\.kind), [.signal(seq: second.seq), .signal(seq: first.seq), .open(since: afternoon - 90 * minute),
                                          .day(ranMs: 5 * 60 * minute)])
        let early = NoticingRules.seen(at: checkIn, log: view, open: [:], running: [BadgesSource.name: dawn - 60 * minute], time: utc)
        XCTAssertEqual(early.last?.kind, .day(ranMs: 9 * 60 * minute), "today's part only")
        XCTAssertFalse(seen.map(\.kind).contains(.signal(seq: old.seq)), "older than half an hour")
        XCTAssertFalse(seen.map(\.kind).contains(.signal(seq: rain.seq)), "a start only while it's on")
        XCTAssertEqual(seen[1].derived.today, 2)
        XCTAssertEqual(seen[2].facts, ["category": "code"])
        XCTAssertEqual(NoticingRules.seen(at: checkIn, log: view, open: [:], running: [:], time: utc).count, 2, "no source runs: no day")
        XCTAssertEqual(NoticingRules.seen(at: rain, log: view, open: ["rain": .init(since: rain.at)], running: [:], time: utc).map(\.kind),
                       [.signal(seq: rain.seq)])
        XCTAssertEqual(NoticingRules.seen(at: first, log: view, open: open, running: [:], time: utc), [], "another waits")
        let derived = NoticingRules.seen(at: checkIn, log: view, open: [:], running: [:], time: utc, derived: { _, _ in
            var d = Derived.Facts()
            d.today = 42
            return d
        })
        XCTAssertEqual(derived.map(\.derived.today), [42, 42], "the view's derived facts, given")
    }

    /// At a check-in, what's news only right away is looked at again
    /// while it still is: a start while it's on, under 15 minutes old;
    /// an end under 10. Fresh then, whatever check-in came between.
    func testAPromptSignalStaysNewsAWhile() throws {
        let log = Transcript.log(time: utc)
        func add(_ r: Signal.Report?, at: Int64) throws -> Event { try self.add(r, at: at, to: log) }
        let rain = try add(Signal.Report("rain", phase: .start), at: afternoon - 14 * minute)
        let snow = try add(Signal.Report("snow", phase: .end), at: afternoon - 9 * minute)
        let checkIn = checkInEvent(at: afternoon)
        func kinds(at: Int64, open: [String: OpenConditions.Open]) -> [NoticingRules.Seen.Kind] {
            let e = checkInEvent(at: at)
            return NoticingRules.seen(at: e, log: log.view(now: at), open: open, running: [:], time: utc).map(\.kind)
        }
        let on: [String: OpenConditions.Open] = ["rain": .init(since: rain.at)]
        XCTAssertEqual(kinds(at: afternoon, open: on), [.signal(seq: snow.seq), .signal(seq: rain.seq), .open(since: rain.at)])
        XCTAssertEqual(kinds(at: afternoon, open: [:]), [.signal(seq: snow.seq)], "a start only while it's on")
        XCTAssertEqual(kinds(at: afternoon + 2 * minute, open: on), [.open(since: rain.at)], "past their time")
        let seen = NoticingRules.seen(at: checkIn, log: log.view(now: afternoon), open: on, running: [:], time: utc)
        XCTAssertEqual(patterns(seen[1], after: snow.seq), ["first", "started"], "fresh after a check-in between")
    }

    /// The view works a signal's derived facts out once, by its seq: its
    /// line's and a noticing's are the same, with the log before it or
    /// with it in.
    func testTheViewWorksDerivedFactsOutOnce() throws {
        let log = Transcript.log(time: utc)
        let view = TranscriptView()
        view.time = utc
        var mails: [Event] = []
        for k in 0..<3 {
            let at = afternoon + Int64(k) * minute
            let e = log.append(try XCTUnwrap(Signal.Report("mail")).event(at: at), now: at)
            // As the harness reads it: with its seq, from the log before it.
            let line = view.line(e, log.view(before: e))
            mails.append(e)
            XCTAssertEqual(line?.facts[Derived.countRecent], .int(Int64(k + 1)))
        }
        let after = log.view(now: afternoon + 5 * minute)
        XCTAssertEqual(view.derivedFacts.count, 3, "one each, from their lines")
        for e in mails { XCTAssertEqual(view.derived(e, after), Derived.facts(e, after, time: utc)) }
        XCTAssertEqual(view.derivedFacts.count, 3)
    }

    /// What it noticed, as the narration says it, and short for the board.
    func testWhatItNoticed() {
        XCTAssertEqual(NoticingRules.short(.burst, signal("mail", today: 4, recent: 3)), "mail: 3 in 10 min")
        XCTAssertEqual(NoticingRules.short(.many, signal("mail", today: 15)), "mail: 15 today")
        XCTAssertEqual(NoticingRules.short(.again, signal("app", .start, sort: .distraction, facts: ["category": "social"], hour: 3)),
                       "social: 3 in 1 h")
        XCTAssertEqual(NoticingRules.short(.started, signal("rain", .start)), "it started raining")
        XCTAssertEqual(NoticingRules.short(.ended, signal("rain", .end)), "the rain stopped")
        XCTAssertEqual(NoticingRules.short(.ended, signal("stretch", .end)), "stretch ended")
        XCTAssertEqual(NoticingRules.short(.ended, signal("rain", .end)), "the rain stopped")
        XCTAssertEqual(NoticingRules.short(.long, open("focus", for: 75 * minute, facts: ["category": "code"])), "code for 1 h")
        XCTAssertEqual(NoticingRules.short(.quiet, NoticingRules.Seen(.day(ranMs: 0), name: "mail", phase: nil,
                                                              labels: Signal.catalog["mail"]!.entry.labels(nil)!, at: afternoon)),
                       "no mail today")
        XCTAssertEqual(NoticingRules.what(signal("mail", today: 4, recent: 3), name: "Boop"), "Mail arrived: 4 today, 3 in the last 10 minutes.")
        XCTAssertEqual(NoticingRules.what(open("focus", for: 75 * minute, facts: ["category": "code"]), name: "Boop"),
                       "You settled into code 75 minutes ago.")
        XCTAssertEqual(Narration.noticing("You settled into code 75 minutes ago.", name: "Boop"), "Boop noticed you settled into code 75 minutes ago.")
    }

    // MARK: The Moment

    /// A noticing plays as the rules' Moment: small, its face and clip,
    /// its line held low, its narration, and its facts for the limits; at a
    /// working check-in before a beat or a whim, and at an idle one before
    /// the brain's pick.
    func testANoticingIsTheRulesMoment() throws {
        var sent: [Moment] = []
        let react = MomentOutput(queue: { m, _ in sent.append(m) }, blocked: { nil }, speaks: { true },
                                 idleBeat: { _, _, _ in [] }, moodFace: { _ in "calm" })
        let line = NoticingRules.Line(row: "{n} messages, just now!", text: "3 messages, just now!", take: nil)
        let n = NoticingRules.Noticing(report: "mail", pattern: .burst, face: "surprised", clip: "look-around", line: line,
                                   what: "Mail arrived: 3 today, 3 in the last 10 minutes.", short: "mail: 3 in 10 min")
        var due: NoticingRules.Noticing? = n
        react.noticing = { _, _ in due }
        react.whim = { _, _ in Whims.whim("stretch") }
        let log = Transcript.log().view(now: 1000)
        let working = Event(at: 1000, source: .clock, type: .checkIn, specificType: "working")
        let ruled = try XCTUnwrap(react.ruled(working, facts: ["check_in": 1], log: log))
        XCTAssertEqual(ruled.noticing, n, "before the whim")
        let result = react.play(ruled, about: working, log: log)
        let m = try XCTUnwrap(sent.last)
        XCTAssertEqual(m.mood, "surprised")
        XCTAssertEqual(m.clip, "look-around")
        XCTAssertEqual(m.loops, 1, "small")
        XCTAssertEqual(m.sign, "3 messages, just now!")
        XCTAssertTrue(m.low)
        XCTAssertEqual(m.reason, "mail: 3 in 10 min", "the cause by the line on the board")
        XCTAssertEqual(result?.facts["noticing"], "mail burst")
        XCTAssertEqual(result?.facts["noticing_line"], "{n} messages, just now!")
        XCTAssertEqual(result?.facts["clip"], "look-around")
        XCTAssertEqual(result?.facts["reason"], "Boop is surprised. Boop noticed mail arrived: 3 today, 3 in the last 10 minutes.")
        let message = result?.message ?? ""
        XCTAssertTrue(message.contains(": it noticed mail arrived: 3 today, 3 in the last 10 minutes"), message)
        // With no words now, the reflex alone, and its line isn't spent.
        due?.thought.speaks = false
        let alone = react.play(try XCTUnwrap(react.ruled(working, facts: ["check_in": 1], log: log)), about: working, log: log)
        XCTAssertEqual(sent.last?.args.json, #"{"reason":"mail: 3 in 10 min","clip":"look-around","say":{},"mood":"surprised","loops":1}"#)
        XCTAssertEqual(alone?.facts["noticing"], "mail burst")
        XCTAssertNil(alone?.facts["noticing_line"])
        due = n
        // At an idle check-in, first.
        let idle = checkInEvent(at: 2000)
        _ = react.run(["react.face": Answer(choice: "none")], now: idle, log: log)
        XCTAssertEqual(sent.last?.sign, "3 messages, just now!")
        // A signal: the rules' Moment only when one is due.
        let mail = try XCTUnwrap(Signal.Report("mail")).event(at: 3000)
        XCTAssertNotNil(react.ruled(mail, facts: [:], log: log))
        due = nil
        XCTAssertNil(react.ruled(mail, facts: [:], log: log))
        XCTAssertEqual(react.ruled(working, facts: ["check_in": 1], log: log)?.whim?.id, "stretch", "none due: the whim")
    }

    /// Small talk is routine: its sentence is said only as the routine
    /// moments' rule allows (`Asides.routineSays`), and once said starts
    /// their rest. News (a burst) speaks by the day's fade alone.
    func testSmallTalkIsRoutine() throws {
        var sent: [Moment] = []
        let react = MomentOutput(queue: { m, _ in sent.append(m) }, blocked: { nil }, speaks: { true },
                                 idleBeat: { _, _, _ in [] }, moodFace: { _ in "calm" })
        let take = "noticing.app-first-design-1"
        let faces = ["curious", "happy", "excited", "surprised", "pleased", "calm", "mischievous", "affectionate", "amused"]
        let face = try XCTUnwrap(faces.first { face in Voice.recordings(.sentence, meaning: take, in: .active).contains { $0.moods.contains(face) } }, "a recorded face")
        let line = NoticingRules.Line(row: "ooh, design time", text: "ooh, design time", take: take)
        var n = NoticingRules.Noticing(report: "app", pattern: .first, face: face, clip: "look-around", line: line,
                                   what: "You switched to design.", weigh: NoticingRules.Weigh())
        react.noticing = { _, _ in n }
        let log = Transcript.log().view(now: 0)
        // A seq the day's fade lets speak, so only the routine rule decides.
        func checkIn(_ at: Int64) -> Event {
            var e = checkInEvent(at: at)
            e.seq = (1...500).first { Remarks.speaks(spokenToday: 0, seq: $0) } ?? 1
            return e
        }
        let first = checkIn(afternoon)
        let ruled = try XCTUnwrap(react.ruled(first, facts: [:], log: log))
        XCTAssertEqual(ruled.sentence, take)
        let result = react.play(ruled, about: first, log: log)
        XCTAssertEqual(result?.facts[MomentOutput.routineSaidFact], true, "said: the rest starts")
        XCTAssertNil(react.ruled(checkIn(afternoon + 10 * minute), facts: [:], log: log)?.sentence, "small talk rests")
        XCTAssertEqual(react.ruled(checkIn(afternoon + 31 * minute), facts: [:], log: log)?.sentence, take, "rested")
        n.weigh = nil
        XCTAssertEqual(react.ruled(checkIn(afternoon + 10 * minute), facts: [:], log: log)?.sentence, take, "news speaks")
    }

    // MARK: The runtime

    var dir: URL!

    override func setUpWithError() throws { try makeDir("noticings") }
    override func tearDownWithError() throws { removeDir() }

    /// In the runtime: a prompt signal plays its noticing at once, another
    /// waits for a check-in (a working one here, which comes every
    /// few minutes while an agent works). A burst the limits held back
    /// plays once they allow it; one older than a check-in that held
    /// nothing back is stale and never plays.
    func testTheRuntimeNoticesAPromptSignalAtOnceAndTheRestAtACheckIn() throws {
        let clock = VirtualClock(afternoon)
        let runtime = try makeRuntime(clock: clock)
        func hook(_ name: String) {
            runtime.home.sync {
                runtime.hook(HookLine(agent: "claude", hook: name, session: "s1", cwd: "/tmp/proj", tool: "Edit", toolUseID: "e",
                                      ts: clock.now), received: clock.now)
            }
        }
        dev(runtime, #"{"dev":"presence","idle_ms":0,"key_idle_ms":0}"#)
        hook("UserPromptSubmit")
        for _ in 0..<2 { dev(runtime, #"{"dev":"advance","ms":61000}"#) }
        dev(runtime, #"{"dev":"signal","name":"rain","phase":"start"}"#)
        XCTAssertEqual(noticings(runtime, clock), ["rain started"], "prompt: at once")
        dev(runtime, #"{"dev":"advance","ms":30000}"#)
        for _ in 0..<3 { dev(runtime, #"{"dev":"signal","name":"mail"}"#) }
        XCTAssertEqual(noticings(runtime, clock), ["rain started"], "mail waits")
        // The agent works on. The working check-ins inside the twenty
        // minutes hold the burst back; past them it's stale.
        func work(minutes: Int) {
            for _ in 0..<minutes {
                hook("PreToolUse")
                dev(runtime, #"{"dev":"advance","ms":60000}"#)
                hook("PostToolUse")
                dev(runtime, #"{"dev":"presence","idle_ms":0,"key_idle_ms":0}"#)
            }
        }
        work(minutes: 30)
        XCTAssertEqual(noticings(runtime, clock), ["rain started", "mail burst"],
                       "the check-ins that held it back kept it fresh: it plays at the first the limits allow")
        let burst = try XCTUnwrap(logged(runtime, clock) { $0.kind == Event.did && $0["noticing"]?.string == "mail burst" }.last)
        XCTAssertGreaterThanOrEqual(burst.at - afternoon, 2 * minute + NoticingRules.everyMs)
        // Small talk comes last: a new burst beats the game you switched
        // to after it.
        work(minutes: 21)
        for _ in 0..<3 { dev(runtime, #"{"dev":"signal","name":"mail"}"#) }
        dev(runtime, #"{"dev":"signal","name":"app","phase":"start","facts":{"category":"game"}}"#)
        work(minutes: 10)
        XCTAssertEqual(noticings(runtime, clock), ["rain started", "mail burst", "mail burst"])
    }

    /// What's news only right away and couldn't play as it came isn't
    /// lost. Rain starting 20 seconds after a working check-in's face
    /// plays at once: that face is the check-ins' own rhythm. Rain
    /// stopping inside the twenty minutes after a noticing is held back,
    /// with a line in boop.log saying why, and plays at the first
    /// working check-in the limits allow, while it's still news.
    func testAPromptSignalHeldBackIsNotLost() throws {
        let clock = VirtualClock(afternoon)
        let lines = Lines()
        let runtime = try makeRuntime(clock: clock, log: lines)
        func hook(_ name: String) {
            runtime.home.sync {
                runtime.hook(HookLine(agent: "claude", hook: name, session: "s1", cwd: "/tmp/proj", tool: "Edit", toolUseID: "e",
                                      ts: clock.now), received: clock.now)
            }
        }
        func work(seconds: Int) {
            for _ in 0..<(seconds / 10) {
                hook("PreToolUse")
                dev(runtime, #"{"dev":"advance","ms":10000}"#)
                hook("PostToolUse")
                dev(runtime, #"{"dev":"presence","idle_ms":0,"key_idle_ms":0}"#)
            }
        }
        func faces() -> [Event] { logged(runtime, clock) { $0.kind == Event.did && $0[MomentOutput.checkInFaceFact] != nil } }
        dev(runtime, #"{"dev":"presence","idle_ms":0,"key_idle_ms":0}"#)
        hook("UserPromptSubmit")
        for _ in 0..<60 where faces().isEmpty { work(seconds: 10) }
        let face = try XCTUnwrap(faces().last, "a working check-in's face")
        dev(runtime, #"{"dev":"advance","ms":\#(face.at + 20000 - clock.now)}"#)
        dev(runtime, #"{"dev":"signal","name":"rain","phase":"start"}"#)
        XCTAssertEqual(noticings(runtime, clock), ["rain started"], "at once")
        work(seconds: 19 * 60)
        dev(runtime, #"{"dev":"signal","name":"rain","phase":"end"}"#)
        XCTAssertEqual(noticings(runtime, clock), ["rain started"], "held back")
        XCTAssertTrue(lines.all.contains { $0.hasPrefix("noticing: rain ended held back, one played 19 min ago") }, "\(lines.all)")
        work(seconds: 10 * 60)
        XCTAssertEqual(noticings(runtime, clock), ["rain started", "rain ended"], "at a check-in, still news")
    }

    /// A noticing held back at check-in after check-in is logged once
    /// while the same one stays held, though its reason's minutes change.
    func testAHeldNoticingIsLoggedOnce() throws {
        let clock = VirtualClock(afternoon)
        let lines = Lines()
        let runtime = try makeRuntime(clock: clock, log: lines)
        func hook(_ name: String) {
            runtime.home.sync {
                runtime.hook(HookLine(agent: "claude", hook: name, session: "s1", cwd: "/tmp/proj", tool: "Edit", toolUseID: "e",
                                      ts: clock.now), received: clock.now)
            }
        }
        func work(seconds: Int) {
            for _ in 0..<(seconds / 10) {
                hook("PreToolUse")
                dev(runtime, #"{"dev":"advance","ms":10000}"#)
                hook("PostToolUse")
                dev(runtime, #"{"dev":"presence","idle_ms":0,"key_idle_ms":0}"#)
            }
        }
        dev(runtime, #"{"dev":"presence","idle_ms":0,"key_idle_ms":0}"#)
        hook("UserPromptSubmit")
        work(seconds: 60)
        dev(runtime, #"{"dev":"signal","name":"rain","phase":"start"}"#)
        work(seconds: 60)
        XCTAssertEqual(noticings(runtime, clock), ["rain started"])
        for _ in 0..<3 { dev(runtime, #"{"dev":"signal","name":"mail"}"#) }
        work(seconds: 18 * 60)
        let held = lines.all.filter { $0.hasPrefix("noticing: mail burst held back, one played") }
        XCTAssertEqual(held.count, 1, "\(lines.all.filter { $0.hasPrefix("noticing:") })")
    }

    /// At an idle check-in too: with no agent working, a burst plays at
    /// the next idle check-in, first, before the brain's beat or a whim.
    func testAnIdleCheckInPlaysAHeldNoticing() throws {
        let clock = VirtualClock(afternoon)
        // The rules answer, as at every real launch: an idle check-in is a pass.
        let runtime = try makeRuntime(clock: clock, rules: true)
        try runtime.start()
        defer { runtime.stop() }
        runtime.home.sync {}
        dev(runtime, #"{"dev":"presence","idle_ms":0,"key_idle_ms":0}"#)
        for hook in ["UserPromptSubmit", "Stop"] {
            runtime.home.sync {
                runtime.hook(HookLine(agent: "claude", hook: hook, session: "s1", cwd: "/tmp/proj", ts: clock.now), received: clock.now)
            }
            dev(runtime, #"{"dev":"advance","ms":5000}"#)
        }
        // A mail every three minutes: a burst is always fresh.
        for minute in 0..<70 where noticings(runtime, clock).isEmpty {
            if minute % 3 == 0 { dev(runtime, #"{"dev":"signal","name":"mail"}"#) }
            dev(runtime, #"{"dev":"advance","ms":60000}"#)
            // The pass a check-in started, answered and carried out.
            eventually("the pass") { runtime.home.sync { runtime.harness.idle } }
        }
        let events = runtime.home.sync { runtime.harness.log.view(now: clock.now).events }
        let did = try XCTUnwrap(events.first { $0.kind == Event.did && $0["noticing"] != nil })
        XCTAssertEqual(did["noticing"]?.string, "mail burst")
        let checkIn = try XCTUnwrap(events.last { $0.seq < did.seq && $0.type == .checkIn }, "an idle check-in before it")
        XCTAssertEqual(checkIn.specificType, "check_in")
        XCTAssertEqual(checkIn.at, did.at, "played at it")
    }

    /// Back after half an hour away from an hour of work, as it starts to
    /// rain: your coming back's own Moment plays, and the rain's waits for
    /// it. The break's end is never told too: one welcome is enough.
    func testComingBackPlaysFirstAndIsWelcomedOnce() throws {
        let clock = VirtualClock(afternoon)
        let lines = Lines()
        // The rules answer, as at every real launch: coming back is a pass.
        let runtime = try makeRuntime(clock: clock, rules: true, log: lines)
        try runtime.start()
        defer { runtime.stop() }
        runtime.home.sync {}
        func minute(idle: Int64) {
            dev(runtime, #"{"dev":"presence","idle_ms":\#(idle),"key_idle_ms":\#(idle)}"#)
            dev(runtime, #"{"dev":"advance","ms":60000}"#)
            eventually("the pass") { runtime.home.sync { runtime.harness.idle } }
        }
        func hook(_ name: String) {
            runtime.home.sync {
                runtime.hook(HookLine(agent: "claude", hook: name, session: "s1", cwd: "/tmp/proj", tool: "Edit", toolUseID: "e",
                                      ts: clock.now), received: clock.now)
            }
        }
        for _ in 0..<61 { minute(idle: 0) }
        for away in 1...31 { minute(idle: Int64(away) * 60_000) }
        // A key.
        dev(runtime, #"{"dev":"presence","idle_ms":0,"key_idle_ms":0}"#)
        dev(runtime, #"{"dev":"advance","ms":1000}"#)
        dev(runtime, #"{"dev":"signal","name":"rain","phase":"start"}"#)
        eventually("the pass") { runtime.home.sync { runtime.harness.idle } }
        let back = try XCTUnwrap(logged(runtime, clock) { $0.kind == "presence_end" }.last, "back")
        let end = try XCTUnwrap(logged(runtime, clock) { $0.kind == "signal_end" && $0.specificType == "break" }.last, "the break's end")
        XCTAssertGreaterThan(end.seq, back.seq, "presence logs the back first")
        let moments = logged(runtime, clock) { $0.kind == Event.did && $0.action == MomentOutput.outputName }
        XCTAssertTrue(moments.contains { $0.about == back.seq }, "the back's Moment plays")
        XCTAssertEqual(noticings(runtime, clock), [], "not over it")
        XCTAssertTrue(lines.all.contains { $0.hasPrefix("noticing: rain started held back") }, "\(lines.all)")
        // Nor later: your hello was the welcome.
        hook("UserPromptSubmit")
        for _ in 0..<12 {
            hook("PreToolUse")
            hook("PostToolUse")
            minute(idle: 0)
        }
        XCTAssertEqual(noticings(runtime, clock).filter { $0.hasPrefix("break") }, [], "no second welcome")
    }

    // MARK: Your alerts

    /// Your alert is its card's: no noticing pattern fits it, it moves no
    /// feelings, and of the signals a check-in looks at it's no arrival.
    func testAnAlertIsNoNoticing() {
        let alert = signal("calendar_alert", facts: ["kind": "meeting", "minutes": 5])
        XCTAssertEqual(alert.labels.sort, .alert)
        XCTAssertEqual(patterns(alert), [])
        XCTAssertEqual(due([alert]), "nothing")
        XCTAssertFalse(NoticingRules.arrivals.contains { ["calendar_alert", "mail_alert"].contains($0.name) })
        XCTAssertNil(NoticingRules.askedFacts(Signal.Report("mail")!), "only an alert takes the lane")
    }

    /// The lane's record: its report and pattern, marked as your alert.
    func testTheAskedLane() throws {
        let r = try XCTUnwrap(Signal.Report("calendar_alert", facts: ["kind": "meeting", "minutes": 5]))
        XCTAssertEqual(NoticingRules.askedFacts(r), ["noticing": "calendar_alert asked", "noticing_asked": true])
    }

    /// (d) Your alerts' cards spend none of the noticings' six and start
    /// no twenty minutes; each holds them five minutes (no remark right on
    /// top of it), and the day's cards weigh against small talk.
    func testAlertsHoldTheNoticingsAWhile() {
        let burst = [signal("mail", recent: 3, seq: 50)]
        let alert = { (at: Int64) in NoticingRules.Played(key: "calendar_alert asked", row: "", at: at, kind: .asked) }
        XCTAssertEqual(due(burst, played: [alert(afternoon - 2 * minute)]), "held mail burst: your alert showed 2 min ago")
        XCTAssertEqual(due(burst, played: [alert(afternoon - 5 * minute)]), "plays mail burst: 3 messages, just now!",
                       "five minutes on: no twenty minutes")
        let six = (0..<6).map { alert(dawn + Int64($0) * 30 * minute) }
        XCTAssertEqual(due(burst, played: six), "plays mail burst: 3 messages, just now!", "none of the six")
        let rain = [signal("rain", .start, seq: 51)]
        XCTAssertEqual(due(rain, played: [alert(afternoon - 3 * minute)], rows: TaggedLine.parse("- [noticing rain started] rain!")),
                       "held rain started: your alert showed 3 min ago", "news right away waits for an alert too")
        // Small talk is weighed with the day's cards, and not by how lately one showed.
        var weighed: NoticingRules.Weigh?
        let app = [signal("app", .start, facts: ["category": "game"], seq: 52)]
        _ = due(app, played: six + [alert(afternoon - 30 * minute)], rows: TaggedLine.parse("- [noticing app first game] ooh"),
                speak: { weighed = $0.weigh; return true })
        XCTAssertEqual(weighed?.alertsToday, 7)
        XCTAssertNil(weighed?.sinceLastMs, "an alert is nothing said")
        let log = Transcript.log()
        _ = log.append(Event.did("x", for: nil, action: NoticingRules.askedAction, by: "rule",
                                 facts: ["noticing": "mail_alert asked", "noticing_asked": true], at: 1000), now: 1000)
        XCTAssertEqual(NoticingRules.played(log.view(now: 2000)), [NoticingRules.Played(key: "mail_alert asked", row: "", at: 1000, kind: .asked)])
    }

    /// What played is read back only as far as a decision looks: the Boop
    /// day, the hour small talk weighs, and since each open condition.
    func testWhatPlayedIsReadOnlyAsFarAsNeeded() {
        XCTAssertEqual(NoticingRules.lookBack([], now: now()), min(now().dayStart, afternoon - 60 * minute))
        XCTAssertEqual(NoticingRules.lookBack([open("focus", for: 20 * 60 * minute)], now: now()), afternoon - 20 * 60 * minute)
        let log = Transcript.log()
        for at: Int64 in [1000, 5000] {
            _ = log.append(Event.did("x", for: nil, action: MomentOutput.outputName, by: "rule",
                                     facts: ["noticing": "mail burst", "noticing_line": .string("r\(at)")], at: at), now: at)
        }
        _ = log.append(Event.did("x", for: nil, action: "other", by: "rule", facts: ["noticing": "mail burst"], at: 5500), now: 5500)
        XCTAssertEqual(NoticingRules.played(log.view(now: 6000)).map(\.at), [1000, 5000], "only a noticing's own record")
        XCTAssertEqual(NoticingRules.played(log.view(now: 6000), since: 3000).map(\.at), [5000])
    }

    /// (c) Your mail alert, then more mail: the badges' burst is no news
    /// for ten minutes after it; past them it is.
    func testNoBurstJustAfterAMailAlert() {
        let alert = NoticingRules.Played(key: "mail_alert asked", row: "", at: afternoon - 25 * minute, kind: .asked)
        let soon = signal("mail", recent: 3, at: afternoon - 22 * minute, seq: 50)
        XCTAssertEqual(due([soon], played: [alert]), "nothing", "3 minutes after the alert: no burst")
        let later = signal("mail", recent: 3, at: afternoon - 14 * minute, seq: 51)
        XCTAssertEqual(due([later], played: [alert]), "plays mail burst: 3 messages, just now!", "11 minutes after")
        let calendar = NoticingRules.Played(key: "calendar_alert asked", row: "", at: afternoon - 25 * minute, kind: .asked)
        XCTAssertEqual(due([soon], played: [calendar]), "plays mail burst: 3 messages, just now!", "another source's alert")
    }

    /// (b) One "soon" a meeting: the calendar's watch says none (the
    /// meeting alert's card is the one), and no report but the alert says
    /// a meeting is soon.
    func testAMeetingHasOneSoon() {
        var w = CalendarSource.Watch()
        let start = afternoon + 60 * minute
        var reports: [Signal.Report] = []
        for m in 0..<150 {
            reports += w.reports([CalendarSource.Meeting(start: start, end: start + 30 * minute)], at: afternoon + Int64(m) * minute, time: utc)
        }
        XCTAssertEqual(reports.filter { $0.name == "meeting" }.map(\.phase), [.start, .end])
        XCTAssertFalse(reports.contains { $0.labels.sort == .arrived }, "no soon of the watch's")
        // A limit comes back soon: no meeting's.
        let soon = Signal.catalog.filter { name, known in
            LimitsSource.entries[name] == nil && (
            [Event.Phase.start, .end, nil].contains { known.entry.part($0)?.sentence.lowercased().contains("soon") == true }
                || known.entry.facts.values.contains { if case .one(let v, _) = $0 { v.values.contains { $0.contains("soon") } } else { false } })
        }
        XCTAssertEqual(Set(soon.keys), ["calendar_alert"])
    }

    /// (a, d, e) In the runtime: asking about an alert logs nothing; its
    /// card shown is logged once, facts only, signal and record; a card
    /// that never shows (withdrawn while asked, or no show) leaves no
    /// trace and spends nothing; the card's hush holds it (logged once
    /// per card with why) and asked again it may show once the hush lifts;
    /// nothing of its words reaches the transcript or the log.
    func testTheRuntimeAsksTheRulesAboutYourAlert() throws {
        let clock = VirtualClock(afternoon)
        let lines = Lines()
        let runtime = try makeRuntime(clock: clock, log: lines)
        dev(runtime, #"{"dev":"presence","idle_ms":0,"key_idle_ms":0}"#)
        // A source that tried to say more: only the entry's facts are kept.
        let report = try XCTUnwrap(Signal.Report("calendar_alert", facts: [
            "kind": "meeting", "minutes": 5, "items": 1, "addressed": "no", "title": "1:1 with Ann", "where": "Room 4",
        ]))
        func ask(_ key: String) -> Bool? {
            let box = Lines()
            runtime.alert(report, key: key) { ok, _ in box.add(ok ? "yes" : "held") }
            eventually("the answer") { !box.all.isEmpty }
            return box.all.first.map { $0 == "yes" }
        }
        func shown(_ key: String) {
            runtime.alertShown(report, key: key)
            _ = runtime.home.sync { 0 }
        }
        let alerts = { self.logged(runtime, clock) { $0.type == .signal && $0.specificType == "calendar_alert" } }
        // Asked, and never shown (withdrawn while it was asked, or no show): nothing.
        XCTAssertEqual(ask("card-0"), true)
        XCTAssertEqual(ask("card-0"), true)
        XCTAssertEqual(alerts(), [], "asking logs nothing")
        XCTAssertEqual(noticings(runtime, clock), [])
        XCTAssertFalse(lines.all.contains { $0.hasPrefix("alert:") }, "\(lines.all)")
        // Shown: logged once.
        XCTAssertEqual(ask("card-1"), true)
        shown("card-1")
        shown("card-1")
        let signals = alerts()
        XCTAssertEqual(signals.count, 1, "logged once")
        XCTAssertEqual(Set(signals[0].data.keys), ["kind", "minutes", "items", "addressed", "sort", "about", "weight", "by", "specific_type"])
        let records = logged(runtime, clock) { $0.kind == Event.did && $0.action == NoticingRules.askedAction }
        XCTAssertEqual(records.count, 1, "its record once")
        XCTAssertEqual(records.first?.about, signals[0].seq)
        XCTAssertEqual(records.first?["noticing"], "calendar_alert asked")
        XCTAssertEqual(noticings(runtime, clock), ["calendar_alert asked"])
        // On a call, the card's hush holds the next: said once for the card.
        dev(runtime, #"{"dev":"along","camera":true}"#)
        for _ in 0..<7 { dev(runtime, #"{"dev":"advance","ms":1000}"#) }
        XCTAssertTrue(runtime.home.sync { runtime.core.along.onCall }, "on a call")
        XCTAssertEqual(ask("card-2"), false)
        XCTAssertEqual(ask("card-2"), false)
        XCTAssertEqual(ask("card-3"), false)
        XCTAssertEqual(lines.all.filter { $0 == "alert: calendar_alert held back, you're on a call" }.count, 2, "once a card: \(lines.all)")
        XCTAssertEqual(alerts().count, 1, "a held card is logged not at all")
        dev(runtime, #"{"dev":"along","camera":false}"#)
        for _ in 0..<120 where runtime.home.sync(execute: { runtime.core.along.onCall }) { dev(runtime, #"{"dev":"advance","ms":1000}"#) }
        XCTAssertFalse(runtime.home.sync { runtime.core.along.onCall }, "off the call")
        XCTAssertEqual(ask("card-2"), true, "the hush lifted")
        shown("card-2")
        XCTAssertEqual(noticings(runtime, clock), ["calendar_alert asked", "calendar_alert asked"])
        // A dev line is an alert too, each its own, shown at once.
        dev(runtime, #"{"dev":"signal","name":"mail_alert","facts":{"addressed":"yes"}}"#)
        XCTAssertEqual(noticings(runtime, clock).last, "mail_alert asked")
        // (e) No title, place or app name anywhere.
        let all = runtime.home.sync { runtime.harness.log.view(now: clock.now).events.map(\.jsonLine).joined(separator: "\n") }
        for secret in ["Ann", "Room 4", "Apple Mail", "com.apple"] {
            XCTAssertFalse(all.contains(secret), secret)
            XCTAssertFalse(lines.all.joined(separator: "\n").contains(secret), secret)
        }
    }

    /// With a board, no card shows your alert, so Boop tells of it: one
    /// Moment with the pack's line and the minutes, the lane's record on
    /// it, and nothing of the calendar's. It plays past a spent budget and
    /// on Quiet; the alerts' hush and lying face down hold it.
    func testWithNoCardBoopTellsOfYourAlert() throws {
        let clock = VirtualClock(afternoon)
        let lines = Lines()
        let runtime = try makeRuntime(clock: clock, log: lines)
        dev(runtime, #"{"dev":"presence","idle_ms":0,"key_idle_ms":0}"#)
        let report = try XCTUnwrap(Signal.Report("calendar_alert", facts: [
            "kind": "meeting", "minutes": 5, "items": 1, "addressed": "no", "title": "1:1 with Ann",
        ]))
        func ask() -> Bool? {
            let box = Lines()
            runtime.alert(report, key: "a", carded: false) { ok, _ in box.add(ok ? "yes" : "held") }
            eventually("the answer") { !box.all.isEmpty }
            return box.all.first.map { $0 == "yes" }
        }
        XCTAssertEqual(ask(), true)
        runtime.alertTold(report, key: "a")
        runtime.alertTold(report, key: "a")
        _ = runtime.home.sync { 0 }
        let told = logged(runtime, clock) { $0.kind == Event.did && NoticingRules.said($0) }
        XCTAssertEqual(told.count, 1, "once, one Moment: \(lines.all)")
        let did = try XCTUnwrap(told.first)
        XCTAssertEqual(did.action, MomentOutput.outputName)
        XCTAssertEqual(did["noticing"], "calendar_alert asked")
        XCTAssertEqual(did[NoticingRules.askedFact], true)
        XCTAssertTrue(["a meeting's coming up", "meeting in 5 min. ready?", "5 min till your meeting"].contains(did["sign"]?.string ?? ""), "\(did.data)")
        XCTAssertFalse(did.jsonLine.contains("Ann"))
        XCTAssertTrue(lines.all.contains("alert: calendar_alert told"), "\(lines.all)")
        clock.now += 60_000
        runtime.home.sync { _ = runtime.harness.emit(Event(at: clock.now, source: .device, type: .gesture, specificType: "facedown")) }
        XCTAssertEqual(ask(), false, "face down")
        XCTAssertTrue(lines.all.contains("alert: calendar_alert held back, Pip lies face down"), "\(lines.all)")
    }

    /// Each kind of alert has a line whatever its minutes, that fits the
    /// sign, in the pack's own rows; one with no row is told not at all.
    func testEveryAlertHasALineOnTheBoard() throws {
        let rows = RuntimeTests.steering.signs
        for kind in AgendaEntry.Kind.allCases.map(\.rawValue) {
            for minutes: Int64? in [nil, 0, 1, 5, 1440] {
                var facts: [String: JSONValue] = ["kind": .string(kind)]
                if let minutes { facts["minutes"] = .int(minutes) }
                for roll in 0..<8 as Range<UInt64> {
                    let n = try XCTUnwrap(NoticingRules.asked(signal("calendar_alert", facts: facts), now: now(), rows: rows, roll: roll), kind)
                    XCTAssertFalse(n.line.text.contains("{n}") || n.line.text.contains("1440"), n.line.text)
                    XCTAssertNotNil(n.short, "\(kind) \(minutes ?? -1): a caption for the board")
                }
            }
        }
        XCTAssertEqual(NoticingRules.asked(signal("mail_alert"), now: now(), rows: rows, roll: 0)?.short, "new mail")
        let soon = signal("calendar_alert", facts: ["kind": "meeting", "minutes": 5])
        XCTAssertEqual(NoticingRules.asked(soon, now: now(), rows: rows, roll: 0)?.short, "a meeting in 5 min")
        XCTAssertNil(NoticingRules.asked(signal("mail_alert"), now: now(), rows: [], roll: 0), "no row, not told")
        XCTAssertNil(NoticingRules.asked(signal("mail"), now: now(), rows: rows, roll: 0), "only an alert")
    }

    /// An alert asked about and never shown spends nothing: a noticing
    /// due plays as if it had never been asked.
    func testAnAlertNeverShownSpendsNothing() throws {
        let clock = VirtualClock(afternoon)
        let runtime = try makeRuntime(clock: clock, log: Lines())
        dev(runtime, #"{"dev":"presence","idle_ms":0,"key_idle_ms":0}"#)
        let report = try XCTUnwrap(Signal.Report("mail_alert", facts: ["addressed": "no"]))
        let box = Lines()
        runtime.alert(report, key: "mail 1") { ok, _ in box.add(ok ? "yes" : "held") }
        eventually("the answer") { !box.all.isEmpty }
        XCTAssertEqual(box.all, ["yes"])
        let played = runtime.home.sync { NoticingRules.played(runtime.harness.log.view(now: clock.now)) }
        XCTAssertEqual(played, [], "no card shown, no alert in the tally")
    }

    /// Your alert's card, from the Mac window's sign: facts only (its
    /// kind, how many, the minutes until it, whether its line calls you
    /// by your title), and a key of fingerprints. No title, no id.
    func testAnAlertSaysNothingOfTheCard() throws {
        let morning = Date(timeIntervalSince1970: 1_800_000_000)
        var plan = Agenda()
        plan.replace([AgendaEntry(id: "secret-calendar-id", kind: .meeting, title: "1:1 with Ann in Room 4",
                                  time: morning.addingTimeInterval(4 * 60), alert: nil)], at: morning)
        let sign = try XCTUnwrap(plan.next(at: morning, enabled: Set(AgendaEntry.Kind.allCases)))
        let report = try XCTUnwrap(sign.alert(at: morning, addressed: true))
        XCTAssertEqual(report.name, "calendar_alert")
        XCTAssertEqual(report.facts, ["kind": "meeting", "items": 1, "minutes": 4, "addressed": "yes"])
        let said = "\(report.facts) \(sign.key)"
        for secret in ["Ann", "Room 4", "secret-calendar-id", "1:1"] { XCTAssertFalse(said.contains(secret), secret) }
        XCTAssertEqual(Agenda.mailAlert(addressed: false)?.facts, ["addressed": "no"])
    }

    /// The noticings the runtime played, oldest first.
    func noticings(_ runtime: Runtime, _ clock: VirtualClock) -> [String] {
        logged(runtime, clock) { $0.kind == Event.did }.compactMap { $0["noticing"]?.string }
    }
}
