import Foundation
import MellowHarness

/// Boop notices you: what it makes of your day on the Mac (`Signal`), as a
/// small Moment of its own, a noticing, in a Moment's two parts:
///
/// | Part | What | Where |
/// | --- | --- | --- |
/// | The reflex | What it noticed, a clip of the rig, and a caption that says why ("mail: 3 in 10 min") | Here |
/// | The thought | The face, the line ("hot one today"), and whether it says it | `Decisions/Notice.swift` |
///
/// The rules here go by a report's labels and its derived facts
/// (`Derived`), never by its name: a new source needs no new rule. The one
/// table by name is `overrides`. The pack's lines decide which situations
/// exist: a pattern plays only where `sign-lines/everyday.md` has a
/// `[noticing <report> <pattern> …]` row for it.
///
/// What's news by a count, a length or the hour has a reflex: it plays
/// even with no words now. Small talk (`Pattern.plain`) has none: with
/// nothing to say about it, nothing plays, and it waits, still news.
///
/// | Pattern | When | `{n}` |
/// | --- | --- | --- |
/// | `again` | a distraction started, the 3rd time or more this hour; fresh | this hour |
/// | `late` | a start or a one-off, from 22:00 to 4:00 | |
/// | `ended_long` | a condition ended after an hour or more | |
/// | `many` | a one-off, or a condition's end, when today's count reached the threshold (10, or the override's) | today |
/// | `burst` | something arrived, the 3rd or more in 10 minutes; fresh | in the last 10 minutes |
/// | `ended` | a condition ended; fresh | |
/// | `first` | a condition started, the first of the same today (a category: the first time in it today); fresh | |
/// | `started` | a condition started; fresh | |
/// | `arrived` | a one-off; fresh | |
/// | `longer` | a condition open 2 hours or more (at a check-in) | |
/// | `long` | a condition open an hour or more, under 2 (at a check-in) | |
/// | `quiet` | none today of an arrival whose source has read 4 hours today, after 15:00 (at a check-in) | |
///
/// Fresh: newer than the last check-in at which nothing was held back,
/// for what's news only while it's new; the rest go back the whole
/// `lookBackMs`. A start or end Boop didn't see (`unseen`: the runtime
/// made the end, or it came while Boop wasn't looking) is no news at all;
/// nor is a start whose condition isn't open any more, or an end about
/// you that was a rest (`Override.rest`) when other people or a
/// distraction had you during it, or when it was shorter than a real
/// break (`restMs`). `{n}` with no count of its own is the
/// report's own number (the temperature). Earlier rows win; each thing
/// seen gets its first pattern that has a line.
///
/// What it looks at: at a signal that's news only right away
/// (`Signal.Part.prompt`), that signal. At a check-in, the signals of the
/// last `lookBackMs`, newest first, what's news only right away only
/// while it still is (`promptStartMs`, `promptMs`: one that couldn't play
/// as it came isn't lost); then the
/// conditions open now; then the day. A start is looked at only while
/// what started is still open. One situation is noticed once
/// (`Seen.situations`): a signal once a noticing of its report played
/// since it came, a condition's pattern once while it's open, the day's
/// once a Boop day. The first with a line wins, if the limits allow it:
/// at most `perDay` a Boop day, `everyMs` apart, a line once a Boop day;
/// never on Quiet, nor while you're on a call or speak
/// (`Override.silences`).
///
/// How long you've been at something (`Pattern.reminds`: `long`,
/// `longer`) is a break reminder: one a Boop day, whichever condition it
/// is about, in a line that rests `reminderRestDays`. It's no news, so
/// it never holds the news back: it starts no `everyMs` for it and
/// spends none of `perDay`.
///
/// How often Boop comments is the decision's (`speak`, `Now.words`), within
/// those limits. What's news by a count, a length or the hour (a burst, an hour of
/// work) is always said, and so is what's news only right away, or more
/// than small (hot, cold, a free evening). The plain rest of a small
/// signal (`Pattern.plain`: a first, a start, an end, an arrival) is
/// small talk: the brain weighs each (`Weigh`: the feelings, how much
/// Boop has said, how usual this is, whether you're at work) and keeps
/// most to itself. Small talk comes last at a look, after everything
/// else seen, and has a budget of its own (`smallPerDay`), so it never
/// crowds out the rest: it counts against neither `perDay` nor, for
/// what's news only right away, `everyMs`; nor does the rest crowd it
/// out, once `perDay` is spent. A signal whose small talk the brain kept
/// is kept whole.
public enum NoticingRules {
    public enum Pattern: String, CaseIterable, Sendable {
        case burst, again, late
        case endedLong = "ended_long"
        case many, ended, first, started, arrived, longer, long, quiet
        /// Your alert, which you asked for: its card shows at once, or
        /// with no card Boop tells you of it itself (`asked(_:now:rows:roll:)`).
        case asked

        /// The patterns about the day as a whole: once a Boop day for a report.
        var daily: Bool { self == .many || self == .quiet }

        /// The patterns that say only that something happened, with no
        /// count, length or hour that makes it news: small talk, which the
        /// brain weighs (`Weigh`).
        public var plain: Bool { self == .first || self == .started || self == .ended || self == .arrived }

