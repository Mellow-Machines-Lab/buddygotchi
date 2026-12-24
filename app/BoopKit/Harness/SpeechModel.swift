import Foundation
import MellowHarness

/// A line to say aloud: its words, and the feeling to say them with.
/// All that a speech model gets, beside the voice card.
public struct SpokenLine: Equatable, Sendable {
    public var words: String, feeling: String

    public init(words: String, feeling: String) {
        self.words = words
        self.feeling = feeling
    }
}

/// A line's sound, as the speech model made it: an audio file's bytes.
public struct Sound: Equatable, Sendable {
    public var audio: Data
    /// The speech model that made it (`SpeechModel.id`).
    public var by: String

    public init(audio: Data, by: String) {
        self.audio = audio
        self.by = by
    }
}

/// The speech slot: words in, sound out. A new service is one small adapter.
///
/// Generic: nothing here is Boop's.
public protocol SpeechModel: Sendable {
    /// The service and its model: `elevenlabs/eleven_v4`.
    func id(as voice: VoiceCard) -> String
    /// The line's sound. Throws a `SpeechRefusal` when the service says no.
    func speak(_ line: SpokenLine, as voice: VoiceCard) async throws -> Sound
}

/// How the character sounds, as the pack's `steering/speech/voice-card.json`
/// says it. The pitch and the pace are ours, applied to whatever comes back
/// (`SoundPlayer`), so any service gives the same small, quick voice. The
/// service's key is never here.
public struct VoiceCard: CheckedShape, Equatable {
    public var service: String
    public var model: String
    public var voice: String
    public var pitch: Double
    public var pace: Double

    public static let example = VoiceCard(service: "elevenlabs", model: "eleven_v4", voice: "a-voice-id", pitch: 1.55, pace: 1.15)
    public static let path = "speech/voice-card.json"

    public func check() throws {
        for (name, value) in [("pitch", pitch), ("pace", pace)] where !(0.5...2).contains(value) {
            throw ShapeProblem("\(name): \(value) is not from 0.5 to 2")
        }
    }

    /// The card in the folder `steering`, or what's wrong with it.
    public static func load(steering: URL) throws -> VoiceCard {
        let data = try Data(contentsOf: steering.appendingPathComponent(path))
        guard let json = try? JSONSerialization.jsonObject(with: data), let fields = JSONValue(foundation: json).object else {
            throw ShapeProblem("\(path): not a JSON object")
        }
        do { return try read(fields) } catch { throw ShapeProblem("\(path): \(error)") }
    }
}

/// Why a speech service said no.
public enum SpeechRefusal: Error, Equatable, Sendable {
    case noKey, outOfCredits, badKey, other(Int)
}
