import Foundation
import MellowHarness

/// The brain in the box: Boop's mood, the emotion at each event and which
/// sign it holds up, by rules, with no network
/// (documentation/wiki.html#brain, layer 1). It answers every pass, and
/// it answers the questions the outputs ask, so every output's code rules
/// still apply after it. The mood
/// moves only by the pack's mood map (`MoodMap`); the move and the size
/// stay `MomentRule`'s. It reads the event and its line's facts as each
/// call is prepared (`ReadingBrain`), never the prompt's prose.
public final class RulesBrain: ReadingBrain, @unchecked Sendable {
    public let id = "rules"
    /// The facts of an event's line, by its seq.
    let facts: (Int) -> [String: JSONValue]?
    /// The lasting mood now, and an upset's strength as the event came
    /// (`MoodOutput.level(_:_:before:)`).
    let mood: (LogView, Event?) -> (mood: String, level: Int)
    /// Whether closeness is low now (`Closeness.isLow`).
    let missesYou: () -> Bool
    /// How the finished turn's agent read you, from its result card.
    let seemed: (Event) -> Card.Seemed?
    /// How things stand at a time, for the feelings brain (`Feelings`).
    /// With none there are no feelings: the action at a decision point is
    /// the first offered (`Actions.offered`), and Boop has no whims.
    let standing: ((Int64) -> Feelings.Standing)?
    let temperament: () -> Temperament?
    private let lock = NSLock()
    private var lastFace: [Slot: String] = [:]
    private var lastAny: String?
    private var rng: SplitMix

    public init(seed: UInt64 = UInt64(Date().timeIntervalSince1970 * 1000),
                facts: @escaping (Int) -> [String: JSONValue]?,
                seemed: @escaping (Event) -> Card.Seemed? = { _ in nil },
                mood: @escaping (LogView, Event?) -> (mood: String, level: Int),
                missesYou: @escaping () -> Bool = { false },
                standing: ((Int64) -> Feelings.Standing)? = nil,
                temperament: @escaping () -> Temperament? = { nil }) {
        self.temperament = temperament
        self.facts = facts
        self.seemed = seemed
        self.mood = mood
        self.missesYou = missesYou
        self.standing = standing
        rng = SplitMix(seed)
    }

    // MARK: Reading the event

    /// What kind of moment an event is, for its faces.
    public enum Slot: String, Sendable, CaseIterable {
        case doneVeryShort, doneShort, doneLong, doneVeryLong, chat, echo
        case failed, failedVeryLong, gaveUp
        case checkFailed, checkFailing, checkFixed, failing
        case prompt, promptFrustrated, promptPlayful, promptPolite, promptNamed
        case poke, pokes, pokesMany, stroke, hold, shake, pickup, otherTouch
        case words, wordsKind, wordsRude, wordsSad, wordsSorry, wordsThanks, wordsHello, wordsBye, wordsQuestion, wordsHush
        case back, backDays, backMissingYou
        case idle, quick, other
        /// Something Boop noticed of your day (`Signal`): the rules answer
        /// it with a noticing (`Noticings`), never a face of the slot's.
        case signal
    }

    /// An event as the rules read it: its slot, the mood map's cues, the
    /// reply to your words, and how many pokes in a row.
    public struct Read: Equatable, Sendable {
        public var slot: Slot
        public var cues: Set<MoodMap.Cue> = []
        public var reply: String?
        public var inARow = 1
        /// A signal's labels and the facts the feelings read of it.
        public var signal: SignalRead?
        /// The moods you asked Boop about (`Words.moodAsked`): its reply is
        /// yes in one of them, else no.
        public var moodAsked: Set<String>?
        /// A poke Boop asked for: it's glad of it.
        public var asked = false
    }

    /// A signal as the rules read it: its labels and phase, whether Boop
    /// saw it happen, and the derived facts the feelings go by
    /// (`Derived`). Never its name.
    public struct SignalRead: Equatable, Sendable {
        public var labels: Signal.Labels
        public var phase: Event.Phase?
        /// False for a start or end Boop didn't see (`Signal.unseenFact`).
        public var seen = true
        /// How many of the same this hour.
        public var countHour: Int64 = 0
        /// How long an end's condition lasted, if known.
        public var lastedMs: Int64?
        /// For a start, the other conditions about the same whom open;
        /// for an end, since another about the same whom ended.
        public var alikeOpen: Int64 = 0
        public var sinceAlikeEndMs: Int64?

        public init(_ labels: Signal.Labels, phase: Event.Phase?, seen: Bool = true, countHour: Int64 = 0, lastedMs: Int64? = nil,
                    alikeOpen: Int64 = 0, sinceAlikeEndMs: Int64? = nil) {
            self.labels = labels
            self.phase = phase
            self.seen = seen
            self.countHour = countHour
            self.lastedMs = lastedMs
            self.alikeOpen = alikeOpen
            self.sinceAlikeEndMs = sinceAlikeEndMs
        }
    }

    /// A finished turn, by its line's facts: how it ended and how long it ran.
    static func finish(_ f: [String: JSONValue]) -> Read {
        let band = f["length"]?.string ?? "short"
        switch MomentRule.finish(f) {
        case .failure?:
            if f["message"]?.object?["kind"]?.string == MessageText.Kind.stuck.rawValue { return Read(slot: .gaveUp, cues: [.gaveUp]) }
            return band == "very long" ? Read(slot: .failedVeryLong, cues: [.veryLongFailed]) : Read(slot: .failed, cues: [.turnFailed])
        case .success?:
            // Just after a fix Boop already reacted to: no new win, a quiet
            // echo of that face. The turn is still done, which takes what
            // the fix left of a cross mood.
            if f["reacted_to_fix"]?.bool == true { return Read(slot: .echo, cues: [.turnDone]) }
            switch band {
            case "very long": return Read(slot: .doneVeryLong, cues: [.turnDone, .longDone, .veryLongDone])
            case "long": return Read(slot: .doneLong, cues: [.turnDone, .longDone])
            case "very short": return Read(slot: .doneVeryShort, cues: [.turnDone])
            default: return Read(slot: .doneShort, cues: [.turnDone])
            }
        default: return Read(slot: .chat)
        }
    }

