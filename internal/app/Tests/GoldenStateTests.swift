import Foundation
import MellowHarness
import XCTest
@testable import BoopDevKit
@testable import BoopKit

/// The lines a few eval scenarios write, pinned (internal/VERIFICATION.md §5, L0):
/// each of `pinned` runs with a scripted brain that answers from NOW alone, and
/// every state it's sent (HISTORY and NOW, the harness's, from the
/// transcript's lines, which are also the rows the writer reads) must match
/// Boop's pack's `tests/golden-states/<scenario>.txt` byte for byte. A few,
/// one for each kind of line, not all. A deliberate change to the lines
/// rewrites the files:
/// `BOOP_GOLDEN_RECORD=1 BOOP_TEST_FILTER=Golden .build/debug/BoopTests`,
/// and the diff shows what changed.
final class GoldenStateTests: XCTestCase {
    override func setUpWithError() throws { try requirePack("boop") }

    /// In the pack's own folder, where recording writes.
    static let folder = CharacterPack.active.directory.appendingPathComponent("character.json").resolvingSymlinksInPath()
        .deletingLastPathComponent().appendingPathComponent("tests/golden-states")

    /// The scenarios pinned, by their number: failing checks, pokes, a busy
    /// session, your frustrated prompt, your coming back, the dream, your
    /// words, the agents asked about, a workday. Each has passes:
    /// what the rules answer whole (a lock, the world) builds no state.
    static let pinned: Set<String> = ["04", "05", "21", "24", "63", "97", "126", "127", "152", "173"]

    /// Answers from NOW's line alone, the same every time: a failure or a
    /// poke turns the mood cross, a win happy; a failure gets an annoyed
    /// face, a win a happy one, a poke a
    /// curious one, words to Boop a proud one, anything else a focused one
    /// or, for a turn starting, none. So HISTORY fills with every kind of
    /// line Boop writes: moods changing, cross's level counted and fading,
    /// faces with and without an animation, takes said.
    nonisolated static let brain = ScriptedBrain(id: "golden") { state, questions in
        let now = state.components(separatedBy: "\nNOW (").last ?? ""
        // A turn done after failed checks is a win, however it got there.
        let failed = (now.contains("failed") && !now.contains(": done, ")) || now.contains("gave up")
        let won = now.contains("passed") || now.contains(": done, ")
        let poked = now.contains("poked")
        let said = now.contains("You said to Boop")
        func pick(_ q: Question, _ name: String) -> Answer {
            let choice = q.options.contains { $0.name == name } ? name : q.options[0].name
            return Answer(choice: choice, probabilities: [choice: 0.9])
        }
        var out: Answers = [:]
        for q in questions {
            switch q.key {
            case "mood":
                out[q.key] = pick(q, failed || poked ? "cross" : won ? "happy" : q.options[0].name)
            case MomentOutput.emotionKey:
                out[q.key] = pick(q, now.contains(" started turn ") ? "none" : failed ? "annoyed" : won ? "happy"
                                  : poked ? "curious" : said ? "proud" : "focused")
            // No pick at your words: the reply holds up the pack's own line.
            case Signs.questionKey where q.options[0].name == "facts": continue
            case Signs.questionKey:
                // It asks whenever it may, so asks show in the states.
                out[q.key] = pick(q, q.options.first { $0.what.hasPrefix("Ask:") }?.name ?? q.options[0].name)
            // The first purpose there is, past saying nothing, as long as it may.
            case Decision.purpose.key: out[q.key] = pick(q, q.options[1].name)
            case Decision.length.key: out[q.key] = pick(q, q.options.last?.name ?? "")
            default:
                out[q.key] = pick(q, q.options[0].name)
            }
        }
        return out
    }

    /// A scenario's states as the fixture keeps them: each pass's state
    /// under its number.
    static func text(_ states: [String]) -> String {
        states.enumerated().map { "=== pass \($0.offset + 1)\n" + $0.element + "\n" }.joined()
    }

    func testEveryScenarioBuildsTheStatesItDid() async throws {
        let record = ProcessInfo.processInfo.environment["BOOP_GOLDEN_RECORD"] == "1"
        let steering = RuntimeTests.steering
        let scenarios = try Scenario.load(directory: try EvalTests.scenarios())
            .filter { Self.pinned.contains(String($0.file.prefix { $0 != "-" })) }
        XCTAssertEqual(scenarios.count, Self.pinned.count)
        if record { try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true) }
        // Side by side: each run has a brain, a core, a view and a clock of its own.
        let runs = try await withThrowingTaskGroup(of: (String, [String]).self) { group in
            for scenario in scenarios {
                group.addTask {
                    let states = Lines()
                    let brain = ScriptedBrain(id: "golden") { state, questions in
                        states.add(state)
                        return try GoldenStateTests.brain.script(state, questions)
                    }
                    _ = try await Eval(brain: brain, steering: steering).run(scenario)
                    return (scenario.file, states.all)
                }
            }
            var runs: [String: [String]] = [:]
            for try await (file, built) in group { runs[file] = built }
            return runs
        }
        var passes = 0
        for scenario in scenarios {
            let built = runs[scenario.file] ?? []
            passes += built.count
            let file = Self.folder.appendingPathComponent(scenario.file.replacingOccurrences(of: ".json", with: ".txt"))
            let text = Self.text(built)
            if record {
                try text.write(to: file, atomically: true, encoding: .utf8)
                continue
            }
            let pinned = try String(contentsOf: file, encoding: .utf8)
            guard text != pinned else { continue }
            // BOOP_GOLDEN_OUT=DIR keeps what it built, to diff by hand.
            if let out = ProcessInfo.processInfo.environment["BOOP_GOLDEN_OUT"] {
                try? text.write(to: URL(fileURLWithPath: out).appendingPathComponent(file.lastPathComponent), atomically: true,
                                encoding: .utf8)
            }
            // The first line that differs, so a failure says where.
            let a = text.components(separatedBy: "\n"), b = pinned.components(separatedBy: "\n")
            let at = Array(zip(a, b)).firstIndex { $0 != $1 } ?? min(a.count, b.count)
            XCTFail("\(scenario.file): line \(at + 1) differs\n  now:    \(at < a.count ? a[at] : "(end)")\n  pinned: \(at < b.count ? b[at] : "(end)")")
        }
        XCTAssertGreaterThan(passes, 30, "the scenarios build states")
    }
}
