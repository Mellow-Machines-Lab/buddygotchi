import Foundation
import MellowHarness

/// How a Moment is made, one step at a time: `MomentOutput.run` calls these
/// in order, and each adds its part to the `Draft`. The decisions pick what
/// is Boop's to pick (`Decisions`); a step is what code adds around them.
extension MomentOutput {
    /// A Moment being made.
    struct Draft {
        let about: Event?, now: Event?, log: LogView
        /// The rules' own Moment, if it's one.
        let ruled: Ruled?
        let answers: Answers
        let m: MomentReading
        let face: String
        /// It answers what you said.
        let talk: Bool
        /// It's another agent's news, not the front agent's.
        let anothers: Bool
        /// Your hello, if this is one: it may play whole, and a special
        /// day's sign is code's, over the brain's.
        let hello: MomentRule.Hello?
        let base: Int
        let replied: Reply?
        /// What the brain held up at an idle check-in, and the beat that was
        /// dealt, if it's still the one due.
        let holding: String?, beat: IdleBeat.Candidate?
        /// The scene or the reply it plays.
        let pick: String?
        let unheard: Bool, silent: Bool
        /// A routine moment gets a sentence only now and then
        /// (`Asides.routineSays`).
        let routine: Bool, routineSays: Bool

        var size: Size
        /// The two parts it's filling, and the Moment they make.
        var reflex = Moment.Reflex(), thought = Moment.Thought()
        var reaction: Moment { Moment(about: key, reflex: reflex, thought: thought) }
        /// What it's about, one Moment to each; nil for a pass forced from outside.
        var key: Int?
        var said: [Recording] = []
        /// The kind of line it wished for, and whether the voice has one.
        var wish: Wish?, asWished = true
        /// The kind of line it first wished for, a remark or not.
        var wished: Wish?
        /// What a touch's word was, and whether it was only a sound, its word resting.
        /// And whether it's the one that turns a run of pokes: into play, or
        /// into fed up.
        var touchWord: Fact?, touchRests = false, touchTurns = false
        var sign: String?, show: Moment.Screen?
        /// What it earned, on the sign that names it.
        var earnedSign: String?
        var why: Narration?
        /// Its sign is the agent's own words (`MomentRule.offeredLine`).
        var offered = false
        var remarked: String?, asided: String?
        /// The remark has a sentence of its own, and says it.
        var remarkSaid = false
        var invited = InviteLedger.Asking.nothing
        var routineSaid = false
        /// A noticing whose words are the writer's (one voice).
        var writerWords = false
        /// What an idle beat brings up, as the record of the line that
        /// said it has it: a notice and a remembered line rest by these.
        var brings: [String: JSONValue] = [:]

        var reply: String? { replied?.word }
        var notice: Notices.Notice? { beat?.notice }
        var remembering: Memory.Felt? { beat?.remembered }
        var finishing: Bool { reflex.outcome != nil }
    }

    /// The face where the decision left it to the rules: something held up
    /// at an idle check-in, a chat's reply, a skit, a short win.
    func pickFace(_ answers: inout Answers, _ about: Event?, _ m: MomentReading, now: Event?, log: LogView) {
        let lineFacts = m.facts
        if answers[Self.emotionKey]?.choice == "none", let about, Self.isCheckIn(about),
           let held = answers[Signs.questionKey]?.choice, held != "none", let face = moodFace(log) {
            answers[Self.emotionKey] = Answer(choice: face)
        }
        if now != nil, let error = MomentRule.cutOff(lineFacts) {
            answers[Self.emotionKey] = Answer(choice: RulesDecision.colour([MomentRule.cutOffFace(error)], mood: moodNow(log), level: moodLevel(log), slot: .chat)[0])
        }
        // A skit, at a pass that's neither your words nor the rules' own
        // Moment: it always plays, so with no face picked it takes the
        // slot's first, as the mood colours it (`RulesDecision.faces`).
        let slot = m.slot.map { m.acknowledge ? .quick : $0 }, skit = m.skit, shortWin = m.shortWin, acknowledge = m.acknowledge
        // Chat shares a slot with stopped turns. Only a real reply gets
        // a silent nod or tilt when the brain left the face to us.
        if now != nil, m.slot == .chat, MomentRule.finish(lineFacts) == .reply,
           !pack.isFace(answers[Self.emotionKey]?.choice ?? "") {
            let face = MomentRule.asks(lineFacts) || MomentRule.partly(lineFacts)
                ? RulesDecision.colour(["curious"], mood: moodNow(log), level: moodLevel(log), slot: .chat)[0]
                : moodFace(log) ?? pack.defaultMood
            answers[Self.emotionKey] = Answer(choice: face)
        }
        if let slot, skit != nil || acknowledge || shortWin, !pack.isFace(answers[Self.emotionKey]?.choice ?? ""),
           let face = RulesDecision.colour(RulesDecision.faces[slot] ?? [],
                                        mood: moodNow(log), level: moodLevel(log),
                                        slot: slot).first {
            answers[Self.emotionKey] = Answer(choice: face)
        }
    }

