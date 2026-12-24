import Foundation

/// Boop's writer: it asks the writer (`WriterModel`) for the line Boop says
/// at a moment worth words, one at a time, and reads what your words meant
/// (`WriterAnswer`). The rules have already reacted by the time it's asked; its
/// answer is a second beat about a second later, and a slow, failing or
/// absent writer changes nothing else.
///
/// It keeps nothing of the day: every page is made from the transcript.
public final class LineWriter: @unchecked Sendable {
    /// How the writer is doing, for Settings.
    public enum Status: Equatable, Sendable {
        /// Not asked yet since launch.
        case idle
        /// Its last answer came, in this many ms.
        case answering(ms: Int)
        case trouble(WriterError)

        /// What's wrong, or nil when nothing is.
        public var error: WriterError? { if case .trouble(let e) = self { e } else { nil } }

        /// One line for Settings, in a person's words; nil when all is well.
        public func words(_ tool: WriterTool) -> String? {
            guard case .trouble(let error) = self else { return nil }
            switch error {
            case .notFound: return "\(tool.title) isn't on this Mac, so Boop keeps to its own words."
            case .signedOut: return "\(tool.title) is signed out. Sign in to it again and Boop picks it back up."
            case .cantStart: return "\(tool.title) is on this Mac but won't start. Install it again and Boop picks it back up."
            case .tooOld: return "This \(tool.title) is too old. Update it and Boop picks it back up."
            case .limit: return "Your plan's limit is reached for now. Boop keeps to its own words until it resets."
            case .busy, .late, .failed: return nil
            }
        }
    }

    // TODO: a limit on what the wakes cost the person's plan. There is
    // none for now, by the owner's choice: how often the writer is woken is
    // the speaking head's (`Feelings.Speaking`), tuned first.
    /// How long the writer rests after trouble that won't pass by itself
    /// soon, and after a plain failure (doubled each time, up to the first).
    static let restMs: Int64 = 10 * 60_000, retryMs: Int64 = 30_000

    /// The agent tool that writes, which can be asked whether you're signed
    /// in; nil for another writer (`Runtime.Options.writerModel`).
    public let tool: WriterTool?
    let writer: any WriterModel
    let note: @Sendable (String) -> Void
    private let lock = NSLock()
    private var inFlight = false
    private var restUntil: Int64 = 0
    private var failures = 0
    private var state = Status.idle
    /// What the tool's own status last said (`checked`).
    private var readiness: WriterReadiness?

    public var status: Status { lock.withLock { state } }

    public init(tool: WriterTool? = nil, writer: any WriterModel, note: @escaping @Sendable (String) -> Void = { _ in }) {
        self.tool = tool
        self.writer = writer
        self.note = note
    }

    /// Why no wake is sent at `at`, or nil when one may be: one is in
    /// flight, or the writer rests after trouble. The first passes in
    /// seconds (`soon`), so a moment held by it may wait its turn. There
    /// is no gap between wakes: the session stays open, one answer at a
    /// time, and how often it's asked is the speaking head's.
    public func held(at: Int64) -> String? {
        lock.withLock { heldLocked(at: at) }
    }

    /// Whether the writer rests at `at`: after trouble (signed out, too old,
    /// not found, a plan's limit, a failure). A resting writer is woken for nothing, so the rules keep
    /// Boop's voice meanwhile (`Runtime.oneVoice`).
    public func resting(at: Int64) -> Bool {
        lock.withLock { at < restUntil }
    }

    /// What the tool's own status says (`WriterTool.readiness`), at `at`.
    /// Signed out, or not able to start, the writer rests before a moment is
    /// lost to it; ready again, the rest ends at once. A tool that says it's signed
    /// in though its session said otherwise keeps its rest, so the two don't
    /// take turns.
    public func checked(_ now: WriterReadiness, at: Int64) {
        lock.withLock {
            defer { readiness = now }
            switch now {
            case .signedOut, .cantStart:
                state = .trouble(now == .signedOut ? .signedOut : .cantStart)
                restUntil = at + Self.restMs
            case .ready:
                guard let before = readiness, before != .ready, state == .trouble(.signedOut) || state == .trouble(.cantStart) else { return }
                state = .idle
                restUntil = 0
            }
        }
    }

    /// The reasons `held` gives that pass in a few seconds.
    public static let answering = "an answer is on its way"
    public static let soon: Set<String> = [answering]

    private func heldLocked(at: Int64) -> String? {
        if inFlight { return Self.answering }
        if at < restUntil { return "resting after trouble" }
        return nil
    }

    /// Asks the writer at `at` (ms), and hands `done` its checked reply, or
    /// nil for none. `done` comes on no queue in particular.
    public func wake(at: Int64, _ prompt: Prompt, done: @escaping @Sendable (WriterAnswer.Reply?) -> Void) {
        let may = lock.withLock { () -> Bool in
            guard heldLocked(at: at) == nil else { return false }
            inFlight = true
            return true
        }
        guard may else { return done(nil) }
        Task.detached { [self] in
            let started = Date()
            var reply: WriterAnswer.Reply?
            do {
                let answer = try await writer.write(prompt)
                let ms = Int(Date().timeIntervalSince(started) * 1000)
                reply = WriterAnswer.parse(answer)
                lock.withLock {
                    inFlight = false
                    failures = 0
                    state = .answering(ms: ms)
                }
                note("writer: \(writer.id) answered in \(ms) ms" + (reply == nil ? ", with nothing it could read" : ""))
            } catch {
                let trouble = error as? WriterError ?? .failed("\(error)")
                lock.withLock {
                    inFlight = false
                    failed(trouble, at: at)
                }
                note("writer: \(writer.id) gave no answer: \(trouble)")
            }
            done(reply)
        }
    }

    /// What a failure costs. Called with the lock held.
    private func failed(_ error: WriterError, at: Int64) {
        switch error {
        case .late, .busy: break
        case .signedOut, .cantStart, .tooOld, .notFound, .limit:
            state = .trouble(error)
            restUntil = at + Self.restMs
        case .failed:
            failures += 1
            restUntil = at + min(Self.restMs, Self.retryMs << min(failures - 1, 5))
        }
    }

    /// Ends it: at quit, or when Settings turns the writer off.
    public func close() { writer.close() }
}
