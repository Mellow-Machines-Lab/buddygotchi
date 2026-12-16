import AgentHooks
import Foundation

/// The on-screen window can show several desks at once. This stays local
/// to the Mac. The ordinary board still gets the same StateSnapshot.
public struct CrewSnapshot: Equatable, Encodable, Sendable {
    public enum Status: String, Encodable, Sendable {
        case working, waiting, done, failed, stopped
    }

    public struct Row: Equatable, Encodable, Sendable {
        /// The drawer's number for this session, independent of its seat.
        public let id: Int
        public let status: Status
        public let title: String
        public let shortName: String
        public let client: String
        /// The request can change while the session keeps its desk.
        public let request: Int
        public let kind: String
    }

    public let rows: [Row]
    public let working: Int
    public let waiting: Int
    public let finished: Int
}

extension Core {
    /// The Mac editor previews the same width and character rules as the desk.
    public static func shortDeskName(_ raw: String) -> String? { CrewName.clean(raw) }

    func renameDesk(_ id: Int, to name: String?, at now: Int64) -> Bool {
        guard let key = rows.first(where: { $0.value == id })?.key,
              crew(at: now).rows.contains(where: { $0.id == id }) else { return false }
        return crewNames.rename(key, to: name)
    }

    static let crewFinishMs: Int64 = 12_000

    struct CrewFinish {
        let at: Int64
        let status: CrewSnapshot.Status
    }

    /// Only an actual end to an open turn leaves a result. A silent agent,
    /// replay, a return from a helper and a desktop poll never do.
    func noteCrew(_ event: AgentEvent, change: SessionTracker.Change) {
        guard !readingBack.on else { return }
        let key = event.key
        switch change {
        case .turnEnded(let outcome, endedTurn: true):
            guard event.subagent == nil, event.notice == nil, event.hook != Core.agentGone else { return }
            let status: CrewSnapshot.Status = switch outcome {
            case .done: .done
            case .failed: .failed
            case .stopped: .stopped
            }
            crewFinishes[key] = CrewFinish(at: event.at, status: status)
        case .turnStarted, .sessionStarted, .sessionEnded, .asked, .callStarted, .callEnded(_, late: false):
            crewFinishes[key] = nil
        default: break
        }
    }

    /// Keep the result only while this same turn is the last thing the
    /// session did. A newer recovered desktop turn also takes its place.
    func tidyCrew(at now: Int64) {
        for (key, finish) in crewFinishes where now - finish.at >= Self.crewFinishMs
            || sessions[key]?.turn.lastEndedAt != finish.at || desktopDisplay[key] != nil {
            crewFinishes[key] = nil
        }
    }

    /// One row per session. The window handles paging, so even the tenth
    /// request stays individually addressable. Never infer one from a pip.
    public func crew(at now: Int64) -> CrewSnapshot {
        let (shown, _, working, idle) = groups(at: now)
        let recent = idle.filter { s in
            guard let finish = crewFinishes[s.key] else { return false }
            return finish.at <= now && now - finish.at < Self.crewFinishMs
        }
        let activeDesks = shown + working + recent
        let labels = crewNames.labels(for: activeDesks, recovered: desktopDisplay)
        var list = [CrewSnapshot.Row]()
        func append(_ s: Session, _ status: CrewSnapshot.Status) {
            guard let id = rows[s.key], let label = labels[s.key] else { return }
            // Keep the longer name locally. Only the board has a 50-byte field.
            let title = s.name ?? (s.project.isEmpty ? s.agent.displayName : s.project)
            list.append(.init(id: id, status: status, title: String(title.prefix(200)), shortName: label,
                              client: s.agent.rawValue,
                              request: status == .waiting ? s.request : 0,
                              kind: status == .waiting ? Self.kind(of: s).rawValue : ""))
        }
        for s in shown { append(s, .waiting) }
        let waiting = list.count
        for s in working { append(s, .working) }
        let active = list.count
        for s in recent {
            if let finish = crewFinishes[s.key] { append(s, finish.status) }
        }
        return CrewSnapshot(rows: list, working: active - waiting, waiting: waiting, finished: list.count - active)
    }
}
