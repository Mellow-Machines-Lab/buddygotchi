import Foundation

/// What you may say to Boop, and the reply each thing gets: the pack's
/// table (`steering/words.md`, whose header has the format). Code finds a
/// phrase by general rules and knows none of its own, so what Boop
/// understands changes with no code.
public struct SaidWords: Equatable, Sendable {
    /// What the table made of what you said.
    public struct Reading: Equatable, Sendable {
        /// The row's reply: one of `MomentOutput.replies`, or `dunno`,
        /// `listen` or `mood`.
        public var reply: String
        /// The row's other tags.
        public var tags: Set<String> = []
        /// What a reply of `huh` is to these words: `dunno` to a question,
        /// `listen` to a few plain words, else `huh`.
        public var miss = "huh"
    }

    /// One word of a phrase, or of what you said (then with no `any`).
    private struct Word: Equatable, Sendable {
        var text: String
        /// Turned into its opposite by a "not" before it.
        var turned = false
        /// The set it's any word of, for `<set>`.
        var any: String?
        var gap: Bool { text == "..." }
    }

    private struct Phrase: Equatable, Sendable {
        var tags: [String]
        /// Only in a question; the whole of a part.
        var asks = false, whole = false
        var words: [Word] = []
        /// With no Latin letter: found anywhere, as it's written.
        var written: String?
    }

    /// What you said between two marks.
    private struct Part {
        var words: [Word]
        /// Whether it's a question, and whether it starts as one.
        var question = false, startsAsking = false
    }

    private var phrases: [Phrase] = []
    private var sets: [String: Set<String>] = [:]
    private var opposite: [String: String] = [:]
    /// The words that turn into another by a "not".
    private var turns: Set<String> = []
    private var filler: Set<String> = [], asking: Set<String> = [], nots: Set<String> = [], known: Set<String> = []
    /// The words of ordinary sentences, which alone name no thread of
    /// yours: the `[common]` row's, and every set's.
    public private(set) var common: Set<String> = []
    /// The words that only hold a sentence together, and tell nothing apart.
    var grammar: Set<String> { filler.union(asking) }
    /// The replies that answer what you say, not what you ask.
    private var said: Set<String> = []
    private var breaks: [[String]] = []
    private var spelled: [String: [String]] = [:]
    private var endings: [Ending] = []
    private struct Ending: Equatable, Sendable { var end: String, words: [String] }

    /// The tag of a row that counts only while an agent waits for you, and
    /// the sets your open threads' names join.
    static let whenWaiting = "when=waiting", threadSets = ["work", "thread"]
    /// How far a "not" reaches, in words before a phrase and before a word
    /// it turns; the words a `...` skips; and how many different words with
    /// no row are still something you told it.
    static let notReach = 3, turnReach = 4, gapMost = 3, toldFrom = 3

    public init(_ rows: [TaggedLine] = []) {
        var replies: [(tags: [String], text: String)] = []
        for row in rows {
            let list = Self.fold(row.text).components(separatedBy: " | "), words = Self.split(row.text)
            switch row.tags.first {
            case "set"?: if row.tags.count > 1 { sets[row.tags[1]] = Set(words) }
            case "opposite"?:
                for pair in list.map(Self.split) where pair.count == 2 {
                    opposite[pair[0]] = pair[1]
                    opposite[pair[1]] = pair[0]
                }
            case "filler"?: filler.formUnion(words)
            case "question"?: asking.formUnion(words)
            case "said"?: said.formUnion(words)
            case "common"?: common.formUnion(words)
            case "not"?: nots.formUnion(words)
            case "break"?: breaks += list.map(Self.split)
            case "spell"?:
                for pair in list.map({ $0.components(separatedBy: " = ") }) where pair.count == 2 {
                    if pair[0].hasPrefix("'") || pair[0] == "n't" { endings.append(Ending(end: pair[0], words: Self.split(pair[1]))) } else {
                        spelled[pair[0]] = Self.split(pair[1])
                    }
                }
            case .some: replies += list.map { (row.tags, $0) }
            case nil: break
            }
        }
        turns = opposite.keys.reduce(into: []) { $0.formUnion(sets[$1] ?? []) }
        known = sets.values.reduce(into: asking.union(nots).union(filler)) { $0.formUnion($1) }
        common.formUnion(known)
        for key in spelled.keys { known.formUnion(Self.split(key)) }
        let bare = replies.map { tags, text -> (Phrase, String) in
            var phrase = Phrase(tags: tags), text = text
            if text.hasPrefix("?") { (phrase.asks, text) = (true, String(text.dropFirst())) }
            if text.hasPrefix("=") { (phrase.whole, text) = (true, String(text.dropFirst())) }
            if !text.unicodeScalars.contains(where: { ("a"..."z").contains($0) }) { phrase.written = text }
            return (phrase, text)
        }
        for (phrase, text) in bare where phrase.written == nil {
            known.formUnion(Self.split(text).filter { !$0.hasPrefix("<") && $0 != "..." })
        }
        phrases = bare.map { phrase, text in
            var phrase = phrase
            if phrase.written == nil { phrase.words = turned(tokens(text)) }
            return phrase
        }
    }

