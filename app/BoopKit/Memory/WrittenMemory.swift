import Foundation
import MellowHarness

/// The written memory, `MEMORY.md`: short notes in three sections (You,
/// Your work, You and Boop) that the dream writes again as Boop dreams
/// (`DreamWrite`), and a line a day for the last week (Recently). The mind
/// reads it as KNOWS. Plain Markdown the person may read and edit:
/// "pinned" keeps a note through every dream, and a line it can't read is
/// kept as it is and ignored. Only `MemoryStore` reads and writes the file.
public struct WrittenMemory: Equatable, Sendable {
    public enum Section: String, CaseIterable, Sendable {
        case you, work, boop

        /// Its heading in the file and in MEMORY.
        public var heading: String {
            switch self {
            case .you: "You"
            case .work: "Your work"
            case .boop: "You and Boop"
            }
        }

        /// You and Boop is the lasting mark: its notes never age out, and
        /// the night's edits may update one but never drop it.
        public var lasting: Bool { self == .boop }
    }

    public struct Note: Equatable, Sendable {
        public var id: Int
        public var section: Section
        /// The days it comes from, `yyyy-MM-dd`, oldest first.
        public var days: [String]
        public var pinned: Bool
        public var text: String

        public init(id: Int, section: Section, days: [String], pinned: Bool = false, text: String) {
            self.id = id
            self.section = section
            self.days = days
            self.pinned = pinned
            self.text = text
        }

        /// The last day it cites, from which it ages.
        public var last: String { days.max() ?? "" }
    }

    /// One of Recently's lines: a day and what happened in it.
    public struct Day: Equatable, Sendable {
        public var day: String
        public var text: String

        public init(day: String, text: String) {
            self.day = day
            self.text = text
        }
    }

    public var notes: [Note] = []
    /// The newest first, at most `recentDays`.
    public var recently: [Day] = []
    /// Lines a section had that don't read, kept as they were.
    public var unread: [String: [String]] = [:]

    public static let fileName = "MEMORY.md"
    /// The most notes a section keeps, and the days Recently keeps.
    public static let perSection = 8, recentDays = 7

    public init(notes: [Note] = [], recently: [Day] = []) {
        self.notes = notes
        self.recently = recently
    }

    public func notes(in section: Section) -> [Note] { notes.filter { $0.section == section } }

    static let recentlyHeading = "Recently"
    static let intro = """
        Written on this Mac as Boop dreams. Delete a line to
        make Boop forget it, or add "pinned" to keep it.
        """

    /// Who reads the memory, as Settings and the memory pane say it, true
    /// for each setting: your agents always (their brief); the tool the
    /// dream writes it with, the first found, as `AgentToolModel.find`
    /// picks; and the one Boop thinks with, when one is on.
    public static func readers(name: String, found: [MindTool], mind: MindTool?) -> String {
        var who = ["your agents"]
        for tool in [found.first, mind].compactMap({ $0 }) where !who.contains(tool.title) { who.append(tool.title) }
        let list = who.count == 1 ? who[0] : who.dropLast().joined(separator: ", ") + " and " + who[who.count - 1]
        return "\(name) keeps this on this Mac. Only \(list) read it."
    }

    /// The file.
    public var markdown: String {
        var out = "# Boop's memory\n\n\(Self.intro)\n"
        for section in Section.allCases {
            out += "\n## \(section.heading)\n"
            for n in notes(in: section) {
                out += "- m\(n.id) · " + (n.pinned ? "pinned · " : "") + n.days.joined(separator: ", ") + " · \(n.text)\n"
            }
            for raw in unread[section.heading] ?? [] { out += raw + "\n" }
        }
        out += "\n## \(Self.recentlyHeading)\n"
        for d in recently { out += "- \(d.day) · \(d.text)\n" }
        for raw in unread[Self.recentlyHeading] ?? [] { out += raw + "\n" }
        return out
    }

    /// A written memory from its lines as `MEMORY.md` writes them without
    /// the id: notes as `work · 2026-10-25 · "api" kept failing` (numbered
    /// in order), Recently as `2026-10-25 · a long day`. Nil when one
    /// doesn't read: for the evals and the writer's fixtures.
    public static func from(notes: [String], recently: [String] = []) -> WrittenMemory? {
        let file = Section.allCases.map { section in
            "## \(section.heading)\n" + notes.enumerated().filter { $0.element.hasPrefix(section.rawValue + " · ") }
                .map { "- m\($0.offset + 1) · " + $0.element.dropFirst(section.rawValue.count + 3) }.joined(separator: "\n")
        }.joined(separator: "\n") + "\n## \(recentlyHeading)\n" + recently.map { "- " + $0 }.joined(separator: "\n")
        let memory = parse(file)
        return memory.notes.count == notes.count && memory.recently.count == recently.count ? memory : nil
    }

    /// Reads the file, keeping each line it can't read in its section.
    public static func parse(_ text: String) -> WrittenMemory {
        var memory = WrittenMemory()
        var heading: String?
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("## ") {
                heading = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                continue
            }
            guard let heading, line.hasPrefix("- ") else { continue }
            let parts = line.dropFirst(2).components(separatedBy: " · ")
            if heading == recentlyHeading {
                if parts.count >= 2, LocalTime.isDay(parts[0]) {
                    memory.recently.append(Day(day: parts[0], text: parts.dropFirst().joined(separator: " · ")))
                } else {
                    memory.unread[heading, default: []].append(raw)
                }
                continue
            }
            guard let section = Section.allCases.first(where: { $0.heading == heading }) else { continue }
            var rest = ArraySlice(parts)
            guard let first = rest.first, first.hasPrefix("m"), let id = Int(first.dropFirst()) else {
                memory.unread[heading, default: []].append(raw)
                continue
            }
            rest = rest.dropFirst()
            let pinned = rest.first?.lowercased() == "pinned"
            if pinned { rest = rest.dropFirst() }
            let days = rest.first?.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) } ?? []
            guard rest.count >= 2, !days.isEmpty, days.allSatisfy(LocalTime.isDay), !memory.notes.contains(where: { $0.id == id }) else {
                memory.unread[heading, default: []].append(raw)
                continue
            }
            memory.notes.append(Note(id: id, section: section, days: days, pinned: pinned,
                                     text: rest.dropFirst().joined(separator: " · ")))
        }
        memory.recently.sort { $0.day > $1.day }
        return memory
    }
}
