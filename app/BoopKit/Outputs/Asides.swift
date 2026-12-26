import Foundation
import MellowHarness

/// An aside: the one short sentence Boop shows about what just happened,
/// with the context in it ("Yay, writing the report, done!", "Oh man, the
/// tests failed again."), in its own voice. It's the agent's offered line
/// when it gave one that fits (`MomentRule.offeredLine`), else one of the
/// pack's (`sign-lines/everyday.md`'s `[aside …]` rows), picked here by plain rules,
/// never by the brain, and it never goes to the brain. It shows as text,
/// low, where Boop doesn't say a sentence aloud (`MomentOutput.run`).
public enum Asides {
    /// The longest an aside is: what the low sign holds, in two rows of
    /// `rowLength` at most.
    public static let maxLength = NoteRules.signMax, rowLength = 26, rows = 2
    /// The longest `{what}` is: a status card's `doing` whole.
    public static let whatLength = 24
    /// The moment a failed check has its aside at before its skit plays.
    public static let oops = "oops"
    /// Your making up with an upset, cross or sad: what Boop says when
    /// your stroke or your words took a step off it and it holds
    /// (`MoodOutput.eased`), and when they ended it.
    public static let stillCross = "still_cross", stillSad = "still_sad", madeUp = "made_up"
    /// An agent's turn was cut off (`MomentRule.cutOff`): `{what}` is the
    /// agent, and its tag the error's class.
    public static let cutOff = "cut_off"
    static let errorFact = "error"
    /// The facts `tags` reads for those: whether it's the first step of
    /// this upset (the row with the tip), what you did, and whether the
    /// upset was your doing.
    static let firstFact = "making_up_first", byFact = "making_up_by", moodFact = "making_up_mood", yoursFact = "making_up_yours"
    /// The moment for `eased`, and the facts its tags read.
    public static func makingUp(_ eased: MoodOutput.Eased) -> (moment: String, facts: [String: JSONValue]) {
        let moment = eased.left == 0 ? madeUp : eased.mood == MomentRule.sad ? stillSad : stillCross
        return (moment, [firstFact: .bool(eased.first), byFact: .string(eased.cue == .stroke ? "touch" : "words"), moodFact: .string(eased.mood),
                         yoursFact: .bool(eased.yours)])
    }
    /// Whether the skit playing is a routine win: the `win` skit at a turn
    /// the pack doesn't make a big one (`MomentRule.bigWin`).
    public static func routineWin(skit: Skits.Play?, facts: [String: JSONValue]) -> Bool {
        skit?.skit.id == "win" && !MomentRule.bigWin(facts)
    }

    /// Whether the moment is routine, something that happens all day: a
    /// routine win, a check failing but for its third time in a row, one passing
    /// after a single failure, a turn that
    /// plainly failed, but for its thread's `failsWorthWords`th failure in
    /// a row (`TranscriptView.failsInARowFact`), and you back from a short
    /// break that isn't the first of the day (`MomentRule.backSpeaks`). It
    /// says its sentence only now and then (`routineSays`). What isn't
    /// routine always may speak: a big win, a third
    /// failure in a row, an agent that gave up, a very long turn failing,
    /// a hard fix, a long away. Of the rules' own Moments (`ruled`), small talk
    /// is routine (`NoticingRules.small`).
    public static func routine(skit: Skits.Play?, slot: RulesDecision.Slot, facts: [String: JSONValue],
                               ruled: MomentOutput.Ruled? = nil) -> Bool {
        ruled?.noticing?.small == true || routineWin(skit: skit, facts: facts) || slot == .checkFailed
            || (slot == .checkFixed && (facts["failed_before"]?.int ?? 0) < MomentRule.hardFrom)
            || (slot == .failed && failsInARow(facts) < failsWorthWords)
            || (slot == .checkFailing && skit == nil)
            || (skit?.skit.id == "back" && !MomentRule.backSpeaks(facts))
    }

    /// A thread's failed turns in a row from which a failure isn't
    /// routine: the third is worth words, and the owner wants them.
    public static let failsWorthWords = 3

    /// After a routine moment spoke, the next routine one keeps quiet this long.
    public static let routineRestMs: Int64 = 30 * 60_000