        /// The patterns that say you've been at it a while: a break reminder.
        public var reminds: Bool { self == .long || self == .longer }
    }

    /// What one report name does its own way: its `many` threshold,
    /// whether Boop keeps quiet while it's open, whether its end is a
    /// rest, noticed only when nothing else had you during it, and how
    /// long its end is news, where that isn't `promptMs`.
    public struct Override: Sendable {
        public var many: Int64?
        public var silences = false
        public var rest = false
        public var endMs: Int64?
    }

    /// The only table by report name.
    public static let overrides: [String: Override] = [
        "mail": Override(many: 15),
        "meeting": Override(many: 4),
        // A break with a call or a feed in it was no rest. Its welcome goes
        // with your hello: minutes later you're at work again.
        "break": Override(rest: true, endMs: 5 * 60_000),
        // Boop never chimes in on a call, or while you speak.
        "on_call": Override(silences: true),
        "speaking": Override(silences: true),
    ]

    /// The thresholds.
    public static let burstAt: Int64 = 3, againAt: Int64 = 3, manyAt: Int64 = 10
    public static let longerMs: Int64 = 2 * Signal.longMs
    /// Late is from this minute of the day until `lateUntil`; quiet from `quietFrom`.
    public static let lateFrom = 22 * 60, lateUntil = 4 * 60, quietFrom = 15 * 60

    /// The limits, and how far back a check-in looks for signals.
    /// Small talk's own budget is apart from `perDay`.
    public static let perDay = 6, smallPerDay = 3
    public static let everyMs: Int64 = 20 * 60_000
    /// How many Boop days a break reminder's line rests (`Pattern.reminds`).
    public static let reminderRestDays = 5
    public static let lookBackMs: Int64 = 30 * 60_000
    /// How long what's news only right away stays news when it didn't
    /// play as it came: a start, while it's on; an end or a one-off.
    public static let promptStartMs: Int64 = 15 * 60_000, promptMs: Int64 = 10 * 60_000
    /// A rest shorter than this, a real break, is none (`Override.rest`).
    public static let restMs: Int64 = StretchSource.Watch.breakMs
    /// How long after you came back a noticing the rules play at once
    /// waits: your coming back's own Moment comes first.
    public static let afterBackMs: Int64 = 60_000
    /// A quiet day is news only from a source that has read this long today.
    public static let quietRunMs: Int64 = 4 * 60 * 60_000

    /// The facts a noticing's record carries: its report and pattern
    /// ("mail burst"), and its line's row.
    public static let fact = "noticing", lineFact = "noticing_line"
    /// The fact that marks the record of an alert you asked for (`asked`),
    /// and the record's action.
    public static let askedFact = "noticing_asked", askedAction = "alert"
    /// The fact that marks the record of a noticing played, or of your
    /// alert's card shown, in one voice (`Runtime.oneVoice`): it said
    /// nothing itself, and its words, if any, are the writer's line about it.
    /// The speaking head counts that line, not the record
    /// (`Feelings.Speaking.said`).
    public static let writerWordsFact = "mind_words"
    /// How long after Boop just spoke no noticing plays (your alert's
    /// card showed, or the writer said a line): no remark right on top of
    /// it. Neither starts `everyMs`. Not in one voice: there a noticing's
    /// words are the writer's, and when the writer speaks is the speaking
    /// head's alone (`Feelings.Speaking`), which counts what was just said.
    public static let spokeHoldMs: Int64 = 5 * 60_000
    /// How long after your alert a burst of the same source's (more mail
    /// after a mail alert) is no news.
    public static let afterAlertMs: Int64 = 10 * 60_000
    /// The fact that marks a noticing's record as small talk, which counts
    /// against `smallPerDay` alone.
    public static let smallFact = "noticing_small"

    // MARK: What it looks at

    /// One thing it may notice: a signal, a condition open now, or a report's day.
    public struct Seen: Equatable, Sendable {
        public enum Kind: Equatable, Sendable {
            /// A signal, by its event's seq.
            case signal(seq: Int)
            /// A condition open since then.
            case open(since: Int64)
            /// A report's day so far, its source running this long of it.
            case day(ranMs: Int64)
        }

        public var kind: Kind
        public var name: String
        public var phase: Event.Phase?
        public var labels: Signal.Labels
        /// The report's own facts (a category, a temperature).
        public var facts: [String: JSONValue]
        public var derived: Derived.Facts
        /// When: the signal's time, or now.
        public var at: Int64

        public init(_ kind: Kind, name: String, phase: Event.Phase?, labels: Signal.Labels, facts: [String: JSONValue] = [:],
                    derived: Derived.Facts = Derived.Facts(), at: Int64) {
            self.kind = kind
            self.name = name
            self.phase = phase
            self.labels = labels
            self.facts = facts
            self.derived = derived
            self.at = at
        }

        /// The signal `e`, with its derived facts.
        public init?(_ e: Event, derived: Derived.Facts) {
            guard let r = Signal.Report(e) else { return nil }
            var facts = r.allowedFacts
            facts[Signal.sinceFact] = nil
            self.init(.signal(seq: e.seq), name: r.name, phase: r.phase, labels: r.labels, facts: facts, derived: derived, at: e.at)
        }

