import Foundation
import MellowHarness

extension Runtime {
    /// Where `saveReport` puts its folders, in the state directory.
    public static let reportsDir = "bug-reports"
    /// The newest reports kept: saving one deletes those past it, oldest
    /// first, as the logs are capped.
    public static let reportsKept = 20
    /// How much of the end of `boop.log` a report copies.
    static let reportLogBytes = 1 << 20
    /// The newest of macOS's crash reports for Boop a report copies, from
    /// this many days.
    static let reportCrashes = 3, reportCrashDays = 7
    /// The newest days of the transcript a report copies, and how much of
    /// each one's end.
    static let reportTranscriptDays = 3, reportTranscriptBytes = 2 << 20
    /// What Boop remembers, copied whole: its notes on you, the days'
    /// counts and the dated history.
    static let reportMemory = [WrittenMemory.fileName, MemoryStore.longTermFile, MemoryStore.moodFile, "diary.md", MemoryStore.daysFile, MemoryStore.countsFile]
    /// The settings a report leaves out: where you are (your city, and
    /// where it was found).
    static let reportSettingsLeftOut: [AppSettings.CodingKeys] = [.weatherCity, .weatherPlace, .weatherNotFound]
    /// What the person wrote, in the report's folder.
    public static let reportNoteFile = "note.txt"

    /// A bug report: everything needed to work out
    /// afterwards what Boop saw and did, in a new folder under
    /// `bug-reports/`. `debug.jsonl` is this launch's debug lines, debug
    /// mode or not (`recent`, or in debug mode the file's end, up to
    /// `DebugLog.Recent.maxBytes`); `boop.log`
    /// is the log's end; `settings.json` is copied;
    /// `about.json` is the versions and the status now, with what the
    /// person wrote (`note`, also `note.txt`) and how to reach them
    /// (`contact`). And what Boop keeps (`copyState`): its memory, the
    /// newest days of the transcript, its kept values and a list of its
    /// folder. Calls `done` on
    /// `home` with the folder, or nil if it couldn't be made.
    public func saveReport(note: String = "", contact: String = "", _ done: @escaping @Sendable (URL?) -> Void) {
        home.async { [self] in
            do {
                let dir = try Self.newReportFolder(in: options.stateDir, wallMs: options.wallClock())
                let lines = dir.appendingPathComponent(DebugLog.fileName)
                if options.debug {
                    try Self.write(Self.debugLines(debugLogURL), to: lines)
                } else {
                    try Self.write(recent.pieces, to: lines)
                }
                let crashes = Self.copyState(from: options.stateDir, crashReports: options.crashReports, to: dir)
                let now = options.clock()
                let hello = link.hello
                var about = Self.aboutThisBoop(note: note, contact: contact, crashes: crashes, wallMs: options.wallClock())
                let details: [String: Any] = [
                    "unclean_exit": uncleanExit,
                    "firmware": hello?.fw ?? NSNull(), "device": hello?.id ?? NSNull(),
                    "board": hello.flatMap { DeviceInfo($0).board } ?? NSNull(),
                    "device_voice": hello.flatMap { DeviceInfo($0).voice } ?? NSNull(),
                    "device_pack": hello.flatMap { DeviceInfo($0).pack } ?? NSNull(),
                    "device_reset": link.hello.flatMap { DeviceInfo($0).reset } ?? NSNull(),
                    // Why the device connected gets no `do`: its firmware
                    // doesn't fit, and boop.log says whose it is.
                    "device_trouble": link.trouble?.description ?? NSNull(),
                    "link": options.link?.name ?? "none", "connected": link.connected, "debug": options.debug,
                    "talk": talk.rawValue, "mood": moodNow, "brain": harness.brain?.id ?? "none",
                    "taken_at_ms": now,
                    "sessions": core.sessionList(at: now).map { ["agent": $0.agent, "project": $0.project, "status": $0.status.rawValue] },
                ]
                about.merge(details) { _, new in new }
                try Self.finishReport(dir, about: about, note: note, contact: contact, stateDir: options.stateDir)
                options.log("report: saved \(dir.path)")
                done(dir)
            } catch {
                options.log("report: can't save: \(error)")
                done(nil)
            }
        }
    }

