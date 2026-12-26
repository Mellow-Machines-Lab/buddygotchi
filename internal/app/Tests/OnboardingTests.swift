import AgentHooks
import Foundation
import XCTest
@testable import BoopKit

final class OnboardingTests: XCTestCase {
    /// The rule: an unnamed Boop starts from the top; a quit after naming
    /// resumes at the saved act; a named Boop with none saved is done,
    /// every Boop named before onboarding existed included. A saved act
    /// from before naming means nothing.
    func testWhereALaunchStarts() {
        XCTAssertEqual(Onboarding.resume(isSetUp: false, saved: nil), .hello)
        XCTAssertEqual(Onboarding.resume(isSetUp: false, saved: .helps), .hello, "no memory: from the top")
        XCTAssertEqual(Onboarding.resume(isSetUp: true, saved: .helps), .helps)
        XCTAssertEqual(Onboarding.resume(isSetUp: true, saved: .home), .home)
        XCTAssertNil(Onboarding.resume(isSetUp: true, saved: nil), "done, or named before onboarding")
        XCTAssertNil(Onboarding.resume(isSetUp: true, saved: .hello))
    }

    /// Six steps, and Back goes all the way: the name can be changed
    /// while setup is open.
    func testSixActsForwardAndBack() {
        XCTAssertEqual(Onboarding.Act.allCases.map(\.rawValue), ["hello", "manner", "home", "sidebar", "helps", "finale"])
        XCTAssertEqual(Onboarding.Act.hello.next, .manner)
        XCTAssertNil(Onboarding.Act.finale.next)
        XCTAssertNil(Onboarding.Act.hello.back)
        XCTAssertEqual(Onboarding.Act.manner.back, .hello)
        XCTAssertEqual(Onboarding.Act.finale.back, .helps)
        XCTAssertEqual(Onboarding.Act.allCases.filter(\.afterNaming), [.manner, .home, .sidebar, .helps, .finale])
    }

    func testTheSavedActRoundTripsAndOlderSettingsHaveNone() throws {
        var settings = AppSettings()
        settings.onboarding = .manner
        let data = try JSONEncoder().encode(settings)
        let back = try JSONDecoder().decode(AppSettings.self, from: data)
        XCTAssertEqual(back.onboarding, .manner)
        let older = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"personality":"boop","volume":6}"#.utf8))
        XCTAssertNil(older.onboarding)
        let unknown = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"onboarding":"somethingNew"}"#.utf8))
        XCTAssertNil(unknown.onboarding, "an act this version doesn't know is none")
    }

    /// Where onboarding stands is saved straight into settings.json, with
    /// the rest of the settings kept, so a launch comes back to the act,
    /// and a finish stays finished.
    func testTheActIsSavedStraightToSettings() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("onboarding-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var settings = AppSettings()
        settings.board = "b00p-54fe"
        try settings.save(to: dir)
        try Onboarding.save(.helps, stateDir: dir)
        XCTAssertEqual(AppSettings.load(from: dir).onboarding, .helps)
        XCTAssertEqual(AppSettings.load(from: dir).board, "b00p-54fe")
        XCTAssertEqual(Onboarding.resume(isSetUp: true, saved: AppSettings.load(from: dir).onboarding), .helps)
        try Onboarding.save(nil, stateDir: dir)
        XCTAssertNil(Onboarding.resume(isSetUp: true, saved: AppSettings.load(from: dir).onboarding), "finished")
    }
}

final class OnboardingProgressTests: XCTestCase {
    /// The rule for pairing: a tap pairs the board only where Boop lives,
    /// while looking, with a board found. It's asked for only then.
    func testATapPairsTheBoardOnlyWhileLookingWithOneFound() {
        var progress = Onboarding.Progress(act: .home)
        XCTAssertFalse(progress.asksForTap)
        XCTAssertFalse(progress.tapped(boardFound: true), "not looking yet")
        progress.gadget = .looking
        XCTAssertTrue(progress.asksForTap)
        XCTAssertFalse(progress.tapped(boardFound: false), "nothing found")
        XCTAssertEqual(progress.gadget, .looking)
        XCTAssertTrue(progress.tapped(boardFound: true))
        XCTAssertEqual(progress.gadget, .joined)
        XCTAssertFalse(progress.asksForTap)
        XCTAssertFalse(progress.tapped(boardFound: true), "paired once")
    }

    /// Going on ends a look for the gadget, so coming back starts afresh; a
    /// paired one stays.
    func testALookForTheGadgetEndsWithItsStep() {
        var progress = Onboarding.Progress(act: .home)
        progress.gadget = .looking
        progress.move(to: .helps)
        XCTAssertEqual(progress.gadget, .none)
        progress.move(to: .home)
        progress.gadget = .joined
        progress.move(to: .helps)
        progress.move(to: .home)
        XCTAssertEqual(progress.gadget, .joined)
    }

    /// Setup turns the look for a board off until you pick the gadget; every
    /// Boop from before it looks, and only "off" is written.
    func testOlderSettingsLookForTheBoard() throws {
        try XCTAssertTrue(JSONDecoder().decode(AppSettings.self, from: Data(#"{"volume":6}"#.utf8)).seeksBoard)
        var settings = AppSettings()
        try XCTAssertFalse(String(decoding: JSONEncoder().encode(settings), as: UTF8.self).contains("seeksBoard"))
        settings.seeksBoard = false
        try XCTAssertFalse(JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings)).seeksBoard)
    }
}
