import Foundation

/// The feelings brain, inside the rules brain: what Boop feels, as ten
/// strengths from 0 to 1, and what it does from them, an ask at a decision
/// point (`Actions`) or a whim at a check-in (`Whims`).
///
/// It is a small net that nobody trained. Every number is written by
/// hand, below, from the pack's personality and the mood map, and each has a
/// name and one job, so a number can be read and changed like a line of
/// the pack. It reads what happened lately one thing at a time, oldest
/// first, and carries the feelings forward from each to the next (a
/// recurrent step, `step`): the feelings fade by the time gone by
/// (`halfLife`), the thing that happened pushes some of them up or down
/// (`pushes`, with a little of each push leaking to the feelings near it,
/// `near`), a few middle units add what depends on how Boop already felt
/// (`units`: kind words to an upset Boop ease it and don't cheer it), and
/// each strength stays between 0 and 1. A decision head then scores each
/// thing Boop may do from the feelings and the moment (`asks`, `whims`),
/// and a roll picks among scores that are close (`pick`).
///
/// No words go in: a thing that happened is its kind (`Happening`) and
/// when. It keeps nothing between decisions and learns nothing: the
/// feelings are worked out again from the transcript each time, and the
/// same day gives the same feelings for everyone.
///
/// The mood on the screen stays the mood map's (`MoodRules`). The feelings
/// lean on it (`anchored`), so what Boop does never argues with its face.
public enum Feelings {
    // MARK: What Boop feels

    /// One feeling. The first six are the pack's moods but calm, which is
    /// what's left when none is strong; the last four are never a mood on
    /// the screen, and only shape what Boop does.
    public enum Feeling: Int, CaseIterable, Sendable {
        case happy, proud, focused, cross, sad, lonely
        /// Wants you near right now.
        case company
        /// Cheeky and bright.
        case playful
        /// The day is long, or the hour is late.
        case tired
        /// Waiting to see how the work turns out.
        case tense

        /// The six that are moods, in the order a tie goes by.
        public static let moods: [Feeling] = [.happy, .proud, .focused, .cross, .sad, .lonely]

        public var name: String {
            switch self {
            case .happy: "happy"
            case .proud: "proud"
            case .focused: "focused"
            case .cross: "cross"
            case .sad: "sad"
            case .lonely: "lonely"
            case .company: "wants company"
            case .playful: "playful"
            case .tired: "tired"
            case .tense: "tense"
            }
        }
    }

    /// The ten strengths, each 0 to 1.
    public struct State: Equatable, Sendable {
        var v = [Double](repeating: 0, count: Feeling.allCases.count)
        public init() {}
        public init(_ set: [Feeling: Double]) { for (f, x) in set { self[f] = x } }

        public subscript(_ f: Feeling) -> Double {
            get { v[f.rawValue] }
            set { v[f.rawValue] = min(1, max(0, newValue)) }
        }

        /// The mood these feelings alone would show: the strongest of the
        /// six from `shows` up, or calm.
        public var mood: String {
            let best = Feeling.moods.max { self[$0] < self[$1] }!
            return self[best] >= Feelings.shows ? best.name : Feelings.calm
        }

        /// A relative weight for an already legal expression. The slot and
        /// the lasting mood still decide which faces can tell this story.
        func affinity(_ face: String, temperament: Temperament?) -> Double {
            let warmth = self[.company] + self[.lonely] + self[.happy]
            let play = self[.playful] + (temperament == .cheeky ? 0.65 : 0)
            let stress = self[.cross] + 0.4 * (self[.tense] + self[.tired])
            let edge: Double = switch temperament {
            case .grumpy: 1.25
            case .provocative: 0.65
            case .gentle: -0.2
            default: 0
            }
            let pull: Double = switch face {
            case "affectionate": warmth + (temperament == .gentle ? 1.5 : 0)
            case "mischievous": play + (temperament == .provocative ? 1.2 : 0)
            case "amused": play + self[.happy] * 0.5
            case "happy", "excited": self[.happy] + self[.proud] * 0.4
            case "proud": self[.proud] * 1.5
            case "pleased", "calm": self[.tired] + (temperament == .gentle ? 0.6 : 0)
            case "curious", "determined": self[.focused] + self[.tense] * 0.5
            case "annoyed", "grumpy", "angry": stress + edge
            case "wounded", "sad": self[.sad] + self[.lonely] * 0.25
            case "surprised": self[.tense]
            default: 0
            }
            return max(0.2, 1 + 3 * pull)
        }

        /// Each feeling by its name, for the transcript.
        public var named: [String: Double] {
            Dictionary(uniqueKeysWithValues: Feeling.allCases.map { ($0.name, self[$0]) })
        }
    }

    public static let calm = "calm"

    // MARK: The dials

    /// The sizes a push comes in: a little, some, a lot.
    static let little = 0.25, some = 0.5, lot = 0.75
    /// How big every push is, 1 as written.
    static let size = 1.0
    /// How much of a push leaks to the feelings near it (`near`), 1 as written.
    static let spread = 1.0
    /// How long feelings last, 1 as written: 2 holds each twice as long.
    static let memory = 1.0
    /// A feeling this strong shows: as the mood the feelings alone would
    /// show, and enough to move Boop to do something.
    static let shows = 0.3
    /// How close two scores must be for a roll to pick between them: the
    /// head's sharpness.
    static let tossUp = 0.25
    /// What doing nothing scores: a thing to do must beat it.
    static let floor = 0.0
    /// How far back it reads, and how many things at most.
    public static let windowMs: Int64 = 6 * 3_600_000
    static let mostTokens = 64

    // MARK: What happens

