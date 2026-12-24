import Foundation

/// What Boop's written lines keep to: how long one is and how far apart
/// two are said, the last days as the writers read them, and a model's
/// typography made plain. The writer is the writer (`LineWriter`); an agent's
/// own line (the card's `boop_lines`) only shows.
public enum LiveLines {
    /// The shortest time between two lines: one is never said over another.
    public static let breathMs: Int64 = 3000
    /// What the writer is asked to keep to: under a low sign's room
    /// (`NoteRules.signMax`), since it counts loosely.
    public static let asked = 34

    /// A day as the page says it, counts only.
    public static func lately(_ d: DayDigest) -> String {
        var parts = ["\(d.weekday): here \(d.first) to \(d.last)", turns(d.turns)]
        if d.failed > 0 { parts.append("\(d.failed) failed") }
        // The agent may say it, so a folder named like an id is left out.
        let projects = d.threads.filter { !looksLikeAnID($0.key) }.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(3)
        if !projects.isEmpty { parts.append("on " + projects.map { "\($0.key) (\(turns($0.value)))" }.joined(separator: ", ")) }
        if let worst = d.failing.filter({ !looksLikeAnID($0.key) }).max(by: { ($0.value, $1.key) < ($1.value, $0.key) }), worst.value > 1 {
            parts.append("\(worst.key) kept failing (\(worst.value) times)")
        }
        if let sore = d.frustrated.filter({ !looksLikeAnID($0.key) }).max(by: { ($0.value, $1.key) < ($1.value, $0.key) }) { parts.append("sounded fed up on \(sore.key)") }
        if d.isLate { parts.append("stayed late") }
        if d.strokes == 0, d.pokes == 0 { parts.append("never touched \(Self.it)") } else { parts.append("touched \(Self.it) \(times(d.strokes + d.pokes))") }
        return parts.joined(separator: ", ")
    }

    static let it = "the pet"

    private static func turns(_ n: Int) -> String { n == 1 ? "1 turn" : "\(n) turns" }
    private static func times(_ n: Int) -> String { n == 1 ? "once" : "\(n) times" }

    /// A folder named like an id, a cloud session's or a hash: a run of ten
    /// or more letters and digits with three digits or more. Not a name to
    /// say out loud.
    static func looksLikeAnID(_ name: String) -> Bool {
        name.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains { $0.count >= 10 && $0.filter(\.isNumber).count >= 3 }
    }

    /// A line with a model's typography made plain: straight quotes, three
    /// dots, a hyphen for a dash.
    static func plain(_ text: String) -> String {
        var t = text
        for (from, to) in [("\u{2019}", "'"), ("\u{2018}", "'"), ("\u{201C}", ""), ("\u{201D}", ""), ("\u{2026}", "..."),
                           ("\u{2014}", "-"), ("\u{2013}", "-")] {
            t = t.replacingOccurrences(of: from, with: to)
        }
        return t
    }
}
