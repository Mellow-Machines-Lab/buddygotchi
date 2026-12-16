import Foundation

/// Display-only suggestions. Work with the title before the board clips it.
/// The window measures the actual glyphs when it draws each desk.
enum CrewName {
    private static let columns = 10

    private static func plain(_ raw: String) -> String {
        let text = StateSnapshot.drawable(String(raw.unicodeScalars.prefix(512)))
        return text.unicodeScalars.split {
            $0.properties.isWhitespace || $0.properties.generalCategory == .control || $0.properties.isDefaultIgnorableCodePoint
        }.map(String.init).joined(separator: " ")
    }

    private static func fit(_ text: String, _ limit: Int) -> String {
        StateSnapshot.clip(text, marked: false, max: 64, columns: limit).trimmingCharacters(in: .whitespaces)
    }

    static func clean(_ raw: String) -> String? {
        let name = fit(plain(raw), columns)
        return name.contains { $0.isLetter || $0.isNumber } ? name : nil
    }

    static func numbered(_ base: String, _ number: Int) -> String {
        let tag = String(String(number).suffix(columns - 1))
        // "Frontend 2" fits where "Front end 2" would lose its last letter.
        let compact = base == "Front end" ? "Frontend" : base
        let stem = fit(plain(compact), columns - 1 - tag.count)
        return stem.isEmpty ? tag : "\(stem) \(tag)"
    }

    // Join these topics before ranking words from the end of a clause.
    // The title tokenizer already splits both spaces and hyphens.
    private static func topics(_ text: String) -> [String] {
        var words: [String] = []
        for word in CountedText.words(text) {
            if word.lowercased() == "end", let prefix = words.last?.lowercased(),
               prefix == "front" || prefix == "back" {
                words[words.count - 1] = prefix == "front" ? "Front end" : "Back end"
            } else {
                words.append(word)
            }
        }
        return words
    }

    static func repairedEnd(_ label: String, title: String) -> String {
        guard label == "End" || (label.hasPrefix("End ") && label.dropFirst(4).allSatisfy(\.isNumber)) else { return label }
        return topics(plain(title)).last { $0 == "Front end" || $0 == "Back end" } ?? label
    }

    private static let skip: Set<String> = [
        "a", "an", "and", "as", "at", "by", "for", "from", "in", "into", "my", "of", "on", "or", "the", "to", "with",
        "add", "build", "change", "check", "compare", "create", "debug", "fix", "help", "implement", "improve",
        "investigate", "make", "please", "refactor", "remove", "review", "run", "test", "update", "use", "write",
        "analysis", "bug", "comparison", "cost", "costs", "design", "issue", "new", "plan", "report", "research",
        "task", "tests", "thread", "优化", "修复", "分析", "对比", "更新", "检查", "测试", "調査", "確認", "チェック", "검토", "수정"
    ]

    /// Prefer the last topic in the first clause. For a long unspaced
    /// title, group adjoining words up to the width of the label.
    private static func phrases(_ word: String) -> [String] {
        guard StateSnapshot.width(word) > columns,
              word.unicodeScalars.contains(where: StateSnapshot.isCJK) else { return [word] }
        var parts: [String] = []
        word.enumerateSubstrings(in: word.startIndex..<word.endIndex, options: .byWords) { part, _, _, _ in
            if let part { parts.append(part) }
        }
        let breaks: Set<String> = ["与", "和", "及", "的", "の", "を", "と", "に"]
        var result: [String] = []
        for clause in parts.split(whereSeparator: { breaks.contains($0) || skip.contains($0) }) {
            var phrase = ""
            for part in clause.reversed() {
                if !phrase.isEmpty && StateSnapshot.width(part + phrase) > columns {
                    result.append(phrase)
                    phrase = ""
                }
                phrase = part + phrase
            }
            if !phrase.isEmpty { result.append(phrase) }
        }
        return result.isEmpty ? [word] : result
    }

    /// Prefer a fitting topic to a leading action or a repeated project.
    /// Return alternatives in stable order in case another desk has the same name.
    static func candidates(title: String?, project: String, client: String) -> [String] {
        let text = plain(title ?? "")
        let shared = Set(CountedText.words(plain(project).lowercased()) + [client.lowercased()])
        let words = topics(text)
        if words.count == 1, words[0].contains(" ") { return words }
        if StateSnapshot.width(text) <= columns, let name = clean(text),
           !words.contains(where: { shared.contains($0.lowercased()) || skip.contains($0.lowercased()) }) {
            return [name]
        }
        let breaks: Set<String> = ["and", "or", "with", "for", "from", "in", "on", "to"]
        let clauses = words.split { breaks.contains($0.lowercased()) }
        var good: [String] = [], other: [String] = []
        var seen: Set<String> = []
        for word in clauses.flatMap({ $0.reversed() }).flatMap(phrases) {
            let key = word.lowercased()
            guard !skip.contains(key), !shared.contains(key), word.contains(where: \.isLetter),
                  let name = clean(word), seen.insert(name.lowercased()).inserted else { continue }
            let display = name == key ? fit(name.prefix(1).uppercased() + name.dropFirst(), columns) : name
            if StateSnapshot.width(word) > columns || name.count == 1 {
                other.append(display)
            } else {
                good.append(display)
            }
        }
        if good.isEmpty && other.isEmpty { return [clean(text) ?? clean(project) ?? clean(client) ?? "Chat"] }
        return good + other
    }
}
