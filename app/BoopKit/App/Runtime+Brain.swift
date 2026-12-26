import Foundation
import MellowHarness

// Boop's brain, as its harness runs it: the mood and the react outputs, and
// the Moments the rules make whole.
extension Runtime {
    /// Boop's brain on the pipeline's harness, the app's and the evals', so
    /// the two can't drift apart: its outputs, mood then react. The rules
    /// read each event and its line's facts (`RulesDecision`), never a prompt,
    /// so Boop adds no sections to the harness's state. Returns the mood. The brain is the caller's to set (`harness.use`).
    public static func brain(_ pipeline: Pipeline, _ m: BuddySetup) -> Choice {
        let h = pipeline.harness
        pipeline.view.lastInputAt = { [core = pipeline.core] in core.lastInputAt }
        // A holiday of a few days is greeted once.
        pipeline.view.daySign = { [core = pipeline.core] at in
            core.daySign(at: at).flatMap { m.shown(Normals.daysKept).contains($0) ? nil : $0 }
        }
        let parts = BrainParts(pipeline, m)
        let mood = parts.moodOutput()
        pipeline.view.upset = { [weak h, pack = parts.pack] in
            guard let h else { return false }
            return MoodOutput.isUpset(MoodOutput.value(mood, h.log.view(now: h.clock.now()), pack: pack), pack: pack)
        }
        moodRules(mood, on: h, view: parts.view, pack: parts.pack, closeness: { parts.core.closeness() })
        parts.watchThePokes(on: h)
        let react = parts.momentOutput(mood)
        h.output(mood)
        parts.fill(react, mood: mood)
        h.output(react, openFor: MomentOutput.openForMs, keepOpen: TranscriptView.heldByPokes)
        parts.playRuled(react, on: h)
        return mood
    }
}

/// What the brain's parts read: the pipeline's core and view, and the
/// buddy's setup. The harness holds the outputs made here, so they hold it
/// weakly.
struct BrainParts {
    let core: Core
    let view: TranscriptView
    let pack: CharacterPack
    let m: Runtime.BuddySetup
    weak var h: Harness?
    weak var pipeline: Pipeline?

    init(_ pipeline: Pipeline, _ m: Runtime.BuddySetup) {
        core = pipeline.core
        view = pipeline.view
        pack = m.buddy.pack
        self.m = m
        h = pipeline.harness
        self.pipeline = pipeline
    }

    /// Talk as it stands: quiet for a while, else the setting.
    func talk() -> Talk { core.talk(m.talk(), at: h?.clock.now() ?? 0) }

    // MARK: Whether Boop may start something of its own

    /// Why Boop may not start something of its own at `now`, or nil
    /// where it may: the one guard a working check-in's beat, a whim
    /// and a noticing share. You're at the Mac, nothing needs you, it
    /// isn't listening (`Core.mayBeOwnBeat`), it's awake, and no Moment
    /// started or ended in the last minute. For a noticing, a working
    /// check-in's face alone doesn't count: it's the check-ins' own
    /// rhythm, and a noticing never cuts a sign short.
    func ownStartHeld(_ now: Int64, _ log: LogView, _ noticing: Bool) -> String? {
        if core.awayFromMac { return "you're away" }
        if core.screenLocked { return "the Mac is locked" }
        if let why = core.needsYouBlock { return why }
        if core.listening != nil { return "\(pack.name) is listening" }
        if core.dozes(at: now) { return "\(pack.name) dozes" }
        let last = log.recent(within: IdleBeat.afterMomentMs).last { e in
            guard e.action == MomentOutput.outputName else { return false }
            let did = e.kind == Event.did ? e : e.kind == Event.ended ? e.about.flatMap { log.event($0) } : nil
            guard let did else { return false }
            return !(noticing && did[MomentOutput.checkInFaceFact] != nil)
        }
        return last.map { "a Moment played \((now - $0.at) / 1000) s ago" }
    }

    /// Whether it may (`ownStartHeld`).
    func mayStartOwn(_ now: Int64, _ log: LogView) -> Bool { ownStartHeld(now, log, false) == nil }

