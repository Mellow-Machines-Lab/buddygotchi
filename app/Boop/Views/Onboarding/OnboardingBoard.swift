import AppKit
import BoopKit
import SwiftUI

// Acts 4 and 5: the board, and how to use it.

/// Act 4: Boop looks for its board, and a tap on it joins them. No board
/// turning up is no dead end. A debug build has a body on the screen too,
/// and asks where Boop should live.
struct BodyAct: View {
    @ObservedObject var model: OnboardingModel
    @ObservedObject var app: AppModel

    init(model: OnboardingModel) {
        self.model = model
        app = model.app
    }

    /// After this long looking, a hint for a board that doesn't show up.
    static let hintAfter: TimeInterval = 20

    /// The title, the line under it, and whether that's something wrong.
    private typealias Words = (title: String, lead: String, trouble: Bool)

    var body: some View {
        // Looked at again now and then, for the hint while it looks.
        TimelineView(.periodic(from: .now, by: 5)) { _ in
            let words = words
            ActFrame(title: words.title, lead: words.lead, trouble: words.trouble, bar: bar) {
                if model.picksHome {
                    HStack(spacing: Theme.gapMid) {
                        home(.desk, "On your desk", "You have the gadget. Plug it in and its screen lights up. macOS asks about Bluetooth next.")
                        home(.screen, "On your Mac", "No gadget yet. You can switch later, in Settings.")
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .animation(.boopPop, value: model.board)
        .task(id: model.board) { await model.beckon() }
    }

    private var words: Words {
        switch model.body {
        case .intro, .skipped:
            if model.picksHome { return ("Where should I live?", "I’m the same Boop in both.", false) }
            return ("Let’s find my body", model.hasLink ? "Plug in the gadget on your desk, and its screen lights up. macOS asks about Bluetooth next."
                        : "This copy of Boop runs without a gadget.", false)
        case .joined:
            if model.onSimulator { return ("There you are!", "That’s me, on your screen. Drag me by my edge to wherever you like.", false) }
            if let update { return update }
            if model.voiceless { return ("I’ve lost my voice", "There’s no voice file on my card. I still show you everything, and Settings says how to fix it.", false) }
            return ("There you are!", "That’s me on your desk.", false)
        case .looking:
            if let problem = app.startError { return ("I couldn’t start", problem, false) }
            switch model.board {
            case .found:
                return model.onSimulator ? ("Click my screen, beside this window", "I’m the little one that just landed there.", false)
                    : ("Tap my screen on your desk", "I’m the one holding up “\(Runtime.Greeting.tapMe)”.", false)
            case .trouble(let device): return ("I can’t look for my body", device.detail, false)
            case .none: return ("Looking for my body…", hint, false)
            }
        }
    }

    /// Older firmware than the app carries: Boop is hungry, and eats over USB.
    private var update: Words? {
        switch app.firmwareWrite {
        case .idle: app.firmwareOffer.map { _ in ("I’m a bit hungry", "Feed me an update? Plug me into this Mac with a USB cable first. It takes about half a minute.", false) }
        case .writing(let done): ("Eating… \(Int(done * 100))%", "Keep the cable in.", false)
        case .done: ("Yum!", "I’m all up to date.", false)
        case .failed(let why): ("I couldn’t eat that", why.capitalisedFirst, true)
        }
    }

    private var hint: String {
        if model.onSimulator { return "I’m landing beside this window." }
        guard let since = model.lookingSince, Date().timeIntervalSince(since) > Self.hintAfter else { return "Keep me plugged in and close by." }
        return "Can’t see me yet. Is my screen on? Try unplugging me and plugging me back in."
    }

    /// One of the two places to live.
    private func home(_ place: OnboardingModel.Home, _ title: String, _ detail: String) -> some View {
        let on = model.home == place
        return Button { withAnimation(.boopSettle) { model.home = place } } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.leadStrong)
                Text(detail).font(.note).foregroundStyle(Theme.inkSoft).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(Theme.gap)
            .tile(on: on)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: The bar: the main button always there

    private var bar: ActBar {
        // No board turns up: a body on the screen, or on without one in a
        // build that has none.
        let skip = model.simulatorHere ? (label: "Put me on your Mac instead", action: { model.useSimulator() })
            : (label: "I don’t have my Boop yet", action: { model.skipBoard() })
        // While nothing can look, the way on isn't "no board".
        let onWithout = (label: "Go on without it", action: { model.skipBoard() })
        switch model.body {
        case .intro, .skipped:
            guard model.hasLink else { return ActBar(model: model) { model.skipBoard() } }
            guard model.simulatorHere else { return ActBar(model: model, next: "Look for me", quiet: skip) { model.lookForBoard() } }
            return switch model.home {
            case .desk: ActBar(model: model, next: "Look for me") { model.useBoard() }
            case .screen: ActBar(model: model, next: "Put me there") { model.useSimulator() }
            }
        case .joined:
            let later = (label: "Later", action: { model.next() })
            return switch app.firmwareWrite {
            case .idle where app.firmwareOffer != nil: ActBar(model: model, next: "Update", quiet: later) { app.updateFirmware() }
            case .failed: ActBar(model: model, next: "Try again", quiet: later) { app.updateFirmware() }
            case .writing: ActBar(model: model, next: "Updating", busy: true)
            case .idle, .done: ActBar(model: model)
            }
        case .looking:
            if app.startError != nil {
                return ActBar(model: model, next: "Try again", quiet: onWithout, action: model.startRuntime)
            }
            switch model.board {
            case .trouble(let device):
                // Bluetooth is no matter to a body on the screen.
                let on = model.simulatorHere ? skip : onWithout
                if case .system(let label, let url)? = device.fix {
                    return ActBar(model: model, next: label, quiet: on) { NSWorkspace.shared.open(url) }
                }
                return ActBar(model: model, next: on.label, action: on.action)
            case .found where model.onSimulator:
                return ActBar(model: model, next: "Waiting for a click", busy: true, quiet: (label: "I can’t see you", action: app.showSimulator))
            case .found: return ActBar(model: model, next: "Waiting for a tap", busy: true, quiet: skip)
            case .none: return ActBar(model: model, next: "Looking…", busy: true, quiet: model.onSimulator ? nil : skip)
            }
        }
    }
}

/// Act 5: how to use me. With the board, each lesson waits for it to be
/// done on the board; without one, they're shown.
struct HowToAct: View {
    @ObservedObject var model: OnboardingModel
    @ObservedObject var app: AppModel
    @Environment(\.stillMotion) private var still

    init(model: OnboardingModel) {
        self.model = model
        app = model.app
    }

    /// Its body is here: paired in act 4, or connected after a relaunch
    /// past it (which forgets the pairing, not the board).
    private var paired: Bool { model.hasBoard }

    var body: some View {
        ActFrame(title: paired ? "Try these on me" : "Here’s how we get along",
                 lead: paired ? "Or carry on, and find them later." : "You’ll try these on my body when we meet.",
                 bar: ActBar(model: model, next: "Got it")) {
            DeskRows {
                lesson(1, .tap, "\(tap) my screen", "I poke back. \(tap) a lot and I get grumpy.")
                lesson(2, .button, "\(model.onSimulator ? "Click" : "Press") my button",
                       (model.onSimulator ? "The small one on my right edge." : "The one on my side.") + " It takes you to the next agent waiting for you.")
                lesson(3, .amber, "\(tap) me when my top line is amber", paired && model.progress.practiceUp ? "It’s amber now, as if an agent were waiting."
                           : "I open that agent on your Mac. Hold \(model.onSimulator ? "a click" : "a finger") on me to say not now.")
                lesson(4, .talk, "Hold my button and talk", talkDetail, trouble: paired && app.status?.micTrouble != nil)
            }
        }
        // Its button is small on the screen: it lights up while it's the
        // thing to try.
        .onChange(of: buttonDue, initial: true) { _, due in app.showSimulatorButton(due) }
        .onDisappear { app.showSimulatorButton(false) }
        .task {
            // Without a board, the on-screen Boop shows the poke now and then.
            guard !paired, !still else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                model.feed.poke()
            }
        }
    }

    /// What a finger does to the board, the pointer does to the screen's.
    private var tap: String { model.onSimulator ? "Click" : "Tap" }

    /// The lessons its button does, to try now, on a body on the screen.
    private var buttonDue: Bool { model.onSimulator && paired && (due == .button || due == .talk) }

    /// The first lesson not done yet.
    private var due: Onboarding.Progress.Lesson? {
        [.tap, .button, .amber, .talk].first { !model.lessons.contains($0) }
    }

    private func lesson(_ number: Int, _ lesson: Onboarding.Progress.Lesson, _ title: String, _ detail: String, trouble: Bool = false) -> some View {
        ActRow(step: (number, model.lessons.contains(lesson), paired && due == lesson), title: title, sub: detail, trouble: trouble)
    }

    /// The talk lesson's line: what the Mac heard, or why it can't hear.
    private var talkDetail: String {
        guard paired else { return "Ask how your agents are doing, or just say hi. Talk on the Mac does the same." }
        if let why = app.status?.micTrouble { return why }
        return switch model.talk {
        case .heard(let words): "I heard “\(Self.quoted(words))”."
        case .nothing: "I didn’t catch that. Keep holding while you talk, then let go."
        case nil: "Ask how your agents are doing. macOS asks for the microphone, and your voice stays on this Mac."
        }
    }

    /// What was heard, as much as a line has room for, cut short at a word.
    static func quoted(_ words: String, most: Int = 72) -> String {
        guard words.count > most else { return words }
        let cut = words.prefix(most)
        return (cut.lastIndex(of: " ").map { String(cut[..<$0]) } ?? String(cut)) + "…"
    }
}