    /// What `n` pokes or shakes in a row are to the mood.
    static func rough(_ n: Int) -> Set<MoodMap.Cue> { n >= 3 ? [.twoPokes, .threePokes] : n == 2 ? [.twoPokes] : [] }

    public static func read(_ e: Event, facts f: [String: JSONValue]) -> Read {
        // The last message can carry a finish, as can clearing another
        // thread's request if it held that finish back.
        if f["outcome"] != nil, e.type == .turn || e.type == .lastMessage ||
            (e.type == .needsYou && e.phase == .end && f[TranscriptView.missedFact] == true) {
            return finish(f)
        }
        switch e.type {
        case .turn? where e.phase == .end:
            return finish(f)
        case .tool? where e.phase == .end:
            guard let topic = f["topic"]?.string, TranscriptView.checks.contains(topic) else {
                return Read(slot: f["failing"] != nil ? .failing : .other)
            }
            // Another agent's check shows in the row and moves no mood: a
            // frown here would have nothing on the screen to explain it.
            let here = f[Core.elsewhere]?.bool != true
            if f["result"]?.string == "failed" {
                let again = (f["failed_before"]?.int ?? 0) > 0
                return Read(slot: again ? .checkFailing : .checkFailed, cues: !here ? [] : again ? [.checkFailed, .checkFailedAgain] : [.checkFailed])
            }
            return (f["failed_before"]?.int ?? 0) > 0 ? Read(slot: .checkFixed, cues: here ? [.checkFixed] : []) : Read(slot: .other)
        case .prompt?:
            guard let reading = PromptReading(facts: e.data) else { return Read(slot: .prompt) }
            var cues: Set<MoodMap.Cue> = []
            let said = reading.phrases.joined(separator: " ").lowercased()
            if said.contains("thank") { cues.insert(.thanks) }
            if reading.tone == .frustrated || reading.tone == .shouting { cues.insert(.frustrated) }
            let slot: Slot = !reading.named.isEmpty ? .promptNamed
                : cues.contains(.frustrated) ? .promptFrustrated
                : reading.tone == .playful ? .promptPlayful
                : reading.tone == .polite || cues.contains(.thanks) ? .promptPolite : .prompt
            return Read(slot: slot, cues: cues)
        case .poke?:
            let n = Int(f["in_a_row"]?.int ?? 1)
            return Read(slot: n >= 4 ? .pokesMany : n >= 2 ? .pokes : .poke, cues: rough(n), inARow: n, asked: f["asked"]?.bool == true)
        case .gesture? where e.phase == nil:
            switch Touch(e) {
            case .stroke?, .swipe?: return Read(slot: .stroke, cues: [.stroke])
            case .hold?: return Read(slot: .hold, cues: [.stroke])
            case .shake?:
                let n = Int(f["in_a_row"]?.int ?? 1)
                return Read(slot: .shake, cues: rough(n), inARow: n)
            case .pickup?: return Read(slot: .pickup)
            default: return Read(slot: .otherTouch)
            }
        case .said?:
            let words = (f["words"]?.string ?? e["words"]?.string ?? "")
            return Words.read(words)
        case .presence? where e.phase == .end:
            let ms = f["away_ms"]?.int ?? 0
            return Read(slot: ms >= MomentRule.daysMs ? .backDays : .back, cues: [.back])
        case .checkIn?:
            return Read(slot: .idle)
        case .signal?:
            guard let r = Signal.Report(e) else { return Read(slot: .other) }
            return Read(slot: .signal, signal: SignalRead(r.labels, phase: r.phase, seen: r.facts[Signal.unseenFact] == nil,
                                                          countHour: f[Derived.countHour]?.int ?? 0, lastedMs: f[Derived.lastedMs]?.int,
                                                          alikeOpen: f[Derived.alikeOpen]?.int ?? 0,
                                                          sinceAlikeEndMs: f[Derived.sinceAlikeEnd]?.int))
        case .needsYou? where e.phase == .end:
            // Answered within `MomentRule.quickMs`: Boop thanks you.
            return Read(slot: f["quick"]?.bool == true ? .quick : .other)
        default:
            return Read(slot: .other)
        }
    }

    // MARK: A call

