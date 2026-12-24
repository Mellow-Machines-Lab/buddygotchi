import AppKit
import BoopKit
import SwiftUI

/// Boop's picture in a view: its board's whole screen, or, `zoomed`, the
/// slime alone, for a tile too small for the rest. A card in its hands or
/// the list over it shows the whole screen in any tile, since a part of
/// one says nothing. Clear on its glass until the first picture.
final class SlimeFaceView: NSView {
    var zoomed = false { didSet { if zoomed != oldValue { lay() } } }
    /// On nothing: the glass is clear, and Boop stands on whatever is behind.
    var free = false
    private var picture: BoardPage.Picture?
    private var crop = SlimeCrop()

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

    /// Clicks are the tile's, not the picture's.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// It has a picture up, and what part of it shows, from 0 to 1.
    var isDrawn: Bool { picture != nil }
    var shows: CGRect { layer?.contentsRect ?? .zero }

    /// `fades`: the first picture there is, which comes in over the glass.
    func show(_ picture: BoardPage.Picture, clear: CGImage?, _ crop: SlimeCrop, fades: Bool) {
        let first = self.picture == nil
        self.picture = picture
        self.crop = crop
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.contents = free ? clear ?? picture.image : picture.image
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
        layer?.contentsRect = free && picture.alone ? Self.stage(of: picture, crop) : Self.part(of: picture, crop, zoomed: zoomed)
    }

    /// The panel's pixels a free Boop's view shows: as wide as the board's
    /// screen, about the slime wherever it stands, so what's beside it at
    /// its desk is there too. Past the picture's edge there's nothing.
    static let stage = (width: 502.0, top: 48.0, height: 300.0)
    static func stage(of picture: BoardPage.Picture, _ crop: SlimeCrop) -> CGRect {
        let w = Double(max(picture.image.width, 1)), h = Double(max(picture.image.height, 1))
        let left = crop.x + SlimeCrop.size.width / 2 - stage.width / 2
        return CGRect(x: left / w, y: stage.top / h, width: stage.width / w, height: stage.height / h)
    }

    static func part(of picture: BoardPage.Picture, _ crop: SlimeCrop, zoomed: Bool) -> CGRect {
        guard zoomed, picture.alone else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
        let part = crop.part(width: picture.image.width, height: picture.image.height)
        return CGRect(x: part.x, y: part.y, width: part.width, height: part.height)
    }
}

/// A place for the feed's Boop.
struct SlimeView: NSViewRepresentable {
    let feed: SlimeFeed
    let snapshot: BoardState
    let visible: Bool
    let zoomed: Bool
    var free = false

    func makeNSView(context: Context) -> SlimeFaceView {
        let view = SlimeFaceView()
        view.zoomed = zoomed
        view.free = free
        feed.add(view)
        return view
    }
    func updateNSView(_ view: SlimeFaceView, context: Context) {
        view.zoomed = zoomed
        feed.update(snapshot, visible: visible, from: view)
    }
    func makeCoordinator() -> SlimeFeed { feed }
    static func dismantleNSView(_ view: SlimeFaceView, coordinator: SlimeFeed) { coordinator.remove(view) }
}

struct SlimeFace: View {
    let feed: SlimeFeed
    let snapshot: BoardState
    let live: Bool
    let size: CGFloat
    /// Taller or shorter than `size`, for a tile that isn't square: a 4:3
    /// one shows the board's whole screen, which a square one crops a little.
    var height: CGFloat?
    @Environment(\.stillMotion) private var still

    /// Below this many points the board's whole screen leaves the slime a
    /// smudge, so the tile shows the slime alone (the popover's 46 pt one);
    /// onboarding's, all larger, show the whole screen.
    static let zoomBelow: CGFloat = 80
    var zoomed: Bool { min(size, height ?? size) < Self.zoomBelow }

    var body: some View {
        Group {
            if still, let image = feed.stillImage {
                // As tall as the tile, as the board's screen is drawn.
                let tall = height ?? size
                Image(nsImage: image).resizable().frame(width: tall * image.size.width / max(image.size.height, 1), height: tall)
            } else {
                SlimeView(feed: feed, snapshot: snapshot, visible: live && !still, zoomed: zoomed)
            }
        }
        .frame(width: size, height: height ?? size)
        .background(Theme.glass)
        .clipShape(TileShape(side: min(size, height ?? size)))
        .overlay(TileEdge(side: min(size, height ?? size), needsYou: false))
        .accessibilityLabel("Boop, \(snapshot.mood), \(snapshot.visual)")
    }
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
