import AppKit
import BoopKit
import SwiftUI

/// Where Boop stands in the window: in front of its own colour, over the
/// page, with a soft light behind it. A page says how tall its scene is,
/// how big Boop is and where its foot is. On a tab it stands in one place
/// whatever the tab shows, so the tabs never move; on a page of Settings it
/// sits on the paper's edge.
struct DeskLook: Equatable {
    /// Down to the scene's foot, `overlap` of it under the sheet.
    var height: CGFloat = 216
    /// The slime's own width, none for a page with no Boop on it, and where
    /// its foot and its middle are.
    var boop: CGFloat = FreeBoop.exact
    var foot: CGFloat = 186
    var middle: CGFloat = Theme.width / 2
    var light: Color
    /// An agent needs you: the scene is amber.
    var needsYou = false
    /// The light's middle, and how strong it is.
    var glow: CGFloat = 182
    var glowWidth: CGFloat = 340
    var strength = 0.8
    /// It sits on the paper's edge, with its shadow on the paper.
    var sits = false
    /// It's in a picture of its board.
    var onBoard = false
    /// Its live self with this mood on, whatever its board shows.
    var mood: String?
    /// A still look in Boop's place: one the board would draw with words
    /// of its own over it.
    var still: SmallBoop?
    /// How far that look hops as it comes.
    var lift: CGFloat = 0

    /// How far the sheet comes up over the scene.
    static let overlap: CGFloat = 18
    /// The sheet's round corners, which end further down than that: the
    /// scene goes on behind them.
    static let corner: CGFloat = 22, behind: CGFloat = 20
}

/// Soft light on the ground, brightest in its middle: a gradient and not a
/// blur, which would be drawn again each time Boop moves over it.
struct Glow: View {
    let color: Color
    private static let fall: [(Double, CGFloat)] = [(1, 0), (0.94, 0.25), (0.74, 0.45), (0.42, 0.65), (0.14, 0.83), (0.03, 0.94), (0, 1)]

    var body: some View {
        EllipticalGradient(stops: Self.fall.map { .init(color: color.opacity($0.0), location: $0.1) })
    }
}

/// The scene behind Boop, and the light it stands in.
private struct DeskScene: View {
    let look: DeskLook
    var deep = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            Sky(needsYou: look.needsYou, deep: deep, foot: max(205, look.height - DeskLook.overlap))
            Glow(color: look.light).frame(width: look.glowWidth * 1.3, height: 230)
                .opacity(look.boop > 0 ? look.strength * 0.7 : 0)
                .position(x: look.middle, y: look.glow - 12)
        }
        .frame(width: Theme.width, height: look.height + (deep ? 0 : DeskLook.behind), alignment: .top)
        .clipped()
        .accessibilityHidden(true)
    }
}

/// Boop on the scene, over the sheet's edge where it sits on that.
private struct DeskBoop: View {
    @ObservedObject var model: AppModel
    let look: DeskLook
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topLeading) {
            if look.sits {
                Ellipse().fill(Color(hex: "#141E3C").opacity(0.4)).frame(width: look.boop * 0.86, height: 7).blur(radius: 2.5)
                    .position(x: look.middle, y: look.foot + 0.5).allowsHitTesting(false)
            }
            if look.onBoard {
                RoundedRectangle(cornerRadius: 17, style: .continuous).fill(Theme.glass).frame(width: 104, height: 86)
                    .overlay(RoundedRectangle(cornerRadius: 21, style: .continuous).strokeBorder(Color(hex: "#2A2E37"), lineWidth: 4).padding(-4))
                    .overlay(RoundedRectangle(cornerRadius: 21.5, style: .continuous).strokeBorder(Color(hex: "#59606E"), lineWidth: 0.5).padding(-4.5))
                    .shadow(color: Color(hex: "#14100A").opacity(0.35), radius: 6, y: 8)
                    .position(x: look.middle, y: 57).allowsHitTesting(false)
            }
            if look.boop > 0 { boop.transition(.opacity) }
        }
        .frame(width: Theme.width, height: look.height)
        .accessibilityHidden(true)
    }

    /// Boop that couldn't start is out cold, on any page.
    private var still: SmallBoop? { model.startError == nil ? look.still : SmallBoop(mood: "faint") }

    @ViewBuilder private var boop: some View {
        // Its live self stays, held, behind a still look: it's one page,
        // slow to make again.
        if model.showsSlime {
            LiveBoop(model: model, width: look.boop, held: still != nil, mood: look.mood)
                .stands(at: look.middle, look.foot, foot: FreeBoop.foot)
                .opacity(still == nil ? 1 : 0)
        }
        if let still {
            CutBoop(look: still, color: model.color, width: look.boop)
                .keyframeAnimator(initialValue: CGFloat(0), trigger: still) { boop, y in boop.offset(y: y) } keyframes: { _ in
                    SpringKeyframe(reduceMotion ? 0 : look.lift, duration: 0.18)
                    SpringKeyframe(0, duration: 0.4)
                }
                .stands(at: look.middle, look.foot).allowsHitTesting(false)
        } else if !model.showsSlime {
            BoopFace(mood: model.startError == nil ? FaceMood(model.status) : .stopped, size: look.boop * 0.62)
                .stands(at: look.middle, look.foot).allowsHitTesting(false)
        }
    }
}

