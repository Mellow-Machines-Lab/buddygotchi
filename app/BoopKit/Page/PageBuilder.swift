import Foundation
import MellowHarness

/// Makes the page (`Page`) for an event: the one place that gathers what a
/// decision or a line is made from. It reads the event, its line's facts,
/// the transcript and how things stand, all at one moment, on the
/// harness's queue; what comes after reads only the page.
public struct PageBuilder {
    /// The facts of an event's line, by its seq.
    let facts: (Int) -> [String: JSONValue]?
    /// How the finished turn's agent read you, from its result card.
    let seemed: (Event) -> Card.Seemed?
    /// The lasting mood now, and an upset's strength as the event came
    /// (`MoodOutput.level(_:_:before:)`).
    let mood: (LogView, Event?) -> (mood: String, level: Int)
    /// Whether closeness is low now (`Closeness.isLow`).
    let missesYou: () -> Bool
    /// How things stand at a time (`Feelings.Standing`); nil for a Boop
    /// with no feelings.
    let standing: ((Int64) -> Feelings.Standing)?
    let temperament: () -> Temperament?
    /// The net the feelings run on: the pack's.
    var net = CharacterPack.active.feelings
    /// Whether it means it at a run of pokes: the pack's.
    var manners = CharacterPack.active.manners
    /// What the page says in words; nil for the rules alone, which read none.
    var words: Words?

    /// Where the page's words come from.
    public struct Words {
        /// The pack's own name for the character, in every line.
        var name: String
        var templates: Page.Templates
        var line: (Int) -> Line?
        /// The chosen soul's PERSONALITY, and a mood's file.
        var personality: () -> String
        var mood: (String) -> String
        /// `14:05`, and `Thursday, 14:05`.
        var clock: (Int64) -> String
        var heading: (Int64) -> String
        /// Boop's day of a time, and when that day began.
        var today: (Int64) -> String, dawn: (Int64) -> Int64
        /// The writer's only: what the turn that an event tells of was about,
        /// by the event's seq, what Boop remembers, what it calls you,
        /// what it is doing now, and its colour.
        var agentTalk: (Int) -> PageFields.AgentTalk? = { _ in nil }
        var memory: () -> PageFields.Memory = { PageFields.Memory() }
        var callsThem: (LogView) -> String? = { _ in nil }
        var doing: (Int64) -> String? = { _ in nil }
        var looks: () -> String? = { nil }
    }

}

extension PageBuilder.Words {
    /// The words of `pack`, by its steering. Throws for a template that
    /// doesn't read. `soul`: the one chosen, else the pack's own.
    public init(steering: Steering, pack: CharacterPack, time: LocalTime, wall: @escaping (Int64) -> Int64,
                line: @escaping (Int) -> Line?, soul: @escaping () -> Soul? = { nil }) throws {
        self.init(name: pack.name, templates: try Page.Templates(steering), line: line,
                  personality: { (soul() ?? steering.soul(nil)).personality }, mood: { steering.mood($0, in: pack) },
                  clock: { time.clock(wall($0)) },
                  heading: { time.weekday(at: wall($0)) + ", " + time.clock(wall($0)) },
                  today: { time.boopDay(wall($0)) }, dawn: { time.boopDayStart($0, wall: wall) })
    }
}

extension PageBuilder {
    /// How far back RECENTLY goes, and how many lines it has at most.
    static let recentMs: Int64 = 3_600_000, recentMost = 20

