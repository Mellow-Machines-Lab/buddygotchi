import Foundation
import LinkKit
import MellowHarness

// The buddy's board as it runs, and the brain's part for it.
extension Runtime {
    /// The board as it runs: its link, its reactions there and the
    /// buddy's mood. Its core is the pipeline's. On `home`.
    final class Rig: @unchecked Sendable {
        let link: DeviceLink
        let transport: Transport?
        let steering: Steering
        let reactions = Reactions()
        var mood: Choice!
        /// The newest snapshot sent to its board.
        var latest: BoardState?
        /// Boop's body is the Mac itself (`DeviceChooser`): the board behind
        /// the app's own window, which is no device to anyone but the link.
        /// As it was when the link came up.
        var onTheMac = false
        /// The last touch on Boop in the Mac's window, for the board to play
        /// too (`touchedInWindow`), and how many there have been.
        var touch: JSONObject?
        var touches = 0
        /// The transport's `trouble` as the status last had it.
        var linkTrouble: TransportTrouble?

        init(link: Transport?, steering: Steering, log: @escaping (String) -> Void) {
            transport = link
            self.link = BoopDevice.link(link, log: log)
            self.steering = steering
        }
    }

    /// The buddy's part of the brain: what `brain` registers for it.
    public struct BuddySetup {
        public var buddy: Buddy
        public var steering: Steering
        public var reactions: Reactions
        public var queue: (Moment, Pending) -> Void
        public var speaks: () -> Bool
        /// How much it says, chosen in Settings; `brain` makes it quiet
        /// while the core says so (`Core.quiet`).
        public var talk: () -> Talk
        /// Whether it may swear (`Runtime.swears`): on unless told,
        /// as the evals keep it.
        public var swears: () -> Bool = { true }
        var temperament: @Sendable () -> Temperament? = { nil }
        var address: () -> AddressTitle? = { nil }
        /// Carries out the core's effects an output's choice caused (a nap):
        /// the app's show on the board; nil logs their records only.
        public var effects: (([CoreEffect]) -> Void)?
        /// Your company and the day so far, the memory reader's open day;
        /// nil with no memory.
        public var company: () -> MemoryReader.Tallies? = { nil }
        /// What its picks of words start from: a launch's own, so no two
        /// launches say the same order. Evals give theirs.
        public var seed = BuddySetup.launchSeed()
        /// What the event of a `seq` earned (`GrowthStore.earned`), for its
        /// moment's sign.
        public var earned: (Int) -> (source: Growth.Source, xp: Int)? = { _ in nil }
        /// What it may bring up about you at a time (`Memory.felt`).
        public var felt: (Int64) -> [Memory.Felt] = { _ in [] }
        /// What a skit's invite is asked by (`MomentOutput.Inviting`), or
        /// nil for none ever.
        public var inviting: MomentOutput.Inviting?
        /// Whether the Mac is locked (`MomentOutput.macLocked`).
        public var macLocked: () -> Bool = { false }
        /// The feelings brain's pick of a whim among those offered, by id,
        /// at a check-in, working or idle, or nil for none (`RulesDecision.whim`).
        /// Nil, a buddy with no whims: the evals'.
        public var whim: ((_ log: LogView, _ among: [String], _ working: Bool) -> String?)?
        /// What a skit's remark is picked by (`MomentOutput.Remarking`), or
        /// nil for none ever.
        public var remarking: MomentOutput.Remarking?
        /// The lines that rest, shown today and the days `before` it
        /// (`Normals.shown`), the oldest first.
        public var shown: (_ before: Int) -> [String] = { _ in [] }
        /// The Mac keeps quiet now (`MomentOutput.macQuiet`).
        public var macQuiet: () -> Bool = { false }
        /// Ranks lines by meaning (`MomentOutput.meaning`).
        var meaning: () -> RecordingMatch? = { nil }
        /// One voice, and where the words it leaves go (`MomentOutput.oneVoice`,
        /// `toWriter`): off with none, as in the evals.
        public var oneVoice: () -> Bool = { false }
        public var toWriter: ((MomentOutput.Withheld) -> Void)?
        /// Whether a status question is the writer's (`MomentOutput.statusWriters`).
        public var statusWriters: () -> Bool = { false }
        /// The work line left to the writer (`MomentOutput.workLine`).
        public var workLine: ((_ log: LogView) -> String?)?
        /// Whether the brain is asked if a moment gets words (`MomentOutput.asksSpeak`).
        public var asksSpeak: () -> Bool = { false }
        /// In one voice, whether a moment of a kind gets the writer's words
        /// now, the speaking head's answer (`Runtime.writerSpeaks`).
        public var writerSpeaks: (_ kind: Feelings.Speaking.Kind, _ log: LogView) -> Bool = { _, _ in true }
        /// The conditions true now (`OpenConditions`): none for a buddy
        /// with no sources, the evals'.
        public var open: () -> [String: OpenConditions.Open] = { [:] }
        /// The feelings brain's say-it-or-keep-it for small talk it
        /// noticed (`NoticingRules.small`) at an event, or nil with none
        /// (`RulesDecision.speaks`), which says every one. Saying's share
        /// rides along for the tools (`boopdev feel`); the runtime reads
        /// only the say.
        public var speak: (_ n: NoticingRules.Noticing, _ at: Event, _ log: LogView) -> (say: Bool, share: Double)? = { _, _, _ in nil }
        /// The names of the sources whose readers read now, each since
        /// when: a quiet day is only news from one that has read a while
        /// today (`NoticingRules`).
        public var running: () -> [String: Int64] = { [:] }
        /// Whether the alert being logged has no card on the Mac, so Boop
        /// tells you of it itself (`Runtime.tellAlert`), and how.
        public var tellsAlert: () -> NoticingRules.Telling? = { nil }
        /// Writes a line to the app's log.
        public var log: (String) -> Void = { _ in }
        /// What it notices from, or nil for a buddy that doesn't: the days
        /// kept, when each notice last played, and whether a thread had a
        /// turn since the last dream (`Memory`).
        public var notices: NoticeMemory?
        public struct NoticeMemory {
            public var digests: () -> [DayDigest]
            public var shown: () -> [String: Int64]
            public var onLately: (String) -> Bool

