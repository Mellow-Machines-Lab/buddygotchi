import Foundation

/// The feelings brain, inside the rules brain: what Boop feels, as ten
/// strengths from 0 to 1, and what it does from them, an ask at a decision
/// point (`Actions`) or a whim at a check-in (`Whims`).
///
/// Its numbers are learned from the pack's words (`FeelingsNet`,
/// `steering/feelings.json`): how things that happen push the feelings, how
/// they fade, and what each thing Boop may do scores. This is the rest: the
/// feelings' and moments' names, how the transcript reads as them, and the
/// limits that are never learned, such as how many asks a day.
///
/// No words go in: a thing that happened is its kind (`Happening`) and
/// when. It keeps nothing between decisions: the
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

        /// Each feeling by its name, for the transcript.
        public var named: [String: Double] {
            Dictionary(uniqueKeysWithValues: Feeling.allCases.map { ($0.name, self[$0]) })
        }
    }

    public static let calm = "calm"

    // MARK: The dials

    /// A feeling this strong shows: as the mood the feelings alone would
    /// show, and enough to move Boop to do something.
    static let shows = 0.3
    /// How close two scores must be for a roll to pick between them: the
    /// head's sharpness.
    static let tossUp = 0.25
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
        /// Your words to Boop: kind ones, praise for the work, and the rest.
        case kindWords, praise, sorry, rudeWords, sadNews, hush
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
    public static let words: Set<Happening> = [.frustrated, .thanks, .kindWords, .praise, .sorry, .rudeWords, .sadNews]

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
        /// How each agent stands with its plan's limit.
        public var limits: [LimitsSource.Standing] = []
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
        /// The day has had its high fives, `palmsADay`, asked or offered.
        case palmsDone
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
        /// The mood on the screen; calm is none of them.
        case shownHappy, shownProud, shownFocused, shownCross, shownSad, shownLonely
        /// How long you were away, as you come back: 1 from `awayLongMs`.
        case away
        /// How long Boop has sat still at a check-in, since it last did
        /// anything you could see: 1 from `stillLongMs`.
        case still
    }

    /// Your work open this long is `long`, and a condition that lasted
    /// this long and ended a long one; the same this many times in an hour
    /// is no new start of your work; long ones ending within `togetherMs`
    /// of each other end one thing.
    static let awayLongMs = 3 * 3_600_000.0
    static let stillLongMs: Int64 = 3_600_000
    static let repeatedAt: Int64 = 3, togetherMs: Int64 = 60_000

    /// How hard an upset on the screen holds Boop, by its level, for
    /// `Moment.upset`. A win makes up with a cross Boop at its first level
    /// (`MoodRules`), so that one leaves it free.
    static let shown: [String: Moment] = ["happy": .shownHappy, "proud": .shownProud, "focused": .shownFocused,
                                         "cross": .shownCross, "sad": .shownSad, "lonely": .shownLonely]
    static let grip: [String: [Double]] = ["cross": [0, 0.8, 1], "sad": [0.8, 0.9, 1]]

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

    /// The moment, as numbers: what `read` says just happened, and how
    /// things stand at `now` (nil: nothing is `long`), under `mood`, the
    /// one on the screen, at an upset's `level`.
    public static func moment(_ read: RulesDecision.Read?, standing s: Standing, working: Bool = false,
                              at now: Int64? = nil, mood: String = calm, level: Int = 1) -> [Moment: Double] {
        var x: [Moment: Double] = [:]
        if let shown = shown[mood] { x[shown] = 1 }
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
            if (ledger.palmsToday ?? 0) >= palmsADay { x[.palmsDone] = 1 }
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

    /// How hard Boop asks. Most feelings only show: the Moment plays and
    /// asks nothing. A stronger one offers: the pose with no word, for a
    /// short while, and nothing is lost if it goes by. A strong one asks.
    public enum Step: String, Sendable, CaseIterable { case show, offer, ask }

    /// The asks in a Boop day after which a strong one is only offered.
    public static let asksADay = 2
    /// The high fives in a Boop day, asked or offered, after which it holds
    /// up no more (`Moment.palmsDone`): the owner's.
    public static let palmsADay = 2
    /// After an ask, the next strong one within this long is offered.
    public static let askRestMs: Int64 = 3_600_000
    /// After an ask or an offer, a feeling within this long only shows:
    /// its palm was just up, and it leaves you be.
    public static let offerRestMs: Int64 = 20 * 60_000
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
        case .poke, .tickle, .ruffle: out.append(.poke)
        case .pokes, .pokesPlay: out.append(.twoPokes)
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
        if c.contains(.praise) { out.append(.praise) } else if c.contains(.kindWords) || c.contains(.goodNews) { out.append(.kindWords) }
        if c.contains(.sorry) { out.append(.sorry) }
        if c.contains(.rudeWords) { out.append(.rudeWords) }
        if c.contains(.sadNews) { out.append(.sadNews) }
        if c.contains(.hush) { out.append(.hush) }
        return out
    }
}
