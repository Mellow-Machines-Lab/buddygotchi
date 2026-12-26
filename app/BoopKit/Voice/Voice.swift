import Foundation

/// Boop's voice: the recorded takes the board has, by what they say and
/// by id. Which moods a take plays in is the pack's table's to say. What
/// to say at a moment is found by `RecordingSearch`, from each take's
/// label (`LabelledRecording`).
public enum Voice {
    /// A big pack has many sentence rows. Looking up each possible aside
    /// should read only the recordings of that sentence, in table order.
    private struct Index {
        var parts: [Recording.Part: [String: [Recording]]] = [:]
        var byID: [String: Recording] = [:]

        init(_ pack: CharacterPack) {
            for take in Recording.all(in: pack) {
                parts[take.part, default: [:]][take.meaning, default: []].append(take)
                byID[take.id] = take
            }
        }
    }

    private static let indexes = PackCache<Index>()

    private static func index(_ pack: CharacterPack) -> Index {
        indexes.get(pack.directory) { _ in Index(pack) }
    }

    static func recordings(_ part: Recording.Part, meaning: String, in pack: CharacterPack) -> [Recording] {
        index(pack).parts[part]?[meaning] ?? []
    }

    /// Only the text and recording of a replayed take matter. A word may
    /// have more than one meaning in the table.
    static func recorded(_ id: String, in pack: CharacterPack) -> Recording? {
        index(pack).byID[id]
    }

    /// The older borrowed words and the new cross-language takes share
    /// a rest, including across desks and when a sound leads a word.
    static func borrowed(_ id: String) -> Bool {
        id.hasPrefix("borrowed.") || id.contains(".globe.") || id.hasPrefix("word.talk-bye.ciao__")
    }

    /// The pause between a `say`'s two takes, in milliseconds, as the board
    /// plays it (firmware `kJoinGapMs`), and the longest `say` of two, the
    /// gap included.
    public static let joinGapMs = 180, maxSayMs = 2800
}
