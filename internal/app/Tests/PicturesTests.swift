import Foundation
import XCTest
@testable import BoopKit

/// Held pictures (`Core+Pictures`, documentation/design/screen-guide.md,
/// "Held pictures"): the watched agent's work as a live picture built from
/// the hooks, the kind of work picking which, put down once its data stops.
final class PicturesTests: XCTestCase {
    func edit(_ rig: CoreRig, _ id: String, file: String, added: Int, removed: Int = 0) {
        for failed in [nil, false] as [Bool?] {
            var e = rig.event(.activity, tool: "Edit", failed: failed, id: id)
            e.data["glimpse"] = .string(file)
            e.data["lines_added"] = .int(Int64(added))
            e.data["lines_removed"] = .int(Int64(removed))
            rig.send(e)
        }
    }

    /// Edits make the changes picture, the latest file first, lines added up
    /// over the turn; 30 s with no edit and it's put down; a new turn starts
    /// clean.
    func testTheChangesPicture() throws {
        XCTAssertEqual(Core.pictureHoldMs, 30_000)
        let rig = CoreRig()
        rig.send(.turnStart)
        XCTAssertNil(rig.state.pic, "nothing done yet")
        edit(rig, "1", file: "app/Nav.css", added: 12, removed: 3)
        rig.wait(2000)
        edit(rig, "2", file: "app/Nav.tsx", added: 22, removed: 4)
        rig.wait(2000)
        edit(rig, "3", file: "app/Nav.css", added: 36, removed: 12)
        let pic = try XCTUnwrap(rig.state.pic)
        guard case .changes(let files) = pic.picture else {
            XCTFail("\(pic)")
            return
        }
        XCTAssertEqual(files.map(\.name), ["Nav.css", "Nav.tsx"])
        XCTAssertEqual(files.map(\.added), [48, 22])
        XCTAssertEqual(files.map(\.removed), [15, 4])
        XCTAssertEqual(pic.agent, "landing", "the bar names the work")
        XCTAssertTrue(rig.state.jsonLine.contains(#""pic":["c","#), rig.state.jsonLine)
        rig.wait(31_000)
        XCTAssertNil(rig.state.pic, "no edit for 30 s: put down")
        rig.send(.turnEnd)
        rig.send(.turnStart)
        edit(rig, "4", file: "README.md", added: 12)
        guard case .changes(let again)? = rig.state.pic?.picture else {
            XCTFail("no changes")
            return
        }
        XCTAssertEqual(again.map(\.name), ["README.md"], "a new turn starts clean")
    }

    /// Put away on the board, no more pictures come up that turn, however
    /// much it changes; the next turn's do.
    func testAPicturePutAwayStaysAwayForItsTurn() {
        let rig = CoreRig()
        rig.send(.turnStart)
        edit(rig, "1", file: "Nav.css", added: 12)
        XCTAssertNotNil(rig.state.pic)
        rig.pipeline.closeCard(at: rig.now)
        XCTAssertNil(rig.state.pic)
        rig.wait(2000)
        edit(rig, "2", file: "Nav.tsx", added: 30)
        XCTAssertNil(rig.state.pic)
        rig.send(.turnEnd)
        rig.send(.turnStart)
        edit(rig, "3", file: "Nav.css", added: 12)
        XCTAssertNotNil(rig.state.pic)
    }

    /// The changes are worth a picture only past a bar (`minChangeLines`
    /// 10, or two files), and only the project's files count: a one-line
    /// edit, or a note in /tmp, holds nothing up.
    func testTheChangesBar() {
        XCTAssertEqual(Core.minChangeLines, 10)
        let rig = CoreRig()
        rig.send(.turnStart)
        edit(rig, "1", file: "/tmp/boop-demo-notes.md", added: 40, removed: 2)
        XCTAssertNil(rig.state.pic, "a file outside the project")
        edit(rig, "2", file: "Core.swift", added: 1, removed: 1)
        XCTAssertNil(rig.state.pic, "one line is no news")
        edit(rig, "3", file: "Core.swift", added: 8)
        XCTAssertNotNil(rig.state.pic, "ten lines are")
        rig.send(.turnEnd)
        rig.send(.turnStart)
        edit(rig, "4", file: "a.swift", added: 1)
        edit(rig, "5", file: "b.swift", added: 1)
        XCTAssertNotNil(rig.state.pic, "two files are")
        XCTAssertTrue(Core.inProject("/Users/me/app/a.swift", cwd: "/Users/me/app"))
        XCTAssertFalse(Core.inProject("/Users/me/apple/a.swift", cwd: "/Users/me/app"))
    }

    /// A result is for you and shows over a picture; a status card is
    /// none.
    func testAResultOverAPicture() {
        let rig = CoreRig()
        rig.send(.turnStart)
        edit(rig, "1", file: "Core.swift", added: 15)
        XCTAssertNotNil(rig.state.pic)
        XCTAssertNil(rig.state.card)
        rig.pipeline.card(Card(kind: .result, text: "fixed"), process: nil, at: rig.now)
        rig.send(.turnEnd)
        XCTAssertEqual(rig.state.card?.text, "fixed")
        XCTAssertNil(rig.state.pic, "a turn over: no picture")
    }

    /// The call that sends a helper with `job`, and its result, which names
    /// the helper `id` when it says.
    func sends(_ rig: CoreRig, _ call: String, job: String?, id: String? = nil, ended: Bool = true) {
        var start = rig.event(.activity, tool: "Agent", id: call)
        if let job { start.data["job"] = .string(job) }
        rig.send(start)
        if ended { returns(rig, call, job: job, id: id) }
    }

    func returns(_ rig: CoreRig, _ call: String, job: String?, id: String?) {
        var end = rig.event(.activity, tool: "Agent", failed: false, id: call)
        if let job { end.data["job"] = .string(job) }
        if let id { end.data["helper"] = .string(id) }
        rig.send(end)
    }

    /// The helpers picture says each helper's job, those working first. One
    /// alone is no picture, nor is one with no job to name, nor an end with
    /// no start (Claude's own side jobs send one).
    func testTheHelpersPictureNamesTheirJobs() {
        XCTAssertEqual(Core.minHelpers, 2)
        let rig = CoreRig()
        rig.send(.turnStart)
        rig.send(.activity, tool: "Bash")
        rig.send(.subagentEnd, subagent: "side")
        sends(rig, "1", job: "Review the diff", id: "a1")
        rig.send(.subagentStart, subagent: "a1")
        XCTAssertNil(rig.state.pic, "one alone")
        sends(rig, "2", job: nil, id: "a2")
        rig.send(.subagentStart, subagent: "a2")
        XCTAssertNil(rig.state.pic, "one with no job to name")
        sends(rig, "3", job: "Rewrite the network guide for beginners", id: "a3")
        rig.send(.subagentStart, subagent: "a3")
        XCTAssertEqual(rig.state.pic?.picture, .helpers([.init(job: "Review the diff", done: false),
                                                         .init(job: "Rewrite the network..", done: false)]))
        rig.send(.subagentEnd, subagent: "a1")
        XCTAssertEqual(rig.state.pic?.picture, .helpers([.init(job: "Rewrite the network..", done: false),
                                                         .init(job: "Review the diff", done: true)]))
        XCTAssertTrue(rig.state.jsonLine.contains(#""Rewrite the network..",0,"Review the diff",1]"#), rig.state.jsonLine)
        XCTAssertEqual(rig.state.pic?.agent, "landing", "the bar names the work, not the agent")
    }

    /// Helpers that start before their calls return take the jobs in the
    /// order sent, and each call's result puts a wrong guess right.
    func testAHelpersJobFromItsResult() {
        let rig = CoreRig()
        rig.send(.turnStart)
        sends(rig, "1", job: "Read the docs", ended: false)
        sends(rig, "2", job: "Run the tests", ended: false)
        rig.send(.subagentStart, subagent: "a2")
        rig.send(.subagentStart, subagent: "a1")
        XCTAssertEqual(rig.state.pic?.picture, .helpers([.init(job: "Read the docs", done: false), .init(job: "Run the tests", done: false)]))
        returns(rig, "1", job: "Read the docs", id: "a1")
        returns(rig, "2", job: "Run the tests", id: "a2")
        XCTAssertEqual(rig.state.pic?.picture, .helpers([.init(job: "Run the tests", done: false), .init(job: "Read the docs", done: false)]))
    }
}