    /// What the rules set before a word is picked: the move and the size
    /// (`MomentRule`), the reply, the beat, and whether it may speak.
    func draft(_ about: Event?, _ m: MomentReading, now: Event?, log: LogView, ruled: Ruled?, answers: Answers, face: String) -> Draft {
        let talk = Self.isTalk(about)
        let base = ruled?.size ?? about.map { MomentRule.size($0, facts: m.facts, mood: moodID(log), manners: manners) } ?? MomentRule.small
        let replied: Reply?
        if talk {
            let word = Self.played(Self.reply(answers), as: about.map(heard) ?? SaidWords.Reading(reply: "huh"))
            replied = Reply(word: word, played: word == Self.listenReply ? Self.listenClip : word, did: ", replying \(word)")
        } else if Self.heldOff(about), ruled == nil {
            let nod = RulesDecision.Words.heldOff.reply
            replied = Reply(word: nod, played: nod, did: ", nodding")
        } else {
            replied = ruled?.wave
        }
        let size = Self.sizes[base]
        let moved = talk || ruled != nil ? nil : about.flatMap { MomentRule.move($0, facts: m.facts) }
        let holding = talk || ruled != nil ? nil : (answers[Signs.questionKey]?.choice).flatMap { $0 == "none" ? nil : $0 }
        // A pass forced from outside names what it holds up itself; a
        // rule's Moment brings its own.
        let beat = ruled?.beat ?? holding.flatMap { held in beats(about, log, forced: now == nil).first { $0.signs.contains(held) } }
        // At a notice it looks up at you first, so it's no quiet face.
        let pick = beat?.notice.map { _ in Self.noticeScene } ?? moved
        let unheard = self.unheard(about, m.facts)
        recall(log)
        let routine = about != nil && m.routine(ruled)
        return Draft(about: about, now: now, log: log, ruled: ruled, answers: answers, m: m, face: face, talk: talk,
                     anothers: ruled == nil && !talk && about.map(front) == false,
                     hello: ruled == nil ? about.flatMap { self.hello($0) } : nil,
                     base: base, replied: replied, holding: holding, beat: beat, pick: pick,
                     unheard: unheard, silent: unheard || self.silent(about, size, move: pick),
                     routine: routine, routineSays: routine && about.map(routineRoom(at:)) == true,
                     size: size, key: now == nil ? nil : about.map { TranscriptView.key($0, log) })
    }

    /// What it says: the line the answers wish for, within the moment's room.
    func say(_ d: inout Draft) {
        let (m, ruled, talk, reply, log, choice) = (d.m, d.ruled, d.talk, d.reply, d.log, d.face)
        let strong = moodLevel(log) >= 2 || ["angry", "grumpy", "wounded", "silent_scream", "excited"].contains(choice)
        guard speaks(), !d.silent, MomentRule.cutOff(m.facts) == nil, let about = d.about else { return }
        // "I'm on a call" is answered with no sound.
        if reply != nil, ruled == nil, replyTags(about, log).contains(Self.silentTag) { return }
        var room = ruled == nil ? self.room(about, m, log: log) : nil
        if room == nil, let reply, talk || ruled?.saysWave == true {
            let target = talk ? MomentRule.replySize(reply, base: d.base, quiet: self.talk() == .quiet, strong: strong, rng: &takes) : d.base
            let night = ruled?.night == true
            var word = self.room(reply: reply, tags: night ? calendar(about) : replyTags(about, log), night: night)
            word.length = night ? .long : Self.sizes[target].length
            if talk, self.talk() == .quiet || reply == Self.hushReply { word.atMost = .short }
            room = word
        }
        if d.size.name == "small" || self.talk() == .quiet { room?.leads = false }
        if blocked() != nil || holdsVoice || d.hello?.whole == true { room?.titled = false }
        if let room, let line = findLine(room, wanted(d.answers), slot: m.slot, work: m.skit == nil ? nil : work(about, facts: m.facts, log: log),
                                         face: choice, log: log) {
            (d.said, d.wish, d.asWished) = line
            d.wished = d.wish
            if talk, d.said.last?.kind == .phrase { d.size = Self.sizes[MomentRule.big] }
            d.touchWord = ruled == nil && Touch(about) != nil ? room.facts.first(where: MomentRule.touchWords.contains) : nil
            d.touchRests = room.rests
        }
        if let named = ruled?.sentence, let take = namedLine(named, face: choice, mood: moodID(log)) { d.said = [take] }
    }

