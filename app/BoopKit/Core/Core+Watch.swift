import AgentHooks
import Foundation
import MellowHarness

// Several agents (documentation/design/screen-guide.md, "Who wins the
// space"): the screen follows one agent at a time, the watched one, on the
// stage and the top line, and the row shows the others. A plain rule on the
// Mac; the board only draws it, and a tap on an agent in the row, in the
// list, or a swipe across the bar asks for another.
extension Core {
    /// The most pips the board gets; more agents count in its "+N".
    public static let maxPips = 6
    /// How long an agent you picked by hand keeps the screen from one that
    /// needs you, when the request was already there as you picked: you
    /// look at that agent for a moment, then the request comes back to the
    /// front.
    public static let pickHoldMs: Int64 = 8000
    /// How long the front agent keeps the screen once its work turn ended,
    /// while its finish plays: the top line's "done" and the finish's sign
    /// are then the same agent's. Longer while a Moment of the Mac's still
    /// plays there (`boardBusy`), up to `finishHoldMostMs`.
    public static let finishHoldMs: Int64 = 10_000, finishHoldMostMs: Int64 = 30_000

    /// The board's row has this many places, "+N" among them (`RowLayout`).
    static let rowPlaces = 4

    /// The sessions the pips show, by the rule of the Mac's stack
    /// (`StackPlaces.row`), with the board's fewer places and the watched one
    /// always among them: all of them while they fit, else three, who needs
    /// you and who works before who rests, each in the place it had
    /// (`pipsShown`). Any more that need you come after them, so that "+N"
    /// can say so.
    func pipOrder(at now: Int64) -> [String] {
        let keys = Dictionary(rows.map { ($0.value, $0.key) }, uniquingKeysWith: { a, _ in a })
        let sessions = sessionList(at: now).filter { $0.number != nil }
        func key(_ s: SessionSummary) -> String { s.number.flatMap { keys[$0] } ?? "" }
        let its = Dictionary(sessions.map { (key($0), $0.key) }, uniquingKeysWith: { a, _ in a })
        let row = StackPlaces.row(sessions, most: Self.rowPlaces, finished: Set(unseen.keys.compactMap { its[$0] }),
                                  before: pipsShown.compactMap { its[$0] }, held: Set(watched(at: now).flatMap { its[$0] }.map { [$0] } ?? []),
                                  at: Date(timeIntervalSince1970: Double(wall(now)) / 1000)).map(key)
        guard row.count < sessions.count else { return row }
        return Array((row + groups(at: now).shown.map(\.key).filter { !row.contains($0) }).prefix(Self.maxPips))
    }

    /// The session the screen follows now, by the rule: the oldest one
    /// that needs you, skipping those you picked another agent away from
    /// by hand since their request came, less than `pickHoldMs` ago; then a
    /// show while it's up; your
    /// pick, kept while that agent still works or holds a card, or for a
    /// minute; the front agent whose work turn just ended, while its
    /// finish plays (`finishHoldMs`); else the one Boop holds a card for (a picture beats plain
    /// work); else the working one you last prompted or answered; else,
    /// nothing at work, the oldest whose request you put off, as it waits
    /// still; else the one whose turn ended last.
    func watched(at now: Int64) -> String? {
        let (shown, dismissed, working, idle) = groups(at: now)
        let all = shown + dismissed + working + idle
        guard !all.isEmpty else { return nil }
        if let asker = shown.first(where: { !pickedAway(from: $0, among: all, at: now) }) { return asker.key }
        // A show takes the screen while it's up, once, then the screen returns.
        if let up = boardShow(at: now)?.key, all.contains(where: { $0.key == up }) { return up }
        if let swiped = watchSwiped, all.contains(where: { $0.key == swiped }),
           working.contains(where: { $0.key == swiped }) || cards.focus == swiped || watchSwipedAt.map({ now - $0 < 60_000 }) == true {
            return swiped
        }
        if let held = finishHold, all.contains(where: { $0.key == held.key }),
           now - held.at < Self.finishHoldMs || (boardBusy && now - held.at < Self.finishHoldMostMs) {
            return held.key
        }
        // Lapsed, it never comes back: another agent's Moment busying the
        // board later (its check's end) must not take the screen back to
        // the one that finished last.
        if let held = finishHold, now - held.at >= Self.finishHoldMs, !boardBusy { finishHold = nil }
        if let focus = cards.focus, all.contains(where: { $0.key == focus }) { return focus }
        func yours(_ s: Session) -> Int64 { max(s.turn.startedAt ?? 0, answered[s.key] ?? 0) }
        if let latest = working.max(by: { (yours($0), $0.order) < (yours($1), $1.order) }) { return latest.key }
        if let putOff = dismissed.first { return putOff.key }
        return all.max { ($0.turn.lastEndedAt ?? $0.lastEventAt, $0.order) < ($1.turn.lastEndedAt ?? $1.lastEventAt, $1.order) }?.key
    }

