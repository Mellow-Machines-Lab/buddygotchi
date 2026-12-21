import Foundation
import LinkKit
import MellowHarness

// The buddy's board as it runs, and the brain's part for it.
extension Runtime {
    /// The board as it runs: its link, its reactions there and the
    /// buddy's mood. Its core is the pipeline's. On `home`.
    final class Rig: @unchecked Sendable {
        let link: DeviceLink
        let transport: Transport?
        let steering: Steering
        let reactions = Reactions()
        var mood: Choice!
        /// The newest snapshot sent to its board.
        var latest: StateSnapshot?
        /// The transport's `trouble` as the status last had it.
        var linkTrouble: TransportTrouble?

        init(link: Transport?, steering: Steering, log: @escaping (String) -> Void) {
            transport = link
            self.link = BoopDevice.link(link, log: log)
            self.steering = steering
        }
    }

    /// The buddy's part of the brain: what `brain` registers for it.
    public struct Mind {
        public var buddy: Buddy
        public var steering: Steering
        public var reactions: Reactions
        public var queue: (Moment, Pending) -> Void
        public var speaks: () -> Bool
        /// How much it says, chosen in Settings; `brain` makes it quiet
        /// while the core says so (`Core.quiet`).
        public var talk: () -> Talk
        /// Whether it may swear (`AppSettings.swearing`): on unless told,
        /// as the evals keep it.
        public var swears: () -> Bool = { true }
        var temperament: @Sendable () -> Temperament? = { nil }
        var address: () -> (AddressTitle, AddressFrequency)? = { nil }
        /// Carries out the core's effects an output's choice caused (a nap):
        /// the app's show on the board; nil logs their records only.
        public var effects: (([CoreEffect]) -> Void)?
        /// MEMORY, the written memory as the brain reads it, or nil for none.
        public var memory: () -> String?
        /// Your company and the day so far, the memory reader's open day,
        /// for CONTEXT; nil with no memory.
        public var company: () -> MemoryReader.Tallies? = { nil }
        /// What its picks of words start from: a launch's own, so no two
        /// launches say the same order. Evals give theirs.
        public var seed = Mind.launchSeed()
        /// What the event of a `seq` earned (`GrowthStore.earned`), for its
        /// moment's sign.
        public var earned: (Int) -> (source: Growth.Source, xp: Int)? = { _ in nil }
        /// What it may bring up about you at a time (`Memory.felt`).
        public var felt: (Int64) -> [Memory.Felt] = { _ in [] }
        /// What a skit's invite is asked by (`MomentOutput.Inviting`), or
        /// nil for none ever.
        public var inviting: MomentOutput.Inviting?
        /// The feelings brain's pick of a whim among those offered, by id,
        /// at a check-in, working or idle, or nil for none (`RulesBrain.whim`).
        /// Nil, a buddy with no whims: the evals'.
        public var whim: ((_ log: LogView, _ among: [String], _ working: Bool) -> String?)?
        /// What a skit's remark is picked by (`MomentOutput.Remarking`), or
        /// nil for none ever.
        public var remarking: MomentOutput.Remarking?
        /// Full voice's lines and when one may be said (`LiveLines`).
        public var live: MomentOutput.Live?
        /// One voice, and where the words it leaves go (`MomentOutput.oneVoice`,
        /// `toMind`): off with none, as in the evals.
        public var oneVoice: () -> Bool = { false }
        public var toMind: ((MomentOutput.Withheld) -> Void)?
        /// Whether the brain is asked if a moment gets words (`MomentOutput.asksSpeak`).
        public var asksSpeak: () -> Bool = { false }
        /// In one voice, whether a moment of a kind gets the mind's words
        /// now, the speaking head's answer (`Runtime.mindSpeaks`).
        public var mindSpeaks: (_ kind: Feelings.Speaking.Kind, _ log: LogView) -> Bool = { _, _ in true }
        /// The conditions true now (`OpenConditions`): none for a buddy
        /// with no sources, the evals'.
        public var open: () -> [String: OpenConditions.Open] = { [:] }
        /// The feelings brain's say-it-or-keep-it for small talk it
        /// noticed (`Noticings.small`) at an event, or nil with none
        /// (`RulesBrain.speaks`), which says every one. Saying's share
        /// rides along for the tools (`boopdev feel`); the runtime reads
        /// only the say.
        public var speak: (_ n: Noticings.Noticing, _ at: Event, _ log: LogView) -> (say: Bool, share: Double)? = { _, _, _ in nil }
        /// The names of the sources whose readers read now, each since
        /// when: a quiet day is only news from one that has read a while
        /// today (`Noticings`).
        public var running: () -> [String: Int64] = { [:] }
        /// Writes a line to the app's log.
        public var log: (String) -> Void = { _ in }
        /// What it notices from, or nil for a buddy that doesn't: the days
        /// kept, when each notice last played, and whether a thread had a
        /// turn since the last dream (`Memory`).
        public var notices: NoticeMemory?
        public struct NoticeMemory {
            public var digests: () -> [DayDigest]
            public var shown: () -> [String: Int64]
            public var onLately: (String) -> Bool

