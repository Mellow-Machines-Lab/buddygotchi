import AgentHooks
import Foundation
import MellowHarness

/// One event with its line, as Boop's pipeline reports what an input made:
/// for `debug.jsonl`'s `view` lines, replays and
/// tests. MellowHarness keeps the line itself; this
/// adds what Boop worked out about it.
public struct ViewEvent: Equatable, Sendable {
    /// The `seq` of the event it is.
    public var id: Int
    public var type: Event.Kind
    public var phase: Event.Phase?
    /// The raw events it came from; the last is the one that made it.
    public var from: [Int]
    public var ts: Int64
    public var line: String
    public var notes: [String] = []
    /// Whether it wakes the brain: its kind's `wake`, a brain, and nothing
    /// holding it back when it came.
    public var wakesBrain: Bool
    /// The thread it's about, as the view keys threads; nil for pokes,
    /// what you said and idle check-ins.
    public var about: String?
    /// For logs, evals and tests; the brain never sees them.
    public var facts: [String: JSONValue] = [:]

    /// The raw event that made it.
    public var seq: Int { from.last ?? 0 }

    /// `turn end`, `tool wait`, `poke`: its type and phase.
    public var name: String { phase.map { "\(type.rawValue) \($0.rawValue)" } ?? type.rawValue }

    /// The view event as one JSON object, for `debug.jsonl`.
    public var json: [String: Any] {
        var o: [String: Any] = ["id": id, "type": type.rawValue, "from": from, "line": line, "notes": notes,
                                "wakes_brain": wakesBrain, "facts": facts.mapValues(\.foundation)]
        if let phase { o["phase"] = phase.rawValue }
        return o
    }

    /// `turn end · claude finished …`, for debug mode and replays.
    public var summary: String {
        "\(name)\(wakesBrain ? "" : " (no pass)") · \(line)" + notes.map { " · \($0)" }.joined()
    }
}

/// Boop's lines: MellowHarness's transforms for the
/// kinds the brain hears of, their wakes and holds, and the check-ins'
/// timed checks, registered on MellowHarness's `Harness` (`register`). Each line
/// is a function of the log up to its event: the agents' lines need each
/// thread's turn so far (which turn, how long, its tool calls, failure
/// runs), which a fold of the log keeps (`Fold`), caught up to whatever
/// event it's asked about, so its answer depends on the log alone. Its
/// sessions are agent-hooks' `SessionTracker`, as the core's are, fed the
/// same events and run to the same times, so the two agree (the tests hold
/// them to it at every event); the fold adds only what each turn did. It
/// is a table of its own so that a line can be worked out again from the
/// log, at any event: the core's knows only now. The rest look back at the log. Touched only on
/// the runtime's queue.
public final class TranscriptView {
    /// What a thread's turn did, which the session table doesn't keep:
    /// its tool calls, topics and checks, and each check's failures in a
    /// row.
    struct Counts {
        /// This turn's tool calls, and how many failed.
        var tools = 0
        var toolsFailed = 0
        /// What this turn called, for its mode, and the mode the last
        /// finished turn ended in.
        var calls = TurnMode.Calls()
        var ended: TurnMode?
        /// The lines this turn's edits added and removed: counts, never
        /// the text.
        var linesAdded = 0, linesRemoved = 0
        /// This turn's topics, in the order first seen, with their last state.
        var topicStates: [(topic: String, state: String)] = []
        /// A topic that passed after failing this turn.
        var comeback: String?
        /// This turn's latest such pass, or push that went out: its event,
        /// when, and the Moment that answered it, while that Moment hasn't
        /// failed to play.
        var cheered: (seq: Int, at: Int64, did: Int?, push: Bool)?
        /// This turn's latest topic, and its last check and whether it failed.
        var topic: String?
        var check: (topic: String, failed: Bool)?
        /// Failures in a row of each check topic, across turns.
        var failRuns: [String: InARow] = [:]
        /// This turn's failed checks, which a failed finish counts.
        var checksFailed = 0
        /// This turn's checks that passed after failing.
        var fixes = 0
        /// How this turn's last push came out (`pushFailedFact`, `pushOutFact`).
        var push: Bool?
        /// Whether the thread's last push failed, in whichever turn.
        var pushDown = false
        /// Quick wins in a row on the thread, across turns: finishes done
        /// in under `quickWinMs`.
        var wins = InARow()
        /// Failed turns in a row on the thread, across turns: any other
        /// finish ends the run (`failsInARowFact`).
        var failsInARow = 0
        /// The calls that climb the work stream's failure ladder.
        var failing = InARow()
        /// Whether your prompt for this turn sounded fed up (`fedUpFact`).
        var fedUp = false
        /// This turn's working check-ins.
        var checkIns = 0
        /// The work stream's moments that hit Boop this turn
        /// (`WorkStream.hits`), and how many of them a line has said.
        var hits: [String] = []
        /// How long this turn has waited on you: no work of its own.
        var waitedMs: Int64 = 0
        var hitsSaid = 0
    }

    /// A thread as the lines name it: its session's agent, project and
    /// workspace, and the turn it's on.
    struct Thread {
        var agent: Agent
        var id: String
        var project = "unknown"
        var workspace: String?
        var turn = 0

        var name: String { workspace ?? project }

        init(_ s: SessionTracker.Session) {
            self.init(agent: s.agent, id: s.id)
            project = s.project
            workspace = s.workspace
            turn = s.turn.number
        }

        /// A session the fold doesn't hold.
        init(agent: Agent, id: String) {
            self.agent = agent
            self.id = id
        }
    }

    /// Everything the lines need from the log so far, folded in order:
    /// a cache of a function of the log, never saved.
    struct Fold {
        /// The sessions, and what each one's turn did.
        var sessions: SessionTracker
        var counts: [String: Counts] = [:]
        /// The runs of pokes, of tickles and of shakes going on.
        var pokes = InARow(), tickles = InARow(), shakes = InARow()
        /// The away you haven't come back from, paired as the memory
        /// reader pairs it.
        var away = AwayAndBack()
        /// The newest dream not yet told (a `dream` event): the day's first
        /// hello tells it (`told`).
        var untold: Event?
        /// When the day's first hello came: one cut short may tell its
        /// dream once more for `retellMs`.
        var firstHelloAt: Int64?
        /// When a line last began to tell it, played through or not.
        var toldAt: Int64?
        /// The line that's telling it, until the moment it brought has
        /// played: its event, the moment's `did`, once one started, and
        /// whether it's the second try.
        var telling: (seq: Int, did: Int?, again: Bool)?
        /// The Boop day you last showed up on.
        var shownUp: String?
        /// The Boop day whose hello a request that needs you held off.
        var helloOwed: String?
        /// Your coming back, when a request held its hello off: it plays
        /// once nothing needs you.
        var backOwed: (line: Line, at: Int64)?
        /// Since when it lies face down, from the touch until anything
        /// that says it doesn't (`faceDown(_:)`); nil face up.
        var faceDownSince: Int64?
        /// The last agent event, poke, thing you said or coming back.
        var lastActivityAt: Int64?
        /// When the screen last locked, for the next lock's line, and
        /// whether it's locked now; and when you last came to the Mac, by
        /// an unlock or back from an away.
        var lastLockAt: Int64?
        var locked = false
        var cameAt: Int64?
        /// The last event folded, and whether the last agent event had a
        /// line: a request it answered says so only when it didn't.
        var at = 0
        var lastAgentLined = false
        /// The finishes whose last message's reading comes next, by
        /// session: its line, which the reading's adds to.
        var unread: [String: Line] = [:]
        /// The sessions whose "needs you" shows. When the last clears,
        /// bring back one missed finish, a failure before a win.
        /// Keep the time and the kind shown. By the time an answer
        /// arrives the session tracker has cleared its askers.
        var showing: [String: (at: Int64, kind: BoardState.Attention.Kind?)] = [:]
        var missed: (key: String, line: Line, at: Int64)?
        /// The latest finish that could wake the brain, by the events that
        /// carry it, and its moment once made (`finishPlayed`): cut or
        /// refused while another's request shows, it's `missed` too.
        var finish: (seqs: Set<Int>, did: Int?, key: String, line: Line, at: Int64)?
        /// The turns that finished while you were away, for your coming back
        /// (`Notices.whileAway`).
        var whileAway: [(agent: String, thread: String, failed: Bool)] = []
        /// The gold rushes that played on a Boop day.
        var golds: (day: String, count: Int) = ("", 0)
        /// The threads with a prompt on Boop's day `promptedDay`.
        var promptedDay: String?
        var promptedToday: Set<String> = []
        /// Each session's latest check or finished turn, by how it came
        /// out, for what Boop says when you ask (`StatusReply`).
        var results: [String: StatusReply.Result] = [:]
        /// Each session's latest result of each check, by topic: a turn's
        /// own result takes the place of the check in `results`, not here.
        var checks: [String: [String: StatusReply.Result]] = [:]
        /// What your latest prompt to each session asked for, its reading's
        /// kind, for "what's it doing?" (`StatusReply`).
        var asked: [String: PromptReading.Kind] = [:]

        /// Its tracker never asks whether an agent's process runs or its
        /// thread was archived: the core records a session that's gone as
        /// its end (`Core.sessionGone`), and one whose agent is gone as its
        /// turn stopping (`Core.agentGone`), so the fold depends on the log
        /// alone.
        init(place: @escaping (String) -> Place) {
            sessions = SessionTracker(place: place, isRunning: { _ in true }, archive: { _ in .open })
        }
    }

    /// The personality's settings: how often the working check-in comes
    /// and which tool uses wake the brain.
    public let rules: Personality.Rules
    let place: (String) -> Place
    var fold: Fold
    /// How many times the fold started over, asked about an event it had
    /// already folded (tests): never in the loop, whose transforms come in
    /// order, and a start over would miss what has aged out of memory.
    var refolds = 0
    /// Each signal's derived facts, by its seq (`derived`): a cache of a
    /// function of the log, never saved.
    var derivedFacts: [Int: Derived.Facts] = [:]

