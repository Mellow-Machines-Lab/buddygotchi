import AgentHooks
import Foundation

extension Runtime {
    /// Where Codex's hooks are in, or nil while they aren't: only the
    /// regular menu-bar app says, from its HookInstaller's home.
    public func codexHooks(_ hooks: (home: URL, hookPath: String)?) {
        home.async { [weak self] in
            self?.desktopHooks = hooks
            self?.updateDesktopRecovery()
            self?.updateCodexApprovals()
        }
    }

    /// Reads Codex Desktop while its hooks are in, for the turns they missed. Never reads a different CODEX_HOME. On `home`.
    func updateDesktopRecovery() {
        let configured = URL(fileURLWithPath: ThreadName.codexHome).standardizedFileURL.path
        if let hooks = desktopHooks,
           case let root = hooks.home.appendingPathComponent(".codex"), root.standardizedFileURL.path == configured {
            guard desktopReader == nil else { return }
            desktopReader = CodexDesktopActivity(root: root) {
                HookInstaller.boop(home: hooks.home, hookPath: hooks.hookPath).health(.codex) == .installed
            }
        } else {
            guard desktopReader != nil else { return }
            desktopReader = nil
            desktopPollPending = false
            desktopLastRead = nil
            let now = options.clock()
            core.displayCodex([], at: now)
            run(core.stateChanged(at: now))
        }
    }

    /// Read off the runtime queue. Only the currently enabled reader can publish.
    func pollCodexDesktop(at now: Int64, wall: Int64) {
        guard let reader = desktopReader else { return }
        if let last = desktopLastRead, now - last > 5_000 { core.displayCodex([], at: now) }
        guard !desktopPollPending else { return }
        desktopPollPending = true
        let partial = core.sessions.values.filter(core.partialDesktop).map(\.id)
        reader.poll(at: wall, partial: partial) { [weak self, weak reader] sample in
            self?.home.async { [weak self, weak reader] in
                guard let self, let reader, reader === desktopReader else { return }
                desktopPollPending = false
                let current = options.clock()
                guard timer != nil, current - now < 5000 else { return }
                desktopLastRead = current
                core.displayCodex(sample.live, ended: sample.ended, at: current)
                run(core.stateChanged(at: current))
            }
        }
    }
}