    /// Whether a routine moment (`routine`) says its sentence, given how
    /// long ago the last routine moment spoke (nil for none yet) and
    /// whether the day's speech has faded at it (`Remarks.speaks`, rolled
    /// by the event, so a replay says what the day said). The rule for
    /// all routine moments, here and nowhere else:
    ///
    /// | Last routine moment that spoke | The day's fade | It says |
    /// | --- | --- | --- |
    /// | under 30 min ago | any | no sentence: its text, and a skit's own take (a win's or a fix's one word by `winWordSays`); you back, its move alone |
    /// | 30 min or more ago, or none yet | faded | the same, no sentence |
    /// | 30 min or more ago, or none yet | not faded | its sentence, as any moment does |
    ///
    /// So Boop's own recorded lines for the everyday still come out, at
    /// most about twice an hour and fewer as the day goes on, never one
    /// after another.
    public static func routineSays(sinceLastMs: Int64?, faded: Bool) -> Bool {
        !faded && (sinceLastMs.map { $0 >= routineRestMs } ?? true)
    }

    /// A win's or a fix's one word comes only after this long with nothing said, and
    /// less often as the day's speech fades: now and then, not at each.
    public static let winWordRestMs: Int64 = 10 * 60_000
    public static func winWordSays(sinceSaidMs: Int64?, faded: Bool) -> Bool {
        !faded && (sinceSaidMs.map { $0 >= winWordRestMs } ?? true)
    }

    /// The moment an aside is for, by the skit playing (`Skits.play`) at
    /// `slot`, or nil for none.
    ///
    /// | The moment | When | `{what}` | `{n}` | Its tags, when true |
    /// | --- | --- | --- | --- | --- |
    /// | `win` | the `win` skit: a long turn done | the work (`work`) | failed checks on the way | `long` a huge turn (`MomentRule.huge`), `hard` a hard-won one (`hardWon`); in a low mood (`Fit.low`: cross, sad, lonely) only `glum`; with a part missing (`MomentRule.finishTags`) only `partly`, and `glum` |
    /// | `upset` | the `upset` skit: a turn failed or gave up, or a check failing the 3rd time in a row | the work, or the check | the check's failures in a row, or the thread's failed turns | `check` a check, `stuck` gave up, `long` a very long turn, `again` the thread's `failsWorthWords`th failed turn in a row or later, `swear` when the skit swears |
    /// | `fix` | the `fix` skit: a check passing after it failed | the check | its failures before | `hard` after 2 or more |
    /// | `oops` | a check failing with no skit: the 1st or 2nd time in a row, or past the 3rd | the check | its failures in a row | `again` the 2nd, `more` past the 3rd |
    /// | `cut_off` | a turn cut off from outside (`MomentRule.cutOff`) | the agent | | the error's class: `auth`, `rate_limit`, `overloaded`, `api_error`, `network`, `timeout` |
    /// | `back` | the `back` skit: you back after a break; a sentence only | | | `soon` a short break, `hour` away an hour or more, `days` a day or more |
    /// | `ship` | a push that went out; a sentence only | | | |
    /// | `goodnight` | good night at your lock (`MomentOutput.ruled`); a sentence only | | | |
    /// | `boom`, `better` | an invite's payoff: the high five's, the stroke's after a failure (`payoff`); a sentence only, said by the board as your touch lands | | | |
    /// | `still_cross`, `still_sad` | your stroke or your words took a step off an upset and it holds (`makingUp`) | | | `tip` the first such step of this upset, whose row says what would help; `touch` or `words`, what you did; `yours` when the upset was your doing |
    /// | `made_up` | your stroke or your words ended an upset | | | `cross` or `sad`, the upset; `yours` as above |
    /// | `pet`, `woken`, `lifted`, `quick` | Boop for itself: asking for a pet, woken by a poke, picked up, answered quickly; a sentence only | | | |
    ///
    /// A row may also name the check it's for (`tests`, `build`,
    /// `deploy`) or a time of day the calendar has (`night`): it fits only
    /// then, and those tags never count toward the most.
    ///
    /// Of the rows whose tags are all true, those with the most tags are
    /// the pool, as replies' are (`Signs.replies`); a row that doesn't fit
    /// the low sign filled in is left out, and so is the last row said
    /// while another fits. Where the board can play some of them whole
    /// (`voiced`: the row names a take, `TaggedLine.take`, recorded for the
    /// face), only those are the pool, so what it says and what it shows
    /// are one choice; where none, the rows as if no take were named, and
    /// `back` and `ship` none. None on Quiet, but for making up.
    public static func moment(skit: Skits.Play?, slot: RulesDecision.Slot) -> String? {
        if let skit { return ["win", "upset", "fix"].contains(skit.skit.id) ? skit.skit.id : nil }
        return slot == .checkFailed || slot == .checkFailing ? oops : nil
    }