    /// One kind of thing that happens, as the mood map names them.
    public enum Happening: String, CaseIterable, Sendable {
        /// A turn finished done: short, long, very long.
        case shortDone, longDone, veryLongDone
        /// A check passing after it failed.
        case checkFixed
        /// A turn still working at a check-in.
        case longWorking
        /// A check failing; failing again, right after it failed.
        case checkFailed, checkFailedAgain
        /// A turn failed; a very long one; the agent gave up.
        case turnFailed, veryLongFailed, gaveUp
        /// You sound frustrated; you thank the agent.
        case frustrated, thanks
        /// Your words to Boop.
        case kindWords, sorry, rudeWords, sadNews, hush
        /// Your hand: a stroke or a hold, one poke, two in a row, three or
        /// more, a shake.
        case stroke, poke, twoPokes, threePokes, shake
        /// You back from away; after days.
        case back, backDays
        /// An ask of Boop's that you answered; one that you let go by.
        case answered, missed
        /// Something Boop noticed of your day (`Signal`), by its labels:
        /// something arrived; went well; went badly; a distraction; your
        /// work started; a long one (an hour or more) ended.
        case arrival, wentWell, wentBadly, distraction, workStarted, longEnded
    }

    /// What your words can be, which the writer may read better than the
    /// rules' key words do (`RulesDecision.tokens`).
    public static let words: Set<Happening> = [.frustrated, .thanks, .kindWords, .sorry, .rudeWords, .sadNews]

    /// A thing that happened, and when, and how much it weighs: 1 as
    /// written, a signal by its weight (`weights`).
    public struct Token: Equatable, Sendable {
        public var what: Happening
        public var at: Int64
        public var weight = 1.0
        public init(_ what: Happening, at: Int64, weight: Double = 1) {
            self.what = what
            self.at = at
            self.weight = weight
        }
    }

    /// How much a signal's push counts, by its weight.
    static let weights: [Signal.Weight: Double] = [.small: 0.5, .medium: 1, .big: 1.5]

    /// What each thing that happens pushes, the mood map as one table. A
    /// feeling not named isn't pushed.
    static let pushes: [Happening: [Feeling: Double]] = [
        // A plain moment keeps a plain face: a short turn done eases what's there.
        .shortDone: [.cross: -little, .tense: -some, .focused: -little],
        .longDone: [.happy: some, .proud: some, .cross: -little, .tense: -lot, .focused: -some],
        .veryLongDone: [.happy: lot, .proud: some, .cross: -little, .tense: -lot, .focused: -lot],
        .checkFixed: [.proud: lot, .cross: -little, .sad: -little, .tense: -lot],
        .longWorking: [.focused: some, .tense: little],
        .checkFailed: [.focused: some, .cross: little, .tense: some],
        .checkFailedAgain: [.cross: some, .tense: lot, .happy: -little],
        // Grumpy sooner than sad at a failure, unless it was very long.
        .turnFailed: [.cross: some, .happy: -some, .proud: -some, .tense: -little, .focused: -some],
        .veryLongFailed: [.sad: lot, .happy: -lot, .proud: -lot, .playful: -some, .tense: -some, .focused: -lot],
        .gaveUp: [.sad: lot, .happy: -lot, .proud: -lot, .playful: -some, .tense: -some, .focused: -lot],
        // Always on your side: your frustration makes it focused.
        .frustrated: [.focused: some, .playful: -lot],
        .thanks: [.happy: some, .cross: -little, .sad: -little],
        .kindWords: [.happy: lot, .cross: -little, .sad: -little, .company: -little],
        // Making up only brings an upset down: what's left is calm.
        .sorry: [.cross: -some, .sad: -some],
        // Drops the act where it matters.
        .rudeWords: [.sad: lot, .playful: -lot, .happy: -lot, .proud: -some],
        .sadNews: [.sad: lot, .playful: -some, .happy: -some],
        .hush: [.playful: -some],
        // A pet, when touched: a stroke calms, a shake startles, pokes wear on it.
        .stroke: [.cross: -little, .sad: -little, .company: -lot, .tense: -little],
        .poke: [.playful: 0.15, .company: -little],
        .twoPokes: [.cross: little],
        .threePokes: [.cross: some],
        .shake: [.tense: little, .playful: -little],
        .back: [.happy: some, .company: some],
        .backDays: [.happy: lot, .company: lot],
        .answered: [.happy: little, .playful: little, .company: -some],
        .missed: [.company: little, .playful: -little],
        // Your day, as Boop notices it: a little each, by its weight.
        .arrival: [.playful: 0.15, .focused: -little / 2],
        .wentWell: [.happy: little],
        .wentBadly: [.sad: little, .playful: -little],
        .distraction: [.playful: little, .focused: -little],
        .workStarted: [.focused: little],
        .longEnded: [.tired: little, .company: little],
    ]

    /// How a push up leaks to the feelings near it, so a feeling is a
    /// rough thing, not an exact one: a happy thing makes Boop a bit
    /// playful too. Times `spread`.
    static let near: [Feeling: [Feeling: Double]] = [
        .happy: [.playful: 0.3],
        .proud: [.happy: 0.3, .playful: 0.2],
        .playful: [.happy: 0.2],
        .cross: [.tense: 0.2],
        .sad: [.tired: 0.2, .company: 0.2],
        .lonely: [.company: 0.5],
        .tense: [.focused: 0.2],
    ]

    /// How many minutes each feeling takes to fade by half. Proud and
    /// playful fade in minutes, so a win leaves happy behind; sad lasts.
    /// Quiet never lowers a mood: every feeling fades toward none.
    static let halfLife: [Feeling: Double] = [
        .happy: 23, .proud: 11, .focused: 8, .cross: 14, .sad: 23, .lonely: 240,
        .company: 120, .playful: 10, .tired: 60, .tense: 10,
    ]

