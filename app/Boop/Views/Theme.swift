import AppKit
import BoopKit
import SwiftUI

/// The app's palette: black glass at the top, where Boop lives, and a sheet
/// of paper over its foot for words, warm in light and slate in dark. A
/// tint on the paper is a step darker than it in light, lighter in dark: it
/// marks a row, and boxes only an offer or a choice. Blue is what's on or
/// chosen. One filled button, and one amber, for needs you only. Sage means
/// connected and done, and clay means trouble. It's hand-set rather than the
/// system's greys, because the window belongs to an object on your desk.
/// Every `*Ink` tone clears 4.5:1 on its paper, cards, the well and its own
/// chip (`Boop --snapshots` checks); `inkFaint` doesn't and is for
/// decoration and disabled things only, never text. A colour that carries
/// meaning as a shape (a dot, a bar, a ring, a switch) clears 3:1 on what
/// it's drawn on: the device's bright colours have a darker partner on
/// light paper.
enum Palette {
    static let paperLight = "#FFFEFB", paperDark = "#14171E"
    static let raisedLight = "#F6F0E5", raisedDark = "#20242E"
    static let wellLight = "#EAE2D5", wellDark = "#2B303C"
    static let hairlineLight = "#EDE6DA", hairlineDark = "#2C313D"
    static let hairlineStrongLight = "#D6C8B2", hairlineStrongDark = "#434B5C"
    static let inkLight = "#221D16", inkDark = "#F4F1EA"
    static let inkSoftLight = "#665D4F", inkSoftDark = "#A9AFBD"
    static let inkFaintLight = "#A29888", inkFaintDark = "#6D7486"

    /// The device's amber (firmware `palette.h`).
    static let amber = "#FFB000"
    /// The menu-bar icon's amber on a light menu bar, where the device's is
    /// 1.7:1; also needs you's dot and bar on light paper.
    static let menuAmberLight = "#B87400"
    /// Under the picture of an agent that needs you.
    static let amberWashLight = "#FFF1D0", amberWashDark = "#352A14"
    static let sage = "#6E9B5E", sageInkLight = "#466638", sageInkDark = "#A3CC90"
    /// Sage as a shape on light paper (a full ring, a switch that's on),
    /// where the device's is 2.8:1 on a card.
    static let sageSignalLight = "#5E8C4F"
    /// What's chosen, on, or filling: Boop's blue, in a tone that reads on each paper.
    static let ringLight = "#2B7FD8", ringDark = "#4AA3F2"
    /// A switch's track while it's off.
    static let controlOffLight = "#877D6E", controlOffDark = "#7A8296"
    /// What's chosen in a segmented control, raised off its well: the card's
    /// own white in light, a step lighter than the well in dark.
    static let liftedLight = "#FFFFFF", liftedDark = "#454D5E"
    static let clayInkLight = "#9C3B2E", clayInkDark = "#F09384"

    /// Where Boop lives, a breath off black, and what's written on it.
    static let night = "#05070D", nightButton = "#1B2130", nightSoft = "#C9CEDE"
    /// Needs you's ink on its amber, the softer one, and a button's label on
    /// the ink.
    static let onAmber = "#221700", onAmberSoft = "#4A3300", onAmberLabel = "#FFF6E0"
    /// The light on the ground under each agent's Boop, by its lane on the
    /// board: teal, pink, purple, green, pearl and blue.
    static let lights = ["#1F9C90", "#D6499A", "#8B6CF0", "#5A9E3A", "#A7A1AE", "#2F8FE6"]

    /// A turn that broke: the mark's fill, white on it.
    static let stopped = "#C0503F"
    /// The light each kind of agent has in Settings: Claude Code, Codex.
    static let claude = "#D97757", codex = "#8B6CF0"

    /// The device's black glass, the oat of its text, and the designs' coral
    /// cheeks. Glass with an oat label is the filled button on light
    /// paper; on dark paper it's the other way round.
    static let glass = "#000000", glassPressed = "#2A2620", oat = "#E8DCC4", oatPressed = "#CFC2A8"
    static let blush = "#F1787D"
    /// The blush as a shape on light paper: the "something new" dot. The
    /// face's own is 2.3:1 there.
    static let careSignalLight = "#D9536A"
    /// The medals' gold, silver and bronze, and their partners on light paper,
    /// where silver is 1.3:1.
    static let medals = ["#E9BD5A", "#CFD5DC", "#D39A6A"], medalsLight = ["#A57A1B", "#7A8899", "#B5713A"]
}

