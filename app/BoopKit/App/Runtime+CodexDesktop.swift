import AgentHooks
import Foundation

extension Runtime {
    /// Only the regular menu-bar app calls this, after a separate opt-in.
    /// Check the same home as HookInstaller. Never read a different CODEX_HOME.
    public func recoverCodexDesktop(_ enabled: Bool, home folder: URL, hookPath: String) {
        home.async { [weak self] in
            guard let self else { return }
            let root = folder.appendingPathComponent(".codex")
            let configured = URL(fileURLWithPath: ThreadName.codexHome)
            if enabled && root.standardizedFileURL.path == configured.standardizedFileURL.path {
                guard desktopReader == nil else { return }
                desktopReader = CodexDesktopActivity(root: root) {
                    HookInstaller.boop(home: folder, hookPath: hookPath).health(.codex) == .installed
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