    /// The sign: a reply's, the rule's own, or the one held up.
    func holdUp(_ d: inout Draft) {
        let (about, ruled, reply, log, answers) = (d.about, d.ruled, d.reply, d.log, d.answers)
        if ruled == nil, let reply, let about {
            (d.sign, d.show) = replySign(reply, about, answers, log)
            // The board opens no drawer over the needs-you screen: the
            // sign answers alone then.
            if blocked() != nil { d.show = nil }
        } else if let ruled {
            // The rule's own sign, or none: a snub holds up nothing.
            d.sign = ruled.sign
        } else {
            // The idle beat's sign, or a caption the brain picked of those offered.
            d.sign = d.beat != nil ? d.holding : d.holding.flatMap { offered(d.now, log).contains($0) ? $0 : nil }
        }
    }

    /// The Moment, each field of it from the answer that decides it, as
    /// the rules above let it stand.
    func compose(_ d: inout Draft) {
        let (about, ruled, m, log) = (d.about, d.ruled, d.m, d.log)
        var decided = d.answers.mapValues(\.choice)
        decided[Self.emotionKey] = d.face
        decided[Self.replyKey] = d.replied?.played
        decided[Signs.questionKey] = d.sign
        d.reflex.loops = d.size.loops
        decisions.fill(&d.thought, from: decided)
        d.reflex.plays = about.flatMap(Touch.init) != nil ? .atOnce : .inTurn
        d.reflex.gold = ruled?.gold
        d.reflex.mark = ruled?.mark
        if let sign = d.sign { lastSign = sign }
        d.thought.show = d.show
        d.reflex.greeting = d.hello?.whole == true
        if d.remembering != nil {
            d.thought.low = true
            d.reflex.clip = Self.rememberClip
        }
        if ruled?.noticing?.speaks == true { d.thought.low = true }
        // An answer that names a thread may be longer than a sign (`StatusReply.maxLength`).
        if d.talk, let sign = d.sign, BoardState.width(sign) > Signs.maxLength { d.thought.low = true }
        // A skit's own clip, as its face starts, when the Moment has none:
        // any invite comes after it.
        if d.reaction.clip == nil { d.reflex.clip = ruled?.whim?.clip ?? ruled?.noticing?.clip ?? m.skit?.skit.clip }
        if let pick = d.pick, let scene = Self.scenes[pick] {
            let (anim, outcome) = scene
            // Its scene and a finish's outcome, whose variation the device
            // picks: a turn's finish names whose turn it was.
            d.reflex.anim = anim
            d.reflex.outcome = outcome
            // A notice isn't a turn's: it keeps its sign and reason.
            if d.notice == nil, d.hello == nil { d.reflex.who = who(about) }
        } else if let pick = d.pick, let reply = Self.replyMoves[pick] {
            d.reflex.move = reply
        }
        // You back from an away, with no move of the hello's own: it
        // greets you one of its ways (`MomentRule.Greeting`).
        if let hello = d.hello, let about, TranscriptView.comesBack(about, m.facts), d.reaction.anim == nil, d.reaction.reply == nil, d.reaction.clip == nil {
            d.reflex.clip = greeting(.hello(size: hello.size, mood: moodID(log), manners: manners), at: about)
        } else if turnMs(about) != nil, MomentRule.namesTurn(m.facts) {
            // A face for a finished turn names it too: the device marks
            // the turn it's about while it plays. A chat turn's doesn't.
            d.reflex.who = who(about)
        } else if d.anothers, let about, Self.workStream(about, slot: m.slot) {
            // Another agent's third failed check in a row, on the stage: whose it is.
            (d.reflex.who, d.reflex.outcome) = (who(about), .failure)
        }
        limitSign(&d)
        if let (source, xp) = earned(about) { earn(xp, from: source, &d) }
        // Why, for the person: the board shows the fact in its lane, unless
        // the strip already names the finished turn it's about.
        // Bringing up a note, the note is why, on the Mac: the board shows the line.
        d.why = d.remembering.map { Narration(cause: Narration.remembers($0.note, name: pack.name)) }
            ?? d.notice.map { Narration(cause: Narration.noticed($0.fact), fact: $0.short) }
            ?? ruled?.noticing.map { Narration(cause: Narration.noticing($0.what, name: pack.name), fact: $0.short) } ?? reason(about)
        // A noticing's cause shows by its line, even where the line doesn't
        // say it: "they're all writing at once" by "mail: 3 in 10 min".
        if d.reaction.who == nil, d.remembering == nil {
            d.reflex.reason = d.why?.fact ?? (ruled?.noticing == nil ? moodMoved(d.now, log) : nil)
        }
    }

