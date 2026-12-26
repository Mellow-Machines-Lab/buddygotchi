import AgentHooks
import Foundation
import MellowHarness

/// Boop's memory, run on the pipeline: readers of the transcript, fed
/// every event as it's logged with the line the brain read for it, the day's
/// (`MemoryReader`: your company, the day's tallies and the XP caps), the dream's
/// (`DreamReader`: everything since the last dream), the daily counts'
/// (`CountsReader`), the invites' (`InviteReader`) and your usual's
/// (`NormalsReader`). A dream updates the
/// memory from everything since its checkpoint: it makes the dream (tags
/// and a sentence, for the telling), runs the dream's write to
/// `MEMORY.md`, and starts the span again. It dreams when you press `d`
/// on the dashboard, once a sleep when Boop has been asleep with no agent
/// working for `nightSleepMs` if that began at night or `daySleepMs` if it
/// began by day, and at once when it hasn't in `fallbackMs`; each only with something
/// new, and one at a time. The dream is kept in the key-value store
/// (`dream.last`) and logged as a `dream` event at the next tick, for the
/// view to tell; the moment that tells it, once it has played, marks it
/// told. Attached where the
/// pipeline is made, so the app, `--headless` and the evals all have it.
/// Touched on the harness's queue, but for the write, which asks the
/// writer off it and lands its edits back on it (`queue`).
public final class Memory: @unchecked Sendable {
    public let store: KeyValueStore
    public let reader: MemoryReader
    public let runner: Checkpointed<MemoryReader>
    public let dreamReader: DreamReader
    public let dreams: Checkpointed<DreamReader>
    /// The day's counts (`daily-counts.jsonl`), and the settings and growth
    /// they keep as they stand, the runtime's; nil where there are none.
    public let counts: Checkpointed<CountsReader>
    public var countsSample: (() -> (quiet: Bool, volume: Int, level: Int))?
    /// What Boop knows of its invites (`InviteLedger`).
    public let invites: Checkpointed<InviteReader>
    /// Your usual, which remarks compare now with (`Normals`).
    public let normals: Checkpointed<NormalsReader>
    /// When today's row was last looked at, and last written, and as what.
    private var countsCheckedAt: Int64?
    private var countsWrittenAt: Int64?
    private var countsWritten: DayCounts?
    /// The digests as read, so a check-in doesn't decode the file each time
    /// it asks. Every write here clears it.
    private var digestsKept: [DayDigest]?
    /// Today's row goes to the file this often.
    public static let countsEveryMs: Int64 = 60_000
    /// A row whose minutes alone moved, as they do every minute you're at
    /// the Mac, goes no more often than this, or with the next other change.
    public static let minutesEveryMs: Int64 = 600_000
    /// Whether Boop is asleep and no agent works: the pipeline's, once
    /// attached (`Pipeline.asleepAndIdle`).
    var asleep: () -> Bool = { false }
    /// Whether you're away from the Mac: the pipeline's view's, once
    /// attached. A sleep you're away for is one sleep, an agent's turn in
    /// it or not.
    var away: () -> Bool = { false }
    /// A dream is being made: its write hasn't landed yet.
    public private(set) var dreaming = false
    /// Boop dreamed in this sleep already; and since when it has been
    /// asleep and idle, nil while it isn't.
    var dreamtThisSleep = false
    var sleepingSince: Int64?
    /// How many times you've asked Boop to forget: a write or a line asked
    /// for before the last one doesn't land.
    private var forgets = 0
    /// How long Boop is asleep and idle, from a start at night, before it
    /// dreams by itself: a coffee break at 22:05 is no sleep, whatever the
    /// clock says. It's the start that counts, not the hour of the check: a
    /// night that ends at 8:00 is a night, and an evening past 22:00 isn't.
    public static let nightSleepMs: Int64 = 2 * 3_600_000
    /// From a start by day, a sleep this long is a real one. A shorter one, your lunch,
    /// dreams nothing, so a dream is never told at a lunch hello.
    public static let daySleepMs: Int64 = 5 * 3_600_000
    /// A span this long with something new dreams at once, whatever Boop
    /// is doing: two days.
    public static let fallbackMs: Int64 = 48 * 3_600_000
    weak var harness: Harness?
    let note: (String) -> Void
    let time: LocalTime
    /// The dream's model and its prompt (the pack's `memory/nightly-instructions.md`), the memory
    /// files and the queue the dream's write lands on (the harness's): with
    /// none, no written memory.
    let writer: (@Sendable () -> DreamModel?)?
    let prompt: String
    let files: MemoryStore?
    let queue: DispatchQueue?

