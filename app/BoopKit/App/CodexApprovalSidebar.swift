import AppKit
import ApplicationServices
import Foundation

/// Read-only, opt-in observation of Codex Desktop's visible chat list.
/// A missing snapshot says nothing about whether a request was answered.
enum CodexApprovalSidebar {
    struct Row: Equatable, Sendable {
        let title: String
        let status: String?
        // The exact dedicated approval badges in Codex Desktop. Generic
        // input, unread and progress indicators never count as approval.
        var asksApproval: Bool {
            switch status {
            case "Needs approval", "待审批", "待核准", "承認が必要", "승인 필요", "Genehmigung erforderlich": true
            default: false
            }
        }
    }

    static var trusted: Bool { AXIsProcessTrusted() }

    private static let reading = NSLock()

    /// Call on a utility queue. Never prompt, activate Codex or wait for another poll.
    static func read() -> [Row]? {
        guard !Thread.isMainThread, trusted, reading.try() else { return nil }
        defer { reading.unlock() }
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.openai.codex")
        guard apps.count == 1, let app = apps.first, !app.isHidden, !app.isTerminated else { return nil }
        return try? Snapshot().rows(AXUIElementCreateApplication(app.processIdentifier))
    }

    private enum Failure: Error { case unavailable }

    private final class Snapshot {
        private let deadline = ContinuousClock.now + .seconds(1)
        private var remaining = 800

        /// Batch each element's attributes. A stale element or timeout invalidates
        /// the entire read, since another row could have the very same title.
        private func values(_ item: AXUIElement, _ names: [String]) throws -> [Any] {
            remaining -= 1
            var raw: CFArray?
            guard remaining >= 0, ContinuousClock.now < deadline,
                  AXUIElementSetMessagingTimeout(item, 0.08) == .success,
                  AXUIElementCopyMultipleAttributeValues(item, names as CFArray, [], &raw) == .success,
                  let result = raw as? [Any], result.count == names.count,
                  ContinuousClock.now < deadline else { throw Failure.unavailable }
            // Missing optional attributes are normal. A failed read of an
            // individual attribute must not look like a missing badge.
            for value in result where CFGetTypeID(value as CFTypeRef) == AXValueGetTypeID() {
                let ax = value as! AXValue
                if AXValueGetType(ax) == .axError {
                    var error = AXError.success
                    guard AXValueGetValue(ax, .axError, &error),
                          error == .noValue || error == .attributeUnsupported else { throw Failure.unavailable }
                }
            }
            return result
        }

        private struct Node {
            let item: AXUIElement
            let role: String
            let subrole: String?
            let children: [AXUIElement]
        }

        private func node(_ item: AXUIElement) throws -> Node {
            let fields = try values(item, ["AXRole", "AXSubrole", "AXChildren"])
            guard let role = fields[0] as? String else { throw Failure.unavailable }
            return Node(item: item, role: role, subrole: fields[1] as? String,
                        children: fields[2] as? [AXUIElement] ?? [])
        }

        private func bounds(_ item: AXUIElement) throws -> CGRect {
            let fields = try values(item, ["AXPosition", "AXSize"])
            var origin = CGPoint.zero, size = CGSize.zero
            guard CFGetTypeID(fields[0] as CFTypeRef) == AXValueGetTypeID(),
                  CFGetTypeID(fields[1] as CFTypeRef) == AXValueGetTypeID(),
                  AXValueGetValue(fields[0] as! AXValue, .cgPoint, &origin),
                  AXValueGetValue(fields[1] as! AXValue, .cgSize, &size) else { throw Failure.unavailable }
            return CGRect(origin: origin, size: size)
        }

        func rows(_ app: AXUIElement) throws -> [Row]? {
            let windows = try values(app, ["AXWindows"])[0] as? [AXUIElement]
            guard let windows, windows.count == 1, let window = windows.first,
                  try values(window, ["AXMinimized"])[0] as? Bool == false else { return nil }
            let root = try node(window)
            guard root.subrole == "AXStandardWindow" else { return nil }
            let sidebars = try find("AXLandmarkComplementary", in: root, depth: 16)
            guard sidebars.count == 1, let sidebar = sidebars.first else { return nil }
            let menus = try find("AXLandmarkNavigation", in: sidebar, depth: 6)
            guard menus.count == 1, let menu = menus.first else { return nil }
            let viewport = try bounds(window).intersection(bounds(menu.item))
            guard !viewport.isEmpty else { return nil }
            var result: [Row] = []
            for list in try find("AXContentList", in: menu, depth: 5) where list.role == "AXList" {
                let clip = try viewport.intersection(bounds(list.item))
                if clip.isEmpty { continue }
                for item in list.children {
                    let entry = try node(item)
                    guard entry.role == "AXGroup", entry.children.count == 1,
                          var button = try entry.children.first.map(node) else { continue }
                    // Grouped and ungrouped threads differ by one wrapper.
                    if button.subrole == "AXApplicationGroup", button.children.count == 1 {
                        button = try node(button.children[0])
                    }
                    guard button.role == "AXButton" else { continue }
                    // WebKit reports a one-point strip at the scroll boundary
                    // for rows that have been scrolled completely out of sight.
                    let visible = try clip.intersection(bounds(button.item))
                    guard visible.height >= 12, visible.width >= 12 else { continue }
                    if let row = try readRow(button, visible: visible) { result.append(row) }
                }
            }
            return result.isEmpty ? nil : result
        }

        /// Stop at other landmarks, in particular the main chat. Do not collect
        /// labels, messages or text values while finding the navigation list.
        private func find(_ subrole: String, in root: Node, depth: Int) throws -> [Node] {
            guard depth > 0 else { return [] }
            var matches: [Node] = []
            for item in root.children {
                let child = try node(item)
                if child.subrole == subrole {
                    matches.append(child)
                } else if ["AXGroup", "AXScrollArea", "AXWebArea"].contains(child.role), child.subrole == nil {
                    matches += try find(subrole, in: child, depth: depth - 1)
                }
            }
            return matches
        }

        /// The title and badge are siblings. Never search the title for
        /// status words or take the pre-title Unread marker for a badge.
        private func readRow(_ button: Node, visible: CGRect) throws -> Row? {
            let parts = try button.children.map(node)
            let titles = parts.indices.filter { parts[$0].subrole == "AXApplicationGroup" }
            guard let index = titles.first else { return nil }
            let label = parts[index]
            guard titles.count == 1, label.role == "AXGroup", label.children.count == 1,
                  let text = try label.children.first.map(node), text.role == "AXStaticText",
                  let title = try values(text.item, ["AXValue"])[0] as? String, !title.isEmpty,
                  try values(button.item, ["AXTitle"])[0] as? String == title else { throw Failure.unavailable }
            var status = ""
            for part in parts.dropFirst(index + 1) {
                let attribute: String
                if part.role == "AXStaticText" { attribute = "AXValue" }
                else if part.role == "AXGroup", part.subrole == "AXApplicationStatus" { attribute = "AXTitle" }
                else { continue }
                let badge = try visible.intersection(bounds(part.item))
                guard status.isEmpty, badge.height >= 8, badge.width >= 8,
                      let value = try values(part.item, [attribute])[0] as? String,
                      !value.isEmpty else { return Row(title: title, status: nil) }
                status = value
            }
            return Row(title: title, status: status)
        }
    }
}