    /// The working check-in's schedule, Boop's own timer:
    /// when it's next due, nil until work starts and again once Boop starts
    /// a reaction (the newest `react` start it has seen), with its random
    /// waits.
    var nextWorkBeatAt: Int64?
    /// The idle check-in's schedule: the activity it follows, and when it's
    /// next due, drawn after that activity and after each check-in.
    var idleBeat: (after: Int64, due: Int64)?
    var reactSeen = 0
    var rng: SplitMix64

    public init(rules: Personality.Rules = Personality.Rules(), seed: UInt64 = 1,
                place: @escaping (String) -> Place = { Place.at(cwd: $0) }) {
        self.rules = rules
        self.place = place
        fold = Fold(place: place)
        rng = SplitMix64(seed: seed)
    }

    /// The topics whose failing command fails a turn.
    static let checks: Set<String> = ["tests", "build", "deploy"]

    /// A failed call that takes the work stream's failure ladder to this
    /// rung or the next (the third bonk, then the throw) is a line that wakes
    /// the brain: a stray failure is only a bonk, and past the top rung
    /// the bonks go quiet again.
    public static let wakingRungs = 3...4

    /// A finish done in under this is a quick win, which its line counts
    /// in a row (`InARow`).
    public static let quickWinMs: Int64 = 5 * 60_000

    /// A poke within this of the one before is another in a row.
    public static let inARowMs: Int64 = InARow.Kind.pokes.gapMs!
    /// The brain's reaction to this many pokes in a row or more answers the
    /// run; to fewer, the pokes after it still wake the brain, so Boop can
    /// go from glad to miffed to grumpy.
    public static let answersRunFrom = 3
    /// For this long after the last agent event, poke, thing you said or
    /// coming back, or your last key or mouse where that is known
    /// (`lastInputAt`), while you're at the Mac, the
    /// idle check-in comes at the personality's `idle_heartbeat` pace
    /// instead: an idle check-in, so Boop has something to fidget at
    /// while you're around.
    public static let idleWindowMs: Int64 = 2 * 60 * 60 * 1000
    // MARK: - Registration

    /// Each kind's `wake`: what you said goes ahead
    /// of a finished turn, which goes ahead of the rest. A finish whose
    /// last message is being read keeps its line but waits for its
    /// reading to wake the brain (`hold`). Of the check-ins only the idle
    /// one wakes it: the working one is the rules' (`ruled`).
    public static let wakes: [String: Int] = [
        "prompt": 0, "turn_end": 1, "last_message": 1, "tool_end": 0, "poke": 0, "talk": 2, "presence_end": 0,
        "heartbeat": 0, "needs_you_end": 0, "gesture": 0, "act_start": 0, "act_end": 0,
    ]

    /// The kinds with lines that never wake the brain: a turn's start,
    /// which its prompt's reading speaks for; a BOOT press that opens an
    /// agent, the board's own reaction, as a tap that opens a thread is; an
    /// invite's end, whose payoff the board already played; and with
    /// `ruled`, what the rules answer whole, what Boop noticed of your day
    /// among it: a wake would let a signal pass ahead of a pending poke or
    /// coming back, even one later held.
    public static let quiet = ["turn_start", "presence_start", "needs_you_start", "press", "growth", "invite", "heard"] + ruled

    /// A signal's kinds: a condition's start and end, and one that just
    /// happens.
    public static let signals = ["signal", "signal_start", "signal_end"]

    /// The kinds the rules answer with a Moment of their own and no pass
    /// (`MomentOutput.ruled`): your lock and unlock, another buddy's
    /// gesture, and a signal (one that's news only right away at once with
    /// its noticing, the rest at the next check-in, `NoticingRules`). The working check-in is
    /// theirs too, of a kind the idle one shares (`ruledCheckIn`).
    public static let ruled = ["lock_start", "lock_end", "world"] + signals
    public static let ruledCheckIn = "heartbeat"

    /// The kinds of your coming back to the Mac: back from away, and your unlock.
    public static let backs: Set<String> = ["presence_end", "lock_end"]

    /// Whether `e` is the rules' to answer, never the brain's.
    public static func isRuled(_ e: Event) -> Bool {
        e.type == .lock || e.type == .world || e.type == .signal || (e.type == .checkIn && e.specificType == "working")
    }

    /// Registers Boop's lines, wakes, holds and check-ins on `h`. Weakly:
    /// a harness its runtime let go of may still tick once, and does nothing.
    /// `needsYou` says why nothing but what you said may wake the brain now
    /// (something needs you on the board), or nil.
    public func register(on h: Harness, needsYou: @escaping () -> String?) {
        for (kind, wake) in Self.wakes {
            h.input(kind, wake: wake) { [weak self] e, log in self?.line(e, log) }
            h.hold(kind) { [weak self] e, log in self?.hold(e, log, needsYou: needsYou) }
        }
        for kind in Self.quiet {
            h.input(kind) { [weak self] e, log in self?.line(e, log) }
        }
        h.tick { [weak self] now, log in self?.checkIn(at: now, log) }
    }

    /// Why `e` may not wake the brain now, or nil if it may:
    /// nothing but what you said while something needs you; not a tap that
    /// opened a thread; and not a poke while the brain's reaction to its
    /// run is in progress, with the mood unchanged; and nothing but what
    /// you said while the buddy lies face
    /// down, which is do not disturb: the board would refuse a reaction.
    public func hold(_ e: Event, _ log: LogView, needsYou: () -> String?) -> String? {
        if e.type == .checkIn, e.specificType == "working" { return "the rules answer a working check-in" }
        return held(e, log, needsYou: needsYou)
    }

    /// Why nothing may answer `e` now, the brain or a rule's Moment
    /// (`MomentOutput.ruled`), or nil.
    public func held(_ e: Event, _ log: LogView, needsYou: () -> String?) -> String? {
        // What you say to Boop wakes the brain even while something needs
        // you; nothing else does, a poke included: then a tap opens the
        // waiting thread.
        if let type = e.type, type != .said, let why = needsYou() { return why }
        if Touch(e) == .facedown { return "\(name) is face down" }
        // An act's voice is for a push's result: a start only shows its
        // low sign, and a check's result has a line of its own when it
        // matters (a failure, a pass after one).
        if e.type == .act, e.phase == .start { return "the low sign names the command" }
        if e.type == .act, e.specificType != "push" { return "a check's result is its own line" }
        if e.type == .act, e["passed"]?.bool == false, e["topic"]?.string.map(Self.checks.contains) == true {
            return "the check's failure is its own line"
        }
        if e.type == .world, e["plays"]?.bool == false { return "past the hour's world moments: the World tab counts it" }
        if e[PromptIntake.readingFollows]?.bool == true { return "its reading wakes the brain" }
        // Folded up to `e`, `e` included: a touch on the screen, a new
        // link or face down's age says it isn't face down now.
        for x in log.events(after: fold.at) where x.seq <= e.seq { _ = take(x) }
        if fold.faceDownSince != nil, e.type != .said { return "\(name) is face down" }
        // A chat turn's finish is for you: with nobody at the Mac it plays
        // nothing, and nothing of it waits for your return.
        if (e.type == .turn && e.phase == .end) || e.type == .lastMessage, fold.away.since != nil || fold.locked,
           let key = Self.about(e, facts: nil), fold.counts[key]?.ended == .chat {
            return "nobody's at the Mac for a chat turn's finish"
        }
        guard e.type == .poke else { return nil }
        if log.dids(for: e.seq).contains(where: { $0.action == Core.openThread }) { return "the tap opened a thread" }
        if pokesAnswered(e, log) { return "\(name) is answering these pokes" }
        return nil
    }

    /// Whether the kinds `keeps` names have lines: turns'
    /// starts and ends, "needs you", pokes, what you said, you stepping
    /// away and coming back, locks and unlocks, and check-ins, and tool
    /// calls' ends when notable.
    public static func keeps(_ type: Event.Kind?, _ phase: Event.Phase?, notable: Bool) -> Bool {
        switch (type, phase) {
        case (.turn?, .start?), (.turn?, .end?), (.tool?, .wait?), (.poke?, nil), (.press?, nil), (.gesture?, nil), (.said?, nil), (.prompt?, nil),
             (.lastMessage?, nil), (.checkIn?, nil),
             (.presence?, .start?), (.presence?, .end?), (.lock?, .start?), (.lock?, .end?),
             (.needsYou?, .start?), (.needsYou?, .end?): true
        case (.tool?, .end?): notable
        default: false
        }
    }

    // MARK: - Folding

    /// Folds the log's events up to (not including) `seq` that the fold
    /// hasn't: all of them from the start again if it's past there.
    func catchUp(before seq: Int, _ log: LogView) {
        if fold.at >= seq {
            fold = Fold(place: place)
            refolds += 1
        }
        for e in log.events(after: fold.at) where e.seq < seq { _ = take(e) }
    }

    /// Folds everything in `log`.
    func catchUp(_ log: LogView) {
        for e in log.events(after: fold.at) { _ = take(e) }
    }

    /// The line for `e`, from the log before it (a transform), with `e`
    /// folded in.
    public func line(_ e: Event, _ log: LogView) -> Line? {
        catchUp(before: e.seq, log)
        let line = take(e)
        return e.type == .signal ? signal(e, log) : line
    }

