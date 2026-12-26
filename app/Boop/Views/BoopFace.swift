import BoopKit
import SwiftUI

/// Which look the little face shows. The Mac never plays Boop's reactions;
/// this is just enough of its board's face to stand in for it.
enum FaceMood: Hashable {
    case asleep, idle, working, needsYou
    /// Boop is starting, before its first status: eyes open, faint, so it
    /// never passes for napping.
    case waking
    /// Boop couldn't start: crossed eyes, so it never passes
    /// for napping.
    case stopped

    init(_ status: Runtime.Status?) {
        guard let status else {
            self = .waking
            return
        }
        let s = status.snapshot
        if s.attn != nil {
            self = .needsYou
        } else {
            switch s.doing {
            case "working": self = .working
            case "idle": self = .idle
            default: self = .asleep
            }
        }
    }
}

/// Boop's face on a small black-glass tile, for a pack with no mirror of
/// the board: two eyes, at rest, for Boop's look. They blink now
/// and then, and cross-fade into new ones when the look changes.
struct BoopFace: View {
    var mood: FaceMood
    var size: CGFloat

    @ViewState private var blink = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.stillMotion) private var still

    /// The board's dissolve between pictures: rig::kFadeMs, on its
    /// smoothstep ease, which this curve is exactly.
    private static let fade = Animation.timingCurve(1.0 / 3, 0, 2.0 / 3, 1, duration: 0.2)

    var body: some View {
        ZStack {
            TileShape(side: size).fill(Theme.glass)
            TileEdge(side: size, needsYou: mood == .needsYou)
            ZStack {
                Canvas { context, canvas in
                    for (path, stroke) in Self.eyes(mood, shut: blink, in: canvas) {
                        if stroke {
                            context.stroke(path, with: .color(Self.eyeInk),
                                           style: StrokeStyle(lineWidth: canvas.width * 0.05, lineCap: .round))
                        } else {
                            context.fill(path, with: .color(mood == .asleep ? Self.eyeInk.opacity(0.7) : Self.eyeInk))
                        }
                    }
                }
                .id(mood)
                .transition(.opacity)
                .blendMode(.plusLighter)
            }
            .compositingGroup()
        }
        .frame(width: size, height: size)
        .animation(reduceMotion ? nil : Self.fade, value: mood)
        // Either motion setting changes the id, so an existing blink
        // loop stops as soon as motion is turned off. A new look restarts
        // it, its first blink seconds away, so none lands mid-fade.
        .task(id: still || reduceMotion ? nil : mood) { await live() }
        .accessibilityHidden(true)
    }

    private static let eyeInk = Color(white: 0.92)

    /// The eyes, in a tile `canvas` wide: crosses when
    /// Boop isn't running, bars asleep or blinking, else two tall eyes.
    /// Each path, and whether it's stroked rather than filled.
    private static func eyes(_ mood: FaceMood, shut: Bool, in canvas: CGSize) -> [(Path, Bool)] {
        let u = canvas.width / 20, top = canvas.height / 2 - 3 * u
        return [3, 11].map { (x: CGFloat) in
            let x = x * u
            if mood == .stopped {
                var cross = Path()
                cross.move(to: CGPoint(x: x, y: top + u))
                cross.addLine(to: CGPoint(x: x + 4 * u, y: top + 5 * u))
                cross.move(to: CGPoint(x: x + 4 * u, y: top + u))
                cross.addLine(to: CGPoint(x: x, y: top + 5 * u))
                return (cross, true)
            }
            // Shut, a bar at the eyes' middle.
            let eye = mood == .asleep || shut ? CGRect(x: x - u, y: top + 2 * u, width: 6 * u, height: 2 * u)
                                              : CGRect(x: x, y: top, width: 4 * u, height: 6 * u)
            return (Path(roundedRect: eye, cornerRadius: min(eye.width, eye.height) / 2), false)
        }
    }

    /// Blinks every few seconds.
    private func live() async {
        guard !reduceMotion, !still, mood != .asleep, mood != .stopped, mood != .waking else {
            blink = false
            return
        }
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(Int.random(in: 2400...5200)))
            if Task.isCancelled { return }
            blink = true
            try? await Task.sleep(for: .milliseconds(180))
            blink = false
        }
    }
}
