import AppKit
import BoopKit
import SwiftUI

/// Where Boop stands in the window: on black glass over the sheet, with a
/// soft light on the ground under it. A page says how tall its scene is,
/// how big Boop is and where its foot is, and the scene eases from one
/// page's to the next's, so Boop itself moves and nothing is swapped.
struct DeskLook: Equatable {
    /// Down to the scene's foot, `overlap` of it under the sheet.
    var height: CGFloat = 288
    /// The slime's own width, none for a page with no Boop on it, and where
    /// its foot and its middle are.
    var boop: CGFloat = 183
    var foot: CGFloat = 207
    var middle: CGFloat = Theme.width / 2
    var light: Color
    /// The light's middle, and how strong it is.
    var glow: CGFloat = 214
    var glowWidth: CGFloat = 309
    var strength = 0.75
    /// The desk's top, on a page where Boop has none of its own.
    var desk: CGFloat?
    /// A still look in Boop's place: one the board would draw with words
    /// of its own over it.
    var still: SmallBoop?
    /// How far that look hops as it comes.
    var lift: CGFloat = 0

    /// How far the sheet comes up over the scene.
    static let overlap: CGFloat = 31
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

/// The window's black glass: Boop, its light and its desk.
struct DeskScene: View {
    @ObservedObject var model: AppModel
    let look: DeskLook
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topLeading) {
            Theme.night
            Glow(color: look.light).frame(width: look.glowWidth + 50, height: 106)
                .opacity(look.boop > 0 ? look.strength : 0)
                .position(x: look.middle, y: look.glow)
            if let desk = look.desk {
                Capsule().fill(Theme.desk).frame(width: 257, height: 8)
                    .position(x: Theme.width / 2, y: desk + 4)
                    .transition(.opacity)
            }
            if look.boop > 0 { boop.transition(.opacity) }
        }
        .frame(width: Theme.width, height: look.height)
        .clipped()
        .accessibilityHidden(true)
    }

    /// Boop that couldn't start is out cold, on any page.
    private var still: SmallBoop? { model.startError == nil ? look.still : SmallBoop(mood: "faint") }

    @ViewBuilder private var boop: some View {
        // Its live self stays, held, behind a still look: it's one page,
        // slow to make again.
        if model.showsSlime {
            LiveBoop(model: model, width: look.boop, held: still != nil)
                .stands(at: look.middle, look.foot, foot: LiveBoop.foot)
                .opacity(still == nil ? 1 : 0)
        }
        if let still {
            CutBoop(look: still, color: model.color, width: look.boop)
                .keyframeAnimator(initialValue: CGFloat(0), trigger: still) { boop, y in boop.offset(y: y) } keyframes: { _ in
                    SpringKeyframe(reduceMotion ? 0 : look.lift, duration: 0.18)
                    SpringKeyframe(0, duration: 0.4)
                }
                .stands(at: look.middle, look.foot)
        } else if !model.showsSlime {
            BoopFace(mood: model.startError == nil ? FaceMood(model.status) : .stopped, size: look.boop * 0.62)
                .stands(at: look.middle, look.foot)
        }
    }
}

extension View {
    /// Stands with its foot (how far down its own frame that is) at a place
    /// on the scene, whose size stays as it is when this reaches past it.
    fileprivate func stands(at x: CGFloat, _ y: CGFloat, foot: CGFloat = 1) -> some View {
        Color.clear.overlay(alignment: .topLeading) {
            alignmentGuide(.top) { $0.height * foot - y }.alignmentGuide(.leading) { $0.width / 2 - x }
        }
    }
}

/// Boop itself, live, cut free of its glass: `width` is the slime's, and
/// round it there's room for what it holds or sits at.
struct LiveBoop: View {
    @ObservedObject var model: AppModel
    let width: CGFloat
    var held = false
    @Environment(\.stillMotion) private var still

    /// The slime's width in the panel's pixels, and where its foot is down
    /// the part of the panel that shows (`SlimeFaceView.stage`).
    private static let slime: CGFloat = 293
    static let foot: CGFloat = 305 / SlimeFaceView.stage.height

    /// The slime while the runtime starts, before its first status.
    static let waking = BoardState(doing: "asleep", mood: CharacterPack.active.startupMood, attn: nil, working: 0, vol: 0)

