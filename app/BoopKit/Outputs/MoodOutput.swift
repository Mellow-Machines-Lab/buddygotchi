import Foundation
import MellowHarness

/// Boop's mood: MellowHarness's `Choice`, its value the latest change in the log. MOOD in
/// The brain's state is the mood's file from the next pass, and the device gets
/// its face in the next `state` (the runtime's rule on the change). The brain may
/// keep the mood or move it to any other lasting mood of the pack: which
/// fits NOW is the steering's to say. Two things are code's, never the brain's:
/// a mood fading once it has lasted its minutes (`fade`), and how cross a
/// levelled mood is (`level`).
public enum MoodOutput {
    public static let outputName = "mood"

    /// The change that brought the mood it has: its latest from another
    /// mood, a level's steps aside.
    static func entered(_ mood: Choice, _ log: LogView) -> Event? {
        log.lastDid(mood.name) {
            $0["ok"]?.bool == true && $0["to"]?.string != nil && $0["voice"]?.string == mood.voice && $0["from"]?.string != $0["to"]?.string
        }
    }

    /// Why the mood is what it is, for the person: its latest change's
    /// cause, from the event that change answered (`for`) and that event's
    /// line, `line`. `Narration.mood` makes the sentence ("Boop is lonely. You
    /// came back after 26 hours away."). A fade says so, and a moment that
    /// told a dream says how it slept (`Narration.slept`), unless it was a
    /// touch that upset it: that is the reason itself. Nil before any
    /// change, for a change nothing caused (the dashboard's), or once that
    /// event has left the log.
    public static func reason(_ mood: Choice, _ log: LogView, line: (Int) -> Line?) -> Narration? {
        guard let latest = mood.latest(log) else { return nil }
        if latest[fadeFact]?.bool == true { return Narration(cause: "It settled by itself after a while.") }
        if latest[closerFact]?.bool == true { return Narration(cause: "You two have had time together again.") }
        // A step your making up took off keeps the upset's own cause: the
        // card says what the step did beside it (`easedByYou`).
        let about = latest[easedFact] != nil ? entered(mood, log)?.about : latest.about ?? entered(mood, log)?.about
        guard let seq = about, let cause = log.event(seq) else { return nil }
        var line = line(seq)
        if line?.facts[TranscriptView.dreamToldFact] != nil {
            let to = value(mood, log)
            guard isUpset(to, pack: .active), cause.type == .poke || cause.type == .gesture else { return Narration.slept(to) }
            line?.facts[TranscriptView.dreamToldFact] = nil
        }
        return Narration.of(cause, line: line)
    }

    /// The board's caption when the pass answering `now` really moved the
    /// mood: nil for no move, or a move this pass didn't make (a fade, a
    /// level's step).
    public static func boardFact(_ mood: Choice, _ log: LogView, now: Event?, pack: CharacterPack) -> String? {
        guard let now, let latest = mood.latest(log), latest.about == now.seq, latest["level"] == nil,
              let to = latest["to"]?.string, let settled = pack.settled(to) else { return nil }
        return Narration.moodMoved(pack.restingFace(settled), name: pack.name)
    }

    /// The resting mood, the pack's `default_mood`: a new state directory
    /// starts in it, a saved word Boop doesn't know reads as it, and every
    /// mood fades toward it.
    public static var initial: String { CharacterPack.active.defaultMood }

    /// Staying in `mood`: when what just happened is no reason to leave it.
    static func stay(_ mood: String) -> Option {
        Option(mood, "Stay \(mood): what just happened is no reason to leave it, whatever face it gets. No change is fine.")
    }

    /// The mood that's offered only when `mayMiss` says so: missing you
    /// comes of closeness, never of a quiet spell. While closeness is low
    /// it's where Boop rests, in place of the resting mood; code counts its
    /// level from closeness and ends it (`Runtime.moodRules`).
    public static let missing = "lonely"

