import Foundation
import MellowHarness

// The mind (`LiveMind`): which tool it thinks with, the rows it reads, when
// it's woken and what its answer does. All on `home`.
extension Runtime {
    /// A line the mind wrote plays only this soon after its event: later,
    /// the moment has passed and the line is dropped. Past the wake's
    /// own wait (`LiveMind.waitSeconds`), so an answer in time is fresh.
    static let mindFreshMs: Int64 = 12_000

    /// The agent tool Boop thinks with: this run's, else the setting's.
    var mindTool: MindTool? { options.mind ?? settings.mind }

    /// The tools on this Mac, for Settings. None where this launch may not
    /// run one.
    var mindToolsFound: [MindTool] {
        options.mindSession == nil ? [] : MindTool.allCases.filter { !$0.executables().isEmpty }
    }

    /// Builds the mind for the tool chosen, or ends it with none. The pack
    /// needs a `mind.md` in its steering: with none, there's no mind.
    func useMind() {
        liveMind?.close()
        liveMind = nil
        guard let tool = mindTool, let session = options.mindSession, let page = rig.steering.files["mind"] else { return }
        let folder = options.stateDir.appendingPathComponent("mind")
        liveMind = LiveMind(tool: tool, make: { seed in session(tool, seed, folder) },
                            seed: { [weak self] in
                                // A wake comes from `home`; a test may ask from elsewhere.
                                guard let self else { return page }
                                return DispatchQueue.getSpecific(key: onHome) == true ? mindSeed(page) : home.sync { self.mindSeed(page) }
                            },
                            note: options.log)
        options.log("mind: thinks with \(tool.rawValue)")
        mindCheckedAt = nil
        mindTroubleShown = nil
        mindCheck(at: options.clock())
    }

    /// Asks every tool on this Mac whether it runs and you're signed in to
    /// it, for a screen that offers them (`Status.mindReady`): at launch, and
    /// whenever such a screen shows. A tool that can't say isn't in the answer.
    public func checkMindTools() {
        home.async { [self] in
            guard let ask = options.mindReadiness, !mindToolsChecking else { return }
            let tools = mindToolsFound
            mindToolsChecking = true
            Task.detached { [weak self] in
                let ready = Dictionary(uniqueKeysWithValues: tools.compactMap { tool in ask(tool).map { (tool, $0) } })
                self?.home.async { [weak self] in
                    guard let self else { return }
                    mindToolsChecking = false
                    guard ready != mindReady else { return }
                    mindReady = ready
                    changed()
                }
            }
        }
    }

    /// While signed out, or the tool won't start, how often it's asked
    /// whether that's over.
    static let mindCheckMs: Int64 = 30_000

    /// Asks the tool whether it runs and you're signed in to it
    /// (`MindTool.readiness`): as the mind starts, as its session first says
    /// it's neither, and then every `mindCheckMs` until it's both. The popover shows any new trouble, and
    /// its end. At each tick.
    func mindCheck(at now: Int64) {
        guard let liveMind else { return }
        let trouble = liveMind.status.error, fresh = trouble != mindTroubleShown
        if fresh {
            mindTroubleShown = trouble
            changed()
        }
        let out = trouble == .signedOut || trouble == .cantStart
        guard let ask = options.mindReadiness, !mindChecking,
              mindCheckedAt.map({ out && (fresh || now - $0 >= Self.mindCheckMs) }) ?? true else { return }
        mindCheckedAt = now
        mindChecking = true
        let tool = liveMind.tool
        Task.detached { [weak self] in
            let readiness = ask(tool)
            self?.home.async { [weak self] in
                guard let self else { return }
                mindChecking = false
                // Another tool was picked meanwhile: it's asked at the next tick.
                guard let mind = self.liveMind, mind === liveMind else { return }
                guard let readiness else { return }
                let before = mind.status
                mind.checked(readiness, at: options.clock())
                guard mind.status != before else { return }
                options.log("mind: \(tool.rawValue) is \(readiness)")
                mindTroubleShown = mind.status.error
                changed()
            }
        }
    }

    /// The page that opens a session, in the chosen soul (`Soul`). On `home`.
    func mindSeed(_ page: String) -> String {
        let lately = (remembers?.digests ?? []).filter(\.active).suffix(3).map(LiveLines.lately)
        let today = options.time.boopDay(options.wallClock())
        let soul = soul
        return MindPage.seed(name: name, mind: page, voice: soul.voice, examples: soul.examples, personality: briefPersonality,
                             notes: memory.written().notes.map(\.text), lately: lately,
                             moods: remembers?.moods(before: today) ?? [], today: "\(options.time.weekday(of: today)) \(today)",
                             title: soul.calls?.title)
    }

    /// Whether an answer from `asked` still counts: the mind it came from
    /// is the one Boop has now. A new soul, a new tool or the mind turned
    /// off ends the old session (`useMind`), and its line on the way is
    /// dropped, in the voice it no longer has.
    func mindAsked(_ asked: LiveMind) -> Bool {
        guard liveMind === asked else {
            options.log("mind: its answer came from the session before, so it's dropped")
            return false
        }
        return true
    }