    public func reading(now: Event, log: LogView) -> any Brain {
        let f = facts(now.seq) ?? [:]
        var read = Self.read(now, facts: f)
        // The agent read you as frustrated: a fact the mood map already
        // names, "the person sounding frustrated". It adds no move of its own.
        if f["outcome"] != nil, seemed(now) == .frustrated { read.cues.insert(.frustrated) }
        // A quiet moment while closeness is low: Boop may start to miss you,
        // and your coming back is met lonely.
        if missesYou(), [.back, .backDays, .idle].contains(read.slot) {
            read.cues.insert(.missesYou)
            if read.slot == .back { read.slot = .backMissingYou }
        }
        let (current, level) = mood(log, now)
        if let asked = read.moodAsked { read.reply = asked.contains(current) ? "yes" : "no" }
        let moodTo = MoodMap.moves(from: current, cues: read.cues, level: level)
        let shown = moodTo.first { $0 != MoodOutput.missing } ?? current
        // What Boop feels after this event, and the moment as the feelings
        // brain reads it: the feelings lean on the mood the event leaves.
        let style = temperament()
        let felt = standing.map { standing -> Felt in
            let stands = standing(log.now)
            let tokens = tokens(log, before: now.seq) + Feelings.tokens(read, at: now.at)
            let alone = Feelings.feel(tokens, now: max(log.now, now.at), standing: stands, temperament: style)
            let strength = shown == current ? level : 1
            var moment = Feelings.moment(read, standing: stands, at: now.at, mood: shown, level: strength)
            if Self.askedLately(log, at: now.at) { moment[.askedLately] = 1 }
            if Self.askedLately(log, at: now.at, within: Feelings.offerRestMs, offers: true) { moment[.offeredLately] = 1 }
            return Felt(alone: alone, feels: Feelings.anchored(alone, mood: shown, level: strength), moment: moment)
        }
        lock.withLock { feltAt = felt.map { (now.seq, max(now.at, log.now), $0, style) } }
        let speak = speaks(log, kind: Feelings.Speaking.kind(now, facts: f, name: ""), at: now.at, mood: shown)
        let meme = Self.meme(read, facts: f, mood: shown)
        // Your making up with an upset too strong for it to end: the face
        // the upset rests in a step down, never a cheered one.
        if moodTo.isEmpty, let eased = MoodMap.eased(from: current, cues: read.cues, level: level), MoodMap.yours.contains(eased.cue),
           let face = Self.resting(current, level: eased.to) {
            return Call(read: read, mood: current, moodTo: [], face: face, instead: nil, roll: lock.withLock { rng.next() }, felt: felt, speak: speak)
        }
        // A Boop that misses you is coloured lonely, before its mood says so.
        let face = pickFace(read, mood: read.cues.contains(.missesYou) ? MoodOutput.missing : shown, level: level, meme: meme,
                            feelings: felt?.feels, style: style)
        // A meme face not offered gives way to the slot's likeliest.
        // An echo whose face isn't offered is pleased, never "none": the
        // finish still plays, with its sign and XP.
        let instead = read.slot == .echo ? "pleased"
            : meme != nil && face == meme ? Self.colour(Self.faces[read.slot] ?? [], mood: shown, level: level, slot: read.slot).first : nil
        return Call(read: read, mood: current, moodTo: moodTo, face: face, instead: instead, roll: lock.withLock { rng.next() }, felt: felt, speak: speak)
    }

    /// Whether a moment of `kind` at `at` gets words, the speaking head's
    /// answer (`Feelings.Speaking`): by what the transcript says Boop said
    /// lately, how things stand, and whether `mood`, the lasting mood
    /// (the one on the screen with none given), is an upset. A call's
    /// answer to `react.speak`, and asked outright for a moment with no pass.
    public func speaks(_ log: LogView, kind: Feelings.Speaking.Kind, at: Int64? = nil,
                       mood shown: String? = nil) -> (choice: Feelings.Speaking.Choice, p: [Feelings.Speaking.Choice: Double]) {
        let at = at ?? log.now
        let mood = shown ?? self.mood(log, nil).mood
        let room = standing.map { Feelings.Speaking.Room($0(log.now)) } ?? Feelings.Speaking.Room()
        return Feelings.Speaking.answer(kind, said: Feelings.Speaking.said(log), now: max(at, log.now), room: room,
                                        upset: mood == MomentRule.cross || mood == MomentRule.sad)
    }

    // MARK: What Boop feels

    /// The key the pass keeps the feelings under, beside its answers.
    public static let feelsKey = "feels"
    /// How hard the ask is asked, beside the action: an offer or an ask
    /// (`Feelings.Step`). In the pass's record only: the Moment asks the
    /// brain again (`askStep(at:ask:)`).
    public static let askKey = "ask"

    /// What Boop feels at an event: by the feelings alone, leaning on the
    /// mood on the screen (`Feelings.anchored`), and the moment.
    struct Felt: Sendable {
        var alone: Feelings.State
        var feels: Feelings.State
        var moment: [Feelings.Moment: Double]
    }

    /// Whether Boop asked within `ms` of `at`: an ask, or with `offers` an offer too.
    public static func askedLately(_ log: LogView, at: Int64, within ms: Int64 = Feelings.askRestMs, offers: Bool = false) -> Bool {
        log.recent(within: ms).contains {
            $0.kind == Event.did && $0.at < at && $0[InviteLedger.askedFact] != nil && (offers || $0[InviteLedger.offerFact]?.bool != true)
        }
    }

    /// What an event is to the feelings (`Feelings.Token`): what the rules
    /// read in it, by its line's facts `f`; a working check-in, a turn
    /// still working; and how an ask of Boop's ended.
    static func tokens(of e: Event, facts f: [String: JSONValue]?) -> [Feelings.Token] {
        if e.type == .invite, let end = Moment.Invite.End(rawValue: e.specificType) {
            // One cut short by something else is neither yours nor a miss.
            // Nor is an offer that went by: it asked for nothing.
            if end == .missed, e[InviteLedger.offerFact]?.bool == true { return [] }
            return end == .cut ? [] : [Feelings.Token(end.isYours ? .answered : .missed, at: e.at)]
        }
        if MomentOutput.isWorkingCheckIn(e) { return [Feelings.Token(.longWorking, at: e.at)] }
        guard let f else { return [] }
        return Feelings.tokens(read(e, facts: f), at: e.at)
    }

    /// What happened lately, oldest first, before the event `seq` (all of
    /// it with none): the transcript is the feelings' only memory. Read
    /// back from the newest, only as far as the feelings go
    /// (`Feelings.mostTokens`).
    public func tokens(_ log: LogView, before seq: Int? = nil) -> [Feelings.Token] {
        var back: [[Feelings.Token]] = [], count = 0
        let recent = log.recent(within: Feelings.windowMs)
        // What the mind read your words as, by the event they came with:
        // its reading stands in for the rules' key words.
        var heard: [Int: (MindPage.Heard, MindPage.Target?)] = [:]
        for e in recent where e.type == .heard {
            guard let about = e["about"]?.int, let read = MindPage.Heard(rawValue: e.specificType) else { continue }
            heard[Int(about)] = (read, (e["at"]?.string).flatMap(MindPage.Target.init(rawValue:)))
        }
        for e in recent.reversed() where !e.fromHarness && e.type != .heard && e.seq < (seq ?? .max) {
            guard count < Feelings.mostTokens else { break }
            var some = Self.tokens(of: e, facts: facts(e.seq))
            if let (read, at) = heard[e.seq] {
                some.removeAll { Feelings.words.contains($0.what) }
                if let what = MindPage.happening(read, at: at) { some.append(Feelings.Token(what, at: e.at)) }
            }
            count += some.count
            back.append(some)
        }
        return back.reversed().flatMap { $0 }
    }

