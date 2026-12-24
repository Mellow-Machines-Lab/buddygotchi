import Foundation
import MellowHarness

/// TypeSafe's Jev as the decision model: a small hosted one that answers
/// multiple choice in about a quarter of a second
/// (https://docs.typesafe.ai/api). It's ready for the harness's slot
/// (`Runtime.Options.decisionModel`), but nothing in the app puts it there:
/// only `boopdev eval --brain jev` asks it.
///
/// It gets the decision's page and the questions, and nothing else. How
/// sure it must be, what it's never asked, and what happens when it's late
/// or down are the same for any model (`PageBrain`).
public struct JevDecision: DecisionModel {
    /// One version by name, not `jev-latest`: an alias moves to a new one,
    /// whose answers and probabilities differ.
    public static let model = "jev-1.16.0"
    /// The only place the key is read from.
    public static let keyVariable = "BOOP_JEV_KEY"

    /// What one request took: the version that answered, the tokens paid
    /// for, and the time.
    public struct Request: Sendable, Equatable {
        public var model: String, tokens: Int, ms: Int
    }

    public var id: String { "jev:\(Self.model)" }
    let jev: TextDecisionModel

    /// `send` is the network, or a test's own. `told` hears of each request
    /// that was answered.
    public init(key: String, send: @escaping @Sendable (URLRequest) async throws -> (Data, Int) = JevDecision.network,
                told: @escaping @Sendable (Request) -> Void = { _ in }) {
        jev = TextDecisionModel(JevBrain(key: key) { request in
            let begun = ContinuousClock.now
            let (data, status) = try await send(Self.named(request))
            if status == 200, let reply = Shapes.fields(data) {
                told(Request(model: reply["model"]?.string ?? "", tokens: reply["usage"]?.object?["input_tokens"]?.int.map(Int.init) ?? 0,
                             ms: Int((ContinuousClock.now - begun) / .milliseconds(1))))
            }
            return (data, status)
        })
    }

    public func answer(_ page: Page, _ questions: [Question], within: Duration) async throws -> Answers {
        try await jev.answer(page, questions, within: within)
    }

    public static func key(environment: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        environment[keyVariable].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// The request, asking for our version: MellowHarness's client always
    /// asks for `jev-latest`.
    static func named(_ request: URLRequest) -> URLRequest {
        guard let body = request.httpBody, var fields = Shapes.fields(body) else { return request }
        fields["model"] = .string(model)
        var request = request
        request.httpBody = Data(JSONLine.encode(JSONValue.object(fields).foundation).utf8)
        return request
    }

    /// Keeps no cookie, no cache and no copy of an answer on the Mac.
    private static let session = URLSession(configuration: .ephemeral)

    public static let network: @Sendable (URLRequest) async throws -> (Data, Int) = { request in
        let (data, response) = try await session.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
}