    /// Every event's line, as the transcript shows it, is a row for the
    /// next wake: the mind reads what the brain read, and nothing more,
    /// but the gist of your prompt or of the agent's last message, which
    /// follows its reading's line (`mindHeardText`). Never a signal, nor
    /// what came of one (a noticing played, your alert's card shown): in
    /// one voice what Boop noticed reaches the mind only as the wake its
    /// words are asked at, its facts alone (`MindPage.noticed`,
    /// `MindPage.yourAlert`); and rows of it would push the turn's own rows
    /// out of the page.
    func mindRow(_ e: Event, _ line: Line) {
        guard let liveMind, !e.fromHarness, !e.isBackground, !Noticings.said(e) else { return }
        liveMind.row("[\(options.time.clock(core.wall(e.at)))] " + line.text)
        line.notes.forEach { liveMind.row("    " + $0) }
        if let type = e.type, let gist = mindGists.removeValue(forKey: Self.mindGistKey(type, session: e.session)) { liveMind.row(gist) }
        mindTurnRows(e, facts: line.facts).forEach(liveMind.row)
    }

    /// What the turn was about, as rows under its last line (`TurnDigest`):
    /// the reading of its last message, or its end's own line with no
    /// message to read. At a moment worth words (`MindPage.moment`) the
    /// rows tell the turn, so the mind's line can say what was built or
    /// what went wrong; a routine turn's are its result card and the start
    /// of its last words. A push going out mid-turn gets what the turn is
    /// about so far. The digest ends with its turn.
    func mindTurnRows(_ e: Event, facts: [String: JSONValue]) -> [String] {
        let key = e.session ?? ""
        if e.type == .act, e.specificType == "push", e["passed"]?.bool == true { return mindTurns[key]?.rows(soFar: true) ?? [] }
        let ended = e.type == .lastMessage || (e.type == .turn && e.phase == .end && e[PromptIntake.readingFollows]?.bool != true)
        guard ended, let turn = mindTurns.removeValue(forKey: key) else { return [] }
        return MindPage.moment(e, facts: facts, name: name) != nil ? turn.rows() : turn.routineRows()
    }

    /// A card an agent handed Boop, as its event keeps it: a status is a
    /// step of its turn, and a result its headline, for the mind's rows at
    /// the turn's end; and the result's `recap`, which no event keeps.
    func mindCard(_ e: Event, recap: String?) {
        guard liveMind != nil, e.type == .card, let text = e["text"]?.string, let agent = e["agent"]?.string else { return }
        var turn = mindTurns[e.session ?? ""] ?? TurnDigest(agent: agent)
        if e.phase == .start { turn.card(status: text) } else { turn.card(result: text, detail: e["detail"]?.string, recap: recap) }
        mindKeep(turn, session: e.session)
    }

    /// Keeps a running turn's digest. A session that never ends its turn
    /// leaves one behind, so past `mindTurnsMost` they all go: a digest
    /// lost costs a line some detail, no more.
    static let mindTurnsMost = 64
    func mindKeep(_ turn: TurnDigest, session: String?) {
        if mindTurns.count >= Self.mindTurnsMost, mindTurns[session ?? ""] == nil { mindTurns.removeAll() }
        mindTurns[session ?? ""] = turn
    }

