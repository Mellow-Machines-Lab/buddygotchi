import Foundation

/// One way to draw a scene (`SceneBook`): the pack's
/// `scenes/<scene>/<variant>.json`, Boop and a few props on tracks of time.
/// It becomes the script the board plays (the gel's
/// render/gel/show_scene.h, which has the form of it), sent as a blob, so a
/// new variant needs no new firmware. characters/CHARACTER.md has how to
/// write one.
public struct SceneArt: @unchecked Sendable {
    public let scene: String, name: String
    /// The facts it's for: a `texts`' count, or a word one is.
    let when: [String: Any]
    let json: [String: Any]

    public struct Problem: Error, CustomStringConvertible {
        public let description: String
        public init(_ words: String) { description = words }
    }

    /// The AMOLED's pixels, which the art is laid out on: a prop stays under
    /// the headline and over the lane.
    public static let top = 78.0, floor = 328.0, width = 502.0

    init(scene: String, name: String, json: [String: Any]) {
        (self.scene, self.name, self.json) = (scene, name, json)
        when = json["when"] as? [String: Any] ?? [:]
    }

    /// The pack's art for `scene`, by name; none in a pack with no scenes.
    public static func all(_ scene: String, in pack: CharacterPack) -> [SceneArt] {
        let folder = pack.directory.appendingPathComponent("scenes/\(scene)")
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }.compactMap { url in
            guard let data = try? Data(contentsOf: url), let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { return nil }
            return SceneArt(scene: scene, name: url.deletingPathExtension().lastPathComponent, json: json)
        }
    }

    /// The script for `pick`: of the variants that fit its facts, a
    /// different one each `turn`. Nil when none does.
    public static func script(_ pick: SceneBook.Pick, turn: Int, pack: CharacterPack) -> Data? {
        let fit = all(pick.scene, in: pack).filter { $0.fits(pick) }
        guard !fit.isEmpty else { return nil }
        return try? fit[abs(turn % fit.count)].script(pick, pack: pack)
    }

    /// Seconds the play lasts.
    public var length: Double { json["length"] as? Double ?? 0 }

    public func fits(_ pick: SceneBook.Pick) -> Bool { Self.holds(when, pick) }

    /// Each fact as `when` says: how many there are for a number, else the
    /// word it is, "" for none.
    private static func holds(_ when: [String: Any], _ pick: SceneBook.Pick) -> Bool {
        when.allSatisfy { fact, want in
            let words = pick.facts[fact] ?? []
            if let count = want as? Int { return words.count == count }
            return want as? String == words.first ?? ""
        }
    }

    // MARK: The script

    enum Item: UInt8 { case boop, box, path, disk, words, rope }
    static let tracks = ["x", "y", "scale", "turn", "alpha", "w", "h", "squash", "lean", "face", "gazeX", "gazeY"]
    static let eases = ["smooth", "steady", "hold", "back", "fall", "slow"]
    /// What each track counts in, of the art's own.
    private static func unit(_ track: String) -> Double {
        switch track {
        case "x", "y", "w", "h": 16
        case "turn": 10
        default: 1000
        }
    }

    public func script(_ pick: SceneBook.Pick, pack: CharacterPack) throws -> Data {
        guard let length = json["length"] as? Double, let items = json["items"] as? [[String: Any]], length > 0 else {
            throw problem("needs `length` and `items`")
        }
        var writer = Writer(art: self, pick: pick, pack: pack)
        for item in items { try writer.add(item, in: [:]) }
        guard writer.count <= 255 else { throw problem("has \(writer.count) items: at most 255") }
        var out = Data("S1".utf8)
        for seconds in [length, json["rest"] as? Double ?? 3] { out.append16(Int(seconds * 1000)) }
        out.append(UInt8(writer.count))
        out.append(writer.out)
        guard out.count <= ShowPicture.mostBytes else { throw problem("is \(out.count) bytes: at most \(ShowPicture.mostBytes)") }
        return out
    }

    func problem(_ words: String) -> Problem { Problem("scenes/\(scene)/\(name).json \(words)") }

    private struct Writer {
        let art: SceneArt, pick: SceneBook.Pick, pack: CharacterPack
        var out = Data(), count = 0

        /// An item, or a group's: its parts take the group's tracks and sit
        /// round its place.
        mutating func add(_ item: [String: Any], in group: [String: Any]) throws {
            guard SceneArt.holds(item["when"] as? [String: Any] ?? [:], pick) else { return }
            if let parts = item["group"] as? [[String: Any]] {
                guard group.isEmpty else { throw art.problem("has a group in a group") }
                for part in parts { try add(part, in: item) }
                return
            }
            let off = group.isEmpty ? (0, 0) : (try number(item["x"] ?? 0), try number(item["y"] ?? 0))
            let from = item.merging(group.filter { SceneArt.tracks.contains($0.key) }) { $1 }
            let line = item["line"] as? Int ?? 0
            let kind: Item, a: Int, b: Int
            var data = Data(), used = ["x", "y", "scale", "alpha"], faces: [String] = []
            if item["boop"] != nil {
                (kind, a, b) = (.boop, 0, 0)
                used += ["squash", "lean", "face", "gazeX", "gazeY"]
                faces = keys(item["face"] ?? "calm").compactMap { $0.value as? String }
                for face in faces {
                    guard pack.isFace(face) else { throw art.problem("shows \(face), which isn't one of the pack's faces") }
                    data.append(contentsOf: Array(face.utf8) + [0])
                }
            } else if let box = item["box"] as? [Any], box.count == 2 {
                (kind, a, b) = (.box, item["round"] as? Int ?? 0, line | (item["foot"] as? Bool == true ? 0x80 : 0))
                data.append16(off.0 * 16)
                data.append16(off.1 * 16)
                used += ["turn"]
            } else if let points = item["path"] as? [[Double]] {
                (kind, a, b) = (.path, line, item["closed"] as? Bool == true ? 1 : 0)
                guard points.count <= 50, points.allSatisfy({ $0.count == 2 }) else { throw art.problem("has a path past 50 points") }
                for p in points {
                    data.append16((p[0] + off.0) * 16)
                    data.append16((p[1] + off.1) * 16)
                }
                used += ["turn"]
            } else if let radius = item["disk"] as? Double {
                (kind, a, b) = (.disk, 0, line)
                for v in [off.0, off.1, radius] { data.append16(v * 16) }
                used += ["turn"]
            } else if let words = item["words"] as? String {
                (kind, a, b) = (.words, item["big"] as? Bool == true ? 1 : 0, ["start": 1, "end": 2][item["from"] as? String ?? ""] ?? 0)
                data.append16(off.0 * 16)
                data.append16(off.1 * 16)
                data.append(contentsOf: Array(filled(words).utf8.prefix(60)))
            } else if let rope = item["rope"] as? [Double], rope.count == 3 {
                (kind, a, b) = (.rope, line, 0)
                for v in rope { data.append16(v * 16) }
            } else {
                throw art.problem("has an item that is none it knows: \(item.keys.sorted())")
            }
            count += 1
            out.append(kind.rawValue)
            out.append16(try ink(item["ink"] as? String ?? "ink"))
            out.append(UInt8(clamping: a))
            out.append(UInt8(clamping: b))
            out.append(UInt8(clamping: data.count))
            out.append(data)
            var laid: [(String, [Key])] = []
            for track in used { if let raw = from[track] { laid.append((track, keys(raw))) } }
            if let box = item["box"] as? [Any] { laid += [("w", keys(box[0])), ("h", keys(box[1]))] }
            out.append(UInt8(laid.count))
            for (track, keys) in laid {
                out.append(UInt8(SceneArt.tracks.firstIndex(of: track)!))
                out.append(UInt8(clamping: keys.count))
                for (i, key) in keys.enumerated() {
                    guard i == 0 || key.at >= keys[i - 1].at else { throw art.problem("has \(track) keys out of order") }
                    guard let ease = SceneArt.eases.firstIndex(of: track == "face" ? "hold" : key.ease) else {
                        throw art.problem("eases by \(key.ease)")
                    }
                    out.append16(key.at * 100)
                    out.append16(track == "face" ? Double(i) : try number(key.value) * SceneArt.unit(track))
                    out.append(UInt8(ease))
                }
            }
        }

        struct Key { var at: Double, value: Any, ease: String }
        /// A track: `[[seconds, value, ease], …]`, or a value that stays.
        func keys(_ raw: Any) -> [Key] {
            guard let list = raw as? [[Any]] else { return [Key(at: 0, value: raw, ease: "hold")] }
            return list.compactMap { k in
                guard k.count >= 2, let at = k[0] as? Double else { return nil }
                return Key(at: at, value: k[1], ease: k.count > 2 ? k[2] as? String ?? "" : "smooth")
            }
        }

        /// A number, or one a fact sets: `{"of": "from", "by": 1.5, "plus": 0}`,
        /// where the largest of the pick's numbers counts as 100.
        func number(_ raw: Any) throws -> Double {
            if let n = (raw as? NSNumber)?.doubleValue { return n }
            guard let o = raw as? [String: Any], let of = o["of"] as? String, let n = pick.number(of) else {
                throw art.problem("has \(raw) for a number")
            }
            let most = pick.facts.keys.compactMap(pick.number).map(abs).max() ?? 1
            return abs(n) / Swift.max(most, 1e-9) * 100 * (o["by"] as? Double ?? 1) + (o["plus"] as? Double ?? 0)
        }

        /// Words with the pick's facts in them: `{to}`, `{choices.0}`.
        func filled(_ words: String) -> String {
            words.replacing(/\{(\w+)(?:\.(\d+))?\}/) { m in
                let all = pick.facts[String(m.1)] ?? [], i = m.2.flatMap { Int($0) } ?? 0
                return all.indices.contains(i) ? all[i] : ""
            }
        }

        /// A colour by name: the show's, the agent's lane's, or the book's.
        func ink(_ name: String) throws -> Int {
            let own = ["ink": 1, "dim": 2, "good": 3, "bad": 4, "gap": 5]
            var rgb: (r: Int, g: Int, b: Int)
            if name == "lane" { return 0xF81F }
            if let i = own[name] {
                rgb = ShowPicture.palette[i]
            } else if let hex = pack.scenes?.inks?[name], hex.count == 7, let n = Int(hex.dropFirst(), radix: 16) {
                rgb = (n >> 16, (n >> 8) & 255, n & 255)
            } else {
                throw art.problem("has no ink \(name)")
            }
            return (rgb.r >> 3) << 11 | (rgb.g >> 2) << 5 | (rgb.b >> 3)
        }
    }
}

private extension Data {
    /// Little endian, held to what 16 bits say, signed or not.
    mutating func append16(_ value: Int) {
        let v = UInt16(truncatingIfNeeded: Swift.max(-32768, Swift.min(65535, value)))
        append(contentsOf: [UInt8(v & 255), UInt8(v >> 8)])
    }
    mutating func append16(_ value: Double) { append16(Int(value.rounded())) }
}