extension View {
    /// Stands with its foot (how far down its own frame that is) at a place
    /// on the scene, whose size stays as it is when this reaches past it.
    func stands(at x: CGFloat, _ y: CGFloat, foot: CGFloat = 1) -> some View {
        Color.clear.overlay(alignment: .topLeading) {
            alignmentGuide(.top) { $0.height * foot - y }.alignmentGuide(.leading) { $0.width / 2 - x }
        }
    }
}

/// Boop itself, live, in the window.
struct LiveBoop: View {
    @ObservedObject var model: AppModel
    let width: CGFloat
    var held = false
    var mood: String?

    /// What it shows, with its page's mood on.
    static func snapshot(_ status: Runtime.Status?, _ mood: String?) -> BoardState {
        var state = status?.snapshot ?? waking
        if let mood { (state.mood, state.doing) = (mood, "idle") }
        return state
    }
    /// The slime while the runtime starts, before its first status.
    static let waking = BoardState(doing: "asleep", mood: CharacterPack.active.startupMood, attn: nil, working: 0, vol: 0)

    var body: some View {
        FreeBoop(feed: model.slime, snapshot: Self.snapshot(model.status, mood), visible: model.shown && !held, width: width, mood: mood, feels: !held)
    }
}

/// Boop cut free of its glass: `width` is the slime's, and round it there's
/// room for what it holds or sits at.
struct FreeBoop: View {
    let feed: SlimeFeed
    let snapshot: BoardState
    let visible: Bool
    let width: CGFloat
    /// The mood it has on, whatever its board shows.
    var mood: String?
    var feels = false
    @Environment(\.stillMotion) private var still

    /// The slime's width in the panel's pixels, and where its foot is down
    /// the part of the panel that shows (`SlimeFaceView.stage`).
    private nonisolated static let slime: CGFloat = 293
    /// The width at which each of the panel's pixels is one of a sharp
    /// screen's: any other blends them.
    nonisolated static let exact = slime / 2
    static let foot: CGFloat = 305 / SlimeFaceView.stage.height

    var body: some View {
        let k = width / Self.slime
        Group {
            if still, let image = feed.stillStage?(snapshot) {
                Image(nsImage: image).resizable()
            } else {
                SlimeView(feed: feed, snapshot: snapshot, visible: visible && !still, mood: mood, feels: feels)
            }
        }
        .frame(width: SlimeFaceView.stage.width * k, height: SlimeFaceView.stage.height * k)
    }
}

/// A page of the window: a scene, what's written on it, and the page over
/// its foot.
struct DeskPage<OnGlass: View, OnPaper: View>: View {
    @ObservedObject var model: AppModel
    let look: DeskLook
    @ViewBuilder var glass: OnGlass
    @ViewBuilder var paper: OnPaper

    var body: some View {
        ZStack(alignment: .top) {
            DeskScene(look: look)
            glass.frame(width: Theme.width, height: look.height, alignment: .top)
                .foregroundStyle(.white)
                // Over Boop, whose hop can reach the buttons; with no Boop,
                // under the paper's edge.
                .zIndex(look.boop > 0 ? 1 : 0)
            VStack(alignment: .leading, spacing: Theme.deskGap) { paper }
                .padding(.top, Theme.gap)
                .padding(.horizontal, Theme.deskGutter)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(Theme.paper, in: Self.sheet)
                .padding(.top, look.height - DeskLook.overlap)
            DeskBoop(model: model, look: look)
        }
    }