    /// The `mood` question's options for `mood`: stay, then every other
    /// lasting mood with its meaning, `missing` only when `mayMiss`.
    public static func options(from mood: String, in pack: CharacterPack = .active, mayMiss: Bool = true, held: Set<String> = []) -> [Option] {
        [stay(mood)] + pack.options.filter { $0.name != mood && (mayMiss || $0.name != missing) && !held.contains($0.name) }
    }

    /// Whether Boop may start to miss you at `now`: only while closeness
    /// is `low` (`Closeness.isLow`). A forced pass (no `now`) never offers
    /// it: the dashboard and a demo set a mood itself (`change`).
    public static func mayMiss(_ now: Event?, low: Bool) -> Bool { now != nil && low }

    /// Boop's mood as MellowHarness's `Choice`: its question, offered stay
    /// and every other lasting mood (`options(from:)`), and the line a
    /// change shows, in `pack`. `mayMiss` is whether `missing` is offered,
    /// from the event answered and the log; `held`, the moods a strong
    /// upset doesn't offer there (`held(from:level:cues:pack:)`).
    public static func choice(pack: CharacterPack = .active, mayMiss: @escaping (Event?, LogView) -> Bool = { _, _ in true },
                              held: @escaping (String, Event?, LogView) -> Set<String> = { _, _, _ in [] }) -> Choice {
        Choice(name: outputName, start: pack.defaultMood, question: "After what just happened, what is \(pack.name)'s mood?",
                      about: "the JUST HAPPENED and RECENTLY sections", judgeBy: "the MOOD section, and what each choice says of itself",
                      said: { from, to in "\(pack.name)'s mood changed: \(from) → \(to)." },
                      options: { current, now, log in
                          let from = pack.settled(current) ?? pack.defaultMood
                          return options(from: from, in: pack, mayMiss: mayMiss(now, log), held: held(from, now, log))
                      })
    }

    /// The mood as the log has it: the choice's value, a face's name
    /// (a log from before the lasting moods were these) read as the one it
    /// settles into, and anything else as its resting mood (the choice's
    /// start).
    public static func value(_ mood: Choice, _ log: LogView, pack: CharacterPack = .active) -> String {
        pack.settled(mood.value(log)) ?? mood.start
    }

    /// Changes the mood now to any of the moods, with a result for the
    /// current mood or one that isn't a mood: the dashboard sets one
    /// through here. A face's name sets the mood it settles into.
    public static func change(_ mood: Choice, to asked: String, log: LogView) -> OutputResult {
        guard let to = CharacterPack.active.settled(asked) else { return .failed("\(asked) isn't a mood") }
        let from = value(mood, log)
        guard to != from else { return .failed("already \(to)") }
        return mood.set(to, log: log) ?? .failed("already \(to)")
    }

    // MARK: The level, which code counts

    /// How far a levelled mood has gone, from 1: its latest change's
    /// `level`, which only a rule writes (`levelled`). 1 for any other mood.
    public static func level(_ mood: Choice, _ log: LogView) -> Int {
        mood.latest(log)?["level"]?.int.map(Int.init) ?? 1
    }

    /// The face the mood rests in now: what the board and the popover show
    /// between Moments. A levelled mood's is its level's.
    public static func face(_ mood: Choice, _ log: LogView, pack: CharacterPack = .active) -> String {
        pack.restingFace(value(mood, log, pack: pack), level: level(mood, log))
    }

    /// How cross failed checks alone make Boop: grumpy, never angry, however
    /// many in a row, so the fix ends it (`MoodRules`).
    static let checksMost = 2