    /// What Boop feels now, as the transcript and how things stand have
    /// it, leaning on the mood on the screen; nil with no feelings brain.
    public func feels(_ log: LogView) -> (alone: Feelings.State, feels: Feelings.State)? {
        guard let standing else { return nil }
        let (current, level) = mood(log, nil)
        let alone = Feelings.feel(tokens(log), now: log.now, standing: standing(log.now), temperament: temperament())
        return (alone, Feelings.anchored(alone, mood: current, level: level))
    }

    /// What Boop felt at the event read last, by its `seq`.
    private var feltAt: (seq: Int, at: Int64, felt: Felt, style: Temperament?)?

    /// Reuse the last pass on the display path, without scanning the log on every tick.
    func recentFeeling(after since: Int64, through now: Int64, style: Temperament?) -> (at: Int64, state: Feelings.State)? {
        lock.withLock {
            guard let v = feltAt, v.style == style, v.at > since, v.at <= now else { return nil }
            return (v.at, v.felt.feels)
        }
    }

    /// How hard `ask` is asked at the event `seq`, the one read last, or
    /// nil with no feelings for it (`Feelings.askStep`). The Moment asks
    /// by it (`MomentOutput.Inviting.step`), whoever picked the ask.
    public func askStep(at seq: Int, ask: String) -> Feelings.Step? {
        let felt = lock.withLock { feltAt.flatMap { $0.seq == seq ? $0.felt : nil } }
        return felt.map { Feelings.askStep($0.feels, at: $0.moment, ask: ask) }
    }

    /// The whim Boop has at a check-in, of `ids`, or nil for none
    /// (`Whims`): the feelings brain's pick. `working` at a working check-in.
    public func whim(_ log: LogView, among ids: [String], working: Bool) -> String? {
        guard let standing, let felt = feels(log) else { return nil }
        // Something noticed of your day just now leans the whim: a look
        // round at an arrival, a peek at a distraction.
        let noticed = log.recent(within: Derived.recentMs).last { $0.type == .signal }.map { Self.read($0, facts: facts($0.seq) ?? [:]) }
        var moment = Feelings.moment(noticed, standing: standing(log.now), working: working, at: log.now)
        if !working { moment[.quiet] = 1 }
        let pick = Feelings.whim(felt.feels, at: moment, among: ids + [Actions.none], roll: lock.withLock { rng.next() })
        return pick.flatMap { $0.choice == Actions.none ? nil : $0.choice }
    }

    /// Whether Boop says the small talk `n` it noticed at the event `seq`
    /// (`Noticings.small`), and saying's share, or nil with no feelings
    /// brain: the feelings' pick (`Feelings.speaks`), by what Boop felt
    /// at that event when its pass read it, else by how it feels now.
    public func speaks(_ n: Noticings.Noticing, at seq: Int, log: LogView) -> (say: Bool, share: Double)? {
        guard let standing else { return nil }
        let read = lock.withLock { feltAt.flatMap { $0.seq == seq ? $0.felt.feels : nil } }
        guard let feels = read ?? feels(log)?.feels else { return nil }
        return Feelings.speaks(n, feels: feels, standing: standing(log.now), at: log.now, seq: seq)
    }

    /// Asked with no reading, as a forced pass from outside is: the mood
    /// stays, and nothing plays.
    public func answer(state: String, questions: [Question], deadline: Duration) async throws -> Answers {
        var out: Answers = [:]
        for q in questions {
            let pick = q.options.first { $0.name == "none" } ?? q.options.first
            if let pick { out[q.key] = Answer(choice: pick.name, probabilities: [pick.name: 1]) }
        }
        return out
    }

    /// The faces each slot may show, the likelier first. A mood colours
    /// them after (`colour`).
    public static let faces: [Slot: [String]] = [
        .doneVeryShort: ["pleased", "happy"],
        .doneShort: ["pleased", "happy", "amused"],
        .doneLong: ["proud", "pleased", "happy"],
        .doneVeryLong: ["proud", "excited"],
        .chat: [],
        .echo: [],
        .failed: ["grumpy", "annoyed"],
        .failedVeryLong: ["sad"],
        .gaveUp: ["sad", "grumpy"],
        .checkFailed: ["annoyed", "curious", "determined"],
        .checkFailing: ["determined", "grumpy"],
        .checkFixed: ["proud", "pleased"],
        .failing: [],
        .prompt: [],
        .promptFrustrated: ["determined"],
        .promptPlayful: ["mischievous", "amused"],
        .promptPolite: ["pleased", "affectionate"],
        .promptNamed: ["surprised", "curious"],
        .poke: ["mischievous", "curious"],
        .pokes: ["annoyed"],
        .pokesMany: ["grumpy", "angry"],
        .stroke: ["affectionate", "pleased"],
        .hold: ["affectionate", "calm"],
        .shake: ["surprised", "annoyed"],
        .pickup: ["happy", "curious"],
        .otherTouch: ["curious"],
        .words: ["curious", "happy"],
        .wordsKind: ["affectionate", "happy"],
        .wordsRude: ["wounded"],
        .wordsSad: ["sad"],
        .wordsSorry: ["pleased", "calm"],
        .wordsThanks: ["happy", "pleased"],
        .wordsHello: ["happy", "curious"],
        .wordsBye: ["affectionate", "calm"],
        .wordsQuestion: ["curious"],
        // Told to hush, it goes quiet and stays calm.
        .wordsHush: ["calm"],
        .back: ["happy", "affectionate"],
        .backDays: ["excited"],
        .backMissingYou: ["lonely"],
        .idle: [],
        .quick: ["pleased", "happy"],
        .other: [],
        .signal: [],
    ]

