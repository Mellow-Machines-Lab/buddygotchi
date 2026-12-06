import Foundation
import MellowHarness

/// Sending a saved bug report to the people who make Boop: the report's
/// folder zipped, and posted to the world server, which keeps it and mails
/// it to them (internal/world/README.md, `POST /v1/bug-reports`). The app
/// holds no mail account and no secret: the server does the mailing.
/// Nothing is sent but when the person presses Send.
public enum BugReportUpload {
    /// The largest zip the server takes (its `BUG_REPORT_ZIP_BYTES`, with
    /// room to spare): past it, parts of the report are left out, the
    /// least needed first (`reductions`).
    public static let maxZipBytes = 4_000_000
    /// A zip of megabytes on a slow line takes a while.
    public static let timeout: TimeInterval = 120
    /// Where a report can be mailed by hand when sending fails.
    public static let teamAddress = "mellowmachineslab@gmail.com"

    public enum Failure: Error, Equatable, CustomStringConvertible {
        case zip(String)
        /// Even with everything optional left out, the zip is too large.
        case tooLarge(Int)
        case network(String)
        /// The server's refusal: its status, and for a 429 the wait.
        case status(Int, retryAfter: Int?)
        case unreadable

        /// What the window says, in plain words.
        public var description: String {
            switch self {
            case .zip: "The report couldn't be packed."
            case .tooLarge: "The report is too large to send."
            case .network: "The Boop team's server didn't answer. Check that this Mac is online."
            case .status(429, _): "Too many reports from here just now. Try again in an hour."
            case .status(413, _): "The report is too large to send."
            case .status(let code, _): "The Boop team's server refused the report (\(code))."
            case .unreadable: "The Boop team's server gave an answer Boop couldn't read."
            }
        }
    }

    /// What the server said of a report it took: its id there, and whether
    /// the mail to the team went (it keeps the report either way).
    public struct Sent: Decodable, Equatable, Sendable {
        public var id: String
        public var emailed: Bool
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

    /// Zips the report at `folder` into the temporary folder, as
    /// `boop-bug-report-<its name>.zip`, at most `limit` bytes: a copy has
    /// parts left out until it fits, and the folder itself stays whole.
    /// What was left out is named in the zip's `about.json` (`left_out`).
    public static func pack(_ folder: URL, limit: Int = maxZipBytes,
                            into temporary: URL = FileManager.default.temporaryDirectory) throws -> Package {
        let fm = FileManager.default
        let work = temporary.appendingPathComponent("boop-report-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: work) }
        let staged = work.appendingPathComponent("boop-bug-report-\(folder.lastPathComponent)")
        let zip = temporary.appendingPathComponent(staged.lastPathComponent + ".zip")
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

    /// The `about.json` of the report packed in `package`, as the server's
    /// `meta`: what the mail's first lines are made of.
    public static func meta(of folder: URL, leftOut: [String]) -> [String: Any] {
        var object = ((try? JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("about.json")))) as? [String: Any]) ?? [:]
        if !leftOut.isEmpty { object["left_out"] = leftOut }
        return object
    }

    /// The request: `multipart/form-data` with `meta` (JSON) and
    /// `snapshot` (the zip).
    static func request(to base: URL, meta: [String: Any], zip: Data, boundary: String = "boop-\(UUID().uuidString)") -> URLRequest {
        var request = URLRequest(url: base.appendingPathComponent("v1/bug-reports"))
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.setValue("Boop/\(BoopVersion.current)", forHTTPHeaderField: "User-Agent")
        var body = Data()
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"meta\"\r\n\r\n".utf8))
        body.append(Data(Event.json(meta).utf8))
        body.append(Data("\r\n--\(boundary)\r\nContent-Disposition: form-data; name=\"snapshot\"; filename=\"report.zip\"\r\nContent-Type: application/zip\r\n\r\n".utf8))
        body.append(zip)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        request.httpBody = body
        return request
    }

    /// Sends a packed report to the world server at `base`. `done` is
    /// called once, on a background queue.
    public static func send(_ package: Package, meta: [String: Any], to base: URL = WorldClient.url(),
                            session: URLSession = .shared, _ done: @escaping @Sendable (Result<Sent, Failure>) -> Void) {
        guard let zip = try? Data(contentsOf: package.zip, options: .alwaysMapped) else { return done(.failure(.zip("the zip is gone"))) }
        session.dataTask(with: request(to: base, meta: meta, zip: zip)) { data, response, error in
            if let error { return done(.failure(.network(error.localizedDescription))) }
            guard let http = response as? HTTPURLResponse else { return done(.failure(.unreadable)) }
            guard (200..<300).contains(http.statusCode) else {
                return done(.failure(.status(http.statusCode, retryAfter: http.value(forHTTPHeaderField: "Retry-After").flatMap { Int($0) })))
            }
            guard let data, let sent = try? JSONDecoder().decode(Sent.self, from: data) else { return done(.failure(.unreadable)) }
            done(.success(sent))
        }.resume()
    }

    /// Packs the report at `folder` and sends it, off the caller's queue.
    /// `done` is called once, on a background queue, with the server's
    /// answer; after a failure also with the zip, kept to mail by hand.
    /// A zip that went is deleted.
    public static func deliver(_ folder: URL, to base: URL = WorldClient.url(), session: URLSession = .shared,
                               _ done: @escaping @Sendable (Result<Sent, Failure>, _ zip: URL?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let package: Package
            do { package = try pack(folder) } catch {
                return done(.failure(error as? Failure ?? .zip("\(error)")), nil)
            }
            send(package, meta: meta(of: folder, leftOut: package.leftOut), to: base, session: session) { result in
                if case .success = result {
                    try? FileManager.default.removeItem(at: package.zip)
                    done(result, nil)
                } else {
                    done(result, package.zip)
                }
            }
        }
    }
}
