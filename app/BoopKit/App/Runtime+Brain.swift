import Foundation
import MellowHarness

// The brain: the rules, Jev in their seats for its key, and how Jev does.
extension Runtime {
    /// Boop's mood now, as the log has it.
    var moodNow: String { MoodOutput.value(mood, harness.log.view(now: options.clock())) }

    /// Every pass the harness made: its app log line
    /// (the brain's only), its `debug.jsonl` lines, and what it means for
    /// push-to-talk's reply.
    func passed(_ pass: Harness.Pass) {
        let now = options.clock()
        observeJev(pass)
        if let line = Runtime.logLine(pass) { options.log(line) }
        // The head is logged only when it changes; the pass, HISTORY and NOW.
        debugWriter?.pass(pass, launchOptions: launchOptions, at: now)
        // Push-to-talk's reply: a reaction is one, and a pass on what you
        // said without one means none is coming.
        let reaction = pass.outputs.first { $0.name == MomentOutput.outputName && $0.result.ok }
        run(core.passed(about: pass.event?.seq, reacted: reaction != nil, at: now))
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

    /// Jev's key as Settings just saved it (nil when it was cleared);
    /// `BOOP_JEV_KEY` still wins. Used from the next event.
    public func reloadBrain(jevKey key: String?) {
        home.async { [self] in
            lively.setupRevision += 1
            installJevKey(options.readJevKey { key })
        }
    }

    /// Startup and a key saved in Settings take the same path. Respect an
    /// explicit Standard or a command-line choice, even with a saved key.
    private func installJevKey(_ value: String?) {
        let key = Keychain.cleaned(value)
        jevKey = .some(key.isEmpty ? nil : key)
        if !key.isEmpty, options.tier == nil, settings.tier == nil { saveSettings { $0.tier = .lively } }
        useBrain()
        writeBrief()
        if let newLineCases, fullVoice { prepareLines(only: newLineCases) }
        newLineCases = nil
        changed()
    }

    /// Only an active Lively profile can change. A change doesn't start a
    /// model request or replace the rules brain and its recent history.
    public func setTemperament(_ choice: Temperament) {
        home.async { [self] in
            guard let current = effectiveTemperament, current != choice else { return }
            saveSettings { $0.temperament = choice }
            applyTemperament(choice)
            writeBrief()
            changed()
        }
    }

    private func applyTemperament(_ choice: Temperament?) {
        guard effectiveTemperament != choice else { return }
        temperament.withLock { $0 = choice }
        liveLines?.temperament = choice ?? .cheeky
        crewFeelingSample = nil
        updateCrew(at: options.clock())
    }

    /// Standard or Lively now: this run's, else the setting's, else Standard.
    var tier: Tier { options.tier ?? settings.tier ?? .standard }

    /// Full voice (`LiveLines`) is Lively's, where speech can be made at
    /// all: the app, or a run that writes its audio to a folder.
    var fullVoice: Bool { tier == .lively && (options.liveSpeech || options.speechFolder != nil) }

    /// The brain for Jev's key as far as it's been read: the rules, with
    /// Jev in their seats when Boop is Lively and there's a key; with
    /// `alone`, the options' brain alone, or none. On `home`.
    func useBrain() {
        let key = options.alone || tier == .lively ? jevKey ?? nil : nil
        brainUses += 1
        let use = brainUses
        let brain: (any Brain)?
        let said: String
        let profile: Temperament?
        if options.alone {
            profile = nil
            brain = options.brain(key)
            said = brain?.id ?? "none: nothing wakes it"
        } else {
            let rules = self.rules ?? rulesBrain()
            self.rules = rules
            let jev = options.brain(key)
            profile = key != nil && jev != nil ? settings.temperament : nil
            brain = SeatedBrain(rules: rules, jev: jev) { [weak self] error in
                self?.home.async { [weak self] in self?.jevAnswered(error, use: use) }
            }
            said = rules.id + (jev.map { ", \($0.id) in its seats" } ?? "")
        }
        cancelCheck(\.jev)
        lively.jev = .configured()
        if tier == .lively, !options.alone {
            if jevKey == nil { lively.jev.readingKey = true }
            else if key == nil { lively.jev = .configured(.noKey) }
            else if profile == nil { lively.jev = .configured(.disabled) }
        } else { lively.jev = .configured(.disabled) }
        if fullVoice != speechEnabled {
            refreshSpeech()
        } else if !fullVoice { lively.speech = .configured(.disabled) }
        harness.use(brain)
        applyTemperament(profile)
        pipeline.brain = brain != nil
        trouble = nil
        jevFailedInARow = 0
        options.log("brain " + said)
    }

    /// How Jev did at a pass of the brain `use` installed: nil in time,
    /// else why not. Only Jev's trouble is shown, and only a key has any
    /// (`BrainTrouble`). On `home`.
    func jevAnswered(_ error: BrainError?, use: Int) {
        guard use == brainUses else { return }
        (jevFailedInARow, trouble) = BrainTrouble.after(error, previous: jevFailedInARow)
        if tier == .lively {
            cancelCheck(\.jev)
            lively.jev.record(error.map(LivelyResult.jev) ?? .success, at: livelyNow)
        }
        changed()
    }

    /// The brain in the box, for this buddy: it reads each event's line
    /// and the mood as a call is prepared. On `home`.
    func rulesBrain() -> RulesBrain {
        let h = harness, mood = rig.mood!, pack = core.config.pack
        let core = core
        return RulesBrain(pack: pack, facts: { [weak h] in h?.line($0)?.facts },
                          seemed: { [weak h] e in
                              // How the finished turn's agent read you, from its result card.
                              guard let h, let key = TranscriptView.about(e, facts: h.line(e.seq)?.facts) else { return nil }
                              return core.result(for: key)?.seemed
                          },
                          mood: { log, now in (MoodOutput.value(mood, log, pack: pack), MoodOutput.level(mood, log, before: now)) },
                          missesYou: { core.closeness()?.isLow ?? false },
                          standing: { [weak self] now in self?.standing(at: now) ?? Feelings.Standing() },
                          temperament: { [weak self] in self?.effectiveTemperament })
    }

    /// How things stand at `now`, for the feelings brain (`Feelings.Standing`): the
    /// agents, your company today, closeness, the asks and the hour. On `home`.
    func standing(at now: Int64) -> Feelings.Standing {
        Runtime.standing(core: core, remembers: remembers, time: options.time, at: now)
    }

    /// How things stand at `now`, by a core and its memory: a runtime's, or an eval's.
    public static func standing(core: Core, remembers: Memory?, time: LocalTime, at now: Int64) -> Feelings.Standing {
        var s = Feelings.Standing()
        let agents = core.status(at: now, results: [:])
        s.busy = Actions.busy(agents)
        s.freeMs = agents.compactMap(\.restingSince).max().map { max(0, now - $0) }
        let today = remembers?.today
        s.untouchedMs = ContextSection.untouchedMs(today, at: now)
        s.hereMs = today?.hereSince.map { max(0, now - $0) }
        s.failedToday = today?.failed ?? 0
        s.closeness = core.closeness()?.value
        s.ledger = remembers?.invites.state
        s.minuteOfDay = LocalTime.minutes(of: time.clock(core.wall(now)))
        return s
    }

    /// Reads Jev's key off `home`: a Keychain prompt
    /// there would stall every hook, tick and device message until it's
    /// answered. Then the brain is built with it. On `home`.
    func readJevKey() {
        guard jevKey == nil else { return }
        let read = options.readJevKey, stateDir = options.stateDir
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let key = read { Keychain.jevKey(account: Keychain.account(for: stateDir)) }
            self?.home.async { [weak self] in
                // Settings may already have installed a brain while the
                // startup read waited. Keep that brain too: rebuilding it
                // would discard any pass it has in flight.
                guard let self, jevKey == nil else { return }
                installJevKey(key)
            }
        }
    }
}