    /// The face an upset rests in at `level`, as the pack's levels have it
    /// (character.json; `RulesBrainTests` pins the two against each other).
    static func resting(_ mood: String, level: Int) -> String? {
        switch mood {
        case "cross": ["annoyed", "grumpy", "angry"][max(0, min(2, level - 1))]
        case "sad": level >= 3 ? "wounded" : "sad"
        case "lonely": level >= 3 ? "forlorn" : "lonely"
        default: nil
        }
    }

    /// The faces a mood allows of `faces` at `slot`, one for one, by
    /// `tints`: any mood but a low one allows them all.
    static func colour(_ faces: [String], mood: String, level: Int, slot: Slot? = nil) -> [String] {
        guard let own = resting(mood, level: level), let tint = tints[mood]?[Kind(slot)] else { return faces }
        return faces.map { face in
            if tint.never.contains(face) || milder(face, than: own) { return own }
            return Fit.bright.contains(face) && !tint.keeps.contains(face) ? tint.bright ?? own : face
        }
    }

    /// Whether `face` is a cross face milder than `own`, the one Boop rests
    /// in: an angry Boop that turned only annoyed at a failure would look
    /// as if the failure had cheered it.
    static func milder(_ face: String, than own: String) -> Bool {
        let scale = (1...3).compactMap { resting(MomentRule.cross, level: $0) }
        guard let a = scale.firstIndex(of: face), let b = scale.firstIndex(of: own) else { return false }
        return a < b
    }

    /// The three kinds of moment a low mood tells apart.
    enum Kind {
        /// A win or a fix; your hand and your words to Boop; all the rest.
        case win, yours, other
        init(_ slot: Slot?) {
            self = slot.map { wins.contains($0) ? .win : touchesAndWords.contains($0) ? .yours : .other } ?? .other
        }
    }

    /// What a low mood does to a moment's faces: the bright ones
    /// (`Fit.bright`) it `keeps`, what any other `bright` one turns to, and
    /// the faces it `never` shows. Nil, and a face never shown, are the
    /// mood's own face for its level (`resting`).
    struct Tint {
        var keeps: Set<String> = []
        var bright: String?
        var never: Set<String> = []
    }

    /// The low moods' faces, by the kind of moment.
    /// A win is grudging, never excited or happy, and cross may be smug at
    /// a fix: it knew it. Your hand and your words cheer only a lonely
    /// Boop, and may hurt an upset one; at the rest an upset never shows
    /// the other upset's face (cross doesn't cry at a failure). Nothing
    /// makes a cross Boop curious.
    static let tints: [String: [Kind: Tint]] = [
        MomentRule.cross: [.win: Tint(keeps: ["proud", "smug"], bright: "pleased", never: ["curious", "sad", "wounded"]),
                           .yours: Tint(never: ["curious"]),
                           .other: Tint(never: ["curious", "sad", "wounded"])],
        MomentRule.sad: [.win: Tint(keeps: ["proud"], bright: "pleased", never: ["annoyed", "grumpy", "angry"]),
                         .yours: Tint(),
                         .other: Tint(never: ["annoyed", "grumpy", "angry"])],
        MoodOutput.missing: [.win: Tint(keeps: ["proud"], bright: "pleased"),
                             .yours: Tint(bright: "affectionate"),
                             .other: Tint()],
    ]

    /// The slots of a win, where a low mood is grudging, not glum.
    static let wins: Set<Slot> = [.doneVeryShort, .doneShort, .doneLong, .doneVeryLong, .checkFixed, .echo]
    /// Your hand and your words to Boop: what may cheer a lonely moment.
    static let touchesAndWords: Set<Slot> = [.poke, .pokes, .pokesMany, .stroke, .hold, .shake, .pickup, .otherTouch, .words, .wordsKind,
                                             .wordsRude, .wordsSad, .wordsSorry, .wordsThanks, .wordsHello, .wordsBye, .wordsQuestion, .wordsHush]

    /// The meme face (the pack's `board_faces`) a moment calls for, by its
    /// slot and its line's facts, or nil at every other: the rules show it
    /// there over the slot's own faces, unless it was the last face, and
    /// the brain is offered it there alone (`MomentOutput.questions`). A
    /// Moment's emotion only: the mood never moves to one. A `mood` that
    /// wouldn't show it (sad isn't smug) keeps the slot's faces; with none,
    /// the face the moment calls for in any mood.
    ///
    /// | The moment | The face |
    /// | --- | --- |
    /// | The 2nd failed check in a row, before the upset skit's drama | deadpan |
    /// | Calls failing in a row (`failing`) | side_eye |
    /// | A check passing after it failed, a turn done after failed checks, a finish just after that fix | smug |
    /// | The upset skit's swear: the 3rd failed check in a row, a failed turn after 2 failed checks | silent_scream |
    /// | A very long turn failing, the agent giving up | faint |
    public static func meme(_ read: Read, facts f: [String: JSONValue], mood: String? = nil) -> String? {
        let failedBefore = f["failed_before"]?.int ?? 0, checksFailed = f["checks_failed"]?.int ?? 0
        let face: String?
        switch read.slot {
        case .checkFailing where failedBefore == 1: face = "deadpan"
        case .checkFailing where failedBefore == Int64(Skits.checkFailingFrom - 1): face = "silent_scream"
        case .failing: face = "side_eye"
        // The echo of a fix (a finish just after it) is offered the fix's
        // face too: the echo shows that face (`pickFace`).
        case .checkFixed, .echo: face = "smug"
        case .doneVeryShort, .doneShort, .doneLong, .doneVeryLong: face = checksFailed > 0 ? "smug" : nil
        case .failed where checksFailed >= Int64(Skits.swearsAtChecksFailed): face = "silent_scream"
        case .failedVeryLong, .gaveUp: face = "faint"
        default: face = nil
        }
        guard let mood else { return face }
        return face.flatMap { colour([$0], mood: mood, level: 1, slot: read.slot) == [$0] ? $0 : nil }
    }