    /// The derived facts of the signal `e` (`Derived.facts`), worked out
    /// once from the log: its line's and a noticing's alike. The same with
    /// the log before `e` or with it in. `signals`, the log's signals, if
    /// already fetched (`LogView.signals`).
    public func derived(_ e: Event, _ log: LogView, signals: [Event]? = nil) -> Derived.Facts? {
        if let known = derivedFacts[e.seq], e.seq != 0 { return known }
        guard let facts = Derived.facts(e, log, signals: signals, time: time) else { return nil }
        guard e.seq != 0 else { return facts }
        // What has aged out of the log ages out of here, now and then:
        // once it holds twice what it kept last time, at least `derivedKept`.
        if derivedFacts.count >= derivedPruneAt, let first = log.events.first?.seq {
            derivedFacts = derivedFacts.filter { $0.key >= first }
            derivedPruneAt = max(Self.derivedKept, 2 * derivedFacts.count)
        }
        derivedFacts[e.seq] = facts
        return facts
    }

    /// When you last touched the Mac, or nil while nothing has said so
    /// (`Core.lastInputAt`): the app's to say.
    public var lastInputAt: () -> Int64? = { nil }

    /// How many signals' derived facts are kept before the old are let go.
    static let derivedKept = 512
    var derivedPruneAt = derivedKept

    /// A signal's line: what it is, and its counts where they matter, with
    /// its labels, its own facts and the derived ones (`Derived`).
    func signal(_ e: Event, _ log: LogView) -> Line? {
        guard let r = Signal.Report(e) else { return nil }
        let derived = self.derived(e, log) ?? Derived.Facts()
        // Only the facts its entry allows, again: whatever logged it. A
        // condition's `since` pairs its end with its start; the brain
        // reads how long it lasted instead.
        var facts = r.allowedFacts.merging(derived.json) { _, new in new }
        facts[Signal.sinceFact] = nil
        facts[Signal.sortKey] = .string(r.labels.sort.rawValue)
        facts[Signal.aboutKey] = .string(r.labels.about.rawValue)
        facts[Signal.weightKey] = .string(r.labels.weight.rawValue)
        return Line(EventLine.signal(r, derived: derived, name: name), facts: facts)
    }

    /// The clock Boop's days go by: the pipeline's, before the first event.
    var time = LocalTime()

    /// The buddy's name: the pipeline sets it, before the first event.
    var name = CharacterPack.active.name

    /// Folds one event and returns its line, if it has one, with the
    /// dream under it when it's the one that tells it (`told`).
    func take(_ e: Event) -> Line? {
        faceDown(e)
        if e.type == .dream {
            fold.at = max(fold.at, e.seq)
            fold.untold = e
            fold.toldAt = nil
            fold.telling = nil
            return nil
        }
        played(e)
        reactedToWin(e)
        finishPlayed(e)
        return hello(foldLine(e), e)
    }

    /// App log lines: the pipeline sets them.
    var note: (String) -> Void = { _ in }

    /// Face down forgotten this long after the board said it, at the next
    /// event, if nothing said so before: half a day, longer than any
    /// meeting or afternoon of do not disturb, so only an end the Mac
    /// never heard reaches it. Too late costs everything: every pass is
    /// held, and Boop goes quiet. Too early costs little: the board itself
    /// refuses every Moment while it lies face down.
    public static let faceDownForgetMs: Int64 = 12 * 60 * 60_000

    /// Whether it lies face down now, where nothing it does is seen.
    var isFaceDown: Bool { fold.faceDownSince != nil }

    /// Follows face down, as a function of the log: from the board's
    /// `facedown` until its end, a new link or hello (the Mac no longer
    /// knows which way up the board lies, and the board says it again if
    /// it still lies face down), what the board can't do face down
    /// (`turnedUp`), or `faceDownForgetMs`.
    func faceDown(_ e: Event) {
        if e.type == .gesture, e.specificType == Touch.facedown.rawValue {
            fold.faceDownSince = e.phase == nil ? e.at : nil
        } else if e.type == .link || Self.turnedUp(e) {
            fold.faceDownSince = nil
        } else if let since = fold.faceDownSince, e.at - since > Self.faceDownForgetMs {
            fold.faceDownSince = nil
            note("view: face down since \(time.day(since)) \(time.clock(since)), over \(Self.faceDownForgetMs / 3_600_000) h with no end heard: forgotten")
        }
    }

    /// Whether `e` says the board isn't lying face down, which the board
    /// senses only face up, whatever the Mac last heard:
    /// - a pick-up and its put-down: the motion sensor finds no pick-up
    ///   while it lies face down, so it was turned up first;
    /// - a finger on the screen, which lies against the desk face down: a
    ///   poke (not BOOT's), a stroke, a hold, a swipe, a finger held on
    ///   the needs-you screen, a row picked in the drawer, an invite
    ///   answered.
    /// Not a shake or a thump, which the sensor feels face down too. Not BOOT, on
    /// the board's edge, nor push-to-talk on it. The board's tilt never
    /// reaches the Mac.
    static func turnedUp(_ e: Event) -> Bool {
        switch e.type {
        case .poke?: e["src"]?.string != Core.buttonSource
        case .gesture?: ![.shake, .thump].contains(Touch(rawValue: e.specificType))
        case .press?: e.specificType == Core.drawerPick
        case .invite?: Touch.answering(e) != nil
        default: false
        }
    }

    /// Your hello, as its line's facts: the one place that says what comes
    /// with you showing up (your coming back or, with none, a touch), which
    /// `MomentRule.hello` reads. The first time on a Boop day is marked
    /// (`firstTodayFact`): that hello plays whole, and the narration leads
    /// with the day's count, and is marked again while Boop feels close to
    /// you (`closeFact`). And at most one extra, the first that's there:
    /// on that first time, a special day's words (`daySignFact`), which
    /// the pack's steering says or lets go by (`Signs.specialDay`); else the
    /// dream (`told`); else what happened while you were away,
    /// which your coming back's line already carries (`noticedFact`).
    ///
    /// A request that needs you holds the screen, so no hello plays: the
    /// day's is kept for the next time you show up that day (`owedFact`).
    func hello(_ line: Line?, _ e: Event) -> Line? {
        guard var line, Self.showsUp(e), fold.away.since == nil else { return line }
        let today = time.boopDay(e.at)
        let first = fold.shownUp != today
        fold.shownUp = today
        if first { fold.firstHelloAt = e.at }
        if holdsScreen() {
            if first {
                fold.helloOwed = today
                line.facts[Self.firstTodayFact] = true
            }
            if e.type == .presence, MomentRule.backSpeaks(line.facts) { fold.backOwed = (line, e.at) }
            return line
        }
        let owed = fold.helloOwed == today
        fold.helloOwed = nil
        if owed { line.facts[Self.owedFact] = true }
        return greeted(&line, e, first: first || owed)
    }

    /// The hello that plays: whole at the `first` of the day, with its one extra.
    private func greeted(_ line: inout Line, _ e: Event, first: Bool) -> Line? {
        if first { line.facts[Self.firstTodayFact] = true }
        if first, feelsClose() { line.facts[Self.closeFact] = true }
        if first, let sign = daySign(e.at) {
            line.facts[Self.daySignFact] = .string(sign)
            line.facts[Self.noticedFact] = nil
            // The day had its one extra: at lunch a dream is old news.
            fold.untold = nil
            return line
        }
        return told(line, e)
    }

    /// Today's special day's sign at a time, or nil: the pipeline sets it,
    /// from the core's calendar.
    var daySign: (Int64) -> String? = { _ in nil }

    /// Whether Boop is in an upset mood now: the runtime sets it, from the
    /// transcript's mood.
    var upset: () -> Bool = { false }

    /// Whether a request that needs you holds the screen: the pipeline
    /// sets it, from the core.
    var holdsScreen: () -> Bool = { false }

    /// The agent the screen follows at a time: the pipeline sets it, from
    /// the core.
    var front: (Int64) -> String? = { _ in nil }

    /// Whether Boop feels close to you now, or adores you: the pipeline
    /// sets it, from the core's closeness.
    var feelsClose: () -> Bool = { false }

    /// A line's fact: Boop feels close to you at the first hello of its
    /// day, which is then a size bigger (`MomentRule.hello`).
    public static let closeFact = "close"

    /// A line's facts: it's the first time you show up today, and the
    /// special day's words that hello may hold up.
    public static let firstTodayFact = "first_today", daySignFact = "day_sign"

    /// A line's fact: this first hello of the day comes later than you did,
    /// since a request held the screen then. It says nothing of when your
    /// day starts.
    public static let owedFact = "hello_owed"

    /// The fact on your coming back's line when it comes with your answer
    /// to the request that held it off.
    static let backFact = "back_owed"

    /// Whether the line with `facts` at `e` is you back at the Mac.
    static func comesBack(_ e: Event, _ facts: [String: JSONValue]) -> Bool {
        (e.type == .presence && e.phase == .end) || facts[backFact] == true
    }

    /// Whether `e` is you showing up: back at the Mac, or a touch.
    static func showsUp(_ e: Event) -> Bool { (e.type == .presence && e.phase == .end) || Yours.touch(e) }

    /// How long after the day's first hello another may still tell the
    /// dream that one didn't get to.
    static let retellMs: Int64 = 60 * 60_000

    /// How long after a hello began to tell the dream another may try
    /// again: past the run of pokes that cut it short, and past a pass's
    /// deadline.
    static let retellAfterMs: Int64 = 10 * 60_000

    /// Follows the moment that tells the dream: played through, or cut
    /// short a second time, the dream is behind it. Cut short the first
    /// time (by your next poke's answer, a needs-you), refused or never
    /// sent, it's still to tell.
    func played(_ e: Event) {
        guard e.fromHarness, e.action == MomentOutput.outputName, let telling = fold.telling, let about = e.about else { return }
        if e.kind == Event.did, about == telling.seq {
            if e["ok"]?.bool == true { fold.telling?.did = e.seq } else { fold.telling = nil }
        } else if e.kind == Event.ended, about == telling.did {
            if e["outcome"]?.string == "done" || telling.again { fold.untold = nil }
            fold.telling = nil
        }
    }

    /// How soon after a fix or a push a finish is still the same win: the
    /// Moment that answered it is on the face, or only just gone.
    static let cheeredJustNowMs: Int64 = 60_000