            public init(digests: @escaping () -> [DayDigest], shown: @escaping () -> [String: Int64], onLately: @escaping (String) -> Bool) {
                self.digests = digests
                self.shown = shown
                self.onLately = onLately
            }
        }
        public static func launchSeed() -> UInt64 { .random(in: .min ... .max) }

        /// Everything it reads from its memory, `remembers` (nil: none yet,
        /// or none ever), the app's and the evals' alike: your company today,
        /// what it felt and, if it `notices`, what it notices from.
        public mutating func remember(_ remembers: @escaping () -> Memory?, notices: Bool = true) {
            company = { remembers()?.today }
            felt = { remembers()?.felt(at: $0) ?? [] }
            self.notices = notices ? NoticeMemory(digests: { remembers()?.digests ?? [] }, shown: { remembers()?.noticesShown() ?? [:] },
                                                  onLately: { remembers()?.onLately($0) ?? false }) : nil
        }

        public init(buddy: Buddy, steering: Steering, reactions: Reactions,
                    queue: @escaping (Moment, Pending) -> Void, speaks: @escaping () -> Bool,
                    talk: @escaping () -> Talk = { .default }, effects: (([CoreEffect]) -> Void)? = nil,
                    memory: @escaping () -> String? = { nil }) {
            self.memory = memory
            self.effects = effects
            self.buddy = buddy
            self.steering = steering
            self.reactions = reactions
            self.queue = queue
            self.speaks = speaks
            self.talk = talk
        }
    }

    /// The low Moment queued behind a finish has a record of its own,
    /// right after the finish's, about the same event and in progress
    /// until the board says how that Moment ended, as the harness ends
    /// the finish's. Registered after every reader of the transcript (the
    /// memory's): a reader skips a `seq` older than the last it read, so
    /// each must read the finish's record before this one.
    public static func recordsFollowing(on h: Harness) {
        guard let react = h.outputs.lazy.compactMap({ $0 as? MomentOutput }).first else { return }
        h.on(Event.did) { [weak h, weak react] e in
            guard let h, let react, e.action == react.name, let next = react.following else { return }
            react.following = nil
            let by = e["by"]?.string ?? "brain"
            let d = h.emit(Event.did(next.message, for: e.about, action: react.name, by: by, open: true, facts: next.facts))
            next.pending.bind { [weak h] end in
                guard let h, h.log.openDids.contains(d.seq) else { return }
                let why: String? = if case .failed(let why) = end { why } else { nil }
                h.emit(Event.ended(d.seq, action: react.name, by: by, failed: why))
            }
        }
    }