    public func page(for event: Event, _ log: LogView) -> Page {
        let f = facts(event.seq) ?? [:]
        var read = RulesDecision.read(event, facts: f)
        // The agent read you as frustrated: a fact the mood map already
        // names, "the person sounding frustrated". It adds no move of its own.
        if f["outcome"] != nil, seemed(event) == .frustrated { read.cues.insert(.frustrated) }
        // You asked for this one fed up: it's done, but no proud Boop yet.
        if f[TranscriptView.fedUpFact]?.bool == true { read.cues.subtract([.longDone, .veryLongDone]) }
        // A quiet moment while closeness is low: Boop may start to miss you,
        // and your coming back is met lonely.
        let misses = missesYou()
        if misses, [.back, .backDays, .idle].contains(read.slot) {
            read.cues.insert(.missesYou)
            if read.slot == .back { read.slot = .backMissingYou }
        }
        let (current, level) = mood(log, event)
        if let asked = read.moodAsked { read.reply = asked.contains(current) ? "yes" : "no" }
        let style = temperament(), stands = standing?(log.now)
        let feelings = stands.map {
            net.feel(tokens(log, before: event.seq) + Feelings.tokens(read, at: event.at), now: max(log.now, event.at),
                          standing: $0, temperament: style)
        }
        if read.cues.contains(.threePokes), playsAlong(event, f, mood: current, standing: stands, temperament: style, log) { read.slot = .pokesPlay }
        // What it took as play wore nothing: the next is the run's first it means.
        let played = MoodOutput.played(in: event, facts: f, log)
        if played > 0 {
            read.inARow -= played
            if read.slot == .pokesMany, read.inARow <= MomentRule.fedUpFrom { read.slot = .pokes }
        }
        var page = Page(event: event, now: log.now, facts: f, read: read, mood: current, level: level, temperament: style,
                        standing: stands, feelings: feelings, said: Feelings.Speaking.said(log),
                        askedLately: RulesDecision.askedLately(log, at: event.at),
                        offeredLately: RulesDecision.askedLately(log, at: event.at, within: Feelings.offerRestMs, offers: true))
        if let words {
            page.templates = words.templates
            page.fields = fields(page, words, misses: misses, log)
        }
        return page
    }

    /// Whether Boop only play-acts at the run of pokes or shakes `e` is in,
    /// by the pack's manners: how it felt before the run, and the runs
    /// before it.
    func playsAlong(_ e: Event, _ f: [String: JSONValue], mood: String, standing: Feelings.Standing?, temperament: Temperament?, _ log: LogView) -> Bool {
        let start = e.at - (f["seconds"]?.int ?? 0) * 1000
        var tags = ["more"].filter { _ in (f["in_a_row"]?.int ?? 0) > MomentRule.fedUpFrom }
        if log.recent(within: Self.actedMs).contains(where: { $0.kind == Event.did && $0[MomentOutput.playedFact]?.bool == true }) { tags.append("acted") }
        var pokes = InARow(), runs: [Int64] = []
        for p in log.all(Event.kind(.poke, nil)) where p.at < start && start - p.at < Self.runsMs && Touch.Way(p) != .tickle {
            if pokes.add(.pokes, at: p.at) == MomentRule.fedUpFrom { runs.append(p.at) }
        }
        if start - (runs.last ?? .min / 2) >= Self.restedMs { tags.append("rested") }
        if runs.count >= 3 { tags.append("often") }
        if let standing {
            if standing.busy { tags.append("working") }
            let felt = net.feel(tokens(log, before: e.seq).filter { $0.at < start }, now: start, standing: standing, temperament: temperament)
            tags += Feelings.Feeling.allCases.filter { felt[$0] >= Feelings.shows }.map { "\($0)" }
        }
        return manners.way(.poked, tags, mood: mood) == "play"
    }

    /// How long a play-act keeps the next run from being one, how long after
    /// a run it has got over it, and how far back the runs are counted.
    static let actedMs: Int64 = 2 * 3_600_000, restedMs: Int64 = 3_600_000, runsMs: Int64 = 4 * 3_600_000

    /// The page's numbers in words.
    func fields(_ page: Page, _ words: Words, misses: Bool, _ log: LogView) -> PageFields {
        let stands = page.standing ?? Feelings.Standing()
        let feels = page.feelings.map { net.anchored($0, mood: page.mood, level: page.level) }
        return PageFields(
            personality: .init(name: words.name, text: Self.body(words.personality(), under: "PERSONALITY")),
            mood: .init(name: page.mood, level: page.level,
                        text: Self.moodText(page.mood, words),
                        feelings: feels.map { Feelings.inWords($0, mood: page.mood) } ?? "", missesYou: misses,
                        minutesSinceBoopSpoke: page.said.last.map { Int(max(0, page.now - $0.at) / 60_000) }),
            trueNow: .init(clock: words.heading(page.now), today: words.today(page.now), onCall: stands.onCall, personSpeaks: stands.youSpeak, hushed: stands.hushed,
                           raining: stands.open["rain"] != nil, agentsWork: stands.busy, waiting: stands.waiting,
                           limits: stands.limits.map(\.sentence)),
            recent: .init(rows: rows(before: page.event, words, log)),
            justHappened: .init(text: words.line(page.event.seq).map { ([$0.text] + $0.notes).joined(separator: "\n") } ?? "",
                                took: Self.took(page.facts)))
    }

