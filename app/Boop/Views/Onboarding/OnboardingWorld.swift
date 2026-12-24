import BoopKit
import SwiftUI

/// The world's act: a world with everyone else's buddies, what others see
/// there and what they never do, and whether Boop joins it. "Not now" sends
/// nothing, and the World tab and Settings offer it later. Nothing is sent
/// before this act is answered.
struct WorldAct: View {
    @ObservedObject var model: OnboardingModel

    var body: some View {
        ActFrame(title: "Can I join the world?",
                 lead: "Everyone’s Boops live there, and wave at each other. No account, and nobody can write to you.",
                 bar: ActBar(model: model, next: "Join the world", quiet: ("Not now", { model.answerWorld(join: false) }),
                             action: { model.answerWorld(join: true) })) {
            HStack(spacing: Theme.gapMid) {
                side("Others see", ["My name, colour and level", "My continent, roughly", "One word for what I’m doing", "Counts like tests passed, and my XP"])
                side("Nobody sees", ["Who you are", "Your projects, files and code", "What you or your agents say", "What I remember about you"])
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func side(_ title: String, _ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.leadStrong).padding(.bottom, 1)
            ForEach(lines, id: \.self) { Text($0).font(.note).foregroundStyle(Theme.inkSoft) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, Theme.gap).padding(.vertical, 14)
        .tile(on: false)
        .accessibilityElement(children: .combine)
    }
}
