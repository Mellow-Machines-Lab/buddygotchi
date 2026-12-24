import AppKit
import BoopKit
import SwiftUI

/// Talking to Boop from the window: what it hears as you say it or type it,
/// that it thinks, and its answer. The core runs push-to-talk; this only
/// follows it.
@MainActor
final class TalkState: ObservableObject {
    enum Phase: Equatable {
        case off, listening, typing, thinking, answer(String), nothing

        var answered: Bool { if case .answer = self { true } else { false } }
    }
    @Published var phase = Phase.off
    /// Your words so far.
    @Published var words = ""
    /// What you're typing to it, not sent yet.
    @Published var draft = ""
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
        guard phase == .listening else {
            // What you typed stays while Boop thinks about it.
            if phase == .off { self.words = "" }
            return
        }
        guard let words else { return phase = .nothing }
        think(about: words)
    }

    /// You began to type: the mic's bars and "Didn't catch that" make way.
    /// An answer on the screen stays while you type the next thing.
    func typing() {
        voice.hush()
        if [.off, .listening, .nothing].contains(phase) { phase = .typing }
    }

    /// What you typed, on its way to Boop; nil with nothing in it.
    func send() -> String? {
        let words = draft.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !words.isEmpty else { return nil }
        draft = ""
        think(about: words)
        return words
    }

    func end() {
        wait?.cancel()
        (phase, draft) = (.off, "")
    }

    private func think(about words: String) {
        wait?.cancel()
        (self.words, phase) = (words, .thinking)
        wait = Task { [weak self] in
            try? await Task.sleep(for: Self.answerWithin)
            // It answered with its face alone. The next thing you're typing stays.
            if !Task.isCancelled, let self, self.phase == .thinking { self.phase = self.draft.isEmpty ? .off : .typing }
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
                Capsule().fill(color).frame(width: 6, height: 8 + 43 * CGFloat(newest[abs(i - middle)]))
            }
        }
        .frame(height: 51)
        .animation(.linear(duration: 0.08), value: voice.latest)
        .accessibilityHidden(true)
    }
}

/// The whole window while you talk to Boop: Boop, your words under it, a
/// field to type them in instead, and what you can do next.
struct TalkPage: View {
    @ObservedObject var model: AppModel
    @ObservedObject var talk: TalkState

    @FocusState private var writing: Bool

    /// The mic can't be used, and why. It's no trouble to someone typing.
    private var trouble: String? { model.listening || talk.phase != .listening ? nil : model.status?.micTrouble }
    private var typed: Bool { talk.draft.contains { !$0.isWhitespace } }

    var body: some View {
        DeskPage(model: model, look: look) {
            VStack(spacing: 0) {
                DeskHeader(title: model.name) {
                    if let doing { Text(doing).font(.boop(14)).foregroundStyle(Theme.nightSoft) }
                }
                Spacer(minLength: 0)
            }
            .overlay(alignment: .top) { said.padding(.top, Self.words) }
        } paper: {
            VStack(spacing: Theme.gapMid) {
                field
                HStack(spacing: 10) { buttons }
            }
            .padding(.top, 4)
        }
        .task { writing = true }
    }

    private var look: DeskLook {
        var light = model.ownLight
        if case .answer = talk.phase { light = Color(hex: Palette.lights[0]) }
        let foot = Self.words - 26
        return DeskLook(height: Self.scene, boop: foot * 0.71, foot: foot, light: light, glow: foot + 5, strength: 0.6)
    }

    /// The scene's height over the field and the buttons, and where the
    /// words under Boop start: six lines of them fit above the sheet.
    private static let scene = Theme.height - 144
    private static let words = scene - DeskLook.overlap - 114
    /// The field's and the buttons' height, and the light button's width.
    private static let control: CGFloat = 38, leave: CGFloat = 115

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
                case .typing: EmptyView()
                case .off, .listening:
                    VoiceBars(voice: talk.voice, color: model.ownLight)
                    if !talk.words.isEmpty { line(talk.words) }
                }
            }
        }
        .animation(.boopSettle, value: talk.phase)
    }

    private func line(_ words: String) -> some View {
        Text(words).font(words.count > 90 ? .boop(14, .bold) : .deskTitle)
            .multilineTextAlignment(.center)
            .lineLimit(6).truncationMode(.head)  // cut: only while you say it, its latest words shown
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Theme.deskGutter)
    }

    /// Has the focus as the page opens, so you can just start to type: the
    /// first letter turns the mic off.
    private var field: some View {
        TextField("\(talk.phase == .listening && trouble == nil ? "Or type" : "Type") to \(model.name)", text: Binding(get: { talk.draft }, set: { new in
            guard new != talk.draft else { return }
            talk.draft = new
            if typed { model.startTyping() }
        }))
        .font(.deskRow)
        .padding(.horizontal, 14)
        .frame(height: Self.control)
        .fieldBox(Theme.tabs, radius: 13, focus: $writing)
        .onSubmit { if typed { model.sendTyped() } }
        .accessibilityLabel("Type to \(model.name)")
    }

    @ViewBuilder private var buttons: some View {
        let leave = Button(talk.phase.answered && !typed ? "Done" : "Cancel") {
            if trouble != nil { model.dismissMicTrouble() }
            model.endTalk()
        }
        .buttonStyle(.desk(.soft, height: Self.control, wide: true))
        if let next {
            leave.frame(width: Self.leave)
            Button(next.label, action: next.act).buttonStyle(.desk(.ink, height: Self.control, wide: true)).keyboardShortcut(.defaultAction)
        } else {
            leave
        }
    }

    /// What the dark button and Return do: send what you typed before
    /// anything else, and nothing while Boop thinks.
    private var next: (label: String, act: () -> Void)? {
        if typed { return ("Send", model.sendTyped) }
        if let trouble {
            guard let page = SpeechListener.settings(for: trouble) else { return ("Try again", model.startTalking) }
            return ("Open Settings", { NSWorkspace.shared.open(page) })
        }
        switch talk.phase {
        case .thinking: return nil
        case .answer, .typing: return ("Talk", model.startTalking)
        case .nothing: return ("Try again", model.startTalking)
        case .off, .listening: return ("Send", model.sendTalk)
        }
    }
}
