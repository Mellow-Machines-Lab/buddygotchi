import AgentHooks
import BoopKit
import SwiftUI

/// The stack: a black bar at the screen's edge with a small Boop for each
/// agent, on that agent's light. One that needs you comes out of the bar,
/// larger, and says so; pointing at one says who it is, and a click opens
/// its card. Over six agents, the last place counts the rest.
struct StackView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var state: StackState
    let stack: StackWindow

    /// The bar's width, and a place's height in it: its Boop's own, or a
    /// larger one's that needs you.
    static let bar: CGFloat = 74
    private static let boop: CGFloat = 52, asker: CGFloat = 84
    private static let place: CGFloat = 43, askerPlace: CGFloat = 68, gap: CGFloat = 14, pad: CGFloat = 14

    static func barHeight(_ places: StackPlaces) -> CGFloat {
        let asks = places.shown.filter(\.needsYou).count, rest = places.shown.count - asks
        let count = places.shown.count + (places.more.isEmpty ? 0 : 1)
        return pad * 2 + CGFloat(asks) * askerPlace + CGFloat(rest) * place + (places.more.isEmpty ? 0 : 38) + CGFloat(max(0, count - 1)) * gap
    }

    /// The middle of the place `i`, down from the bar's top.
    static func middle(of i: Int, in places: StackPlaces) -> CGFloat {
        let tall = places.shown.map { $0.needsYou ? askerPlace : place }
        return pad + tall.prefix(i).reduce(0) { $0 + $1 + gap } + tall[i] / 2
    }

    /// The window it needs: the bar and what comes out of it, and beside
    /// that whatever's open. The bar is in the middle of its height.
    static func size(_ state: StackState) -> CGSize {
        let height = barHeight(state.places)
        guard state.isWide else { return CGSize(width: bar + 44, height: height + 48) }
        return CGSize(width: bar + 370, height: height + (state.open == nil ? 160 : 620))
    }

    private var edge: Alignment { state.left ? .leading : .trailing }
    private var sessions: [SessionSummary] { state.places.shown }
    private var asking: Bool { sessions.contains(where: \.needsYou) }

    var body: some View {
        Group {
            if state.peeking { peek } else { barAndPlaces }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: edge)
    }

    // MARK: The bar

    private var barAndPlaces: some View {
        VStack(spacing: Self.gap) {
            ForEach(sessions, id: \.key) { session in
                placeOf(session).zIndex(session.key == state.pointed ? 2 : session.needsYou ? 1 : 0)
            }
            if !state.places.more.isEmpty { moreButton }
        }
        .padding(.vertical, Self.pad)
        .frame(width: Self.bar)
        .background {
            Self.shape(left: state.left, free: state.dragging).fill(Theme.night)
                .shadow(color: .black.opacity(0.28), radius: 10, y: 4)
        }
        .rotationEffect(.degrees(state.dragging ? -4 : 0))
        .offset(x: state.dragging ? (state.left ? 14 : -14) : 0)
        .contentShape(Rectangle())
        // Before its buttons, which would keep a drag that starts on one.
        .highPriorityGesture(DragGesture(minimumDistance: 6, coordinateSpace: .global).onChanged { _ in stack.drag() }.onEnded { _ in stack.drop() })
        .overlay(RightClick { stack.showMenu() })
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Your agents")
    }

    static func shape(left: Bool, free: Bool = false) -> UnevenRoundedRectangle {
        let inner: CGFloat = 26, outer: CGFloat = free ? 26 : 0
        return UnevenRoundedRectangle(topLeadingRadius: left ? outer : inner, bottomLeadingRadius: left ? outer : inner,
                                      bottomTrailingRadius: left ? inner : outer, topTrailingRadius: left ? inner : outer, style: .continuous)
    }

    private func placeOf(_ session: SessionSummary) -> some View {
        let asks = session.needsYou, pointed = state.pointed == session.key
        let finished = model.news.unseen.contains(session.key), popping = state.saying == session.key
        let width = asks ? Self.asker : popping ? 76 : pointed ? 60 : Self.boop
        // The larger ones come out of the bar, away from the edge.
        let out: CGFloat = (asks ? 22 : popping ? 14 : 0) * (state.left ? 1 : -1)
        return Button { pressed(session) } label: {
            LitBoop(look: SmallBoop(session, finished: finished), color: model.color, light: AgentLights.shared.light(session), width: width)
                .overlay(alignment: .bottomTrailing) { if finished, !asks { DoneTick().offset(x: -4, y: 4) } }
                .frame(width: Self.boop, height: asks ? Self.askerPlace : Self.place)
                .offset(x: out)
                // Resting, or while another needs you, it's in the dark.
                .opacity(pointed || asks || popping ? 1 : asking || (session.status == .idle && !finished) ? 0.5 : 1)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(PointedAt { over in
            withAnimation(.boopSettle) {
                if over { state.pointed = session.key } else if state.pointed == session.key { state.pointed = nil }
            }
        })
        .overlay(alignment: Alignment(horizontal: state.left ? .leading : .trailing, vertical: beside(session))) { besideOf(session) }
        .animation(.boopPop, value: width)
        .accessibilityLabel("\(session.title), \(session.doing())")
    }

    /// Something open lines up with its place's top, or its foot low down
    /// the screen; a bubble or a label with its middle.
    private func beside(_ session: SessionSummary) -> VerticalAlignment {
        guard state.open == .card(session.key) else { return .center }
        return state.low ? .bottom : .top
    }

    /// Its card if it's open, else what it says, else its name.
    @ViewBuilder private func besideOf(_ session: SessionSummary) -> some View {
        let away = Self.bar + (session.needsYou ? 34 : 16)
        Group {
            if state.open == .card(session.key) {
                StackCard(model: model, session: session) { withAnimation(.boopSettle) { state.open = nil } }
            } else if state.saying == session.key, state.open == nil {
                StackBubble(model: model, session: session) { model.open(session) }
            } else if state.pointed == session.key, state.open == nil {
                StackLabel(title: session.needsYou ? session.callsYou : session.title, line: session.needsYou ? session.askLine : session.doing(), needsYou: session.needsYou)
            }
        }
        .fixedSize()
        .transition(.opacity.combined(with: .offset(x: state.left ? -10 : 10)))
        .offset(x: (state.left ? 1 : -1) * (away - (Self.bar - Self.boop) / 2))
    }

    private func pressed(_ session: SessionSummary) {
        withAnimation(.boopPop) { state.open = state.open == .card(session.key) ? nil : .card(session.key) }
        model.saw(session)
    }

    private var moreButton: some View {
        let on = state.open == .more
        return Button { withAnimation(.boopPop) { state.open = on ? nil : .more } } label: {
            Text("+\(state.places.more.count)").font(.boop(17, .bold)).foregroundStyle(.white)
                .frame(width: Self.boop, height: 38)
                .background(Color(hex: on ? "#454B5C" : "#2A2E39"), in: Capsule())
        }
        .buttonStyle(.plain)
        .overlay(alignment: Alignment(horizontal: state.left ? .leading : .trailing, vertical: .bottom)) {
            if on {
                StackMore(model: model, sessions: state.places.more) { session in
                    withAnimation(.boopSettle) { state.open = nil }
                    model.open(session)
                }
                .fixedSize()
                .offset(x: (state.left ? 1 : -1) * (Self.bar + 5))
                .transition(.opacity)
            }
        }
        .accessibilityLabel("\(state.places.more.count) more")
    }

    // MARK: In a full-screen app

    /// Who needs you, half in from the edge.
    @ViewBuilder private var peek: some View {
        if let session = sessions.first(where: \.needsYou) {
            // With nowhere to take you, a click puts it off.
            Button { if session.target == nil { model.dismiss(session) } else { model.open(session) } } label: {
                HStack(spacing: 10) {
                    if state.left { peeker(session) }
                    StackLabel(title: session.callsYou, line: session.askLine, needsYou: true)
                    if !state.left { peeker(session) }
                }
            }
            .buttonStyle(.plain)
            .transition(.move(edge: state.left ? .leading : .trailing))
        }
    }

    private func peeker(_ session: SessionSummary) -> some View {
        LitBoop(look: .asking, color: model.color, light: Theme.amber, width: 130)
            .frame(width: 75, alignment: state.left ? .trailing : .leading)
    }
}

