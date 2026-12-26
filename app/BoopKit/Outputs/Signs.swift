import Foundation

/// What a buddy may hold up on a sign about your prompt: the pack's
/// captions (`sign-lines/everyday.md`) whose tags the prompt's reading has, each line
/// with `{words}` filled in once for each of your phrases (`{WORDS}` in
/// capitals), so your own words come back in the buddy's way: "still
/// broken :(", "'just', sure". The brain picks one, or none (`react.sign`).
public enum Signs {
    public static let questionKey = "react.sign"
    /// The most captions offered, the most of them your words, so a
    /// tagged caption (`named`, `frustrated`…) still has room, and the
    /// longest a sign shows in Latin columns (firmware `kSignGlyphs`).
    public static let maxOffered = 6, maxYourWords = 3, maxLength = 18

    /// A normal sign has two bytes per column on the wire. Halfwidth
    /// kana take one column but three bytes, so check both limits.
    static func fits(_ text: String) -> Bool {
        text.utf8.count <= 2 * maxLength && BoardState.width(text) <= maxLength
    }

    /// The signs a dream may hold up (`sign-lines/dreams.md`): the lines whose tags
    /// the day's `tags` (and the calendar's) all have, those with tags
    /// first, in the file's order, so the lines about the person come
    /// first, each once, at most `maxOffered`.
    public static func dreams(_ lines: [TaggedLine], tags: [String]) -> [String] {
        let on = Set(tags)
        let fit = lines.filter { $0.fits(on) && fits($0.text) }
        var seen: Set<String> = []
        return (fit.filter { !$0.tags.isEmpty } + fit.filter { $0.tags.isEmpty }).map(\.text)
            .filter { seen.insert($0).inserted }.prefix(maxOffered).map { $0 }
    }

    /// The tags a reading has for the buddy called `name`: its kind, tone
    /// and length, `named` when you said its name, and the calendar's
    /// (`Tags`, `night`, `friday`…). A `{words}` line needs no tag: it
    /// yields nothing without a phrase of yours.
    public static func tags(_ r: PromptReading, name: String, calendar: [String]) -> Set<String> {
        Set([r.kind?.rawValue, r.tone?.rawValue, r.length.rawValue, r.named.contains(name) ? "named" : nil].compactMap { $0 } + calendar)
    }

    /// The captions that fit `reading`, for the buddy called `name`,
    /// filled in, that fit a sign: your words in a tagged line first, then
    /// your words as they are, at most `maxYourWords` of them, then the
    /// tagged captions, then the rest, each once, at most `maxOffered`.
    /// What it may hold up for another buddy's gesture `kind`: `sign-lines/everyday.md`'s
    /// `[world]` lines and those for the kind, `[world cheer]`, the kind's first.
    public static func world(_ lines: [TaggedLine], kind: String) -> [String] {
        let on = Set(["world", kind])
        let fit = lines.filter { $0.tags.first == "world" && $0.fits(on) && fits($0.text) }
        return (fit.filter { $0.tags.count > 1 } + fit.filter { $0.tags.count == 1 }).map(\.text).prefix(maxOffered).map { $0 }
    }

    /// The word the board shows by the place to touch when a skit invites
    /// `touch`: `sign-lines/everyday.md`'s first `[invite tap]`, `[invite stroke]` or `[invite lift]` line,
    /// or nil for none, and then the glow alone.
    public static func invite(_ lines: [TaggedLine], touch: Skit.Invite.Touch) -> String? {
        lines.first { $0.tags == ["invite", touch.rawValue] && fits($0.text) }?.text
    }

    /// What Boop holds low when your words got no answer:
    /// `sign-lines/everyday.md`'s first `[lost]` line, or nil for none.
    public static func lost(_ lines: [TaggedLine]) -> String? {
        lines.first { $0.tags == ["lost"] }.flatMap { drawn($0.text) }.flatMap { $0.count <= LiveLines.asked ? $0 : nil }
    }

    /// What it may hold up for the remark `id` (`Remarks`): `sign-lines/everyday.md`'s
    /// `[remark fast]` lines, `{n}` filled in with `n`, each at most
    /// `maxLength`, each with the sentence that says it whole, if its row
    /// names one (`TaggedLine.take`). A line with `{n}` and no number is
    /// left out.
    public static func remarkRows(_ lines: [TaggedLine], _ id: String, n: Int? = nil) -> [(text: String, take: String?)] {
        lines.filter { $0.tags == ["remark", id] }.compactMap { line -> (text: String, take: String?)? in
            if line.text.contains("{n}"), n == nil { return nil }
            return drawn(line.text.replacingOccurrences(of: "{n}", with: n.map(String.init) ?? ""))
                .flatMap { fits($0) ? ($0, line.take) : nil }
        }
    }

