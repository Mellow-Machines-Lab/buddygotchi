import Foundation
import XCTest
@testable import BoopKit

/// How the counted readings do on two corpora: agents' last messages
/// (`Fixtures/last-messages.txt`) and your prompts (`Fixtures/prompts.txt`).
/// A wrong faint is worse than a reading missed, so there is none.
final class LastMessagesTests: XCTestCase {
    static func fixture(_ file: String) throws -> [String] {
        try String(contentsOf: CharacterPackTests.repo.appendingPathComponent("internal/app/Tests/Fixtures/\(file)"), encoding: .utf8)
            .components(separatedBy: "\n")
    }

    func testAnAgentsLastMessageIsReadByItsOutcome() throws {
        var cases: [(half: String, may: [String], asks: Bool, text: String)] = []
        for line in try Self.fixture("last-messages.txt") {
            if line.hasPrefix("=== ") {
                let p = line.split(separator: " ").map(String.init)
                cases.append((p[1], p[2].components(separatedBy: "/"), p.contains("asks"), ""))
            } else if !cases.isEmpty { cases[cases.count - 1].text += line + "\n" }
        }
        XCTAssertGreaterThan(cases.count, 150)
        var fainted: [String] = [], low: [String] = [], report: [String] = []
        for half in Set(cases.map(\.half)).sorted() {
            let all = cases.filter { $0.half == half }
            var missed: [String] = [], faints: [String] = [], cheers: [String] = []
            for c in all {
                let read = MessageReading(text: c.text), kind = read.kind == .other ? "done" : read.kind?.rawValue ?? "done"
                guard !c.may.contains(kind) || read.asksYou != c.asks else { continue }
                missed.append("\(kind)\(read.asksYou ? " asks" : ""), not \(c.may): \(c.text)")
                if kind == "stuck" { faints.append(c.text) }
                if kind == "done", !c.may.contains("done") { cheers.append(c.text) }
            }
            report.append("last messages, \(half): \(all.count - missed.count) of \(all.count) read right, "
                + "\(faints.count) wrong faints, \(cheers.count) failures cheered\n" + missed.joined(separator: "\n"))
            fainted += faints
            if missed.count * 8 > all.count { low.append(half) }
        }
        XCTAssertEqual(fainted, [], "a faint at work that came out")
        XCTAssertEqual(low, [], "7 in 8 or more\n" + report.joined(separator: "\n"))
        print(report.joined(separator: "\n"))
    }

    func testAFedUpPromptIsHeardAndAPlainOneIsNot() throws {
        var halves: [String: (right: Int, all: Int)] = [:]
        var missed: [String] = []
        for line in try Self.fixture("prompts.txt") where !line.hasPrefix("#") && !line.isEmpty {
            let p = line.components(separatedBy: "\t"), tone = PromptReading(text: p[2]).tone
            let sounds = tone == .frustrated || tone == .shouting ? "fed_up" : tone?.rawValue ?? "-"
            halves[p[0], default: (0, 0)].all += 1
            if sounds == p[1] { halves[p[0]]?.right += 1 } else { missed.append("\(sounds), not \(p[1]): \(p[2])") }
        }
        print("prompts: \(halves)")
        XCTAssertEqual(missed, [])
        XCTAssertGreaterThan(halves.values.map(\.all).reduce(0, +), 80)
    }
}