    /// Keep the pack's primary faces first. No extra faces for comfort,
    /// apologies, angry words, exhausted failures or missing someone.
    static let variations: [Slot: [String]] = [
        // The first poke is always friendly: only more of them wear thin.
        .poke: ["surprised", "amused", "pleased"],
        .pokes: ["grumpy"], .pokesMany: ["annoyed"],
        .stroke: ["happy", "calm"], .hold: ["pleased"], .pickup: ["surprised"],
        .shake: ["curious"], .doneVeryShort: ["amused"], .doneShort: ["proud"],
        .doneLong: ["excited"], .doneVeryLong: ["pleased"], .checkFixed: ["happy"],
        .failed: ["sad"], .back: ["excited", "pleased"], .quick: ["affectionate"],
        .wordsHello: ["pleased", "affectionate"], .wordsThanks: ["affectionate"],
        .wordsKind: ["pleased"], .wordsBye: ["pleased"], .promptPlayful: ["happy"],
    ]

    /// The faces for a poke Boop asked for.
    static let glad = ["pleased", "amused", "surprised"]

    func pickFace(_ read: Read, mood: String, level: Int, meme: String? = nil,
                  feelings: Feelings.State? = nil, style: Temperament? = nil) -> String? {
        // Shakes that keep coming wear thin as pokes do.
        let table: Slot = read.slot == .shake && read.inARow >= 2 ? (read.inARow >= 4 ? .pokesMany : .pokes) : read.slot
        let extra = feelings == nil ? [] : Self.variations[table] ?? []
        // Words it doesn't know may be bad news, so a huh never beams.
        // Told to hush in a low mood, it keeps that mood's own face.
        let own = read.reply == "huh" ? ["curious"]
            : read.slot == .wordsHush ? Self.resting(mood, level: level).map { [$0] } ?? Self.faces[table] ?? [] : Self.faces[table] ?? []
        var options = Self.colour(own + extra, mood: mood, level: level, slot: read.slot).reduce(into: [String]()) {
            if !$0.contains($1) { $0.append($1) }
        }
        if read.asked { options = Self.glad }
        // The echo of a fix is the fix's own face, not what came between.
        if read.slot == .echo { return lock.withLock { lastFace[.checkFixed] ?? "pleased" } }
        if let meme, let picked = lock.withLock({ () -> String? in
            guard meme != lastFace[read.slot], meme != lastAny else { return nil }
            lastFace[read.slot] = meme
            lastAny = meme
            return meme
        }) { return picked }
        guard !options.isEmpty else { return nil }
        return lock.withLock {
            // Never the face this slot showed last, nor the last face at
            // all, while another fits; the first is likelier.
            var fresh = options.filter { $0 != lastFace[read.slot] && $0 != lastAny }
            if fresh.isEmpty { fresh = options.filter { $0 != lastFace[read.slot] } }
            if fresh.isEmpty { fresh = options }
            let weights = fresh.indices.map { i -> Int in
                let base = i == 0 ? 2 : 1
                guard let feelings else { return base }
                return max(1, Int(100 * Double(base) * feelings.affinity(fresh[i], temperament: style)))
            }
            var r = Int(rng.next() % UInt64(weights.reduce(0, +)))
            var pick = fresh[0]
            for (i, w) in weights.enumerated() { if r < w { pick = fresh[i]; break }; r -= w }
            lastFace[read.slot] = pick
            lastAny = pick
            return pick
        }
    }

    /// One call's answers, fixed as it was prepared.
    struct Call: Brain {
        let id = "rules"
        var read: Read
        var mood: String
        var moodTo: [String]
        var face: String?
        /// The face in its place when it isn't offered: a meme face's.
        var instead: String?
        var roll: UInt64
        /// What Boop feels at this event, or nil with no feelings brain.
        var felt: Felt?
        /// Whether this event gets words (`RulesBrain.speaks`).
        var speak: (choice: Feelings.Speaking.Choice, p: [Feelings.Speaking.Choice: Double])?

        func answer(state: String, questions: [Question], deadline: Duration) async throws -> Answers {
            var out: Answers = [:]
            for q in questions {
                let names = q.options.map(\.name)
                let pick: String?
                switch q.key {
                case MoodOutput.outputName: pick = moodTo.first { names.contains($0) } ?? (names.contains(mood) ? mood : names.first)
                case MomentOutput.emotionKey:
                    pick = [face, instead].compactMap { $0 }.first(where: names.contains) ?? (names.contains("none") ? "none" : names.first)
                case MomentOutput.replyKey: pick = read.reply.flatMap { names.contains($0) ? $0 : nil } ?? (names.contains("huh") ? "huh" : names.first)
                case Signs.questionKey: pick = sign(q)
                // The action at a decision point: the feelings brain's pick
                // among those offered; with none the first offered, which
                // is the table's pick for the skit and the mood (`Actions.offered`).
                case Actions.questionKey:
                    if let felt, let ask = Feelings.ask(felt.feels, at: felt.moment, among: names, roll: roll) {
                        // How hard it asks: a feeling that isn't strong
                        // only shows (no ask), a stronger one offers.
                        let step = Feelings.askStep(felt.feels, at: felt.moment, ask: ask.choice)
                        let choice = step == .show && names.contains(Actions.none) ? Actions.none : ask.choice
                        out[q.key] = Answer(choice: choice, probabilities: choice == ask.choice ? ask.p : [choice: 1])
                        if choice != Actions.none { out[RulesBrain.askKey] = Answer(choice: step.rawValue, probabilities: [step.rawValue: 1]) }
                        continue
                    }
                    pick = names.first
                case Feelings.Speaking.questionKey:
                    if let speak, names.contains(speak.choice.rawValue) {
                        out[q.key] = Answer(choice: speak.choice.rawValue,
                                            probabilities: Dictionary(uniqueKeysWithValues: speak.p.map { ($0.key.rawValue, $0.value) }))
                        continue
                    }
                    pick = Feelings.Speaking.Choice.quiet.rawValue
                // Full voice's line: the rules' measure is the first option (`LiveLines.question`).
                case LiveLines.questionKey: pick = names.first
                default: pick = q.options.first { $0.name == "none" }?.name ?? names.first
                }
                if let pick { out[q.key] = Answer(choice: pick, probabilities: [pick: 1]) }
            }
            // What the feelings alone would show as the mood, and each
            // feeling's strength: no output's answer, kept in the pass
            // beside the mood the map set, to compare the two.
            if let felt { out[RulesBrain.feelsKey] = Answer(choice: felt.alone.mood, probabilities: felt.alone.named) }
            return out
        }

