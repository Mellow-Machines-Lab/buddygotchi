import Foundation

/// Boop's mind: one warm session a day with the person's own agent tool,
/// which writes the line Boop says at a moment worth words and reads what
/// their words meant (`MindPage`). The rules have already reacted by the
/// time it's asked; its answer is a second beat about a second later, and
/// a slow, failing or absent mind changes nothing else.
///
/// The session reads the same rows the transcript keeps, each sent once, so
/// the tool's own cache makes every wake cheap. A new day starts a new
/// session from the seed page; so does a session grown long, or one that
/// failed. Boop's transcript stays the truth: a session is only its copy.
public final class LiveMind: @unchecked Sendable {
    /// How the mind is doing, for Settings.
    public enum Status: Equatable, Sendable {
        /// Not asked yet since launch.
        case idle
        /// Its last answer came, in this many ms.
        case answering(ms: Int)
        case trouble(MindError)

        /// What's wrong, or nil when nothing is.
        public var error: MindError? { if case .trouble(let e) = self { e } else { nil } }

        /// One line for Settings, in a person's words; nil when all is well.
        public func words(_ tool: MindTool) -> String? {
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

    /// The most rows one wake carries: older ones are counted, not sent.
    public static let rowsAWake = 40
    /// The longest a wake waits for its answer, and a session's first,
    /// which starts the tool too. A warm answer of a sentence or two takes
    /// 3 to 7 s on Claude Code's small model, so 6 s lost one in four.
    public static let waitSeconds: TimeInterval = 10, firstWaitSeconds: TimeInterval = 25
    // TODO: a limit on what the wakes cost the person's plan. There is
    // none for now, by the owner's choice: how often the mind is woken is
    // the speaking head's (`Feelings.Speaking`), tuned first.
    /// A session this long starts over, so it never fills the tool's memory.
    public static let turnsASession = 200
    /// How long the mind rests after trouble that won't pass by itself
    /// soon, and after a plain failure (doubled each time, up to the first).
    static let restMs: Int64 = 10 * 60_000, retryMs: Int64 = 30_000

    public let tool: MindTool
    let make: @Sendable (String) -> MindSession?
    let seed: @Sendable () -> String
    let note: @Sendable (String) -> Void
    private let lock = NSLock()
    private var session: MindSession?
    private var day: String?
    /// The mood's steering the session was last told.
    private var moodTold = ""
    private var rows: [String] = []
    private var skipped = 0
    private var inFlight = false
    private var restUntil: Int64 = 0
    private var failures = 0
    private var state = Status.idle
    /// What the tool's own status last said (`checked`).
    private var readiness: MindReadiness?

    public var status: Status { lock.withLock { state } }

    /// - `make`: a session for a seed page, or nil with no tool found.
    /// - `seed`: the seed page, read as each session starts.
    public init(tool: MindTool, make: @escaping @Sendable (String) -> MindSession?, seed: @escaping @Sendable () -> String,
                note: @escaping @Sendable (String) -> Void = { _ in }) {
        self.tool = tool
        self.make = make
        self.seed = seed
        self.note = note
    }

    /// The rows waiting for the next wake (tests).
    var waitingRows: [String] { lock.withLock { rows } }

    /// A row of the transcript, for the next wake.
    public func row(_ text: String) {
        lock.withLock {
            rows.append(text)
            if rows.count > Self.rowsAWake {
                skipped += rows.count - Self.rowsAWake
                rows.removeFirst(rows.count - Self.rowsAWake)
            }
        }
    }

    /// Why no wake is sent at `at`, or nil when one may be: one is in
    /// flight, or the mind rests after trouble. The first passes in
    /// seconds (`soon`), so a moment held by it may wait its turn. There
    /// is no gap between wakes: the session stays open, one answer at a
    /// time, and how often it's asked is the speaking head's.
    public func held(at: Int64) -> String? {
        lock.withLock { heldLocked(at: at) }
    }

    /// Whether the mind rests at `at`: after trouble (signed out, too old,
    /// not found, a plan's limit, a failure). A resting mind is woken for nothing, so the rules keep
    /// Boop's voice meanwhile (`Runtime.oneVoice`).
    public func resting(at: Int64) -> Bool {
        lock.withLock { at < restUntil }
    }

    /// What the tool's own status says (`MindTool.readiness`), at `at`.
    /// Signed out, or not able to start, the mind rests before a moment is
    /// lost to it; ready again, the rest ends at once. A tool that says it's signed
    /// in though its session said otherwise keeps its rest, so the two don't
    /// take turns.
    public func checked(_ now: MindReadiness, at: Int64) {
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

    /// Wakes the mind at `at` (ms), on the day `day`: sends the rows kept
    /// since the last wake, with `ask`'s closing lines, and hands `done` the
    /// checked reply, or nil for none. `done` comes on no queue in particular.
    /// `mood` is the steering of the mood Boop is in: a session is told it
    /// at its first wake and when it changes, not at every wake.
    public func wake(at: Int64, day: String, mood: String = "", heart: String, moment: String, words: Bool, maySpeak: Bool, aloud: Bool = false, recorded: Bool = false,
                     done: @escaping @Sendable (MindPage.Reply?) -> Void) {
        let plan: (MindSession, String, [String], Int, Bool)? = lock.withLock {
            guard heldLocked(at: at) == nil else { return nil }
            var fresh = false
            if session == nil || self.day != day || (session?.turns ?? 0) >= Self.turnsASession {
                session?.close()
                session = make(seed())
                self.day = day
                moodTold = ""
                fresh = true
            }
            guard let session else {
                state = .trouble(.notFound)
                restUntil = at + Self.restMs
                return nil
            }
            let sent = rows, left = skipped
            rows = []
            skipped = 0
            inFlight = true
            let text = MindPage.wake(rows: sent, skipped: left, mood: mood == moodTold ? "" : mood, heart: heart, moment: moment, words: words, maySpeak: maySpeak, aloud: aloud, recorded: recorded)
            moodTold = mood
            return (session, text, sent, left, fresh)
        }
        guard let (session, text, sent, left, fresh) = plan else { return done(nil) }
        Task.detached { [self] in
            let started = Date()
            let result = await session.ask(text, within: fresh ? Self.firstWaitSeconds : Self.waitSeconds)
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            switch result {
            case .success(let answer):
                let reply = MindPage.parse(answer)
                lock.withLock {
                    inFlight = false
                    failures = 0
                    state = .answering(ms: ms)
                }
                note("mind: \(session.id) answered in \(ms) ms" + (reply == nil ? ", with nothing it could read" : ""))
                done(reply)
            case .failure(let error):
                lock.withLock {
                    inFlight = false
                    failed(error, at: at, session: session, sent: sent, left: left)
                }
                note("mind: \(session.id) gave no answer: \(error)")
                done(nil)
            }
        }
    }

    /// What a failure costs. Called with the lock held.
    private func failed(_ error: MindError, at: Int64, session: MindSession, sent: [String], left: Int) {
        switch error {
        case .late, .busy:
            // The session has the rows and may still answer: nothing is lost.
            return
        case .signedOut, .cantStart, .tooOld, .notFound, .limit:
            state = .trouble(error)
            restUntil = at + Self.restMs
        case .failed:
            failures += 1
            restUntil = at + min(Self.restMs, Self.retryMs << min(failures - 1, 5))
        }
        // The next session starts without these rows, so they're kept for it.
        rows = Array((sent + rows).suffix(Self.rowsAWake))
        skipped += left + max(0, sent.count + rows.count - Self.rowsAWake)
        session.close()
        if self.session === session { self.session = nil }
    }

    /// Ends the session: at quit, or when Settings turns the mind off.
    public func close() {
        let s = lock.withLock { () -> MindSession? in
            defer { session = nil }
            return session
        }
        s?.close()
    }
}
