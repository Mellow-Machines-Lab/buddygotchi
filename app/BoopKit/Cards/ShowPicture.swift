#if canImport(AppKit)
import AppKit
#endif
import Foundation

/// A show's picture as the board draws it (firmware/src/render/show.h): the
/// agent's SVG or PNG drawn at the board's own pixels, `Show.width` by
/// `Show.height`, each pixel one of 16 colours, run-length coded so a mostly
/// empty picture is small on the link. It goes to the board as a blob
/// (linkkit/SPEC.md §3), and the `state`'s `show` names it.
public enum ShowPicture {
    // PNG paths may refer to a sleeping volume or a cloud-only file.
    // A show without a picture can still deliver its headline. Limit the
    // outstanding reads as well as the time each caller can wait for one.
    private static let readers = DispatchSemaphore(value: 2)

    private final class Read: @unchecked Sendable {
        // Publication is synchronized by the semaphore. A timed-out caller
        // never reads the result or receives a late callback.
        let done = DispatchSemaphore(value: 0)
        var result: Data?
    }

    static func boundedRead(_ load: @escaping @Sendable () -> Data?) -> Data? {
        guard readers.wait(timeout: .now()) == .success else { return nil }
        let read = Read()
        DispatchQueue.global(qos: .userInitiated).async {
            defer { readers.signal() }
            read.result = load()
            read.done.signal()
        }
        guard read.done.wait(timeout: .now() + .milliseconds(60)) == .success else { return nil }
        return read.result
    }

    #if canImport(AppKit)
    public static func png(_ path: String) -> NSImage? {
        let data = boundedRead {
            guard let file = FileHandle(forReadingAtPath: path) else { return nil }
            defer { try? file.close() }
            return try? file.readToEnd()
        }
        return data.flatMap { NSImage(data: $0) }
    }
    #endif

    /// The colours by index, as the board's `kShowInk`: 0 none (the card
    /// shows through), the show's rule colours (ink, dim, good, bad, not
    /// checked), 6 the agent's lane colour (`currentColor`), then greys
    /// for a picture made from a PNG.
    public static let palette: [(r: Int, g: Int, b: Int)] = [
        (0, 0, 0), (0xe8, 0xe6, 0xe0), (0x9a, 0xa0, 0xa8), (0x5f, 0xae, 0x5a), (0xf0, 0x8a, 0x6c), (0xf0, 0xb5, 0x6c),
        (0xff, 0x00, 0xff), (0x20, 0x20, 0x20), (0x38, 0x38, 0x38), (0x50, 0x50, 0x50), (0x68, 0x68, 0x68),
        (0x80, 0x80, 0x80), (0xb0, 0xb0, 0xb0), (0xc8, 0xc8, 0xc8), (0xf8, 0xf8, 0xf8), (0x10, 0x10, 0x10),
    ]
    /// The lane's index, and the colour an SVG's `currentColor` is drawn in
    /// to find it, one no rule colour is near.
    public static let lane = 6
    static let laneSentinel = "#ff00ff"
    /// The most a coded picture may be: the board's room for it
    /// (`Device::kShowBytes`). A busier one goes with its headline alone.
    public static let mostBytes = 12 * 1024

    /// An SVG's letters: rounded, as the board's own are.
    static let letters = "Arial Rounded MT Bold, Helvetica, sans-serif"

