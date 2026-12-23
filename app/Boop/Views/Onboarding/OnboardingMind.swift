import BoopKit
import SwiftUI

/// The mind's act: Boop may find its own words with the Claude Code or
/// Codex already signed in on this Mac. It asks once, says what that tool
/// sees, and saves nothing until a button is pressed. "Not now" leaves it
/// off, and Settings' "Thinks with" has the same choice later.
struct MindAct: View {
    @ObservedObject var model: OnboardingModel
    @ObservedObject var app: AppModel

    init(model: OnboardingModel) {
        self.model = model
        app = model.app
    }

    private var found: [MindTool] { model.mindTools }
    private var picked: MindTool? { model.mind.flatMap { found.contains($0) ? $0 : nil } ?? found.first }

    var body: some View {
        ActFrame(kind: .list, title: "Want me to talk back?",
                 lead: found.isEmpty
                     ? "With Claude Code or Codex on this Mac, I can find my own words. I can't find either yet."
                     : "I can find my own words with the Claude Code or Codex you already use. It runs on your plan, so there's nothing new to pay for.",
                 bar: bar) {
            OnboardingBuddy(model: model, snapshot: model.look, size: ActSize.side, face: .idle)
        } content: {
            VStack(spacing: Theme.gap) {
                if found.isEmpty {
                    Card(padding: Theme.gutter) {
                        Text("Install one and sign in to it, then pick it under Thinks with in Settings.")
                            .font(.note).foregroundStyle(Theme.inkSoft)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    HStack(spacing: Theme.gap) {
                        ForEach(found, id: \.self) { tool in toolCard(tool) }
                    }
                }
                Card(padding: Theme.gutter) {
                    VStack(alignment: .leading, spacing: Theme.gap) {
                        point("bubble.left.and.text.bubble.right", "I answer you",
                              "And I say things about your day, in my own words.")
                        point("bolt", "Light on your plan",
                              "A small, fast model when I talk, only at moments worth a word. One bigger think a night, while I sleep.")
                        point("lock", "Never your code",
                              "It sees what I notice, what you say to me, and a few words of each turn.")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private var bar: ActBar {
        guard let picked else { return ActBar(model: model, next: "Next") }
        return ActBar(model: model, next: "Use \(picked.title)",
                      quiet: ("Not now", { model.thinkWith(nil) }),
                      action: { model.thinkWith(picked) })
    }

    private func toolCard(_ tool: MindTool) -> some View {
        let on = picked == tool
        return Button {
            model.mind = tool
        } label: {
            Card(padding: Theme.gutter) {
                HStack(spacing: Theme.gap) {
                    VStack(alignment: .leading, spacing: Theme.hair) {
                        Text(tool.title).font(.boopHeading)
                        Text("The account you're signed in to").font(.body).foregroundStyle(Theme.inkSoft)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: on ? "checkmark.circle.fill" : "circle")
                        .font(.title2).foregroundStyle(on ? Theme.sageInk : Theme.inkSoft)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Think with \(tool.title)")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func point(_ icon: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.gap) {
            Image(systemName: icon).font(.boopHeading).frame(width: 28)
            VStack(alignment: .leading, spacing: Theme.hair) {
                Text(title).font(.boopHeading)
                Text(detail).font(.body).foregroundStyle(Theme.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
