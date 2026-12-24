import AppKit
import BoopKit
import SwiftUI

/// Still pictures of Boop, each a quiet board on a frozen clock in one
/// `state`, zoomed on the slime: for tiles that show a look rather than
/// Boop itself, such as onboarding's legend of moods. One page draws them
/// all, one after another, and goes; each picture is kept for the app's
/// lifetime.
@MainActor
final class SlimeStills: ObservableObject {
    static let shared = SlimeStills()

    /// By the state's message.
    @Published private(set) var images: [String: NSImage] = [:]
    /// The same pictures cut free of the glass (`SlimeCut`), props and all.
    @Published private(set) var cuts: [String: NSImage] = [:]
    private var waiting: [BoardState] = []
    private var page: BoardPage?
    /// The times in a row its page failed.
    private var failures = 0
    private static let tries = 3

    /// The largest tile's size, in points.
    static let side: CGFloat = 84

    func image(_ snapshot: BoardState) -> NSImage? { images[snapshot.jsonLine] }
    func cut(_ look: SmallBoop, _ color: Int) -> NSImage? { cuts[line(look, color)] }

    /// Each small look's message, made once: they're drawn over and over.
    private var lines: [SmallBoop: [Int: String]] = [:]
    private func line(_ look: SmallBoop, _ color: Int) -> String {
        if let line = lines[look]?[color] { return line }
        let line = look.snapshot(color: color).jsonLine
        lines[look, default: [:]][color] = line
        return line
    }

    /// Draws `snapshots` that aren't drawn or waiting, in a build that can.
    func want(_ snapshots: [BoardState]) {
        guard SlimeFeed.canShow else { return }
        let lines = Set(images.keys).union(waiting.map(\.jsonLine))
        waiting += snapshots.filter { !lines.contains($0.jsonLine) }
        guard page == nil, !waiting.isEmpty else { return }
        let page = BoardPage(.quiet)
        self.page = page
        page.onLost = { [weak self] in self?.close() }
        page.onMessage = { [weak self] message in
            if message["ready"] != nil { self?.next() } else if message["failed"] != nil { self?.close() }
        }
    }

    private func next() {
        guard let page, let snapshot = waiting.first else { return close() }
        page.still(snapshot) { [weak self] result in
            guard let self else { return }
            guard case .success(let (picture, _)) = result else { return self.close() }
            self.waiting.removeFirst()
            self.failures = 0
            self.images[snapshot.jsonLine] = picture.still(zoomed: true)
            self.cuts[snapshot.jsonLine] = picture.cutOut()
            self.next()
        }
    }

    /// Done, or the page failed: then another draws what's left, a few times.
    private func close() {
        page?.close()
        page = nil
        guard !waiting.isEmpty else { return }
        failures += 1
        guard failures < Self.tries else { return waiting = [] }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            self?.want([])
        }
    }
}

extension BoardPage {
    /// A quiet page's board as a scenario's shot draws it in `snapshot`, and
    /// what it says it shows.
    func still(_ snapshot: BoardState, then: @escaping (Result<(Picture, says: [String: Any]), Error>) -> Void) {
        var drawn: Picture?
        onPicture = { drawn = $0 }
        run("return await window.boop.snapshot(line)", ["line": snapshot.jsonLine]) { result in
            then(result.flatMap { said in
                // Its picture is on its way before it answers.
                drawn.map { .success(($0, said as? [String: Any] ?? [:])) } ?? .failure(URLError(.zeroByteResource))
            })
        }
    }
}

extension BoardPage.Picture {
    /// The panel's rows Boop itself is drawn in: under the top line's words.
    static let boopFrom = 52

    /// The picture with its glass clear, as it's drawn, or without
    /// the board's top line. Its bytes are the picture's own size.
    func clear(noTopLine: Bool) -> CGImage? {
        let width = image.width, height = image.height
        var bytes = pixels
        let from = noTopLine ? min(Self.boopFrom, height) : 0
        bytes.withUnsafeMutableBytes { raw in
            if from > 0 { raw.baseAddress?.initializeMemory(as: UInt8.self, repeating: 0, count: from * width * 4) }
            SlimeCut.clear(UnsafeMutableRawBufferPointer(rebasing: raw[(from * width * 4)...]), width: width, height: height - from)
        }
        return CGImage.rgba(bytes, width: width, height: height)
    }

