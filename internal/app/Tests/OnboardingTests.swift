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
        XCTAssertEqual(Onboarding.resume(isSetUp: false, saved: .agents), .hello, "no memory: from the top")
        XCTAssertEqual(Onboarding.resume(isSetUp: true, saved: .agents), .agents)
        XCTAssertEqual(Onboarding.resume(isSetUp: true, saved: .body), .body)
        XCTAssertNil(Onboarding.resume(isSetUp: true, saved: nil), "done, or named before onboarding")
        XCTAssertNil(Onboarding.resume(isSetUp: true, saved: .hello))
    }

    /// Back never goes past the board: the name is saved by then, and
    /// Settings is where it changes.
    func testActsGoForwardAndBackButNotBehindTheName() {
        XCTAssertEqual(Onboarding.Act.allCases.map(\.rawValue),
                       ["hello", "whatIDo", "makeMeYours", "body", "howTo", "agents", "smallThings", "world", "mind", "finale"])
        XCTAssertEqual(Onboarding.Act.hello.next, .whatIDo)
        XCTAssertNil(Onboarding.Act.finale.next)
        XCTAssertNil(Onboarding.Act.hello.back)
        XCTAssertEqual(Onboarding.Act.makeMeYours.back, .whatIDo)
        XCTAssertNil(Onboarding.Act.body.back)
        XCTAssertEqual(Onboarding.Act.agents.back, .howTo)
        // The world's screen comes after the small things, and before the finale.
        XCTAssertEqual(Onboarding.Act.smallThings.next, .world)
        // Who it should be, and what it thinks with, comes after the world, when the runtime runs and knows the tools.
        XCTAssertEqual(Onboarding.Act.world.next, .mind)
        XCTAssertEqual(Onboarding.Act.mind.next, .finale)
        XCTAssertEqual(Onboarding.Act.finale.back, .mind)
        XCTAssertEqual(Onboarding.Act.allCases.filter(\.afterNaming), [.body, .howTo, .agents, .smallThings, .world, .mind, .finale])
    }

    func testTheSavedActRoundTripsAndOlderSettingsHaveNone() throws {
        var settings = AppSettings()
        settings.onboarding = .howTo
        let data = try JSONEncoder().encode(settings)
        let back = try JSONDecoder().decode(AppSettings.self, from: data)
        XCTAssertEqual(back.onboarding, .howTo)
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
        try Onboarding.save(.agents, stateDir: dir)
        XCTAssertEqual(AppSettings.load(from: dir).onboarding, .agents)
        XCTAssertEqual(AppSettings.load(from: dir).board, "b00p-54fe")
        XCTAssertEqual(Onboarding.resume(isSetUp: true, saved: AppSettings.load(from: dir).onboarding), .agents)
        try Onboarding.save(nil, stateDir: dir)
        XCTAssertNil(Onboarding.resume(isSetUp: true, saved: AppSettings.load(from: dir).onboarding), "finished")
    }
}

final class OnboardingProgressTests: XCTestCase {
    /// A launch partway through: past the board it's skipped, past the
    /// agents they're connected; before, neither.
    func testALaunchPartwayThroughStartsAsItShould() {
        XCTAssertEqual(Onboarding.Progress(act: .body).body, .intro)
        XCTAssertEqual(Onboarding.Progress(act: .howTo).body, .skipped)
        XCTAssertFalse(Onboarding.Progress(act: .agents).connected)
        XCTAssertTrue(Onboarding.Progress(act: .smallThings).connected)
    }

    /// The rule for pairing: a tap pairs the board only in act 4, while
    /// looking, with a board found; a tap before "Look for me", or with
    /// nothing found, does nothing. The button pairs it as the screen does.
    func testATapPairsTheBoardOnlyWhileLookingWithOneFound() {
        var progress = Onboarding.Progress(act: .body)
        XCTAssertEqual(progress.tapped(boardFound: true, button: false), .nothing, "not looking yet")
        progress.body = .looking
        XCTAssertEqual(progress.tapped(boardFound: false, button: false), .nothing, "nothing found")
        XCTAssertEqual(progress.body, .looking)
        XCTAssertEqual(progress.tapped(boardFound: true, button: false), .paired)
        XCTAssertEqual(progress.body, .joined)
        XCTAssertEqual(progress.tapped(boardFound: true, button: false), .nothing, "paired once")

        var pressed = Onboarding.Progress(act: .body)
        pressed.body = .looking
        XCTAssertEqual(pressed.tapped(boardFound: true, button: true), .paired)
    }

