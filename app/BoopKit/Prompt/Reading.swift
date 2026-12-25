import Foundation
import MellowHarness

/// What a reading reads, and the closed lists it reads it by: your prompt
/// (`PromptText`) or an agent's last message (`MessageText`).
public protocol ReadingText: Sendable {
    associatedtype Kind: RawRepresentable, CaseIterable, Hashable, Sendable where Kind.RawValue == String
    associatedtype Tone: RawRepresentable, CaseIterable, Hashable, Sendable where Tone.RawValue == String
    /// The tone that says nothing: a counted tone stands over
    /// one given.
    static var calm: Tone { get }
    /// The tone capitals show, counted and never heard, if it has one.
    static var shouting: Tone? { get }
    /// The tones its words plainly show, first match first.
    static var toneCues: Cues<Tone> { get }
    /// What of a text (`Pattern.speech`) its tone is read in: all of it,
    /// unless it knows words that only name a thing.
    static func voiced(_ speech: String) -> String
    /// The kind its words plainly show, if any, and whether it ends by
    /// asking something.
    static func claim(in text: String) -> (kind: Kind?, asks: Bool)
}

extension ReadingText {
    public static func voiced(_ speech: String) -> String { speech }
    public static func claim(in text: String) -> (kind: Kind?, asks: Bool) { (nil, false) }
}

/// A table of what words plainly show: each row a value and the patterns
/// that show it, in any case, the rows in order.
public struct Cues<Value: Sendable>: Sendable {
    let rows: [(value: Value, pattern: Pattern)]

    init(_ rows: [(Value, [String])]) { self.rows = rows.map { ($0, Pattern($1.joined(separator: "|"))) } }

    /// The first row `text` shows, with the words that show it.
    func first(in text: String) -> (value: Value, words: String)? {
        rows.lazy.compactMap { row in row.pattern.first(in: text).map { (row.value, $0) } }.first
    }
}

/// A pattern, compiled once, in any case.
struct Pattern: Sendable {
    let regex: NSRegularExpression

    init(_ pattern: String) { regex = try! NSRegularExpression(pattern: pattern, options: .caseInsensitive) }