    /// Boop and what it holds, on nothing, no larger than they are.
    func cutOut() -> NSImage? {
        guard let clear = clear(noTopLine: true), let data = clear.dataProvider?.data as Data?,
              let box = data.withUnsafeBytes({ SlimeCut.bounds($0, width: clear.width, height: clear.height) }),
              let cut = clear.cropping(to: CGRect(x: box.x, y: box.y, width: box.width, height: box.height)) else { return nil }
        return NSImage(cgImage: cut, size: NSSize(width: cut.width, height: cut.height))
    }

    /// The picture as an image: the whole screen, or the slime alone.
    func still(zoomed: Bool) -> NSImage {
        var crop = SlimeCrop()
        pixels.withUnsafeBytes { crop.follow($0, width: image.width, height: image.height, jump: true) }
        let part = SlimeFaceView.part(of: self, crop, zoomed: zoomed)
        let whole = CGSize(width: image.width, height: image.height)
        let cut = image.cropping(to: CGRect(x: part.minX * whole.width, y: part.minY * whole.height,
                                            width: part.width * whole.width, height: part.height * whole.height).integral) ?? image
        return NSImage(cgImage: cut, size: NSSize(width: cut.width, height: cut.height))
    }
}

/// One mood as a still tile: the slime's picture where the build
/// can draw it, else the still face.
struct MoodTile: View {
    var mood: String
    var size: CGFloat
    @ObservedObject private var stills = SlimeStills.shared

    static func snapshot(_ mood: String) -> BoardState {
        BoardState(doing: "idle", mood: mood, attn: nil, working: 0, vol: 0)
    }

    var body: some View {
        if SlimeFeed.canShow {
            let snapshot = Self.snapshot(mood)
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.27, style: .continuous).fill(Theme.glass)
                if let image = stills.image(snapshot) {
                    Image(nsImage: image).resizable().interpolation(.high).scaledToFit().transition(.opacity)
                }
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.27, style: .continuous))
            .animation(.easeOut(duration: SlimeFaceView.fadeIn), value: stills.image(snapshot) != nil)
            .onAppear { stills.want([snapshot]) }
            .accessibilityHidden(true)
        } else {
            BoopFace(mood: .idle, size: size)
        }
    }
}

/// A look the Mac draws small, in the person's colour: a face the board
/// has, and what it's at.
struct SmallBoop: Hashable {
    var doing = "idle"
    var mood: String

    static let awake = SmallBoop(mood: "happy"), happy = SmallBoop(mood: "excited"), asking = SmallBoop(mood: "curious")
    static let asleep = SmallBoop(doing: "asleep", mood: "calm")

    func snapshot(color: Int) -> BoardState {
        BoardState(doing: doing, mood: mood, attn: nil, working: 0, vol: 6, color: color)
    }
}

extension SmallBoop {
    /// The look an agent has: asking while it needs you, asleep while it
    /// rests, and happy while its finish is news.
    init(_ session: SessionSummary, finished: Bool = false, now: Date = Date()) {
        self = switch session.status {
        case .waiting: .asking
        case .working: .awake
        case .idle: finished ? .happy : session.isResting(at: now) ? .asleep : .awake
        }
    }
}

/// A still Boop on nothing, `width` wide, in one of its small looks.
struct CutBoop: View {
    var look: SmallBoop
    var color: Int
    var width: CGFloat
    @ObservedObject private var stills = SlimeStills.shared

    var body: some View {
        let image = stills.cut(look, color)
        Group {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFit().transition(.opacity)
            } else if SlimeFeed.canShow {
                Color.clear.aspectRatio(1.25, contentMode: .fit)
            } else {
                BoopFace(mood: look == .asleep ? .asleep : look == .asking ? .needsYou : .idle, size: width * 0.8)
            }
        }
        .frame(width: width)
        .animation(.easeOut(duration: SlimeFaceView.fadeIn), value: image != nil)
        .onAppear { stills.want([look.snapshot(color: color)]) }
        .onChange(of: look) { stills.want([look.snapshot(color: color)]) }
        .onChange(of: color) { stills.want([look.snapshot(color: color)]) }
        .accessibilityHidden(true)
    }
}