    public init(store: KeyValueStore, time: LocalTime, writer: (@Sendable () -> DreamModel?)? = nil, prompt: String = "", files: MemoryStore? = nil,
                queue: DispatchQueue? = nil, places: Places = Places(background: true),
                note: @escaping (String) -> Void = { _ in }) {
        self.store = store
        self.note = note
        self.time = time
        self.writer = writer
        self.prompt = prompt
        self.files = files
        self.queue = queue
        // Both readers run on the same queue as live alerts. Reuse the session
        // cache so a cloud-only Git HEAD can never hold up a turn or replay.
        reader = MemoryReader(time: time, place: places.place)
        runner = Checkpointed(reader, store: store, time: time, note: note)
        dreamReader = DreamReader(time: time, place: places.place)
        dreams = Checkpointed(dreamReader, store: store, time: time, note: note)
        counts = Checkpointed(CountsReader(time: time) { row in
            do { try files?.keep(row) } catch { note("memory: can't write the daily counts: \(error)") }
        }, store: store, time: time, note: note)
        invites = Checkpointed(InviteReader(), store: store, time: time, note: note)
        normals = Checkpointed(NormalsReader(), store: store, time: time, note: note)
        // A memory from before dreams had spans starts its span where the
        // day's reader is, so the first dream covers what comes after.
        if dreams.state == nil, let day = runner.day { dreams.begin(at: runner.seq, day: day, state: DreamReader.Span()) }
        // So do the counts: they start where the day's reader is.
        if counts.state == nil, let day = runner.day { counts.begin(at: runner.seq, day: day, state: counts.reader.open(day: day, carry: nil)) }
        // And the invites.
        if invites.state == nil, let day = runner.day { invites.begin(at: runner.seq, day: day, state: InviteLedger()) }
        // And your usual.
        if normals.state == nil, let day = runner.day { normals.begin(at: runner.seq, day: day, state: normals.reader.open(day: day, carry: nil)) }
    }

    /// What the dream's model was asked, and its answer, nil for none.
    public struct Night: Sendable {
        public var day: String
        public var page: String
        public var reply: String?
        /// The notes the page held, by day, as their files hold them: the
        /// ones its write takes out.
        public var notes: [String: [String]]
        /// Recently's line when the answer gives none that passes: the
        /// dream's own sentence, which is always true.
        public var fallback: String
        public var ms: Int
    }

    /// The span's digest, with a writer to read it.
    func digest(of dream: Dream, tallies: MemoryReader.Tallies) -> DayDigest? {
        guard writer != nil else { return nil }
        let day = dream.covers ?? dream.day
        return DayDigest.from(day: day, weekday: time.weekday(of: day), tallies: tallies, first: tallies.firstYours.map(time.clock) ?? "",
                              last: tallies.lastYours.map(time.clock) ?? "",
                              strokedAt: tallies.strokedAM.map(time.clock) ?? "",
                              journal: tallies.journal.map { (at: $0.at, line: $0.line) })
    }

    /// Keeps the span's digest (`memory-days.json`).
    func keepDigest(of dream: Dream, tallies: MemoryReader.Tallies) {
        guard let files, let digest = digest(of: dream, tallies: tallies) else { return }
        keep(files.days().keeping(digest))
    }