    static var sheet: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: DeskLook.corner, topTrailingRadius: DeskLook.corner, style: .continuous)
    }
}

/// A page that's all scene: Boop, and what's written round it.
struct GlassPage<OnGlass: View>: View {
    @ObservedObject var model: AppModel
    let look: DeskLook
    @ViewBuilder var glass: OnGlass

    var body: some View {
        ZStack(alignment: .top) {
            DeskScene(look: look, deep: true)
            DeskBoop(model: model, look: look)
            glass.foregroundStyle(.white)
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// The scene's top line: who this is, or the way back, and one thing at
/// the right.
struct DeskHeader<Trailing: View>: View {
    let title: String
    var back: (() -> Void)?
    /// How Boop feels, and why.
    var mood: (String, why: String?)?
    /// Under the title instead, on the amber scene: who needs you.
    var note: String?
    /// The agent it follows, under how it feels.
    var with: SessionSummary?
    /// Boop stands at its right, on a page of Settings.
    var besideBoop = false
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .top, spacing: Theme.gapMid) {
            Group {
                if let back {
                    Button(action: back) {
                        HStack(spacing: Theme.gapSnug) {
                            Image(systemName: "chevron.left").font(.system(size: 13, weight: .bold))
                            Text(title)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut("[", modifiers: .command)
                    .help("Back")
                    .accessibilityLabel("Back")
                    .accessibilityHint(title)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        // Its longest name fits, smaller.
                        Text(title).lineLimit(2).minimumScaleFactor(0.7)  // cut: never, at 23 letters
                        if let note {
                            Text(note).font(.deskSub).foregroundStyle(Color(hex: Palette.amberSkySoft)).lineLimit(2).help(note)  // cut: whole in .help
                        } else if let mood { feeling(mood.0, mood.why) }
                        if let with {
                            HStack(spacing: 5) {
                                Circle().fill(AgentLights.shared.light(with)).frame(width: 7, height: 7)
                                Text("With \(with.title)").font(.deskSub.weight(.semibold)).foregroundStyle(.white).lineLimit(1)  // cut: whole in .help
                            }
                            .help(with.title).padding(.top, 3)
                        }
                    }
                }
            }
            .font(.deskTitle)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: Theme.buttonTall, alignment: back == nil && (mood != nil || note != nil) ? .topLeading : .leading)
            trailing.fixedSize().frame(minHeight: Theme.buttonTall)
        }
        .foregroundStyle(.white)
        .padding(.leading, Theme.deskGutter).padding(.trailing, besideBoop ? 126 : Theme.deskGutter)
        .padding(.top, Theme.gap)
    }
}

extension DeskHeader {
    /// "**Focused** · the tests are running", on two lines when it needs them.
    private func feeling(_ mood: String, _ why: String?) -> some View {
        // The core's words are the board's too, which has only straight ones.
        let why = why?.replacingOccurrences(of: "'", with: "\u{2019}")
        return (Text(mood).fontWeight(.bold) + Text(why.map { " \u{00B7} \($0)" } ?? ""))
            .font(.deskSub).foregroundStyle(Theme.skySoft)
            .lineLimit(2)  // cut: whole in .help
            .help([mood, why].compactMap { $0 }.joined(separator: " \u{00B7} "))
    }
}

extension DeskHeader where Trailing == EmptyView {
    init(title: String, back: (() -> Void)? = nil, besideBoop: Bool = false) { self.init(title: title, back: back, besideBoop: besideBoop) { EmptyView() } }
}

/// The window's buttons, all capsules in the rounded voice.
struct DeskButtonStyle: ButtonStyle {
    enum Kind {
        /// On the glass, quiet: Talk. On the glass, asked for: white.
        case glass, white
        /// Needs you's one button: on black, and on its own amber row.
        case amber, onAmber
        /// On the paper: the one that does it, and the one that doesn't.
        case ink, soft
        /// What can't be undone.
        case danger
    }
    var kind: Kind
    var height: CGFloat = Theme.buttonTall
    var wide = false
    @ViewState private var hovering = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let small = height <= Theme.button
        let (fill, label): (AnyShapeStyle, AnyShapeStyle) = switch kind {
        case .glass: (.init(Theme.skyButton), .init(.white))
        case .white: (.init(.white), .init(Theme.night))
        case .amber: (.init(Theme.amber), .init(Theme.onAmber))
        // Off, the soft capsule with a soft label, as setup's main button.
        case .ink: enabled ? (.init(Theme.fill), .init(Theme.fillLabel)) : (.init(Theme.well), .init(Theme.inkSoft))
        case .onAmber: (.init(Theme.onAmber), .init(Theme.onAmberLabel))
        case .soft: (.init(Theme.well), .init(Theme.ink))
        case .danger: (.init(Theme.well), .init(Theme.clayInk))
        }
        return configuration.label
            .font(small ? .boop(12, .bold) : .deskButton)
            .foregroundStyle(label)
            .fixedSize()
            .padding(.horizontal, small ? 11 : 14)
            .frame(maxWidth: wide ? .infinity : nil)
            .frame(height: height)
            .background(fill, in: Capsule())
            .brightness(!enabled ? 0 : hovering ? ([.amber, .white, .soft, .danger].contains(kind) ? -0.04 : 0.07) : 0)
            .opacity(enabled || kind == .ink ? 1 : Theme.disabled)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .contentShape(Capsule())
            .onHover { hovering = $0 }
            .animation(.boopSettle, value: hovering)
            .animation(.boopSettle, value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == DeskButtonStyle {
    /// A row's button.
    static func deskSmall(_ kind: DeskButtonStyle.Kind) -> DeskButtonStyle { DeskButtonStyle(kind: kind, height: Theme.button) }
    static func desk(_ kind: DeskButtonStyle.Kind, height: CGFloat = Theme.buttonTall, wide: Bool = false) -> DeskButtonStyle {
        DeskButtonStyle(kind: kind, height: height, wide: wide)
    }
}

/// A whole row as a button. One with nowhere to go looks no different: an
/// agent Boop can't open still works.
struct RowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.75 : 1)
    }
}

