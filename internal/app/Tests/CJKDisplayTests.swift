import AgentHooks
import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

final class CJKDisplayTests: XCTestCase {
    func testThreadNamesReachTheDrawerAttentionAndFinish() throws {
        for title in ["登录测试", "日本語のバグ", "배송 확인"] {
            let rig = CoreRig()
            let hook = HookLine(agent: "claude", hook: "PermissionRequest", session: "s",
                                cwd: "/rig/项目", tool: "Bash", name: title, ts: rig.now)
            let line = try XCTUnwrap(HookLine.decode(hook.encoded()))
            rig.send(try XCTUnwrap(Adapter.event(from: line)))
            XCTAssertEqual(rig.state.attn?.name, title)
            XCTAssertEqual(rig.state.attn?.project, "项目")
            rig.pipeline.drawer(open: true, at: rig.now)
            XCTAssertEqual(rig.state.list?.first?.title, title)
            XCTAssertTrue(rig.state.fits)

            let log = rig.pipeline.transcript.view(now: rig.now)
            let who = try XCTUnwrap(rig.view.who(about: SessionFold.key(.claude, "s"), log))
            XCTAssertEqual(Moment.Who(agent: who.agent, thread: who.thread).thread, title)
        }
    }

    func testWideAndHalfwidthSignsFitInColumnsAndBytes() {
        let nine = String(repeating: "测", count: 9)
        let twelve = String(repeating: "ｱ", count: 12)
        let lines = TaggedLine.parse("- {words}")
        func signs(_ phrase: String) -> [String] {
            Signs.offered(lines, reading: PromptReading(length: .words, phrases: [phrase]), calendar: [])
        }
        XCTAssertEqual(signs(nine), [nine])
        XCTAssertEqual(signs(nine + "!"), [], "nineteen columns")
        XCTAssertEqual(signs(twelve), [twelve])
        XCTAssertEqual(signs(twelve + "!"), [], "thirty-seven bytes")
        XCTAssertEqual(signs("配送OK！"), ["配送OK！"])
        XCTAssertEqual(Signs.phrases(of: "完了。확인！", name: "Boop"), ["完了 확인", "完了", "확인"])
        XCTAssertEqual(Signs.drawn("か\u{3099}가")?.utf8.count, 6, "both glyphs precomposed")
        XCTAssertTrue(Asides.fits(String(repeating: "한", count: 13)))
        XCTAssertFalse(Asides.fits(String(repeating: "한", count: 14)))
        XCTAssertFalse(NoteRules.signIsValid("배송 확인"), "remembered lines keep their own checks")
    }

    func testOnlyTheBoardCopyOfACardIsCutToItsFields() throws {
        let rig = CoreRig()
        rig.send(.turnStart)
        let headline = String(repeating: "验", count: 13)
        let detail = String(repeating: "한", count: 15)
        let result = try XCTUnwrap(Card.make(.result, ["headline": headline, "detail": detail]))
        rig.pipeline.card(result, process: nil, at: rig.now)
        rig.send(.turnEnd)
        XCTAssertEqual(rig.state.card?.text, String(headline.prefix(11)) + "..")
        XCTAssertEqual(rig.state.card?.small, String(detail.prefix(13)) + "..")
        XCTAssertEqual(rig.core.cards.focus.flatMap { rig.core.cards.shown($0, at: rig.now) }.map { [$0.text, $0.small] }, [headline, detail])
        XCTAssertTrue(rig.state.fits)
        let half = String(repeating: "ｱ", count: 16)
        let clipped = StateSnapshot.clip(half, marked: true, max: StateSnapshot.maxSignBytes, columns: Card.detailMost)
        XCTAssertEqual(clipped, String(half.prefix(15)) + "..")
        XCTAssertEqual(clipped.utf8.count, 47)
    }

    func testWorkWordsUseNFCAndKeepWholeGlyphs() {
        var call = AgentEvent(agent: .codex, kind: .tool, phase: .start, hook: "PreToolUse",
                              session: "s", at: 1, tool: "Read")
        call.glimpse = "보고서.txt".decomposedStringWithCanonicalMapping
        let doing = WorkStream.doing(call, program: nil)
        XCTAssertEqual(Array(doing.utf8), Array("reading 보고서.txt".utf8))
        call.glimpse = "检查用户登录状态.txt"
        XCTAssertEqual(WorkStream.doing(call, program: nil), "reading 检查用户登")
        let title = String(repeating: "あ", count: 20)
        let finish = Moment.Who(agent: "codex", thread: title)
        XCTAssertEqual(finish.thread, String(title.prefix(16)) + "..")
        XCTAssertEqual(finish.thread.utf8.count, StateSnapshot.maxThreadBytes)
    }
}
