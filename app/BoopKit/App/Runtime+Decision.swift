import Foundation
import MellowHarness

// The brain: the rules, and the personality they lean by.
extension Runtime {
    /// Boop's mood now, as the log has it.
    var moodNow: String { MoodOutput.value(mood, harness.log.view(now: options.clock())) }

    /// Every pass the harness made: its app log line
    /// (the brain's only), its `debug.jsonl` lines, and what it means for
    /// push-to-talk's reply.
    func passed(_ pass: Harness.Pass) {
        let now = options.clock()
        if let line = Runtime.logLine(pass) { options.log(line) }
        debugWriter?.pass(pass, launchOptions: launchOptions, at: now)
        // Push-to-talk's reply: a reaction is one, and a pass on what you
        // said without one means none is coming.
        let reaction = pass.outputs.first { $0.name == MomentOutput.outputName && $0.result.ok }
        run(core.passed(about: pass.event?.seq, reacted: reaction != nil, at: now))
        writerPassed(pass)
        changed()
    }

    /// The app log's line for a pass the brain was asked, or held back for:
    /// its event's type and phase, the time and which outputs returned
    /// a result, never their messages. Nil for a forced pass.
    static func logLine(_ pass: Harness.Pass) -> String? {
        guard let e = pass.event else { return nil }
        let result = pass.dropped.map { "dropped: \($0)" } ?? pass.held.map { "held: \($0)" }
            ?? Harness.OutputRecord.names(pass.outputs)
        return "brain \(e.name) \(pass.latencyMs) ms → " + result
    }

    /// How the rules lean now: the chosen soul's heart (`Soul.temperament`),
    /// in Lively; nil for the pack's own, and with another brain in
    /// the rules' place. A change doesn't start a model request or replace
    /// the rules brain and its recent history.
    var soulTemperament: Temperament? { options.brain == nil ? soul.temperament : nil }

    func applyTemperament(_ choice: Temperament?) {
        guard effectiveTemperament != choice else { return }
        temperament.withLock { $0 = choice }
        crewFeelingSample = nil
        updateCrew(at: options.clock())
    }

    /// Standard or Lively now: this run's, else whether there's a tool to
    /// think with.
    var tier: Tier { tier(for: settings) }
    /// Quiet is a run's own (`--talk quiet`), or a hush's (`Core.quiet`).
    var talk: Talk { options.talk ?? .normal }

    /// The soul Boop talks in (`Soul`): the one chosen, in Lively;
    /// Standard's is the pack's own, and keeps the choice for later.
    var soul: Soul { soul(for: settings) }

    private func tier(for settings: AppSettings) -> Tier { options.tier ?? ((options.writer ?? settings.writer) == nil && options.writerModel == nil ? .standard : .lively) }
    func soul(for settings: AppSettings) -> Soul { rig.steering.soul(tier(for: settings) == .lively ? settings.soul : nil) }

    /// Whether Boop swears now: this run's, else the soul's.
    var swears: Bool { options.swearing ?? soul.swears }

    /// The speech made as Boop speaks (`LiveSpeaker`), which costs: Lively's
    /// alone. Standard has none, whatever key is saved, so nothing of it
    /// reaches a paid service; every line said out loud asks here.
    var liveSpeaker: LiveSpeaker? { tier == .lively ? player.speaker : nil }

    /// Whether a line is said in that speech now: Lively, a key that
    /// works, and the volume up. Otherwise the recorded takes say it
    /// (`NearestRecording`): with no key, or while
    /// speech is in trouble (a refused key, no credits left).
    var speaksLive: Bool { core.config.volume > 0 && speechTrouble == nil && (liveSpeaker?.ready ?? false) }

    /// The brain: the rules, or with `options.brain` that brain alone, or
    /// none. The chosen soul leans the rules (`soulTemperament`). On `home`.
    func useBrain() {
        let brain: (any Brain)?
        let said: String
        if let other = options.brain {
            brain = other()
            said = brain?.id ?? "none: nothing wakes it"
        } else {
            let rules = self.rules ?? rulesDecision()
            self.rules = rules
            brain = options.decisionModel.map { PageBrain($0, rules: rules, log: options.log) } ?? rules
            said = options.decisionModel.map { "\($0.id), with the rules behind it" } ?? rules.id
        }
        harness.use(brain)
        applyTemperament(soulTemperament)
        pipeline.brain = brain != nil
        options.log("brain " + said)
    }

