import AppKit
import BoopKit
import SwiftUI

/// The onboarding window's content: Boop in its own colour with a drop for
/// each step over it, and on the page below, the act. Boop is the same one
/// all the way, and grows, shrinks and changes its look between acts.
/// Confetti goes over everything when something goes well.
struct OnboardingView: View {
    @ObservedObject var model: OnboardingModel
    @ObservedObject private var app: AppModel
    static let size = CGSize(width: 720, height: 660)
    /// The sides of every act's rows and of its bar.
    static let side: CGFloat = 40

    init(model: OnboardingModel) {
        self.model = model
        app = model.app
    }

    var body: some View {
        let scene = model.scene
        ZStack(alignment: .top) {
            Sky(foot: 440).ignoresSafeArea()
            Glow(color: scene.light).frame(width: 560, height: 260).opacity(0.6)
                .position(x: Self.size.width / 2, y: scene.foot - 4)
                .accessibilityHidden(true)
            // Under the finale's trophy, there's nothing left to count.
            Drops(act: model.act).padding(.top, 20).opacity(model.act == Onboarding.Act.allCases.last ? 0 : 1)
            ActBoop(model: model, scene: scene)
            act
                .id(model.act)
                .transition(.asymmetric(
                    insertion: .offset(x: model.forward ? 60 : -60).combined(with: .opacity),
                    removal: .offset(x: model.forward ? -60 : 60).combined(with: .opacity)))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(Theme.paper, in: UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26, style: .continuous))
                .padding(.top, scene.height - DeskLook.overlap)
            Confetti(bursts: model.confetti)
                .allowsHitTesting(false)
            // ⌘Q quits, as a menu would: an accessory app has none.
            Button("Quit") { NSApp.terminate(nil) }
                .keyboardShortcut("q", modifiers: .command)
                .opacity(0)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .animation(.boopEase(0.45), value: scene)
        .foregroundStyle(Theme.ink)
        .tint(Theme.ink)
        .boopWindow(app.color)
    }

    @ViewBuilder private var act: some View {
        switch model.act {
        case .hello: HelloAct(model: model)
        case .whatIDo: WhatIDoAct(model: model)
        case .makeMeYours: MakeMeYoursAct(model: model)
        case .body: BodyAct(model: model)
        case .howTo: HowToAct(model: model)
        case .agents: AgentsAct(model: model)
        case .smallThings: SmallThingsAct(model: model)
        case .world: WorldAct(model: model)
        case .mind: MindAct(model: model)
        case .finale: FinaleAct(model: model)
        }
    }
}

// MARK: - The scene

/// Where Boop stands over an act: how much of the window the glass has, how
/// wide Boop is, the light under it, and its look.
struct ActScene: Equatable {
    var height: CGFloat = 236
    var boop: CGFloat = 190
    var light = Color(hex: Palette.lights[5])
    var look: BoardState
    var foot: CGFloat { height - 36 }
}

extension OnboardingModel {
    /// Large where there's little to read, small over rows.
    var scene: ActScene {
        var scene = ActScene(look: look)
        func stands(_ height: CGFloat, _ boop: CGFloat) { (scene.height, scene.boop) = (height, boop) }
        switch act {
        case .hello: stands(440, 310)
        case .whatIDo:
            scene.boop = 195
            scene.light = demo.light
        case .makeMeYours: stands(330, 250)
        case .body: if !picksHome { stands(400, 290) }
        case .howTo: stands(214, 150)
        case .agents:
            if connected, heard != nil { scene.light = Color(hex: Palette.lights[0]) }
            if connected ? heard != nil && tours : !detectedAgents.isEmpty { stands(214, 150) } else { stands(330, 250) }
        case .smallThings, .world: break
        case .mind: if !writerTools.isEmpty { stands(214, 150) }
        case .finale:
            stands(290, 230)
            scene.light = Color(hex: Palette.lights[1])
        }
        return scene
    }

