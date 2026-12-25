import AgentHooks
import Foundation
import MellowHarness

/// The core: plain rules with no queue. It reads the
/// session table agent-hooks keeps (`SessionTracker`) and
/// decides which visual the device shows, what the
/// agents are doing included (`act`), and which reactions the rules play.
/// What it does by rule it records as `action`
/// events: "needs you" showing and ending, and a poke's answer
/// (`pokeAnswer`: the device plays its poke), or while
/// something needs you, the thread it opens (`open_thread`), and each
/// reaction it plays (a level), as a `did` named after it. A session that's gone with no `SessionEnd`
/// it records as its end (`sessionGone`), and a Claude app thread whose
/// agent's process ended while it waited or worked as its turn stopping
/// (`agentGone`). It also
/// keeps push-to-talk (`Talk`): when the mic
/// goes on and off and when `listening` ends, recorded as `listen` events
/// that make no line. What the brain hears is the view's; everything
/// expressive is the brain's.
///
/// It's a pure state machine: every call takes the time and returns effects
/// for the app to carry out. Call `tick` about once a second for the timers.
/// The time is a steady clock, so a change to the Mac's clock can't stretch
/// a timer; days and times of day follow the wall clock the app reports
/// with `setWallClock`.
public final class Core {
    public struct Config: Sendable {
        public var volume: Int
        /// The buddy's colour, 0 to 7 (`BuddyColor`), sent in `state`.
        public var color = 0
        public var time: LocalTime
        /// Where this launch's request numbers start: the first request
        /// shown gets the one after it (`SessionTracker.nextRequest`). The
        /// app starts each launch somewhere random
        /// (`SessionTracker.randomFirstRequest`), so a request can't share
        /// `attn.id` with one the device still shows from the last launch.
        public var firstAsk = 0
        /// Whose rules these are: the buddy's character, the process's by
        /// default.
        public var pack: CharacterPack
        /// The day Boop hatched (`yyyy-MM-dd`), for its milestone days; nil
        /// for none.
        public var hatched: String?
        /// Whether the core runs the work stream (`WorkStream`): always, in
        /// the app; a test of something else turns it off.
        public var workStream = true

        public init(volume: Int = 6, time: LocalTime = LocalTime(), pack: CharacterPack = .active,
                    hatched: String? = nil) {
            self.volume = volume
            self.time = time
            self.pack = pack
            self.hatched = hatched
        }
    }

    /// A session, as agent-hooks keeps it.
    typealias Session = SessionTracker.Session

    public private(set) var config: Config
    /// The face Boop's mood rests in now (`MoodOutput.face`), which every
    /// `state` carries and the rules' reactions are drawn in: the runtime
    /// reads it from the transcript, where the mood output keeps it. The
    /// resting mood's until it's set.
    var mood: () -> String
    /// Boop's growth now, which the runtime reads from the growth store:
    /// care's XP for the invite's payoff. Nil for a demo
    /// and a core with no store.
    var growth: () -> Growth? = { nil }
    /// The turns that finished well today, which the runtime reads from
    /// the growth store too: for the board's line while no agent is open.
    /// Nil with no store.
    var turnsToday: () -> Int? = { nil }
    /// How close Boop feels now, which the runtime reads from the closeness
    /// store: nil with none (a demo, an eval that gives none).
    public var closeness: () -> Closeness? = { nil }
    /// The days in a row with a full ring today (`GrowthStore.daysInARow`).
    var daysInARow: () -> Int = { 0 }

    /// Every agent session, what it's doing and who needs you.
    let tracker: SessionTracker
    var sessions: [String: Session] { tracker.sessions }
    var desktopApprovals: [String: DesktopApproval] = [:]
    var desktopDisplay: [String: CodexDisplay] = [:]
    var desktopFinished: Set<String> = []
    // A native SessionEnd removes its tracker row before an in-flight poll can land.
    var desktopEnds: [String: Int64] = [:]
    var lastPublished: BoardState?
    /// Onboarding's practice request (act 5's amber lesson): the needs-you
    /// screen, as an agent's request shows it, with no agent behind it,
    /// until onboarding takes it down. A real request shows in its place.
    var practice: BoardState.Attention?
    /// The practice request's number: past any a launch gives a real one.
    public static let practiceRequest = 2_000_000_000
    /// When the last `state` went out: a lane's new word waits for
    /// `WorkStream.sendEveryMs` after it.
    var lastPublishedAt: Int64?
    /// The work stream: each call's word, and which come forward.
    var stream = WorkStream()
    /// The session list as last published, which can change while the
    /// snapshot doesn't: a second idle session, say.
    /// You at the Mac now (`Along`: your hands, and the rest Boop notices)
    /// and the side of Boop the Mac is on (`Anchor.side`), which the
    /// runtime sets (`Runtime.handsTick`, Settings): facts for the board's
    /// tags and its `ptr`, never events. Music alone also touches Doing: it
    /// keeps Boop from dozing off, and ends a nap as it starts.
    public var along = Along.Now() {
        didSet { if along.music, !oldValue.music { napping = false } }
    }
    public var macSide: Anchor.Side?
    /// How each agent stands with its plan's limit (`LimitsReader`), as the
    /// runtime last heard: facts for the pages, your questions and the Mac.
    public var limits: [LimitsSource.Standing] = []
    /// The agents you're signed out of, each with the session that says so
    /// for all of its own, or none once you've put it off. A turn done
    /// says you're back in.
    var signedOut: [Agent: String?] = [:]
    /// When each agent's turn last stopped at a limit.
    var limitHits: [Agent: Int64] = [:]
    /// The cards the agents handed Boop, and the one it holds (`Cards`).
    var cards = Cards()
    var lastSessions: [SessionSummary] = []
    var lastSessionsAt: Int64?
    /// Level-ups and the ring closing, waiting for nothing to need you.
    var growthHeld: [GrowthBeat] = []
    /// The session a BOOT press opened last, and when.
    var lastHanded: (key: String, at: Int64)?
    /// When the board last said its agents' drawer is open (`ev drawer`),
    /// until it says it shut: the snapshot lists the sessions while it is,
    /// from the row it asked for last.
    var drawerHeardAt: Int64?
    var drawerFrom = 0
    /// Each session's number on the drawer, by session key: what a tap on
    /// its row sends back. They count up from where this launch's requests
    /// start (`Config.firstAsk`), so a row a board still shows from the
    /// last launch can't open some other session.
    var rows: [String: Int] = [:]
    // A local target is bound to the spoken event, never to a later rotation.
    var listeningDesk: Int?
    var replyDesk: (seq: Int, id: Int)?

    func deskForReply(to seq: Int) -> Int? {
        guard !screenLocked, let replyDesk, replyDesk.seq == seq else { return nil }
        return replyDesk.id
    }
    var lastRow: Int?
    var crewFinishes: [String: CrewFinish] = [:]
    /// How each session's last turn ended, until its next starts.
    var finishes: [String: SessionSummary.Finish] = [:]
    /// The last turns that ended, one a session, newest first: whose, as it
    /// was then, and how, for when no agent is open.
    public internal(set) var earlier: [SessionSummary] = []
    var crewWork: [String: CrewWork] = [:]
    var crewNames = CrewNames()
    /// The short names agents gave their own threads (`Card.shortName`), by
    /// session. Never logged.
    var topics: [String: String] = [:]
    /// The activity the working look shows (`updateActs`), and each
    /// working session's, held; with no session at work, the chat's stage
    /// it shows instead.
    var shownAct: Timed?
    var shownChat: TurnMode.Stage?
    /// Whether Boop rests for nobody: only chat goes on, and you're locked
    /// or away (`updateActs`).
    var chatRests = false
    /// The sessions whose turn ended asking you something, and when
    /// (`asked`): a minute on, unanswered, Boop taps the glass once. Kept
    /// after the tap too, until you answer: what "who needs me?" says when
    /// no request waits.
    var asking: [String: Int64] = [:]
    /// Those whose question it has tapped the glass for: once each.
    var askTapped: Set<String> = []
    /// Only the front request has a clock. Replaying an older ask restores
    /// its card, never its speech. The runtime supplies the connected voice.
    var nudgeTalk: () -> Talk? = { nil }
    var canRing: () -> Bool = { false }
    var onScreen: () -> Bool = { false }
    /// One voice (`Runtime.oneVoice`): a reminder's words are the writer's
    /// (`Reminder`). False, the recorded nudges play as always.
    var oneVoice: () -> Bool = { false }
    var nudges = Nudges()
    /// What each session's turn has called, for its mode (`mode(of:at:)`).
    var turnCalls: [String: TurnMode.Calls] = [:]
    /// What last woke Boop, and when, for the popover.
    var woke: (why: Narration, at: Int64)?
    var held: [String: Timed] = [:]
    /// The calendar's tags, worked out once a quarter of an hour: every
    /// time zone's hours start on one, so the part of the day and the date
    /// can't change within it.
    var whenCache: (slot: Int64, hatched: String?, tags: [String])?
    /// The agents' working stretch, which the working tiers count from:
    /// when its first turn started, and once they all rest, when they came
    /// to rest (`keepStretch`).
    var stretch: (start: Int64, rested: Int64?)?
    /// The wall clock less the steady one, for days and times of day.
    var wallOffsetMs: Int64 = 0
    /// What the core keeps of each session beyond the tracker's table, for
    /// what it records, by session key: only while there's something in it.
    var notes: [String: Note] = [:]
    struct Note {
        let agent: Agent
        let id: String
        /// Its request's `needs_you` start is recorded, and no end yet: it
        /// showed when last published.
        var shown = false
        /// Why its request stops showing, or its turn stopped, as a timer
        /// said: recorded by the next publish, then let go.
        var why: Why?
        /// Why the session ended with no `SessionEnd`, as a timer said:
        /// recorded by the next publish as its end, then let go.
        var gone: SessionTracker.Gone?
        /// The request you dismissed on the board or in the popover, by its
        /// number, and when. It stops showing, though its agent still
        /// waits: its session rests from then (`resting`), and stays in
        /// BOOT's line after the requests that show (`groups`). The
        /// session's next request has another number, and shows again. A
        /// launch reads it back from its `needs_you` end (`replay`).
        var dismissed: (request: Int, at: Int64)?

        var isEmpty: Bool { !shown && why == nil && gone == nil && dismissed == nil }
    }

    /// Why a request stopped showing, as its `needs_you` end says; for an
    /// agent gone, its stopped turn says it too.
    enum Why: String {
        /// The safety net, for an agent with no process to check.
        case expired = "nothing for 10 minutes"
        case agentGone = "its agent's process ended"
        /// Its session was silent a day (`SessionFold.forgetMs`).
        case forgotten = "nothing for a day"
        case ended = "the session ended"
        case questionClosed = "the turn ended without a reply"
        case dismissed = "you dismissed it"
    }
    /// The hook name of an agent gone's stopped turn.
    public static let agentGone = "AgentGone"
    /// The hook name of the end of a session that's gone with no
    /// `SessionEnd` (`SessionTracker.Gone`).
    public static let sessionGone = "SessionGone"
    /// Set while a launch reads the transcript back: the sessions in it end
    /// as it says, never as today's processes or apps do.
    let readingBack: Flag
    final class Flag { var on = false }
    /// The board's gesture for dismissing: a finger held on the needs-you
    /// screen, with the number of the request it showed (`attn.id`).
    public static let dismissGesture = "dismiss"
    /// A poke's `src` when BOOT made it, the board's own name for BOOT.
    public static let buttonSource = "button"

