import AppKit
import BoopKit
import SwiftUI

// Acts 1 to 3: hello, what Boop does, and a name.

/// Act 1: Boop drops in (`ActBoop`), and says hi.
struct HelloAct: View {
    @ObservedObject var model: OnboardingModel
    @Environment(\.stillMotion) private var still
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        ActFrame(title: "Hi! I’m a Boop.", lead: "I watch Claude Code and Codex while they work, and tell you when one needs you.",
                 bar: ActBar(model: model, next: "Hi, Boop!"))
            .opacity(still || reduced || model.greeted ? 1 : 0)
    }
}

/// Act 2: Boop plays the three things it does, one after another, each with
/// its tile. A click on a tile plays that one.
struct WhatIDoAct: View {
    @ObservedObject var model: OnboardingModel
    /// The beat it plays from, and a count of clicks on the tiles, each of
    /// which starts it again from there.
    @ViewState private var from = Step.typing
    @ViewState private var clicks = 0
    @Environment(\.stillMotion) private var still

    /// A pretend session's beats, each with Boop's look and how long it holds.
    enum Step: Int, CaseIterable, Comparable {
        case typing, reading, testing, failing, asking, finished

        var look: BoardState {
            switch self {
            case .typing: .onboarding(doing: "working", activity: Act.typing.rawValue, mood: "determined")
            case .reading: .onboarding(doing: "working", activity: Act.looking.rawValue, mood: "focused")
            case .testing: .onboarding(doing: "working", activity: Act.running.rawValue, mood: "determined")
            case .failing: .onboarding(doing: "working", activity: Act.running.rawValue, mood: "grumpy")
            case .asking: .onboarding(mood: "curious")
            case .finished: .onboarding(mood: "proud")
            }
        }

        var light: Color {
            switch self {
            case .asking: Theme.amber
            case .finished: Color(hex: Palette.lights[1])
            default: Color(hex: Palette.lights[0])
            }
        }

        var seconds: Double {
            switch self {
            case .typing: 2.2
            case .reading: 2.4
            case .testing: 1.8
            case .failing: 2.6
            case .asking: 3.4
            case .finished: 3.6
            }
        }

        /// Which of the three tiles it plays.
        var tile: Int { self == .asking ? 1 : self == .finished ? 2 : 0 }
        /// The beat a click on a tile plays from: its first.
        static func first(of tile: Int) -> Step { allCases.first { $0.tile == tile }! }
        static func < (a: Step, b: Step) -> Bool { a.rawValue < b.rawValue }
    }

    var body: some View {
        ActFrame(title: "I keep an eye on your agents", lead: "I never approve, deny or block anything for you.",
                 bar: ActBar(model: model, next: "Neat!")) {
            HStack(spacing: Theme.gapMid) {
                tile(0, .awake, Color(hex: Palette.lights[0]), "Working along", "You see what each agent is doing.")
                tile(1, .asking, Theme.amber, "Needs you", "I knock, and its name turns amber.")
                tile(2, .happy, Color(hex: Palette.lights[1]), "A big finish", "I cheer, and earn XP to grow.")
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .task(id: clicks) { await play() }
    }

    private func tile(_ index: Int, _ look: SmallBoop, _ light: Color, _ title: String, _ detail: String) -> some View {
        let playing = !still && model.demo.tile == index
        return Button {
            from = Step.first(of: index)
            clicks += 1
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                LitBoop(look: look, color: 0, light: light, width: 64).frame(height: 50)
                Text(title).font(.leadStrong).padding(.top, Theme.gapSnug)
                Text(detail).font(.note).foregroundStyle(Theme.inkSoft).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(14)
            .tile(index == 1 ? Theme.amberWash : Theme.raised, on: playing, edge: index == 1 ? Theme.amberSignal : Theme.ring)
        }
        .buttonStyle(.plain)
        .animation(.boopSettle, value: playing)
        .help("Show me")
        .accessibilityHint("Plays this part")
    }

    /// Plays the beats over and over, from the one a tile's click asked
    /// for, the finish with Boop's own celebration, until the act goes.
    private func play() async {
        guard !still else { return }
        var start = from
        while !Task.isCancelled {
            for beat in Step.allCases where beat >= start {
                withAnimation(.boopSettle) { model.demo = beat }
                if beat == .asking { OnboardingSound.play(.step) }
                if beat == .finished { model.feed.reaction(Moment(anim: "task_complete", outcome: .success)) }
                try? await Task.sleep(for: .seconds(beat.seconds))
                if Task.isCancelled { return }
            }
            start = .typing
        }
    }
}

extension View {
    /// A choice, or a picture, in a box of its own: ringed once it's the one.
    func tile(_ fill: Color = Theme.raised, on: Bool, edge: Color = Theme.ring) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return background(fill, in: shape)
            .overlay { if on { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(edge, lineWidth: 2).padding(-2) } }
            .contentShape(shape)
    }
}

/// Act 3: a name, which Settings can change once a week.
struct MakeMeYoursAct: View {
    @ObservedObject var model: OnboardingModel
    @ObservedObject var app: AppModel
    @FocusState private var nameFocused: Bool

    init(model: OnboardingModel) {
        self.model = model
        app = model.app
    }

    /// As wide as the name asks for: 23 letters each as wide as a W fit.
    private var width: CGFloat {
        let font = NSFont.systemFont(ofSize: 18, weight: .semibold)
        let rounded = font.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 18) } ?? font
        return min(max(320, NSAttributedString(string: app.setup.name, attributes: [.font: rounded]).size().width + 48), 560)
    }

    var body: some View {
        let issue = model.nameError ?? app.setup.nameIssue
        ActFrame(title: "What should I be called?", lead: issue ?? "Other Boop owners can see it, so don’t use your own name.", trouble: issue != nil,
                 bar: ActBar(model: model, next: "Call me that", enabled: app.setup.canContinueName) { model.saveName() }) {
            TextField("A name", text: Binding(get: { app.setup.name }, set: { app.setup.editName($0) }))
                .font(.boop(18))
                .multilineTextAlignment(.center)
                .textFieldStyle(.plain)
                .padding(.horizontal, Theme.gap)
                .frame(width: width, height: 46)
                .fieldBox(Theme.lifted, radius: Theme.cardRadius, focus: $nameFocused)
                .overlay {
                    if issue != nil { RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.clayInk, lineWidth: 2) }
                }
                .animation(.boopSettle, value: width)
                .onAppear {
                    nameFocused = true
                    // The caret at the end, not the name selected: coming
                    // Back with a name set shows no selection box.
                    DispatchQueue.main.async(execute: Self.caretToEnd)
                }
                .onChange(of: nameFocused) {
                    if nameFocused { DispatchQueue.main.async(execute: Self.caretToEnd) }
                }
                .onSubmit { model.saveName() }
        }
    }

    /// Moves the field editor's caret to the end of its text, wherever a
    /// window is editing one.
    static func caretToEnd() {
        for editor in NSApp.windows.compactMap({ $0.firstResponder as? NSTextView }) where editor.isFieldEditor {
            editor.selectedRange = NSRange(location: (editor.string as NSString).length, length: 0)
        }
    }
}
