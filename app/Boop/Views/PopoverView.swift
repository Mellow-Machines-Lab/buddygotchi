import AppKit
import BoopKit
import SwiftUI

/// The popover. One column in your Boop's colour, at one height; the
/// overview's three tabs (Now, Boop and World), Settings and What Boop knows
/// open inside it. A tab's long lists fold to fit it, so an everyday tab
/// opens whole, and what's still taller scrolls. It never changes size
/// while it's open: a short tab leaves page under it, where a popover that
/// fitted each tab shrank and grew as tabs changed and the world loaded.
/// Setup is onboarding's, in its own window.
struct PopoverView: View {
    @ObservedObject var model: AppModel
    var onClose: () -> Void = {}
    /// For the pictures (`Snapshots`): a height of its own, whatever the screen.
    var height: CGFloat? = nil
    @Environment(\.stillMotion) private var still

    /// The popover's one height: `Theme.height`, or what a small screen has.
    private var fits: CGFloat { height ?? min(Theme.height, (NSScreen.main?.visibleFrame.height ?? 900) - 60) }

    var body: some View {
        VStack(spacing: 0) {
            // Stacked, not in a column: while one pane fades into the
            // other, the column would hold both, and the popover grow to
            // their sum for a moment.
            ZStack(alignment: .top) {
                switch model.pane {
                case .overview: OverviewPane(model: model)
                case .settings: SettingsPane(model: model)
                case .colour: ColourPane(model: model)
                case .lively: LivelyPane(model: model)
                case .agents: AgentsPane(model: model)
                case .more: MorePane(model: model)
                case .board: BoardPane(model: model)
                case .voice: VoicePane(model: model)
                case .alerts: CalendarReviewView(model: model)
                case .memory: MemoryPane(model: model)
                }
            }
            .transition(.opacity)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .background(shortcuts)
        .frame(width: Theme.width, height: fits)
        .background(Theme.paper)
        .foregroundStyle(Theme.ink)
        .tint(Theme.ink)
        .boopWindow(model.color)
        .onChange(of: model.color) { SmallBoop.warm(model.color) }
        .animation(.boopSettle, value: model.pane)
        // Closed, it's out of sight but not gone: nothing loops, for nobody.
        .environment(\.stillMotion, still || !model.shown)
        // Esc goes back from another pane first, as its chevron does.
        .onExitCommand(perform: escape)
    }

    private func escape() {
        if model.pane == .overview, model.talk.phase != .off { model.endTalk() }
        else if model.pane == .overview, model.worldPick != nil { withAnimation(.boopSettle) { model.worldPick = nil } }
        else if model.back == nil { onClose() }
        else if model.pane != .alerts || !CalendarReview.shared.requestingAccess { model.goBack() }
    }

    /// What the keys do from anywhere in the window. A bug report works while
    /// Boop isn't running, when it couldn't start.
    private var shortcuts: some View {
        Group {
            Button("Report a bug") { model.reportBug() }.keyboardShortcut("b", modifiers: .command)
            Button("What \(model.name) knows") { model.pane = .memory }.keyboardShortcut("m", modifiers: [.command, .shift])
            Button("Quit") { NSApp.terminate(nil) }.keyboardShortcut("q", modifiers: .command)
            // With no field in use, no view hears Esc, and macOS would close the window.
            Button("Back", action: escape).keyboardShortcut(.cancelAction)
        }
        .buttonStyle(.plain).opacity(0).frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }
}

/// A scroll view as tall as its content, up to the room it's given: a pane
/// that fits is laid out in place. A longer one first folds its lists, a
/// step at a time (`paneFold`, up to `folds`), and scrolls only when it
/// doesn't fit at the last step.
struct FittedScroll<Content: View>: View {
    /// The steps the content can fold by.
    var folds = 0
    /// The first step worth trying: the ones before it can't fit.
    var from = 0
    /// Its long list is open, so the steps between the first and the last
    /// would each lay the whole of it out to be no shorter.
    var whole = false
    /// Too many rows for the window at any step: it scrolls, untried.
    var long = false
    @ViewBuilder var content: Content
    /// Where the content ends, in the scroll view's own space.
    @ViewState private var bottom: CGFloat = 0
    private static var space: String { "fitted-scroll" }

    private var steps: [Int] { long ? [] : whole && folds > 1 ? [0, folds] : Array(from...folds) }

    var body: some View {
        // All the room there is, whatever the content takes.
        Color.clear
            .frame(maxHeight: .infinity)
            .overlay(alignment: .topLeading) {
                // A pane that fits doesn't scroll: with scroll bars always
                // shown (a mouse, or System Settings), a scroll view takes
                // their width from its content, which then wraps taller than
                // its measure and is cut off at the bottom behind a bar.
                ViewThatFits(in: .vertical) {
                    ForEach(steps, id: \.self) { step in
                        content.environment(\.paneFold, step).fixedSize(horizontal: false, vertical: true)
                    }
                    ScrollView {
                        content.environment(\.paneFold, folds).padding(.horizontal, Theme.deskGutter).background(GeometryReader { g in
                            Color.clear.preference(key: ContentBottom.self, value: g.frame(in: .named(Self.space)).maxY)
                        })
                    }
                    .coordinateSpace(name: Self.space)
                    // What reaches the window's edges isn't cut at the page's sides.
                    .padding(.horizontal, -Theme.deskGutter)
                    .scrollBounceBehavior(.basedOnSize)
                    // Scroll bars over the content, never beside it: with a
                    // mouse's bars, which take their width from the content,
                    // none, so the cards line up with the header; the fade
                    // says there's more.
                    .scrollIndicators(NSScroller.preferredScrollerStyle == .legacy ? .never : .automatic)
                    .onPreferenceChange(ContentBottom.self) { bottom = $0 }
                    .overlay(alignment: .bottom) {
                        GeometryReader { g in
                            // While more is below: a fade into the footer,
                            // so the last row isn't cut through its words.
                            PageFade()
                                .frame(height: Theme.deskGutter)
                                .frame(maxHeight: .infinity, alignment: .bottom)
                                .opacity(bottom > g.size.height + 1 ? 1 : 0)
                                .animation(.boopSettle, value: bottom > g.size.height + 1)
                        }
                        .allowsHitTesting(false)
                    }
                }
            }
    }
}

/// Into the page's own colour, from nothing.
private struct PageFade: View {
    @Environment(\.boopColor) private var color
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let page = Tone.paper.color(color, scheme)
        LinearGradient(colors: [page.opacity(0), page], startPoint: .top, endPoint: .bottom)
    }
}

/// Where a scroll view's content ends, so it knows whether more is below.
private struct ContentBottom: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