    /// Whether you picked another agent than `asker` by hand after its
    /// request came, less than `pickHoldMs` ago.
    private func pickedAway(from asker: Session, among all: [Session], at now: Int64) -> Bool {
        guard let picked = watchSwiped, picked != asker.key, all.contains(where: { $0.key == picked }),
              let at = watchSwipedAt, now - at < Self.pickHoldMs else { return false }
        return at >= asker.needsSince ?? .max
    }

    /// The front agent when the agent event `seq` came (`handle`), while
    /// it's among the last `frontsKept`: a Moment about that event is the
    /// front agent's by then, not by who is in front when it is built.
    public func front(at seq: Int) -> String? { frontAt.first { $0.seq == seq }?.key }

    /// On a check by an agent that isn't in front: its result shows in the
    /// row alone, so it's no reason for Boop's mood to move.
    static let elsewhere = "elsewhere"

    /// `event` as it's logged: a check's or a turn's end marked `elsewhere` when its
    /// agent isn't the front one, which is asked before the event is taken,
    /// as `front(at:)` is.
    func placed(_ event: Event, at now: Int64) -> Event {
        guard event.type == .tool || event.type == .turn, event.phase == .end, let e = AgentEvent(event),
              event.type == .turn || e.topic.map(TranscriptView.checks.contains) == true,
              let front = watched(at: now), front != e.key else { return event }
        var event = event
        event.data[Self.elsewhere] = true
        return event
    }

    /// The request the screen shows: the watched session's, when it needs
    /// you; nil while you look at another agent (`pickHoldMs`) or nothing
    /// needs you.
    func frontAsker(at now: Int64) -> Session? {
        let watching = watched(at: now)
        return groups(at: now).shown.first { $0.key == watching }
    }

    /// Your swipe across the desk: the next agent (`by` 1) or the one
    /// before (-1), among the pips, kept as yours.
    @discardableResult
    public func swipeAgent(by: Int, at now: Int64) -> [CoreEffect] {
        var fx: [CoreEffect] = []
        advance(to: now)
        let order = pipOrder(at: now)
        guard order.count > 1 else { return fx }
        let at = watched(at: now).flatMap { order.firstIndex(of: $0) } ?? 0
        pickAgent(order[(at + by % order.count + order.count) % order.count], at: now)
        publish(now, &fx)
        return fx
    }

    /// Your tap on an agent in the board's row or list, by its number
    /// (`rows`): the screen follows it, kept as yours, as a swipe to it
    /// would. A number no session has does nothing.
    @discardableResult
    public func watchAgent(id: Int, at now: Int64) -> [CoreEffect] {
        var fx: [CoreEffect] = []
        advance(to: now)
        guard let key = rows.first(where: { $0.value == id })?.key, visibleSessions[key] != nil else { return fx }
        pickAgent(key, at: now)
        publish(now, &fx)
        return fx
    }

    /// The agent `key` is yours to watch from `now`: its news is seen, and
    /// Boop holds its card if it has one.
    private func pickAgent(_ key: String, at now: Int64) {
        finishHold = nil
        watchSwiped = key
        watchSwipedAt = now
        unseen[key] = nil
        if cards.showing(in: cardOrder(at: now), at: now).contains(key) {
            cards.hold(key, at: now)
        }
    }

    /// A turn of `key` ended: news for you if you aren't watching it, its
    /// pip saying how it ended until you look.
    /// Its ending is kept for the top line too, whoever is watched.
    func turnEndedElsewhere(_ key: String, outcome: AgentEvent.Outcome?, chat: Bool, at now: Int64) {
        guard visibleSessions[key] != nil else { return }
        let kind: Character = switch outcome {
        case .failed?: "f"
        case .stopped?: "s"
        default: chat ? "a" : "d"
        }
        endings[key] = Unseen(at: now, kind: kind)
        if watched(at: now) != key || screenLocked || awayFromMac { unseen[key] = Unseen(at: now, kind: kind) }
    }

