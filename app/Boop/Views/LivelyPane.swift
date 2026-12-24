import BoopKit
import SwiftUI

/// The step between Standard and Lively, a page of Settings: who Boop
/// should be (its soul) and what it thinks with. Nothing changes until the
/// button at its foot. With no agent tool on this Mac it says what Lively
/// needs instead. Onboarding's act is the same choice (`MindAct`).
struct LivelyPane: View {
    @ObservedObject var model: AppModel
    var maxHeight: CGFloat
    /// Picked here, until the button saves them; nil, what's saved.
    @ViewState private var soul: String?
    @ViewState private var tool: WriterTool?

    var body: some View {
        let found = model.status?.writerTools ?? []
        VStack(alignment: .leading, spacing: 0) {
            PaneTitle(found.isEmpty ? "Make \(model.name) lively" : "Who should I be?") { model.goBack() }
            FittedScroll(maxHeight: maxHeight) {
                VStack(alignment: .leading, spacing: Theme.gutter) {
                    if let status = model.status, !found.isEmpty { choice(status, found) } else { NoTool() }
                }
                .padding(.horizontal, Theme.gutter)
                .padding(.bottom, Theme.gutter)
            }
        }
        .asksWriterTools(model)
    }

    @ViewBuilder private func choice(_ status: Runtime.Status, _ found: [WriterTool]) -> some View {
        let id = soul ?? status.settings.soul
        if let picked = status.souls.first(where: { $0.id == id }) ?? status.souls.first {
            let saved = status.settings.writer
            let with = tool ?? saved.flatMap { found.contains($0) ? $0 : nil } ?? WriterTool.offered(found, ready: status.writerReady) ?? found[0]
            SoulHero(face: picked.face, line: picked.sample)
            SoulPicker(souls: status.souls, picked: picked.id) { soul = $0 }
            Text(picked.about).font(.body).foregroundStyle(Theme.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: Theme.gapTight) {
                ThinksWith(found: found, picked: with, ready: status.writerReady[with], signIn: { model.signIn(to: with) }) { tool = $0 }
                Text("Only a little: its small, fast model when I talk\(model.dreams ? ", and one longer think a night" : ""). It sees what I notice, what you tell me, and short bits of your chats, with the code cut out.")
                    .caption()
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: Theme.gapSnug) {
                Button(saved == nil ? "Think with \(with.title)" : "Be \(picked.name)") {
                    model.makeLively(with: with, soul: picked.id)
                    model.goBack()
                }
                .buttonStyle(.rowFilled)
                Button("Not now") { model.goBack() }.buttonStyle(.quiet).font(.detailStrong)
            }
        }
    }
}

// MARK: - The parts, which onboarding shares

/// A soul's face, and a line it might say, on the board's black glass.
struct SoulHero: View {
    let face: String
    let line: String

    var body: some View {
        VStack(spacing: Theme.gapSnug) {
            MoodTile(mood: face, size: SlimeStills.side)
            Text(line).font(.bodyMedium).foregroundStyle(Color(hex: Palette.oat))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                // Room for two lines, so a longer one moves nothing.
                .frame(minHeight: 34, alignment: .top)
        }
        .padding(Theme.gutter)
        .frame(maxWidth: .infinity)
        .background(Theme.glass, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// The pack's souls, four to a line: each one's face and name.
struct SoulPicker: View {
    let souls: [Soul.Choice]
    let picked: String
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
                MoodTile(mood: soul.face, size: 46)
                Text(soul.name).font(on ? .detailStrong : .detail)
                    .foregroundStyle(on ? Theme.ink : Theme.inkSoft)
                    .fixedSize()
            }
            .padding(.vertical, Theme.gapSnug)
            .frame(maxWidth: .infinity)
            .background(on ? Theme.lifted : .clear, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius)
                .strokeBorder(on ? Theme.ink : Theme.hairline, lineWidth: on ? 2 : 1))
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
    let pick: (WriterTool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.gapTight) {
            HStack(spacing: Theme.gapSnug) {
                Image(systemName: trouble == nil ? "person.crop.circle" : "exclamationmark.triangle.fill")
                    .font(.detailStrong).foregroundStyle(trouble == nil ? Theme.inkSoft : Theme.clayInk).frame(width: Theme.iconColumn)
                Text(found.count > 1 ? "I think with this, and it counts toward your plan:" : "I think with your \(picked.title), and it counts toward your plan")
                    .font(.body).foregroundStyle(Theme.inkSoft)
                if found.count > 1 {
                    Segmented(label: "Thinks with", options: found.map { ($0, $0.title) }, chosen: Binding(get: { picked }, set: pick))
                }
                Spacer(minLength: 0)
            }
            if let trouble {
                HStack(alignment: .firstTextBaseline, spacing: Theme.gapSnug) {
                    Text(trouble).font(.body).foregroundStyle(Theme.clayInk)
                        .fixedSize(horizontal: false, vertical: true)
                    if ready == .signedOut { Button("Sign in", action: signIn).buttonStyle(.row) }
                    Spacer(minLength: 0)
                }
                .padding(.leading, Theme.iconColumn)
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
                Text("Thinking takes Claude Code or Codex").font(.boopHeading)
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
