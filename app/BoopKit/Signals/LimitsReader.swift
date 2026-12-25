import AgentHooks
import Foundation

/// The reader of your plans' limits (`LimitsSource`). Codex writes its
/// count in its own local logs at every answer, so its newest one is read
/// there. Claude Code is asked: Boop runs your own copy, unchanged, which
/// answers with its count and no turn is spent. Boop never sees either's
/// sign-in. It looks when it starts, then only while that agent works and
/// just after, and once more as a limit that was all used up starts over.
/// The runtime says who works (`tell`), and hears how each stands.
public final class LimitsReader: ReadingSource, @unchecked Sendable {
    public let source: any SignalSource.Type = LimitsSource.self
    /// Hands back an agent's count, or nil for none.
    public typealias Ask = @Sendable (@escaping @Sendable (LimitsSource.Reading?) -> Void) -> Void

    /// What the runtime knows that it goes by.
    public struct Told: Equatable, Sendable {
        /// The agents whose limits are read (`AppSettings.readsLimits`), and those at work.
        public var on: Set<Agent> = []
        public var working: Set<Agent> = []
        public var marks = LimitsSource.Marks()

        public init(on: Set<Agent> = [], working: Set<Agent> = [], marks: LimitsSource.Marks = .init()) {
            self.on = on
            self.working = working
            self.marks = marks
        }
    }

    /// Everything else lives on the ticker's queue.
    private let ticker = Ticker("boop.limits", every: 60)
    private var watch = LimitsSource.Watch()
    private var report: (@Sendable (Signal.Report) -> Void)?
    private var stands: (@Sendable ([LimitsSource.Standing]) -> Void)?
    private var told = Told()
    private struct Kept {
        var reading: LimitsSource.Reading?
        var askedAt: Int64?
        var waiting = false
        /// It worked since the last count, or its turn hit a limit.
        var owed = true, hurried = false
        /// The limit had run out at the last look.
        var out = false
    }
    private var kept: [Agent: Kept] = [:]
    private var last: [LimitsSource.Standing] = []
    private let asks: [Agent: Ask]
    private let reads = ReadingFlag()
    private let time: LocalTime
    private let wall: @Sendable () -> Int64
    private let log: @Sendable (String) -> Void

    /// How often each may be asked: a file is cheap, a program isn't. One
    /// whose turn just hit a limit is asked sooner.
    static let every: [Agent: Int64] = [.codex: 60_000, .claude: 10 * 60_000]
    static let hurriedMs: Int64 = 20_000
    /// How long Claude Code may take to answer.
    static let timeout: TimeInterval = 20

