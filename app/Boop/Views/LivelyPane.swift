import BoopKit
import SwiftUI

/// Lively, a page of Settings: who Boop should be (its soul), what it thinks
/// with and what it speaks with. Until it's on, nothing changes before the
/// button at its foot; once it is, a pick is kept at once, and the way to
/// turn it off is here too. With no agent tool on this Mac it says what
/// Lively needs instead. Onboarding's act is the same choice (`MindAct`).
struct LivelyPane: View {
    @ObservedObject var model: AppModel

    /// Picked here, until the button saves them; nil, what's saved.
    @ViewState private var soul: String?
    @ViewState private var tool: WriterTool?
    @ViewState private var choosing = false
    /// "Turn off" was pressed once: it asks before it does.
    @ViewState private var leaving = false

    var body: some View {
        let found = model.status?.writerTools ?? [], picked = picked, on = model.status?.settings.tier == .lively
        DeskPage(model: model, look: DeskLook(height: 204, boop: 118, foot: 133, light: model.ownLight, glow: 124, glowWidth: 300, strength: 0.6,
                                              still: SmallBoop(mood: found.isEmpty ? "curious" : picked?.face ?? "happy"), lift: -8)) {
            ZStack(alignment: .top) {
                DeskHeader(title: "Lively", back: model.goBack) {
                    // Not while it can't write, which the page says below.
                    if on, !model.livelyTrouble {
                        HStack(spacing: 6) {
                            StateDot(tone: Theme.sageSignal)
                            Text("On").font(.deskRowStrong)
                        }
                        .transition(.opacity)
                    }
                }
                if let picked, !found.isEmpty {
                    Text("“\(picked.sample)”").font(.bodyStrong).foregroundStyle(.white)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, Theme.gutter).frame(height: 36).padding(.top, 142)
                }
            }
        } paper: {
            FittedScroll(folds: 1) {
                Group {
                    if let status = model.status, let picked, !found.isEmpty {
                        LivelyChoices(status: status, picked: picked, with: with(status, found), found: found, color: model.color,
                                      voice: model.speaksWithKey ? "ElevenLabs" : "Recorded voice", choosing: $choosing, leaving: $leaving,
                                      soul: { pick(soul: $0, status) }, tool: { pick(tool: $0, status) }, act: act)
                    } else {
                        NoTool()
                    }
                }
                .padding(.bottom, Theme.gap)
            }
        }
        .asksWriterTools(model)
        .looksForSpeechKey(model)
    }

    private var picked: Soul.Choice? {
        guard let status = model.status else { return nil }
        return status.souls.first { $0.id == soul ?? status.settings.soul } ?? status.souls.first
    }

    private func with(_ status: Runtime.Status, _ found: [WriterTool]) -> WriterTool {
        tool ?? status.settings.writer.flatMap { found.contains($0) ? $0 : nil } ?? WriterTool.offered(found, ready: status.writerReady) ?? found[0]
    }

    private func pick(soul id: String, _ status: Runtime.Status) {
        soul = id
        if status.settings.tier == .lively { model.makeLively(with: with(status, status.writerTools), soul: id) }
    }

    private func pick(tool new: WriterTool, _ status: Runtime.Status) {
        tool = new
        withAnimation(.boopSettle) { choosing = false }
        if status.settings.tier == .lively, let picked { model.makeLively(with: new, soul: picked.id) }
    }

    private func act(_ what: LivelyChoices.Act) {
        guard let status = model.status, let picked else { return }
        switch what {
        case .turnOn:
            // It stays here, to see that it's on.
            withAnimation(.boopSettle) { model.makeLively(with: with(status, status.writerTools), soul: picked.id) }
        case .turnOff:
            model.makeStandard()
            model.pane = .settings
        case .voice: model.pane = .voice
        case .signIn: model.signIn(to: with(status, status.writerTools))
        }
    }
}

/// What's on Lively's sheet, a little closer where it wouldn't fit.
private struct LivelyChoices: View {
    enum Act { case turnOn, turnOff, voice, signIn }

    let status: Runtime.Status
    let picked: Soul.Choice
    let with: WriterTool
    let found: [WriterTool]
    let color: Int
    let voice: String
    @Binding var choosing: Bool
    @Binding var leaving: Bool
    let soul: (String) -> Void
    let tool: (WriterTool) -> Void
    let act: (Act) -> Void
    @Environment(\.paneFold) private var fold

