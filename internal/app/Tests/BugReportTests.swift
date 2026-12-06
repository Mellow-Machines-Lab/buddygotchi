import Foundation
import XCTest
@testable import BoopKit

/// A bug report beyond the running Boop's own (RuntimeTests): what it
/// copies of Boop's folder, the report of a Boop that couldn't start, the
/// zip that fits the server, and the request that carries it.
final class BugReportTests: XCTestCase {
    var dir: URL!
    var temporary: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("boop-bug-\(UUID().uuidString.prefix(8))")
        temporary = dir.appendingPathComponent("tmp")
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        Stub.seen = []
    }

    override func tearDownWithError() throws {
        if let dir { try? FileManager.default.removeItem(at: dir) }
    }

    func write(_ text: String, _ path: String, in folder: URL? = nil) throws {
        let url = (folder ?? state).appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    var state: URL { dir.appendingPathComponent("state") }
    func read(_ url: URL) throws -> String { try String(contentsOf: url, encoding: .utf8) }
    func json(_ url: URL) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    }

    /// A folder as a Boop that ran for a while leaves it.
    func fill() throws {
        try write("a line\n", "boop.log")
        try write("the log before\n", "boop.1.log")
        try write(#"{"talk":"normal"}"#, "settings.json")
        try write("you like tea\n", "memory.md")
        try write("its name is Pip\n", "long-term.md")
        try write("{}", "memory-days.json")
        try write("{}\n", "daily-counts.jsonl")
        try write("a day\n", "history/2026-11-14/day.md")
        for day in 1...5 { try write("{\"day\":\(day)}\n", "transcript/2026-11-0\(day).jsonl") }
        try write("an old report\n", "bug-reports/2026-01-01-000000/about.json")
        let values = try KeyValueStore(directory: state)
        try values.set(["growth.xp": "42"])
    }

    /// The rule: a Boop that couldn't start still makes a report, from its
    /// folder: the log, settings, memory, the newest three days of the
    /// transcript, its kept values, a list of the folder, why it didn't
    /// start, and what the person wrote.
    func testABoopThatCouldNotStartStillReports() throws {
        try fill()
        let crashes = dir.appendingPathComponent("crashes")
        try write("crash\n", "Boop-2026-11-15.ips", in: crashes)
        let report = try XCTUnwrap(Runtime.saveReport(stateDir: state, startError: "Another copy of Boop is already running.",
                                                      note: "It won't open", contact: "sam@example.com", crashReports: crashes))
        XCTAssertEqual(report.deletingLastPathComponent().lastPathComponent, Runtime.reportsDir)
        try XCTAssertEqual(read(report.appendingPathComponent("boop.log")), "a line\n")
        try XCTAssertEqual(read(report.appendingPathComponent("boop.1.log")), "the log before\n", "a young log brings the one before")
        try XCTAssertEqual(read(report.appendingPathComponent("memory.md")), "you like tea\n")
        try XCTAssertEqual(read(report.appendingPathComponent("long-term.md")), "its name is Pip\n")
        try XCTAssertEqual(read(report.appendingPathComponent("history/2026-11-14/day.md")), "a day\n")
        try XCTAssertEqual(read(report.appendingPathComponent("crashes/Boop-2026-11-15.ips")), "crash\n")
        try XCTAssertEqual(read(report.appendingPathComponent(Runtime.reportNoteFile)), "It won't open\n\nsam@example.com\n")
        for name in ["settings.json", "memory-days.json", "daily-counts.jsonl"] {
            XCTAssertTrue(FileManager.default.fileExists(atPath: report.appendingPathComponent(name).path), name)
        }
        try XCTAssertEqual(FileManager.default.contentsOfDirectory(atPath: report.appendingPathComponent("transcript").path).sorted(),
                       ["2026-11-03.jsonl", "2026-11-04.jsonl", "2026-11-05.jsonl"], "the newest three days")
        try XCTAssertEqual(json(report.appendingPathComponent("values.json"))["growth.xp"] as? String, "42")
        let files = try read(report.appendingPathComponent("files.txt"))
        XCTAssertTrue(files.contains("\ttranscript/2026-11-01.jsonl\n"), "every file is listed, the ones not copied too")
        XCTAssertTrue(files.contains("7\t"), "with its size")
        XCTAssertFalse(files.contains("bug-reports"), "but the reports themselves")
        let about = try json(report.appendingPathComponent("about.json"))
        XCTAssertEqual(about["running"] as? Bool, false)
        XCTAssertEqual(about["start_error"] as? String, "Another copy of Boop is already running.")
        XCTAssertEqual(about["note"] as? String, "It won't open")
        XCTAssertEqual(about["contact"] as? String, "sam@example.com")
        XCTAssertEqual(about["app"] as? String, BoopVersion.current)
        XCTAssertEqual(about["crashes"] as? Int, 1)
        XCTAssertEqual(about["unclean_exit"] as? Bool, false)
    }

    /// With almost nothing in the folder there's still a report.
    func testAnEmptyFolderStillReports() throws {
        let report = try XCTUnwrap(Runtime.saveReport(stateDir: state, startError: nil, crashReports: dir.appendingPathComponent("none")))
        try XCTAssertEqual(FileManager.default.contentsOfDirectory(atPath: report.path).sorted(), ["about.json", "files.txt"])
    }

    func unzip(_ zip: URL) throws -> URL {
        let out = dir.appendingPathComponent("unzipped-\(UUID().uuidString.prefix(6))")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", zip.path, out.path]
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        return out
    }

    /// The rule: a report is packed as one zip with the folder inside,
    /// whole when it fits.
    func testAReportIsPackedWhole() throws {
        try fill()
        let report = try XCTUnwrap(Runtime.saveReport(stateDir: state, startError: nil, note: "Hi", crashReports: dir))
        let package = try BugReportUpload.pack(report, into: temporary)
        XCTAssertEqual(package.leftOut, [])
        XCTAssertEqual(package.zip.lastPathComponent, "boop-bug-report-\(report.lastPathComponent).zip")
        try XCTAssertEqual(Data(contentsOf: package.zip).prefix(4), Data([0x50, 0x4B, 0x03, 0x04]))
        let inside = try unzip(package.zip).appendingPathComponent("boop-bug-report-\(report.lastPathComponent)")
        try XCTAssertEqual(read(inside.appendingPathComponent("memory.md")), "you like tea\n")
        try XCTAssertEqual(read(inside.appendingPathComponent("transcript/2026-11-05.jsonl")), "{\"day\":5}\n")
        try XCTAssertEqual(FileManager.default.contentsOfDirectory(atPath: temporary.path), [package.zip.lastPathComponent], "nothing else is left behind")
    }

    /// Bytes no zip can shrink.
    func noise(_ count: Int) -> Data {
        var generator = SystemRandomNumberGenerator()
        return Data((0..<count).map { _ in UInt8.random(in: 0...255, using: &generator) })
    }

    /// The rule: a zip too large for the server has parts left out, the
    /// least needed first, and says so in its about.json; the report on
    /// the Mac stays whole. One that can't fit at all fails.
    func testAReportTooLargeLeavesPartsOut() throws {
        try fill()
        let report = try XCTUnwrap(Runtime.saveReport(stateDir: state, startError: nil, crashReports: dir))
        try noise(300_000).write(to: report.appendingPathComponent("transcript/2026-11-05.jsonl"))
        try FileManager.default.createDirectory(at: report.appendingPathComponent("crashes"), withIntermediateDirectories: true)
        try noise(300_000).write(to: report.appendingPathComponent("crashes/Boop-1.ips"))
        var lines = noise(2_500_000)
        lines.replaceSubrange(lines.count - 9..<lines.count, with: Data("\nthe end\n".utf8))
        try lines.write(to: report.appendingPathComponent("debug.jsonl"))

        // Without the transcript and the crash reports, it fits.
        let package = try BugReportUpload.pack(report, limit: 2_700_000, into: temporary)
        XCTAssertEqual(package.leftOut, ["transcript", "crashes"])
        var inside = try unzip(package.zip).appendingPathComponent("boop-bug-report-\(report.lastPathComponent)")
        XCTAssertFalse(FileManager.default.fileExists(atPath: inside.appendingPathComponent("transcript").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: inside.appendingPathComponent("history").path))
        try XCTAssertEqual(json(inside.appendingPathComponent("about.json"))["left_out"] as? [String], ["transcript", "crashes"])
        XCTAssertEqual(BugReportUpload.meta(of: report, leftOut: package.leftOut)["left_out"] as? [String], ["transcript", "crashes"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: report.appendingPathComponent("transcript/2026-11-05.jsonl").path), "the Mac's own stays whole")
        try XCTAssertNil(json(report.appendingPathComponent("about.json"))["left_out"])

        // Smaller still: the debug lines keep their end.
        let small = try BugReportUpload.pack(report, limit: 1_200_000, into: temporary)
        XCTAssertEqual(small.leftOut, ["transcript", "crashes", "history", "all but the end of debug.jsonl"])
        inside = try unzip(small.zip).appendingPathComponent("boop-bug-report-\(report.lastPathComponent)")
        let kept = try Data(contentsOf: inside.appendingPathComponent("debug.jsonl"))
        XCTAssertLessThanOrEqual(kept.count, 1 << 20)
        XCTAssertTrue(kept.suffix(8) == Data("the end\n".utf8))

        do {
            _ = try BugReportUpload.pack(report, limit: 1000, into: temporary)
            XCTFail("a zip of a thousand bytes")
        } catch BugReportUpload.Failure.tooLarge {
        }
        try XCTAssertFalse(FileManager.default.contentsOfDirectory(atPath: temporary.path).contains { $0.hasPrefix("boop-report-") }, "no working copy stays")
    }

    final class Stub: URLProtocol, @unchecked Sendable {
        nonisolated(unsafe) static var seen: [(request: URLRequest, body: Data)] = []
        nonisolated(unsafe) static var answer: (Int, String) = (201, #"{"ok":true,"id":"0f8fad5b-d9cb-469f-a165-70867728950e","emailed":true}"#)
        static let lock = NSLock()

        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            var data = request.httpBody ?? Data()
            if let stream = request.httpBodyStream {
                stream.open()
                var buffer = [UInt8](repeating: 0, count: 65_536)
                while true { let n = stream.read(&buffer, maxLength: buffer.count); if n <= 0 { break }; data.append(buffer, count: n) }
                stream.close()
            }
            let (status, json) = Self.lock.withLock {
                Self.seen.append((request, data))
                return Self.answer
            }
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil,
                                           headerFields: status == 429 ? ["Retry-After": "1800"] : [:])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(json.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
        override func stopLoading() {}
    }

    func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [Stub.self]
        return URLSession(configuration: config)
    }

    func send(_ package: BugReportUpload.Package, meta: [String: Any]) -> Result<BugReportUpload.Sent, BugReportUpload.Failure> {
        let got = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var result: Result<BugReportUpload.Sent, BugReportUpload.Failure> = .failure(.unreadable)
        BugReportUpload.send(package, meta: meta, to: URL(string: "https://world.test")!, session: session()) {
            result = $0
            got.signal()
        }
        XCTAssertEqual(got.wait(timeout: .now() + 5), .success)
        return result
    }

    /// The rule: the report goes to the world server as multipart, the
    /// about.json as `meta` and the zip as `snapshot`, with no key; and
    /// the server's answer says whether the team's mail went.
    func testTheReportGoesToTheWorldServer() throws {
        let zip = temporary.appendingPathComponent("r.zip")
        let bytes = Data([0x50, 0x4B, 0x03, 0x04]) + noise(5000)
        try bytes.write(to: zip)
        let package = BugReportUpload.Package(zip: zip, leftOut: [])
        Stub.answer = (201, #"{"ok":true,"id":"0f8fad5b-d9cb-469f-a165-70867728950e","emailed":true}"#)
        XCTAssertEqual(send(package, meta: ["note": "It froze — \"again\"", "app": "1.0.0"]),
                       .success(.init(id: "0f8fad5b-d9cb-469f-a165-70867728950e", emailed: true)))
        let (request, body) = try XCTUnwrap(Stub.seen.first)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.absoluteString, "https://world.test/v1/bug-reports")
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        let type = try XCTUnwrap(request.value(forHTTPHeaderField: "Content-Type"))
        XCTAssertTrue(type.hasPrefix("multipart/form-data; boundary=boop-"))
        let boundary = Data("--\(type.dropFirst("multipart/form-data; boundary=".count))".utf8)
        XCTAssertTrue(body.starts(with: boundary))
        let head = Data("Content-Disposition: form-data; name=\"meta\"\r\n\r\n".utf8)
        let metaStart = try XCTUnwrap(body.range(of: head)).upperBound
        let metaEnd = try XCTUnwrap(body.range(of: Data("\r\n".utf8) + boundary, in: metaStart..<body.endIndex)).lowerBound
        let meta = try XCTUnwrap(JSONSerialization.jsonObject(with: body[metaStart..<metaEnd]) as? [String: String])
        XCTAssertEqual(meta, ["note": "It froze — \"again\"", "app": "1.0.0"])
        let fileHead = Data("name=\"snapshot\"; filename=\"report.zip\"\r\nContent-Type: application/zip\r\n\r\n".utf8)
        let fileStart = try XCTUnwrap(body.range(of: fileHead)).upperBound
        XCTAssertEqual(body[fileStart..<fileStart + bytes.count], bytes)
        XCTAssertEqual(body[(fileStart + bytes.count)...], Data("\r\n".utf8) + boundary + Data("--\r\n".utf8))

        Stub.answer = (201, #"{"ok":true,"id":"x","emailed":false}"#)
        XCTAssertEqual(send(package, meta: [:]), .success(.init(id: "x", emailed: false)), "kept there, the mail not gone")
        Stub.answer = (429, #"{"error":"too_many"}"#)
        XCTAssertEqual(send(package, meta: [:]), .failure(.status(429, retryAfter: 1800)))
        Stub.answer = (200, "<html>")
        XCTAssertEqual(send(package, meta: [:]), .failure(.unreadable))
        try FileManager.default.removeItem(at: zip)
        if case .failure(.zip) = send(package, meta: [:]) {} else { XCTFail("a zip that's gone") }
    }

    /// What the window says of each failure is a plain sentence.
    func testFailuresReadPlainly() {
        let all: [BugReportUpload.Failure] = [.zip("x"), .tooLarge(9), .network("x"), .status(429, retryAfter: 5), .status(413, retryAfter: nil), .status(500, retryAfter: nil), .unreadable]
        for failure in all {
            XCTAssertTrue(failure.description.hasSuffix("."), failure.description)
            XCTAssertFalse(failure.description.contains("x\""))
        }
        XCTAssertEqual(BugReportUpload.maxZipBytes, 4_000_000, "under the server's BUG_REPORT_ZIP_BYTES (internal/world/src/limits.ts)")
    }
}
