import BoopKit
import SwiftUI

/// The window's colours, all turned from your Boop's own: the scene behind
/// it, the page, its ink and what's chosen. Blue's are hand-set, and every
/// other Boop's are the same lightness in its own hue (in OKLCH, where equal
/// steps look equal), so what reads on one reads on all. `Boop --snapshots`
/// checks each. What means the same on any Boop (amber, sage, clay, the
/// medals) never turns.
struct Tint: Sendable {
    /// Degrees of hue, and how much of blue's strength it has.
    let hue: Double, strength: Double
    /// Boop itself is dark: the ground behind it is lighter than it is, and
    /// for the others darker, so each stands out.
    var isDark = false

    /// By `BuddyColor`'s number.
    static let all: [Tint] = [
        Tint(hue: 255, strength: 1),      // blue
        Tint(hue: 273, strength: 1),      // indigo
        Tint(hue: 243, strength: 0.4),    // slate
        Tint(hue: 243, strength: 0.32),   // pearl
        Tint(hue: 250, strength: 0.12, isDark: true),   // graphite
        Tint(hue: 354, strength: 0.95),    // berry
        Tint(hue: 148, strength: 0.6, isDark: true),    // forest
        Tint(hue: 217, strength: 0.65, isDark: true),   // ocean
    ]
    static func of(_ color: Int) -> Tint { all.indices.contains(color) ? all[color] : all[0] }

    /// Too grey for its hue to say "on": its lightness does.
    var isQuiet: Bool { strength < 0.5 }
}

/// One of the window's colours, by what it's for. It's drawn in the tint of
/// `\.boopColor` and in light or dark, and drawn again when either changes.
enum Tone: Int, CaseIterable, ShapeStyle {
    /// The page, a row that's pointed at or a card, what's chosen or a
    /// track, and a field you type in.
    case paper, raised, well, field
    case hairline, hairlineStrong
    case ink, inkSoft, inkFaint
    /// What's on, chosen or filling.
    case ring
    case controlOff, fillPressed
    /// The scene behind Boop, from its top to its foot, or to a deeper one
    /// where there are words all the way down, and soft words on it.
    case skyTop, skyFoot, skyDeep, skySoft
    // The same for every Boop.
    case amberSignal, amberWash, sageSignal, sageInk, clayInk, careSignal, gold, silver, bronze

    func resolve(in environment: EnvironmentValues) -> Color.Resolved {
        Self.table[Self.index(environment.boopColor, dark: environment.colorScheme == .dark)][rawValue].resolved
    }

    /// As a plain colour, for a gradient.
    func color(_ color: Int, _ scheme: ColorScheme) -> Color { Color(Self.table[Self.index(color, dark: scheme == .dark)][rawValue].resolved) }

    /// `#RRGGBB`, for a check of its contrast.
    static func hex(_ tone: Tone, _ color: Int, dark: Bool) -> String { table[index(color, dark: dark)][tone.rawValue].hex }

    // MARK: Worked out once

    private struct Made: Sendable { let hex: String, resolved: Color.Resolved }
    private static let table: [[Made]] = Tint.all.flatMap { tint in
        [false, true].map { dark in
            allCases.map { tone in
                let hex = tone.make(tint, dark: dark), c = NSColor(hex: hex)
                return Made(hex: hex, resolved: Color.Resolved(colorSpace: .sRGB, red: Float(c.redComponent), green: Float(c.greenComponent), blue: Float(c.blueComponent)))
            }
        }
    }
    private static func index(_ color: Int, dark: Bool) -> Int { (Tint.all.indices.contains(color) ? color : 0) * 2 + (dark ? 1 : 0) }