    /// What it may hold up for the notice `kind`: `sign-lines/everyday.md`'s `[notice
    /// waiting]` lines, or `[notice waiting asked]` for a thread that asked
    /// you something, `{thread}` filled in, each at most `maxLength`, without
    /// the last one held up while another fits.
    public static func notice(_ lines: [TaggedLine], _ kind: String, thread: String? = nil, asked: Bool = false, avoiding: String? = nil) -> [String] {
        let pool = lines.filter { $0.tags == ["notice", kind] + (asked ? ["asked"] : []) }.compactMap { line -> String? in
            if line.text.contains("{thread}"), thread.flatMap(drawn) == nil { return nil }
            // The name as it came: its "…" is one mark, not three dots.
            return drawn(line.text)?.replacingOccurrences(of: "{thread}", with: thread ?? "")
        }.filter(fits)
        return pool.count > 1 ? pool.filter { $0 != avoiding } : pool
    }

    /// A day is `busy` from this many turns, and `quiet` before.
    static let busyFrom = 10

    /// The tag of a musing that calls you, true once you've given Boop no
    /// touch or word for hours and it hasn't just tried (`IdleBeat.reached`).
    public static let missedTag = "missed"

    /// The idle musings: `sign-lines/everyday.md`'s `[idle]` lines whose other tags the
    /// calendar and the kept answers (`tags`) and the day so far (`busy`
    /// or `quiet`, by its turns) all have, each at most `maxLength`; at
    /// most `maxOffered` of them, from a place in the file `roll` picks.
    /// Of those `shown` lately (the oldest first), the latest rest, half
    /// as many as fit. With `missed` among the tags, those that call you
    /// go alone. `every` one that's true, for a pass that names its own.
    public static func musings(_ lines: [TaggedLine], tags: [String], turns: Int, shown: [String] = [], roll: UInt64 = 0, every: Bool = false) -> [String] {
        let on = Set(tags + ["idle", turns >= busyFrom ? "busy" : "quiet"])
        let calls = lines.filter { $0.tags.contains(missedTag) && $0.fits(on) }
        let fit = (calls.isEmpty ? lines : calls).filter { $0.tags.contains("idle") && $0.fits(on) }.compactMap { line in drawn(line.text).flatMap { fits($0) ? $0 : nil } }
        if every { return fit }
        let rest = Set(shown.filter(fit.contains).suffix(fit.count / 2)), fresh = fit.filter { !rest.contains($0) }
        guard !fresh.isEmpty else { return [] }
        let from = Int(NoticingRules.mixed(roll) % UInt64(fresh.count))
        return (fresh[from...] + fresh[..<from]).prefix(maxOffered).map { $0 }
    }

    public static func offered(_ lines: [TaggedLine], reading: PromptReading, name: String = CharacterPack.active.name,
                               calendar: [String]) -> [String] {
        let on = tags(reading, name: name, calendar: calendar)
        let fit = lines.filter { $0.fits(on) }
        func filled(_ line: TaggedLine) -> [String] {
            guard line.hasWords else { return [line.text] }
            return reading.phrases.map {
                line.text.replacingOccurrences(of: "{words}", with: $0).replacingOccurrences(of: "{WORDS}", with: $0.uppercased())
            }
        }
        func rank(_ line: TaggedLine) -> Int { (line.hasWords ? 0 : 2) + (line.tags.isEmpty ? 1 : 0) }
        var seen: Set<String> = []
        func captions(_ ranks: [Int], max: Int) -> [String] {
            var out: [String] = []
            for r in ranks {
                for text in fit.filter({ rank($0) == r }).flatMap(filled).compactMap(drawn)
                where out.count < max && fits(text) && seen.insert(text.lowercased()).inserted {
                    out.append(text)
                }
            }
            return out
        }
        let words = captions([0, 1], max: maxYourWords)
        return words + captions([2, 3], max: maxOffered - words.count)
    }