    /// The writer's page for `event`: the decision's, as things stand now
    /// that Boop has reacted, with what only the writer may read and the
    /// line asked for (`wish`).
    func page(for event: Event, _ log: LogView, wish: PageFields.Wish) -> Page {
        var page = page(for: event, log)
        guard let words else { return page }
        let (current, level) = mood(log, nil)
        page.fields.mood.name = current
        page.fields.mood.level = level
        page.fields.mood.text = Self.moodText(current, words)
        page.fields.mood.feelings = feels(log).map { Feelings.inWords($0.feels, mood: current) } ?? ""
        page.fields.trueNow.callsThem = words.callsThem(log)
        page.fields.trueNow.doing = words.doing(log.now)
        page.fields.personality.looks = words.looks()
        page.fields.memory = words.memory()
        page.fields.agentTalk = words.agentTalk(event.seq) ?? PageFields.AgentTalk()
        page.fields.wish = wish
        let day = max(0, log.now - words.dawn(log.now))
        let lines = log.recent(within: day).reversed().lazy.compactMap(Self.wrote).prefix(Self.lastLines)
        page.fields.recent.lastLines = lines.isEmpty ? nil : lines.reversed().map { "\"\($0)\"" }.joined(separator: " ")
        page.rows = writerRows(besides: event, words, log)
        page.end = log.events.last?.seq ?? event.seq
        page.fields.show(page.rows, around: event.seq)
        return page
    }

    /// How many of its last lines the writer is shown again beside the line
    /// wanted: far up the page they are read, and copied.
    static let lastLines = 5

    /// The writer's line that `e` played, nil for anything else.
    static func wrote(_ e: Event) -> String? {
        guard e.kind == Event.did, e["by"]?.string == "mind", e.action == MomentOutput.outputName, let line = e["message"]?.string, !line.isEmpty else { return nil }
        return line
    }

    /// The day's rows for the writer, oldest first: the lines of the groups
    /// its template chose (`EventGroup`) but `event`'s own, Boop's words in full, and what each
    /// turn was about under its last line. A thing Boop did that takes time
    /// has its row where it ended, so nobody is told of one that never
    /// came to be as if it had.
    func writerRows(besides event: Event, _ words: Words, _ log: LogView) -> [Page.Row] {
        var rows: [Page.Row] = []
        let day = max(0, log.now - words.dawn(log.now))
        // Your hand came late to what an invite asked: that it was missed is taken back.
        var lateAt: Int64?
        let groups = words.templates.groups[.writer] ?? []
        for e in log.recent(within: day).reversed() where e.seq != event.seq && groups.contains(EventGroup(e)) {
            if e.type == .invite {
                let end = Moment.Invite.End(rawValue: e.specificType)
                if end == .missed, let at = lateAt, at - e.at < 60_000 { continue }
                lateAt = end == .late ? e.at : nil
            }
            // A few to spare: a row can settle later than its place here.
            guard rows.count < 2 * Page.rowsMost else { break }
            let at = "[\(words.clock(e.at))] "
            if e.kind == Event.did {
                let end = e["open"]?.bool == true ? log.ended(e.seq) : nil
                if let (did, inProgress) = log.shown(e) {
                    guard !did.isEmpty else { continue }
                    rows.append(Page.Row(seq: end?.seq ?? e.seq, text: at + Self.did(e, did, name: words.name).full + (inProgress ? " (in progress)" : "")))
                } else if let end, let did = e["message"]?.string, !did.isEmpty {
                    rows.append(Page.Row(seq: end.seq, text: at + Self.did(e, did, name: words.name).full + " It never got to show."))
                }
            } else if let line = words.line(e.seq) {
                let under = (words.agentTalk(e.seq)?.lines ?? []) + (Self.took(line.facts).map { [$0] } ?? [])
                rows.append(Page.Row(seq: e.seq, text: ([at + ([line.text] + line.notes).joined(separator: " ")] + under.map { "    " + $0 })
                    .joined(separator: "\n")))
            }
        }
        return rows.sorted { $0.seq < $1.seq }
    }

    /// How long a turn that ended took, and which failure in a row it is;
    /// nil for one under a minute, or no turn's end.
    static func took(_ facts: [String: JSONValue]) -> String? {
        guard let ms = facts["length_ms"]?.int, facts["outcome"] != nil, ms >= 60_000 else { return nil }
        let fails = facts[TranscriptView.failsInARowFact]?.int ?? 0
        return "It took \(ms / 60_000) min" + (fails > 1 ? ", and it is failure \(fails) in a row on this thread." : ".")
    }

