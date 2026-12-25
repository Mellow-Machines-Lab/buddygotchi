import AppKit
import BoopKit
import SwiftUI

/// The World tab's globe: which way it's turned. One for the app, so it
/// stays as you left it.
@MainActor
final class GlobeState: ObservableObject {
    /// Where it's looked at from.
    @Published private(set) var eye = Globe.eye(over: Globe.spot(offset: 0, id: ""))
    /// It moves, so it's drawn at half the size it rests at.
    @Published private(set) var turning = false
    /// Whose Boop is picked out: by itself, since a turn changes the rest
    /// on every frame, and the list's rows show only this.
    let pointing = Pointing()
    @MainActor final class Pointing: ObservableObject { @Published var id: String? }
    private var turned: Globe.Spot?
    private var turn: Task<Void, Never>?

    /// Turns to look over `spot`, or is there at once.
    func look(over spot: Globe.Spot, gently: Bool) {
        let to = Globe.eye(over: spot)
        guard to != turned else { return }
        turned = to
        turn?.cancel()
        guard gently, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return settle(at: to) }
        let from = eye, seconds = 0.45 + abs(Globe.way(from, to)) * 0.004, start = Date()
        turning = true
        turn = Task { [weak self] in
            while !Task.isCancelled {
                let part = Date().timeIntervalSince(start) / seconds
                guard part < 1 else { break }
                self?.eye = Globe.turn(from, to: to, part: part)
                try? await Task.sleep(for: .milliseconds(16))
            }
            if !Task.isCancelled { self?.settle(at: to) }
        }
    }

    private func settle(at spot: Globe.Spot) { (eye, turning) = (spot, false) }

    /// A drag turns it by hand, from where it was when the drag began.
    func drag(from start: Globe.Spot, by moved: CGSize, radius: CGFloat) {
        turn?.cancel()
        (turned, turning) = (nil, true)
        eye = Globe.Spot(start.lon - moved.width * 60 / radius, max(-60, min(70, start.lat + moved.height * 60 / radius)))
    }

    func dropped() { turning = false }
}

/// A Boop on the globe.
struct GlobeBoop: Identifiable, Equatable {
    let id: String
    let name: String
    let color: Int
    let asleep: Bool
    let spot: Globe.Spot
    private let offset: Int

    /// Where it is, once its clock is known.
    init?(id: String, name: String, color: Int, activity: World.Activity, offset: Int?) {
        guard let offset else { return nil }
        (self.id, self.name, self.color, self.offset, asleep) = (id, name, color, offset, activity == .asleep)
        spot = Globe.spot(offset: offset, id: id)
    }

    /// Its clock, as its label says it.
    var time: String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.timeZone = TimeZone(secondsFromGMT: offset * 60) ?? .current
        return Date().formatted(style)
    }
}

/// The globe's picture, drawn again only when it turns or a few minutes
/// pass. Turning, it's drawn at once, at half the size; at rest, sharp and
/// off the main thread, and kept, with the small one up until it comes.
struct GlobePicture: View {
    let size: CGSize
    let frame: Globe.Frame
    let eye: Globe.Spot
    var turning = false
    var bright = 1.0
    @Environment(\.displayScale) private var scale
    @ObservedObject private var drawn = GlobePictures.shared

    var body: some View {
        Ticking(.periodic(from: .now, by: GlobePictures.every)) { date in
            let look = GlobePictures.Look(size: size, scale: max(2, scale), frame: frame, eye: eye, at: date, bright: bright)
            Group {
                if !turning, let image = drawn.kept[look] ?? (drawn.waits ? look.draw() : nil) {
                    Image(decorative: image, scale: look.scale).resizable()
                } else if let image = look.small.draw() {
                    Image(decorative: image, scale: 1).resizable()
                }
            }
            .onAppear { if !turning { drawn.want(look) } }
            .onChange(of: turning ? nil : look) { if !turning { drawn.want(look) } }
        }
        .frame(width: size.width, height: size.height)
    }
}

/// The globe's sharp pictures, the last few, so a page opened again has its
/// picture at once.
@MainActor
final class GlobePictures: ObservableObject {
    static let shared = GlobePictures()
    /// The sun moves this often, in seconds.
    nonisolated static let every: TimeInterval = 300

    /// All that a picture shows.
    struct Look: Hashable, Sendable {
        var size: CGSize, scale: CGFloat, bright: Double
        var middle: CGPoint, radius: CGFloat
        var lon: Double, lat: Double
        /// Which few minutes the sun is at.
        var tick: Int

        init(size: CGSize, scale: CGFloat, frame: Globe.Frame, eye: Globe.Spot, at date: Date, bright: Double) {
            (self.size, self.scale, self.bright, middle, radius) = (size, scale, bright, frame.middle, frame.radius)
            (lon, lat, tick) = (eye.lon, eye.lat, Int(date.timeIntervalSince1970 / GlobePictures.every))
        }

