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

    private var found: [MindTool] { model.mindTools }
    private var tool: MindTool? { model.mind.flatMap { found.contains($0) ? $0 : nil } ?? found.first }

    var body: some View {
        ActFrame(kind: .list, title: found.isEmpty ? "Want me to think for myself?" : "Who should I be?",
                 lead: found.isEmpty ? "Then I talk in my own words, with a personality you pick."
                     : "Pick a personality, and I'll find my own words for your day.",
                 bar: bar) {
            OnboardingBuddy(model: model, snapshot: model.look, size: ActSize.side, face: .idle)
        } content: {
            VStack(alignment: .leading, spacing: Theme.gap) {
                if let tool, let soul = model.pickedSoul {
                    SoulPicker(souls: model.souls, picked: soul.id) { model.soul = $0 }
                    Card {
                        VStack(alignment: .leading, spacing: Theme.gapTight) {
                            Text("“\(soul.sample)”").font(.boopHeading)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(soul.about).font(.body).foregroundStyle(Theme.inkSoft)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    VStack(alignment: .leading, spacing: Theme.gapTight) {
                        ThinksWith(found: found, picked: tool) { model.mind = $0 }
                        point("Light on that plan: a small, fast model as I talk, and one bigger think a night")
                        point("Never your code. It sees what I notice, what you say to me, and a few words of each turn")
                    }
                } else {
                    NoTool()
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if found.isEmpty { app.runtime?.refresh() }
        }
    }

    private var bar: ActBar {
        guard let tool, let soul = model.pickedSoul else {
            return ActBar(model: model, next: "Look again", quiet: ("Not now", { model.stayStandard() }),
                          action: { app.runtime?.refresh() })
        }
        return ActBar(model: model, next: "Bring \(model.name) to life", quiet: ("Not now", { model.stayStandard() }),
                      action: { model.bringToLife(with: tool, soul: soul.id) })
    }

    private func point(_ words: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.gapSnug) {
            Image(systemName: "checkmark").font(.detailStrong).foregroundStyle(Theme.sageInk)
            Text(words).font(.body).foregroundStyle(Theme.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
