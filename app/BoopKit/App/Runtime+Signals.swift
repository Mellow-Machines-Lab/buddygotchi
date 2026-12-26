import AgentHooks
import Foundation
import MellowHarness

// What Boop notices of your day on the Mac (`Signal`), into the
// transcript. On `home`.
extension Runtime {
    /// Logs `report` as a `signal` event: a condition's start or end is
    /// kept open or closed first (`OpenConditions`, in the key-value
    /// store), and a start of one already open, or an end of one that
    /// isn't, is dropped.
    func signal(_ report: Signal.Report) {
        let now = options.clock()
        // A dev line's alert has no card: Boop tells of it as soon as it may.
        if report.labels.sort == .alert {
            let key = "\(report.name) \(now)"
            if askedAlert(report, key: key, carded: false, at: now) { tellAlert(report, key: key, at: now) }
            return
        }
        let before = openConditions
        guard let r = openConditions.take(report, at: now) else { return }
        keepConditions(before)
        run(pipeline.signal(r, at: now))
    }

    /// Your alert (`Signal.Sort.alert`), its card about to show on the
    /// Mac: may it show, and are its words the writer's (`writerWords`, one
    /// voice, `oneVoice`: then the card plays no recorded take, and the
    /// writer is asked for its line as it shows, `alertShown`)? Only the
    /// card's own hush (`Core.agendaHeld`) holds it, and nothing is
    /// logged: a card that never shows leaves no trace. Held, why is said
    /// once for the card (`key`, its own, which says nothing of it), and
    /// the card asks again. Not `carded`: no card shows it, and Boop tells
    /// of it itself (`alertTold`), which its lying face down holds too.
    /// From any thread; `answer` on `home`.
    public func alert(_ report: Signal.Report, key: String, carded: Bool = true, answer: @escaping @Sendable (_ shows: Bool, _ writerWords: Bool) -> Void) {
        onHome { run, now in answer(run.askedAlert(report, key: key, carded: carded, at: now), run.alertWriterWords) }
    }

    /// Your alert `report` where no card shows it (Boop's body is the
    /// board): Boop tells of it in a Moment of its own (`tellAlert`).
    /// `spoken`: the alerts' own voice switch. From any thread.
    public func alertTold(_ report: Signal.Report, key: String, spoken: Bool = true) {
        onHome { $0.tellAlert(report, key: key, spoken: spoken, at: $1) }
    }

    /// The card of your alert `report` showed (`key`, the card's): its
    /// signal and its record are logged, once for the card, facts only
    /// (those of the card shown). `writerWords`: the card played no take,
    /// its words are the writer's (`alert(_:key:answer:)`), which is asked
    /// for a line if the card has a voice at all (`spoken`, the alerts'
    /// own switch); where the writer fails it (no line, or none in time),
    /// `fallback` plays the card's recorded take instead. From any thread.
    /// `settled`: no line of the writer's is owed any more but by
    /// `fallback` (it was said, dropped, or never asked for), so the card
    /// knows how long its line may still play.
    public func alertShown(_ report: Signal.Report, key: String, writerWords: Bool = false, spoken: Bool = true,
                           fallback: @escaping @Sendable () -> Void = {}, settled: @escaping @Sendable () -> Void = {}) {
        onHome { $0.shownAlert(report, key: key, writerWords: writerWords, spoken: spoken, fallback: fallback, settled: settled, at: $1) }
    }

    /// Runs `body` on `home`, at the clock's time then, unless the runtime
    /// is gone: an alert's card then gets no answer, and falls to its own
    /// stale rule.
    private func onHome(_ body: @escaping (Runtime, Int64) -> Void) {
        home.async { [weak self] in
            guard let self else { return }
            body(self, options.clock())
        }
    }

    /// Whether your alert's words are the writer's: in one voice, where its
    /// line is said in live speech. Said with the recorded takes, the
    /// card's own take is the line, at once: it says what the alert is.
    var alertWriterWords: Bool { oneVoice && speaksLive }

    func askedAlert(_ report: Signal.Report, key: String, carded: Bool = true, at now: Int64) -> Bool {
        guard NoticingRules.askedFacts(report) != nil else { return false }
        let faceDown = !carded && view.isFaceDown ? "\(name) lies face down" : nil
        guard let why = core.agendaHeld(waiting: core.crewWaits(at: now), at: now)?.description ?? faceDown else { return true }
        if alertHeld != "\(key) \(why)" {
            alertHeld = "\(key) \(why)"
            options.log("alert: \(report.name) held back, \(why)")
        }
        return false
    }

