import AppKit
import BoopKit
import SwiftUI

/// The act that brings Boop to life: Lively, the one it leads to. You pick
/// who it should be (its soul), and it thinks with the Claude Code or Codex
/// already on this Mac, which it says before anything is saved. "Not now"
/// is Standard, and Settings offers the same choice later (`LivelyPane`).
/// With neither tool here it says where to get one, and looks again when
/// you come back to it.
struct MindAct: View {
    @ObservedObject var model: OnboardingModel
    @ObservedObject var app: AppModel

    init(model: OnboardingModel) {
        self.model = model
        app = model.app
    }

    private var found: [WriterTool] { model.writerTools }
    private var tool: WriterTool? { model.mind.flatMap { found.contains($0) ? $0 : nil } ?? WriterTool.offered(found, ready: ready) }
    private var ready: [WriterTool: WriterReadiness] { app.status?.writerReady ?? [:] }

    var body: some View {
        ActFrame(title: found.isEmpty ? "Want me to think for myself?" : "Who should I be?",
                 lead: found.isEmpty ? "I’d talk in my own words, with a personality you pick." : "Not now? I still react and cheer, in recorded words.",
                 bar: bar) {
            if let tool, let soul = model.pickedSoul {
                SoulPicker(souls: model.souls, picked: soul.id, tile: CGSize(width: 84, height: 84), across: 7) { model.soul = $0 }
                Text("“\(soul.sample)”").font(.boop(17)).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: 44)
                DeskRows {
                    ActRow(title: "Think with", sub: trouble(tool) ?? "A small, fast model\(app.dreams ? ", and one longer think a night" : ""). It counts toward your plan.",
                           trouble: trouble(tool) != nil) {
                        if ready[tool] == .signedOut { Button("Sign in") { app.signIn(to: tool) }.buttonStyle(.deskSmall(.soft)) }
                        if found.count > 1 {
                            Segmented(label: "Think with", options: found.map { ($0, $0.title) }, chosen: Binding(get: { tool }, set: { model.mind = $0 }))
                        } else {
                            Text(tool.title).font(.lead).foregroundStyle(Theme.inkSoft)
                        }
                    }
                    ActRow(title: "It sees", sub: "What I notice, what you tell me, and short bits of your chats, with the code cut out.")
                }
            } else {
                NoTool()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if found.isEmpty { app.runtime?.refresh() }
        }
        .asksWriterTools(app)
    }

    /// Signed out, or it doesn't run: said before Boop is given it to think with.
    private func trouble(_ tool: WriterTool) -> String? {
        switch ready[tool] {
        case .signedOut: "\(tool.title) is signed out. Until you sign in, I use recorded words."
        case .cantStart: "\(tool.title) doesn’t start on this Mac. Install it again."
        case .ready, nil: nil
        }
    }

    private var bar: ActBar {
        guard let tool, let soul = model.pickedSoul else {
            return ActBar(model: model, quiet: ("Look again", { app.runtime?.refresh() }),
                          action: { model.stayStandard() })
        }
        return ActBar(model: model, next: "Think with \(tool.title)", quiet: ("Not now", { model.stayStandard() }),
                      action: { model.bringToLife(with: tool, soul: soul.id) })
    }
}
