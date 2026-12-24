import Foundation
import MellowHarness

/// A page of context as a text file, and what fills it in. It has three
/// rules and nothing else, no loops and no ifs: what needs logic is worked
/// out in code, before the template.
///
/// | In the file | On the page |
/// | --- | --- |
/// | `{mood.text}` | That field. A list is one line for each item |
/// | `[true_now.on_call] The person is on a call.` | The line, only when that field is yes |
/// | a line with an empty field, a heading with nothing under it | Left out |
///
/// It's checked as it's read, against the fields' own `example`: a name
/// that's no field, or one this reader may not have, is an error that says
/// so. Generic: nothing here is Boop's.
public struct PageTemplate<Fields: CheckedShape>: Sendable {
    enum Piece: Equatable, Sendable { case text(String), field(String) }

    struct Line: Sendable {
        /// The yes or no it waits for.
        var tag: String?
        var pieces: [Piece] = []

        /// The fields it names, its tag aside.
        var fields: [String] { pieces.compactMap { if case .field(let path) = $0 { path } else { nil } } }
        var isHeading: Bool { tag == nil && fields.isEmpty }
    }

    /// The page's parts, apart by an empty line in the file and on the page.
    let parts: [[Line]]

    /// Reads the template `text`, named `name` in its errors. `hidden`: the
    /// fields its reader may not have, each with why (`for the writer only`).
    public init(_ text: String, name: String, hidden: [String: String] = [:]) throws {
        let known = Fields.example.fields
        let lines = try text.components(separatedBy: "\n").map { raw -> Line? in
            guard !raw.allSatisfy(\.isWhitespace) else { return nil }
            func wrong(_ what: String) -> ShapeProblem { ShapeProblem("\(name), in \"\(raw)\": \(what)") }
            func example(_ path: String, _ written: String) throws -> JSONValue {
                guard let value = Self.value(path, in: known), value.object == nil else {
                    throw wrong("\(written) is no field" + Shapes.didYouMean(path, Self.paths(known)))
                }
                if let why = hidden[path] { throw wrong("\(written) is \(why)") }
                return value
            }
            guard let line = Self.line(raw) else { throw wrong("a bracket is left open, or [field] has no space after it") }
            if let tag = line.tag, try example(tag, "[\(tag)]").bool == nil { throw wrong("[\(tag)] isn't yes or no") }
            for path in line.fields where try example(path, "{\(path)}").bool != nil {
                throw wrong("{\(path)} is yes or no: start the line with [\(path)]")
            }
            return line
        }
        parts = lines.split { $0 == nil }.map { $0.compactMap { $0 } }
    }

    /// The page, filled in from `fields`.
    public func fill(_ fields: Fields) -> String { filled(fields).map(\.text).joined(separator: "\n\n") }

    /// The page's parts, filled in: each with its place in the file and the
    /// fields it names.
    func filled(_ fields: Fields) -> [(place: Int, text: String, fields: [String])] {
        let values = fields.fields
        return parts.enumerated().compactMap { place, part -> (Int, String, [String])? in
            let shown = part.compactMap { line -> (heading: Bool, text: String)? in
                if let tag = line.tag, Self.value(tag, in: values)?.bool != true { return nil }
                var text = ""
                for piece in line.pieces {
                    switch piece {
                    case .text(let s): text += s
                    case .field(let path):
                        let words = Self.words(Self.value(path, in: values))
                        guard !words.isEmpty else { return nil }
                        text += words
                    }
                }
                return (line.isHeading, text)
            }
            // A heading with nothing left under it goes too.
            guard !shown.isEmpty, part.allSatisfy(\.isHeading) || !shown.allSatisfy(\.heading) else { return nil }
            return (place, shown.map(\.text).joined(separator: "\n"), part.flatMap(\.fields))
        }
    }

    /// Every field's name: `mood.text`.
    static func paths(_ fields: [String: JSONValue], at: String = "") -> [String] {
        fields.flatMap { key, value in value.object.map { paths($0, at: "\(at)\(key).") } ?? [at + key] }.sorted()
    }

    static func value(_ path: String, in fields: [String: JSONValue]) -> JSONValue? {
        path.components(separatedBy: ".").reduce(JSONValue.object(fields) as JSONValue?) { $0?.object?[$1] }
    }

    static func words(_ value: JSONValue?) -> String {
        switch value {
        case .string(let s)?: s
        case .int(let n)?: "\(n)"
        case .double(let d)?: String(format: "%.1f", d)
        case .array(let all)?: all.map { words($0) }.filter { !$0.isEmpty }.joined(separator: "\n")
        default: ""
        }
    }

    /// One line of the file, or nil for a bracket that never closes.
    static func line(_ raw: String) -> Line? {
        var line = Line(), rest = Substring(raw)
        if raw.hasPrefix("[") {
            guard let close = raw.range(of: "] ") else { return nil }
            line.tag = String(raw[raw.index(after: raw.startIndex)..<close.lowerBound])
            rest = raw[close.upperBound...]
        }
        while let open = rest.firstIndex(of: "{") {
            guard let close = rest[open...].firstIndex(of: "}") else { return nil }
            if open > rest.startIndex { line.pieces.append(.text(String(rest[..<open]))) }
            line.pieces.append(.field(String(rest[rest.index(after: open)..<close])))
            rest = rest[rest.index(after: close)...]
        }
        if !rest.isEmpty { line.pieces.append(.text(String(rest))) }
        return line
    }
}
