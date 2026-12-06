import Foundation
import MellowHarness

/// A saved bug report as one zip, for its person to mail to the people who
/// make Boop. The app sends nothing itself and holds no mail account: it
/// makes the file, shows where it is and opens a mail to the team for the
/// person to attach it to (`mail`).
public enum BugReportZip {
    /// Where reports are mailed.
    public static let teamAddress = "mellowmachineslab@gmail.com"
    /// The largest zip made: mail takes about 25 MB with its encoding. Past
    /// it, parts of the report are left out, the least needed first
    /// (`reductions`).
    public static let maxBytes = 15_000_000

    public enum Failure: Error, Equatable {
        case zip(String)
        /// Even with everything optional left out, the zip is too large.
        case tooLarge(Int)
    }

    /// A packed report: the zip, and what was left out of it to fit.
    public struct Package: Equatable, Sendable {
        public var zip: URL
        public var leftOut: [String]
    }

    /// What's left out of a zip that's too large, one step at a time, in
    /// this order: the transcript, macOS's crash reports, the dated
    /// history, then all but the last megabyte of the debug lines.
    static let reductions: [(name: String, keepEnd: Int?)] = [
        (Transcript.folderName, nil), ("crashes", nil), (MemoryStore.historyDir, nil), (DebugLog.fileName, 1 << 20),
    ]

    /// What a report's zip is called: `boop-bug-report-<its folder>.zip`,
    /// beside the folder, where `Runtime.pruneReports` removes it with it.
    public static func name(for folder: String) -> String { "boop-bug-report-\(folder).zip" }

    /// Zips the report at `folder` beside it, at most `limit` bytes: a
    /// copy has parts left out until it fits, and the folder itself stays
    /// whole. What was left out is named in the zip's `about.json`
    /// (`left_out`).
    public static func pack(_ folder: URL, limit: Int = maxBytes,
                            temporary: URL = FileManager.default.temporaryDirectory) throws -> Package {
        let fm = FileManager.default
        let work = temporary.appendingPathComponent("boop-report-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: work) }
        let zip = folder.deletingLastPathComponent().appendingPathComponent(name(for: folder.lastPathComponent))
        let staged = work.appendingPathComponent(zip.deletingPathExtension().lastPathComponent)
        do {
            try fm.createDirectory(at: work, withIntermediateDirectories: true)
            try fm.copyItem(at: folder, to: staged)
        } catch {
            throw Failure.zip("\(error)")
        }
        var leftOut: [String] = []
        var steps = reductions[...]
        while true {
            try? fm.removeItem(at: zip)
            try ditto(staged, to: zip)
            let size = (try? fm.attributesOfItem(atPath: zip.path))?[.size] as? Int ?? 0
            if size <= limit { return Package(zip: zip, leftOut: leftOut) }
            // The next part that's there goes; with none left, it can't fit.
            var reduced = false
            while !reduced, let step = steps.popFirst() {
                let part = staged.appendingPathComponent(step.name)
                guard fm.fileExists(atPath: part.path) else { continue }
                if let keep = step.keepEnd {
                    guard let end = Runtime.end(of: part, bytes: keep), (try? end.write(to: part)) != nil else { continue }
                    leftOut.append("all but the end of \(step.name)")
                } else {
                    try? fm.removeItem(at: part)
                    leftOut.append(step.name)
                }
                reduced = true
            }
            guard reduced else {
                try? fm.removeItem(at: zip)
                throw Failure.tooLarge(size)
            }
            note(leftOut, in: staged.appendingPathComponent("about.json"))
        }
    }

    /// Writes `left_out` into the copy's `about.json`.
    static func note(_ leftOut: [String], in about: URL) {
        guard var object = (try? JSONSerialization.jsonObject(with: Data(contentsOf: about))) as? [String: Any] else { return }
        object["left_out"] = leftOut
        try? Data(Event.json(object).utf8).write(to: about)
    }

    /// macOS's own zip (`ditto -c -k`), the folder kept as the zip's top.
    static func ditto(_ folder: URL, to zip: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-c", "-k", "--norsrc", "--keepParent", folder.path, zip.path]
        let errors = Pipe()
        process.standardError = errors
        process.standardOutput = FileHandle.nullDevice
        do { try process.run() } catch { throw Failure.zip("\(error)") }
        let said = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Failure.zip(String(decoding: said, as: UTF8.self)) }
    }

    /// A new mail to the team, as a `mailto:` link for the person's own
    /// mail app: what they wrote, and a line that names the zip to attach,
    /// since a link can carry no file.
    public static func mail(note: String, zip: String) -> URL {
        var link = URLComponents()
        link.scheme = "mailto"
        link.path = teamAddress
        let first = note.split(whereSeparator: \.isNewline).first.map { String($0.prefix(60)) }
        link.queryItems = [
            URLQueryItem(name: "subject", value: "Boop bug report" + (first.map { ": \($0)" } ?? "")),
            URLQueryItem(name: "body", value: (note.isEmpty ? "" : note + "\n\n") + "(Please attach \(zip). Boop is showing it in Finder.)\n"),
        ]
        // Mail apps read a `+` in a mailto link as itself or as a space;
        // percent-encoded it's a plus everywhere.
        link.percentEncodedQuery = link.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return link.url!
    }
}