    /// Logs your alert, facts only, and its Moment with it: the rules make
    /// it as they do a noticing's (`NoticingRules.asked`), from the pack's
    /// `asked` rows, so the board gets a face, a line and the minutes, and
    /// never a word of the calendar's or the mail's.
    func tellAlert(_ report: Signal.Report, key: String, spoken: Bool = true, at now: Int64) {
        guard NoticingRules.askedFacts(report) != nil, alertShownKey != key else { return }
        alertShownKey = key
        tellsAlert = spoken ? .aloud : .shown
        let step = pipeline.signal(report, at: now)
        tellsAlert = nil
        run(step)
        // A Moment the rules make whole names no event: it's the one since.
        let told = step.recorded.first { $0.type == .signal }.map { e in
            harness.log.events.reversed().prefix { $0.seq > e.seq }.contains(where: NoticingRules.said)
        } ?? false
        options.log("alert: \(report.name) " + (told ? "told" : "not told: no line for it, or the board can't show it now"))
    }

    func shownAlert(_ report: Signal.Report, key: String, writerWords: Bool = false, spoken: Bool = true,
                    fallback: @escaping @Sendable () -> Void = {}, settled: @escaping @Sendable () -> Void = {}, at now: Int64) {
        guard var facts = NoticingRules.askedFacts(report), alertShownKey != key else { return settled() }
        alertShownKey = key
        let step = pipeline.signal(report, at: now)
        run(step)
        guard let e = step.recorded.first(where: { $0.type == .signal }) else { return settled() }
        options.log("alert: \(report.name) shows")
        // Its piece said: the speaking head counts it as said
        // (`Feelings.Speaking.said`), so no musing comes on top of it. In
        // one voice it said nothing: the writer's line about it, or its
        // silence, is what the head counts.
        if writerWords { facts[NoticingRules.writerWordsFact] = true }
        run([.record(Event.did("\(name) showed your alert's card on the Mac", for: e.seq,
                               action: NoticingRules.askedAction, by: "rule", facts: facts, at: now))])
        // Its words, the writer's: through the speaking head like any moment,
        // as important (you asked for it), from its facts alone. Where the
        // head gives it none (a call, you speaking, a hush), it has none.
        guard writerWords, spoken, let moment = WriterAnswer.yourAlert(report, name: name), writerSpeaks(.always, at: now) else { return settled() }
        // One owed before it that never came plays its take now.
        if writerAlertOwed?.fellBack == false { writerAlertFallBack("another alert came") }
        writerAlertOwed = (e.seq, now, fallback, settled, false)
        writerConsider(e, facts: [:], left: MomentOutput.Withheld(about: e, routine: false, noticed: moment, kind: .always))
    }

    /// The writer failed your alert's line (`writerAlertOwed`): the card's
    /// recorded take plays instead, once, as a reminder's nudge does
    /// (`writerRemind`), and a line of the writer's that comes later is dropped.
    func writerAlertFallBack(_ why: String) {
        guard var owed = writerAlertOwed, !owed.fellBack else { return }
        owed.fellBack = true
        writerAlertOwed = owed
        options.log("writer: no line for it (\(why)), the recorded one plays")
        owed.fallback()
    }

    /// An alert whose line hasn't come by `writerRemindMs` falls back now;
    /// one that fell back is forgotten once its line can't come any more
    /// (it waited its turn, then was asked for). At each tick.
    /// Your alert's line is owed no more, and wasn't fallen back on: said,
    /// or dropped as the moment got no words.
    func writerAlertSettled() {
        guard let owed = writerAlertOwed else { return }
        writerAlertOwed = nil
        if !owed.fellBack { owed.settled() }
    }

    func writerAlertLate(at now: Int64) {
        guard let owed = writerAlertOwed else { return }
        if !owed.fellBack, now - owed.at >= Self.writerRemindMs { writerAlertFallBack("none in time") }
        if owed.fellBack, now - owed.at > 2 * Self.writerWordsFreshMs { writerAlertOwed = nil }
    }

    /// At launch, once what the last run left open is closed: each source
    /// starts its reader, and its reports come here on `home`, until the
    /// readers stop.
    func startSources() {
        sourcesStarted = true
        for source in options.sources {
            source.start { [weak self] report in
                self?.home.async { [weak self] in
                    guard let self, sourcesStarted else { return }
                    signal(report)
                }
            }
        }
        tellWeather()
        tellLimits()
        noteSourcesReading(at: options.clock())
    }