enum Theme {
    private static func adaptive(_ light: String, _ dark: String) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            NSColor(hex: appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light)
        })
    }

    static let paper = adaptive(Palette.paperLight, Palette.paperDark)
    static let raised = adaptive(Palette.raisedLight, Palette.raisedDark)
    static let well = adaptive(Palette.wellLight, Palette.wellDark)
    static let hairline = adaptive(Palette.hairlineLight, Palette.hairlineDark)
    static let hairlineStrong = adaptive(Palette.hairlineStrongLight, Palette.hairlineStrongDark)

    static let ink = adaptive(Palette.inkLight, Palette.inkDark)
    static let inkSoft = adaptive(Palette.inkSoftLight, Palette.inkSoftDark)
    static let inkFaint = adaptive(Palette.inkFaintLight, Palette.inkFaintDark)

    static let amber = Color(hex: Palette.amber)
    /// Needs you as a shape: a dot or a bar, which must read on light paper.
    static let amberSignal = adaptive(Palette.menuAmberLight, Palette.amber)
    /// Good as a shape: a full ring, a switch that's on.
    static let sageSignal = adaptive(Palette.sageSignalLight, Palette.sage)
    static let ring = adaptive(Palette.ringLight, Palette.ringDark)
    /// Something new came for Boop: the face's blush.
    static let careSignal = adaptive(Palette.careSignalLight, Palette.blush)
    /// Gold, silver and bronze, by place.
    static func medal(_ place: Int) -> Color { adaptive(Palette.medalsLight[place], Palette.medals[place]) }
    static let controlOff = adaptive(Palette.controlOffLight, Palette.controlOffDark)
    static let lifted = adaptive(Palette.liftedLight, Palette.liftedDark)
    static let amberWash = adaptive(Palette.amberWashLight, Palette.amberWashDark)
    static let sage = Color(hex: Palette.sage)
    static let sageInk = adaptive(Palette.sageInkLight, Palette.sageInkDark)
    static let clayInk = adaptive(Palette.clayInkLight, Palette.clayInkDark)

    static let glass = Color(hex: Palette.glass)
    static let night = Color(hex: Palette.night)
    static let nightButton = Color(hex: Palette.nightButton)
    static let nightSoft = Color(hex: Palette.nightSoft)
    static let onAmber = Color(hex: Palette.onAmber)
    static let onAmberSoft = Color(hex: Palette.onAmberSoft)
    static let onAmberLabel = Color(hex: Palette.onAmberLabel)
    /// The filled button: black glass with an oat label on light paper. On
    /// dark paper glass would read as a hole, no heavier than an outlined
    /// button, so there it's oat with a glass label.
    static let fill = adaptive(Palette.inkLight, Palette.oat)
    static let fillPressed = adaptive(Palette.glassPressed, Palette.oatPressed)
    static let fillLabel = adaptive(Palette.oat, Palette.glass)
    /// What's disabled, at this opacity.
    static let disabled = 0.5
    static let blush = Color(hex: Palette.blush)

    // One spacing scale, on a 4 pt grid, so margins can't drift a point or
    // two per view: 2, 4, 8, 12, 16, 24. No arithmetic on them: a value
    // that isn't on the scale is a new token or a mistake. The popover is
    // roomy on purpose (2026-11-15: 420 pt wide, 24 pt sides, 16 pt inside
    // a card, 13 pt text): the room is for air round each thing, not for
    // more things.
    /// A title over its detail; lining loose text up with a card's edge.
    static let hair: CGFloat = 2
    /// An icon to its word; lines in a group.
    static let gapTight: CGFloat = 4
    /// The icon column to its text; between cards; a row's vertical padding.
    static let gapSnug: CGFloat = 8
    /// A row's vertical padding when it has more than one line; a button's sides.
    static let gapMid: CGFloat = 12
    /// A card's padding; a row's horizontal padding.
    static let gap: CGFloat = 16
    /// The popover's sides.
    static let gutter: CGFloat = 24
    /// The desk window's sides: every row, title, arrow and button starts
    /// and ends here.
    static let deskGutter: CGFloat = 20
    /// Between two groups on the window's paper.
    static let deskGap: CGFloat = 14
    /// A row's least height, and with a line under its title.
    static let row: CGFloat = 40, rowTall: CGFloat = 52
    /// The smallest a control is to the pointer.
    static let target: CGFloat = 24
    /// A small button's height, a button's, and the one a page is for.
    static let button: CGFloat = 26, buttonTall: CGFloat = 32, buttonMain: CGFloat = 36

    /// Cards, the terminal, the name field.
    static let cardRadius: CGFloat = 12
    /// Wells, tracks and fields. Buttons and chips are capsules.
    static let wellRadius: CGFloat = 8
    /// Segments, and the wash under a quiet button.
    static let chipRadius: CGFloat = 6
    static let width: CGFloat = 360
    /// The popover's one height, whatever it shows: the tabs and Settings
    /// change inside it, and it never resizes under the pointer.
    static let height: CGFloat = 600
}

