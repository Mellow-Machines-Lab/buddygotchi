import Foundation

/// Where Boop is in its board's picture, for a tile too small for the
/// whole screen: a frame round the slime as it rests, with a little glass
/// on each side, and the sign over it and the lane under it left out. The
/// frame goes along with the slime, which sits 76 px to the right at its
/// desk, where one that stayed cut it in two.
public struct SlimeCrop: Equatable, Sendable {
    /// The frame's size and its top, in the panel's pixels, y down.
    public static let size = (width: 340.0, height: 300.0), top = 48.0
    /// Its left edge, as the slime rests in the middle.
    public private(set) var x = 81.0
    private var chasing = false

    /// The rows the slime is looked for on: under the top line, over the
    /// monitor and the paws.
    static let rows = [120, 130, 140, 150]
    /// A step or a sway of less than this stays in the frame as motion; a
    /// longer one takes the frame along, `ease` of the way each picture.
    static let sway = 24.0, ease = 0.14
    /// The narrowest lit run that is the slime.
    static let least = 120

    public init() {}

    /// The slime's middle across a picture (RGBA, row by row): the middle
    /// of the widest lit run on its rows, or nil with none wide enough.
    static func middle(of pixels: UnsafeRawBufferPointer, width: Int, height: Int) -> Double? {
        guard width > 0, height > 0, pixels.count >= width * height * 4 else { return nil }
        var widest = least, middle: Double?
        for y in rows where y < height {
            var from = -1
            for x in 0...width {
                let at = (y * width + x) * 4
                if x < width, Int(pixels[at]) + Int(pixels[at + 1]) + Int(pixels[at + 2]) > 60 {
                    if from < 0 { from = x }
                } else if from >= 0 {
                    if x - from > widest { (widest, middle) = (x - from, Double(from + x) / 2) }
                    from = -1
                }
            }
        }
        return middle
    }

    /// Moves the frame after the slime in the next picture, or puts it
    /// there at once (`jump`).
    public mutating func follow(_ pixels: UnsafeRawBufferPointer, width: Int, height: Int, jump: Bool) {
        guard let middle = Self.middle(of: pixels, width: width, height: height) else { return }
        let to = max(0, min(Double(width) - Self.size.width, middle - Self.size.width / 2)), off = to - x
        if jump { (x, chasing) = (to, false); return }
        if abs(off) > Self.sway { chasing = true }
        guard chasing else { return }
        x += off * Self.ease
        if abs(off) < 1 { chasing = false }
    }

    /// The frame as parts of a picture of this size, from 0 to 1, y down.
    public func part(width: Int, height: Int) -> (x: Double, y: Double, width: Double, height: Double) {
        let w = Double(max(width, 1)), h = Double(max(height, 1))
        let left = x.rounded(), top = min(Self.top, h - 1)
        return (left / w, top / h, min(Self.size.width, w - left) / w, min(Self.size.height, h - top) / h)
    }
}