    /// Counts a big win's Moment, and follows the Moment that answers a check passing after failing, or a
    /// push, as `played` follows the telling's: made, it stands for that
    /// win, unless it failed to play (cut by a needs-you, refused, never sent).
    func reactedToWin(_ e: Event) {
        guard e.fromHarness, e.action == MomentOutput.outputName, let about = e.about else { return }
        if e.kind == Event.did, e[MomentOutput.goldFact]?.bool == true, e["ok"]?.bool != false {
            let today = time.boopDay(e.at)
            fold.golds = (today, (fold.golds.day == today ? fold.golds.count : 0) + 1)
        }
        for (key, c) in fold.counts {
            guard let win = c.cheered else { continue }
            if e.kind == Event.did, about == win.seq {
                fold.counts[key]?.cheered?.did = e["ok"]?.bool == true ? e.seq : nil
            } else if e.kind == Event.ended, about == win.did, e["outcome"]?.string != "done" {
                fold.counts[key]?.cheered?.did = nil
            }
        }
    }

    /// Tells the dream not yet told at the day's first hello: your coming
    /// back or, with none, your first touch (a poke or a care gesture).
    /// Never a prompt (it has its own sign), a word to the buddy (its
    /// reply's sign), an agent's event or a check-in, so it never plays to
    /// an empty room. It stays untold until the moment has played
    /// (`played`): cut short, by your next poke or a needs-you, it gets one
    /// more try, at a later showing up: `retellAfterMs` on at the earliest,
    /// within `retellMs` of the first, and never while Boop is upset. A
    /// dream is no answer to a run of pokes. Its facts say which dream, for
    /// the memory to mark it told, the reason and the dream's signs.
    func told(_ line: Line, _ e: Event) -> Line {
        var line = line
        // One dreamed since the day's first hello waits for the next day's.
        guard let dream = fold.untold, let helloAt = fold.firstHelloAt, helloAt >= dream.at else { return line }
        guard e.at - helloAt <= Self.retellMs else {
            fold.untold = nil
            return line
        }
        guard let about = (dream["about"] ?? dream["weekday"])?.string, let sentence = dream["sentence"]?.string else { return line }
        if fold.telling?.did != nil { return line }
        if let last = fold.toldAt, e.at - last < Self.retellAfterMs || upset() { return line }
        fold.telling = (e.seq, nil, fold.toldAt != nil)
        fold.toldAt = e.at
        let told = EventLine.dreamed(about: about, sentence: sentence, name: name)
        line.notes.append(told)
        line.facts["dream_day"] = dream["day"] ?? .null
        line.facts["dream_tags"] = dream["tags"] ?? .array([])
        line.facts[Self.dreamToldFact] = .string(told)
        line.facts["dream_fact"] = dream["fact"] ?? .null
        line.facts[Self.noticedFact] = nil
        return line
    }

    /// Folds one event and returns its line, if it has one. The sessions'
    /// timers run to every event's time first, as the core's replay runs
    /// them.
    func foldLine(_ e: Event) -> Line? {
        fold.at = max(fold.at, e.seq)
        if e.kind == Event.did, e.action == WorkStream.action {
            // A word of the work stream that came forward: no line, and
            // counted for the turn's lines when it hit Boop.
            if let style = e["as"]?.string, WorkStream.hits.contains(style), let key = e["session"]?.string,
               fold.counts[key] != nil || fold.sessions.sessions[key] != nil {
                fold.counts[key, default: Counts()].hits.append(style)
            }
            return nil
        }
        if let a = AgentEvent(e) {
            let line = agentEvent(a, elsewhere: e[Core.elsewhere]?.bool == true)
            fold.lastAgentLined = line != nil
            // A finish whose last message is being read keeps its line for
            // its reading's to add to, and shows none of its own: HISTORY
            // has the one line for the finish, not the same twice.
            if let line, a.kind == .turn, a.phase == .end, e[PromptIntake.readingFollows]?.bool == true {
                fold.unread[a.key] = line
                return nil
            }
            if let line, a.kind == .turn, a.phase == .end { noteMissed(line, key: a.key, e) }
            return line
        }
        advance(to: e.at)
        switch e.type {
        case .session?, .turn?, .tool?, .subagent?: return nil
        case .poke?: return poke(e)
        case .press?:
            noteActivity(e.at)
            return Line(e.specificType == Core.drawerPick ? EventLine.picked(name: name) : EventLine.pressed(name: name))
        case .prompt?:
            return promptRead(e)
        case .lastMessage?:
            return messageRead(e)
        case .gesture?:
            noteActivity(e.at)
            if e.specificType == Core.dismissGesture { return Line(EventLine.dismissed(name: name), facts: ["gesture": .string(e.specificType)]) }
            if Touch(e) == .shake { return shake(e) }
            return (Touch.Way(e).map { $0.line(name: name) + "." } ?? Touch(e)?.line(name: name)).map { Line($0, facts: ["gesture": .string(e.specificType)]) }
        case .said?: return talk(e)
        case .invite?:
            guard let end = Moment.Invite.End(rawValue: e.specificType),
                  let pose = Skit.Invite.Pose(rawValue: e["pose"]?.string ?? ""),
                  let touch = Skit.Invite.Touch(rawValue: e["touch"]?.string ?? "") else { return nil }
            if end.isYours { noteActivity(e.at) }
            return Line(EventLine.invite(end, pose, touch, name: name), facts: ["invite": .string(end.rawValue)])
        case .presence?: return presence(e)
        case .lock?: return lock(e)
        case .checkIn?: return checkIn(e)
        case .needsYou?: return needs(e)
        case .heard?:
            guard let heard = WriterAnswer.Heard(rawValue: e.specificType) else { return nil }
            return Line(EventLine.heard(heard, at: (e["at"]?.string).flatMap(WriterAnswer.Target.init(rawValue:)), name: name),
                        facts: ["heard": .string(heard.rawValue)])
        case .growth?:
            let level = e["level"]?.int.map(Int.init), ring = e["ring"]?.bool == true
            return Line(EventLine.grew(level: level, ring: ring, name: name), facts: level.map { ["level": .int(Int64($0))] } ?? [:])
        case .world? where e.specificType == World.leagueKind:
            guard let place = e["place"]?.int, let xp = e["xp"]?.int else { return nil }
            return Line("Last week \(name) came \(World.ordinal(Int(place))) in the league, with \(xp) XP.",
                        facts: ["world": .string(World.leagueKind), "place": .int(place), "xp": .int(xp)])
        case .world?:
            let counts = WorldGestures.counts(of: e)
            guard let (kind, count) = counts.first else { return nil }
            return Line(World.sentence(counts, from: (e["from_region"]?.string).flatMap(World.Region.init(rawValue:)),
                                       by: e["from_name"]?.string, held: e["held"]?.bool == true, name: name),
                        facts: ["world": .string(kind.rawValue), "count": .int(Int64(count))])
        case .act?:
            guard let key = e["session"]?.string, let s = fold.sessions.sessions[key] else { return nil }
            let t = Thread(s), agent = t.agent.rawValue, thread = threadLine(t)
            let pack = CharacterPack.active
            var again: Int64 = 0
            if e.phase == .end, e.specificType == "push" {
                let out = MomentOutput.pushed(e)
                fold.counts[key]?.cheered = out ? (e.seq, e.at, nil, true) : nil
                fold.counts[key]?.push = out
                if out { fold.counts[key]?.check = nil }
                if out, fold.counts[key]?.pushDown == true { again = 1 }
                fold.counts[key]?.pushDown = MomentOutput.pushFailed(e)
            }
            let text = e.phase == .start
                ? EventLine.actStarted(agent: agent, kind: WorkStream.actNamed(e), thread: thread, name: name, pack: pack)
                : EventLine.actEnded(agent: agent, kind: WorkStream.actNamed(e), thread: thread, passed: e["passed"]?.bool ?? true, name: name, pack: pack)
            return Line(text, facts: ["act": .string(e.specificType), "thread": threadFacts(t), "failed_before": .int(again)])
        // A signal's line reads the log (`signal(_:_:)`).
        case .signal?, .listen?, .dream?, .memory?, .link?, .card?, .noted?, nil: return nil
        }
    }

    // MARK: Agents

    /// Runs the sessions' timers due by `now` (`sparing`'s Codex request
    /// isn't shown: its event comes first), and lets go of what the turns
    /// of the sessions they forgot did.
    func advance(to now: Int64, sparing: String? = nil) {
        fold.sessions.advance(to: now, sparing: sparing)
        if let key = fold.missed?.key, fold.sessions.sessions[key] == nil { fold.missed = nil }
        if let key = fold.finish?.key, fold.sessions.sessions[key] == nil { fold.finish = nil }
        if fold.counts.keys.contains(where: { fold.sessions.sessions[$0] == nil }) {
            fold.counts = fold.counts.filter { fold.sessions.sessions[$0.key] != nil }
            fold.unread = fold.unread.filter { fold.sessions.sessions[$0.key] != nil }
            fold.results = fold.results.filter { fold.sessions.sessions[$0.key] != nil }
        }
        if fold.asked.keys.contains(where: { fold.sessions.sessions[$0] == nil }) {
            fold.asked = fold.asked.filter { fold.sessions.sessions[$0.key] != nil }
        }
    }

