import AgentHooks
import Foundation

/// Local, opt-in bridge from a dedicated sidebar status to an existing
/// Desktop turn. Never consult the chat, commands or permission hook payload.
final class CodexApprovalReader: @unchecked Sendable {
    private let index: URL
    private let installed: @Sendable () -> Bool
    private let queue = DispatchQueue(label: "boop.desktop.approvals", qos: .utility)
    var pending = false  // runtime queue only

    init(root: URL, installed: @escaping @Sendable () -> Bool) {
        index = root.appendingPathComponent("session_index.jsonl")
        self.installed = installed
    }

    private struct Name: Decodable {
        let id: UUID
        let thread_name: String
    }

    /// Check uniqueness against the complete title index, including offscreen
    /// threads. A rename replaces a previous entry. No prefix/fuzzy matching.
    static func statuses(_ rows: [CodexApprovalSidebar.Row], index: URL) -> [String: Bool]? {
        let limit = 8 * 1024 * 1024
        guard (try? index.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
              let file = try? FileHandle(forReadingFrom: index) else { return nil }
        defer { try? file.close() }
        guard let data = try? file.read(upToCount: limit + 1), data.count <= limit,
              data.last == 10 else { return nil }
        var names: [UUID: String] = [:]
        let decoder = JSONDecoder()
        for line in data.split(separator: 10) {
            guard let name = try? decoder.decode(Name.self, from: line) else { return nil }
            names[name.id] = name.thread_name
        }
        let visible = Dictionary(grouping: rows, by: \.title)
        let ids = Dictionary(grouping: names, by: \.value)
        var result: [String: Bool] = [:]
        for row in rows where row.status != nil && !row.title.isEmpty && visible[row.title]?.count == 1 {
            guard let matches = ids[row.title], matches.count == 1, let id = matches.first?.key else { continue }
            result[id.uuidString.lowercased()] = row.asksApproval
        }
        return result
    }

    func poll(tracking: Bool, _ deliver: @escaping @Sendable ([String: Bool]?) -> Void) {
        queue.async { [self] in
            guard CodexApprovalSidebar.trusted, installed() else { return deliver(nil) }
            guard let rows = CodexApprovalSidebar.read() else { return deliver(nil) }
            guard tracking || rows.contains(where: \.asksApproval) else { return deliver([:]) }
            deliver(Self.statuses(rows, index: index))
        }
    }
}

extension Runtime {
    /// Whether macOS lets Boop read the sidebar (Accessibility). Never asks.
    public static var canReadCodexApprovals: Bool { CodexApprovalSidebar.trusted }

    /// Reads the sidebar while you allow it and Codex's hooks are in.
    /// Never reads a different CODEX_HOME. On `home`.
    func updateCodexApprovals() {
        let configured = URL(fileURLWithPath: ThreadName.codexHome).standardizedFileURL.path
        if settings.codexApprovalAlerts, let hooks = desktopHooks,
           case let root = hooks.home.appendingPathComponent(".codex"), root.standardizedFileURL.path == configured {
            guard approvalReader == nil else { return }
            approvalReader = CodexApprovalReader(root: root) {
                HookInstaller.boop(home: hooks.home, hookPath: hooks.hookPath).health(.codex) == .installed
            }
        } else if approvalReader != nil {
            approvalReader = nil
            let now = options.clock()
            core.desktopApprovals.removeAll()
            run(core.stateChanged(at: now))
        }
    }

    func pollCodexApprovals(at now: Int64) {
        guard let reader = approvalReader, !reader.pending else { return }
        let targets = core.approvalTargets(at: now)
        guard !targets.isEmpty else { return }
        reader.pending = true
        reader.poll(tracking: !core.desktopApprovals.isEmpty) { [weak self, weak reader] statuses in
            self?.home.async { [weak self, weak reader] in
                guard let self, let reader, reader === approvalReader else { return }
                reader.pending = false
                let current = options.clock()
                guard timer != nil, current - now < 2500, let statuses, !statuses.isEmpty else { return }
                core.displayApprovals(targets, visible: statuses, at: current)
                run(core.stateChanged(at: current))
            }
        }
    }
}
