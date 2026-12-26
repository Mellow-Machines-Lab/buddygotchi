import Foundation
import MellowHarness

/// A remark: the one short thing Boop says about how now differs from
/// your usual (`Normals`), as text on a skit that plays anyway, so it adds
/// no interruption of its own. Its words are the pack's (`sign-lines/everyday.md`'s
/// `[remark …]` lines, `Signs.remarkRows`). A plain rule: the table here and
/// nowhere else (`RemarksTests` pins it).
public enum Remarks {
    /// Every remark there is, in the table's order: the first that fits wins.
    public static let all = ["fast", "slow", "first", "run", "five", "ten", "best", "lateOne", "early", "late", "soon", "longBreak"]

    /// At most one skit in this many carries a remark, so one stays special.
    public static let every = 3
    /// The Boop days a remark rests once shown.
    public static let restDays = 2
    /// A turn is fast under half your median, slow over twice it, with
    /// this many turns kept.
    public static let turnsNeeded = 10
    /// The first hour and breaks need this many kept; so does your best day.
    public static let daysNeeded = 5, breaksNeeded = 5
    /// Today's wins worth a word when they reach one of these, each a
    /// remark of its own, so a recorded sentence can say the number.
    public static let winCounts: [Int: String] = [5: "five", 10: "ten"]
    /// A win this many minutes past the hour you usually stop is a late one.
    public static let lateOneMinutes = 60
    /// What Boop says in a day fades, with no cutoff: its first Moments
    /// that speak, this many, all speak. From there a small one
    /// (`Asides.small`) or a routine one (`Asides.routineSays`) speaks less
    /// and less often the more Boop has said today, never never
    /// (`speaks`); one that doesn't shows its text in silence.
    public static let speaksFreely = 4

    /// The chance a small or a routine moment speaks, with
    /// `spokenToday` Moments that spoke before it on this Boop day.
    ///
    /// | Spoken today | It speaks |
    /// | --- | --- |
    /// | under 4 | always |
    /// | 8 | one time in 2 |
    /// | 16 | one in 4 |
    /// | 40 | one in 10 |
    public static func chance(spokenToday: Int) -> Double {
        spokenToday < speaksFreely ? 1 : Double(speaksFreely) / Double(spokenToday)
    }

    /// Whether the moment at the event `seq` speaks, by `chance`: the same
    /// answer for the same event, so a replay says what the day said.
    public static func speaks(spokenToday: Int, seq: Int) -> Bool {
        let roll = Double((UInt64(truncatingIfNeeded: seq) &* 0x9E37_79B9_7F4A_7C15) >> 11) / Double(1 << 53)
        return roll < chance(spokenToday: spokenToday)
    }
    /// The runs of wins worth a word: a few marks, since most wins make a
    /// run longer.
    public static let runsAt: Set<Int64> = [3, 5, 10, 25]
    /// Early or late by this many minutes against your usual first hour.
    public static let earlyLateMinutes = 45

    /// The remark on the skit `skit` at an event whose line has `facts`,
    /// against `usual` (your usual before it), `minutes` being the event's
    /// minutes after 5:00, on `quiet` or not; or nil for none.
    ///
    /// | Remark | On the skit | When | Needs |
    /// | --- | --- | --- | --- |
    /// | `fast` | `win` | This turn took under half your median turn | 10 turns kept |
    /// | `slow` | `win` | This turn took over twice your median turn | 10 turns kept |
    /// | `first` | `win` | This is today's first win | |
    /// | `run` | `win` | This is the 3rd, 5th, 10th or 25th win in a row (`Normals`' run: no failed turn between) | |
    /// | `five`, `ten` | `win` | Today's wins just reached 5, or 10 | |
    /// | `best` | `win` | Today's wins just passed your best day of the last 14 | 5 days kept |
    /// | `lateOne` | `win` | It's an hour or more past the hour you usually stop (`Normals.Usual.stop`) | 5 days kept |
    /// | `early` | `back` | The first time you show up today, 45 minutes or more before your median first hour; over the dream told | 5 days kept |
    /// | `late` | `back` | The same, 45 minutes or more after it | 5 days kept |
    /// | `soon` | `back` | You were away under half your median break | 5 breaks kept |
    /// | `longBreak` | `back` | You were away over twice your median break, and under 4 hours | 5 breaks kept |
    ///
    /// When two fit, the first in this order wins. At most one skit in
    /// three carries one (`every`, the count in `Normals`); `upset` and
    /// `fix` never do; on Quiet, none; nor with your usual empty, a new
    /// buddy's, so no Moment changes until there's a usual to differ from.
    /// A win's remarks are only for a turn that's a success with tools, the
    /// turns your usual counts. A `back`'s is its sign: it wins over the
    /// dream's sign and shows beside what happened while you were away,
    /// while the dream is still told (its narration, the hello played
    /// whole); a special day's sign wins over it (`MomentOutput.run`).
    /// One with no number says the same words each time, so it rests
    /// `restDays` once shown, and the next that fits takes its place.
    public static func pick(skit: String, facts: [String: JSONValue], usual: Normals.Usual, minutes: Int, quiet: Bool) -> String? {
        guard !quiet, !usual.isEmpty, usual.skitsSinceRemark.map({ $0 >= every - 1 }) ?? true else { return nil }
        return fitting(skit: skit, facts: facts, usual: usual, minutes: minutes)
            .first { number($0, usual: usual) != nil || !usual.remarkedLately.contains($0) }
    }

    /// Every remark that fits, in the table's order.
    static func fitting(skit: String, facts: [String: JSONValue], usual: Normals.Usual, minutes: Int) -> [String] {
        var out: [String] = []
        switch skit {
        case "win":
            // A part is missing: the aside tells that instead.
            if MomentRule.finishTags(facts).contains("partly") { break }
            let length = Normals.win(facts)
            if let length, usual.turnsMs.count >= turnsNeeded, let median = Normals.median(usual.turnsMs) {
                if length * 2 < median { out.append("fast") }
                if length > median * 2 { out.append("slow") }
            }
            if length != nil, usual.winsToday == 1 { out.append("first") }
            if runsAt.contains(usual.run) { out.append("run") }
            if length != nil {
                if let count = winCounts[usual.winsToday] { out.append(count) }
                if usual.winsADay.count >= daysNeeded, usual.winsToday == (usual.winsADay.max() ?? 0) + 1 { out.append("best") }
            }
            if let stop = usual.stop, minutes >= stop + lateOneMinutes { out.append("lateOne") }
        case "back":
            if facts[TranscriptView.firstTodayFact] != nil, facts[TranscriptView.owedFact] == nil, usual.firstMinutes.count >= daysNeeded,
               let median = Normals.median(usual.firstMinutes.map(Int64.init)) {
                if Int64(minutes) <= median - Int64(earlyLateMinutes) { out.append("early") }
                if Int64(minutes) >= median + Int64(earlyLateMinutes) { out.append("late") }
            }
            if let away = facts["away_ms"]?.int, usual.breaksMs.count >= breaksNeeded, let median = Normals.median(usual.breaksMs) {
                if away * 2 < median { out.append("soon") }
                if away > median * 2, away < Normals.breakUntilMs { out.append("longBreak") }
            }
        default: break
        }
        return out
    }

    /// The number a remark's words say as `{n}`, or nil for none: the run
    /// for `run`, today's wins for `best`.
    public static func number(_ remark: String, usual: Normals.Usual) -> Int? {
        switch remark {
        case "run": return usual.run > 0 ? Int(usual.run) : nil
        case "best": return usual.winsToday
        default: return nil
        }
    }
}