    /// A middle unit: a link that holds only when Boop already feels a
    /// certain way. At one of its happenings (`on`) it is on by how
    /// strong `from`'s feelings were just before, plus `bias`, between 0
    /// and 1, and it pushes `to` by that much. At any other it is off.
    struct Unit: Sendable {
        var name: String
        var on: Set<Happening>
        var from: [Feeling: Double]
        var bias = 0.0
        var to: [Feeling: Double]
    }

    /// The middle units. The first five are the mood map's own rules; the
    /// rest are quirks, small odd links kept on purpose.
    static let units: [Unit] = [
        // What ends an upset is calm, never happy: a good thing eases an
        // upset Boop and doesn't cheer it. Two units, by the size of the
        // cheer they take back.
        Unit(name: "no cheer while upset, a lot", on: [.kindWords, .veryLongDone, .backDays],
             from: [.cross: 4, .sad: 4], to: [.happy: -lot]),
        Unit(name: "no cheer while upset, some", on: [.thanks, .longDone, .back],
             from: [.cross: 4, .sad: 4], to: [.happy: -some]),
        // Your frustration finds Boop on your side, not cross.
        Unit(name: "on your side", on: [.frustrated], from: [.cross: 4], to: [.cross: -little]),
        // You back while it misses you: the hello is met lonely.
        Unit(name: "met lonely", on: [.back, .backDays], from: [.lonely: 2], to: [.happy: -some, .company: little]),
        // Rude words to a Boop that's already low go deeper.
        Unit(name: "hurt deeper", on: [.rudeWords], from: [.sad: 2], to: [.sad: little]),
        // The tension of a long wait lets go at a win, and comes out bouncy.
        Unit(name: "relief", on: [.shortDone, .longDone, .veryLongDone, .checkFixed], from: [.tense: 1.5],
             to: [.playful: some, .happy: little]),
        // A win after a fight is prouder.
        Unit(name: "hard won", on: [.longDone, .veryLongDone, .checkFixed], from: [.cross: 2], to: [.proud: little]),
        // Quirk: poke a cross Boop and now and then it teases back.
        Unit(name: "teases back", on: [.poke, .twoPokes], from: [.cross: 2], to: [.playful: little]),
        // Quirk: a playful Boop takes pokes as a game.
        Unit(name: "giggly", on: [.twoPokes, .threePokes], from: [.playful: 2], bias: -0.5, to: [.cross: -little, .playful: little]),
        // Quirk: praise a proud Boop and it gets smug.
        Unit(name: "smug", on: [.stroke, .kindWords], from: [.proud: 2], to: [.playful: little]),
        // Quirk: a tired Boop takes a failure to heart, more sad than cross.
        Unit(name: "worn out", on: [.turnFailed, .checkFailedAgain], from: [.tired: 2], bias: -0.5, to: [.sad: little, .cross: -little]),
        // Quirk: a win late in a long day is a second wind.
        Unit(name: "second wind", on: [.longDone, .veryLongDone, .checkFixed], from: [.tired: 2], bias: -0.5, to: [.playful: little]),
        // Quirk: stroke a sulking Boop and the sulk melts into wanting you near.
        Unit(name: "sulk melts", on: [.stroke], from: [.cross: 2], to: [.company: little]),
    ]

    // MARK: You and the day

    /// How things stand beyond what happened: you, the agents and the day,
    /// as the runtime knows them. Nil fields are unknown, and count for nothing.
    public struct Standing: Equatable, Sendable {
        /// An agent works, or waits on you.
        public var busy = false
        /// Since you last touched or talked to Boop, came back or first
        /// showed up today (`MemoryReader.Tallies.untouchedMs`); at the Mac today.
        public var untouchedMs: Int64?
        public var hereMs: Int64?
        /// Since you last touched or talked to Boop, across days and
        /// absences: nil while you're away, or before any touch.
        public var sinceTouchedMs: Int64?
        /// 0 to 100.
        public var closeness: Double?
        public var failedToday = 0
        public var ledger: InviteLedger?
        /// Minutes since midnight.
        public var minuteOfDay: Int?
        /// A request waits on you; you are on a call; you are speaking;
        /// Talk is quiet. What the speaking head reads (`Speaking.Room`).
        public var needsYou = false, onCall = false, youSpeak = false, hushed = false
        /// The agent that waits on you, `codex on "api"`, for the page.
        public var waiting: String?
        /// The conditions true now (on a call, the app in front), each
        /// with when it started and its facts (`OpenConditions`).
        public var open: [String: OpenConditions.Open] = [:]
        public init() {}
    }

    /// With no touch and no word from you this long, across days and
    /// absences, Boop is lonely when you're next there, until you touch it
    /// or talk to it. The owner's: lonely if unused for a day, and not
    /// lonely all the time.
    public static let lonelyAfterMs: Int64 = 24 * 3_600_000

    /// What how things stand adds to the feelings, as they're read: each
    /// hour untouched it wants company a little more, the evening and then
    /// the night tire it, a long day at the Mac too, and days with little
    /// time together are lonely, which only time together brings down;
    /// a day with no touch at all (`lonelyAfterMs`) is lonely too.
    static func standing(_ s: Standing) -> [Feeling: Double] {
        var push: [Feeling: Double] = [:]
        if let ms = s.untouchedMs { push[.company] = little * min(3, Double(ms) / 3_600_000) }
        var tired = 0.0
        if let m = s.minuteOfDay {
            if m >= 20 * 60 || m < 5 * 60 { tired += 0.3 }
            if m >= 22 * 60 || m < 5 * 60 { tired += 0.3 }
        }
        if let ms = s.hereMs { tired += 0.2 * min(1, max(0, Double(ms) / 3_600_000 - 4) / 4) }
        if tired > 0 { push[.tired] = tired }
        if let c = s.closeness, c < Closeness.Stage.content.from {
            push[.lonely] = min(1, (Closeness.Stage.content.from - c) / Closeness.Stage.content.from * 1.5)
        }
        // A whole day with no touch and no word: lonely, however close it was.
        if let ms = s.sinceTouchedMs, ms >= lonelyAfterMs { push[.lonely] = max(push[.lonely] ?? 0, 0.7) }
        return push
    }