    /// Saves a report and zips it for mailing (`BugReportZip`), as the
    /// window's button does, and logs where the zip is: the headless
    /// `{"dev":"report","zip":true}`. `done` is called on a background
    /// queue with the zip, or nil.
    public func zipReport(note: String = "", _ done: @escaping @Sendable (URL?) -> Void = { _ in }) {
        let log = options.log
        saveReport(note: note) { dir in
            guard let dir else { return done(nil) }
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let package = try BugReportZip.pack(dir)
                    log("report: zipped \(package.zip.path)" + (package.leftOut.isEmpty ? "" : ", without \(package.leftOut.joined(separator: ", "))"))
                    done(package.zip)
                } catch {
                    log("report: can't zip: \(error)")
                    done(nil)
                }
            }
        }
    }

    /// A bug report from a Boop that isn't running, when it couldn't start:
    /// what its folder holds, with why it didn't start. The same files as
    /// `saveReport`'s, but for this launch's debug lines, which only a
    /// running Boop has (debug mode's file is copied when it's there).
    /// Returns the folder, or nil if it couldn't be made.
    public static func saveReport(stateDir: URL, startError: String?, note: String = "", contact: String = "",
                                  crashReports: URL = Options.defaultCrashReports,
                                  wallMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) -> URL? {
        do {
            let dir = try newReportFolder(in: stateDir, wallMs: wallMs)
            let debug = stateDir.appendingPathComponent(DebugLog.fileName)
            if FileManager.default.fileExists(atPath: debug.path) {
                try? write(debugLines(debug), to: dir.appendingPathComponent(DebugLog.fileName))
            }
            let crashes = copyState(from: stateDir, crashReports: crashReports, to: dir)
            var about = aboutThisBoop(note: note, contact: contact, crashes: crashes, wallMs: wallMs)
            about["running"] = false
            about["start_error"] = startError ?? NSNull()
            about["unclean_exit"] = FileManager.default.fileExists(atPath: stateDir.appendingPathComponent(runningFile).path)
            try finishReport(dir, about: about, note: note, contact: contact, stateDir: stateDir)
            return dir
        } catch {
            return nil
        }
    }

    /// A new folder for a report taken at `wallMs`, under `bug-reports/`,
    /// named by the time.
    static func newReportFolder(in stateDir: URL, wallMs: Int64) throws -> URL {
        let format = DateFormatter()
        format.dateFormat = "yyyy-MM-dd-HHmmss"
        let base = stateDir.appendingPathComponent(reportsDir)
            .appendingPathComponent(format.string(from: Date(timeIntervalSince1970: Double(wallMs) / 1000)))
        let fm = FileManager.default
        // Repeated clicks in one second (or a clock set back) must
        // never overwrite an earlier report with a mixture of files.
        var dir = base, suffix = 2
        while fm.fileExists(atPath: dir.path) {
            dir = base.appendingPathExtension(String(suffix))
            suffix += 1
        }
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// What a report says of the app and the Mac, whether Boop runs or not.
    static func aboutThisBoop(note: String, contact: String, crashes: Int, wallMs: Int64) -> [String: Any] {
        [
            "report": 2, "note": note, "contact": contact, "running": true,
            "app": BoopVersion.current, "build": AboutThisMac.build, "macos": AboutThisMac.macOS,
            "mac": AboutThisMac.model, "arch": AboutThisMac.arch, "crashes": crashes,
            "utc_offset": TimeZone.current.secondsFromGMT() / 60, "locale": Locale.current.identifier,
            "taken_at_wall_ms": wallMs,
        ]
    }

    /// Copies what Boop keeps in `stateDir` into the report at `dir`: the
    /// log's end (and the log before it, when this one is young),
    /// `settings.json` without where you are, its memory (`reportMemory`, and `history/`), the
    /// newest days of the transcript, its kept values as `values.json`,
    /// macOS's crash reports, and `files.txt`, every file in the folder
    /// with its size and date. Each is left out when it isn't there.
    /// Returns how many crash reports it copied.
    @discardableResult
    static func copyState(from stateDir: URL, crashReports: URL, to dir: URL) -> Int {
        let fm = FileManager.default
        func copy(_ name: String) { try? fm.copyItem(at: stateDir.appendingPathComponent(name), to: dir.appendingPathComponent(name)) }
        let log = stateDir.appendingPathComponent("boop.log")
        try? end(of: log, bytes: reportLogBytes)?.write(to: dir.appendingPathComponent("boop.log"))
        // A log just rotated says little of the hours before.
        if ((try? fm.attributesOfItem(atPath: log.path))?[.size] as? Int ?? 0) < reportLogBytes {
            try? end(of: stateDir.appendingPathComponent("boop.1.log"), bytes: reportLogBytes)?.write(to: dir.appendingPathComponent("boop.1.log"))
        }
        // The settings, without where you are. One that can't be read
        // isn't sent.
        if let data = try? Data(contentsOf: stateDir.appendingPathComponent(AppSettings.file)),
           var settings = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            for key in reportSettingsLeftOut { settings[key.stringValue] = nil }
            try? JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys])
                .write(to: dir.appendingPathComponent(AppSettings.file))
        }
        for name in reportMemory { copy(name) }
        copy(MemoryStore.historyDir)
        let days = ((try? fm.contentsOfDirectory(atPath: stateDir.appendingPathComponent(Transcript.folderName).path)) ?? [])
            .filter { $0.hasSuffix(".jsonl") }.sorted().suffix(reportTranscriptDays)
        if !days.isEmpty {
            let folder = dir.appendingPathComponent(Transcript.folderName)
            try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
            for day in days {
                try? end(of: stateDir.appendingPathComponent(Transcript.folderName).appendingPathComponent(day), bytes: reportTranscriptBytes)?
                    .write(to: folder.appendingPathComponent(day))
            }
        }
        // The kept values (XP, closeness, the days), read through a
        // connection of its own: text, where the file itself is SQLite's.
        if fm.fileExists(atPath: stateDir.appendingPathComponent(KeyValueStore.fileName).path),
           let values = try? KeyValueStore(directory: stateDir) {
            try? Data(Event.json(values.prefixed("")).utf8).write(to: dir.appendingPathComponent("values.json"))
        }
        let crashes = Self.crashReports(in: crashReports, since: Date().addingTimeInterval(-Double(reportCrashDays) * 86_400))
        if !crashes.isEmpty {
            let folder = dir.appendingPathComponent("crashes")
            try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
            for crash in crashes { try? fm.copyItem(at: crash, to: folder.appendingPathComponent(crash.lastPathComponent)) }
        }
        try? Data(listing(of: stateDir).utf8).write(to: dir.appendingPathComponent("files.txt"))
        return crashes.count
    }

    /// Every file under `folder` but the reports themselves, a line each:
    /// its size in bytes, when it changed, its path.
    static func listing(of folder: URL) -> String {
        let fm = FileManager.default
        let stamp = ISO8601DateFormatter()
        var lines: [String] = []
        for case let path as String in fm.enumerator(atPath: folder.path) ?? FileManager.DirectoryEnumerator() {
            if path == reportsDir || path.hasPrefix(reportsDir + "/") { continue }
            guard let attributes = try? fm.attributesOfItem(atPath: folder.appendingPathComponent(path).path),
                  attributes[.type] as? FileAttributeType != .typeDirectory else { continue }
            let changed = (attributes[.modificationDate] as? Date).map(stamp.string(from:)) ?? "-"
            lines.append("\(attributes[.size] as? Int ?? 0)\t\(changed)\t\(path)")
        }
        return lines.sorted { $0.split(separator: "\t").last! < $1.split(separator: "\t").last! }.joined(separator: "\n") + "\n"
    }

    /// A report's last files: `about.json`, and the person's words where a
    /// reader looks first. Then the oldest reports go.
    static func finishReport(_ dir: URL, about: [String: Any], note: String, contact: String, stateDir: URL) throws {
        try Data(Event.json(about).utf8).write(to: dir.appendingPathComponent("about.json"))
        if !note.isEmpty || !contact.isEmpty {
            try? Data("\(note)\n\n\(contact)\n".utf8).write(to: dir.appendingPathComponent(reportNoteFile))
        }
        pruneReports(in: stateDir.appendingPathComponent(reportsDir))
    }

    /// Deletes all but the newest `reportsKept` reports in `folder`, each
    /// with its zip if it was zipped. Their
    /// names are when they were taken, so the oldest sort first, a second
    /// one in the same second (`.2`) after its first.
    static func pruneReports(in folder: URL) {
        let fm = FileManager.default
        let names = ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).filter { !$0.hasPrefix(".") && !$0.hasSuffix(".zip") }
            .sorted { a, b in
                let (x, y) = (a.split(separator: ".", maxSplits: 1), b.split(separator: ".", maxSplits: 1))
                return x[0] != y[0] ? x[0] < y[0] : (Int(x.dropFirst().first ?? "1") ?? 1) < (Int(y.dropFirst().first ?? "1") ?? 1)
            }
        for name in names.dropLast(reportsKept) {
            try? fm.removeItem(at: folder.appendingPathComponent(name))
            try? fm.removeItem(at: folder.appendingPathComponent(BugReportZip.name(for: name)))
        }
    }

    /// macOS's crash reports for Boop in `folder` (`Boop-….ips`, or the
    /// older `.crash`) changed since `since`, the newest `reportCrashes`.
    static func crashReports(in folder: URL, since: Date) -> [URL] {
        let fm = FileManager.default
        let names = (try? fm.contentsOfDirectory(atPath: folder.path)) ?? []
        let dated: [(URL, Date)] = names.compactMap { name in
            guard name.hasPrefix("Boop-") || name.hasPrefix("Boop_"), name.hasSuffix(".ips") || name.hasSuffix(".crash") else { return nil }
            let url = folder.appendingPathComponent(name)
            guard let at = (try? fm.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date, at >= since else { return nil }
            return (url, at)
        }
        return dated.sorted { $0.1 > $1.1 }.prefix(reportCrashes).map(\.0)
    }

    /// The last `bytes` of the file at `url`, from the start of a line;
    /// nil when there's no file. Mapped, not read, so a copy of megabytes
    /// leaves no memory behind.
    static func end(of url: URL, bytes: Int) -> Data? {
        (try? Data(contentsOf: url, options: .alwaysMapped)).map { end(of: $0, bytes: bytes) }
    }

    static func end(of data: Data, bytes: Int) -> Data {
        guard data.count > bytes else { return data }
        let end = data.suffix(bytes)
        guard data[end.startIndex - 1] != 0x0A else { return end }
        return end.firstIndex(of: 0x0A).map { end[end.index(after: $0)...] } ?? Data()
    }

    /// Debug mode's `debug.jsonl` for a report, as `recent` would have it:
    /// its end, after the launch's `questions` line and the `head` line in
    /// force where the end starts, when those come before it.
    static func debugLines(_ url: URL) -> [Data] {
        guard let data = try? Data(contentsOf: url, options: .alwaysMapped) else { return [] }
        let end = end(of: data, bytes: DebugLog.Recent.maxBytes)
        let before = data[..<end.startIndex]
        func line(from start: Data.Index) -> Data { before[start...(before[start...].firstIndex(of: 0x0A) ?? before.endIndex - 1)] }
        var pieces: [Data] = []
        if before.starts(with: DebugLog.questionsLine) { pieces.append(line(from: before.startIndex)) }
        if let head = before.range(of: Data([0x0A] + DebugLog.headLine), options: .backwards) { pieces.append(line(from: head.lowerBound + 1)) }
        return pieces + [end]
    }

    /// Writes `pieces` one after another to a new file at `url`, without
    /// joining them first.
    static func write<Piece: DataProtocol>(_ pieces: [Piece], to url: URL) throws {
        FileManager.default.createFile(atPath: url.path, contents: nil)
        let file = try FileHandle(forWritingTo: url)
        defer { try? file.close() }
        for piece in pieces { try file.write(contentsOf: piece) }
    }
}