    /// What it earned, on the sign that names it.
    func earn(_ xp: Int, from source: Growth.Source, _ d: inout Draft) {
        switch source {
        case .turns where d.reaction.who != nil:
            d.reflex.xp = xp
        case .ships where d.reaction.who == nil && !d.reaction.low, .fixes where d.reaction.who == nil && !d.reaction.low:
            d.earnedSign = source == .ships ? Self.shippedSign : Self.fixedSign(d.m.facts["topic"]?.string)
            d.reflex.low = true
            d.reflex.sign = d.earnedSign
            d.thought.sign = nil
            d.reflex.xp = xp
        default:
            break
        }
    }

    /// The agent's line, on its finish: Boop's pick of what it offered, held
    /// low after the turn's name. Never in HISTORY: the brain never reads them.
    func offerAgentsLine(_ d: inout Draft) {
        // Another agent's finish holds up its name alone, the board's own
        // sign: a line on it would read as the front agent's.
        if d.finishing, d.ruled == nil, !d.anothers, blocked() == nil, let card = offered(d.now),
           let line = MomentRule.offeredLine(card.lines, facts: d.m.facts, face: d.face, mood: moodNow(d.log),
                                             room: NoteRules.signMax, manners: manners) {
            (d.thought.sign, d.thought.low, d.thought.after) = (line.says, true, true)
            d.offered = true
        }
    }

    /// Your answer to an agent gets a little bow or nod, and a bounce only
    /// when it was quick.
    func thank(_ d: inout Draft) {
        let m = d.m
        if m.acknowledge, let about = d.about, !d.silent, inviting?.onCall() != true {
            let brief = m.slot != .quick || fadedOut(about)
            let bright = thanks(about, m, face: d.face, d.log) == "lively"
            var roll = SplitMix64(seed: UInt64(bitPattern: about.at) &+ UInt64(about.seq))
            let clip = MomentRule.acknowledgement(m.answerKind, bright: bright && !brief, avoiding: lastThanks, rng: &roll)
            lastThanks = clip
            d.reflex.clip = clip
            if !d.said.isEmpty { lastThankedAt = about.at }
        }
    }

    /// How it takes your answer to an agent, by the pack (`Manners`).
    func thanks(_ about: Event, _ m: MomentReading, face: String?, _ log: LogView) -> String? {
        manners.way(.thanks, [m.facts[TranscriptView.instantFact] == true ? "instant" : nil,
                              lastThankedAt.map { about.at - $0 < Self.thanksRestMs } == true ? "again" : nil,
                              face.map { Fit.bright.contains($0) && $0 != "smug" } == true ? "bright" : nil], mood: moodID(log))
    }

    /// How long after a spoken thanks the next is `again`.
    static let thanksRestMs: Int64 = 10 * 60_000

