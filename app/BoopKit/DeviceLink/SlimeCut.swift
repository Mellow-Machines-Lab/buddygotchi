import Foundation

/// Boop cut free of the board's black glass, so it can stand on anything:
/// the desk window's scene, the stack, a row on paper, the menu bar.
///
/// The glass is what can be reached in a straight line from the picture's
/// edges without crossing anything lit, so the dark of an eye or a mouth
/// stays. The lit edge fades to black on the glass; here it fades to clear
/// instead, so nothing carries a dark rim onto light paper.
public enum SlimeCut {
    /// A pixel this bright or brighter is drawn, not glass.
    static let lit: UInt8 = 34
    /// The widest an edge fades over, in pixels.
    static let edge = 5

    /// Clears the glass of `rgba` (row by row, 4 bytes a pixel, opaque), and
    /// leaves the rest with its colour multiplied by its alpha.
    public static func clear(_ rgba: UnsafeMutableRawBufferPointer, width: Int, height: Int) {
        guard width > 0, height > 0, rgba.count >= width * height * 4, let base = rgba.baseAddress else { return }
        let p = base.assumingMemoryBound(to: UInt8.self)
        for y in 0..<height {
            let row = p + y * width * 4
            walk(row, step: 4, count: width)
            walk(row + (width - 1) * 4, step: -4, count: width)
        }
        for x in 0..<width {
            walk(p + x * 4, step: width * 4, count: height)
            walk(p + ((height - 1) * width + x) * 4, step: -width * 4, count: height)
        }
    }

    /// From an edge inwards: glass goes clear until something lit, whose
    /// first pixels, while they get brighter, are its soft edge.
    @inline(__always)
    private static func walk(_ start: UnsafeMutablePointer<UInt8>, step: Int, count: Int) {
        var at = start, left = count
        while left > 0 {
            let v = max(at[0], at[1], at[2])
            guard v < lit else { break }
            // Its own faint light, over nothing.
            if at[3] > v { at[3] = v }
            at += step
            left -= 1
        }
        guard left > 0, left < count else { return }
        var peak = max(at[0], at[1], at[2]), n = 1, probe = at + step
        while n < min(edge, left) {
            let v = max(probe[0], probe[1], probe[2])
            guard v > peak else { break }
            peak = v
            probe += step
            n += 1
        }
        // The brightest is the thing itself; those before it are part glass.
        for i in 0..<(n - 1) {
            let q = at + i * step, alpha = UInt8(Int(max(q[0], q[1], q[2])) * 255 / Int(peak))
            if q[3] > alpha { q[3] = alpha }
        }
    }

    /// What's left of a cut picture, as a frame in pixels: x, y, width and
    /// height, or nil with nothing in it.
    public static func bounds(_ rgba: UnsafeRawBufferPointer, width: Int, height: Int) -> (x: Int, y: Int, width: Int, height: Int)? {
        guard rgba.count >= width * height * 4 else { return nil }
        var (left, top, right, bottom) = (width, height, -1, -1)
        for y in 0..<height {
            for x in 0..<width where rgba[(y * width + x) * 4 + 3] >= lit {
                left = min(left, x); right = max(right, x)
                top = min(top, y); bottom = max(bottom, y)
            }
        }
        return right < 0 ? nil : (left, top, right - left + 1, bottom - top + 1)
    }
}
