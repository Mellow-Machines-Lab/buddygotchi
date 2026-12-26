import CoreGraphics
import Foundation

/// The world, drawn as a globe: where everyone's Boops are, and the sun
/// where it is now. Pure sums and one image, so any view can show it.
public enum Globe {
    /// A place, in degrees east and north.
    public struct Spot: Equatable, Sendable {
        public var lon: Double, lat: Double
        public init(_ lon: Double, _ lat: Double) { (self.lon, self.lat) = (lon, lat) }
    }

    /// The globe on the page, in points: its middle and its radius.
    public struct Frame: Equatable, Sendable {
        public var middle: CGPoint, radius: CGFloat
        public init(middle: CGPoint, radius: CGFloat) { (self.middle, self.radius) = (middle, radius) }
    }

    // MARK: Places

    /// Where on land a Boop with this clock is shown, always the same for
    /// the same `id`. The clock is all the world knows of where it is, so
    /// this is a place that has it, not where its person lives.
    public static func spot(offset minutes: Int, id: String) -> Spot {
        let hour = max(-12, min(14, Int((Double(minutes) / 60).rounded())))
        let all = places[hour] ?? [Spot(Double(hour) * 15, 5)]
        // FNV-1a: Swift's own hashes change from launch to launch.
        let hash = id.utf8.reduce(UInt32(2_166_136_261)) { ($0 ^ UInt32($1)) &* 16_777_619 }
        return all[Int(hash % UInt32(all.count))]
    }

    private static let places: [Int: [Spot]] = [
        -11: [Spot(-170, -14)], -10: [Spot(-156, 20)], -9: [Spot(-149, 62)], -8: [Spot(-121, 38), Spot(-123, 50), Spot(-118, 34)],
        -7: [Spot(-105, 40), Spot(-112, 34), Spot(-113, 52)], -6: [Spot(-93, 42), Spot(-99, 20), Spot(-97, 31)],
        -5: [Spot(-76, 41), Spot(-81, 34), Spot(-76, -10)], -4: [Spot(-64, -17), Spot(-71, -33), Spot(-65, 46)],
        -3: [Spot(-47, -20), Spot(-61, -35), Spot(-42, -8)], -2: [Spot(-45, 66)], -1: [Spot(-26, 38)],
        0: [Spot(-1, 52), Spot(-8, 40), Spot(-5, 8)], 1: [Spot(10, 50), Spot(3, 46), Spot(17, 60), Spot(8, 9)],
        2: [Spot(25, 45), Spot(25, -29), Spot(30, 27)], 3: [Spot(38, 55), Spot(37, 0), Spot(44, 25)], 4: [Spot(55, 24)],
        5: [Spot(70, 30), Spot(65, 40)], 6: [Spot(79, 21), Spot(90, 24)], 7: [Spot(101, 16), Spot(106, 14)],
        8: [Spot(114, 30), Spot(117, 40), Spot(121, 15), Spot(118, -28)], 9: [Spot(138, 36), Spot(127, 37)],
        10: [Spot(149, -33), Spot(145, -23)], 11: [Spot(159, 53)], 12: [Spot(175, -39)], 13: [Spot(172, -43)], 14: [Spot(-157, 2)],
    ]

    /// Where the sun stands overhead at `now`, near enough for a picture.
    public static func sun(at now: Date) -> Spot {
        let seconds = now.timeIntervalSince1970
        let hours = (seconds / 3600).truncatingRemainder(dividingBy: 24)
        // Days since the June solstice of 2000, round a year.
        let year = (seconds / 86_400 - 11_129).truncatingRemainder(dividingBy: 365.2422) / 365.2422
        return Spot((12 - hours) * 15, 23.4 * cos(year * 2 * .pi))
    }

    // MARK: Sums

    typealias Vector = SIMD3<Double>

    static func vector(_ s: Spot) -> Vector {
        let lon = s.lon * .pi / 180, lat = s.lat * .pi / 180
        return Vector(cos(lat) * sin(lon), sin(lat), cos(lat) * cos(lon))
    }

    /// `v` as someone over `eye` sees it: x right, y up, z towards them.
    static func see(_ v: Vector, from eye: Spot) -> Vector {
        let a = -eye.lon * .pi / 180, t = eye.lat * .pi / 180
        let x = v.x * cos(a) + v.z * sin(a), z = -v.x * sin(a) + v.z * cos(a)
        return Vector(x, v.y * cos(t) - z * sin(t), v.y * sin(t) + z * cos(t))
    }

