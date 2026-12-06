import Foundation

/// The shape of Boop's body on the screen (the simulator in a window of the
/// app's own, `DeviceChoice.simulator`): the board's panel at the size it
/// is on a desk, in a case with a button on its side, as a board has.
/// Points, y up from the bottom left of the window, which the case fills
/// but for the button standing out of its right side.
public struct BodyShape: Equatable, Sendable {
    /// The board's panel: the AMOLED's pixels (firmware `Hal::nativeSize`),
    /// its corners' radius in them, and how wide it measures on the board.
    public static let panel = (width: 502.0, height: 410.0, corner: 110.0)
    public static let panelMM = 40.5
    /// The sizes it comes in: the board's own, and bigger for a screen far away.
    public static let sizes: [(name: String, times: Double)] = [("Board size", 1), ("Larger", 1.5), ("Largest", 2)]
    /// A screen that doesn't say how big it is (a projector, a mirror) is
    /// taken for one of 110 points an inch, as most Macs' are.
    public static let usualPointsPerMM = 110 / 25.4

    public struct Rect: Equatable, Sendable {
        public var x: Double, y: Double, width: Double, height: Double

        public init(x: Double, y: Double, width: Double, height: Double) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }

        public func contains(_ px: Double, _ py: Double) -> Bool { px >= x && px < x + width && py >= y && py < y + height }
    }

    /// The panel, which the board's own picture fills, but for its round corners.
    public let screen: Rect
    public let screenCorner: Double
    /// The black glass round it.
    public let glass: Rect
    public let glassCorner: Double
    /// The case's rim round the glass.
    public let body: Rect
    public let bodyCorner: Double
    /// The button on its side, BOOT on a board.
    public let button: Rect
    /// The whole window.
    public let width: Double, height: Double

    /// The shape on a screen of `pointsPerMM`, `times` the board's size.
    public init(pointsPerMM: Double, times: Double = 1) {
        let perMM = (2.5...8).contains(pointsPerMM) ? pointsPerMM : Self.usualPointsPerMM
        let w = (Self.panelMM * perMM * times).rounded(), unit = w / Self.panel.width
        let h = (Self.panel.height * unit).rounded()
        // The glass's border and the rim, as wide as a watch's: room to take it by.
        let border = (w * 0.055).rounded(), rim = max(2, (w * 0.02).rounded()), out = max(4, (w * 0.03).rounded())
        let edge = border + rim
        screen = Rect(x: edge, y: edge, width: w, height: h)
        screenCorner = Self.panel.corner * unit
        glass = Rect(x: rim, y: rim, width: w + 2 * border, height: h + 2 * border)
        glassCorner = screenCorner + border
        body = Rect(x: 0, y: 0, width: w + 2 * edge, height: h + 2 * edge)
        bodyCorner = glassCorner + rim
        // On its right side, towards the top, half sunk in the case.
        let tall = (body.height * 0.2).rounded()
        button = Rect(x: body.width - out, y: (body.height * 0.58).rounded(), width: 2 * out, height: tall)
        width = body.width + out
        height = body.height
    }

    /// What a pointer at a place in the window is on.
    public enum Part: Sendable {
        /// The panel: a finger on the board's screen.
        case screen
        /// The button on its side.
        case button
        /// The case: what a hand takes it by.
        case edge
        /// Past the case's round corners, or beside the button: nothing.
        case outside
    }

    public func part(atX x: Double, y: Double) -> Part {
        // The button first, which a finger finds a little past its edges.
        let reach = 3.0
        if Rect(x: button.x - reach, y: button.y - reach, width: button.width + 2 * reach, height: button.height + 2 * reach)
            .contains(x, y) { return .button }
        guard Self.rounded(body, bodyCorner, contains: x, y) else { return .outside }
        return Self.rounded(screen, screenCorner, contains: x, y) ? .screen : .edge
    }

    /// Whether a point is inside a rectangle with round corners.
    static func rounded(_ r: Rect, _ corner: Double, contains x: Double, _ y: Double) -> Bool {
        guard r.contains(x, y) else { return false }
        let c = min(corner, r.width / 2, r.height / 2)
        let dx = max(r.x + c - x, x - (r.x + r.width - c), 0), dy = max(r.y + c - y, y - (r.y + r.height - c), 0)
        return dx * dx + dy * dy <= c * c
    }

    /// Where a window at `frame` goes to be wholly on a screen: the one
    /// its middle is on, or the nearest to it, moved the least it can be.
    /// A board put down is on the desk, not half off its edge.
    public static func kept(_ frame: Rect, on screens: [Rect]) -> Rect {
        let x = frame.x + frame.width / 2, y = frame.y + frame.height / 2
        func away(_ s: Rect) -> Double {
            let dx = max(s.x - x, x - (s.x + s.width), 0), dy = max(s.y - y, y - (s.y + s.height), 0)
            return dx * dx + dy * dy
        }
        guard let screen = screens.min(by: { away($0) < away($1) }) else { return frame }
        var kept = frame
        kept.x = max(screen.x, min(frame.x, screen.x + screen.width - frame.width))
        kept.y = max(screen.y, min(frame.y, screen.y + screen.height - frame.height))
        return kept
    }
}