    /// What code does to the mood, never the brain: a levelled mood's level,
    /// counted from what provokes it (`MoodOutput.provocation`), and every
    /// mood's fade on the harness's clock (`MoodOutput.fade`). Each is a
    /// change of the mood in the transcript, by `rule`. Lonely is
    /// `closeness`'s: while it's low a mood fades to lonely, where it would
    /// to the resting mood, and lonely's level and its end follow closeness
    /// alone (`MoodOutput.byCloseness`), never a poke or a stroke.
    static func moodRules(_ mood: Choice, on h: Harness, view: TranscriptView, pack: CharacterPack,
                          closeness: @escaping () -> Closeness? = { nil }) {
        let levels = { (id: String) in id == MoodOutput.missing ? nil : pack.lasting(id).flatMap { $0.levelled ? $0.faces.count : nil } }
        let follow = { [weak h] (about: Event?, log: LogView) in
            guard let h, let result = MoodOutput.byCloseness(mood, log, closeness: closeness(), pack: pack) else { return }
            h.did(result.message, for: about, action: mood.name, facts: result.facts)
        }
        let step = { [weak h] (to: Int, about: Event?, log: LogView, eased: MoodMap.Cue?) in
            guard let h, let result = MoodOutput.levelled(mood, to: to, log: log, pack: pack, eased: eased) else { return }
            h.did(result.message, for: about, action: mood.name, facts: result.facts)
        }
        // When each hold was last so: a fade's clock starts again from it.
        var heldAt: [CharacterPack.Fade.Hold: Int64] = [:]
        let hold = { [weak h] (now: Int64, e: Event?) in
            guard let h else { return }
            if view.isWorking(at: now, h.log.view(now: now)) || (e?.type == .turn && e?.phase == .end) { heldAt[.working] = now }
            if view.away || (e?.type == .presence && e?.phase == .end) { heldAt[.away] = now }
        }
        h.on("*") { [weak h] e in
            guard let h else { return }
            let log = h.log.view(now: e.at)
            hold(e.at, e)
            if e.kind == Event.did {
                guard e["ok"]?.bool == true, e["by"]?.string != "rule" else { return }
                if e.action == mood.name { follow(e.about.flatMap { log.event($0) }, log) }
                let about = e.about.flatMap { log.event($0) }
                // Entering an upset: as strong as what caused it. Cross
                // counts what provoked it; sad, how much it hurt.
                if e.action == mood.name, e["level"] == nil, let to = e["to"]?.string, to != e["from"]?.string, let count = levels(to),
                   let about, let facts = h.line(about.seq)?.facts {
                    if to == MomentRule.sad {
                        step(MoodOutput.provoked(nil, by: MoodOutput.hurt(about, facts: facts), of: count), about, log, nil)
                    } else if let by = MoodOutput.provocation(about, facts: facts) {
                        step(MoodOutput.provoked(nil, by: by, of: count), about, log, nil)
                    }
                }
                // Rude words, as its reply says they were, provoke it too:
                // but not the words that began the upset, whose strength
                // already counts them.
                if e.action == MomentOutput.outputName, e["reply"]?.string == MomentOutput.rudeReply,
                   let count = levels(MoodOutput.value(mood, log, pack: pack)), MoodOutput.entered(mood, log)?.about != about?.seq {
                    step(MoodOutput.provoked(MoodOutput.level(mood, log), by: 1, of: count), about, log, nil)
                }
                return
            }
            // In an upset, making up takes steps off its strength while
            // it's too strong to end (`MoodMap.eased`): a stroke, an
            // invite's stroke too, your words, a good turn of the work.
            let id = MoodOutput.value(mood, log, pack: pack)
            guard let count = levels(id) else { return }
            let facts = h.line(e.seq)?.facts ?? [:]
            var cues = RulesBrain.read(e, facts: facts).cues
            if Touch.answering(e)?.soothes == true { cues.insert(.stroke) }
            if let eased = MoodMap.eased(from: id, cues: cues, level: MoodOutput.level(mood, log)) {
                return step(eased.to, e, log, eased.cue)
            }
            // What provokes cross takes it a level up.
            guard id == MomentRule.cross, let by = MoodOutput.provocation(e, facts: facts) else { return }
            step(MoodOutput.provoked(MoodOutput.level(mood, log), by: by, of: count), e, log, nil)
        }
        h.tick { [weak h] now, log in
            hold(now, nil)
            let resting = closeness()?.isLow == true ? MoodOutput.missing : nil
            if let h, let result = MoodOutput.fade(mood, log, at: now, pack: pack, resting: resting, heldAt: { heldAt[$0] }) {
                h.did(result.message, for: nil, action: mood.name, facts: result.facts)
            }
            follow(nil, h?.log.view(now: now) ?? log)
            return nil
        }
    }