    /// Runs the feelings on the pack's net, or on the tables written by
    /// hand: those too when the net can't be read. On `home`.
    func useFeelings(learned: Bool) {
        feelingsNet = nil
        if learned {
            do { feelingsNet = try FeelingsNet(steering: core.config.pack.directory.appendingPathComponent("steering")) } catch { options.log("feelings: \(error)") }
        }
        options.log("feelings: \(feelingsNet == nil ? "written by hand" : "learned")")
    }

    /// What makes this buddy's pages (`PageBuilder`), in numbers alone: it
    /// reads each event's line and the mood as a page is made. On `home`.
    func pageBuilder() -> PageBuilder {
        let h = harness, mood = rig.mood!, pack = core.config.pack
        let core = core
        var pages = PageBuilder(facts: { [weak h] in h?.line($0)?.facts },
                                seemed: { [weak h] e in
                                    // How the finished turn's agent read you, from its result card.
                                    guard let h, let key = TranscriptView.about(e, facts: h.line(e.seq)?.facts) else { return nil }
                                    return core.result(for: key)?.seemed
                                },
                                mood: { log, now in (MoodOutput.value(mood, log, pack: pack), MoodOutput.level(mood, log, before: now)) },
                                missesYou: { core.closeness()?.isLow ?? false },
                                standing: { [weak self] now in self?.standing(at: now) ?? Feelings.Standing() },
                                temperament: { [weak self] in self?.effectiveTemperament })
        pages.net = { [weak self] in self?.feelingsNet }
        return pages
    }

    /// What a page says in words, for a model that reads text.
    func pageWords() throws -> PageBuilder.Words {
        let h = harness, core = core
        return try PageBuilder.Words(steering: rig.steering, pack: core.config.pack, time: options.time, wall: { core.wall($0) },
                                     line: { [weak h] in h?.line($0) }, soul: { [weak self] in self?.soul })
    }

    /// The brain in the box, for this buddy. On `home`.
    func rulesDecision() -> RulesDecision {
        var pages = pageBuilder()
        // The page's words are only for a model that reads them.
        if options.decisionModel != nil {
            do { pages.words = try pageWords() } catch { options.log("steering: \(error)") }
        }
        return RulesDecision(seed: options.seed ^ UInt64(options.clock()), pages: pages)
    }

    /// How things stand at `now`, for the feelings brain (`Feelings.Standing`): the
    /// agents, your company today, closeness, the asks, the hour and the
    /// conditions true now. On `home`.
    func standing(at now: Int64) -> Feelings.Standing {
        var s = Runtime.standing(core: core, remembers: remembers, time: options.time, open: openConditions.open, at: now)
        // Talk as the setting has it, or quiet for a while (the hush).
        s.hushed = core.talk(talk, at: now) == .quiet
        return s
    }

    /// How things stand at `now`, by a core and its memory and the
    /// conditions `open`: a runtime's, or an eval's.
    public static func standing(core: Core, remembers: Memory?, time: LocalTime, open: [String: OpenConditions.Open] = [:],
                                at now: Int64) -> Feelings.Standing {
        var s = Feelings.Standing()
        s.open = open
        let agents = core.status(at: now, results: [:])
        s.busy = Actions.busy(agents)
        let today = remembers?.today
        s.untouchedMs = today?.untouchedMs(at: now)
        // The day's tallies carry your last touch across days and launches.
        s.sinceTouchedMs = today.flatMap { $0.awaySince == nil ? $0.touchedAt.map { max(0, now - $0) } : nil }
        s.hereMs = today?.hereSince.map { max(0, now - $0) }
        s.failedToday = today?.failed ?? 0
        s.closeness = core.closeness()?.value
        s.ledger = remembers?.invites.state
        s.minuteOfDay = time.minuteOfDay(core.wall(now))
        s.needsYou = core.needsYouShowing
        s.waiting = core.waiting
        s.onCall = core.along.onCall
        s.youSpeak = core.along.speaking
        return s
    }
}