        /// The sign: a reply's line for the reply it makes (the agents'
        /// facts for a status), the idle beat held up unless the mood is
        /// cross or low, and a prompt's sign only when it sounds like
        /// something or says the name.
        func sign(_ q: Question) -> String? {
            let captions = q.options.filter { $0.name != "none" && $0.name != "facts" }
            let none = q.options.first { $0.name == "none" || $0.name == "facts" }?.name
            if q.options.contains(where: { $0.name == "facts" }) {
                guard let reply = read.reply, reply != "status" else { return "facts" }
                // A sorry is answered by the thanks reply's words, but no
                // thanks sign answers a sorry ("we rock", "yay!"): none.
                if read.slot == .wordsSorry { return none }
                let fits = captions.filter { $0.what.contains(" \(reply) reply") || $0.what.contains(" \(reply) or") || $0.what.contains("or \(reply) reply") }
                return fits.isEmpty ? none : fits[Int(roll % UInt64(fits.count))].name
            }
            guard !captions.isEmpty else { return none }
            switch read.slot {
            case .idle: return mood == "cross" || mood == "sad" ? none : captions[Int(roll % UInt64(captions.count))].name
            case .prompt: return none
            default: return captions[Int(roll % UInt64(captions.count))].name
            }
        }
    }

    /// Your words to Boop, by plain matching: what they are to the mood
    /// map and the reply they get. With no match, a curious huh.
    public enum Words {
        static let sorry = ["sorry", "my bad", "apolog", "didn't mean", "just kidding", "jk", "it's fine", "its fine"]
        static let thanks = ["thank", "thx", "ty "]
        static let kind = ["love you", "good boy", "good girl", "good job", "you're the best", "youre the best", "best buddy",
                           "cute", "cheer up", "proud of you", "well done", "nice work", "great job", "love ya", "awesome", "great work",
                           "good work", "shipped", "we did it", "nailed it", "wish me luck", "wish us luck", "fingers crossed", "you rock", "amazing", "thanks for",
                           "nice one", "good one", "well played", "it's ok", "its ok", "it's alright", "don't worry", "dont worry",
                           "no worries", "not your fault", "you tried", "did your best", "hang in there",
                           "you did it", "missed you", "miss you", "high five", "a hug", "hug me", "a kiss",
                           "merry christmas", "happy new year", "happy holidays", "happy birthday", "happy halloween",
                           "yay", "woohoo", "woo hoo", "hooray", "good news", "great news", "got the job", "promoted", "i passed",
                           "i won", "we won", "my birthday", "i'm happy", "im happy", "so happy", "it's friday", "its friday"]
        /// You off to something and wishing for luck, and your good news:
        /// both get a cheer, not a thank-you (`cheer`).
        static let luck = ["wish me luck", "wish us luck", "fingers crossed"]
        static let news = ["shipped", "we did it", "nailed it", "yay", "woohoo", "woo hoo", "hooray", "good news", "great news", "got the job",
                           "promoted", "i passed", "i won", "we won", "my birthday", "i'm happy", "im happy", "so happy", "it's friday", "its friday"]

        /// The tag of the reply's lines that cheer you on at `said`
        /// (`MomentOutput.luckTag`, `newsTag`), or nil when it asks for none.
        static func cheer(_ said: String) -> String? {
            let w = " " + said.lowercased() + " "
            guard !said.contains("?"), read(said).slot == .wordsKind else { return nil }
            if luck.contains(where: w.contains) { return MomentOutput.luckTag }
            return news.contains(where: w.contains) ? MomentOutput.newsTag : nil
        }

