import XCTest
@testable import BoopKit

/// Boop's body on the screen (`BodyShape`, `Carry`): the size and parts of
/// the case the simulator's window draws, and what a hand moving it is to
/// the board's motion sensor. What each move means is the board's to say
/// (simulator/tests/web.test.mjs plays them to the firmware).
final class OnScreenBodyTests: XCTestCase {
    /// Pins the size: the panel as wide on the screen as the board's is on
    /// a desk, 40.5 mm, in the panel's own shape, at a whole point; one and
    /// a half and two times that when asked; and a screen that says nothing
    /// sensible of its size taken for one of 110 points an inch.
    func testTheBodyIsTheBoardsSizeOnTheScreen() {
        XCTAssertEqual(BodyShape.panelMM, 40.5)
        XCTAssertEqual([BodyShape.panel.width, BodyShape.panel.height, BodyShape.panel.corner], [502, 410, 110])
        XCTAssertEqual(BodyShape.sizes.map(\.times), [1, 1.5, 2])
        let shape = BodyShape(pointsPerMM: 4)
        XCTAssertEqual(shape.screen.width, 162)
        XCTAssertEqual(shape.screen.height, 132, "502 by 410, as the panel is")
        XCTAssertEqual(BodyShape(pointsPerMM: 4, times: 1.5).screen.width, 243)
        XCTAssertEqual(BodyShape(pointsPerMM: 4, times: 2).screen.width, 324)
        XCTAssertEqual(BodyShape(pointsPerMM: 5.2).screen.width, 211, "a MacBook's screen, to a whole point")
        for nonsense in [0, 1, 2.4, 8.1, 40, .infinity, .nan] {
            XCTAssertEqual(BodyShape(pointsPerMM: nonsense).screen.width, 175, "\(nonsense)")
        }
        // The screen in the glass in the case, and the button out of its right side.
        for times in BodyShape.sizes.map(\.times) {
            let s = BodyShape(pointsPerMM: 4, times: times)
            XCTAssertTrue(s.glass.x > 0 && s.screen.x > s.glass.x, "a rim, then the glass's border")
            XCTAssertEqual(s.glass.x + s.glass.width, s.body.width - s.glass.x, "the same all round")
            XCTAssertEqual(s.screen.x + s.screen.width, s.body.width - s.screen.x)
            XCTAssertEqual(s.screen.y + s.screen.height, s.body.height - s.screen.y)
            XCTAssertTrue(abs(s.screenCorner - 110 * s.screen.width / 502) < 0.001, "its corners as round as the panel's")
            XCTAssertEqual([s.width, s.height], [s.button.x + s.button.width, s.body.height], "the window: the case and its button")
            XCTAssertTrue(s.button.x < s.body.width && s.width > s.body.width, "half in the case")
            XCTAssertTrue(s.screen.x - s.body.x >= 10, "an edge wide enough to take it by")
        }
    }

    /// Pins what a pointer is on: the panel is a finger on the screen, but
    /// for its round corners; the button, a little past its edges too; the
    /// rest of the case is what a hand takes it by; and past the case's
    /// round corners is nothing, so a click there goes to what's behind.
    func testEachPartOfTheBodyIsItsOwn() {
        let s = BodyShape(pointsPerMM: 4, times: 2)
        func part(_ x: Double, _ y: Double) -> BodyShape.Part { s.part(atX: x, y: y) }
        XCTAssertEqual(part(s.screen.x + s.screen.width / 2, s.screen.y + s.screen.height / 2), .screen)
        XCTAssertEqual(part(s.screen.x + 1, s.screen.y + s.screen.height / 2), .screen, "to its very edge")
        let inCorner = s.screenCorner * 0.2
        XCTAssertEqual(part(s.screen.x + inCorner, s.screen.y + inCorner), .edge, "the panel's corner is round")
        XCTAssertEqual(part(s.screen.x + 2, s.screen.y + 2), .outside, "and so is the case's, round it")
        XCTAssertEqual(part(s.screen.x - 1, s.body.height / 2), .edge, "the glass's border")
        XCTAssertEqual(part(1, s.body.height / 2), .edge, "the rim")
        XCTAssertEqual(part(1, 1), .outside, "the case's corner is round")
        XCTAssertEqual(part(s.body.width - 1, s.body.height - 1), .outside)
        XCTAssertEqual(part(s.button.x + s.button.width / 2, s.button.y + s.button.height / 2), .button)
        XCTAssertEqual(part(s.width - 1, s.button.y - 2), .button, "a little past it")
        XCTAssertEqual(part(s.width - 1, s.button.y - 5), .outside, "beside the button")
        XCTAssertEqual(part(-1, s.body.height / 2), .outside)
    }

