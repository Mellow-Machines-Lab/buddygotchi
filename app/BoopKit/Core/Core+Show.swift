import AgentHooks
import MellowHarness
import Foundation

// The show (documentation/design/screen-guide.md, "The show"): a result as a
// scene Boop acts out or a picture an agent drew (`Show`), which the board
// holds up, and the Mac's own window never does. Its words and its picture are the agent's: they go to the
// screen and the transcript's headline, never to the brain.
extension Core {
    /// A show from the tool server, for its process's session, else the
    /// only one at work; nobody's is dropped.
    @discardableResult
    public func show(_ show: Show, process: AgentProcess?, at now: Int64) -> [CoreEffect] {
        var fx: [CoreEffect] = []
        advance(to: now)
        // Display recovery cannot establish ownership of an incoming tool call.
        let working = nativeGroups(at: now).working
        guard let session = owner(of: process, working: working) else { return fx }
        queueBoardShow(show, key: session.key, agent: session.agent.rawValue,
                       working: working.contains(where: { $0.key == session.key }), at: now)
        let row = CardRow(specificType: .show, session: session.id, agent: session.agent.rawValue, text: show.headline,
                          link: show.link != nil, picture: true)
        fx.append(.record(Event(at: now, source: Event.Source(session.agent), type: .card, phase: .end, row: row)))
        publish(now, &fx)
        return fx
    }

    /// The board holds a show up once its turn has ended, this long (or
    /// from when it came, when its turn had already ended), counting only
    /// the time the board is free to hold it up: not while a Moment of the
    /// Mac's plays or waits there (`boardBusy`), something needs you or
    /// `listening` shows, which all cover it. And at least
    /// `boardShowLeastMs` before the next one waiting takes its place.
    public static let boardShowMs: Int64 = 15_000, boardShowLeastMs: Int64 = 8_000
    /// A show whose turn just ended waits this long, so the finish, which
    /// comes at once, plays first and the result after it.
    public static let boardShowAfterMs: Int64 = 1_000
    /// A show whose turn never ends goes after this long anyway.
    public static let boardShowMostMs: Int64 = 10 * 60_000

    /// A show for the board: whose it is, when it came, how long it has
    /// left up (nil while its turn still works), when its clock last ran,
    /// and since when it's been the one up (nil while it waits behind
    /// another).
    public struct BoardShow: Equatable, Sendable {
        public var id: Int
        public var key: String
        public var show: Show
        public var agent: String
        public var at: Int64
        public var leftMs: Int64?
        /// When it may go up: a moment after its turn's end.
        public var fromAt: Int64 = 0
        public var clockAt: Int64
        public var frontAt: Int64?
        func ready(at now: Int64) -> Bool { leftMs != nil && now >= fromAt }
    }

    /// The shows for the board, the one up first.
    func queueBoardShow(_ show: Show, key: String, agent: String, working: Bool, at now: Int64) {
        nextBoardShow += 1
        boardShows.append(BoardShow(id: nextBoardShow, key: key, show: show, agent: agent, at: now,
                                    leftMs: working ? nil : Self.boardShowMs, clockAt: now))
    }

    /// A turn of `key` ended: its shows get their time up from then.
    func boardShowsTurnEnded(_ key: String, at now: Int64) {
        for i in boardShows.indices where boardShows[i].key == key && boardShows[i].leftMs == nil {
            (boardShows[i].leftMs, boardShows[i].fromAt) = (Self.boardShowMs, now + Self.boardShowAfterMs)
        }
    }

    /// You prompted `key` again: its last turn's result goes.
    func boardShowsTurnStarted(_ key: String) {
        boardShows.removeAll { $0.key == key && $0.leftMs != nil }
    }

    /// Whether the board can hold a show up now: nothing of the Mac's
    /// covers it. The Moments are the runtime's to say (`boardBusy`), the
    /// rest is here.
    func boardFreeForShow(at now: Int64) -> Bool {
        !boardBusy && !needsYouShowing && !showsListening(at: now)
    }

    /// Runs the shows' clocks, puts down the ones that have had their time,
    /// and one that has been up its 8 s while another waits; the next one
    /// up starts its time. Only the one up spends its time, and only while
    /// the board is free to hold it up (`boardFreeForShow`): behind a
    /// finish and its invite it would otherwise go unseen.
    func tidyBoardShows(at now: Int64) {
        // A session that has gone keeps its show its time: the agent that
        // drew it may quit right after its last turn.
        for i in boardShows.indices where sessions[boardShows[i].key] == nil && boardShows[i].leftMs == nil {
            boardShows[i].leftMs = Self.boardShowMs
        }
        let free = boardFreeForShow(at: now)
        let up = boardShow(at: now)?.id
        for i in boardShows.indices {
            if boardShows[i].id == up, free, let left = boardShows[i].leftMs {
                boardShows[i].leftMs = left - (now - max(boardShows[i].clockAt, boardShows[i].fromAt))
            }
            boardShows[i].clockAt = now
        }
        boardShows.removeAll { show in (show.leftMs.map { $0 <= 0 } ?? false) || now - show.at >= Self.boardShowMostMs }
        while let first = boardShow(at: now), let front = first.frontAt, now - front >= Self.boardShowLeastMs,
              boardShows.contains(where: { $0.id != first.id && $0.ready(at: now) }) {
            boardShows.removeAll { $0.id == first.id }
        }
        if let first = boardShow(at: now)?.id, let i = boardShows.firstIndex(where: { $0.id == first }), boardShows[i].frontAt == nil {
            boardShows[i].frontAt = now
        }
    }

    /// The show the board holds up now, or nil: the first whose turn has
    /// ended. One whose turn still works waits: the finish is the news, and
    /// the result comes after it.
    public func boardShow(at now: Int64) -> BoardShow? { boardShows.first { $0.ready(at: now) } }
    /// Whether a show is up or waits.
    public var hasBoardShow: Bool { !boardShows.isEmpty }
}
