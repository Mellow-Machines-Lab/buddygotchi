import BoopKit
import SwiftUI

/// The world's act: it tells, it doesn't ask. Boop lives in a world with
/// everyone else's buddies; what others see, and what they never do. One
/// button carries on. Nothing is sent before this act was shown.
struct WorldAct: View {
    @ObservedObject var model: OnboardingModel

    var body: some View {
        ActFrame(kind: .hero, title: "I live in a world of buddies",
                 lead: "Everyone's Boops live there. We wave at each other, and send a boop or a heart. There's no account, and nobody can write to you.",
                 bar: ActBar(model: model, next: "Got it")) {
            OnboardingBuddy(model: model, snapshot: model.look, size: ActSize.hero, face: .idle)
        } content: {
            VStack(spacing: Theme.gap) {
                HStack(alignment: .top, spacing: Theme.gap) {
                    side("Others see", icon: "eye", lines: [
                        "My name, colour and level", "My continent, roughly", "One word for what I'm doing: coding, testing, idle",
                        "Counts, like tests passed", "My XP this week, in a league",
                    ])
                    side("Nobody sees", icon: "lock", lines: [
                        "Your name, or whose I am", "Your projects, files and code", "What you say, or your agents say", "What I remember about you",
                    ])
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func side(_ title: String, icon: String, lines: [String]) -> some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.gapTight) {
                Label(title, systemImage: icon).font(.boopHeading)
                ForEach(lines, id: \.self) { line in
                    Text(line).font(.body).foregroundStyle(Theme.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .accessibilityElement(children: .combine)
    }
}
