import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

/// The written memory: MEMORY.md, the dream's page and the reading of its
/// answer, the day's notes, and MEMORY as the brain reads it.
final class WrittenMemoryTests: XCTestCase {
    static let file = """
        # Boop's memory

        Written on this Mac as Boop dreams.

        ## You
        - m3 · 2026-10-20, 2026-10-30 · You work late most nights, and you say please to claude.
        - a line the person wrote by hand

        ## Your work
        - m12 · 2026-10-26, 2026-10-30 · "api": the test failures that ran all week were fixed on Friday.
        - m15 · 2026-10-01 · "blog": moving to a new host, half done.

        ## You and Boop
        - m9 · pinned · 2026-09-14, 2026-10-30 · You stroke Boop when you sit down in the morning.
        - m11 · 2026-09-02 · You told Boop its favourite snack is cookies.

        ## Recently
        - 2026-10-30 · Friday: a long day on "api"; the tests finally passed.
        - 2026-10-29 · Thursday: three turns broke on "api".
        """

    /// Who reads the memory, one sentence for Settings and the memory
    /// pane, true for each setting: your agents always; the tool the
    /// dream writes with (the first found) and the one Boop thinks with.
    func testWhoReadsItSaysTrueForEachSetting() {
        XCTAssertEqual(WrittenMemory.readers(name: "Mochi", found: [], mind: nil),
                       "Mochi keeps this on this Mac. Only your agents read it.")
        XCTAssertEqual(WrittenMemory.readers(name: "Mochi", found: [.claude, .codex], mind: nil),
                       "Mochi keeps this on this Mac. Only your agents and Claude Code read it.")
        XCTAssertEqual(WrittenMemory.readers(name: "Mochi", found: [.claude, .codex], mind: .claude),
                       "Mochi keeps this on this Mac. Only your agents and Claude Code read it.")
        XCTAssertEqual(WrittenMemory.readers(name: "Mochi", found: [.claude, .codex], mind: .codex),
                       "Mochi keeps this on this Mac. Only your agents, Claude Code and Codex read it.")
    }

    /// MEMORY.md reads back as it was written, a line it can't read kept
    /// where it was, a pinned note pinned.
    func testTheFileRoundTrips() {
        let m = WrittenMemory.parse(Self.file)
        XCTAssertEqual(m.notes.map(\.id), [3, 12, 15, 9, 11])
        XCTAssertEqual(m.notes(in: .boop).map(\.pinned), [true, false])
        XCTAssertEqual(m.recently.map(\.day), ["2026-10-30", "2026-10-29"])
        XCTAssertEqual(m.unread["You"], ["- a line the person wrote by hand"])
        XCTAssertEqual(WrittenMemory.parse(m.markdown), m)
    }

    /// MEMORY: each section a line, Recently named from today, the
    /// weekday a line starts with left to the day; within its budget,
    /// Recently cut to 3 days first, then the oldest notes.
    func testMemoryAsTheBrainReadsIt() throws {
        let m = WrittenMemory.parse(Self.file)
        let section = try XCTUnwrap(m.section(today: "2026-10-31"))
        XCTAssertTrue(section.hasPrefix("MEMORY ("))
        XCTAssertTrue(section.contains("You and Boop: You stroke Boop when you sit down in the morning."))
        XCTAssertTrue(section.contains("Recently: Yesterday, a long day on \"api\"; the tests finally passed. 2 days ago, three turns broke"))
        XCTAssertEqual(Steering.Budget.memory, 300)
        XCTAssertLessThanOrEqual(Steering.tokens(section), Steering.Budget.memory)
        let small = try XCTUnwrap(m.section(today: "2026-10-31", budget: 80))
        XCTAssertLessThanOrEqual(Steering.tokens(small), 80)
        XCTAssertFalse(small.contains("blog"), "the oldest note goes first")
        XCTAssertNil(WrittenMemory().section(today: "2026-10-31"), "nothing remembered, no section")
    }

    func read(_ reply: String, day: String = "2026-10-31") -> (WrittenMemory, DreamWrite.Report)? {
        DreamWrite.read(reply, memory: WrittenMemory.parse(Self.file), day: day, fallback: "Saturday: a day.").map { ($0.next, $0.report) }
    }

