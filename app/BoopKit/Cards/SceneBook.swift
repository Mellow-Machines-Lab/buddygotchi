import Foundation

/// The scenes an agent may pick for a show (documentation/design/
/// screen-guide.md, "The show"): what each means, the question that picks
/// it, and the facts it needs. The pack's `scenes/scenes.json`; the art of
/// each is in the folder named after it (`SceneArt`), a file a variant.
/// Boop hands it to the tool server in its brief (`AgentBrief.scenes`), so a
/// new scene needs no new code on any side.
public struct SceneBook: Codable, Equatable, Sendable {
    /// One thing a scene shows, an argument of the `show` tool.
    public struct Fact: Codable, Equatable, Sendable {
        public enum Kind: String, Codable, Sendable { case text, texts, number, choice }
        public var id: String
        public var kind: Kind
        public var about: String
        /// The most characters each may be; how many `texts` there are; a
        /// `choice`'s options.
        public var most: Int?
        public var count: [Int]?
        public var options: [String]?
    }

    public struct Scene: Codable, Equatable, Sendable {
        public var id: String
        /// The question that picks it: the first with a yes is the one.
        public var ask: String
        /// The facts it can't go without (`next` and `link` too), and those
        /// it may have.
        public var needs: [String]
        public var may: [String]?
        /// Shows of it, as an agent would give them: the first is in the
        /// tool's words, and the tests act out every one.
        public var examples: [Example]
    }

    /// A show's arguments: words, or lists of them.
    public struct Example: Codable, Equatable, Sendable {
        var words: [String: [String]] = [:], lists: Set<String> = []

        public init(from decoder: Decoder) throws {
            let all = try decoder.singleValueContainer().decode([String: OneOrMore].self)
            words = all.mapValues(\.all)
            lists = Set(all.filter { $0.value.list }.keys)
        }

        public func encode(to encoder: Encoder) throws {
            var out = encoder.singleValueContainer()
            try out.encode(words.reduce(into: [String: OneOrMore]()) { $0[$1.key] = OneOrMore(all: $1.value, list: lists.contains($1.key)) })
        }

        public func show(_ scene: String) -> [String: Any] {
            words.reduce(into: ["scene": scene]) { $0[$1.key] = lists.contains($1.key) ? $1.value as Any : $1.value.first as Any }
        }

        private struct OneOrMore: Codable {
            var all: [String], list: Bool
            init(all: [String], list: Bool) { (self.all, self.list) = (all, list) }
            init(from decoder: Decoder) throws {
                let box = try decoder.singleValueContainer()
                if let one = try? box.decode(String.self) { (all, list) = ([one], false) } else { (all, list) = (try box.decode([String].self), true) }
            }
            func encode(to encoder: Encoder) throws {
                var box = encoder.singleValueContainer()
                if list { try box.encode(all) } else { try box.encode(all.first ?? "") }
            }
        }
    }

    public var facts: [Fact]
    /// In the order they're asked.
    public var scenes: [Scene]
    /// The art's colours by name, `#rrggbb`, over the show's own.
    public var inks: [String: String]?

    /// A scene picked, and its facts, each a list of words.
    public struct Pick: Equatable, Sendable {
        public var scene: String
        public var facts: [String: [String]]

        /// The number a fact says: "$1.2k" is 1200.
        public func number(_ fact: String) -> Double? { facts[fact]?.first.flatMap(SceneBook.number) }

        var args: [String: Any] {
            facts.reduce(into: ["scene": scene]) { $0[$1.key] = $1.value }
        }
    }