            public init(digests: @escaping () -> [DayDigest], shown: @escaping () -> [String: Int64], onLately: @escaping (String) -> Bool) {
                self.digests = digests
                self.shown = shown
                self.onLately = onLately
            }
        }
        public static func launchSeed() -> UInt64 { .random(in: .min ... .max) }

        /// Everything it reads from its memory, `remembers` (nil: none yet,
        /// or none ever), the app's and the evals' alike: your company today,
        /// what it felt, which lines rest and, if it `notices`, what it
        /// notices from.
        public mutating func remember(_ remembers: @escaping () -> Memory?, notices: Bool = true) {
            company = { remembers()?.today }
            shown = { remembers()?.normals.state?.shown(before: $0) ?? [] }
            felt = { remembers()?.felt(at: $0) ?? [] }
            self.notices = notices ? NoticeMemory(digests: { remembers()?.digests ?? [] }, shown: { remembers()?.noticesShown() ?? [:] },
                                                  onLately: { remembers()?.onLately($0) ?? false }) : nil
        }

        public init(buddy: Buddy, steering: Steering, reactions: Reactions,
                    queue: @escaping (Moment, Pending) -> Void, speaks: @escaping () -> Bool,
                    talk: @escaping () -> Talk = { .default }, effects: (([CoreEffect]) -> Void)? = nil) {
            self.effects = effects
            self.buddy = buddy
            self.steering = steering
            self.reactions = reactions
            self.queue = queue
            self.speaks = speaks
            self.talk = talk
        }
    }