    /// The answer is the whole memory again: a note repeated word for word
    /// keeps its id and days, a new one gets the next id and today, one left
    /// out goes, and a pinned one stays whatever the answer says.
    func testTheAnswerIsTheWholeMemory() throws {
        let (m, r) = try XCTUnwrap(read("""
            Here it is:
            ## You
            - You work late most nights, and you say please to claude.
            - You like small commits, one idea each. | tiny commits, boss
            ## Your work
            - "api": you and claude fixed the tests on Friday.
            ## You and Boop
            - You told Boop its favourite snack is cookies.
            ## Day
            Saturday: you fixed "api" and stroked Boop.
            """))
        XCTAssertEqual(r.kept, [3, 11, 9], "the pinned note stays, though the answer left it out")
        XCTAssertEqual(r.added, [16, 17])
        XCTAssertEqual(r.dropped, [12, 15])
        XCTAssertEqual(m.notes.first { $0.id == 3 }?.days, ["2026-10-20", "2026-10-30"])
        XCTAssertEqual(m.notes.first { $0.id == 16 }?.days, ["2026-10-31"])
        XCTAssertEqual(r.signs, ["You like small commits, one idea each.": "tiny commits, boss"])
        XCTAssertEqual(m.recently.first?.text, "Saturday: you fixed \"api\" and stroked Boop.")
        XCTAssertTrue(r.day)
        XCTAssertEqual(m.unread["You"], ["- a line the person wrote by hand"], "a line of yours it can't read stays")
    }

    /// Code checks form only: a note too long, private by the list or past
    /// a full section is refused; the rest of the answer still lands.
    func testCodeChecksTheForm() throws {
        let many = (1...9).map { "- You like fruit number \($0)." }.joined(separator: "\n")
        let (m, r) = try XCTUnwrap(read("""
            ## You
            - You saw a doctor about it.
            - \(String(repeating: "long ", count: 40))
            \(many)
            ## Your work
            ## You and Boop
            ## Day
            You saw a doctor.
            """))
        XCTAssertEqual(r.refused.map(\.why), ["private, an order or a secret", "too long", "the section is full"])
        XCTAssertEqual(m.notes(in: .you).count, WrittenMemory.perSection)
        XCTAssertFalse(r.day)
        XCTAssertEqual(m.recently.first?.text, "Saturday: a day.", "the day's own line")
    }

    /// An answer that doesn't read, one that leaves a section's heading
    /// out (cut short, say), or one that would empty a memory that has
    /// notes, changes nothing.
    func testABadAnswerChangesNothing() {
        XCTAssertNil(read("I could not do that."))
        XCTAssertNil(read("## You\n## Your work\n## You and Boop\n## Day\nnothing"))
        XCTAssertNil(read("## You\n- You work late most nights, and you say please to claude.\n## Your work\n- \"blog\": moving to a new host, half done."),
                     "no You and Boop: its notes would go")
        XCTAssertNotNil(DreamWrite.read("## You\n## Your work\n## You and Boop\n## Day\na quiet day", memory: WrittenMemory(), day: "2026-10-31",
                                        fallback: "x"), "an empty memory may stay empty")
    }

    /// What the page writes after a note, " (pinned)" and its days in
    /// brackets, copied back is not part of it: the note is kept, not
    /// added again, and its line is kept by the note's own text.
    func testWhatThePageAddsIsNotCopied() throws {
        let (m, r) = try XCTUnwrap(read("""
            ## You
            - you work late most nights, and you say please to claude. [2026-10-20, 2026-10-30] | night owl
            ## Your work
            - "blog": moving to a new host, half done. [2026-10-01]
            ## You and Boop
            - You stroke Boop when you sit down in the morning. (pinned) [2026-09-14, 2026-10-30]
            ## Day
            A day.
            """))
        XCTAssertEqual(r.added, [])
        XCTAssertEqual(r.kept, [3, 15, 9])
        XCTAssertEqual(m.notes.filter(\.pinned).map(\.id), [9], "the pinned note once")
        XCTAssertEqual(r.signs, ["You work late most nights, and you say please to claude.": "night owl"])
    }

    /// The pin wins: a new note that says a pinned one in other words is
    /// refused, and the pinned note stays as it was. Another note that
    /// shares a few words is its own.
    func testAPinnedNoteInOtherWordsIsRefused() throws {
        let (m, r) = try XCTUnwrap(read("""
            ## You
            ## Your work
            ## You and Boop
            - You stroke Boop when you sit down each morning.
            - You stroke Boop at night.
            ## Day
            A day.
            """))
        XCTAssertEqual(r.refused.map(\.why), ["a pinned note in other words"])
        XCTAssertEqual(m.notes(in: .boop).map(\.text), ["You stroke Boop at night.", "You stroke Boop when you sit down in the morning."])
        XCTAssertTrue(DreamWrite.rewords("You stroke Boop when you sit down in the morning.", "You stroke Boop when you sit down each morning."))
        XCTAssertFalse(DreamWrite.rewords("You like tea.", "You like coffee."))
    }