    /// A remark on the skit, as text: a finish holds it low after the
    /// turn's name, unless the agent offered a line; any other skit holds
    /// it up as its sign, over the dream's or with what happened while you were away, but not over
    /// a special day's or anything held low.
    func remark(_ d: inout Draft) {
        let m = d.m
        let (face, silent, log) = (d.face, d.silent, d.log)
        let room = d.finishing ? !d.offered && !d.anothers
            : (d.reaction.sign == nil || d.about.flatMap(told) != nil) && !d.reaction.low
        if let skit = m.skit, let about = d.about, room, let (id, words, take) = remark(for: skit.skit, about: about, facts: m.facts,
                                                                          voiced: { !silent && self.namedLine($0, face: face, mood: self.moodID(log)) != nil }) {
            // Its own sentence, unless it was among the last few said.
            if !m.routineWin || d.routineSays, let take = take.flatMap({ namedLine($0, face: d.face, mood: moodID(d.log)) }), !lately.words.prefix(6).contains(take.text) {
                (d.said, d.wish) = ([take], nil)
                d.remarkSaid = true
            }
            d.remarked = id
            d.thought.sign = words
            if d.finishing { (d.thought.low, d.thought.after) = (true, true) }
            d.sign = words
            lastSign = words
        }
    }

    /// The pack's aside, where neither took the place (`Asides`): the
    /// Moment's own low sign, a finish's or a check's, over a fix's. Its
    /// words never go to HISTORY, nor does a check's: its record has them.
    func holdAside(_ d: inout Draft) {
        if d.ruled == nil, !d.talk, let about = d.about, d.finishing ? !d.offered && d.remarked == nil : (d.beat == nil && d.remembering == nil),
           let aside = packAside(d.m, about: about, log: d.log) {
            // A finish's too: held low once its words end, its own sign
            // stands in for the one naming the turn, with its XP, so the
            // finish says it once (the board).
            // Another agent's keeps the name's sign, whatever is said.
            if !(d.finishing && d.anothers) {
                d.thought.low = true
                d.thought.sign = aside
                d.sign = aside
                d.asided = aside
            }
            lastSign = aside
        }
    }

    /// Your making up with an upset: a stroke or your words took a step
    /// off it and it holds, or ended it. Boop says so, low, and the
    /// first time in an upset the line says what would help. On Quiet the
    /// sign says it alone, or you'd never know what helps.
    func makeUp(_ d: inout Draft) {
        if d.ruled == nil, d.asided == nil, !d.offered, d.beat == nil, d.remembering == nil, d.m.skit == nil, let about = d.about,
           d.talk || Touch(about) != nil, let eased = eased(about, d.log) {
            let (moment, made) = Asides.makingUp(eased)
            if let text = aside(moment, slot: d.m.slot ?? .other, facts: d.m.facts.merging(made) { _, new in new }, calendar: calendar(about),
                                mood: eased.mood, swears: false, quiet: false) {
                d.thought.low = !d.talk
                d.thought.sign = text
                d.sign = text
                d.asided = text
                lastSign = text
            }
        }
    }

    /// An invite: the action picked for this decision point, the rules' or
    /// the brain's, or none (`Actions`). A musing asks one too, the lean
    /// for a pet (`Skits.quiet`), and says so as it leans.
    func ask(_ d: inout Draft) {
        d.invited = (d.m.skit?.skit ?? (d.beat?.kind == .musing ? Skits.quiet : nil)).map { at in
            let action = Actions.picked(d.answers, at: at, mood: moodNow(d.log),
                                        newAsks: self.inviting?.newAsks() ?? false, busy: self.inviting?.busy(d.log.now) ?? false)
            // Asked lightly unless the feeling is strong: an ask the
            // feelings would only show, the brain's, is an offer too.
            let step = action.flatMap { action in d.about.flatMap { self.inviting?.step($0, action.id) } }
            return invite(for: Actions.asking(action, at: at), facts: d.m.facts, mood: moodID(d.log), offer: step == .offer || step == .show)
        } ?? .nothing
        if case .asks(let invite) = d.invited, invite.pose == .lean, d.m.skit == nil, d.said.isEmpty, speaks(), !d.silent,
           let line = findLine(LineRoom(facts: [.wantsPet], purpose: .ask), face: d.face, log: d.log) {
            (d.said, d.wish, d.asWished) = line
        }
    }