    /// Why a noticing the rules play at once, outside any pass (a
    /// prompt signal's, a working check-in's: `TranscriptView.isRuled`),
    /// may not start at `about`, or nil: a pass under way or waiting,
    /// or your coming back or unlock in the last minute, whose pass may
    /// not have started yet. Played over a pass, it would make that
    /// pass's Moment sit out (`Harness.force`); held, it stays news.
    func passHeld(_ about: Event, _ log: LogView) -> String? {
        guard let h, TranscriptView.isRuled(about) else { return nil }
        if let back = log.recent(within: NoticingRules.afterBackMs).last(where: { TranscriptView.backs.contains($0.kind) }) {
            return "you came back \((about.at - back.at) / 1000) s ago"
        }
        // As the harness picks its next: one that wakes it, unanswered,
        // not passed over (a wake of 0 gives way to any newer). With no
        // brain, or no loop, none ever runs.
        guard h.brain != nil, h.options.loop else { return nil }
        let waking = log.recent(within: h.options.maxWaitMs).filter { !$0.fromHarness && h.wakes($0) }
        let pending = waking.contains { e in
            e.seq != about.seq && !log.answered(e.seq) && ((TranscriptView.wakes[e.kind] ?? 0) > 0 || waking.last?.seq == e.seq)
        }
        return pending ? "a pass is under way" : nil
    }

    /// Why a noticing may not start at `about`, or nil.
    func blocked(_ about: Event, _ log: LogView) -> String? { ownStartHeld(about.at, log, true) ?? passHeld(about, log) }

    // MARK: The mood

    /// The mood's output.
    func moodOutput() -> Choice {
        let core = core, pack = pack, h = h
        // Missing you is offered only while closeness is low.
        // A strong upset offers no way out but the map's (`MoodOutput.held`).
        var made: Choice?
        let mood = MoodOutput.choice(pack: pack, mayMiss: { now, _ in MoodOutput.mayMiss(now, low: core.closeness()?.isLow ?? false) },
                                     held: { [weak h] from, now, log in
                                         guard let now, let mood = made else { return [] }
                                         let cues = RulesDecision.read(now, facts: h?.line(now.seq)?.facts ?? [:]).cues
                                         return MoodOutput.held(from: from, level: MoodOutput.level(mood, log, before: now), cues: cues, pack: pack)
                                     })
        made = mood
        return mood
    }

    // MARK: The react output

    /// The idle beat: the one thing Boop may hold up at an idle
    /// check-in, dealt in `IdleBeat.Kind`'s order under its one cap,
    /// and in a long working stretch at a working check-in
    /// (`IdleBeat.atWork`). None when it couldn't start anything of its own.
    func idleBeat(_ about: Event, _ log: LogView, _ forced: Bool) -> [IdleBeat.Candidate] {
        let now = about.at, wall = core.wall(about.at), time = core.config.time
        let atWork = MomentOutput.isWorkingCheckIn(about)
        guard MomentOutput.isCheckIn(about) || atWork, core.mayBeOwnBeat, forced || !core.along.onCall else { return [] }
        if atWork {
            guard IdleBeat.atWork(stretchMs: core.stretchSince(at: now).map { now - $0 }, mayStart: mayStartOwn(now, log),
                                  quiet: talk() == .quiet) else { return [] }
        }
        let room = IdleBeat.room(IdleBeat.shownAt(log), now: now, sameDay: { time.boopDay(core.wall($0)) == time.boopDay(wall) })
        // Dozed off, it holds up nothing.
        let dozing = core.dozes(at: now)
        let waiting = { () -> IdleBeat.Candidate? in
            guard let notice = m.notices else { return nil }
            var moment = Notices.Moment(at: now, wall: wall, time: time)
            moment.resting = core.resting(at: now)
            moment.names = core.threadNames
            moment.needsYou = core.needsYouShowing
            moment.dozing = dozing
            moment.shown = notice.shown()
            return Notices.dueWaiting(moment).map {
                IdleBeat.Candidate(.waiting, signs: Signs.notice(m.steering.signs, $0.kind.rawValue, thread: $0.thread, asked: $0.asked), notice: $0)
            }
        }
        let missed = (m.company()?.untouchedMs(at: now) ?? 0) >= IdleBeat.missedMs && !IdleBeat.reached(log, at: now)
        let tags = core.calendar(at: now) + (missed ? [Signs.missedTag] : [])
        let offer = { (kind: IdleBeat.Kind) -> IdleBeat.Candidate? in
            if dozing, !forced, kind != .waiting { return nil }
            switch kind {
            case .waiting: return waiting()
            case .remembered:
                return m.felt(now).first.map { IdleBeat.Candidate(.remembered, signs: [$0.line], remembered: $0) }
            case .musing:
                var beat = IdleBeat.Candidate(.musing, signs: Signs.musings(m.steering.signs, tags: tags, turns: m.company()?.turns ?? 0,
                                                                            shown: m.shown(Normals.daysKept), roll: UInt64(about.seq), every: forced))
                beat.reaches = missed
                return beat
            }
        }
        if forced { return IdleBeat.every(offer: offer) }
        return IdleBeat.due(room: room, quiet: talk() == .quiet, atWork: atWork, offer: offer).map { [$0] } ?? []
    }

