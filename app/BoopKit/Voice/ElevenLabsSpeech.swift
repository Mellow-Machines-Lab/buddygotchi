import Foundation

/// ElevenLabs for the speech slot: the service the recorded voice was made
/// with (`characters/boop/tools/voicegen/record.py`), so a live line sounds
/// like a recorded one.
struct ElevenLabsSpeech: SpeechModel {
    let key: @Sendable () -> String?
    let session: URLSession

    /// The service and its model: `elevenlabs/eleven_v4`.
    private func id(as voice: VoiceCard) -> String { "\(voice.service)/\(voice.model)" }

    func speak(_ line: SpokenLine, as voice: VoiceCard) async throws -> Sound {
        guard let key = key(), !key.isEmpty, let request = Self.request(line, as: voice, key: key) else { throw SpeechRefusal.noKey }
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw Self.refusal(status: status, body: data) }
        return Sound(audio: data, by: id(as: voice))
    }

    /// The request for `line`: the feeling leads the script as a tag, as
    /// the recorded voice's scripts do (`[happy] Done!`).
    static func request(_ line: SpokenLine, as voice: VoiceCard, key: String) -> URLRequest? {
        guard let url = URL(string: "https://api.elevenlabs.io/v1/text-to-speech/\(voice.voice)?output_format=mp3_44100_128") else { return nil }
        var r = URLRequest(url: url, timeoutInterval: LiveSpeaker.deadline)
        r.httpMethod = "POST"
        r.setValue(key, forHTTPHeaderField: "xi-api-key")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let tag = line.feeling.isEmpty ? "" : "[\(line.feeling.replacingOccurrences(of: "_", with: " "))] "
        let body: [String: Any] = ["text": tag + line.words, "model_id": voice.model, "seed": 42]
        r.httpBody = try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        return r
    }

    /// Why it said no, from its status and body: it answers 401 both for a
    /// wrong key and for no credits left, and only the body's
    /// `detail.status` tells them apart.
    static func refusal(status: Int, body: Data) -> SpeechRefusal {
        let detail = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
        let inner = detail?["detail"] as? [String: Any]
        let code = (inner?["status"] as? String) ?? (inner?["code"] as? String) ?? ""
        switch (status, code) {
        case (_, "quota_exceeded"), (402, _): return .outOfCredits
        case (401, _), (403, _): return .badKey
        default: return .other(status)
        }
    }
}