    /// How much an event provokes a levelled mood, from the facts of its
    /// line, or nil when it doesn't: pokes in a row (the second is 1, the
    /// third 2…), shakes the same, but one shake counts too, a check failing in a
    /// row (the first is 1, up to `checksMost`, so not from a mood's `level`
    /// already there), but another agent's, and a turn that failed (1).
    /// Those of the run it took as `play` (`played(in:)`) don't count: the next is 1.
    public static func provocation(_ e: Event, facts: [String: JSONValue], level: Int = 0, played play: Int = 0) -> Int? {
        let inARow = facts["in_a_row"]?.int.map(Int.init) ?? 1
        if e.type == .poke { return inARow >= 2 ? inARow - max(1, play) : nil }
        if Touch(e) == .shake { return max(1, inARow - max(1, play)) }
        guard Feelings.Speaking.onStage(e, facts: facts) else { return nil }
        if facts["result"]?.string == "failed", let topic = facts["topic"]?.string, TranscriptView.checks.contains(topic) {
            return level >= checksMost ? nil : min(checksMost, (facts["failed_before"]?.int.map(Int.init) ?? 0) + 1)
        }
        if e.type == .turn, e.phase == .end, facts["outcome"]?.string == "failed" { return 1 }
        return nil
    }

    /// How many pokes or shakes of the run `e` is in Boop took as play
    /// (`MomentOutput.playedFact`): 0 when it only played at none.
    static func played(in e: Event, facts: [String: JSONValue], _ log: LogView) -> Int {
        let start = e.at - (facts["seconds"]?.int ?? 0) * 1000
        let acted = log.lastDid(MomentOutput.outputName) { $0[MomentOutput.playedFact]?.bool == true }?.about.flatMap { log.event($0) }
        guard Touch(e) != nil, let acted, acted.kind == e.kind, acted.seq < e.seq, acted.at >= start else { return 0 }
        return MomentRule.fedUpFrom
    }

    /// The level a levelled mood has after being provoked by `count`
    /// (`provocation`) at `level`: on entering it (`level` nil), the count
    /// itself; in it, a level up, or the count if that's more. Never past
    /// its last face.
    public static func provoked(_ level: Int?, by count: Int, of levels: Int) -> Int {
        max(1, min(levels, level.map { max($0 + 1, count) } ?? count))
    }

    /// How hurt Boop is as it turns sad at `e`, by the facts of its line:
    /// 2 for rude words, an agent giving up or a very long turn failing,
    /// 1 for anything else (sad news, being told to hush).
    public static func hurt(_ e: Event, facts: [String: JSONValue], in log: LogView) -> Int {
        let cues = RulesDecision.cues(of: e, facts: facts, in: log)
        return cues.isDisjoint(with: [.rudeWords, .gaveUp, .veryLongFailed]) ? 1 : 2
    }

    /// An upset: a mood with a strength that making up takes steps off
    /// (`MoodRules.eased`). Cross and sad; never `missing`, closeness's own.
    public static func isUpset(_ id: String, pack: CharacterPack) -> Bool {
        id != missing && pack.lasting(id)?.levelled == true
    }

    /// A step that making up took off an upset says so, in its facts: the
    /// cue that made up (`MoodRules.Cue`'s words), and the strength before.
    public static let easedFact = "eased", wasFact = "was"

    /// The mood's strength as `e` came: its level, or the one before the
    /// step `e`'s own making up took off (`easedFact`), so a pass that
    /// reads the log after that step doesn't count the cue twice.
    public static func level(_ mood: Choice, _ log: LogView, before e: Event?) -> Int {
        if let e, let latest = mood.latest(log), latest.about == e.seq, latest[easedFact] != nil, let was = latest[wasFact]?.int {
            return Int(was)
        }
        return level(mood, log)
    }

    /// What your making up at `e` did to an upset it didn't end, for the
    /// answer it gets (`MomentOutput`): the upset, the strength left, the
    /// cue, and whether it's the first such step since the upset began
    /// (the one that carries the tip). Nil when `e` took no step off.
    public struct Eased: Equatable, Sendable {
        public var mood: String, left: Int, cue: MoodRules.Cue, first: Bool
        /// Whether the upset is your doing (`yourDoing`): only then is there
        /// something to forgive, or a sorry to ask for.
        public var yours = true
    }