    /// The picture's colours, a byte a pixel, row by row; nil when it
    /// can't be drawn here. `smooth` draws the soft edges of an SVG's ink
    /// and dim in greys: the board shows a picture on black.
    public static func indices(_ show: Show, smooth: Bool = true) -> [UInt8]? {
        #if canImport(AppKit)
        let image: NSImage?
        var rules = false
        if let svg = show.svg {
            let drawn = svg.replacingOccurrences(of: "currentColor", with: laneSentinel)
                .replacingOccurrences(of: "<svg ", with: "<svg font-family=\"\(letters)\" ")
            image = NSImage(data: Data(drawn.utf8))
            rules = true
        } else {
            image = show.image.flatMap(png)
        }
        guard let image, image.size.width > 0, image.size.height > 0 else { return nil }
        let w = Show.width, h = Show.height
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: w * 4, bitsPerPixel: 32),
              let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        // An SVG fills its viewBox, the picture's own size; a PNG keeps its
        // shape, fitted and centred.
        var rect = NSRect(x: 0, y: 0, width: w, height: h)
        if !rules {
            let scale = min(CGFloat(w) / image.size.width, CGFloat(h) / image.size.height)
            let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
            rect = NSRect(x: (CGFloat(w) - size.width) / 2, y: (CGFloat(h) - size.height) / 2, width: size.width, height: size.height)
        }
        image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        guard let data = rep.bitmapData else { return nil }
        var out = [UInt8](repeating: 0, count: w * h)
        for i in 0..<(w * h) {
            let a = Int(data[i * 4 + 3])
            if smooth, rules, a >= 24, a < 232,
               let grey = edge(Int(data[i * 4]), Int(data[i * 4 + 1]), Int(data[i * 4 + 2]), alpha: a) {
                out[i] = grey
                continue
            }
            guard a >= 128 else { continue }
            // Premultiplied: back to the colour itself.
            let r = Int(data[i * 4]) * 255 / a, g = Int(data[i * 4 + 1]) * 255 / a, b = Int(data[i * 4 + 2]) * 255 / a
            out[i] = UInt8(nearest(r, g, b, rules: rules))
        }
        return out
        #else
        return nil
        #endif
    }

    /// A half-covered pixel's grey, from its colour over black, or nil when
    /// it's an edge of a colour, which has no darker steps.
    static func edge(_ r: Int, _ g: Int, _ b: Int, alpha: Int) -> UInt8? {
        guard max(r, g, b) - min(r, g, b) <= 24 * alpha / 255 else { return nil }
        let level = (r + g + b) / 3
        return UInt8([0, 15, 7, 8, 9, 10, 11, 2, 12, 13, 1].min { abs(grey($0) - level) < abs(grey($1) - level) } ?? 0)
    }

    private static func grey(_ i: Int) -> Int { (palette[i].r + palette[i].g + palette[i].b) / 3 }

    /// The nearest colour's index: among the rule colours and the lane's
    /// for an SVG, among all but the lane's for a PNG.
    static func nearest(_ r: Int, _ g: Int, _ b: Int, rules: Bool) -> Int {
        let candidates = rules ? Array(1...6) : Array(1...5) + Array(7..<palette.count)
        return candidates.min { distance(palette[$0], r, g, b) < distance(palette[$1], r, g, b) } ?? 1
    }

    static func distance(_ p: (r: Int, g: Int, b: Int), _ r: Int, _ g: Int, _ b: Int) -> Int {
        let dr = p.r - r, dg = p.g - g, db = p.b - b
        return 2 * dr * dr + 4 * dg * dg + 3 * db * db
    }

    /// The runs of `indices` (render/show.h): a byte each, its colour in
    /// the high four bits and its length less one in the low four (1–15),
    /// or 15 there and the length less 16 in the next byte (16–271).
    public static func encode(_ indices: [UInt8]) -> Data {
        var out = Data()
        var i = 0
        while i < indices.count {
            let colour = indices[i]
            var n = 1
            while i + n < indices.count, indices[i + n] == colour, n < 271 { n += 1 }
            if n <= 15 {
                out.append(colour << 4 | UInt8(n - 1))
            } else {
                out.append(colour << 4 | 15)
                out.append(UInt8(n - 16))
            }
            i += n
        }
        return out
    }

    /// The coded picture for the board, or nil when it can't be drawn or is
    /// too busy for the board's room.
    public static func bytes(_ show: Show) -> Data? {
        // Soft edges cost bytes: a busy picture goes with hard ones.
        for smooth in show.svg == nil ? [false] : [true, false] {
            guard let indices = indices(show, smooth: smooth) else { return nil }
            let coded = encode(indices)
            if coded.count <= mostBytes { return coded }
        }
        return nil
    }
}