    /// How `key`'s turn, just ended, came out by its line's `facts`, as the
    /// Moment has it (`MomentRule.finish`): a red check, a give-up or a push
    /// that failed is no win, whatever its hook said, so its pip isn't green.
    @discardableResult
    func endingRead(_ key: String, facts: [String: JSONValue], at now: Int64) -> [CoreEffect] {
        let kind: Character
        switch MomentRule.finish(facts) {
        case .failure?: kind = "f"
        case .reply? where MomentRule.partly(facts) || facts["outcome"]?.string == "failed": kind = "s"
        default: return []
        }
        guard let was = endings[key]?.kind, was != kind else { return [] }
        endings[key]?.kind = kind
        unseen[key]?.kind = kind
        finishCame(out: kind == "f" ? .failed : .done, for: key)
        var fx: [CoreEffect] = []
        publish(now, &fx)
        return fx
    }

    /// News from an agent you weren't watching: when its turn ended, and
    /// its pip's kind, `d` done, `f` failed, `s` stopped or only part done
    /// ("stopped short") or `a` a chat's reply.
    struct Unseen: Equatable {
        var at: Int64
        var kind: Character
    }
    /// How long a pip keeps news you haven't looked at, once you're here to
    /// see it: with the Mac locked or you away, it waits for you.
    static let unseenMs: Int64 = 120_000

    /// The longest name the board gives an agent in the row, in bytes.
    static let maxLabelBytes = 12
    /// The longest name the board's top line gives the agent the screen
    /// follows, in bytes; the board cuts it shorter, with "…", where the
    /// line needs the room.
    static let maxWatchNameBytes = 28
    /// The columns a cut name is given: on the top line beside the longest
    /// words, on the amber capsule or off it, and in the row, or with four or
    /// more in it. The board measures its letters and makes the last cut,
    /// before the "…" of a name cut in its middle (the gel's `shownName`).
    static let askingColumns = 14, longWordsColumns = 18, rowColumns = 10, tightRowColumns = 9
    /// For a pip of `kind`: "needs your OK", or "still waiting" and "stopped short".
    static func lineColumns(_ kind: Character) -> Int {
        "nqp".contains(kind) ? askingColumns : "ls".contains(kind) ? longWordsColumns : maxWatchNameBytes
    }

    /// What the board calls the agent `key` in the row: its name
    /// (`threadName`), whole where it may fit, else cut once so that it
    /// reads apart from `others` (`shortName`).
    func label(of key: String, among others: [String] = [], columns: Int = Core.rowColumns) -> String {
        let text = BoardState.drawable(threadName(of: key))
        return text.utf8.count <= Self.maxLabelBytes ? text : Self.shortName(text, among: others, columns: columns, max: Self.maxLabelBytes)
    }

    /// `name` cut once to `columns` and `max` bytes where a plain cut would
    /// read as the start of one of `others` too, so that what tells them
    /// apart stays: from the first word they don't share, "Update…charts"
    /// beside "Update…filters", as much of that end as fits; that word on
    /// alone where they end the same too; nil where a plain cut will do. One up
    /// to `spare` columns too wide is left to the board, which measures it.
    static func apart(_ name: String, among others: [String], columns: Int, max: Int = .max, spare: Int = 0) -> String? {
        let name = BoardState.drawable(name), chars = Array(name), mark = "\u{2026}"
        func fits(_ s: String) -> Bool { BoardState.width(s) <= columns && s.utf8.count <= max }
        guard !fits(name), BoardState.width(name) > columns + spare || name.utf8.count > max else { return nil }
        let start = plainCut(chars, columns: columns, max: max)
        let rivals = others.map(BoardState.drawable).filter { $0 != name && $0.hasPrefix(start) }
        guard !rivals.isEmpty else { return nil }
        // Where each word starts, and the first that none of them has there.
        let starts = chars.indices.filter { chars[$0].isWord && ($0 == 0 || !chars[$0 - 1].isWord) }
        let words = name.split { !$0.isWord }
        let shared = rivals.map { zip(words, $0.split { !$0.isWord }).prefix { $0 == $1 }.count }.max() ?? 0
        let ends = starts.dropFirst(min(shared, starts.count - 1)).map { String(chars[$0...]) }
        if let end = ends.first(where: { end in fits(mark + end) && !rivals.contains { $0.hasSuffix(end) } }) {
            // Before it, the whole words that fit, else two letters or more.
            var n = 0
            while fits(String(chars[...n]) + mark + end) { n += 1 }
            let word = (0..<n).last { chars[$0].isWord && !chars[$0 + 1].isWord }.map { $0 + 1 }
            return String(chars[..<(word ?? (n > 1 ? n : 0))]) + mark + end
        }
        if let end = ends.first, end != name { return fits(end) ? end : plainCut(Array(end), columns: columns, max: max) + mark }
        // One long word: its start and as much of its end as fits.
        let head = String(chars.prefix(3)) + mark
        var tail = chars.count
        while tail > 3, fits(head + String(chars[(tail - 1)...])) { tail -= 1 }
        return tail < chars.count ? head + String(chars[tail...]) : nil
    }

