import Foundation
import MellowHarness

/// Every field a page can hold, in words: what a page template
/// (`steering/decision/page-template.md`, `steering/writer/page-template.md`)
/// may name, `{mood.text}`. `example` is the whole list, with made-up
/// values. The rules read the same page in numbers (`Page`).
public struct PageFields: CheckedShape, Equatable {
    public struct Personality: Codable, Equatable, Sendable {
        public var name = ""
        /// The chosen soul's PERSONALITY.
        public var text = ""
        /// The colour its body has, a sentence.
        public var looks: String?
    }

    /// What Boop remembers (`Memory`).
    public struct Memory: Codable, Equatable, Sendable {
        /// The notes it kept of the person.
        public var knows: [String] = []
        /// The last days, in counts, and Boop's mood in them.
        public var lately: [String] = [], moods: [String] = []
        public init(knows: [String] = [], lately: [String] = [], moods: [String] = []) {
            self.knows = knows
            self.lately = lately
            self.moods = moods
        }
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
        /// What Boop itself is doing, a sentence: whom it watches, or that it's quiet.
        public var doing: String?
        /// What it calls the person, and whether the line may now.
        public var callsThem: String?
        /// Boop's day, which starts at dawn: `2026-12-24`.
        public var today = ""
        public var onCall = false, personSpeaks = false, hushed = false, raining = false
        /// An agent works, or waits on the person.
        public var agentsWork = false
        /// The agents that wait on the person, where, and for what.
        public var waiting: String?
        /// What's left of each agent's usage limit, a sentence each.
        public var limits: [String] = []
    }

    public struct Recent: Codable, Equatable, Sendable {
        /// The transcript's latest lines, oldest first. Boop's own words are
        /// left out: they can repeat what you asked an agent.
        public var rows: [String] = []
        /// The same, with Boop's words in full.
        public var rowsWithBoopsWords: [String] = []
        /// Boop's last lines today, quoted, for the next to be unlike them.
        public var lastLines: String?
    }

    /// What the event's turn was about (`TurnDigest`), scrubbed, cut and
    /// with no code.
    public struct AgentTalk: Codable, Equatable, Sendable {
        public var youAsked: String?
        /// The steps the agent named, its result card, and its own recap.
        public var steps: String?, resultCard: String?, recap: String?
        public var agentAnswered: String?
        public init(youAsked: String? = nil, steps: String? = nil, resultCard: String? = nil, recap: String? = nil, agentAnswered: String? = nil) {
            self.youAsked = youAsked
            self.steps = steps
            self.resultCard = resultCard
            self.recap = recap
            self.agentAnswered = agentAnswered
        }
    }

    public struct JustHappened: Codable, Equatable, Sendable {
        /// The event's line in the transcript, and what adds to it.
        public var text = ""
        /// How long the turn took, and which failure in a row it is.
        public var took: String?
        /// What came after it, with Boop's words in full: what Boop did
        /// about it first.
        public var since: [String] = []
    }

    /// The line asked for.
    public struct Wish: Codable, Equatable, Sendable {
        /// Why it's asked for, in a few words (`WriterAnswer.moment`).
        public var why = ""
        /// The purpose and the length decided on.
        public var kind: String?
        /// Whether it's said out loud, shown or neither, and how long it may be.
        public var goesOut = ""
        /// What the answer must hold.
        public var answer = ""
    }

    public var personality = Personality()
    public var memory = Memory()
    public var mood = Mood()
    public var trueNow = TrueNow()
    public var recent = Recent()
    public var agentTalk = AgentTalk()
    public var justHappened = JustHappened()
    public var wish = Wish()

    /// The writer's `rows`, each put before or after the event at `seq`.
    mutating func show(_ rows: [Page.Row], around seq: Int) {
        let newest = rows.suffix(Page.rowsMost)
        recent.rowsWithBoopsWords = newest.filter { $0.seq < seq }.map(\.text)
        justHappened.since = newest.filter { $0.seq > seq }.map(\.text)
    }

    public static let example = PageFields(
        personality: Personality(name: "Boop", text: "Boop is lively and always on the person's side.\nAt heart Boop is cheeky: playful, a bit sassy and a little smug.",
                                 looks: "Boop's gel is blue."),
        memory: Memory(knows: ["You ship on Fridays."], lately: ["Wednesday: here 09:10 to 19:40, 31 turns"], moods: ["Wednesday: mostly happy"]),
        mood: Mood(name: "calm", level: 1, text: "Calm. Boop is settled and content, at rest.", feelings: "happy 0.4, tired 0.3",
                   missesYou: true, minutesSinceBoopSpoke: 47),
        trueNow: TrueNow(clock: "Thursday, 14:14", doing: "Boop is watching claude work on \"shop\".",
                         callsThem: "Boop calls the person \"boss\" now and then: this line may, unless it's about sad news.", today: "2026-12-24", onCall: true, personSpeaks: true, hushed: true, raining: true, agentsWork: true,
                         waiting: "codex on \"api\" for an OK, claude on \"blog\" with a question (2 in all)", limits: ["Claude has 8% of its usage limit left. It starts over Saturday night."]),
        recent: Recent(rows: ["[13:27] Boop said something.", "[14:11] It started raining."],
                       rowsWithBoopsWords: ["[13:27] Boop said: \"tests again? bold.\"", "[14:11] It started raining."],
                       lastLines: "\"tests again? bold.\" \"the lamp winked first\""),
        agentTalk: AgentTalk(youAsked: "Fix the checkout total.", steps: "finding the cause; fixing the tax", resultCard: "total fixed / tests green",
                             recap: "The checkout adds up again.", agentAnswered: "Fixed: the tax was added twice."),
        justHappened: JustHappened(text: "claude finished turn 3 on \"shop\": done, a long turn.", took: "It took 12 min.",
                                   since: ["[14:14] Boop had a happy moment."]),
        wish: Wish(why: "a turn of 12 minutes just finished", kind: "brag, a whole line", goesOut: "May speak: yes, out loud.", answer: "SAY? FACE?"))

    /// All a decision model may be told. Any other field is the writer's
    /// only, whatever the decision's template says, and so is a new one
    /// until it's named here: what you asked an agent, what it answered,
    /// Boop's own words, what it remembers of you, and the line asked for.
    static let forDecision: Set = ["personality.name", "personality.text",
                                   "mood.name", "mood.level", "mood.text", "mood.feelings", "mood.misses_you", "mood.minutes_since_boop_spoke",
                                   "true_now.clock", "true_now.today", "true_now.on_call", "true_now.person_speaks", "true_now.hushed",
                                   "true_now.raining", "true_now.agents_work", "true_now.waiting", "true_now.limits",
                                   "recent.rows", "just_happened.text", "just_happened.took"]

    /// The fields that stay as they are for hours: a conversation is told a
    /// part made of these alone once, and again when it changes.
    static let lasting: Set = ["personality.name", "personality.text", "personality.looks", "memory.knows", "memory.lately", "memory.moods",
                               "mood.text"]
}
