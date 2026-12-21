import Foundation
import MellowHarness

/// Only these outcomes and times reach Settings. Never retain a service's
/// error body, a key, the spoken words or the answers to a check.
public enum LivelyResult: Equatable, Sendable {
    case success, noKey, rejected, noCredit, busy, unavailable, invalidResponse, playbackFailed, timeout, disabled

    static func jev(_ error: BrainError) -> Self {
        switch error.status {
        case 401, 403: .rejected
        case 402: .noCredit
        case 429: .busy
        case 408, 504: .timeout
        default:
            if error.description.hasPrefix("late:") { .timeout }
            else if error.description.hasPrefix("jev: no ") { .invalidResponse }
            else { .unavailable }
        }
    }
}

/// Evidence for the current launch, tier and keys. A successful check
/// demonstrates connectivity. Only an accepted decision or a played line
/// counts as use. Jev may answer without replacing any local decision.
public struct LivelyStatus: Sendable, Equatable {
    public init() {}

    // A coalesced status can skip the interim "unverified" frame. Count only
    // explicit changes to the configuration, never checks or ordinary uses.
    var setupRevision = 0

    /// The front screen celebrates a verified configuration once. Recency
    /// still controls the badge, independently of this one-shot transition.
    public struct Activation {
        private var celebrated: Int?
        public init() {}

        public mutating func update(_ tier: Tier, _ status: LivelyStatus) -> Bool {
            guard tier == .lively else {
                celebrated = nil
                return false
            }
            guard celebrated != status.setupRevision, !status.reading, !status.checking,
                  status.jev.result == .success, status.speech.result == .success else { return false }
            celebrated = status.setupRevision
            return true
        }
    }

    public struct Service: Sendable, Equatable {
        public private(set) var result: LivelyResult?
        public private(set) var answeredAt: Date?
        public private(set) var usedAt: Date?
        // A new check can't turn a failed real decision back into recent activity.
        private var lastFailure: Date?
        private static let recentUse: TimeInterval = 300
        func expiry(at now: Date) -> Date? {
            active(at: now) ? usedAt?.addingTimeInterval(Self.recentUse) : nil
        }
        func active(at now: Date) -> Bool {
            guard let usedAt, usedAt > (lastFailure ?? .distantPast) else { return false }
            return (0..<Self.recentUse).contains(now.timeIntervalSince(usedAt))
        }
        public private(set) var fromCheck = false
        public internal(set) var checking = false
        public internal(set) var readingKey = false

        public var failed: Bool { result != nil && result != .success }
        public var available: Bool { result != .noKey && result != .disabled && !readingKey }

        mutating func record(_ outcome: LivelyResult, at date: Date, check: Bool = false) {
            result = outcome
            if outcome != .success { lastFailure = date }
            answeredAt = date
            fromCheck = check
            readingKey = false
        }

        mutating func used(at date: Date) {
            record(.success, at: date)
            usedAt = date
            lastFailure = nil
        }

        static func configured(_ reason: LivelyResult? = nil) -> Self {
            var service = Self()
            service.result = reason
            return service
        }
    }

    public enum Phase: Sendable {
        case preparing, unverified, checking, ready, active, jevActive, speechActive, partial, fallback
    }

    public internal(set) var jev = Service()
    public internal(set) var speech = Service()

    public var checking: Bool { jev.checking || speech.checking }
    public var reading: Bool { jev.readingKey || speech.readingKey }
    /// Keep the last-use times visible, even after the activity badge has
    /// gone idle. No timer or paid heartbeat runs in the runtime.
    public func nextExpiry(at now: Date) -> Date? {
        [jev.expiry(at: now), speech.expiry(at: now)].compactMap { $0 }.min()
    }

    public func phase(at now: Date) -> Phase {
        if checking { return .checking }
        if reading { return .preparing }
        if jev.failed || speech.failed {
            return jev.result == .success || speech.result == .success ? .partial : .fallback
        }
        if jev.active(at: now) { return speech.active(at: now) ? .active : .jevActive }
        if speech.active(at: now) { return .speechActive }
        return jev.result == .success && speech.result == .success ? .ready : .unverified
    }
}

extension Runtime {
    var livelyNow: Date { Date(timeIntervalSince1970: Double(options.wallClock()) / 1000) }