    func agentEvent(_ a: AgentEvent, elsewhere: Bool) -> Line? {
        let step = SessionFold.step(a)
        let now = a.at
        let key = a.key
        advance(to: now, sparing: key)
        let before = fold.sessions.sessions[key]
        // A hook that landed after its session ended, or a stale idle
        // notice, doesn't count.
        guard let change = fold.sessions.handle(a) else { return nil }
        // An agent gone stops its turn, and a session gone ends it, but
        // nobody did anything.
        let gone = a.hook == Core.agentGone || a.hook == Core.sessionGone
        if !gone { noteActivity(now) }
        guard let s = fold.sessions.sessions[key] else {
            fold.counts[key] = nil
            forgetFinish(key)
            fold.unread[key] = nil
            return nil
        }
        // A more specific hook can follow a notice, or one of several
        // askers can clear while another still waits in this session.
        if s.needsSince != nil, fold.showing[key]?.kind != nil {
            fold.showing[key]?.kind = Core.kind(of: s)
        }
        // A request, and a subagent's start, end or its own turn-level
        // hook, don't move the thread's turn; only the rules care.
        if step == .needsYou || SessionFold.subagentsOwn(a, step) { return nil }
        let t = Thread(s)
        var c = fold.counts[key] ?? Counts()
        defer { fold.counts[key] = c }
        if let since = before?.needsSince, s.needsSince == nil { c.waitedMs += max(0, now - since) }

        switch step {
        case .turnStart:
            forgetFinish(key)
            c.topic = nil
            resetCounts(&c)
            // The last finish's reading, if it's still to come, is too late:
            // the finish, which showed no line waiting for it, is heard
            // here, its plain line under this one.
            let missed = fold.unread.removeValue(forKey: key)
            return Line(EventLine.turnStart(agent: t.agent.rawValue, turn: t.turn, thread: threadLine(t)),
                        notes: missed.map { [$0.text] } ?? [], facts: ["thread": threadFacts(t)])
        case .activity:
            var topic = a.topic
            var line: Line?
            if case .callEnded = change {
                // A result may come without its call's topic: it's the
                // `PreToolUse`'s. One that landed after its turn ended
                // counts, but the turn stays over.
                let started = before?.turn.callStart(for: a)
                if topic == nil { topic = started?.topic }
                line = toolDone(&c, t, a, topic: topic, started: started?.at, elsewhere: elsewhere)
            }
            // A turn a call opens has counts of its own.
            if before?.turn.startedAt == nil, s.turn.startedAt != nil {
                forgetFinish(key)
                fold.unread[key] = nil
                resetCounts(&c)
            }
            switch change {
            case .callStarted(let call):
                c.calls.call(tool: call.tool, topic: call.topic, helper: !call.by.isEmpty, turn: s.turn.startedAt)
            case .callEnded(nil, _) where a.tool != nil:
                // A call seen only by its end did its work too.
                c.calls.call(tool: a.tool, topic: topic, helper: a.subagent != nil, turn: s.turn.startedAt)
            default:
                break
            }
            if let topic { c.topic = topic }
            // A red check speaks for the turn only until the agent does more
            // than look: from there it is old news.
            if case .callEnded = change, c.check?.failed == true, a.failed != true, topic != Topic.inspect,
               [.edit, .shell].contains(ToolKind.of(a.tool)) { c.check = nil }
            if let topic, let failed = a.failed, TranscriptView.checks.contains(topic) {
                c.check = (topic, failed)
                let result = StatusReply.Result(topic: topic, outcome: failed ? "failed" : "passed", at: now)
                fold.results[key] = result
                fold.checks[key, default: [:]][topic] = result
            }
            return line
        case .turnEnd, .turnFailed, .turnStopped:
            // A finish with no turn open (a second `Stop`, one after the
            // turn stopped, or the first Boop hears from a session)
            // finishes nothing the fold saw.
            guard case .turnEnded(_, endedTurn: true) = change, let started = before?.turn.startedAt else { return nil }
            // An agent gone finished nothing: its turn just stops.
            if gone {
                c.check = nil
                return nil
            }
            let check = c.check
            c.check = nil
            // A turn the fold joined partway (it never saw a prompt) isn't
            // told: it can't say how long it ran or what it did.
            guard t.turn > 0 else { return nil }
            let outcome: String
            switch step {
            // Cut off, the turn couldn't go on: nothing went wrong in it.
            case .turnFailed where a.error.map(MomentRule.cutOffErrors.contains) == true: outcome = "stopped"
            case .turnFailed: outcome = "failed"
            case .turnStopped: outcome = "stopped"
            default: outcome = check?.failed == true ? "failed" : "done"
            }
            fold.results[key] = StatusReply.Result(topic: nil, outcome: outcome, at: now)
            c.failsInARow = outcome == "failed" ? c.failsInARow + 1 : 0
            // Only work waits for you, and counts in a run of quick wins:
            // a chat turn is neither.
            // Waiting on you is no work: neither the mode nor the length has it.
            let worked = max(0, now - started - c.waitedMs)
            let mode = c.calls.mode(turn: started, at: started + worked)
            c.ended = mode
            if mode == .work {
                if fold.away.since != nil { fold.whileAway.append((t.agent.rawValue, threadLine(t), step == .turnFailed || outcome == "failed")) }
                if outcome == "done", c.push != false, worked < Self.quickWinMs { c.wins.add(.quickWins, at: now) } else { c.wins.reset() }
            }
            var line = turnEnded(t, c, outcome: outcome, mode: mode, error: step == .turnFailed ? a.error : nil,
                                 lengthMs: worked, at: now)
            if elsewhere { line.facts[Core.elsewhere] = true }
            if c.fedUp { line.facts[Self.fedUpFact] = true }
            if let out = c.push { line.facts[out ? Self.pushOutFact : Self.pushFailedFact] = true }
            if fold.golds.day == time.boopDay(now), fold.golds.count > 0 { line.facts[Self.goldsTodayFact] = .int(Int64(fold.golds.count)) }
            if let hits = newHits(&c, name: name) { line.notes.append(hits) }
            return line
        case .sessionStart, .sessionEnd, .needsYou, .subagentStart, .subagentEnd:
            return nil
        }
    }

    /// A turn starting, with a prompt or opened by a call: what it did
    /// starts from nothing, so a check from before it, such as a
    /// background helper's after the last `Stop`, isn't its outcome.
    func resetCounts(_ c: inout Counts) {
        c.tools = 0
        c.toolsFailed = 0
        c.linesAdded = 0
        c.linesRemoved = 0
        c.topicStates = []
        c.comeback = nil
        c.cheered = nil
        c.check = nil
        c.checksFailed = 0
        c.fixes = 0
        c.push = nil
        c.fedUp = false
        c.checkIns = 0
        c.hits = []
        c.hitsSaid = 0
        c.waitedMs = 0
    }

    /// A finished tool call: counted for the turn, and a line when it's
    /// notable.
    func toolDone(_ c: inout Counts, _ t: Thread, _ a: AgentEvent, topic: String?, started: Int64?, elsewhere: Bool) -> Line? {
        let failed = a.failed
        let tookMs = started.map { max(0, a.at - $0) }
        c.tools += 1
        if failed == true { c.toolsFailed += 1 }
        if failed != true { c.linesAdded += a.linesAdded ?? 0; c.linesRemoved += a.linesRemoved ?? 0 }

        var failedBefore = 0
        let fixesBefore = c.fixes
        var notable = false
        var rung = 0
        if WorkStream.climbs(a) {
            rung = c.failing.add(.failedCalls, at: a.at)
            notable = Self.wakingRungs.contains(rung)
        }
        if let topic {
            if TranscriptView.checks.contains(topic), let failed {
                failedBefore = c.failRuns[topic]?.count ?? 0
                if failed {
                    c.failRuns[topic, default: InARow()].add(.failedChecks, at: a.at)
                    c.checksFailed += 1
                    notable = true
                } else {
                    c.failRuns[topic] = nil
                    if failedBefore > 0 {
                        notable = true
                        c.comeback = topic
                        c.fixes += 1
                        c.cheered = (fold.at, a.at, nil, false)
                    }
                }
                setTopic(&c, topic, failed ? "failing" : "passing")
            } else if topic == "docs" {
                setTopic(&c, topic, "edited")
            }
        }
        guard TranscriptView.keeps(.tool, .end, notable: notable) else { return nil }
        let category = EventLine.category(ToolKind.of(a.tool))
        let result = failed.map { $0 ? "failed" : "ok" } ?? "unknown"
        let text = rung > 0
            ? EventLine.failing(agent: t.agent.rawValue, thread: threadLine(t), count: rung, name: name)
            : EventLine.check(agent: t.agent.rawValue, topic: topic!, thread: threadLine(t), failed: failed!,
                              inARow: failedBefore + 1)
        var facts: [String: JSONValue] = [
            "thread": threadFacts(t), "tool": .string(category), "tool_name": .of(a.tool),
            "tool_use_id": .of(a.toolUseID), "topic": .of(topic), "result": .string(result),
            "error": .of(a.error), "failed_before": .int(Int64(failedBefore)), "fixes_before": .int(Int64(fixesBefore)),
        ]
        if rung > 0 { facts["failing"] = .int(Int64(rung)) }
        if elsewhere { facts[Core.elsewhere] = true }
        if let tookMs {
            facts["took"] = .string(Band.length(ms: tookMs))
            facts["took_ms"] = .int(tookMs)
        }
        if a.subagent != nil, let type = a.subagentType { facts["subagent"] = .string(type) }
        return Line(text, facts: facts)
    }

    func setTopic(_ c: inout Counts, _ topic: String, _ state: String) {
        if let i = c.topicStates.firstIndex(where: { $0.topic == topic }) {
            c.topicStates[i].state = state
        } else {
            c.topicStates.append((topic, state))
        }
    }

    /// The note on the moments of the work stream that hit Boop since a
    /// line last said them, at most once a line: the brain hears of them
    /// at a pass it has anyway, never one each.
    func newHits(_ c: inout Counts, name: String) -> String? {
        guard c.hits.count > c.hitsSaid else { return nil }
        defer { c.hitsSaid = c.hits.count }
        return EventLine.hits(Array(c.hits[c.hitsSaid...]), name: name)
    }

