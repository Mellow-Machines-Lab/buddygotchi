import Foundation

/// What one turn of an agent was about, for the writer alone: what you asked
/// for, the steps the agent named, its result card, its recap and its last
/// words. Kept while the turn runs, and on the writer's page (AGENT TALK)
/// with the turn's last line, so a line of Boop's can say what was built or
/// what went wrong, not only that a turn ended.
///
/// Its words are yours and the agent's. They go to the writer's session,
/// which is your own agent tool, and nowhere else: never to the brain, the
/// memory, the world or the daily counts. Every text is scrubbed whole
/// before it's cut, and code never goes: a fenced block is left out.
public struct TurnDigest: Equatable, Sendable {
    /// Your prompt, as it came.
    public var asked: String?
    /// The agent's status cards' words, in order, each once.
    public var steps: [String] = []
    /// The agent's result card: its headline, and its small line.
    public var headline: String?
    public var detail: String?
    /// The agent's own account of the turn, from its result card (`Card.recap`).
    public var recap: String?
    /// The agent's last message, as it came.
    public var lastWords: String?

    /// The most characters of each text a row carries: a routine turn's
    /// (`gist`, its last words up to `askedMost`), and at a moment worth words your prompt (`askedMost`) and
    /// the agent's last words (`wordsMost`: the first `wordsHead` and the
    /// rest from the end, since a message says what was done first and
    /// what is left last), or `wordsBesideRecap` when the agent's own
    /// recap already tells the turn. The newest `stepsMost` steps go.
    public static let gist = 160, askedMost = 300, wordsMost = 900, wordsHead = 600, wordsBesideRecap = 300, stepsMost = 5

    public init() {}

    /// A card of the turn's, as its event keeps it.
    public mutating func card(status text: String) {
        if steps.last != text { steps.append(text) }
    }

    public mutating func card(result text: String, detail: String?, recap: String?) {
        headline = text
        self.detail = detail
        self.recap = recap
    }

    /// What the writer is told of the turn at a moment worth words
    /// (`WriterAnswer.moment`): everything, each within its limit.
    public func whole() -> PageFields.AgentTalk {
        let recap = Self.clean(recap, most: Card.recapMost)
        let named = steps.compactMap { Self.clean($0, most: Self.gist) }.suffix(Self.stepsMost)
        return PageFields.AgentTalk(youAsked: Self.clean(asked, most: Self.askedMost), steps: named.isEmpty ? nil : named.joined(separator: "; "),
                                    resultCard: resultCard, recap: recap,
                                    agentAnswered: Self.clean(lastWords, most: recap == nil ? Self.wordsMost : Self.wordsBesideRecap, head: Self.wordsHead))
    }

    /// What it's told of a routine one: the gist of what you asked, the
    /// result card and the agent's last words, their start and their end:
    /// what still fails is often said last.
    public func routine() -> PageFields.AgentTalk {
        PageFields.AgentTalk(youAsked: Self.clean(asked, most: Self.gist), resultCard: resultCard,
                             agentAnswered: Self.clean(lastWords, most: Self.askedMost, head: Self.gist))
    }

    private var resultCard: String? {
        guard let headline = Self.clean(headline, most: Self.gist) else { return nil }
        return ([headline] + [Self.clean(detail, most: Self.gist)].compactMap { $0 }).joined(separator: " / ")
    }

    /// `text` on one line for a row, or nil with nothing left: secrets out
    /// first and whole (`Scrubber`), then no fenced code, no table, no
    /// link's address and no markdown marks, then cut to `most`
    /// characters. A cut keeps the first `head` and fills the rest from the
    /// end, with a mark between; with no `head` it keeps the start alone.
    /// Both ends are cut at a word where one ends nearby.
    public static func clean(_ text: String?, most: Int, head: Int? = nil) -> String? {
        guard let text else { return nil }
        var lines: [String] = []
        var fenced = false
        for raw in Scrubber.scrub(text).split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") || line.hasPrefix("~~~") {
                // One mark for the whole block, where it began.
                if !fenced { lines.append(codeMark) }
                fenced.toggle()
                continue
            }
            if fenced || line.hasPrefix("|") { continue }
            lines.append(line)
        }
        var s = lines.joined(separator: " ")
        for (pattern, template) in marks { s = pattern.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: template) }
        s = s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard s.contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
        guard s.count > most else { return s }
        guard let head, head < most - cutMark.count else { return wordEnd(String(s.prefix(most - 3))) + "..." }
        let tail = most - head - cutMark.count
        return wordEnd(String(s.prefix(head))) + cutMark + wordStart(String(s.suffix(tail)))
    }

    /// The first line of `text` with words in it, for the Mac to show under
    /// a finish: secrets out, no code, table or markdown, a heading only
    /// where there's nothing else.
    public static func firstLine(_ text: String, most: Int = 160) -> String? {
        var fenced = false, heading: String?
        for raw in Scrubber.scrub(text).split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") || line.hasPrefix("~~~") { fenced.toggle(); continue }
            guard !fenced, !line.hasPrefix("|"), let clean = clean(line, most: most) else { continue }
            guard line.hasPrefix("#") else { return clean }
            heading = heading ?? clean
        }
        return heading
    }

    /// What stands for a block of code, and for the middle a cut took.
    static let codeMark = "(code)", cutMark = " (...) "

    /// Markdown's marks, each replaced by the words it holds: a picture
    /// or a link by its text, a bare address by a word, then heading,
    /// quote and list marks, and the marks of bold and of code.
    static let marks: [(NSRegularExpression, String)] = [
        (#"!?\[([^\]]*)\]\([^)]*\)"#, "$1"),
        (#"https?://\S+"#, "(link)"),
        (#"(^|\s)(#{1,6}|>|[-*+])\s+"#, "$1"),
        (#"\*{1,3}|`"#, ""),
    ].map { (try! NSRegularExpression(pattern: $0.0), $0.1) }

    /// `s` without a word cut in half at its end, if a word ends in its
    /// last fifth; and the same for its start.
    static func wordEnd(_ s: String) -> String {
        guard let space = s.lastIndex(of: " "), s.distance(from: space, to: s.endIndex) <= max(1, s.count / 5) else { return s }
        return String(s[..<space])
    }

    static func wordStart(_ s: String) -> String {
        guard let space = s.firstIndex(of: " "), s.distance(from: s.startIndex, to: space) <= max(1, s.count / 5) else { return s }
        return String(s[s.index(after: space)...])
    }
}

extension PageFields.AgentTalk {
    /// As lines under a row of the day.
    var lines: [String] {
        [("The person asked: ", youAsked), ("The agent's steps: ", steps), ("The agent's result card: ", resultCard), ("The agent's recap: ", recap),
         ("The agent's last words: ", agentAnswered)].compactMap { label, text in text.map { label + $0 } }
    }
}