    /// A section holds at most `perSection` notes, kept ones too: a memory
    /// edited by hand past it comes back to it.
    func testAFullSectionCapsKeptNotesToo() throws {
        let nine = (1...9).map { "- m\($0) · 2026-10-0\($0) · You like fruit number \($0)." }.joined(separator: "\n")
        let memory = WrittenMemory.parse("## You\n\(nine)\n## Your work\n## You and Boop\n")
        XCTAssertEqual(memory.notes(in: .you).count, 9)
        let answer = "## You\n" + (1...9).map { "- You like fruit number \($0)." }.joined(separator: "\n") + "\n## Your work\n## You and Boop\n## Day\nA day."
        let (m, r) = try XCTUnwrap(DreamWrite.read(answer, memory: memory, day: "2026-10-31", fallback: "x"))
        XCTAssertEqual(m.notes(in: .you).count, WrittenMemory.perSection)
        XCTAssertEqual(r.refused.map(\.why), ["the section is full"])
        XCTAssertEqual(r.dropped, [9])
    }

    /// The page: the prompt with its comment gone, then the day, the memory
    /// with pins and days, the notes, the facts and the transcript's lines.
    func testThePage() {
        let input = DreamWrite.Input(memory: WrittenMemory.parse(Self.file), day: "2026-10-31", weekday: "Saturday", facts: "On Saturday.",
                                     notes: ["2026-10-31 14:02 · mind · has a demo on Friday"],
                                     transcript: [.init(at: "09:05", line: "You stroked Boop.")])
        let page = DreamWrite.page(input, prompt: "<!-- for people -->\nKeep the memory.")
        XCTAssertTrue(page.hasPrefix("Keep the memory.\n\nTODAY: Saturday 2026-10-31\n\nMEMORY:\n## You\n- You work late most nights"))
        XCTAssertTrue(page.contains("- You stroke Boop when you sit down in the morning. (pinned) [2026-09-14, 2026-10-30]"))
        XCTAssertTrue(page.contains("NOTES:\n- 2026-10-31 14:02 · mind · has a demo on Friday\n\nFACTS:\nOn Saturday.\n\nTRANSCRIPT:\n09:05 You stroked Boop.\n"))
    }

    /// The day's notes: a line each in memory/<day>.md, none twice, at most
    /// `notesADay`; gone once a dream has read them, or after a week.
    func testTheDaysNotes() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("boop-memory-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: dir) }
        let files = try MemoryStore(directory: dir, today: "2026-10-31")
        let k1 = try files.keep(note: "has a demo on Friday", by: "mind", at: "14:02", day: "2026-10-31")
        XCTAssertEqual(k1, true)
        let k2 = try files.keep(note: "Has a demo on Friday", by: "claude", at: "15:00", day: "2026-10-31")
        XCTAssertEqual(k2, false)
        let k3 = try files.keep(note: "You want small commits.", by: "claude", at: "15:40", day: "2026-10-31")
        XCTAssertEqual(k3, true)
        let k4 = try files.keep(note: "old", by: "mind", at: "09:00", day: "2026-10-20")
        XCTAssertEqual(k4, true)
        XCTAssertEqual(files.notes(day: "2026-10-31"), ["14:02 · mind · has a demo on Friday", "15:40 · claude · You want small commits."])
        XCTAssertEqual(files.noteDays(), ["2026-10-20", "2026-10-31"])
        files.removeNotes([:], today: "2026-10-31")
        XCTAssertEqual(files.noteDays(), ["2026-10-31"], "a note older than a week goes unread")
        files.removeNotes(["2026-10-31": ["14:02 · mind · has a demo on Friday"]], today: "2026-10-31")
        XCTAssertEqual(files.notes(day: "2026-10-31"), ["15:40 · claude · You want small commits."], "only the notes read go")
        files.removeNotes(["2026-10-31": ["15:40 · claude · You want small commits."]], today: "2026-10-31")
        XCTAssertEqual(files.noteDays(), [])
        for n in 0..<40 { try files.keep(note: "note \(n)", by: "mind", at: "10:00", day: "2026-11-01") }
        XCTAssertEqual(files.notes(day: "2026-11-01").count, MemoryStore.notesADay)
    }

    /// MOOD.md keeps the last `moodDays` days, and at most
    /// `moodChangesADay` changes in a day's line.
    func testMoodMdIsCapped() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("boop-memory-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: dir) }
        let files = try MemoryStore(directory: dir, today: "2026-10-31")
        for d in 1...9 { try files.keep(mood: "calm", from: nil, at: "09:00", day: String(format: "2026-10-%02d", d)) }
        XCTAssertEqual(files.moodDays().map(\.day), (3...9).reversed().map { String(format: "2026-10-%02d", $0) })
        for h in 10..<30 { try files.keep(mood: h % 2 == 0 ? "happy" : "calm", from: nil, at: "\(h % 24):00", day: "2026-10-09") }
        XCTAssertEqual(files.moodDays().first?.text.components(separatedBy: ", ").count, MemoryStore.moodChangesADay)
    }

