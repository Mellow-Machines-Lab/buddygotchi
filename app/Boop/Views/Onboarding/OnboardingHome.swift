import BoopKit
import SwiftUI

/// Step 3: how much of Boop you see on your Mac, and the gadget for your
/// desk, which most people don't have: one small line, and macOS asks about
/// Bluetooth only once you press Connect.
struct HomeAct: View {
    @ObservedObject var model: OnboardingModel
    @ObservedObject var app: AppModel

    init(model: OnboardingModel) {
        self.model = model
        app = model.app
    }

    var body: some View {
        if model.progress.gadget == .none { home } else { gadget }
    }

    private var home: some View {
        ActFrame(title: "This is where I live", lead: "On your Mac. Pick how much you see of me.", bar: ActBar(model: model)) {
            HStack(spacing: Theme.gapMid) {
                place("The app and the sidebar", "I’m at the side of your screen, too.", side: true)
                place("Just the app", "I’m only up in the menu bar.", side: false)
            }
            .fixedSize(horizontal: false, vertical: true)
            if app.seekable {
                DeskRows {
                    ActRow(title: model.hasGadget ? "I’m on your desk, too" : "Have my gadget for your desk?",
                           sub: model.hasGadget ? "Hold my button to talk." : "Plug it in, and I’ll live there too. You can do this any time.") {
                        if model.hasGadget {
                            Image(systemName: "checkmark.circle.fill").font(.system(size: 20)).foregroundStyle(Theme.sageSignal).accessibilityLabel("Connected")
                        } else {
                            Button("Connect") { model.connectGadget() }.buttonStyle(.deskSmall(.soft))
                        }
                    }
                }
            }
        }
    }

    private func place(_ title: String, _ detail: String, side: Bool) -> some View {
        let on = app.stackOn == side
        return Button { withAnimation(.boopSettle) { app.change { $0.stack.on = side } } } label: {
            VStack(alignment: .leading, spacing: 0) {
                TinyDesktop(stack: side, color: app.color, size: 0.88, app: true)
                Text(title).font(.leadStrong).padding(.top, Theme.gapMid)
                Text(detail).font(.note).foregroundStyle(Theme.inkSoft)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .tile(on: on)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: The gadget

    /// Looking for it, a tap on it joins it, and none turning up is no dead end.
    private var gadget: some View {
        let words = words
        return ActFrame(title: words.title, lead: words.lead, trouble: words.trouble, bar: bar)
            .animation(.boopPop, value: model.board)
            .task(id: model.board) { await model.beckon() }
            .task(id: model.looks) { await model.looksTooLong() }
    }

    /// The title, the line under it, and whether that's something wrong.
    private typealias Words = (title: String, lead: String, trouble: Bool)

    private var words: Words {
        if model.progress.gadget == .joined {
            if let update { return update }
            if model.voiceless { return ("I’ve lost my voice", "There’s no voice file on my card. I still show you everything, and Settings says how to fix it.", false) }
            return ("There you are!", "Hold my button to talk. When I turn amber, tap me, and I take you to the agent that needs you.", false)
        }
        if let problem = app.startError { return ("I couldn’t start", problem, false) }
        switch model.board {
        case .found: return ("Tap my screen on your desk", "I’m the one holding up “\(Runtime.Greeting.tapMe)”.", false)
        case .trouble: return ("I’ll stay on your Mac", "I need Bluetooth to find my gadget. You can turn it on later, in System Settings.", false)
        case .none:
            return model.tookLong ? ("No gadget nearby", "That’s fine, I’m on your Mac. Got one? Plug it in and look again, now or in Settings.", false)
                : ("Looking for my gadget…", "Keep it plugged in and close by.", false)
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

    private var bar: ActBar {
        let without = (label: "Carry on without it", action: { model.next() })
        if model.progress.gadget == .joined {
            let later = (label: "Later", action: { model.next() })
            return switch app.firmwareWrite {
            case .idle where app.firmwareOffer != nil: ActBar(model: model, next: "Update", quiet: later) { app.updateFirmware() }
            case .failed: ActBar(model: model, next: "Try again", quiet: later) { app.updateFirmware() }
            case .writing: ActBar(model: model, next: "Updating", busy: true)
            case .idle, .done: ActBar(model: model)
            }
        }
        if app.startError != nil { return ActBar(model: model, next: "Try again", quiet: without, action: model.startRuntime) }
        switch model.board {
        case .found: return ActBar(model: model, next: "Waiting for a tap", busy: true, quiet: without)
        case .trouble(let device):
            guard case .system(_, let url)? = device.fix else { return ActBar(model: model) }
            return ActBar(model: model, quiet: ("Open System Settings", { Outside.open(url) }))
        case .none:
            return model.tookLong ? ActBar(model: model, quiet: ("Look again", { model.lookAgain() }))
                : ActBar(model: model, next: "Looking…", busy: true, quiet: without)
        }
    }
}