    /// Push-to-talk, as the core keeps it (`Talk`).
    public internal(set) var pushToTalk = Listening()

    /// Until when Boop is quiet for a while (`quietUntil(at:)`), or nil.
    var quietUntil: Int64?
    /// Whether you're away from the Mac.
    public internal(set) var awayFromMac = false
    /// What setup asks you to poke now, Boop's screen or its button: such
    /// a poke is what it wanted, never one too many (`Runtime.asksForPokes`).
    var asksForPokes = (screen: false, button: false)
    /// Whether Boop went to sleep at your lock at night (`nap`), until you
    /// show up. A launch forgets it, as nothing else hangs on it.
    var napping = false
    /// When you last showed up (`endNap`): a doze counts its quiet from
    /// then too.
    var shownUpAt: Int64?
    /// You at the Mac, for Doing with no session open (`sleepsAlone`):
    /// whether the screen is locked (the `lock` events), and when you last
    /// touched the Mac or the board, which the runtime keeps from the Mac's
    /// idle time. Nil while nothing has said so (the evals, a headless run
    /// with no `presence` line): then, with no session, Boop sleeps, as it
    /// always did.
    public internal(set) var screenLocked = false
    public var lastInputAt: Int64? {
        didSet {
            // Your hands on the Mac again after a while: a request still
            // waiting says so once more.
            guard let was = oldValue, let now = lastInputAt, now - was >= Nudges.backAfterMs else { return }
            nudges.back(at: now)
            backAt = now
        }
    }
    /// When you were last back after a while (`lastInputAt`), and the
    /// requests you put off that have come back since, by number (`recall`).
    var backAt: Int64?
    var recalled: Set<Int> = []
    /// When you last answered each agent, for who is in front (`watched`).
    var answered: [String: Int64] = [:]
    /// When you first showed up on the latest Boop day you did (`energy`).
    var firstShownUp: (day: String, at: Int64)?
    /// The agent you picked by hand, and when (`watched`); the agents
    /// whose turn ended while you weren't watching, and how (`Unseen`).
    var watchSwiped: String?
    var watchSwipedAt: Int64?
    /// The agents the last `state`'s pips showed, so the row keeps them
    /// while more are open than fit (`pipOrder`).
    var pipsShown: Set<String> = []
    var unseen: [String: Unseen] = [:]
    /// When you were last known gone (locked or away): `unseenMs` counts
    /// from there.
    var newsWaitsFrom: Int64?
    /// Since when, for what you ask as you come back (`StatusReply.Away`).
    var newsWaitsSince: Int64?
    var awaySpan: StatusReply.Away? {
        newsWaitsSince.flatMap { left in newsWaitsFrom.map { StatusReply.Away(left: left, back: $0) } }
    }
    /// How each agent's last turn ended, for the top line while it's the
    /// front agent (`pipKind`) for `unseenMs`, and for the list (`list`) as
    /// long as a sign calls it news (`StatusReply.checkMs`), or until it
    /// works again.
    var endings: [String: Unseen] = [:]
    /// The front agent whose work turn just ended, and when: the screen
    /// stays with it while its finish plays (`finishHoldMs`).
    var finishHold: (key: String, at: Int64)?
    /// The front agent as each recent agent event came (`front(at:)`).
    var frontAt: [(seq: Int, key: String)] = []
    static let frontsKept = 64
    /// The shows for the board (`BoardShow`), and the last one's id.
    var boardShows: [BoardShow] = []
    var nextBoardShow = 0
    /// Whether the board is busy with a Moment of the Mac's: a `do` sent and
    /// not yet ended, as the runtime keeps count (`MomentPlayer.open`). A show
    /// spends none of its time under one (`tidyBoardShows`).
    public var boardBusy = false
    /// What each session's turn has done, for its held pictures.
    var turnWork: [String: TurnWork] = [:]

    /// `place` names a working directory's project. `isRunning` says
    /// whether an agent's process still runs (evals and demos, whose agents
    /// are made up, say yes), and `archive` whether a thread was archived in
    /// its app (evals say none was).
    public init(config: Config,
                place: @escaping (String) -> Place = { Place.at(cwd: $0) },
                isRunning: @escaping (AgentProcess) -> Bool = AgentProcess.isRunning,
                archive: @escaping (ThreadRef) -> ThreadArchive.State = { ThreadArchive.state($0) }) {
        self.config = config
        mood = { config.pack.restingFace(config.pack.defaultMood) }
        let readingBack = Flag()
        self.readingBack = readingBack
        tracker = SessionTracker(firstRequest: config.firstAsk, place: place,
                                 isRunning: { readingBack.on || isRunning($0) },
                                 archive: { readingBack.on ? .open : archive($0) })
    }

    // MARK: - Inputs

    /// An agent's event, as recorded (its `seq` set): anything else is
    /// ignored. Its time is now. `actEnded` says the act it ends was ended
    /// and recorded already (`actEnd(by:at:)`).
    @discardableResult
    public func handle(_ event: Event, actEnded: Bool = false) -> [CoreEffect] {
        guard let agentEvent = AgentEvent(event) else { return [] }
        let now = event.at
        var fx: [CoreEffect] = []
        // The mode of the turn the event may end, for its pip's kind and
        // the work stream's last word.
        let mode = sessions[agentEvent.key].map { self.mode(of: $0, at: now) } ?? .chat
        let front = watched(at: now)
        if let front {
            frontAt.append((event.seq, front))
            if frontAt.count > Self.frontsKept { frontAt.removeFirst(frontAt.count - Self.frontsKept) }
        }
        let stray = !fold(agentEvent, ref: event.seq)
        if !stray { notePictures(agentEvent, at: now) }
        if agentEvent.kind == .turn, agentEvent.phase == .end, agentEvent.notice == nil, agentEvent.hook != Core.agentGone {
            // The front agent's work turn ending keeps the screen while its finish plays.
            let finishes = mode == .work && (agentEvent.outcome == .done || agentEvent.outcome == .failed)
            if finishes, front == agentEvent.key { finishHold = (agentEvent.key, now) }
            // Cut off, it stopped: nothing of its own went wrong.
            let outcome = agentEvent.error.map(MomentRule.cutOffErrors.contains) == true ? .stopped : agentEvent.outcome
            turnEndedElsewhere(agentEvent.key, outcome: outcome, chat: mode == .chat, at: now)
            boardShowsTurnEnded(agentEvent.key, at: now)
        }
        let actEnded = actEnded || streamAct(agentEvent, now, &fx)
        // A call that ended an act still ends in its lane (else the lane
        // says "running the tests" on, then how long it has run); only its
        // word comes no further forward.
        let called = stray ? nil : streamCall(agentEvent, program: agentEvent.program, mode: mode, at: now)
        let forward = actEnded ? nil : called
        publish(now, &fx)
        // A word comes forward from the desk's monitor: in chat there's none,
        // and the strip alone names the call. The event's turn was at work
        // before it, or is now (its first edit).
        let works = mode == .work || sessions[agentEvent.key].map { self.mode(of: $0, at: now) } == .work
        // Only the front agent's: the stage and the top line are its.
        let ours = watched(at: now).map { $0 == agentEvent.key } ?? true
        if let forward, works, ours { call(forward, session: agentEvent.key, for: event.seq, now, &fx) }
        return fx
    }

    /// A call beginning or ending a work act, recorded so the brain hears of it.
    /// Whether it ended one, as then its word comes forward no further.
    func streamAct(_ e: AgentEvent, _ now: Int64, _ fx: inout [CoreEffect]) -> Bool {
        guard config.workStream, e.kind == .tool, e.tool != nil else { return false }
        let changed: WorkStream.Act?
        switch e.phase {
        case .start: changed = stream.startAct(e, program: e.program, at: now)
        case .end: changed = stream.endAct(e, at: now)
        default: return false
        }
        guard let act = changed else { return false }
        fx.append(.record(actRecord(act, e, at: now)))
        return e.phase == .end
    }

    /// The work act a call's end ends, ended now and recorded, or nil: for
    /// the pipeline to log before the call's own event (`Pipeline.agent`).
    /// The act's record is held from the brain (`TranscriptView.held`), and
    /// the harness passes an event at wake 0 over for anything newer with a
    /// line, held or not: logged after the call, the act's end would
    /// silence the call's own line, a check's 3rd failure or a fix among
    /// them.
    public func actEnd(by event: Event, at now: Int64) -> Event? {
        guard config.workStream, let e = AgentEvent(event), e.kind == .tool, e.phase == .end, e.tool != nil,
              let act = stream.endAct(e, at: now) else { return nil }
        return actRecord(act, e, at: now)
    }

    /// The record of `act` beginning or ending at `e`, so the brain hears of it.
    func actRecord(_ act: WorkStream.Act, _ e: AgentEvent, at now: Int64) -> Event {
        Event(at: now, source: .boop, type: .act, phase: e.phase == .start ? .start : .end,
              row: ActRow(specificType: AnyWord(rawValue: act.kind), session: act.session, words: act.words, passed: act.passed,
                          topic: e.topic))
    }

    /// What the work stream makes of an agent's event: a call joins its
    /// session's lane, and one may come forward.
    func streamCall(_ e: AgentEvent, program: String?, mode: TurnMode, at now: Int64) -> WorkStream.Forward? {
        guard config.workStream else { return nil }
        switch (e.kind, e.phase) {
        case (.turn, .start):
            stream.turnStarted(e.key)
            return nil
        case (.tool, .start) where e.tool != nil:
            colour(e.key)
            return stream.started(e, program: program, at: now)
        case (.tool, .end) where e.tool != nil:
            return stream.ended(e, program: program, at: now)
        case (.subagent, .end):
            return stream.helperBack(e.key, at: now)
        case (.turn, .end) where e.notice == nil && e.hook != Core.agentGone && mode == .work:
            // Not Claude's idle notice, nor an agent that's gone: nobody did
            // anything; nor a chat turn's, with no desk to gather.
            return stream.turnEnded(e, at: now)
        default:
            return nil
        }
    }

    /// A word that comes forward, for the device, after the `state` of the
    /// same input: not while something needs you or `listening` holds the
    /// screen. Recorded as a `did` with no message, so the transcript keeps
    /// it and the brain's lines count only the moments that hit
    /// (`TranscriptView`).
    func call(_ f: WorkStream.Forward, session key: String, for seq: Int?, _ now: Int64, _ fx: inout [CoreEffect]) {
        guard !needsYouShowing, !showsListening(at: now) else { return }
        fx.append(.call(f.args))
        var did = Event.did("", for: seq, action: WorkStream.action, by: "rule",
                            facts: ["as": .string(f.style), "word": .string(f.word), "session": .string(key)], at: now)
        did.data["message"] = nil
        fx.append(.record(did))
    }

