import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

/// In a soul that doesn't swear (`Runtime.swears`), Boop never swears. The evals keep it on, so their prompts stay as they were.
final class SwearTests: XCTestCase {
    static let log = Transcript.log().view(now: 0)
    func a(_ choice: String) -> Answer { Answer(choice: choice, probabilities: [choice: 0.9]) }

    /// Off, no skit swears, at any talk; on, the upset skit swears where
    /// its rule says (`Skits.play`). The brain is never asked.
    func testOffNoSkitSwears() {
        let piled: [String: JSONValue] = ["checks_failed": 2]
        XCTAssertEqual(Skits.play(slot: .failed, facts: piled, swears: false, in: CharacterPack.active.skits)?.swears, false)
        XCTAssertEqual(Skits.play(slot: .failed, facts: piled, swears: true, in: CharacterPack.active.skits)?.swears, true)
        XCTAssertFalse(MomentOutput(queue: { _, _ in }, blocked: { nil }).questions(now: nil, log: Self.log)
            .contains { $0.options.contains { $0.name == "swear" } })
    }

    /// Off, a failed turn whose checks piled up plays no swear take: the
    /// upset skit's plain words. On, a swear.
    func testOffNoSwearTakePlays() throws {
        try requireVoice()
        for swears in [false, true] {
            var queued: [Moment] = []
            // NOW is a failed turn, after two failed checks.
            let react = MomentOutput(queue: { r, _ in queued.append(r) }, blocked: { nil }, swears: { swears },
                                     line: { _ in Line("", facts: ["outcome": "failed", "length_ms": 0, "checks_failed": 2]) })
            let failed = Event(at: 0, source: .claude, type: .turn, phase: .end, specificType: "StopFailure")
            _ = react.run(["react.face": a("grumpy")], now: failed, log: Self.log)
            let kind = queued.last?.say?.takes.last?.kind
            if swears {
                XCTAssertEqual(kind, .swear)
            } else {
                XCTAssertNotNil(kind, "it still says how it feels")
                XCTAssertNotEqual(kind, .swear)
            }
        }
    }
}
