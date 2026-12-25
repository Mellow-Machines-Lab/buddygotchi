import AppKit
import BoopKit
import SwiftUI

// Steps 1 and 2: who Boop is, and how it should be.

/// Step 1: Boop drops in (`ActBoop`) and says hi, with a name and a colour
/// you can change right there.
struct HelloAct: View {
    @ObservedObject var model: OnboardingModel
    @ObservedObject var app: AppModel
    @FocusState private var nameFocused: Bool
    @Environment(\.stillMotion) private var still
    @Environment(\.accessibilityReduceMotion) private var reduced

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
        let yours = app.setup.trimmedName != SetupDraft.firstName
        ActFrame(title: "Hi! I’m \(model.name).",
                 lead: issue ?? (yours ? "Other Boop owners may see my name, so don’t use yours."
                                 : "I watch your coding agents, and tell you when one needs you. Keep me like this, or change my name and colour."),
                 trouble: issue != nil, lines: 2,
                 bar: ActBar(model: model, enabled: app.setup.canContinueName) { model.saveName() }) {
            TextField("A name", text: Binding(get: { app.setup.name }, set: {
                app.setup.editName($0)
                model.nameError = nil
            }))
                .font(.boop(18))
                .multilineTextAlignment(.center)
                .textFieldStyle(.plain)
                .padding(.horizontal, Theme.gap)
                .frame(width: width, height: 46)
                .fieldBox(radius: Theme.cardRadius, focus: $nameFocused)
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
            HStack(spacing: 18) {
                ForEach(ColourPane.colors) { c in
                    Button { app.pick(color: c.id) } label: { ColourDot(color: c, size: 32, on: c.id == app.color) }
                        .buttonStyle(.plain)
                        .help(c.name)
                        .accessibilityLabel(c.name)
                        .accessibilityAddTraits(c.id == app.color ? .isSelected : [])
                }
            }
            .padding(.top, Theme.gapMid)
        }
        .opacity(still || reduced || model.greeted ? 1 : 0)
    }

    /// Moves the field editor's caret to the end of its text, wherever a
    /// window is editing one.
    static func caretToEnd() {
        for editor in NSApp.windows.compactMap({ $0.firstResponder as? NSTextView }) where editor.isFieldEditor {
            editor.selectedRange = NSRange(location: (editor.string as NSString).length, length: 0)
        }
    }
}

/// Step 2: Lively or Standard, the one real choice, and Boop's personality
/// when it's Lively. It writes with the Claude Code or Codex already on this
/// Mac, which it says here. With neither, it's Standard, and it says where
/// to get one, and looks again when you come back to it.
struct MannerAct: View {
    @ObservedObject var model: OnboardingModel
    @ObservedObject var app: AppModel

    init(model: OnboardingModel) {
        self.model = model
        app = model.app
    }

    var body: some View {
        let lively = model.lively
        ActFrame(title: "How should I be?", lead: "You can switch any time, in Settings.",
                 bar: ActBar(model: model, enabled: app.status != nil) { model.saveManner() }) {
            HStack(spacing: Theme.gapMid) {
                way("Lively", model.noTool ? "Needs Claude Code or Codex." : "I talk in my own words, with a personality you pick.",
                    model.pickedSoul?.sample ?? "", face: model.pickedSoul?.face ?? "happy", on: lively) { model.wantsLively = true }
                    .dimmed(model.noTool)
                    .disabled(model.noTool)
                way("Standard", "I react and cheer in recorded words.", "Nailed it. Next!", face: "happy", on: !lively) { model.wantsLively = false }
            }
            .fixedSize(horizontal: false, vertical: true)
            if model.noTool {
                DeskRows {
                    ActRow(title: "Want me Lively?", sub: "Get Claude Code or Codex, then switch me here or in Settings.") { GetOne() }
                }
            } else if lively, let soul = model.pickedSoul {
                SoulPicker(souls: model.souls, picked: soul.id, color: app.color, tile: CGSize(width: 84, height: 78), across: 7) { model.soul = $0 }
                plan
            } else {
                line("I use none of your plan. I still watch your agents, but I don’t write my own lines or learn at night.")
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if model.noTool { app.runtime?.refresh() }
        }
        .asksWriterTools(app)
    }

    /// One of the two ways, with how it sounds.
    private func way(_ title: String, _ detail: String, _ says: String, face: String, on: Bool, pick: @escaping () -> Void) -> some View {
        Button { withAnimation(.boopSettle) { pick() } } label: {
            HStack(alignment: .top, spacing: Theme.gapMid) {
                CutBoop(look: SmallBoop(mood: face), color: app.color, width: 58)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.boop(17))
                    Text(detail).font(.note).foregroundStyle(Theme.inkSoft)
                    Text("“\(says)”").font(.leadStrong).padding(.top, Theme.gapSnug)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(14)
            .tile(on: on)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// What Lively takes of your plan, or why it can't yet.
    @ViewBuilder private var plan: some View {
        if let tool = model.tool {
            switch app.status?.writerReady[tool] {
            case .signedOut:
                line("\(tool.title) is signed out. Until you sign in, I use recorded words.", trouble: true)
                Button("Sign in") { app.signIn(to: tool) }.buttonStyle(.deskSmall(.soft))
            case .cantStart:
                line("\(tool.title) doesn’t start on this Mac. Until you install it again, I use recorded words.", trouble: true)
            case .ready, nil:
                line("I use a tiny bit of your \(tool.title) plan to write my lines and to learn at night. I read bits of your chats, never code.")
            }
        }
    }

    private func line(_ words: String, trouble: Bool = false) -> some View {
        EvenLines { Text(words).font(.note).foregroundStyle(trouble ? Theme.clayInk : Theme.inkSoft).multilineTextAlignment(.center) }
            .frame(maxWidth: 580)
    }
}

extension View {
    /// A choice, or a picture, in a box of its own: ringed once it's the one.
    func tile(_ fill: Tone = Theme.raised, on: Bool, edge: Tone = Theme.ring) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return background(fill, in: shape)
            .overlay { if on { shape.strokeBorder(edge, lineWidth: 2) } }
            .contentShape(shape)
    }
}