    /// The lessons: a tap on the screen does "Tap my screen", and only a
    /// press of the button does "Press my button", each once; the tap that
    /// paired the board counts as its own.
    func testEachLessonIsDoneByItsOwnTouch() {
        var paired = Onboarding.Progress(act: .body)
        paired.body = .looking
        _ = paired.tapped(boardFound: true, button: false)
        paired.move(to: .howTo)
        XCTAssertEqual(paired.lessons, [.tap])
        XCTAssertEqual(paired.tapped(boardFound: true, button: false), .nothing, "the screen again isn't the button")
        XCTAssertEqual(paired.lessons, [.tap])
        XCTAssertEqual(paired.tapped(boardFound: true, button: true), .lesson(.button))
        XCTAssertEqual(paired.lessons, [.tap, .button])
        XCTAssertEqual(paired.tapped(boardFound: true, button: true), .nothing)

        var later = Onboarding.Progress(act: .howTo)
        XCTAssertEqual(later.tapped(boardFound: true, button: true), .lesson(.button), "in either order")
        XCTAssertEqual(later.tapped(boardFound: true, button: false), .lesson(.tap))
        XCTAssertEqual(later.lessons, [.tap, .button])
    }

    /// The rule: once tap and button are done in act 5, talk or no talk (it
    /// takes the microphone), the practice request is due, and a tap or a press answers it, the amber lesson,
    /// once. The core shows it as a needs-you screen with no agent behind
    /// it, under a real request, until it's taken down.
    func testTheAmberLessonAnswersThePracticeRequest() {
        var progress = Onboarding.Progress(act: .howTo)
        _ = progress.tapped(boardFound: true, button: false)
        XCTAssertFalse(progress.practiceDue, "not before the button")
        _ = progress.tapped(boardFound: true, button: true)
        XCTAssertTrue(progress.practiceDue)
        XCTAssertEqual(progress.tapped(boardFound: true, button: true), .nothing, "it isn't on the board yet")
        progress.practiceUp = true
        XCTAssertEqual(progress.tapped(boardFound: true, button: false), .lesson(.amber))
        XCTAssertEqual(progress.lessons, [.tap, .button, .amber])
        XCTAssertTrue(progress.talked(heardWords: true), "talking comes last")
        XCTAssertFalse(progress.practiceDue)
        XCTAssertEqual(progress.tapped(boardFound: true, button: true), .nothing, "once")

        let rig = CoreRig()
        XCTAssertEqual(states(Fx(rig.pipeline.effects(rig.core.setPractice(true, at: rig.now), at: rig.now))).last?.attn,
                       StateSnapshot.Attention(agent: "practice", project: "Tap me to answer", more: 0, id: Core.practiceRequest))
        rig.send(.turnStart)
        rig.send(.needsYou, tool: "Bash")
        XCTAssertEqual(rig.state.attn?.project, "landing", "a real request shows in its place")
        _ = rig.core.setPractice(false, at: rig.now)
        rig.send(.activity, tool: "Bash", failed: false)
        XCTAssertNil(rig.state.attn)
    }

    /// The rule: "Hold my button and talk" is done by push-to-talk that
    /// heard words, in act 5 only and once; hearing nothing leaves it to
    /// try again, and a tap or press never does it.
    func testTheTalkLessonIsDoneByWordsHeard() {
        var progress = Onboarding.Progress(act: .howTo)
        _ = progress.tapped(boardFound: true, button: true)
        XCTAssertFalse(progress.lessons.contains(.talk), "a press isn't talking")
        XCTAssertFalse(progress.talked(heardWords: false), "nothing heard")
        XCTAssertFalse(progress.lessons.contains(.talk))
        XCTAssertTrue(progress.talked(heardWords: true))
        XCTAssertEqual(progress.lessons, [.button, .talk])
        XCTAssertFalse(progress.talked(heardWords: true), "once")

        var elsewhere = Onboarding.Progress(act: .smallThings)
        XCTAssertFalse(elsewhere.talked(heardWords: true), "only in act 5")
        XCTAssertEqual(elsewhere.lessons, [])
    }