    /// Whether it tries for you by itself (`IdleBeat.reached`).
    func reaches(_ d: Draft) -> Bool {
        if let whim = d.ruled?.whim { return whim.looks }
        guard let beat = d.beat, beat.kind == .musing, d.m.skit == nil else { return false }
        if case .asks = d.invited { return true }
        return beat.reaches && d.sign != nil
    }

    /// A sentence is said once: said aloud, the bubble has it, and the
    /// sign is the Moment's own, a finish's mark, name and XP or what a
    /// fix or a push earned, else none; with the Mac keeping quiet (the
    /// volume at 0), the sign has it alone.
    func sayOnce(_ d: inout Draft) {
        if d.finishing, d.remarkSaid {
            if macQuiet() { d.said = [] } else { (d.thought.sign, d.thought.low, d.sign) = (nil, false, nil) }
        }
        if d.asided != nil, d.said.last?.kind == .phrase {
            if macQuiet() {
                d.said = []
            } else {
                (d.thought.sign, d.thought.low) = (nil, false)
                d.sign = d.earnedSign
                d.asided = nil
            }
        }
        d.thought.voice = d.said.isEmpty ? .nothing : .recorded(d.said)
        // A routine moment that was let speak starts the rest for the next.
        d.routineSaid = d.routineSays && !d.said.isEmpty
        if let fact = d.touchWord, let about = d.about {
            lastTouchHeardAt = about.at
            d.touchTurns = !d.touchRests && [.pokedPlay, .pokedLots].contains(fact) && lastTouchWord?.fact != fact
            if !d.touchRests { lastTouchWord = (about.at, fact) }
        }
        if let notice = d.notice {
            d.brings["notice"] = .string(notice.kind.rawValue)
            d.brings["notice_key"] = .string(notice.key)
        }
        if let remembering = d.remembering { d.brings["felt"] = .string(remembering.note) }
    }

