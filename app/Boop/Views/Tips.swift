import BoopKit
import SwiftUI

/// What a setting does, which Boop acts out, with a few words under the
/// page's title, while you point at it. The words are its help for
/// VoiceOver too.
enum Tip: CaseIterable {
    case side, menu, volume, colour, mail, knows, agents, more
    case world, mac, board, sits, lively, login, bug, uninstall

    /// `tool` is what it thinks with, or would.
    func words(_ name: String, tool: String = "Claude Code") -> String {
        switch self {
        case .side: "A Boop for each agent, at the edge of your screen."
        case .menu: "One icon in the menu bar. It tells you when an agent needs you."
        case .volume: "How loud \(name) is, here and on its board."
        case .colour: "The same here, on its board and in the world."
        case .mail: "Meetings, invitations and mail. They stay on this Mac."
        case .knows: "What \(name) remembers about you. You can make it forget."
        case .agents: "The agents \(name) watches. It never answers for you."
        case .more: "Its board, the world and the app itself."
        case .world: "Others see its name, level and what it’s doing. Never your work."
        case .mac: "A whole board, in a small window on your screen."
        case .board: "The little screen on your desk where \(name) lives."
        case .sits: "Show \(name) where it sits, and it looks where your pointer goes."
        case .lively: "\(name) makes up its own lines, with your \(tool)."
        case .login: "\(name) wakes up with your Mac."
        case .bug: "Packs up what \(name) saw, for you to email to us."
        case .uninstall: "Takes \(name) off this Mac. Its memory stays."
        }
    }

    /// The face it says it with.
    var look: SmallBoop {
        switch self {
        case .volume, .world: .happy
        case .mail, .sits: .asking
        case .knows, .lively: SmallBoop(mood: "affectionate")
        case .agents: SmallBoop(mood: "focused")
        case .mac: SmallBoop(mood: "pleased")
        case .bug, .uninstall: SmallBoop(mood: "sad")
        case .side, .menu, .colour, .more, .board, .login: .awake
        }
    }

    /// How it moves as it begins: a hop, a sag, or a nod.
    var lift: CGFloat {
        switch self {
        case .volume, .mac, .login: -16
        case .bug, .uninstall: 5
        default: -6
        }
    }
}

/// The setting you point at now, for the page's scene, which is another
/// view from its row.
@MainActor
final class PointedTip: ObservableObject {
    static let shared = PointedTip()
    @Published var tip: Tip?
}

private struct BuddyName: EnvironmentKey { static let defaultValue = CharacterPack.active.name }
extension EnvironmentValues {
    /// The name you gave Boop, for a tip's words.
    var buddyName: String {
        get { self[BuddyName.self] }
        set { self[BuddyName.self] = newValue }
    }
}

extension View {
    /// Pointing at this has Boop explain it.
    func explains(_ tip: Tip?) -> some View { modifier(Explained(tip: tip)) }
}

private struct Explained: ViewModifier {
    let tip: Tip?
    @Environment(\.buddyName) private var name

    @ViewBuilder func body(content: Content) -> some View {
        if let tip {
            content.onHover { over in
                withAnimation(.easeOut(duration: 0.16)) {
                    if over { PointedTip.shared.tip = tip } else if PointedTip.shared.tip == tip { PointedTip.shared.tip = nil }
                }
            }
            .accessibilityHint(tip.words(name))
        } else {
            content
        }
    }
}

/// A page of Settings: its title on the scene, with Boop beside it on the
/// page's edge, and its rows on the page. Boop acts out the row you point
/// at, and stays where it is.
struct SettingsPage<Content: View>: View {
    @ObservedObject var model: AppModel
    let title: String
    /// Where Boop is on a page of its own shape.
    var look: DeskLook?
    /// It waits for macOS, so there's no going back yet.
    var waiting = false
    var folds = 0
    /// The first step worth trying (`FittedScroll`).
    var from = 0
    /// A line at the page's foot, with Quit; nil for none.
    var foot: String?
    @ViewBuilder var content: Content
    @ObservedObject private var pointed = PointedTip.shared

    var body: some View {
        DeskPage(model: model, look: scene) {
            ZStack(alignment: .topLeading) {
                DeskHeader(title: title, back: model.goBack, besideBoop: scene.sits).disabled(waiting)
                if look == nil, let tip = pointed.tip {
                    Text(tip.words(model.name, tool: model.status?.settings.writer?.title ?? "Claude Code"))
                        .font(.deskSub).foregroundStyle(Theme.skySoft)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(width: 192, alignment: .leading)
                        .padding(.leading, 38).padding(.top, 44)
                        .id(tip)
                        .transition(.opacity)
                        .accessibilityHidden(true)
                }
            }
        } paper: {
            FittedScroll(folds: folds, from: from) {
                VStack(alignment: .leading, spacing: Theme.deskGap) { content }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, foot == nil ? Theme.gap : 0)
                    .environment(\.buddyName, model.name)
            }
            if let foot { footer(foot) }
        }
    }

    private func footer(_ words: String) -> some View {
        HStack {
            Text(words).textSelection(.enabled)
            Spacer()
            Button("Quit") { NSApp.terminate(nil) }.buttonStyle(.plain)
        }
        .font(.deskSub).foregroundStyle(Theme.inkSoft)
        .padding(.bottom, Theme.gapMid)
    }

    private var scene: DeskLook {
        let tip = pointed.tip
        return look ?? DeskLook(height: 108, boop: 96, foot: 96, middle: 284, light: model.ownLight, glow: 88, glowWidth: 240, sits: true,
                                still: tip?.look ?? model.atRest, lift: tip?.lift ?? 0)
    }
}

extension AppModel {
    /// Boop away from its work, on a page that isn't about that: its live
    /// self, but a still one while the board has it at its desk or with a
    /// request up.
    var atRest: SmallBoop? {
        guard let snapshot = status?.snapshot else { return nil }
        return snapshot.doing == "working" || snapshot.attn != nil ? SmallBoop(mood: "calm") : nil
    }
}