    /// What's noticed at NOW's own moment: your coming back's, in its
    /// line; your first prompt today on a thread you'd left.
    func noticedAt(_ about: Event, _ line: Line?) -> String? {
        if let said = line?.facts[TranscriptView.noticedFact]?.string { return said }
        guard let notice = m.notices, about.type == .prompt, line?.facts[TranscriptView.firstHereTodayFact] != nil,
              let thread = line?.facts["thread"]?.object else { return nil }
        guard let key = thread["workspace"]?.string ?? thread["project"]?.string else { return nil }
        return Notices.backOn(key, digests: notice.digests(), known: notice.onLately(key), at: core.wall(about.at), time: core.config.time)
    }

    /// Ends the reactions your taps cut short.
    func watchThePokes(on h: Harness) {
        // A reaction your tap cut short is in progress while the pokes
        // go on, and done once anything else happens. A reaction's end,
        // MellowHarness's own event, never stops the pokes. The rule
        // holds the log, not the harness, which holds the rule.
        let transcript = h.log
        h.on("*") { e in
            guard !m.reactions.cutByTap.isEmpty, TranscriptView.stopsThePokes(e, transcript.view(before: e)) else { return }
            m.reactions.pokesStopped()
        }
    }

    /// The react output, with what it's made from. `fill` gives it the rest.
    func momentOutput(_ mood: Choice) -> MomentOutput {
        let core = core, view = view, pack = pack, m = m, h = h, pipeline = pipeline
        // What an output's own act comes to, carried out.
        let carryOut = { [weak pipeline] (fx: [CoreEffect], at: Int64) in
            if let effects = m.effects { effects(fx) } else { pipeline?.effects(fx, at: at) }
        }
        return MomentOutput(queue: m.queue, blocked: { core.reactionBlock }, replyBlocked: { core.replyBlock }, who: { [weak h] now in
            // Weak: the harness holds this output.
            guard let h, let now, let key = TranscriptView.about(now, facts: h.line(now.seq)?.facts),
                  let who = view.who(about: key, h.log.view(now: h.clock.now())) else { return nil }
            return Moment.Who(agent: who.agent, thread: who.thread, opens: who.opens)
        }, turnMs: { [weak h] now in
            // The finished turn's length, from its line's facts.
            guard let h, let now, case .int(let ms)? = h.line(now.seq)?.facts["length_ms"] else { return nil }
            return ms
        }, speaks: m.speaks, pack: pack, signs: m.steering.signs, manners: m.steering.manners,
        calendar: { core.calendar(at: $0.at) },
        replies: m.steering.replies, status: { [weak h] said in
            // What this buddy's agents are up to as you ask, and how
            // each one's latest check or turn came out.
            guard let h, let words = said["words"]?.string else { return nil }
            let now = h.clock.now(), log = h.log.view(now: now)
            return StatusReply.answer(core.status(at: now, results: view.results(log), checks: view.checks(log), asked: view.asked(log),
                                                  forLocalReply: true),
                                      words: words, at: now,
                                      stretchSince: core.stretchSince(at: now), focusedDesk: core.deskForReply(to: said.seq), away: core.awaySpan, limits: core.limits)
        }, moment: { core.moment(at: $0.at) }, quiet: { at in
            // Asked to hush: quiet for a while.
            core.quiet(at: at)
        }, hushed: { core.quietUntil(at: $0) != nil }, nap: { at in
            carryOut(core.nap(at: at), at)
        }, talk: talk, swears: m.swears, reason: { [weak h] about in
            // Why, from the line the brain read for it. Weak: the
            // harness holds this output.
            guard let h, let about else { return nil }
            let line = h.line(about.seq)
            let why = Narration.of(about, line: line, untouchedMs: m.company()?.untouchedMs(at: h.clock.now()),
                                   name: pack.name)
            // Your goodnight says the day's turns, on the board too, once.
            if about.type == .lock, about.phase == .start, core.calendar(at: about.at).contains("night"),
               !MomentOutput.saidGoodNight(at: about.at, h.log.view(now: h.clock.now())),
               let turns = Notices.goodnight(turns: m.company()?.turns ?? 0), let why {
                return Narration(cause: why.cause + " " + turns, fact: String(turns.dropLast()))
            }
            let noted = why?.noting(noticedAt(about, line))
            // The day's first hello's caption keeps to the day and the dream.
            guard line?.facts[TranscriptView.firstTodayFact] != nil, let days = core.dayCount(at: about.at) else { return noted }
            return Narration.day(days, leading: noted)
        }, moodMoved: { [mood] now, log in
            MoodOutput.boardFact(mood, log, now: now, pack: pack)
        }, note: { fact, at in
            carryOut([.reaction(Moment(reason: fact))], at)
        }, dreams: m.steering.dreams, line: { [weak h] about in h?.line(about.seq) },
        idleBeat: idleBeat,
        moodFace: { [mood] log in MoodOutput.face(mood, log, pack: pack) },
        moodID: { [mood] log in MoodOutput.value(mood, log, pack: pack) },
        moodLevel: { [mood] log in MoodOutput.level(mood, log) },
        eased: { [mood, weak h] e, log in
            MoodOutput.eased(mood, log, at: e, cues: RulesDecision.read(e, facts: h?.line(e.seq)?.facts ?? [:]).cues, pack: pack)
        },
        today: m.company, seed: m.seed)
    }