    /// The page that asks the model to write the memory again for
    /// `dream`, from its span's `tallies` and transcript lines and the
    /// notes left since the last dream, with no answer yet. Nil with no
    /// writer. On the queue: it reads the files the queue writes.
    public func question(_ dream: Dream, tallies: MemoryReader.Tallies) -> Night? {
        guard writer != nil, let files, let tonight = digest(of: dream, tallies: tallies) else { return nil }
        let range = dream.range ?? "\(dream.weekday) \(dream.day)"
        let today = time.day(Int64(Date().timeIntervalSince1970 * 1000))
        var read: [String: [String]] = [:]
        for day in files.noteDays() where day <= today { read[day] = files.notes(day: day) }
        let notes = read.keys.sorted().flatMap { day in (read[day] ?? []).map { "\(day) \($0)" } }
        let input = DreamWrite.Input(memory: files.written(), day: tonight.day, weekday: tonight.weekday,
                                     facts: DreamWrite.certain(tallies, range: range), notes: notes,
                                     transcript: tallies.journal.map { .init(at: $0.at, line: $0.line) })
        return Night(day: tonight.day, page: DreamWrite.page(input, prompt: prompt), reply: nil, notes: read,
                     fallback: "\(Self.weekdays(range)): \(dream.sentence).", ms: 0)
    }

    /// `night` with the model's answer to its page: off the queue, as the
    /// model takes minutes. It touches no file.
    public func answer(_ night: Night) async -> Night {
        let started = Date()
        var night = night
        night.reply = prompt.isEmpty ? nil : await writer?()?.run(night.page)
        night.ms = Int(Date().timeIntervalSince(started) * 1000)
        return night
    }

    /// A span's dates as Recently's line names them, its day said already:
    /// "Friday", "Thursday to Saturday".
    static func weekdays(_ range: String) -> String {
        range.components(separatedBy: " to ").map { String($0.split(separator: " ").first ?? "") }.joined(separator: " to ")
    }

    /// What the dream's answer makes of `memory`: nothing written. With no
    /// answer, or one that doesn't read, the memory as it is with the day's
    /// own line in Recently.
    public static func edits(_ night: Night, to memory: WrittenMemory) -> (next: WrittenMemory, report: DreamWrite.Report, read: Bool) {
        if let reply = night.reply, let (next, report) = DreamWrite.read(reply, memory: memory, day: night.day, fallback: night.fallback) {
            return (next, report, true)
        }
        var next = memory
        next.recently.removeAll { $0.day == night.day }
        next.recently = Array(([WrittenMemory.Day(day: night.day, text: night.fallback)] + next.recently)
            .sorted { $0.day > $1.day }.prefix(WrittenMemory.recentDays))
        return (next, DreamWrite.Report(kept: memory.notes.map(\.id)), false)
    }

    /// The dream's write to `MEMORY.md` as it is now (a hand edit meanwhile
    /// counts), with a `memory` event saying what changed, never the text.
    /// The notes it read go; with no answer they wait for the next dream.
    @discardableResult
    public func apply(_ night: Night) -> DreamWrite.Report? {
        guard let files else { return nil }
        let (next, report, read) = Self.edits(night, to: files.written())
        do { try files.keep(next, day: night.day) } catch { note("memory: can't write \(WrittenMemory.fileName): \(error)") }
        var days = files.days()
        let texts = next.notes.map(\.text)
        days.signs = days.signs.filter { texts.contains($0.key) }.merging(report.signs) { _, new in new }
        keep(days)
        files.removeNotes(read ? night.notes : [:], today: night.day)
        if let h = harness {
            func ids(_ xs: [Int]) -> [String] { xs.map { "m\($0)" } }
            let row = MemoryRow(day: night.day, kept: ids(report.kept), added: ids(report.added), dropped: ids(report.dropped),
                                dayLine: report.day, read: read, ms: night.ms,
                                refused: report.refused.map { .init(line: $0.line, why: $0.why) })
            h.emit(Event(at: h.clock.now(), source: .boop, type: .memory, row: row))
        }
        note("memory: the dream's write for \(night.day)\(read ? "" : " (no answer)"): \(report.added.count) added, "
             + "\(report.dropped.count) dropped, \(report.kept.count) kept, \(report.refused.count) refused")
        return read ? report : nil
    }

    /// Feeds it every event the pipeline logs, and ticks it before every
    /// input, on the harness's wall clock; asks the pipeline whether Boop
    /// is asleep and no agent works.
    public func attach(to pipeline: Pipeline) {
        let h = pipeline.harness
        harness = h
        asleep = { [weak pipeline, weak h] in
            guard let pipeline, let h else { return false }
            return pipeline.asleepAndIdle(at: h.clock.now())
        }
        away = { [weak pipeline] in pipeline?.view.away ?? false }
        pipeline.beforeInput.append { [weak self, weak h] _ in
            guard let self, let h else { return }
            tick(wall: h.clock.wall())
        }
        h.on("*") { [weak self, weak h] e in self?.heard(e, line: h?.line(e.seq)) }
    }

