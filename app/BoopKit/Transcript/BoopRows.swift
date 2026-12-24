import Foundation
import MellowHarness

// What Boop, its core and its clock write in the transcript.

/// `heartbeat`: Boop looking in by itself.
public struct CheckInRow: TranscriptRow {
    /// `idle` is `check_in` in older transcripts' words.
    public enum Specific: String, Codable, Sendable { case working, idle, checkIn = "check_in" }
    public var specificType: Specific

    public static let example = CheckInRow(specificType: .working)
}

/// `needs_you_start`: an agent's request showing.
public struct NeedsYouRow: TranscriptRow {
    public enum Specific: String, Codable, Sendable { case needsYou = "needs_you" }
    public var specificType = Specific.needsYou
    public var session: String
    public var agent: String
    /// The request's row.
    public var `for`: Int?
    public var by: String
    public var ok: Bool
    public var requiresUserInput: Bool?
    public var message: String

    public static let example = NeedsYouRow(session: "s1", agent: "claude", for: 12, by: "rule", ok: true, requiresUserInput: true,
                                            message: "Boop showed that claude needs you.")
}

/// `needs_you_end`: it stopped showing: answered (`done`), or why not.
public struct NeedsYouOverRow: TranscriptRow {
    public var specificType = NeedsYouRow.Specific.needsYou
    public var session: String
    public var agent: String
    public var by: String
    public var requiresUserInput: Bool?
    public var outcome: Ending
    public var why: String?

    public static let example = NeedsYouOverRow(session: "s1", agent: "claude", by: "rule", requiresUserInput: true, outcome: .failed,
                                                why: "you dismissed it")

    public func check() throws { try outcome.check(why: why) }
}

/// How a thing that took a while ended.
public enum Ending: String, Codable, Sendable {
    case done, failed

    func check(why: String?) throws {
        if self == .done, why != nil { throw ShapeProblem("why: only one that failed has it") }
    }
}

/// `listen_start`, `listen_wait` and `listen_end`: push-to-talk's mic.
public struct ListenRow: TranscriptRow {
    public var specificType: Core.Talker
    public var by: String
    /// Why it ended.
    public var why: String?
    /// What was wrong with the mic.
    public var trouble: String?

    public static let example = ListenRow(specificType: .device, by: "rule", why: "mic failed", trouble: "no microphone")
}

/// `act_start` and `act_end`: a work act beginning, and its result.
public struct ActRow: TranscriptRow {
    public var specificType: AnyWord
    public var session: String
    /// Its sign's words.
    public var words: String
    /// Whether it passed, at its end.
    public var passed: Bool?
    public var topic: String?

    public static let example = ActRow(specificType: "tests", session: "claude/s1", words: "running tests", passed: true, topic: "tests")
}

/// `growth`: Boop reached a level, closed today's ring, or both.
public struct GrowthRow: TranscriptRow {
    public enum Specific: String, Codable, Sendable { case level, ring }
    public var specificType: Specific
    public var level: Int?
    public var ring: Bool?

    public static let example = GrowthRow(specificType: .level, level: 4, ring: true)

    public func check() throws {
        if (specificType == .level) != (level != nil) { throw ShapeProblem("level: goes with a growth of its own name, and only there") }
        if level == nil, ring != true { throw ShapeProblem("ring: missing") }
    }
}

/// `dream`: everything since the last dream, in tags and a sentence.
public struct DreamRow: TranscriptRow {
    public enum Specific: String, Codable, Sendable { case dream }
    public var specificType = Specific.dream
    public var day: String
    public var weekday: String
    public var tags: [String]
    public var sentence: String
    public var fact: String
    public var about: String

    public static let example = DreamRow(day: "2026-12-23", weekday: "Wednesday", tags: ["shipped"], sentence: "We shipped it.",
                                         fact: "shipped on wednesday", about: "yesterday")
}

/// `memory`: the dream's write to the written memory, by note, never its text.
public struct MemoryRow: TranscriptRow {
    public enum Specific: String, Codable, Sendable { case night }
    public struct Refused: Codable, Sendable {
        public var line: String
        public var why: String
    }
    public var specificType = Specific.night
    public var day: String
    public var kept: [String]
    public var added: [String]
    public var dropped: [String]
    public var dayLine: Bool
    public var read: Bool
    public var ms: Int
    public var refused: [Refused]

    public static let example = MemoryRow(day: "2026-12-23", kept: ["m1"], added: ["m2"], dropped: ["m3"], dayLine: true, read: true,
                                          ms: 4200, refused: [Refused(line: "add 4", why: "too long")])
}

/// `heard`: what your words in the row `about` meant, as the writer read them.
public struct HeardRow: TranscriptRow {
    public var specificType: WriterAnswer.Heard
    public var about: Int
    /// Who they were for.
    public var at: WriterAnswer.Target?

    public static let example = HeardRow(specificType: .thanks, about: 12, at: .boop)
}

/// `noted`: a note left for the next dream, and who left it.
public struct NotedRow: TranscriptRow {
    public var specificType: AnyWord = ""
    public var by: String
    public var text: String

    public static let example = NotedRow(by: "mind", text: "You like short answers.")
}

/// `card_start`, an agent's status card; `card_end`, its result or its show.
public struct CardRow: TranscriptRow {
    public enum Specific: String, Codable, Sendable { case status, result, show }
    public struct Line: Codable, Sendable {
        public var says: String
        public var feeling: String
    }
    public var specificType: Specific
    public var session: String
    public var agent: String
    public var text: String
    public var step: Int?
    public var of: Int?
    public var minutes: Int?
    public var detail: String?
    /// Whether it has something to open; a card without says nothing.
    public var link: Bool?
    public var picture: Bool?
    public var lines: [Line]?
    public var seemed: Card.Seemed?
    public var remember: String?

    public static let example = CardRow(specificType: .result, session: "s1", agent: "claude", text: "checkout fixed", step: 2, of: 3,
                                        minutes: 5, detail: "2 files", link: true, picture: true,
                                        lines: [Line(says: "that was a long one", feeling: "proud")], seemed: .pleased,
                                        remember: "You ship on Fridays.")

    public func check() throws {
        if (step == nil) != (of == nil) { throw ShapeProblem("\(step == nil ? "step" : "of"): missing") }
    }
}