    /// Check the actual installed clients, without injecting a pass, mood,
    /// sign, transcript entry or speech into the ongoing session.
    public func checkLively() {
        home.async { [self] in
            guard tier == .lively, !lively.checking, !lively.reading, !options.alone else { return }
            if let brain = (harness.brain as? SeatedBrain)?.jev, lively.jev.available {
                beginCheck(\.jev) { await Self.checkJev(brain) }
            }
            if fullVoice, let speaker, lively.speech.available {
                beginCheck(\.speech) { await speaker.check() }
            }
            changed()
        }
    }

    static func checkJev(_ brain: any Brain) async -> LivelyResult {
        let q = Question(key: "colour", text: "What colour is the ball?", about: "The ball",
                         judgeBy: "The stated colour", options: [Option("blue", "Blue"), Option("red", "Red")])
        do {
            let answers = try await brain.answer(state: "The ball is blue.", questions: [q], deadline: .seconds(5))
            guard answers[q.key]?.choice == "blue" else {
                return .invalidResponse
            }
            return .success
        } catch let error as BrainError {
            return .jev(error)
        } catch let error as URLError where error.code == .timedOut {
            return .timeout
        } catch {
            return .unavailable
        }
    }

    /// A separate timeout also bounds a blocked credential lookup. Changes
    /// invalidate that service's task. Real answers supersede a pending test.
    typealias Channel = WritableKeyPath<LivelyStatus, LivelyStatus.Service> & Sendable

    func beginCheck(_ channel: Channel, operation: @escaping @Sendable () async -> LivelyResult) {
        let id = UUID()
        lively[keyPath: channel].checking = true
        let task = Task.detached { [weak self] in
            let result = await operation()
            self?.home.async { [weak self] in self?.endCheck(channel, id: id, result: result) }
        }
        livelyChecks[channel] = (id, task)
        home.asyncAfter(deadline: .now() + 10) { [weak self] in
            self?.endCheck(channel, id: id, result: .timeout)
        }
    }

    func cancelCheck(_ channel: Channel) {
        livelyChecks.removeValue(forKey: channel)?.task.cancel()
        lively[keyPath: channel].checking = false
    }

    func endCheck(_ channel: Channel, id: UUID, result: LivelyResult) {
        guard livelyChecks[channel]?.id == id else { return }
        cancelCheck(channel)
        guard tier == .lively else { return }
        lively[keyPath: channel].record(result, at: livelyNow, check: true)
        if channel == \.jev, result == .success {
            trouble = nil
            jevFailedInARow = 0
        }
        changed()
    }

    /// Resolving a key is local and off the runtime queue. It never sends
    /// a test request. The same environment and Keychain order applies to
    /// speech checks and full voice.
    public func reloadSpeechKey() {
        home.async { [self] in
            lively.setupRevision += 1
            refreshSpeech()
        }
    }

    func refreshSpeech() {
        speechEnabled = fullVoice
        cancelCheck(\.speech)
        speechUse += 1
        let use = speechUse
        lively.speech = .configured()
        changed()
        guard fullVoice, let speaker else {
            lively.speech = .configured(.disabled)
            return
        }
        lively.speech.readingKey = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let present = !Keychain.cleaned(speaker.key()).isEmpty
            self?.home.async { [weak self] in
                guard let self, use == speechUse, lively.speech.readingKey else { return }
                lively.speech = .configured(present ? nil : .noKey)
                changed()
            }
        }
    }

    func speechFinished(_ result: LivelyResult, use: Int) {
        guard fullVoice, use == speechUse else { return }
        cancelCheck(\.speech)
        if result == .success { lively.speech.used(at: livelyNow) }
        else { lively.speech.record(result, at: livelyNow) }
        changed()
    }

    func observeJev(_ pass: Harness.Pass) {
        guard tier == .lively, pass.current, pass.dropped == nil, pass.held == nil, pass.by == nil,
              let brain = harness.brain as? SeatedBrain, let jev = brain.jev,
              pass.brain?.hasPrefix("\(brain.rules.id)+\(jev.id):") == true else { return }
        cancelCheck(\.jev)
        lively.jev.used(at: livelyNow)
    }
}
