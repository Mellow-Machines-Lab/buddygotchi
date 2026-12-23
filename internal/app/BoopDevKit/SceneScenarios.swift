import BoopKit
import Foundation
import LinkKit

/// The simulator's scenarios for a pack's scenes, a file a variant: each of
/// the scene's `examples` that it fits, acted out from its start. A new
/// variant's scenario is made, never written: `boopdev scenes`.
public enum SceneScenarios {
    /// `name` is the scenario's: `scene-<scene>-<variant>`. With `shots`,
    /// that many evenly over the play, none pinned, to look at how it moves.
    public static func all(_ pack: CharacterPack, shots: Int? = nil) throws -> [(name: String, text: String)] {
        guard let book = pack.scenes else { return [] }
        return try book.scenes.flatMap { scene in
            try SceneArt.all(scene.id, in: pack).map { art in
                ("scene-\(scene.id)-\(art.name)", try scenario(art, scene: scene, book: book, pack: pack, shots: shots))
            }
        }
    }

    static func scenario(_ art: SceneArt, scene: SceneBook.Scene, book: SceneBook, pack: CharacterPack, shots: Int?) throws -> String {
        var lines = ["// Made by `boopdev scenes` from scenes/\(scene.id)/\(art.name).json: edit that."]
        // Pinned: how its first two examples end.
        let fitting = try scene.examples.enumerated().map { n, example in
            let made = Show.make(example.show(scene.id), book: book)
            guard let show = made.show, let pick = show.scene else {
                throw SceneArt.Problem("\(scene.id)'s example \(n) \(made.problems.joined(separator: "; "))")
            }
            return (n: n, show: show, pick: pick)
        }.filter { art.fits($0.pick) }
        guard !fitting.isEmpty else { throw SceneArt.Problem("scenes/\(scene.id)/\(art.name).json fits none of the scene's examples") }
        for (turn, (n, show, pick)) in fitting.enumerated() {
            let script = try art.script(pick, pack: pack), id = n + 1
            lines += [#"{"t":"dbg.reset"}"#, #"{"clock":0}"#]
            let size = 256, parts = (script.count + size - 1) / size
            for part in 0..<parts {
                let data = script.subdata(in: part * size..<min(script.count, (part + 1) * size))
                lines.append(Wire.blob(id: id, part: part, of: parts, size: part == 0 ? script.count : nil, data: data))
            }
            var field: JSONObject = ["i": .int(id), "h": .string(show.headline), "a": .int(0), "g": .string("claude"), "s": .int(id)]
            if let next = show.next { field["n"] = .string(next) }
            let state: JSONObject = ["base": "idle", "mood": "calm", "vol": 0, "busy": 0, "idle": 1,
                                     "when": ["day"], "show": .object(field)]
            lines.append(Wire.state(state))
            let whole = Int(art.length * 1000)
            let at = shots.map { count in (1...count).map { whole * $0 / count } } ?? [whole / 4, whole / 2, whole * 3 / 4, whole]
            for (i, ms) in at.enumerated() {
                let pinned = shots == nil && turn < 2 && i == at.count - 1
                lines += [#"{"clock":\#(ms + 400)}"#, #"{"shot":"\#(id)-\#(i + 1)"\#(pinned ? #","pin":true"# : "")}"#]
            }
        }
        return (lines + [#"{"t":"dbg.reset"}"#]).joined(separator: "\n") + "\n"
    }
}