    /// What the react output reads besides (`momentOutput`).
    func fill(_ react: MomentOutput, mood: Choice) {
        let core = core, m = m, h = h
        react.address = m.address
        react.temperament = m.temperament
        react.earned = { e in e.flatMap { m.earned($0.seq) } }
        // Whether a moment is about the front agent's work (`Core.watched`),
        // as the front was when its event came (`Core.front(at:)`).
        react.front = { [weak h] e in
            guard let h, let e, let key = TranscriptView.about(e, facts: h.line(e.seq)?.facts),
                  let front = core.front(at: e.seq) ?? core.watched(at: h.clock.now()) else { return true }
            return front == key
        }
        // The result card the finished turn's agent handed in: the lines
        // it offered play after the finish (`MomentRule.offeredLine`).
        react.offered = { [weak h] now in
            guard let h, let now, let key = TranscriptView.about(now, facts: h.line(now.seq)?.facts) else { return nil }
            return core.result(for: key)
        }
        react.inviting = m.inviting
        react.reached = { [weak h] in h.map { IdleBeat.reached($0.log.view(now: $0.clock.now()), at: $0.clock.now()) } ?? false }
        react.macLocked = m.macLocked
        // A whim at a check-in: where Boop may start something of its own
        // (`mayStartOwn`), not on Quiet or a call, and the whims' cap has
        // room (`Whims.offered`).
        if let pick = m.whim {
            react.whim = { about, log in
                let now = about.at, time = core.config.time
                guard talk() != .quiet, !core.along.onCall, mayStartOwn(now, log) else { return nil }
                let mayLook = !IdleBeat.reached(log, at: now) || m.steering.manners.way(.ask, ["look", MomentOutput.reachedTag], mood: nil) != "no"
                let offered = Whims.offered(at: now, log: log, mayLook: mayLook, day: { time.boopDay(core.wall($0)) })
                guard !offered.isEmpty else { return nil }
                return pick(log, offered.map(\.id), MomentOutput.isWorkingCheckIn(about)).flatMap(Whims.whim)
            }
        }
        let noticings = NoticingGate(self, react: react, mood: mood)
        react.noticing = { noticings.noticing($0, $1) }
        react.remarking = m.remarking
        react.macQuiet = m.macQuiet
        react.meaning = m.meaning
        react.oneVoice = m.oneVoice
        react.toWriter = m.toWriter
        react.writerSpeaks = m.writerSpeaks
        react.statusWriters = m.statusWriters
        react.workLine = m.workLine
        react.asksSpeak = m.asksSpeak
    }