    /// The start of `chars` that shows before a "…" in `columns` and `max`
    /// bytes, at a word's end where that keeps half of it.
    private static func plainCut(_ chars: [Character], columns: Int, max: Int) -> String {
        var fit = 0, wide = 1, bytes = "\u{2026}".utf8.count
        while fit < chars.count {
            wide += BoardState.width(String(chars[fit]))
            bytes += chars[fit].utf8.count
            guard wide <= columns, bytes <= max else { break }
            fit += 1
        }
        return String(chars[..<BoardState.cutAt(chars, fit)])
    }

    /// `name` for a place with room for `columns`, cut once, in a "…": so that
    /// it reads apart from `others` (`apart`), else at a word.
    static func shortName(_ name: String, among others: [String], columns: Int, max: Int = .max) -> String {
        let text = BoardState.drawable(name)
        guard BoardState.width(text) > columns || text.utf8.count > max else { return text }
        return apart(text, among: others, columns: columns, max: max)
            ?? plainCut(Array(text), columns: columns, max: max) + "\u{2026}"
    }

    /// The same name, as the board's top line shows the agent the screen
    /// follows: up to `maxWatchNameBytes`, and a longer one cut at a
    /// word where that keeps half of it, ending in "…", never a bare cut.
    /// Beside long words, cut to `columns` where the board's own cut would
    /// read as another's.
    func watchLabel(of key: String, columns: Int = Core.maxWatchNameBytes) -> String {
        let text = BoardState.drawable(threadName(of: key)), most = Self.maxWatchNameBytes
        if let cut = Self.apart(text, among: threadNames, columns: columns, max: most, spare: 1) { return cut }
        guard text.utf8.count > most else { return text }
        let ellipsis = "\u{2026}"
        let cut = WorkStream.clip(text, most - ellipsis.utf8.count)
        return cut.trimmingCharacters(in: CharacterSet(charactersIn: " -_.·")) + ellipsis
    }

    /// A card's window's title: what the work is, as the top line names it;
    /// with its session gone, its agent.
    func windowTitle(of key: String, agent: String = "") -> String {
        let label = watchLabel(of: key)
        return label.isEmpty ? agent : label
    }

    /// What Boop calls the thread `key`, uncut (`SessionTracker.Session.called`):
    /// the one name of the top line, the row, the list, the signs and the finish.
    func threadName(of key: String) -> String { visibleSessions[key]?.called ?? "" }
    /// Every live thread's.
    var threadNames: [String] { visibleSessions.values.map(\.called) }

    /// The colour `key` is drawn in: its lane's while it has one, else its
    /// own, given the first time Boop sees it and kept while it lives, so
    /// an agent that has only rested still has a colour of its own.
    func slot(of key: String) -> Int {
        if let slot = stream.lanes[key]?.slot { return slot }
        return colour(key)
    }

    /// The session's own colour: the one it has, else the one the fewest
    /// other live sessions have, the lowest first.
    @discardableResult
    func colour(_ key: String) -> Int {
        if let c = stream.colours[key] { return c }
        for k in stream.colours.keys where sessions[k] == nil && desktopDisplay[k] == nil { stream.colours[k] = nil }
        var uses = [Int](repeating: 0, count: WorkStream.slots)
        for c in stream.colours.values where c < uses.count { uses[c] += 1 }
        for lane in stream.lanes.values where lane.slot < uses.count { uses[lane.slot] += 1 }
        let c = uses.indices.min { (uses[$0], $0) < (uses[$1], $1) } ?? 0
        stream.colours[key] = c
        return c
    }

