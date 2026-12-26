import AgentHooks
import BoopKit
import SwiftUI

/// Step 4: the sidebar (the stack), and what it's for. The real one plays
/// three moments with made-up agents, each beside the line that says what it
/// means; a line you click shows its own. One switch, on to start with.
struct SidebarAct: View {
    @ObservedObject var model: OnboardingModel
    @ObservedObject private var app: AppModel
    @StateObject private var demo: SidebarDemo
    @Environment(\.stillMotion) private var still
    @Environment(\.accessibilityReduceMotion) private var reduced

    init(model: OnboardingModel) {
        self.model = model
        app = model.app
        let (app, moment) = (model.app, model.sidebarMoment)
        _demo = StateObject(wrappedValue: SidebarDemo(app, moment))
    }

    var body: some View {
        ActFrame(title: "Meet the sidebar", lead: "Your agents, at the side of your screen while you work.", bar: ActBar(model: model)) {
            HStack(spacing: Theme.gapMid) {
                SidebarPicture(demo: demo)
                VStack(spacing: 0) { ForEach(SidebarDemo.Moment.allCases, id: \.self) { line($0) } }
            }
            .frame(height: 204)
            // One picture, or the bar shows through the open one over it.
            .compositingGroup()
            .opacity(app.stackOn ? 1 : 0.45)
            .animation(.boopSettle, value: app.stackOn)
            ActRow(title: "Show the sidebar", sub: "Without it, I tell you up in the menu bar.") {
                Toggle("Show the sidebar", isOn: Binding(get: { app.stackOn }, set: { on in app.change { $0.stack.on = on } }))
                    .toggleStyle(.boop).labelsHidden()
            }
        }
        // One you clicked stays for good.
        .task(id: demo.held) {
            guard !still, !reduced, !demo.held else { return }
            while (try? await Task.sleep(for: SidebarDemo.each)) != nil { demo.show(demo.moment.next) }
        }
    }

    private func line(_ moment: SidebarDemo.Moment) -> some View {
        let on = demo.moment == moment
        return Button {
            demo.held = true
            demo.show(moment)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text(moment.title).font(.leadStrong).foregroundStyle(on ? Theme.ink : Theme.inkSoft)
                Text(moment.detail).font(.note).foregroundStyle(Theme.inkSoft)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .background { if on { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.raised) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The sidebar with made-up agents, in one of three moments. It's in an app
/// model and a stack of its own, so nothing of it reaches the real ones.
@MainActor
final class SidebarDemo: ObservableObject {
    enum Moment: CaseIterable {
        case pointed, asks, done

        var next: Moment { Self.allCases[(Self.allCases.firstIndex(of: self)! + 1) % Self.allCases.count] }

        var title: String {
            switch self {
            case .pointed: "One small me for each agent"
            case .asks: "Amber means it needs you"
            case .done: "A quick word when it’s done"
            }
        }

        var detail: String {
            switch self {
            case .pointed: "Point at the bar to see what they’re doing."
            case .asks: "Click Open, and I take you there."
            case .done: "Then it goes quiet."
            }
        }
    }

    /// Long enough to read a line and look across.
    static let each: Duration = .seconds(4)

    @Published private(set) var moment: Moment
    @Published var held = false
    let model: AppModel
    let stack: StackWindow

    init(_ app: AppModel, _ moment: Moment) {
        self.moment = moment
        model = AppModel(installer: app.installer, cards: app.cards, ownsHooks: false, changesHooks: false, link: .none, speechAccount: app.speechAccount)
        stack = StackWindow(model: model, openSettings: {}, openWindow: {})
        color = app.color
        stage()
    }

    private let color: Int

    func show(_ moment: Moment) {
        withAnimation(.boopPop) {
            self.moment = moment
            stage()
        }
    }

    private func stage() {
        var sessions = [Self.agent(.claude, "Login page"), Self.agent(.codex, "Checkout"), Self.agent(.claude, "Docs")]
        (sessions[0].slot, sessions[0].word, sessions[0].act) = (0, "running the tests", .running)
        (sessions[1].slot, sessions[1].word, sessions[1].act) = (1, "editing the header", .typing)
        sessions[2].status = .idle
        // What was working before is what makes a finish news.
        model.take(status(sessions))
        switch moment {
        case .pointed: break
        case .asks: (sessions[1].status, sessions[1].asks, sessions[1].request, sessions[1].wants) = (.waiting, .approve, 1, "run the tests")
        case .done: (sessions[0].status, sessions[0].finish) = (.idle, .init(.done, at: Date(), said: "All 24 tests passed"))
        }
        model.take(status(sessions))
        let state = stack.state
        state.places = StackPlaces(sessions, finished: model.news.unseen, before: state.places)
        state.open = moment == .pointed
        state.pointed = moment == .pointed ? sessions[0].key : nil
        state.saying = switch moment {
        case .pointed: nil
        case .asks: sessions[1].key
        case .done: sessions[0].key
        }
    }

    private static func agent(_ agent: Agent, _ name: String) -> SessionSummary {
        SessionSummary(agent: agent.rawValue, project: "boop", name: name, status: .working,
                       thread: ThreadRef(agent: agent.rawValue, session: name, app: "com.apple.Terminal"), since: Date())
    }

    /// Off in its own settings, so its window never comes.
    private func status(_ sessions: [SessionSummary]) -> Runtime.Status {
        var status = Runtime.Status(name: model.name, snapshot: .onboarding(color: color), sessions: sessions, connected: false, device: nil, brain: "none")
        status.settings.stack.on = false
        status.settings.color = color
        return status
    }
}

/// The bar at the edge of a small screen, with what it says beside it, as
/// `StackWindow` puts its two windows.
private struct SidebarPicture: View {
    @ObservedObject var demo: SidebarDemo
    @ObservedObject private var state: StackState
    private static let size = CGSize(width: 340, height: 204)

    init(demo: SidebarDemo) {
        self.demo = demo
        state = demo.stack.state
    }

    var body: some View {
        let bar = StackView.barHeight(state.places)
        ZStack(alignment: .trailing) {
            StackView(model: demo.model, state: state, stack: demo.stack)
            if let says = state.beside {
                if says == .open {
                    StackBeside(model: demo.model, says: says, stack: demo.stack)
                } else if let i = state.places.shown.firstIndex(where: { $0.key == says.key }) {
                    StackBeside(model: demo.model, says: says, stack: demo.stack)
                        .offset(x: -(StackView.bar + 8 - StackBeside.margin), y: max(StackView.middle(of: i, in: state.places) - bar / 2, -40))
                        .transition(.opacity)
                }
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(LinearGradient(colors: [Color(hex: "#D9CBD6"), Color(hex: "#7C74A0")], startPoint: .top, endPoint: .bottom))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