    // MARK: The step

    /// The feelings after `token`, from the feelings `s` as of `last`.
    static func step(_ s: State, last: Int64?, _ token: Token, temperament: Temperament? = nil) -> State {
        var next = faded(s, by: last.map { token.at - $0 } ?? 0, temperament: temperament)
        let before = next
        var push = pushes[token.what] ?? [:]
        for unit in units where unit.on.contains(token.what) {
            let on = min(1, max(0, unit.from.reduce(unit.bias) { $0 + $1.value * before[$1.key] }))
            for (f, w) in unit.to { push[f, default: 0] += w * on }
        }
        // A profile changes sensitivity to *play*, never the facts of a turn,
        // the response to bad news, or what a missed request means.
        if [.poke, .twoPokes, .threePokes].contains(token.what) {
            switch temperament {
            case .gentle: push[.cross, default: 0] *= 0.5
            case .cheeky: push[.playful, default: 0] += 0.1
            case .grumpy: push[.cross, default: 0] += 0.16
            case .provocative:
                push[.playful, default: 0] += 0.14
                push[.cross, default: 0] += 0.08
            case nil: break
            }
        }
        add(push.mapValues { $0 * token.weight }, to: &next)
        return next
    }

    /// `push` on `s`, times `size`, each push up leaking to the feelings near it.
    static func add(_ push: [Feeling: Double], to s: inout State) {
        var total = push
        for (f, x) in push where x > 0 {
            for (to, share) in near[f] ?? [:] { total[to, default: 0] += x * share * spread }
        }
        for (f, x) in total { s[f] += x * size }
    }

    /// `s` after `ms` with nothing happening.
    static func faded(_ s: State, by ms: Int64, temperament: Temperament? = nil) -> State {
        guard ms > 0 else { return s }
        var out = s
        let minutes = Double(ms) / 60_000
        for f in Feeling.allCases {
            let persistence: Double = switch (temperament, f) {
            case (.gentle, .cross): 0.6
            case (.grumpy, .cross): 1.4
            case (.provocative, .playful), (.cheeky, .playful): 1.25
            default: 1
            }
            out[f] = s[f] * pow(0.5, minutes / ((halfLife[f] ?? 30) * memory * persistence))
        }
        return out
    }

    /// What Boop feels at `now`, after `tokens`, oldest first, as things stand.
    /// By `net`, when Boop runs on one, as every answer here is.
    public static func feel(_ tokens: [Token], now: Int64, standing: Standing = Standing(),
                            temperament: Temperament? = nil, by net: FeelingsNet? = nil) -> State {
        if let net { return net.feel(tokens, now: now, standing: standing, temperament: temperament) }
        var s = State()
        var last: Int64?
        for token in tokens.suffix(mostTokens) where token.at <= now && now - token.at <= windowMs {
            s = step(s, last: last, token, temperament: temperament)
            last = token.at
        }
        s = faded(s, by: last.map { now - $0 } ?? 0, temperament: temperament)
        add(Self.standing(standing), to: &s)
        return s
    }

    /// The feelings leaning on the mood on the screen, `mood` at an
    /// upset's `level`: that feeling is at least as strong as its face
    /// says, and no other mood's feeling is as strong (under a calm face,
    /// none is more than some), so what Boop does goes with the face it
    /// shows. The feelings that aren't moods stay as they are.
    public static func anchored(_ s: State, mood: String, level: Int, by net: FeelingsNet? = nil) -> State {
        var out = s
        let shown = Feeling.moods.first { $0.name == mood }
        var top = some
        if let f = shown {
            out[f] = max(s[f], 0.45 + 0.15 * Double(max(1, min(3, level))))
            top = out[f] - 0.1
        }
        for g in Feeling.moods where g != shown { out[g] = min(out[g], top) }
        // A feeling the screen shows leaks as a push does.
        if let f = shown { for (to, share) in (net?.near ?? near)[f] ?? [:] { out[to] = max(out[to], out[f] * share * spread) } }
        return out
    }

    /// How much a held low mood takes from each bright feeling as Boop
    /// tells how it feels (`told`), times the mood's strength: at 1.2 a
    /// mood that just turned low (0.6) leaves under a third of it.
    static let damps: [Feeling: Double] = [.happy: 1.2, .proud: 1.2, .playful: 1.2]
    /// How far under a held low mood any other feeling is told.
    static let under = 0.05

    /// The feelings as Boop tells them to the writer (`PageFields.Mood.feelings`): as
    /// they are, but while a low `mood` holds (`Fit.lowMoods`) the bright
    /// ones damped by it (`damps`) and none as strong as the mood itself,
    /// so a cross Boop isn't told as playful first. What it does from its
    /// feelings reads them undamped.
    public static func told(_ s: State, mood: String) -> State {
        guard Fit.low(mood), let held = Feeling.moods.first(where: { $0.name == mood }) else { return s }
        var out = s
        for f in Feeling.allCases where f != held {
            out[f] = min(s[f] * max(0, 1 - (damps[f] ?? 0) * s[held]), s[held] - under)
        }
        return out
    }