    /// The lines before `event` of the groups the decision's template chose
    /// (`EventGroup`), oldest first, with what Boop said left out.
    func rows(before event: Event, _ words: Words, _ log: LogView) -> [String] {
        var rows: [String] = []
        let groups = words.templates.groups[.decision] ?? []
        for e in log.recent(within: Self.recentMs).reversed() where e.seq < event.seq && groups.contains(EventGroup(e)) {
            guard rows.count < Self.recentMost else { break }
            let at = "[\(words.clock(e.at))] "
            if e.kind == Event.did {
                guard let (did, inProgress) = log.shown(e), !did.isEmpty else { continue }
                rows.append(at + Self.did(e, did, name: words.name).plain + (inProgress ? " (in progress)" : ""))
            } else if let line = words.line(e.seq) {
                rows.append(at + ([line.text] + line.notes).joined(separator: " "))
            }
        }
        return rows.reversed()
    }

    /// What Boop did, without the words it said, and with them. A line of
    /// the writer's is its words alone; the rules' own has them in quotes.
    /// The reply the rules guessed at ("replying yes") is not in what the
    /// writer reads: it would answer the same, and it has read your words whole.
    static func did(_ e: Event, _ message: String, name: String) -> (plain: String, full: String) {
        if e["by"]?.string == "mind", e.action == MomentOutput.outputName {
            return ("\(name) said something.", "\(name) said: \"\(message)\"")
        }
        let full = message.replacing(/, replying [\w-]+/, with: "")
        guard let open = message.firstIndex(of: "\""), let close = message.lastIndex(of: "\""), open < close else { return (message, full) }
        var before = message[..<open].trimmingCharacters(in: .whitespaces)
        if before.hasSuffix(":") { before.removeLast() }
        if before.hasSuffix(" said") { before += " something" }
        return (before + message[message.index(after: close)...], full)
    }

    /// A mood's file, as both pages have it.
    static func moodText(_ mood: String, _ words: Words) -> String {
        body(words.mood(mood), under: "MOOD").replacingOccurrences(of: "{name}", with: words.name)
    }

    /// A steering text without its heading, which the template has.
    static func body(_ text: String, under heading: String) -> String {
        text.hasPrefix(heading + "\n") ? String(text.dropFirst(heading.count + 1)) : text
    }

    // MARK: What happened lately, for the feelings

    /// What happened lately, oldest first, before the event `seq` (all of
    /// it with none): the transcript is the feelings' only memory. Read
    /// back from the newest, only as far as the feelings go
    /// (`Feelings.mostTokens`).
    func tokens(_ log: LogView, before seq: Int? = nil) -> [Feelings.Token] {
        var back: [[Feelings.Token]] = [], count = 0
        let recent = log.recent(within: Feelings.windowMs)
        // What the writer read your words as, by the event they came with:
        // its reading stands in for the rules' key words.
        var heard: [Int: (WriterAnswer.Heard, WriterAnswer.Target?)] = [:]
        for e in recent where e.type == .heard {
            guard let about = e["about"]?.int, let read = WriterAnswer.Heard(rawValue: e.specificType) else { continue }
            heard[Int(about)] = (read, (e["at"]?.string).flatMap(WriterAnswer.Target.init(rawValue:)))
        }
        for e in recent.reversed() where !e.fromHarness && e.type != .heard && e.seq < (seq ?? .max) {
            guard count < Feelings.mostTokens else { break }
            var some = RulesDecision.tokens(of: e, facts: facts(e.seq))
            if let (read, at) = heard[e.seq] {
                some.removeAll { Feelings.words.contains($0.what) }
                if let what = WriterAnswer.happening(read, at: at) { some.append(Feelings.Token(what, at: e.at)) }
            }
            count += some.count
            back.append(some)
        }
        return back.reversed().flatMap { $0 }
    }

    /// What Boop feels now, by the feelings alone and leaning on the mood
    /// on the screen; nil with no feelings.
    func feels(_ log: LogView) -> (alone: Feelings.State, feels: Feelings.State)? {
        guard let standing else { return nil }
        let (current, level) = mood(log, nil)
        let alone = net.feel(tokens(log), now: log.now, standing: standing(log.now), temperament: temperament())
        return (alone, net.anchored(alone, mood: current, level: level))
    }
}
