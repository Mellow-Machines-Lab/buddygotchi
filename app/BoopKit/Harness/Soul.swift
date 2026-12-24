import Foundation
import MellowHarness

/// A soul: who Boop is in words, the one choice of how it talks, in
/// onboarding and in Settings. The pack's own is `souls/classic.md`, the default;
/// each other one is a file of its own in `steering/souls/`, so a new soul
/// is one more file. Each has the same three sections: PERSONALITY, whose
/// opening and "At heart" sentence open the agents' brief and the writer's
/// page; VOICE, how it sounds; and EXAMPLES, worked wakes in that voice.
/// The last two fill the writer's page (`writer/instructions.md`'s `{soul}` and
/// `{examples}`). Its front matter names it (`name`) and says what it is
/// in a line (`about`).
///
/// A soul changes Boop's words (swearing is one of them: `swears`; what
/// it calls you, another: `calls`) and,
/// with a temperament, how the rules lean. Nothing else: the rules, the faces,
/// the moods, the pace and the memory read the pack's `souls/classic.md` whatever
/// is chosen.
public struct Soul: Equatable, Sendable, Identifiable {
    /// `default` for `souls/classic.md`, else the file's name in `souls/`.
    public var id: String
    public var name: String
    public var about: String
    /// The PERSONALITY section, from its heading on.
    public var personality: String
    /// The VOICE section's text, without its heading: "" for none.
    public var voice: String
    /// The EXAMPLES section's text, without its heading: "" for none.
    public var examples: String
    /// How the rules lean in this soul (`Temperament`), its front matter's
    /// `temperament`: nil for the pack's own, which most souls keep.
    public var temperament: Temperament?

    /// Whether Boop swears in this soul, its front matter's `swears: true`:
    /// in the recorded takes and signs too. Most don't, and their VOICE
    /// says so to the writer.
    public var swears: Bool

    /// What Boop calls you now and then in this soul, its front matter's
    /// `calls`: in the recorded takes too. Nil for nothing.
    public var calls: AddressTitle?

    /// A line it might say, its front matter's `sample`: shown as the soul
    /// is picked.
    public var sample: String

    /// The mood it's drawn in there, its front matter's `face`.
    public var face: String

    public var isDefault: Bool { id == Self.defaultID }

    /// The id of the pack's own soul, `souls/classic.md`. Settings keep none for it.
    public static let defaultID = "default"
    /// The folder the other souls are in, in the pack's steering.
    public static let folder = "souls"

    /// What onboarding and Settings show of a soul.
    public struct Choice: Equatable, Sendable, Hashable, Identifiable {
        public var id: String
        public var name: String
        public var about: String
        public var sample: String
        public var face: String

        public init(id: String, name: String, about: String, sample: String = "", face: String = "happy") {
            self.id = id
            self.name = name
            self.about = about
            self.sample = sample
            self.face = face
        }
    }

    public var choice: Choice { Choice(id: id, name: name, about: about, sample: sample, face: face) }

    /// Reads a soul from its file's text, comments left out (`Steering`),
    /// and its front matter.
    public init(id: String, text: String, frontMatter: String) {
        self.id = id
        let keys = Self.keys(frontMatter)
        name = keys["name"] ?? (id == Self.defaultID ? CharacterPack.active.name : id.capitalized)
        about = keys["about"] ?? ""
        swears = keys["swears"] == "true"
        calls = keys["calls"].flatMap(AddressTitle.init(rawValue:))
        sample = keys["sample"] ?? ""
        face = keys["face"] ?? "happy"
        temperament = keys["temperament"].flatMap(Temperament.init(rawValue:))
        (personality, voice, examples) = Self.sections(text)
    }

    /// A soul file's text in its three parts. A file with no VOICE is all
    /// PERSONALITY.
    public static func sections(_ text: String) -> (personality: String, voice: String, examples: String) {
        let whole = "\n" + text + "\n"
        guard let voice = whole.range(of: "\nVOICE\n") else { return (text.trimmingCharacters(in: .whitespacesAndNewlines), "", "") }
        let personality = String(whole[..<voice.lowerBound])
        let rest = whole[voice.upperBound...]
        let examples = rest.range(of: "\nEXAMPLES\n")
        let said = examples.map { rest[..<$0.lowerBound] } ?? rest
        let shown = examples.map { rest[$0.upperBound...] } ?? ""
        func trim<S: StringProtocol>(_ s: S) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
        return (trim(personality), trim(said), trim(shown))
    }

    /// `key: value` lines of a front matter block.
    static func keys(_ frontMatter: String) -> [String: String] {
        var out: [String: String] = [:]
        for line in frontMatter.split(separator: "\n") {
            let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count == 2, !parts[1].isEmpty { out[parts[0]] = parts[1] }
        }
        return out
    }
}

extension Steering {
    /// The pack's souls: its own (`souls/classic.md`) first, then those in
    /// `souls/`, by file name.
    public var souls: [Soul] {
        let own = Soul(id: Soul.defaultID, text: self[Steering.soul], frontMatter: frontMatter[Steering.soul] ?? "")
        let prefix = Soul.folder + "/"
        let others = files.keys.filter { $0.hasPrefix(prefix) && !$0.dropFirst(prefix.count).contains("/") }.sorted().compactMap { path -> Soul? in
            let id = String(path.dropFirst(prefix.count))
            guard path != Steering.soul, id != Soul.defaultID else { return nil }
            return Soul(id: id, text: self[path], frontMatter: frontMatter[path] ?? "")
        }
        return [own] + others
    }

    /// The soul `id` names, or the pack's own for none, or for one this
    /// pack doesn't have (a file taken out since it was chosen).
    public func soul(_ id: String?) -> Soul {
        let all = souls
        return all.first { $0.id == id } ?? all[0]
    }
}