    /// `event` without the name, app, app session and thread, mode, process
    /// and terminal its session already has, which `apply` carries on, so the
    /// transcript doesn't repeat them on every line. A launch reads back
    /// only the last day, which can start after the event that last
    /// carried one: so a session this core doesn't hold, or forgets before
    /// the event, gets them all, and so do its first event of each day and
    /// every request (a needs-you), so a launch knows a waiting agent's
    /// process and where its thread opens. A fact a launch missed comes
    /// back with the session's next event, since the core then lacks it.
    func unrepeated(_ event: Event) -> Event {
        guard let e = AgentEvent(event), SessionFold.step(e) != .needsYou, let s = sessions[e.key],
              !SessionFold.forgotten(s.lastEventAt, at: e.at), config.time.day(s.lastEventAt) == config.time.day(e.at)
        else { return event }
        var event = event
        for (key, held) in [("name", s.name), ("app", s.app), ("app_session", s.appSession), ("app_thread", s.appThread)]
        where held != nil && event[key]?.string == held {
            event.data[key] = nil
        }
        if let mode = e.mode, (mode == "plan") == s.planMode { event.data["mode"] = nil }
        if e.process != nil, e.process == s.process { event.data["process"] = nil }
        if e.terminal != nil, e.terminal == s.terminal { event.data["terminal"] = nil }
        return event
    }

    /// A launch picks the sessions up from the transcript it reads back, as
    /// the view does: each agent event is taken as
    /// `handle` takes it, and the timers run at every event's time, as the
    /// last launch's ticks did when they recorded something. What the
    /// rules did then is recorded already, so nothing is carried out.
    /// Which requests were shown is what the `needs_you` records say:
    /// where the sessions folded again disagree (a launch that missed an
    /// end, or ran the timers at other times), the first publish records
    /// the start or end that's missing, with why a request the read-back
    /// cleared did. A request you dismissed stays dismissed while its
    /// session still waits on it, resting from when you dismissed it.
    public func replay(_ event: Event) {
        nudges.replayedThrough = max(nudges.replayedThrough, event.seq)
        readingBack.on = true
        defer { readingBack.on = false }
        // Older builds inferred Codex attention from a pre-review hook.
        // Replaying that inference must not restore an alert or thank the
        // person when this launch clears it.
        if event.type == .needsYou, event["agent"]?.string == "codex", event["requires_user_input"]?.bool != true { return }
        if let agentEvent = AgentEvent(event) {
            fold(agentEvent, ref: event.seq)
            return
        }
        advance(to: event.at)
        replayQuiet(event)
        if event.type == .presence {
            awayFromMac = event.phase == .start
            if event.phase == .end { cards.youAreBack(at: event.at) }
        }
        if event.type == .lock { screenLocked = event.phase == .start }
        if event.type == .needsYou, let session = event.session,
           let agent = event["agent"]?.string.flatMap(Agent.init(rawValue:)) {
            let key = SessionFold.key(agent, session)
            var note = Note(agent: agent, id: session)
            if event.phase == .start {
                note.shown = true
            } else if event["why"]?.string == Why.dismissed.rawValue, let s = sessions[key], s.needsSince != nil {
                // This launch numbers the request afresh.
                note.dismissed = (s.request, event.at)
            }
            notes[key] = note.isEmpty ? nil : note
        }
    }

    /// An agent's event folded into the session table, the timers due by
    /// its time run first. A start, a stop and a helper coming back play
    /// no reaction: the work stream and the brain have them.
    /// `ref` is its `seq`, which a request it starts keeps.
    /// False for a helper's end that is no helper's return: Claude sends a
    /// `SubagentStop` for side jobs of its own that the agent never sent
    /// off, which are no news for the screen.
    @discardableResult
    private func fold(_ event: AgentEvent, ref: Int) -> Bool {
        let key = event.key
        // The timers due by the event's time first, to hear what they did.
        advance(to: event.at, sparing: key)
        let hadQuestions = sessions[key]?.inputRequests.isEmpty == false
        guard let change = tracker.handle(event, ref: ref) else { return true }
        if hadQuestions, sessions[key]?.inputRequests.isEmpty != false, event.inputReply == nil {
            notes[key, default: Note(agent: event.agent, id: event.session)].why = .questionClosed
        }
        noteCrew(event, change: change)
        // Native questions, turn changes and session ends win immediately.
        if let badge = desktopApprovals[key], approvalTarget(key, at: event.at) != badge.target {
            desktopApprovals[key] = nil
        }
        desktopDisplay[key] = nil
        desktopFinished.remove(key)
        if change == .sessionEnded && event.agent == .codex {
            desktopEnds[key] = event.at
            if desktopEnds.count > 128, let oldest = desktopEnds.min(by: { $0.value < $1.value }) {
                desktopEnds[oldest.key] = nil
            }
        }
        if case .subagentEnded(returned: false) = change { return false }
        switch change {
        case .turnStarted, .turnEnded, .sessionEnded:
            held[key] = nil
            if change == .sessionEnded { turnCalls[key] = nil; asking[key] = nil }
            // Last turn's cards go as you prompt; its result shows as it ends.
            switch change {
            case .turnStarted:
                cards.turnStarted(key)
                boardShowsTurnStarted(key)
                asking[key] = nil
            case .turnEnded: cards.turnEnded(key, away: awayFromMac, at: event.at)
            default: break
            }
        case .callEnded(let call, _):
            // The activity the call showed holds from now.
            if let call, held[key]?.act == Core.act(call) { held[key]?.at = event.at }
            // A call seen only by its end did its work too.
            if call == nil, event.tool != nil {
                turnCalls[key, default: TurnMode.Calls()].call(tool: event.tool, topic: event.topic, helper: event.subagent != nil,
                                                                turn: sessions[key]?.turn.startedAt)
            }
        case .callStarted(let call):
            turnCalls[key, default: TurnMode.Calls()].call(tool: call.tool, topic: call.topic, helper: !call.by.isEmpty,
                                                            turn: sessions[key]?.turn.startedAt)
        case .sessionStarted, .asked, .subagentStarted, .subagentEnded, .requestExpired, .agentGone,
             .sessionGone, .other:
            break
        }
        return true
    }

    /// A rule's reaction, in Boop's mood with a
    /// variation at random, never the one it played last: not while
    /// something needs you or `listening` holds the screen. The device also skips
    /// it while a brain reaction plays (`if_free`), unless it holds up a
    /// sign (`BoopDevice.play`). Recorded as a `did` named after it, for
    /// the event `seq` that played it, as the poke's answer is, so the
    /// brain hears that Boop already reacted: in the words `said`, or
    /// `played`'s.
    func play(_ rule: Moment, for seq: Int?, _ now: Int64, _ fx: inout [CoreEffect], said: String? = nil) {
        guard rule.anim != nil || rule.mood != nil, !needsYouShowing, !showsListening(at: now) else { return }
        fx.append(.reaction(rule))
        var did = Event.did(said ?? "", for: seq, action: rule.name, by: "rule", at: now)
        if said == nil { did.data["message"] = nil }
        fx.append(.record(did))
    }

    /// The writer's line (`LineWriter`) about `about`, a beat after its Moment
    /// played, as that Moment's late thought: `sign` low on the sign (none for nil, a
    /// line said aloud that no sign draws), in `face` or the mood's own,
    /// and `words` said aloud in live speech (`sound`), or by the board with
    /// the recording nearest to them (`said`, `NearestRecording`), or only
    /// shown; `saidBy` keeps which (`DidRow.saidBy`). Nothing while Boop
    /// listens, or something needs you, but for an answer to your words
    /// (`reply`), whose sign shows under the request. Said aloud, its record counts
    /// toward the day's speech (`Normals`), but for an answer to a `touch`,
    /// as a touch's recorded word doesn't. `facts` go on its record: the
    /// idle beat it brought up.
    public func writerSays(_ words: String, sign: String?, face: String?, sound: Sound? = nil, said: NearestRecording.Pick? = nil, saidBy: String? = nil, touch: Bool = false, work: Bool = false,
                         reply: String? = nil, show: Moment.Screen? = nil, waitsMs: Int? = nil, facts: [String: JSONValue] = [:], for seq: Int?, about: Int? = nil, at now: Int64) -> [CoreEffect] {
        guard !needsYouShowing || reply != nil, !showsListening(at: now) else { return [] }
        let face = face ?? mood()
        var thought = Moment.Thought(face: face, loops: 1, sign: sign, low: true)
        (thought.reply, thought.show) = (reply, needsYouShowing ? nil : show)
        thought.waitsMs = waitsMs
        var facts = facts
        facts[MomentOutput.saidByFact] = saidBy.map { .string($0) }
        if let sound {
            thought.voice = .line(SpokenLine(words: words, feeling: face), sound)
            facts[MomentOutput.writerAloudFact] = true
        } else if let said {
            if !said.takes.isEmpty {
                thought.voice = .recorded(said.takes)
                facts["takes"] = .array(said.takes.map { .string($0.id) })
            }
            facts[NearestRecording.stepFact] = .string(said.step.rawValue)
            if let score = said.score { facts[NearestRecording.scoreFact] = .double((score * 100).rounded() / 100) }
        }
        if touch { facts[MomentOutput.touchWordFact] = true }
        if work { facts[MomentOutput.workLineFact] = true }
        let m = Moment(about: about ?? seq, thought: thought)
        return [.reaction(m), .record(Event.did(words, for: seq, action: m.name, by: "mind", facts: facts, at: now))]
    }

    /// The writer had no answer for a moment whose words the rules left to
    /// it: the takes the rules chose for it (`MomentOutput.Withheld.takes`)
    /// are said after all, so a writer in trouble costs no moment its voice.
    /// `sign` and `show` are the status card's, for a question it left
    /// unanswered (`Runtime.writerStatus`).
    public func ruleSays(_ takes: [Recording], sign: String? = nil, show: Moment.Screen? = nil, reply: String? = nil, for seq: Int?, about: Int? = nil,
                         at now: Int64) -> [CoreEffect] {
        guard !takes.isEmpty || sign != nil, !needsYouShowing || reply != nil, !showsListening(at: now) else { return [] }
        var thought = Moment.Thought(face: mood(), loops: sign == nil ? 1 : 2, voice: .recorded(takes), sign: sign)
        thought.reply = reply
        thought.show = sign == nil || needsYouShowing ? nil : show
        let m = Moment(about: about ?? seq, thought: thought)
        var did = Event.did("", for: seq, action: m.name, by: "rule",
                            facts: ["takes": .array(takes.map { .string($0.id) }), NearestRecording.stepFact: .string(NearestRecording.Step.plain.rawValue)], at: now)
        did.data["message"] = nil
        if let sign { did.data["sign"] = .string(sign) }
        return [.reaction(m), .record(did)]
    }

    /// A turn of the session `key` ended asking you something (its last
    /// message's reading, `MessageText.Kind.question`): the Moment's tilt
    /// is the rules' (`MomentRule.move`); this keeps when, for the tap.
    public func asked(_ key: String, at now: Int64) {
        guard sessions[key] != nil else { return }
        asking[key] = now
        askTapped.remove(key)
    }

    /// A question still waits `tapAfterMs` after its turn ended, with you
    /// at the Mac and nothing on the screen over it: Boop taps the glass
    /// once, softly (the pack's `reply-tap`), in its resting face, and no
    /// more. Your next prompt in that session answers it; locked or away,
    /// nothing waits for your return.
    public static let tapAfterMs: Int64 = 60_000, tapReply = "tap"