    /// What a buddy may hold up replying `reply` to what you said: the
    /// pack's lines for it (`sign-lines/replies.md`) that fit the calendar's and the
    /// moment's tags, only those with the most of the moment's and of
    /// what you said (`MomentOutput.replyTags`: a `nap` while an agent works beats a
    /// plain one), the calendar's joining the plain ones (a night `bye`
    /// among the rest, so it's not the only one all night), a line with
    /// `{words}` once for each of `phrases`, and not `avoiding` (the last
    /// reply's) while another fits. `{turns}` is today's turns: a line that
    /// needs them is left out under 2.
    public static func replies(_ lines: [TaggedLine], _ reply: String, calendar: [String], phrases: [String] = [],
                               avoiding: String? = nil, turns: Int = 0) -> [String] {
        let on = Set([reply] + calendar)
        let fit = lines.filter { $0.tags.first == reply && $0.fits(on) }
        // A low mood counts twice: "ok..." beats a chirp that fits your words.
        func moment(_ line: TaggedLine) -> Int {
            line.tags.dropFirst().reduce(0) { $0 + (Days.calendarTags.contains($1) ? 0 : $1 == MomentOutput.lowTag ? 2 : 1) }
        }
        guard let most = fit.map(moment).max() else { return [] }
        var pool: [String] = []
        for line in fit where moment(line) == most {
            if line.text.contains("{turns}"), turns < 2 { continue }
            let plain = line.text.replacingOccurrences(of: "{turns}", with: String(turns))
            let texts = line.hasWords ? phrases.map { plain.replacingOccurrences(of: "{words}", with: $0) } : [plain]
            for text in texts.compactMap(drawn) where fits(text) && !pool.contains(text) { pool.append(text) }
        }
        if pool.count > 1 { pool.removeAll { $0 == avoiding } }
        return pool
    }

    /// What a buddy may hold up on a special day's hello: `sign-lines/everyday.md`'s
    /// `[special]` lines, picked by `tags` as a reply's are (a `low` line
    /// beats a plain one), `{day}` filled in with the day's `words`
    /// (`happy holidays!`). A line with no words holds up nothing, which
    /// is how the pack lets the day go by.
    public static func specialDay(_ lines: [TaggedLine], words: String, tags: [String]) -> [String] {
        let filled = lines.map { TaggedLine(tags: $0.tags, text: $0.text.replacingOccurrences(of: "{day}", with: words)) }
        return replies(filled, "special", calendar: tags).filter { !$0.isEmpty }
    }

    /// What a buddy holds up replying `reply` to what you said, with no
    /// brain to pick: one of `replies`' lines at random, never one with
    /// your words. Nil when none fits.
    public static func reply(_ lines: [TaggedLine], _ reply: String, calendar: [String], avoiding: String? = nil,
                             turns: Int = 0, rng: inout SplitMix64) -> String? {
        let pool = replies(lines, reply, calendar: calendar, avoiding: avoiding, turns: turns)
        return pool.isEmpty ? nil : pool[rng.int(in: 0...(pool.count - 1))]
    }

    /// The longest phrase of what you said that a reply's sign plays back.
    public static let maxPhrase = 12

    /// What you said, as phrases a reply's line may play back (`{words}`):
    /// the whole of it and each of its parts between marks, lowercased, with
    /// the buddy's name taken out, each at most `maxPhrase` characters.
    /// "Hello!" gives `hello`, and "thanks, boop" gives `thanks`.
    public static func phrases(of said: String, name: String = CharacterPack.active.name) -> [String] {
        let marks = CharacterSet(charactersIn: ",.?!;:，。？！；：、")
        let parts = [said] + said.components(separatedBy: marks)
        var out: [String] = []
        for part in parts {
            let words = part.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "'" }
                .map(String.init).filter { $0 != name.lowercased() }
            let phrase = words.joined(separator: " ")
            if !phrase.isEmpty, phrase.count <= maxPhrase, let text = drawn(phrase), fits(text), !out.contains(text) {
                out.append(text)
            }
        }
        return out
    }

    /// Typed marks the board's fonts don't have, as the plain ones they
    /// stand for.
    static let plain: [Unicode.Scalar: String] = [
        "\u{2018}": "'", "\u{2019}": "'", "\u{201C}": "\"", "\u{201D}": "\"", "\u{2013}": "-", "\u{2014}": "-",
        "\u{2026}": "...", "\u{00A0}": " ",
    ]

    /// `text` as a sign draws it, or nil where the board would draw any of
    /// it as "?": precomposed (an accent typed as its own mark joins its
    /// letter), with curly quotes, dashes, an ellipsis and a no-break
    /// space made plain. The fonts have printable ASCII, "·" and CJK.
    /// The board folds Latin-1 letters to plain ones in `render::foldText`.
    public static func drawn(_ text: String) -> String? {
        var out = ""
        for s in text.precomposedStringWithCanonicalMapping.unicodeScalars {
            let mark = plain[s] ?? String(s)
            guard mark.unicodeScalars.allSatisfy({ (0x20...0x7E).contains($0.value) || $0.value == 0xB7
                || (0xC0...0xFF).contains($0.value) || BoardState.isCJK($0) })
            else { return nil }
            out += mark
        }
        return out
    }
}
