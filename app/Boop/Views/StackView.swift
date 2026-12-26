import AgentHooks
import BoopKit
import SwiftUI

/// The stack: a slim black bar at the screen's edge with a small Boop for
/// each agent, on that agent's light, and a short name under it, the one Boop follows on a soft shade of its light. Point at
/// the bar and it opens: every full name, and what each is at (`StackOpen`).
/// A click takes you to one. Over six agents, the last place counts the
/// rest. A Boop keeps its place, whatever its agent does (`StackPlaces`). What's said beside the bar is `StackBeside`, in a window of its own.
struct StackView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var state: StackState
    let stack: StackWindow

    /// The bar's width, and opened.
    static let bar: CGFloat = 72, openBar: CGFloat = 284
    /// A place's height: its Boop's, and its name's under it.
    static let place: CGFloat = 45, more: CGFloat = 24, gap: CGFloat = 5, pad: CGFloat = 12
    /// The window's room round the bar: for its shadow, and its lean as
    /// it's dragged. It never changes, whatever you point at.
    private static let room = CGSize(width: 30, height: 40)
    private static let peekSize = CGSize(width: 340, height: 130)

    static func barHeight(_ places: StackPlaces) -> CGFloat {
        let tall = heights(places)
        return pad * 2 + tall.reduce(0, +) + CGFloat(max(0, tall.count - 1)) * gap
    }

    /// Each place's height, "+N"'s last.
    private static func heights(_ places: StackPlaces) -> [CGFloat] {
        places.shown.map { _ in place } + (places.more.isEmpty ? [] : [more])
    }

    /// The middle of the place `i`, down from the bar's top. "+N"'s is after them.
    static func middle(of i: Int, in places: StackPlaces) -> CGFloat {
        let tall = heights(places)
        return pad + tall.prefix(i).reduce(0) { $0 + $1 + gap } + tall[i] / 2
    }

    /// The place at `y`, down from the bar's top: the nearest one, so on the
    /// way from one to the next there's always one.
    static func place(at y: CGFloat, in places: StackPlaces) -> Int? {
        let count = places.shown.count + (places.more.isEmpty ? 0 : 1)
        guard y >= 0, y <= barHeight(places) else { return nil }
        return (0..<count).min { abs(middle(of: $0, in: places) - y) < abs(middle(of: $1, in: places) - y) }
    }

    /// The window: the bar in the middle of its height, or who peeks in.
    static func size(_ state: StackState) -> CGSize {
        state.peeking ? peekSize : CGSize(width: bar + room.width, height: barHeight(state.places) + room.height)
    }

    private var edge: Alignment { state.left ? .leading : .trailing }
    private var sessions: [SessionSummary] { state.places.shown }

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
                placeOf(session)
            }
            if !state.places.more.isEmpty { moreButton }
        }
        .padding(.vertical, Self.pad)
        .frame(width: Self.bar)
        .background {
            Self.back(left: state.left, free: state.dragging)
        }
        .rotationEffect(.degrees(state.dragging ? -4 : 0))
        .offset(x: state.dragging ? (state.left ? 10 : -10) : 0)
        .contentShape(Rectangle())
        // Before its buttons, which would keep a drag that starts on one.
        .highPriorityGesture(DragGesture(minimumDistance: 6, coordinateSpace: .global).onChanged { stack.drag(from: $0.startLocation) }.onEnded { _ in stack.drop() })
        // One watcher for the whole bar: with one for each place, the
        // pointer left one and came to the next, with nothing between.
        .overlay(PointedAt { stack.point($0) })
        .overlay(RightClick { stack.showMenu() })
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Your agents")
    }

    /// The bar's black, open or not.
    static func back(left: Bool, free: Bool = false) -> some View {
        shape(left: left, free: free).fill(Theme.night)
            // Its edge, on a dark wallpaper: none along the screen's own.
            .overlay(shape(left: left, free: free).strokeBorder(.white.opacity(0.12), lineWidth: 0.5)
                .padding(left ? .leading : .trailing, free ? 0 : -1))
            .shadow(color: .black.opacity(0.25), radius: 7, y: 3)
    }

    static func shape(left: Bool, free: Bool = false) -> UnevenRoundedRectangle {
        let inner: CGFloat = 18, outer: CGFloat = free ? 18 : 0
        return UnevenRoundedRectangle(topLeadingRadius: left ? outer : inner, bottomLeadingRadius: left ? outer : inner,
                                      bottomTrailingRadius: left ? inner : outer, topTrailingRadius: left ? inner : outer, style: .continuous)
    }

    private func placeOf(_ session: SessionSummary) -> some View {
        Button { stack.press(session) } label: {
            StackPlace(model: model, state: state, session: session).frame(width: Self.bar, height: Self.place).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(session.title), \(session.doing())")
    }

    private var moreButton: some View {
        Button { stack.pressMore() } label: { StackCount(state: state) }
            .buttonStyle(.plain)
            .accessibilityLabel("\(state.places.more.count) more\(state.places.more.contains(where: \.needsYou) ? ", one needs you" : state.places.more.contains { $0.status == .working } ? ", some at work" : "")")
    }

    // MARK: In a full-screen app

    /// Who needs you, half in from the edge.
    @ViewBuilder private var peek: some View {
        if let session = state.places.asking.first {
            // With nowhere to take you, a click puts it off.
            Button { if session.target == nil { model.dismiss(session) } else { model.open(session) } } label: {
                HStack(spacing: 8) {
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
        LitBoop(look: .asking, color: model.color, light: Theme.amber, width: 96)
            .frame(width: 56, alignment: state.left ? .trailing : .leading)
    }
}

/// A finish you haven't looked at yet: done, or stopped before that.
private struct EndMark: View {
    let done: Bool

    var body: some View {
        Image(systemName: done ? "checkmark" : "exclamationmark").font(.system(size: 7, weight: .heavy)).foregroundStyle(.white)
            .frame(width: 14, height: 14).background(Color(hex: done ? Palette.sageSignalLight : Palette.stopped), in: Circle())
            .overlay(Circle().strokeBorder(Theme.night, lineWidth: 1.5).padding(-1))
            .accessibilityLabel(done ? "Done" : "Stopped")
    }
}

/// A small Boop in its place, with its short name under it. In the open bar
/// its full name is beside it, so the short one goes, and the Boop comes
/// down to the middle of its row.
private struct StackPlace: View {
    @ObservedObject var model: AppModel
    @ObservedObject var state: StackState
    let session: SessionSummary
    var open = false
    private static let boop: CGFloat = 34, tall: CGFloat = 28

    var body: some View {
        let finished = model.news.unseen.contains(session.key)
        VStack(spacing: 3) {
            LitBoop(look: SmallBoop(session, finished: finished), color: model.color, light: AgentLights.shared.light(session), width: Self.boop)
                .overlay(alignment: .bottomTrailing) { if finished, !session.needsYou, session.finish?.how != .limit, session.finish?.how != .signedOut { EndMark(done: session.finish?.how == .done).offset(x: 0, y: 3) } }
                .frame(width: Self.boop, height: Self.tall)
                .offset(y: open ? (StackView.place - Self.tall) / 2 : 0)
            Text(state.places.names[session.key] ?? session.title).font(.boop(10.5, .medium))
                .foregroundStyle(session.needsYou ? Theme.amber : .white.opacity(0.85))
                .lineLimit(1)  // cut: the open bar has it whole
                .minimumScaleFactor(0.85)  // cut: twelve wide letters are a hair too many
                .frame(maxWidth: StackView.bar - 6)
                .frame(height: StackView.place - Self.tall - 3)
                .opacity(open ? 0 : 1)
        }
        .background {
            if !open, model.latest?.followed?.key == session.key {
                RoundedRectangle(cornerRadius: 11, style: .continuous).fill(AgentLights.shared.light(session).opacity(0.3)).padding(.horizontal, 2).padding(.vertical, -2)
            }
        }
        .dimmed(state.isDim(session, finished: finished))
        .animation(.boopSettle, value: state.pointed)
        .animation(.boopSettle, value: state.saying)
    }
}

private extension StackState {
    /// Resting, or while another needs you, it's in the dark.
    func isDim(_ s: SessionSummary, finished: Bool) -> Bool {
        !(pointed == s.key || s.needsYou || saying == s.key) && (places.shown.contains(where: \.needsYou) || (s.status == .idle && !finished))
    }
}

/// "+5", the last place: amber when one under it needs you, with a light
/// when one works, and dim, as a Boop at rest is, when they all rest.
private struct StackCount: View {
    @ObservedObject var state: StackState

    var body: some View {
        let more = state.places.more, asks = more.contains(where: \.needsYou), works = more.first { $0.status == .working }
        HStack(spacing: 3) {
            if !asks, let works { Circle().fill(AgentLights.shared.light(works)).frame(width: 5, height: 5) }
            Text("+\(more.count)").font(.boop(12, .semibold)).foregroundStyle(asks ? Theme.amber : .white.opacity(works == nil ? 0.55 : 1))
        }
            .frame(width: 34, height: StackView.more)
            .background(Color(hex: state.moreOpen ? "#454D5E" : "#262D3D"), in: Capsule())
            .frame(width: StackView.bar)
            .contentShape(Rectangle())
    }
}

/// The bar while you point at it: each full name, and what it's at, beside
/// its Boop. It lies over the bar, place for place, and grows out of it.
private struct StackOpen: View {
    @ObservedObject var model: AppModel
    @ObservedObject var state: StackState
    let stack: StackWindow
    @ViewState private var grown = false
    @Environment(\.stillMotion) private var still

    private var open: Bool { grown || still }
    private var side: HorizontalAlignment { state.left ? .leading : .trailing }
    private var edge: Alignment { state.left ? .leading : .trailing }

    var body: some View {
        VStack(alignment: side, spacing: StackView.gap) {
            ForEach(state.places.shown, id: \.key) { row($0) }
            if !state.places.more.isEmpty { Button { stack.pressMore() } label: { StackCount(state: state) }.buttonStyle(.plain) }
        }
        .padding(.vertical, StackView.pad)
        .frame(width: open ? StackView.openBar : StackView.bar, alignment: edge)
        .clipped()
        .background { StackView.back(left: state.left) }
        .contentShape(Rectangle())
        .highPriorityGesture(DragGesture(minimumDistance: 6, coordinateSpace: .global).onChanged { stack.drag(from: $0.startLocation, open: true) }.onEnded { _ in stack.drop() })
        .overlay(PointedAt { stack.point($0) })
        .overlay(RightClick { stack.showMenu() })
        .frame(width: StackView.openBar, alignment: edge)
        // Room for its shadow, but none at the screen's edge.
        .padding(.vertical, StackBeside.margin).padding(state.left ? .trailing : .leading, StackBeside.margin)
        .onAppear { withAnimation(.boopSettle) { grown = true } }
        .onChange(of: state.open) { _, on in withAnimation(.boopSettle) { grown = on } }
    }

    private func row(_ s: SessionSummary) -> some View {
        let asks = s.needsYou, pointed = state.pointed == s.key, followed = model.latest?.followed?.key == s.key
        // An asker you point at can be put off here too.
        let putsOff = asks && pointed
        return Button { stack.press(s) } label: {
            HStack(spacing: 0) {
                if state.left { StackPlace(model: model, state: state, session: s, open: open).frame(width: StackView.bar) }
                VStack(alignment: side, spacing: 0) {
                    Text(s.title).font(.bodyStrong).foregroundStyle(asks ? Theme.amber : .white)
                    Text(asks ? s.askLine : s.doing()).font(.detail).foregroundStyle(Theme.nightSoft)
                }
                .lineLimit(1)  // cut: a list of glances; the window has them whole
                .padding(state.left ? .trailing : .leading, putsOff ? 86 : 14)
                .frame(maxWidth: .infinity, alignment: edge)
                .opacity(open ? state.isDim(s, finished: model.news.unseen.contains(s.key)) ? 0.55 : 1 : 0)
                if !state.left { StackPlace(model: model, state: state, session: s, open: open).frame(width: StackView.bar) }
            }
            .frame(width: StackView.openBar, height: StackView.place)
            .background { RoundedRectangle(cornerRadius: 11, style: .continuous).fill(followed ? AgentLights.shared.light(s).opacity(pointed ? 0.42 : 0.3) : .white.opacity(pointed && open ? 0.12 : 0)).padding(.horizontal, 5) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: state.left ? .trailing : .leading) {
            if putsOff { Button(s.target == nil ? "Dismiss" : "Not now") { model.dismiss(s) }.buttonStyle(.deskSmall(.glass)).fixedSize().padding(.horizontal, 12) }
        }
        .accessibilityLabel("\(s.title), \(s.doing())")
        .accessibilityAddTraits(followed ? .isSelected : [])
    }
}

/// What the stack shows in its second window, one thing at a time: the ones
/// under "+5", the bar opened, or an agent that needs you or has just finished.
struct StackBeside: View {
    enum Says: Equatable {
        /// `asking` is how many ask for you, this one first.
        case open, bubble(SessionSummary, asking: Int = 1), more([SessionSummary])
        /// An agent's limit, beside the first of its sessions, `at`.
        case limit(LimitsSource.Standing, at: String)

        /// The place it's about: a session's, or nil for "+N"'s and all of them.
        var key: String? {
            switch self {
            case .bubble(let s, _): s.key
            case .limit(_, let at): at
            case .open, .more: nil
            }
        }
        /// There's something to click on it.
        var isClicked: Bool {
            switch self {
            case .limit: false
            case .open, .bubble, .more: true
            }
        }
    }

    @ObservedObject var model: AppModel
    let says: Says
    let stack: StackWindow
    /// The window's room round it, for its shadow.
    static let margin: CGFloat = 16

    var body: some View { said.padding(says == .open ? 0 : Self.margin).fontDesign(.rounded) }

    @ViewBuilder private var said: some View {
        switch says {
        case .open: StackOpen(model: model, state: stack.state, stack: stack)
        case .bubble(let s, let asking): StackBubble(model: model, session: s, asking: asking) { stack.press(s) }
        case .limit(let l, _): StackLabel(title: l.title, line: l.line)
        case .more(let sessions): StackMore(model: model, sessions: sessions, open: { stack.press($0) }, openAll: stack.pressAll)
        }
    }
}

/// Who it is and what it's at, on black.
private struct StackLabel: View {
    let title: String, line: String
    var needsYou = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.bodyStrong).foregroundStyle(needsYou ? Theme.amber : .white)
            Text(line).font(.detail).foregroundStyle(Theme.nightSoft)
        }
        .lineLimit(1)  // cut: a label is a glance; the window has it whole
        .frame(maxWidth: 220, alignment: .leading)
        .fixedSize()
        .padding(.horizontal, Theme.gapMid).padding(.vertical, Theme.gapSnug)
        .besideTheBar()
    }
}

extension View {
    /// The black shape of what's said beside the bar.
    func besideTheBar() -> some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        return background { shape.fill(Theme.night).overlay(shape.strokeBorder(.white.opacity(0.12), lineWidth: 0.5)).shadow(color: .black.opacity(0.25), radius: 7, y: 3) }
            .contentShape(shape)
    }
}

