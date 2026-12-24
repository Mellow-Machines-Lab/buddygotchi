import CoreGraphics
import Foundation
import XCTest
@testable import BoopKit

/// The World tab's globe: a place for each clock, the sun where it is, and
/// the sums that put both on the page.
final class GlobeTests: XCTestCase {
    private let frame = Globe.Frame(middle: CGPoint(x: 210, y: 200), radius: 150)

    private func near(_ a: Double, _ b: Double, _ within: Double) {
        XCTAssertTrue(abs(a - b) <= within, "\(a) is not \(b)")
    }

    /// A Boop keeps its place, one with its own clock, whatever the offset.
    func testEveryClockHasAPlaceAndABoopKeepsIt() {
        for minutes in stride(from: -12 * 60, through: 14 * 60, by: 15) {
            let spot = Globe.spot(offset: minutes, id: "b-1")
            XCTAssertEqual(spot, Globe.spot(offset: minutes, id: "b-1"))
            XCTAssertTrue((-180...180).contains(spot.lon) && (-60...70).contains(spot.lat), "\(minutes)")
        }
        XCTAssertNotEqual(Globe.spot(offset: 60, id: "b-1"), Globe.spot(offset: 540, id: "b-1"))
    }

    func testTheSunIsWhereItIs() {
        // Noon in London at the June solstice, and midnight in December.
        let june = Globe.sun(at: Date(timeIntervalSince1970: 1_782_043_200))
        near(june.lon, 0, 0.01)
        near(june.lat, 23.4, 0.2)
        let december = Globe.sun(at: Date(timeIntervalSince1970: 1_797_811_200))
        near(december.lat, -23.4, 0.2)
    }

    func testWhatYouLookAtIsInTheMiddle() {
        let here = Globe.Spot(139, 36)
        let on = Globe.place(here, from: here, in: frame)
        near(on.point.x, 210, 0.001)
        near(on.point.y, 200, 0.001)
        near(on.facing, 1, 0.001)
        near(Globe.place(Globe.Spot(-41, -36), from: here, in: frame).facing, -1, 0.001)
        XCTAssertGreaterThan(Globe.place(Globe.Spot(150, 36), from: here, in: frame).point.x, 210, "east is right")
        XCTAssertLessThan(Globe.place(Globe.Spot(139, 50), from: here, in: frame).point.y, 200, "north is up")
    }

    func testItTurnsTheShortWayRound() {
        let tokyo = Globe.Spot(139, 36), hawaii = Globe.Spot(-156, 20)
        near(Globe.way(tokyo, hawaii), 65, 0.001)
        near(Globe.way(hawaii, tokyo), -65, 0.001)
        XCTAssertEqual(Globe.turn(tokyo, to: hawaii, part: 0), tokyo)
        near(Globe.turn(tokyo, to: hawaii, part: 1).lon, 204, 0.001)
    }

    func testAWaveHasAPathOnlyBetweenTwoPlaces() {
        let a = Globe.Spot(0, 50), b = Globe.Spot(20, 45)
        XCTAssertEqual(Globe.arc(a, a, from: a, in: frame), [])
        XCTAssertGreaterThan(Globe.arc(a, b, from: a, in: frame).count, 30)
    }
}