    /// Where a spot is on the page, and how far it faces you: 1 in the
    /// middle, 0 at the edge, under it behind.
    public static func place(_ s: Spot, from eye: Spot, in frame: Frame) -> (point: CGPoint, facing: Double) {
        let p = see(vector(s), from: eye)
        return (CGPoint(x: frame.middle.x + p.x * frame.radius, y: frame.middle.y - p.y * frame.radius), p.z)
    }

    /// Where to look from to see `s` a little over the middle, where the
    /// sheet doesn't cover it.
    public static func eye(over s: Spot) -> Spot { Spot(s.lon, max(-22, min(50, s.lat - 14))) }

    /// The eye `part` of the way (0 to 1) from one place to another, the
    /// short way round, starting and ending gently.
    public static func turn(_ a: Spot, to b: Spot, part t: Double) -> Spot {
        let e = t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
        return Spot(a.lon + way(a, b) * e, a.lat + (b.lat - a.lat) * e)
    }

    /// The degrees east from one to the other, the short way round.
    public static func way(_ a: Spot, _ b: Spot) -> Double {
        let d = (b.lon - a.lon + 180).truncatingRemainder(dividingBy: 360)
        return (d < 0 ? d + 360 : d) - 180
    }

    /// The path a wave takes over the globe, for what of it can be seen.
    public static func arc(_ a: Spot, _ b: Spot, from eye: Spot, in frame: Frame) -> [CGPoint] {
        let from = vector(a), to = vector(b)
        let angle = acos(max(-1, min(1, (from * to).sum())))
        guard angle > 0.01, angle < 3.1 else { return [] }
        return (0...40).compactMap { i in
            let t = Double(i) / 40, high = 1 + 0.24 * sin(.pi * t)
            let p = see((from * (sin((1 - t) * angle) / sin(angle)) + to * (sin(t * angle) / sin(angle))) * high, from: eye)
            guard p.z > 0 || hypot(p.x, p.y) > 1 else { return nil }
            return CGPoint(x: frame.middle.x + p.x * frame.radius, y: frame.middle.y - p.y * frame.radius - 10)
        }
    }

    // MARK: The picture

    static let columns = 480, lines = 240

    /// How much land there is round each cell, 0 to 1, so a coast is smooth:
    /// itself three times, and the eight round it.
    private static let land: [Float] = {
        let mask = [UInt8](Globe.mask)
        var bits = [Float](repeating: 0, count: columns * lines), out = bits
        mask.withUnsafeBufferPointer { mask in
            bits.withUnsafeMutableBufferPointer { bits in
                for i in 0..<columns * lines { bits[i] = Float((mask[i >> 3] >> UInt8(i & 7)) & 1) }
            }
        }
        bits.withUnsafeBufferPointer { bits in
            out.withUnsafeMutableBufferPointer { out in
                for y in 0..<lines {
                    let here = y * columns, up = y > 0 ? here - columns : -1, down = y < lines - 1 ? here + columns : -1
                    let n: Float = up < 0 || down < 0 ? 8 : 11
                    for x in 0..<columns {
                        let w = x == 0 ? columns - 1 : x - 1, e = x == columns - 1 ? 0 : x + 1
                        var sum = bits[here + w] + 3 * bits[here + x] + bits[here + e]
                        if up >= 0 { sum += bits[up + w] + bits[up + x] + bits[up + e] }
                        if down >= 0 { sum += bits[down + w] + bits[down + x] + bits[down + e] }
                        out[here + x] = sum / n
                    }
                }
            }
        }
        return out
    }()

    /// Works out the land before the first picture needs it: it takes a
    /// moment, so never on the main thread.
    public static func warm() { _ = land }

