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
    private static let quiet = [Float](repeating: 0, count: 10)

    func heard(_ level: Float) { latest = latest.dropFirst() + [level] }
    func hush() { if latest != Self.quiet { latest = Self.quiet } }
}

/// Your voice, the latest last.
private struct VoiceBars: View {
    @ObservedObject var voice: VoiceLevels
    let color: Color

    var body: some View {
        HStack(spacing: 3) {
            ForEach(voice.latest.indices, id: \.self) { i in
                Capsule().fill(color).frame(width: 3, height: 5 + 21 * CGFloat(voice.latest[i]))
            }
        }
        .frame(height: 26)
        .animation(.linear(duration: 0.08), value: voice.latest)
        .accessibilityHidden(true)
    }
}

/// The whole window while you talk to Boop, all glass: Boop, your words or
/// its answer under it, and one field that does everything: type in it, or
/// use its mic.
struct TalkPage: View {
    @ObservedObject var model: AppModel
    @ObservedObject var talk: TalkState

    @FocusState private var writing: Bool

    /// The mic can't be used, and why. It's no trouble to someone typing.
    private var trouble: String? { model.listening || talk.phase != .listening ? nil : model.status?.micTrouble }
    private var typed: Bool { talk.draft.contains { !$0.isWhitespace } }

    var body: some View {
        GlassPage(model: model, look: look) {
            ZStack(alignment: .top) {
                DeskHeader(title: "Talk", back: leave) {
                    if let doing { Text(doing).font(.deskRow).foregroundStyle(Theme.nightSoft) }
                }
                said.padding(.top, 350)
                VStack(spacing: Theme.gapMid) {
                    if let trouble { offMic(trouble) }
                    field
                }
                .padding(Theme.deskGutter)
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
        .task { writing = true }
    }

    private var look: DeskLook {
        DeskLook(height: Theme.height, boop: 220, foot: 300, light: talk.phase.answered ? Color(hex: Palette.lights[0]) : model.ownLight,
                 glow: 300, strength: 0.65)
    }

    private var doing: String? {
        if trouble != nil { return nil }
        if listening { return "Listening" }
        return talk.phase == .thinking ? "Thinking" : nil
    }

    private var listening: Bool { trouble == nil && (model.listening || talk.phase == .listening) }

    /// Your words where Boop's answer will be; once it answers, they're over it.
    private var said: some View {
        VStack(spacing: 6) {
            Text(talk.phase.answered ? talk.words : " ").font(.deskSub).foregroundStyle(Theme.nightSoft)
                .lineLimit(1)  // cut: what you said yourself, a moment ago
            if trouble == nil {
                switch talk.phase {
                case .thinking: line(talk.words).foregroundStyle(Theme.nightSoft)
                case .answer(let words): line(words)
                case .nothing: line("Didn’t catch that")
                case .typing: if !typed { hint }
                case .off, .listening: if talk.words.isEmpty { hint } else { line(talk.words) }
                }
            }
        }
        .padding(.horizontal, 28)
        .animation(.boopSettle, value: talk.phase)
    }

    private var hint: some View { line("Ask how your agents are doing").foregroundStyle(Theme.nightSoft) }

    private func line(_ words: String) -> some View {
        Text(words).font(words.count > 90 ? .boop(14) : .boop(18))
            .multilineTextAlignment(.center)
            .lineLimit(6).truncationMode(.head)  // cut: only while you say it, its latest words shown
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
    }

    /// The mic can't be used. Typing still works.
    private func offMic(_ trouble: String) -> some View {
        let page = SpeechListener.settings(for: trouble)
        return HStack(spacing: 5) {
            Text(page == nil ? trouble : "The microphone is off for Boop.").fixedSize(horizontal: false, vertical: true)
            if let page {
                Button("Turn it on") { Outside.open(page) }.buttonStyle(.plain)
                    .fontWeight(.semibold).foregroundStyle(Color(hex: Palette.ringDark))
            }
        }
        .font(.deskRow).foregroundStyle(Theme.nightSoft).multilineTextAlignment(.center)
    }

    /// Has the focus as the page opens, so you can just start to type: the
    /// first letter turns the mic off.
    private var field: some View {
        HStack(spacing: Theme.gapSnug) {
            if listening, !typed { VoiceBars(voice: talk.voice, color: Color(hex: Palette.ringDark)) }
            TextField("", text: Binding(get: { talk.draft }, set: { new in
                guard new != talk.draft else { return }
                talk.draft = new
                if typed { model.startTyping() }
            }))
                // The system's own prompt is too dark on the glass.
                .background(alignment: .leading) {
                    if talk.draft.isEmpty { Text("\(listening ? "Or type" : "Type") to \(model.name)").foregroundStyle(Theme.nightSoft).accessibilityHidden(true) }
                }
                // And its selection's colours are for paper.
                .environment(\.colorScheme, .dark)
                .textFieldStyle(.plain).font(.deskRow).foregroundStyle(.white).tint(Color(hex: Palette.ringDark))
                .focused($writing)
                .onSubmit(next)
                .accessibilityLabel("Type to \(model.name)")
            if typed {
                button("arrow.up", "Send", act: model.sendTyped)
            } else if listening {
                button("xmark", "Cancel", quiet: true, act: leave)
                button("arrow.up", "Send", act: model.sendTalk)
            } else if talk.phase == .thinking {
                button("xmark", "Cancel", quiet: true, act: leave)
            } else {
                button("mic", "Talk", quiet: trouble != nil, act: model.startTalking)
            }
        }
        // On the glass by day too: selected text stays readable.
        .environment(\.colorScheme, .dark)
        .padding(.leading, Theme.gap).padding(.trailing, 6)
        .frame(height: 44)
        .background(Theme.nightButton, in: Capsule())
    }

    private func button(_ symbol: String, _ label: String, quiet: Bool = false, act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Image(systemName: symbol).font(.system(size: 13, weight: .bold))
                .foregroundStyle(quiet ? .white : Color(hex: Palette.inkLight))
                .frame(width: 32, height: 32)
                .background(quiet ? Color(hex: "#2D3548") : .white, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(label).accessibilityLabel(label)
    }

    /// Back to the window as it was.
    private func leave() {
        if trouble != nil { model.dismissMicTrouble() }
        model.endTalk()
    }

    /// What Return does: sends what you typed before anything else, and
    /// nothing while Boop thinks.
    private func next() {
        if typed { return model.sendTyped() }
        if listening { return model.sendTalk() }
        if trouble == nil, talk.phase != .thinking { model.startTalking() }
    }
}