    /// The Moments that need no pass.
    func playRuled(_ react: MomentOutput, on h: Harness) {
        let core = core, view = view, m = m
        // The Moments the rules make whole, with no pass: your bye at a
        // lock and your hello at an unlock, a working check-in, another
        // buddy's gesture, a prompt signal's noticing. Each plays as its
        // event is logged, unless something holds the screen.
        for kind in TranscriptView.ruled + [TranscriptView.ruledCheckIn] {
            h.on(kind) { [weak h, weak react] e in
                guard let h, let react, TranscriptView.isRuled(e), let line = h.line(e.seq) else { return }
                let log = h.log.view(now: h.clock.now())
                if let why = view.held(e, log, needsYou: { core.needsYouBlock }) {
                    // A prompt signal's noticing waits for a check-in: say why.
                    if let r = Signal.Report(e), r.prompt { m.log("noticing: \(r.name) waits, \(why)") }
                    return
                }
                guard let ruled = react.ruled(e, facts: line.facts, log: log) else { return }
                h.force(react, by: "rule") { react.play(ruled, about: e, log: log) }
            }
        }
        // The decisions failed, or came too late: the event's reflex plays
        // alone. (One passed over for a newer event has no pass at all.)
        h.on(Event.pass) { [weak h, weak react] pass in
            guard let h, let react, pass["dropped"]?.string != nil, let e = pass["for"]?.int.flatMap({ h.log.event(Int($0)) }) else { return }
            h.force(react, by: "rule") { react.reflex(e, log: h.log.view(now: h.clock.now())) }
        }
    }
}

/// A noticing (`NoticingRules`) at a prompt signal or a check-in, where Boop
/// may start something of its own (`ownStartHeld`, `passHeld`) and
/// Noticings' own limits allow it. One held back is logged, with why, once
/// while the same one stays held; it stays news for the check-ins
/// after (`NoticingRules.seen`).
final class NoticingGate {
    private let parts: BrainParts
    private weak var react: MomentOutput?
    private let mood: Choice
    private var lastHeld: String?
    /// The last check-in at which nothing was held back: what came
    /// after it is fresh. One held back at a check-in keeps it fresh
    /// for the next. After a launch, the log's last check-in before it.
    private var freshFrom: Int?, freshKnown = false
    /// What's seen at an event, looked at once however often the
    /// event is asked about (a ruled Moment and its pass).
    private var looked: (seq: Int, seen: [NoticingRules.Seen])?

    init(_ parts: BrainParts, react: MomentOutput, mood: Choice) {
        self.parts = parts
        self.react = react
        self.mood = mood
    }

