import AVFoundation
import BoopKit
import Foundation
@preconcurrency import Speech

/// Push-to-talk on the Mac's mic. The core says when:
/// `start` on `talk_on` or the mic button, `stop` on release, the button
/// again, the 30 s limit or a dropped link. The words come back once, and
/// the audio is never kept. Recognition runs on the Mac only.
final class SpeechListener: @unchecked Sendable {
    /// A fresh engine for each recording, so it uses the input device of
    /// the moment (AirPods that joined since, a mic unplugged).
    var engine: AVAudioEngine?
    let recognizer = SFSpeechRecognizer()
    var request: SFSpeechAudioBufferRecognitionRequest?
    var task: SFSpeechRecognitionTask?
    var best = "" { didSet { if best != oldValue, !best.isEmpty { onWords?(best) } } }
    /// The words so far, and how loud you are (0 to 1), as they change: for
    /// the desk window to show, and nothing keeps them. Any queue.
    var onWords: (@Sendable (String) -> Void)?
    var onLevel: (@Sendable (Float) -> Void)?
    var finish: ((String?) -> Void)?
    /// Between `start` and `stop`: whether the mic should be on.
    var wanted = false
    /// Counts recordings, so a late result or timer from one that's over
    /// can't touch the next.
    var session = 0
    let log: (String) -> Void
    let queue = DispatchQueue(label: "boop.talk")

    init(log: @escaping (String) -> Void) {
        self.log = log
    }

    /// Speech recognition and the microphone are both allowed already.
    static var allowed: Bool {
        SFSpeechRecognizer.authorizationStatus() == .authorized && AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    }

    /// You said no to the microphone.
    static var micRefused: Bool { AVCaptureDevice.authorizationStatus(for: .audio) == .denied }

    /// macOS hasn't asked you yet, or is asking now.
    static var undecided: Bool {
        SFSpeechRecognizer.authorizationStatus() == .notDetermined || AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined
    }

    /// The page of System Settings that turns on what `why`, a refusal of
    /// `authorize`'s, names; nil for any other trouble.
    static func settings(for why: String) -> URL? {
        let page = why.hasSuffix("Speech Recognition.") ? "Privacy_SpeechRecognition" : why.hasSuffix("Microphone.") ? "Privacy_Microphone" : nil
        return page.flatMap { URL(string: "x-apple.systempreferences:com.apple.preference.security?" + $0) }
    }

    /// Asks for speech recognition, then the microphone, the first time
    /// either is needed. `done` gets nil when both are allowed,
    /// otherwise why not. Any queue.
    func authorize(_ done: @escaping @Sendable (String?) -> Void) {
        let refused = "Allow Boop in System Settings → Privacy & Security → "
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized:
            break
        case .notDetermined:
            SFSpeechRecognizer.requestAuthorization { _ in self.authorize(done) }
            return
        default:
            done(refused + "Speech Recognition.")
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            done(nil)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { _ in self.authorize(done) }
        default:
            done(refused + "Microphone.")
        }
    }

    /// Turns the mic on, asking for access first if it's the first time.
    /// `failed` gets why, if it can't. If `stop` comes first, while macOS is
    /// still asking, the mic never turns on.
    func start(failed: @escaping @Sendable (String) -> Void) {
        queue.async { [self] in
            wanted = true
            authorize { why in
                self.queue.async {
                    guard self.wanted else { return }
                    if let why {
                        self.wanted = false
                        failed(why)
                    } else if let why = self.begin() {
                        self.wanted = false
                        failed(why)
                    }
                }
            }
        }
    }

    /// On `queue`: starts the mic and recognition, or says why it can't.
    private func begin() -> String? {
        if task != nil {
            guard finish != nil else { return nil }  // already listening
            done()  // the last recording is still finishing: hand its words over now
        }
        guard let recognizer, recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else {
            return "On-device speech recognition isn’t available on this Mac."
        }
        let engine = AVAudioEngine()
        let input = engine.inputNode
        // With no usable input device (a Mac mini with no mic, a closed
        // MacBook) the hardware's format is 0 Hz or 0 channels, while the
        // node's output may still claim 2 channels at 44.1 kHz; a tap then
        // raises an exception Swift can't catch, so both are checked.
        let hardware = input.inputFormat(forBus: 0), format = input.outputFormat(forBus: 0)
        guard Self.usable(hardware), Self.usable(format) else {
            log("talk: no usable input device (\(hardware.sampleRate) Hz, \(hardware.channelCount) channels)")
            return "No microphone is connected."
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        self.request = request
        self.engine = engine
        best = ""
        // The samples go only to the recognizer.
        // The bus's own format (nil), which can't mismatch the hardware's.
        let onLevel = onLevel
        input.installTap(onBus: 0, bufferSize: 1024, format: nil) { buffer, _ in
            request.append(buffer)
            onLevel?(Self.level(buffer))
        }
        do {
            engine.prepare()
            try engine.start()
        } catch {
            log("talk: can't start the mic: \(error)")
            input.removeTap(onBus: 0)
            self.request = nil
            self.engine = nil
            return "The Mac’s microphone couldn’t start."
        }
        session += 1
        let this = session
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self else { return }
            self.queue.async {
                guard self.session == this else { return }
                if let result { self.best = result.bestTranscription.formattedString }
                if error != nil || result?.isFinal == true { self.done() }
            }
        }
        return nil
    }

    /// How loud a buffer is: 0 for a quiet room, 1 for a raised voice.
    private static func level(_ buffer: AVAudioPCMBuffer) -> Float {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        let count = Int(buffer.frameLength)
        var sum: Float = 0
        for i in 0..<count { sum += samples[i] * samples[i] }
        let decibels = 10 * log10(max(sum / Float(count), 1e-9))
        return max(0, min(1, (decibels + 50) / 35))
    }

    /// A format a mic can record in: some channels at some rate.
    static func usable(_ format: AVAudioFormat) -> Bool { format.sampleRate > 0 && format.channelCount > 0 }

    /// Stops the mic and hands over what was heard, or nil if nothing was.
    func stop(_ finish: @escaping (String?) -> Void) {
        queue.async { [self] in
            wanted = false
            guard task != nil else {
                finish(nil)
                return
            }
            self.finish = finish
            engine?.stop()
            engine?.inputNode.removeTap(onBus: 0)
            engine = nil
            request?.endAudio()
            // The final result usually arrives within a second.
            let this = session
            queue.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                guard let self, self.session == this else { return }
                self.done()
            }
        }
    }

    /// Stops the mic, and drops what was heard.
    func cancel() {
        queue.async { [self] in
            wanted = false
            guard task != nil, finish == nil else { return }
            session += 1
            engine?.stop()
            engine?.inputNode.removeTap(onBus: 0)
            task?.cancel()
            (engine, request, task) = (nil, nil, nil)
        }
    }

    func done() {
        guard let finish else { return }
        self.finish = nil
        task?.cancel()
        task = nil
        request = nil
        let words = best.trimmingCharacters(in: .whitespacesAndNewlines)
        best = ""
        finish(words.isEmpty ? nil : words)
    }
}
