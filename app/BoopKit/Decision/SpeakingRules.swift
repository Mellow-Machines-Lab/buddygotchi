import Foundation
import MellowHarness

extension Feelings {
    /// The speaking head of the feelings brain: whether a moment gets words.
    ///
    /// Two strengths, each 0 to 1, read off the transcript like every
    /// feeling: how talked out Boop is (a sentence sets it to 1, and it
    /// fades by `sentenceHalfLife`), and whether it just made a sound (a
    /// reflex sets it to 1, and it fades by `reflexHalfLife`). A moment
    /// has a worth by its kind (`worth`), which the feelings bend
    /// (`bends`) and how things stand takes from (`Room`). It gets a
    /// sentence when what is left beats how talked out Boop is by `bar`.
    /// Your hand gets a reflex when Boop hasn't just made a sound, and
    /// always while it is upset, since that is making up.
    ///
    /// It answers as the brain answers a question: one of `Choice`, with a
    /// share for each. It keeps nothing: the same transcript gives the
    /// same answer. The brain is asked it as a question (`questionKey`)
    /// wherever a writer writes Boop's words (`MomentOutput.asksSpeak`), and
    /// the rules brain answers with it.
    public enum Speaking {
        /// What a moment is, for words.
        public enum Kind: String, CaseIterable, Sendable {
            /// Important or unusual: always worth words.
            case always
            /// A quiet check-in: a musing is welcome.
            case muse
            /// A finish Boop cheers at, medium or big (`MomentRule.cheers`).
            case cheer
            /// The everyday: a small finish, a first failure, you back from a break.
            case routine
            /// Company while the front agent works: a word on the kind of work.
            case work
            /// Your hand on Boop.
            case touch
            /// Never worth words: a tool call, progress, a plain prompt.
            case never
        }

        /// The answer: a sentence, a reflex (a sound or a few words), or nothing.
        public enum Choice: String, CaseIterable, Sendable { case speak, reflex, quiet }

        /// Something Boop said, and when: a sentence, a reflex, or a work line.
        public struct Said: Equatable, Sendable {
            public var at: Int64
            public var reflex: Bool
            public var work: Bool
            public init(at: Int64, reflex: Bool = false, work: Bool = false) {
                self.at = at
                self.reflex = reflex
                self.work = work
            }
        }

        /// How things stand for words, each a thing the brain's page shows.
        public struct Room: Equatable, Sendable {
            /// A request waits on you; you are on a call; you are speaking;
            /// you hushed Boop.
            public var needsYou = false, onCall = false, youSpeak = false, hushed = false
            public init() {}
            /// As things stand (`Feelings.Standing`).
            public init(_ s: Standing) {
                needsYou = s.needsYou
                onCall = s.onCall
                youSpeak = s.youSpeak
                hushed = s.hushed
            }
        }

        // MARK: The question

        /// The brain's question for it, and what the transcript says Boop
        /// said: the question and the page are all a brain needs to answer.
        public static let questionKey = "react.speak"
        /// How far back what Boop said is read: past it, nothing is left of it.
        public static let windowMs: Int64 = 2 * 3_600_000

        public static func question(name: String) -> Question {
            Question(key: questionKey,
                     text: "Does \(name) say something at what just happened? Most moments get no words: its face and body already reacted.",
                     about: "JUST HAPPENED, TRUE NOW and RECENTLY", judgeBy: "how important or unusual it is, and how long ago \(name) last spoke",
                     options: [Option(Choice.speak.rawValue, "A sentence: what just happened is important or unusual, or \(name) has been quiet a good while and this is worth a word."),
                               Option(Choice.reflex.rawValue, "A sound or a few words, as a pet answers a hand: the person touched \(name), and it made no sound just now."),
                               Option(Choice.quiet.rawValue, "Nothing: it is routine and \(name) spoke lately, or TRUE NOW says the person is on a call, speaking, or asked for quiet.")])
        }

        /// The action of the record kept when the writer was asked for a
        /// line and chose silence: it counts as said, so a silence isn't
        /// asked for again and again.
        public static let silence = "kept quiet"