    /// A finish: what the turn did, never the agent's words, which only
    /// its message's reading tells (`messageRead`).
    func turnEnded(_ t: Thread, _ c: Counts, outcome: String, mode: TurnMode, error: String?, lengthMs: Int64, at now: Int64) -> Line {
        var topicFacts: [String: JSONValue] = [:]
        for (topic, state) in c.topicStates { topicFacts[topic] = .string(state) }
        let cheered = c.cheered.flatMap { outcome == "done" && $0.did != nil && now - $0.at < Self.cheeredJustNowMs ? $0 : nil }
        let text = EventLine.turnEnd(agent: t.agent.rawValue, turn: t.turn, thread: threadLine(t), outcome: outcome,
                                     lengthMs: lengthMs, tools: c.tools, failedChecks: c.checksFailed,
                                     quickWins: c.wins.count,
                                     linesGone: c.linesRemoved - c.linesAdded, justAfter: cheered.map { ($0.push ? "push" : "fix", name) })
        return Line(text, facts: ["thread": threadFacts(t), "outcome": .string(outcome), "mode": .string(mode.rawValue), "error": .of(error),
                            "length": .string(Band.length(ms: lengthMs)), "length_ms": .int(lengthMs),
                            "tools": .int(Int64(c.tools)), "tools_failed": .int(Int64(c.toolsFailed)),
                            "lines_added": .int(Int64(c.linesAdded)), "lines_removed": .int(Int64(c.linesRemoved)),
                            "checks_failed": .int(Int64(c.checksFailed)), "wins_in_a_row": .int(Int64(c.wins.count)),
                            "topics": .object(topicFacts), "comeback": .of(c.comeback), "reacted_to_fix": .bool(cheered?.push == false),
                            "reacted_to_push": .bool(cheered?.push == true),
                            Self.failsInARowFact: .int(Int64(c.failsInARow))])
    }

    /// A finish's fact: its thread's failed turns in a row, this one
    /// included; 0 for a finish that didn't fail. The rules' aside
    /// (`Asides.routine`) and the writer (`WriterAnswer.moment`) both read it.
    public static let failsInARowFact = "fails_in_a_row"

    /// The thread's facts.
    func threadFacts(_ t: Thread) -> JSONValue {
        [
            "name": .string(t.name), "agent": .string(t.agent.rawValue), "turn": .int(Int64(t.turn)),
            "project": .string(t.project), "workspace": .of(t.workspace), "session": .string(t.id),
        ]
    }

    func threadLine(_ t: Thread) -> String { EventLine.thread(name: t.name, project: t.project) }

    func noteActivity(_ now: Int64) {
        fold.lastActivityAt = now
    }

    // MARK: Your prompt

    /// A prompt's fact: your first on its thread today.
    public static let firstHereTodayFact = "first_here_today"

    /// A finish's fact: the prompt it answers sounded fed up, so its cheer
    /// is a modest one (`steering/manners.md`, `fedup`).
    public static let fedUpFact = "fed_up"
    /// A finish's fact: its turn's last push failed, which Boop reacted to
    /// already, and the turn is no win (`MomentRule.partly`).
    public static let pushFailedFact = "push_failed"
    /// A finish's fact: its turn's last push went out, which is proof of the
    /// work whatever its message adds (`MomentRule.proven`).
    public static let pushOutFact = "push_out"
    /// A finish's fact: how many gold rushes Boop's day had before it, none for no fact.
    public static let goldsTodayFact = "golds_today"

    /// Your prompt's reading, under its turn's thread: what you asked for,
    /// how long and how you sound, and your words for a sign as a note.
    func promptRead(_ e: Event) -> Line? {
        guard let reading = PromptReading(facts: e.data) else { return nil }
        noteActivity(e.at)
        let key = Self.about(e, facts: nil)
        if let key {
            fold.asked[key] = reading.kind
            fold.counts[key]?.fedUp = reading.tone == .frustrated || reading.tone == .shouting
        }
        let t = key.flatMap { fold.sessions.sessions[$0] }.map(Thread.init)
        var facts = e.data.merging(["thread": t.map(threadFacts) ?? .null]) { a, _ in a }
        if let t {
            let today = time.boopDay(e.at)
            if fold.promptedDay != today { (fold.promptedDay, fold.promptedToday) = (today, []) }
            if fold.promptedToday.insert(t.workspace ?? t.project).inserted { facts[Self.firstHereTodayFact] = true }
        }
        return Line(EventLine.asked(reading, agent: e.agent?.rawValue ?? "the agent", thread: t.map(threadLine)),
                    notes: EventLine.yourWords(reading.phrases).map { [$0] } ?? [], facts: facts)
    }

    // MARK: The agent's last message

    /// The agent's last message's reading: its finish's line, saying what
    /// the message claims and how it sounds, with its words for a sign
    /// added to its notes. None for a finish the fold didn't line.
    func messageRead(_ e: Event) -> Line? {
        guard let key = Self.about(e, facts: nil), var finish = fold.unread.removeValue(forKey: key),
              var reading = MessageReading(facts: e.data) else { return nil }
        finish.facts["message"] = .object(reading.facts)
        if MomentRule.answers(finish.facts) {
            reading.kind = .answer
            finish.facts["message"] = .object(reading.facts)
        }
        // Work that didn't come out, or only partly, is never a win, though
        // the turn ended "done": it counts in no run of quick wins, and the
        // run starts again. "Did it work?" gets a give-up as a turn that stopped.
        if reading.kind == .stuck, fold.results[key]?.outcome == "done" { fold.results[key]?.outcome = "stopped" }
        if MomentRule.partly(finish.facts), let wins = finish.facts["wins_in_a_row"]?.int, wins > 0 {
            fold.counts[key]?.wins.reset()
            finish.facts["wins_in_a_row"] = .int(0)
            finish.text = finish.text.replacingOccurrences(of: EventLine.inARow(Int(wins), "quick win"), with: "")
        }
        let line = Line(EventLine.finished(finish.text, saying: reading),
                        notes: finish.notes + (EventLine.itsWords(reading.phrases).map { [$0] } ?? []),
                        facts: finish.facts)
        noteMissed(line, key: key, e)
        return line
    }

    /// Only a new turn or a closed session supersedes its held finish.
    /// A late result or a second Stop leaves the finish intact.
    func forgetFinish(_ key: String) {
        if fold.missed?.key == key { fold.missed = nil }
        if fold.finish?.key == key { fold.finish = nil }
    }

    /// Keep historical lines and live requests across a launch. A new
    /// answer must never play a finish from the previous launch.
    func resumed(_ log: LogView) {
        catchUp(log)
        fold.missed = nil
        fold.finish = nil
    }

    /// What a finish is worth while only one is kept for the speaker: a
    /// failure, then a win, then a nod, a question back or a stopped turn.
    /// Of two alike, the newest.
    private func worth(_ line: Line?) -> Int {
        guard let facts = line?.facts, MomentRule.namesTurn(facts) else { return 0 }
        switch MomentRule.finish(facts) {
        case .failure?: return 2
        case .success?: return 1
        default: return 0
        }
    }

    /// Holds the finish `f` until nothing needs you, unless one worth more
    /// is held that's still news then (`isNews`).
    private func hold(_ f: (key: String, line: Line, at: Int64)) {
        if let held = fold.missed, Self.isNews(held.at, at: f.at), worth(held.line) > worth(f.line) { return }
        fold.missed = f
    }

    /// Whether something held from `at` is still worth playing at `now`:
    /// past that the row has shown it, and it's old news.
    static func isNews(_ at: Int64, at now: Int64) -> Bool { now - at < StatusReply.recentMs }

    /// A finish `line` of the session `key`, from the event `seq`: kept if
    /// another's "needs you" shows, as it can't wake the brain now; else
    /// followed until its moment has played (`finishPlayed`).
    func noteMissed(_ line: Line, key: String, _ e: Event) {
        if fold.showing.keys.contains(where: { $0 != key }) {
            hold((key, line, e.at))
            // One already playing may still report that the request cut it
            // short: worth more, it takes this one's place then.
            if worth(line) >= worth(fold.finish?.line) { fold.finish = nil }
        } else {
            fold.finish = ((fold.finish?.key == key ? fold.finish?.seqs ?? [] : []).union([e.seq]), nil, key, line, e.at)
        }
    }

    /// Follows the moment for the latest finish, as `played` follows the
    /// telling's: refused, or cut on the board, while another's request
    /// shows (the request came after the finish), nothing celebrated it, so
    /// the request's clearing brings it back as it does one that came
    /// under the request.
    func finishPlayed(_ e: Event) {
        guard e.fromHarness, e.action == MomentOutput.outputName, let finish = fold.finish, let about = e.about else { return }
        let failed: Bool
        if e.kind == Event.did, finish.seqs.contains(about) {
            if e["ok"]?.bool == true {
                fold.finish?.did = e.seq
                return
            }
            failed = true
        } else if e.kind == Event.ended, about == finish.did {
            failed = e["outcome"]?.string != "done"
        } else {
            return
        }
        if failed, fold.showing.keys.contains(where: { $0 != finish.key }) { hold((finish.key, finish.line, finish.at)) }
        fold.finish = nil
    }

    // MARK: Pokes

    /// A poke, with how many came in a row.
    func poke(_ e: Event) -> Line {
        let now = e.at
        noteActivity(now)
        let way = Touch.Way(e)
        // One Boop asked for is no part of a run that wears on it, nor is a
        // tickle, which has a run of its own.
        let asked = e["asked"]?.bool == true
        let tickles = way == .tickle ? fold.tickles.add(.tickles, at: now) : 0
        let count = asked || tickles > 0 ? 1 : fold.pokes.add(.pokes, at: now)
        // The first poke of a run wakes Boop; the rest find it awake.
        let asleep = max(count, tickles) == 1 && (e["asleep"]?.bool ?? fold.sessions.sessions.isEmpty)
        var facts: [String: JSONValue] = ["in_a_row": .int(Int64(count)), "seconds": .int(Int64(fold.pokes.seconds)), "asleep": .bool(asleep)]
        if tickles > 0 { facts[Touch.Way.ticklesFact] = .int(Int64(tickles)) }
        if asked { facts["asked"] = true }
        return Line(EventLine.poke(inARow: max(count, tickles), way: way, name: name, asleep: asleep), facts: facts)
    }

