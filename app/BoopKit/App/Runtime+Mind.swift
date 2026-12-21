import Foundation
import MellowHarness

// The mind (`LiveMind`): which tool it thinks with, the rows it reads, when
// it's woken and what its answer does. All on `home`.
extension Runtime {
    /// A line the mind wrote plays only this soon after its event: later,
    /// the moment has passed and the line is dropped. Past the wake's
    /// own wait (`LiveMind.waitSeconds`), so an answer in time is fresh.
    static let mindFreshMs: Int64 = 12_000
    /// The shortest time between two idle musings.
    static let mindMuseMs: Int64 = 12 * 60_000
    /// The shortest time between two wakes for your hand on Boop: with
    /// the line only shown, one in ten minutes; in one voice, where the
    /// mind is Boop's only voice, one in 30 s, so the first touch after
    /// half a minute's quiet always gets a reflex, a stroking hand a word
    /// now and then, and never one at each stroke. An upset Boop may
    /// answer each touch (`mindConsider`).
    static let mindTouchMs: Int64 = 10 * 60_000, mindTouchOneVoiceMs: Int64 = 30_000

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
    }

    /// The page that opens a session. On `home`.
    func mindSeed(_ page: String) -> String {
        let lately = (remembers?.digests ?? []).filter(\.active).suffix(3).map(LiveLines.lately)
        let today = options.time.boopDay(options.wallClock())
        return MindPage.seed(name: name, mind: page, personality: briefPersonality, notes: memory.written().notes.map(\.text), lately: lately,
                             moods: remembers?.moods(before: today) ?? [], today: "\(options.time.weekday(of: today)) \(today)")
    }

    /// The tool chosen in Settings (nil for none), from the next moment.
    public func setMind(_ tool: MindTool?) {
        home.async { [self] in
            guard settings.mind != tool else { return }
            saveSettings { $0.mind = tool }
            useMind()
            changed()
        }
    }

    /// Every event's line, as the transcript shows it, is a row for the
    /// next wake: the mind reads what the brain read, and nothing more,
    /// but the gist of your prompt or of the agent's last message, which
    /// follows its reading's line (`mindHeardText`).
    func mindRow(_ e: Event, _ line: Line) {
        guard let liveMind, !e.fromHarness else { return }
        liveMind.row("[\(options.time.clock(core.wall(e.at)))] " + line.text)
        line.notes.forEach { liveMind.row("    " + $0) }
        if let type = e.type, let gist = mindGists.removeValue(forKey: Self.mindGistKey(type, session: e.session)) { liveMind.row(gist) }
    }

    /// Whether Boop may say a line now, by the rules: never over a request
    /// that needs you, on a call, while you speak, or past the hour's lines.
    /// A `reflex` (your hand, in one voice) isn't one of the hour's lines.
    func mindMaySpeak(at now: Int64, reflex: Bool = false) -> Bool {
        guard !core.needsYouShowing, !core.along.onCall, !core.along.speaking, talk != .quiet else { return false }
        return reflex || LiveLines.held(liveLines?.said, at: core.wall(now)) == nil
    }

    /// One voice: exactly while the mind can speak out loud for Boop, a
    /// mind chosen, not resting (`LiveMind.resting`) and its line said
    /// aloud (`mindAloud`). Then every word and sound of Boop's own voice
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

    /// Whether a line of the mind's is said out loud now: wherever speech
    /// can be made and heard. Out loud is the usual way, since a sign alone
    /// is easy to miss; with no speech key, or while speech is in trouble
    /// (a refused key, no credits left), the line only shows, and the mind
    /// is asked for one that fits the sign.
    var mindAloud: Bool { core.config.volume > 0 && speechTrouble == nil && (speaker?.ready ?? false) }

    /// What a hook's text was about, for the mind alone: the start of your
    /// prompt or of the agent's last message, on one line, with anything
    /// shaped like a secret taken out before it's cut, so no half of one
    /// gets past. It goes to the mind's session, which is your own agent
    /// tool, and nowhere else: never to the transcript, the brain or the
    /// memory. It waits for its reading's line, the row it belongs under
    /// (`mindRow`); a reading dropped drops it (`mindGistDropped`).
    static let mindGist = 160
    func mindHeardText(_ text: PromptIntake.Text, agent: String, session: String?) {
        guard liveMind != nil else { return }
        let (label, words, kind): (String, String, Event.Kind) = switch text {
        case .prompt(let p): ("    the person asked \(agent)", p, .prompt)
        case .message(let m): ("    \(agent)'s last words", m, .lastMessage)
        }
        let line = Scrubber.scrub(words).split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        guard !line.isEmpty else { return }
        mindGists[Self.mindGistKey(kind, session: session)] = "\(label): \(line.count > Self.mindGist ? String(line.prefix(Self.mindGist)) + "..." : line)"
    }

    /// A reading that came too late logs no line: its gist goes with it.
    func mindGistDropped(_ kind: Event.Kind, session: String?) {
        mindGists[Self.mindGistKey(kind, session: session)] = nil
    }

    static func mindGistKey(_ kind: Event.Kind, session: String?) -> String { "\(kind.rawValue) \(session ?? "")" }

    /// After a pass: what Boop did goes in as a row, and the mind is woken
    /// if the event is worth words (`MindPage.moment`).
    func mindPassed(_ pass: Harness.Pass) {
        guard let liveMind, let e = pass.event, pass.dropped == nil else { return }
        let did = pass.outputs.first { $0.name == MomentOutput.outputName && $0.result.ok }
        if let did, !did.result.message.isEmpty { liveMind.row("    \(name) reacted: \(did.result.message)") }
        let facts = harness.line(e.seq)?.facts ?? [:]
        let fails = facts[TranscriptView.failsInARowFact]?.int ?? 0
        if let ms = facts["length_ms"]?.int, facts["outcome"] != nil, ms >= 60_000 {
            liveMind.row("    it took \(ms / 60_000) min" + (fails > 1 ? ", and it is failure \(fails) in a row on this thread" : ""))
        }
        // The rules left this pass's words to the mind (`mindVoiced`).
        let left = mindLeft?.about.seq == e.seq ? mindLeft : nil
        if left != nil { mindLeft = nil }
        mindConsider(e, facts: facts, left: left)
    }

    /// The rules left a moment's words to the mind, in one voice
    /// (`MomentOutput.toMind`). A pass's moment is woken for as its pass
    /// ends (`mindPassed`), with its rows; one the rules made whole, with
    /// no pass (your lock's bye, another buddy's wave, a working
    /// check-in's beat), on the next turn of `home`.
    func mindVoiced(_ left: MomentOutput.Withheld) {
        mindLeft = left
        home.async { [weak self] in
            guard let self, mindLeft == left else { return }
            mindLeft = nil
            mindConsider(left.about, facts: harness.line(left.about.seq)?.facts ?? [:], left: left)
        }
    }

    /// Whether `e` wakes the mind, and if so, queues it: at what is
    /// important or unusual (`MindPage.moment`), and in one voice wherever
    /// the rules left their words to it (`left`, `MindPage.voiced`).
    func mindConsider(_ e: Event, facts: [String: JSONValue], left: MomentOutput.Withheld?) {
        guard let liveMind else { return }
        let found = MindPage.moment(e, facts: facts, name: name) ?? left.map { left in
            (moment: MindPage.voiced(e, facts: facts, name: name, routine: left.routine) + (left.context.map { ". " + $0 } ?? ""), words: false)
        }
        guard let (moment, words) = found else { return }
        let now = options.clock()
        if e.type == .checkIn {
            // A musing is never due: with no room for it now, there's none.
            if let last = mindMusedAt, now - last < Self.mindMuseMs { return }
            guard mindMaySpeak(at: now), liveMind.held(at: now, words: false) == nil else { return }
            mindMusedAt = now
            return mindWake(e, moment: moment, words: false, at: now)
        }
        // Your hand gets a line now and then, not at every stroke: its
        // face is the rules', and a line each time is chatter. An upset
        // Boop always may answer it, since that is making up.
        if Touch(e) != nil || MindPage.touches.contains(RulesBrain.read(e, facts: facts).slot) {
            let upset = [MomentRule.cross, MomentRule.sad].contains(MoodOutput.value(rig.mood, harness.log.view(now: now), pack: core.config.pack))
            let rest = oneVoice ? Self.mindTouchOneVoiceMs : Self.mindTouchMs
            if !upset, let last = mindTouchedAt, now - last < rest { return }
            mindTouchedAt = now
        }
        // Your words waiting aren't pushed out by a moment that isn't them.
        guard mindWaiting?.words != true || words else { return }
        mindWaiting = (e, moment, words, now)
        mindTryWaiting(at: now)
    }

    /// The moment waiting (`mindWaiting`), woken for now if the mind may
    /// be: at once, at each tick, and as an answer comes. A moment that
    /// comes while an answer is on its way, or just after a wake, waits
    /// those few seconds instead of being lost (a third failed turn right
    /// after a third failed check), the newest only; one that waits past
    /// `mindFreshMs` has passed, and one the mind rests from is dropped.
    func mindTryWaiting(at now: Int64) {
        guard let liveMind, let w = mindWaiting else { return }
        let why = now - w.at > Self.mindFreshMs ? "the moment has passed" : liveMind.held(at: now, words: w.words)
        if let why, LiveMind.soon.contains(why) { return }
        mindWaiting = nil
        if why == nil { mindWake(w.e, moment: w.moment, words: w.words, at: now) }
    }

    /// Wakes the mind at `now` for `e`, with how Boop feels now.
    private func mindWake(_ e: Event, moment: String, words: Bool, at now: Int64) {
        guard let liveMind else { return }
        let log = harness.log.view(now: now)
        let mood = MoodOutput.value(rig.mood, log, pack: core.config.pack), level = MoodOutput.level(rig.mood, log)
        let heart = MindPage.heart(mood: mood, level: level, feelings: rules?.feels(log)?.feels, name: name)
        liveMind.wake(at: now, day: options.time.boopDay(options.wallClock()), heart: heart, moment: moment, words: words,
                      maySpeak: mindMaySpeak(at: now, reflex: mindReflex(e)), aloud: mindAloud) { [weak self] reply in
            self?.home.async { [weak self] in
                guard let self else { return }
                if let reply { mindAnswered(reply, about: e, words: words, askedAt: now) }
                mindTryWaiting(at: options.clock())
            }
        }
    }

    /// The mind's answer: its reading of your words goes into the
    /// transcript, where the feelings read it, and its line is said as a
    /// small Moment of its own, if it's still fresh and Boop may speak.
    func mindAnswered(_ reply: MindPage.Reply, about e: Event, words: Bool, askedAt: Int64) {
        let now = options.clock()
        if words, let heard = reply.heard { mindHeard(heard, at: reply.at, about: e, now: now) }
        if let note = reply.note { noted(note, by: "mind", at: now) }
        guard let line = reply.say else { return }
        guard now - askedAt <= Self.mindFreshMs else { return options.log("mind: its line came too late, so it's dropped") }
        let reflex = mindReflex(e)
        guard mindMaySpeak(at: now, reflex: reflex) else { return options.log("mind: the rules keep quiet now, so its line is dropped") }
        // Never the same words twice running, nor over a line just said.
        if let last = mindSaid, last.words == line || now - last.at < LiveLines.breathMs { return }
        let loud = mindAloud
        // Shown only, the line must be one a sign draws.
        guard loud || MindPage.mayBeSaid(line, most: MindPage.spokenMost) else { return options.log("mind: its line can't be shown, so it's dropped") }
        // Out loud, the whole line and its short form on the sign, if a sign draws one; shown only, what fits the sign.
        let effects = core.mindSays(line, sign: reply.sign, face: reply.face, aloud: loud, touch: Touch(e) != nil, for: e.seq, at: now)
        guard !effects.isEmpty else { return }
        mindSaid = (line, now)
        if !reflex { liveLines?.used(at: core.wall(now)) }
        options.log("mind: \(loud ? "says" : "shows") a line")
        run(effects)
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
        var data: [String: JSONValue] = ["about": .int(Int64(e.seq))]
        if let target { data["at"] = .string(target.rawValue) }
        run([.record(Event(at: now, source: .boop, type: .heard, specificType: heard.rawValue, data: data))])
        options.log("mind: read your words as \(heard.rawValue), not as the rules did")
        let hurt: Set<Feelings.Happening> = [.rudeWords, .frustrated]
        guard !ruled.isDisjoint(with: hurt), minded.map({ !hurt.contains($0) }) ?? true,
              let moved = rig.mood.latest(harness.log.view(now: now)), moved.about == e.seq else { return }
        let before = MoodOutput.value(rig.mood, harness.log.view(before: e), pack: core.config.pack)
        forceMood(before, by: "mind", who: "mind")
    }
}