    func tapAsked(_ now: Int64, _ fx: inout [CoreEffect]) {
        asking = asking.filter { sessions[$0.key] != nil }
        askTapped.formIntersection(asking.keys)
        for (key, at) in asking where now - at >= Self.tapAfterMs && askTapped.insert(key).inserted {
            guard let s = sessions[key], !screenLocked, !awayFromMac else { continue }
            // Another agent's than the one on the screen says whose it is.
            let who = watched(at: now) == key ? nil : Moment.Who(agent: s.agent.rawValue, thread: threadName(of: key), opens: s.thread)
            play(Moment(reflex: .init(who: who, loops: 1, move: Self.tapReply, face: mood())), for: nil, now, &fx)
        }
    }

    /// Onboarding's greeting on the board, `reaction`: a rule's reaction
    /// for no event, played and recorded as the rules' others are.
    @discardableResult
    public func greet(_ reaction: Moment, at now: Int64) -> [CoreEffect] {
        var fx: [CoreEffect] = []
        play(reaction, for: nil, now, &fx)
        return fx
    }

    /// A tap on the device, recorded as the poke `seq`, on the brain's
    /// finish for `finish`'s thread, if the device said so. The device has
    /// already reacted.
    @discardableResult
    public func poke(at now: Int64, seq: Int? = nil, finish: ThreadRef? = nil, touch: Bool = true) -> [CoreEffect] {
        var fx: [CoreEffect] = []
        touched(at: now)
        if touch { shownUp(at: now) }
        advance(to: now)
        poked(now, seq: seq, finish: finish, &fx)
        publish(now, &fx)
        return fx
    }

    /// BOOT pressed with someone in line (`line`), recorded as `seq`: it
    /// hands you the next agent (`pressed`).
    @discardableResult
    public func press(at now: Int64, seq: Int? = nil) -> [CoreEffect] {
        var fx: [CoreEffect] = []
        advance(to: now)
        pressed(now, seq: seq, &fx)
        publish(now, &fx)
        return fx
    }

    @discardableResult
    /// Onboarding's practice request up, or down.
    public func setPractice(_ on: Bool, at now: Int64) -> [CoreEffect] {
        practice = on ? BoardState.Attention(agent: "practice", project: "Tap me to answer", more: 0,
                                                id: Core.practiceRequest) : nil
        var fx: [CoreEffect] = []
        publish(now, &fx)
        return fx
    }

    public func setColor(_ color: Int, at now: Int64) -> [CoreEffect] {
        config.color = max(0, min(BuddyColor.all.count - 1, color))
        var fx: [CoreEffect] = []
        publish(now, &fx)
        return fx
    }

    public func setVolume(_ volume: Int, at now: Int64) -> [CoreEffect] {
        config.volume = max(0, min(10, volume))
        var fx: [CoreEffect] = []
        publish(now, &fx)
        return fx
    }

    /// A moment of growth: a level reached, or today's ring closing.
    public enum GrowthBeat: Equatable, Sendable {
        case level(Int)
        case ringClosed
    }

    /// Boop grew: each beat is logged and its rule moment plays once nothing
    /// needs you or listens, after the `state` that carries the new ring.
    @discardableResult
    public func grew(_ beats: [GrowthBeat], at now: Int64) -> [CoreEffect] {
        growthHeld += beats.filter { !growthHeld.contains($0) }
        var fx: [CoreEffect] = []
        publish(now, &fx)
        return fx
    }

    /// The growth waiting for nothing to need you (`growthHeld`): one
    /// event that says what happened, and one moment for it all.
    func recordGrowth(_ now: Int64, _ fx: inout [CoreEffect]) {
        guard !growthHeld.isEmpty, needsYouBlock == nil, !showsListening(at: now) else { return }
        // Boop starts things only when idle: the ring waits for the turns to end.
        if growthHeld == [.ringClosed], groups(at: now).working.count > 0 { return }
        let beats = growthHeld
        growthHeld = []
        // The last level, of one held past the next.
        let level = beats.compactMap { if case .level(let n) = $0 { n } else { nil } }.last
        let ring = beats.contains(.ringClosed)
        fx.append(.record(Self.growthEvent(level: level, ring: ring, at: now)))
        // The ring closing: its XP and the days in a row, held low in gold
        // behind a full ring. A level: its words held low in gold behind a
        // star, the rim glowing gold; with the ring, held up on the sign.
        let n = level
        var m = Moment(mood: n != nil ? Self.levelFace : Self.ringFace, loops: 2,
                       reason: n.map { Narration.fit(["level \($0)!"], name: config.pack.name) } ?? nil)
        if ring {
            m.reflex?.gold = Self.ringSign(daysInARow: daysInARow())
            m.reflex?.mark = .ring
            m.reflex?.sign = n.map(Self.levelSign)
        } else if let n {
            m.reflex?.gold = Self.levelSign(n)
        }
        play(m, for: nil, now, &fx)
    }

    /// The `growth` event: the `level` reached, if one was, and whether
    /// today's `ring` closed.
    public static func growthEvent(level: Int?, ring: Bool, at now: Int64) -> Event {
        Event(at: now, source: .boop, type: .growth,
              row: GrowthRow(specificType: level != nil ? .level : .ring, level: level, ring: ring ? true : nil))
    }

    /// The level-up's words, held low in gold: `level 12!`, lower case, as
    /// everything Boop holds is.
    public static func levelSign(_ level: Int) -> String { "level \(level)!" }
    /// What Boop holds low as today's ring closes: `100 XP today, day 12`,
    /// or with no days in a row to tell, `100 XP today`.
    public static func ringSign(daysInARow: Int) -> String {
        "\(Growth.perDay) XP today" + (daysInARow > 1 ? ", day \(daysInARow)" : "")
    }
    /// The faces the growth moments play: a level, the ring.
    static let levelFace = "proud", ringFace = "happy"

    /// Today's occasions at `now` (`Days.special`).
    func specialDays(at now: Int64) -> [Days.SpecialDay] {
        Days.special(at: wall(now), hatched: config.hatched, name: config.pack.name, time: config.time)
    }

    /// Today's special day's sign (`Happy Halloween!`, `Day 50!`), or nil
    /// on a plain day: the day's first hello holds it up
    /// (`TranscriptView.hello`), so what Boop wears all day has a reason
    /// you saw.
    public func daySign(at now: Int64) -> String? { Days.greeting(specialDays(at: now)) }

    /// How many days Boop is old at `now`, for the narration, or nil on the
    /// day it hatched, or with no hatching known.
    public func dayCount(at now: Int64) -> Int? {
        guard let hatched = config.hatched else { return nil }
        let days = config.time.days(from: hatched, to: wall(now))
        return days > 0 ? days : nil
    }

    /// Something the state reads changed outside the core (the mood output
    /// saved a new mood, or the XP changed with nothing to celebrate): a `state` carries it at once.
    @discardableResult
    public func stateChanged(at now: Int64) -> [CoreEffect] {
        var fx: [CoreEffect] = []
        publish(now, &fx)
        return fx
    }

    /// The wall clock's time at the steady time `now`: days and times of
    /// day follow it, and timers don't.
    public func setWallClock(_ wallMs: Int64, at now: Int64) {
        wallOffsetMs = wallMs - now
    }

    /// Timers: the Codex grace period, the safety net, the mic's 30 s
    /// limit and the reply's 8 s wait.
    @discardableResult
    public func tick(at now: Int64) -> [CoreEffect] {
        var fx: [CoreEffect] = []
        advance(to: now)
        tapAsked(now, &fx)
        if let mic = pushToTalk.mic, now - mic.since >= Self.listenLimitMs {
            // The device's own button hits the same limit.
            stopListening(ListenWhy.limit, now, &fx)
        } else if pushToTalk.mic == nil, let until = pushToTalk.replyUntil, now >= until {
            // The device stopped holding `listening` for the reply on its own.
            endListening(ListenWhy.timedOut, now, &fx, stop: false)
        }
        publish(now, &fx)
        return fx
    }

    // MARK: - Reading

    /// What a waiting session's request asks of you.
    static func kind(of s: Session) -> BoardState.Attention.Kind {
        .of(asking: s.asking?.rawValue, tools: Array(s.askers.values))
    }

    public func snapshot(at now: Int64) -> BoardState {
        let (shown, dismissed, working, idle) = groups(at: now)
        // Idle's tier counts from the latest a session came to rest, once
        // nothing works.
        let rests = resting(idle: idle, dismissed: dismissed)
        let dozed = working.isEmpty && dozedOff(at: now, rests: rests, waiting: !shown.isEmpty || !dismissed.isEmpty)
        // With no session open, awake while you're at the Mac (`sleepsAlone`).
        let asleep = sessions.isEmpty ? sleepsAlone(at: now) : dozed
        // Only chat with nobody at the Mac: it rests, as idle.
        let base = !working.isEmpty && !chatRests ? "working" : asleep ? "asleep" : "idle"
        // The request the screen shows is the watched agent's; while you
        // look at another (`pickHoldMs`) the oldest still is the Mac's, and
        // the board shows it in the row.
        let asker = frontAsker(at: now)
        let attn = (asker ?? shown.first).map {
            BoardState.Attention(
                agent: $0.agent.rawValue, project: BoardState.clip($0.project, marked: true, max: BoardState.maxSignBytes),
                name: BoardState.boardName($0.name).map { BoardState.clip($0, marked: true, max: BoardState.maxSignBytes) } ?? "",
                more: shown.count - 1, id: $0.request, kind: Self.kind(of: $0))
        } ?? practice
        let inRow = asker == nil && !shown.isEmpty
        // Needs you on the board's screen: then nothing else it draws.
        let needsYou = attn != nil && !inRow
        // What the agents are doing shows only in the working look, and
        // not while something needs you: at the desk, or chat's stage off it.
        let act = base == "working" && !needsYou ? shownAct?.act.rawValue ?? shownChat?.rawValue : nil
        let helpers = working.reduce(0) { $0 + $1.helpers.count }
        // The turn that has run longest first, then those whose start
        // isn't known (a helper working on after its turn): the board shows
        // the first list among them.
        // The front agent's alone while there is one: the top line names it.
        let front = watched(at: now)
        let longest = working.filter { front == nil || $0.key == front }
            .sorted { ($0.turn.startedAt ?? .max, $0.order) < ($1.turn.startedAt ?? .max, $1.order) }
        let todos = !needsYou ? longest.lazy.compactMap(\.todos).first : nil
        let todo = todos.map { BoardState.Todo(done: $0.done, total: $0.total) }
        // The work stream's lanes, while the agents work and nothing
        // needs you; the drawer's open list says them too.
        let drawer = drawerOpen(at: now)
        let calls = config.workStream && base == "working" && !needsYou
            ? stream.calls(Set(working.map(\.key).filter { front == nil || $0 == front }), at: now) : []
        // An act in `state` while nothing else holds the screen: back when
        // that's over, where it got to. Only the front agent's: the top
        // line names that agent, and says what it runs.
        let ownAct = stream.act.flatMap { act in front == nil || front == act.session ? act : nil }
        let workAct = config.workStream && !needsYou && !showsListening(at: now) ? ownAct.map {
            BoardState.WorkAct(kind: $0.kind, words: $0.words, result: $0.passed.map { $0 ? "p" : "f" })
        } : nil
        var snapshot = BoardState(doing: base, activity: act, mood: mood(), attn: attn, working: working.count,
                                     idle: rests.count, helpers: helpers, vol: config.volume, color: config.color,
                                     when: when(at: now, workingSince: stretchStart(working, at: now),
                                                idleSince: working.isEmpty ? rests.max() : nil), todo: todo, calls: calls)
        snapshot.workAct = workAct
        snapshot.attnInRow = inRow
        watchFields(into: &snapshot, at: now)
        // With no agent open, the row's place says what today came to, once it came to something.
        if snapshot.pips.isEmpty, let turns = turnsToday(), let xp = growth()?.today, turns > 0 || xp > 0 {
            snapshot.today = BoardState.Today(turns: turns, xp: xp)
        }
        let energy = self.energy(at: now, workingSince: stretchStart(working, at: now))
        snapshot.energy = energy == .normal ? nil : energy.rawValue
        snapshot.pointer = along.pointer
        if config.pack.name != config.pack.ownName { snapshot.buddy = config.pack.name }
        if !needsYou, !drawer, let up = boardShow(at: now) {
            // A show outranks a card and a live picture: the board holds it
            // up for its time, its agent's screen.
            snapshot.show = BoardState.ShowField(id: up.id, headline: up.show.headline, slot: slot(of: up.key),
                                                    agent: windowTitle(of: up.key, agent: up.agent),
                                                    scene: up.show.scene != nil, next: up.show.next)
        } else if !needsYou, !drawer {
            // A result is for you, and shows; a status is no card of words
            // any more: the agent the screen follows holds a live picture of
            // its work instead, while it works (`picture`).
            if let card = cardShow(at: now), card.result {
                snapshot.card = card
            } else if base == "working", let key = watched(at: now), working.contains(where: { $0.key == key }),
                      let picture = picture(for: key, at: now) {
                snapshot.pic = BoardState.PictureShow(slot: slot(of: key),
                                                         agent: windowTitle(of: key), picture: picture)
            }
        }
        snapshot.fitTheLine()
        // Last: its rows are what gets cut to fit the board's line.
        if drawer { list(into: &snapshot, at: now) }
        return snapshot
    }