    /// The newest dream, told or not.
    public var dream: Dream? { Dream.last(in: store) }
    /// Today's tallies so far.
    public var today: MemoryReader.Tallies? { runner.state }
    /// Everything since the last dream.
    public var span: DreamReader.Span? { dreams.state }

    func heard(_ e: Event, line: Line?) {
        // The moment that tells the dream played through.
        if e.kind == Event.ended, e.action == MomentOutput.outputName, e["outcome"]?.string == "done", let h = harness,
           let about = e.about.flatMap({ h.log.event($0) })?.about, let day = h.line(about)?.facts["dream_day"]?.string {
            told(day)
        }
        recordFelt(e)
        recordNotice(e)
        keepNote(e)
        keepMood(e)
        // The dream's first.
        dreams.feed(e, line: line)
        runner.feed(e, line: line)
        counts.feed(e, line: line)
        invites.feed(e, line: line)
        normals.feed(e, line: line)
    }

    /// A note left for the next dream goes into the day's notes: the
    /// writer's or an agent's (`noted`), and what an agent's result card
    /// asked Boop to remember.
    func keepNote(_ e: Event) {
        guard let files else { return }
        let note: (text: String, by: String)?
        switch e.type {
        case .noted?: note = (e["text"]?.string).map { ($0, e["by"]?.string ?? "mind") }
        case .card?: note = (e["remember"]?.string).map { ($0, e["agent"]?.string ?? "agent") }
        default: note = nil
        }
        guard let note else { return }
        do { try files.keep(note: note.text, by: note.by, at: time.clock(e.at), day: time.boopDay(e.at)) } catch {
            self.note("memory: can't write the day's notes: \(error)")
        }
    }

    /// A mood that moved goes into `MOOD.md`.
    func keepMood(_ e: Event) {
        guard let files, e.kind == Event.did, e.action == MoodOutput.outputName, e["ok"]?.bool == true, let to = e["to"]?.string else { return }
        do { try files.keep(mood: to, from: e["from"]?.string, at: time.clock(e.at), day: time.boopDay(e.at)) } catch {
            note("memory: can't write \(MemoryStore.moodFile): \(error)")
        }
    }

    /// The moods of the days before `today`, newest first, a line each.
    public func moods(before today: String) -> [String] {
        (files?.moodDays() ?? []).filter { $0.day < today }.prefix(3).map { "\(time.weekday(of: $0.day)): \($0.text)" }
    }

    // MARK: Memory you feel

    /// A note Boop may bring up: its line in the pet's voice, and the note.
    public struct Felt: Equatable, Sendable {
        public var line: String, note: String
        public init(line: String, note: String) {
            self.line = line
            self.note = note
        }
    }

    /// A note brought up isn't again for this many days, whatever the line
    /// or the note's words the nightly write gives it since.
    public static let feltAgainDays = 14

    func keep(_ days: MemoryStore.Days) {
        digestsKept = nil
        do { try files?.keep(days) } catch { note("memory: can't write the digests: \(error)") }
    }

    /// What Boop may bring up at `ms`: the lines that fit the low sign
    /// (`NoteRules.signMax` characters), those of the notes brought up longest ago first, none in `feltAgainDays`. When one comes is the idle
    /// beat's (`IdleBeat`).
    public func felt(at ms: Int64) -> [Felt] {
        guard let files else { return [] }
        let signs = files.days().signs
        guard !signs.isEmpty else { return [] }
        let shown = feltShown(), today = time.boopDay(ms)
        guard let now = LocalTime.dayNumber(today) else { return [] }
        func age(_ note: String) -> Int {
            shown.filter { $0.key == note || DreamWrite.rewords($0.key, note) }.compactMap { LocalTime.dayNumber($0.value) }.max().map { now - $0 } ?? .max
        }
        return files.written().notes.compactMap { n -> (felt: Felt, age: Int)? in
            guard let line = signs[n.text], !line.isEmpty, line.count <= NoteRules.signMax else { return nil }
            let age = age(n.text)
            return age < Self.feltAgainDays ? nil : (Felt(line: line, note: n.text), age)
        }.sorted { $0.age > $1.age }.map(\.felt)
    }

