import AgentHooks
import Foundation
import MellowHarness

// The cards agents hand Boop (`Card`, `Cards`): taking one in, which
// session it's for, and what the `state` says of the one Boop holds.
extension Core {
    /// The session a tool server's call is from: its agent's process's,
    /// else the only one at work.
    func owner(of process: AgentProcess?, working: [Session]) -> Session? {
        process.flatMap { p in sessions.values.first { $0.process == p } } ?? (working.count == 1 ? working[0] : nil)
    }

    /// A card from the tool server, for the session whose agent's process
    /// is `process`: with none that matches, the only session at work, and
    /// with neither, nobody's, and it's dropped. A status needs its session
    /// in a turn; so does a result, which then waits for the turn's end.
    /// Logged with its words, which no line for the brain ever carries.
    @discardableResult
    public func card(_ card: Card, process: AgentProcess?, at now: Int64) -> [CoreEffect] {
        var fx: [CoreEffect] = []
        advance(to: now)
        // Display recovery cannot establish ownership of an incoming tool call.
        let working = nativeGroups(at: now).working
        let target: Session?
        if let thread = card.senderThread, let sender = card.sender {
            // Never redirect a late card to a different chat on the same process.
            target = sessions[SessionFold.key(sender, thread)]
        } else {
            // A shared process can't identify a single conversation.
            if let process, sessions.values.lazy.filter({ $0.process == process }).prefix(2).count > 1 { return fx }
            target = owner(of: process, working: working)
        }
        guard let session = target, session.turn.startedAt != nil,
              card.sender == nil || card.sender == session.agent,
              working.contains(where: { $0.key == session.key }) else { return fx }
        switch card.kind {
        case .status:
            cards.status(card, for: session.key, at: now)
            if let name = card.shortName { topics[session.key] = name }
        case .result: cards.result(card, for: session.key)
        }
        // The agent's part in Boop's writer: its offered lines and its read of
        // you stay in the card's event, which no line for the brain reads;
        // a note to remember goes to the dream's journal (`MemoryReader`).
        let row = CardRow(specificType: card.kind == .status ? .status : .result, session: session.id, agent: session.agent.rawValue,
                          text: card.text, step: card.of == nil ? nil : card.step, of: card.step == nil ? nil : card.of,
                          minutes: card.minutes, detail: card.detail, link: card.link == nil ? nil : true,
                          lines: card.lines.isEmpty ? nil : card.lines.map { .init(says: $0.says, feeling: $0.feeling) },
                          seemed: card.seemed, remember: card.remember)
        fx.append(.record(Event(at: now, source: Event.Source(session.agent), type: .card,
                                phase: card.kind == .status ? .start : .end, row: row)))
        publish(now, &fx)
        return fx
    }

    /// The result card the agent of session `key` handed in for its turn,
    /// while Boop holds it: its offered lines and its read of you are for
    /// the finish (`MomentRule.offeredLine`).
    public func result(for key: String) -> Card? { cards.held[key]?.result }

    /// The sessions in the order their cards are swiped through: as the
    /// popover lists them.
    func cardOrder(at now: Int64) -> [String] {
        let (shown, dismissed, working, idle) = groups(at: now)
        return (shown + dismissed + working + idle).map(\.key)
    }

    /// Before each `state`: results that have had their time go, and Boop
    /// holds the card the rules pick (`Cards.refocus`).
    func tidyCards(_ now: Int64) {
        cards.tidy(at: now)
        for key in cards.held.keys where sessions[key] == nil { cards.gone(key) }
        for key in topics.keys where sessions[key] == nil { topics[key] = nil }
        cards.refocus(cards.showing(in: cardOrder(at: now), at: now), at: now)
    }

    /// The card Boop holds now, for the `state`.
    func cardShow(at now: Int64) -> BoardState.CardShow? {
        let showing = cards.showing(in: cardOrder(at: now), at: now)
        guard let key = cards.focus, let index = showing.firstIndex(of: key), let shown = cards.shown(key, at: now) else { return nil }
        return BoardState.CardShow(slot: slot(of: key),
                                      agent: windowTitle(of: key), result: shown.kind == .result,
                                      text: BoardState.clip(shown.text, marked: true, max: BoardState.maxSignBytes,
                                                               columns: Card.textMost),
                                      small: shown.small.map {
                                          BoardState.clip($0, marked: true, max: BoardState.maxSignBytes,
                                                             columns: Card.detailMost)
                                      }, step: shown.step, of: shown.of, over: shown.over,
                                      index: index + 1, count: showing.count)
    }

    /// Your swipe on the card: the next (`by` 1) or the one before (-1).
    @discardableResult
    public func swipeCard(by: Int, at now: Int64) -> [CoreEffect] {
        var fx: [CoreEffect] = []
        cards.swipe(by: by, among: cards.showing(in: cardOrder(at: now), at: now), at: now)
        publish(now, &fx)
        return fx
    }

    /// Your tap on the card or the show, recorded as `seq`: its link opens on
    /// the Mac, or else its session's thread, as a row picked in the drawer
    /// does. The link itself stays out of the log.
    @discardableResult
    public func tapCard(at now: Int64, seq: Int? = nil) -> [CoreEffect] {
        var fx: [CoreEffect] = []
        advance(to: now)
        // A show covers the card.
        let up = boardFreeForShow(at: now) ? boardShow(at: now) : nil
        if let key = up?.key ?? cards.focus, let s = sessions[key], up != nil || cards.showing(in: cardOrder(at: now), at: now).contains(key) {
            let thread = TranscriptView.Thread(s).name
            let link = up.map { $0.show.link } ?? cards.shown(key, at: now)?.link
            let message = "\(config.pack.name) opened \(link == nil ? "" : "what ")\(s.agent.rawValue) "
                + (link == nil ? "on " : "made on ") + "\(EventLine.thread(name: thread, project: s.project)) from its card."
            fx.append(.record(Event.did(message, for: seq, action: link == nil ? Core.openThread : Core.openLink, by: Core.cardTap,
                                        facts: ["agent": .string(s.agent.rawValue), "thread": .string(thread)], at: now)))
            fx.append(link.map { .openLink($0) } ?? .open(s.thread))
        }
        publish(now, &fx)
        return fx
    }

    /// Your tap on the x of what the board holds up, or your swipe down on
    /// it: it goes, and nothing opens. A show takes its turn's result card
    /// with it, which says the same; a live picture stays away for its turn.
    @discardableResult
    public func closeCard(at now: Int64) -> [CoreEffect] {
        var fx: [CoreEffect] = []
        advance(to: now)
        if boardFreeForShow(at: now), let up = boardShow(at: now) {
            boardShows.removeAll { $0.id == up.id }
            if cards.held[up.key]?.ended == true { cards.putAway(up.key) }
        } else if let card = cardShow(at: now), card.result, let key = cards.focus {
            cards.putAway(key)
        } else if let key = watched(at: now) {
            turnWork[key]?.putAway = true
        }
        publish(now, &fx)
        return fx
    }

    /// What taps a card: the `press` event's specific type, and who opened
    /// the thread or the link.
    public static let cardTap = "card"
    public static let openLink = "open_link"
}