/// A finish you haven't looked at yet.
private struct DoneTick: View {
    var body: some View {
        Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(.white)
            .frame(width: 20, height: 20).background(Theme.sageSignal, in: Circle())
            .overlay(Circle().strokeBorder(Theme.night, lineWidth: 2).padding(-1))
            .accessibilityLabel("Done")
    }
}

/// Who it is and what it's at, on black.
private struct StackLabel: View {
    let title: String, line: String
    var needsYou = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.boop(16, .bold)).foregroundStyle(needsYou ? Theme.amber : .white)
            Text(line).font(.deskLine).foregroundStyle(Theme.nightSoft)
        }
        .lineLimit(1)  // cut: a label is a glance; its card has it whole
        .frame(maxWidth: 260, alignment: .leading)
        .fixedSize()
        .padding(.horizontal, Theme.gap).padding(.vertical, 9)
        .background(Theme.night, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// What an agent that needs you, or has just finished, says.
private struct StackBubble: View {
    @ObservedObject var model: AppModel
    let session: SessionSummary
    let open: () -> Void

    var body: some View {
        let asks = session.needsYou, opens = session.target != nil
        VStack(alignment: .leading, spacing: Theme.hair) {
            Text(asks ? session.callsYou : session.news ?? session.title).font(.boop(21, .bold)).foregroundStyle(asks ? Theme.amber : .white)
                .lineLimit(2)  // cut: a thread's long name; whole in .help
                .help(session.title)
            if let line = asks ? session.askLine : session.finish?.said {
                Text(line).font(.deskSub).foregroundStyle(Theme.nightSoft)
                    .lineLimit(2)  // cut: whole in .help
                    .help(line)
            }
            if asks {
                HStack(spacing: Theme.gapSnug) {
                    if opens { Button("Open", action: open).buttonStyle(.desk(.amber)) }
                    Button(opens ? "Not now" : "Dismiss") { model.dismiss(session) }.buttonStyle(.desk(opens ? .glass : .amber))
                }
                .padding(.top, Theme.gapMid)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 20).padding(.vertical, 16)
        .frame(width: 292, alignment: .leading)
        .background(Theme.night, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { if opens { open() } }
    }
}

/// An agent's card: its Boop on its light, what it's at and for how long,
/// and the way there.
private struct StackCard: View {
    @ObservedObject var model: AppModel
    let session: SessionSummary
    let close: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let asks = session.needsYou, light = AgentLights.shared.light(session)
        VStack(spacing: -26) {
            ZStack(alignment: .bottom) {
                Theme.night
                Glow(color: light).frame(width: 290, height: 104).opacity(0.75).offset(y: 4)
                Capsule().fill(Theme.desk).frame(width: 208, height: 6).offset(y: -38)
                CutBoop(look: SmallBoop(session), color: model.color, width: 104).offset(y: -44)
            }
            .frame(height: 150)
            .overlay(alignment: .topTrailing) {
                DeskIconButton(symbol: "xmark", label: "Close", size: 34, act: close).padding(10)
            }
            VStack(alignment: .leading, spacing: 6) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(session.title).font(.boop(20, .bold)).foregroundStyle(Theme.ink)
                    Text(session.standing()).font(.deskLine).foregroundStyle(asks ? Theme.amberInk : Theme.inkSoft)
                }
                if session.status != .idle || session.finish != nil {
                    Text(session.doing()).font(.deskSub).foregroundStyle(Theme.ink)
                }
                Text(session.place).font(.deskLine).foregroundStyle(Theme.inkSoft)
                HStack(spacing: Theme.gapSnug) {
                    if session.target != nil {
                        Button("Open") { close(); model.open(session) }.buttonStyle(.desk(asks ? .amber : .ink))
                    }
                    if asks { Button("Dismiss") { close(); model.dismiss(session) }.buttonStyle(.desk(.soft)) }
                }
                .padding(.top, Theme.gapSnug)
            }
            .lineLimit(3)  // cut: a card's lines are short; the window has them whole
            .fixedSize(horizontal: false, vertical: true)
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.paper, in: UnevenRoundedRectangle(topLeadingRadius: 22, topTrailingRadius: 22, style: .continuous))
        }
        .frame(width: 300)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
    }
}

