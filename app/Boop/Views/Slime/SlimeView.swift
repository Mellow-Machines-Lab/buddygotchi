import AppKit
import BoopKit
import SwiftUI

/// Boop's picture in a view, on nothing. A card in its hands or the list
/// over it shows the board's whole screen, since a part of one says
/// nothing. Clear until the first picture.
final class SlimeFaceView: NSView {
    private var picture: BoardPage.Picture?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        // As big as fits and centred, glass beside it: never cut. Shrunk
        // through halves, so no pixels are skipped as the slime moves.
        layer?.contentsGravity = .resizeAspect
        layer?.minificationFilter = .trilinear
        layer?.opacity = 0
    }

    required init?(coder: NSCoder) { fatalError("not from a nib") }

    /// Where your mouse is on the board's panel, or lifted, for a Boop
    /// that feels it. With none, clicks are the tile's, not the picture's.
    var touch: ((CGPoint?) -> Void)?

    // MARK: The mouse, a finger on it

    /// Boop itself feels it, and what it's at: the rest is the window's.
    override func hitTest(_ point: NSPoint) -> NSView? {
        touch != nil && isBoop(at: convert(point, from: superview)) ? self : nil
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { touch?(onPanel(convert(event.locationInWindow, from: nil))) }
    override func mouseDragged(with event: NSEvent) { touch?(onPanel(convert(event.locationInWindow, from: nil))) }
    override func mouseUp(with event: NSEvent) { touch?(nil) }

    /// A place in the view as one on the board's panel, 0 to 1 across and
    /// down it. A finger past the panel's edge is on it.
    private func onPanel(_ p: NSPoint) -> CGPoint {
        guard let picture, bounds.width > 0, bounds.height > 0 else { return .zero }
        let part = shows
        let size = CGSize(width: CGFloat(picture.image.width) * part.width, height: CGFloat(picture.image.height) * part.height)
        let k = min(bounds.width / size.width, bounds.height / size.height)
        let x = (p.x - bounds.midX) / (size.width * k) + 0.5, down = 0.5 - (p.y - bounds.midY) / (size.height * k)
        return CGPoint(x: min(max(x, 0), 1), y: min(max(down, 0), 1) * part.height)
    }

    /// The picture has something at a place in the view: over clear glass
    /// there's nothing to feel.
    private func isBoop(at p: NSPoint) -> Bool {
        guard let picture, bounds.contains(p) else { return false }
        let at = onPanel(p), w = picture.image.width, h = picture.image.height
        let i = (min(Int(at.y * CGFloat(h)), h - 1) * w + min(Int(at.x * CGFloat(w)), w - 1)) * 4 + 3
        return picture.pixels[picture.pixels.startIndex + i] > 100
    }

    /// It has a picture up, and what part of it shows, from 0 to 1.
    var isDrawn: Bool { picture != nil }
    var shows: CGRect { layer?.contentsRect ?? .zero }

    /// `fades`: the first picture there is, which comes in over the glass.
    func show(_ picture: BoardPage.Picture, fades: Bool) {
        let first = self.picture == nil
        self.picture = picture
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.contents = picture.surface ?? picture.image
        lay()
        if first {
            layer?.opacity = 1
            if fades, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = 0
                fade.duration = Self.fadeIn
                fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
                layer?.add(fade, forKey: "fade")
            }
        }
        CATransaction.commit()
    }

    /// How long it takes to fade in once it has drawn.
    static let fadeIn: TimeInterval = 0.25

    private func lay() {
        guard let picture else { return }
        layer?.contentsRect = picture.alone ? Self.stage(of: picture) : CGRect(x: 0, y: 0, width: 1, height: 1)
    }

    /// The panel's pixels a view shows: all the rows over the
    /// board's lane, from side to side, so a hop and what's at its desk are whole.
    static let stage = CGSize(width: 502, height: 328)
    private static func stage(of picture: BoardPage.Picture) -> CGRect {
        // A Mac layer counts its picture's rows from the bottom.
        let height = min(1, stage.height / Double(max(picture.image.height, 1)))
        return CGRect(x: 0, y: 1 - height, width: 1, height: height)
    }
}

/// A place for the feed's Boop.
struct SlimeView: NSViewRepresentable {
    let feed: SlimeFeed
    let snapshot: BoardState
    let visible: Bool
    /// The mood it has on, whatever its board shows.
    var mood: String?
    /// It feels your mouse as the board feels a finger.
    var feels = false

    func makeNSView(context: Context) -> SlimeFaceView {
        let view = SlimeFaceView()
        feed.add(view)
        return view
    }
    func updateNSView(_ view: SlimeFaceView, context: Context) {
        view.touch = feels ? { [weak feed] in feed?.touch($0) } : nil
        feed.update(snapshot, mood: mood, visible: visible, from: view)
    }
    func makeCoordinator() -> SlimeFeed { feed }
    static func dismantleNSView(_ view: SlimeFaceView, coordinator: SlimeFeed) { coordinator.remove(view) }
}

/// The face tile's one shape, the slime's and the still face's: corners a
/// little over a quarter of its side, continuous, as the board's glass.
struct TileShape: InsettableShape {
    let side: CGFloat
    var inset: CGFloat = 0
    func path(in rect: CGRect) -> Path {
        RoundedRectangle(cornerRadius: max(0, side * 0.27 - inset), style: .continuous).path(in: rect.insetBy(dx: inset, dy: inset))
    }
    func inset(by amount: CGFloat) -> TileShape {
        var shape = self
        shape.inset += amount
        return shape
    }
}

/// The tile's edge, so the black glass has one on dark paper too: a
/// hairline, amber and heavier while something needs you.
struct TileEdge: View {
    let side: CGFloat
    let needsYou: Bool
    var body: some View {
        TileShape(side: side)
            .strokeBorder(needsYou ? Theme.amberSignal : Theme.hairlineStrong, lineWidth: needsYou ? max(1.5, side * 0.04) : 1)
            .animation(.boopSettle, value: needsYou)
    }
}
