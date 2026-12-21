import AppKit
import BoopKit

/// The reader of the app in front (`FrontAppSource`): which app is in
/// front, as macOS says it changes, read on the main thread, where macOS
/// keeps it, from the switch's notification or `frontmostApplication`.
/// It asks for no permission. The runtime's tick hands its look at you
/// (`MacNow`) here, and the watch decides with the category in front.
/// The bundle id and declared category go into `FrontAppSource.category`
/// and no further: nothing keeps, logs or reports an app's name, a
/// window's title or a URL.
final class FrontAppReader: ReadingSource, @unchecked Sendable {
    let source: any SignalSource.Type = FrontAppSource.self
    /// The category in front, set on the main thread and read on `home`.
    private let lock = NSLock()
    private var category: String?
    /// The watch, on `home`; each app's category by its pid, read once
    /// (pids are reused rarely, and an app is the same while it runs), and
    /// the observer, on the main thread.
    private var watch = FrontAppSource.Watch()
    private var known: [pid_t: String] = [:]
    private var token: NSObjectProtocol?
    private let reads = ReadingFlag()

    func start(report: @escaping @Sendable (Signal.Report) -> Void) {
        DispatchQueue.main.async { [self] in
            front(NSWorkspace.shared.frontmostApplication)
            token = token ?? NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                self?.front(note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
            }
        }
        reads.set(true)
    }

    func stop() {
        // The observer is the main thread's, as it was added there.
        DispatchQueue.main.async { [self] in
            if let token { NSWorkspace.shared.notificationCenter.removeObserver(token) }
            token = nil
        }
        reads.set(false)
    }

    var reading: Bool { reads.on }

    func look(_ mac: MacNow) -> [Signal.Report] {
        guard let category = lock.withLock({ category }) else { return [] }
        return watch.reports(category, mac)
    }

    /// On the main thread: `app` is in front now.
    private func front(_ app: NSRunningApplication?) {
        let pid = app?.processIdentifier ?? 0
        let category: String
        if let was = known[pid] {
            category = was
        } else {
            let declared = app?.bundleURL.flatMap { Bundle(url: $0)?.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String }
            category = FrontAppSource.category(bundle: app?.bundleIdentifier, declared: declared)
            // A small map: a quit app's pid is dropped once there are many.
            if known.count >= 64 { known.removeAll() }
            known[pid] = category
        }
        lock.withLock { self.category = category }
    }
}
