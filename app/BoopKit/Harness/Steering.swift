import Foundation
import MellowHarness

/// Boop's steering: MellowHarness's
/// folder of Markdown files, a copy of
/// `characters/boop/steering/`: `souls/classic.md`, the other souls in `souls/` (`Soul`) and
/// `moods/*.md`. A personality's front matter, and a talk file's over it,
/// go to the core, not to the brain.
extension Steering {
    public struct PersonalityFile: Equatable, Sendable {
        public var rules: Personality.Rules
        /// The PERSONALITY section.
        public var text: String
    }

    /// Reads a steering folder, and throws if its personality is
    /// missing. A mood's file is optional: a mood without one reads as the
    /// resting mood's (`mood(_:)`).
    public init(directory: URL) throws {
        // Its files' paths are read from where they are: through a link (a
        // pack fetched into characters/), the folder's resolved path.
        try self.init(folder: directory.resolvingSymlinksInPath())
        guard files[Steering.soul] != nil else { throw SteeringError("\(Steering.soul).md is missing from \(directory.path)") }
    }

    /// The personality's file, `souls/classic.md`: who this character is.
    public static let soul = "souls/classic"
    /// The signs for a dream and for a reply, and what the LLM is told to
    /// do with the memory each night.
    public static let dreamSigns = "sign-lines/dreams", replySigns = "sign-lines/replies"
    public static let nightly = "memory/nightly-instructions"

    /// The pack's one personality, which the rules read: `souls/classic.md`'s
    /// PERSONALITY section, whatever soul is chosen for Boop's words.
    public var personality: PersonalityFile {
        PersonalityFile(rules: Personality.Rules(frontMatter: frontMatter[Steering.soul] ?? ""),
                        text: Soul.sections(self[Steering.soul]).personality)
    }

    /// The view's rules for a personality and how much it says: the
    /// personality's front matter, with the talk setting's pace laid over
    /// it (`Talk.pace`).
    public func rules(talk: Talk) -> Personality.Rules {
        let own = frontMatter[Steering.soul] ?? ""
        return Personality.Rules(frontMatter: own + "\n" + talk.pace)
    }

    /// The signs a dream may hold up (`sign-lines/dreams.md`, optional), each with the
    /// tags the day must have: none for a pack with no file, whose dreams
    /// are told with no sign.
    public var dreams: [TaggedLine] { files[Steering.dreamSigns].map(TaggedLine.parse) ?? [] }

    /// What a reply to what you said may hold up (`sign-lines/replies.md`,
    /// optional): none for a pack with no file, whose replies hold up
    /// nothing but the agents' facts.
    public var replies: [TaggedLine] { files[Steering.replySigns].map(TaggedLine.parse) ?? [] }

    /// The captions a sign may show (`sign-lines/everyday.md`, optional): none for a
    /// pack with no file, whose buddy holds up no signs.
    public var signs: [TaggedLine] { files["sign-lines/everyday"].map(TaggedLine.parse) ?? [] }

    /// What Boop does at the small moments (`manners.md`, optional): with no
    /// file, the plainest way of each.
    public var manners: Manners { Manners(files["manners"].map(TaggedLine.parse) ?? []) }

    /// The MOOD part of a page (`PageFields.Mood.text`) for a mood, with
    /// `{name}` to fill in, or the resting mood's for one Boop
    /// doesn't know: `pack`'s, whose steering this is.
    public func mood(_ name: String, in pack: CharacterPack = .active) -> String {
        files["moods/\(name)"] ?? self["moods/\(pack.defaultMood)"]
    }

    /// Budgets in tokens.
    public enum Budget {
        public static let personality = 2850
        /// A soul's VOICE and EXAMPLES, which only the writer's page reads.
        public static let voice = 2600
        public static let mood = 200
        /// `sign-lines/replies.md`, whose lines are offered as the sign for what you said.
        public static let replies = 650
        /// `sign-lines/dreams.md`, offered as signs a few at a time.
        public static let dreams = 150
    }

    /// About four bytes a token, which overestimates for English prose.
    public static func tokens(_ text: String) -> Int { (text.utf8.count + 3) / 4 }

    /// Parts over their budget, as `part: N > budget`; empty when all fit.
    public func overBudget(in pack: CharacterPack = .active) -> [String] {
        var parts = [("personality", Steering.tokens(personality.text), Budget.personality)]
        for soul in souls {
            let at = soul.isDefault ? "" : " \(soul.id)"
            if !soul.isDefault { parts.append(("personality\(at)", Steering.tokens(soul.personality), Budget.personality)) }
            parts.append(("voice\(at)", Steering.tokens(soul.voice + "\n" + soul.examples), Budget.voice))
        }
        for name in pack.lasting.map(\.id).sorted() {
            parts.append(("moods/\(name)", Steering.tokens(mood(name, in: pack)), Budget.mood))
        }
        if let text = files[Steering.dreamSigns] { parts.append((Steering.dreamSigns, Steering.tokens(text), Budget.dreams)) }
        return parts.filter { $0.1 > $0.2 }.map { "\($0.0): \($0.1) > \($0.2)" }
    }
}