    /// A shake, with how many came in a row.
    func shake(_ e: Event) -> Line {
        let count = fold.shakes.add(.shakes, at: e.at)
        return Line(EventLine.shake(inARow: count, name: name),
                    facts: ["gesture": .string(Touch.shake.rawValue), "in_a_row": .int(Int64(count)),
                            "seconds": .int(Int64(fold.shakes.seconds))])
    }

    /// Whether the brain's reaction to the run of pokes `e` is in (to
    /// `answersRunFrom` or more in a row, not to its first ones) is still
    /// in progress, and the mood hasn't changed since it started: then
    /// another poke of the run doesn't wake the brain. A
    /// reaction a tap cut short stays in progress while the pokes go on
    /// (held by the runtime's `Reactions` and react's `keepOpen`,
    /// `heldByPokes`).
    public func pokesAnswered(_ e: Event, _ log: LogView) -> Bool {
        // A tickle is no part of it: each gets its giggle.
        guard Touch.Way(e) != .tickle else { return false }
        var run: [Event] = [e]
        for p in log.all(Event.kind(.poke, nil)).reversed() where p.seq < e.seq && Touch.Way(p) != .tickle {
            guard run.last!.at - p.at < Self.inARowMs else { break }
            run.append(p)
        }
        run.reverse()
        // The pokes the run's reactions can answer: from the third in a row.
        let answering = Set(run.dropFirst(Self.answersRunFrom - 1).map(\.seq))
        guard let reaction = log.lastDid(MomentOutput.outputName, where: {
            $0["open"]?.bool == true && $0.about.map(answering.contains) == true
        }) else { return false }
        // A play-act answers one poke: the next is one too many.
        guard log.ended(reaction.seq) == nil, reaction[MomentOutput.playedFact]?.bool != true else { return false }
        return log.count(Event.did, since: reaction) { $0.action == MoodOutput.outputName && $0["ok"]?.bool == true } == 0
    }

    /// Whether `e` ends a run of pokes: anything but another poke of the
    /// run (within `inARowMs` of the one before), "needs you",
    /// push-to-talk's `listen` records, the background's
    /// (`Event.isBackground`), or MellowHarness's own events. Then the
    /// reactions a tap cut short end as done: `log` is the log before `e`.
    public static func stopsThePokes(_ e: Event, _ log: LogView) -> Bool {
        guard let type = e.type, !passesThePokes(e) else { return false }
        guard type == .poke else { return true }
        return log.last(Event.kind(.poke, nil)).map { e.at - $0.at >= inARowMs } ?? true
    }

    /// Whether a run of pokes goes on through `e`: a record, or the
    /// background's.
    static func passesThePokes(_ e: Event) -> Bool {
        e.isBackground || e.type.map { [.needsYou, .listen, .link].contains($0) } ?? false
    }

    /// Whether the reaction `did` is one your tap cut short that the pokes
    /// still hold: a poke came after it, and no
    /// event since that poke has stopped the pokes (`stopsThePokes`). While
    /// it is, MellowHarness keeps it open past react's `openFor` (react's
    /// `keepOpen`), as the app holds its handle, so a run of pokes longer
    /// than that, or the quiet after one, neither drops it from HISTORY nor
    /// gets the run a second reaction.
    public static func heldByPokes(_ did: Event, _ log: LogView) -> Bool {
        let after = log.events(after: did.seq)
        guard let cut = after.firstIndex(where: { $0.type == .poke }) else { return false }
        var lastPoke = after[cut].at
        for e in after[after.index(after: cut)...] {
            guard let type = e.type, !passesThePokes(e) else { continue }
            guard type == .poke, e.at - lastPoke < inARowMs else { return false }
            lastPoke = e.at
        }
        return true
    }

    // MARK: Talk

    /// What you said to Boop on push-to-talk. Words
    /// that are only whitespace make no line.
    func talk(_ e: Event) -> Line? {
        guard let words = e["words"]?.string, let line = EventLine.said(words, to: name) else { return nil }
        noteActivity(e.at)
        var facts: [String: JSONValue] = ["words": .string(words), "by": .string(e.specificType)]
        // What the pack's table needs to read them by (`RulesDecision.Words`).
        let places = fold.sessions.sessions.values.flatMap { [$0.project, $0.workspace, $0.name].compactMap { $0 } }
        let names = StatusReply.naming(words, places.filter { $0.lowercased() != name.lowercased() })
        if !names.isEmpty { facts[RulesDecision.Words.namesFact] = .array(names.sorted().map { .string($0) }) }
        if !fold.showing.isEmpty { facts[RulesDecision.Words.waitsFact] = true }
        return Line(line, facts: facts)
    }

    // MARK: Here and away

    /// Whether you're away from the Mac, as the log has it: an away with no
    /// back yet. The presence detector starts from this at launch.
    public func away(_ log: LogView) -> Bool {
        catchUp(log)
        return fold.away.since != nil
    }

    /// You stepping away or coming back, as the presence detector decided:
    /// the view only pairs them. A back with no away
    /// before it makes no line.
    func presence(_ e: Event) -> Line? {
        switch fold.away.fold(e) {
        case .away(let since)?:
            fold.whileAway = []
            return Line(EventLine.away, facts: ["why": .string(e.specificType), "since": .int(since)])
        case .back(let ms?)?:
            noteActivity(e.at)
            fold.cameAt = e.at
            var facts: [String: JSONValue] = ["away": .string(Band.away(ms: ms)), "away_ms": .int(ms)]
            if let noticed = Notices.whileAway(fold.whileAway) { facts[Self.noticedFact] = .string(noticed) }
            fold.whileAway = []
            return Line(EventLine.back(ms: ms), facts: facts)
        default:
            return nil
        }
    }

    /// The Mac's screen locked or unlocked. A lock says how long since the
    /// last and how long you were there (`stayedFact`), and an unlock how
    /// long it was locked; an unlock ending an away
    /// has no line, so no pass: the back that follows at your first touch is
    /// the one reaction. An unlock is you, so it's activity.
    func lock(_ e: Event) -> Line? {
        fold.locked = e.phase == .start
        if e.phase == .start {
            let sinceLast = fold.lastLockAt.map { max(0, e.at - $0) }
            fold.lastLockAt = e.at
            var facts: [String: JSONValue] = [:]
            facts["since_last_ms"] = sinceLast.map { .int($0) }
            facts[Self.stayedFact] = fold.cameAt.map { .int(max(0, e.at - $0)) }
            return Line(EventLine.locked(sinceLastMs: sinceLast), facts: facts)
        }
        noteActivity(e.at)
        fold.cameAt = e.at
        guard fold.away.since == nil, let since = e["since"]?.int else { return nil }
        let ms = max(0, e.at - since)
        return Line(EventLine.unlocked(afterMs: ms), facts: ["locked_ms": .int(ms)])
    }

    // MARK: Check-ins

    /// The sessions working on a turn at `now`: working, as agent-hooks
    /// groups them and the core shows them, their timers run to then, with
    /// a turn open. A background helper working on after the main agent's
    /// `Stop` is no turn, so no working check-in speaks of it.
    func working(at now: Int64) -> [SessionTracker.Session] {
        advance(to: now)
        return fold.sessions.grouped(at: now).working.filter { $0.turn.startedAt != nil }
    }

    /// Whether any turn works at `now`, as `log` has it.
    public func isWorking(at now: Int64, _ log: LogView) -> Bool {
        catchUp(log)
        return !working(at: now).isEmpty
    }

    /// A check-in, if one is due at `now`, for MellowHarness to
    /// emit: while threads work, once the personality's wait has passed
    /// with no reaction from Boop; while none works and you're at the Mac,
    /// an idle one at the personality's pace, for `idleWindowMs` after the
    /// last agent event, poke, thing you said, coming back or touch of the Mac.
    public func checkIn(at now: Int64, _ log: LogView) -> Event? {
        catchUp(log)
        // Boop started a reaction: the working check-in starts its wait
        // again, so it comes after a stretch of work with no reaction,
        // however many events woke the brain in it.
        if let react = log.lastDid(MomentOutput.outputName, where: { $0["open"]?.bool == true }),
           react.seq > reactSeen {
            reactSeen = react.seq
            nextWorkBeatAt = nil
        }
        let working = !working(at: now).isEmpty
        if working, let own = rules.workCheckInMs {
            guard let due = nextWorkBeatAt else {
                nextWorkBeatAt = now + Int64(rng.int(in: own))
                return nil
            }
            guard now >= due else { return nil }
            nextWorkBeatAt = now + Int64(rng.int(in: own))
            return Event(at: now, source: .clock, type: .checkIn, row: CheckInRow(specificType: .working))
        }
        nextWorkBeatAt = nil
        guard !working, let last = fold.lastActivityAt else { return nil }
        // An idle check-in, at the personality's pace: you're at the Mac,
        // it isn't locked, and it's within `idleWindowMs` of the last
        // activity, or of your hands: a day at the Mac with no agent is
        // quiet, not empty. Once you're away, or it's been quiet longer
        // than that, as over a night or a weekend, none comes: moods fade
        // by the clock (`MoodOutput.fade`), and nothing reads the time of day.
        guard let idle = rules.idleCheckInMs, fold.away.since == nil, !fold.locked,
              now - max(last, lastInputAt() ?? last) < Self.idleWindowMs else { return nil }
        if idleBeat?.after != last { idleBeat = (last, last + Int64(rng.int(in: idle))) }
        guard let beat = idleBeat, now >= beat.due else { return nil }
        idleBeat = (last, now + Int64(rng.int(in: idle)))
        return Event(at: now, source: .clock, type: .checkIn, row: CheckInRow(specificType: .checkIn))
    }

