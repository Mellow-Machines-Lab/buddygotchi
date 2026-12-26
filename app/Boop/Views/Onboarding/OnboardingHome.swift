import BoopKit
import SwiftUI

/// Step 3: where Boop lives, this Mac or its gadget. This Mac is picked, as
/// most people have no gadget, and macOS asks about Bluetooth only once you
/// pick the gadget and press Next.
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
        ActFrame(title: "Where should I live?", lead: "You can change this any time, in Settings.", bar: ActBar(model: model, action: model.saveHome)) {
            HStack(spacing: Theme.gapMid) {
                place(.mac, "Up in the menu bar.")
                // A run with no way to reach a gadget doesn't offer one.
                if app.seekable {
                    place(.gadget, model.hasGadget ? "On your desk. I’m here already." : "On your desk. Plug it in, and I’ll look for it.")
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func place(_ home: AppModel.Home, _ detail: String) -> some View {
        let on = model.wantsGadget == (home == .gadget)
        return Button { withAnimation(.boopSettle) { model.wantsGadget = home == .gadget } } label: {
            VStack(alignment: .leading, spacing: 0) {
                HomePicture(home: home, color: app.color, size: 0.96)
                    .frame(height: 132)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                Text(home.title).font(.leadStrong).padding(.top, Theme.gapMid)
                Text(detail).font(.note).foregroundStyle(Theme.inkSoft)
            }
            .frame(maxWidth: 286, alignment: .leading)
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