    /// The rule: Back into the board's act after it was skipped, by
    /// "I don't have my Boop yet" or by a launch past it, starts it again
    /// from "Plug me in", never a skipped act with nothing to show.
    func testBackIntoTheBoardAfterSkippingItStartsItAgain() {
        var skipped = Onboarding.Progress(act: .body)
        skipped.body = .skipped
        skipped.move(to: .howTo)
        skipped.move(to: .body)
        XCTAssertEqual(skipped.body, .intro)

        var relaunched = Onboarding.Progress(act: .agents)
        relaunched.move(to: .howTo)
        XCTAssertEqual(relaunched.body, .skipped, "past the board it stays skipped")
        relaunched.move(to: .body)
        XCTAssertEqual(relaunched.body, .intro)

        var joined = Onboarding.Progress(act: .body)
        joined.body = .joined
        joined.move(to: .howTo)
        joined.move(to: .body)
        XCTAssertEqual(joined.body, .joined, "a paired board stays paired")
    }

    /// The live hello: only in act 6, once connected, and only the first.
    func testOnlyTheFirstHookAfterConnectingIsTheHello() {
        var progress = Onboarding.Progress(act: .agents)
        XCTAssertFalse(progress.heard("claude"), "not connected yet")
        progress.connected = true
        XCTAssertTrue(progress.heard("codex"))
        XCTAssertFalse(progress.heard("claude"))
        XCTAssertEqual(progress.heard, "codex")
        var elsewhere = Onboarding.Progress(act: .finale)
        XCTAssertFalse(elsewhere.heard("claude"))
    }

    /// Act 6's tour starts with the hello, and goes in order: the words,
    /// a tap on the cheer, the drawer opened, a row picked. A step out of
    /// turn doesn't count, nor does a tap that isn't on the cheer.
    func testTheTourGoesInOrderAfterTheHello() {
        var progress = Onboarding.Progress(act: .agents)
        progress.connected = true
        XCTAssertNil(progress.tourDue, "nothing before the hello")
        XCTAssertFalse(progress.did(.words))
        XCTAssertTrue(progress.heard("claude"))
        XCTAssertEqual(progress.tourDue, .words)
        XCTAssertFalse(progress.drawer(picked: false), "the drawer waits its turn")
        XCTAssertEqual(progress.tapped(boardFound: true, button: false, onFinish: true), .nothing, "so does the cheer")
        XCTAssertTrue(progress.did(.words))
        XCTAssertFalse(progress.did(.words), "once")
        XCTAssertEqual(progress.tapped(boardFound: true, button: false), .nothing, "a poke isn't the cheer")
        XCTAssertEqual(progress.tapped(boardFound: true, button: true, onFinish: true), .toured(.cheer))
        XCTAssertFalse(progress.drawer(picked: true), "a row needs the drawer first")
        XCTAssertTrue(progress.drawer(picked: false))
        XCTAssertTrue(progress.drawer(picked: true))
        XCTAssertNil(progress.tourDue, "all done")
        XCTAssertEqual(progress.tour, Set(Onboarding.Progress.Tour.allCases))
        var elsewhere = Onboarding.Progress(act: .finale)
        XCTAssertEqual(elsewhere.tapped(boardFound: true, button: false, onFinish: true), .nothing, "only in act 6")
    }

    /// The tour is required on a board that tours, once an agent has said
    /// hi: act 6 lets you go on before the hello ("I'll try it later"),
    /// without such a board, and once the tour is done.
    func testActSixWaitsForTheTourOnlyOnABoardThatTours() {
        var progress = Onboarding.Progress(act: .agents)
        progress.connected = true
        XCTAssertTrue(progress.mayLeaveAgents(tours: true), "before the hello")
        _ = progress.heard("codex")
        XCTAssertFalse(progress.mayLeaveAgents(tours: true))
        XCTAssertTrue(progress.mayLeaveAgents(tours: false), "a board without the drawer, or none")
        for step in Onboarding.Progress.Tour.allCases { _ = progress.did(step) }
        XCTAssertTrue(progress.mayLeaveAgents(tours: true))
    }
}
