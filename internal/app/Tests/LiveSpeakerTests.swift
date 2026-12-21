import Foundation
import XCTest
@testable import BoopKit

/// Check and speak use the same local stub. Nothing reaches the network,
/// Keychain or speakers, even when the server answers with real audio.
final class LiveSpeakerTests: XCTestCase {
    private final class Stub: URLProtocol, @unchecked Sendable {
        // A tenth of a second of silence. Mono, 8 kHz, 16-bit PCM.
        static let audio = Data([82, 73, 70, 70, 100, 6, 0, 0, 87, 65, 86, 69, 102, 109, 116, 32,
                                 16, 0, 0, 0, 1, 0, 1, 0, 64, 31, 0, 0, 128, 62, 0, 0, 2, 0, 16, 0,
                                 100, 97, 116, 97, 64, 6, 0, 0]) + Data(count: 1600)

        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func stopLoading() {}
        override func startLoading() {
            let url = request.url!
            let code: Int, body: Data
            switch url.lastPathComponent {
            case "ok":
                var bytes = request.httpBody ?? Data()
                if let stream = request.httpBodyStream {
                    stream.open()
                    defer { stream.close() }
                    var buffer = [UInt8](repeating: 0, count: 1024)
                    while stream.hasBytesAvailable {
                        let n = stream.read(&buffer, maxLength: buffer.count)
                        guard n > 0 else { break }
                        bytes.append(buffer, count: n)
                    }
                }
                let json = (try? JSONSerialization.jsonObject(with: bytes)) as? [String: Any]
                let valid = request.httpMethod == "POST" && request.value(forHTTPHeaderField: "xi-api-key") == "fixture"
                    && json?["model_id"] as? String == "test-model" && json?["text"] as? String == "Hi!"
                code = valid ? 200 : 400
                body = Self.audio
            case "quota":
                code = 401
                body = Data(#"{"detail":{"status":"quota_exceeded"}}"#.utf8)
            case "timeout", "offline":
                let failure: URLError.Code = url.lastPathComponent == "timeout" ? .timedOut : .notConnectedToInternet
                client?.urlProtocol(self, didFailWithError: URLError(failure))
                return
            default:
                code = Int(url.lastPathComponent) ?? 200
                body = url.lastPathComponent == "empty" ? Data() : Data("not audio".utf8)
            }
            let response = HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    private func speaker(_ voice: String, key: String? = "fixture", folder: URL? = nil) -> LiveSpeaker {
        let session = URLSessionConfiguration.ephemeral
        session.protocolClasses = [Stub.self]
        var config = LiveSpeaker.Config()
        config.url = "https://speech.invalid"
        config.voice = voice
        config.model = "test-model"
        return LiveSpeaker(config: config, key: { key }, session: URLSession(configuration: session), folder: folder)
    }

    func testCheckUsesRealRequestAndValidatesAudioWithoutSavingIt() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let service = speaker("ok", folder: folder)
        let checked = await service.check()
        XCTAssertEqual(checked, .success)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
        let spoken = await service.speak("Hi!", feeling: "")
        XCTAssertEqual(spoken, .success)
        let audio = try Data(contentsOf: folder.appendingPathComponent("live-001.mp3"))
        XCTAssertEqual(audio, Stub.audio)
    }

    func testFailuresReachBothCheckAndPlayback() async {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let cases: [(String, LivelyResult)] = [
            ("401", .rejected), ("403", .rejected), ("quota", .noCredit), ("402", .noCredit),
            ("429", .busy), ("503", .unavailable), ("timeout", .timeout), ("offline", .unavailable),
            ("empty", .invalidResponse), ("200", .invalidResponse),
        ]
        for (voice, expected) in cases {
            let service = speaker(voice, folder: folder)
            let checked = await service.check()
            let spoken = await service.speak("Hi!", feeling: "")
            XCTAssertEqual(checked, expected, voice)
            XCTAssertEqual(spoken, expected, voice)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
    }

    func testMissingKeyIsDistinctFromRejectedKey() async {
        for key: String? in [nil, "", "  "] {
            let service = speaker("401", key: key)
            let checked = await service.check()
            XCTAssertEqual(checked, .noKey)
        }
    }
}