        var small: Look { var look = self; look.scale = 1; return look }

        func draw() -> CGImage? {
            Globe.image(size, scale: scale, frame: .init(middle: middle, radius: radius), eye: .init(lon, lat),
                        sun: Globe.sun(at: Date(timeIntervalSince1970: Double(tick) * GlobePictures.every)), bright: bright)
        }
    }

    @Published private(set) var kept: [Look: CGImage] = [:]
    /// A page is drawn once, whole (`Snapshots`): each waits for its picture.
    var waits = false
    private var order: [Look] = []
    private var drawing: Set<Look> = []
    private static let most = 4

    func want(_ look: Look) {
        guard kept[look] == nil, drawing.insert(look).inserted else { return }
        Task {
            let image = await Task.detached(priority: .userInitiated) { look.draw() }.value
            drawing.remove(look)
            guard let image else { return }
            order.append(look)
            var next = kept
            next[look] = image
            if order.count > Self.most { next[order.removeFirst()] = nil }
            kept = next
        }
    }
}

/// The globe with everyone on it. Drag to turn it, point at a Boop for its
/// name, click one for its page.
struct GlobeView: View {
    @ObservedObject var globe: GlobeState
    @ObservedObject private var pointing: GlobeState.Pointing
    let boops: [GlobeBoop]
    /// Whose name shows with nobody pointed at: you.
    let me: String?
    let size: CGSize
    let offline: Bool
    /// Who a wave of yours is on its way to.
    let wave: String?
    let open: (String) -> Void
    @ViewState private var held: Globe.Spot?

    static let frame = Globe.Frame(middle: CGPoint(x: 180, y: 178), radius: 134)

    init(globe: GlobeState, boops: [GlobeBoop], me: String?, size: CGSize, offline: Bool, wave: String?, open: @escaping (String) -> Void) {
        (self.globe, pointing, self.boops, self.me, self.size) = (globe, globe.pointing, boops, me, size)
        (self.offline, self.wave, self.open) = (offline, wave, open)
    }

    var body: some View {
        let up = pointing.id ?? me
        ZStack(alignment: .topLeading) {
            GlobePicture(size: size, frame: Self.frame, eye: globe.eye, turning: globe.turning, bright: offline ? 0.55 : 1)
            if let wave, let me, let from = spot(me), let to = spot(wave) {
                Path { $0.addLines(Globe.arc(from, to, from: globe.eye, in: Self.frame)) }
                    .stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [0.5, 7]))
                    .transition(.opacity)
            }
            // Those behind it aren't drawn.
            ForEach(boops.filter { Globe.place($0.spot, from: globe.eye, in: Self.frame).facing > 0.1 }) { boop in
                let (at, facing) = Globe.place(boop.spot, from: globe.eye, in: Self.frame)
                let seen = max(0, min(1, (facing - 0.1) / 0.16)), picked = boop.id == up
                GlobeFace(boop: boop, picked: picked)
                    .scaleEffect(0.72 + 0.28 * max(0, facing))
                    .rotationEffect(.degrees((at.x - Self.frame.middle.x) / Self.frame.radius * 16))
                    .overlay(alignment: .top) {
                        if picked, seen > 0.5 { GlobeLabel(name: boop.name, sub: boop.time).offset(y: 39) }
                    }
                    .position(at)
                    .opacity(seen * (offline ? 0.75 : 1))
                    .zIndex(picked ? 50 : facing)
                    .allowsHitTesting(seen > 0.5)
                    .onHover { if held == nil { pointing.id = $0 ? boop.id : nil } }
                    .onTapGesture { open(boop.id) }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(boop.name), \(boop.time)")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHidden(seen <= 0.5)
                    .transition(.identity)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 3)
            .onChanged { drag in
                let start = held ?? globe.eye
                held = start
                globe.drag(from: start, by: drag.translation, radius: Self.frame.radius)
            }
            .onEnded { _ in held = nil; globe.dropped() })
        .animation(.boopSettle, value: up)
    }

    private func spot(_ id: String) -> Globe.Spot? { boops.first { $0.id == id }?.spot }
}

private struct GlobeFace: View {
    let boop: GlobeBoop
    let picked: Bool

    var body: some View {
        LitBoop(look: boop.asleep ? .asleep : .happy, color: boop.color, light: AppModel.ownLight(boop.color), width: picked ? 48 : 29, strength: 0.8)
    }
}

/// "**Mochi** 4:40 pm", on a black pill.
struct GlobeLabel: View {
    let name: String
    var sub: String?

    var body: some View {
        (Text(name).fontWeight(.bold) + Text(sub.map { "  \($0)" } ?? "").fontWeight(.regular).foregroundStyle(Theme.nightSoft))
            .font(.deskSub).foregroundStyle(.white)
            .fixedSize()
            .padding(.horizontal, 12).frame(height: 26)
            .background(Theme.night.opacity(0.94), in: Capsule())
    }
}