        /// Whether it's news only right away (`Signal.Part.prompt`).
        public var prompt: Bool { Signal.prompt(name, phase) }

        /// The situations a noticing of it for `p` answers, each a
        /// noticing's report ("mail") or report and pattern ("focus
        /// long"), and from when: one played of it since then noticed it
        /// already (`Played.answers`). A signal's is its report's, since it
        /// came, so a noticing of a later one answers it too; a
        /// condition's pattern, since it opened; the day's patterns
        /// (`many`, `quiet`), since the Boop day began, at `dayStart`.
        public func situations(_ p: Pattern, dayStart: Int64) -> [(key: String, from: Int64)] {
            let key = "\(name) \(p.rawValue)"
            var out: [(key: String, from: Int64)] = []
            switch kind {
            case .signal: out.append((name, at))
            case .open(let since): out.append((key, since))
            case .day: break
            }
            if p.daily { out.append((key, dayStart)) }
            return out
        }
    }

    /// What it looks at for `about`: a prompt signal alone; at a check-in
    /// the signals of the last `lookBackMs` (a prompt one only while it's
    /// news), newest first, then the conditions
    /// `open`, the oldest first, then the day of each one-off that
    /// arrives whose source is `running` (since when it has read). Nothing for
    /// anything else. `derived` gives a signal's derived facts, the
    /// view's that it worked out once (`TranscriptView.derived`); nil
    /// works them out here. `wall` turns the log's time into the wall's,
    /// which the Boop day goes by.
    public static func seen(at about: Event, log: LogView, open: [String: OpenConditions.Open], running: [String: Int64],
                            time: LocalTime, wall: (Int64) -> Int64 = { $0 },
                            derived: ((Event, _ signals: [Event]) -> Derived.Facts?)? = nil) -> [Seen] {
        let prompt = about.type == .signal && Signal.Report(about)?.prompt == true
        guard prompt || about.type == .checkIn else { return [] }
        let signals = log.signals()
        // Focus as it reads now: your work as a whole once it spans more kinds.
        let open = FrontAppSource.reading(open, signals: signals)
        let derive = { (e: Event) in derived?(e, signals) ?? Derived.facts(e, log, signals: signals, time: time, rest: rests(e.specificType)) }
        let now = about.at
        // A start is news only while what started is still on.
        let seen = { (e: Event) -> Seen? in
            guard let s = derive(e).flatMap({ Seen(e, derived: $0) }), s.phase != .start || open[s.name]?.since == s.at else { return nil }
            return s
        }
        if prompt { return seen(about).map { [$0] } ?? [] }
        let dayStart = time.boopDayStart(now, wall: wall)
        // How many of each came this Boop day, for the day's patterns.
        var today: [String: Int64] = [:]
        for e in signals where e.at >= dayStart && e.at <= now {
            today[e.specificType, default: 0] += Derived.amount(e)
        }
        // What's news only right away and didn't play as it came is news
        // a little longer: a start while it's on, an end or a one-off.
        let recent = signals.filter { e in
            let age = now - e.at
            guard age >= 0, age < lookBackMs else { return false }
            guard Signal.Report(e)?.prompt == true else { return true }
            return age < (e.phase == .start ? promptStartMs : overrides[e.specificType]?.endMs ?? promptMs)
        }.reversed().compactMap(seen)
        let conditions = open.sorted { ($0.value.since, $0.key) < ($1.value.since, $1.key) }.compactMap { name, was -> Seen? in
            guard let labels = was.labels(of: name) else { return nil }
            return Seen(.open(since: was.since), name: name, phase: .start, labels: labels, facts: was.facts, at: now)
        }
        let days = arrivals.compactMap { a -> Seen? in
            guard let started = running[a.source] else { return nil }
            var d = Derived.Facts()
            d.today = today[a.name] ?? 0
            return Seen(.day(ranMs: now - max(started, dayStart)), name: a.name, phase: nil, labels: a.labels, derived: d, at: now)
        }
        return recent + conditions + days
    }

    /// The one-offs that arrive, by name, with their source and labels.
    static let arrivals: [(name: String, source: String, labels: Signal.Labels)] = Signal.catalog.compactMap { name, known in
        guard let labels = known.entry.labels(nil), labels.sort == .arrived else { return nil }
        return (name, known.source, labels)
    }.sorted { $0.name < $1.name }

    // MARK: The patterns