    /// Boop's look in this act and state: napping before it's found,
    /// curious while it looks, sad when it's stuck, excited at the world
    /// and the finale, and as the soul picked looks.
    var look: BoardState {
        switch act {
        case .whatIDo: return demo.look
        case .body:
            switch body {
            case .intro, .skipped: return .onboarding(doing: "asleep", mood: "calm")
            case .looking: return stuck ? .onboarding(mood: "sad") : board == .none ? .onboarding(mood: "curious") : .onboarding(mood: "happy")
            case .joined: return .onboarding(mood: voiceless ? "sad" : "happy")
            }
        case .agents: return heard == nil ? .onboarding(mood: "curious") : live
        case .world, .finale: return .onboarding(mood: "excited")
        case .mind: return .onboarding(mood: pickedSoul?.face ?? "excited")
        case .hello, .makeMeYours, .howTo, .smallThings: return .onboarding(mood: "happy")
        }
    }

    /// Boop couldn't start, or can't use Bluetooth: nothing's looking.
    var stuck: Bool {
        if app.startError != nil { return true }
        if case .trouble = board { return true }
        return false
    }
}

extension BoardState {
    /// Every look onboarding gives Boop, by name, for the snapshots to draw
    /// each through the slime engine.
    static var onboardingLooks: [(String, BoardState)] {
        [("hello", .onboarding(mood: "happy")),
         ("napping", .onboarding(doing: "asleep", mood: "calm")),
         ("looking", .onboarding(mood: "curious")),
         ("stuck", .onboarding(mood: "sad")),
         ("jumping", .onboarding(mood: "excited"))]
            + WhatIDoAct.Step.allCases.map { ("demo-\($0)", $0.look) }
    }

    /// Onboarding's Boop, for its quiet board: no sound, one agent at most.
    static func onboarding(doing: String = "idle", activity: String? = nil, mood: String = "happy") -> BoardState {
        BoardState(doing: doing, activity: activity, mood: mood, attn: nil, working: doing == "working" ? 1 : 0, vol: 0)
    }
}

/// Boop over the act: it drops in on the first one, hops as you name it,
/// and a click pokes it.
private struct ActBoop: View {
    @ObservedObject var model: OnboardingModel
    let scene: ActScene
    @ViewState private var landed = false
    @ViewState private var squash = false
    @ViewState private var hop = false
    @Environment(\.stillMotion) private var still
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        let calm = still || reduced
        Group {
            if SlimeFeed.canShow {
                FreeBoop(feed: model.feed, snapshot: scene.look, visible: true, width: scene.boop)
                    .stands(at: OnboardingView.size.width / 2, scene.foot, foot: FreeBoop.foot)
            } else {
                BoopFace(mood: model.stuck ? .stopped : .idle, size: scene.boop * 0.62)
                    .stands(at: OnboardingView.size.width / 2, scene.foot)
            }
        }
        .frame(width: OnboardingView.size.width, height: scene.height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .overlay(alignment: .bottom) {
            Color.clear.frame(width: scene.boop, height: scene.boop * 0.76)
                .contentShape(Ellipse())
                .onTapGesture { model.pokeOnScreen() }
                .help("Poke me")
                .accessibilityElement()
                .accessibilityLabel("Boop")
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Poke me")
                .accessibilityAction { model.pokeOnScreen() }
                .padding(.bottom, scene.height - scene.foot)
        }
        .scaleEffect(x: squash ? 1.12 : 1, y: squash ? 0.86 : 1, anchor: UnitPoint(x: 0.5, y: scene.foot / scene.height))
        .offset(y: calm || landed || model.act != .hello ? hop ? -10 : 0 : -scene.height)
        .task {
            guard !calm, model.act == .hello, !model.greeted else { return }
            await arrive()
        }
        .onChange(of: model.app.setup.trimmedName) {
            guard model.act == .makeMeYours, !calm else { return }
            withAnimation(.spring(response: 0.18, dampingFraction: 0.5)) { hop = true }
            withAnimation(.spring(response: 0.3, dampingFraction: 0.6).delay(0.12)) { hop = false }
        }
    }