/// The agents under "+5".
private struct StackMore: View {
    @ObservedObject var model: AppModel
    let sessions: [SessionSummary]
    let open: (SessionSummary) -> Void
    /// The most that fit beside the bar; the window has them all.
    private static let most = 8

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(sessions.prefix(Self.most), id: \.key) { session in
                Button { open(session) } label: {
                    HStack(spacing: Theme.gapMid) {
                        LitBoop(look: SmallBoop(session, finished: model.news.unseen.contains(session.key)), color: model.color,
                                light: AgentLights.shared.light(session), width: 36)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(session.title).font(.boop(15, .bold)).foregroundStyle(.white)
                            Text(session.doing()).font(.deskLine).foregroundStyle(Theme.nightSoft)
                        }
                        .lineLimit(1)  // cut: a list of glances; the window has them whole
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(18)
        .frame(width: 236)
        .background(Theme.night, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}

/// Where the stack would land if you let go of it.
struct StackLanding: View {
    let left: Bool

    var body: some View {
        StackView.shape(left: left).fill(.white.opacity(0.45))
            .overlay(StackView.shape(left: left).stroke(Theme.night.opacity(0.7), style: StrokeStyle(lineWidth: 2, dash: [7, 5])).padding(1))
    }
}

/// Whether the pointer is over it, with any app in front: SwiftUI's own
/// `onHover` waits for the window to be the one in use, which this never is.
struct PointedAt: NSViewRepresentable {
    let tell: @MainActor (Bool) -> Void

    func makeNSView(context: Context) -> Watcher { Watcher() }
    func updateNSView(_ view: Watcher, context: Context) { view.tell = tell }

    final class Watcher: NSView {
        var tell: @MainActor (Bool) -> Void = { _ in }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func mouseEntered(with event: NSEvent) { tell(true) }
        override func mouseExited(with event: NSEvent) { tell(false) }
    }
}

/// A right-click, which SwiftUI has no word for; every other event passes through.
struct RightClick: NSViewRepresentable {
    let act: @MainActor () -> Void

    func makeNSView(context: Context) -> Catcher { Catcher() }
    func updateNSView(_ view: Catcher, context: Context) { view.act = act }

    final class Catcher: NSView {
        var act: @MainActor () -> Void = {}

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let event = NSApp.currentEvent, event.type == .rightMouseDown || event.type == .leftMouseDown && event.modifierFlags.contains(.control) else { return nil }
            return super.hitTest(point)
        }

        override func rightMouseDown(with event: NSEvent) { act() }
        override func mouseDown(with event: NSEvent) { act() }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}