    /// How long every session rests, nothing waiting on you, before Boop
    /// falls asleep with them still open (a terminal left open overnight):
    /// at night after 10 minutes, by day after an hour.
    public static let dozeOffNightMs: Int64 = 10 * 60_000
    public static let dozeOffMs: Int64 = 60 * 60_000

    /// Boop sleeps at once, as the brain chose at your lock at night, with agents
    /// open or not, and the dream follows as for any sleep. An agent's work
    /// or a request still shows; once they're over it sleeps on.
    @discardableResult
    public func nap(at now: Int64) -> [CoreEffect] {
        var fx: [CoreEffect] = []
        advance(to: now)
        napping = true
        publish(now, &fx)
        return fx
    }

    /// You showed up (an unlock, your coming back, a touch or your words):
    /// the nap is over, and a doze with agents open counts its quiet from
    /// now (`dozedOff`), so Boop wakes to you.
    @discardableResult
    public func endNap(at now: Int64) -> [CoreEffect] {
        let dozing = dozes(at: now)
        shownUpAt = now
        guard napping || dozing else { return [] }
        var fx: [CoreEffect] = []
        advance(to: now)
        napping = false
        publish(now, &fx)
        return fx
    }

    /// How long a quiet sends Boop to sleep at `now`.
    func dozeMs(at now: Int64) -> Int64 { calendar(at: now).contains("night") ? Self.dozeOffNightMs : Self.dozeOffMs }

    /// Why Boop is doing what it's doing at `now`, for the popover, where the
    /// board has no room or no call to say: asleep, just woken, or at a work act.
    public func doingReason(at now: Int64) -> Narration? {
        let name = config.pack.name
        if let w = woke, now - w.at < Self.wokeShownMs { return w.why }
        let s = snapshot(at: now)
        if s.doing == "asleep" {
            return sleepingWhy(at: now)
        }
        if let act = stream.act, act.passed == nil, let session = sessions[act.session] {
            return Narration.act(act.words == "deploy" ? "deploy" : act.kind, agent: session.agent.rawValue, on: Self.on(session), name: name)
        }
        return nil
    }
    private func sleepingWhy(at now: Int64) -> Narration {
        let alone = sessions.isEmpty
        return Narration.sleeping(noAgents: alone && lastInputAt == nil, napping: napping,
                                  away: alone && (awayFromMac || screenLocked), dozeMs: dozeMs(at: now), name: config.pack.name)
    }

    /// Whether Boop sleeps at `now` with no session open: awake while
    /// you're at the Mac; asleep once you're away, the screen is locked,
    /// it went for its nap, or you've been still its doze time (`dozeMs`,
    /// from your last input) with no music on, or while nothing has said
    /// you're here at all.
    public func sleepsAlone(at now: Int64) -> Bool {
        guard let last = lastInputAt else { return true }
        return awayFromMac || screenLocked || napping || (now - last >= dozeMs(at: now) && !along.music)
    }

    /// You touched the board: you're here, for Doing (`lastInputAt`).
    func touched(at now: Int64) {
        if let last = lastInputAt, now > last { lastInputAt = now }
    }

    /// The Mac's screen locked or unlocked: with no session open, Boop
    /// sleeps while it's locked.
    @discardableResult
    public func lock(_ locked: Bool, at now: Int64) -> [CoreEffect] {
        guard locked != screenLocked else { return [] }
        var fx: [CoreEffect] = []
        advance(to: now)
        newsWaits(from: locked, at: now)
        screenLocked = locked
        if !locked {
            touched(at: now)
            shownUp(at: now)
        }
        publish(now, &fx)
        return fx
    }
    /// How long the popover says what woke Boop.
    static let wokeShownMs: Int64 = 60_000

    /// " on api", where a session works, as the narration says it.
    static func on(_ s: Session) -> String {
        var thread: [String: JSONValue] = ["project": .string(s.project)]
        if let w = s.workspace { thread["workspace"] = .string(w) }
        return Narration.place(thread).map { " on \($0)" } ?? ""
    }

    /// The caption for Doing going from `before` to `after` at `now`, with no
    /// card or Moment to say so: falling asleep and waking. A nap's is the
    /// Moment's that took it.
    func doingFact(from before: String, to after: String, at now: Int64) -> String? {
        let name = config.pack.name
        if after == "asleep" {
            return sleepingWhy(at: now).fact
        }
        guard before == "asleep", after == "working", let s = groups(at: now).working.first else { return nil }
        let why = Narration.woken(by: s.agent.rawValue, on: Self.on(s), name: name)
        woke = (why, now)
        return why.fact
    }

    /// Whether Boop has dozed off at `now` though sessions are open: it
    /// went for a nap, or they all rest, the latest since `rests.max()`
    /// (or since you last showed up or touched the Mac, when that is later),
    /// with no music on; and nothing waits on you.
    func dozedOff(at now: Int64, rests: [Int64], waiting: Bool) -> Bool {
        guard !waiting else { return false }
        if napping { return true }
        guard !along.music, let rested = rests.max() else { return false }
        return now - max(rested, shownUpAt ?? .min, lastInputAt ?? .min) >= dozeMs(at: now)
    }

    /// The sessions as a `status` reply reads them at `now`, with each
    /// one's latest result from `results` and what you last asked it for
    /// from `asked`, by session: whether it waits on you, since when it
    /// works and its to-do list. A request you dismissed still waits on
    /// you; one that shows holds every reaction back, the screen answering
    /// for it.
    public func status(at now: Int64, results: [String: StatusReply.Result],
                       checks: [String: [String: StatusReply.Result]] = [:], asked: [String: PromptReading.Kind] = [:],
                       forLocalReply: Bool = false) -> [StatusReply.Agent] {
        let (shown, dismissed, working, idle) = nativeGroups(at: now)
        // Only the local answer to "what are you doing?" includes visible
        // approvals. The model's status and history remain hook-only.
        var needs = Set((shown + dismissed).map(\.key))
        if forLocalReply { needs.formUnion(desktopApprovals.compactMap { $0.value.display == nil ? nil : $0.key }) }
        let works = Set(working.map(\.key)).subtracting(needs)
        return (shown + working + dismissed + idle).map { s in
            var agent = StatusReply.Agent(agent: s.agent.rawValue, places: [s.project, s.workspace, s.name].compactMap { $0 },
                         needsYou: needs.contains(s.key), workingSince: works.contains(s.key) ? s.turn.startedAt ?? now : nil,
                         restingSince: works.contains(s.key) || needs.contains(s.key) ? nil : s.turn.lastEndedAt ?? s.lastEventAt,
                         todo: works.contains(s.key) ? s.todos.map { BoardState.Todo(done: $0.done, total: $0.total) } : nil,
                         result: results[s.key], asked: asked[s.key], desk: rows[s.key])
            agent.name = threadName(of: s.key)
            agent.askedYou = asking[s.key] != nil
            agent.checks = checks[s.key] ?? [:]
            return agent
        }
    }

    /// The threads at rest at `now`, for what Boop notices of them: only
    /// those with a turn that ended, as one just opened has no news.
    func resting(at now: Int64) -> [Notices.Thread] {
        nativeGroups(at: now).idle.compactMap { s in
            s.turn.lastEndedAt.map {
                Notices.Thread(key: s.key, agent: s.agent.rawValue, name: threadName(of: s.key), since: $0, asked: asking[s.key] != nil)
            }
        }
    }

    /// When the agents' working stretch at `now` began, the one the
    /// working tiers count from; nil while nothing works.
    public func stretchSince(at now: Int64) -> Int64? { stretchStart(groups(at: now).working, at: now) }

    /// The moment's tags for a reply's sign at `now`: `waiting` while
    /// something waits on you, `working` while an agent works.
    public func moment(at now: Int64) -> [String] {
        let (shown, dismissed, working, _) = groups(at: now)
        return (shown.isEmpty && dismissed.isEmpty ? [] : ["waiting"]) + (working.isEmpty ? [] : ["working"])
    }

    /// Whether the board's agents' drawer is open: it said so within
    /// `drawerQuietMs` (it says so again every 10 s), and hasn't said it
    /// shut.
    func drawerOpen(at now: Int64) -> Bool { drawerHeardAt.map { now - $0 < Self.drawerQuietMs } ?? false }
    public static let drawerQuietMs: Int64 = 25_000