    /// It drops in, squashes as it lands, stretches, and says hi.
    private func arrive() async {
        try? await Task.sleep(for: .milliseconds(300))
        withAnimation(.spring(response: 0.42, dampingFraction: 0.62)) { landed = true }
        try? await Task.sleep(for: .milliseconds(320))
        withAnimation(.easeOut(duration: 0.08)) { squash = true }
        try? await Task.sleep(for: .milliseconds(90))
        withAnimation(.spring(response: 0.3, dampingFraction: 0.4)) { squash = false }
        try? await Task.sleep(for: .milliseconds(700))
        // A stretch, not a poke: its screen would say you poked it.
        model.feed.reaction(Moment(anim: "wake_up"))
        OnboardingSound.play(.step)
        withAnimation(.boopPop) { model.greeted = true }
        // The next step's small Boops, drawn while you read: their page
        // took a third of that step's opening.
        try? await Task.sleep(for: .milliseconds(500))
        SlimeStills.shared.want([SmallBoop.awake, .asking, .happy].map { $0.snapshot(color: 0) })
    }
}

/// A small drop for each act: the ones behind you and this one lit, this
/// one long.
struct Drops: View {
    let act: Onboarding.Act
    static let drop: CGFloat = 7, here: CGFloat = 18

    var body: some View {
        HStack(spacing: Theme.gapSnug) {
            ForEach(Onboarding.Act.allCases, id: \.self) { step in
                Capsule().fill(.white.opacity(step.index <= act.index ? 0.95 : 0.25))
                    .frame(width: step == act ? Self.here : Self.drop, height: Self.drop)
            }
        }
        .animation(.boopPop, value: act)
        .accessibilityElement()
        .accessibilityLabel("Step \(act.index + 1) of \(Onboarding.Act.allCases.count)")
    }
}

// MARK: - The frame

extension Font {
    /// Setup's lines, a row's title and its main button; and what's small in its bar.
    static let lead = Font.system(size: 14), leadStrong = Font.system(size: 14, weight: .semibold)
    static let note = Font.system(size: 13)
}

/// Every act's paper: one title, one line under it, what the act holds, and
/// the bar, always at the foot.
struct ActFrame<Content: View>: View {
    let title: String
    var lead: String?
    /// The line says what's wrong.
    var trouble = false
    var bar: ActBar
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            Text(title).font(.boopDisplay)
                .lineLimit(2).minimumScaleFactor(0.7)  // cut: never; a long name's title shrinks to fit two lines
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 600)
                .accessibilityAddTraits(.isHeader)
            if let lead {
                EvenLines { Text(lead).font(.lead).foregroundStyle(trouble ? Theme.clayInk : Theme.inkSoft) }
                    .frame(maxWidth: 500)
                    .padding(.top, Theme.gapTight)
            }
            VStack(spacing: Theme.gapMid) { content }
                .multilineTextAlignment(.leading)
                .frame(width: OnboardingView.size.width - 2 * OnboardingView.side)
                .padding(.top, 20)
            Spacer(minLength: Theme.gapSnug)
            bar
        }
        .multilineTextAlignment(.center)
        .padding(.top, 26).padding(.bottom, 22)
    }
}

extension ActFrame where Content == EmptyView {
    init(title: String, lead: String? = nil, trouble: Bool = false, bar: ActBar) {
        self.init(title: title, lead: lead, trouble: trouble, bar: bar) { EmptyView() }
    }
}

/// A row of an act: what it is, one line under it, and at its right what
/// changes it. A step to do has its number, ticked once done, blue while
/// it's your turn.
struct ActRow<Trailing: View>: View {
    var step: (number: Int, done: Bool, due: Bool)?
    let title: String
    var sub: String?
    var trouble = false
    var height: CGFloat = 56
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: Theme.gapMid) {
            if let step { mark(step) }
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.leadStrong)
                if let sub {
                    Text(sub).font(.note).foregroundStyle(trouble ? Theme.clayInk : Theme.inkSoft)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            if let step, step.due, !step.done { Text("Your turn").font(.bodyStrong).foregroundStyle(Theme.ring).fixedSize() }
            trailing
        }
        .padding(.vertical, height < 56 ? Theme.gapTight : Theme.gapSnug)
        .frame(minHeight: height)
        .overlay(alignment: .top) { Hairline() }
        .animation(.boopPop, value: step?.done)
        .accessibilityElement(children: step == nil ? .contain : .combine)
        .accessibilityValue(step?.done == true ? "done" : "")
    }

    private func mark(_ step: (number: Int, done: Bool, due: Bool)) -> some View {
        ZStack {
            Circle().fill(step.done ? Theme.sageSignal : step.due ? Theme.ring : Theme.well)
            if step.done {
                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
            } else {
                Text("\(step.number)").font(.system(size: 12, weight: .semibold)).foregroundStyle(step.due ? Theme.fillLabel : Theme.inkSoft)
            }
        }
        .frame(width: 22, height: 22)
    }
}

