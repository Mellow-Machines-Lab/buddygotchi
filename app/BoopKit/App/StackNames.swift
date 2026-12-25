import Foundation

/// The short name under each Boop on the stack, a word or two that say
/// which thread it is: the agent's own, when its status card gave one, else
/// what its thread's name is about. "Cut Boop's delay before it speaks" is
/// "Delay", and "Check mail alerts" is "Mail alerts".
enum StackNames {
    /// The most columns that fit under a Boop, as many as an agent may give,
    /// and those a name put together here takes.
    static let most = Card.shortNameMost, easy = 11

    /// Every session's, by key. Two that would read the same take another
    /// part of their names, where there is one. Whose name is whose doesn't
    /// hang on the order they're listed in.
    static func of(_ sessions: [SessionSummary]) -> [String: String] {
        var names: [String: String] = [:], taken: Set<String> = []
        for s in sessions.sorted(by: { ($0.topic == nil ? 1 : 0, $0.key) < ($1.topic == nil ? 1 : 0, $1.key) }) {
            let others = sessions.filter { $0.key != s.key }.map(\.title)
            let all = [s.topic].compactMap { $0 } + about(s.title) + [Core.shortName(s.title, among: others, columns: most)]
            let name = all.first { !taken.contains($0.lowercased()) } ?? all[0]
            names[s.key] = name
            taken.insert(name.lowercased())
        }
        return names
    }

    /// What a thread's name is about, the best first: the words after
    /// "Boop's", else the first that aren't "make", "the" or "for".
    static func about(_ title: String) -> [String] {
        if BoardState.width(title) <= most { return [title] }
        var runs: [(owned: Bool, words: [Substring])] = [(false, [])]
        for (i, raw) in title.split(whereSeparator: \.isWhitespace).enumerated() {
            let word = raw.drop { !$0.isWord }
            let bare = word.prefix(word.lastIndex { $0.isWord }.map { word.distance(from: word.startIndex, to: $0) + 1 } ?? 0)
            let low = bare.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
            if low.hasSuffix("'s") {
                runs.append((true, []))
            } else if low.isEmpty || small.contains(low) || (i == 0 && verbs.contains(low)) {
                runs.append((false, []))
            } else {
                runs[runs.count - 1].words.append(bare)
                // "Prices, search": what's after a mark is another thing.
                if bare.endIndex != raw.endIndex { runs.append((false, [])) }
            }
        }
        return (runs.filter(\.owned) + runs.filter { !$0.owned }).compactMap { run in
            var name = ""
            for word in run.words {
                let longer = name.isEmpty ? String(word) : "\(name) \(word)"
                guard BoardState.width(longer) <= easy else { break }
                name = longer
            }
            return name.count > 1 ? name.capitalisedFirst : nil
        }
    }

    /// Words that say nothing of what a thread is about.
    private static let small: Set<String> = [
        "a", "an", "and", "are", "as", "at", "be", "before", "after", "but", "by", "for", "from", "how", "i", "if", "in", "into", "is", "it", "its",
        "like", "my", "new", "of", "off", "on", "or", "our", "out", "so", "some", "that", "the", "their", "then", "this", "to", "up", "we", "what", "when",
        "where", "which", "why", "with", "you", "your",
    ]
    /// What a thread is asked to do, as its name's first word.
    private static let verbs: Set<String> = [
        "add", "allow", "answer", "ask", "audit", "build", "change", "check", "clean", "compare", "convert", "create", "cut", "debug", "delete", "design",
        "do", "draft", "explain", "explore", "find", "finish", "fix", "get", "give", "help", "implement", "improve", "investigate", "keep", "let", "look",
        "make", "merge", "migrate", "move", "open", "plan", "polish", "prepare", "rebuild", "redesign", "refactor", "remove", "rename", "replace",
        "research", "review", "rewrite", "run", "send", "set", "ship", "show", "simplify", "sort", "split", "start", "stop", "summarize", "support",
        "test", "tidy", "try", "tune", "turn", "update", "upgrade", "use", "verify", "write",
    ]
}