/// A round button on the glass, with a symbol for its word.
struct DeskIconButton: View {
    let symbol: String
    let label: String
    var size: CGFloat = Theme.buttonTall
    let act: () -> Void

    var body: some View {
        Button(action: act) {
            Image(systemName: symbol).font(.system(size: size * 0.4, weight: .medium))
                .frame(width: size - 28)
        }
        .buttonStyle(.desk(.glass, height: size))
        .help(label)
        .accessibilityLabel(label)
    }
}

/// A line of a page on the paper: what it is, and at its right how it
/// stands or what changes it; under them anything more, such as a field.
/// Boop explains it while you point at it, when it has a `tip`.
struct DeskRow<Trailing: View, Below: View>: View {
    /// A small Boop at the row's start, for an agent.
    var face: LitBoop?
    let title: String
    var sub: String?
    /// Something's wrong with it, which `sub` says; or it's as it should
    /// be, with a green dot.
    var trouble = false
    var good = false
    /// The raw detail under the plain words, behind Details.
    var more: String?
    var tip: Tip?
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var below: Below
    @ObservedObject private var pointed = PointedTip.shared
    /// With little room on the page, rows are closer.
    @Environment(\.paneFold) private var fold

    var body: some View {
        let lit = tip != nil && pointed.tip == tip
        VStack(alignment: .leading, spacing: Theme.gapSnug) {
            HStack(spacing: Theme.gapMid) {
                if let face { face.frame(width: 44) }
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.deskRow).foregroundStyle(Theme.ink)
                    if let sub {
                        HStack(spacing: 6) {
                            if good { StateDot(tone: Theme.sageSignal) }
                            Text(sub).font(.deskLine).foregroundStyle(trouble ? Theme.clayInk : Theme.inkSoft)
                        }
                    }
                    if let more { MoreDetails(more) }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                trailing
            }
            below
        }
        .padding(.vertical, sub == nil ? 0 : fold == 0 ? Theme.gapSnug : Theme.gapTight)
        .frame(minHeight: (sub == nil ? Theme.row : Theme.rowTall) - (fold == 0 ? 0 : 8))
        // From one edge of the window to the other.
        .background { if lit { Rectangle().fill(Theme.raised).padding(.horizontal, -Theme.deskGutter) } }
        .overlay(alignment: .top) { Hairline() }
        .contentShape(Rectangle())
        .explains(tip)
    }
}

