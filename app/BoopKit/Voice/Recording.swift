import Foundation
import MellowHarness

/// What a recorded line says of itself: a row of the pack's
/// `steering/recordings.jsonl`. The faces it plays in and how long it is
/// are in the voice's own table (`Recording`). A line that suits two different
/// moments has two rows.
public struct RecordingLabel: CheckedShape, Equatable {
    /// The voice's line, and its words: `{title}` where a line says yours.
    public var line: String
    public var words: String
    public var purpose: Purpose
    /// What it names, or nil: then it fits any subject.
    public var subject: Subject?
    /// What must be true before Boop may say it.
    public var needs: [Fact]
    /// When it fits, in plain English, which the search by meaning reads.
    public var sayWhen: String
    /// How its words read on a screen, when what's spoken would look like a
    /// typo written down. Nil: as they are.
    public var reads: String?

    public static let example = RecordingLabel(line: "sentence.win.finally", words: "Phew. Finally done!", purpose: .relief, subject: .tests,
                                               needs: [.finished, .finishedLong], sayWhen: "A long task is done at last, after a lot of time.",
                                               reads: "Phew. Finally done!")

    public func check() throws {
        if needs.isEmpty { throw ShapeProblem("needs: must name at least one fact") }
        if words.isEmpty { throw ShapeProblem("words: must not be empty") }
        if sayWhen.isEmpty { throw ShapeProblem("say_when: must not be empty") }
        if reads?.isEmpty == true { throw ShapeProblem("reads: must not be empty") }
    }
}

/// A recording Boop can say: a take, and one use of it.
public struct LabelledRecording: Sendable, Equatable {
    public let take: Recording
    public let label: RecordingLabel

    public var length: Length {
        switch take.kind {
        case .sound: .sound
        case .word, .swear: .short
        case .phrase: .long
        }
    }

    /// Every use of every take of `pack`'s voice, by the first fact it
    /// needs, so a search looks only at lines that could be true.
    static func byFact(_ pack: CharacterPack) -> [Fact: [LabelledRecording]] {
        all.get(pack.directory) { _ in
            let labels = Dictionary(grouping: labels(of: pack), by: { [$0.line, $0.words] })
            var out: [Fact: [LabelledRecording]] = [:]
            for take in Recording.all(in: pack) {
                for label in labels[take.line] ?? [] { out[label.needs[0], default: []].append(LabelledRecording(take: take, label: label)) }
            }
            return out
        }
    }

    private static let all = PackCache<[Fact: [LabelledRecording]]>()

    /// The lines of `pack` that read otherwise than they're spoken.
    static func reads(_ pack: CharacterPack) -> [[String]: String] {
        readings.get(pack.directory) { _ in
            Dictionary(labels(of: pack).compactMap { label in label.reads.map { ([label.line, label.words], $0) } }, uniquingKeysWith: { first, _ in first })
        }
    }

    private static let readings = PackCache<[[String]: String]>()

    /// Every `say_when` of `pack`, once.
    static func sayWhens(_ pack: CharacterPack) -> [String] {
        Array(Set(byFact(pack).values.joined().map(\.label.sayWhen)))
    }

    static func file(of pack: CharacterPack) -> URL { pack.directory.appendingPathComponent("steering/recordings.jsonl") }

    /// The rows as the app reads them: one that doesn't fit is left out,
    /// and that line is never said. `problems` names it.
    private static func labels(of pack: CharacterPack) -> [RecordingLabel] {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return rows(of: pack).compactMap { try? decoder.decode(RecordingLabel.self, from: Data($0.utf8)) }.filter { !$0.needs.isEmpty }
    }

    private static func rows(of pack: CharacterPack) -> [Substring] {
        ((try? String(contentsOf: file(of: pack), encoding: .utf8)) ?? "").split(separator: "\n")
    }

    /// What's wrong with the pack's labels: a row that doesn't fit its
    /// shape, a line the voice hasn't got, and one with no label.
    public static func problems(in pack: CharacterPack) -> [String] {
        var out: [String] = [], labelled = Set<[String]>()
        let voice = Set(Recording.all(in: pack).map(\.line))
        for (i, row) in rows(of: pack).enumerated() {
            do {
                let label = try RecordingLabel.read(Shapes.fields(Data(row.utf8)) ?? [:])
                if !voice.contains([label.line, label.words]) { throw ShapeProblem("the voice has no \(label.line) \"\(label.words)\"") }
                labelled.insert([label.line, label.words])
            } catch {
                out.append("recordings.jsonl:\(i + 1): \(error)")
            }
        }
        return out + voice.subtracting(labelled).map { "recordings.jsonl: no label for \($0[0]) \"\($0[1])\"" }.sorted()
    }
}

extension Recording {
    /// The title it calls you by, for a line that does.
    var title: AddressTitle? {
        let parts = meaning.split(separator: ".")
        return parts.count == 3 && parts[0] == "address" ? AddressTitle(rawValue: String(parts[1])) : nil
    }

    /// Its words as a person reads them: its label's `reads`, or `text`.
    public var shown: String { LabelledRecording.reads(.active)[line] ?? text }

    /// The line and the words its label is found by. The many sentences
    /// of one moment share a line, and so do the same words with
    /// different titles.
    var line: [String] {
        let parts = meaning.split(separator: ".").map(String.init)
        if let title { return ["sentence.address.\(parts[2])", text.replacingOccurrences(of: title.title, with: "{title}")] }
        if part == .sentence, parts.count > 1, parts[0] == "mix" || parts[0] == "globe" { return ["sentence.\(parts[1])", text] }
        return ["\(part.rawValue).\(meaning)", text]
    }
}