extension Font {
    /// Rounded for names, titles and numbers: the friendly voice. Body text
    /// stays the system face. Prefer the named styles below.
    static func boop(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    // The type scale, by what the text is. Nothing a person reads is under 11 pt.
    /// Onboarding's titles.
    static let boopDisplay = boop(26, .bold)
    /// The desk window's words: what Boop says large, its sheet's headings,
    /// buttons and tabs, a row's title, its line, and the soft line under a
    /// headline.
    static let deskTitle = boop(18, .bold)
    static let deskHeading = Font.system(size: 14, weight: .semibold)
    static let deskButton = boop(13)
    static let deskRow = Font.system(size: 13)
    static let deskRowStrong = Font.system(size: 13, weight: .semibold)
    static let deskLine = Font.system(size: 12)
    static let deskSub = Font.system(size: 12)
    /// Text. A row's title is medium; a card's title is semibold.
    static let body = Font.system(size: 13)
    static let bodyMedium = Font.system(size: 13, weight: .medium)
    static let bodyStrong = Font.system(size: 13, weight: .semibold)
    /// Detail lines; small buttons.
    static let detail = Font.system(size: 12)
    static let detailStrong = Font.system(size: 12, weight: .medium)
    /// A file's path; a system's raw words.
    static let mono = Font.system(size: 12, design: .monospaced)
}

// MARK: - Motion

extension Animation {
    static func boopEase(_ duration: Double = 0.3) -> Animation {
        .timingCurve(0.22, 1, 0.36, 1, duration: duration)
    }

    /// Tone crossfades and number changes: a soft settle, no bounce.
    static var boopSettle: Animation { boopEase(0.28) }

    /// Something arriving: one gentle overshoot, like the device's cards.
    static var boopPop: Animation { .spring(response: 0.34, dampingFraction: 0.68) }
}

// A plain key: the `@Entry` macro's plugin isn't in Command Line Tools.
private struct PaneFoldKey: EnvironmentKey {
    static let defaultValue = 0
}

extension EnvironmentValues {
    /// How much a pane folds away so that it fits its room (`FittedScroll`):
    /// 0 shows everything, and each step up shows shorter lists.
    var paneFold: Int {
        get { self[PaneFoldKey.self] }
        set { self[PaneFoldKey.self] = newValue }
    }
}

private struct StillMotionKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Holds every looping animation still: for snapshots, and while the
    /// popover is closed.
    var stillMotion: Bool {
        get { self[StillMotionKey.self] }
        set { self[StillMotionKey.self] = newValue }
    }
}

// MARK: - Building blocks

/// Words that age with the clock ("3 min", "Quiet 12m"), drawn again on
/// `schedule` while the popover is open. Still, nothing ticks: the words
/// are drawn as of now, and the clock starts afresh when it opens.
struct Ticking<Schedule: TimelineSchedule, Content: View>: View {
    var schedule: Schedule
    @ViewBuilder var content: (Date) -> Content
    @Environment(\.stillMotion) private var still

    init(_ schedule: Schedule, @ViewBuilder content: @escaping (Date) -> Content) {
        self.schedule = schedule
        self.content = content
    }