    /// Each pattern `s` fits, the first first. `minute` is the
    /// minute of the day at a time; `freshAfter`, the seq of the last
    /// check-in before this one that held nothing back: what was logged after it is fresh (all of it, with
    /// none), even at the same millisecond.
    public static func patterns(_ s: Seen, freshAfter: Int? = nil, minute: (Int64) -> Int) -> [Pattern] {
        let d = s.derived, sort = s.labels.sort
        switch s.kind {
        case .signal(let seq):
            // What Boop didn't see happen is no news, and your alert is
            // its card's (`asked`).
            if s.facts[Signal.unseenFact] != nil || sort == .alert { return [] }
            // What's news only right away is fresh while `seen` keeps it.
            let fresh = s.prompt || freshAfter.map { seq > $0 } ?? true
            var out: [Pattern] = []
            if fresh, sort == .distraction, s.phase == .start, d.hour >= againAt { out.append(.again) }
            if s.phase != .end, late(minute(s.at)) { out.append(.late) }
            if s.phase == .end, (d.lastedMs ?? 0) >= Signal.longMs { out.append(.endedLong) }
            if s.phase != .start, d.today >= (overrides[s.name]?.many ?? manyAt) { out.append(.many) }
            // Below the day's count and the hour: the commonest news, and
            // a day's many that came at once is the many.
            if fresh, sort == .arrived, d.recent >= burstAt { out.append(.burst) }
            // The first of the same today: the first time in a category.
            if fresh, s.phase == .start, d.today == 1 { out.append(.first) }
            if fresh { out.append(s.phase == .start ? .started : s.phase == .end ? .ended : .arrived) }
            // A rest with other people or a distraction in it was none,
            // nor one shorter than a real break.
            if s.phase == .end, overrides[s.name]?.rest == true,
               d.othersDuring + d.distractionsDuring > 0 || (d.lastedMs ?? 0) < restMs {
                out.removeAll { $0 == .ended || $0 == .endedLong }
            }
            return out
        case .open(let since):
            let ms = s.at - since
            return ms >= longerMs ? [.longer] : ms >= Signal.longMs ? [.long] : []
        case .day(let ranMs):
            return sort == .arrived && d.today == 0 && ranMs >= quietRunMs && minute(s.at) >= quietFrom ? [.quiet] : []
        }
    }

    /// Whether `s` came within `afterAlertMs` after an alert of its
    /// source's played (`asked`): by source, never by name.
    static func afterAlert(_ s: Seen, _ budget: Budget) -> Bool {
        guard let source = Signal.catalog[s.name]?.source else { return false }
        return budget.alertsBySource[source, default: []].contains { s.at >= $0 && s.at - $0 < afterAlertMs }
    }

    // MARK: Your alerts

    /// The facts of the record of your alert (`Signal.Sort.alert`, a
    /// report whose card showed), or nil for any other report. It plays
    /// on its own lane, as its card's hush lets it (`Core.agendaHeld`):
    /// it's never weighed as small talk, and the six a day and the twenty
    /// minutes neither hold it nor are spent by it; but each card shown
    /// holds the noticings for `spokeHoldMs`, and the day's cards
    /// weigh against small talk (`Weigh.alertsToday`), so a busy day of
    /// alerts leaves less of it.
    public static func askedFacts(_ r: Signal.Report) -> [String: JSONValue]? {
        guard r.labels.sort == .alert else { return nil }
        return [fact: .string("\(r.name) \(Pattern.asked.rawValue)"), askedFact: true]
    }

    /// How Boop tells of your alert: with a voice, or on its sign alone
    /// (the alerts' own switch, "Say them out loud").
    public enum Telling: Sendable { case aloud, shown }

    /// Your alert `s` where no card shows it: Boop's own Moment on the
    /// board. It's a noticing in all but its limits: the pack's
    /// `[noticing <report> asked …]` rows have its lines, one with no row
    /// shows nothing, and the same tables have its face and clip. You asked
    /// for it, so no budget, no `everyMs` and no Quiet holds it, a line
    /// may come again the same day, and only the alerts' own hush does
    /// (`Core.agendaHeld`). Nil for what is no alert.
    public static func asked(_ s: Seen, _ how: Telling = .aloud, now: Now, rows: [TaggedLine], roll: UInt64) -> Noticing? {
        let report = Signal.Report(name: s.name, phase: s.phase, labels: s.labels, facts: s.facts, by: "")
        guard let what = Signal.Alert.what(report),
              let thought = thought(.asked, s, now: now, rows: rows, used: [], voiced: { _, _ in false }, roll: roll) else { return nil }
        // The board's caption: with the minutes where they fit.
        var plain = report
        plain.facts["minutes"] = nil
        let short = Narration.fit([report, plain].compactMap { Signal.Alert.what($0, short: true) }, name: "")
        var told = Noticing(report: s.name, pattern: .asked, face: thought.face, clip: clip(.asked, s), line: thought.line,
                        what: "Your alert: \(what).", short: short)
        told.telling = how
        return told
    }

    /// Whether a report's end is a rest (`Override.rest`).
    public static func rests(_ name: String) -> Bool { overrides[name]?.rest == true }

    static func late(_ minute: Int) -> Bool { minute >= lateFrom || minute < lateUntil }

    /// The number a line's `{n}` says for `p`: the count it counts, else
    /// the report's own number (a temperature); nil for none.
    public static func number(_ p: Pattern, _ s: Seen) -> Int64? {
        switch p {
        case .burst: return s.derived.recent
        case .again: return s.derived.hour
        case .many: return s.derived.today
        // Far off or right now, no row counts minutes.
        case .asked: return s.facts["minutes"]?.int.flatMap { (1...90).contains($0) ? $0 : nil }
        default:
            let numbers = (Signal.catalog[s.name]?.entry.facts ?? [:]).filter { $0.value == .number }.keys.sorted()
            return numbers.lazy.compactMap { s.facts[$0]?.int }.first
        }
    }