    /// Every tick once your idle time is known (the app's, or a dev
    /// line's), and at once at a lock or a sleep: one look at you at the
    /// Mac (`MacNow`), shared by every watch that goes by it: your work
    /// stretch's, and each started reader's (`ReadingSource.look`).
    func lookAtTheMac(at now: Int64, idleMs: Int64) {
        let mac = MacNow(at: now, idleMs: idleMs, locked: presence.lockedAt != nil, asleep: presence.asleepAt != nil)
        var reports = stretchWatch.reports(mac)
        if sourcesStarted {
            for source in options.sources { reports += source.look(mac) }
        }
        reports.forEach(signal)
    }

    /// Hands the limits' reader who works and whose limits it may read, at
    /// every tick: it looks only when that matters. How each agent stands
    /// comes back here.
    func tellLimits() {
        guard sourcesStarted, let reader = options.sources.lazy.compactMap({ $0 as? LimitsReader }).first else { return }
        let working = Set(core.sessions.values.filter { $0.turn.startedAt != nil }.map(\.agent))
        reader.tell(.init(on: Set(Agent.allCases.filter(settings.readsLimits)), working: working, marks: .init(rig.steering.manners))) { [weak self] stands in
            self?.home.async { [weak self] in
                guard let self, core.limits != stands else { return }
                core.limits = stands
                changed()
            }
        }
        for (agent, at) in core.limitHits where at > limitsHurried[agent] ?? .min {
            limitsHurried[agent] = at
            reader.hurry(agent)
        }
    }

    /// Hands the weather's reader the city in the settings
    /// (`AppSettings.weatherAt`). What finding a new one came to comes
    /// back here, and is kept.
    func tellWeather() {
        let at = settings.weatherAt
        for case let reader as WeatherReader in options.sources {
            reader.setCity(at?.city, place: at?.place) { [weak self] city, lookup in
                self?.home.async { [weak self] in self?.weatherLookedUp(city, lookup) }
            }
        }
    }

    /// What finding `city` came to, kept for the next launch and Settings,
    /// unless you've typed another since.
    func weatherLookedUp(_ city: String, _ lookup: WeatherSource.Lookup) {
        guard settings.weatherCity == city else { return }
        saveSettings {
            switch lookup {
            case .found(let place): $0.weatherPlace = place
            case .notFound: $0.weatherNotFound = city
            }
        }
        tellWeather()
        changed()
    }

    /// At quit: each source stops its reader. What it left open stays
    /// open, for the next launch to close.
    func stopSources() {
        guard sourcesStarted else { return }
        sourcesStarted = false
        for source in options.sources { source.stop() }
        sourcesRunning = [:]
    }

    /// Every tick: since when each source's reader has read
    /// (`ReadingSource.reading`), with no break; one that doesn't read
    /// now is left out.
    func noteSourcesReading(at now: Int64) {
        guard sourcesStarted else { return }
        for source in options.sources {
            let name = source.source.name
            if !source.reading {
                sourcesRunning[name] = nil
            } else if sourcesRunning[name] == nil {
                sourcesRunning[name] = now
            }
        }
    }

    /// At launch: every condition the last run left open ends now
    /// (`unseen`: `launch`); its source starts it again if it's still true.
    func closeConditionsLeftOpen() {
        let before = openConditions
        logEnds(openConditions.atLaunch(), before: before, at: options.clock(), why: "left open by the last run")
    }

    /// Every tick: a condition open past its longest believable length
    /// ends (`unseen`: `stale`).
    func closeStaleConditions(at now: Int64) {
        guard !openConditions.open.isEmpty else { return }
        let before = openConditions
        logEnds(openConditions.stale(at: now), before: before, at: now, why: "open too long")
    }

    private func logEnds(_ ends: [Signal.Report], before: OpenConditions, at now: Int64, why: String) {
        keepConditions(before)
        for end in ends {
            options.log("signals: \(end.name) ended, \(why)")
            run(pipeline.signal(end, at: now))
        }
    }

    /// Keeps the open conditions in the key-value store, if they changed
    /// from `before`.
    private func keepConditions(_ before: OpenConditions) {
        guard openConditions != before else { return }
        do { try openConditions.save(to: keyValues) } catch { options.log("signals: can't keep the open conditions: \(error)") }
    }
}