/// What an agent that needs you, or has just finished, says.
private struct StackBubble: View {
    @ObservedObject var model: AppModel
    let session: SessionSummary
    var asking = 1
    let open: () -> Void

    private var title: String { asking > 1 ? "\(asking) agents need you" : session.needsYou ? session.callsYou : session.news ?? session.title }
    private var line: String? { asking > 1 ? "\(session.title) is first" : session.needsYou ? session.askLine : session.finish?.said }

    var body: some View {
        let asks = session.needsYou, opens = session.target != nil
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.bodyStrong).foregroundStyle(asks ? Theme.amber : .white)
                .lineLimit(2)  // cut: a thread's long name; whole in .help
                .help(session.title)
            if let line {
                Text(line).font(.detail).foregroundStyle(Theme.nightSoft)
                    .lineLimit(2)  // cut: whole in .help
                    .help(line)
            }
            if asks {
                HStack(spacing: 6) {
                    if opens { Button("Open", action: open).buttonStyle(.deskSmall(.amber)) }
                    Button(opens ? "Not now" : "Dismiss") { model.dismiss(session) }.buttonStyle(.deskSmall(opens ? .glass : .amber))
                }
                .padding(.top, 9)
            }
        }
        // As wide as its words: a finish asks nothing, so it's small. Words
        // that wrap need their width said, to get the height they take.
        .frame(width: asks ? 178 : max(title.count, line?.count ?? 0) > 32 ? 240 : nil, alignment: .leading)
        .fixedSize()
        .padding(.horizontal, asks ? 13 : Theme.gapMid).padding(.vertical, asks ? 11 : Theme.gapSnug)
        .besideTheBar()
        .onTapGesture(perform: open)
    }
}