    /// The tags that only say where a row fits, never counted toward the
    /// most: a check's name and the calendar's.
    static func filters(_ tags: [String]) -> Int {
        tags.filter { TranscriptView.checks.contains($0) || Days.calendarTags.contains($0) }.count
    }

    /// An aside as picked: the row as written, and filled in.
    public struct Pick: Equatable, Sendable {
        public var row: String
        public var text: String
    }

    /// What a finished turn was, in plain words, as the agent itself put
    /// it, the first there is: its last status card's `doing` this turn
    /// ("writing the report"); its result card's headline, unless it says
    /// an outcome ("nav fixed"); its last work act ("the tests"), where
    /// that was the job; the thread's name; that act; or its project's.
    public static func work(doing: String?, headline: String?, act: String?, isJob: Bool = false, thread: String?, project: String?) -> String? {
        if let doing = plain(doing) { return doing }
        if let headline = plain(headline), !saysOutcome(headline) { return headline }
        let act = act.map { "the \($0)" }
        return (isJob ? act : nil) ?? plain(thread) ?? act ?? plain(project)
    }

    /// Whether a headline already says how it came out ("nav overflow
    /// fixed", "all green"): then "done" after it says it twice.
    static func saysOutcome(_ text: String) -> Bool {
        let last = text.lowercased().split(separator: " ").last.map(String.init) ?? ""
        return last.hasSuffix("ed") || ["done", "green", "ok", "passing", "works", "shipped", "up"].contains(last)
            || text.contains(where: \.isNumber)
    }

