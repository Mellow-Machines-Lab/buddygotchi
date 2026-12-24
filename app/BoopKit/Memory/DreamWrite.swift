import Foundation

/// The dream's model: one question in, one answer out, or nil for none
/// (not signed in, offline, too slow). The person's own agent tool
/// (`AgentToolModel`).
public protocol DreamModel: Sendable {
    func run(_ text: String) async -> String?
}

/// The dream's write: one page to the person's own agent tool, holding the
/// memory as it is, the day's notes and the day's transcript lines, and
/// its answer, the whole memory written again. What is worth keeping is the
/// prompt's (the pack's `memory/nightly-instructions.md`); code only reads the answer's form,
/// keeps your pinned notes and refuses a write that would empty the file.
public enum DreamWrite {
    public struct Row: Equatable, Sendable {
        public var at: String, line: String
        public init(at: String, line: String) { self.at = at; self.line = line }
    }

    public struct Input: Equatable, Sendable {
        public var memory: WrittenMemory
        public var day: String, weekday: String
        /// The span in numbers, counted by code (`certain`).
        public var facts: String
        /// The day's notes, as their files hold them (`MemoryStore.notes`).
        public var notes: [String]
        /// The transcript's lines since the last dream, oldest first.
        public var transcript: [Row]

        public init(memory: WrittenMemory, day: String, weekday: String, facts: String, notes: [String] = [], transcript: [Row] = []) {
            self.memory = memory
            self.day = day
            self.weekday = weekday
            self.facts = facts
            self.notes = notes
            self.transcript = transcript
        }
    }

    /// The most of the transcript a page holds, its newest lines.
    public static let transcriptRows = 400

    /// The page: the prompt, its comments left out, then the day.
    public static func page(_ input: Input, prompt: String) -> String {
        var out = strip(prompt) + "\n\nTODAY: \(input.weekday) \(input.day)\n\nMEMORY:\n"
        for section in WrittenMemory.Section.allCases {
            out += "## \(section.heading)\n"
            for n in input.memory.notes(in: section) {
                out += "- \(n.text)" + (n.pinned ? " (pinned)" : "") + " [\(n.days.joined(separator: ", "))]\n"
            }
        }
        out += "\nNOTES:\n" + (input.notes.isEmpty ? "(none)\n" : input.notes.map { "- \($0)\n" }.joined())
        out += "\nFACTS:\n\(input.facts)\n\nTRANSCRIPT:\n"
        let rows = input.transcript.suffix(transcriptRows)
        out += rows.isEmpty ? "(nothing)\n" : rows.map { "\($0.at) \($0.line)\n" }.joined()
        return out
    }

    static func strip(_ prompt: String) -> String {
        var text = prompt
        while let open = text.range(of: "<!--"), let close = text.range(of: "-->", range: open.upperBound..<text.endIndex) {
            text.removeSubrange(open.lowerBound..<close.upperBound)
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// What a write did, by the notes' ids, never their text.
    public struct Report: Equatable, Sendable {
        public var kept: [Int] = [], added: [Int] = [], dropped: [Int] = []
        /// Whether the answer gave the day's line for Recently.
        public var day = false
        public var refused: [Refused] = []
        /// Each note's short line in the pet's voice, by the kept note's text.
        public var signs: [String: String] = [:]

        public struct Refused: Equatable, Sendable {
            public var line: String
            public var why: String
        }
    }

    static let dayHeading = "Day"

    /// The memory the answer writes, from `memory` as it is. A note the
    /// answer repeats word for word keeps its id, its days and its pin; a
    /// new one gets the next id and `day`. A pinned note the answer left
    /// out stays, and a new note that says a pinned one in other words
    /// (`rewords`) is refused: the pin wins. Nil, with nothing changed, for
    /// an answer that lacks a section's heading (an empty section is fine),
    /// or one that would drop every note of a memory that has some.
    public static func read(_ reply: String, memory: WrittenMemory, day: String, fallback: String) -> (next: WrittenMemory, report: Report)? {
        var lines: [WrittenMemory.Section: [String]] = [:], dayLine: String?
        var heading: String?, seen: Set<WrittenMemory.Section> = []
        for raw in reply.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("## ") {
                heading = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                if let section = WrittenMemory.Section.allCases.first(where: { $0.heading == heading }) { seen.insert(section) }
                continue
            }
            guard let heading, !line.isEmpty else { continue }
            let text = line.hasPrefix("- ") ? String(line.dropFirst(2)) : line
            if heading == dayHeading {
                if dayLine == nil { dayLine = text }
            } else if let section = WrittenMemory.Section.allCases.first(where: { $0.heading == heading }), line.hasPrefix("- ") {
                lines[section, default: []].append(text)
            }
        }
        // A section left out, or an answer cut short, would drop its notes.
        guard seen.count == WrittenMemory.Section.allCases.count else { return nil }
        guard memory.notes.isEmpty || !lines.values.allSatisfy(\.isEmpty) else { return nil }

        var report = Report(), next = WrittenMemory(recently: memory.recently)
        next.unread = memory.unread
        var id = memory.notes.map(\.id).max() ?? 0
        func same(_ a: String, _ b: String) -> Bool { a.lowercased() == b.lowercased() }
        for section in WrittenMemory.Section.allCases {
            for line in lines[section] ?? [] {
                let parts = line.components(separatedBy: " | ")
                let text = bare(parts[0])
                let sign = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces).lowercased() : nil
                func refuse(_ why: String) { report.refused.append(.init(line: line, why: why)) }
                guard !text.isEmpty, !next.notes.contains(where: { same($0.text, text) }) else { continue }
                let note: WrittenMemory.Note
                if var old = memory.notes.first(where: { same($0.text, text) }) {
                    guard old.pinned || next.notes(in: section).count < WrittenMemory.perSection else { refuse("the section is full"); continue }
                    old.section = section
                    note = old
                    report.kept.append(old.id)
                } else {
                    guard text.count <= NoteRules.maxLength else { refuse("too long"); continue }
                    guard NoteRules.mayKeep(text) else { refuse("private, an order or a secret"); continue }
                    guard !memory.notes.contains(where: { $0.pinned && rewords($0.text, text) }) else { refuse("a pinned note in other words"); continue }
                    guard next.notes(in: section).count < WrittenMemory.perSection else { refuse("the section is full"); continue }
                    id += 1
                    note = .init(id: id, section: section, days: [day], pinned: false, text: text)
                    report.added.append(id)
                }
                next.notes.append(note)
                if let sign, NoteRules.signIsValid(sign) { report.signs[note.text] = sign }
            }
        }
        for pinned in memory.notes where pinned.pinned && !next.notes.contains(where: { $0.id == pinned.id }) {
            next.notes.append(pinned)
            report.kept.append(pinned.id)
        }
        report.dropped = memory.notes.map(\.id).filter { id in !next.notes.contains { $0.id == id } }

        var today = fallback
        if let dayLine, dayLine.count <= NoteRules.maxLength, NoteRules.mayKeep(dayLine) {
            today = dayLine
            report.day = true
        }
        next.recently.removeAll { $0.day == day }
        next.recently = Array(([WrittenMemory.Day(day: day, text: today)] + next.recently).sorted { $0.day > $1.day }.prefix(WrittenMemory.recentDays))
        return (next, report)
    }

