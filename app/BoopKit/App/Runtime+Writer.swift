import Foundation
import MellowHarness

// The writer (`LineWriter`): which tool it thinks with, the page it reads, when
// it's woken and what its answer does. All on `home`.
extension Runtime {
    /// A line the writer wrote plays only this soon after its event: later,
    /// the moment has passed and the line is dropped. Past the wake's
    /// own wait (`ConversationWriter.waitSeconds`), so an answer in time is fresh.
    static let writerFreshMs: Int64 = 12_000
    /// The same for the answer to your words, which are owed one: past a new
    /// conversation's wait (`ConversationWriter.firstWaitSeconds`) and the
    /// making of its sound.
    static let writerWordsFreshMs: Int64 = 20_000
    static func writerFreshMs(_ e: Event) -> Int64 { e.type == .said ? writerWordsFreshMs : writerFreshMs }

    /// The agent tool Boop thinks with: this run's, else the setting's.
    var writerTool: WriterTool? { options.writer ?? settings.writer }

    /// The tools on this Mac, for Settings. None where this launch may not
    /// run one.
    var writerToolsFound: [WriterTool] {
        options.writerSession == nil ? [] : WriterTool.allCases.filter { !$0.executables().isEmpty }
    }

    /// Builds the writer for the tool chosen, or ends it with none: that tool
    /// in a conversation it keeps for the day, or this run's own writer
    /// (`Options.writerModel`). The pack needs the writer's instructions in
    /// its steering: with none, there's no writer.
    func useWriter() {
        lineWriter?.close()
        lineWriter = nil
        guard let page = rig.steering.files["writer/instructions"] else { return }
        let writer: any WriterModel, tool = options.writerModel == nil ? writerTool : nil
        if let other = options.writerModel {
            writer = other
        } else if let tool, let session = options.writerSession {
            let folder = options.stateDir.appendingPathComponent("mind")
            writer = ConversationWriter(id: tool.rawValue) { system in session(tool, system, folder) }
        } else { return }
        let soul = soul
        writerInstructions = WriterAnswer.instructions(page, name: name, voice: soul.voice, examples: soul.examples)
        writerPage = writerPages()
        lineWriter = LineWriter(tool: tool, writer: writer, note: options.log)
        options.log("writer: \(writer.id) writes")
        warmTakes()
        writerCheckedAt = nil
        writerTroubleShown = nil
        writerCheck(at: options.clock())
    }

    /// Asks every tool on this Mac whether it runs and you're signed in to
    /// it, for a screen that offers them (`Status.writerReady`): at launch, and
    /// whenever such a screen shows. A tool that can't say isn't in the answer.
    public func checkWriterTools() {
        home.async { [self] in
            guard let ask = options.writerReadiness, !writerToolsChecking else { return }
            let tools = writerToolsFound
            writerToolsChecking = true
            Task.detached { [weak self] in
                let ready = Dictionary(uniqueKeysWithValues: tools.compactMap { tool in ask(tool).map { (tool, $0) } })
                self?.home.async { [weak self] in
                    guard let self else { return }
                    writerToolsChecking = false
                    guard ready != writerReady else { return }
                    writerReady = ready
                    changed()
                }
            }
        }
    }

    /// While signed out, or the tool won't start, how often it's asked
    /// whether that's over.
    static let writerCheckMs: Int64 = 30_000

    /// Asks the tool whether it runs and you're signed in to it
    /// (`WriterTool.readiness`): as the writer starts, as its session first says
    /// it's neither, and then every `writerCheckMs` until it's both. The popover shows any new trouble, and
    /// its end. At each tick.
    func writerCheck(at now: Int64) {
        guard let lineWriter else { return }
        let trouble = lineWriter.status.error, fresh = trouble != writerTroubleShown
        if fresh {
            writerTroubleShown = trouble
            changed()
        }
        let out = trouble == .signedOut || trouble == .cantStart
        guard let ask = options.writerReadiness, let tool = lineWriter.tool, !writerChecking,
              writerCheckedAt.map({ out && (fresh || now - $0 >= Self.writerCheckMs) }) ?? true else { return }
        writerCheckedAt = now
        writerChecking = true
        Task.detached { [weak self] in
            let readiness = ask(tool)
            self?.home.async { [weak self] in
                guard let self else { return }
                writerChecking = false
                // Another tool was picked meanwhile: it's asked at the next tick.
                guard let writer = self.lineWriter, writer === lineWriter else { return }
                guard let readiness else { return }
                let before = writer.status
                writer.checked(readiness, at: options.clock())
                guard writer.status != before else { return }
                options.log("writer: \(tool.rawValue) is \(readiness)")
                writerTroubleShown = writer.status.error
                changed()
            }
        }
    }

    /// What makes the writer's pages: the same builder the decisions' come
    /// from, with what only the writer may read. On `home`.
    func writerPages() -> PageBuilder {
        var pages = pageBuilder()
        do {
            var words = try pageWords()
            words.name = name
            words.personality = { [weak self] in self?.briefPersonality ?? "" }
            let dawn = words.dawn
            words.dawn = { [weak self] in max(dawn($0), self?.writerSince ?? 0) }
            words.agentTalk = { [weak self] seq in self?.writerTalk[seq] }
            words.callsThem = { [weak self] log in
                guard let self, let title = soul.calls?.title else { return nil }
                let rests = log.recent(within: Feelings.Speaking.windowMs).reversed().lazy.compactMap(PageBuilder.wrote)
                    .prefix(Self.writerCallsRest).contains { $0.localizedCaseInsensitiveContains(title) }
                return WriterAnswer.called(title, name: name, rests: rests)
            }
            words.doing = { [weak self] in self?.writerDoing(at: $0) }
            words.looks = { [weak self] in
                self.map { "\($0.name)'s gel is \(BuddyColor.of($0.core.config.color).name.lowercased())." }
            }
            words.memory = { [weak self] in
                guard let self else { return PageFields.Memory() }
                let today = options.time.boopDay(options.wallClock()), days = (remembers?.digests ?? []).filter(\.active).suffix(3)
                return PageFields.Memory(knows: writerKnows(today),
                                         lately: days.map(LiveLines.lately) + [days.last.flatMap(LiveLines.lastSaid)].compactMap { $0 },
                                         moods: remembers?.moods(before: today) ?? [])
            }
            pages.words = words
        } catch { options.log("steering: \(error)") }
        return pages
    }

    /// How many lines the name Boop calls you by (`Soul.calls`) rests for.
    static let writerCallsRest = 4

