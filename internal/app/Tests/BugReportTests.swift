import Foundation
import XCTest
@testable import BoopKit

/// A bug report beyond the running Boop's own (RuntimeTests): what it
/// copies of Boop's folder, the report of a Boop that couldn't start, the
/// zip that fits a mail, and the mail it's attached to by hand.
final class BugReportTests: XCTestCase {
    var dir: URL!
    var temporary: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("boop-bug-\(UUID().uuidString.prefix(8))")
        temporary = dir.appendingPathComponent("tmp")
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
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
        try write(#"{"talk":"normal","weatherCity":"Leeds","weatherPlace":{"name":"Leeds","latitude":53.8,"longitude":-1.55},"weatherNotFound":"Atlantis","alerts":{"mail":true,"calendars":["work"]}}"#,
                  "settings.json")
        try write("you like tea\n", "MEMORY.md")
        try write("its name is Pip\n", "IDENTITY.md")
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
    /// start, and what the person wrote. The settings leave out your city.
    func testABoopThatCouldNotStartStillReports() throws {
        try fill()
        let crashes = dir.appendingPathComponent("crashes")
        try write("crash\n", "Boop-2026-11-15.ips", in: crashes)
        let report = try XCTUnwrap(Runtime.saveReport(stateDir: state, startError: "Another copy of Boop is already running.",
                                                      note: "It won't open", contact: "sam@example.com", crashReports: crashes))
        XCTAssertEqual(report.deletingLastPathComponent().lastPathComponent, Runtime.reportsDir)
        try XCTAssertEqual(read(report.appendingPathComponent("boop.log")), "a line\n")
        try XCTAssertEqual(read(report.appendingPathComponent("boop.1.log")), "the log before\n", "a young log brings the one before")
        try XCTAssertEqual(read(report.appendingPathComponent("MEMORY.md")), "you like tea\n")
        try XCTAssertEqual(read(report.appendingPathComponent("IDENTITY.md")), "its name is Pip\n")
        try XCTAssertEqual(read(report.appendingPathComponent("history/2026-11-14/day.md")), "a day\n")
        try XCTAssertEqual(read(report.appendingPathComponent("crashes/Boop-2026-11-15.ips")), "crash\n")
        try XCTAssertEqual(read(report.appendingPathComponent(Runtime.reportNoteFile)), "It won't open\n\nsam@example.com\n")
        for name in ["settings.json", "memory-days.json", "daily-counts.jsonl"] {
            XCTAssertTrue(FileManager.default.fileExists(atPath: report.appendingPathComponent(name).path), name)
        }
        let settings = try json(report.appendingPathComponent("settings.json"))
        XCTAssertEqual(settings["talk"] as? String, "normal")
        XCTAssertEqual(Set(settings.keys), ["talk"], "never where you are or your alerts")
        try XCTAssertFalse(read(report.appendingPathComponent("settings.json")).contains("Leeds"))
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
    /// whole when it fits, beside its folder; and it goes when its report
    /// is one of the old ones pruned.
    func testAReportIsPackedWhole() throws {
        try fill()
        let report = try XCTUnwrap(Runtime.saveReport(stateDir: state, startError: nil, note: "Hi", crashReports: dir))
        let package = try BugReportZip.pack(report, temporary: temporary)
        XCTAssertEqual(package.leftOut, [])
        XCTAssertEqual(package.zip.lastPathComponent, "boop-bug-report-\(report.lastPathComponent).zip")
        try XCTAssertEqual(Data(contentsOf: package.zip).prefix(4), Data([0x50, 0x4B, 0x03, 0x04]))
        let inside = try unzip(package.zip).appendingPathComponent("boop-bug-report-\(report.lastPathComponent)")
        try XCTAssertEqual(read(inside.appendingPathComponent("MEMORY.md")), "you like tea\n")
        try XCTAssertEqual(read(inside.appendingPathComponent("transcript/2026-11-05.jsonl")), "{\"day\":5}\n")
        try XCTAssertEqual(FileManager.default.contentsOfDirectory(atPath: temporary.path), [], "no working copy stays")
        XCTAssertEqual(package.zip.deletingLastPathComponent().path, report.deletingLastPathComponent().path, "beside its folder")

        // Twenty newer reports: the first goes, and its zip with it; a zip isn't counted as a report.
        let reports = report.deletingLastPathComponent()
        for n in 1...Runtime.reportsKept {
            try FileManager.default.createDirectory(at: reports.appendingPathComponent(String(format: "2999-01-01-0000%02d", n)), withIntermediateDirectories: true)
        }
        Runtime.pruneReports(in: reports)
        let kept = try FileManager.default.contentsOfDirectory(atPath: reports.path)
        XCTAssertFalse(kept.contains(report.lastPathComponent))
        XCTAssertFalse(kept.contains(package.zip.lastPathComponent), "the zip goes with its report")
        XCTAssertEqual(kept.count, Runtime.reportsKept)
    }

    /// Bytes no zip can shrink.
    func noise(_ count: Int) -> Data {
        var generator = SystemRandomNumberGenerator()
        return Data((0..<count).map { _ in UInt8.random(in: 0...255, using: &generator) })
    }

    /// The rule: a zip too large for a mail has parts left out, the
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
        let package = try BugReportZip.pack(report, limit: 2_700_000, temporary: temporary)
        XCTAssertEqual(package.leftOut, ["transcript", "crashes"])
        var inside = try unzip(package.zip).appendingPathComponent("boop-bug-report-\(report.lastPathComponent)")
        XCTAssertFalse(FileManager.default.fileExists(atPath: inside.appendingPathComponent("transcript").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: inside.appendingPathComponent("history").path))
        try XCTAssertEqual(json(inside.appendingPathComponent("about.json"))["left_out"] as? [String], ["transcript", "crashes"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: report.appendingPathComponent("transcript/2026-11-05.jsonl").path), "the Mac's own stays whole")
        try XCTAssertNil(json(report.appendingPathComponent("about.json"))["left_out"])

        // Smaller still: the debug lines keep their end.
        let small = try BugReportZip.pack(report, limit: 1_200_000, temporary: temporary)
        XCTAssertEqual(small.leftOut, ["transcript", "crashes", "history", "all but the end of debug.jsonl"])
        inside = try unzip(small.zip).appendingPathComponent("boop-bug-report-\(report.lastPathComponent)")
        let kept = try Data(contentsOf: inside.appendingPathComponent("debug.jsonl"))
        XCTAssertLessThanOrEqual(kept.count, 1 << 20)
        XCTAssertTrue(kept.suffix(8) == Data("the end\n".utf8))

        do {
            _ = try BugReportZip.pack(report, limit: 1000, temporary: temporary)
            XCTFail("a zip of a thousand bytes")
        } catch BugReportZip.Failure.tooLarge {
        }
        try XCTAssertEqual(FileManager.default.contentsOfDirectory(atPath: temporary.path), [], "no working copy stays")
        XCTAssertFalse(FileManager.default.fileExists(atPath: small.zip.path), "nor a zip that didn't fit")
    }