    /// What's due at `about` with small talk said or kept by `speak`:
    /// nil with nothing to look at.
    private func due(_ about: Event, _ log: LogView, speak: (NoticingRules.Noticing) -> Bool) -> NoticingRules.Outcome? {
        let core = parts.core, view = parts.view, pack = parts.pack, m = parts.m, mood = mood
        // Only a signal or a check-in may bring one.
        guard about.type == .signal || about.type == .checkIn else { return nil }
        let time = core.config.time
        let open = m.open()
        if looked?.seq != about.seq {
            looked = (about.seq, NoticingRules.seen(at: about, log: log, open: open, running: m.running(), time: time, wall: core.wall,
                                                derived: { view.derived($0, log, signals: $1) }))
        }
        // What came since the last check-in that held nothing back,
        // working or idle, is fresh.
        if !freshKnown {
            freshFrom = log.last(Event.Kind.checkIn.rawValue) { $0.seq < about.seq }?.seq
            freshKnown = true
        }
        guard let seen = looked?.seen, !seen.isEmpty else { return nil }
        var stands = NoticingRules.Now(at: about.at, time: time, wall: core.wall)
        stands.open = open
        stands.lastCheckIn = freshFrom
        stands.rested = Set(m.shown(NoticingRules.reminderRestDays))
        stands.quiet = parts.talk() == .quiet
        // One voice: whether its words may come now, the speaking head's
        // answer, and for small talk the routine's room.
        if m.oneVoice() {
            stands.words = { [weak react] n in
                if n.small, react?.routineRoom(at: about) == false { return "no room for the routine now" }
                return m.writerSpeaks(n.wordsKind, log) ? nil : "no words for it now"
            }
        }
        stands.mood = MoodOutput.value(mood, log, pack: pack)
        stands.level = MoodOutput.level(mood, log)
        stands.name = pack.name
        return NoticingRules.due(seen, played: NoticingRules.played(log, since: NoticingRules.lookBack(seen, now: stands)), rows: m.steering.signs, now: stands,
                             voiced: { react?.namedLine($0, face: $1, mood: stands.mood) != nil }, roll: UInt64(about.seq), speak: speak)
    }

    /// Your alert `about`, for Boop to tell you of itself.
    private func asked(_ about: Event, _ how: NoticingRules.Telling, _ log: LogView) -> NoticingRules.Noticing? {
        guard let seen = NoticingRules.Seen(about, derived: Derived.Facts()) else { return nil }
        var stands = NoticingRules.Now(at: about.at, time: parts.core.config.time, wall: parts.core.wall)
        stands.mood = MoodOutput.value(mood, log, pack: parts.pack)
        stands.level = MoodOutput.level(mood, log)
        return NoticingRules.asked(seen, how, now: stands, rows: parts.m.steering.signs, roll: UInt64(about.seq))
    }

    /// The noticing to play at `about`, or nil.
    func noticing(_ about: Event, _ log: LogView) -> NoticingRules.Noticing? {
        let m = parts.m
        // Your alert with no card on the Mac is Boop's own to tell.
        if about.type == .signal, let how = m.tellsAlert() { return asked(about, how, log) }
        // Where nothing of its own may start, small talk isn't weighed:
        // it's held as it is, and a keep isn't spent on what couldn't play.
        let why = parts.blocked(about, log)
        // The feelings brain alone says or keeps small talk
        // (`FeelingsNet.speaks`); with none, every one is said. In one
        // voice it isn't asked: the speaking head is (`Now.words`).
        let outcome = due(about, log) { n in
            guard why == nil else { return true }
            return m.speak(n, about, log)?.say ?? true
        }
        let checkIn = about.type == .checkIn
        let held: (NoticingRules.Noticing, String)? = switch outcome {
        case .plays(let n)?: why.map { (n, $0) }
        case .held(let n, let why)?: (n, why)
        case .nothing?, nil: nil
        }
        guard let (n, why) = held else {
            if checkIn { freshFrom = about.seq }
            lastHeld = nil
            if case .plays(let n)? = outcome { return n }
            return nil
        }
        // The same one: its key and why, but not the minutes in why.
        let same = n.key + "\t" + why.filter { !$0.isNumber }
        if same != lastHeld { m.log("noticing: \(n.key) held back, \(why)") }
        lastHeld = same
        return nil
    }
}