    /// The feelings that stand out in `mood` (`told`), the strongest
    /// first, for a page: `playful 0.6, tired 0.4`; empty for none.
    public static func inWords(_ s: State, mood: String) -> String {
        let told = told(s, mood: mood)
        let strong = Feeling.allCases.map { ($0, told[$0]) }.filter { $0.1 >= 0.35 }.sorted { $0.1 > $1.1 }.prefix(3)
        // The feeling by its name: its raw value is a number.
        return strong.map { "\($0.0) \(String(format: "%.1f", $0.1))" }.joined(separator: ", ")
    }

    // MARK: The decision head

    /// What the moment is, beyond the feelings, each 0 to 1.
    public enum Moment: Int, CaseIterable, Sendable {
        /// What just happened: a win, a failure, you back, a quiet stretch.
        case win, fail, back, quiet
        /// A big one: a very long turn, days away.
        case big
        /// An agent works, or waits on you; an agent works at this check-in.
        case busy, working
        /// From 22:00 to 5:00.
        case late
        /// Asks today, over 10.
        case asksToday
        /// How hard an upset on the screen holds Boop (`grip`).
        case upset
        /// Boop asked, and not as an offer, in the last `askRestMs`.
        case askedLately
        /// Boop asked or offered in the last `offerRestMs`.
        case offeredLately
        // Each ask: its last ones unanswered, over 3; answered ever, over 3.
        case missedPalm, missedLean, missedBack, missedNose, missedUp
        case answeredPalm, answeredLean, answeredNose, answeredUp
        /// Something Boop noticed of your day: an arrival; a distraction.
        case arrival, distraction
        /// Your work has been going on an hour or more: a stretch of it,
        /// the same kind of app in front (a condition about your work).
        case long
        /// Your work is under way: a condition about it is open.
        case atWork
        /// Small talk Boop made today, of its budget; how lately it noticed
        /// anything aloud, 1 just now and 0 an hour on; how many of the
        /// same came today, 1 from `commonAt`; your alerts' cards shown
        /// today, 1 from `alertsBusyAt` (`NoticingRules.Weigh`).
        case saidToday, saidLately, common, alertsToday
        /// The low mood that what just happened ended: you back to a Boop
        /// that was lonely, a win after it was cross.
        case wasCross, wasSad, wasLonely
        /// How long you were away, as you come back: 1 from `awayLongMs`.
        case away
    }

    /// Your work open this long is `long`, and a condition that lasted
    /// this long and ended a long one; the same this many times in an hour
    /// is no new start of your work; long ones ending within `togetherMs`
    /// of each other end one thing.
    static let awayLongMs = 3 * 3_600_000.0
    static let repeatedAt: Int64 = 3, togetherMs: Int64 = 60_000

    /// One row of the head: what a thing to do scores, from a start
    /// (`bias`), the feelings and the moment.
    struct Row: Sendable {
        var bias = 0.0
        var feel: [Feeling: Double] = [:]
        var at: [Moment: Double] = [:]
    }

    /// How hard an upset on the screen holds Boop, by its level, for
    /// `Moment.upset`. A win makes up with a cross Boop at its first level
    /// (`MoodRules`), so that one leaves it free.
    static let grip: [String: [Double]] = ["cross": [0, 0.8, 1], "sad": [0.8, 0.9, 1]]

    /// What an upset takes from each playful ask, times its `grip`: more
    /// than the rest of a row can add up to, so an upset asks for comfort
    /// or sulks, and never plays (`FeelingsTests` sweeps it).
    static let noPlay = -5.0

    /// The asks, each by the feelings it comes from and the moment it fits.
    static let asks: [String: Row] = [
        // A win worth sharing.
        Actions.highFive.id: Row(bias: 0.2, feel: [.proud: 1, .happy: 0.8, .playful: 0.6, .sad: -1.3, .lonely: -3, .cross: -0.4],
                                 at: [.win: 0.6, .missedPalm: -1.5, .answeredPalm: 0.2, .upset: noPlay]),
        // Bright and cheeky.
        Actions.nose.id: Row(feel: [.playful: 1, .happy: 1.2, .cross: -1, .sad: -1, .company: -0.6, .tired: -0.3],
                             at: [.win: -0.2, .missedNose: -1.5, .answeredNose: 0.2, .upset: noPlay]),
        // Wants you near; or low, for comfort.
        // A long stretch leans to it, and to a pick-up: time for a pause.
        Actions.pet.id: Row(bias: 0.1, feel: [.company: 1, .sad: 0.9, .lonely: 0.6, .tired: 0.2, .cross: -0.5],
                            at: [.back: 0.3, .quiet: 0.2, .fail: 0.2, .long: 0.3, .missedLean: -1.5, .answeredLean: 0.2]),
        // It missed you.
        Actions.pickUp.id: Row(bias: -0.3, feel: [.lonely: 2.6, .company: 0.8, .cross: -0.5],
                               at: [.back: 0.2, .big: 0.8, .long: 0.3, .missedUp: -1.5, .answeredUp: 0.2, .upset: noPlay]),
        // Low at a failure: its back turned, peeking.
        Actions.back.id: Row(bias: -0.2, feel: [.sad: 1, .cross: 0.6], at: [.fail: 0.8, .missedBack: -1.5]),
        // Cross: a grumpy back that takes two strokes. A win is grudging, not grumpy.
        Actions.grumpy.id: Row(bias: -0.3, feel: [.cross: 1.5], at: [.fail: 0.5, .back: 0.4, .quiet: 0.4, .win: -0.6, .missedBack: -1.5]),
        // Nothing: in the middle of work, late on a day of many asks.
        Actions.none: Row(bias: floor, feel: [.tired: 0.3], at: [.busy: 5, .asksToday: 0.6]),
    ]

