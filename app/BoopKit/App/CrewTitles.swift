import AgentHooks
import Foundation

/// The same title sources as a hook, checked between hooks for visible
/// Mac desks only. No transcript path, message text or synthetic activity.
struct CrewTitles {
    struct Target: Equatable, Sendable {
        let agent: Agent
        let session: String
        let host: String?
        let order: Int
        let hookTitle: String?

        init?(_ s: Core.Session) {
            switch s.agent {
            case .codex:
                guard UUID(uuidString: s.id) != nil else { return nil }
            case .claude:
                guard let host = s.appSession, HostApp.isAppSession(host) else { return nil }
            }
            agent = s.agent
            session = s.id
            host = s.appSession
            order = s.order
            hookTitle = s.name
        }
    }

    struct Match: Equatable, Sendable {
        let target: Target
        let title: String
    }

    // A poll reads Codex only when its index changes or a new desk
    // appears. A file replacement with the same size is still a change.
    private struct Index: Equatable {
        let modified: Date
        let size: UInt64
        let file: UInt64

        init?(_ path: String) {
            guard let a = try? FileManager.default.attributesOfItem(atPath: path),
                  a[.type] as? FileAttributeType == .typeRegular,
                  let modified = a[.modificationDate] as? Date,
                  let size = a[.size] as? NSNumber, let file = a[.systemFileNumber] as? NSNumber else { return nil }
            self.modified = modified
            self.size = size.uint64Value
            self.file = file.uint64Value
        }
    }

    private let codexHome: String
    private let home: String

    init(codexHome: String = ThreadName.codexHome, home: String = NSHomeDirectory()) {
        self.codexHome = codexHome
        self.home = home
    }

    private var index: Index?
    // Only active thread titles. An unrelated append to the shared index
    // cannot undo a newer title received on a hook.
    private var observed: [String: String] = [:]
    private var previous: [String: Target] = [:]
    private var names: [String: Match] = [:]

    mutating func read(_ targets: [String: Target]) -> [String: Match] {
        let file = targets.values.contains { $0.agent == .codex }
            ? Index((codexHome as NSString).appendingPathComponent("session_index.jsonl")) : nil
        names = names.filter { targets[$0.key] == $0.value.target }
        observed = observed.filter { targets[$0.key] != nil && previous[$0.key]?.order == targets[$0.key]?.order }
        for (key, target) in targets {
            if target.agent == .codex {
                // A later hook wins over an unchanged source, even when
                // it overtook the asynchronous read.
                guard let file, file != index || previous[key]?.order != target.order else { continue }
            }
            let env = target.host.map { ["CLAUDE_CODE_HOST_SESSION_ID": $0] } ?? [:]
            if let name = ThreadName.find(agent: target.agent.rawValue, json: ["session_id": target.session],
                                          session: target.session, codexHome: codexHome, env: env, home: home) {
                if target.agent == .codex {
                    guard observed[key] != name else { continue }
                    observed[key] = name
                }
                names[key] = Match(target: target, title: name)
            } else if target.agent == .claude {
                // Its host record can now belong to a different session.
                names[key] = nil
            }
        }
        index = file
        previous = targets
        return names
    }
}

extension Runtime {
    /// Called once a second on the runtime queue. At most one utility
    /// job can be reading names, including while a file is unavailable.
    func pollCrewTitles() {
        guard !crewTitlesPending else { return }
        let targets = lastCrew.map { core.titleTargets(for: $0) } ?? [:]
        guard !targets.isEmpty else {
            _ = crewTitleReader.read([:])
            core.crewNames.matches.removeAll()
            return
        }
        crewTitlesPending = true
        DispatchQueue.global(qos: .utility).async { [weak self, reader = crewTitleReader] in
            var next = reader
            let matches = next.read(targets)
            self?.home.async { [weak self, next] in
                guard let self else { return }
                crewTitlesPending = false
                guard timer != nil, let current = lastCrew, rig.link.connected,
                      rig.transport?.name == "simulator" else { return }
                crewTitleReader = next
                let live = core.titleTargets(for: current)
                let valid = matches.filter { live[$0.key] == $0.value.target }
                guard valid != core.crewNames.matches else { return }
                core.crewNames.matches = valid
                updateCrew(at: options.clock())
                changed()
            }
        }
    }
}
