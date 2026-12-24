import BoopKit
import SwiftUI

/// What a setting does, which Boop acts out and says at the top of the page
/// while you point at it. The words are its help for VoiceOver too.
enum Tip: CaseIterable {
    case side, menu, volume, colour, mail, knows, agents, more
    case name, world, mac, board, sits, voice, lively, login, bug, uninstall

    /// `tool` is what it thinks with, or would.
    func words(_ name: String, tool: String = "Claude Code") -> String {
        switch self {
        case .side: "Each agent gets its own Boop at the edge of your screen."
        case .menu: "One icon up in the menu bar. It speaks up when an agent needs you."
        case .volume: "How loud \(name) is, here and on its board."
        case .colour: "\(name)’s colour, here, on its board and in the world."
        case .mail: "\(name) tells you of meetings, invitations and mail. What they say stays on this Mac."
        case .knows: "What \(name) remembers about you. You can make it forget."
        case .agents: "The agents \(name) watches. It never answers for you."
        case .more: "Name, board, voice and the rest."
        case .name: "Other Boops see it too. You can change it once a week."
        case .world: "Others see \(name)’s name, its level and what it’s doing. Never your work."
        case .mac: "No board? \(name) can live on your screen instead."
        case .board: "The little screen on your desk where \(name) lives."
        case .sits: "Show \(name) where it sits, and it looks where your pointer goes."
        case .voice: "With an ElevenLabs key, \(name) says its own lines out loud. Without one, it uses recorded ones."
        case .lively: "\(name) makes up its own lines, with your \(tool)."
        case .login: "\(name) wakes up with your Mac, so it’s there for your agents."
        case .bug: "Packs up what \(name) saw, for you to email to us."
        case .uninstall: "Takes \(name) out of your agents and off this Mac. Its memory stays."
        }
    }

    /// The face it says it with.
    var look: SmallBoop {
        switch self {
        case .volume, .voice, .world: .happy
        case .mail, .sits: .asking
        case .knows, .lively: SmallBoop(mood: "affectionate")
        case .agents: SmallBoop(mood: "focused")
        case .mac: SmallBoop(mood: "pleased")
        case .bug, .uninstall: SmallBoop(mood: "sad")
        case .side, .menu, .colour, .more, .name, .board, .login: .awake
        }
    }

    /// How it moves as it begins: a hop, a sag, or a nod.
    var lift: CGFloat {
        switch self {
        case .volume, .voice, .mac, .login: -16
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

extension View {
    /// Pointing at this has Boop explain it.
    @ViewBuilder func explains(_ tip: Tip?) -> some View {
        if let tip {
            onHover { over in
                withAnimation(.easeOut(duration: 0.16)) {
                    if over { PointedTip.shared.tip = tip } else if PointedTip.shared.tip == tip { PointedTip.shared.tip = nil }
                }
            }
            .accessibilityHint(tip.words(CharacterPack.active.name))
        } else {
            self
        }
    }
}

/// A page of Settings: its title and Boop on the glass, its rows on the
/// paper. While you point at a row, Boop goes to the side and explains it.
struct SettingsPage<Content: View>: View {
    @ObservedObject var model: AppModel
    let title: String
    /// More of the page for the rows: Boop is small, at the right.
    var tight = false
    /// Where Boop is on a page of its own shape.
    var look: DeskLook?
    /// It waits for macOS, so there's no going back yet.
    var waiting = false
    var folds = 0
    @ViewBuilder var content: Content
    @ObservedObject private var pointed = PointedTip.shared

    var body: some View {
        DeskPage(model: model, look: scene) {
            ZStack(alignment: .topLeading) {
                DeskHeader(title: title, back: model.goBack).disabled(waiting)
                if let tip = pointed.tip { Explanation(model: model, tip: tip, tight: tight).id(tip) }
            }
        } paper: {
            FittedScroll(folds: folds) {
                VStack(alignment: .leading, spacing: 12) { content }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, Theme.gapMid)
            }
        }
    }

    private var scene: DeskLook {
        let tip = pointed.tip
        if let look { return look }
        if tight { return DeskLook(height: 147, boop: 86, foot: 106, middle: 283, light: model.ownLight, glow: 113, glowWidth: 154, still: tip?.look, lift: tip?.lift ?? 0) }
        return tip == nil ? DeskLook(height: 189, boop: 103, foot: 142, light: model.ownLight, glow: 154)
            : DeskLook(height: 189, boop: 93, foot: 142, middle: 75, light: model.ownLight, glow: 154, still: tip?.look, lift: tip?.lift ?? 0)
    }
}

/// Boop's words for a setting, and what it shows with them.
private struct Explanation: View {
    @ObservedObject var model: AppModel
    let tip: Tip
    let tight: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            Text(tip.words(model.name, tool: model.status?.settings.writer?.title ?? "Claude Code"))
                .font(.boop(tight ? 12 : 14)).foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: tight ? 195 : 194, height: tight ? 58 : 89, alignment: .leading)
                .offset(x: tight ? Theme.deskGutter : 147, y: tight ? 53 : 57)
            if !tight { extra }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .transition(.asymmetric(insertion: .offset(x: 10).combined(with: .opacity), removal: .opacity))
        .accessibilityHidden(true)
    }

    @ViewBuilder private var extra: some View {
        switch tip {
        case .volume, .voice: SoundBars().offset(x: 125, y: 86)
        case .world:
            CutBoop(look: .happy, color: 5, width: 29).offset(x: 17, y: 120)
            CutBoop(look: .happy, color: 6, width: 29).offset(x: 105, y: 122)
        case .name:
            Text(model.name).font(.boop(12, .bold)).foregroundStyle(Theme.night)
                .padding(.horizontal, 10).frame(height: 21).background(.white, in: Capsule())
                .frame(width: 110).offset(x: 21, y: 137)
        case .board:
            RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(Theme.controlOff, lineWidth: 5)
                .frame(width: 115, height: 101).offset(x: 18, y: 51)
        default: EmptyView()
        }
    }
}

/// Three bars that rise and fall, for what's said out loud.
private struct SoundBars: View {
    @Environment(\.stillMotion) private var still
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: still || reduceMotion)) { time in
            let t = still || reduceMotion ? 0.3 : time.date.timeIntervalSinceReferenceDate
            HStack(spacing: 4) {
                ForEach(0..<3) { i in
                    Capsule().fill(.white).frame(width: 4, height: 14 + 9 * sin(t * 8 + Double(i) * 1.4))
                }
            }
            .frame(width: 19, height: 22)
        }
    }
}