    /// The drawer's rows, each with its pip's kind, in what needs you
    /// first: the requests that show, then those you put off (each oldest
    /// first), then the sessions working, then those resting, the latest to
    /// come to rest first;
    /// from the row the board asked for (`drawerFrom`), or near the end as
    /// near it as still fills the rows the line carries; `maxRows` of them,
    /// their names cut shorter (`rowCuts`) till they fit the board's line,
    /// and only then fewer, so every row can still be reached.
    func list(into snapshot: inout BoardState, at now: Int64) {
        let (shown, dismissed, working, idle) = groups(at: now)
        let rested = idle.sorted {
            ($0.turn.lastEndedAt ?? $0.lastEventAt, $0.order) > ($1.turn.lastEndedAt ?? $1.lastEventAt, $1.order)
        }
        let busy = Set(working.map(\.key)), showing = Set(cards.showing(in: cardOrder(at: now), at: now))
        // At rest, how its last turn ended while that's news, as a sign that
        // counts it says ("3 done"): the row below forgets it once you've seen it.
        let all = (shown + dismissed + working + rested).map { s in
            let kind = pipKind(s.key, shown: shown, busy: busy, showing: showing, at: now)
            return (s, String(kind == "i" ? endings[s.key]?.kind ?? kind : kind))
        }
        let names = threadNames
        let given = snapshot
        // The rows from `skip`: as many of the window as fit the line.
        func listed(from skip: Int) -> BoardState {
            var snapshot = given
            let window = all.dropFirst(skip).prefix(BoardState.maxRows)
            snapshot.skip = skip
            // The rows come before the pips' names and numbers, which the
            // list covers, and the request's name, which the top line has: a
            // line with no room for every row whole loses those first.
            var unnamed = snapshot
            unnamed.pipNames = unnamed.pipNames.map { _ in "" }
            unnamed.pipIds = []
            if unnamed.watchName?.isEmpty == false {
                unnamed.attn?.project = ""
                unnamed.attn?.name = ""
            }
            let tries = [(snapshot, Self.rowCuts[0])] + Self.rowCuts.map { (unnamed, $0) }
            for (i, (start, cut)) in tries.enumerated() {
                let last = i == tries.count - 1
                snapshot = start
                snapshot.list = []
                snapshot.unlisted = all.count - skip
                for (s, status) in window {
                    let title = s.called
                    // The row's second line: its card's words while it has one,
                    // else the project under a thread's own name.
                    let under = cards.shown(s.key, at: now)?.text ?? (title == s.project ? nil : s.project)
                    let doing = busy.contains(s.key) ? stream.lanes[s.key]?.shown(at: now) ?? "" : ""
                    let row = BoardState.Row(
                        id: rows[s.key] ?? 0, status: status,
                        slot: config.workStream ? slot(of: s.key) : -1, agent: s.agent.rawValue,
                        title: Self.apart(title, among: names, columns: Self.cellColumns, max: cut.title, spare: 1)
                            ?? BoardState.clip(title, marked: true, max: cut.title),
                        project: under.map { cut.project > 0 ? BoardState.clip($0, marked: true, max: cut.project) : "" } ?? "",
                        doing: cut.doing > 0 ? WorkStream.clip(BoardState.drawable(doing), cut.doing) : "")
                    var next = snapshot
                    next.list?.append(row)
                    next.unlisted -= 1
                    guard next.fits else { break }
                    snapshot = next
                }
                if last || snapshot.list?.count == window.count { break }
            }
            return snapshot
        }
        // Near the end, as many before the row asked for as the line
        // carries: fewer than `maxRows` fit, so the last rows still come.
        snapshot = listed(from: max(0, min(drawerFrom, all.count - BoardState.maxRows)))
        for _ in 0..<3 {
            let near = max(0, min(drawerFrom, all.count - max(1, snapshot.list?.count ?? 0)))
            guard near != snapshot.skip else { break }
            snapshot = listed(from: near)
        }
        // Even the empty list and its counts must leave the line whole.
        snapshot.fitTheLine()
    }

    /// About how many columns a cell of the list has for a name.
    static let cellColumns = 14

    /// The longest title, project and doing a drawer's row carries, in
    /// bytes, each tried in turn till its rows all fit the line: as the
    /// board's fields hold them first, the project and the doing left
    /// out last.
    static let rowCuts: [(title: Int, project: Int, doing: Int)] = [
        (BoardState.maxTitleBytes, BoardState.maxProjectBytes, WorkStream.maxDoingBytes), (22, 14, WorkStream.maxDoingBytes),
        (16, 8, 16), (12, 0, 0),
    ]

    /// When the working stretch that `working`, the sessions working at
    /// `now`, are in began: the earliest start among their turns, or the
    /// stretch's own start when they took up again within
    /// `Tags.stretchRestMs` of resting. None while nothing works.
    func stretchStart(_ working: [Session], at now: Int64) -> Int64? {
        guard !working.isEmpty else { return nil }
        let begun = working.compactMap(\.turn.startedAt).min() ?? now
        guard let s = stretch else { return begun }
        if let rested = s.rested, begun - rested >= Tags.stretchRestMs { return begun }
        return min(s.start, begun)
    }

    /// Keeps the working stretch: on while the agents work, and once they
    /// all rest, when they came to rest, until their next stretch.
    func keepStretch(at now: Int64) {
        let (_, dismissed, working, idle) = groups(at: now)
        if let start = stretchStart(working, at: now) {
            stretch = (start, nil)
        } else if let s = stretch, s.rested == nil {
            stretch = (s.start, resting(idle: idle, dismissed: dismissed).max() ?? now)
        }
    }

    /// When each session that rests came to rest, as the board counts
    /// them (`idle`): an idle one when its last turn ended, else when it
    /// was last heard from, and one waiting on a request you dismissed when
    /// you dismissed it, since it waits on you as an idle session does.
    func resting(idle: [Session], dismissed: [Session]) -> [Int64] {
        idle.map { $0.turn.lastEndedAt ?? $0.lastEventAt } + dismissed.compactMap {
            desktopApprovals[$0.key]?.dismissedAt ?? notes[$0.key]?.dismissed?.at
        }
    }

    /// The tags on at `now`: the calendar's, then the tier reached, from the start
    /// of the working stretch (`workingSince`), else from when the latest
    /// session came to rest (`idleSince`), then your hands and the Mac's
    /// side, and the rest of you at the Mac, in `Tags.all`'s order.
    func when(at now: Int64, workingSince: Int64?, idleSince: Int64?) -> [String] {
        var on = calendar(at: now)
        if let since = workingSince ?? idleSince, let tier = Tags.tier(after: now - since) { on.append(tier) }
        if let macSide { on.append(macSide.tag) }
        on += along.tags
        return Tags.all.filter(on.contains)
    }

    /// The calendar's tags, worked out once a quarter of an hour.
    func calendar(at now: Int64) -> [String] {
        let wall = wall(now), slot = wall / 900_000
        if let c = whenCache, c.slot == slot, c.hatched == config.hatched { return c.tags }
        let tags = Days.tags(at: wall, hatched: config.hatched, time: config.time)
        whenCache = (slot, config.hatched, tags)
        return tags
    }

    /// Every session, for the popover's list, in `groups`' order: those
    /// whose request shows, then those whose request you dismissed, both
    /// waiting, then working, then idle. The first waiting is the one the
    /// sign names. The device doesn't get these.
    public func sessionList(at now: Int64) -> [SessionSummary] {
        let (shown, dismissed, working, idle) = groups(at: now)
        func summary(_ s: Session, _ status: SessionSummary.Status) -> SessionSummary {
            var summary = SessionSummary(s, status)
            if desktopDisplay[s.key] == nil { summary.name = crewNames.title(of: s) }
            // Since when it's been doing what it does: waiting since its
            // request, working since its turn started, resting since its
            // last turn ended (else since it was last heard from).
            let since = status == .waiting ? s.needsSince
                : status == .working ? s.turn.startedAt : s.turn.lastEndedAt ?? s.lastEventAt
            // To the second: the wall clock drifts by a millisecond from the
            // steady one, and that is no change to show.
            summary.since = since.map { Date(timeIntervalSince1970: (Double(wall($0)) / 1000).rounded()) }
            if config.workStream { summary.slot = slot(of: s.key) }
            summary.topic = topics[s.key]
            if status == .waiting { (summary.wants, summary.request) = (wants(s), s.request) }
            if status == .working { (summary.saying, summary.act) = (cards.held[s.key]?.status?.text, held[s.key]?.act) }
            if status == .idle {
                summary.finish = finishes[s.key]
                summary.wantsSignIn = summary.finish?.how == .signedOut && signedOut[s.agent] == .some(.some(s.key))
            }
            if status == .working, config.workStream, let lane = stream.lanes[s.key] {
                summary.word = lane.shown(at: now)
            }
            return summary
        }
        return shown.map { summary($0, .waiting) }
            + dismissed.map { var row = summary($0, .waiting); row.dismissed = true; return row }
            + working.map { summary($0, .working) }
            + idle.map { summary($0, .idle) }
    }

    /// What the call a waiting session asks for does, in the work
    /// stream's words; nil when no call of its is known.
    private func wants(_ s: Session) -> String? {
        guard Self.kind(of: s) == .approve else { return nil }
        let tools = Set(s.askers.values)
        let call = s.calls.values.filter { tools.contains($0.tool) }.max { $0.order < $1.order }
        switch call?.topic {
        case "tests"?: return "run the tests"
        case "build"?: return "build"
        case "deploy"?: return "deploy"
        default: break
        }
        guard let tool = call?.tool ?? tools.first(where: { !$0.isEmpty }) else { return nil }
        return switch ToolKind.of(tool) {
        case .shell: "run a command"
        case .edit: "edit a file"
        case .read: "read a file"
        case .search: "search your files"
        case .web: "look something up online"
        default: "use a tool"
        }
    }

    /// Why nothing but what you said wakes the brain (a tap then opens the
    /// thread), and no reaction plays, or nil: something needs you.
    public var needsYouBlock: String? {
        needsYouShowing ? "something needs you" : nil
    }

    /// Why a reaction can't play now, or nil: something needs you, or the
    /// mic is on, since a reaction would end `listening` before you've
    /// finished.
    public var reactionBlock: String? {
        needsYouBlock ?? replyBlock
    }

    /// Why a reply to what you said can't play now, or nil: only the mic
    /// still on. It shows over needs you, as listening does, its face and
    /// sign but not its voice (the board's rule).
    public var replyBlock: String? {
        pushToTalk.mic != nil ? "the mic is on" : nil
    }

    // MARK: - Rules

    /// The wall clock at steady time `now`.
    func wall(_ now: Int64) -> Int64 { now + wallOffsetMs }

    /// Whether "needs you" shows: then no event's pass starts.
    public var needsYouShowing: Bool {
        sessions.values.contains { $0.needsSince != nil && !isDismissed($0) }
            || desktopApprovals.values.contains { $0.display != nil && $0.dismissedAt == nil }
    }

    /// Who waits on you, as the models read it, the longest first: each by
    /// its thread's name and what it wants, and how many, `codex on "api" for
    /// an OK, claude on "blog" with a question (2 in all)`; one you put off
    /// says so. Nil for none.
    var waiting: String? {
        let all = sessions.values.filter { $0.needsSince != nil }.sorted { ($0.needsSince ?? 0, $0.key) < ($1.needsSince ?? 0, $1.key) }
        guard !all.isEmpty else { return nil }
        let each = all.prefix(Self.waitingNamed).map { s in
            let wants = switch Self.kind(of: s) {
            case .approve: "for an OK"
            case .question: "with a question"
            case .plan: "with a plan to read"
            }
            return "\(s.agent.rawValue) on \"\(threadName(of: s.key))\" \(wants)\(isDismissed(s) ? ", put off for later" : "")"
        }
        return each.joined(separator: ", ") + (all.count > 1 ? " (\(all.count) in all)" : "")
    }
    private static let waitingNamed = 4

