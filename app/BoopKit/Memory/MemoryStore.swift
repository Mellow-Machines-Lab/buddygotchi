import Foundation

/// The only code that reads or writes Boop's memory:
/// `IDENTITY.md`, who this Boop is. It reads it once, when it opens,
/// writes atomically, keeps copies in `history/`, and restores a file that
/// won't parse.
///
/// Hand edits are welcome: the app writes `IDENTITY.md` only at setup and
/// at a rename, and reads it at launch.
public final class MemoryStore {
    public static let longTermFile = "IDENTITY.md"
    public static let historyDir = "history"

    public let directory: URL
    let log: (String) -> Void

    public private(set) var longTerm: LongTerm?

    /// Opens the store as a launch on `today` does.
    public init(directory: URL, today: String = LocalTime().day(Int64(Date().timeIntervalSince1970 * 1000)),
                log: @escaping (String) -> Void = { _ in }) throws {
        self.directory = directory
        self.log = log
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        takeOldNames()
        loadLongTerm(today: today)
    }

    /// The names the files had before: `long-term.md`, and `memory.md` in
    /// lower case.
    static let oldLongTermFile = "long-term.md", oldWrittenFile = "memory.md"

    /// A Boop set up before the files took the names agents' memories
    /// usually have keeps its files, under the new names. `rename` and not
    /// a move: on a disk that ignores case, `memory.md` is `MEMORY.md`.
    func takeOldNames() {
        let fm = FileManager.default
        if !fm.fileExists(atPath: url(Self.longTermFile).path), fm.fileExists(atPath: url(Self.oldLongTermFile).path) {
            try? fm.moveItem(at: url(Self.oldLongTermFile), to: url(Self.longTermFile))
        }
        let names = (try? fm.contentsOfDirectory(atPath: directory.path)) ?? []
        if names.contains(Self.oldWrittenFile), !names.contains(WrittenMemory.fileName) {
            _ = Darwin.rename(url(Self.oldWrittenFile).path, url(WrittenMemory.fileName).path)
        }
    }

    public var isSetUp: Bool { longTerm != nil }
    /// The name it was given at setup, once it's set up.
    public var name: String? { longTerm?.name }

    /// Creates `IDENTITY.md` for a new Boop, and its copy in
    /// `history/<today>/`. Refuses if one exists.
    public func setUp(name: String, seed: UInt64, today: String) throws {
        guard longTerm == nil else { throw Refusal("already set up") }
        let lt = LongTerm(name: try Self.checked(name), hatched: today, seed: seed)
        try write(lt.markdown, Self.longTermFile)
        longTerm = lt
        try keepCopy(lt.markdown, day: today)
    }

    /// Gives Boop a new name in `IDENTITY.md`, keeping the day it hatched
    /// and its seed, and its copy in `history/<today>/`, so the next launch
    /// doesn't take it for a hand edit. The runtime reads it at its next
    /// start. Refuses before setup, or a name `BuddyName` refuses.
    public func rename(to name: String, today: String) throws {
        guard var lt = longTerm else { throw Refusal("not set up") }
        lt.name = try Self.checked(name)
        try write(lt.markdown, Self.longTermFile)
        longTerm = lt
        try keepCopy(lt.markdown, day: today)
    }

    /// The name as it's kept, or a refusal saying what a name is.
    static func checked(_ name: String) throws -> String {
        guard BuddyName.valid(name) else { throw Refusal("a name is 1–\(BuddyName.maxLength) characters, on one line, without · or :") }
        return BuddyName.trimmed(name)
    }

    // MARK: The written memory

    /// `MEMORY.md`, as it is now: empty before the first dream's write.
    /// Read again only when the file's date or size has changed, as the
    /// status asks for it at every event; a hand edit still shows.
    public func written() -> WrittenMemory {
        let file = url(WrittenMemory.fileName)
        let attributes = try? FileManager.default.attributesOfItem(atPath: file.path)
        let stamp = attributes.map { WrittenStamp(date: $0[.modificationDate] as? Date, size: ($0[.size] as? NSNumber)?.intValue) }
        if let stamp, let cached = writtenCache, cached.stamp == stamp { return cached.memory }
        let memory = (try? String(contentsOf: file, encoding: .utf8)).map(WrittenMemory.parse) ?? WrittenMemory()
        writtenCache = stamp.map { (stamp: $0, memory: memory) }
        return memory
    }