extension ActRow where Trailing == EmptyView {
    init(step: (number: Int, done: Bool, due: Bool)? = nil, title: String, sub: String? = nil, trouble: Bool = false) {
        self.init(step: step, title: title, sub: sub, trouble: trouble) { EmptyView() }
    }
}

/// The one bar every act has: Back on the left, the main button on the
/// right, always there, and one quiet second choice just left of it. While
/// something is waiting the main button is off, with a spinner.
struct ActBar: View {
    @ObservedObject var model: OnboardingModel
    var next = "Next"
    var enabled = true
    var busy = false
    var quiet: (label: String, action: () -> Void)?
    var action: (() -> Void)?

    var body: some View {
        HStack(spacing: Theme.gapSnug) {
            if model.act.back != nil {
                Button("Back") { model.back() }.buttonStyle(.quiet).font(.note)
                    .keyboardShortcut("[", modifiers: .command)
                    // Its word lines up with the window's side.
                    .padding(.leading, -Theme.gapSnug)
            }
            Spacer(minLength: Theme.gutter)
            if let quiet { Button(quiet.label, action: quiet.action).buttonStyle(.quiet).font(.note) }
            Button { (action ?? model.next)() } label: {
                HStack(spacing: Theme.gapSnug) {
                    if busy { ProgressView().controlSize(.small) }
                    Text(next)
                }
            }
            .buttonStyle(ActButtonStyle())
            .keyboardShortcut(.defaultAction)
            .disabled(!enabled || busy)
            .help(enabled || busy ? "" : "Finish this step first, or use the other button")
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, OnboardingView.side)
    }
}

/// The bar's main button: filled, as everywhere; off, the soft capsule of
/// a row's button with a soft label, readable, not a faded slab.
struct ActButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.boop(14))
            .foregroundStyle(enabled ? Theme.fillLabel : Theme.inkSoft)
            .padding(.horizontal, 20)
            .frame(height: Theme.buttonMain)
            .background(enabled ? (configuration.isPressed ? Theme.fillPressed : Theme.fill) : Theme.well, in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.boopSettle, value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

// MARK: - Motion

/// Bursts of confetti from the middle of the window, one for each step of
/// `bursts`. Nothing under Reduce Motion, or held still.
struct Confetti: View {
    let bursts: Int
    @ViewState private var started: Date?
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.stillMotion) private var still
    static let pieces = 70, duration = 2.2

    var body: some View {
        TimelineView(.animation(paused: started == nil)) { timeline in
            Canvas { context, size in
                guard let started else { return }
                let t = timeline.date.timeIntervalSince(started)
                guard t < Self.duration else { return }
                let colours = [Theme.amber, Theme.blush, Theme.sage, Color(hex: "#3A9BF0"), Color(hex: Palette.lights[2])]
                for i in 0..<Self.pieces {
                    // Each piece's own direction, speed, spin and colour, from its number.
                    let a = Double((i * 137) % 360) * .pi / 180
                    let speed = 260 + Double((i * 53) % 220)
                    let x = size.width / 2 + cos(a) * speed * t
                    let y = size.height * 0.42 + sin(a) * speed * t * 0.8 + 420 * t * t
                    var piece = context
                    piece.opacity = max(0, 1 - t / Self.duration)
                    piece.translateBy(x: x, y: y)
                    piece.rotate(by: .degrees(Double(i * 29) + t * 360 * (i.isMultiple(of: 2) ? 1 : -1)))
                    let rect = CGRect(x: -4, y: -7, width: 8, height: i.isMultiple(of: 3) ? 8 : 14)
                    piece.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(colours[i % colours.count]))
                }
            }
        }
        .onChange(of: bursts) {
            guard !reduced, !still else { return }
            // A burst while one plays starts again; the first's end
            // mustn't cut the second short.
            let burst = Date()
            started = burst
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.duration) { if started == burst { started = nil } }
        }
    }
}