    /// In Lively, the words the writer says instead of these: the decision
    /// stands, and only its words leave.
    func leaveToWriter(_ d: inout Draft) {
        // One answer: the face alone now, kept short so the writer's own
        // words and sign come right behind it.
        var statusLeft: StatusReply.Answer?
        let oneVoice = oneVoice()
        let statusTakes = d.said
        if d.talk, d.reply == "status", let answer = d.reaction.sign, statusWriters() {
            statusLeft = StatusReply.Answer(sign: answer, show: d.reaction.show)
            d.thought.sign = nil
            d.thought.show = nil
            d.reflex.loops = 1
            d.sign = nil
        }
        // Shown only, one answer too: the writer's, a few seconds on. A hush
        // is answered at once, as it holds at once.
        var reserve: String?
        if d.talk, statusLeft == nil, let own = d.reaction.sign, d.reply != Self.hushReply, statusWriters(), !oneVoice {
            reserve = own
            d.thought.sign = nil
            d.reflex.loops = 1
            d.sign = nil
        }
        // One voice: the decision above stands, and only its words leave.
        // Every word and sound of Boop's own voice is the writer's; this
        // Moment keeps the rest. The writer is woken where these words were.
        // While a touch's word rests it isn't woken for the sound in between.
        // An alert of yours told on the sign alone keeps the pack's line. The
        // touch that turns a run says its recorded word: a written one would
        // come seconds after the face.
        if oneVoice, !d.touchTurns, d.ruled?.noticing?.telling != .shown, let about = d.about {
            let status: String? = if d.reply == "status" || d.remarked == nil && specialDay(about) != nil {
                d.reaction.sign
            } else {
                d.earnedSign
            }
            let voiced = !d.unheard && !d.touchRests && !pushJustSpoke(about, d.m) && (!d.said.isEmpty || (d.reaction.sign != nil && d.reaction.sign != status))
            // The everyday wakes the writer only as often as it would speak.
            // What Boop noticed of your day (`NoticingRules`): the rules chose
            // that it notices, and its face, move and clip; its words are
            // the writer's, from the noticing's facts alone. Small talk is
            // routine. Your answer to an agent is not: its thanks is short,
            // and always worded.
            let noticing = d.ruled?.noticing
            // A win it cheers at wakes the writer each time, and the
            // speaking head alone keeps two from coming too close.
            let routineLike = !d.m.acknowledge && !MomentRule.cheers(about, facts: d.m.facts, manners: manners) && (d.routine || d.m.shortWin || about.type == .prompt || noticing?.small == true)
            let room = !routineLike || routineRoom(at: about)
            // A high five asked (not offered) is always worded: the rules
            // and the feelings chose the moment, the writer says the ask.
            let highFive: Bool = if case .asks(let invite) = d.invited, invite.payoff == .highfive, !invite.offer { true } else { false }
            d.writerWords = noticing != nil
            if (voiced && room) || highFive {
                // Only words that will come start the rest: a win the head
                // keeps quiet at mustn't hold back the next.
                if voiced, room { d.routineSaid = routineLike && writerSpeaks(noticing?.wordsKind ?? .routine, d.log) }
                // The writer's words at a push rest the next push's, as the pack's do.
                if Self.pushed(about) { spoke(at: about.at, about: about) }
                let context = d.notice.map { "\(pack.name) noticed: \($0.fact)" }
                    ?? d.remembering.map { "\(pack.name) remembers: \($0.note)" }
                var left = Withheld(about: about, routine: routineLike && !highFive, context: context,
                                 brings: d.brings.merging(d.beat.map { [IdleBeat.fact: .string($0.kind.rawValue)] } ?? [:]) { a, _ in a }, highFive: highFive,
                                 noticed: noticing.map { WriterAnswer.noticed($0, name: pack.name) },
                                 kind: noticing?.wordsKind, takes: d.said, wish: d.wish ?? d.wished)
                // Left with them, the words count as said: they rest, and a
                // remark isn't due again at the next win.
                lately.say(d.said)
                // A face over nothing said means nothing: with no line of
                // the writer's in time, the pack's own shows after all.
                if let noticing { left.reserve = noticing.line.text }
                if noticing?.asked == true {
                    left.noticed = Signal.Report(about).flatMap { WriterAnswer.yourAlert($0, name: pack.name, carded: false) }
                }
                toWriter?(left)
            } else {
                // Its words go nowhere, so a remark is still owed.
                d.remarked = nil
                if Self.faceAlone(d.ruled, at: d.now), let work = workLine?(d.log) {
                    toWriter?(Withheld(about: about, routine: false, noticed: work, kind: .work))
                }
            }
            d.brings = [:]
            d.said = []
            d.thought.voice = .nothing
            if d.asided != nil || d.offered || (d.finishing && d.remarked != nil) { d.thought.low = false }
            // What it earned is the reflex's own sign.
            d.thought.sign = d.earnedSign == nil ? status : nil
            d.offered = false
            d.sign = status
            d.asided = nil
            if case .asks(var invite) = d.invited {
                invite.say = nil
                if highFive { invite.ms = max(invite.ms, Self.oneVoiceAskMs) }
                d.invited = .asks(invite)
            }
        }
        if let statusLeft, let about = d.about {
            toWriter?(Withheld(about: about, routine: false, takes: oneVoice ? statusTakes : [], status: statusLeft, wish: d.wish))
        }
        if let reserve, let about = d.about {
            var left = Withheld(about: about, routine: false)
            left.reserve = reserve
            toWriter?(left)
        }
    }

