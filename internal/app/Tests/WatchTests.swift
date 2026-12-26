import AgentHooks
import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

/// Several agents (`Core+Watch`, documentation/design/screen-guide.md):
/// the screen follows one, the pips show them all, each in its place, a
/// tap or a swipe changes which, and news from another is its pip's kind.
final class WatchTests: XCTestCase {
    func key(_ rig: CoreRig, _ id: String) -> String { rig.core.sessions.values.first { $0.id == id }!.key }
    /// The kind of `key`'s pip now.
    func pip(_ rig: CoreRig, _ key: String) -> Character? {
        rig.core.pipOrder(at: rig.now).firstIndex(of: key).map { rig.state.pips[$0].kind }
    }

    /// One agent: its pip, watched, its name for the top line, its own
    /// name `""` and its number. Two: a pip each, the last prompted
    /// watched, the other named.
    func testThePipsAndTheWatchedAgent() {
        let rig = CoreRig()
        rig.send(.turnStart, session: "a", project: "web")
        rig.wait(1000)
        var s = rig.state
        XCTAssertEqual(s.pips.map(\.kind), ["w"], "one agent: its pip")
        XCTAssertEqual(s.watch, 0)
        XCTAssertEqual(s.watchName, "web")
        XCTAssertEqual(s.pipNames, [""], "the watched one's name is the top line's")
        let a = key(rig, "a")
        XCTAssertEqual(s.pipIds, [rig.core.rows[a]!], "numbered with the drawer never opened")
        XCTAssertNil(s.everyAgent)
        XCTAssertTrue(s.jsonLine.contains(#""pips":"w0","watch":0,"who":"web","pipi":[\#(rig.core.rows[a]!)]"#), s.jsonLine)
        XCTAssertFalse(s.jsonLine.contains("pipn"), "no name to send: the watched one's is `who`")
        XCTAssertFalse(s.jsonLine.contains("crewn"))
        rig.send(.turnStart, session: "b", project: "api")
        rig.wait(1000)
        s = rig.state
        XCTAssertEqual(s.pips.map(\.kind), ["w", "w"])
        let b = key(rig, "b")
        let order = rig.core.pipOrder(at: rig.now)
        XCTAssertEqual(s.watch.map { order[$0] }, b, "the last prompted")
        XCTAssertEqual(s.watchName, "api")
        XCTAssertEqual(s.pipNames, order.map { $0 == b ? "" : "web" })
        XCTAssertEqual(s.pipIds, order.map { rig.core.rows[$0]! })
        XCTAssertFalse(s.jsonLine.contains("pill"))
    }

    /// No agent open: today so far, its turns and XP, once it came to
    /// something; none with an agent, where the row is the agents'.
    func testTodayShowsWhileNoAgentIsOpen() {
        let rig = CoreRig()
        XCTAssertNil(rig.state.today, "no store: nothing to say")
        rig.core.turnsToday = { 0 }
        rig.core.growth = { Growth(xp: 900, today: 0) }
        XCTAssertNil(rig.state.today, "a day with nothing yet")
        rig.core.turnsToday = { 3 }
        rig.core.growth = { Growth(xp: 900, today: 45) }
        XCTAssertEqual(rig.state.today, BoardState.Today(turns: 3, xp: 45))
        XCTAssertTrue(rig.state.jsonLine.contains(#""today":[3,45]"#), rig.state.jsonLine)
        rig.send(.turnStart, session: "a", project: "web")
        rig.wait(1000)
        XCTAssertNil(rig.state.today, "an agent has the row")
        XCTAssertFalse(rig.state.jsonLine.contains("today"))
    }

    /// Seven agents: six pips, "+N" from `crewn`, which counts them all;
    /// one you pick from the list past the sixth takes the last pip's place.
    func testMoreAgentsThanPips() {
        let rig = CoreRig()
        for i in 1...7 {
            rig.send(.turnStart, session: "s\(i)", project: "p\(i)")
            rig.wait(500)
        }
        var s = rig.state
        XCTAssertEqual(s.pips.count, 3, "the fourth place is +4")
        XCTAssertEqual(s.everyAgent, 7)
        XCTAssertEqual(s.watch, 2, "the front one has a place")
        XCTAssertTrue(s.jsonLine.contains(#""crewn":7"#), s.jsonLine)
        let order = rig.core.cardOrder(at: rig.now)
        let outside = order.first { !rig.core.pipOrder(at: rig.now).contains($0) }!
        rig.core.watchAgent(id: rig.core.rows[outside]!, at: rig.now)
        s = rig.state
        let pips = rig.core.pipOrder(at: rig.now)
        XCTAssertEqual(pips.count, 3)
        XCTAssertEqual(pips.last, outside)
        XCTAssertEqual(s.watch, 2)
        XCTAssertEqual(s.pipNames.last, "")
    }

    /// The name on the line: whole up to `maxWatchNameBytes`; longer, cut at
    /// a word where that keeps half of it, else mid-word, and always ending
    /// in "…", never a bare cut. The row keeps its short name. With six
    /// agents, each name its longest and needing escapes, the state still
    /// fits the board's line.
    func testTheWatchedNameIsCutWithAnEllipsis() {
        let rig = CoreRig(workStream: true)
        rig.send(.turnStart, session: "a", project: "web")
        rig.wait(1000)
        rig.send(.turnStart, session: "b", project: "internal-tools-marketing-suite")
        rig.wait(1000)
        XCTAssertEqual(rig.state.watchName, "internal-tools-marketing\u{2026}", "no word end: mid-word, a dash at the cut left out")
        rig.send(.turnStart, session: "c", project: "boop-voice-fw")
        rig.wait(1000)
        XCTAssertEqual(rig.state.watchName, "boop-voice-fw", "13 bytes, whole")
        rig.send(.turnStart, session: "d", project: "the landing page and its docs")
        rig.wait(1000)
        XCTAssertEqual(rig.state.watchName, "the landing page and its\u{2026}", "at a word")
        for name in [rig.state.watchName ?? ""] {
            XCTAssertLessThanOrEqual(name.utf8.count, Core.maxWatchNameBytes)
        }
        rig.send(.turnEnd, session: "b", project: "internal-tools-marketing-suite")
        let b = key(rig, "b"), order = rig.core.pipOrder(at: rig.now)
        XCTAssertEqual(rig.state.pipNames[order.firstIndex(of: b)!], "internal…", "the row keeps its short name, cut with its mark (R3A-7)")

        let full = CoreRig(workStream: true)
        let quotes = String(repeating: "\"", count: 40)
        for i in 1...6 {
            full.send(.turnStart, session: "q\(i)", project: quotes + "\(i)")
            full.send(.activity, session: "q\(i)", project: quotes + "\(i)", tool: "Read", id: "r\(i)")
            full.wait(1000)
        }
        let state = full.state
        XCTAssertEqual(state.pips.count, 3)
        XCTAssertNotNil(state.watchName)
        XCTAssertTrue(state.fits, "\(state.jsonLine.utf8.count) \(state.jsonLine)")
    }

    /// The board names an agent by its thread's own title, whatever else is
    /// open: a name never changes as others in its folder open and close.
    func testAnAgentGoesByItsThreadsTitle() {
        let rig = CoreRig(workStream: true)
        func start(_ session: String, _ project: String, _ name: String) {
            var e = rig.event(.turnStart, session: session, project: project)
            e.data["name"] = .string(name)
            rig.send(e)
            rig.wait(1000)
        }
        start("a", "src", "Fix the login bug")
        start("b", "api", "Write the docs")
        XCTAssertEqual(rig.state.watchName, "Write the docs", "folders apart too")
        start("c", "src", "Test and polish Boop")
        XCTAssertEqual(rig.state.watchName, "Test and polish Boop", "whole on the line")
        XCTAssertLessThanOrEqual(rig.state.watchName?.utf8.count ?? 99, Core.maxWatchNameBytes)
        let a = key(rig, "a")
        func kind() -> Character? {
            let order = rig.core.pipOrder(at: rig.now)
            return order.firstIndex(of: a).map { rig.state.pips[$0].kind }
        }
        rig.send(.turnEnd, session: "a", project: "src")
        XCTAssertEqual(kind(), "a", "a chat turn, no calls: a reply waits")
        XCTAssertEqual(rig.state.pipNames[rig.core.pipOrder(at: rig.now).firstIndex(of: a)!], "Fix the…")
        // A turn that only looked is a reply; one that ran the tests, its
        // one call a work act, is done; one that failed, failed. Each ends
        // while another is watched.
        func turn(_ tool: String, topic: String? = nil, _ end: Hook = .turnEnd) -> Character? {
            rig.wait(1000)
            rig.send(.turnStart, session: "a", project: "src")
            rig.send(.activity, session: "a", project: "src", tool: tool, topic: topic, id: "t1")
            rig.send(.activity, session: "a", project: "src", tool: tool, topic: topic, failed: false, id: "t1")
            start("c", "src", "Test and polish Boop")
            rig.send(end, session: "a", project: "src")
            return kind()
        }
        XCTAssertEqual(turn("Read"), "a", "it only read")
        XCTAssertEqual(turn("Bash", topic: "tests"), "d", "it ran the tests")
        XCTAssertEqual(turn("Bash", topic: "tests", .turnFailed), "f", "it failed")
        // A stopped turn is no success: `s`, which the board, old or new,
        // draws as a resting agent (an unknown kind is idle's), never done.
        XCTAssertEqual(turn("Bash", topic: "tests", .turnStopped), "s", "it was stopped")
    }

    /// A swipe moves to the next agent and keeps it; a turn ending in one
    /// you aren't watching marks its pip until you look, or for 2 minutes,
    /// and with no pill; prompting it again is looking.
    func testASwipeAndNewsYouHaventSeen() {
        let rig = CoreRig()
        rig.send(.turnStart, session: "a")
        rig.wait(1000)
        rig.send(.turnStart, session: "b")
        rig.wait(1000)
        let order = rig.core.pipOrder(at: rig.now)
        let a = key(rig, "a"), b = key(rig, "b")
        XCTAssertEqual(rig.core.watched(at: rig.now), b)
        rig.core.swipeAgent(by: 1, at: rig.now)
        let swiped = rig.core.watched(at: rig.now)
        XCTAssertNotEqual(swiped, b)
        XCTAssertEqual(swiped, order[(order.firstIndex(of: b)! + 1) % order.count])
        rig.wait(5000)
        XCTAssertEqual(rig.core.watched(at: rig.now), swiped, "yours until it stops working")
        let other = swiped == a ? b : a
        rig.send(.turnEnd, session: other == a ? "a" : "b")
        XCTAssertTrue(["a", "d"].contains(pip(rig, other)), "its pip says it ended")
        XCTAssertFalse(rig.state.jsonLine.contains("pill"))
        rig.wait(Core.unseenMs - 2000)
        XCTAssertTrue(["a", "d"].contains(pip(rig, other)), "kept till you look")
        rig.core.swipeAgent(by: 1, at: rig.now)
        XCTAssertTrue(["a", "d"].contains(pip(rig, other)), "in front, its top line says how it ended")
        rig.core.swipeAgent(by: 1, at: rig.now)
        XCTAssertEqual(pip(rig, other), "i", "seen")
        // Ended again while you watch the first; then prompted again.
        rig.send(.turnStart, session: other == a ? "a" : "b")
        rig.send(.turnEnd, session: other == a ? "a" : "b")
        XCTAssertTrue(["a", "d"].contains(pip(rig, other)))
        rig.send(.turnStart, session: other == a ? "a" : "b")
        XCTAssertEqual(pip(rig, other), "w", "prompted again: seen")
    }

    /// A turn that ends while the Mac is locked is news until you're back
    /// to see it, whichever agent it was: then its two minutes start.
    func testNewsWaitsWhileYoureGone() throws {
        for which in 0..<2 {
            let rig = CoreRig()
            for id in ["a", "b"] { rig.send(.turnStart, session: id, project: id) }
            rig.wait(30_000)
            let front = try XCTUnwrap(rig.core.watched(at: rig.now))
            let other = try XCTUnwrap(rig.core.sessions.keys.first { $0 != front })
            let ends = which == 0 ? front : other
            _ = rig.core.lock(true, at: rig.now)
            rig.send(.turnEnd, session: ends.hasSuffix("a") ? "a" : "b")
            rig.wait(20 * 60_000)
            XCTAssertNotNil(rig.core.unseen[ends], "20 min on, still locked: kept")
            _ = rig.core.lock(false, at: rig.now)
            XCTAssertTrue(["a", "d"].contains(pip(rig, ends)), "you're back: how it ended")
            rig.wait(Core.unseenMs + 2000)
            XCTAssertNil(rig.core.unseen[ends], "seen or not, it rests")
        }
    }

    /// The front agent's top line says how its turn ended: its pip's kind
    /// is `d` done (a short turn or a long one), `f` failed, `a` a chat's
    /// reply, for `unseenMs`, then it rests; a new prompt makes it work.
    /// A stopped turn is `s`, which the board draws resting.
    func testTheFrontAgentSaysHowItsTurnEnded() {
        let rig = CoreRig(workStream: true)
        let a = { self.key(rig, "a") }
        func work(minutes: Int64 = 0) {
            rig.send(.turnStart, session: "a")
            rig.send(.activity, session: "a", tool: "Edit", id: "e")
            rig.send(.activity, session: "a", tool: "Edit", failed: false, id: "e")
            rig.wait(1000 + minutes * 60_000)
        }
        work()
        rig.send(.turnEnd, session: "a")
        XCTAssertEqual(pip(rig, a()), "d", "done")
        rig.wait(Core.unseenMs - 1000)
        XCTAssertEqual(pip(rig, a()), "d", "kept a while")
        rig.wait(2000)
        XCTAssertEqual(pip(rig, a()), "i", "then it rests")
        rig.pipeline.drawer(open: true, at: rig.now)
        XCTAssertEqual(rig.state.list?.map(\.status), ["d"], "the list says it as long as a sign counts it done")
        rig.pipeline.drawer(open: false, at: rig.now)
        work(minutes: 15)
        XCTAssertEqual(pip(rig, a()), "w")
        rig.send(.turnEnd, session: "a")
        XCTAssertEqual(pip(rig, a()), "d", "a long turn's too")
        work()
        rig.send(.turnFailed, session: "a", error: "server_error")
        XCTAssertEqual(pip(rig, a()), "f", "failed")
        rig.send(.turnStart, session: "a")
        XCTAssertEqual(pip(rig, a()), "w", "prompted again")
        rig.wait(1000)
        rig.send(.turnEnd, session: "a", message: "Sure, here's how.")
        XCTAssertEqual(pip(rig, a()), "a", "a chat's reply")
        work()
        rig.send(.turnStopped, session: "a")
        XCTAssertEqual(pip(rig, a()), "s", "stopped: never done; the board draws it resting")
    }

    /// The front agent's work turn ending keeps the screen while its finish
    /// plays (`finishHoldMs`), so the top line's "done" and the finish's
    /// sign are the same agent's, not the next working one's; then the
    /// screen goes to the one at work. Your pick, or a request, still wins.
    func testTheScreenStaysWithAFinishWhileItPlays() {
        let rig = CoreRig(workStream: true)
        for id in ["a", "b"] {
            rig.send(.turnStart, session: id, project: id)
            rig.send(.activity, session: id, project: id, tool: "Edit", id: "e\(id)")
            rig.send(.activity, session: id, project: id, tool: "Edit", failed: false, id: "e\(id)")
            rig.wait(1000)
        }
        let a = key(rig, "a"), b = key(rig, "b")
        XCTAssertEqual(rig.core.watched(at: rig.now), b, "the last prompted")
        rig.send(.turnEnd, session: "b", project: "b")
        XCTAssertEqual(rig.core.watched(at: rig.now), b, "its finish holds the screen")
        XCTAssertEqual(rig.state.watchName, "b")
        XCTAssertEqual(pip(rig, b), "d", "its top line says done")
        rig.wait(Core.finishHoldMs - 1000)
        XCTAssertEqual(rig.core.watched(at: rig.now), b)
        rig.wait(1000)
        XCTAssertEqual(rig.core.watched(at: rig.now), a, "then the one at work")
        XCTAssertEqual(pip(rig, b), "i", "seen as it played")
        // A request comes first even then; a chat's end holds nothing.
        rig.send(.turnStart, session: "b", project: "b")
        rig.send(.activity, session: "b", project: "b", tool: "Edit", id: "f")
        rig.send(.activity, session: "b", project: "b", tool: "Edit", failed: false, id: "f")
        rig.wait(1000)
        rig.send(.turnEnd, session: "b", project: "b")
        rig.send(.needsYou, session: "a", project: "a", tool: "Bash")
        XCTAssertEqual(rig.core.watched(at: rig.now), a, "a request still wins")
    }

    /// Pins R3A-7: a row name the Mac cuts ends in its mark, so the board
    /// draws "…": a project's name too, not only a thread's. "long-登录"
    /// (a cut CJK project, 9 columns) came whole-looking, with no mark.
    func testACutRowNameIsMarked() {
        let rig = CoreRig()
        rig.send(.turnStart, session: "a", project: "long-登录测试和日本語のバグ修正作業とテスト")
        rig.wait(1000)
        rig.send(.turnStart, session: "b", project: "long-checkout-service-refactor-payments")
        let names = rig.state.pipNames.filter { !$0.isEmpty }
        XCTAssertEqual(names.count, 1, "\(rig.state.pipNames)")
        XCTAssertTrue(names[0].hasPrefix("long-") && names[0].hasSuffix("…"), names[0])
        XCTAssertLessThanOrEqual(names[0].utf8.count, Core.maxLabelBytes)
    }

    /// Pins R3A-2: a finish's hold, once it has lapsed, never comes back.
    /// Another agent's check ending (its Moment busies the board) left the
    /// screen with the agent at work; it flipped back to the one that
    /// finished last, and the check's "Uh oh. The deploy failed." played
    /// under that agent's "done". And the Moment is judged the front
    /// agent's by the front at the event's time (`Core.front(at:)`).
    func testALapsedFinishHoldNeverComesBack() {
        let rig = CoreRig(workStream: true)
        rig.send(.turnStart, session: "a", project: "a")
        rig.send(.activity, session: "a", project: "a", tool: "Edit", id: "ea")
        rig.send(.activity, session: "a", project: "a", tool: "Edit", failed: false, id: "ea")
        rig.wait(1000)
        rig.send(.turnEnd, session: "a", project: "a")
        let a = key(rig, "a")
        XCTAssertEqual(rig.core.watched(at: rig.now), a, "its finish holds the screen")
        rig.wait(1000)
        rig.send(.turnStart, session: "b", project: "b")
        let b = key(rig, "b")
        rig.wait(Core.finishHoldMs)
        XCTAssertEqual(rig.core.watched(at: rig.now), b, "the hold lapsed: the one at work")
        rig.send(.activity, session: "b", project: "b", tool: "Bash", topic: "deploy", id: "d")
        rig.wait(2000)
        rig.send(.activity, session: "b", project: "b", tool: "Bash", topic: "deploy", failed: true, id: "d")
        let seq = rig.pipeline.transcript.events.last { $0.agent != nil }!.seq
        rig.core.boardBusy = true  // the check's Moment plays
        XCTAssertEqual(rig.core.watched(at: rig.now), b, "a check's end never moves the front")
        XCTAssertEqual(rig.core.front(at: seq), b, "the front when the check ended")
        rig.core.boardBusy = false
    }

    /// A work act shows on the front agent's top line only when it's that
    /// agent's: another agent's tests never read "docs tests failed".
    /// Picking the agent at the act shows it.
    func testAnotherAgentsActIsNotOnTheTopLine() {
        let rig = CoreRig(workStream: true)
        rig.send(.turnStart, session: "a", project: "a")
        rig.wait(1000)
        rig.send(.turnStart, session: "b", project: "b")
        let a = key(rig, "a"), b = key(rig, "b")
        XCTAssertEqual(rig.core.watched(at: rig.now), b)
        var tests = rig.event(.activity, session: "a", project: "a", tool: "Bash", topic: "tests", id: "t")
        tests.data["program"] = "npm test"
        rig.send(tests)
        XCTAssertNotNil(rig.core.stream.act)
        XCTAssertNil(rig.state.workAct, "a's tests aren't b's")
        rig.core.watchAgent(id: rig.core.rows[a]!, at: rig.now)
        XCTAssertEqual(rig.state.workAct?.kind, "tests", "in front, its act shows")
        rig.core.watchAgent(id: rig.core.rows[b]!, at: rig.now)
        XCTAssertNil(rig.state.workAct)
    }

    /// The row keeps its places: a pick, a request or a finish moves no
    /// pip. With more agents than pips, one that needs you takes the place
    /// of the last that doesn't, and the rest keep their order.
    func testThePipsKeepTheirPlaces() throws {
        let rig = CoreRig()
        for n in 1...4 {
            rig.send(.turnStart, session: "s\(n)", project: "p\(n)")
            rig.wait(1000)
        }
        func number(_ n: Int) -> Int { rig.core.rows[SessionFold.key(.claude, "s\(n)")]! }
        let ids = rig.state.pipIds
        XCTAssertEqual(ids, (1...4).map(number))
        rig.core.watchAgent(id: ids[1], at: rig.now)
        XCTAssertEqual(rig.state.pipIds, ids, "a pick moves nothing")
        XCTAssertEqual(rig.state.watch, 1)
        rig.send(.needsYou, session: "s3", project: "p3", tool: "Bash")
        XCTAssertEqual(rig.state.pipIds, ids, "nor a request")
        rig.send(.turnEnd, session: "s4", project: "p4")
        XCTAssertEqual(rig.state.pipIds, ids, "nor a finish")
    }

    /// The Mac's stack's rule, with three places and "+N": one that works
    /// takes the place of one at rest, never the front one's, and nobody
    /// else moves.
    func testNobodyWorksUnderMoreWhileAnotherRestsInTheRow() throws {
        let rig = CoreRig()
        func number(_ n: Int) -> Int { rig.core.rows[SessionFold.key(.claude, "s\(n)")]! }
        func send(_ kind: Hook, _ n: Int, tool: String? = nil) {
            rig.send(kind, session: "s\(n)", project: "p\(n)", tool: tool)
            rig.wait(1000)
        }
        for n in 1...5 { send(.turnStart, n) }
        XCTAssertEqual(rig.state.pipIds, [1, 2, 5].map(number), "the front one has a place")
        send(.turnEnd, 1)
        XCTAssertEqual(rig.state.pipIds, [1, 2, 5].map(number), "a short rest loses nobody their place")
        rig.wait(Int64(StackPlaces.restsFor * 1000) + 1000)
        XCTAssertEqual(rig.state.pipIds, [3, 2, 5].map(number))
        send(.needsYou, 4, tool: "Bash")
        XCTAssertEqual(Set(rig.state.pipIds.prefix(3)).isSuperset(of: [number(4)]), true)
        XCTAssertEqual(rig.state.everyAgent, 5)
        // A swipe goes along the row, and moves nobody.
        let row = rig.state.pipIds
        var seen: [Int] = []
        for _ in 1...3 {
            rig.core.swipeAgent(by: 1, at: rig.now)
            seen.append(rig.state.watch ?? -1)
            XCTAssertEqual(rig.state.pipIds, row)
        }
        XCTAssertEqual(Set(seen), [0, 1, 2])
    }

    /// While something needs you its pip is in the pips too, in its place, its
    /// kind what the request asks: `n` a yes or no, `q` a question, `p` a
    /// plan; and the asker is watched, with `attn` on the wire.
    func testThePipsWhileSomethingNeedsYou() {
        let rig = CoreRig()
        rig.send(.turnStart, session: "w", project: "work")
        rig.wait(1000)
        rig.send(.turnStart, session: "n", project: "ok")
        rig.send(.needsYou, session: "n", project: "ok", tool: "Bash")
        rig.wait(1000)
        rig.send(.turnStart, session: "q", project: "ask")
        rig.send(.needsYou, session: "q", project: "ask", tool: "AskUserQuestion")
        rig.wait(1000)
        rig.send(.turnStart, session: "p", project: "plan")
        rig.send(.needsYou, session: "p", project: "plan", tool: "ExitPlanMode")
        rig.wait(1000)
        let s = rig.state
        XCTAssertEqual(s.pips.map(\.kind), ["w", "n", "q", "p"], "each in the place Boop first saw it")
        XCTAssertEqual(s.watch, 1, "the oldest request is the front")
        XCTAssertEqual(s.watchName, "ok")
        XCTAssertEqual(s.attn?.project, "ok")
        XCTAssertEqual(s.attn?.more, 2)
        XCTAssertFalse(s.attnInRow)
        XCTAssertTrue(s.jsonLine.contains(#""attn":{"agent":"claude","project":"ok""#), s.jsonLine)
        XCTAssertTrue(s.jsonLine.contains(#""pipn":["work","","ask","plan"]"#), s.jsonLine)
        rig.core.drawer(open: true, at: rig.now)
        XCTAssertEqual(rig.state.list?.map(\.status), ["n", "q", "p", "w"], "the list's status is the pip's kind")
    }

    /// A finger held on a request answers nothing, so its agent waits
    /// still: its pip and its row in the list say so (`l`), never that it
    /// rests, until it carries on.
    func testARequestYouPutOffStillWaits() throws {
        let rig = CoreRig(workStream: true)
        rig.send(.turnStart, session: "a")
        rig.send(.needsYou, session: "a", tool: "Bash")
        let a = key(rig, "a"), attn = try XCTUnwrap(rig.state.attn)
        XCTAssertEqual(pip(rig, a), "n")
        rig.note(Fx(rig.pipeline.dismiss(a, request: attn.id, at: rig.now)))
        XCTAssertNil(rig.state.attn, "it asks no more")
        XCTAssertEqual(pip(rig, a), "l", "and waits still")
        rig.core.drawer(open: true, at: rig.now)
        XCTAssertEqual(rig.state.list?.map(\.status), ["l"])
        rig.send(.activity, session: "a", tool: "Bash", failed: false, id: "e")
        XCTAssertEqual(pip(rig, a), "w", "answered in its terminal")
    }

    /// The one you put off is in front as nothing works, before one that
    /// only rests, and comes right after the requests in the list.
    func testARequestYouPutOffIsInFrontAsNothingWorks() throws {
        let rig = CoreRig(workStream: true)
        for id in ["a", "b"] { rig.send(.turnStart, session: id, project: id) }
        rig.send(.needsYou, session: "a", project: "a", tool: "Bash")
        rig.note(Fx(rig.pipeline.dismiss(key(rig, "a"), request: try XCTUnwrap(rig.state.attn).id, at: rig.now)))
        rig.wait(1000)
        XCTAssertEqual(rig.state.watchName, "b", "one at work comes first")
        rig.core.drawer(open: true, at: rig.now)
        XCTAssertEqual(rig.state.list?.map(\.status), ["l", "w"])
        rig.send(.turnEnd, session: "b", project: "b")
        rig.wait(1000)
        XCTAssertEqual(rig.state.watchName, "a")
        XCTAssertEqual(rig.state.doing, "idle")
    }

    /// You answered `a`: it keeps the stage while it works, though you
    /// prompted `b` later, until you prompt another.
    func testTheOneYouAnsweredKeepsTheStage() {
        let rig = CoreRig(workStream: true)
        for id in ["a", "b"] {
            rig.send(.turnStart, session: id, project: id)
            rig.wait(1000)
        }
        rig.send(.needsYou, session: "a", project: "a", tool: "Bash", id: "x")
        rig.wait(5000)
        rig.send(.activity, session: "a", project: "a", tool: "Bash", failed: false, id: "x")
        XCTAssertNil(rig.state.attn)
        XCTAssertEqual(rig.state.watchName, "a")
        rig.wait(60_000)
        XCTAssertEqual(rig.state.watchName, "a")
        rig.send(.turnStart, session: "b", project: "b")
        XCTAssertEqual(rig.state.watchName, "b")
    }

    /// Three threads that share a first word read apart on the top line too
    /// while one waits on you, by the row's rule; with room, whole.
    func testTheTopLineTellsTheOneThatNeedsYouApart() throws {
        let rig = CoreRig(workStream: true)
        func send(_ kind: Hook, _ name: String, tool: String? = nil) {
            var e = rig.event(kind, session: name, project: "shop", tool: tool)
            e.data["name"] = .string(name)
            rig.send(e)
        }
        for name in ["Checkout overflow fix", "Checkout tax rounding", "Checkout copy pass"] { send(.turnStart, name) }
        XCTAssertEqual(rig.state.watchName, "Checkout copy pass")
        send(.needsYou, "Checkout copy pass", tool: "Bash")
        XCTAssertEqual(rig.state.watchName, "Checkout copy pass", "it fits beside the phrase, so it's whole")
        rig.note(Fx(rig.pipeline.dismiss(key(rig, "Checkout copy pass"), request: try XCTUnwrap(rig.state.attn).id, at: rig.now)))
        XCTAssertEqual(rig.state.pipNames.last, "\u{2026}copy pass", "in the row, from the first word the others don't share")
        send(.turnStart, "Checkout address validation fix")
        send(.needsYou, "Checkout address validation fix", tool: "Bash")
        XCTAssertEqual(rig.state.watchName, "address\u{2026}", "another ends in fix, so from the word that is its own")
        let alone = CoreRig(workStream: true)
        var e = alone.event(.turnStart, project: "shop")
        e.data["name"] = "Checkout copy pass"
        alone.send(e)
        alone.send(.needsYou, project: "shop", tool: "Bash")
        XCTAssertNotEqual(alone.state.watchName, "Che\u{2026}py pass", "alone, no cut in the middle")
    }

    /// A turn whose last message gives up, or says only part of it works,
    /// is no win in the row, though its hook said done.
    func testARowGoesByWhatTheAgentSaid() {
        for (message, kind) in [("I could not finish: the cluster refuses my token.", "s"), ("The export works, but the import is still broken.", "s"),
                                ("Fixed the import.", "d")] as [(String, Character)] {
            let rig = CoreRig(workStream: true)
            for id in ["a", "b"] {
                rig.send(.turnStart, session: id, project: id)
                rig.send(.activity, session: id, project: id, tool: "Edit", topic: "docs", id: id)
                rig.send(.activity, session: id, project: id, tool: "Edit", topic: "docs", failed: false, id: id)
                rig.wait(1000)
            }
            rig.send(.turnEnd, session: "a", project: "a", message: message)
            XCTAssertEqual(pip(rig, key(rig, "a")), kind, message)
            let finish = rig.core.sessionList(at: rig.now).first { $0.project == "a" }?.finish?.how
            XCTAssertEqual(finish, .done, "words alone fail nothing: \(message)")
        }
        // A last check that's red is a failure, by the Moment's own rule.
        let rig = CoreRig(workStream: true)
        rig.send(.turnStart, session: "a", project: "a")
        rig.wait(1000)
        rig.send(.activity, session: "a", project: "a", tool: "Bash", topic: "tests", id: "t")
        rig.wait(1000)
        rig.send(.activity, session: "a", project: "a", tool: "Bash", topic: "tests", failed: true, id: "t")
        rig.send(.turnEnd, session: "a", project: "a")
        XCTAssertEqual(pip(rig, key(rig, "a")), "f")
        XCTAssertEqual(rig.core.sessionList(at: rig.now).first?.finish?.how, .failed)
        rig.wait(1000)
        // A push that didn't go out is no win, and no failure either.
        rig.send(.turnStart, session: "a", project: "a")
        let facts: [String: JSONValue] = ["outcome": "done", "mode": "work", TranscriptView.pushFailedFact: true]
        rig.send(.turnEnd, session: "a", project: "a")
        rig.core.endingRead(key(rig, "a"), facts: facts, at: rig.now)
        XCTAssertEqual(pip(rig, key(rig, "a")), "s")
    }

    /// The list opens over the top line, so the front agent's row says what
    /// the line did: done, though its result card is still up.
    func testTheListSaysDoneAsTheTopLineDoes() {
        let rig = CoreRig(workStream: true)
        rig.send(.turnStart, session: "a")
        rig.send(.activity, session: "a", tool: "Edit", id: "e")
        rig.send(.activity, session: "a", tool: "Edit", failed: false, id: "e")
        rig.core.card(Card(kind: .result, text: "nav fixed"), process: nil, at: rig.now)
        rig.wait(1000)
        rig.send(.turnEnd, session: "a")
        rig.core.drawer(open: true, at: rig.now)
        XCTAssertEqual(pip(rig, key(rig, "a")), "d")
        XCTAssertEqual(rig.state.list?.map(\.status), ["d"])
        rig.wait(StatusReply.checkMs + 1000)
        rig.core.drawer(open: true, at: rig.now)
        XCTAssertEqual(rig.state.list?.map(\.status), ["i"], "then it rests, never works")
    }

    /// You pick another agent while one asks: the screen follows yours, the
    /// asker's pip stays `n` in the row and `attn` leaves the wire, for
    /// `pickHoldMs`; then the request is the front again, with no event, a
    /// state sent by the tick. A tap then opens the asking thread, and not
    /// before. A request that comes after your pick takes the front at once,
    /// ahead of an older one you just left.
    func testAPickHoldsARequestBackFor8Seconds() throws {
        XCTAssertEqual(Core.pickHoldMs, 8000)
        let rig = CoreRig(workStream: true)
        rig.send(.turnStart, session: "w", project: "work")
        rig.send(.activity, session: "w", project: "work", tool: "Grep", id: "g1")
        rig.wait(1000)
        rig.send(.turnStart, session: "n", project: "ok")
        rig.send(.needsYou, session: "n", project: "ok", tool: "Bash")
        rig.wait(1000)
        let w = key(rig, "w"), n = key(rig, "n")
        XCTAssertEqual(rig.core.watched(at: rig.now), n)
        rig.pipeline.watchAgent(id: rig.core.rows[w]!, at: rig.now)
        var s = rig.state
        XCTAssertEqual(rig.core.watched(at: rig.now), w)
        XCTAssertNotNil(s.attn, "the Mac's windows still see it")
        XCTAssertTrue(s.attnInRow)
        XCTAssertFalse(s.jsonLine.contains(#""attn""#), s.jsonLine)
        XCTAssertEqual(s.watchName, "work")
        XCTAssertEqual(s.pips[rig.core.pipOrder(at: rig.now).firstIndex(of: n)!].kind, "n")
        XCTAssertTrue(s.jsonLine.contains(#""calls""#), "the front's work shows: \(s.jsonLine)")
        // A poke on Boop now is a poke, not the asker's thread.
        XCTAssertTrue(opened(rig.poke()).isEmpty)
        let back = rig.wait(Core.pickHoldMs - 1000)
        XCTAssertTrue(states(back).allSatisfy(\.attnInRow))
        let returned = rig.wait(1000)
        XCTAssertEqual(states(returned).last?.attnInRow, false, "a state with no event")
        s = rig.state
        XCTAssertTrue(s.jsonLine.contains(#""attn""#))
        XCTAssertEqual(rig.core.watched(at: rig.now), n)
        XCTAssertFalse(s.jsonLine.contains(#""calls""#))
        XCTAssertEqual(opened(rig.poke()).map(\.session), ["n"], "the tap opens the asking thread")
        // Picked again, and a request that comes after it.
        rig.pipeline.watchAgent(id: rig.core.rows[w]!, at: rig.now)
        XCTAssertTrue(rig.state.attnInRow)
        rig.wait(1000)
        rig.send(.turnStart, session: "q", project: "ask")
        rig.send(.needsYou, session: "q", project: "ask", tool: "AskUserQuestion")
        XCTAssertEqual(rig.core.watched(at: rig.now), key(rig, "q"), "a new request is the front at once")
        XCTAssertFalse(rig.state.attnInRow)
        XCTAssertEqual(rig.state.attn?.project, "ask")
        XCTAssertEqual(rig.state.attn?.more, 1)
        // Picking the other asker makes its request the front.
        rig.pipeline.watchAgent(id: rig.core.rows[n]!, at: rig.now)
        XCTAssertEqual(rig.state.attn?.project, "ok")
        XCTAssertFalse(rig.state.attnInRow)
        // Once your pick's time is over, the oldest is the front again.
        rig.pipeline.watchAgent(id: rig.core.rows[w]!, at: rig.now)
        rig.wait(Core.pickHoldMs)
        XCTAssertEqual(rig.state.attn?.project, "ok")
    }

    /// The board's tap on an agent (`ev agent watch`, by its number): the
    /// screen follows it, its news is seen; a number no session has does
    /// nothing. `open` opens its thread, as a drawer's pick did.
    func testWatchAndOpenByNumber() {
        let rig = CoreRig()
        rig.send(.turnStart, session: "a", project: "web")
        rig.wait(1000)
        rig.send(.turnStart, session: "b", project: "api")
        rig.wait(1000)
        let a = key(rig, "a")
        rig.send(.turnEnd, session: "a", project: "web")
        XCTAssertNotEqual(pip(rig, a), "i")
        let before = rig.core.watched(at: rig.now)
        rig.pipeline.watchAgent(id: 1_999_999_999, at: rig.now)
        XCTAssertEqual(rig.core.watched(at: rig.now), before)
        rig.pipeline.watchAgent(id: rig.core.rows[a]!, at: rig.now)
        XCTAssertEqual(rig.core.watched(at: rig.now), a)
        XCTAssertNil(rig.core.unseen[a], "seen")
        XCTAssertNotEqual(pip(rig, a), "i", "in front, its top line says how it ended")
        let fx = rig.note(Fx(rig.pipeline.pick(row: rig.core.rows[a]!, at: rig.now)))
        XCTAssertEqual(opened(fx).map(\.session), ["a"])
    }

    /// Every agent has a colour of its own from when Boop first sees it, a
    /// resting one too, kept across turns: its lane takes that colour when
    /// it works, so pip, monitor, card and drawer row agree.
    func testEveryAgentHasItsColour() {
        let rig = CoreRig(workStream: true)
        for id in ["a", "b", "c", "d", "e", "f"] {
            rig.send(.turnStart, session: id)
            rig.wait(500)
            rig.send(.turnEnd, session: id)
            rig.wait(500)
        }
        let slots: [Int?] = rig.core.cardOrder(at: rig.now).map { rig.core.slot(of: $0) }
        XCTAssertEqual(rig.state.pips.map(\.slot), rig.core.pipOrder(at: rig.now).map { rig.core.slot(of: $0) })
        XCTAssertEqual(slots.count, 6)
        XCTAssertFalse(slots.contains(nil), "resting ones too: \(slots)")
        XCTAssertEqual(Set(slots.compactMap { $0 }).count, 6, "each its own")
        let c = rig.core.sessions.values.first { $0.id == "c" }!.key
        let before = rig.core.slot(of: c)
        rig.send(.turnStart, session: "c")
        rig.send(.activity, session: "c", tool: "Grep", id: "t1")
        rig.wait(500)
        XCTAssertEqual(rig.core.stream.lanes[c]?.slot, before, "its lane takes its colour")
        rig.send(.turnEnd, session: "c")
        rig.wait(500)
        XCTAssertEqual(rig.core.slot(of: c), before, "and keeps it after")
    }
}
