import AppKit
import BoopKit

/// The reader of messages and mail (`BadgesSource`): every 30 s, the Dock
/// badge of each of the source's apps that runs, as one `lsappinfo`
/// prints them all.
/// It asks for no permission. Which app a badge is on goes into the watch
/// and no further: nothing keeps, logs or reports it. With no `lsappinfo`,
/// or one that fails, it reports nothing, and says so once in the log.
final class BadgesReader: ReadingSource, @unchecked Sendable {
    let source: any SignalSource.Type = BadgesSource.self
    /// The watch lives on the ticker's queue.
    private let ticker = Ticker("boop.badges", every: 30)
    private var watch = BadgesSource.Watch()
    private var failed = false
    private let reads = ReadingFlag()
    private let log: @Sendable (String) -> Void
    static let tool = "/usr/bin/lsappinfo"
    /// How long one `lsappinfo` may take before it's given up on.
    static let timeout: TimeInterval = 5

    init(log: @escaping @Sendable (String) -> Void) {
        self.log = log
    }

    func start(report: @escaping @Sendable (Signal.Report) -> Void) {
        ticker.start { [weak self] in self?.look(report) }
    }

    func stop() {
        ticker.stop { [reads] in reads.set(false) }
    }

    /// While its last look read the badge of at least one of the source's
    /// apps: with none running, a day with no mail isn't news.
    var reading: Bool { reads.on }

    /// One look, on the ticker's queue: the badges of the source's apps that run.
    private func look(_ report: @Sendable (Signal.Report) -> Void) {
        let apps = Set(BadgesSource.apps)
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)).intersection(apps).sorted()
        var badges: [String: Int] = [:]
        if !running.isEmpty {
            guard let info = Self.info(running) else {
                if !failed { log("badges: \(Self.tool) didn't answer, so no mail is noticed") }
                failed = true
                reads.set(false)
                return
            }
            badges = BadgesSource.badges(info, of: running)
        }
        failed = false
        reads.set(!badges.isEmpty)
        for r in watch.reports(badges) { report(r) }
    }

    /// What `lsappinfo info -long -app <bundle id> -app …` prints for
    /// `bundles`; nil if it can't run, fails or takes longer than
    /// `timeout`, when it's ended.
    static func info(_ bundles: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = ["info", "-long"] + bundles.flatMap { ["-app", $0] }
        let out = Pipe()
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        // Read to its end here: one that hangs is ended, which ends the read.
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout) {
            if process.isRunning { process.terminate() }
        }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationReason == .exit, process.terminationStatus == 0 else { return nil }
        return String(decoding: data, as: UTF8.self)
    }
}
