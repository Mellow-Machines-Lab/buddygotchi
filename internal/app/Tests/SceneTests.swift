import Foundation
import LinkKit
import XCTest
@testable import BoopDevKit
@testable import BoopKit

/// The scenes a show may be (`SceneBook`, `SceneArt`). The pack's own files
/// are read here, so a variant or a scene added to it is checked with no
/// test of its own.
final class SceneTests: XCTestCase {
    var pack: CharacterPack { CharacterPack.active }

    /// Every scene is asked for, has an example, and a variant for each.
    func testEveryExampleIsActedOut() throws {
        let book = try XCTUnwrap(pack.scenes)
        XCTAssertTrue((5...7).contains(book.scenes.count), "few enough to choose from: a new look is a variant")
        for scene in book.scenes {
            XCTAssertFalse(scene.examples.isEmpty, scene.id)
            for need in scene.needs + (scene.may ?? []) {
                XCTAssertTrue(["next", "link"].contains(need) || book.facts.contains { $0.id == need }, "\(scene.id) needs \(need)")
            }
            for example in scene.examples {
                let made = Show.make(example.show(scene.id), book: book)
                XCTAssertEqual(made.problems, [], scene.id)
                let pick = try XCTUnwrap(made.show?.scene)
                XCTAssertNotNil(SceneArt.script(pick, turn: 0, pack: pack), "\(scene.id): no variant fits \(pick.facts)")
            }
        }
    }