    /// `text` trimmed, drawable and cut to `whatLength` at a word, or nil.
    static func plain(_ text: String?) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty, let drawn = Signs.drawn(text) else { return nil }
        return WorkStream.clip(drawn, whatLength)
    }

    /// The tags true of the moment `moment` at `slot`, its event's line
    /// having `facts`, in the lasting `mood`.
    static func tags(_ moment: String, slot: RulesDecision.Slot, facts: [String: JSONValue], mood: String, swears: Bool) -> Set<String> {
        let before = facts["failed_before"]?.int ?? 0
        var on: Set<String> = []
        switch moment {
        case "win":
            if MomentRule.finishTags(facts).contains("partly") { return Fit.low(mood) ? ["partly", "glum"] : ["partly"] }
            if Fit.low(mood) { return ["glum"] }
            if MomentRule.huge(facts) { on.insert("long") }
            if MomentRule.hardWon(facts) { on.insert("hard") }
        case "upset":
            if slot == .checkFailing { on.insert("check") }
            if slot == .gaveUp { on.insert("stuck") }
            if slot == .failedVeryLong { on.insert("long") }
            if failsInARow(facts) >= failsWorthWords { on.insert("again") }
            if swears { on.insert("swear") }
        case "fix":
            if before >= 2 { on.insert("hard") }
        case oops:
            if before > 0 { on.insert(before == 1 ? "again" : "more") }
        case cutOff:
            if let error = facts[errorFact]?.string { on.insert(error) }
        case stillCross, stillSad:
            if facts[firstFact]?.bool == true { on.insert("tip") }
            if let by = facts[byFact]?.string { on.insert(by) }
            if facts[yoursFact]?.bool == true { on.insert("yours") }
        case madeUp:
            if let mood = facts[moodFact]?.string { on.insert(mood) }
            if facts[yoursFact]?.bool == true { on.insert("yours") }
        default: break
        }
        if let topic = facts["topic"]?.string, TranscriptView.checks.contains(topic) { on.insert(topic) }
        return on
    }

    /// `{what}` at a moment whose event's line has `facts`: a check's
    /// name ("the tests"); else the turn's `work`, a gerund's first letter
    /// small, so it sits inside a sentence; else the thread's.
    static func what(_ facts: [String: JSONValue], work: String?) -> String? {
        if let topic = facts["topic"]?.string, TranscriptView.checks.contains(topic) { return "the \(topic)" }
        guard let work = plain(work) ?? plain(facts["thread"]?.object?["name"]?.string) else { return nil }
        let first = work.split(separator: " ").first.map(String.init) ?? ""
        return first.lowercased().hasSuffix("ing") ? work.prefix(1).lowercased() + work.dropFirst() : work
    }

    /// `{n}`: a failing check's failures in a row, a failed turn's on its
    /// thread, a fixed check's failures before, or a win's failed checks.
    static func number(_ moment: String, facts: [String: JSONValue]) -> Int? {
        let before = Int(facts["failed_before"]?.int ?? 0)
        switch moment {
        case "fix": return before > 0 ? before : nil
        case "win": return (facts["checks_failed"]?.int).map(Int.init).flatMap { $0 > 0 ? $0 : nil }
        default: return facts["failed_before"] != nil ? before + 1 : failsInARow(facts) > 0 ? failsInARow(facts) : nil
        }
    }

    /// A finish's failed turns in a row on its thread (`TranscriptView.failsInARowFact`).
    static func failsInARow(_ facts: [String: JSONValue]) -> Int { Int(facts[TranscriptView.failsInARowFact]?.int ?? 0) }

    /// The low sign holds `maxLength` bytes in `rows` rows of at most
    /// `rowLength` Latin columns each, broken at spaces.
    public static func fits(_ text: String) -> Bool {
        guard text.utf8.count <= maxLength else { return false }
        var rows = 0, row = 0
        for word in text.split(separator: " ") {
            let width = BoardState.width(String(word))
            if row > 0, row + 1 + width <= rowLength {
                row += 1 + width
            } else {
                guard width <= rowLength else { return false }
                rows += 1
                row = width
            }
        }
        return rows <= Self.rows
    }

    /// A row filled in: `{what}` and `{n}`, each sentence with a capital,
    /// or nil when it needs one it hasn't got, or doesn't fit.
    static func filled(_ row: String, what: String?, n: Int?) -> String? {
        if row.contains("{what}"), what == nil { return nil }
        if row.contains("{n}"), n == nil { return nil }
        let text = row.replacingOccurrences(of: "{what}", with: what ?? "").replacingOccurrences(of: "{n}", with: n.map(String.init) ?? "")
        guard let drawn = Signs.drawn(text), !drawn.isEmpty else { return nil }
        // Each sentence starts with a capital, a filled-in one too.
        var line = "", starts = true
        for ch in drawn {
            line += starts && ch.isLetter ? ch.uppercased() : String(ch)
            if ch.isLetter || ch.isNumber { starts = false } else if ".!".contains(ch) { starts = true }
        }
        return fits(line) ? line : nil
    }

    /// The pack's aside at `moment`, or nil for none: one of `pool`'s, not
    /// `avoiding` (the last row shown) while another fits, by `rng`.
    public static func pick(_ rows: [TaggedLine], moment: String, slot: RulesDecision.Slot, facts: [String: JSONValue], work: String? = nil,
                            calendar: [String] = [], mood: String, swears: Bool, quiet: Bool, avoiding: String? = nil,
                            rng: inout SplitMix64) -> Pick? {
        let pool = pool(rows, moment: moment, slot: slot, facts: facts, work: work, calendar: calendar, mood: mood, swears: swears, quiet: quiet)
        let fresh = pool.count > 1 ? pool.filter { $0.row != avoiding } : pool
        return fresh.count < 2 ? fresh.first : fresh[rng.int(in: 0...(fresh.count - 1))]
    }

    /// Every aside `pick` may show at `moment`, filled in.
    public static func pool(_ rows: [TaggedLine], moment: String, slot: RulesDecision.Slot, facts: [String: JSONValue], work: String? = nil,
                            calendar: [String] = [], mood: String, swears: Bool, quiet: Bool) -> [Pick] {
        guard !quiet else { return [] }
        let on = tags(moment, slot: slot, facts: facts, mood: mood, swears: swears).union(["aside", moment]).union(calendar)
        let what = what(facts, work: work), n = number(moment, facts: facts)
        // A low mood's win has only its glum rows (`Fit`).
        let glum = on.contains("glum")
        let fit = rows.filter { $0.tags.count >= 2 && $0.tags[0] == "aside" && $0.tags[1] == moment && $0.fits(on)
            && (!glum || $0.tags.contains("glum")) }
            .compactMap { row in
                filled(row.text, what: what, n: n).map { (pick: Pick(row: row.text, text: $0), tags: row.tags.count - filters(row.tags)) }
            }
        guard let most = fit.map(\.tags).max() else { return [] }
        return fit.filter { $0.tags == most }.map(\.pick)
    }
}