    /// The clip for `p`, one of the rig's (`Whims.all`'s): the pattern's
    /// where it has its own, else the sort's.
    public static func clip(_ p: Pattern, _ s: Seen) -> String { clipByPattern[p] ?? clipBySort[s.labels.sort] ?? "look-around" }

    static let clipByPattern: [Pattern: String] = [.late: "hopeful", .long: "stretch", .longer: "think-twiddle", .quiet: "think-rock"]
    static let clipBySort: [Signal.Sort: String] = [
        .arrived: "look-around", .wentWell: "hop", .wentBadly: "think-sink", .distraction: "think-peek", .started: "look-around", .ended: "melt",
        .alert: "hop",
    ]

    // MARK: The limits

    /// A noticing in the log: its report and pattern, its row, when, and
    /// what kind of thing Boop said.
    public struct Played: Equatable, Sendable {
        public enum Kind: Sendable {
            /// A noticing, news (`perDay`).
            case noticing
            /// A break reminder (`Pattern.reminds`): one a Boop day, and
            /// the news doesn't wait for it.
            case reminder
            /// Small talk (`Pattern.plain`, weighed by the brain; `smallPerDay`).
            case small
            /// Your alert's card (`asked`): no noticing, and none of the
            /// noticings' six; it holds them a while (`spokeHoldMs`).
            case asked
            /// A line of the writer's (`by: mind`), no noticing: Boop just
            /// spoke, so it holds them a while (`spokeHoldMs`), and spends
            /// none of the six and starts no `everyMs`.
            case writer
        }

        public var key: String
        public var row: String
        public var at: Int64
        public var kind: Kind

        public init(key: String = "", row: String = "", at: Int64, kind: Kind = .noticing) {
            self.key = key
            self.row = row
            self.at = at
            self.kind = kind
        }

        /// The report it was about: "mail" of "mail burst".
        public var report: Substring { key.prefix { $0 != " " } }

        /// Whether it noticed `situation` already (`Seen.situations`).
        public func answers(_ situation: (key: String, from: Int64)) -> Bool {
            (key == situation.key || report == situation.key) && at >= situation.from
        }
    }

    /// The records of what Boop said of your day: a noticing played, or
    /// your alert's card shown.
    static let saidActions: Set<String> = [MomentOutput.outputName, askedAction]

    /// Whether `e` is such a record (`saidActions`, with `fact`).
    public static func said(_ e: Event) -> Bool {
        e.kind == Event.did && e[fact]?.string != nil && e.action.map(saidActions.contains) == true
    }

    /// The noticings in `log` from `since` on (all, with none), your
    /// alerts' cards, and the writer's lines, oldest first.
    public static func played(_ log: LogView, since: Int64? = nil) -> [Played] {
        let events = since.map { log.recent(within: log.now - $0) } ?? log.events
        return events.compactMap { e in
            if said(e), let key = e[fact]?.string {
                let kind: Played.Kind = e[askedFact]?.bool == true ? .asked : e[smallFact]?.bool == true ? .small : reminds(key) ? .reminder : .noticing
                return Played(key: key, row: e[lineFact]?.string ?? "", at: e.at, kind: kind)
            }
            // A silence the writer chose (`Feelings.Speaking.silence`) said nothing.
            return e.kind == Event.did && e["by"]?.string == "mind" && e.action != Feelings.Speaking.silence ? Played(at: e.at, kind: .writer) : nil
        }
    }

    /// Whether a noticing's key ("stretch long") is a break reminder's.
    static func reminds(_ key: String) -> Bool { key.split(separator: " ").last.flatMap { Pattern(rawValue: String($0)) }?.reminds == true }

    /// The break reminder's row `e` showed, which rests for days
    /// (`Normals.shown`), or nil.
    static func reminded(_ e: Event) -> String? {
        said(e) && e[fact]?.string.map(reminds) == true ? e[lineFact]?.string : nil
    }

    /// How far back `due` reads what played (`played(_:since:)`): the
    /// Boop day, the hour small talk weighs how lately one was said by
    /// (`Feelings.saidLatelyMs`), and since each open condition opened.
    public static func lookBack(_ seen: [Seen], now: Now) -> Int64 {
        seen.reduce(min(now.dayStart, now.at - Int64(Feelings.saidLatelyMs))) { from, s in
            if case .open(let since) = s.kind { return min(from, since) }
            return min(from, s.at - afterAlertMs)
        }
    }

    // MARK: The decision