    var body: some View {
        if still {
            content(Date())
        } else {
            TimelineView(schedule) { context in content(context.date) }
        }
    }
}

/// The raw detail under plain words, behind Details, for whoever wants it.
struct MoreDetails: View {
    let text: String
    @ObservedObject private var open = OpenDetails.shared

    init(_ text: String) { self.text = text }

    /// Open or not, by its text, the same in every copy of it: FittedScroll
    /// lays its content out more than once, and a copy's own state would
    /// open the one clicked while the copy that sets the height stayed shut.
    private var shown: Bool { open.texts.contains(text) }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Button { withAnimation(.boopSettle) { open.toggle(text) } } label: {
                Label("Details", systemImage: shown ? "chevron.down" : "chevron.right")
            }
            .buttonStyle(.plain)
            .font(.detailStrong).foregroundStyle(Theme.inkSoft)
            .padding(.top, 2)
            if shown {
                Text(text).caption()
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
    }
}

/// Which Details are open, by their text, for the app's lifetime.
@MainActor
final class OpenDetails: ObservableObject {
    static let shared = OpenDetails()
    @Published private(set) var texts: Set<String> = []
    /// Opens it, for a snapshot to show.
    func show(_ text: String) { texts.insert(text) }
    func toggle(_ text: String) {
        if texts.remove(text) == nil { texts.insert(text) }
    }
    /// Folds the long lists again, so the popover opens whole next time.
    func foldLists() { texts.subtract([AgentList.moreKey, WorldPane.moreKey, MemoryPane.recentKey]) }
}

struct Hairline: View {
    var body: some View {
        Rectangle().fill(Theme.hairline).frame(height: 1)
    }
}

extension View {
    /// Small soft text: a caption under or beside what it explains.
    func caption() -> some View {
        font(.detail).foregroundStyle(Theme.inkSoft)
    }
}

extension View {
    /// The chosen option of a segmented row, raised off its well.
    func liftedChip(_ on: Bool) -> some View {
        background {
            if on {
                RoundedRectangle(cornerRadius: Theme.chipRadius, style: .continuous).fill(Theme.lifted)
                    .shadow(color: .black.opacity(0.1), radius: 1.5, y: 0.5)
            }
        }
    }
}

extension View {
    /// A plain text field in a box of `fill`, whose edge is blue and thicker
    /// while it has the focus.
    func fieldBox(_ fill: Color, radius: CGFloat, focus: FocusState<Bool>.Binding) -> some View {
        textFieldStyle(.plain)
            .background(fill, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(focus.wrappedValue ? Theme.ring : Theme.hairlineStrong, lineWidth: focus.wrappedValue ? 2 : 1))
            .focused(focus)
    }
}

/// A status dot.
struct StateDot: View {
    var tone: Color

    var body: some View {
        Circle().fill(tone).frame(width: 7, height: 7).accessibilityHidden(true)
    }
}

/// Footer and inline buttons: quiet text that darkens on hover, and fades
/// while disabled.
struct QuietButtonStyle: ButtonStyle {
    @ViewState private var hovering = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let lit = enabled && (hovering || configuration.isPressed)
        return configuration.label
            .foregroundStyle(!enabled ? Theme.inkFaint : lit ? Theme.ink : Theme.inkSoft)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: Theme.chipRadius, style: .continuous)
                .fill(!lit ? .clear : configuration.isPressed ? Theme.hairline : Theme.well))
            .contentShape(RoundedRectangle(cornerRadius: Theme.chipRadius, style: .continuous))
            .onHover { hovering = $0 }
            .animation(.boopSettle, value: hovering)
    }
}

/// An on-off switch, drawn here because the system's draws grey in the
/// popover's inactive window, so on looked off. Its knob has two little
/// eyes, open while it's on and shut while it's off.
struct SwitchStyle: ToggleStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let on = configuration.isOn
        return Button { configuration.isOn.toggle() } label: {
            Capsule()
                .fill(on ? Theme.ring : Theme.controlOff)
                .frame(width: 38, height: 22)
                .overlay(alignment: on ? .trailing : .leading) { knob(on).padding(2) }
                .opacity(enabled ? 1 : Theme.disabled)
                .animation(.boopSettle, value: on)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        // VoiceOver reads it as the switch it is.
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }

    private func knob(_ on: Bool) -> some View {
        UnevenRoundedRectangle(topLeadingRadius: 9, bottomLeadingRadius: 8, bottomTrailingRadius: 8, topTrailingRadius: 9, style: .continuous)
            .fill(.white)
            .frame(width: 20, height: 18)
            .overlay {
                HStack(spacing: on ? 4 : 3) {
                    ForEach(0..<2) { _ in Capsule().fill(Theme.onAmber).frame(width: on ? 3 : 4, height: on ? 3.5 : 1.5) }
                }
                .offset(y: -0.5)
            }
            .shadow(color: .black.opacity(0.22), radius: 1, y: 0.5)
    }
}

