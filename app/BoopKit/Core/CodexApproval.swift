import AgentHooks
import Foundation

extension Core {
    /// A badge belongs to a particular native Desktop turn. A result still
    /// in flight when a turn closes must never alert its successor.
    struct ApprovalTarget: Equatable, Sendable {
        let thread: String
        let order: Int
        let start: Int64
    }

    struct DesktopApproval {
        let target: ApprovalTarget
        let firstSeen: Int64
        var lastSeen: Int64
        var display: Session?
        var dismissedAt: Int64?
    }

    func approvalTarget(_ key: String, at now: Int64) -> ApprovalTarget? {
        guard let session = sessions[key], session.agent == .codex,
              session.app == HostApp.codex, session.terminal == nil,
              let start = session.turn.startedAt, tracker.isWorking(session, at: now),
              session.needsSince == nil, session.pendingSince == nil,
              !desktopFinished.contains(key), desktopDisplay[key] == nil else { return nil }
        return ApprovalTarget(thread: session.id, order: session.order, start: start)
    }

    func approvalTargets(at now: Int64) -> [ApprovalTarget] {
        sessions.keys.compactMap { approvalTarget($0, at: now) }.sorted { $0.order < $1.order }
    }

    /// Only positive observations refresh a badge. Bound the lifetime even
    /// if Codex or Accessibility stops responding between two reads.
    func expireDesktopApprovals(at now: Int64) {
        guard !desktopApprovals.isEmpty else { return }
        desktopApprovals = desktopApprovals.filter { key, badge in
            // A hidden window is not evidence of an answer. Preserve a
            // dismissal until a clear badge or the end of this turn.
            (badge.dismissedAt != nil || now - badge.lastSeen < 5000)
                && approvalTarget(key, at: now) == badge.target
        }
    }

    /// A confirmed status is a display overlay only. Native input, permissions,
    /// answers, the transcript and replay remain solely the tracker's job.
    func displayApprovals(_ targets: [ApprovalTarget], visible: [String: Bool], at now: Int64) {
        expireDesktopApprovals(at: now)
        for target in targets {
            let key = SessionFold.key(.codex, target.thread)
            guard approvalTarget(key, at: now) == target, let session = sessions[key] else { continue }
            guard let waiting = visible[target.thread] else { continue }
            guard waiting else {
                desktopApprovals[key] = nil
                continue
            }
            var badge = desktopApprovals[key] ?? DesktopApproval(target: target, firstSeen: now, lastSeen: now)
            // Require two separate observations. Keep one request number for the
            // whole wait so that refreshes don't restart the knock or dismissal.
            if badge.display == nil, now > badge.firstSeen {
                badge.display = tracker.permissionDisplay(for: session, since: badge.firstSeen)
            }
            badge.lastSeen = now
            desktopApprovals[key] = badge
        }
    }
}