/// A hand moving Boop's body about the screen, as the board's motion
/// sensor would feel it: taken off the desk as it starts to move, shaken
/// when it's swung back and forth, and put down where it's let go. Fed the
/// pointer's place while it's down on the case; what each move means is
/// the board's to say (`Hand` in the simulator's page plays it the
/// readings).
public struct Carry: Equatable, Sendable {
    public enum Move: String, Equatable, Sendable {
        case pickUp, shake, putDown
    }

    /// It's lifted once the pointer has gone this far: less is a click.
    public static let liftPt = 3.0
    /// A shake: `shakeSwings` turns back, each after going at least
    /// `swingPt` one way, within `shakeMs`; then none for `quietMs`, while
    /// the board plays the one it felt.
    public static let swingPt = 30.0
    public static let shakeSwings = 3
    public static let shakeMs: Int64 = 700
    public static let quietMs: Int64 = 1500

    /// One direction of the screen: how far the pointer has gone its
    /// current way, and when it last turned back.
    struct Axis: Equatable, Sendable {
        var way = 0
        var far = 0.0
        var turns: [Int64] = []

        /// The pointer is at `p`: whether it has just turned back from a real swing.
        mutating func turned(at p: Double) -> Bool {
            if way == 0 {
                if abs(p - far) >= Carry.swingPt { way = p > far ? 1 : -1; far = p }
                return false
            }
            if Double(way) * (p - far) > 0 {
                far = p
            } else if abs(p - far) >= Carry.swingPt {
                way = -way
                far = p
                return true
            }
            return false
        }
    }

    let fromX: Double, fromY: Double
    var across = Axis(), along = Axis()
    var quietUntil: Int64 = 0
    /// It's off the desk.
    public private(set) var lifted = false

    /// The pointer went down on the case.
    public init(x: Double, y: Double) {
        fromX = x
        fromY = y
        across.far = x
        along.far = y
    }

    /// The pointer moved, still down: what the body felt, in order.
    public mutating func moved(x: Double, y: Double, at now: Int64) -> [Move] {
        var moves: [Move] = []
        if !lifted {
            guard abs(x - fromX) >= Self.liftPt || abs(y - fromY) >= Self.liftPt else { return [] }
            lifted = true
            moves.append(.pickUp)
        }
        var shaken = false
        if across.turned(at: x) { across.turns.append(now) }
        if along.turned(at: y) { along.turns.append(now) }
        for axis in [\Carry.across, \Carry.along] {
            self[keyPath: axis].turns.removeAll { now - $0 > Self.shakeMs }
            if self[keyPath: axis].turns.count >= Self.shakeSwings { shaken = true }
        }
        if shaken, now >= quietUntil {
            quietUntil = now + Self.quietMs
            across.turns = []
            along.turns = []
            moves.append(.shake)
        }
        return moves
    }

    /// The pointer let go: put down, if it was ever lifted.
    public func ended() -> Move? { lifted ? .putDown : nil }
}