    /// Pins where the body is kept: wholly on the screen its middle is on,
    /// moved the least; on the nearest screen when it's on none (a display
    /// unplugged since it was left there); and where it is with no screen
    /// to go by.
    func testPutDownItsWhollyOnAScreen() {
        typealias Rect = BodyShape.Rect
        let left = Rect(x: 0, y: 0, width: 1000, height: 800), right = Rect(x: 1000, y: 100, width: 800, height: 600)
        let body = Rect(x: 400, y: 300, width: 160, height: 130)
        XCTAssertEqual(BodyShape.kept(body, on: [left, right]), body, "on a screen, it stays")
        var over = body
        over.x = 930
        over.y = -40
        XCTAssertEqual(BodyShape.kept(over, on: [left, right]), Rect(x: 840, y: 0, width: 160, height: 130), "its middle on the left screen: back onto it")
        over.x = 950
        over.y = 300
        XCTAssertEqual(BodyShape.kept(over, on: [left, right]), Rect(x: 1000, y: 300, width: 160, height: 130), "its middle on the right one")
        XCTAssertEqual(BodyShape.kept(Rect(x: 3000, y: 2000, width: 160, height: 130), on: [left, right]),
                       Rect(x: 1640, y: 570, width: 160, height: 130), "on none: the nearest one's corner")
        XCTAssertEqual(BodyShape.kept(Rect(x: 500, y: 500, width: 2000, height: 130), on: [left]).x, 0, "wider than the screen: from its edge")
        XCTAssertEqual(BodyShape.kept(over, on: []), over)
    }

    /// Pins the hand's moves: under 3 points is a click, not a lift; once
    /// lifted it's picked up, once; put down where the pointer lets go; and
    /// carried one way however far and fast, it isn't shaken.
    func testCarriedItsPickedUpAndPutDown() {
        XCTAssertEqual(Carry.liftPt, 3)
        var click = Carry(x: 100, y: 100)
        XCTAssertEqual(click.moved(x: 102, y: 98, at: 0), [])
        XCTAssertNil(click.ended(), "never lifted: a click")
        XCTAssertFalse(click.lifted)

        var carry = Carry(x: 100, y: 100)
        XCTAssertEqual(carry.moved(x: 100, y: 103, at: 0), [.pickUp])
        XCTAssertTrue(carry.lifted)
        var moves: [Carry.Move] = []
        for step in 1...40 { moves += carry.moved(x: 100 + Double(step) * 40, y: 103 + Double(step) * 25, at: Int64(step) * 16) }
        XCTAssertEqual(moves, [], "across the screen in a moment: carried, not shaken")
        XCTAssertEqual(carry.ended(), .putDown)
        XCTAssertEqual([Carry.Move.pickUp, .shake, .putDown].map(\.rawValue), ["pickUp", "shake", "putDown"], "the page's names (Hand)")
    }

    /// Pins a shake: three turns back, each after 30 points or more one
    /// way, within 700 ms, across the screen or up and down it; then none
    /// for 1.5 s, while the board plays the one it felt. Small or slow
    /// swings are a hand's own unsteadiness.
    func testSwungBackAndForthItsShaken() {
        XCTAssertEqual([Carry.swingPt, Double(Carry.shakeSwings), Double(Carry.shakeMs), Double(Carry.quietMs)], [30, 3, 700, 1500])
        /// Swings of `far` points every `ms`, `count` of them, from `from`: the moves, with when.
        func swing(_ carry: inout Carry, far: Double, every ms: Int64, count: Int, from: Int64 = 0, along: Bool = false) -> [Int64] {
            var shakes: [Int64] = []
            for i in 1...count {
                let p = 100 + (i % 2 == 1 ? far : 0), t = from + Int64(i) * ms
                let moves = along ? carry.moved(x: 100, y: p, at: t) : carry.moved(x: p, y: 100, at: t)
                XCTAssertEqual(moves.filter { $0 == .pickUp }.count, i == 1 ? 1 : 0)
                if moves.contains(.shake) { shakes.append(t) }
            }
            return shakes
        }
        var carry = Carry(x: 100, y: 100)
        // Out, then back three times: the third turn, the fourth move.
        XCTAssertEqual(swing(&carry, far: 40, every: 100, count: 30), [400, 1900], "once, then not for 1.5 s")
        var upAndDown = Carry(x: 100, y: 100)
        XCTAssertEqual(swing(&upAndDown, far: 40, every: 100, count: 5, along: true), [400])
        var small = Carry(x: 100, y: 100)
        XCTAssertEqual(swing(&small, far: 29, every: 100, count: 30), [], "under 30 points")
        var slow = Carry(x: 100, y: 100)
        XCTAssertEqual(swing(&slow, far: 40, every: 360, count: 30), [], "three turns take over 700 ms")
        var quick = Carry(x: 100, y: 100)
        XCTAssertEqual(swing(&quick, far: 40, every: 340, count: 4), [1360], "just within it")
    }
}