    /// The rule: the mail is to the team, in the person's own mail app:
    /// what they wrote, and the name of the zip to attach, since a link
    /// carries no file.
    func testTheMailIsToTheTeamWithTheNote() throws {
        let url = BugReportZip.mail(note: "The face froze & 1+1 = \"2\"\nAfter I plugged it in", zip: "boop-bug-report-2026-12-06-101530.zip")
        XCTAssertTrue(url.absoluteString.hasPrefix("mailto:mellowmachineslab@gmail.com?subject="))
        XCTAssertFalse(url.absoluteString.contains("+"), "a plus is encoded, so no mail app reads it as a space")
        let parts = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(parts.scheme, "mailto")
        XCTAssertEqual(parts.path, BugReportZip.teamAddress)
        let items = Dictionary(uniqueKeysWithValues: (parts.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(items["subject"], "Boop bug report: The face froze & 1+1 = \"2\"")
        XCTAssertEqual(items["body"], "The face froze & 1+1 = \"2\"\nAfter I plugged it in\n\n(Please attach boop-bug-report-2026-12-06-101530.zip. Boop is showing it in Finder.)\n")
        let bare = try XCTUnwrap(URLComponents(url: BugReportZip.mail(note: "", zip: "r.zip"), resolvingAgainstBaseURL: false))
        XCTAssertEqual(bare.queryItems?.first?.value, "Boop bug report")
        XCTAssertEqual(bare.queryItems?.last?.value, "(Please attach r.zip. Boop is showing it in Finder.)\n")
    }
}
