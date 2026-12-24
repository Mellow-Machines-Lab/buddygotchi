import XCTest
@testable import BoopKit

/// The frame a small tile puts round Boop in its board's picture.
final class SlimeCropTests: XCTestCase {
    /// A black panel with the slime's rows lit from `left` to `right`.
    private func panel(_ left: Int, _ right: Int, width: Int = 502, height: Int = 410) -> [UInt8] {
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for y in 95..<320 { for x in left..<right { pixels[(y * width + x) * 4 + 2] = 200 } }
        return pixels
    }
    private func follow(_ crop: inout SlimeCrop, _ pixels: [UInt8], jump: Bool = false) {
        pixels.withUnsafeBytes { crop.follow($0, width: 502, height: 410, jump: jump) }
    }

    func testItGoesAlongWithTheSlimeAndNotInAJump() {
        var crop = SlimeCrop()
        let desk = panel(181, 474)
        follow(&crop, desk, jump: true)
        XCTAssertLessThan(abs(crop.x - 157.5), 0.01, "at its desk the slime is right of the middle")
        let middle = panel(105, 398)
        var steps: [Double] = []
        for _ in 0..<60 { let was = crop.x; follow(&crop, middle); steps.append(abs(crop.x - was)) }
        XCTAssertLessThan(abs(crop.x - 81.5), 1)
        XCTAssertLessThanOrEqual(steps.max() ?? 99, 14)
    }

    func testASwayStaysInTheFrame() {
        var crop = SlimeCrop()
        follow(&crop, panel(105, 398), jump: true)
        let was = crop.x
        follow(&crop, panel(125, 418))
        XCTAssertEqual(crop.x, was)
    }

    func testWithNoSlimeItStaysAndItNeverLeavesThePicture() {
        var crop = SlimeCrop()
        follow(&crop, panel(200, 260), jump: true)
        XCTAssertEqual(crop, SlimeCrop(), "a small lit thing isn't the slime")
        follow(&crop, panel(300, 502), jump: true)
        let part = crop.part(width: 502, height: 410)
        XCTAssertLessThanOrEqual(part.x + part.width, 1)
        XCTAssertLessThanOrEqual(part.y + part.height, 1)
        follow(&crop, [], jump: true)
        [UInt8]().withUnsafeBytes { crop.follow($0, width: 502, height: 410, jump: true) }
    }
}