    /// What Boop is doing at `now`, for the writer: asked, it answers that,
    /// not what it last heard of.
    func writerDoing(at now: Int64) -> String {
        let desks = core.crew(at: now), working = desks.rows.filter { $0.status == .working }
        guard let key = core.watched(at: now), working.contains(where: { $0.id == desks.watched }),
              let who = view.who(about: key, harness.log.view(now: now)) else {
            return core.dozes(at: now) ? "\(name) was asleep a moment ago; no agent is working." : "\(name) is awake at its desk; no agent is working."
        }
        let log = harness.log.view(now: now), others = working.filter { $0.id != desks.watched }
        let named = others.prefix(2).compactMap { row in
            core.rows.first { $0.value == row.id }.flatMap { view.who(about: $0.key, log) }.map { "\($0.agent) on \"\($0.thread)\"" }
        }
        let more = others.count > named.count ? ["\(others.count - named.count) more"] : []
        return "\(name) is watching \(who.agent) work on \"\(who.thread)\"" + (named + more).map { ", and " + $0 }.joined() + "."
    }

    /// What the writer reads for `wish`, a line about `e`, at `now`.
    func writerPrompt(_ e: Event, _ wish: PageFields.Wish, at now: Int64) -> Prompt {
        let log = harness.log.view(now: now)
        return Prompt(system: writerInstructions, page: (writerPage ?? writerPages()).page(for: e, log, wish: wish))
    }

    /// Whether an answer from `asked` still counts: the writer it came from
    /// is the one Boop has now. A new soul, a new tool or the writer turned
    /// off ends the old session (`useWriter`), and its line on the way is
    /// dropped, in the voice it no longer has.
    func writerAsked(_ asked: LineWriter) -> Bool {
        guard lineWriter === asked else {
            options.log("writer: its answer came from the session before, so it's dropped")
            return false
        }
        return true
    }

    /// What the turn was about, kept by the event whose row tells of it
    /// (`writerTalk`, the page's AGENT TALK): a prompt's reading has its gist;
    /// a turn's end has the turn, at the reading of its last message, or at
    /// the end itself with no message to read; and a push going out or a
    /// check passing again mid-turn has it so far. At a moment worth words (`WriterAnswer.moment`)
    /// it's the whole turn, so the line can say what was built or what went
    /// wrong; at a routine one its card and its last words.
    func writerRow(_ e: Event, _ line: Line) {
        guard lineWriter != nil, !e.fromHarness else { return }
        let key = e.session ?? ""
        var talk: PageFields.AgentTalk?
        if let type = e.type, let gist = writerGists.removeValue(forKey: Self.writerGistKey(type, session: e.session)) {
            talk = PageFields.AgentTalk(youAsked: gist)
        }
        if MomentOutput.pushed(e) || RulesDecision.reading(e, facts: line.facts).slot == .checkFixed {
            talk = writerTurns[key]?.whole()
        } else if e.type == .lastMessage || (e.type == .turn && e.phase == .end && e[PromptIntake.readingFollows]?.bool != true),
                  let turn = writerTurns.removeValue(forKey: key) {
            talk = WriterAnswer.moment(e, facts: line.facts, name: name) != nil ? turn.whole() : turn.routine()
        }
        guard let talk else { return }
        writerTalk[e.seq] = talk
        // The oldest goes: a page has room for no more.
        if writerTalk.count > Page.rowsMost, let oldest = writerTalk.keys.min() { writerTalk[oldest] = nil }
    }

    /// A card an agent handed Boop, as its event keeps it: a status is a
    /// step of its turn, and a result its headline, for what the writer is told
    /// at the turn's end; and the result's `recap`, which no event keeps.
    func writerCard(_ e: Event, recap: String?) {
        guard lineWriter != nil, e.type == .card, let text = e["text"]?.string else { return }
        var turn = writerTurns[e.session ?? ""] ?? TurnDigest()
        if e.phase == .start { turn.card(status: text) } else { turn.card(result: text, detail: e["detail"]?.string, recap: recap) }
        writerKeep(turn, session: e.session)
    }

    /// Keeps a running turn's digest. A session that never ends its turn
    /// leaves one behind, so past `writerTurnsMost` they all go: a digest
    /// lost costs a line some detail, no more.
    static let writerTurnsMost = 64
    func writerKeep(_ turn: TurnDigest, session: String?) {
        if writerTurns.count >= Self.writerTurnsMost, writerTurns[session ?? ""] == nil { writerTurns.removeAll() }
        writerTurns[session ?? ""] = turn
    }

    /// The kind of moment `e` is for words (`Feelings.Speaking.Kind`), as
    /// the writer is woken for it: what the rules left to the writer that is
    /// no kind of its own (your lock's bye, another buddy's wave, a
    /// prompt) is routine if they say so, else important; and with the
    /// line only shown, your hand gets a sentence on the sign as a musing
    /// does, not a reflex, since no sound answers it.
    func writerKind(_ e: Event, facts: [String: JSONValue], left: MomentOutput.Withheld?) -> Feelings.Speaking.Kind {
        // A noticing's or an alert's kind is the rules' (`Withheld.kind`).
        if let kind = left?.kind { return kind }
        // A palm held up asks for something: always with words.
        if left?.highFive == true { return .always }
        let kind = Feelings.Speaking.kind(e, facts: facts, name: name)
        if kind == .never, let left { return left.routine ? .routine : .always }
        if kind == .touch, !oneVoice { return .muse }
        return kind
    }

    /// Whether a moment of `kind` gets words now, the speaking head's
    /// answer (`RulesDecision.speaks`): nil for a moment that always does (a
    /// high five's payoff). Over a request that needs you nothing is said,
    /// whatever the head answers: that screen holds the board, the core's
    /// rule, so no line could play. Only what you say to Boop is still
    /// answered (`about`): its sign goes under the request, which stays up.
    func writerSpeaks(_ kind: Feelings.Speaking.Kind?, about e: Event? = nil, at now: Int64) -> Bool {
        writerSpeaks(kind, answering: e?.type == .said, log: harness.log.view(now: now))
    }

    /// The same, read off `log`, at its time.
    func writerSpeaks(_ kind: Feelings.Speaking.Kind?, answering: Bool = false, log: LogView) -> Bool {
        guard answering || !core.needsYouShowing else { return false }
        guard let kind else { return true }
        let answer = rules?.speaks(log, kind: kind).choice ?? Feelings.Speaking.answer(kind, said: Feelings.Speaking.said(log), now: log.now).choice
        return answer != .quiet
    }

    /// One voice: exactly while the writer can speak out loud for Boop, a
    /// writer chosen, not resting (`LineWriter.resting`) and its line said
    /// aloud (`writerAloud`), in either tier: the tier picks only what says
    /// the line (`speaksLive`). Then every word and sound of Boop's own voice
    /// is the writer's: the rules still decide and play at once all that
    /// isn't words (face, mood, move, size, XP, the needs-you alert and
    /// its sounds, the jam), with no take and no words of Boop's on the
    /// sign (`MomentOutput.oneVoice`), and wake the writer where they would
    /// have spoken (`writerVoiced`). Off, the rules speak as they always did.
    var oneVoice: Bool {
        guard let lineWriter, writerAloud else { return false }
        return !lineWriter.resting(at: options.clock())
    }