    /// The pip's kind for `key` (`BoardState.Pip`): what its request
    /// asks while it needs you, news you haven't seen, the front agent's
    /// last ending (its top line says "done", "failed" or "replied"),
    /// else working, with a card or not, or idle. A request you dismissed
    /// still waits (`l`, later): holding a finger on it answered nothing.
    func pipKind(_ key: String, shown: [Session], busy: Set<String>, showing: Set<String>, front: String? = nil, at now: Int64) -> Character {
        if let s = shown.first(where: { $0.key == key }) {
            switch Self.kind(of: s) {
            case .approve: return "n"
            case .question: return "q"
            case .plan: return "p"
            }
        }
        if let s = sessions[key], s.needsSince != nil, isDismissed(s) { return "l" }
        if desktopApprovals[key]?.dismissedAt != nil { return "l" }
        if let news = unseen[key] { return news.kind }
        if key == front, let ending = endings[key], !busy.contains(key), newsAge(ending.at, now) <= Self.unseenMs { return ending.kind }
        // A card stays up a while after its turn: only one at work is working.
        return !busy.contains(key) ? "i" : showing.contains(key) ? "c" : "w"
    }

    /// Lets go of news you've seen: the watched agent's, a session at
    /// work again (you prompted it), gone, or older than `unseenMs`; and
    /// of an ending the same way, but the watched agent's, and later
    /// (`StatusReply.checkMs`).
    func tidyUnseen(watching: String?, busy: Set<String>, at now: Int64) {
        let gone = screenLocked || awayFromMac
        if gone { newsWaitsFrom = now }
        if let w = watching, !gone { unseen[w] = nil }
        let over = { (key: String, at: Int64, most: Int64) in
            self.sessions[key] == nil || busy.contains(key) || self.newsAge(at, now) > most
        }
        unseen = unseen.filter { !over($0.key, $0.value.at, Self.unseenMs) }
        endings = endings.filter { !over($0.key, $0.value.at, StatusReply.checkMs) }
    }

    /// How long you've been here with news from `at`.
    private func newsAge(_ at: Int64, _ now: Int64) -> Int64 { now - max(at, newsWaitsFrom ?? at) }

    /// The pips, their names and numbers, the watched one and every agent
    /// for the `state`, with one agent or more, while something needs you
    /// too.
    func watchFields(into snapshot: inout BoardState, at now: Int64) {
        let order = pipOrder(at: now)
        pipsShown = Array(order.prefix(cardOrder(at: now).count > Self.rowPlaces ? Self.rowPlaces - 1 : Self.rowPlaces))
        guard !order.isEmpty else { return }
        let (shown, _, working, _) = groups(at: now)
        let busy = Set(working.map(\.key))
        let showing = Set(cards.showing(in: cardOrder(at: now), at: now))
        let watching = watched(at: now)
        tidyUnseen(watching: watching, busy: busy, at: now)
        snapshot.pips = order.map { BoardState.Pip(kind: pipKind($0, shown: shown, busy: busy, showing: showing, front: watching, at: now),
                                                         slot: slot(of: $0)) }
        let names = order.map(threadName(of:))
        let columns = cardOrder(at: now).count > 3 ? Self.tightRowColumns : Self.rowColumns
        snapshot.pipNames = order.map { $0 == watching ? "" : label(of: $0, among: names, columns: columns) }
        snapshot.pipIds = order.map { rows[$0] ?? 0 }
        let every = cardOrder(at: now).count
        snapshot.everyAgent = every > order.count ? every : nil
        if let w = watching, let at = order.firstIndex(of: w), visibleSessions[w] != nil {
            snapshot.watch = at
            snapshot.watchName = watchLabel(of: w, columns: Self.lineColumns(snapshot.pips[at].kind))
        }
    }
}

extension SessionTracker.Session {
    /// What Boop calls the thread: its own title, else where it works
    /// (`Narration.place`), else its agent. Nothing another thread does
    /// changes it.
    var called: String {
        if let title = BoardState.boardName(name)?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty { return title }
        return Narration.place(workspace: workspace, project: project) ?? agent.rawValue
    }
}

extension Character {
    var isWord: Bool { isLetter || isNumber }
}