        /// The whole of what you said, for kind words: "be nice" is none.
        static let glad: Set<String> = ["nice", "cool", "so cool", "very cool", "wow", "sweet", "great", "perfect", "lovely", "hug", "hugs", "kiss",
                                        "ok cool", "very nice", "that's great", "that's awesome"]
        static let rude = ["stupid", "idiot", "dumb", "hate you", "useless", "ugly", "shut up", "go away", "annoying", "suck",
                           "fuck you", "fuck off", "fuck yourself", "screw you", "piss off"]
        /// Cross with something, not with Boop: a comfort.
        static let fedUp = ["ugh ", "ugh,", "ugh.", "ugh!", "damn", "dammit", "fuck", "shit", "frustrat", "hate this", "hate that", "headache", "need help",
                            "need a hug"]
        /// What you're cross with, when it isn't Boop: "this bug is so
        /// annoying".
        static let things = [" this ", " that ", " it ", " it's ", " that's ", " bug", " code", " build", " test", " the ", " my "]
        static let sad = ["i'm sad", "im sad", "pretty sad", "so sad", "been sad", "bad day", "rough day", "feel down",
                          "feeling down", "depressed", "lonely", "died", "passed away", "lost my", "awful day", "terrible day", "is sick",
                          "am sick", "i'm sick", "exhausted", "so tired", "i'm tired", "stressed", "burnt out", "burned out", "hurts",
                          "in hospital", "in the hospital", "to the hospital", "funeral", "got fired", "laid off", "broke up", "heartbroken"]
        static let hush = ["shh", "hush", "be quiet", "quiet please", "stop talking"]
        /// The whole of what you said, for a hush: "stop the tests" is none.
        static let stops: Set<String> = ["stop", "stop it", "stop that", "please stop", "stop please"]
        static let hello = ["hello", "hi ", "hey", "good morning", "morning", "howdy", "yo ", "i'm back", "im back", "i'm home", "im home"]
        static let bye = ["bye", "good night", "goodnight", "see you", "see ya", "later", "night night", "go to sleep", "nap time",
                          "sleep well", "sweet dreams", "sleep tight", "brb", "be right back", "be back", "going to lunch", "gotta go",
                          "heading out", "heading home", "have a meeting"]
        static let laugh = ["haha", "lol", "hehe", "silly", "funny", "tickle", "joke"]
        static let status = ["claude", "codex", "agent", "working on", "how's it going", "hows it going", "how is it going", "how long", "how many",
                             "is it done", "are they", "status", "progress", "the tests", "test pass", "tests pass", "finished",
                             "going on", "the build", "is it working", "still working", "done yet",
                             "did it work", "did it pass", "did it finish", "did it break", "is it ready", "any news",
                             "what happened", "what did it do", "what did they do"]
        /// Asking Boop to do something for an agent, which it never does: no.
        static let forAgent = ["tell claude", "tell codex", "tell it", "tell the agent", "approve", "say yes to", "click yes",
                               "accept it", "answer it"]
        static let allowed = ["you can talk", "talk now", "you can speak", "go ahead", "okay", "ok ", "alright", "sure", "yes", "yeah", "a break", "back to work",
                              "let's work", "let's go", "lets go", "let's do", "never mind", "nevermind", "forget it", "hold on", "one sec",
                              "one moment"]
        /// The whole of what you said, for the same.
        static let nods: Set<String> = ["wait", "really", "no way", "yup", "yep"]
        static let tricks = ["roll over", "dance", " sit ", "fetch", "do a trick", "jump", "sing", "spin"]
        /// Questions about Boop itself: yes.
        static let aboutBoop = ["are you", "you ok", "you okay", "can you hear", "can you see", "do you", "you there", "you awake", "wake up", "miss me"]
        /// A question a yes doesn't answer: "how old are you?" gets a shrug.
        static let open: Set<String> = ["what", "what's", "why", "how", "where", "when", "which"]
        /// Asking what's wrong with it: no, nothing is.
        static let fine = ["what's wrong", "whats wrong", "what's the matter", "whats the matter"]
        /// Asking who it is: a hello.
        static let who = ["your name", "who are you", "what are you called"]
        /// Asking after a mood of Boop's: the words, and the moods they name.
        static let moods: [(words: [String], moods: Set<String>)] = [
            (["mad", "angry", "cross", "grumpy", "annoyed"], [MomentRule.cross]),
            (["upset"], [MomentRule.cross, MomentRule.sad]),
            (["sad", "crying"], [MomentRule.sad, MoodOutput.missing]), (["lonely"], [MoodOutput.missing]),
            (["happy"], ["happy", "proud", "calm"]), (["proud"], ["proud"]),
        ]

        /// The moods `said` asks Boop about ("are you mad at me?", "why are
        /// you sad?"), or nil when it asks about none: the answer is yes or
        /// no, as its mood is.
        static func moodAsked(_ said: String) -> Set<String>? {
            let words = said.lowercased().split { !$0.isLetter && $0 != "'" }.map(String.init)
            guard words.count <= 7, let first = words.first, MomentOutput.questionWords.contains(first) || said.contains("?"),
                  let you = words.firstIndex(where: { $0 == "you" || $0 == "you're" }),
                  words[you] == "you're" || (you > 0 && words[you - 1] == "are") else { return nil }
            let after = words[(you + 1)...]
            return moods.first { $0.words.contains(where: after.contains) }?.moods
        }

        public static func read(_ said: String) -> Read {
            let w = " " + said.lowercased() + " "
            let whole = said.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            func has(_ list: [String]) -> Bool { list.contains { w.contains($0) } }
            if has(forAgent) { return Read(slot: .wordsQuestion, reply: "no") }
            if let asked = moodAsked(said) { return Read(slot: .wordsQuestion, reply: "yes", moodAsked: asked) }
            if stops.contains(whole) {
                return Read(slot: .wordsHush, cues: [.hush], reply: "hush")
            }
            if has(who) { return Read(slot: .wordsHello, reply: "hello") }
            if has(hush), !has(["you can talk", "talk now"]) { return Read(slot: .wordsHush, cues: [.hush], reply: "hush") }
            if has(sorry) { return Read(slot: .wordsSorry, cues: [.sorry], reply: "thanks") }
            // Hard words with no "you" in them, about a thing, are for the thing.
            let atBoop = w.contains(" you") || w.contains(" u ") || w.contains("boop") || !has(things)
            if has(rude), atBoop { return Read(slot: .wordsRude, cues: [.rudeWords], reply: "ouch") }
            if has(sad) || has(fedUp) || has(rude) { return Read(slot: .wordsSad, cues: [.sadNews], reply: "comfort") }
            if StatusReply.isWorkQuestion(said) { return Read(slot: .wordsQuestion, reply: "status") }
            let greets = hello.contains { w.hasPrefix(" " + $0) } || w.hasPrefix(" hi ")
            if greets { return Read(slot: .wordsHello, reply: "hello") }
            if has(status) { return Read(slot: .wordsQuestion, reply: "status") }
            if has(thanks) { return Read(slot: .wordsThanks, cues: [.kindWords], reply: "thanks") }
            if has(kind) || glad.contains(whole) { return Read(slot: .wordsKind, cues: [.kindWords], reply: "thanks") }
            if has(bye) { return Read(slot: .wordsBye, reply: "bye") }
            if has(hello) || w.contains("how are you") { return Read(slot: .wordsHello, reply: "hello") }
            if has(laugh) { return Read(slot: .words, reply: "hehe") }
            if has(tricks) || has(fine) { return Read(slot: .wordsQuestion, reply: "no") }
            let asksOpenly = whole.split(separator: " ").first.map { open.contains(String($0)) } ?? false
            if has(allowed) || nods.contains(whole) || (has(aboutBoop) && !asksOpenly) {
                return Read(slot: .wordsQuestion, reply: "yes")
            }
            return Read(slot: .words, reply: "huh")
        }
    }
}

/// A small seeded generator, so a seed repeats a run.
struct SplitMix {
    private var state: UInt64
    init(_ seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