    /// The whims (`Whims`), each by the feelings it comes from. Each starts
    /// well under nothing's score, further than a roll reaches, so no
    /// feeling strong means no whim: a plain moment stays plain. A feeling
    /// at about a half gives its whim a chance, and a strong one makes it sure.
    static let whims: [String: Row] = [
        // A little victory hop.
        "hop": Row(bias: -0.6, feel: [.proud: 1, .playful: 1, .happy: 0.5, .sad: -1, .cross: -1, .tired: -0.4, .tense: -0.5]),
        // It looks up at you, hoping.
        "hopeful": Row(bias: -0.6, feel: [.company: 1, .lonely: 0.6, .playful: 0.2, .cross: -0.8], at: [.quiet: 0.2, .working: -0.2]),
        // A peek over at you.
        "peek": Row(bias: -0.6, feel: [.company: 0.8, .playful: 0.5, .cross: -0.5, .sad: -0.3], at: [.working: 0.2, .distraction: 0.2]),
        // It thinks the work over.
        "chin": Row(bias: -0.6, feel: [.focused: 1, .tense: 0.3, .tired: -0.3], at: [.working: 0.3, .quiet: -0.4]),
        // A fidget: its thumbs twiddle.
        "twiddle": Row(bias: -0.6, feel: [.tense: 1.1, .focused: 0.2, .cross: -0.3], at: [.working: 0.2]),
        // Fingers drumming, put out.
        "drum": Row(bias: -0.6, feel: [.cross: 0.9, .tense: 0.7, .sad: -0.5]),
        // A sigh and a slump.
        "sink": Row(bias: -0.6, feel: [.sad: 1.1, .tired: 0.4, .lonely: 0.3, .playful: -0.5]),
        // A big yawn.
        "yawn": Row(bias: -0.6, feel: [.tired: 1.1, .tense: -0.5, .playful: -0.3], at: [.late: 0.2]),
        // A stretch at the desk.
        "stretch": Row(bias: -0.6, feel: [.tired: 0.7, .focused: 0.5], at: [.working: 0.3, .long: 0.3]),
        // A look round the room.
        "look": Row(bias: -0.6, feel: [.playful: 0.7, .happy: 0.4, .tense: -0.4, .sad: -0.5, .cross: -0.5], at: [.quiet: 0.2, .arrival: 0.2]),
        // A slow rock from side to side, passing the time.
        "rock": Row(bias: -0.6, feel: [.lonely: 0.9, .company: 0.5, .tired: 0.3, .playful: -0.3], at: [.quiet: 0.2]),
        // It lets go and melts into a puddle.
        "melt": Row(bias: -0.8, feel: [.tired: 0.8, .tense: 0.5, .cross: 0.3]),
        Actions.none: Row(bias: floor),
    ]

    /// Whether Boop says the small talk it noticed or keeps it to itself
    /// (`NoticingRules.small`). Saying starts over keeping, so a calm Boop
    /// with nothing said yet comments; what has it bright and wanting you
    /// leans to saying; low, cross, tired, tense or focused leans to
    /// keeping, and so does each comment made today, one made lately, the
    /// same thing again and again, a day busy with your alerts, and your
    /// work under way. An agent at
    /// work weighs most: on its day Boop says about one, on a quiet day
    /// two or three (`NoticingsTests`' replayed days).
    static let notices: [String: Row] = [
        NoticingRules.say: Row(bias: 0.6, feel: [.playful: 0.6, .company: 0.5, .happy: 0.4, .proud: 0.2,
                                              .tired: -0.6, .cross: -0.8, .sad: -0.8, .tense: -0.5, .focused: -0.3],
                           at: [.saidToday: -0.6, .saidLately: -0.3, .common: -0.5, .alertsToday: -0.3, .atWork: -0.15, .busy: -0.7,
                                .late: -0.2]),
        NoticingRules.keep: Row(bias: floor),
    ]

    /// How many of the same in a day make it common, and how long after
    /// one noticed aloud the next is no longer soon after it.
    static let commonAt = 10.0, saidLatelyMs = 3_600_000.0
    /// How many of your alerts' cards in a day make it a busy one.
    static let alertsBusyAt = 8.0

    /// The moment of small talk: `w` as numbers.
    public static func moment(_ w: NoticingRules.Weigh) -> [Moment: Double] {
        var x: [Moment: Double] = [
            .saidToday: Double(w.saidToday) / Double(NoticingRules.smallPerDay),
            .common: Double(max(0, w.sameToday - 1)) / commonAt,
            .alertsToday: Double(w.alertsToday) / alertsBusyAt,
        ]
        if let ms = w.sinceLastMs { x[.saidLately] = 1 - Double(ms) / saidLatelyMs }
        return x.mapValues { min(1, max(0, $0)) }
    }

    /// The moment of small talk weighed by `w`, as things `stand` at `now`.
    public static func moment(_ w: NoticingRules.Weigh, standing s: Standing, at now: Int64) -> [Moment: Double] {
        moment(nil, standing: s, at: now).merging(moment(w)) { _, b in b }
    }

    /// Whether Boop says its small talk, for the feelings `s` at the
    /// moment `x` (`moment(_:standing:at:)`), and each choice's share of
    /// the roll.
    public static func speaks(_ s: State, at x: [Moment: Double], roll: UInt64, by net: FeelingsNet? = nil,
                              temperament: Temperament? = nil) -> (say: Bool, p: [String: Double]) {
        let all = net.map { $0.notices.mapValues { $0.score(s, x, temperament) } } ?? scores(notices, s, x)
        let pick = pick(all, among: [NoticingRules.say, NoticingRules.keep], roll: roll)
        return (pick?.choice == NoticingRules.say, pick?.p ?? [:])
    }

