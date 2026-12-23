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
        // A dev line's alert has no card: it shows as soon as it may.
        if report.labels.sort == .alert {
            let key = "\(report.name) \(now)"
            if askedAlert(report, key: key, at: now) { shownAlert(report, key: key, mindWords: alertMindWords, at: now) }
            return
        }
        let before = openConditions
        guard let r = openConditions.take(report, at: now) else { return }
        keepConditions(before)
        run(pipeline.signal(r, at: now))
    }

    /// Your alert (`Signal.Sort.alert`), its card about to show on the
    /// Mac: may it show, and are its words the mind's (`mindWords`, one
    /// voice, `oneVoice`: then the card plays no recorded take, and the
    /// mind is asked for its line as it shows, `alertShown`)? Only the
    /// card's own hush (`Core.agendaHeld`) holds it, and nothing is
    /// logged: a card that never shows leaves no trace. Held, why is said
    /// once for the card (`key`, its own, which says nothing of it), and
    /// the card asks again. From any thread; `answer` on `home`.
    public func alert(_ report: Signal.Report, key: String, answer: @escaping @Sendable (_ shows: Bool, _ mindWords: Bool) -> Void) {
        onHome { run, now in answer(run.askedAlert(report, key: key, at: now), run.alertMindWords) }
    }

    /// The card of your alert `report` showed (`key`, the card's): its
    /// signal and its record are logged, once for the card, facts only
    /// (those of the card shown). `mindWords`: the card played no take,
    /// its words are the mind's (`alert(_:key:answer:)`), which is asked
    /// for a line if the card has a voice at all (`spoken`, the alerts'
    /// own switch); where the mind fails it (no line, or none in time),
    /// `fallback` plays the card's recorded take instead. From any thread.
    /// `settled`: no line of the mind's is owed any more but by
    /// `fallback` (it was said, dropped, or never asked for), so the card
    /// knows how long its line may still play.
    public func alertShown(_ report: Signal.Report, key: String, mindWords: Bool = false, spoken: Bool = true,
                           fallback: @escaping @Sendable () -> Void = {}, settled: @escaping @Sendable () -> Void = {}) {
        onHome { $0.shownAlert(report, key: key, mindWords: mindWords, spoken: spoken, fallback: fallback, settled: settled, at: $1) }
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

    /// Whether your alert's words are the mind's: in one voice, where its
    /// line is said in live speech. Said with the recorded takes, the
    /// card's own take is the line, at once: it says what the alert is.
    var alertMindWords: Bool { oneVoice && speaksLive }

    func askedAlert(_ report: Signal.Report, key: String, at now: Int64) -> Bool {
        guard Noticings.askedFacts(report) != nil else { return false }
        guard let why = core.agendaHeld(waiting: core.crewWaits(at: now), sample: reactionPreviewID != nil, at: now) else { return true }
        if alertHeld != "\(key) \(why)" {
            alertHeld = "\(key) \(why)"
            options.log("alert: \(report.name) held back, \(why)")
        }
        return false
    }

    func shownAlert(_ report: Signal.Report, key: String, mindWords: Bool = false, spoken: Bool = true,
                    fallback: @escaping @Sendable () -> Void = {}, settled: @escaping @Sendable () -> Void = {}, at now: Int64) {
        guard var facts = Noticings.askedFacts(report), alertShownKey != key else { return settled() }
        alertShownKey = key
        let step = pipeline.signal(report, at: now)
        run(step)
        guard let e = step.recorded.first(where: { $0.type == .signal }) else { return settled() }
        options.log("alert: \(report.name) shows")
        // Its piece said: the speaking head counts it as said
        // (`Feelings.Speaking.said`), so no musing comes on top of it. In
        // one voice it said nothing: the mind's line about it, or its
        // silence, is what the head counts.
        if mindWords { facts[Noticings.mindWordsFact] = true }
        run([.record(Event.did("\(name) showed your alert's card on the Mac", for: e.seq,
                               action: Noticings.askedAction, by: "rule", facts: facts, at: now))])
        // Its words, the mind's: through the speaking head like any moment,
        // as important (you asked for it), from its facts alone. Where the
        // head gives it none (a call, you speaking, a hush), it has none.
        guard mindWords, spoken, let moment = MindPage.yourAlert(report, name: name), mindSpeaks(.always, at: now) else { return settled() }
        // One owed before it that never came plays its take now.
        if mindAlertOwed?.fellBack == false { mindAlertFallBack("another alert came") }
        mindAlertOwed = (e.seq, now, fallback, settled, false)
        mindConsider(e, facts: [:], left: MomentOutput.Withheld(about: e, routine: false, noticed: moment, kind: .always))
    }

    /// The mind failed your alert's line (`mindAlertOwed`): the card's
    /// recorded take plays instead, once, as a reminder's nudge does
    /// (`mindRemind`), and a line of the mind's that comes later is dropped.
    func mindAlertFallBack(_ why: String) {
        guard var owed = mindAlertOwed, !owed.fellBack else { return }
        owed.fellBack = true
        mindAlertOwed = owed
        options.log("mind: no line for your alert (\(why)), the recorded one plays")
        owed.fallback()
    }

    /// An alert whose line hasn't come by `mindRemindMs` falls back now;
    /// one that fell back is forgotten once its line can't come any more
    /// (`mindFreshMs`). At each tick.
    /// Your alert's line is owed no more, and wasn't fallen back on: said,
    /// or dropped as the moment got no words.
    func mindAlertSettled() {
        guard let owed = mindAlertOwed else { return }
        mindAlertOwed = nil
        if !owed.fellBack { owed.settled() }
    }

    func mindAlertLate(at now: Int64) {
        guard let owed = mindAlertOwed else { return }
        if !owed.fellBack, now - owed.at >= Self.mindRemindMs { mindAlertFallBack("none in time") }
        if owed.fellBack, now - owed.at > Self.mindFreshMs { mindAlertOwed = nil }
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

    /// Hands the weather's reader the city in the settings
    /// (`WeatherReader.setCity`), with where it was found; none for one
    /// Open-Meteo didn't find. What finding a new one came to comes back
    /// here, and is kept.
    func tellWeather() {
        let city = settings.weatherCity == settings.weatherNotFound ? nil : settings.weatherCity
        for case let reader as WeatherReader in options.sources {
            reader.setCity(city, place: settings.weatherPlace) { [weak self] city, lookup in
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
