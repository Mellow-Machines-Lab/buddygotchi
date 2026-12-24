import Foundation
import MellowHarness

/// Every field a page can hold, in words: what a page template
/// (`steering/decision/page-template.md`, `steering/writer/page-template.md`)
/// may name, `{mood.text}`. `example` is the whole list, with made-up
/// values. The rules read the same page in numbers (`Page`).
public struct PageFields: CheckedShape, Equatable {
    public struct Personality: Codable, Equatable, Sendable {
        /// The chosen soul's PERSONALITY.
        public var text = ""
    }

    public struct Mood: Codable, Equatable, Sendable {
        public var name = ""
        /// An upset's strength, 1 to 3.
        public var level = 1
        /// The mood's own file.
        public var text = ""
        /// The feelings that stand out, strongest first.
        public var feelings = ""
        public var missesYou = false
        /// None when it said nothing in the last two hours.
        public var minutesSinceBoopSpoke: Int?
    }

    public struct TrueNow: Codable, Equatable, Sendable {
        public var clock = ""
        public var onCall = false, personSpeaks = false, hushed = false, raining = false
        /// An agent works, or waits on the person.
        public var agentsWork = false
        /// The agent that waits on the person, and where.
        public var waiting: String?
    }

    public struct Recent: Codable, Equatable, Sendable {
        /// The transcript's latest lines, oldest first. Boop's own words are
        /// left out: they can repeat what you asked an agent.
        public var rows: [String] = []
        /// The same, with Boop's words in full.
        public var rowsWithBoopsWords: [String] = []
    }

    public struct AgentTalk: Codable, Equatable, Sendable {
        public var youAsked: String?
        public var agentAnswered: String?
        public init(youAsked: String? = nil, agentAnswered: String? = nil) {
            self.youAsked = youAsked
            self.agentAnswered = agentAnswered
        }
    }

    public struct JustHappened: Codable, Equatable, Sendable {
        /// The event's line in the transcript, and what adds to it.
        public var text = ""
    }

    public var personality = Personality()
    public var mood = Mood()
    public var trueNow = TrueNow()
    public var recent = Recent()
    public var agentTalk = AgentTalk()
    public var justHappened = JustHappened()

    public static let example = PageFields(
        personality: Personality(text: "Boop is lively and always on the person's side.\nAt heart Boop is cheeky: playful, a bit sassy and a little smug."),
        mood: Mood(name: "calm", level: 1, text: "Calm. Boop is settled and content, at rest.", feelings: "happy 0.4, tired 0.3",
                   missesYou: true, minutesSinceBoopSpoke: 47),
        trueNow: TrueNow(clock: "Thursday, 14:14", onCall: true, personSpeaks: true, hushed: true, raining: true, agentsWork: true,
                         waiting: "codex on \"api\""),
        recent: Recent(rows: ["[13:27] Boop said something.", "[14:11] It started raining."],
                       rowsWithBoopsWords: ["[13:27] Boop said: \"tests again? bold.\"", "[14:11] It started raining."]),
        agentTalk: AgentTalk(youAsked: "Fix the checkout total.", agentAnswered: "Fixed: the tax was added twice."),
        justHappened: JustHappened(text: "claude finished turn 3 on \"shop\": done, a long turn."))

    /// The fields a decision model never gets, whatever its template says:
    /// what you asked an agent, what it answered, and Boop's own words.
    static let writerOnly = ["agent_talk.you_asked", "agent_talk.agent_answered", "recent.rows_with_boops_words"]
}
