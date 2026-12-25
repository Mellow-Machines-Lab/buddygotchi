import AppKit
import BoopKit
import SwiftUI

/// What Boop shows in the menu bar: itself as a flat shape in the bar's own
/// colour, its eyes cut out; and, when there's something to say, the same
/// on a near-black pill with a few words, in amber when an agent needs you.
@MainActor
enum MenuBarIcon {
    /// The shape's own space, and its size in the bar, in points.
    private static let box = CGSize(width: 26, height: 20)
    private static let size = CGSize(width: 22, height: 17)
    /// Its size on the pill.
    private static let pillFace = CGSize(width: 18, height: 14)
    private static let pillHeight: CGFloat = 20
    private static let font: NSFont = {
        let bold = NSFont.systemFont(ofSize: 12, weight: .semibold)
        return bold.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 12) } ?? bold
    }()

    /// The face alone, which takes the bar's colour.
    static func image(_ face: MenuBarFace) -> NSImage {
        let image = NSImage(size: size, flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            draw(face, in: rect, NSColor.black.cgColor, context)
            return true
        }
        image.isTemplate = true
        return image
    }

    /// The pill: the face and `words`, or, with no room for them, the face
    /// alone; `levels` are how loud you've been, for Listening's bars.
    static func image(_ pill: MenuBarPill, words: Bool = true, levels: [Float] = []) -> NSImage {
        var needsYou = false
        if case .needsYou = pill { needsYou = true }
        let ink = needsYou ? NSColor(hex: Palette.amber) : .white
        let text = words && !pill.words.isEmpty ? NSAttributedString(string: pill.words, attributes: [.font: font, .foregroundColor: ink]) : nil
        var extra: CGFloat = 0
        let dots = words ? pill.dots : []
        if !dots.isEmpty { extra = CGFloat(dots.count) * 8 - 3 }
        if words, case .listening = pill { extra = 22 }
        let textSize = text.map { CGSize(width: ceil($0.size().width), height: $0.size().height) } ?? .zero
        let width = 7 + pillFace.width + (text == nil ? 0 : 6 + textSize.width) + (extra > 0 ? 5 + extra : 0) + (text == nil && extra == 0 ? 7 : 9)
        let image = NSImage(size: NSSize(width: width, height: pillHeight), flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            NSColor(hex: Palette.night).setFill()
            NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2).fill()
            draw(pill.face, in: CGRect(origin: CGPoint(x: 7, y: (rect.height - pillFace.height) / 2), size: pillFace), ink.cgColor, context)
            var x = 7 + pillFace.width + 5
            if let text {
                text.draw(at: NSPoint(x: x + 1, y: (rect.height - textSize.height) / 2))
                x += 1 + textSize.width + 5
            }
            for (i, done) in dots.enumerated() {
                NSColor.white.withAlphaComponent(done ? 1 : 0.35).setFill()
                NSBezierPath(ovalIn: NSRect(x: x + CGFloat(i) * 8, y: rect.midY - 2.5, width: 5, height: 5)).fill()
            }
            if words, case .listening = pill {
                NSColor.white.setFill()
                for (i, level) in ([0, 0, 0, 0, 0] + levels).suffix(5).enumerated() {
                    let height = 4 + 8 * CGFloat(level)
                    NSBezierPath(roundedRect: NSRect(x: x + CGFloat(i) * 4.5, y: rect.midY - height / 2, width: 2.5, height: height), xRadius: 1.25, yRadius: 1.25).fill()
                }
            }
            return true
        }
        image.accessibilityDescription = pill == .listening ? "Listening" : pill.words
        return image
    }

    // MARK: The shape

    /// The dome Boop is, flat underneath.
    private static let dome: CGPath = {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 2, y: 12.6))
        p.addCurve(to: CGPoint(x: 13, y: 1.8), control1: CGPoint(x: 2, y: 6.2), control2: CGPoint(x: 6.6, y: 1.8))
        p.addCurve(to: CGPoint(x: 24, y: 12.6), control1: CGPoint(x: 19.4, y: 1.8), control2: CGPoint(x: 24, y: 6.2))
        p.addCurve(to: CGPoint(x: 13, y: 18.2), control1: CGPoint(x: 24, y: 16.6), control2: CGPoint(x: 20.6, y: 18.2))
        p.addCurve(to: CGPoint(x: 2, y: 12.6), control1: CGPoint(x: 5.4, y: 18.2), control2: CGPoint(x: 2, y: 16.6))
        p.closeSubpath()
        return p
    }()

    private static func draw(_ face: MenuBarFace, in rect: CGRect, _ ink: CGColor, _ context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: rect.minX, y: rect.minY)
        context.scaleBy(x: rect.width / box.width, y: rect.height / box.height)
        // On a layer of its own, so its eyes are cut out of it alone.
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        defer { context.endTransparencyLayer() }
        context.setLineCap(.round)
        context.setFillColor(ink)
        context.setStrokeColor(ink)
        guard face != .asleep else {
            // An outline, its eyes shut.
            context.addPath(dome)
            context.setLineWidth(1.8)
            context.strokePath()
            arc(6.8, 10.6, 8.8, 12.6, 10.8, 10.6, context)
            arc(15.2, 10.6, 17.2, 12.6, 19.2, 10.6, context)
            context.strokePath()
            return
        }
        context.addPath(dome)
        context.fillPath()
        context.setBlendMode(.clear)
        context.setLineWidth(1.9)
        switch face {
        case .open, .hushed:
            eye(8.8, 10.6, 1.7, 2.3, context)
            eye(17.2, 10.6, 1.7, 2.3, context)
        case .surprised:
            eye(8.8, 8.2, 1.9, 2.3, context)
            eye(17.2, 8.2, 1.9, 2.3, context)
        case .curious:
            eye(8.4, 11.2, 1.5, 2, context)
            eye(17.4, 9.8, 2.3, 3, context)
        case .glad:
            arc(6.7, 11.6, 8.8, 8.4, 10.9, 11.6, context)
            arc(15.1, 11.6, 17.2, 8.4, 19.3, 11.6, context)
        case .sad:
            line(7, 11.8, 10.6, 10.2, context)
            line(19, 11.8, 15.4, 10.2, context)
        case .crossed:
            for x in [7.2, 15.6] {
                line(x, 9, x + 3.2, 12.2, context)
                line(x + 3.2, 9, x, 12.2, context)
            }
        case .asleep: break
        }
        context.strokePath()
        if face == .hushed {
            line(3, -1, 25, 21, context)
            context.setLineWidth(5.2)
            context.strokePath()
            context.setBlendMode(.normal)
            context.setLineWidth(1.9)
            line(4.4, 1.2, 22.4, 18.8, context)
            context.strokePath()
        }
    }

    private static func eye(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ context: CGContext) {
        context.fillEllipse(in: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2))
    }

    private static func line(_ x: CGFloat, _ y: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ context: CGContext) {
        context.move(to: CGPoint(x: x, y: y))
        context.addLine(to: CGPoint(x: x2, y: y2))
    }

    private static func arc(_ x: CGFloat, _ y: CGFloat, _ cx: CGFloat, _ cy: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ context: CGContext) {
        context.move(to: CGPoint(x: x, y: y))
        context.addQuadCurve(to: CGPoint(x: x2, y: y2), control: CGPoint(x: cx, y: cy))
    }
}