    /// Whether you're away from the Mac, as the presence events say.
    public var away: Bool { fold.away.since != nil }

    func checkIn(_ e: Event) -> Line? {
        let now = e.at
        let working = working(at: now)
        // The agent the screen follows, whose name the caption shows under;
        // with it at rest, the one at it longest.
        let front = front(now)
        if let s = working.first(where: { $0.key == front })
            ?? working.min(by: { ($0.turn.startedAt ?? now, $0.order) < ($1.turn.startedAt ?? now, $1.order) }) {
            let t = Thread(s)
            // Each check-in on a turn is counted: the rule's Moment for
            // it goes by its rung of a round (`MomentRule.checkIn`).
            var c = fold.counts[s.key] ?? Counts()
            let ms = max(0, now - (s.turn.startedAt ?? now) - c.waitedMs)
            c.checkIns += 1
            let hits = newHits(&c, name: name)
            fold.counts[s.key] = c
            return Line(EventLine.working(agent: t.agent.rawValue, thread: threadLine(t), ms: ms, topic: c.topic),
                        notes: hits.map { [$0] } ?? [],
                        facts: ["thread": threadFacts(t), "working_ms": .int(ms), "topic": .of(c.topic),
                                "check_in": .int(Int64(c.checkIns))])
        }
        // An idle check-in: you're around, and no agent works. Any other
        // kind (an old transcript's hourly one) has no line.
        guard let last = fold.lastActivityAt, e.specificType == "check_in" else { return nil }
        let minutes = (now - last) / 60_000
        guard let s = fold.sessions.sessions.values.max(by: { ($0.lastEventAt, $0.order) < ($1.lastEventAt, $1.order) }) else {
            return Line(EventLine.idle(minutes: Int(minutes)), facts: ["idle_minutes": .int(minutes)])
        }
        let t = Thread(s)
        return Line(EventLine.idle(minutes: Int(minutes), agent: t.agent.rawValue, thread: threadLine(t)),
                    facts: ["thread": threadFacts(t), "idle_minutes": .int(minutes)])
    }

    // MARK: Needs you

    /// "Needs you" showing (the core's) is a line, and so is its clearing
    /// when you answered (allowed or denied it) and the agent works on,
    /// unless what answered it has a line of its own (tests failing right
    /// after you allowed them): one moment, one line. One that cleared for
    /// any other reason (forgotten, the session ended) or with the turn (a
    /// stop) isn't. Whether a
    /// session waits is the fold's own sessions', not these records'.
    func needs(_ e: Event) -> Line? {
        guard let agent = (e["agent"]?.string).flatMap(Agent.init(rawValue:)), let session = e.session else { return nil }
        // An old Codex alert inferred from its permission hook is not
        // evidence that the person was asked, or that they answered.
        guard agent != .codex || e["requires_user_input"]?.bool == true else { return nil }
        let key = SessionFold.key(agent, session)
        let s = fold.sessions.sessions[key]
        let t = s.map(Thread.init) ?? Thread(agent: agent, id: session)
        if e.phase == .end {
            let shown = fold.showing.removeValue(forKey: key)
            // A finish nothing could react to while this showed: now that
            // nothing needs you, it's what the brain hears, so it gets its
            // finish, whose thread a tap opens.
            let back = fold.backOwed, missed = fold.missed
            if fold.showing.isEmpty { (fold.backOwed, fold.missed) = (nil, nil) }
            // You came back to the request: your hello, held off by it, and
            // what it has to say of the finishes while you were away.
            if fold.showing.isEmpty, let back, Self.isNews(back.at, at: e.at) {
                fold.helloOwed = nil
                noteActivity(e.at)
                var line = back.line
                line.facts[Self.backFact] = true
                return greeted(&line, e, first: line.facts[Self.firstTodayFact] != nil)
            }
            if fold.showing.isEmpty, let missed, Self.isNews(missed.at, at: e.at) {
                noteActivity(e.at)
                return Line(missed.line.text, notes: missed.line.notes + [EventLine.finishedWhileYouWereBusy],
                            facts: missed.line.facts.merging([Self.missedFact: true]) { _, b in b })
            }
            guard e["outcome"]?.string == "done", s?.turn.startedAt != nil, !fold.lastAgentLined else { return nil }
            noteActivity(e.at)
            // The first minute admits a quick thank-you. A later
            // verified answer can get a neutral one.
            let quick = shown.map { e.at - $0.at < MomentRule.quickMs } ?? false
            var facts: [String: JSONValue] = ["thread": threadFacts(t), "quick": .bool(quick)]
            if let shown { facts[Self.waitedFact] = .int(e.at - shown.at) }
            // Faster than a hand: something on the Mac answered, not you.
            if let shown, e.at - shown.at < Self.instantMs { facts[Self.instantFact] = true }
            if e["requires_user_input"]?.bool == true, let kind = shown?.kind {
                facts[Self.answerKindFact] = .string(kind.rawValue)
            }
            return Line(EventLine.answered(agent: agent.rawValue, thread: threadLine(t)), facts: facts)
        }
        guard e.phase == .start else { return nil }
        if fold.showing[key] == nil {
            let verified = e["requires_user_input"]?.bool == true && s?.needsSince != nil
            fold.showing[key] = (e.at, verified ? s.map { Core.kind(of: $0) } : nil)
        }
        // The request's own event is a tool call's wait; "needs you"
        // showing is when it has a line, after Codex's grace.
        return Line(EventLine.needsYou(agent: agent.rawValue, thread: threadLine(t)), facts: ["thread": threadFacts(t)])
    }

    // MARK: Reading

    /// The thread an event is about, as the view keys threads: an agent's
    /// or "needs you"'s session, or the thread its line's facts name (a
    /// working check-in's); nil for the rest.
    public static func about(_ e: Event, facts: [String: JSONValue]?) -> String? {
        // A finish brought back by a request's clearing is its own thread's.
        if facts?[missedFact] == true, let key = thread(facts) { return key }
        if let agent = e.agent ?? (e["agent"]?.string).flatMap(Agent.init(rawValue:)), let session = e.session {
            return SessionFold.key(agent, session)
        }
        return thread(facts)
    }

    /// What a Moment at `e` is about, one Moment to each: `e` itself, or for
    /// the reading of an agent's last message, the turn's end it was read
    /// from, so a finish told by both is one thing.
    static func key(_ e: Event, _ log: LogView) -> Int {
        guard e.type == .lastMessage,
              let turn = log.events.last(where: { $0.seq < e.seq && $0.type == .turn && $0.agent == e.agent && $0.session == e.session }),
              turn.phase == .end else { return e.seq }
        return turn.seq
    }

    /// The session the line's `thread` fact names.
    static func thread(_ facts: [String: JSONValue]?) -> String? {
        guard let t = facts?["thread"]?.object, let agent = t["agent"]?.string.flatMap(Agent.init(rawValue:)),
              let id = t["session"]?.string else { return nil }
        return SessionFold.key(agent, id)
    }

    /// A line's fact: what's noticed at its moment, for its narration.
    public static let noticedFact = "noticed"
    /// The dream's own line, on the line of the moment that tells it.
    public static let dreamToldFact = "dream_told"

    /// A lock's fact: how long since you came to the Mac.
    static let stayedFact = "stayed_ms"

    /// The fact on a finish brought back once nothing needs you.
    static let missedFact = "while_needed"
    /// What the person was asked for, never which answer they picked.
    static let answerKindFact = "answer_kind"
    /// The fact on an answer of how long its request had waited, in ms.
    static let waitedFact = "waited_ms"
    /// The fact on an answer that came within `instantMs` of its request.
    static let instantFact = "instant"
    static let instantMs: Int64 = 1500

    /// The thread `key` names: its agent, what Boop calls it
    /// (`SessionTracker.Session.called`), and where it opens on the Mac.
    public func who(about key: String, _ log: LogView) -> (agent: String, thread: String, opens: ThreadRef)? {
        catchUp(log)
        return fold.sessions.sessions[key].map { ($0.agent.rawValue, $0.called, $0.thread) }
    }

    /// Each session's latest check or finished turn, caught up to `log`:
    /// how it came out, for what Boop says when you ask (`StatusReply`).
    public func results(_ log: LogView) -> [String: StatusReply.Result] {
        catchUp(log)
        return fold.results
    }

    /// Each session's latest result of each check, by topic, caught up to `log`.
    public func checks(_ log: LogView) -> [String: [String: StatusReply.Result]] {
        catchUp(log)
        return fold.checks
    }

    /// What your latest prompt to each session asked for, caught up to
    /// `log`, by session.
    public func asked(_ log: LogView) -> [String: PromptReading.Kind] {
        catchUp(log)
        return fold.asked
    }

    /// The sessions as the fold has them, caught up to `log` (tests).
    func sessions(_ log: LogView) -> [String: SessionTracker.Session] {
        catchUp(log)
        return fold.sessions.sessions
    }

    /// A `ViewEvent` for `e` and its line, for what an input reports.
    func view(_ e: Event, _ line: Line, wakes: Bool, log: LogView) -> ViewEvent? {
        guard let type = e.type else { return nil }
        let (shownType, shownPhase) = type == .needsYou && e.phase == .start ? (Event.Kind.tool, Event.Phase.wait) : (type, e.phase)
        let from = type == .needsYou ? (e["for"]?.int.map { [Int($0), e.seq] } ?? [e.seq])
            : type == .presence && e.phase == .end ? [log.last(Event.kind(.presence, .start))?.seq, e.seq].compactMap { $0 }
            : [e.seq]
        return ViewEvent(id: e.seq, type: shownType, phase: shownPhase, from: from, ts: e.at, line: line.text, notes: line.notes,
                         wakesBrain: wakes,
                         about: Self.about(e, facts: line.facts),
                         facts: line.facts)
    }
}
