@testable import BoopKit
import AgentHooks
import Foundation
import LinkKit
import XCTest

/// The board's agents' drawer, on the Mac: the rows its state lists while
/// the board says it's open (`Core.list`), and a picked row opening its
/// session's thread (`Core.pick`); and the popover's rows' own facts.
final class DrawerTests: XCTestCase {
    /// Three sessions: s1 asking for permission, s2 working, s3 idle.
    func three(_ rig: CoreRig) {
        rig.send(.turnStart, session: "s3", project: "notes")
        rig.wait(1000)
        rig.send(.turnEnd, session: "s3", project: "notes")
        rig.send(.turnStart, .codex, session: "s2", project: "buddygotchi")
        rig.send(.turnStart, session: "s1", project: "landing")
        rig.send(.needsYou, session: "s1", project: "landing", tool: "Bash")
    }

    /// Shut, the state lists nothing; open, every session, what needs you
    /// first, then those working, then those resting; and shut again,
    /// nothing. It's open only while the board says so within
    /// `drawerQuietMs` (25 s): it says so again every 10 s, and a board
    /// that restarted with it open never says it shut.
    func testTheStateListsTheSessionsWhileTheDrawerIsOpen() throws {
        let rig = CoreRig()
        three(rig)
        XCTAssertNil(rig.state.list)
        XCTAssertFalse(rig.state.jsonLine.contains(#""list""#))
        rig.pipeline.drawer(open: true, at: rig.now)
        let list = try XCTUnwrap(rig.state.list)
        XCTAssertEqual(list.map(\.status), ["n", "w", "a"], "the last one replied")
        XCTAssertEqual(list.map(\.title), ["landing", "buddygotchi", "notes"])
        XCTAssertEqual(list.map(\.agent), ["claude", "codex", "claude"])
        XCTAssertEqual(Set(list.map(\.id)).count, 3)
        XCTAssertEqual(rig.state.unlisted, 0)
        XCTAssertEqual(Core.drawerQuietMs, 25_000)
        rig.wait(Core.drawerQuietMs - 1000)
        XCTAssertNotNil(rig.state.list)
        rig.wait(1000)
        XCTAssertNil(rig.state.list, "a board that went quiet")
        rig.pipeline.drawer(open: true, at: rig.now)
        XCTAssertNotNil(rig.state.list)
        rig.pipeline.drawer(open: false, at: rig.now)
        XCTAssertNil(rig.state.list)
    }

    /// Open with nothing to list, it sends an empty list, so the board
    /// knows the Mac heard.
    func testAnEmptyDrawerSaysSo() {
        let rig = CoreRig()
        rig.pipeline.drawer(open: true, at: rig.now)
        XCTAssertTrue(rig.state.jsonLine.contains(#""list":[]"#), rig.state.jsonLine)
    }

    /// A row on the wire: `[id, status, slot, agent, title, project,
    /// doing]`, the thread's name the title when it has one and its
    /// project after it, else the project; a working session's lane slot,
    /// -1 for none, and what its lane says it's doing. The work stream's
    /// lanes are sent while it's open too.
    func testARowOnTheWire() throws {
        let rig = CoreRig(workStream: true)
        rig.send(.turnStart, session: "s1", project: "landing")
        rig.send(.activity, session: "s1", project: "landing", tool: "Grep")
        XCTAssertTrue(rig.state.jsonLine.contains(#""calls""#))
        rig.pipeline.drawer(open: true, at: rig.now)
        let row = try XCTUnwrap(rig.state.list?.first)
        XCTAssertEqual(row.slot, 0)
        XCTAssertEqual(row.doing, rig.core.stream.lanes.values.first?.shown(at: rig.now))
        XCTAssertFalse(row.doing.isEmpty)
        XCTAssertTrue(rig.state.jsonLine.contains(#""list":[[\#(row.id),"w",0,"claude","landing","","\#(row.doing)"]]"#), rig.state.jsonLine)
        XCTAssertTrue(rig.state.jsonLine.contains(#""calls""#))
        rig.send(.turnEnd, session: "s1", project: "landing")
        XCTAssertEqual(rig.state.list?.first?.doing, "", "resting: no doing")
        let named = BoardState.Row(id: 9, status: "i", agent: "codex", title: "Hero copy", project: "landing")
        var snapshot = BoardState(doing: "idle", mood: "calm", attn: nil, working: 0, vol: 0, list: [named], unlisted: 2)
        XCTAssertEqual(snapshot.jsonLine,
                       #"{"t":"state","base":"idle","mood":"calm","busy":0,"vol":0,"list":[[9,"i",-1,"codex","Hero copy","landing"]],"unlisted":2}"#)
        snapshot.list = nil
        XCTAssertFalse(snapshot.jsonLine.contains("unlisted\":2,"))
    }

    /// The state sends six rows at most (`maxRows`, the board's screenful
    /// and the row peeking under it), and says how many more there are
    /// (`unlisted`). Long names are cut shorter (`rowCuts`), and the pips'
    /// names left out, so most fit the board's line (`Wire.maxLine`) with a
    /// request showing; however
    /// long and however escaped they are, the line fits, dropping rows to
    /// `unlisted` only once the shortest cut won't do.
    func testTheRowsFitTheBoard() throws {
        let long = CoreRig(workStream: true)
        for i in 1...7 { long.send(.turnStart, session: "l\(i)", project: "a-project-whose-name-runs-long-\(i)") }
        long.send(.needsYou, session: "l1", project: "a-project-whose-name-runs-long-1", tool: "Bash")
        long.pipeline.drawer(open: true, at: long.now)
        // The pips and their numbers share the line now: the pips' names
        // go first, then rows, which the board scrolls to.
        XCTAssertGreaterThanOrEqual(long.state.list?.count ?? 0, 4, long.state.jsonLine)
        XCTAssertEqual((long.state.list?.count ?? 0) + long.state.unlisted, 7)
        XCTAssertEqual(long.state.pipNames.filter { !$0.isEmpty }, [], "the names went before a row")
        XCTAssertTrue(long.state.fits, "\(long.state.jsonLine.utf8.count) \(long.state.jsonLine)")
        XCTAssertEqual(Core.rowCuts.first?.title, BoardState.maxTitleBytes)
        XCTAssertEqual(Core.rowCuts.last?.project, 0)

        // Ten threads with real names, four asking, all in one folder: every
        // row comes, what needs you first.
        let crew = CoreRig(workStream: true)
        crew.core.lastRow = 863_386_932  // as long as the app's
        let names = ["Checkout overflow fix", "Rewrite the README", "Paginate the orders API", "Terraform the staging box", "Speed up search index",
                     "Fix flaky login test", "Onboarding copy pass", "Move emails to Postmark", "Dark mode for settings", "Weekly metrics report"]
        for (i, name) in names.enumerated() {
            var e = crew.event(.turnStart, session: "t\(i)", project: "buddygotchi")
            e.data["name"] = .string(name)
            crew.send(e)
            crew.send(.activity, session: "t\(i)", project: "buddygotchi", tool: "Edit", id: "e\(i)")
            if (4...7).contains(i) { crew.send(.needsYou, session: "t\(i)", project: "buddygotchi", tool: "Bash") }
        }
        crew.pipeline.drawer(open: true, at: crew.now)
        XCTAssertEqual(crew.state.list?.count, BoardState.maxRows, crew.state.jsonLine)
        XCTAssertEqual(crew.state.list?.prefix(4).map(\.status), ["n", "n", "n", "n"])

        let rig = CoreRig(workStream: true)
        for i in 1...6 { rig.send(.turnStart, session: "s\(i)", project: "p\(i)") }
        rig.pipeline.drawer(open: true, at: rig.now)
        XCTAssertEqual(BoardState.maxRows, 6)
        XCTAssertEqual(rig.state.list?.count, 6)
        XCTAssertEqual(rig.state.unlisted, 0)
        rig.send(.turnStart, session: "s7", project: "p7")
        XCTAssertEqual(rig.state.list?.count, 6)
        XCTAssertEqual(rig.state.unlisted, 1)
        let quotes = String(repeating: "\"", count: 60)
        for i in 1...6 { rig.send(.turnStart, .codex, session: "q\(i)", project: quotes + "\(i)") }
        rig.send(.needsYou, .codex, session: "q1", project: quotes + "1", tool: "Bash")
        let state = rig.state
        XCTAssertTrue(state.fits, "\(state.jsonLine.utf8.count)")
        XCTAssertTrue(state.jsonLine.utf8.count < Wire.maxLine)
        XCTAssertEqual((state.list?.count ?? 0) + state.unlisted, 13)
        for row in state.list ?? [] {
            XCTAssertTrue(row.title.utf8.count <= BoardState.maxTitleBytes)
            XCTAssertTrue(row.project.utf8.count <= BoardState.maxProjectBytes)
        }
    }

    /// The board asks for the rows from where it has scrolled to (`from`):
    /// the state lists them from there, `skip` saying how many come before,
    /// or from as near it as still fills `maxRows`, near the end. Asked
    /// again or shut and opened, from the top.
    func testTheRowsComeFromWhereTheBoardScrolled() throws {
        let rig = CoreRig()
        for i in 1...12 { rig.send(.turnStart, session: "s\(i)", project: "p\(i)") }
        rig.pipeline.drawer(open: true, at: rig.now)
        let top = try XCTUnwrap(rig.state.list).map(\.id)
        XCTAssertEqual(rig.state.skip, 0)
        XCTAssertEqual(rig.state.unlisted, 6)
        XCTAssertFalse(rig.state.jsonLine.contains(#""skip""#))
        rig.pipeline.drawer(open: true, from: 3, at: rig.now)
        let window = try XCTUnwrap(rig.state.list).map(\.id)
        XCTAssertEqual([rig.state.skip, window.count, rig.state.unlisted], [3, 6, 3])
        XCTAssertEqual(Array(window.prefix(3)), Array(top.suffix(3)))
        XCTAssertTrue(rig.state.jsonLine.contains(#"]],"skip":3,"unlisted":3}"#), rig.state.jsonLine)
        rig.pipeline.drawer(open: true, from: 10, at: rig.now)
        XCTAssertEqual([rig.state.skip, rig.state.list?.count ?? 0, rig.state.unlisted], [6, 6, 0])
        rig.pipeline.drawer(open: false, at: rig.now)
        rig.pipeline.drawer(open: true, at: rig.now)
        XCTAssertEqual(rig.state.skip, 0)
    }

    /// Every agent can be reached in the list, however few rows the line
    /// carries: with 8 or 20 agents whose names fill a line with 3 or 4
    /// rows, the board scrolled to any row (`from`) gets that row and as
    /// many after it as the line carries, the 8th asking.
    func testEveryAgentCanBeReachedInTheList() throws {
        for count in [8, 20] {
            let rig = CoreRig(workStream: true)
            for i in 1...count {
                rig.send(.turnStart, session: "l\(i)", project: "a-project-whose-name-runs-long-\(i)")
            }
            rig.send(.needsYou, session: "l8", project: "a-project-whose-name-runs-long-8", tool: "Bash")
            for from in 0..<count {
                rig.pipeline.drawer(open: true, from: from, at: rig.now)
                let state = rig.state, rows = state.list?.count ?? 0
                XCTAssertTrue(state.fits)
                XCTAssertEqual(state.skip + rows + state.unlisted, count, "\(count) agents, from \(from)")
                XCTAssertTrue(state.skip <= from && from < state.skip + rows,
                              "\(count) agents: row \(from) never comes (skip \(state.skip), \(rows) rows)")
                XCTAssertTrue(state.skip + rows == count || state.skip == from, "\(count) agents, from \(from): the rows after it")
            }
        }
    }

    /// Scrolled to its end, the list has all six cells it shows, with ten or
    /// twenty agents at work in ordinary folders, two of them asking.
    func testTheEndOfTheListHasNoHoles() throws {
        for count in [8, 10, 20] {
            let rig = CoreRig(workStream: true)
            for i in 1...count {
                rig.send(.turnStart, session: "s\(i)", project: "buddygotchi-\(i)")
                rig.send(.activity, session: "s\(i)", project: "buddygotchi-\(i)", tool: "Edit")
            }
            if count == 20 { for i in [3, 9] { rig.send(.needsYou, session: "s\(i)", project: "buddygotchi-\(i)", tool: "Bash") } }
            rig.pipeline.drawer(open: true, from: count - 6, at: rig.now)
            let state = rig.state
            XCTAssertTrue(state.fits)
            XCTAssertEqual([state.skip, state.list?.count ?? 0, state.unlisted], [count - 6, 6, 0], "\(count) agents: \(state.jsonLine.utf8.count) \(state.jsonLine)")
        }
    }

    /// Names that start the same are cut in the middle, in the list and the row.
    func testNamesThatStartTheSameAreToldApart() throws {
        let rig = CoreRig(workStream: true)
        for p in ["buddygotchi-api", "buddygotchi-web", "landing"] { rig.send(.turnStart, session: p, project: p) }
        XCTAssertEqual(Set(rig.state.pipNames.filter { !$0.isEmpty }).count, 2)
        XCTAssertEqual(Core.apart("buddygotchi-api", among: ["buddygotchi-web"], columns: 9, max: 12), "buddy…api")
        XCTAssertNil(Core.apart("buddygotchi-api", among: ["landing"], columns: 9, max: 12))
        XCTAssertNil(Core.apart("buddygotchi-api", among: ["buddygotchi-api"], columns: 9, max: 12), "one project, two agents")
        rig.pipeline.drawer(open: true, at: rig.now)
        XCTAssertEqual(rig.state.list?.map(\.title), ["buddygotchi-api", "buddygotchi-web", "landing"], "a cell has room for them whole")
    }

    /// The board's `open`: the row it asks for from, 0 for none.
    func testTheOpenOnTheWire() {
        func from(_ line: String) -> Int? {
            guard case .event(let ev) = Wire.decode(line) else { return nil }
            return BoopDevice.rows(from: ev)
        }
        XCTAssertEqual(from(#"{"t":"ev","kind":"drawer","did":"open","data":{"from":7}}"#), 7)
        XCTAssertEqual(from(#"{"t":"ev","kind":"drawer","did":"open"}"#), 0)
        XCTAssertEqual(from(#"{"t":"ev","kind":"drawer","did":"open","data":{"from":-2}}"#), 0)
    }

    /// A picked row opens its session's thread, recorded as `open_thread`
    /// by the drawer; a number no session has opens nothing. Numbers are
    /// kept while their sessions are, and count up from where the launch's
    /// requests do.
    func testAPickedRowOpensItsThread() throws {
        let rig = CoreRig()
        three(rig)
        rig.pipeline.drawer(open: true, at: rig.now)
        let list = try XCTUnwrap(rig.state.list)
        let codex = try XCTUnwrap(list.first { $0.agent == "codex" })
        let fx = rig.note(Fx(rig.pipeline.pick(row: codex.id, at: rig.now)))
        let opened = fx.effects.compactMap { if case .open(let thread) = $0 { thread } else { nil } }
        XCTAssertEqual(opened.map(\.agent), ["codex"])
        XCTAssertEqual(opened.first?.session, "s2")
        let did = try XCTUnwrap(rig.pipeline.transcript.events.last { $0.isAction && $0.actionName == Core.openThread })
        XCTAssertEqual(did["by"]?.string, Core.drawerPick)
        XCTAssertEqual(rig.state.list?.map(\.id), list.map(\.id), "the same numbers")
        let none = rig.note(Fx(rig.pipeline.pick(row: 1_999_999_999, at: rig.now)))
        XCTAssertFalse(none.effects.contains { if case .open = $0 { true } else { false } })
    }

    /// The board's `pick`: its row's number, a request's size, or none.
    func testThePickOnTheWire() {
        func pick(_ line: String) -> Int? {
            guard case .event(let ev) = Wire.decode(line) else { return nil }
            return BoopDevice.row(picked: ev)
        }
        XCTAssertEqual(pick(#"{"t":"ev","kind":"drawer","did":"pick","data":{"id":12}}"#), 12)
        XCTAssertNil(pick(#"{"t":"ev","kind":"drawer","did":"pick"}"#))
        XCTAssertNil(pick(#"{"t":"ev","kind":"drawer","did":"pick","data":{"id":0}}"#))
        XCTAssertNil(pick(#"{"t":"ev","kind":"drawer","did":"pick","data":{"id":4294967296}}"#))
    }

    /// The worst a line holds. A request on the board's screen sends no
    /// calls, act, to-do or card, so the worst is either a request with
    /// six pips, or a request in the row (`attnInRow`, its `attn` left out)
    /// with four lanes' calls, an act, a to-do, six pips with long names
    /// that need escapes and big numbers, and a card with its small line.
    /// It fits by cutting, in order, the names of the pips past the
    /// fourth, the request's words shorter, then the card's small line, the card, every name, and last
    /// the lanes' words but the watched one's (`fitTheLine`).
    func testTheWorstLineFits() throws {
        let quotes = String(repeating: "\"", count: Core.maxLabelBytes), plain = String(repeating: "p", count: Core.maxLabelBytes)
        func pips(_ s: inout BoardState, kind: Character, name: String) {
            s.pips = (0..<6).map { BoardState.Pip(kind: kind, slot: $0 % 4) }
            s.watch = 4
            s.watchName = String(repeating: "n", count: Core.maxWatchNameBytes)
            s.pipNames = (0..<6).map { $0 == 4 ? "" : name }
            s.pipIds = (0..<6).map { 2_000_000_000 + $0 }
            s.everyAgent = 20
        }
        let attn = BoardState.Attention(agent: "codex", project: String(repeating: "x", count: BoardState.maxSignBytes),
                                           name: String(repeating: "y", count: BoardState.maxSignBytes), more: 3,
                                           id: 2_000_000_000, kind: .question)
        // A request on the screen, with a project and a thread's name as
        // long as most: everything fits, nothing cut.
        var usual = attn
        usual.project = "buddygotchi-firmware"
        usual.name = "Fix the drawer's scroll on the AMOLED"
        var asking = BoardState(doing: "working", mood: "focused", attn: usual, working: 6, idle: 2, helpers: 3, vol: 3,
                                   color: 7, when: ["night", "busy"])
        pips(&asking, kind: "q", name: plain)
        let whole = asking
        asking.fitTheLine()
        XCTAssertEqual(asking, whole, "\(whole.jsonLine.utf8.count) \(whole.jsonLine)")
        // Both as long as they can be, or names all escapes: names go.
        for (request, name) in [(attn, plain), (usual, quotes)] {
            asking.attn = request
            pips(&asking, kind: "q", name: name)
            asking.fitTheLine()
            XCTAssertTrue(asking.fits)
            XCTAssertEqual(asking.pipNames.dropFirst(BoardState.namedPips), ["", ""])
            if name == plain {
                XCTAssertEqual(asking.pipNames.prefix(BoardState.namedPips).filter(\.isEmpty).count, 0,
                               "the first four keep theirs, the request's words cut shorter: \(asking.jsonLine)")
            }
            XCTAssertLessThanOrEqual(asking.attn?.project.utf8.count ?? 99, BoardState.maxNameBytes)
            print("a request and six pips, cut to \(asking.jsonLine.utf8.count) bytes: \(asking.pipNames)")
        }
        print("a usual request and six pips: \(whole.jsonLine.utf8.count) bytes")

        // A request in the row, the front agent's work on the line.
        var s = BoardState(doing: "working", activity: "typing", mood: "focused", attn: attn,
                              working: 6, idle: 2, helpers: 3, vol: 3, color: 7, when: ["night", "busy"],
                              todo: .init(done: 3, total: 7),
                              calls: (0..<4).map { .init(slot: $0, count: 999, word: String(repeating: "w", count: WorkStream.maxDoingBytes)) })
        s.attnInRow = true
        s.workAct = .init(kind: "tests", words: "running the tests")
        pips(&s, kind: "w", name: plain)
        s.card = .init(slot: 2, agent: "claude", result: true, text: String(repeating: "c", count: BoardState.maxSignBytes),
                       small: String(repeating: "s", count: BoardState.maxSignBytes), over: false, index: 2, count: 3)
        let before = s.jsonLine.utf8.count
        XCTAssertFalse(s.fits, "\(before)")
        s.fitTheLine()
        XCTAssertTrue(s.fits, "\(s.jsonLine.utf8.count) \(s.jsonLine)")
        XCTAssertNil(s.card, "the card went, its small line first")
        XCTAssertEqual(s.pipNames, ["", "", "", "", "", ""], "then every name")
        XCTAssertEqual(s.calls.count, 4, "the calls stay")
        XCTAssertEqual(s.calls.first?.word.utf8.count, 24, "the watched lane's word whole")
        XCTAssertTrue(s.calls.dropFirst().allSatisfy { $0.word.utf8.count >= BoardState.shortWordBytes }, "the others shorter at most")
        XCTAssertEqual(s.pips.count, 6, "and the pips")
        XCTAssertNotNil(s.todo)
        XCTAssertNotNil(s.workAct)
        print("worst line: \(before) bytes, cut to \(s.jsonLine.utf8.count), card \(s.card == nil ? "cut" : s.card?.small == nil ? "small cut" : "kept")")

        // More than a day ever sends at once: every tag, the pointer, an
        // energy, a long act, on top of the above. It still goes, the
        // act, the list and the other lanes given up for it at the last.
        var most = BoardState(doing: "working", activity: "chat_wondering", mood: "affectionate", attn: attn,
                                 working: 16, idle: 12, helpers: 13, vol: 10, color: 7,
                                 when: ["night", "busy", "late", "long", "weekend", "music", "typing", "scrolling"],
                                 todo: .init(done: 112, total: 115),
                                 calls: (0..<4).map { .init(slot: $0, count: 99_999, word: String(repeating: "\"", count: WorkStream.maxDoingBytes)) })
        most.attnInRow = true
        most.workAct = .init(kind: "tests", words: String(repeating: "\"", count: 40), result: "f")
        most.energy = "bright"
        most.buddy = String(repeating: "b", count: 24)
        most.pointer = whole.pointer ?? most.pointer
        pips(&most, kind: "w", name: quotes)
        XCTAssertFalse(most.fits)
        most.fitTheLine()
        XCTAssertTrue(most.fits, "\(most.jsonLine.utf8.count) \(most.jsonLine)")
        XCTAssertEqual(most.pips.count, 6, "the pips stay")
        XCTAssertFalse(most.jsonLine.contains("pipn"), "no empty names are sent")
        XCTAssertTrue(most.calls.allSatisfy { $0.slot == most.pips[4].slot }, "only the front agent's lane is left: \(most.calls)")
        print("the most: cut to \(most.jsonLine.utf8.count) bytes")
    }

    /// The worst `state` the Mac makes, with 4, 6, 8 and 20 agents at work,
    /// long CJK names, each in a lane, a to-do list, a work act, a show
    /// with the longest headline and its picture's blob (`b`, which the
    /// runtime adds after the fit), or the drawer open: every line is
    /// under the board's limit, so every one is sent (lane 10's K1).
    func testEveryLineFitsWithManyAgents() throws {
        let cjk = "東京の決済キュー移行と請求書の再設計プロジェクト"
        for n in [4, 6, 8, 20] {
            let rig = CoreRig(workStream: true)
            for i in 0..<n {
                rig.send(.turnStart, session: "s\(i)", project: "\(cjk)\(i)")
                var edit = rig.event(.activity, session: "s\(i)", project: "\(cjk)\(i)", tool: "Edit", id: "e\(i)")
                edit.data["glimpse"] = .string("決済キュー移行アダプタ\(i).swift")
                edit.data["lines_added"] = 99_999
                rig.send(edit)
            }
            rig.send(.activity, session: "s0", project: "\(cjk)0", tool: "Bash", topic: "tests", id: "t")
            rig.now += 2 * 60_000
            func check(_ what: String, _ fields: JSONObject) {
                let line = Wire.state(fields)
                XCTAssertLessThan(line.utf8.count, Wire.maxLine, "\(n) agents, \(what): \(line.utf8.count) \(line)")
            }
            var s = rig.core.snapshot(at: rig.now)
            s.todo = .init(done: 112, total: 115)
            s.show = .init(id: 2_000_000_000, headline: String(repeating: "見", count: 36), slot: 3, agent: "claude")
            s.fitTheLine()
            // The picture's blob, as `ShowBlobs.fields` adds it once it's there.
            var fields = s.fields
            if case .object(var show)? = fields["show"] {
                show["b"] = .int(Int(Wire.maxId))
                fields["show"] = .object(show)
            }
            check("a show with its picture", fields)
            XCTAssertNotNil(s.show, "\(n) agents: the show stays, names go first")
            rig.core.drawer(open: true, at: rig.now)
            check("the drawer open", rig.core.snapshot(at: rig.now).fields)
        }
    }

    /// The popover's rows: since when each has waited, worked or rested,
    /// and what a working one is doing, its lane and to-dos.
    func testThePopoversRowsSayWhatEachIsDoing() throws {
        let rig = CoreRig(workStream: true)
        rig.send(.turnStart, session: "s1", project: "landing")
        rig.wait(5000)
        rig.send(.activity, session: "s1", project: "landing", tool: "Grep")
        let row = try XCTUnwrap(rig.core.sessionList(at: rig.now).first)
        XCTAssertEqual(row.status, .working)
        XCTAssertEqual(row.word, "searching")
        XCTAssertEqual(row.slot, 0)
        let since = try XCTUnwrap(row.since)
        let worked = Date(timeIntervalSince1970: Double(rig.core.wall(rig.now)) / 1000).timeIntervalSince(since)
        XCTAssertTrue(abs(worked - 5) < 0.01, "\(worked)")
        rig.send(.turnEnd, session: "s1", project: "landing")
        let idle = try XCTUnwrap(rig.core.sessionList(at: rig.now).first)
        XCTAssertEqual(idle.status, .idle)
        XCTAssertNil(idle.word)
        XCTAssertNotNil(idle.since)
    }
}