    /// A touch in one voice: a reflex, which a few words answer at most.
    func writerReflex(_ e: Event) -> Bool { Touch(e) != nil && oneVoice }

    /// Whether a line of the writer's is said out loud now: wherever it can
    /// be heard, so with the volume up. Out loud is the usual way, since a
    /// sign alone is easy to miss. What says it is the tier's: Lively's
    /// speech (`speaksLive`), or the recorded takes (`NearestRecording`). The
    /// writer is asked the same either way. Muted, the line only shows, and
    /// the writer is asked for one that fits the sign.
    var writerAloud: Bool { core.config.volume > 0 }

    /// The same for a line about `e`: as with the rules' own words, a thread's
    /// news while the Mac is locked is shown, never said (`MomentOutput.unheard`).
    func writerAloud(about e: Event) -> Bool {
        writerAloud && !(core.screenLocked && MomentOutput.fromAnAgent(e, harness.line(e.seq)?.facts ?? [:]))
    }

    /// Whether the writer answers when you ask what is going on
    /// (`MomentOutput.statusWriters`): in Lively, while it can.
    var statusWriters: Bool {
        guard tier == .lively, let lineWriter else { return false }
        return !lineWriter.resting(at: options.clock())
    }

    /// You asked what is going on (or said anything, with the Mac at volume
    /// 0: `Withheld.reserve`), and the answer is the writer's: owed as an
    /// alert's line is, so with none by `writerRemindMs` the status card shows
    /// after all, and a later line is dropped. One answer, and never silence.
    /// The pack's line for something Boop noticed is owed the same way
    /// (`Withheld.reserve`), but doesn't `last`.
    func writerStatus(_ e: Event, _ answer: StatusReply.Answer, takes: [Recording], lasts: Bool = true) {
        if writerAlertOwed?.fellBack == false { writerAlertFallBack("you asked something") }
        let seq = e.seq, key = writerKey(e)
        writerAlertOwed = (seq, options.clock(), { [weak self] in
            self?.home.async { [weak self] in
                guard let self, lasts || !writerMomentOver(e) else { return }
                run(core.ruleSays(takes, sign: answer.sign, show: answer.show, reply: writerReplies(e), for: seq, about: key, at: options.clock()))
            }
        }, {}, false)
    }

    /// Whether the lines about the front agent's work are the writer's: in one
    /// voice, where live speech says them. Said with the recorded takes, the
    /// recorded work lines go on (`Runtime.workLine`): they
    /// name the kind of work, which no nearer take would.
    var workLinesWriters: Bool { oneVoice && speaksLive }

    /// The front agent and the kind of work it does (`Core.workKind`), while
    /// it works and the work sounds may play (`Core.allowsWorkSounds`).
    func writerWork(at now: Int64) -> (key: String, kind: String)? {
        let desks = core.crew(at: now)
        guard core.allowsWorkSounds(for: desks, talk: talk, at: now), let key = core.watched(at: now),
              let row = desks.rows.first(where: { $0.id == desks.watched }), row.status == .working,
              !row.workKind.isEmpty, row.workKind != "chat" else { return nil }
        return (key, row.workKind)
    }

    /// The work line a working check-in leaves to the writer, as its wake
    /// says it (`WriterAnswer.work`): the kind of work alone, as the recorded
    /// lines go by. None while the last still rests, nor early in a turn.
    /// Whether it gets words is the speaking head's.
    func writerWorkLine(_ log: LogView) -> String? {
        guard workLinesWriters, let work = writerWork(at: log.now),
              Feelings.Speaking.mayKeepCompany(Feelings.Speaking.said(log), began: core.sessions[work.key]?.turn.startedAt, now: log.now), let who = view.who(about: work.key, log) else { return nil }
        writerWorkKey = work.key
        return WriterAnswer.work(work.kind, agent: who.agent, thread: who.thread)
    }

    /// Compares lines by meaning (`RecordingMatch`): this run's vectors, else
    /// the Mac's own, else none. A launch makes it off `home`
    /// (`makeRecordingMatch`); wanted sooner, it's made here.
    var recordingMatch: RecordingMatch? {
        if let made = takeMatchMade { return made }
        let made = (options.lineVectors ?? { AppleVectors() })().map(RecordingMatch.init)
        takeMatchMade = .some(made)
        return made
    }

