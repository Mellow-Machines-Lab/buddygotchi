import Foundation

/// What a writer reads: its standing instructions, the same all day, and
/// the page of the moment.
public struct Prompt: Sendable {
    /// `steering/writer/instructions.md`, with the soul filled in.
    public var system: String
    public var page: Page
}

/// The writer slot: a prompt in, text out. Any text model fits it, through
/// one of two adapters: `WholePageWriter` for one that remembers nothing,
/// `ConversationWriter` for one that keeps a conversation. What it wrote is
/// checked after (`WriterAnswer.parse`), so no model is trusted with the format.
public protocol WriterModel: Sendable {
    /// For logs: `claude:haiku`.
    var id: String { get }
    /// Throws a `WriterError` when it can't.
    func write(_ prompt: Prompt) async throws -> String
    /// Lets go of what it keeps open.
    func close()
}

/// A writer with no memory, such as a local model or a plain API: it gets
/// the instructions and the whole page each time.
public struct WholePageWriter: WriterModel {
    public let id: String
    let ask: @Sendable (_ system: String, _ page: String) async throws -> String

    public init(id: String, ask: @escaping @Sendable (_ system: String, _ page: String) async throws -> String) {
        self.id = id
        self.ask = ask
    }

    public func write(_ prompt: Prompt) async throws -> String { try await ask(prompt.system, prompt.page.text(for: .writer)) }
    public func close() {}
}