    /// How things stand for a noticing.
    public struct Now {
        public var at: Int64
        /// The minute of the day at a time, and when this Boop day began.
        public var minute: (Int64) -> Int
        public var dayStart: Int64
        /// The conditions open now.
        public var open: [String: OpenConditions.Open] = [:]
        /// The last check-in before this one at which nothing was held
        /// back, by its seq: what came since is fresh.
        public var lastCheckIn: Int?
        /// The break reminders' rows that rest (`reminderRestDays`).
        public var rested: Set<String> = []
        /// Talk is quiet.
        public var quiet = false
        /// One voice (`Runtime.oneVoice`), where a noticing's words are
        /// the writer's: why the writer gives `n` no words now, or nil when it
        /// may (the speaking head, `Feelings.Speaking`; for small talk the
        /// routine's room too). With no words now small talk waits, still
        /// news, and the rest plays its reflex. Nil: no one voice.
        public var words: ((_ n: Noticing) -> String?)?
        /// One voice: when Boop speaks is the speaking head's alone, so
        /// neither "Boop just spoke" (`spokeHoldMs`) nor `everyMs` holds a
        /// noticing, and the feelings' say-or-keep isn't asked.
        public var oneVoice: Bool { words != nil }
        /// The mood, and an upset's level, that colour the face (`RulesDecision.colour`).
        public var mood = Feelings.calm
        public var level = 1
        /// The buddy's name, for what it noticed.
        public var name = CharacterPack.active.name

        /// How things stand at `at` by `time`, `wall` turning the log's
        /// time into the wall's.
        public init(at: Int64, time: LocalTime, wall: @escaping (Int64) -> Int64 = { $0 }) {
            self.at = at
            minute = { time.minuteOfDay(wall($0)) }
            dayStart = time.boopDayStart(at, wall: wall)
        }
    }

    /// A noticing to play: what it noticed, which is the rules', and what
    /// Boop makes of it (`thought`).
    public struct Noticing: Equatable, Sendable {
        public var report: String
        public var pattern: Pattern
        public var clip: String
        public var thought: Thought
        /// What Boop noticed, a sentence for the narration: "Mail arrived:
        /// 4 today, 3 in the last 10 minutes."
        public var what: String
        /// The same, short enough for the board's lane, which shows it
        /// by the line: "mail: 3 in 10 min". Nil when none fits.
        public var short: String? = nil
        /// How your alert is told (`asked`).
        public var telling = Telling.aloud
        /// What the brain weighs it by, for small talk; nil for what's
        /// always said.
        public var weigh: Weigh? = nil

        public init(report: String, pattern: Pattern, face: String, clip: String, line: Line, what: String, short: String? = nil, weigh: Weigh? = nil) {
            self.report = report
            self.pattern = pattern
            self.clip = clip
            self.thought = Thought(face: face, line: line)
            self.what = what
            self.short = short
            self.weigh = weigh
        }

        public var face: String { thought.face }
        public var line: Line { thought.line }
        /// With its words, or its reflex alone.
        public var speaks: Bool { thought.speaks }

        public var key: String { "\(report) \(pattern.rawValue)" }

        /// Small talk, which the brain weighs (`NoticingRules.small`).
        public var small: Bool { weigh != nil }

        /// Your alert, told by Boop itself (`NoticingRules.asked`).
        public var asked: Bool { pattern == .asked }

        /// The kind of moment its words are for the speaking head, in one
        /// voice: news is a musing's worth, small talk the routine's, and
        /// your own alert is always worth them.
        public var wordsKind: Feelings.Speaking.Kind { asked ? .always : small ? .routine : .muse }

        /// The facts its record carries, which the limits read.
        public var facts: [String: JSONValue] {
            var out: [String: JSONValue] = [fact: .string(key)]
            // A line it didn't say isn't spent.
            if speaks { out[lineFact] = .string(line.row) }
            if small { out[smallFact] = .bool(true) }
            if asked { out[askedFact] = .bool(true) }
            return out
        }
    }

    /// What the brain weighs small talk by, beside how it feels and how
    /// things stand (`FeelingsNet.speaks`): facts only, never words.
    public struct Weigh: Equatable, Sendable {
        /// The small talk said this Boop day, and since any noticing played.
        public var saidToday = 0
        public var sinceLastMs: Int64?
        /// How many of the same came this Boop day, this one included
        /// (`Derived.Facts.today`: the report with the same facts): the
        /// fifth mail is less news than the second. A first is always 1,
        /// so the first game at 4 pm is as much news as the first editor at 9.
        public var sameToday: Int64 = 0
        /// Your alerts' cards shown this Boop day: a busy day of them
        /// leaves less small talk.
        public var alertsToday = 0

        public init(saidToday: Int = 0, sinceLastMs: Int64? = nil, sameToday: Int64 = 0, alertsToday: Int = 0) {
            self.saidToday = saidToday
            self.sinceLastMs = sinceLastMs
            self.sameToday = sameToday
            self.alertsToday = alertsToday
        }
    }

    /// Whether `p` of `s` is small talk, which the brain weighs: a plain
    /// pattern of a small signal (`Signal.Weight.small`) that isn't news
    /// only right away. A medium one (hot, cold, a free evening) is
    /// noticed as the rest are, under `perDay`.
    public static func small(_ p: Pattern, _ s: Seen) -> Bool {
        guard case .signal = s.kind else { return false }
        return p.plain && !s.prompt && s.labels.weight == .small
    }