    /// The kind of moment `e` is for words (`Feelings.Speaking.Kind`), as
    /// the mind is woken for it: what the rules left to the mind that is
    /// no kind of its own (your lock's bye, another buddy's wave, a
    /// prompt) is routine if they say so, else important; and with the
    /// line only shown, your hand gets a sentence on the sign as a musing
    /// does, not a reflex, since no sound answers it.
    func mindKind(_ e: Event, facts: [String: JSONValue], left: MomentOutput.Withheld?) -> Feelings.Speaking.Kind {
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
    /// answer (`RulesBrain.speaks`): nil for a moment that always does (a
    /// high five's payoff). Over a request that needs you nothing is said,
    /// whatever the head answers: that screen holds the board, the core's
    /// rule, so no line could play.
    func mindSpeaks(_ kind: Feelings.Speaking.Kind?, at now: Int64) -> Bool {
        mindSpeaks(kind, log: harness.log.view(now: now))
    }

    /// The same, read off `log`, at its time.
    func mindSpeaks(_ kind: Feelings.Speaking.Kind?, log: LogView) -> Bool {
        guard !core.needsYouShowing else { return false }
        guard let kind else { return true }
        let answer = rules?.speaks(log, kind: kind).choice ?? Feelings.Speaking.answer(kind, said: Feelings.Speaking.said(log), now: log.now).choice
        return answer != .quiet
    }

    /// One voice: exactly while the mind can speak out loud for Boop, a
    /// mind chosen, not resting (`LiveMind.resting`) and its line said
    /// aloud (`mindAloud`), in either tier: the tier picks only what says
    /// the line (`speaksLive`). Then every word and sound of Boop's own voice
    /// is the mind's: the rules still decide and play at once all that
    /// isn't words (face, mood, move, size, XP, the needs-you alert and
    /// its sounds, the jam), with no take and no words of Boop's on the
    /// sign (`MomentOutput.oneVoice`), and wake the mind where they would
    /// have spoken (`mindVoiced`). Off, the rules speak as they always did.
    var oneVoice: Bool {
        guard let liveMind, mindAloud else { return false }
        return !liveMind.resting(at: options.clock())
    }

    /// A touch in one voice: a reflex, which a few words answer at most.
    func mindReflex(_ e: Event) -> Bool { Touch(e) != nil && oneVoice }

    /// Whether a line of the mind's is said out loud now: wherever it can
    /// be heard, so with the volume up. Out loud is the usual way, since a
    /// sign alone is easy to miss. What says it is the tier's: Lively's
    /// speech (`speaksLive`), or the recorded takes (`NearestRecording`). The
    /// mind is asked the same either way. Muted, the line only shows, and
    /// the mind is asked for one that fits the sign.
    var mindAloud: Bool { core.config.volume > 0 }

    /// Whether the mind answers when you ask what is going on
    /// (`MomentOutput.statusMinds`): in Lively, while it can.
    var statusMinds: Bool {
        guard tier == .lively, let liveMind else { return false }
        return !liveMind.resting(at: options.clock())
    }

    /// You asked what is going on (or said anything, with the Mac at volume
    /// 0: `Withheld.reserve`), and the answer is the mind's: owed as an
    /// alert's line is, so with none by `mindRemindMs` the status card shows
    /// after all, and a later line is dropped. One answer, and never silence.
    func mindStatus(_ e: Event, _ answer: StatusReply.Answer, takes: [Take]) {
        if mindAlertOwed?.fellBack == false { mindAlertFallBack("you asked something") }
        let seq = e.seq
        mindAlertOwed = (seq, options.clock(), { [weak self] in
            self?.home.async { [weak self] in
                guard let self else { return }
                run(core.ruleSays(takes, sign: answer.sign, show: answer.show, for: seq, at: options.clock()))
            }
        }, {}, false)
    }

    /// Whether the lines about the front agent's work are the mind's: in one
    /// voice, where live speech says them. Said with the recorded takes, the
    /// Mac window's own work lines go on (`CrewSnapshot.workVoices`): they
    /// name the kind of work, which no nearer take would.
    var workLinesMinds: Bool { oneVoice && speaksLive }

    /// The front agent and the kind of work it does (`Core.workKind`), while
    /// it works and the work sounds may play (`Core.allowsWorkSounds`).
    func mindWork(at now: Int64) -> (key: String, kind: String)? {
        let desks = core.crew(at: now)
        guard core.allowsWorkSounds(for: desks, talk: talk, at: now), let key = core.watched(at: now),
              let row = desks.rows.first(where: { $0.id == desks.watched }), row.status == .working,
              !row.workKind.isEmpty, row.workKind != "chat" else { return nil }
        return (key, row.workKind)
    }

    /// The work line a working check-in leaves to the mind, as its wake
    /// says it (`MindPage.work`): the kind of work alone, as the recorded
    /// lines go by. Whether it gets words is the speaking head's.
    func mindWorkLine(_ log: LogView) -> String? {
        guard workLinesMinds, let work = mindWork(at: log.now), let who = view.who(about: work.key, log) else { return nil }
        mindWorkKey = work.key
        return MindPage.work(work.kind, agent: who.agent, thread: who.thread)
    }

    /// Compares lines by meaning (`TakeMatch`), made the first time it's
    /// wanted: this run's vectors, else the Mac's own, else none.
    var takeMatch: TakeMatch? {
        if let made = takeMatchMade { return made }
        let made = (options.lineVectors ?? { AppleVectors() })().map(TakeMatch.init)
        takeMatchMade = .some(made)
        return made
    }

    /// The mind's `face` for its line about `e`, held to the lasting mood as
    /// the rules' faces are (`RulesBrain.colour`): never a bright one in a
    /// low mood, but a win's grudging one.
    func mindFace(_ face: String?, about e: Event, at now: Int64) -> String? {
        guard let face else { return nil }
        let log = harness.log.view(now: now)
        let slot = e.type == .invite ? nil : RulesBrain.read(e, facts: harness.line(e.seq)?.facts ?? [:]).slot
        return RulesBrain.colour([face], mood: MoodOutput.value(rig.mood, log, pack: core.config.pack), level: MoodOutput.level(rig.mood, log),
                                 slot: slot).first
    }

    /// What says the mind's `line` about `e` where no live speech does: the
    /// recording nearest to it (`NearestRecording`) of those that are true at
    /// the moment, in `face`, else the one the rules chose (`mindRules`).
    func mindTakes(_ line: String, sign: String?, face: String?, about e: Event, at now: Int64) -> NearestRecording.Pick {
        let log = harness.log.view(now: now), left = mindRules.flatMap { $0.seq == e.seq ? $0 : nil }
        var wish = left?.wish
        // A high five given: the payoff. One left hanging has no take.
        if e.type == .invite, let end = Moment.Invite.End(rawValue: e.specificType), end == .answered || end == .late {
            wish = Wish(purpose: .cheer, length: .long, facts: [.highFive], face: "excited")
        }
        wish?.face = face ?? MoodOutput.face(rig.mood, log, pack: core.config.pack)
        wish?.mood = MoodOutput.value(rig.mood, log, pack: core.config.pack)
        if !takesWarmed {
            takesWarmed = true
            takeMatch?.warm(Take.all(in: core.config.pack).filter { $0.kind == .word || $0.kind == .phrase }.map(\.text))
        }
        var rng = SplitMix64(seed: UInt64(truncatingIfNeeded: e.seq) &* 31 &+ UInt64(truncatingIfNeeded: now))
        let pick = NearestRecording.pick(line: line, sign: sign, wish: wish, rules: left?.takes ?? [], title: soul.calls,
                                         lately: mindSaidLately, match: takeMatch, in: core.config.pack, rng: &rng)
        mindSaidLately.say(pick.takes)
        return pick
    }

    /// What a hook's text was about, for the mind alone: your prompt, or
    /// the agent's last message, with anything shaped like a secret taken
    /// out before it's cut, so no half of one gets past, and no code
    /// (`TurnDigest.clean`). It goes to the mind's session, which is your
    /// own agent tool, and nowhere else: never to the transcript, the brain
    /// or the memory. Your prompt starts its turn's digest, and its gist
    /// waits for its reading's line, the row it belongs under (`mindRow`);
    /// the last message ends the digest, whose rows follow the reading's
    /// line (`mindTurnRows`). A reading dropped drops them (`mindGistDropped`).
    func mindHeardText(_ text: PromptIntake.Text, agent: String, session: String?) {
        guard liveMind != nil else { return }
        switch text {
        case .prompt(let prompt):
            var turn = TurnDigest(agent: agent)
            turn.asked = prompt
            mindKeep(turn, session: session)
            mindGists[Self.mindGistKey(.prompt, session: session)] = TurnDigest.clean(prompt, most: TurnDigest.gist)
                .map { "    the person asked \(agent): \($0)" }
        case .message(let message):
            var turn = mindTurns[session ?? ""] ?? TurnDigest(agent: agent)
            turn.lastWords = message
            mindKeep(turn, session: session)
        }
    }

    /// A reading that came too late logs no line: its gist goes with it.
    func mindGistDropped(_ kind: Event.Kind, session: String?) {
        mindGists[Self.mindGistKey(kind, session: session)] = nil
        if kind == .lastMessage { mindTurns[session ?? ""] = nil }
    }

    static func mindGistKey(_ kind: Event.Kind, session: String?) -> String { "\(kind.rawValue) \(session ?? "")" }

    /// After a pass: what Boop did goes in as a row, and the mind is woken
    /// if the event is worth words (`MindPage.moment`).
    func mindPassed(_ pass: Harness.Pass) {
        guard let liveMind, let e = pass.event, pass.dropped == nil else { return }
        let did = pass.outputs.first { $0.name == MomentOutput.outputName && $0.result.ok }
        // What it noticed of your day stays off the mind's page, as its
        // signal does (`mindRow`).
        if let did, !did.result.message.isEmpty, did.result.facts[Noticings.fact] == nil {
            liveMind.row("    \(name) reacted: \(did.result.message)")
        }
        let facts = harness.line(e.seq)?.facts ?? [:]
        let fails = facts[TranscriptView.failsInARowFact]?.int ?? 0
        if let ms = facts["length_ms"]?.int, facts["outcome"] != nil, ms >= 60_000 {
            liveMind.row("    it took \(ms / 60_000) min" + (fails > 1 ? ", and it is failure \(fails) in a row on this thread" : ""))
        }
        // The rules left this pass's words to the mind (`mindVoiced`).
        let left = mindLeft?.about.seq == e.seq ? mindLeft : nil
        if left != nil { mindLeft = nil }
        // A noticing played has said Boop's piece, and its did is in the
        // transcript now, after the pass's answer was made: the head is
        // asked again, so it counts the noticing as said (`Speaking.said`).
        // In one voice its words are the mind's (`left`): it played only
        // with words to come (`Noticings.Now.words`).
        let noticed = did?.result.facts[Noticings.fact] != nil
        mindConsider(e, facts: facts, left: left, answered: noticed ? nil : pass.answers[Feelings.Speaking.questionKey]?.choice)
    }

    /// The rules left a moment's words to the mind, in one voice
    /// (`MomentOutput.toMind`). A pass's moment is woken for as its pass
    /// ends (`mindPassed`), with its rows; one the rules made whole, with
    /// no pass (your lock's bye, another buddy's wave, a working
    /// check-in's beat), on the next turn of `home`.
    func mindVoiced(_ left: MomentOutput.Withheld) {
        mindLeft = left
        mindRules = (left.about.seq, left.takes, left.highFive, left.wish)
        mindBrings = left.brings.isEmpty ? nil : (left.about.seq, left.brings)
        home.async { [weak self] in
            guard let self, mindLeft == left else { return }
            mindLeft = nil
            mindConsider(left.about, facts: harness.line(left.about.seq)?.facts ?? [:], left: left)
        }
    }

    /// Whether `e` wakes the mind, and if so, queues it: at what is
    /// important or unusual (`MindPage.moment`), and in one voice wherever
    /// the rules left their words to it (`left`, `MindPage.voiced`), when
    /// the speaking head gives the moment words (`Feelings.Speaking`):
    /// `answered`, the brain's answer to the pass's question, where the
    /// pass asked it of this very kind of moment; else the head's, asked
    /// now. Your words to Boop always wake it, to be read.
    func mindConsider(_ e: Event, facts: [String: JSONValue], left: MomentOutput.Withheld?, answered: String? = nil) {
        guard let liveMind else { return }
        // What Boop noticed, or your alert, is the moment, even at a check-in;
        // so is a notice or a note it remembers, at a quiet one.
        let bringsUp = e.type == .checkIn && !MomentOutput.isWorkingCheckIn(e) ? left?.context.map(MindPage.bringsUp) : nil
        var found = (left?.noticed ?? bringsUp).map { (moment: $0, words: false) } ?? MindPage.moment(e, facts: facts, name: name) ?? left.map { left in
            (moment: MindPage.voiced(e, facts: facts, name: name, routine: left.routine) + (left.context.map { ". " + $0 } ?? ""), words: false)
        }
        // A high five asked: the mind words the ask, whatever woke it.
        if left?.highFive == true, let f = found { found = (f.moment + ". " + MindPage.highFiveAsk(name: name), f.words) }
        guard var (moment, words) = found else { return }
        let now = options.clock()
        if let status = left?.status {
            moment += ". " + MindPage.status(status.sign)
            mindStatus(e, status, takes: left?.takes ?? [])
        } else if let own = left?.reserve {
            mindStatus(e, StatusReply.Answer(sign: own), takes: [])
        }
        if let who = mindAnother(e, facts: facts, at: now) { moment += ". " + MindPage.another(agent: who.agent, thread: who.thread) }
        let kind = mindKind(e, facts: facts, left: left)
        // The pass's answer stands where the pass asked of this kind; a
        // kind the runtime alone knows (`mindKind`) is asked now.
        let asked = kind == Feelings.Speaking.kind(e, facts: facts, name: name) ? answered.flatMap(Feelings.Speaking.Choice.init(rawValue:)) : nil
        let speaks = !core.needsYouShowing && (asked.map { $0 != .quiet } ?? mindSpeaks(kind, at: now))
        // No words for it, and none of yours to read: its rows go with the next wake.
        guard speaks || words else { return }
        if e.type == .checkIn {
            // A musing is never due: with no room for it now, there's none.
            // Asleep it muses about nothing, but what the rules held up.
            guard liveMind.held(at: now) == nil, left != nil || !core.dozes(at: now) else { return }
            return mindWake(e, moment: moment, words: false, kind: kind, at: now)
        }
        guard mindMayWait(words: words, kind: kind) else { return }
        mindWaiting = (e, moment, words, now, kind)
        mindTryWaiting(at: now)
    }

    /// The agent and thread whose finish or check `e` is, when that isn't
    /// the front agent's: the mind is told, so its line credits the right one.
    func mindAnother(_ e: Event, facts: [String: JSONValue], at now: Int64) -> (agent: String, thread: String)? {
        guard facts["outcome"] != nil || MomentOutput.workStream(e, slot: RulesBrain.read(e, facts: facts).slot),
              let key = TranscriptView.about(e, facts: facts), let front = core.front(at: e.seq) ?? core.watched(at: now), front != key
        else { return nil }
        return view.who(about: key, harness.log.view(now: now)).map { ($0.agent, $0.thread) }
    }

    /// How long a reminder waits for the mind's line before its recorded
    /// nudge plays instead. A warm answer takes 3 to 7 s; the next round
    /// is 26 s or more away, so a late line never meets the next ring.
    static let mindRemindMs: Int64 = 8000

    /// One voice: a reminder of a request that waits on you (`Core.Reminder`).
    /// The ring and the needs-you screen played at once, the rules'; the
    /// mind is woken now for the round's line, past the gap between wakes
    /// and past the rule that keeps Boop quiet while something needs you,
    /// since this line is about it. With no wake possible (an answer on its
    /// way), no answer, or no line, the recorded nudge plays at once; with
    /// none by `mindRemindMs`, it plays then, and the line, if it comes
    /// later, is dropped: one voice, and never silence.
    func mindRemind(_ r: Core.Reminder) {
        // The Mac window's check-in while the round's own line is still on
        // its way: that line is the one Boop says.
        if r.patient, mindReminder?.request == r.request { return }
        if let old = mindReminder {
            mindReminder = nil
            run(core.reminded(old, line: nil, at: options.clock()))
        }
        // Said with the recorded takes, the round's nudge is the line, at
        // once: it says who needs what, which no nearer take would.
        guard let liveMind, speaksLive else { return run(core.reminded(r, line: nil, at: options.clock())) }
        mindReminder = r
        let asked = liveMind
        let now = options.clock(), feels = mindFeels(at: now)
        liveMind.wake(at: now, day: options.time.boopDay(options.wallClock()), mood: feels.mood, heart: feels.heart, moment: MindPage.reminder(r), words: false,
                      maySpeak: true, aloud: mindAloud) { [weak self] reply in
            self?.home.async { [weak self] in
                guard let self else { return }
                // From the session before, the recorded nudge plays in time (`mindRemindLate`).
                guard mindAsked(asked) else { return }
                mindReminded(reply, r)
                mindTryWaiting(at: options.clock())
            }
        }
    }

    /// The mind's answer to a reminder: its line plays if the reminder
    /// still waits on it; no line plays the recorded nudge now; after the
    /// fallback played, the line is dropped.
    func mindReminded(_ reply: MindPage.Reply?, _ r: Core.Reminder) {
        if let note = reply?.note { noted(note, by: "mind", at: options.clock()) }
        mindReminded(reply?.say, r)
    }

    /// Its line gets its sound first (`voiced`), with the request on the
    /// screen meanwhile; with none, the recorded nudge says it.
    private func mindReminded(_ line: String?, _ r: Core.Reminder, voiced: MomentPlayer.Voiced? = nil) {
        let now = options.clock()
        guard mindReminder == r else { return options.log("mind: its reminder came after the recorded one, so it's dropped") }
        if let line, voiced == nil {
            return player.voice(SpokenLine(words: line, feeling: ""), over: true, until: now) { [weak self] in
                self?.mindReminded(line, r, voiced: $0)
            }
        }
        mindReminder = nil
        var sound: Sound?
        if case .answered(let answer) = voiced { sound = answer.sound }
        let line = sound == nil ? nil : line
        let effects = core.reminded(r, line: line, sound: sound, at: now)
        guard !effects.isEmpty else { return }
        if let line { mindSaid = (line, now) }
        options.log(line == nil ? "mind: no reminder line, the recorded one plays" : "mind: says a reminder")
        run(effects)
    }

    /// A reminder whose line hasn't come by `mindRemindMs`: its recorded
    /// nudge plays now. At each tick.
    func mindRemindLate(at now: Int64) {
        guard let r = mindReminder, now - r.at >= Self.mindRemindMs else { return }
        mindReminder = nil
        options.log("mind: no reminder line in time, the recorded one plays")
        run(core.reminded(r, line: nil, at: now))
    }

    /// One voice: a high five Boop asked for (the palm, asked, not
    /// offered) has ended, as the board says: the mind is woken for the
    /// payoff, or for what it makes of the hand that never came
    /// (`MindPage.highFive`). With the mind off the board plays the
    /// payoff's recorded word itself, as always.
    func mindInviteEnded(_ e: Event) {
        guard oneVoice, e.type == .invite, e["pose"]?.string == Skit.Invite.Pose.palm.rawValue, e[InviteLedger.offerFact]?.bool != true,
              let end = Moment.Invite.End(rawValue: e.specificType), let moment = MindPage.highFive(end, name: name) else { return }
        guard mindMayWait(words: false, kind: nil) else { return }
        let now = options.clock()
        mindWaiting = (e, moment, false, now, nil)
        mindTryWaiting(at: now)
    }

    /// Whether a moment (your `words`, of `kind`, nil for one that always
    /// gets words) may take the place of the one waiting (`mindWaiting`):
    /// your words waiting give way to nothing but your words, and what is
    /// important waiting to nothing less.
    func mindMayWait(words: Bool, kind: Feelings.Speaking.Kind?) -> Bool {
        guard let w = mindWaiting else { return true }
        if w.words { return words }
        let important = { (k: Feelings.Speaking.Kind?) in k == nil || k == .always }
        return words || !important(w.kind) || important(kind)
    }

    /// The moment waiting (`mindWaiting`), woken for now if the mind may
    /// be: at once, at each tick, and as an answer comes. A moment that
    /// comes while an answer is on its way, or just after a wake, waits
    /// those few seconds instead of being lost (a third failed turn right
    /// after a third failed check), the newest only; one that waits past
    /// `mindFreshMs` has passed, and one the mind rests from is dropped.
    func mindTryWaiting(at now: Int64) {
        guard let liveMind, let w = mindWaiting else { return }
        let why = now - w.at > Self.mindFreshMs ? "the moment has passed" : liveMind.held(at: now)
        if let why, LiveMind.soon.contains(why) { return }
        mindWaiting = nil
        // What was said while it waited may have taken its words: a
        // second poke behind the first's answer.
        if why == nil, !w.words, !mindSpeaks(w.kind, at: now) {
            // The head turned quiet for your alert: no words, no take.
            if mindAlertOwed?.seq == w.e.seq { mindAlertSettled() }
            return
        }
        if why == nil { mindWake(w.e, moment: w.moment, words: w.words, kind: w.kind, at: now) }
    }

    /// How Boop feels at `now`, for a wake: its mood's own steering, which a
    /// session is told once (`LiveMind.wake`), and the NOW line's heart.
    func mindFeels(at now: Int64) -> (mood: String, heart: String) {
        let log = harness.log.view(now: now)
        let mood = MoodOutput.value(rig.mood, log, pack: core.config.pack), level = MoodOutput.level(rig.mood, log)
        return (rig.steering.mood(mood, in: core.config.pack).replacingOccurrences(of: "{name}", with: name),
                MindPage.heart(mood: mood, level: level, feelings: rules?.feels(log)?.feels, name: name))
    }

    /// Wakes the mind at `now` for `e`, a moment of `kind`, with how Boop
    /// feels now and whether the moment gets words (`mindSpeaks`).
    private func mindWake(_ e: Event, moment: String, words: Bool, kind: Feelings.Speaking.Kind?, at now: Int64) {
        guard let liveMind else { return }
        let feels = mindFeels(at: now)
        liveMind.wake(at: now, day: options.time.boopDay(options.wallClock()), mood: feels.mood, heart: feels.heart, moment: moment, words: words,
                      maySpeak: mindSpeaks(kind, at: now), aloud: mindAloud, recorded: !speaksLive) { [weak self, liveMind] reply in
            self?.home.async { [weak self] in
                guard let self else { return }
                if let reply, mindAsked(liveMind) { mindAnswered(reply, about: e, words: words, kind: kind, askedAt: now) }
                else if mindAlertOwed?.seq == e.seq { mindAlertFallBack("no answer") }
                else if reply == nil { mindUnanswered(e, kind: kind, askedAt: now) }
                mindTryWaiting(at: options.clock())
            }
        }
    }

    /// The mind had no answer for `e` (trouble, or none in time): the takes
    /// the rules chose for the moment are said after all, if it's still
    /// fresh and still gets words, so the moment isn't silent for it.
    func mindUnanswered(_ e: Event, kind: Feelings.Speaking.Kind?, askedAt: Int64) {
        let now = options.clock()
        guard let rules = mindRules, rules.seq == e.seq, !rules.takes.isEmpty, now - askedAt <= Self.mindFreshMs,
              mindSpeaks(kind, at: now) else { return }
        mindRules = nil
        let effects = core.ruleSays(rules.takes, for: e.seq, at: now)
        guard !effects.isEmpty else { return }
        options.log("mind: no line, so the rules' take is said")
        run(effects)
    }

    /// The mind's answer: its reading of your words goes into the
    /// transcript, where the feelings read it, and its line is said as a
    /// small Moment of its own, if it's still fresh and the moment still
    /// gets words: a call or a hush that began while it thought drops it.
    func mindAnswered(_ reply: MindPage.Reply, about e: Event, words: Bool, kind: Feelings.Speaking.Kind? = nil, askedAt: Int64) {
        let now = options.clock()
        if words, let heard = reply.heard { mindHeard(heard, at: reply.at, about: e, now: now) }
        if let note = reply.note { noted(note, by: "mind", at: now) }
        // Your alert's line: owed until it plays; after its recorded take
        // played, dropped (`mindSay`); with none, the take plays.
        if let owed = mindAlertOwed, owed.seq == e.seq, !owed.fellBack, reply.say == nil { return mindAlertFallBack("no line") }
        guard let line = reply.say else {
            // A notice it let go by has had its turn; a remembered line
            // hasn't been seen, so it comes again.
            if let brought = mindBrings, brought.seq == e.seq {
                mindBrings = nil
                remembers?.keepBrought(brought.facts.filter { $0.key != "felt" }, at: now)
            }
            // A palm held up with no word asks nothing a person would see.
            if mindRules?.seq == e.seq, mindRules?.asks == true { return mindUnanswered(e, kind: kind, askedAt: askedAt) }
            // Asked, it chose silence: kept, so the head counts the moment
            // as said and the next like it isn't asked again at once. What
            // is important is always asked, so its silence isn't kept.
            if let kind, kind != .always {
                run([.record(Event.did("", for: e.seq, action: Feelings.Speaking.silence, by: "mind",
                                       facts: mindReflex(e) ? [MomentOutput.touchWordFact: true] : kind == .work ? [MomentOutput.workLineFact: true] : [:],
                                       at: now))])
            }
            return
        }
        mindSay(line, reply, about: e, kind: kind, askedAt: askedAt)
    }

    /// Says the mind's `line`, if it still may be: asked twice where live
    /// speech says it, before its sound is made and once that is here and
    /// the board is free (`voiced`, `MomentPlayer.voice`).
    private func mindSay(_ line: String, _ reply: MindPage.Reply, about e: Event, kind: Feelings.Speaking.Kind?, askedAt: Int64,
                         voiced: MomentPlayer.Voiced? = nil) {
        let now = options.clock(), reflex = mindReflex(e), owed = mindAlertOwed?.seq == e.seq
        if owed, mindAlertOwed?.fellBack == true {
            mindAlertOwed = nil
            return options.log("mind: its line about your alert came after the recorded one, so it's dropped")
        }
        guard now - askedAt <= Self.mindFreshMs else { return options.log("mind: its line came too late, so it's dropped") }
        if mindMomentOver(e) {
            return owed ? mindAlertFallBack("a newer moment has played") : options.log("mind: a newer moment has played, so its line is dropped")
        }
        // Company for work that has ended, or gone off the screen, is past.
        if kind == .work, mindWork(at: now)?.key != mindWorkKey {
            return options.log("mind: the work it speaks of is off the screen, so its line is dropped")
        }
        guard mindSpeaks(kind, at: now) else {
            // The head turned quiet meanwhile (a call): no words, no take.
            if owed { mindAlertSettled() }
            return options.log("mind: the moment gets no words now, so its line is dropped")
        }
        // Live speech says it, or with no key or credits left, or no sign to
        // show a line whose voice is late, the nearest recording does.
        let loud = mindAloud
        let live = loud && (voiced == nil ? speaksLive : voiced != .answered(.refused) && !(voiced == .answered(.late) && reply.sign == nil))
        // Said by a take, the line is a short reaction that may well come
        // again ("yes!"): what mustn't repeat is its own line, the sign's.
        let own = loud && !live ? reply.sign ?? line : line
        // Never the same words twice running, nor over a line just said.
        if let last = mindSaid, last.words == own || now - last.at < LiveLines.breathMs {
            return owed ? mindAlertFallBack("its line was just said")
                : options.log(last.words == own ? "mind: its line is the one just said, so it's dropped" : "mind: a line was just said, so its line is dropped")
        }
        // Shown only, the line must be one a sign draws.
        guard loud || MindPage.mayBeSaid(line, most: MindPage.spokenMost) else { return options.log("mind: its line can't be shown, so it's dropped") }
        // Out loud with no live speech, the recorded takes say it (`NearestRecording`): the tier's one choice.
        let face = mindFace(reply.face, about: e, at: now)
        if live, voiced == nil {
            let spoken = SpokenLine(words: line, feeling: face ?? core.mood())
            return player.voice(spoken, over: mindRules?.seq == e.seq && mindRules?.asks == true, until: askedAt + Self.mindFreshMs) { [weak self] in
                self?.mindSay(line, reply, about: e, kind: kind, askedAt: askedAt, voiced: $0)
            }
        }
        var sound: Sound?
        if live, case .answered(let answer) = voiced { sound = answer.sound }
        let said = loud && !live ? mindTakes(line, sign: reply.sign, face: face, about: e, at: now) : nil
        // Out loud, the whole line and its short form on the sign, if a sign draws one; shown only, what fits the sign.
        // It waits in the device's queue no longer than it stays fresh:
        // behind an invite, it would play over what came after.
        let effects = core.mindSays(line, sign: reply.sign, face: face, sound: sound, said: said, saidBy: mindSaidBy(sound, said), touch: reflex, work: kind == .work,
                                    waitsMs: Int(Self.mindFreshMs - (now - askedAt)), facts: mindBrings?.seq == e.seq ? mindBrings?.facts ?? [:] : [:],
                                    for: e.seq, at: now)
        guard !effects.isEmpty else { return }
        if owed { mindAlertSettled() }
        if mindRules?.seq == e.seq { mindRules = nil }
        if let brought = mindBrings, brought.seq == e.seq {
            mindBrings = nil
            remembers?.keepBrought(brought.facts, at: now)
        }
        mindSaid = (own, now)
        if let said {
            options.log("mind: shows a line, said by \(said.step == .none ? "nothing recorded" : "a take (\(said.step.rawValue)\(said.score.map { String(format: " %.2f", $0) } ?? ""))")")
        } else {
            options.log("mind: \(sound == nil ? "shows" : "says") a line")
        }
        run(effects)
    }

    /// What says the mind's line, for its record (`DidRow.saidBy`).
    private func mindSaidBy(_ sound: Sound?, _ said: NearestRecording.Pick?) -> String {
        if player.away { return MomentOutput.SaidBy.nobody }
        return sound?.by ?? (said?.takes.isEmpty == false ? MomentOutput.SaidBy.recording : MomentOutput.SaidBy.sign)
    }

    /// Whether the moment of `e` is over: a Moment about a newer event of
    /// another kind has played since (a poke after the pick-up, the lock's
    /// bye after your words), so a line about `e` would be about the past.
    func mindMomentOver(_ e: Event) -> Bool {
        let since = harness.log.events.reversed().prefix { $0.seq > e.seq }
        let kinds = Dictionary(since.filter { $0.source != Event.harness }.map { ($0.seq, $0.kind) }) { a, _ in a }
        return since.contains { x in
            x.kind == Event.did && x.action == MomentOutput.outputName && x["by"]?.string != "mind"
                && x.about.flatMap { kinds[$0] }.map { $0 != e.kind } == true
        }
    }

    /// What your words meant, when the mind reads them otherwise than the
    /// rules' key words did: kept as a `heard` event about them, which the
    /// feelings read from then on. A mood that turned low at those very
    /// words, on a reading the mind takes back, goes back to what it was.
    func mindHeard(_ heard: MindPage.Heard, at target: MindPage.Target?, about e: Event, now: Int64) {
        let facts = harness.line(e.seq)?.facts ?? [:]
        let ruled = Set(Feelings.happenings(RulesBrain.read(e, facts: facts))).intersection(Feelings.words)
        let minded = MindPage.happening(heard, at: target)
        guard ruled != Set([minded].compactMap { $0 }) else { return }
        run([.record(Event(at: now, source: .boop, type: .heard, row: HeardRow(specificType: heard, about: e.seq, at: target)))])
        options.log("mind: read your words as \(heard.rawValue), not as the rules did")
        let hurt: Set<Feelings.Happening> = [.rudeWords, .frustrated]
        guard !ruled.isDisjoint(with: hurt), minded.map({ !hurt.contains($0) }) ?? true,
              let moved = rig.mood.latest(harness.log.view(now: now)), moved.about == e.seq else { return }
        let before = MoodOutput.value(rig.mood, harness.log.view(before: e), pack: core.config.pack)
        forceMood(before, by: "mind", who: "mind")
    }
}
