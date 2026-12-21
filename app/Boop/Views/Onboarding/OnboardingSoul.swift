import BoopKit
import SwiftUI

/// The soul's act: how Boop talks, one of the pack's souls (`Soul`), its
/// own picked to start. Nothing is saved until the button is pressed, and
/// Settings' "Soul" has the same choice later.
struct SoulAct: View {
    @ObservedObject var model: OnboardingModel
    @ObservedObject var app: AppModel

    init(model: OnboardingModel) {
        self.model = model
        app = model.app
    }

    private var souls: [Soul.Choice] { model.souls }
    private var picked: Soul.Choice? { souls.first { $0.id == model.soul } ?? souls.first }

    var body: some View {
        ActFrame(kind: .list, title: "How should I talk?",
                 lead: app.status?.mind == nil
                     ? "Pick my soul. It speaks up once I think with Claude Code or Codex, under Thinks with in Settings."
                     : "Pick my soul. You can change it any time in Settings, and I'll remember you just the same.",
                 bar: bar) {
            OnboardingBuddy(model: model, snapshot: model.look, size: ActSize.side, face: .idle)
        } content: {
            VStack(spacing: Theme.gap) {
                ForEach(souls) { soul in soulCard(soul) }
            }
        }
    }

    private var bar: ActBar {
        guard let picked else { return ActBar(model: model, next: "Next") }
        return ActBar(model: model, next: "Be \(picked.name)", action: { model.beSoul(picked.id) })
    }

    private func soulCard(_ soul: Soul.Choice) -> some View {
        let on = picked == soul
        return Button {
            model.soul = soul.id
        } label: {
            Card(padding: Theme.gutter) {
                HStack(spacing: Theme.gap) {
                    VStack(alignment: .leading, spacing: Theme.hair) {
                        Text(soul.name).font(.boopHeading)
                        Text(soul.about).font(.body).foregroundStyle(Theme.inkSoft)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: on ? "checkmark.circle.fill" : "circle")
                        .font(.title2).foregroundStyle(on ? Theme.sageInk : Theme.inkSoft)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(soul.name): \(soul.about)")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