    /// The day each note was last brought up (`felt`, in the key-value store).
    func feltShown() -> [String: String] {
        store.string("felt").flatMap { try? JSONDecoder().decode([String: String].self, from: Data($0.utf8)) } ?? [:]
    }

    /// Keeps a note brought up once its moment has played through, as a
    /// dream is told: the react output's `did` names it, and a moment cut
    /// short leaves it to offer again.
    func recordFelt(_ e: Event) {
        guard e.kind == Event.ended, e.action == MomentOutput.outputName, e["outcome"]?.string == "done",
              let note = e.about.flatMap({ harness?.log.event($0) })?["felt"]?.string else { return }
        keepShown(note, at: e.at)
    }

    func keepShown(_ note: String, at ms: Int64) {
        let today = time.boopDay(ms), now = LocalTime.dayNumber(today) ?? 0
        // Past its rest a note is as good as never brought up, so those go.
        var shown = feltShown().filter { LocalTime.dayNumber($0.value).map { now - $0 < Self.feltAgainDays } ?? false }
        shown[note] = today
        keepJSON(shown, as: "felt", "the note brought up")
    }

    // MARK: What it noticed

    /// The days kept, for what's noticed from them.
    public var digests: [DayDigest] {
        if let digestsKept { return digestsKept }
        let kept = files?.days().digests ?? []
        digestsKept = kept
        return kept
    }

    /// When each notice last played, by its key (`Notices.Notice.key`), in
    /// the key-value store.
    public func noticesShown() -> [String: Int64] {
        store.string("notices").flatMap { try? JSONDecoder().decode([String: Int64].self, from: Data($0.utf8)) } ?? [:]
    }

    /// Whether `thread` finished a turn since the last dream, which the
    /// digests can't say yet.
    public func onLately(_ thread: String) -> Bool { (span?.tallies.threads[thread] ?? 0) > 0 }

    /// Keeps a notice played once its moment has played through, as a dream
    /// is told: a moment cut short leaves it to offer again. Those past the
    /// longest rest go.
    func recordNotice(_ e: Event) {
        guard e.kind == Event.ended, e.action == MomentOutput.outputName, e["outcome"]?.string == "done",
              let key = e.about.flatMap({ harness?.log.event($0) })?["notice_key"]?.string else { return }
        keepNotice(key, at: e.at)
    }

    func keepNotice(_ key: String, at ms: Int64) {
        let longest = Int64(Notices.Kind.allCases.map(\.restDays).max() ?? 1) * 86_400_000 * 2
        var shown = noticesShown().filter { ms - $0.value < longest }
        shown[key] = ms
        keepJSON(shown, as: "notices", "the notice")
    }

    /// Keeps what the writer's line just brought up, by its facts
    /// (`MomentOutput.Withheld.brings`): its Moment is the core's own, with
    /// no `ended` in the log to wait for.
    func keepBrought(_ facts: [String: JSONValue], at ms: Int64) {
        if let note = facts["felt"]?.string { keepShown(note, at: ms) }
        if let key = facts["notice_key"]?.string { keepNotice(key, at: ms) }
    }

    /// A value in the key-value store, as JSON.
    private func keepJSON(_ value: some Encodable, as key: String, _ what: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        do { try store.set([key: String(decoding: data, as: UTF8.self)]) } catch { note("memory: can't keep \(what): \(error)") }
    }