    var body: some View {
        let on = status.settings.tier == .lively
        VStack(alignment: .leading, spacing: fold == 0 ? Theme.gapMid : Theme.gapSnug) {
            if on, !status.writerSignedOut, let trouble = status.writerTrouble {
                Text(trouble).font(.deskLine).foregroundStyle(Theme.clayInk).fixedSize(horizontal: false, vertical: true)
            }
            SoulPicker(souls: status.souls, picked: picked.id, color: color, tile: CGSize(width: 74, height: fold == 0 ? 74 : 64), pick: soul)
            Text(picked.about).font(.deskRow).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
            rows
            Text("It uses a little of your plan. It reads what I notice, what you tell me and short bits of your chats, never code.")
                .font(.deskSub).foregroundStyle(Theme.inkSoft).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
            if !on {
                Button("Turn on") { act(.turnOn) }.buttonStyle(.desk(.ink, height: Theme.buttonMain, wide: true))
            } else if leaving {
                VStack(spacing: Theme.gapSnug) {
                    Text("I’ll keep my faces, sounds and recorded words.").font(.deskSub)
                    AreYouSure(yes: "Turn off", no: "Keep it on") { act(.turnOff) } keep: { leaving = false }
                }
                .frame(maxWidth: .infinity)
            } else {
                QuietDanger(title: "Turn off Lively") { leaving = true }
            }
        }
    }

    private var rows: some View {
        let ready = status.writerReady[with]
        let trouble: String? = switch ready {
        case .signedOut: "Signed out. Until you sign in, I use recorded words."
        case .cantStart: "It doesn’t start on this Mac. Install it again."
        case .ready, nil: nil
        }
        return DeskRows {
            DeskRow(title: "Thinks with", sub: trouble, trouble: trouble != nil) {
                if ready == .signedOut { Button("Sign in") { act(.signIn) }.buttonStyle(.deskSmall(.ink)) }
                if found.count > 1 {
                    Button { withAnimation(.boopSettle) { choosing.toggle() } } label: { Opens(value: with.title) }.buttonStyle(.plain)
                } else {
                    Text(with.title).font(.deskRow).foregroundStyle(Theme.inkSoft)
                }
            }
            if choosing, found.count > 1 {
                ForEach(found, id: \.self) { each in PickRow(title: each.title, on: each == with) { tool(each) }.padding(.leading, Theme.gap) }
            }
            OpensRow(title: "Speaks with", value: voice) { act(.voice) }
        }
    }
}

// MARK: - The parts, which onboarding shares

/// The pack's souls, so many to a line and the last line centred, its tiles
/// wider to fill it: each one's face and name.
struct SoulPicker: View {
    let souls: [Soul.Choice]
    let picked: String
    var color = 0
    /// Smaller in the window than in onboarding.
    var tile = CGSize(width: 74, height: 74)
    var across = 4
    let pick: (String) -> Void

    var body: some View {
        VStack(spacing: Theme.gapSnug) {
            ForEach(Array(stride(from: 0, to: souls.count, by: across)), id: \.self) { start in
                HStack(spacing: Theme.gapSnug) {
                    ForEach(souls[start..<min(start + across, souls.count)]) { one($0) }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Personality")
    }

    private func one(_ soul: Soul.Choice) -> some View {
        let on = soul.id == picked, shape = RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
        return Button { pick(soul.id) } label: {
            VStack(spacing: 6) {
                CutBoop(look: SmallBoop(mood: soul.face), color: color, width: tile.height * 0.62)
                    .frame(height: tile.height * 0.5)
                Text(soul.name).font(.system(size: 11, weight: on ? .semibold : .regular))
                    .foregroundStyle(on ? Theme.ink : Theme.inkSoft)
                    .fixedSize()
            }
            .frame(minWidth: tile.width, maxWidth: tile.width * 1.4, minHeight: tile.height, maxHeight: tile.height)
            .background(Theme.raised, in: shape)
            .overlay { if on { shape.strokeBorder(Theme.ring, lineWidth: 2) } }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(soul.name): \(soul.about)")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

extension View {
    /// Asks each tool on this Mac whether it's signed in as this shows, and
    /// as you come back from signing in.
    func asksWriterTools(_ model: AppModel) -> some View {
        task { model.runtime?.checkWriterTools() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                model.runtime?.checkWriterTools()
            }
    }
}

/// Lively has nothing to think with yet: what it needs, and where to get it.
struct NoTool: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.gapSnug) {
            Text("Lively needs Claude Code or Codex").font(.deskHeading)
            Text("I think with the one you have, and neither is on this Mac yet. Install one and sign in, then come back.")
                .font(.deskRow).foregroundStyle(Theme.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
            DeskRows {
                ForEach(WriterTool.allCases, id: \.self) { tool in
                    DeskRow(title: tool.title) { Button("Get it") { Outside.open(tool.home) }.buttonStyle(.deskSmall(.soft)) }
                }
            }
        }
    }
}

extension WriterTool {
    /// The one to offer first: the first that says it's ready, else the
    /// first here.
    static func offered(_ found: [WriterTool], ready: [WriterTool: WriterReadiness]) -> WriterTool? {
        found.first { ready[$0] == .ready } ?? found.first
    }

    /// Where to get it.
    var home: URL {
        switch self {
        case .claude: URL(string: "https://claude.com/claude-code")!
        case .codex: URL(string: "https://openai.com/codex/")!
        }
    }
}