    /// `left` is 0 when `e`, with a cue of yours among `cues`, ended the
    /// upset: you two made up.
    public static func eased(_ mood: Choice, _ log: LogView, at e: Event, cues: Set<MoodRules.Cue> = [], pack: CharacterPack) -> Eased? {
        guard let latest = mood.latest(log), latest.about == e.seq, !sadForYou(mood, log, before: latest) else { return nil }
        if latest["level"] == nil, let from = latest["from"]?.string, let to = latest["to"]?.string, isUpset(from, pack: pack),
           MoodRules.madeUp(from: from).contains(to), let cue = MoodRules.Cue.allCases.first(where: { cues.contains($0) && MoodRules.yours.contains($0) }) {
            return Eased(mood: from, left: 0, cue: cue, first: false, yours: yourDoing(mood, log, before: latest))
        }
        guard let cue = latest[easedFact]?.string.flatMap(MoodRules.Cue.init(rawValue:)), MoodRules.yours.contains(cue), let left = latest["level"]?.int else { return nil }
        let began = entered(mood, log)?.seq ?? 0
        let earlier = log.lastDid(mood.name) {
            $0.seq > began && $0.seq < latest.seq && ($0[easedFact]?.string.flatMap(MoodRules.Cue.init(rawValue:)).map(MoodRules.yours.contains) ?? false)
        }
        return Eased(mood: value(mood, log, pack: pack), left: Int(left), cue: cue, first: earlier == nil,
                     yours: yourDoing(mood, log, before: latest))
    }

    /// Whether the upset `change` eased began with your own sad news. You
    /// did Boop no wrong, so there's nothing to make up: it has no "I feel
    /// better" to say, nor a sorry to ask for.
    static func sadForYou(_ mood: Choice, _ log: LogView, before change: Event) -> Bool {
        began(mood, log, before: change)?.about.flatMap { log.event($0) }.map { RulesDecision.cues(of: $0, facts: [:], in: log).contains(.sadNews) } ?? false
    }

    /// Whether your hand or your rude words began the upset `change` eased,
    /// or made it worse. A failure's is none of your doing. With its cause
    /// gone from the log, yours.
    static func yourDoing(_ mood: Choice, _ log: LogView, before change: Event) -> Bool {
        guard let began = began(mood, log, before: change), let cause = began.about.flatMap({ log.event($0) }) else { return true }
        let worse = log.all(Event.did, since: began) { $0.seq < change.seq && $0.action == mood.name && $0[easedFact] == nil }
        return ([cause] + worse.compactMap { $0.about.flatMap { log.event($0) } }).contains {
            Touch($0) != nil || RulesDecision.cues(of: $0, facts: [:], in: log).contains(.rudeWords)
        }
    }

    /// The change that began the upset `change` eased.
    private static func began(_ mood: Choice, _ log: LogView, before change: Event) -> Event? {
        let upset = change["from"]?.string
        return log.lastDid(mood.name) { $0.seq < change.seq && $0["to"]?.string == upset && $0["from"]?.string != upset }
    }

    /// Whether the mood's latest change is a step your own making up took
    /// off an upset that holds: the Mac then says it helped a little.
    public static func easedByYou(_ mood: Choice, _ log: LogView) -> Bool {
        mood.latest(log)?[easedFact]?.string.flatMap(MoodRules.Cue.init(rawValue:)).map(MoodRules.yours.contains) ?? false
    }

    /// The moods the `mood` question doesn't offer at `now`, whoever
    /// answers it: while an upset is stronger than its first level, every
    /// mood that isn't an upset and that the map doesn't reach from it by
    /// `cues` at that strength. So neither brain ends a strong upset on
    /// one small thing; making up takes its steps off instead.
    public static func held(from id: String, level: Int, cues: Set<MoodRules.Cue>, pack: CharacterPack) -> Set<String> {
        guard isUpset(id, pack: pack), level > 1 else { return [] }
        let reach = Set(MoodRules.moves(from: id, cues: cues, level: level))
        return Set(pack.options.map(\.name).filter { $0 != id && !reach.contains($0) && pack.lasting($0)?.levelled != true })
    }

