import Foundation

/// A writer that keeps one conversation open for the day, such as Claude
/// Code or Codex: it gets the instructions once, then each page without
/// what it has already read. It remembers how far it read, no more: a new
/// conversation starts at zero, so after a relaunch or a failure it gets
/// the day's rows again, with nothing kept for it.
public final class ConversationWriter: WriterModel, @unchecked Sendable {
    /// The longest an answer is waited for, and a conversation's first,
    /// which starts the tool too. A warm answer of a sentence or two takes
    /// 3 to 7 s on Claude Code's small model, so 6 s lost one in four.
    /// Longer than the first's and even your words' answer is stale
    /// (`Runtime.writerFreshMs`).
    public static let waitSeconds: TimeInterval = 10, firstWaitSeconds: TimeInterval = 15
    /// A conversation this long starts over, so it never fills the tool's memory.
    public static let most = 200

    private let waits: (first: TimeInterval, next: TimeInterval)
    private let open: @Sendable (_ system: String) -> WriterSession?
    private let lock = NSLock()
    private var session: WriterSession?
    /// What the conversation was opened with: another soul or another day
    /// is a new one.
    private var system = "", day = ""
    private var read = Page.Read()
    private var name: String

    /// - `open`: a conversation opened with its instructions, or nil with
    ///   no tool found.
    public init(id: String, waits: (first: TimeInterval, next: TimeInterval) = (firstWaitSeconds, waitSeconds),
                open: @escaping @Sendable (_ system: String) -> WriterSession?) {
        name = id
        self.waits = waits
        self.open = open
    }

    public var id: String { lock.withLock { session?.id ?? name } }

    public func write(_ prompt: Prompt) async throws -> String {
        let asked: (WriterSession, text: String, first: Bool)? = lock.withLock {
            let today = prompt.page.fields.trueNow.today
            let fresh = session == nil || day != today || system != prompt.system || (session?.turns ?? 0) >= Self.most
            if fresh {
                session?.close()
                session = open(prompt.system)
                (system, day, read) = (prompt.system, today, Page.Read())
            }
            return session.map { ($0, prompt.page.text(for: .writer, after: &read), fresh) }
        }
        guard let (session, text, first) = asked else { throw WriterError.notFound }
        switch await session.ask(text, within: first ? waits.first : waits.next) {
        case .success(let answer): return answer
        case .failure(let error):
            // The next page opens a new conversation, after a late answer
            // too: a tool that hangs would refuse every page from then on,
            // and what it says too late must answer nothing else.
            drop(session)
            throw error
        }
    }

    private func drop(_ old: WriterSession) {
        old.close()
        lock.withLock { if session === old { session = nil } }
    }

    public func close() {
        let old = lock.withLock { () -> WriterSession? in
            defer { session = nil }
            return session
        }
        old?.close()
    }
}