/// The agents under "+5".
private struct StackMore: View {
    @ObservedObject var model: AppModel
    let sessions: [SessionSummary]
    let open: (SessionSummary) -> Void, openAll: () -> Void
    /// The most rows that fit beside the bar. With more agents than that,
    /// the last row says how many, and opens the window, which has them all.
    private static let most = 8
    private var shown: Int { sessions.count > Self.most ? Self.most - 1 : sessions.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(sessions.prefix(shown), id: \.key) { session in
                StackRow(model: model, session: session) { open(session) }
            }
            if sessions.count > shown {
                Button(action: openAll) {
                    Text("\(sessions.count - shown) more").font(.bodyStrong).foregroundStyle(Theme.nightSoft)
                        .padding(.leading, 47).frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(6)
        .frame(width: 190)
        .besideTheBar()
    }
}

private struct StackRow: View {
    @ObservedObject var model: AppModel
    let session: SessionSummary
    let open: () -> Void
    @ViewState private var pointed = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                LitBoop(look: SmallBoop(session, finished: model.news.unseen.contains(session.key)), color: model.color,
                        light: AgentLights.shared.light(session), width: 26)
                VStack(alignment: .leading, spacing: 0) {
                    Text(session.title).font(.bodyStrong).foregroundStyle(.white)
                    Text(session.doing()).font(.detail).foregroundStyle(Theme.nightSoft)
                }
                .lineLimit(1)  // cut: a list of glances; the window has them whole
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 6).frame(height: 40)
            .background(.white.opacity(pointed ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(PointedAt { pointed = $0 != nil })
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

/// Where the pointer is over it, down from its top, and nil once it has
/// left, with any app in front: SwiftUI's own `onHover` waits for the
/// window to be the one in use, which the stack's never is.
struct PointedAt: NSViewRepresentable {
    let tell: @MainActor (CGPoint?) -> Void

    func makeNSView(context: Context) -> Watcher { Watcher() }
    func updateNSView(_ view: Watcher, context: Context) { view.tell = tell }

    final class Watcher: NSView {
        var tell: @MainActor (CGPoint?) -> Void = { _ in }
        override var isFlipped: Bool { true }

        // Kept through every change of size (`inVisibleRect`): one made
        // anew under the pointer says it has left and come back.
        override init(frame: NSRect) {
            super.init(frame: frame)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self))
        }

        required init?(coder: NSCoder) { fatalError("not from a nib") }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func mouseEntered(with event: NSEvent) { tell(convert(event.locationInWindow, from: nil)) }
        override func mouseMoved(with event: NSEvent) { tell(convert(event.locationInWindow, from: nil)) }
        override func mouseExited(with event: NSEvent) { tell(nil) }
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