    /// The rule's change of a levelled mood's level to `to`: nil for a mood
    /// with no levels, or one already there. The mood stays; its resting
    /// face changes. `eased` is the cue that made up, when making up took
    /// the steps off.
    public static func levelled(_ mood: Choice, to: Int, log: LogView, pack: CharacterPack, fade: Bool = false,
                                eased: MoodRules.Cue? = nil) -> OutputResult? {
        let id = value(mood, log, pack: pack)
        guard let l = pack.lasting(id), l.levelled else { return nil }
        let from = min(l.faces.count, level(mood, log)), to = max(1, min(l.faces.count, to))
        guard to != from else { return nil }
        var facts: [String: JSONValue] = ["from": .string(id), "to": .string(id), "level": .int(Int64(to))]
        if fade { facts[fadeFact] = true }
        if let eased {
            facts[easedFact] = .string(eased.rawValue)
            facts[wasFact] = .int(Int64(from))
        }
        return .done("\(pack.name) is \(to > from ? "more" : "less") \(id): \(l.face(level: to)) now.", facts: facts)
    }

    // MARK: The fade, which code runs

    /// A fade's change says so, in its facts.
    public static let fadeFact = "fade"

    /// What the mood's fade does at `now`, if it's due: once the mood has
    /// lasted its pack's `fade.minutes` since its latest change, or since
    /// what holds its fade was last so (`heldAt`, for the mood's own
    /// `holds`), a levelled mood goes a level down for each `fade.minutes`
    /// gone by, and any mood with no level left, or at its
    /// first level goes to the fade's `to`, the resting mood for none:
    /// `resting`, where it rests now if not in the pack's default mood. Nil
    /// while it isn't due, and for a mood that doesn't fade.
    public static func fade(_ mood: Choice, _ log: LogView, at now: Int64, pack: CharacterPack, resting: String? = nil,
                            heldAt: (CharacterPack.Fade.Hold) -> Int64?) -> OutputResult? {
        let id = value(mood, log, pack: pack)
        guard let l = pack.lasting(id), let fade = l.fade, let latest = mood.latest(log) else { return nil }
        let since = max(latest.at, fade.holds.flatMap(heldAt) ?? 0)
        guard now - since >= Int64(fade.minutes) * 60_000 else { return nil }
        // A step for each whole fade in the time since: a long away (the
        // Mac asleep, a jump of the clock) is one tick, and takes them all.
        let steps = Int((now - since) / (Int64(fade.minutes) * 60_000))
        let level = level(mood, log)
        if l.levelled, level > steps { return levelled(mood, to: level - steps, log: log, pack: pack, fade: true) }
        let to = fade.to ?? resting ?? pack.defaultMood
        return .done("\(pack.name)'s mood settled: \(id) → \(to).", facts: ["from": .string(id), "to": .string(to), fadeFact: true])
    }
}

extension MoodOutput {
    /// What closeness does to the mood at a moment, code's alone: in
    /// `missing`, its level follows the stage, and it ends, to the resting
    /// mood, once closeness is no longer low, or isn't kept at all (a
    /// buddy with no XP). Nil for nothing to do.
    public static func byCloseness(_ mood: Choice, _ log: LogView, closeness: Closeness?, pack: CharacterPack) -> OutputResult? {
        guard value(mood, log, pack: pack) == missing else { return nil }
        guard let level = closeness?.stage.lonelyLevel else {
            return .done("\(pack.name) feels close enough again: \(missing) → \(pack.defaultMood).",
                         facts: ["from": .string(missing), "to": .string(pack.defaultMood), closerFact: true])
        }
        return levelled(mood, to: level, log: log, pack: pack)
    }

    /// The change that ends `missing` says closeness did, in its facts.
    public static let closerFact = "closer"
}
