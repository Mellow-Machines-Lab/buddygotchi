import AppKit
import BoopKit
import SwiftUI

/// Talking to Boop from the window: what it hears as you say it, that it
/// thinks, and its answer. The core runs push-to-talk; this only follows it.
@MainActor
final class TalkState: ObservableObject {
    enum Phase: Equatable { case off, listening, thinking, answer(String), nothing }
    @Published var phase = Phase.off
    /// Your words so far.
    @Published var words = ""
    let voice = VoiceLevels()
    private var wait: Task<Void, Never>?

    /// The longest an answer is waited for: a written one takes a few seconds.
    private static let answerWithin: Duration = .seconds(12)

    func start() {
        wait?.cancel()
        (phase, words) = (.listening, "")
        voice.hush()
    }

    /// The mic is off, and this is what it heard. A talk that didn't begin
    /// in the window (the board's button) ends there.
    func sent(_ words: String?) {
        voice.hush()
        guard phase == .listening else { return self.words = "" }
        guard let words else { return phase = .nothing }
        (self.words, phase) = (words, .thinking)
        wait = Task { [weak self] in
            try? await Task.sleep(for: Self.answerWithin)
            // It answered with its face alone.
            if !Task.isCancelled, let self, self.phase == .thinking { self.phase = .off }
        }
    }

    func answered(_ words: String) {
        // Its first word, then the line it thought up.
        switch phase {
        case .thinking, .answer: break
        default: return
        }
        wait?.cancel()
        phase = .answer(words)
    }
}

/// How loud you've been, the latest last: by itself, as it changes many
/// times a second and only the bars show it.
@MainActor
final class VoiceLevels: ObservableObject {
    @Published private(set) var latest = quiet
    private static let quiet = [Float](repeating: 0, count: 17)

    func heard(_ level: Float) { latest = latest.dropFirst() + [level] }
    func hush() { if latest != Self.quiet { latest = Self.quiet } }
}

/// Your voice, from its latest in the middle outwards.
private struct VoiceBars: View {
    @ObservedObject var voice: VoiceLevels
    let color: Color

    var body: some View {
        let newest = Array(voice.latest.reversed()), middle = newest.count / 2
        HStack(spacing: 6) {
            ForEach(newest.indices, id: \.self) { i in
                Capsule().fill(color).frame(width: 6, height: 8 + 52 * CGFloat(newest[abs(i - middle)]))
            }
        }
        .frame(height: 60)
        .animation(.linear(duration: 0.08), value: voice.latest)
        .accessibilityHidden(true)
    }
}

/// The whole window while you talk to Boop: Boop, your words under it, and
/// what you can do next.
struct TalkPage: View {
    @ObservedObject var model: AppModel
    @ObservedObject var talk: TalkState

    /// The mic can't be used, and why.
    private var trouble: String? { model.listening ? nil : model.status?.micTrouble }

    var body: some View {
        DeskPage(model: model, look: look) {
            VStack(spacing: 0) {
                DeskHeader(title: model.name) {
                    if let doing { Text(doing).font(.boop(16)).foregroundStyle(Theme.nightSoft) }
                }
                Spacer(minLength: 0)
            }
            .overlay(alignment: .top) { said.padding(.top, 372) }
        } paper: {
            HStack(spacing: 10) { buttons }.padding(.top, 6)
        }
    }

    private var look: DeskLook {
        var light = model.ownLight
        if case .answer = talk.phase { light = Color(hex: Palette.lights[0]) }
        return DeskLook(height: 596, boop: 248, foot: 330, light: light, glow: 336, strength: 0.6)
    }

    private var doing: String? {
        if trouble != nil { return nil }
        if model.listening || talk.phase == .listening { return "Listening" }
        return talk.phase == .thinking ? "Thinking" : nil
    }

    private var said: some View {
        VStack(spacing: Theme.gap) {
            if let trouble {
                line(SpeechListener.settings(for: trouble) == nil ? trouble : "The microphone is off for Boop")
            } else {
                switch talk.phase {
                case .thinking: line(talk.words).foregroundStyle(Theme.nightSoft)
                case .answer(let words): line(words)
                case .nothing: line("Didn’t catch that")
                case .off, .listening:
                    VoiceBars(voice: talk.voice, color: model.ownLight)
                    if !talk.words.isEmpty { line(talk.words) }
                }
            }
        }
        .animation(.boopSettle, value: talk.phase)
    }

    private func line(_ words: String) -> some View {
        Text(words).font(words.count > 90 ? .boop(17, .bold) : .deskTitle)
            .multilineTextAlignment(.center)
            .lineLimit(6).truncationMode(.head)  // cut: only while you say it, its latest words shown
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Theme.gutter)
    }

    @ViewBuilder private var buttons: some View {
        if let trouble {
            cancel("Cancel") { model.dismissMicTrouble(); model.endTalk() }
            if let page = SpeechListener.settings(for: trouble) {
                go("Open Settings") { NSWorkspace.shared.open(page) }
            } else {
                go("Try again", model.startTalking)
            }
        } else {
            switch talk.phase {
            case .thinking:
                Button("Cancel", action: model.endTalk).buttonStyle(.desk(.soft, height: 44, wide: true))
            case .answer:
                cancel("Done", model.endTalk)
                go("Talk", model.startTalking)
            case .nothing:
                cancel("Cancel", model.endTalk)
                go("Try again", model.startTalking)
            case .off, .listening:
                cancel("Cancel", model.endTalk)
                go("Send", model.sendTalk)
            }
        }
    }

    private func cancel(_ label: String, _ act: @escaping () -> Void) -> some View {
        Button(label, action: act).buttonStyle(.desk(.soft, height: 44, wide: true)).frame(width: 134)
    }

    private func go(_ label: String, _ act: @escaping () -> Void) -> some View {
        Button(label, action: act).buttonStyle(.desk(.ink, height: 44, wide: true)).keyboardShortcut(.defaultAction)
    }
}
