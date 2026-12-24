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
        ActFrame(kind: .list, title: found.isEmpty ? "Want me to think for myself?" : "Who should I be?",
                 lead: found.isEmpty ? "Then I talk in my own words, with a personality you pick."
                     : "Pick a personality, and I'll find my own words for your day. Not now? I still react, cheer and talk, in recorded words.",
                 bar: bar) {
            OnboardingBuddy(model: model, snapshot: model.look, size: ActSize.side, face: .idle)
        } content: {
            VStack(alignment: .leading, spacing: Theme.gap) {
                if let tool, let soul = model.pickedSoul {
                    SoulPicker(souls: model.souls, picked: soul.id) { model.soul = $0 }
                    Card {
                        VStack(alignment: .leading, spacing: Theme.gapTight) {
                            Text("I might say").caption()
                            Text("“\(soul.sample)”").font(.boopHeading)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(soul.about).font(.body).foregroundStyle(Theme.inkSoft)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    VStack(alignment: .leading, spacing: Theme.gapTight) {
                        ThinksWith(found: found, picked: tool, ready: ready[tool], signIn: { app.signIn(to: tool) }) { model.mind = $0 }
                        point("gauge.low", "Only a little: its small, fast model for a few words\(app.dreams ? ", and one longer think a night" : "")")
                        point("eye", "It sees what I notice, what you tell me, and short bits of your chats, with the code cut out")
                    }
                } else {
                    NoTool()
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if found.isEmpty { app.runtime?.refresh() }
        }
        .asksWriterTools(app)
    }

    private var bar: ActBar {
        guard let tool, let soul = model.pickedSoul else {
            return ActBar(model: model, next: "Next", quiet: ("Look again", { app.runtime?.refresh() }),
                          action: { model.stayStandard() })
        }
        return ActBar(model: model, next: "Think with \(tool.title)", quiet: ("Not now", { model.stayStandard() }),
                      action: { model.bringToLife(with: tool, soul: soul.id) })
    }

    /// A fact to weigh, not a tick: nothing here is agreed to yet.
    private func point(_ icon: String, _ words: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.gapSnug) {
            Image(systemName: icon).font(.detailStrong).foregroundStyle(Theme.inkSoft).frame(width: Theme.iconColumn)
            Text(words).font(.body).foregroundStyle(Theme.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