    /// A note's text as the answer wrote it, without what the page adds
    /// after a note, should the model copy it: " (pinned)" and the days in
    /// brackets. Copied, they'd make a kept note a new one.
    static func bare(_ text: String) -> String {
        var t = text.trimmingCharacters(in: .whitespaces)
        if t.hasSuffix("]"), let open = t.range(of: " [", options: .backwards),
           t[open.upperBound..<t.index(before: t.endIndex)].allSatisfy({ $0.isNumber || "-, ".contains($0) }) {
            t = String(t[..<open.lowerBound])
        }
        if t.hasSuffix(" (pinned)") { t = String(t.dropLast(" (pinned)".count)) }
        return t.trimmingCharacters(in: .whitespaces)
    }

    /// Whether `b` says the note `a` again in other words: more than half
    /// of the two notes' words, together, are in both, case and signs
    /// ignored. "You like tea." and "You like coffee." are two notes; "You
    /// stroke Boop when you sit down each morning." rewords "... in the
    /// morning.".
    static func rewords(_ a: String, _ b: String) -> Bool {
        func words(_ s: String) -> Set<Substring> { Set(NoteRules.lower(s).split(separator: " ")) }
        let x = words(a), y = words(b)
        return !x.isEmpty && 2 * x.intersection(y).count > x.union(y).count
    }

    /// FACTS, from the span's tallies and its dates (`range`): "From
    /// Monday 2026-10-26 to Tuesday 2026-10-27. You were at the Mac 7 hours,
    /// stroked Boop 3 times and talked to it twice. Agents finished 9
    /// turns, 1 failed, most on "api"."
    public static func certain(_ t: MemoryReader.Tallies, range: String) -> String {
        func times(_ n: Int) -> String { n == 1 ? "once" : n == 2 ? "twice" : "\(n) times" }
        var you: [String] = []
        if t.hereMinutes >= 60 { you.append("were at the Mac \(t.hereMinutes / 60) hour\(t.hereMinutes / 60 == 1 ? "" : "s")") }
        if t.strokes > 0 { you.append("stroked Boop \(times(t.strokes))") }
        if t.pokes > 0 { you.append("poked it \(times(t.pokes))") }
        if t.talks > 0 { you.append("talked to it \(times(t.talks))") }
        var out = range.contains(" to ") ? "From \(range)." : "On \(range)."
        if !you.isEmpty {
            out += " You " + (you.count == 1 ? you[0] : you.dropLast().joined(separator: ", ") + " and " + you.last!) + "."
        }
        out += t.turns == 0 ? " Agents finished no turns."
            : " Agents finished \(t.turns) turn\(t.turns == 1 ? "" : "s"), \(t.failed) failed, most on \"\(t.thread)\"."
        return out
    }
}