    /// Every tag a reply's row has, but its reply.
    public var tags: Set<String> { phrases.reduce(into: []) { $0.formUnion($1.tags.dropFirst()) } }
    /// Every reply a row gives.
    public var replies: Set<String> { Set(phrases.map { $0.tags[0] }) }

    /// The first row with a phrase that's in `words`, given the words in
    /// them that name an open thread of yours, and whether an agent
    /// `waits` for you.
    public func read(_ words: String, names: Set<String> = [], waits: Bool = false) -> Reading {
        let text = Self.fold(words), parts = self.parts(text)
        let all = Set(parts.flatMap { $0.words.map(\.text) })
        let miss = parts.contains(where: \.question) ? "dunno"
            : all.count >= Self.toldFrom && !all.isDisjoint(with: known.union(names)) ? "listen" : "huh"
        for phrase in phrases where waits || !phrase.tags.contains(Self.whenWaiting) {
            let found = phrase.written.map(text.contains) ?? parts.contains { part in
                (part.question || !phrase.asks)
                    && finds(phrase, in: part.words, names: names, first: part.startsAsking && said.contains(phrase.tags[0]))
            }
            if found { return Reading(reply: phrase.tags[0], tags: Set(phrase.tags.dropFirst()).subtracting([Self.whenWaiting]), miss: miss) }
        }
        return Reading(reply: miss, miss: miss)
    }

    // MARK: Finding a phrase

    /// Whether `phrase` is in `words`; with `first`, only if no question
    /// word comes before it.
    private func finds(_ phrase: Phrase, in words: [Word], names: Set<String>, first: Bool) -> Bool {
        for start in words.indices {
            if first, words[..<start].contains(where: { asking.contains($0.text) }) { return false }
            if phrase.whole, words[..<start].contains(where: { !filler.contains($0.text) }) { return false }
            guard let end = end(of: phrase.words[...], in: words, from: start, names: names, starts: true) else { continue }
            if phrase.whole, words[end...].contains(where: { !filler.contains($0.text) }) { continue }
            if words[max(0, start - Self.notReach)..<start].contains(where: { nots.contains($0.text) }) { continue }
            return true
        }
        return false
    }

    /// Where `phrase` ends in `words` if it starts at `i`, or nil.
    private func end(of phrase: ArraySlice<Word>, in words: [Word], from i: Int, names: Set<String>, starts: Bool = false) -> Int? {
        guard let next = phrase.first else { return i }
        let rest = phrase.dropFirst()
        if next.gap {
            if rest.isEmpty { return words.count }
            var skipped = 0, j = i
            while j <= words.count, skipped <= Self.gapMost {
                if let end = end(of: rest, in: words, from: j, names: names) { return end }
                if j < words.count, !filler.contains(words[j].text) { skipped += 1 }
                j += 1
            }
            return nil
        }
        guard i < words.count else { return nil }
        if matches(words[i], next, names), let end = end(of: rest, in: words, from: i + 1, names: names) { return end }
        return !starts && filler.contains(words[i].text) ? end(of: phrase, in: words, from: i + 1, names: names) : nil
    }

    private func matches(_ word: Word, _ wanted: Word, _ names: Set<String>) -> Bool {
        guard let set = wanted.any else { return word.text == wanted.text && word.turned == wanted.turned }
        let isIn = sets[set]?.contains(word.text) == true || (Self.threadSets.contains(set) && names.contains(word.text))
        if isIn, word.turned == wanted.turned { return true }
        guard word.turned, !wanted.turned, let other = opposite[set] else { return false }
        return sets[other]?.contains(word.text) == true
    }

    // MARK: Reading the words

    /// Lower case, with no accents and plain quotes.
    private static func fold(_ s: String) -> String {
        s.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").folding(options: .diacriticInsensitive, locale: nil)
    }

