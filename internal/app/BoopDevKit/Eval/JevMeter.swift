import BoopKit
import Foundation
import MellowHarness

/// What a run of `boopdev eval --brain jev` asked of Jev, and a limit on it:
/// each request is paid for with the owner's key.
public final class JevMeter: @unchecked Sendable {
    /// The most requests of one run. The whole set takes about 300.
    public static let most = 2000

    private let lock = NSLock()
    private var sent = 0, answered: [JevDecision.Request] = [], notes: [String: Int] = [:]

    public init() {}

    public func jev(key: String, send: @escaping @Sendable (URLRequest) async throws -> (Data, Int) = JevDecision.network) -> JevDecision {
        JevDecision(key: key, send: { request in
            guard self.take() else { throw BrainError("the run's limit of \(Self.most) requests is reached") }
            return try await send(request)
        }, told: { request in self.lock.withLock { self.answered.append(request) } })
    }

    private func take() -> Bool {
        lock.withLock {
            guard sent < Self.most else { return false }
            sent += 1
            return true
        }
    }

    /// Why the rules answered instead, counted.
    public func note(_ why: String) { lock.withLock { notes[why, default: 0] += 1 } }

    /// How much of the run was Jev's, what it took, and what went wrong: a
    /// run that Jev answered little of says little about it.
    public func summary(_ passes: [Eval.Pass]) -> String {
        lock.withLock {
            let its = passes.filter { $0.brain?.contains("+jev:") == true }.count
            let ms = answered.map(\.ms).sorted(), tokens = answered.reduce(0) { $0 + $1.tokens }
            func at(_ share: Double) -> Int { ms.isEmpty ? 0 : ms[min(ms.count - 1, Int(Double(ms.count) * share))] }
            return (["jev: decided something at \(its) of \(passes.count) passes; \(sent) requests, \(answered.count) answered by "
                        + (Set(answered.map(\.model)).sorted().joined(separator: ", ")) + "; \(at(0.5)) ms, p95 \(at(0.95)) ms; \(tokens) tokens"]
                + notes.sorted { $0.key < $1.key }.map { "  \($0.value) times: \($0.key)" }).joined(separator: "\n")
        }
    }
}