    /// Opens the next day once the last is over; dreams when it should;
    /// and logs a dream not yet logged.
    public func tick(wall: Int64) {
        runner.tick(wall: wall)
        dreams.tick(wall: wall)
        counts.tick(wall: wall)
        invites.tick(wall: wall)
        normals.tick(wall: wall)
        keepCounts(wall: wall)
        let now = harness?.clock.now() ?? wall
        let sleeping = asleep()
        if !sleeping, !away() { dreamtThisSleep = false }
        sleepingSince = sleeping ? sleepingSince ?? now : nil
        if let span, span.new, !dreaming {
            if now - (span.since ?? now) >= Self.fallbackMs {
                dream(at: now, why: "it hasn't dreamed in two days")
            } else if let since = sleepingSince, !dreamtThisSleep,
                      now - since >= (Days.dayPart(at: wall - (now - since), time: time) == "night" ? Self.nightSleepMs : Self.daySleepMs) {
                dream(at: now, why: "asleep, and no agent works")
            }
        }
        guard var dream = dream, !dream.told, !dream.logged, let h = harness else { return }
        dream.logged = true
        save(dream)
        h.emit(dream.event(at: h.clock.now()))
        note("memory: dreamed about \(dream.about ?? dream.weekday) (\(dream.day)): \(dream.sentence)")
    }

    /// Today's row in the file, at most every `countsEveryMs`, with the
    /// settings and growth as they stand.
    func keepCounts(wall: Int64, now: Bool = false) {
        guard let files, let sample = countsSample?(), let state = counts.state else { return }
        // Quiet stays on for the day once it has been on.
        let quiet = sample.quiet || state.row.quiet == true
        if state.row.quiet != quiet || state.row.volume != sample.volume || state.row.level != sample.level {
            counts.update {
                $0.row.quiet = quiet
                $0.row.volume = sample.volume
                $0.row.level = sample.level
            }
        }
        if !now, let at = countsCheckedAt, wall - at < Self.countsEveryMs, wall >= at { return }
        countsCheckedAt = wall
        let row = (counts.state ?? state).counted
        guard row != countsWritten else { return }
        if !now, let written = countsWritten, row.withoutMinutes == written.withoutMinutes,
           let at = countsWrittenAt, wall - at < Self.minutesEveryMs, wall >= at { return }
        do {
            try files.keep(row)
            (countsWritten, countsWrittenAt) = (row, wall)
        } catch { note("memory: can't write the daily counts: \(error)") }
    }

    /// Dreams now, debug mode's `dream_now` (the dashboard's `d`): as Boop
    /// would asleep, logged at the next tick, its write landing when the
    /// writer answers. Nothing new since the last dream, or a dream still
    /// being made, and it doesn't.
    public func dreamNow(at now: Int64) {
        guard !dreaming else { return note("memory: a dream is being made already") }
        guard span?.new == true else { return note("memory: nothing new since the last dream") }
        dream(at: now, why: "asked")
    }

    /// The dream of everything since the last: kept with its digest, to be
    /// logged and told; the span started again (the checkpoint moved); then
    /// the write, live, off the harness's queue. One at a time.
    public var afterDream: (@Sendable () async -> Void)?

    func dream(at now: Int64, why: String) {
        guard let span, let dream = dreamReader.dream(span, now: now) else { return }
        save(dream)
        keepDigest(of: dream, tallies: span.tallies)
        dreamtThisSleep = true
        dreams.update { $0 = DreamReader.Span(since: now) }
        note("memory: dreaming (\(why)) about \(dream.about ?? dream.weekday)")
        guard let queue else { return }
        dreaming = true
        let asked = forgets
        // The page is read here, on the queue the files are written on; only the model's answer is waited for off it.
        let question = question(dream, tallies: span.tallies)
        Task { [weak self] in
            let night: Night? = if let question { await self?.answer(question) } else { nil }
            await self?.afterDream?()
            queue.async { [weak self] in
                guard let self else { return }
                if let night {
                    if asked == self.forgets { self.apply(night) } else { self.note("memory: you asked Boop to forget, so the dream's write for \(night.day) is dropped") }
                }
                self.dreaming = false
            }
        }
    }

    /// What dreaming now would do, with nothing committed: the dream, and
    /// the writer's edits to `MEMORY.md` as it is (kept, updated, added,
    /// dropped, refused) with the file before and after. The checkpoint,
    /// the key-value store, `MEMORY.md` and the transcript are left as
    /// they are. Without a writer, the dream alone.
    public struct Preview: Sendable {
        public var dream: Dream?
        public var report: DreamWrite.Report?
        public var before: String?
        public var after: String?
    }