    public init(asks: [Agent: Ask], log: @escaping @Sendable (String) -> Void, time: LocalTime = LocalTime(),
                wall: @escaping @Sendable () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) }) {
        self.asks = asks
        self.log = log
        self.time = time
        self.wall = wall
    }

    public func start(report: @escaping @Sendable (Signal.Report) -> Void) {
        ticker.queue.async { [self] in self.report = report }
        ticker.start { [weak self] in self?.look() }
    }

    public func stop() {
        ticker.stop { [reads] in reads.set(false) }
    }

    public var reading: Bool { reads.on }

    /// Who's at work and whose limits are read, and who hears how each
    /// stands. A change is a look at once.
    public func tell(_ told: Told, stands: @escaping @Sendable ([LimitsSource.Standing]) -> Void) {
        ticker.queue.async { [self] in
            self.stands = stands
            guard told != self.told else { return }
            for agent in told.working { kept[agent, default: Kept()].owed = true }
            self.told = told
            look()
        }
    }

    /// `agent`'s turn just stopped at a limit: it's asked now.
    public func hurry(_ agent: Agent) {
        ticker.queue.async { [self] in
            kept[agent, default: Kept()].hurried = true
            look()
        }
    }

    /// A look now, as the timer's: for tests.
    func lookNow() { ticker.queue.sync { look() } }

    /// One look, on the ticker's queue: each agent that's due is asked,
    /// then what's known is told.
    private func look() {
        guard !ticker.stopped, report != nil else { return }
        let now = wall()
        for agent in Agent.allCases {
            guard told.on.contains(agent), let ask = asks[agent] else {
                if kept.removeValue(forKey: agent) != nil { watch.stop(agent).forEach { report?($0) } }
                continue
            }
            var k = kept[agent] ?? Kept()
            defer { kept[agent] = k }
            if told.working.contains(agent) { k.owed = true }
            // All used up, and it has started over since: asked once, so
            // Boop doesn't say it's back when it isn't.
            let over = k.out && k.reading.map { r in !r.windows.contains { $0.used >= 100 && $0.resetsAt > now } } == true
            let every = k.hurried || (over && (k.askedAt ?? 0) < (k.reading?.windows.filter { $0.used >= 100 }.map(\.resetsAt).max() ?? 0))
                ? Self.hurriedMs : Self.every[agent] ?? 600_000
            guard !k.waiting, k.owed || k.hurried || over, k.askedAt.map({ now - $0 >= every || now < $0 }) ?? true else { continue }
            k.askedAt = now
            k.waiting = true
            k.owed = false
            k.hurried = false
            ask { [weak self] reading in
                self?.ticker.queue.async { [weak self] in self?.heard(reading, of: agent) }
            }
        }
        tell(at: now)
    }

    private func heard(_ reading: LimitsSource.Reading?, of agent: Agent) {
        // Turned off while it was asked.
        guard !ticker.stopped, kept[agent] != nil, told.on.contains(agent) else { return }
        kept[agent]?.waiting = false
        if let reading { kept[agent]?.reading = reading } else { log("limits: no count from \(agent.shortName)") }
        tell(at: wall())
    }

    private func tell(at now: Int64) {
        var standing: [LimitsSource.Standing] = []
        for agent in Agent.allCases {
            // Its next answer says how it is.
            guard let k = kept[agent], !k.waiting, let reading = k.reading else {
                standing += last.filter { $0.agent == agent && kept[agent] != nil }
                continue
            }
            let s = LimitsSource.standing(agent, reading, marks: told.marks, at: now, time: time)
            kept[agent]?.out = s?.stage == .out
            watch.reports(agent, s).forEach { report?($0) }
            if let s { standing.append(s) }
        }
        reads.set(!standing.isEmpty)
        guard standing != last else { return }
        last = standing
        stands?(standing)
    }
}

// MARK: - Codex

/// Codex's count, from its newest logs.
public enum CodexLimits {
    /// How many logs are looked in, the newest first, how much of each
    /// one's end, and how many days' folders.
    static let files = 4, tail = 512 * 1024, days = 14

    public static func ask(home: URL) -> LimitsReader.Ask {
        { done in done(newest(in: home.appendingPathComponent("sessions"))) }
    }

    /// The newest count in the logs under `sessions/<year>/<month>/<day>`.
    static func newest(in sessions: URL) -> LimitsSource.Reading? {
        let files = FileManager.default
        func under(_ url: URL) -> [URL] {
            ((try? files.contentsOfDirectory(at: url, includingPropertiesForKeys: [.contentModificationDateKey], options: .skipsHiddenFiles)) ?? [])
                .sorted { $0.lastPathComponent > $1.lastPathComponent }
        }
        let folders = under(sessions).lazy.flatMap(under).flatMap(under).prefix(days)
        let logs = folders.flatMap(under).filter { $0.pathExtension == "jsonl" }.map { url in
            (url, (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast)
        }
        return logs.sorted { $0.1 > $1.1 }.prefix(Self.files).compactMap { last(in: $0.0) }.max { $0.at < $1.at }
    }

    /// The last count in one log. Only its count lines are decoded, which
    /// hold numbers and nothing of the chat.
    static func last(in file: URL) -> LimitsSource.Reading? {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd() else { return nil }
        try? handle.seek(toOffset: size > UInt64(tail) ? size - UInt64(tail) : 0)
        guard let data = try? handle.readToEnd() else { return nil }
        let mark = Data(#""type":"event_msg","payload":{"type":"token_count""#.utf8)
        for line in data.split(separator: 0x0A).reversed() {
            guard line.prefix(200).range(of: mark) != nil, let reading = reading(Data(line)) else { continue }
            return reading
        }
        return nil
    }

    static func reading(_ line: Data) -> LimitsSource.Reading? {
        guard let o = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any], let at = LimitsReader.ms(o["timestamp"]),
              let limits = (o["payload"] as? [String: Any])?["rate_limits"] as? [String: Any],
              // One model's own limit isn't the plan's.
              (limits["limit_id"] as? String ?? "codex") == "codex" else { return nil }
        let windows = ["primary", "secondary"].compactMap { limits[$0] as? [String: Any] }.compactMap { w -> LimitsSource.Window? in
            guard let used = (w["used_percent"] as? NSNumber)?.doubleValue, let minutes = (w["window_minutes"] as? NSNumber)?.int64Value,
                  let resets = LimitsReader.ms(w["resets_at"]) else { return nil }
            return LimitsSource.Window(used: used, resetsAt: resets, lengthMs: minutes * 60_000)
        }
        guard !windows.isEmpty else { return nil }
        let credits = limits["credits"] as? [String: Any]
        return LimitsSource.Reading(at: at, windows: windows, carriesOn: ["has_credits", "unlimited"].contains { credits?[$0] as? Bool == true })
    }
}

// MARK: - Claude

/// Claude's count, as Claude Code itself gives it.
public enum ClaudeLimits {
    /// The writer's own way of running it (`ClaudeWriter`), with no words sent.
    static let arguments = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--tools", "",
                            "--strict-mcp-config", "--setting-sources", "", "--settings", #"{"disableAllHooks":true}"#, "--no-session-persistence"]
    static let lengths: [String: Int64] = ["five_hour": 5 * Signal.hourMs, "seven_day": 7 * 24 * Signal.hourMs]