    func first(in text: String) -> String? {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)).flatMap { Range($0.range, in: text) }.map { String(text[$0]) }
    }

    func matches(_ text: String) -> Bool { first(in: text) != nil }

    func replaced(in text: String, with new: String = " ") -> String {
        regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: new)
    }

    /// `text` in the pieces the pattern parts.
    func split(_ text: String) -> [String] {
        replaced(in: text, with: "\u{1}").split(separator: "\u{1}").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    static let fence = Pattern(#"```[\s\S]*?(?:```|\z)"#), quoted = Pattern(#"`[^`\n]*`|"[^"\n]*""#)

    /// What a text says itself: its marks straight as the cues write them,
    /// its code blocks gone, and a quote or a name in code only "it", so an
    /// error message someone quotes is nobody's mood or claim.
    static func speech(_ text: String) -> String {
        let straight = [("\u{2019}", "'"), ("\u{201C}", "\""), ("\u{201D}", "\"")].reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
        return quoted.replaced(in: fence.replaced(in: straight, with: "\n"), with: "it")
    }
}

/// A text's words in order, for the names it says.
struct CountedText {
    let sequence: [String]

    init(_ text: String) { sequence = CountedText.words(text.lowercased()) }

    static func words(_ text: String) -> [String] { text.split { !$0.isLetter && !$0.isNumber }.map(String.init) }

    /// Whether it says `name` as words, in any case: each of a name's
    /// words, one after another ("Boop Left").
    func says(_ name: String) -> Bool {
        let parts = CountedText.words(name.lowercased())
        guard !parts.isEmpty, sequence.count >= parts.count else { return false }
        return (0...sequence.count - parts.count).contains { Array(sequence[$0..<$0 + parts.count]) == parts }
    }
}

/// By characters: a few words under 25, a sentence under 150, a
/// paragraph under 600, and an essay beyond.
public enum ReadingLength: String, CaseIterable, Sendable {
    case words, sentence, paragraph, essay

    public static let bounds: [(ReadingLength, Int)] = [(.words, 25), (.sentence, 150), (.paragraph, 600)]

    public init(_ text: String) {
        let n = text.trimmingCharacters(in: .whitespacesAndNewlines).count
        self = Self.bounds.first { n < $0.1 }?.0 ?? .essay
    }

    public var words: String {
        switch self {
        case .words: "in a few words"
        case .sentence: "in a sentence"
        case .paragraph: "in a paragraph"
        case .essay: "at length"
        }
    }
}

/// What Boop takes from a text, in place of the text: how long it is,
/// which buddies' names a prompt says and the tone (and, for a message,
/// the kind) its words plainly show, which are counted, and, when they're
/// given (`Labels`), its kind from `Of`'s list, how it sounds, and up to three short
/// phrases of it for a sign. Only this reaches the transcript and the
/// brain.
public struct Reading<Of: ReadingText>: Equatable, Sendable {
    public typealias Kind = Of.Kind
    public typealias Tone = Of.Tone
    public typealias Length = ReadingLength

    /// Labels given with a text, before they're checked against it.
    public struct Labels: Equatable, Sendable {
        public var kind: Kind?
        public var tone: Tone?
        public var phrases: [String]

        public init(kind: Kind? = nil, tone: Tone? = nil, phrases: [String] = []) {
            self.kind = kind
            self.tone = tone
            self.phrases = phrases
        }

        /// As a demo's or an eval's step writes them: `{"kind": "fix",
        /// "tone": "frustrated", "phrases": ["still broken"]}`, each
        /// optional; anything else, or a kind or tone off its list, is a
        /// mistake that names the lists.
        public init(json: [String: Any]) throws {
            guard Set(json.keys).subtracting(["kind", "tone", "phrases"]).isEmpty else {
                throw LabelsError("a reading has only kind, tone, phrases")
            }
            let kind = (json["kind"] as? String).flatMap(Kind.init(rawValue:)), tone = (json["tone"] as? String).flatMap(Tone.init(rawValue:))
            guard (json["kind"] == nil) == (kind == nil), (json["tone"] == nil) == (tone == nil) else {
                throw LabelsError("a reading's kind is one of \(Kind.choices), and its tone one of \(Tone.choices)")
            }
            self.init(kind: kind, tone: tone, phrases: json["phrases"] as? [String] ?? [])
        }
    }

    public struct LabelsError: Error, CustomStringConvertible {
        public var description: String
        init(_ description: String) { self.description = description }
    }

    /// The most phrases kept.
    public static var maxPhrases: Int { 3 }
    /// Capitals are shouting when most of the letters are, and at least
    /// this many.
    public static var shoutingLetters: Int { 8 }

    public var length: Length
    /// The buddies' names a prompt says, as they're called: with several,
    /// each buddy hears whether you said its own. A message says none.
    public var named: [String]
    public var kind: Kind?
    public var tone: Tone?
    /// Whether a message ends by asking you something, whatever else it
    /// says of its turn; a prompt's is its kind.
    public var asks: Bool
    /// As a sign draws them (`Signs.drawn`).
    public var phrases: [String]

    public init(length: Length, named: [String] = [], kind: Kind? = nil, tone: Tone? = nil, asks: Bool = false, phrases: [String] = []) {
        self.length = length
        self.named = named
        self.kind = kind
        self.tone = tone
        self.asks = asks
        self.phrases = phrases
    }

    /// `text`'s reading: scrubbed before anything reads it, counted, and
    /// labelled with `labels` if given.
    public init(text: String, names: [String] = [], labels: Labels? = nil) {
        let text = Scrubber.scrub(text)
        self.init(counting: text, names: names)
        if let labels { label(labels, in: text) }
    }

    /// What needs no model: the length, which of `names` `text` says as a
    /// word, in any case, what `Of` reads it claiming, and the tone its
    /// words show (`toneCues`; capitals are shouting, for a text that has
    /// it), with the cue itself as a phrase, as it's spelled and with no
    /// mark at either end ("Sorry" for "sorry,"), if a sign can draw it.
    public init(counting text: String, names: [String] = []) {
        let shouting = Of.shouting.flatMap { shouted in
            let letters = text.filter(\.isLetter)
            return letters.count >= Self.shoutingLetters && letters.filter(\.isUppercase).count * 4 >= letters.count * 3 ? shouted : nil
        }
        let cue = shouting == nil ? Of.toneCues.first(in: Of.voiced(Pattern.speech(text))) : nil
        let said = cue.map { $0.words.trimmingCharacters(in: .whitespaces.union(.punctuationCharacters)) }.flatMap(Signs.drawn)
        let claim = Of.claim(in: text), counted = CountedText(text)
        self.init(length: Length(text), named: names.filter(counted.says), kind: claim.kind, tone: shouting ?? cue?.value,
                  asks: claim.asks, phrases: said.flatMap { $0.isEmpty ? nil : [$0] } ?? [])
    }

    /// Takes the labels' kind, if they have one, and tone, and the phrases
    /// that really are in `text` (in any case, its own spelling kept) and
    /// fit a sign, then the counted cue if there's room and its tone is
    /// still the reading's: at most `maxPhrases`, none a secret or a part
    /// of one already kept. Shouting is counted, never heard: the
    /// labels' is dropped, and a counted one stays. Any other counted
    /// tone stands where the labels say nothing more than calm.
    public mutating func label(_ labels: Labels, in text: String) {
        kind = labels.kind ?? kind
        let counted = tone
        if Of.shouting == nil || tone != Of.shouting {
            switch labels.tone {
            case nil: break
            case let heard? where heard == Of.shouting: break
            case let heard? where heard == Of.calm: tone = tone ?? heard
            case let heard?: tone = heard
            }
        }
        // Searched where the secrets are blanked out, so none is ever a phrase.
        let searchable = text.replacingOccurrences(of: Scrubber.secret, with: String(repeating: "\u{1}", count: Scrubber.secret.count))
        let found = labels.phrases.compactMap { p -> String? in
            let phrase = p.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            guard !phrase.isEmpty, let range = searchable.range(of: phrase, options: .caseInsensitive) else { return nil }
            return Signs.drawn(String(searchable[range]))
        }
        var kept: [String] = []
        for phrase in found + (tone == counted ? phrases : [])
        where kept.count < Self.maxPhrases && Signs.fits(phrase)
            && !kept.contains(where: { $0.range(of: phrase, options: .caseInsensitive) != nil }) {
            kept.append(phrase)
        }
        phrases = kept
    }

    /// As an event's facts.
    public var facts: [String: JSONValue] {
        var out: [String: JSONValue] = ["length": .string(length.rawValue)]
        if !named.isEmpty { out["named"] = .array(named.map(JSONValue.string)) }
        if let kind { out["kind"] = .string(kind.rawValue) }
        if let tone { out["tone"] = .string(tone.rawValue) }
        if asks { out["asks"] = true }
        if !phrases.isEmpty { out["phrases"] = .array(phrases.map(JSONValue.string)) }
        return out
    }

    /// From an event's facts, or nil if they aren't a reading's.
    public init?(facts: [String: JSONValue]) {
        guard let length = facts["length"]?.string.flatMap(Length.init(rawValue:)) else { return nil }
        self.init(length: length, named: facts["named"]?.array?.compactMap(\.string) ?? [],
                  kind: facts["kind"]?.string.flatMap(Kind.init(rawValue:)), tone: facts["tone"]?.string.flatMap(Tone.init(rawValue:)),
                  asks: facts["asks"]?.bool == true, phrases: facts["phrases"]?.array?.compactMap(\.string) ?? [])
    }
}

extension CaseIterable where Self: RawRepresentable, RawValue == String {
    /// Every case's name, `fix, feature, …`, for a list to choose from.
    public static var choices: String { allCases.map(\.rawValue).joined(separator: ", ") }
}