    /// What comes of a look: a noticing that plays, one the limits hold
    /// back and why, or nothing to notice.
    public enum Outcome: Equatable, Sendable {
        case plays(Noticing)
        case held(Noticing, why: String)
        case nothing
    }

    /// The noticing due among `seen`, in order, after the noticings
    /// `played`, with the pack's `rows`: the first thing not yet noticed
    /// whose first pattern with a line has one, if the limits allow it;
    /// small talk (`small`) only after all the rest. `voiced` says whether
    /// the board can say a sentence in a face, and `roll` picks among the
    /// lines. `speak` is the brain's say-it-or-keep-it for small talk the
    /// limits allow, in order: a signal it keeps is passed over whole (it
    /// isn't played, so it isn't noticed) and the next is asked. The
    /// rules say every one. What the spent `perDay` holds back never
    /// blocks small talk: it's the outcome only when no small talk plays.
    public static func due(_ seen: [Seen], played: [Played], rows: [TaggedLine], now: Now,
                           voiced: (_ take: String, _ face: String) -> Bool = { _, _ in false }, roll: UInt64,
                           speak: (Noticing) -> Bool = { _ in true }) -> Outcome {
        let budget = Budget(played, since: now.dayStart)
        // The pack's noticing rows by report, once: each look goes through its own.
        let rows = Dictionary(grouping: rows.filter { $0.tags.count >= 3 && $0.tags[0] == fact }, by: { $0.tags[1] })
        // Each thing seen with each pattern it fits, small talk after all
        // the rest. A thing's small talk is its last patterns (`patterns`
        // puts the plain ones last), so each keeps its own order.
        var rest: [(i: Int, s: Seen, p: Pattern)] = [], smallTalk: [(i: Int, s: Seen, p: Pattern)] = []
        for (i, s) in seen.enumerated() {
            let fits = patterns(s, freshAfter: now.lastCheckIn, minute: now.minute)
            let plain = fits.drop { !small($0, s) }
            assert(plain.allSatisfy { small($0, s) }, "a thing's small talk is its last patterns")
            rest += fits.dropLast(plain.count).map { (i, s, $0) }
            smallTalk += plain.map { (i, s, $0) }
        }
        // What's passed over whole: a signal whose small talk the brain
        // kept, and what the spent six hold back, which waits for small
        // talk to have its turn.
        var passed = Set<Int>()
        var spent: Outcome?
        for (i, s, p) in rest + smallTalk where !passed.contains(i) {
            // One situation once.
            if s.situations(p, dayStart: now.dayStart).contains(where: { situation in played.contains { $0.answers(situation) } }) {
                continue
            }
            // Your alert just said it: more of the same source's is no burst.
            if p == .burst, afterAlert(s, budget) { continue }
            // One break reminder a day, whatever you've been at.
            if p.reminds, budget.lastReminder != nil { continue }
            guard let thought = thought(p, s, now: now, rows: rows[s.name] ?? [], used: p.reminds ? budget.rows.union(now.rested) : budget.rows,
                                        voiced: voiced, roll: roll) else { continue }
            var noticing = Noticing(report: s.name, pattern: p, face: thought.face, clip: clip(p, s), line: thought.line,
                                    what: what(s, name: now.name), short: short(p, s))
            if small(p, s) {
                noticing.weigh = Weigh(saidToday: budget.small, sinceLastMs: played.last { $0.kind != .asked }.map { now.at - $0.at },
                                       sameToday: s.derived.today, alertsToday: budget.alerts)
            }
            if let why = held(budget, now: now, small: noticing.small, prompt: s.prompt) {
                // The six spent: small talk, with a budget of its own,
                // may still play.
                if !noticing.small, budget.rest >= perDay {
                    spent = spent ?? .held(noticing, why: why)
                    passed.insert(i)
                    continue
                }
                return spent ?? .held(noticing, why: why)
            }
            // One voice: its words are the writer's, if the speaking head
            // has any now. With none, small talk waits, and the rest plays
            // its reflex, `everyMs` apart: only words are the head's to space.
            if let words = now.words {
                if let why = words(noticing) {
                    if noticing.small { return spent ?? .held(noticing, why: why) }
                    if let soon = tooSoon(budget, now: now, prompt: s.prompt) { return spent ?? .held(noticing, why: "\(why), and \(soon)") }
                    noticing.thought.speaks = false
                }
                return .plays(noticing)
            }
            // Kept: the whole signal, not just this pattern of it.
            if noticing.small, !speak(noticing) {
                passed.insert(i)
                continue
            }
            return .plays(noticing)
        }
        return spent ?? .nothing
    }

    /// The noticings played this Boop day, as the limits count them: the
    /// rows shown, small talk and the rest apart, and when the last of
    /// both, and of the rest, played; when a break reminder did; your
    /// alerts' cards shown, and when the last did; when the writer last
    /// said a line; and when each source's alerts showed, any day
    /// (`afterAlert`).
    struct Budget {
        var rows: Set<String> = []
        var small = 0, rest = 0, alerts = 0
        var last: Int64?, lastRest: Int64?, lastReminder: Int64?, lastAlert: Int64?, lastWriter: Int64?
        var alertsBySource: [String: [Int64]] = [:]