extension DeskRow where Below == EmptyView {
    init(face: LitBoop? = nil, title: String, sub: String? = nil, trouble: Bool = false, good: Bool = false, more: String? = nil, tip: Tip? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.init(face: face, title: title, sub: sub, trouble: trouble, good: good, more: more, tip: tip, trailing: trailing) { EmptyView() }
    }
}

/// A row that opens a page.
struct OpensRow: View {
    let title: String
    var value = ""
    var trouble = false
    var tip: Tip?
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            DeskRow(title: title, tip: tip) {
                // On one line when the row has the room.
                Opens(value: value, trouble: trouble).layoutPriority(1)
            }
        }
        .buttonStyle(.plain)
    }
}

/// A row that does something here: its words in Boop's colour, and what it does beside them.
struct DoRow: View {
    let title: String
    var note = ""
    let act: () -> Void

    var body: some View {
        Button(action: act) {
            HStack {
                Text(title).font(.deskRow).foregroundStyle(Theme.ring)
                Spacer(minLength: Theme.gapMid)
                Text(note).font(.deskSub).foregroundStyle(Theme.inkSoft).onTheLine()
            }
            .frame(minHeight: Theme.row)
            .overlay(alignment: .top) { Hairline() }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// One of a few choices: a tick on the one chosen.
struct PickRow: View {
    let title: String
    var sub: String?
    let on: Bool
    let pick: () -> Void

    var body: some View {
        Button(action: pick) {
            DeskRow(title: title, sub: sub) {
                Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.ring).opacity(on ? 1 : 0)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A quiet red line at a page's foot, for what can't be undone or turns
/// something off. It asks first.
struct QuietDanger: View {
    let title: String
    let act: () -> Void

    var body: some View {
        Button(action: act) {
            Text(title).font(.bodyMedium).foregroundStyle(Theme.clayInk)
                .frame(maxWidth: .infinity, minHeight: Theme.button)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A row with a switch.
struct SwitchRow: View {
    let title: String
    var sub: String?
    @Binding var on: Bool

    var body: some View {
        DeskRow(title: title, sub: sub) { Toggle(title, isOn: $on).toggleStyle(.boop).labelsHidden() }
    }
}

/// How a row that opens a page stands: "Blue ›".
struct Opens: View {
    var value = ""
    var trouble = false

    var body: some View {
        HStack(spacing: Theme.gapTight + 1) {
            Text(value).multilineTextAlignment(.trailing)
            Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
        }
        .font(.deskRow).foregroundStyle(trouble ? Theme.clayInk : Theme.inkSoft)
    }
}

/// Rows with a hairline between each two: every row has one along its top
/// (`DeskRow`), and the first one's is out of sight.
struct DeskRows<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(.top, -1)
            .mask { Rectangle().padding(.horizontal, -Theme.deskGutter).padding(.bottom, -Theme.gapMid) }
    }
}

/// A heading over its rows.
struct DeskPart<Rows: View>: View {
    let title: String
    let spacing: CGFloat
    let rows: Rows

    init(_ title: String, spacing: CGFloat = 0, @ViewBuilder rows: () -> Rows) {
        (self.title, self.spacing, self.rows) = (title, spacing, rows())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            Text(title).font(.deskHeading).accessibilityAddTraits(.isHeader)
            DeskRows { rows }
        }
    }
}

extension View {
    /// Small words beside a row's title: on its baseline. Centred, they'd
    /// ride half a point above it.
    func onTheLine() -> some View { offset(y: 0.5) }

    /// The one box on the paper: an offer.
    func deskCard() -> some View { background(Theme.raised, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)) }

    /// Reaches past the page's sides, from one edge of the window to the other.
    func edgeToEdge(_ fill: some ShapeStyle) -> some View {
        padding(.horizontal, Theme.deskGutter).background { Rectangle().fill(fill) }.padding(.horizontal, -Theme.deskGutter)
    }
}

extension FormatStyle where Self == Date.FormatStyle {
    /// A time as a row's first word: "10:42".
    static var short: Date.FormatStyle { Date.FormatStyle().hour(.defaultDigits(amPM: .omitted)).minute() }
}

/// The window's three tabs: Now, your Boop by its name, and World. ⌘1, ⌘2
/// and ⌘3 open them too.
struct TabBar: View {
    @Binding var tab: Tab
    let name: String

    var body: some View {
        HStack(spacing: Theme.gapTight) {
            ForEach(Array(Tab.allCases.enumerated()), id: \.element) { i, each in
                let on = each == tab
                Button { withAnimation(.boopSettle) { tab = each } } label: {
                    ViewThatFits(in: .horizontal) {
                        ForEach(words(each), id: \.self) { Text($0).fixedSize() }
                    }
                        .font(.deskTab.weight(on ? .bold : .semibold))
                        .foregroundStyle(on ? Theme.ink : Theme.inkSoft)
                        .padding(.horizontal, Theme.gapSnug)
                        .frame(maxWidth: .infinity).frame(height: Theme.buttonTall)
                        .chosen(on)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command)
                .accessibilityLabel(each.title(name))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    /// A long name's first word, or only "Boop", where the name has no room.
    private func words(_ each: Tab) -> [String] {
        guard each == .boop else { return [each.title(name)] }
        return [name] + name.split(separator: " ").prefix(1).map(String.init).filter { $0 != name } + (name == "Boop" ? [] : ["Boop"])
    }
}

/// An agent's own light, the colour of its lane on the board, so the same
/// agent has the same light there, in the window and on the stack. One
/// with no lane takes a light no other has, and keeps it.
@MainActor
final class AgentLights {
    static let shared = AgentLights()
    private var kept: [String: Int] = [:]

    func use(_ sessions: [SessionSummary]) {
        let here = Set(sessions.map(\.key))
        kept = kept.filter { here.contains($0.key) }
        for s in sessions { if let slot = s.slot, Palette.lights.indices.contains(slot) { kept[s.key] = slot } }
        for s in sessions where kept[s.key] == nil {
            let taken = Dictionary(kept.values.map { ($0, 1) }, uniquingKeysWith: +)
            kept[s.key] = [0, 1, 5, 3, 2, 4].min { taken[$0, default: 0] < taken[$1, default: 0] }
        }
    }

    /// Its light; amber while it needs you, whoever it is.
    func light(_ session: SessionSummary) -> Color {
        session.needsYou ? Theme.amber : Color(hex: Palette.lights[kept[session.key] ?? 0])
    }
}

extension View {
    /// At half strength as one picture, or a light would show through the
    /// Boop that stands on it.
    func dimmed(_ dim: Bool) -> some View { compositingGroup().opacity(dim ? 0.5 : 1) }
}

/// A small Boop on its agent's light: the person's colour, always, and the
/// light says which agent it is.
struct LitBoop: View {
    let look: SmallBoop
    let color: Int
    let light: Color
    var width: CGFloat = 38
    /// The most room it has up and down, for one with things round it.
    var height: CGFloat?
    var strength = 0.95
    /// On the page, its light is a pool on the ground; on black it glows.
    var onPage = false
    /// It isn't there, or it rests.
    var faint = false

    var body: some View {
        CutBoop(look: look, color: color, width: width, height: height)
            .padding(.horizontal, onPage ? 0 : width * 0.16)
            .background(alignment: .bottom) {
                Glow(color: light)
                    .frame(width: width * (onPage ? 1.1 : 1.6), height: width * (onPage ? 0.2 : 0.8))
                    .opacity(onPage ? strength * 0.7 : strength)
                    .offset(y: width * (onPage ? 0.08 : 0.28))
            }
            .dimmed(faint)
    }
}

extension AppModel {
    /// Boop's colour, and the light it stands in by itself.
    var color: Int { (status ?? latest)?.settings.color ?? setup.color }
    /// Pearl and graphite, near white and near black, would light nothing
    /// as themselves.
    var ownLight: Color { Self.ownLight(color) }
    static func ownLight(_ color: Int) -> Color {
        switch color {
        case 0: Color(hex: "#2F8FE6")
        case 3: Color(hex: "#7F95A6")
        case 4: Color(hex: "#6A7280")
        default: Color(hex: BuddyColor.of(color).hex)
        }
    }

    /// Boop as its board draws it, whenever this build can, so the face
    /// never changes creature: unless the board connected runs another
    /// character, or Boop couldn't start, which the still face's crossed
    /// eyes say.
    var showsSlime: Bool {
        guard SlimeFeed.canShow, startError == nil else { return false }
        return !(status?.connected == true && status?.device?.hasTheCharacter == false)
    }
}