    /// Its lightness and strength on blue, light then dark.
    private func make(_ tint: Tint, dark: Bool) -> String {
        func turned(_ light: (Double, Double), _ night: (Double, Double)) -> String {
            let (l, c) = dark ? night : light
            return Self.hex(l, c * tint.strength, tint.hue)
        }
        func fixed(_ light: String, _ night: String) -> String { dark ? night : light }
        return switch self {
        case .paper: turned((0.990, 0.003), (0.272, 0.052))
        case .raised: turned((0.965, 0.012), (0.325, 0.058))
        case .well: turned((0.938, 0.022), (0.368, 0.066))
        case .field: turned((1, 0), (0.235, 0.048))
        case .hairline: turned((0.934, 0.013), (0.346, 0.059))
        case .hairlineStrong: turned((0.850, 0.028), (0.480, 0.062))
        case .ink: turned((0.245, 0.054), (0.974, 0.010))
        case .inkSoft: turned((0.480, 0.044), (0.820, 0.033))
        case .inkFaint: turned((0.700, 0.030), (0.600, 0.040))
        case .ring: tint.isQuiet ? turned((0.420, 0.150), (0.860, 0.100)) : turned((0.580, 0.150), (0.745, 0.129))
        case .controlOff: turned((0.600, 0.030), (0.610, 0.040))
        case .fillPressed: turned((0.360, 0.054), (0.880, 0.020))
        case .skyTop: turned((0.267, 0.068), (0.267, 0.068))
        case .skyFoot: tint.isDark ? turned((0.600, 0.100), (0.560, 0.090)) : turned((0.472, 0.113), (0.424, 0.092))
        case .skyDeep: turned((0.385, 0.098), (0.385, 0.098))
        case .skySoft: turned((0.885, 0.034), (0.885, 0.034))
        case .amberSignal: fixed(Palette.menuAmberLight, Palette.amber)
        case .amberWash: fixed(Palette.amberWashLight, Palette.amberWashDark)
        case .sageSignal: fixed(Palette.sageSignalLight, Palette.sage)
        case .sageInk: fixed(Palette.sageInkLight, Palette.sageInkDark)
        case .clayInk: fixed(Palette.clayInkLight, Palette.clayInkDark)
        case .careSignal: fixed(Palette.careSignalLight, Palette.blush)
        case .gold: fixed(Palette.medalsLight[0], Palette.medals[0])
        case .silver: fixed(Palette.medalsLight[1], Palette.medals[1])
        case .bronze: fixed(Palette.medalsLight[2], Palette.medals[2])
        }
    }

    /// OKLCH as `#RRGGBB`, what sRGB hasn't clipped to what it has.
    private static func hex(_ l: Double, _ c: Double, _ h: Double) -> String {
        let a = c * cos(h * .pi / 180), b = c * sin(h * .pi / 180)
        let x = pow(l + 0.3963377774 * a + 0.2158037573 * b, 3)
        let y = pow(l - 0.1055613458 * a - 0.0638541728 * b, 3)
        let z = pow(l - 0.0894841775 * a - 1.2914855480 * b, 3)
        let rgb = [4.0767416621 * x - 3.3077115913 * y + 0.2309699292 * z,
                   -1.2684380046 * x + 2.6097574011 * y - 0.3413193965 * z,
                   -0.0041960863 * x - 0.7034186147 * y + 1.7076147010 * z]
        return "#" + rgb.map { v in
            let v = min(max(v, 0), 1), s = v <= 0.0031308 ? 12.92 * v : 1.055 * pow(v, 1 / 2.4) - 0.055
            return String(format: "%02X", Int((s * 255).rounded()))
        }.joined()
    }
}

private struct BoopColorKey: EnvironmentKey { static let defaultValue = 0 }

extension EnvironmentValues {
    /// Your Boop's colour, by `BuddyColor`'s number: what every `Tone` turns to.
    var boopColor: Int {
        get { self[BoopColorKey.self] }
        set { self[BoopColorKey.self] = newValue }
    }
}

/// What's behind Boop: its own colour, deep at the top and lighter toward
/// the ground, or amber while an agent needs you.
struct Sky: View {
    var needsYou = false
    /// With words all the way down it.
    var deep = false
    /// Where it's at its lightest, however tall what it fills is.
    var foot: CGFloat = 205
    @Environment(\.boopColor) private var color
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            Self.fall(Tone.skyTop.color(color, scheme), (deep ? Tone.skyDeep : .skyFoot).color(color, scheme), foot)
            if needsYou { Self.fall(Color(hex: Palette.amberSkyTop), Color(hex: Palette.amberSkyFoot), foot).transition(.opacity) }
        }
        .animation(.boopSettle, value: needsYou)
    }

    private static func fall(_ top: Color, _ bottom: Color, _ foot: CGFloat) -> some View {
        GeometryReader { g in
            LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: foot / max(1, g.size.height)))
        }
    }
}