    var body: some View {
        let snapshot = model.status?.snapshot ?? Self.waking
        let k = width / Self.slime
        Group {
            if still, let image = model.slime.stillStage?(snapshot) {
                Image(nsImage: image).resizable()
            } else {
                SlimeView(feed: model.slime, snapshot: snapshot, visible: model.shown && !still && !held, zoomed: false, free: true)
            }
        }
        .frame(width: SlimeFaceView.stage.width * k, height: SlimeFaceView.stage.height * k)
    }
}

/// A page of the window: a scene, what's written on it, and the sheet of
/// paper over its foot.
struct DeskPage<OnGlass: View, OnPaper: View>: View {
    @ObservedObject var model: AppModel
    let look: DeskLook
    @ViewBuilder var glass: OnGlass
    @ViewBuilder var paper: OnPaper

    var body: some View {
        ZStack(alignment: .top) {
            DeskScene(model: model, look: look)
            glass.frame(width: Theme.width, height: look.height, alignment: .top)
                .foregroundStyle(.white)
            VStack(alignment: .leading, spacing: 12) { paper }
                .padding(.top, 14)
                .padding(.horizontal, Theme.deskGutter)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(Theme.paper, in: Self.sheet)
                .padding(.top, look.height - DeskLook.overlap)
        }
    }

    static var sheet: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26, style: .continuous)
    }
}

/// The scene's top line: who this is, or the way back, and one thing at
/// the right.
struct DeskHeader<Trailing: View>: View {
    let title: String
    var back: (() -> Void)?
    /// How Boop feels, and why.
    var mood: (String, why: String?)?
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
                        Text(title)
                        if let mood { feeling(mood.0, mood.why) }
                    }
                }
            }
            .font(.deskTitle)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
            trailing.fixedSize().frame(minHeight: 34)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, Theme.deskGutter)
        .padding(.top, 17)
    }
}

extension DeskHeader {
    /// "**Focused** · the tests are running", on two lines when it needs them.
    private func feeling(_ mood: String, _ why: String?) -> some View {
        (Text(mood).fontWeight(.semibold).foregroundStyle(.white)
            + Text(why.map { " \u{00B7} \($0)" } ?? "").foregroundStyle(Theme.nightSoft))
            .font(.deskSub)
            .lineLimit(2)  // cut: whole on the Boop tab and in .help
            .help([mood, why].compactMap { $0 }.joined(separator: " \u{00B7} "))
    }
}

extension DeskHeader where Trailing == EmptyView {
    init(title: String, back: (() -> Void)? = nil) { self.init(title: title, back: back) { EmptyView() } }
}

/// What Boop has to say, under it on the glass, and one button beside it.
struct DeskWords<Trailing: View>: View {
    let headline: String
    var sub: String?
    var needsYou = false
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .center, spacing: Theme.gapMid) {
            VStack(alignment: .leading, spacing: Theme.hair) {
                Text(headline).font(headline.count > 18 ? .boop(16, .bold) : .deskTitle)
                    .foregroundStyle(needsYou ? Theme.amber : .white)
                    .lineLimit(2)  // cut: a thread's long name; whole in .help and on its row
                    .help(headline)
                if let sub {
                    Text(sub).font(.deskSub).foregroundStyle(Theme.nightSoft)
                        .lineLimit(2)  // cut: whole in .help
                        .help(sub)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing.fixedSize()
        }
        .padding(.horizontal, Theme.deskGutter)
    }
}

/// The window's buttons, all capsules in the rounded voice.
struct DeskButtonStyle: ButtonStyle {
    enum Kind {
        /// On the glass, quiet: Talk. On the glass, asked for: white.
        case glass, white
        /// Needs you's one button.
        case amber
        /// On the paper: the one that does it, and the one that doesn't.
        case ink, soft
        /// On a card on the paper.
        case raised
        /// What can't be undone.
        case danger
    }
    var kind: Kind
    var height: CGFloat = 34
    var wide = false
    @ViewState private var hovering = false
    @Environment(\.isEnabled) private var enabled
    /// Where rows are closer (`DeskRow`), a row's button is lower, so two never touch.
    @Environment(\.paneFold) private var fold