    /// Whether Boop says the small talk `n` it noticed at the event `seq`,
    /// for the feelings `s` as things `stand` at `now`, and saying's share
    /// of the roll: rolled by the event and the noticing, so a replay
    /// answers the same (`NoticingRules.roll`). Nil for what isn't small talk.
    public static func speaks(_ n: NoticingRules.Noticing, feels s: State, standing: Standing, at now: Int64,
                              seq: Int, by net: FeelingsNet? = nil, temperament: Temperament? = nil) -> (say: Bool, share: Double)? {
        guard let w = n.weigh else { return nil }
        let pick = speaks(s, at: moment(w, standing: standing, at: now), roll: NoticingRules.roll(seq, n), by: net, temperament: temperament)
        return (pick.say, pick.p[NoticingRules.say] ?? 0)
    }

    /// The moment, as numbers: what `read` says just happened, and how
    /// things stand at `now` (nil: nothing is `long`), under `mood`, the
    /// one on the screen, at an upset's `level`.
    public static func moment(_ read: RulesDecision.Read?, standing s: Standing, working: Bool = false,
                              at now: Int64? = nil, mood: String = calm, level: Int = 1) -> [Moment: Double] {
        var x: [Moment: Double] = [:]
        if let grip = grip[mood] { x[.upset] = grip[max(1, min(grip.count, level)) - 1] }
        switch read?.slot {
        case .doneVeryShort?, .doneShort?, .doneLong?, .checkFixed?: x[.win] = 1
        case .doneVeryLong?: x[.win] = 1; x[.big] = 1
        case .failed?, .checkFailed?, .checkFailing?: x[.fail] = 1
        case .failedVeryLong?, .gaveUp?: x[.fail] = 1; x[.big] = 1
        case .back?, .backMissingYou?: x[.back] = 1
        case .backDays?: x[.back] = 1; x[.big] = 1
        case .idle?: x[.quiet] = 1
        default: break
        }
        if let signal = read?.signal, signal.seen {
            if signal.labels.sort == .arrived { x[.arrival] = 1 }
            if signal.labels.sort == .distraction { x[.distraction] = 1 }
        }
        if let now {
            let work = s.open.filter { $0.value.labels(of: $0.key)?.about == .work }
            if !work.isEmpty { x[.atWork] = 1 }
            if work.contains(where: { now - $0.value.since >= Signal.longMs }) { x[.long] = 1 }
        }
        if s.busy { x[.busy] = 1 }
        if working { x[.working] = 1 }
        if let m = s.minuteOfDay, m >= 22 * 60 || m < 5 * 60 { x[.late] = 1 }
        if let ledger = s.ledger {
            x[.asksToday] = Double(ledger.askedToday) / Double(InviteLedger.mostADay)
            let missed: [Skit.Invite.Pose: Moment] = [.palm: .missedPalm, .lean: .missedLean, .back: .missedBack, .nose: .missedNose, .up: .missedUp]
            let answered: [Skit.Invite.Pose: Moment] = [.palm: .answeredPalm, .lean: .answeredLean, .nose: .answeredNose, .up: .answeredUp]
            for (pose, p) in ledger.poses {
                guard let pose = Skit.Invite.Pose(rawValue: pose) else { continue }
                if let m = missed[pose] { x[m] = Double(p.missedInARow) / 3 }
                if let m = answered[pose] { x[m] = Double(p.answered) / 3 }
            }
        }
        return x.mapValues { min(1, max(0, $0)) }
    }

    /// Each of `rows`' scores for the feelings `s` at the moment `x`.
    static func scores(_ rows: [String: Row], _ s: State, _ x: [Moment: Double]) -> [String: Double] {
        rows.mapValues { row in
            row.feel.reduce(row.bias) { $0 + $1.value * s[$1.key] } + row.at.reduce(0) { $0 + $1.value * (x[$1.key] ?? 0) }
        }
    }

    /// The pick among `offered` by their scores, `all`, and each one's share
    /// of the roll: the best score wins outright unless another is within
    /// `tossUp` of it, and then `roll` picks among those, the nearer the
    /// likelier. Nil when nothing offered has a row.
    static func pick(_ all: [String: Double], among offered: [String], roll: UInt64) -> (choice: String, p: [String: Double])? {
        let scored = offered.compactMap { name in all[name].map { (name, $0) } }
        guard let best = scored.map(\.1).max() else { return nil }
        let close = scored.filter { $0.1 >= best - tossUp }
        let weights = close.map { exp(($0.1 - best) / tossUp) }, total = weights.reduce(0, +)
        var p: [String: Double] = [:]
        for (i, n) in close.enumerated() { p[n.0] = weights[i] / total }
        var r = Double(roll % 1_000_000) / 1_000_000 * total
        for (i, n) in close.enumerated() {
            if r < weights[i] { return (n.0, p) }
            r -= weights[i]
        }
        return (close[close.count - 1].0, p)
    }

    /// The ask among `offered` (`Actions.offered`, with none) for the
    /// feelings `s` at the moment `x`.
    public static func ask(_ s: State, at x: [Moment: Double], among offered: [String], roll: UInt64, by net: FeelingsNet? = nil,
                           temperament: Temperament? = nil) -> (choice: String, p: [String: Double])? {
        pick(askScores(s, at: x, by: net, temperament: temperament), among: offered, roll: roll)
    }