    /// Every variant's scenario is in the repo as it's drawn now, so the
    /// simulator acts out each one.
    func testEveryVariantIsInTheSimulator() throws {
        let folder = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("characters/boop/tests/scenarios-gel")
        let made = try SceneScenarios.all(pack)
        for (name, text) in made {
            let kept = try? String(contentsOf: folder.appendingPathComponent("\(name).jsonl"), encoding: .utf8)
            XCTAssertTrue(kept == text, "\(name) is out of date: run .build/debug/boopdev scenes")
        }
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasPrefix("scene-") }
        XCTAssertEqual(Set(files), Set(made.map { $0.name + ".jsonl" }), "a scenario with no variant")
    }

    /// What's missing or too long goes back in words an agent can act on.
    func testWhatsWrongIsSaid() throws {
        let book = try XCTUnwrap(pack.scenes)
        func problems(_ args: [String: Any]) -> String {
            Show.make(args.merging(["headline": "h"]) { a, _ in a }, book: book).problems.joined(separator: "; ")
        }
        XCTAssertTrue(problems(["scene": "party"]).contains("one of stuck"))
        XCTAssertTrue(problems(["scene": "stuck"]).contains("needs `next`"))
        XCTAssertTrue(problems(["scene": "your_pick", "choices": ["one"]]).contains("takes 2"))
        XCTAssertTrue(problems(["scene": "your_pick", "choices": ["refactors", "no"]]).contains("at most 8"))
        XCTAssertTrue(problems(["scene": "it_moved", "from": "slow", "to": "3s"]).contains("must hold a number"))
        XCTAssertTrue(problems(["scene": "it_moved", "from": "9s", "to": "3s", "change": "nice"]).contains("better, worse"))
        XCTAssertTrue(problems(["scene": "ready", "link": "rm -rf"]).contains("URL"))
        XCTAssertTrue(problems(["scene": "found_it", "headline": String(repeating: "x", count: 25)]).contains("at most 24"))
        XCTAssertEqual(problems(["scene": "found_it", "gap": "a fact another scene has"]), "")
    }

    func testNumbersInWords() {
        XCTAssertEqual(["$18", "4.2s", "$1.2k", "1,250", "-3%", "3 m"].map { SceneBook.number($0) }, [18, 4.2, 1200, 1250, -3, 3_000_000])
        XCTAssertEqual(SceneBook.number("5 kg"), 5, "a unit that starts like a thousand")
        XCTAssertNil(SceneBook.number("fast"))
    }

    /// The agent's own words fill the art, and each show takes the next
    /// variant that fits.
    func testTheFactsFillTheArt() throws {
        let book = try XCTUnwrap(pack.scenes)
        let pick = try XCTUnwrap(book.pick(["scene": "your_pick", "choices": ["ship", "wait"]]).pick)
        let script = try XCTUnwrap(SceneArt.script(pick, turn: 0, pack: pack))
        for word in ["ship", "wait"] { XCTAssertNotNil(script.range(of: Data(word.utf8)), word) }
        XCTAssertLessThan(script.count, 2048, "a couple of seconds on the link")
        let gaps = SceneArt.all("one_gap", in: pack)
        let one = try XCTUnwrap(book.pick(["scene": "one_gap", "checked": ["sums"], "gap": "tax"]).pick)
        XCTAssertEqual(gaps.filter { $0.fits(one) }.map(\.name), ["hop"])
        // Two that fit: turn about.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("scenes-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.copyItem(at: pack.directory, to: folder)
        try Data(#"{"length":1,"items":[{"boop":true,"x":251,"y":308}]}"#.utf8)
            .write(to: folder.appendingPathComponent("scenes/stuck/another.json"))
        let more = try CharacterPack(directory: folder)
        let stuck = try XCTUnwrap(book.pick(["scene": "stuck", "next": "Sign in"]).pick)
        let turns = (0..<4).map { SceneArt.script(stuck, turn: $0, pack: more) }
        XCTAssertNotEqual(turns[0], turns[1])
        XCTAssertEqual([turns[0], turns[1]], [turns[2], turns[3]])
    }

    /// The tool server reads the scenes from Boop's brief: it has no pack.
    func testTheToolOffersTheScenes() throws {
        let book = try XCTUnwrap(pack.scenes)
        let kept = try JSONDecoder().decode(SceneBook.self, from: JSONEncoder().encode(book))
        XCTAssertEqual(kept, book)
        let tool = CardTool.showTool(scenes: book)
        let words = tool["description"] as? String ?? ""
        for scene in book.scenes { XCTAssertTrue(words.contains(scene.ask), scene.id) }
        let schema = tool["inputSchema"] as? [String: Any], properties = schema?["properties"] as? [String: Any]
        XCTAssertEqual((properties?["scene"] as? [String: Any])?["enum"] as? [String], book.scenes.map(\.id))
        for fact in book.facts { XCTAssertNotNil(properties?[fact.id], fact.id) }
        XCTAssertTrue(JSONSerialization.isValidJSONObject(tool))
        XCTAssertFalse((CardTool.showTool()["description"] as? String ?? "").contains("scene"), "none with no scenes")
    }

    /// A scene goes over the socket, up on the board and into its `state`;
    /// a tap opens its link; the app's own window has none of it.
    func testASceneReachesTheBoard() throws {
        let book = try XCTUnwrap(pack.scenes)
        let show = try XCTUnwrap(Show.make(["headline": "Your page is ready", "scene": "ready", "next": "Tap to open it",
                                            "link": "https://example.com/r"], book: book).show)
        let line = try XCTUnwrap(JSONSerialization.jsonObject(with: CardTool.line(show, process: nil)) as? [String: Any])
        XCTAssertEqual(CardTool.readShow(line)?.show, show)
        let rig = CoreRig()
        rig.send(.turnStart)
        rig.pipeline.show(show, process: nil, at: rig.now)
        rig.send(.turnEnd)
        rig.wait(1000)
        let field = try XCTUnwrap(rig.state.fields["show"]?.object)
        XCTAssertEqual([field["h"]?.string, field["n"]?.string], ["Your page is ready", "Tap to open it"])
        XCTAssertEqual(field["s"]?.int, 0, "a scene, on its way")
        let own = try XCTUnwrap(BoardState.withoutCards(rig.state.jsonLine))
        XCTAssertFalse(own.contains("Your page is ready"))
        XCTAssertNil(BoardState.withoutCards(Wire.blob(id: 1, part: 0, of: 1, size: 1, data: Data([1]))))
        XCTAssertEqual(BoardState.withoutCards(#"{"t":"hb"}"#), #"{"t":"hb"}"#)
        // Nor a live picture in its hands: the plan, the changed files.
        let plan = try XCTUnwrap(BoardState.withoutCards(##"{"t":"state","base":"working","pic":{"k":"p","a":2,"b":5}}"##))
        XCTAssertFalse(plan.contains(##""pic""##))
        XCTAssertTrue(plan.contains(##""working""##))
        let opened = rig.core.tapCard(at: rig.now).contains { if case .openLink("https://example.com/r") = $0 { true } else { false } }
        XCTAssertTrue(opened)
    }

    /// A tap on its x, or a swipe down it, puts away what the board holds
    /// up and opens nothing: a show with its turn's result card, a result,
    /// a live picture for the rest of its turn.
    func testClosingACardPutsItAway() throws {
        func opens(_ fx: [CoreEffect]) -> Bool {
            fx.contains { switch $0 { case .open, .openLink: true; default: false } }
        }
        let book = try XCTUnwrap(pack.scenes)
        let show = try XCTUnwrap(Show.make(["headline": "Your page is ready", "scene": "ready",
                                            "link": "https://example.com/r"], book: book).show)
        let rig = CoreRig()
        rig.send(.turnStart)
        rig.pipeline.card(Card(kind: .result, text: "page built"), process: nil, at: rig.now)
        rig.pipeline.show(show, process: nil, at: rig.now)
        rig.send(.turnEnd)
        rig.wait(1000)
        XCTAssertNotNil(rig.state.fields["show"])
        XCTAssertFalse(opens(rig.core.closeCard(at: rig.now)))
        XCTAssertNil(rig.state.fields["show"])
        XCTAssertNil(rig.state.card, "its result says the same")

        rig.send(.turnStart)
        rig.pipeline.card(Card(kind: .result, text: "page fixed"), process: nil, at: rig.now)
        rig.send(.turnEnd)
        XCTAssertEqual(rig.state.card?.text, "page fixed")
        XCTAssertFalse(opens(rig.core.closeCard(at: rig.now)))
        XCTAssertNil(rig.state.card)
    }
}