/// A slider in whole steps from 0 to `most`, drawn here for the reason the
/// switch is: the system's draws grey in the popover's inactive window,
/// and its tick under every step crowds a short track. A groove filled in
/// blue up to a small Boop, which glides from step to step and sleeps at 0.
struct StepSlider: View {
    @Binding var value: Int
    let most: Int
    /// The person's Boop: its colour.
    var color = 0
    @ViewState private var hovering = false
    @ViewState private var dragging = false
    @Environment(\.isEnabled) private var enabled
    static let knob: CGFloat = 30, groove: CGFloat = 4

    var body: some View {
        GeometryReader { geo in
            let run = max(1, geo.size.width - Self.knob)
            let x = run * CGFloat(min(max(value, 0), most)) / CGFloat(max(most, 1))
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.well).frame(height: Self.groove)
                Capsule().fill(Theme.ring).frame(width: x + Self.knob / 2, height: Self.groove)
                CutBoop(look: value == 0 ? .asleep : .awake, color: color, width: Self.knob)
                    .shadow(color: .black.opacity(0.2), radius: 1.5, y: 1)
                    .scaleEffect(dragging ? 1.12 : hovering ? 1.06 : 1)
                    .offset(x: x)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    dragging = true
                    let step = Int(((drag.location.x - Self.knob / 2) / run * CGFloat(most)).rounded())
                    let next = min(max(step, 0), most)
                    if next != value { value = next }
                }
                .onEnded { _ in dragging = false })
            .animation(.boopSettle, value: value)
            .animation(.boopSettle, value: dragging)
            .animation(.boopSettle, value: hovering)
        }
        .frame(height: Theme.button)
        .opacity(enabled ? 1 : Theme.disabled)
        .onHover { hovering = $0 }
        // VoiceOver and the keyboard's arrows take it as the slider it is.
        .accessibilityRepresentation {
            Slider(value: Binding(get: { Double(value) }, set: { value = Int($0.rounded()) }), in: 0...Double(most), step: 1)
        }
    }
}

extension ToggleStyle where Self == SwitchStyle {
    static var boop: SwitchStyle { SwitchStyle() }
}

extension ButtonStyle where Self == QuietButtonStyle {
    static var quiet: QuietButtonStyle { QuietButtonStyle() }
}

/// An icon alone that does something: a cross, a pin, a chevron. Small to
/// the eye, a 24 pt square to the pointer.
struct QuietIconButtonStyle: ButtonStyle {
    @ViewState private var hovering = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let lit = enabled && (hovering || configuration.isPressed)
        return configuration.label
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(!enabled ? Theme.inkFaint : lit ? Theme.ink : Theme.inkSoft)
            .frame(width: Theme.target, height: Theme.target)
            .background(RoundedRectangle(cornerRadius: Theme.chipRadius, style: .continuous)
                .fill(!lit ? .clear : configuration.isPressed ? Theme.hairline : Theme.well))
            .contentShape(RoundedRectangle(cornerRadius: Theme.chipRadius, style: .continuous))
            .onHover { hovering = $0 }
            .animation(.boopSettle, value: hovering)
    }
}

extension ButtonStyle where Self == QuietIconButtonStyle {
    static var quietIcon: QuietIconButtonStyle { QuietIconButtonStyle() }
}

// MARK: - Hex colours

extension Color {
    init(hex: String) {
        self.init(nsColor: NSColor(hex: hex))
    }
}

extension NSColor {
    convenience init(hex: String) {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        let value = UInt64(digits, radix: 16) ?? 0
        self.init(srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
                  blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }
}
