import AgentHooks
import Foundation
import MellowHarness
import XCTest
@testable import BoopDevKit
@testable import BoopKit

/// The recorded lines Boop says while the front agent works: which, when,
/// and that every body gets them the same way.
final class WorkLinesTests: XCTestCase {
    static let folder = CharacterPackTests.repo.appendingPathComponent(".character-build/pack/work")

    private func bank(_ seed: UInt64 = 7) throws -> WorkLines { try WorkLines(folder: Self.folder, seed: seed) }

    /// The brightly said ones among 100 first lines, each from a seed of its own.
    private func bright(_ mood: String, _ feelings: [Feelings.Feeling: Double] = [:], _ temperament: Temperament? = nil) throws -> Int {
        let takes = try bank().takes, moods = try bank().brightMoods
        return (0..<100).count { seed in
            var lines = WorkLines(takes: takes, brightMoods: moods, seed: UInt64(seed))
            _ = lines.next("coding", of: 1, mood: mood, temperament: temperament, at: 0) { nil }
            return lines.next("coding", of: 1, mood: mood, temperament: temperament, at: 60_000) { .init(feelings) }?.bright == true
        }
    }

    /// Every kind of work Core names has at least three texts, each said
    /// both ways, and each a sound a board can play.
    func testTheBankCoversEveryKind() throws {
        let takes = try bank().takes
        XCTAssertEqual(takes.keys.sorted(), ["analyzing", "building", "coding", "deploying", "designing", "planning", "reading",
                                             "researching", "testing", "working", "writing"])
        for (kind, pool) in takes {
            let calm = pool.filter { !$0.bright }.map(\.text), happy = pool.filter(\.bright).map(\.text)
            XCTAssertEqual(calm, happy, kind)
            XCTAssertGreaterThanOrEqual(Set(happy).count, 3, kind)
            let samples = try XCTUnwrap(pool.first).samples
            XCTAssertLessThan(abs(Double(samples.count) / Double(BoardSound.rate) - Double(pool[0].audio.count) / Double(WorkLines.rate)), 0.05)
            XCTAssertGreaterThan(samples.map { abs(Int($0)) }.max() ?? 0, 3000, "it isn't silence")
        }
    }

    func testABrokenBankIsNone() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("boop-work-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try XCTAssertThrowsError(WorkLines(folder: dir, seed: 1))
        let index = try Data(contentsOf: Self.folder.appendingPathComponent("work.json"))
        let audio = try Data(contentsOf: Self.folder.appendingPathComponent("work.bin"))
        try index.write(to: dir.appendingPathComponent("work.json"))
        try audio.dropLast().write(to: dir.appendingPathComponent("work.bin"))
        try XCTAssertThrowsError(WorkLines(folder: dir, seed: 1), "a short file")
    }

    func testFeelingsLeanTheToneAndALowMoodIsOnlyCalm() throws {
        let focused = try bright("focused"), happy = try bright("happy")
        XCTAssertGreaterThan(focused, 0)
        XCTAssertLessThan(happy, 100)
        XCTAssertLessThan(focused, happy)
        try XCTAssertGreaterThan(bright("focused", [.happy: 1, .playful: 1], .cheeky), focused)
        try XCTAssertLessThan(bright("happy", [.tired: 1, .tense: 1], .grumpy), happy)
        for mood in ["sad", "wounded", "annoyed", "grumpy", "angry"] { try XCTAssertEqual(bright(mood, [.happy: 1]), 0) }
        try XCTAssertEqual(bright("happy", [.sad: 0.5]), 0)
    }

    /// Ten minutes of work: the first line 12 to 21 s in, then 42 to 75 s
    /// apart, no text again within two; a rest or another agent starts afresh.
    func testTheirPace() throws {
        var lines = try bank(), at: [Int64] = [], texts: [String] = []
        func say(_ now: Int64, _ id: Int = 1) -> String? {
            lines.next("writing", of: id, mood: "focused", temperament: nil, at: now) { nil }?.text
        }
        for now in stride(from: Int64(0), to: 600_000, by: 1000) {
            guard let text = say(now) else { continue }
            XCTAssertFalse(texts.suffix(2).contains(text))
            at.append(now)
            texts.append(text)
        }
        XCTAssertTrue((12_000...22_000).contains(at[0]))
        for (a, b) in zip(at, at.dropFirst()) { XCTAssertTrue((42_000...76_000).contains(b - a), "\(b - a)") }
        lines.rest()
        XCTAssertNil(say(700_000))
        XCTAssertNil(say(711_000))
        XCTAssertNotNil(say(722_000))
        XCTAssertNil(say(800_000, 2), "another agent's own wait")
        XCTAssertNil(lines.next("chat", of: 2, mood: nil, temperament: nil, at: 900_000) { nil })
    }

    /// A real board, the simulator and the Mac's own Boop get the same
    /// lines, as speech on the link, and
    /// none while a request waits or the volume is 0.
    func testEveryBodySaysThem() throws {
        for body in ["ble", "simulator", DeviceChooser.macName] {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("boop-\(UUID().uuidString.prefix(8))")
            defer { try? FileManager.default.removeItem(at: dir) }
            try Runtime.setUp(stateDir: dir, name: "Boop")
            let transport = FakeTransport(), clock = VirtualClock(harnessT0)
            transport.name = body
            var options = Runtime.Options(stateDir: dir, socketPath: dir.appendingPathComponent("s").path, link: transport, steering: RuntimeTests.steering)
            options.clock = { clock.now }
            options.wallClock = { clock.now }
            options.workLines = Self.folder
            let runtime = try Runtime(options)
            try runtime.start()
            defer { runtime.stop() }
            func streams() -> Int { transport.lines.count { $0.contains(#""t":"stream""#) && $0.contains(#""ch":"voice""#) } }
            func hook(_ name: String, tool: String? = nil) {
                runtime.hook(HookLine(agent: "claude", hook: name, session: "s1", cwd: "/tmp/proj", tool: tool, ts: clock.now), received: clock.now)
            }
            func pass(_ seconds: Int) {
                for _ in 0..<seconds {
                    clock.now += 1000
                    for id in transport.dos.compactMap({ $0.firstMatch(of: /"id":(\d+)/).map { String($0.1) } }) {
                        runtime.device(#"{"t":"ev","kind":"ended","data":{"id":\#(id),"how":"done"}}"#)
                    }
                    runtime.tick()
                    runtime.rig.link.pump(now: clock.now)
                }
            }
            runtime.home.sync {
                runtime.connection(true)
                runtime.device(String(FakeTransport.hello.dropLast()) + #","streams":["voice"]}"#)
                hook("UserPromptSubmit")
                hook("PreToolUse", tool: "Edit")
                pass(10)
                XCTAssertEqual(streams(), 0, body)
                pass(14)
                XCTAssertEqual(streams(), 1, "\(body): the first line")
                pass(150)
                let said = streams()
                XCTAssertGreaterThanOrEqual(said, 2, body)
                hook("PermissionRequest", tool: "Bash")
                pass(120)
                XCTAssertEqual(streams(), said, "\(body): not while you're needed")
            }
        }
    }
}