    /// Queues it, with its line in HISTORY: in progress until the device
    /// says how the reaction ended.
    func play(_ d: Draft) -> OutputResult {
        var d = d
        let pending = Pending()
        lately.say(d.said)
        if d.routineSaid, let about = d.about { lastRoutineSaidAt = about.at }
        if !d.said.isEmpty, let about = d.about { spoke(at: about.at, about: about) }
        // A skit's invite, whose pose comes once the rest has played.
        if case .asks(let invite) = d.invited { d.thought.invite = invite }
        var invitedFacts: [String: JSONValue] = [:]
        switch d.invited {
        case .asks(let invite):
            invitedFacts[InviteLedger.askedFact] = .string(invite.pose.rawValue)
            if invite.offer { invitedFacts[InviteLedger.offerFact] = true }
        case .skipped(let pose): invitedFacts[InviteLedger.skippedFact] = .string(pose.rawValue)
        case .nothing: break
        }
        let thenInviting = { (m: Moment) in m.invite.map { ", then " + EventLine.inviting($0.pose, $0.touch) } ?? "" }
        queue(d.reaction, pending)
        // Asked to hush: quiet for a while, from here on.
        if d.reply == Self.hushReply { quiet(d.about?.at ?? 0) }
        if d.replied?.naps == true { nap(d.about?.at ?? 0) }
        // What it started, as its line in HISTORY: in progress until
        // the device says how the reaction ended.
        let noticed: String? = d.ruled?.noticing.map { ": it noticed " + String($0.what.dropLast()).lowercasedFirst }
        let did = "\(pack.name) had \(Self.article(d.face)) \(d.face.replacingOccurrences(of: "_", with: " ")) moment (\(d.size.name))"
            + (d.pick.map { ", playing \(Self.article($0)) \($0)" }
                ?? d.replied?.did ?? d.ruled?.whim.map { ": on a whim, it \($0.did)" } ?? noticed ?? "")
        // The takes' ids in order, and the reply as it played, for the
        // tools to say what it did.
        let held: String = (d.asided != nil ? "" : d.sign.map { ", holding up a sign: \"\($0)\"" } ?? "")
            + (d.show == .drawer ? " and showing every agent" : "") + (d.offered ? ", and holding up the agent's words" : "")
        let spoke: String = (d.reaction.say?.text.map { ", and said \"\($0)\"" } ?? "") + thenInviting(d.reaction) + "."
        var facts: [String: JSONValue] = ["takes": .array(d.said.map { .string($0.id) })]
        // A skit that played, whether it spoke or not (`takes` says): what
        // your usual counts the skits since a remark by.
        if let skit = d.m.skit { facts["skit"] = .string(skit.skit.id) }
        // The line it wished for, and whether the voice has none like it:
        // what to record next.
        if let wish = d.wish, !d.said.isEmpty {
            facts["wish"] = .string(wish.name)
            if !d.asWished { facts["wish_missed"] = true }
        }
        if d.touchWord != nil, !d.said.isEmpty { facts[Self.touchWordFact] = true }
        if let about = d.about, MomentRule.playActs(about, facts: d.m.facts, mood: moodID(d.log)) { facts[Self.playedFact] = true }
        if d.routineSaid { facts[Self.routineSaidFact] = true }
        if d.finishing, d.size.name == "big", MomentRule.finish(d.m.facts) == .success { facts[Self.goldFact] = true }
        if d.ruled?.night == true { facts[Self.goodNightFact] = true }
        if d.ruled?.saysWave ?? true, d.reply == "bye" { facts[Self.wavedFact] = true }
        if let reply = d.reply { facts["reply"] = .string(reply) }
        if let sign = d.sign { facts["sign"] = .string(sign) }
        if let why = d.why { facts["reason"] = .string(why.reaction(face: d.face, name: pack.name)) }
        // An idle beat that showed counts against the cap, by its kind;
        // what the memory keeps of each kind's rest reads the rest.
        if let beat = d.beat, d.sign != nil { facts[IdleBeat.fact] = .string(beat.kind.rawValue) }
        // A whim counts against its own cap (`Whims.offered`).
        if let whim = d.ruled?.whim { facts[Whims.fact] = .string(whim.id) }
        if reaches(d) { facts[IdleBeat.reachFact] = true }
        // A working check-in's face alone: what a noticing needn't wait out.
        if Self.faceAlone(d.ruled, at: d.now) {
            facts[Self.checkInFaceFact] = true
        }
        // A noticing counts against its limits (`NoticingRules.played`), and
        // says the clip it played, which the line in HISTORY doesn't.
        if let n = d.ruled?.noticing {
            facts.merge(n.facts) { _, new in new }
            facts["clip"] = .string(n.clip)
            // In one voice it said nothing itself: its words, if any, are
            // the writer's line, which the speaking head counts instead.
            if d.writerWords { facts[NoticingRules.writerWordsFact] = true }
        }
        facts.merge(d.brings) { _, new in new }
        // A remark this Moment showed: what your usual counts the skits since by.
        if let remarked = d.remarked { facts[Normals.remarkFact] = .string(remarked) }
        // An aside it held up: what the counts read.
        if let asided = d.asided { facts["aside"] = .string(asided) }
        // The agent's words it held up instead.
        if d.offered {
            facts["offered_line"] = true
            facts["aside"] = d.thought.sign.map { .string($0) }
        }
        // An invite this Moment asked, or skipped for the misses: what the
        // ledger reads.
        facts.merge(invitedFacts) { _, new in new }
        return .started(did + held + spoke, pending, facts: facts)
    }
}