        /// What Boop said lately, oldest first, as the transcript has it:
        /// each line of the writer's that played and each silence it chose
        /// (`silence`), a reflex when it answered a touch and a work line
        /// when it was company at work; and each piece
        /// it said of your day, a noticing that played or your alert's
        /// card shown (`NoticingRules.said`), a sentence: one piece at a time.
        /// In one voice such a record said nothing (`NoticingRules.writerWordsFact`):
        /// the writer's line about it, or its silence, is what counts.
        public static func said(_ log: LogView) -> [Said] {
            log.recent(within: windowMs).compactMap { e in
                if NoticingRules.said(e) {
                    return e["ok"]?.bool != false && e[NoticingRules.writerWordsFact] == nil ? Said(at: e.at) : nil
                }
                guard e.kind == Event.did, e["by"]?.string == "mind",
                      e["message"]?.string?.isEmpty == false || e.action == silence else { return nil }
                return Said(at: e.at, reflex: e[MomentOutput.touchWordFact]?.bool == true,
                            work: e[MomentOutput.workLineFact]?.bool == true)
            }
        }

        // MARK: The dials

        /// How many minutes each strength takes to fade by half.
        static let sentenceHalfLife = 8.0, reflexHalfLife = 2.0 / 60, workHalfLife = 1.75
        /// What each kind of moment is worth. A musing passes 12 minutes
        /// after a sentence and a routine moment 30, as the timers before
        /// this had it; an important one passes however talked out Boop is.
        /// A cheer passes about 2 minutes after one, so agents that finish
        /// together don't each get a line; the writer is steered to take it
        /// (`WriterAnswer.cheer`), and may still say nothing.
        /// A work line passes just under 2 minutes after the last thing
        /// Boop said, a work line too, and takes nothing from what else it
        /// may say: its own rest (`companyRestMs`) sets the pace, and this
        /// only keeps it off a line just said.
        static let worth: [Kind: Double] = [.always: 2, .cheer: 1.16, .muse: 0.66, .work: 0.8, .routine: 0.375, .touch: 0, .never: 0]
        /// A moment's worth must beat how talked out Boop is by this.
        static let bar = 0.3
        /// A reflex comes when "just made a sound" is under this: 3 s on,
        /// the time the last one takes to be heard. Your hand is yours to
        /// Boop directly, so it nearly always gets an answer.
        static let reflexUnder = 0.36
        /// What the feelings add to a kind's worth, times each one's strength.
        static let bends: [Kind: [Feeling: Double]] = [
            // A playful Boop muses sooner; a tired one later, and lets the everyday go by.
            .muse: [.playful: 0.2, .tired: -0.2],
            .cheer: [.tired: -0.2],
            .routine: [.tired: -0.2],
            .work: [.playful: 0.2, .tired: -0.2],
        ]
        /// What how things stand takes from any moment's worth. A request
        /// that waits leaves room for what is important, and for a cheer
        /// after some quiet; a call,
        /// your own voice and a hush leave room for nothing.
        static let needsYouTakes = 0.5, onCallTakes = 2.0, youSpeakTakes = 2.0, hushedTakes = 3.0
        /// How sharp the shares are: a margin this wide is about 3 to 1.
        static let sureness = 0.1

        // MARK: The strengths

        /// A strength set to 1 at `last` and read at `now`.
        static func faded(since last: Int64?, now: Int64, halfLife: Double) -> Double {
            guard let last, now >= last else { return 0 }
            return pow(0.5, Double(now - last) / 60_000 / halfLife)
        }

        /// How talked out Boop is at `now`, after `said`.
        public static func talkedOut(_ said: [Said], now: Int64) -> Double {
            faded(since: said.last { !$0.reflex && !$0.work && $0.at <= now }?.at, now: now, halfLife: sentenceHalfLife)
        }

        /// How lately Boop said anything but a reflex, as a strength, at
        /// `now`: it holds back the next work line alone, never a finish's words.
        public static func keptCompany(_ said: [Said], now: Int64) -> Double {
            faded(since: said.last { !$0.reflex && $0.at <= now }?.at, now: now, halfLife: workHalfLife)
        }

        /// How long after a work line of the writer's
        /// (`Runtime.workLinesWriters`) the next may come, drawn anew each
        /// time so they never come like a clock; and how long a turn runs
        /// before its first. Most of an agent's work is quiet company.
        public static let companyRestMs = 480_000...720_000, companyAfterMs: Int64 = 300_000

        /// Whether a work line may come at `now`, after what was `said`, in
        /// a turn that began at `began`.
        public static func mayKeepCompany(_ said: [Said], began: Int64?, now: Int64) -> Bool {
            guard let began, now - began >= companyAfterMs else { return false }
            guard let last = said.last(where: \.work) else { return true }
            var rng = SplitMix64(seed: UInt64(truncatingIfNeeded: last.at))
            return now - last.at >= Int64(rng.int(in: companyRestMs))
        }