    /// The whim among `offered` (`Whims`' ids, with none) for the feelings
    /// `s` at the moment `x`.
    public static func whim(_ s: State, at x: [Moment: Double], among offered: [String], roll: UInt64, by net: FeelingsNet? = nil,
                            temperament: Temperament? = nil) -> (choice: String, p: [String: Double])? {
        let all = net.map { $0.whims.mapValues { $0.score(s, x, temperament) } } ?? scores(whims, s, x)
        return pick(all, among: offered, roll: roll)
    }

    /// How hard Boop asks. Most feelings only show: the Moment plays and
    /// asks nothing. A stronger one offers: the pose with no word, for a
    /// short while, and nothing is lost if it goes by. A strong one asks.
    public enum Step: String, Sendable, CaseIterable { case show, offer, ask }

    /// An ask scores this far over asking nothing to be offered, and this
    /// far to be asked; and the asks in a Boop day after which a strong
    /// one is offered too.
    public static let offerOver = 1.6, askOver = 2.5, asksADay = 2
    /// After an ask, the next strong one within this long is offered.
    public static let askRestMs: Int64 = 3_600_000
    /// After an ask or an offer, a feeling within this long only shows:
    /// its palm was just up, and it leaves you be.
    public static let offerRestMs: Int64 = 20 * 60_000
    /// What coming back adds to an ask's score for its step.
    public static let backOver = 1.5

    /// The step for `ask`, the pick, for the feelings `s` at the moment
    /// `x`. Asking nothing is a show.
    public static func askStep(_ s: State, at x: [Moment: Double], ask: String, by net: FeelingsNet? = nil,
                               temperament: Temperament? = nil) -> Step {
        let all = askScores(s, at: x, by: net, temperament: temperament)
        guard ask != Actions.none, let score = all[ask] else { return .show }
        // You just came back: you're right there, and it missed you.
        // A net has learned both: the pick beats asking nothing by enough to
        // be offered, and coming back is a number of its rows.
        let over = score - (all[Actions.none] ?? 0) + (net == nil ? (x[.back] ?? 0) * backOver : 0)
        if over < (net == nil ? offerOver : 0) || x[.offeredLately] != nil { return .show }
        let asked = (x[.asksToday] ?? 0) * Double(InviteLedger.mostADay)
        return over >= (net?.askOver.score(s, x, temperament) ?? askOver) && asked < Double(asksADay) && x[.askedLately] == nil ? .ask : .offer
    }

    /// Every ask's score for the feelings `s` at the moment `x`: what a
    /// replay shows beside the pick.
    public static func askScores(_ s: State, at x: [Moment: Double], by net: FeelingsNet? = nil, temperament: Temperament? = nil) -> [String: Double] {
        net.map { $0.asks.mapValues { $0.score(s, x, temperament) } } ?? scores(asks, s, x)
    }

    // MARK: Reading the transcript

    /// What an event is to the feelings as tokens at `at`: its
    /// happenings, each weighed by the signal's weight, 1 for anything else.
    public static func tokens(_ read: RulesDecision.Read, at: Int64) -> [Token] {
        let weight = read.signal.map { weights[$0.labels.weight] ?? 1 } ?? 1
        return happenings(read).map { Token($0, at: at, weight: weight) }
    }

    /// What an event is to the feelings, by how the rules read it
    /// (`RulesDecision.read`, with the cues its reading added): none for
    /// most events.
    public static func happenings(_ read: RulesDecision.Read) -> [Happening] {
        var out: [Happening] = []
        let c = read.cues
        switch read.slot {
        case .doneVeryLong: out.append(.veryLongDone)
        case .doneLong: out.append(.longDone)
        case .doneShort, .doneVeryShort: out.append(.shortDone)
        case .checkFixed: out.append(.checkFixed)
        case .checkFailing: out.append(.checkFailedAgain)
        case .checkFailed: out.append(.checkFailed)
        case .failed: out.append(.turnFailed)
        case .failedVeryLong: out.append(.veryLongFailed)
        case .gaveUp: out.append(.gaveUp)
        case .poke: out.append(.poke)
        case .pokes: out.append(.twoPokes)
        case .pokesMany: out.append(.threePokes)
        case .stroke, .hold: out.append(.stroke)
        case .shake: out.append(.shake)
        case .back, .backMissingYou: out.append(.back)
        case .backDays: out.append(.backDays)
        case .signal:
            // What Boop didn't see happen moves nothing.
            guard let signal = read.signal, signal.seen else { break }
            switch signal.labels.sort {
            case .arrived: out.append(.arrival)
            case .wentWell: out.append(.wentWell)
            case .wentBadly: out.append(.wentBadly)
            case .distraction: out.append(.distraction)
            // Back and forth to your work isn't a new start each time, nor
            // is more of it while some is under way: one sit-down, one start.
            // Focus counts as one thing, whichever of your work opened it.
            case .started where signal.labels.about == .work && signal.countHour < repeatedAt && signal.alikeOpen == 0:
                out.append(.workStarted)
            // A long one of yours or with others, not the weather's; and of
            // those ending together, the first.
            case .ended where (signal.lastedMs ?? 0) >= Signal.longMs && signal.labels.about != .you
                && (signal.sinceAlikeEndMs ?? .max) >= togetherMs:
                out.append(.longEnded)
            // An alert you asked for is yours: it moves nothing.
            case .started, .ended, .alert: break
            }
        default: break
        }
        if c.contains(.frustrated) { out.append(.frustrated) }
        if c.contains(.thanks) { out.append(.thanks) }
        if c.contains(.kindWords) { out.append(.kindWords) }
        if c.contains(.sorry) { out.append(.sorry) }
        if c.contains(.rudeWords) { out.append(.rudeWords) }
        if c.contains(.sadNews) { out.append(.sadNews) }
        if c.contains(.hush) { out.append(.hush) }
        return out
    }
}