    /// The pick `args` make, and what's wrong with it, in words an agent can
    /// act on.
    public func pick(_ args: [String: Any]) -> (pick: Pick?, problems: [String]) {
        guard let name = args["scene"] as? String, let scene = scenes.first(where: { $0.id == name }) else {
            return (nil, ["`scene` must be one of \(scenes.map(\.id).joined(separator: ", "))"])
        }
        var pick = Pick(scene: name, facts: [:]), problems: [String] = []
        let allowed = scene.needs + (scene.may ?? [])
        for fact in facts where allowed.contains(fact.id) {
            let words = Self.words(args[fact.id])
            if words.isEmpty {
                if scene.needs.contains(fact.id) { problems.append("\(name) needs `\(fact.id)`: \(fact.about). If you have none, another scene fits better, or none does") }
                continue
            }
            if let count = fact.count, count.count == 2, !(count[0]...count[1]).contains(words.count) {
                problems.append("`\(fact.id)` takes \(count[0] == count[1] ? "\(count[0])" : "\(count[0]) to \(count[1])"), not \(words.count)")
            }
            if let most = fact.most, let long = words.first(where: { $0.count > most }) {
                problems.append("`\(fact.id)`: \"\(long)\" is \(long.count) characters: at most \(most)")
            }
            if let options = fact.options, let odd = words.first(where: { !options.contains($0) }) {
                problems.append("`\(fact.id)` is one of \(options.joined(separator: ", ")), not \"\(odd)\"")
            }
            if fact.kind == .number, Self.number(words[0]) == nil { problems.append("`\(fact.id)` must hold a number, like \"$18\"") }
            pick.facts[fact.id] = words
        }
        for key in ["next", "link"] where scene.needs.contains(key) && Self.words(args[key]).isEmpty {
            problems.append("\(name) needs `\(key)`")
        }
        return (problems.isEmpty ? pick : nil, problems)
    }

    /// A tool argument as words: as the board's fonts draw them, one line
    /// each, none empty.
    static func words(_ raw: Any?) -> [String] {
        let all = (raw as? [Any]) ?? raw.map { [$0] } ?? []
        return all.compactMap { value in
            guard let text = (value as? String) ?? (value as? NSNumber).map({ "\($0)" }) else { return nil }
            let line = StateSnapshot.drawable(text).split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return line.isEmpty ? nil : line
        }
    }

    static func number(_ words: String) -> Double? {
        guard let m = words.replacingOccurrences(of: ",", with: "").firstMatch(of: /(-?\d+(?:\.\d+)?)\s*([kKmMbB](?![a-zA-Z]))?/),
              let n = Double(m.1) else { return nil }
        let by: [String: Double] = ["k": 1e3, "m": 1e6, "b": 1e9]
        return n * (m.2.flatMap { by[$0.lowercased()] } ?? 1)
    }

    /// The questions, in order, as the agent reads them.
    var asks: String {
        // In steps: as one expression, a slower Mac's compiler gives up on it.
        scenes.enumerated().map { (i, scene) -> String in
            var line = "\(i + 1). \(scene.ask) \(scene.id): give \(scene.needs.joined(separator: ", "))"
            if let may = scene.may, !may.isEmpty { line += "; \(may.joined(separator: ", ")) if you know" }
            line += "."
            if let example = scene.examples.first {
                line += " Like \"\(example.words["headline"]?.first ?? "")\""
                if let next = example.words["next"]?.first { line += ", next \"\(next)\"" }
                line += "."
            }
            return line
        }.joined(separator: "\n")
    }

    /// The facts as the tool's arguments.
    var properties: [String: Any] {
        facts.reduce(into: [:]) { out, fact in
            var p: [String: Any] = ["description": fact.about + (fact.most.map { " (at most \($0) characters\(fact.kind == .texts ? " each" : ""))" } ?? "") + "."]
            if fact.kind == .texts {
                p["type"] = "array"
                p["items"] = ["type": "string"]
                if let c = fact.count, c.count == 2 { p["minItems"] = c[0]; p["maxItems"] = c[1] }
            } else {
                p["type"] = "string"
                if let options = fact.options { p["enum"] = options }
            }
            out[fact.id] = p
        }
    }
}
