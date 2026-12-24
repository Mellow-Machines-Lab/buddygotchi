import BoopKit
import Foundation
import MellowHarness

/// Checks a character pack the way the engine reads it
/// (characters/CHARACTER.md), so a pack that passes plugs in: `boopdev
/// check`, and a test for every pack in the repo. `problems` stop the pack
/// from working; `notes` are allowed, but worth knowing.
public struct PackCheck {
    public var problems: [String] = []
    public var notes: [String] = []

    public init(_ directory: URL) {
        let pack: CharacterPack
        do { pack = try CharacterPack(directory: directory) } catch {
            problems.append("\(error)")
            return
        }
        // A file of the pack's: each pack stands alone (CHARACTER.md §6).
        func file(_ path: String) -> URL { directory.appendingPathComponent(path) }
        func has(_ path: String) -> Bool { FileManager.default.fileExists(atPath: file(path).path) }

        // Steering: the personality and each mood's file, within the budgets, and
        // the asks.
        do {
            let steering = try Steering(directory: directory.appendingPathComponent("steering"))
            for mood in pack.lasting.map(\.id) where steering.files["moods/\(mood)"] == nil {
                notes.append("steering/moods/\(mood).md is missing: \(mood) reads as \(pack.defaultMood)'s")
            }
            // The page's templates: every field they name is one the page has.
            do { _ = try Page.Templates(steering) } catch { problems.append("steering/\(error)") }
            // A soul is measured by its parts (`Soul`): its PERSONALITY, and
            // its VOICE and EXAMPLES, which only the writer's page reads.
            let souls = steering.souls
            for (path, text) in steering.files.sorted(by: { $0.key < $1.key }) where path != Steering.soul && !path.hasPrefix(Soul.folder + "/") && !path.hasSuffix("/page-template") {
                let budget = path == Steering.replySigns ? Steering.Budget.replies : path == Steering.dreamSigns ? Steering.Budget.dreams
                    : Steering.Budget.mood
                if Steering.tokens(text) > budget { notes.append("steering/\(path).md is over its budget: \(Steering.tokens(text)) > \(budget) tokens") }
            }
            for soul in souls {
                let path = soul.isDefault ? "steering/\(Steering.soul).md" : "steering/\(Soul.folder)/\(soul.id).md"
                for (part, text, budget) in [("PERSONALITY", soul.personality, Steering.Budget.personality),
                                             ("VOICE and EXAMPLES", soul.voice + "\n" + soul.examples, Steering.Budget.voice)]
                where Steering.tokens(text) > budget {
                    notes.append("\(path)'s \(part) is over its budget: \(Steering.tokens(text)) > \(budget) tokens")
                }
                // Another soul stands in for the pack's own in the brief and
                // the writer's page, so it has all that they read of it.
                guard !soul.isDefault else { continue }
                if soul.about.isEmpty { problems.append("\(path) has no about: in its front matter, the line onboarding and Settings show") }
                if !soul.personality.hasPrefix("PERSONALITY\n") || !soul.personality.contains("At heart ") {
                    problems.append("\(path) has no PERSONALITY section with an \"At heart\" sentence")
                }
                if soul.voice.isEmpty || soul.examples.isEmpty { problems.append("\(path) has no VOICE or no EXAMPLES section") }
            }
            if Set(souls.map { $0.name.lowercased() }).count < souls.count { problems.append("two souls have the same name") }
        } catch {
            problems.append("\(error)")
        }

        // How a written line sounds, for a pack that has live speech.
        if has("steering/" + VoiceCard.path) {
            do { _ = try VoiceCard.load(steering: file("steering")) } catch { problems.append("steering/\(error)") }
        }

        // Faces: what the firmware compiles in.
        if !has("firmware/src/render/make_face.cpp") { problems.append("firmware/src/render/make_face.cpp is missing") }

        // Voice: both files or neither, the table readable, and of the same version as the card's pack.
        switch (has("mac/takes.tsv"), has("voice/voice.bin")) {
        case (true, false): problems.append("mac/takes.tsv has no voice/voice.bin: keep both, or neither for no voice")
        case (false, true): problems.append("voice/voice.bin has no mac/takes.tsv: keep both, or neither for no voice")
        case (true, true):
            let table = (try? String(contentsOf: file("mac/takes.tsv"), encoding: .utf8)) ?? ""
            let rows = table.split(separator: "\n").filter { !$0.hasPrefix("#") }
            for (i, row) in rows.dropFirst().enumerated() where Recording(parsing: row) == nil {
                problems.append("mac/takes.tsv: take \(i + 1) isn't id, text, part, meaning, kind, mood, finish and ms")
            }
            let card = (try? Data(contentsOf: file("voice/voice.bin"))) ?? Data()
            if rows.first.map(String.init) != Self.voiceFileVersion(card) {
                problems.append("mac/takes.tsv is version \(rows.first ?? "none"), and voice/voice.bin \(Self.voiceFileVersion(card))")
            }
            // Every line has a label that says when it's true.
            problems += LabelledRecording.problems(in: pack).map { "steering/\($0)" }
        case (false, false): break
        }

        // Demos: every line one the pack can play.
        for demo in pack.demos {
            do {
                problems += try DemoScript(contentsOf: demo).problems(for: pack).map { "demo/\(demo.lastPathComponent): \($0)" }
            } catch {
                problems.append("demo/\(error)")
            }
        }

    }

    /// The version in a voice file's header (`voice/voice.bin`): its 16
    /// bytes after the magic, NUL-padded.
    public static func voiceFileVersion(_ pack: Data) -> String {
        pack.count < 24 ? "" : String(decoding: pack[8..<24].prefix { $0 != 0 }, as: UTF8.self)
    }
}
