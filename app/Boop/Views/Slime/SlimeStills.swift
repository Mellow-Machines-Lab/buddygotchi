import AppKit
import BoopKit
import SwiftUI

/// Still pictures of Boop, each a quiet board on a frozen clock in one
/// `state`, cut free of the glass, props and all: for the small Boops that
/// show a look rather than Boop itself. One page draws them
/// all, one after another, and goes; each picture is kept for the app's
/// lifetime.
@MainActor
final class SlimeStills: ObservableObject {
    static let shared = SlimeStills()

    /// By the state's message.
    @Published private(set) var cuts: [String: NSImage?] = [:]
    private var waiting: [BoardState] = []
    private var page: BoardPage?
    /// The times in a row its page failed.
    private var failures = 0
    private static let tries = 3

    func cut(_ look: SmallBoop, _ color: Int) -> NSImage? { cuts[line(look, color)] ?? nil }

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
        let lines = Set(cuts.keys).union(waiting.map(\.jsonLine))
        waiting += snapshots.filter { !lines.contains($0.jsonLine) }
        guard page == nil, !waiting.isEmpty else { return }
        let page = BoardPage(.free)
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
            Task {
                // Every pixel of it is looked at: not on the main thread.
                let cut = await picture.cutOut()
                guard self.page === page else { return }
                self.waiting.removeFirst()
                self.failures = 0
                self.cuts[snapshot.jsonLine] = .some(cut)
                self.next()
            }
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
    /// Boop and what it holds, on nothing, no larger than they are.
    func cutOut() async -> NSImage? {
        let picture = self
        let cut = await Task.detached(priority: .userInitiated) {
            picture.pixels.withUnsafeBytes { Self.bounds($0, width: picture.image.width, height: picture.image.height) }
                .flatMap { picture.image.cropping(to: $0) }
        }.value
        return cut.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
    }

    /// The part of a cut picture with anything in it, in pixels.
    private static func bounds(_ rgba: UnsafeRawBufferPointer, width: Int, height: Int) -> CGRect? {
        var (left, top, right, bottom) = (width, height, -1, -1)
        for y in 0..<height {
            for x in 0..<width where rgba[(y * width + x) * 4 + 3] >= 34 {
                left = min(left, x); right = max(right, x)
                top = min(top, y); bottom = max(bottom, y)
            }
        }
        return right < 0 ? nil : CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1)
    }

}

/// A look the Mac draws small, in the person's colour: a face the board
/// has, and what it's at.
struct SmallBoop: Hashable {
    var doing = "idle"
    /// At its desk, what it's at there.
    var act: Act?
    var mood: String

    static let awake = SmallBoop(mood: "happy"), happy = SmallBoop(mood: "excited"), asking = SmallBoop(mood: "curious")
    static let asleep = SmallBoop(doing: "asleep", mood: "calm")
    /// At its desk: at the keys with its eyes on them, or calm at the rest.
    static let desks = Act.allCases.map { desk($0) }
    static func desk(_ act: Act?) -> SmallBoop { SmallBoop(doing: "working", act: act ?? .typing, mood: act == nil || act == .typing ? "focused" : "calm") }

    func snapshot(color: Int) -> BoardState {
        BoardState(doing: doing, activity: act?.rawValue, mood: mood, attn: nil, working: doing == "working" ? 1 : 0, vol: 6, color: color)
    }
}

extension SmallBoop {
    /// Draws every look your agents can have, in Boop's colour, before a
    /// page needs one.
    @MainActor static func warm(_ color: Int) {
        SlimeStills.shared.want((desks + [.awake, .asking, .asleep]).map { $0.snapshot(color: color) })
    }

    /// The look an agent has: asking while it needs you, asleep while it
    /// rests, and as its finish went while that is news. `atDesk`, one at
    /// work is at its desk, doing it; with no room for a desk, it's awake.
    init(_ session: SessionSummary, finished: Bool = false, atDesk: Bool = false, now: Date = Date()) {
        guard !session.wantsSignIn else { self = .asking; return }
        self = switch session.status {
        case .waiting: .asking
        case .working: atDesk ? .desk(session.act) : .awake
        case .idle: finished || !session.isResting(at: now) ? Self.finished(session.finish?.how, news: finished) : .asleep
        }
    }

    /// Proud of what it did while that's news, sad at what broke, asleep with
    /// nothing left to work with: as its words are, until it rests.
    private static func finished(_ how: SessionSummary.Finish.How?, news: Bool) -> SmallBoop {
        switch how {
        case .failed?: SmallBoop(mood: "sad")
        case .limit?, .signedOut?: .asleep
        default: news ? SmallBoop(mood: "proud") : .awake
        }
    }
}

/// A still Boop on nothing, `width` wide, in one of its small looks.
struct CutBoop: View {
    var look: SmallBoop
    var color: Int
    var width: CGFloat
    /// With this, it fits in that much too, on its foot.
    var height: CGFloat?
    @ObservedObject private var stills = SlimeStills.shared

    var body: some View {
        let image = stills.cut(look, color)
        Group {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFit().transition(.opacity)
            } else if SlimeFeed.canShow {
                Color.clear.aspectRatio(1.25, contentMode: .fit)
            } else {
                BoopFace(mood: look == .asleep ? .asleep : look == .asking ? .needsYou : .idle, size: min(width * 0.8, height ?? .infinity))
            }
        }
        .frame(width: width, height: height, alignment: .bottom)
        .animation(.easeOut(duration: SlimeFaceView.fadeIn), value: image != nil)
        .onAppear { stills.want([look.snapshot(color: color)]) }
        .onChange(of: look) { stills.want([look.snapshot(color: color)]) }
        .onChange(of: color) { stills.want([look.snapshot(color: color)]) }
        .accessibilityHidden(true)
    }
}