    /// What code does to the mood, never the brain: a levelled mood's level,
    /// counted from what provokes it (`MoodOutput.provocation`), and every
    /// mood's fade on the harness's clock (`MoodOutput.fade`). Each is a
    /// change of the mood in the transcript, by `rule`. Lonely is
    /// `closeness`'s: while it's low a mood fades to lonely, where it would
    /// to the resting mood, and lonely's level and its end follow closeness
    /// alone (`MoodOutput.byCloseness`), never a poke or a stroke.
    static func moodRules(_ mood: Choice, on h: Harness, view: TranscriptView, pack: CharacterPack,
                          closeness: @escaping () -> Closeness? = { nil }) {
        let levels = { (id: String) in id == MoodOutput.missing ? nil : pack.lasting(id).flatMap { $0.levelled ? $0.faces.count : nil } }
        let follow = { [weak h] (about: Event?, log: LogView) in
            guard let h, let result = MoodOutput.byCloseness(mood, log, closeness: closeness(), pack: pack) else { return }
            h.did(result.message, for: about, action: mood.name, facts: result.facts)
        }
        let step = { [weak h] (to: Int, about: Event?, log: LogView, eased: MoodRules.Cue?) in
            guard let h, let result = MoodOutput.levelled(mood, to: to, log: log, pack: pack, eased: eased) else { return }
            h.did(result.message, for: about, action: mood.name, facts: result.facts)
        }
        // When each hold was last so: a fade's clock starts again from it.
        var heldAt: [CharacterPack.Fade.Hold: Int64] = [:]
        let hold = { [weak h] (now: Int64, e: Event?) in
            guard let h else { return }
            if view.isWorking(at: now, h.log.view(now: now)) || (e?.type == .turn && e?.phase == .end) { heldAt[.working] = now }
            if view.away || (e?.type == .presence && e?.phase == .end) { heldAt[.away] = now }
        }
        h.on("*") { [weak h] e in
            guard let h else { return }
            let log = h.log.view(now: e.at)
            hold(e.at, e)
            if e.kind == Event.did {
                guard e["ok"]?.bool == true, e["by"]?.string != "rule" else { return }
                if e.action == mood.name { follow(e.about.flatMap { log.event($0) }, log) }
                let about = e.about.flatMap { log.event($0) }
                // Entering an upset: as strong as what caused it. Cross
                // counts what provoked it; sad, how much it hurt.
                if e.action == mood.name, e["level"] == nil, let to = e["to"]?.string, to != e["from"]?.string, let count = levels(to),
                   let about, let facts = h.line(about.seq)?.facts {
                    if to == MomentRule.sad {
                        step(MoodOutput.provoked(nil, by: MoodOutput.hurt(about, facts: facts, in: log), of: count), about, log, nil)
                    } else if let by = MoodOutput.provocation(about, facts: facts, played: MoodOutput.played(in: about, facts: facts, log)) {
                        step(MoodOutput.provoked(nil, by: by, of: count), about, log, nil)
                    }
                }
                // Rude words, as its reply says they were, provoke it too:
                // but not the words that began the upset, whose strength
                // already counts them.
                if e.action == MomentOutput.outputName, e["reply"]?.string == MomentOutput.rudeReply,
                   let count = levels(MoodOutput.value(mood, log, pack: pack)), MoodOutput.entered(mood, log)?.about != about?.seq {
                    step(MoodOutput.provoked(MoodOutput.level(mood, log), by: 1, of: count), about, log, nil)
                }
                return
            }
            // In an upset, making up takes steps off its strength while
            // it's too strong to end (`MoodRules.eased`): a stroke, an
            // invite's stroke too, your words, a good turn of the work.
            let id = MoodOutput.value(mood, log, pack: pack)
            guard let count = levels(id) else { return }
            let facts = h.line(e.seq)?.facts ?? [:]
            var cues = RulesDecision.read(e, facts: facts).cues
            if Touch.answering(e)?.soothes == true { cues.insert(.stroke) }
            if let eased = MoodRules.eased(from: id, cues: cues, level: MoodOutput.level(mood, log)) {
                return step(eased.to, e, log, eased.cue)
            }
            // What provokes cross takes it a level up.
            let level = MoodOutput.level(mood, log)
            guard id == MomentRule.cross, let by = MoodOutput.provocation(e, facts: facts, level: level ?? 0, played: MoodOutput.played(in: e, facts: facts, log)) else { return }
            step(MoodOutput.provoked(level, by: by, of: count), e, log, nil)
        }
        h.tick { [weak h] now, log in
            hold(now, nil)
            let resting = closeness()?.isLow == true ? MoodOutput.missing : nil
            if let h, let result = MoodOutput.fade(mood, log, at: now, pack: pack, resting: resting, heldAt: { heldAt[$0] }) {
                h.did(result.message, for: nil, action: mood.name, facts: result.facts)
            }
            follow(nil, h?.log.view(now: now) ?? log)
            return nil
        }
    }
}