    /// A dream of Friday 2026-10-30, from `t`.
    static func friday(_ t: MemoryReader.Tallies) -> Dream {
        Dream(day: "2026-10-30", weekday: "Friday", tags: MemoryReader.tags(t), sentence: MemoryReader.sentence(t),
              fact: MemoryReader.fact(t), about: "today", range: "Friday 2026-10-30")
    }

    /// With no day line that passes, Recently gets the dream's own
    /// sentence, which is always true, by the span's weekdays.
    func testRecentlyFallsBackOnTheDream() async throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("boop-memory-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: dir) }
        let files = try MemoryStore(directory: dir, today: "2026-10-31")
        let memory = Memory(store: try KeyValueStore(directory: nil), time: LocalTime(timeZone: TimeZone(identifier: "UTC")!),
                            writer: StubWriter.of("no"), prompt: "p", files: files)
        var t = MemoryReader.Tallies()
        t.strokes = 2
        let asked = await memory.ask(Self.friday(t), tallies: t)
        let night = try XCTUnwrap(asked)
        memory.apply(night)
        XCTAssertEqual(files.written().recently.first?.text, "Friday: you stroked it 2 times.")
    }

    /// Recently keeps the newest 7 days.
    func testRecentlyKeepsAWeek() {
        var m = WrittenMemory()
        for d in 1...9 {
            m = DreamWrite.read("## You\n## Your work\n## You and Boop\n## Day\nday \(d).", memory: m, day: String(format: "2026-10-%02d", d), fallback: "x")!.next
        }
        XCTAssertEqual(m.recently.map(\.day), (3...9).reversed().map { String(format: "2026-10-%02d", $0) })
    }

    /// FACTS, from the tallies and the span's dates.
    func testTheFacts() {
        var t = MemoryReader.Tallies()
        t.hereMinutes = 7 * 60
        t.strokes = 3
        t.talks = 2
        t.turns = 9
        t.failed = 1
        t.threads = ["api": 6, "blog": 3]
        let certain = DreamWrite.certain(t, range: "Tuesday 2026-10-27")
        XCTAssertEqual(DreamWrite.certain(t, range: "Monday 2026-10-26 to Tuesday 2026-10-27").prefix(46),
                       "From Monday 2026-10-26 to Tuesday 2026-10-27. ")
        XCTAssertEqual(certain, "On Tuesday 2026-10-27. You were at the Mac 7 hours, stroked Boop 3 times and talked to it twice. Agents finished 9 turns, 1 failed, most on \"api\".")
    }

    /// The dream's write: the page holds the day's notes, the answer lands
    /// in MEMORY.md with each note's line, and the notes it read go.
    func testTheNightsWriteKeepsMemoryMd() async throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("boop-memory-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: dir) }
        let files = try MemoryStore(directory: dir, today: "2026-10-31")
        let memory = Memory(store: try KeyValueStore(directory: nil), time: LocalTime(timeZone: TimeZone(identifier: "UTC")!),
                            writer: StubWriter.of("## You\n## Your work\n## You and Boop\n- You stroke Boop most mornings. | pet me first\n## Day\nFriday: you stroked Boop 3 times."),
                            prompt: "p", files: files)
        try files.keep(note: "strokes it first thing", by: "mind", at: "09:01", day: "2026-10-30")
        var t = MemoryReader.Tallies()
        t.strokes = 3
        let asked = await memory.ask(Self.friday(t), tallies: t)
        let night = try XCTUnwrap(asked)
        XCTAssertTrue(night.page.contains("stroked Boop 3 times"))
        XCTAssertTrue(night.page.contains("- 2026-10-30 09:01 · mind · strokes it first thing"))
        let report = try XCTUnwrap(memory.apply(night))
        XCTAssertEqual(report.added, [1])
        let written = files.written()
        XCTAssertEqual(written.notes(in: .boop).map(\.text), ["You stroke Boop most mornings."])
        XCTAssertEqual(written.recently.map(\.day), ["2026-10-30"])
        XCTAssertEqual(files.days().signs, ["You stroke Boop most mornings.": "pet me first"])
        XCTAssertEqual(files.noteDays(), [], "read, so gone")
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("history/2026-10-30/MEMORY.md").path))
    }
}

/// A writer that always replies the same. Not nested in a test: the shim's
/// runner generator would take it for the test class.
struct StubWriter: DreamModel {
    let reply: String
    func run(_ text: String) async -> String? { reply }
    static func of(_ reply: String) -> @Sendable () -> DreamModel? { { StubWriter(reply: reply) } }
}

extension Memory {
    /// The dream's question and its answer, in one call.
    func ask(_ dream: Dream, tallies: MemoryReader.Tallies) async -> Night? {
        guard let night = question(dream, tallies: tallies) else { return nil }
        return await answer(night)
    }
}