    /// Whether `s` waits on a request you dismissed.
    func isDismissed(_ s: Session) -> Bool { s.needsSince != nil && notes[s.key]?.dismissed?.request == s.request }

    /// The sessions as Boop shows them at `now`, each in the tracker's
    /// order: those whose request shows (oldest first), those waiting on a
    /// request you dismissed, then working, then idle.
    func groups(at now: Int64) -> (shown: [Session], dismissed: [Session], working: [Session], idle: [Session]) {
        var groups = nativeGroups(at: now)
        if !desktopDisplay.isEmpty {
            groups.working.removeAll { desktopDisplay[$0.key] != nil }
            groups.working += desktopDisplay.values.map(\.session).sorted { $0.order < $1.order }
            groups.idle.removeAll { desktopDisplay[$0.key] != nil }
        }
        if !desktopApprovals.isEmpty {
            groups.working.removeAll { desktopApprovals[$0.key]?.display != nil }
            for badge in desktopApprovals.values {
                guard let display = badge.display else { continue }
                if badge.dismissedAt != nil { groups.dismissed.append(display) } else { groups.shown.append(display) }
            }
            func older(_ a: Session, _ b: Session) -> Bool {
                (a.needsSince ?? .max, a.request) < (b.needsSince ?? .max, b.request)
            }
            groups.shown.sort(by: older)
            groups.dismissed.sort(by: older)
        }
        return groups
    }

    /// The only source of agents for status prompts and card/show ownership.
    func nativeGroups(at now: Int64) -> (shown: [Session], dismissed: [Session], working: [Session], idle: [Session]) {
        let (waiting, working, idle) = tracker.grouped(at: now)
        let active = desktopFinished.isEmpty ? working : working.filter { !desktopFinished.contains($0.key) }
        return (waiting.filter { !isDismissed($0) }, waiting.filter(isDismissed), active, idle)
    }

    /// Dismisses the request numbered `request` (`attn.id`) if it shows:
    /// the one the board's needs-you screen or the popover's card showed,
    /// so one that took its place since isn't dismissed unseen. The
    /// popover names its session (`key`) too, as each buddy's core numbers
    /// its own requests. It stops showing on the board and in the menu
    /// bar, but the agent still waits, and nothing answers it. The session
    /// rests from now, and its next request shows again. Its `needs_you`
    /// ends, saying so.
    @discardableResult
    public func dismiss(request: Int, session key: String? = nil, at now: Int64) -> [CoreEffect] {
        var fx: [CoreEffect] = []
        advance(to: now)
        if let s = groups(at: now).shown.first(where: { $0.request == request && (key == nil || $0.key == key) }) {
            if desktopApprovals[s.key]?.display?.request == request {
                desktopApprovals[s.key]?.dismissedAt = now
            } else {
                notes[s.key, default: Note(agent: s.agent, id: s.id)].dismissed = (s.request, now)
            }
        }
        publish(now, &fx)
        return fx
    }

    /// How long a request you put off waits before it shows again.
    public static let putOffMs: Int64 = 30 * 60_000

    /// "Later" is no answer: a request you put off shows again once, and
    /// rings once (`nudge`), as you come back after a while or `putOffMs` on,
    /// the oldest first. It waits for you to be here and free to hear it, and
    /// for any other request to be over. Put off again, it only waits, still
    /// in the row.
    func recall(at now: Int64) {
        let (shown, dismissed, _, _) = groups(at: now)
        recalled.formIntersection((shown + dismissed).map(\.request))
        guard shown.isEmpty, !dismissed.isEmpty, !awayFromMac, !screenLocked, !hearsNoReminder(at: now), !showsListening(at: now) else { return }
        let due = dismissed.first { s in
            guard let at = desktopApprovals[s.key]?.dismissedAt ?? notes[s.key]?.dismissed?.at, !recalled.contains(s.request) else { return false }
            return now - at >= Self.putOffMs || (backAt ?? .min) > at
        }
        guard let due else { return }
        recalled.insert(due.request)
        desktopApprovals[due.key]?.dismissedAt = nil
        notes[due.key]?.dismissed = nil
    }

    /// The board's agents' drawer opened, or shut (`ev drawer`): while it's
    /// open the snapshot lists the sessions (`list`), from the row the
    /// board asked for, `from`, as it scrolls.
    @discardableResult
    public func drawer(open: Bool, from: Int = 0, at now: Int64) -> [CoreEffect] {
        var fx: [CoreEffect] = []
        advance(to: now)
        drawerHeardAt = open ? now : nil
        drawerFrom = open ? max(0, from) : 0
        publish(now, &fx)
        return fx
    }

    /// A row picked in the board's drawer, by its number (`pick`), recorded
    /// as `seq`: its session's thread opens on the Mac, as BOOT's hand-off
    /// does, recorded as the `open_thread` action by the drawer. A number
    /// no session has any more opens nothing.
    @discardableResult
    public func pick(row id: Int, at now: Int64, seq: Int? = nil) -> [CoreEffect] {
        var fx: [CoreEffect] = []
        advance(to: now)
        if let key = rows.first(where: { $0.value == id })?.key, let s = visibleSessions[key] {
            let thread = TranscriptView.Thread(s).name
            let message = "\(config.pack.name) handed you \(s.agent.rawValue) on "
                + "\(EventLine.thread(name: thread, project: s.project)) from its list."
            fx.append(.record(Event.did(message, for: seq, action: Core.openThread, by: Core.drawerPick,
                                        facts: ["agent": .string(s.agent.rawValue), "thread": .string(thread),
                                                "waiting": .bool(s.needsSince != nil)], at: now)))
            onIt(s.key, at: now)
            fx.append(.open(s.thread))
        }
        publish(now, &fx)
        return fx
    }

    /// You're on the front request, that of the session `key`, or whoever's
    /// with none: its thread opened, or you put it off in words. Its next
    /// reminder leaves you time.
    public func onIt(_ key: String? = nil, at now: Int64) {
        guard let asker = frontAsker(at: now), key == nil || key == asker.key else { return }
        nudges.onIt(at: now)
    }

    /// What picks a row in the drawer: the `press` event's specific type,
    /// and who opened the thread.
    public static let drawerPick = "drawer"

    /// A number for every session that has none yet, in the order they came
    /// (the drawer's rows), and none kept for a session that's gone.
    func numberRows() {
        let sessions = visibleSessions
        rows = rows.filter { sessions[$0.key] != nil }
        for s in sessions.values.sorted(by: { $0.order < $1.order }) where rows[s.key] == nil {
            let next = SessionTracker.nextRequest(after: lastRow ?? config.firstAsk)
            rows[s.key] = next
            lastRow = next
        }
    }

    /// A poke: the device plays its poke (`poked`, `tap_spam` from the third
    /// in a row), and the brain hears of it through the view, which counts
    /// the pokes in a row. The rules add no animation of
    /// their own, but record it, as the poke's answer (`pokeAnswer`), whose
    /// words the brain reads. While `listening` shows
    /// nothing replaces it: the device plays no poke, so nothing is
    /// recorded. While something needs you the device plays no poke either:
    /// the tap opens the thread the sign names on the Mac, recorded as the
    /// `open_thread` action. Nor on the brain's finish
    /// that names whose turn it was: the tap opens that thread.
    func poked(_ now: Int64, seq: Int?, finish: ThreadRef?, _ fx: inout [CoreEffect]) {
        guard !showsListening(at: now) else { return }
        func open(_ thread: ThreadRef, _ message: String) {
            fx.append(.record(Event.did(message, for: seq, action: Core.openThread, by: "rule",
                                        facts: ["agent": .string(thread.agent)], at: now)))
            fx.append(.open(thread))
        }
        let name = config.pack.name
        if let waiting = frontAsker(at: now) {
            onIt(waiting.key, at: now)
            return open(waiting.thread, Core.openedThread(by: name))
        }
        if let finish { return open(finish, Core.openedFinished(by: name)) }
        fx.append(.record(Event.did(Core.wiggled(by: name), for: seq, action: Core.pokeAnswer, by: "rule", at: now)))
    }

    /// Presses within this long of the last walk down the line: each opens
    /// the one after the one opened last. After it, a press starts again
    /// at the top.
    public static let walkMs: Int64 = 8_000

    /// Who a BOOT press hands you, in order: those that need you, oldest
    /// first, the request that shows before one you dismissed; then those
    /// that ended by asking you something, the same; then the other idle
    /// ones, the one that finished last first (the oldest idle session
    /// is usually one you've left).
    func line(at now: Int64) -> [Session] {
        let (shown, dismissed, _, idle) = groups(at: now)
        let asks = idle.filter { asking[$0.key] != nil }.sorted { (asking[$0.key]!, $0.order) < (asking[$1.key]!, $1.order) }
        return shown + dismissed + asks
            + idle.filter { asking[$0.key] == nil }.sorted { ($0.lastEventAt, $0.order) > ($1.lastEventAt, $1.order) }
    }

    /// A BOOT press: opens the next session in the line on the Mac,
    /// recorded as the `open_thread` action, by the button.
    func pressed(_ now: Int64, seq: Int?, _ fx: inout [CoreEffect]) {
        guard !showsListening(at: now) else { return }
        let line = line(at: now)
        guard !line.isEmpty else { return }
        var next = 0
        if let last = lastHanded, now - last.at < Self.walkMs, let i = line.firstIndex(where: { $0.key == last.key }) {
            next = (i + 1) % line.count
        }
        let s = line[next]
        lastHanded = (s.key, now)
        let thread = TranscriptView.Thread(s).name
        let more = line.count - 1
        let message = "\(config.pack.name) handed you \(s.agent.rawValue) on \(EventLine.thread(name: thread, project: s.project))"
            + (more > 0 ? "; \(more) more in line." : ".")
        fx.append(.record(Event.did(message, for: seq, action: Core.openThread, by: "button",
                                    facts: ["agent": .string(s.agent.rawValue), "thread": .string(thread), "more": .int(Int64(more)),
                                            "waiting": .bool(s.needsSince != nil)], at: now)))
        onIt(s.key, at: now)
        fx.append(.open(s.thread))
    }

    /// The rule actions' names and messages. The device's answer to a poke
    /// keeps its older name on disk, and HISTORY's words for it: said as
    /// an answer to the poke, the brain took the poke as answered and reacted to
    /// none (2026-11-01).
    public static let pokeAnswer = "wiggle"
    public static let openThread = "open_thread"
    public static func wiggled(by name: String = CharacterPack.active.name) -> String { "\(name) wiggled on its own." }
    public static func openedThread(by name: String = CharacterPack.active.name) -> String {
        "\(name) opened the thread that needs you on the Mac."
    }
    public static func openedFinished(by name: String = CharacterPack.active.name) -> String {
        "\(name) opened the thread that finished on the Mac."
    }
    public static let needsYou = "needs_you"