    /// The dream dreaming now would make and its question (`question`),
    /// on the queue; nil with nothing to dream. The answer is the caller's
    /// to wait for (`answer`), then `preview(_:answered:)` reads it.
    public func previewQuestion(at now: Int64) -> (dream: Dream, night: Night?)? {
        guard let span, let dream = dreamReader.dream(span, now: now) else { return nil }
        return (dream, question(dream, tallies: span.tallies))
    }

    /// What `night`'s answer would make of `MEMORY.md` as it is now, on the queue.
    public func preview(_ dream: Dream, answered night: Night?) -> Preview {
        guard let files, let night else { return Preview(dream: dream) }
        let before = files.written()
        let (after, report, read) = Self.edits(night, to: before)
        return Preview(dream: dream, report: read ? report : nil, before: before.markdown, after: after.markdown)
    }

    /// The events the files hold after either checkpoint, read as they
    /// came: a launch after a crash or a quit catches up through the same
    /// readers, each event with its line, the harness's as it read the log
    /// back (`lines`), or none for one older than that.
    public func catchUp(_ events: [Event], lines: (Int) -> Line? = { _ in nil }) {
        for e in events {
            let line = lines(e.seq)
            if e.seq > runner.seq { runner.feed(e, line: line, live: false) }
            if e.seq > dreams.seq { dreams.feed(e, line: line, live: false) }
            if e.seq > counts.seq { counts.feed(e, line: line, live: false) }
            if e.seq > invites.seq { invites.feed(e, line: line, live: false) }
            if e.seq > normals.seq { normals.feed(e, line: line, live: false) }
        }
    }

    /// At launch, once caught up: your time at the Mac stops at the last
    /// event read. A quit or a restart logs no away, and it may have been
    /// hours; your next event starts it again.
    public func launched() {
        runner.update { $0.leftTheMac() }
        dreams.update { $0.tallies.leftTheMac() }
        counts.update { $0.leftTheMac() }
    }

    /// Where the readers read from, the earliest of their checkpoints.
    public var seq: Int { min(runner.seq, dreams.seq, counts.seq, invites.seq, normals.seq) }
    public var from: String { [runner.day, dreams.day, counts.day, invites.day, normals.day].compactMap { $0 }.min() ?? "" }

    /// The transcript starting again, its files gone: all its checkpoints
    /// follow it back.
    public func follow(transcriptAt seq: Int) {
        runner.follow(transcriptAt: seq)
        dreams.follow(transcriptAt: seq)
        counts.follow(transcriptAt: seq)
        invites.follow(transcriptAt: seq)
        normals.follow(transcriptAt: seq)
    }

    /// At launch: a dream not yet told whose event has left the log is
    /// logged again at the next tick, so a weekend away still hears it.
    public func relog(unlessIn log: LogView) {
        guard var dream = dream, !dream.told, dream.logged,
              !log.events.contains(where: { $0.type == .dream && $0["day"]?.string == dream.day }) else { return }
        dream.logged = false
        save(dream)
    }

    /// Forgets what's behind the notes you asked Boop to forget, so the next
    /// dream's write can't make them again: the span's journal and counts,
    /// the digests', and that each note gone was brought up. What it counts
    /// of its care stays (`MemoryReader.Tallies.forgotten`). Call it with
    /// `MEMORY.md` already as you left it.
    public func forgetAboutYou() {
        forgets += 1
        dreams.update { $0.tallies = $0.tallies.forgotten }
        // The notices' rests name threads: they go, and may come again.
        do { try store.set(["notices": "{}"]) } catch { note("memory: can't forget the notices: \(error)") }
        guard let files else { return }
        digestsKept = nil
        do { try files.forgetLearned() } catch { note("memory: can't write the digests: \(error)") }
        let notes = Set(files.written().notes.map(\.text))
        let shown = feltShown().filter { notes.contains($0.key) }
        keepJSON(shown, as: "felt", "the notes brought up")
    }

    func told(_ day: String) {
        guard var dream = dream, dream.day == day, !dream.told else { return }
        dream.told = true
        save(dream)
    }

    func save(_ dream: Dream) {
        do { try dream.save(in: store) } catch { note("memory: can't keep the dream: \(error)") }
    }
}