    func makeBody(configuration: Configuration) -> some View {
        let height = fold > 0 && self.height == 31 ? 25 : self.height
        let (fill, label): (Color, Color) = switch kind {
        case .glass: (Theme.nightButton, .white)
        case .white: (.white, Color(hex: Palette.inkLight))
        case .amber: (Theme.amber, Theme.onAmber)
        case .ink: (Theme.fill, Theme.fillLabel)
        case .soft: (Theme.tabs, Theme.ink)
        case .raised: (Theme.tabOn, Theme.ink)
        case .danger: (Theme.tabs, Theme.clayInk)
        }
        return configuration.label
            .font(kind == .amber || wide ? .boop(14) : .deskButton)
            .foregroundStyle(label)
            .fixedSize()
            .padding(.horizontal, kind == .amber || kind == .white ? 17 : 14)
            .frame(maxWidth: wide ? .infinity : nil)
            .frame(height: height)
            .background(fill, in: Capsule())
            .brightness(!enabled ? 0 : hovering ? ([.amber, .white, .soft, .raised, .danger].contains(kind) ? -0.04 : 0.07) : 0)
            .opacity(enabled ? 1 : Theme.disabled)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .contentShape(Capsule())
            .onHover { hovering = $0 }
            .animation(.boopSettle, value: hovering)
            .animation(.boopSettle, value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == DeskButtonStyle {
    static func desk(_ kind: DeskButtonStyle.Kind, height: CGFloat = 34, wide: Bool = false) -> DeskButtonStyle {
        DeskButtonStyle(kind: kind, height: height, wide: wide)
    }
}

/// A round button on the glass, with a symbol for its word.
struct DeskIconButton: View {
    let symbol: String
    let label: String
    var size: CGFloat = 34
    let act: () -> Void

    var body: some View {
        Button(action: act) {
            Image(systemName: symbol).font(.system(size: size * 0.38, weight: .semibold))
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
    let title: String
    var sub: String?
    /// Something's wrong with it, which `sub` says.
    var trouble = false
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
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.deskRow).foregroundStyle(Theme.ink)
                    if let sub { Text(sub).font(.deskLine).foregroundStyle(trouble ? Theme.clayInk : Theme.inkSoft) }
                    if let more { MoreDetails(more) }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                trailing
            }
            below
        }
        .padding(.vertical, sub == nil ? 0 : fold == 0 ? 7 : 4)
        .frame(minHeight: (sub == nil ? 38 : 50) - (fold == 0 ? 0 : 8))
        .background { if lit { Theme.tabs.opacity(0.55).padding(.horizontal, -Theme.gapMid) } }
        .overlay(alignment: .top) { Hairline() }
        .contentShape(Rectangle())
        .explains(tip)
    }
}

extension DeskRow where Below == EmptyView {
    init(title: String, sub: String? = nil, trouble: Bool = false, more: String? = nil, tip: Tip? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.init(title: title, sub: sub, trouble: trouble, more: more, tip: tip, trailing: trailing) { EmptyView() }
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
            DeskRow(title: title, tip: tip) { Opens(value: value, trouble: trouble) }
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
            Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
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
    /// The one box on the paper: a trouble, or an offer.
    func deskCard() -> some View { background(Theme.tabs, in: RoundedRectangle(cornerRadius: 15, style: .continuous)) }
}

extension FormatStyle where Self == Date.FormatStyle {
    /// A time as a row's first word: "10:42".
    static var short: Date.FormatStyle { Date.FormatStyle().hour(.defaultDigits(amPM: .omitted)).minute() }
}

/// The window's three tabs, the one open raised on the well. ⌘1, ⌘2 and ⌘3
/// open them too.
struct TabBar: View {
    @Binding var tab: Tab

    var body: some View {
        HStack(spacing: Theme.hair) {
            ForEach(Array(Tab.allCases.enumerated()), id: \.element) { i, each in
                let on = each == tab
                Button { withAnimation(.boopSettle) { tab = each } } label: {
                    Text(each.title)
                        .font(.deskButton)
                        .foregroundStyle(on ? Theme.ink : Theme.inkSoft)
                        .frame(maxWidth: .infinity)
                        .frame(height: 33)
                        .background { if on { Capsule().fill(Theme.tabOn) } }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Theme.tabs, in: Capsule())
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

/// A small Boop on its agent's light: the person's colour, always, and the
/// light says which agent it is.
struct LitBoop: View {
    let look: SmallBoop
    let color: Int
    let light: Color
    var width: CGFloat = 38
    /// Brighter on black than on paper.
    var strength = 0.95

    var body: some View {
        CutBoop(look: look, color: color, width: width)
            .padding(.horizontal, width * 0.16)
            .background(alignment: .bottom) {
                Glow(color: light)
                    .frame(width: width * 1.6, height: width * 0.8)
                    .opacity(strength)
                    .offset(y: width * 0.28)
            }
    }
}

extension AppModel {
    /// Boop's colour, and the light it stands in by itself.
    var color: Int { (status ?? latest)?.settings.color ?? 0 }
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