        init(_ played: [Played], since dayStart: Int64) {
            for p in played {
                if p.kind == .asked, let source = Signal.catalog[String(p.report)]?.source {
                    alertsBySource[source, default: []].append(p.at)
                }
                guard p.at >= dayStart else { continue }
                switch p.kind {
                case .writer: lastWriter = p.at
                case .asked:
                    alerts += 1
                    lastAlert = p.at
                case .small:
                    rows.insert(p.row)
                    small += 1
                    last = p.at
                case .reminder:
                    rows.insert(p.row)
                    lastReminder = p.at
                case .noticing:
                    rows.insert(p.row)
                    rest += 1
                    lastRest = p.at
                    last = p.at
                }
            }
        }
    }

    /// Why no noticing may play now, or nil: on Quiet, on a call or while
    /// you speak, its budget already spent today (`perDay`, or for small
    /// talk `smallPerDay`); and with no one voice, Boop just spoke (your
    /// alert's card or a line of the writer's, within `spokeHoldMs`), or one
    /// played within `everyMs` (small talk starts no such wait for what's
    /// news only right away). In one voice the speaking head spaces them
    /// (`Now.words`), and the day's budgets are the ceilings it doesn't have.
    static func held(_ budget: Budget, now: Now, small: Bool = false, prompt: Bool = false) -> String? {
        if now.quiet { return "Talk is quiet" }
        if now.open.keys.contains(where: { overrides[$0]?.silences == true }) { return "you're on a call or speaking" }
        let own = !now.oneVoice
        if own, let alert = budget.lastAlert, now.at - alert < spokeHoldMs {
            return "your alert showed \((now.at - alert) / 60_000) min ago"
        }
        if own, let writer = budget.lastWriter, now.at - writer < spokeHoldMs {
            return "Boop spoke \((now.at - writer) / 60_000) min ago"
        }
        if small, budget.small >= smallPerDay { return "\(smallPerDay) small ones today already" }
        if !small, budget.rest >= perDay { return "\(perDay) today already" }
        return own ? tooSoon(budget, now: now, prompt: prompt, small: small) : nil
    }

    /// Whether one played within `everyMs`, in words, or nil. Only small
    /// talk waits for a break reminder.
    static func tooSoon(_ budget: Budget, now: Now, prompt: Bool, small: Bool = false) -> String? {
        let before = prompt ? budget.lastRest : small ? [budget.last, budget.lastReminder].compactMap { $0 }.max() : budget.last
        guard let last = before, now.at - last < everyMs else { return nil }
        return "one played \((now.at - last) / 60_000) min ago"
    }

    // MARK: What it noticed, in words

    /// What Boop noticed of `s`, a sentence: a signal's line, how long a
    /// condition has been open, a day with none.
    static func what(_ s: Seen, name: String) -> String {
        switch s.kind {
        case .signal:
            let r = Signal.Report(name: s.name, phase: s.phase, labels: s.labels, facts: s.facts, by: "")
            return EventLine.signal(r, derived: s.derived, name: name)
        case .open(let since):
            let r = Signal.Report(name: s.name, phase: .start, labels: s.labels, facts: s.facts, by: "")
            return String(EventLine.sentence(r).dropLast()) + " \(EventLine.length(s.at - since)) ago."
        case .day:
            return "There's been no \(s.name.replacingOccurrences(of: "_", with: " ")) today."
        }
    }

    /// What Boop noticed of `s` for `p`, for the board's lane (at most
    /// `Narration.maxFact`): the report's sentence and the count `p` goes
    /// by, "mail arrived: 3 in 10 min", else the report by its name, or
    /// by the value of its fact of one of a few (the category), "mail: 3
    /// in 10 min"; for a condition open, "code for 75 min"; for a day,
    /// "no mail today". Nil when none fits.
    static func short(_ p: Pattern, _ s: Seen) -> String? {
        if let limit = LimitsSource.short(s.name, s.facts) { return limit }
        let ones = (Signal.catalog[s.name]?.entry.facts ?? [:]).filter { if case .one = $0.value { true } else { false } }
        let subject = ones.keys.sorted().lazy.compactMap { s.facts[$0]?.string }.first ?? s.name.replacingOccurrences(of: "_", with: " ")
        switch s.kind {
        case .open(let since): return Narration.fit(["\(subject) for \(Narration.span(ms: s.at - since).short)"], name: "")
        case .day: return Narration.fit(["no \(subject) today"], name: "")
        case .signal: break
        }
        let r = Signal.Report(name: s.name, phase: s.phase, labels: s.labels, facts: s.facts, by: "")
        let said = String(EventLine.sentence(r).dropLast()).lowercasedFirst
        let count: String? = switch p {
        case .burst: "\(s.derived.recent) in 10 min"
        case .again: "\(s.derived.hour) in 1 h"
        case .many: "\(s.derived.today) today"
        default: nil
        }
        if let count { return Narration.fit(["\(said): \(count)", "\(subject): \(count)"], name: "") }
        return Narration.fit([said, s.phase == .end ? "\(subject) ended" : subject], name: "")
    }
}