    /// Makes `recordingMatch` with nothing waiting for it, and reads what
    /// every label says of when it fits.
    func makeRecordingMatch() {
        let vectors = options.lineVectors ?? { AppleVectors() }, pack = core.config.pack
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let made = vectors().map(RecordingMatch.init), sayWhens = made == nil ? [] : LabelledRecording.sayWhens(pack)
            self?.home.async { [weak self] in
                guard let self else { return }
                if takeMatchMade == nil { takeMatchMade = .some(made) }
                recordingMatch?.warm(sayWhens)
                if lineWriter != nil { warmTakes() }
            }
        }
    }

    /// Reads every take's words, once, before the writer's first line looks
    /// for the nearest.
    private func warmTakes() {
        guard !takesWarmed, let match = takeMatchMade ?? nil else { return }
        takesWarmed = true
        match.warm(Recording.all(in: core.config.pack).filter { $0.kind == .word || $0.kind == .phrase }.map(\.text))
    }

    /// The writer's `face` for its line about `e`, held to the lasting mood as
    /// the rules' faces are (`RulesDecision.colour`): never a bright one in a
    /// low mood, but a win's grudging one.
    func writerFace(_ face: String?, about e: Event, at now: Int64) -> String? {
        guard let face else { return nil }
        let log = harness.log.view(now: now)
        let slot = e.type == .invite ? nil : RulesDecision.read(e, facts: harness.line(e.seq)?.facts ?? [:]).slot
        return RulesDecision.colour([face], mood: MoodOutput.value(rig.mood, log, pack: core.config.pack), level: MoodOutput.level(rig.mood, log),
                                 slot: slot).first
    }

    /// The recordings that may go with a line about `e`, as the rules'
    /// wish and the mood have it now: what the writer picks from and what is
    /// looked through for its answer (`NearestRecording`).
    private func writerWish(_ e: Event, face: String?, at now: Int64) -> Wish {
        let log = harness.log.view(now: now)
        var wish = withheld(for: e)?.wish
        // A high five given: the payoff.
        if e.type == .invite, let end = Moment.Invite.End(rawValue: e.specificType), end == .answered || end == .late {
            wish = MomentOutput.wish(for: .highfive)
        }
        let mood = MoodOutput.value(rig.mood, log, pack: core.config.pack)
        var it = wish ?? Wish(purpose: .report, length: .short, facts: [], face: mood)
        it.face = face ?? MoodOutput.face(rig.mood, log, pack: core.config.pack)
        it.mood = mood
        return it
    }

    /// The recordings the writer is shown for its line about `e`.
    private func writerOffers(_ e: Event, at now: Int64) -> [String] {
        var rng = SplitMix64(seed: UInt64(truncatingIfNeeded: e.seq) &* 37 &+ UInt64(truncatingIfNeeded: now))
        return NearestRecording.offer(writerWish(e, face: nil, at: now), words: e.type == .said, lately: writerSaidLately,
                                      in: core.config.pack, rng: &rng)
    }

    /// What is heard with the writer's `line` about `e` where no live speech
    /// says it, in `face`: a recording that means it, else a little sound
    /// (`NearestRecording`).
    private func writerTakes(_ line: String, _ reply: WriterAnswer.Reply, face: String?, about e: Event, at now: Int64) -> NearestRecording.Pick {
        warmTakes()
        let wish = writerWish(e, face: face, at: now)
        var rng = SplitMix64(seed: UInt64(truncatingIfNeeded: e.seq) &* 31 &+ UInt64(truncatingIfNeeded: now))
        let sad = reply.heard == .sadNews || reply.heard == .frustrated || wish.facts.contains(.personSad)
        let pick = NearestRecording.pick(line: line, sign: reply.sign, wish: wish, words: e.type == .said, heard: reply.heard, gentle: sad, title: soul.calls,
                                         lately: writerSaidLately, match: recordingMatch, in: core.config.pack, rng: &rng)
        writerSaidLately.say(pick.takes)
        return pick
    }

    /// What a hook's text was about, for the writer alone: your prompt, or
    /// the agent's last message, with anything shaped like a secret taken
    /// out before it's cut, so no half of one gets past, and no code
    /// (`TurnDigest.clean`). It goes to the writer's session, which is your
    /// own agent tool, and nowhere else: never to the transcript, the brain
    /// or the memory. Your prompt starts its turn's digest, and its gist
    /// waits for its reading's line, the row it belongs to, as the last
    /// message's digest does (`writerRow`).
    func writerHeardText(_ text: PromptIntake.Text, session: String?) {
        guard lineWriter != nil else { return }
        switch text {
        case .prompt(let prompt):
            var turn = TurnDigest()
            turn.asked = prompt
            writerKeep(turn, session: session)
            writerGists[Self.writerGistKey(.prompt, session: session)] = TurnDigest.clean(prompt, most: TurnDigest.gist)
        case .message(let message):
            var turn = writerTurns[session ?? ""] ?? TurnDigest()
            turn.lastWords = message
            writerKeep(turn, session: session)
        }
    }

    static func writerGistKey(_ kind: Event.Kind, session: String?) -> String { "\(kind.rawValue) \(session ?? "")" }

    /// After a pass, the writer is woken if the event is worth words
    /// (`WriterAnswer.moment`).
    func writerPassed(_ pass: Harness.Pass) {
        guard lineWriter != nil, let e = pass.event, pass.dropped == nil else { return }
        let did = pass.outputs.first { $0.name == MomentOutput.outputName && $0.result.ok }
        let facts = harness.line(e.seq)?.facts ?? [:]
        // The rules left this pass's words to the writer (`writerVoiced`).
        let left = writerLeft?.about.seq == e.seq ? writerLeft : nil
        if left != nil { writerLeft = nil }
        // A noticing played has said Boop's piece, and its did is in the
        // transcript now, after the pass's answer was made: the head is
        // asked again, so it counts the noticing as said (`Speaking.said`).
        // In one voice its words are the writer's (`left`): it played only
        // with words to come (`NoticingRules.Now.words`).
        let noticed = did?.result.facts[NoticingRules.fact] != nil
        writerConsider(e, facts: facts, left: left, answered: noticed ? nil : pass.answers[Feelings.Speaking.questionKey]?.choice)
    }

    /// The rules left a moment's words to the writer, in one voice
    /// (`MomentOutput.toWriter`). A pass's moment is woken for as its pass
    /// ends (`writerPassed`); one the rules made whole, with
    /// no pass (your lock's bye, another buddy's wave, a working
    /// check-in's beat), on the next turn of `home`.
    func writerVoiced(_ left: MomentOutput.Withheld) {
        writerLeft = left
        writerHas = left
        home.async { [weak self] in
            guard let self, writerLeft == left else { return }
            writerLeft = nil
            writerConsider(left.about, facts: harness.line(left.about.seq)?.facts ?? [:], left: left)
        }
    }

    /// What the rules last left to the writer, if it was `e`'s.
    func withheld(for e: Event) -> MomentOutput.Withheld? { writerHas?.about.seq == e.seq ? writerHas : nil }

    /// The writer has said, or let go by, what the moment brought up.
    private func writerBrought(_ e: Event, keeping: (String) -> Bool = { _ in true }, at now: Int64) {
        guard let brought = withheld(for: e)?.brings, !brought.isEmpty else { return }
        writerHas?.brings = [:]
        remembers?.keepBrought(brought.filter { keeping($0.key) }, at: now)
    }

    /// Whether `e` wakes the writer, and if so, queues it: at what is
    /// important or unusual (`WriterAnswer.moment`), and in one voice wherever
    /// the rules left their words to it (`left`, `WriterAnswer.voiced`), when
    /// the speaking head gives the moment words (`Feelings.Speaking`):
    /// `answered`, the brain's answer to the pass's question, where the
    /// pass asked it of this very kind of moment; else the head's, asked
    /// now. Your words to Boop always wake it, to be read.
    func writerConsider(_ e: Event, facts: [String: JSONValue], left: MomentOutput.Withheld?, answered: String? = nil) {
        guard let lineWriter else { return }
        // A push and the finish right after it are said once, and not at
        // each push: the rules keep that, and left no words here.
        if oneVoice, left == nil, MomentOutput.pushed(e) || facts["reacted_to_push"]?.bool == true { return }
        // What Boop noticed, or your alert, is the moment, even at a check-in;
        // so is a notice or a note it remembers, at a quiet one.
        // A finish it has had its line about is old: then it muses.
        let bringsUp = e.type == .checkIn && !MomentOutput.isWorkingCheckIn(e)
            ? left?.context.flatMap { writerTold(left?.brings["notice_key"]?.string) ? nil : WriterAnswer.bringsUp($0) } : nil
        var found = (left?.noticed ?? bringsUp).map { (moment: $0, words: false) } ?? WriterAnswer.moment(e, facts: facts, name: name) ?? left.map { left in
            (moment: WriterAnswer.voiced(e, facts: facts, name: name, routine: left.routine) + (left.context.map { ". " + $0 } ?? ""), words: false)
        }
        // A high five asked: the writer words the ask, whatever woke it.
        if left?.highFive == true, let f = found { found = (f.moment + ". " + WriterAnswer.highFiveAsk(name: name), f.words) }
        guard var (moment, words) = found else { return }
        let now = options.clock()
        if let status = left?.status {
            moment += ". " + WriterAnswer.status(status.sign)
            writerStatus(e, status, takes: left?.takes ?? [])
        } else if let own = left?.reserve {
            // What it noticed by itself is no answer: past once something newer plays.
            writerStatus(e, StatusReply.Answer(sign: own), takes: [], lasts: e.type == .said || left?.kind == .always)
        }
        if let step = MoodOutput.eased(rig.mood, harness.log.view(now: now), at: e, cues: RulesDecision.read(e, facts: facts).cues, pack: core.config.pack) {
            moment += ". " + WriterAnswer.eased(step, name: name)
        }
        if let run = WriterAnswer.run(e, facts: facts, mood: MoodOutput.value(rig.mood, harness.log.view(now: now)), name: name) { moment += ". " + run }
        if e.type == .presence, facts[TranscriptView.firstTodayFact] != nil { moment += ". " + WriterAnswer.hello(about: writerNews(e, facts: facts), name: name) }
        if let who = writerAnother(e, facts: facts, at: now) { moment += ". " + WriterAnswer.another(agent: who.agent, thread: who.thread) }
        if e.seq == lastSaid { talkWait?.face = left?.wish?.face }
        let kind = writerKind(e, facts: facts, left: left)
        // The pass's answer stands where the pass asked of this kind; a
        // kind the runtime alone knows (`writerKind`) is asked now.
        let asked = kind == Feelings.Speaking.kind(e, facts: facts, name: name) ? answered.flatMap(Feelings.Speaking.Choice.init(rawValue:)) : nil
        let speaks = (e.type == .said || !core.needsYouShowing) && (asked.map { $0 != .quiet } ?? writerSpeaks(kind, about: e, at: now))
        // No words for it, and none of yours to read.
        guard speaks || words else { return }
        if e.type == .checkIn {
            // A musing is never due: with no room for it now, there's none.
            // Asleep it muses about nothing, but what the rules held up.
            guard lineWriter.held(at: now) == nil, left != nil || !core.dozes(at: now) else { return }
            return writerWake(e, moment: moment, words: false, kind: kind, at: now)
        }
        guard writerMayWait(words: words, kind: kind) else { return }
        writerWaiting = (e, moment, words, now, kind)
        writerTryWaiting(at: now)
    }

    /// Whether the writer has had a line about how the turn ended that the
    /// notice kept under `key` is of (`Notices.Notice.key`).
    func writerTold(_ key: String?) -> Bool {
        guard let key else { return false }
        let last = harness.log.events.last { e in
            guard PageBuilder.wrote(e) != nil, let about = e.about, let facts = harness.line(about)?.facts, facts["outcome"] != nil,
                  let end = harness.log.event(about) else { return false }
            return TranscriptView.about(end, facts: facts).map { "\(Notices.Kind.waiting.rawValue):\($0)" } == key
        }
        // A turn since then is news again.
        guard let told = last?.about, let session = harness.log.event(told)?.session else { return false }
        return !harness.log.events.reversed().prefix { $0.seq > told }.contains { $0.type == .prompt && $0.session == session }
    }

    /// What there is to bring up as you come back at `e` for the first time
    /// today: a big day you spoke of, else what an agent finished meanwhile,
    /// else the last time.
    func writerNews(_ e: Event, facts: [String: JSONValue]) -> String? {
        let today = options.time.boopDay(options.wallClock()), days = (remembers?.digests ?? []).filter(\.active)
        if let note = LiveLines.near(writerKnows(today), last: days.last?.day, today: today) {
            return "\(note.hasSuffix(".") ? String(note.dropLast()) : note), and it is \(options.time.clock(options.wallClock())) now"
        }
        let left = e.at - (facts["away_ms"]?.int ?? 0)
        let done = harness.log.events.last { $0.type == .turn && $0.phase == .end && $0.at >= left && $0.seq < e.seq }
        if let done, let key = TranscriptView.about(done, facts: harness.line(done.seq)?.facts ?? [:]),
           let who = view.who(about: key, harness.log.view(now: options.clock())) {
            return "\(who.agent) finished \"\(who.thread)\", which they haven't seen: say what came of it, or what is still wrong, not that it finished"
        }
        return days.last.flatMap { LiveLines.lastSaid($0) ?? LiveLines.lastWork($0) }
    }

    /// The notes it kept of you, with the newest that no dream has read, each day in them told from `today`.
    private func writerKnows(_ today: String) -> [String] {
        (memory.written().notes.map(\.text) + memory.undreamt(before: today)).map { LocalTime.dated($0, today: today) }
    }

    /// The agent and thread whose finish or check `e` is, when that isn't
    /// the front agent's: the writer is told, so its line credits the right one.
    func writerAnother(_ e: Event, facts: [String: JSONValue], at now: Int64) -> (agent: String, thread: String)? {
        guard facts["outcome"] != nil || MomentOutput.workStream(e, slot: RulesDecision.read(e, facts: facts).slot),
              let key = TranscriptView.about(e, facts: facts), let front = core.front(at: e.seq) ?? core.watched(at: now), front != key
        else { return nil }
        return view.who(about: key, harness.log.view(now: now)).map { ($0.agent, $0.thread) }
    }

    /// How long a reminder waits for the writer's line before its recorded
    /// nudge plays instead. A warm answer takes 3 to 7 s; the next round
    /// is 26 s or more away, so a late line never meets the next ring.
    static let writerRemindMs: Int64 = 8000

    /// One voice: a reminder of a request that waits on you (`Core.Reminder`).
    /// The ring and the needs-you screen played at once, the rules'; the
    /// writer is woken now for the round's line, past the gap between wakes
    /// and past the rule that keeps Boop quiet while something needs you,
    /// since this line is about it. With no wake possible (an answer on its
    /// way), no answer, or no line, the recorded nudge plays at once; with
    /// none by `writerRemindMs`, it plays then, and the line, if it comes
    /// later, is dropped: one voice, and never silence.
    func writerRemind(_ r: Core.Reminder) {
        // The Mac window's check-in while the round's own line is still on
        // its way: that line is the one Boop says.
        if r.patient, writerReminder?.request == r.request { return }
        if let old = writerReminder {
            writerReminder = nil
            run(core.reminded(old, line: nil, at: options.clock()))
        }
        // Said with the recorded takes, the round's nudge is the line, at
        // once: it says who needs what, which no nearer take would.
        guard let lineWriter, speaksLive else { return run(core.reminded(r, line: nil, at: options.clock())) }
        writerReminder = r
        let asked = lineWriter
        let now = options.clock()
        guard let about = harness.log.event(r.ref) ?? harness.log.events.last else { return writerRemindLate(at: now + Self.writerRemindMs) }
        let wish = WriterAnswer.wish(WriterAnswer.reminder(r), words: false, maySpeak: true, aloud: writerAloud)
        lineWriter.wake(at: now, writerPrompt(about, wish, at: now)) { [weak self] reply in
            self?.home.async { [weak self] in
                guard let self else { return }
                // From the session before, the recorded nudge plays in time (`writerRemindLate`).
                guard writerAsked(asked) else { return }
                writerReminded(reply, r)
                writerTryWaiting(at: options.clock())
            }
        }
    }

    /// The writer's answer to a reminder: its line plays if the reminder
    /// still waits on it; no line plays the recorded nudge now; after the
    /// fallback played, the line is dropped.
    func writerReminded(_ reply: WriterAnswer.Reply?, _ r: Core.Reminder) {
        if let note = reply?.note { noted(note, by: "mind", at: options.clock()) }
        writerReminded(reply?.say, r)
    }

    /// Its line gets its sound first (`voiced`), with the request on the
    /// screen meanwhile; with none, the recorded nudge says it.
    private func writerReminded(_ line: String?, _ r: Core.Reminder, voiced: LiveSpeaker.Answer? = nil) {
        let now = options.clock()
        guard writerReminder == r else { return options.log("writer: its reminder came after the recorded one, so it's dropped") }
        if let line, voiced == nil {
            return player.voice(SpokenLine(words: line, feeling: ""), over: true, until: now) { [weak self] in
                self?.writerReminded(line, r, voiced: $0)
            }
        }
        writerReminder = nil
        let sound = voiced?.sound
        let line = sound == nil ? nil : line
        let effects = core.reminded(r, line: line, sound: sound, at: now)
        guard !effects.isEmpty else { return }
        if let line { writerSaid = (line, now) }
        options.log(line == nil ? "writer: no reminder line, the recorded one plays" : "writer: says a reminder")
        run(effects)
    }

    /// A reminder whose line hasn't come by `writerRemindMs`: its recorded
    /// nudge plays now. At each tick.
    func writerRemindLate(at now: Int64) {
        guard let r = writerReminder, now - r.at >= Self.writerRemindMs else { return }
        writerReminder = nil
        options.log("writer: no reminder line in time, the recorded one plays")
        run(core.reminded(r, line: nil, at: now))
    }

    /// One voice: a high five Boop asked for (the palm, asked, not
    /// offered) has ended, as the board says: the writer is woken for the
    /// payoff, or for what it makes of the hand that never came
    /// (`WriterAnswer.highFive`). With the writer off the board plays the
    /// payoff's recorded word itself, as always.
    func writerInviteEnded(_ e: Event) {
        guard oneVoice, e.type == .invite, e["pose"]?.string == Skit.Invite.Pose.palm.rawValue, e[InviteLedger.offerFact]?.bool != true,
              let end = Moment.Invite.End(rawValue: e.specificType), let moment = WriterAnswer.highFive(end, name: name) else { return }
        guard writerMayWait(words: false, kind: nil) else { return }
        let now = options.clock()
        writerWaiting = (e, moment, false, now, nil)
        writerTryWaiting(at: now)
    }

    /// Whether a moment (your `words`, of `kind`, nil for one that always
    /// gets words) may take the place of the one waiting (`writerWaiting`):
    /// your words waiting give way to nothing but your words, and what is
    /// important waiting to nothing less.
    func writerMayWait(words: Bool, kind: Feelings.Speaking.Kind?) -> Bool {
        guard let w = writerWaiting else { return true }
        if w.words { return words }
        let important = { (k: Feelings.Speaking.Kind?) in k == nil || k == .always }
        return words || !important(w.kind) || important(kind)
    }

    /// The moment waiting (`writerWaiting`), woken for now if the writer may
    /// be: at once, at each tick, and as an answer comes. A moment that
    /// comes while an answer is on its way, or just after a wake, waits
    /// those few seconds instead of being lost (a third failed turn right
    /// after a third failed check), the newest only; one that waits past
    /// `writerFreshMs` has passed, and one the writer rests from is dropped,
    /// but for your words: they're told so (`writerLost`).
    func writerTryWaiting(at now: Int64) {
        guard let lineWriter, let w = writerWaiting else { return }
        let why = now - w.at > Self.writerFreshMs(w.e) ? "the moment has passed" : lineWriter.held(at: now)
        if let why, LineWriter.soon.contains(why) { return }
        writerWaiting = nil
        // What was said while it waited may have taken its words: a
        // second poke behind the first's answer.
        if why == nil, !w.words, !writerSpeaks(w.kind, about: w.e, at: now) {
            // The head turned quiet for your alert: no words, no take.
            if writerAlertOwed?.seq == w.e.seq { writerAlertSettled() }
            return
        }
        if why == nil { writerWake(w.e, moment: w.moment, words: w.words, kind: w.kind, at: now) }
        else if w.words, writerAlertOwed?.seq != w.e.seq { writerLost(w.e, kind: w.kind, at: now) }
    }

    /// Wakes the writer at `now` for `e`, a moment of `kind`: whether it gets
    /// words (`writerSpeaks`), and the kind of line the decisions picked.
    private func writerWake(_ e: Event, moment: String, words: Bool, kind: Feelings.Speaking.Kind?, at now: Int64) {
        guard let lineWriter else { return }
        // What your words ask for is the writer's to read: the rules' guess
        // from key words ("unsure") had it shrug at what it knew.
        let picked = e.type == .said ? nil : withheld(for: e)?.wish
        let wish = WriterAnswer.wish(moment, kind: picked.map { ($0.purpose, $0.length) }, words: words, maySpeak: writerSpeaks(kind, about: e, at: now),
                                 aloud: writerAloud(about: e), recorded: !speaksLive, takes: speaksLive ? [] : writerOffers(e, at: now))
        writerAsking = e.seq
        lineWriter.wake(at: now, writerPrompt(e, wish, at: now)) { [weak self, lineWriter] reply in
            self?.home.async { [weak self] in
                guard let self else { return }
                writerAsking = nil
                if let reply, writerAsked(lineWriter) { writerAnswered(reply, about: e, words: words, kind: kind, askedAt: now) }
                else if writerAlertOwed?.seq == e.seq { writerAlertFallBack("no answer") }
                else if reply == nil, words { writerWordsUnanswered(e, moment: moment, kind: kind) }
                else if reply == nil { writerUnanswered(e, kind: kind, askedAt: now) }
                writerTryWaiting(at: options.clock())
                talkSettled(at: options.clock())
            }
        }
    }

    /// Whether `line`, the answer to your words `e`, names an agent
    /// whose request you answered meanwhile: it would send you to do what is
    /// done.
    func writerRequestOver(_ e: Event, _ line: String) -> Bool {
        guard e.type == .said else { return false }
        let line = line.lowercased()
        return harness.log.events.reversed().prefix { $0.seq > e.seq }.contains { r in
            r.type == .needsYou && r.phase == .end && r["agent"]?.string.map { line.contains($0.lowercased()) } == true
        }
    }

    /// The Moment a line about `e` belongs to, as its late thought.
    func writerKey(_ e: Event) -> Int { TranscriptView.key(e, harness.log.view(now: options.clock())) }

    /// The reply a Moment about `e` is, where it answers your words: the
    /// board shows it over a request that waits on you, too.
    func writerReplies(_ e: Event) -> String? { e.type == .said ? MomentOutput.answerReply : nil }

    /// The writer had no answer for your words `e` (none in time, or
    /// trouble): it's asked once more, in the new conversation that opens
    /// (`ConversationWriter`), and then Boop says it has none. Words you've
    /// said since take its place.
    private func writerWordsUnanswered(_ e: Event, moment: String, kind: Feelings.Speaking.Kind?) {
        let now = options.clock()
        guard !writerMomentOver(e) else { return }
        if writerAskedAgain != e.seq, let lineWriter, lineWriter.held(at: now) == nil, writerSpeaks(kind, about: e, at: now) {
            writerAskedAgain = e.seq
            options.log("writer: no answer to your words, so it's asked once more")
            return writerWake(e, moment: moment, words: true, kind: kind, at: now)
        }
        writerLost(e, kind: kind, at: now)
    }

    /// Your words `e` get no answer of the writer's: Boop says so on the
    /// sign, in the pack's words (`Signs.lost`) and the rules' face for them, with no take. A recorded
    /// "Unsure" would read as its answer. A pack with no such line has only
    /// the rules' take.
    private func writerLost(_ e: Event, kind: Feelings.Speaking.Kind?, at now: Int64) {
        guard !writerMomentOver(e) else { return }
        guard let line = Signs.lost(rig.steering.signs) else { return writerUnanswered(e, kind: kind, askedAt: now) }
        guard writerSpeaks(kind, about: e, at: now) else { return }
        writerHas = nil
        let effects = core.ruleSays([], face: writerFace(talkWait?.face, about: e, at: now), sign: line, low: true, reply: writerReplies(e), for: e.seq, about: writerKey(e), at: now)
        guard !effects.isEmpty else { return }
        options.log("writer: no answer to your words, so Boop says it has none")
        run(effects)
    }

    /// The writer had no answer for `e` (trouble, or none in time): the takes
    /// the rules chose for the moment are said after all, if it's still
    /// fresh and still gets words, so the moment isn't silent for it.
    func writerUnanswered(_ e: Event, kind: Feelings.Speaking.Kind?, askedAt: Int64) {
        let now = options.clock()
        guard let rules = withheld(for: e), !rules.takes.isEmpty, writerAloud(about: e), now - askedAt <= Self.writerFreshMs,
              writerSpeaks(kind, about: e, at: now) else { return }
        writerHas = nil
        let effects = core.ruleSays(rules.takes, face: writerFace(rules.wish?.face, about: e, at: now), reply: writerReplies(e), for: e.seq, about: writerKey(e), at: now)
        guard !effects.isEmpty else { return }
        options.log("writer: no line, so the rules' take is said")
        run(effects)
    }

    /// The writer's answer: its reading of your words goes into the
    /// transcript, where the feelings read it, and its line is said as a
    /// small Moment of its own, if it's still fresh and the moment still
    /// gets words: a call or a hush that began while it thought drops it.
    func writerAnswered(_ reply: WriterAnswer.Reply, about e: Event, words: Bool, kind: Feelings.Speaking.Kind? = nil, askedAt: Int64) {
        let now = options.clock()
        if words, let heard = reply.heard { writerHeard(heard, at: reply.at, about: e, now: now) }
        if let note = reply.note { noted(note, by: "mind", at: now) }
        // Your alert's line: owed until it plays; after its recorded take
        // played, dropped (`writerSay`); with none, the take plays.
        if let owed = writerAlertOwed, owed.seq == e.seq, !owed.fellBack, reply.say == nil { return writerAlertFallBack("no line") }
        guard let line = reply.say else {
            // A notice it let go by has had its turn; a remembered line
            // hasn't been seen, so it comes again.
            writerBrought(e, keeping: { $0 != "felt" }, at: now)
            // A palm held up with no word asks nothing a person would see.
            if withheld(for: e)?.highFive == true { return writerUnanswered(e, kind: kind, askedAt: askedAt) }
            // Asked, it chose silence: kept, so the head counts the moment
            // as said and the next like it isn't asked again at once. What
            // is important is always asked, so its silence isn't kept.
            if let kind, kind != .always {
                run([.record(Event.did("", for: e.seq, action: Feelings.Speaking.silence, by: "mind",
                                       facts: writerReflex(e) ? [MomentOutput.touchWordFact: true] : kind == .work ? [MomentOutput.workLineFact: true] : [:],
                                       at: now))])
            }
            return
        }
        writerSay(line, reply, about: e, kind: kind, askedAt: askedAt)
    }

    /// Says the writer's `line`, if it still may be: asked twice where live
    /// speech says it, before its sound is made and once that is here and
    /// the board is free (`voiced`, `MomentPlayer.voice`).
    private func writerSay(_ line: String, _ reply: WriterAnswer.Reply, about e: Event, kind: Feelings.Speaking.Kind?, askedAt: Int64,
                         voiced: LiveSpeaker.Answer? = nil) {
        let now = options.clock(), reflex = writerReflex(e), owed = writerAlertOwed?.seq == e.seq
        if owed, writerAlertOwed?.fellBack == true {
            writerAlertOwed = nil
            return options.log("writer: its line about your alert came after the recorded one, so it's dropped")
        }
        guard now - askedAt <= Self.writerFreshMs(e) else { return options.log("writer: its line came too late, so it's dropped") }
        if writerMomentOver(e) {
            return owed ? writerAlertFallBack("a newer moment has played") : options.log("writer: a newer moment has played, so its line is dropped")
        }
        if writerRequestOver(e, reply.sign ?? line) {
            return options.log("writer: what it says waits was answered meanwhile, so its line is dropped")
        }
        // Company for work that has ended, or gone off the screen, is past.
        if kind == .work, writerWork(at: now)?.key != writerWorkKey {
            return options.log("writer: the work it speaks of is off the screen, so its line is dropped")
        }
        guard writerSpeaks(kind, about: e, at: now) else {
            // The head turned quiet meanwhile (a call): no words, no take.
            if owed { writerAlertSettled() }
            return options.log("writer: the moment gets no words now, so its line is dropped")
        }
        // Live speech says it, or with no key or credits left, or no sign to
        // show a line whose voice is late, the nearest recording does.
        let loud = writerAloud(about: e)
        let live = loud && (voiced == nil ? speaksLive : voiced != .refused && !(voiced == .late && reply.sign == nil))
        // Said by a take or shown only, the sign has its line: that is what
        // mustn't repeat. A take's own words may well come again ("yes!").
        let own = live ? line : reply.sign ?? line
        // Never the same words twice running, nor over a line just said.
        if let last = writerSaid, last.words == own || now - last.at < LiveLines.breathMs {
            return owed ? writerAlertFallBack("its line was just said")
                : options.log(last.words == own ? "writer: its line is the one just said, so it's dropped" : "writer: a line was just said, so its line is dropped")
        }
        // Shown only, the line must be one a sign draws.
        guard loud || reply.sign != nil else {
            return owed ? writerAlertFallBack("its line can't be shown") : options.log("writer: its line can't be shown, so it's dropped")
        }
        // Out loud with no live speech, the recorded takes say it (`NearestRecording`): the tier's one choice.
        let face = writerFace(reply.face, about: e, at: now)
        if live, voiced == nil {
            let spoken = SpokenLine(words: line, feeling: face ?? core.mood())
            writerAsking = e.seq
            return player.voice(spoken, over: withheld(for: e)?.highFive == true, until: askedAt + Self.writerFreshMs(e)) { [weak self] in
                guard let self else { return }
                if writerAsking == e.seq { writerAsking = nil }
                writerSay(line, reply, about: e, kind: kind, askedAt: askedAt, voiced: $0)
                talkSettled(at: options.clock())
            }
        }
        let sound = live ? voiced?.sound : nil
        let said = loud && !live ? writerTakes(line, reply, face: face, about: e, at: now) : nil
        // Out loud, the whole line and its short form on the sign, if a sign draws one; shown only, what fits the sign.
        // It waits in the device's queue no longer than it stays fresh:
        // behind an invite, it would play over what came after.
        let effects = core.writerSays(own, sign: reply.sign, face: face, sound: sound, said: said, saidBy: writerSaidBy(sound, said), touch: reflex, work: kind == .work,
                                    reply: writerReplies(e), show: withheld(for: e)?.status?.show,
                                    waitsMs: Int(Self.writerFreshMs(e) - (now - askedAt)), facts: withheld(for: e)?.brings ?? [:],
                                    for: e.seq, about: writerKey(e), at: now)
        guard !effects.isEmpty else { return }
        if owed { writerAlertSettled() }
        writerBrought(e, at: now)
        if withheld(for: e) != nil { writerHas = nil }
        writerSaid = (own, now)
        if let said {
            options.log("writer: shows a line, said by \(said.step == .none ? "nothing recorded" : "a take (\(said.step.rawValue)\(said.score.map { String(format: " %.2f", $0) } ?? ""))")")
        } else {
            options.log("writer: \(sound == nil ? "shows" : "says") a line")
        }
        run(effects)
    }

    /// What says the writer's line, for its record (`DidRow.saidBy`).
    private func writerSaidBy(_ sound: Sound?, _ said: NearestRecording.Pick?) -> String {
        if player.away { return MomentOutput.SaidBy.nobody }
        return sound?.by ?? (said?.takes.isEmpty == false ? MomentOutput.SaidBy.recording : MomentOutput.SaidBy.sign)
    }

    /// Whether the moment of `e` is over: a Moment about a newer event of
    /// another kind has played since (a poke after the pick-up), its
    /// thread was closed, or a later poke of the same run has turned it (its
    /// own word said, or the mood moved), so a line about `e` would be about the past. Your words are
    /// owed an answer, so only newer ones or your lock end theirs.
    func writerMomentOver(_ e: Event) -> Bool {
        let since = harness.log.events.reversed().prefix { $0.seq > e.seq }
        if e.type == .said { return since.contains { $0.type == .said || ($0.type == .lock && $0.phase == .start) } }
        if let session = e.session, since.contains(where: { $0.type == .session && $0.phase == .end && $0.session == session }) { return true }
        let kinds = Dictionary(since.filter { $0.source != Event.harness }.map { ($0.seq, $0.kind) }) { a, _ in a }
        if Touch(e) != nil, since.contains(where: { x in
            x.kind == Event.did && x.about.flatMap { kinds[$0] } == e.kind
                && (x.action == rig.mood.name || (x[MomentOutput.touchWordFact]?.bool == true && x["by"]?.string != "mind"))
        }) { return true }
        return since.contains { x in
            x.kind == Event.did && x.action == MomentOutput.outputName && x["by"]?.string != "mind"
                && x.about.flatMap { kinds[$0] }.map { $0 != e.kind } == true
        }
    }

    /// What your words meant, when the writer reads them otherwise than the
    /// rules' key words did: kept as a `heard` event about them, which the
    /// feelings and the mood read from then on. The mood map is asked again
    /// from the mood Boop had as you spoke, so the mood goes with what it
    /// says: hurt by an insult the key words missed, and back to what it was
    /// after one that was none.
    func writerHeard(_ heard: WriterAnswer.Heard, at target: WriterAnswer.Target?, about e: Event, now: Int64) {
        let facts = harness.line(e.seq)?.facts ?? [:]
        let ruled = Set(Feelings.happenings(RulesDecision.read(e, facts: facts))).intersection(Feelings.words)
        let minded = WriterAnswer.happening(heard, at: target)
        // Praise is kind words too, and the rules' name for it says more.
        guard ruled != Set([minded].compactMap { $0 }), !(ruled == [.praise] && minded == .kindWords) else { return }
        run([.record(Event(at: now, source: .boop, type: .heard, row: HeardRow(specificType: heard, about: e.seq, at: target)))])
        options.log("writer: read your words as \(heard.rawValue), not as the rules did")
        let log = harness.log.view(now: now), was = harness.log.view(before: e)
        // Something newer has moved the mood since: that stands.
        if let moved = rig.mood.latest(log), moved.seq > e.seq, moved.about != e.seq { return }
        let before = MoodOutput.value(rig.mood, was, pack: core.config.pack)
        let to = MoodRules.moves(from: before, cues: RulesDecision.cues(of: e, facts: facts, in: log), level: MoodOutput.level(rig.mood, was)).first ?? before
        let moved = MoodOutput.change(rig.mood, to: to, log: log)
        guard moved.ok else { return }
        harness.did(moved.message, for: e, action: rig.mood.name, by: "mind", facts: moved.facts)
        changed()
    }
}