    /// Boop's brain on the pipeline's harness, the app's and the evals', so
    /// the two can't drift apart: its outputs, mood then react, and the
    /// sections of the brain's state: the guide with how to read the rest,
    /// PERSONALITY, MEMORY, MOOD and CONTEXT (how things stand, the talk
    /// setting among it); then HISTORY, closed by how long the buddy has
    /// been in its mood and reaching back to the oldest working turn.
    /// Returns the mood. The brain is the caller's to set (`harness.use`).
    public static func brain(_ pipeline: Pipeline, _ m: Mind) -> Choice {
        let h = pipeline.harness, view = pipeline.view, pack = m.buddy.pack, core = pipeline.core
        // Which signals' ends are rests, for their derived facts: the noticings' say.
        view.rest = Noticings.rests
        // Missing you is offered only while closeness is low.
        // A strong upset offers no way out but the map's (`MoodOutput.held`).
        var made: Choice?
        let mood = MoodOutput.choice(pack: pack, mayMiss: { now, _ in MoodOutput.mayMiss(now, low: core.closeness()?.isLow ?? false) },
                                     held: { [weak h] from, now, log in
                                         guard let now, let mood = made else { return [] }
                                         let cues = RulesBrain.read(now, facts: h?.line(now.seq)?.facts ?? [:]).cues
                                         return MoodOutput.held(from: from, level: MoodOutput.level(mood, log, before: now), cues: cues, pack: pack)
                                     })
        made = mood
        moodRules(mood, on: h, view: view, pack: pack, closeness: { core.closeness() })
        // Talk as it stands: quiet for a while, else the setting.
        let talk = { [weak h] in core.talk(m.talk(), at: h?.clock.now() ?? 0) }
        // Why Boop may not start something of its own at `now`, or nil
        // where it may: the one guard a working check-in's beat, a whim
        // and a noticing share. You're at the Mac, nothing needs you, it
        // isn't listening (`Core.mayBeOwnBeat`), it's awake, and no Moment
        // started or ended in the last minute. For a noticing, a working
        // check-in's face alone doesn't count: it's the check-ins' own
        // rhythm, and a noticing never cuts a sign short.
        let ownStartHeld = { (now: Int64, log: LogView, noticing: Bool) -> String? in
            if core.awayFromMac { return "you're away" }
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
        let mayStartOwn = { (now: Int64, log: LogView) in ownStartHeld(now, log, false) == nil }
        // The idle beat: the one thing Boop may hold up at an idle
        // check-in, dealt in `IdleBeat.Kind`'s order under its one cap,
        // and in a long working stretch at a working check-in
        // (`IdleBeat.atWork`). None when it couldn't start anything of its own.
        let idleBeat = { (about: Event, log: LogView, forced: Bool) -> [IdleBeat.Candidate] in
            let now = about.at, wall = core.wall(about.at), time = core.config.time
            let atWork = MomentOutput.isWorkingCheckIn(about)
            guard MomentOutput.isCheckIn(about) || atWork, core.mayBeOwnBeat else { return [] }
            if atWork {
                guard IdleBeat.atWork(stretchMs: core.stretchSince(at: now).map { now - $0 }, mayStart: mayStartOwn(now, log),
                                      quiet: talk() == .quiet, onCall: core.along.onCall) else { return [] }
            }
            let room = IdleBeat.room(IdleBeat.shownAt(log), now: now, sameDay: { time.boopDay(core.wall($0)) == time.boopDay(wall) })
            // Dozed off, it holds up nothing.
            let dozing = core.dozes(at: now)
            let waiting = { () -> IdleBeat.Candidate? in
                guard let notice = m.notices else { return nil }
                var moment = Notices.Moment(at: now, wall: wall, time: time)
                moment.agents = core.status(at: now, results: [:])
                moment.dozing = dozing
                moment.shown = notice.shown()
                return Notices.dueWaiting(moment).map {
                    IdleBeat.Candidate(.waiting, signs: Signs.notice(m.steering.signs, $0.kind.rawValue, agent: $0.agent), notice: $0)
                }
            }
            let tags = core.calendar(at: now)
            let offer = { (kind: IdleBeat.Kind) -> IdleBeat.Candidate? in
                if dozing, !forced, kind != .waiting { return nil }
                switch kind {
                case .waiting: return waiting()
                case .remembered:
                    return m.felt(now).first.map { IdleBeat.Candidate(.remembered, signs: [$0.line], remembered: $0) }
                case .musing:
                    let t = m.company()
                    return IdleBeat.Candidate(.musing, signs: Signs.musings(m.steering.signs, tags: tags, turns: t?.turns ?? 0, thread: t?.thread ?? ""))
                }
            }
            if forced { return IdleBeat.every(offer: offer) }
            return IdleBeat.due(room: room, quiet: talk() == .quiet, atWork: atWork, offer: offer).map { [$0] } ?? []
        }
        // What's noticed at NOW's own moment: your coming back's, in its
        // line; your first prompt today on a thread you'd left.
        let noticedAt = { (about: Event, line: Line?) -> String? in
            if let said = line?.facts[TranscriptView.noticedFact]?.string { return said }
            guard let notice = m.notices, about.type == .prompt, line?.facts[TranscriptView.firstHereTodayFact] != nil,
                  let thread = line?.facts["thread"]?.object else { return nil }
            guard let key = thread["workspace"]?.string ?? thread["project"]?.string else { return nil }
            return Notices.backOn(key, digests: notice.digests(), known: notice.onLately(key), at: core.wall(about.at), time: core.config.time)
        }
        // A reaction your tap cut short is in progress while the pokes
        // go on, and done once anything else happens. A reaction's end,
        // MellowHarness's own event, never stops the pokes. The rule
        // holds the log, not the harness, which holds the rule.
        let transcript = h.log
        h.on("*") { e in
            guard !m.reactions.cutByTap.isEmpty, TranscriptView.stopsThePokes(e, transcript.view(before: e)) else { return }
            m.reactions.pokesStopped()
        }
        // What an output's own act comes to, carried out.
        let carryOut = { [weak pipeline] (fx: [CoreEffect], at: Int64) in
            if let effects = m.effects { effects(fx) } else { pipeline?.effects(fx, at: at) }
        }
        let react = MomentOutput(queue: m.queue, blocked: { core.reactionBlock }, replyBlocked: { core.replyBlock }, who: { [weak h] now in
            // Weak: the harness holds this output.
            guard let h, let now, let key = TranscriptView.about(now, facts: h.line(now.seq)?.facts),
                  let who = view.who(about: key, h.log.view(now: h.clock.now())) else { return nil }
            return Moment.Who(agent: who.agent, thread: who.thread, opens: who.opens)
        }, turnMs: { [weak h] now in
            // The finished turn's length, from its line's facts.
            guard let h, let now, case .int(let ms)? = h.line(now.seq)?.facts["length_ms"] else { return nil }
            return ms
        }, speaks: m.speaks, pack: pack, signs: m.steering.signs,
        calendar: { core.calendar(at: $0.at) },
        replies: m.steering.replies, status: { [weak h] said in
            // What this buddy's agents are up to as you ask, and how
            // each one's latest check or turn came out.
            guard let h, let words = said["words"]?.string else { return nil }
            let now = h.clock.now(), log = h.log.view(now: now)
            return StatusReply.answer(core.status(at: now, results: view.results(log), asked: view.asked(log)), words: words, at: now,
                                      stretchSince: core.stretchSince(at: now), focusedDesk: core.deskForReply(to: said.seq))
        }, moment: { core.moment(at: $0.at) }, quiet: { at in
            // Asked to hush: quiet for a while.
            core.quiet(at: at)
        }, nap: { at in
            carryOut(core.nap(at: at), at)
        }, talk: talk, swears: m.swears, reason: { [weak h] about in
            // Why, from the line the brain read for it. Weak: the
            // harness holds this output.
            guard let h, let about else { return nil }
            let line = h.line(about.seq)
            let why = Narration.of(about, line: line, untouchedMs: ContextSection.untouchedMs(m.company(), at: h.clock.now()),
                                   name: pack.name)
            // Your goodnight says the day's turns, on the board too.
            if about.type == .lock, about.phase == .start, core.calendar(at: about.at).contains("night"),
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
            MoodOutput.eased(mood, log, at: e, cues: RulesBrain.read(e, facts: h?.line(e.seq)?.facts ?? [:]).cues, pack: pack)
        },
        today: m.company, seed: m.seed)
        h.output(mood)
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
        // A whim at a check-in: where Boop may start something of its own
        // (`mayStartOwn`), not on Quiet or a call, and the whims' cap has
        // room (`Whims.offered`).
        if let pick = m.whim {
            react.whim = { about, log in
                let now = about.at, time = core.config.time
                guard talk() != .quiet, !core.along.onCall, mayStartOwn(now, log) else { return nil }
                let offered = Whims.offered(at: now, log: log, day: { time.boopDay(core.wall($0)) })
                guard !offered.isEmpty else { return nil }
                return pick(log, offered.map(\.id), MomentOutput.isWorkingCheckIn(about)).flatMap(Whims.whim)
            }
        }
        // Why a noticing the rules play at once, outside any pass (a
        // prompt signal's, a working check-in's: `TranscriptView.isRuled`),
        // may not start at `about`, or nil: a pass under way or waiting,
        // or your coming back or unlock in the last minute, whose pass may
        // not have started yet. Played over a pass, it would make that
        // pass's Moment sit out (`Harness.force`); held, it stays news.
        let passHeld = { [weak h] (about: Event, log: LogView) -> String? in
            guard let h, TranscriptView.isRuled(about) else { return nil }
            if let back = log.recent(within: Noticings.afterBackMs).last(where: { TranscriptView.backs.contains($0.kind) }) {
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
        // A noticing (`Noticings`) at a prompt signal or a check-in, where Boop
        // may start something of its own (`ownStartHeld`, `passHeld`) and
        // Noticings' own limits allow it. One held back is logged, with why, once
        // while the same one stays held; it stays news for the check-ins
        // after (`Noticings.seen`).
        var lastHeld: String?
        // The last check-in at which nothing was held back: what came
        // after it is fresh. One held back at a check-in keeps it fresh
        // for the next. After a launch, the log's last check-in before it.
        var freshFrom: Int?, freshKnown = false
        // What's seen at an event, looked at once however often the
        // event is asked about (a ruled Moment and its pass).
        var looked: (seq: Int, seen: [Noticings.Seen])?
        // What's due at `about` with small talk said or kept by `speak`:
        // nil with nothing to look at.
        let due = { [weak react] (about: Event, log: LogView, speak: (Noticings.Noticing) -> Bool) -> Noticings.Outcome? in
            // Only a signal or a check-in may bring one.
            guard about.type == .signal || about.type == .checkIn else { return nil }
            let time = core.config.time
            let open = m.open()
            if looked?.seq != about.seq {
                looked = (about.seq, Noticings.seen(at: about, log: log, open: open, running: m.running(), time: time, wall: core.wall,
                                                    derived: { view.derived($0, log, signals: $1) }))
            }
            // What came since the last check-in that held nothing back,
            // working or idle, is fresh.
            if !freshKnown {
                freshFrom = log.last(Event.Kind.checkIn.rawValue) { $0.seq < about.seq }?.seq
                freshKnown = true
            }
            guard let seen = looked?.seen, !seen.isEmpty else { return nil }
            var stands = Noticings.Now(at: about.at, time: time, wall: core.wall)
            stands.open = open
            stands.lastCheckIn = freshFrom
            stands.quiet = talk() == .quiet
            // One voice: a noticing plays only when its words may come,
            // the speaking head's answer, and small talk with the routine's
            // room; else it waits, still news.
            if m.oneVoice() {
                stands.words = { [weak react] n in
                    if n.small, react?.routineRoom(at: about) == false { return "no room for the routine now" }
                    return m.mindSpeaks(n.wordsKind, log) ? nil : "no words for it now"
                }
            }
            stands.mood = MoodOutput.value(mood, log, pack: pack)
            stands.level = MoodOutput.level(mood, log)
            stands.name = pack.name
            return Noticings.due(seen, played: Noticings.played(log, since: Noticings.lookBack(seen, now: stands)), rows: m.steering.signs, now: stands,
                                 voiced: { react?.voices($0, face: $1, mood: stands.mood) ?? false }, roll: UInt64(about.seq), speak: speak)
        }
        // Why a noticing may not start at `about`, or nil.
        let blocked = { (about: Event, log: LogView) in ownStartHeld(about.at, log, true) ?? passHeld(about, log) }
        react.noticing = { about, log in
            // Where nothing of its own may start, small talk isn't weighed:
            // it's held as it is, and a keep isn't spent on what couldn't play.
            let why = blocked(about, log)
            // The feelings brain alone says or keeps small talk
            // (`Feelings.speaks`); with none, every one is said. In one
            // voice it isn't asked: the speaking head is (`Now.words`).
            let outcome = due(about, log) { n in
                guard why == nil else { return true }
                return m.speak(n, about, log)?.say ?? true
            }
            let checkIn = about.type == .checkIn
            let held: (Noticings.Noticing, String)? = switch outcome {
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
        react.remarking = m.remarking
        react.live = m.live
        react.oneVoice = m.oneVoice
        react.toMind = m.toMind
        react.asksSpeak = m.asksSpeak
        h.output(react, openFor: MomentOutput.openForMs, keepOpen: TranscriptView.heldByPokes)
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
        // The only buddy goes by the name you gave it, which the pack's
        // own words don't know.
        let own = CharacterPack.active.name
        let renamed = pack.name == own ? "" : "\n\(own) goes by \(pack.name) here: the name the person gave it."
        h.section { _, _ in m.steering.guide + renamed + "\n" + EventLine.reading(pack.name) + "\n" + EventLine.words(pack.name) }
        let personality = m.steering.personality.text
        h.section { _, _ in m.temperament()?.personality(personality) ?? personality }
        // What it remembers, after who it is and before how it feels.
        h.section { _, _ in m.memory() }
        h.section { log, _ in
            m.steering.mood(MoodOutput.value(mood, log, pack: pack), in: pack) + (MoodOutput.levelLine(mood, log, pack: pack).map { "\n" + $0 } ?? "")
        }
        // How things stand: when it is, the talk setting, the buddy,
        // you, the agents, the day so far. Last before HISTORY.
        h.section { [weak h] log, _ in
            guard let h else { return nil }
            let now = h.clock.now()
            let newest = log.events.last { !$0.fromHarness && !$0.isBackground }
            let wall = core.wall(now), time = core.config.time
            // With no growth store (a demo, an eval), a level 1 with an empty ring.
            let growth = core.growth() ?? Growth()
            let buddy = ContextSection.Buddy(level: growth.level, today: growth.today,
                                             daysOld: core.config.hatched.map { time.days(from: $0, to: wall) })
            let when = ContextSection.when(at: wall, specialDays: Days.words(at: wall, hatched: core.config.hatched, name: pack.name, time: time),
                                           time: time)
            let agents = core.status(at: now, results: [:])
            return ContextSection.section(when: when, talk: talk(), quietForMs: core.quietUntil(at: now).map { $0 - now },
                                          buddy: buddy, closeness: core.closeness()?.context(name: pack.name), company: m.company(),
                                          agents: agents, open: FrontAppSource.reading(m.open(), signals: log.signals()),
                                          noticed: newest.flatMap { e in noticedAt(e, h.line(e.seq)) },
                                          asks: Actions.row(m.inviting?.ledger()),
                                          free: m.inviting == nil ? nil : Actions.free(agents, at: now),
                                          at: now, name: pack.name)
        }
        h.closing { _, now, log, _ in MoodOutput.sinceLine(mood, log, at: now, name: m.buddy.name) }
        h.reachBack { _, now, log in view.workingSince(at: now, log) }
        return mood
    }
}
