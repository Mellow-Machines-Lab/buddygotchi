import BoopKit
import SwiftUI

/// Lively, a page of Settings: who Boop should be (its soul) and what it
/// thinks with. Nothing changes until the button at its foot. Once it's on,
/// the way to turn it off is here too. With no agent tool on this Mac it
/// says what Lively needs instead. Onboarding's act is the same choice
/// (`MindAct`).
struct LivelyPane: View {
    @ObservedObject var model: AppModel
    /// Picked here, until the button saves them; nil, what's saved.
    @ViewState private var soul: String?
    @ViewState private var tool: WriterTool?
    /// "Turn off" was pressed once: it asks before it does.
    @ViewState private var leaving = false

    var body: some View {
        let found = model.status?.writerTools ?? [], picked = picked
        DeskPage(model: model, look: DeskLook(height: 205, boop: 90, foot: 119, light: model.ownLight, glow: 124, strength: 0.6,
                                              still: picked.map { SmallBoop(mood: $0.face) }, lift: -8)) {
            ZStack(alignment: .top) {
                DeskHeader(title: "Lively", back: model.goBack)
                if let picked, !found.isEmpty {
                    Text("“\(picked.sample)”").font(.deskButton).foregroundStyle(.white)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 26).frame(height: 34).padding(.top, 135)
                }
            }
        } paper: {
            FittedScroll {
                VStack(alignment: .leading, spacing: 12) {
                    if let status = model.status, let picked, !found.isEmpty { choice(status, picked, found) } else { NoTool() }
                }
                .padding(.bottom, Theme.gapMid)
            }
        }
        .asksWriterTools(model)
    }

    private var picked: Soul.Choice? {
        guard let status = model.status else { return nil }
        return status.souls.first { $0.id == soul ?? status.settings.soul } ?? status.souls.first
    }

    @ViewBuilder private func choice(_ status: Runtime.Status, _ picked: Soul.Choice, _ found: [WriterTool]) -> some View {
        let saved = status.settings.writer, on = status.settings.tier == .lively
        let with = tool ?? saved.flatMap { found.contains($0) ? $0 : nil } ?? WriterTool.offered(found, ready: status.writerReady) ?? found[0]
        if on, !status.writerSignedOut, let trouble = status.writerTrouble {
            Text(trouble).font(.deskLine).foregroundStyle(Theme.clayInk).fixedSize(horizontal: false, vertical: true)
        }
        SoulPicker(souls: status.souls, picked: picked.id, face: 32) { soul = $0 }
        Text(picked.about).font(.deskRow).fixedSize(horizontal: false, vertical: true)
        VStack(alignment: .leading, spacing: Theme.gapSnug) {
            ThinksWith(found: found, picked: with, ready: status.writerReady[with], signIn: { model.signIn(to: with) }, narrow: true) { tool = $0 }
            Text("Only a little: its small, fast model for a few words\(model.dreams ? ", and one longer think a night" : ""). It sees what I notice, what you tell me, and short bits of your chats, with the code cut out.")
                .font(.system(size: 11)).foregroundStyle(Theme.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
        if leaving {
            VStack(alignment: .leading, spacing: 10) {
                Text("\(model.name) keeps its faces, sounds and recorded words, and stops making up its own.")
                    .font(.deskLine).fixedSize(horizontal: false, vertical: true)
                AreYouSure(yes: "Turn off", no: "Keep it on") {
                    model.makeStandard()
                    model.goBack()
                } keep: { leaving = false }
            }
        } else {
            HStack(spacing: Theme.gapSnug) {
                if on { Button("Turn off") { leaving = true }.buttonStyle(.desk(.soft, height: 38, wide: true)).frame(width: 115) }
                Button(on ? "Save" : "Turn on") {
                    model.makeLively(with: with, soul: picked.id)
                    model.goBack()
                }
                .buttonStyle(.desk(.ink, height: 38, wide: true))
                .disabled(on && picked.id == status.soul?.id && with == saved)
            }
        }
    }
}

// MARK: - The parts, which onboarding shares

/// The pack's souls, four to a line: each one's face and name.
struct SoulPicker: View {
    let souls: [Soul.Choice]
    let picked: String
    /// How wide a face is: smaller in the window than in onboarding.
    var face: CGFloat = 46
    let pick: (String) -> Void
    private static let across = 4

    var body: some View {
        VStack(spacing: Theme.gapSnug) {
            ForEach(Array(stride(from: 0, to: souls.count, by: Self.across)), id: \.self) { start in
                HStack(spacing: Theme.gapSnug) {
                    ForEach(0..<Self.across, id: \.self) { i in
                        if start + i < souls.count { tile(souls[start + i]) } else { Color.clear.frame(maxWidth: .infinity, maxHeight: 0) }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Personality")
    }

    private func tile(_ soul: Soul.Choice) -> some View {
        let on = soul.id == picked
        return Button { pick(soul.id) } label: {
            VStack(spacing: Theme.gapTight) {
                MoodTile(mood: soul.face, size: face)
                Text(soul.name).font(.system(size: face < 40 ? 11 : 12, weight: on ? .medium : .regular))
                    .foregroundStyle(on ? Theme.ink : Theme.inkSoft)
                    .fixedSize()
            }
            .padding(.vertical, face < 40 ? 6 : Theme.gapSnug)
            .frame(maxWidth: .infinity)
            .background(Theme.raised.opacity(on ? 1 : 0.5), in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .strokeBorder(on ? Theme.ink : .clear, lineWidth: 1.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(soul.name): \(soul.about)")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// What Lively thinks with: a fact with one tool on this Mac, a choice
/// with both. A tool that's signed out, or doesn't run, is said here,
/// before Boop is given it to think with.
struct ThinksWith: View {
    let found: [WriterTool]
    let picked: WriterTool
    let ready: WriterReadiness?
    let signIn: () -> Void
    /// In the popover's column: the choice on a line of its own, no icon.
    var narrow = false
    let pick: (WriterTool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.gapTight) {
            if narrow {
                Text(found.count > 1 ? "I think with this, and it counts toward your plan" : "I think with your \(picked.title), and it counts toward your plan")
                    .font(.bodyMedium)
                    .fixedSize(horizontal: false, vertical: true)
                if found.count > 1 {
                    Segmented(label: "Thinks with", options: found.map { ($0, $0.title) }, chosen: Binding(get: { picked }, set: pick))
                        .padding(.vertical, Theme.gapTight)
                }
            } else { HStack(spacing: Theme.gapSnug) {
                Image(systemName: trouble == nil ? "person.crop.circle" : "exclamationmark.triangle.fill")
                    .font(.detailStrong).foregroundStyle(trouble == nil ? Theme.inkSoft : Theme.clayInk).frame(width: Theme.iconColumn)
                Text(found.count > 1 ? "I think with this, and it counts toward your plan:" : "I think with your \(picked.title), and it counts toward your plan")
                    .font(.body).foregroundStyle(Theme.inkSoft)
                if found.count > 1 {
                    Segmented(label: "Thinks with", options: found.map { ($0, $0.title) }, chosen: Binding(get: { picked }, set: pick))
                }
                Spacer(minLength: 0)
            } }
            if let trouble {
                HStack(alignment: .firstTextBaseline, spacing: Theme.gapSnug) {
                    Text(trouble).font(.body).foregroundStyle(Theme.clayInk)
                        .fixedSize(horizontal: false, vertical: true)
                    if ready == .signedOut { Button("Sign in", action: signIn).buttonStyle(.row) }
                    Spacer(minLength: 0)
                }
                .padding(.leading, narrow ? 0 : Theme.iconColumn)
            }
        }
    }

    private var trouble: String? {
        switch ready {
        case .signedOut: "\(picked.title) is signed out. Till you sign in, I use recorded words."
        case .cantStart: "\(picked.title) doesn't start on this Mac. Install it again, or I use my recorded words."
        case .ready, nil: nil
        }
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
        Card(padding: Theme.gutter) {
            VStack(alignment: .leading, spacing: Theme.gapSnug) {
                Text("Lively needs Claude Code or Codex").font(.boopHeading)
                Text("They're AI tools that write code, and Boop thinks with the one you have. Neither is on this Mac yet. "
                    + "Install one and sign in to it, then come back here. Until then Boop reacts, cheers and speaks in recorded words.")
                    .font(.body).foregroundStyle(Theme.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: Theme.gapSnug) {
                    ForEach(WriterTool.allCases, id: \.self) { tool in
                        Button("Get \(tool.title)") { NSWorkspace.shared.open(tool.home) }.buttonStyle(.row)
                    }
                }
                .padding(.top, Theme.gapTight)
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