        /// Whether Boop just made a sound, as a strength, at `now`.
        public static func justSpoke(_ said: [Said], now: Int64) -> Double {
            faded(since: said.last { $0.reflex && $0.at <= now }?.at, now: now, halfLife: reflexHalfLife)
        }

        /// What `room` takes from a moment's worth.
        static func takes(_ room: Room) -> Double {
            (room.needsYou ? needsYouTakes : 0) + (room.onCall ? onCallTakes : 0)
                + (room.youSpeak ? youSpeakTakes : 0) + (room.hushed ? hushedTakes : 0)
        }

        // MARK: The answer

        /// The answer at a moment of `kind` at `now`, and each choice's
        /// share. `feels` bends the worth, or nothing does with none;
        /// `upset` is a cross or a sad Boop, which answers every touch.
        public static func answer(_ kind: Kind, said: [Said], now: Int64, room: Room = Room(), feels: State? = nil,
                                  upset: Bool = false) -> (choice: Choice, p: [Choice: Double]) {
            let taken = takes(room)
            let margin: Double, yes: Choice
            switch kind {
            case .never:
                return (.quiet, [.quiet: 1])
            case .touch:
                yes = .reflex
                margin = (upset ? 1 : reflexUnder - justSpoke(said, now: now)) - taken
            case .always, .cheer, .muse, .work, .routine:
                yes = .speak
                let bent = (bends[kind] ?? [:]).reduce(worth[kind] ?? 0) { $0 + $1.value * (feels?[$1.key] ?? 0) }
                margin = bent - taken - (kind == .work ? keptCompany(said, now: now) : talkedOut(said, now: now)) - bar
            }
            let share = 1 / (1 + exp(-margin / sureness))
            return (margin > 0 ? yes : .quiet, [yes: share, .quiet: 1 - share])
        }

        // MARK: Reading the moment

        /// The finishes and failures that happen all day.
        static let everyday: Set<RulesDecision.Slot> = [.doneVeryShort, .doneShort, .doneLong, .doneVeryLong, .failed, .checkFailed, .checkFailing, .checkFixed]

        /// The kind of moment the event `e` is, by its line's `facts`: what
        /// the writer was woken for before this (`WriterAnswer.moment`), sorted.
        ///
        /// | The event | Its kind |
        /// | --- | --- |
        /// | your hand on Boop, a single poke too | touch |
        /// | a quiet check-in | muse |
        /// | you back from a break that isn't the first of the day | routine |
        /// | all else that woke the writer: your words, the first hello, a long or a hard-won turn done, a third failure in a row, a fix after two or more, an agent giving up, a push | always |
        /// | any other win cheered at medium or bigger | cheer |
        /// | any other finish, failure or fix | routine |
        /// | all else: a tool call, progress, a plain prompt, a working check-in | never |
        ///
        /// A working check-in is `work` where the rules leave a work line to
        /// the writer, which the runtime alone knows (`Runtime.writerWork`).
        public static func kind(_ e: Event, facts: [String: JSONValue], name: String) -> Kind {
            let slot = RulesDecision.reading(e, facts: facts).slot
            if Touch(e) != nil || WriterAnswer.touches.contains(slot) { return .touch }
            if e.type == .checkIn { return MomentOutput.isWorkingCheckIn(e) ? .never : .muse }
            if WriterAnswer.moment(e, facts: facts, name: name) != nil {
                let first = facts[TranscriptView.firstTodayFact] != nil
                return !first && (slot == .back || slot == .backMissingYou) ? .routine : .always
            }
            if MomentRule.cheers(e, facts: facts) { return .cheer }
            return everyday.contains(slot) ? .routine : .never
        }

        /// Whether another agent's news comes to the stage and plays whole,
        /// as the front agent's would, on the sign that names it: one that
        /// is `always` worth words, and the finish held back while an agent
        /// needed you. Of its checks only the third failure in a row, once.
        static func takesStage(_ e: Event, facts: [String: JSONValue], name: String = "") -> Bool {
            if facts[TranscriptView.missedFact] == true { return true }
            if e.type == .act || (e.type == .tool && e.phase == .end) {
                return facts["result"]?.string == "failed" && facts["failed_before"]?.int == Int64(Asides.failsWorthWords - 1)
            }
            return kind(e, facts: facts, name: name) == .always
        }

        /// Whether the stage shows `e`: everything but another agent's
        /// news that stays in the row (`Core.elsewhere`), which moves no
        /// mood, as nothing on the screen would explain it.
        static func onStage(_ e: Event, facts: [String: JSONValue]) -> Bool {
            facts[Core.elsewhere]?.bool != true || takesStage(e, facts: facts)
        }
    }
}