    /// The globe on nothing, `scale` pixels a point, with its thin air
    /// round it. The lines are shared out among the Mac's cores: it's drawn
    /// again on every frame of a turn.
    public static func image(_ size: CGSize, scale: CGFloat, frame: Frame, eye: Spot, sun: Spot, bright: Double = 1) -> CGImage? {
        let w = Int(size.width * scale), h = Int(size.height * scale)
        guard w > 0, h > 0 else { return nil }
        let R = Float(frame.radius * scale), X = Float(frame.middle.x * scale), Y = Float(frame.middle.y * scale)
        let s = SIMD3<Float>(see(vector(sun), from: eye)), shine = SIMD3<Float>(-0.42, 0.55, 0.72)
        let lon = Float(eye.lon * .pi / 180), lat = Float(eye.lat * .pi / 180)
        let (ca, sa, ct, st) = (cos(lon), sin(lon), cos(lat), sin(lat))
        let dim = Float(bright), radius = Float(frame.radius), coast = 14.7 / R
        @Sendable func smooth(_ v: Float) -> Float { let t = max(0, min(1, v)); return t * t * (3 - 2 * t) }

        var bytes = Data(count: w * h * 4)
        bytes.withUnsafeMutableBytes { (raw: UnsafeMutableRawBufferPointer) in
            nonisolated(unsafe) let px = raw.bindMemory(to: UInt8.self).baseAddress!
            land.withUnsafeBufferPointer { cells in
                nonisolated(unsafe) let land = cells.baseAddress!
                DispatchQueue.concurrentPerform(iterations: h) { j in
                    let y = (Y - Float(j) - 0.5) / R
                    /// A pixel the globe covers `part` of, over the air's `a`.
                    func put(_ i: Int, _ r: Float, _ g: Float, _ b: Float, _ part: Float, over a: Float) {
                        let k = (j * w + i) * 4, air = a * (1 - part)
                        px[k] = UInt8(max(0, min(255, r)) * part + 70 * air)
                        px[k + 1] = UInt8(max(0, min(255, g)) * part + 160 * air)
                        px[k + 2] = UInt8(max(0, min(255, b)) * part + 245 * air)
                        px[k + 3] = UInt8(255 * (part + air))
                    }
                    for i in 0..<w {
                        let x = (Float(i) + 0.5 - X) / R, d2 = x * x + y * y
                        let d = d2.squareRoot(), part = min(1, (1 - d) * R + 0.5)
                        var air: Float = 0
                        if part < 1 {
                            // The air, brighter on the side the sun is.
                            let a = exp(-max(0, d - 1) * radius / 11) * 0.6 * dim
                            air = min(1, a * max(0.35, 0.62 + 0.4 * (x * s.x + y * s.y)))
                            if part <= 0 {
                                if a > 0.01 { put(i, 0, 0, 0, 0, over: air) }
                                continue
                            }
                        }
                        let z = max(0, 1 - d2).squareRoot()
                        let wy = y * ct + z * st, z1 = -y * st + z * ct
                        let wx = x * ca + z1 * sa, wz = -x * sa + z1 * ca
                        // The land there, between the four cells round it.
                        let fx = (atan2(wx, wz) / .pi + 1) * Float(columns) / 2 - 0.5
                        let fy = (0.5 - asin(max(-1, min(1, wy))) / .pi) * Float(lines) - 0.5
                        let x0 = Int(fx.rounded(.down)), y0 = max(0, Int(fy.rounded(.down))), y1 = min(lines - 1, y0 + 1)
                        let u = fx - Float(x0), v = max(0, fy - Float(y0))
                        let xa = (x0 + columns) % columns, xb = (x0 + 1) % columns
                        let m = (land[y0 * columns + xa] * (1 - u) + land[y0 * columns + xb] * u) * (1 - v)
                            + (land[y1 * columns + xa] * (1 - u) + land[y1 * columns + xb] * u) * v
                        // A coast is a pixel wide, and more of the land is in
                        // each pixel towards the edge.
                        let e = min(0.5, coast / max(0.1, z))
                        let q = smooth((m - 0.5 + e) / (2 * e))
                        let day = smooth((x * s.x + y * s.y + z * s.z + 0.18) / 0.5)
                        let ice = max(0, min(1, (abs(wy) - 0.93) / 0.05)) * q
                        func mix(_ night: Float, _ noon: Float) -> Float { night + (noon - night) * day }
                        let sea = (mix(10, 24), mix(30, 92), mix(62, 158))
                        let ground = (mix(38, 126) + ice * 60, mix(84, 205) + ice * 25, mix(98, 160) + ice * 60)
                        let edge = pow(1 - z, 2.4), body = 0.72 + 0.28 * z
                        let spot = pow(max(0, x * shine.x + y * shine.y + z * shine.z), 26) * 51
                        put(i, ((sea.0 + (ground.0 - sea.0) * q) * body + edge * 60 + spot) * dim,
                            ((sea.1 + (ground.1 - sea.1) * q) * body + edge * 120 + spot) * dim,
                            ((sea.2 + (ground.2 - sea.2) * q) * body + edge * 190 + spot) * dim,
                            part, over: air)
                    }
                }
            }
        }
        return CGImage.rgba(bytes, width: w, height: h)
    }
}

extension CGImage {
    /// A picture from its bytes, four a pixel, row after row.
    public static func rgba(_ bytes: Data, width: Int, height: Int) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let provider = CGDataProvider(data: bytes as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider,
                       decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