    private struct WrittenStamp: Equatable { var date: Date?; var size: Int? }
    private var writtenCache: (stamp: WrittenStamp, memory: WrittenMemory)?

    /// Writes `MEMORY.md`, with a copy in `history/<day>/`.
    public func keep(_ memory: WrittenMemory, day: String) throws {
        try write(memory.markdown, WrittenMemory.fileName)
        writtenCache = nil
        let dir = historyURL(day)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(memory.markdown.utf8).write(to: dir.appendingPathComponent(WrittenMemory.fileName), options: .atomic)
    }

    /// `memory-days.json`: a digest a dream, and each note's line.
    public struct Days: Codable, Equatable, Sendable {
        public var digests: [DayDigest] = []
        /// Each note's short line in the pet's voice, by the note's text.
        public var signs: [String: String] = [:]
        public init() {}

        /// As `DayDigest`: a field the file doesn't have takes its default.
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            digests = try c.decodeIfPresent([DayDigest].self, forKey: .digests) ?? []
            signs = try c.decodeIfPresent([String: String].self, forKey: .signs) ?? [:]
        }

        /// The most digests kept.
        public static let kept = 60

        /// With `digest` in, joined to one for the same day.
        public func keeping(_ digest: DayDigest) -> Days {
            var out = self
            if let i = out.digests.lastIndex(where: { $0.day == digest.day }) {
                out.digests[i] = out.digests[i].joined(with: digest)
            } else {
                out.digests.append(digest)
            }
            out.digests = Array(out.digests.suffix(Self.kept))
            return out
        }
    }

    public static let daysFile = "memory-days.json"

    /// Forgets what the kept files hold about you, with `MEMORY.md` as you
    /// left it: the digests but for their care counts (`DayDigest.forgotten`),
    /// the day's notes, the lines of notes gone, a bad file moved
    /// aside, and every older copy of `MEMORY.md` in `history/`.
    public func forgetLearned() throws {
        let memory = written()
        let notes = Set(memory.notes.map(\.text))
        var days = days()
        days.digests = days.digests.map(\.forgotten)
        days.signs = days.signs.filter { notes.contains($0.key) }
        try keep(days)
        try? FileManager.default.removeItem(at: url(Self.notesDir))
        try? FileManager.default.removeItem(at: url(Self.daysFile + ".broken"))
        let history = directory.appendingPathComponent(Self.historyDir).path
        for day in (try? FileManager.default.contentsOfDirectory(atPath: history)) ?? [] {
            let copy = historyURL(day).appendingPathComponent(WrittenMemory.fileName)
            if let text = try? String(contentsOf: copy, encoding: .utf8), text != memory.markdown { try FileManager.default.removeItem(at: copy) }
        }
    }

    /// The kept days. A file that won't read moves aside, as
    /// `memory-days.json.broken`, so the next write doesn't take it with it.
    public func days() -> Days {
        guard let data = try? Data(contentsOf: url(Self.daysFile)) else { return Days() }
        do {
            return try JSONDecoder().decode(Days.self, from: data)
        } catch {
            keepBroken(Self.daysFile)
            try? FileManager.default.removeItem(at: url(Self.daysFile))
            log("memory: \(Self.daysFile) didn't read (\(error)); moved it to \(Self.daysFile).broken, and the days start again")
            return Days()
        }
    }

    public func keep(_ days: Days) throws {
        try write(String(decoding: try JSONEncoder().encode(days), as: UTF8.self), Self.daysFile)
    }

    // MARK: The day's notes

    public static let notesDir = "memory"
    /// The most notes a day keeps, and the days a note waits for a dream
    /// before it goes unread.
    public static let notesADay = 30, notesKeptDays = 7

    func notesFile(_ day: String) -> String { "\(Self.notesDir)/\(day).md" }

    /// The day's notes, as their file holds them: `14:02 · mind · has a demo on Friday`.
    public func notes(day: String) -> [String] {
        guard let text = try? String(contentsOf: url(notesFile(day)), encoding: .utf8) else { return [] }
        return text.split(separator: "\n").filter { $0.hasPrefix("- ") }.map { String($0.dropFirst(2)) }
    }

    /// The days that have notes, oldest first.
    public func noteDays() -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: url(Self.notesDir).path)) ?? []
        return names.filter { $0.hasSuffix(".md") }.map { String($0.dropLast(3)) }.filter(LocalTime.isDay).sorted()
    }

    /// The notes of the days before `today` that no dream has read yet, the
    /// newest `most`, oldest first: their words alone. Last night's "a demo at
    /// nine" is worth knowing in the morning, dream or no dream.
    public func undreamt(before today: String, most: Int = 5) -> [String] {
        noteDays().filter { $0 < today }.flatMap(notes(day:)).suffix(most).map { note in
            note.components(separatedBy: " · ").dropFirst(2).joined(separator: " · ")
        }
    }

    /// Adds a note to `day`'s file: one line, by who left it (`mind`, or an
    /// agent's name). False, with nothing written, for one that says what
    /// the day already holds, or past `notesADay`.
    @discardableResult
    public func keep(note text: String, by: String, at clock: String, day: String) throws -> Bool {
        let have = notes(day: day)
        let line = text.replacingOccurrences(of: "\n", with: " ")
        guard have.count < Self.notesADay, !have.contains(where: { $0.lowercased().hasSuffix(" · " + line.lowercased()) }) else { return false }
        try writeNotes(have + ["\(clock) · \(by) · \(line)"], day: day)
        return true
    }

    func writeNotes(_ all: [String], day: String) throws {
        try FileManager.default.createDirectory(at: url(Self.notesDir), withIntermediateDirectories: true)
        try write("# Notes, \(day)\n\nLeft during the day by Boop's mind and your agents. The next dream reads them, then they go.\n\n"
                  + all.map { "- \($0)\n" }.joined(), notesFile(day))
    }

    /// Takes out the notes a dream read, `read` by day as their files held
    /// them (`notes(day:)`), and every note older than `notesKeptDays`
    /// before `today`. A note left while the dream was asked waits for the
    /// next one.
    public func removeNotes(_ read: [String: [String]], today: String) {
        let now = LocalTime.dayNumber(today)
        for day in noteDays() {
            let old = now.flatMap { now in LocalTime.dayNumber(day).map { now - $0 > Self.notesKeptDays } } ?? false
            let have = notes(day: day), left = old ? [] : have.filter { !(read[day] ?? []).contains($0) }
            if left.isEmpty {
                try? FileManager.default.removeItem(at: url(notesFile(day)))
            } else if left.count < have.count {
                try? writeNotes(left, day: day)
            }
        }
    }

    // MARK: The mood's days

    public static let moodFile = "MOOD.md"
    /// The days `MOOD.md` keeps, and the most changes it writes for a day.
    public static let moodDays = 7, moodChangesADay = 12

    /// `MOOD.md`'s days, newest first: `2026-12-22 · calm, cross from 16:30`.
    public func moodDays() -> [(day: String, text: String)] {
        guard let text = try? String(contentsOf: url(Self.moodFile), encoding: .utf8) else { return [] }
        return text.split(separator: "\n").filter { $0.hasPrefix("- ") }.compactMap { line in
            let parts = line.dropFirst(2).components(separatedBy: " · ")
            return parts.count == 2 && LocalTime.isDay(parts[0]) ? (parts[0], parts[1]) : nil
        }
    }

    /// Writes `MOOD.md` for a mood that began at `clock` on `day`: how Boop
    /// feels now, and each of the last days' moods in a line. Code writes
    /// it and nothing reads an edit back: it's a view of the transcript.
    public func keep(mood: String, from: String?, at clock: String, day: String) throws {
        var days = moodDays()
        if let i = days.firstIndex(where: { $0.day == day }) {
            if days[i].text.components(separatedBy: ", ").count < Self.moodChangesADay { days[i].text += ", \(mood) from \(clock)" }
        } else {
            days.insert((day, (from.map { "\($0), " } ?? "") + "\(mood) from \(clock)"), at: 0)
        }
        days = Array(days.sorted { $0.day > $1.day }.prefix(Self.moodDays))
        try write("# Boop's mood\n\nWritten by Boop as its mood moves. Editing it changes nothing.\n\nNow: \(mood), since \(clock) on \(day).\n\n## Lately\n"
                  + days.map { "- \($0.day) · \($0.text)\n" }.joined(), Self.moodFile)
    }

    // MARK: The daily counts

    public static let countsFile = "daily-counts.jsonl"
    /// The most rows kept: more than a year.
    public static let countsKept = 400

    /// The rows in `directory`, oldest first. Read with no store opened, so
    /// asking for them changes nothing. A line that won't read is skipped.
    public static func counts(in directory: URL) -> [DayCounts] {
        guard let text = try? String(contentsOf: directory.appendingPathComponent(countsFile), encoding: .utf8) else { return [] }
        return text.split(separator: "\n").compactMap { try? JSONDecoder().decode(DayCounts.self, from: Data($0.utf8)) }
    }

    /// Writes `row`, replacing its day's.
    public func keep(_ row: DayCounts) throws {
        var rows = Self.counts(in: directory).filter { $0.day != row.day }
        rows.append(row)
        rows.sort { $0.day < $1.day }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let lines = try rows.suffix(Self.countsKept).map { String(decoding: try encoder.encode($0), as: UTF8.self) }
        try write(lines.joined(separator: "\n") + "\n", Self.countsFile)
    }

    // MARK: Files

    func url(_ file: String) -> URL { directory.appendingPathComponent(file) }
    func historyURL(_ day: String) -> URL { directory.appendingPathComponent(Self.historyDir).appendingPathComponent(day) }

    /// Missing, it waits for setup. One that reads but isn't the newest copy
    /// in `history/`, a hand edit, is copied to `history/<today>/`, or over
    /// the newest copy when the clock is behind it, so a later break brings
    /// the edit back. One that won't parse is kept as `IDENTITY.md.broken`
    /// and comes back from the newest copy that reads: setup's, an edit's,
    /// or a day's that older apps kept.
    func loadLongTerm(today: String) {
        let file = Self.longTermFile
        // An I/O failure says nothing about the contents: leave the file
        // alone, as when it is missing, instead of restoring over it.
        guard let data = try? Data(contentsOf: url(file)) else { longTerm = nil; return }
        let copy = newestCopy()
        do {
            guard let text = String(data: data, encoding: .utf8) else { throw MemoryParseError("not UTF-8") }
            longTerm = try LongTerm.parse(text)
            guard text != copy?.text else { return }
            let day = max(today, copy?.day ?? today)
            do {
                try keepCopy(text, day: day)
                log("memory: \(file) was edited; kept a copy in history/\(day)")
            } catch {
                log("memory: copying \(file) to history/\(day) failed: \(error)")
            }
        } catch {
            keepBroken(file)
            guard let copy else {
                log("memory: \(file) didn't read (\(error)) and there's no copy in history; kept it as \(file).broken")
                return
            }
            log("memory: \(file) didn't read (\(error)); restored from history/\(copy.day), kept the old one as \(file).broken")
            longTerm = copy.longTerm
            try? write(copy.text, file)
        }
    }

    /// The newest copy of `IDENTITY.md` in `history/` that reads.
    func newestCopy() -> (day: String, text: String, longTerm: LongTerm)? {
        let history = directory.appendingPathComponent(Self.historyDir).path
        let days = ((try? FileManager.default.contentsOfDirectory(atPath: history)) ?? []).filter(LocalTime.isDay).sorted(by: >)
        for day in days {
            // A copy kept under the file's old name still counts.
            guard let text = [Self.longTermFile, Self.oldLongTermFile].lazy
                    .compactMap({ try? String(contentsOf: self.historyURL(day).appendingPathComponent($0), encoding: .utf8) }).first,
                  let longTerm = try? LongTerm.parse(text)
            else { continue }
            return (day, text, longTerm)
        }
        return nil
    }

    /// Writes `text` to `history/<day>/IDENTITY.md`, replacing a copy there.
    func keepCopy(_ text: String, day: String) throws {
        let dir = historyURL(day)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: dir.appendingPathComponent(Self.longTermFile), options: .atomic)
    }

    /// Copies a file that won't parse to `<file>.broken`.
    func keepBroken(_ file: String) {
        let broken = url(file + ".broken")
        try? FileManager.default.removeItem(at: broken)
        try? FileManager.default.copyItem(at: url(file), to: broken)
    }

    /// Atomic: a temporary file renamed over the old one.
    func write(_ text: String, _ file: String) throws {
        try Data(text.utf8).write(to: url(file), options: .atomic)
    }
}
