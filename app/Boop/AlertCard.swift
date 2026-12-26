import AppKit
import BoopKit
import SwiftUI

/// One of your alerts under Boop's icon in the menu bar, while Boop has no
/// body to tell of it: a meeting, a reminder, new mail. `AgendaController`
/// says when it comes and goes; a click opens what it's about.
@MainActor
final class AlertCard {
    private let model: AppModel
    /// Where the menu-bar icon is.
    private let icon: () -> NSRect?
    private var panel: NSPanel?
    /// The one showing, or closed by you, so it isn't shown again.
    private var token: Int?

    init(model: AppModel, icon: @escaping () -> NSRect?) {
        (self.model, self.icon) = (model, icon)
    }

    /// The alert to show, as `AgendaController` hands it over every second
    /// while it's up; nil takes it down.
    func show(_ alert: [String: Any]?) {
        guard let alert, let token = alert["token"] as? Int, let heading = alert["heading"] as? String else {
            token = nil
            return hide()
        }
        guard token != self.token else { return }
        self.token = token
        let view = AlertCardView(heading: heading, detail: alert["detail"] as? String ?? "", color: model.color,
                                 open: { AgendaController.shared.seen(token, open: true) }, close: { [weak self] in self?.hide() })
        let host = AlertHost(rootView: view.boopWindow(model.color))
        let panel = panel ?? .floating()
        self.panel = panel
        panel.contentView = host
        let size = host.fittingSize
        panel.setFrame(Self.frame(size, under: icon(), on: NSScreen.screens.first?.visibleFrame ?? .zero), display: true)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.2; panel.animator().alphaValue = 1 }
        NSAccessibility.post(element: panel, notification: .announcementRequested, userInfo: [
            .announcement: "\(heading). \(alert["detail"] as? String ?? "")", .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        AgendaController.shared.seen(token, open: false)
    }

    /// Under the icon and wholly on the screen; with the icon hidden, in
    /// the corner it would be in.
    static func frame(_ size: CGSize, under icon: NSRect?, on screen: NSRect) -> NSRect {
        let middle = icon.flatMap { $0.midX > screen.minX && $0.midX < screen.maxX ? $0.midX : nil } ?? screen.maxX
        let x = min(max(middle - size.width / 2, screen.minX), screen.maxX - size.width)
        return NSRect(x: x, y: screen.maxY - size.height, width: size.width, height: size.height)
    }

    private func hide() {
        guard let panel, panel.isVisible else { return }
        panel.orderOut(nil)
    }
}

/// It takes a click while another app is in front.
private final class AlertHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct AlertCardView: View {
    let heading: String
    let detail: String
    let color: Int
    let open: () -> Void
    let close: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            LitBoop(look: SmallBoop(mood: "happy"), color: color, light: AppModel.ownLight(color), width: 34)
            VStack(alignment: .leading, spacing: 0) {
                Text(heading).font(.bodyStrong).foregroundStyle(.white)
                Text(detail).font(.detail).foregroundStyle(Theme.nightSoft)
            }
            .lineLimit(2)  // cut: a meeting's long title; whole in .help, and where it opens
            .help("\(heading)\n\(detail)")
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: close) {
                Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.nightSoft)
                    .frame(width: 20, height: 20).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
        }
        .padding(12)
        .frame(width: 280)
        .besideTheBar()
        .onTapGesture(perform: open)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Open", open)
        // Room for its shadow.
        .padding(10)
    }
}