    private static func split(_ s: String) -> [String] { s.split(separator: " ").map(String.init) }

    private static let marks = Set(",.!?;:…\n—()¡¿，。！？"), questionMarks: Set<Character> = ["?", "？"]

    /// What you said, cut at its marks and at the `[break]` words.
    private func parts(_ text: String) -> [Part] {
        var raw: [(String, Bool)] = [], piece = "", asks = false, ended = false
        for c in text {
            if Self.marks.contains(c) {
                ended = true
                if Self.questionMarks.contains(c) { asks = true }
            } else {
                if ended {
                    raw.append((piece, asks))
                    (piece, asks, ended) = ("", false, false)
                }
                piece.append(c)
            }
        }
        raw.append((piece, asks))
        var out: [Part] = [], lead: [String] = []
        /// A part, and once more after the one before it when that was only
        /// fillers: "hey, how is it going?" is one thing said.
        func add(_ part: [String], asks: Bool) {
            let alone = self.part(part, asks: asks)
            out.append(alone)
            if !lead.isEmpty { out.append(Part(words: turned(lead + part), question: alone.question, startsAsking: alone.startsAsking)) }
            lead = part.allSatisfy(filler.contains) ? part : []
        }
        for (piece, asks) in raw {
            let words = tokens(piece)
            var part: [String] = [], i = 0
            while i < words.count {
                if !part.isEmpty, let cut = breaks.first(where: { words[i...].starts(with: $0) }) {
                    add(part, asks: asks)
                    part = []
                    i += max(1, cut.count - 1)
                } else {
                    part.append(words[i])
                    i += 1
                }
            }
            if !part.isEmpty { add(part, asks: asks) }
        }
        return out
    }

    private func part(_ words: [String], asks: Bool) -> Part {
        let core = words.drop { filler.contains($0) }
        // "Do not…" and "did not…" tell, they don't ask.
        let starts = [words[...], core].contains { asking.contains($0.first ?? "") && !nots.contains($0.dropFirst().first ?? "") }
        return Part(words: turned(words), question: asks || starts, startsAsking: starts)
    }

    /// `text`'s words, spelled out by `[spell]` and long ones cut.
    private func tokens(_ text: String) -> [String] {
        var out: [String] = []
        for raw in Self.runs(text) {
            let word = short(raw)
            if let whole = spelled[word] {
                out += whole
            } else if let e = endings.first(where: { word.hasSuffix($0.end) && word.count > $0.end.count }) {
                out += [String(word.dropLast(e.end.count))] + e.words
            } else {
                out.append(word)
            }
        }
        var i = 0
        while i + 1 < out.count {
            if let pair = spelled[out[i] + " " + out[i + 1]] { out.replaceSubrange(i...(i + 1), with: pair) }
            i += 1
        }
        return out
    }

    /// Its runs of letters and digits, an apostrophe inside one kept; and
    /// a phrase's `<set>` and `...` as they are.
    private static func runs(_ text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace).flatMap { piece -> [String] in
            if piece == "..." || (piece.hasPrefix("<") && piece.hasSuffix(">")) { return [String(piece)] }
            return piece.split { !$0.isLetter && !$0.isNumber && $0 != "'" }
                .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "'")) }.filter { !$0.isEmpty }
        }
    }

    /// `heyyy` as `hey`, `goood` as `good`, `hahahaha` as `haha`.
    private func short(_ word: String) -> String {
        guard word.count > 2 else { return word }
        let pairs = word.replacingOccurrences(of: "([a-z]{2})\\1{2,}", with: "$1$1", options: .regularExpression)
        func cut(_ to: String) -> String { pairs.replacingOccurrences(of: "([a-z])\\1{2,}", with: to, options: .regularExpression) }
        let one = cut("$1")
        guard one != pairs, !known.contains(one), known.contains(cut("$1$1")) else { return one }
        return cut("$1$1")
    }

    /// The words, with a "not" before one that has an opposite taken into it.
    private func turned(_ words: [String]) -> [Word] {
        var out: [Word] = [], not: Int?
        for word in words {
            let any = word.hasPrefix("<") ? String(word.dropFirst().dropLast()) : nil
            if let at = not, out.count - at <= Self.turnReach, turns.contains(word) || any.map({ opposite[$0] != nil }) == true {
                out.remove(at: at)
                out.append(Word(text: word, turned: true, any: any))
                not = nil
                continue
            }
            if nots.contains(word) { not = out.count }
            out.append(Word(text: word, any: any))
        }
        return out
    }
}