    /// Asks the copy of Claude Code on this Mac, run in `folder`.
    public static func ask(folder: URL, executable: @escaping @Sendable () -> String? = { WriterTool.claude.executables().first }) -> LimitsReader.Ask {
        { done in
            let once = Once(done)
            guard let executable = executable(), let process = LineProcess(
                executable: executable, arguments: arguments, folder: folder,
                onLine: { line in if let answer = answer(line) { once.done(answer.reading) } }, onExit: { once.done(nil) }) else { return done(nil) }
            once.hold(process)
            process.send(["type": "control_request", "request_id": "start", "request": ["subtype": "initialize"]])
            process.send(["type": "control_request", "request_id": request, "request": ["subtype": "get_usage", "skip_behaviors": true]])
            DispatchQueue.global().asyncAfter(deadline: .now() + LimitsReader.timeout) { once.done(nil) }
        }
    }

    static let request = "limits"

    /// The answer in a line, if it's the one: with no count when it has none.
    static func answer(_ line: String) -> (reading: LimitsSource.Reading?, Void)? {
        guard let o = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
              let reply = o["response"] as? [String: Any], reply["request_id"] as? String == request else { return nil }
        guard let limits = (reply["response"] as? [String: Any])?["rate_limits"] as? [String: Any] else { return (nil, ()) }
        let windows = lengths.sorted { $0.value < $1.value }.compactMap { name, length -> LimitsSource.Window? in
            guard let w = limits[name] as? [String: Any], let used = (w["utilization"] as? NSNumber)?.doubleValue,
                  let resets = LimitsReader.ms(w["resets_at"]) else { return nil }
            return LimitsSource.Window(used: used, resetsAt: resets, lengthMs: length)
        }
        guard !windows.isEmpty else { return (nil, ()) }
        let more = (limits["extra_usage"] as? [String: Any])?["is_enabled"] as? Bool == true
        return (LimitsSource.Reading(at: Int64(Date().timeIntervalSince1970 * 1000), windows: windows, carriesOn: more), ())
    }

    /// The first answer, the exit or the time running out, whichever comes
    /// first; then the program goes.
    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var tell: (@Sendable (LimitsSource.Reading?) -> Void)?
        private var process: LineProcess?
        private var over = false

        init(_ tell: @escaping @Sendable (LimitsSource.Reading?) -> Void) { self.tell = tell }

        func hold(_ p: LineProcess) {
            let late = lock.withLock { () -> Bool in
                if !over { process = p }
                return over
            }
            if late { p.stop() }
        }

        func done(_ reading: LimitsSource.Reading?) {
            let (tell, process) = lock.withLock { () -> ((@Sendable (LimitsSource.Reading?) -> Void)?, LineProcess?) in
                defer { (self.tell, self.process, over) = (nil, nil, true) }
                return (self.tell, self.process)
            }
            process?.stop()
            tell?(reading)
        }
    }
}

extension LimitsReader {
    /// A time as either tool writes it: seconds since 1970, or an ISO date.
    static func ms(_ value: Any?) -> Int64? {
        if let n = value as? NSNumber { return n.int64Value * 1000 }
        guard let s = value as? String else { return nil }
        let iso = ISO8601DateFormatter()
        if let d = iso.date(from: s) { return Int64(d.timeIntervalSince1970 * 1000) }
        iso.formatOptions.insert(.withFractionalSeconds)
        return iso.date(from: s).map { Int64($0.timeIntervalSince1970 * 1000) }
    }
}