    /// Runs the session table's timers due by `now`: a
    /// Codex request past its grace shows, the safety net, a session that's
    /// gone ends, a Claude app thread whose agent's process is gone stops
    /// waiting and working, and forgetting. Why each stopped is noted for
    /// the next publish to record: a request's `needs_you` end, an agent
    /// gone's stopped turn, and a gone session's end, except one the
    /// read-back's own rules end, which the transcript says already.
    /// `sparing`'s Codex request isn't shown: its event comes first.
    func advance(to now: Int64, sparing: String? = nil) {
        let before = sessions
        let changes = tracker.advance(to: now, sparing: sparing)
        expireDesktopApprovals(at: now)
        for (key, s) in before {
            let why: Why
            switch changes[key] {
            case .requestExpired?: why = .expired
            case .sessionGone(let gone)?:
                why = gone == .process ? .agentGone : .ended
                held[key] = nil
                if !readingBack.on { notes[key, default: Note(agent: s.agent, id: s.id)].gone = gone }
            case .agentGone?:
                why = .agentGone
                held[key] = nil
            default:
                guard sessions[key] == nil else { continue }
                why = .forgotten
            }
            desktopFinished.remove(key)
            notes[key, default: Note(agent: s.agent, id: s.id)].why = why
        }
    }

    /// A session that's gone with no `SessionEnd`, recorded by rule as its
    /// end, with why; and a Claude app thread whose agent's process ended
    /// while it waited or worked, as its turn stopping, the thread staying,
    /// idle. So the view, and a later launch reading the transcript back,
    /// end or stop it from the transcript, not from the processes running
    /// or the threads archived then.
    func recordGone(_ now: Int64, _ fx: inout [CoreEffect]) {
        for (_, n) in notes.sorted(by: { $0.key < $1.key }) {
            guard let gone = n.gone else { continue }
            var e = Event(AgentEvent(agent: n.agent, kind: .session, phase: .end, hook: Core.sessionGone, session: n.id, at: now))
            e.data["by"] = "rule"
            e.data["why"] = .string(gone.rawValue)
            fx.append(.record(e))
        }
        for (_, n) in notes.filter({ $0.value.why == .agentGone && $0.value.gone == nil }).sorted(by: { $0.key < $1.key }) {
            var e = Event(AgentEvent(agent: n.agent, kind: .turn, phase: .end, hook: Core.agentGone, session: n.id, at: now,
                                     outcome: .stopped))
            e.data["by"] = "rule"
            e.data["why"] = .string(Why.agentGone.rawValue)
            fx.append(.record(e))
        }
    }

    /// "Needs you" starting or clearing for a session, as a rule action:
    /// the view says who needs you from its start. One that cleared for
    /// anything but an answer says why.
    func recordNeeds(_ now: Int64, _ fx: inout [CoreEffect]) {
        let showing = sessions.values.filter { $0.needsSince != nil && !isDismissed($0) }
            .sorted { ($0.needsSince!, $0.request) < ($1.needsSince!, $1.request) }
        for s in showing where notes[s.key]?.shown != true {
            notes[s.key, default: Note(agent: s.agent, id: s.id)].shown = true
            let row = NeedsYouRow(session: s.id, agent: s.agent.rawValue, for: s.requestRef, by: "rule", ok: true, requiresUserInput: true,
                                  message: "\(config.pack.name) showed that \(s.agent.rawValue) needs you.")
            fx.append(.record(Event(at: now, source: .boop, type: .needsYou, phase: .start, row: row)))
        }
        for (key, n) in notes where n.dismissed != nil && n.why == nil && sessions[key].map({ $0.needsSince == nil }) == true {
            answered[key] = now
        }
        let shows = Set(showing.map(\.key))
        for (key, n) in notes.filter({ $0.value.shown && !shows.contains($0.key) }).sorted(by: { $0.key < $1.key }) {
            notes[key]?.shown = false
            let why = whyCleared(key, n)
            if why == nil { answered[key] = now }
            let row = NeedsYouOverRow(session: n.id, agent: n.agent.rawValue, by: "rule", requiresUserInput: true,
                                      outcome: why == nil ? .done : .failed, why: why?.rawValue)
            fx.append(.record(Event(at: now, source: .boop, type: .needsYou, phase: .end, row: row)))
        }
    }

    /// Why the session `key`'s request stopped showing: as a timer said,
    /// else its session ended or you dismissed it; nil when it was answered.
    func whyCleared(_ key: String, _ note: Note) -> Why? {
        if let why = note.why { return why }
        guard let s = sessions[key] else { return .ended }
        return isDismissed(s) ? .dismissed : nil
    }

    /// Lets go of what the notes no longer need: the timers' whys, once
    /// recorded, and a dismissal once its request no longer waits.
    func tidyNotes() {
        notes = notes.compactMapValues { n in
            var n = n
            n.why = nil
            n.gone = nil
            if n.dismissed != nil, sessions[SessionFold.key(n.agent, n.id)].map(isDismissed) != true { n.dismissed = nil }
            return n.isEmpty ? nil : n
        }
    }

    /// What each turn did, and each session's failures in a row, only for
    /// the sessions still here.
    func tidyGone() {
        if answered.keys.contains(where: { sessions[$0] == nil }) { answered = answered.filter { sessions[$0.key] != nil } }
        if turnWork.keys.contains(where: { sessions[$0] == nil }) { turnWork = turnWork.filter { sessions[$0.key] != nil } }
        if stream.failures.keys.contains(where: { sessions[$0] == nil }) {
            stream.failures = stream.failures.filter { sessions[$0.key] != nil }
        }
    }

    func publish(_ now: Int64, _ fx: inout [CoreEffect]) {
        recall(at: now)
        recordGone(now, &fx)
        recordNeeds(now, &fx)
        recordGrowth(now, &fx)
        tidyNotes()
        tidyGone()
        tidyCrew(at: now)
        updateActs(now)
        tidyCards(now)
        tidyBoardShows(at: now)
        let (shown, dismissed, active, _) = groups(at: now)
        // Only the request the screen shows is reminded of; one waiting
        // while you look at another agent pauses, and rings again after.
        let asker = frontAsker(at: now)
        nudge(asker ?? shown.first, aside: asker == nil && !shown.isEmpty, at: now, &fx)
        let working = Set(active.map(\.key))
        stream.keep(working)
        // A session waiting on you is still at its call: its act comes back.
        stream.keepAct(alive: working.union((shown + dismissed).map(\.key)), at: now)
        keepStretch(at: now)
        numberRows()
        let snapshot = snapshot(at: now)
        let sessions = sessionList(at: now)
        // Only a lane's new word changed: it waits for the next `state`
        // once `sendEveryMs` has passed, or for the next tick. The
        // popover's list waits the same way, so a burst of calls builds one
        // status, not one each.
        var wordsOnly = false, listWordsOnly = false
        if var before = lastPublished, let at = lastPublishedAt, now - at < WorkStream.sendEveryMs {
            before.calls = snapshot.calls
            before.pips = snapshot.pips  // a pip's colour comes with its lane
            // A list's row whose doing alone changed is a lane's new word too.
            if let rows = snapshot.list, let was = before.list, rows.count == was.count,
               zip(rows, was).allSatisfy({ var row = $0; row.doing = $1.doing; return row == $1 }) {
                before.list = rows
            }
            wordsOnly = before == snapshot
        }
        if let at = lastSessionsAt, now - at < WorkStream.sendEveryMs {
            func wordless(_ list: [SessionSummary]) -> [SessionSummary] { list.map { var s = $0; s.word = nil; return s } }
            listWordsOnly = wordless(sessions) == wordless(lastSessions)
        }
        if snapshot != lastPublished, !wordsOnly { (lastSessions, lastSessionsAt) = (sessions, now) }
        if snapshot != lastPublished, !wordsOnly {
            // A Doing that changed with no reason on anything playing: a
            // caption alone, which no line records, so the brain hears nothing new.
            if let before = lastPublished?.doing, before != snapshot.doing, !needsYouShowing, !showsListening(at: now),
               !fx.contains(where: { if case .reaction(let m) = $0 { m.reason != nil } else { false } }),
               let fact = doingFact(from: before, to: snapshot.doing, at: now) {
                fx.append(.reaction(Moment(reason: fact)))
            }
            lastPublished = snapshot
            lastPublishedAt = now
            // The picture changes before any reaction plays on top of it.
            fx.insert(.state(snapshot), at: 0)
        } else if sessions != lastSessions, !listWordsOnly {
            (lastSessions, lastSessionsAt) = (sessions, now)
            fx.insert(.sessions, at: 0)
        }
    }
}

/// One session as the popover lists it.
public struct SessionSummary: Equatable, Sendable {
    public enum Status: String, Sendable { case waiting, working, idle }

    /// `claude` or `codex`.
    public var agent: String
    public var project: String
    /// The thread's name as its agent's app shows it, once an event brought one.
    public var name: String?
    /// A short name of the agent's own for what the thread is about, once a
    /// status card gave one.
    public var topic: String?
    /// The thread's workspace: a linked worktree's folder or the branch,
    /// or nil when the folder has neither.
    public var workspace: String?
    public var status: Status
    /// Which thread it is, for clicking the row open.
    public var thread: ThreadRef?
    /// Since when it's waited, worked or rested; nil when that's unknown.
    public var since: Date?
    /// While it works: its latest call's word in the work stream, and its
    /// lane's slot there, whose colour it wears on the board.
    public var word: String?
    public var slot: Int?
    /// And its pose at the desk, as the board would show it.
    public var act: Act?
    /// Its to-do list, as counts.
    public var todo: BoardState.Todo?
    /// Waiting, with its request dismissed: it no longer shows on Boop.
    public var dismissed = false
    /// While it waits on you, its request's number, for dismissing it.
    public var request: Int?
    /// While it waits on you, what it asks, and what the call it asks for
    /// does ("run the tests"), when Boop knows.
    public var asks: BoardState.Attention.Kind?
    public var wants: String?
    /// How its last turn ended, until its next one starts.
    public var finish: Finish?
    /// While it works, its own words for what it's at: its status card's.
    public var saying: String?
    /// You're signed out of its agent, and it's the one that says so: it
    /// needs you as one that waits does, until you put that off.
    public var wantsSignIn = false

    /// How a turn ended.
    public struct Finish: Equatable, Sendable {
        public enum How: String, Sendable { case done, failed, stopped, limit, signedOut }
        public var how: How
        public var at: Date
        /// The agent's own words for what came of it: its result card's,
        /// else the first line of its last message. Only the Mac shows them.
        public var said: String?

        public init(_ how: How, at: Date, said: String? = nil) {
            self.how = how
            self.at = at
            self.said = said
        }
    }

    public init(agent: String, project: String, name: String? = nil, workspace: String? = nil, status: Status,
                thread: ThreadRef? = nil, since: Date? = nil, word: String? = nil, slot: Int? = nil,
                todo: BoardState.Todo? = nil) {
        self.agent = agent
        self.project = project
        self.name = name
        self.workspace = workspace
        self.status = status
        self.thread = thread
        self.since = since
        self.word = word
        self.slot = slot
        self.todo = todo
    }

    init(_ s: Core.Session, _ status: Status) {
        self.init(agent: s.agent.rawValue, project: s.project, name: s.name, workspace: s.workspace, status: status,
                  thread: s.thread, todo: s.todos.map { BoardState.Todo(done: $0.done, total: $0.total) })
        if status == .waiting { asks = Core.kind(of: s) }
    }
}
