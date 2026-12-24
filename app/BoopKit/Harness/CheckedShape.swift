import Foundation
import MellowHarness

/// What a text file or a row got wrong, in words that say where.
public struct ShapeProblem: Error, Equatable, CustomStringConvertible {
    public var description: String
    public init(_ description: String) { self.description = description }
}

/// A value with a strict shape: its fields, each with its type, and one
/// made-up `example` with every field filled in, which is the list of
/// fields a reader sees. Read from JSON, a field it doesn't know, one of
/// the wrong type or one that's missing is an error that names it. In JSON
/// a field is its name in snake case: `checksFailed` is `checks_failed`.
///
/// Generic: nothing here is Boop's.
public protocol CheckedShape: Codable, Sendable {
    static var example: Self { get }
    /// What the types can't say: ranges, and fields that must agree.
    func check() throws
}

extension CheckedShape {
    public func check() throws {}

    /// The value's fields by their JSON names; one that's nil is left out.
    public var fields: [String: JSONValue] {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        return (try? encoder.encode(self)).flatMap(Shapes.fields) ?? [:]
    }

    /// The value `fields` hold, or what's wrong with them.
    public static func read(_ fields: [String: JSONValue]) throws -> Self {
        try Shapes.known(fields, in: Shapes.example(of: Self.self))
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        do {
            let data = try JSONSerialization.data(withJSONObject: JSONValue.object(fields).foundation)
            let value = try decoder.decode(Self.self, from: data)
            try value.check()
            return value
        } catch let e as DecodingError {
            throw ShapeProblem(Shapes.plain(e))
        }
    }
}

/// The parts of a check that every shape shares.
public enum Shapes {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var examples: [ObjectIdentifier: [String: JSONValue]] = [:]

    /// The fields of a shape's `example`, worked out once: every check reads them.
    static func example<S: CheckedShape>(of shape: S.Type) -> [String: JSONValue] {
        if let kept = lock.withLock({ examples[ObjectIdentifier(shape)] }) { return kept }
        let made = shape.example.fields
        lock.withLock { examples[ObjectIdentifier(shape)] = made }
        return made
    }

    /// The fields of a JSON object, or nil for anything else.
    static func fields(_ json: Data) -> [String: JSONValue]? {
        (try? JSONSerialization.jsonObject(with: json)).flatMap { JSONValue(foundation: $0).object }
    }

    /// What `check` finds wrong, or nil when all is well.
    static func problem(_ check: () throws -> Void) -> String? {
        do {
            try check()
            return nil
        } catch { return "\(error)" }
    }

    /// Where a row or a message that doesn't fit is told of in the tests,
    /// which fail on one; the app only notes it, and goes on.
    nonisolated(unsafe) static var onProblem: ((String) -> Void)?

    /// Tells of `problem`, if there is one, with `what` it's in.
    static func report(_ problem: String?, in what: String, note: (String) -> Void) {
        guard let problem else { return }
        note("\(what) doesn't fit its shape: \(problem)")
        onProblem?(problem)
    }

    /// Throws for a field `known` doesn't have, with the nearest it does,
    /// down through the objects inside. An object whose example is empty
    /// may hold anything.
    public static func known(_ given: [String: JSONValue], in known: [String: JSONValue], at path: String = "") throws {
        for (key, value) in given.sorted(by: { $0.key < $1.key }) {
            guard let like = known[key] else {
                throw ShapeProblem("\(path)\(key): no such field" + didYouMean(key, known.keys))
            }
            if let inside = value.object, let example = like.object, !example.isEmpty {
                try Shapes.known(inside, in: example, at: "\(path)\(key).")
            }
        }
    }

    /// `. Did you mean text?`, for a name near one of `all`; else nothing.
    public static func didYouMean(_ word: String, _ all: some Sequence<String>) -> String {
        let near = all.map { (name: $0, far: distance(word, $0)) }.min { ($0.far, $0.name) < ($1.far, $1.name) }
        guard let near, near.far <= max(1, min(3, word.count / 2)) else { return "" }
        return ". Did you mean \(near.name)?"
    }

    /// How many letters to add, drop or change to make `a` into `b`.
    static func distance(_ a: String, _ b: String) -> Int {
        let b = Array(b)
        var row = Array(0...b.count)
        for (i, x) in a.enumerated() {
            var last = row[0]
            row[0] = i + 1
            for (j, y) in b.enumerated() {
                let up = row[j + 1]
                row[j + 1] = min(up + 1, row[j] + 1, last + (x == y ? 0 : 1))
                last = up
            }
        }
        return row[b.count]
    }

    /// A decoding error in plain words: `minutes: missing`.
    static func plain(_ e: DecodingError) -> String {
        func path(_ c: DecodingError.Context, _ key: (any CodingKey)? = nil) -> String {
            (c.codingPath + [key].compactMap { $0 }).map { snake($0.stringValue) }.joined(separator: ".")
        }
        switch e {
        case .keyNotFound(let key, let c): return "\(path(c, key)): missing"
        case .valueNotFound(_, let c): return "\(path(c)): missing"
        case .typeMismatch(let type, let c): return "\(path(c)): must be \(word(for: type))"
        case .dataCorrupted(let c):
            // A string that's none of an enum's: `Cannot initialize Outcome from invalid String value finished`.
            let value = c.debugDescription.components(separatedBy: "invalid String value ").dropFirst().first
            return "\(path(c)): " + (value.map { "\($0) is not one of its values" } ?? c.debugDescription)
        @unknown default: return "\(e)"
        }
    }

    static func word(for type: Any.Type) -> String {
        switch type {
        case is String.Type: "text"
        case is Bool.Type: "yes or no"
        case is any BinaryInteger.Type: "a whole number"
        case is any BinaryFloatingPoint.Type: "a number"
        case is [Any].Type: "a list"
        default: "\(type)"
        }
    }

    /// `checksFailed` as `checks_failed`.
    static func snake(_ name: String) -> String {
        name.reduce(into: "") { $0 += $1.isUppercase ? "_" + $1.lowercased() : String($1) }
    }
}
