import Foundation
import XCTest
@testable import BoopKit

/// What closes Boop's window when you turn to something else.
final class LookedAwayTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_000)

    func testAClickAnywhereElseClosesIt() {
        var away = LookedAway()
        XCTAssertTrue(away.closes(.click(onMenuBar: false), at: now))
        XCTAssertTrue(away.closes(.click(onMenuBar: true), at: now))
        XCTAssertTrue(away.closes(.space, at: now))
    }

    func testOnlyAnotherRealAppInFrontClosesIt() {
        var away = LookedAway()
        XCTAssertTrue(away.closes(.app(ours: false, regular: true), at: now))
        XCTAssertFalse(away.closes(.app(ours: false, regular: false), at: now), "macOS asking you something is not you leaving")
        XCTAssertFalse(away.closes(.app(ours: true, regular: true), at: now))
    }

    func testThePressOnTheIconThatClosesItDoesNotOpenItAgain() {
        var away = LookedAway()
        _ = away.closes(.click(onMenuBar: true), at: now)
        XCTAssertTrue(away.closedByThisPress(at: now + 0.2))
        XCTAssertFalse(away.closedByThisPress(at: now + 0.3), "the next press opens it")
        _ = away.closes(.click(onMenuBar: true), at: now)
        XCTAssertFalse(away.closedByThisPress(at: now + 5))
        _ = away.closes(.click(onMenuBar: false), at: now)
        XCTAssertFalse(away.closedByThisPress(at: now + 0.2), "a click elsewhere, then the icon")
    }
}
