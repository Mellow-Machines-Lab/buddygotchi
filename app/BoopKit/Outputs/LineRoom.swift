import Foundation
import MellowHarness

/// The room a moment has for a line: what is true there, and the longest
/// line it gets. These are limits, in code: no answer gets past them. What
/// the line is for and how long it is, within them, is decided
/// (`Decision.purpose`, `length`).
struct LineRoom: Equatable {
    var facts: Set<Fact>
    var subject: Subject?
    var atMost = Length.long
    var maxMs = Int.max
    /// Settled by the moment itself, where they are.
    var purpose: Purpose?
    var length: Length?
    /// Whether a word may get a sound before it, and the line your title.
    var leads = false, titled = false
    /// A touch's word rests, so a sound is all it gets.
    var rests = false
}

/// What the rules read of a moment, for its line, its skit and its face.
struct MomentReading {
    var slot: RulesDecision.Slot?
    var skit: Skits.Play?
    /// The event's line's facts.
    var facts: [String: JSONValue]
    /// A short turn done: it borrows the win's voice, with no skit, no
    /// high five and no sign.
    var shortWin: Bool
    /// You answered an agent that needed you.
    var acknowledge: Bool
    /// What it asked, where that's sure.
    var answerKind: BoardState.Attention.Kind?

    /// A routine moment (`Asides.routine`), which speaks only now and then.
    func routine(_ ruled: MomentOutput.Ruled?) -> Bool { Asides.routine(skit: skit, slot: slot ?? .other, facts: facts, ruled: ruled) }
    /// A routine win, which gets one word now and then when it doesn't get a sentence.
    var routineWin: Bool { Asides.routineWin(skit: skit, facts: facts) }
}

extension MomentOutput {
    func reading(_ about: Event?, now: Event?, ruled: Ruled?) -> MomentReading {
        let facts = about.flatMap { line($0)?.facts } ?? [:]
        let slot = self.slot(about, facts: facts, ruled: ruled != nil)
        // A confirmed answer can take a while. Keep it distinct from
        // dismissals and from a finish released by the same event.
        let answered = now?.type == .needsYou && now?.phase == .end && now?["outcome"]?.string == "done"
            && now?["requires_user_input"]?.bool == true && facts["quick"]?.bool != nil
            && facts[TranscriptView.missedFact] != true
        return MomentReading(slot: slot, skit: slot.flatMap { skit(at: $0, facts: facts) }, facts: facts,
                             shortWin: now != nil && (slot == .doneShort || slot == .doneVeryShort),
                             acknowledge: slot == .quick || answered,
                             answerKind: answered ? facts[TranscriptView.answerKindFact]?.string.flatMap(BoardState.Attention.Kind.init(rawValue:)) : nil)
    }

    /// The room at `about`, which a pass answers, or nil for no line.
    ///
    /// | The moment | The longest line |
    /// | --- | --- |
    /// | a stroke or your words that ease an upset; an ask for a pet; picked up or woken | a sentence |
    /// | a win, a failure, a fix, you back | a sentence |
    /// | a push | a sentence, once in `Asides.routineRestMs` |
    /// | a big win just after a push that spoke | nothing |
    /// | a routine one within half an hour of the last (`Asides.routineSays`) | a failure: a word; a win or a fix: a word now and then (`Asides.winWordSays`); else nothing |
    /// | a short turn done | a word now and then, the same |
    /// | your answer to an agent | a sentence, short unless it was quick |
    /// | a poke, a tickle, a ruffle, a shake, the day's first touch | a few words, under 1.25 s; a sound while they rest |
    /// | anything else | nothing |
    func room(_ about: Event, _ m: MomentReading, log: LogView) -> LineRoom? {
        recall(log)
        if m.skit == nil, Touch(about) != nil || Self.isTalk(about), let eased = eased(about, log) { return room(easing: eased) }
        if Self.isTalk(about) { return nil }
        if m.acknowledge {
            guard inviting?.onCall() != true, !["nod", "nothing"].contains(thanks(about, m, face: nil, log)) else { return nil }
            return room(answered: m, faded: fadedOut(about))
        }
        let routine = m.routine(nil), says = routine ? routineRoom(at: about) : true
        var room = LineRoom(facts: facts(m, about), subject: subject(m, about))
        if let skit = m.skit {
            room.leads = true
            room.titled = ["win", "back"].contains(skit.skit.id)
            if pushJustSpoke(about, m) { return nil }
            if says { return room }
            if skit.skit.id == "back" || ((m.routineWin || m.slot == .checkFixed) && !winWordRoom(at: about)) { return nil }
            (room.atMost, room.leads, room.titled) = (.short, !m.routineWin, false)
            return room
        }
        if m.shortWin {
            guard winWordRoom(at: about) else { return nil }
            room.atMost = .short
            return room
        }
        if m.slot == .shipped { return lastShipSaidAt.map { about.at - $0 >= Asides.routineRestMs } ?? true ? room : nil }
        // Past the 3rd in a row, a word only now and then.
        if m.slot == .checkFailed || m.slot == .checkFailing {
            let still = (m.facts["failed_before"]?.int ?? 0) >= Skits.checkFailingFrom
            return says && (still ? winWordRoom(at: about) : !fadedOut(about)) ? room : nil
        }
        guard let touch = Touch(about),
              let (fact, rests) = MomentRule.touchWord(touch, facts: Self.touchFacts(about, m.facts), hello: hello(about) != nil,
                                              plays: MomentRule.playActs(about, facts: m.facts, mood: moodID(log)),
                                              last: lastTouchWord.map { (about.at - $0.at, $0.fact) },
                                              heardAgo: lastTouchHeardAt.map { about.at - $0 }, way: Touch.Way(about),
                                              sinceLiftMs: Self.sinceLift(about, log)) else { return nil }
        room.facts = [fact]
        if fact != .woken, fact != .lifted {
            if MomentRule.laughing.contains(fact) { room.facts.insert(.playful) }
            if sassy { room.facts.insert(.sassy) }
            // "Too sharp!" is for a finger, never a shake.
            if touch == .poke { room.facts.insert(.byTouch) }
            (room.atMost, room.maxMs, room.length) = (.long, 1250, fact == .tickledLots ? .long : Length(rawValue: about.seq % Length.allCases.count))
        }
        if fact == .pokedPlay { (room.length, room.maxMs) = (.long, 2200) }
        if rests { (room.atMost, room.length, room.rests) = (.sound, .sound, true) }
        return room
    }

    /// Whether a win, a fix or a check that still fails at `about` may say its one word.
    private func winWordRoom(at about: Event) -> Bool {
        !holdsVoice && Asides.winWordSays(sinceSaidMs: lastSaidAt.map { about.at - $0 }, faded: fadedOut(about))
    }

    /// Whether `about` ends a turn whose push spoke just now: one of the two does.
    func pushJustSpoke(_ about: Event, _ m: MomentReading) -> Bool {
        m.facts["reacted_to_push"]?.bool == true && (lastShipSaidAt.map { about.at - $0 < TranscriptView.cheeredJustNowMs } ?? false)
    }

    /// Your hand or your words took a step off an upset, or ended it. The
    /// first time in an upset, the line says what would help.
    private func room(easing eased: MoodOutput.Eased) -> LineRoom {
        let sad = eased.mood == MomentRule.sad
        var room = LineRoom(facts: [sad ? .madeUpSad : .madeUpCross])
        if eased.left > 0 {
            room = LineRoom(facts: [sad ? .stillSad : .stillCross, eased.cue == .stroke ? .byTouch : .byWords], purpose: eased.first ? .ask : .complain)
            if eased.first { room.facts.insert(.firstTime) }
        }
        if eased.yours { room.facts.insert(.yourDoing) }
        return room
    }

    /// The thanks for your answer to an agent: what it asked is named only
    /// for a quick answer, and less as the day's speech fades.
    private func room(answered m: MomentReading, faded: Bool) -> LineRoom {
        guard m.slot == .quick, !faded else { return LineRoom(facts: [.answered], maxMs: 1550) }
        let what: (Fact, Subject?) = switch m.answerKind {
        case .approve: (.answeredApproval, nil)
        case .question: (.answeredQuestion, .question)
        case .plan: (.answeredPlan, .plan)
        case nil: (.answeredQuick, nil)
        }
        return LineRoom(facts: [.answered, what.0], subject: what.1, titled: m.answerKind == nil)
    }

    /// Whether the soul talks back.
    var sassy: Bool { temperament() == .grumpy || temperament() == .provocative }

    /// What is true at a work moment, or as you come back.
    private func facts(_ m: MomentReading, _ about: Event) -> Set<Fact> {
        let before = m.facts["failed_before"]?.int ?? 0
        var out: Set<Fact> = []
        switch m.slot {
        case .doneVeryShort?, .doneShort?, .doneLong?, .doneVeryLong?:
            // With a part missing, no word says it's done: the sign tells it (`Asides`).
            if MomentRule.finishTags(m.facts).contains("partly") { break }
            out = [.finished]
            if MomentRule.huge(m.facts) { out.insert(.finishedLong) }
            if MomentRule.hardWon(m.facts) { out.insert(.finishedHard) }
            if !MomentRule.bigWin(m.facts, manners: manners) { out.insert(.finishedLittle) }
            if calendar(about).contains("night") { out.insert(.night) }
        case .checkFixed?: out = before >= 2 ? [.fixed, .fixedHard] : [.fixed]
        case .checkFailed?, .checkFailing?:
            out = [m.skit == nil ? .checkFailed : .failed]
            if before > 0 { out.insert(.failedAgain) }
        case .failed?, .failedVeryLong?, .gaveUp?:
            out = [.failed]
            if m.slot == .failedVeryLong { out.insert(.failedLong) }
            if m.slot == .gaveUp { out.insert(.gaveUp) }
            if Asides.failsInARow(m.facts) >= Asides.failsWorthWords { out.insert(.failedAgain) }
        case .back?, .backDays?, .backMissingYou?:
            out = m.facts[TranscriptView.firstTodayFact] == nil ? [.youBack, .sameDay] : [.youBack]
            let away = m.facts["away_ms"]?.int ?? 0
            if away >= Band.daysAwayMs {
                out.insert(.awayDays)
            } else if away >= MomentRule.longAwayMs {
                out.insert(.awayHour)
            } else if away > 0, Band.away(ms: away) == "short" {
                out.insert(.awayShort)
            }
        case .shipped?: out = [.shipped]
        default: break
        }
        if m.skit?.swears == true { out.insert(.swears) }
        return out
    }

    /// What it's about: the check, or a result card that came with a finish.
    private func subject(_ m: MomentReading, _ about: Event) -> Subject? {
        if m.slot == .shipped { return .ship }
        if offered(about) != nil { return .result }
        return switch m.facts["topic"]?.string {
        case "tests": .tests
        case "build": .build
        case "deploy": .ship
        default: nil
        }
    }

    /// The purposes the question offers at `at`, or nil where it isn't
    /// asked: no line there, one that's settled, or no choice.
    func offeredPurposes(_ at: Decision.Asking) -> [Purpose]? {
        guard let about = at.about, let room = room(at), room.purpose == nil,
              front(about) || playsWhole(about, facts: line(about)?.facts ?? [:]) else { return nil }
        let offered = RecordingSearch.purposes(room.facts, subject: room.subject, mood: moodID(at.log), in: pack)
        return offered.count > 1 ? offered : nil
    }

    /// The room where the questions are asked.
    func room(_ at: Decision.Asking) -> LineRoom? {
        guard let about = at.about, !at.talk, !Self.isCheckIn(about) else { return nil }
        let m = reading(about, now: at.now, ruled: nil)
        let size = Self.sizes[MomentRule.size(about, facts: m.facts, mood: moodID(at.log), manners: manners)]
        guard speaks(), !unheard(about, m.facts), !silent(about, size, move: MomentRule.move(about, facts: m.facts)) else { return nil }
        return room(about, m, log: at.log)
    }

    /// A thread's news while the Mac is locked is shown, never said aloud:
    /// only its request rings, and that's no Moment.
    func unheard(_ about: Event?, _ facts: [String: JSONValue]) -> Bool { macLocked() && Self.fromAnAgent(about, facts) }

    /// Whether `about` is a thread's news. A working check-in is about its work.
    static func fromAnAgent(_ about: Event?, _ facts: [String: JSONValue]) -> Bool {
        guard let about, !isTalk(about) else { return false }
        return about.agent != nil || TranscriptView.about(about, facts: facts) != nil || isWorkingCheckIn(about)
    }

    /// The voice the answers ask for, or nil where they weren't asked.
    func wanted(_ answers: [String: Answer]) -> Moment.Voice? {
        var m = Moment.Thought()
        decisions.fill(&m, from: answers.mapValues(\.choice))
        return m.voice
    }

    /// The line for `room` in `face`: the purpose and length `wanted`, or
    /// the rules' where they have none. Nil when the answer is to say
    /// nothing, or the voice has nothing that's true.
    func findLine(_ room: LineRoom, _ wanted: Moment.Voice? = nil, slot: RulesDecision.Slot? = nil, work: String? = nil,
                  face: String, log: LogView) -> (takes: [Recording], wish: Wish, asWished: Bool)? {
        var purpose: Purpose?, length: Length?
        switch wanted {
        case .nothing: return nil
        case .wanted(let p, let l): (purpose, length) = (p, l)
        default: break
        }
        let mood = moodID(log)
        guard let purpose = room.purpose ?? purpose
            ?? Decision.purposeByRule(slot, among: RecordingSearch.purposes(room.facts, subject: room.subject, mood: mood, in: pack),
                                      temperament: temperament(), roll: takes.next()) else { return nil }
        let wish = Wish(purpose: purpose, length: length ?? room.length ?? room.atMost, atMost: room.atMost,
                        facts: room.facts, subject: room.subject, face: face, mood: mood, work: work, maxMs: room.maxMs)
        // Your title now and then, never in two lines running.
        if room.titled, let title = address() {
            var named = wish
            named.title = title
            if let found = RecordingSearch.find(named, lately: lately, in: pack, rng: &takes), addresses.uses(title) {
                return ([found.take], named, found.asWished)
            }
        }
        guard let found = RecordingSearch.find(wish, lately: lately, meaning: meaning(), in: pack, rng: &takes) else { return nil }
        let lead = room.leads ? RecordingSearch.lead(before: found, wish, lately: lately, in: pack, rng: &takes) : nil
        return ([lead, found.take].compactMap { $0 }, wish, found.asWished)
    }

    /// The recording of the one line a sign names by its id
    /// (`TaggedLine.take`), as a remark's and a noticing's do.
    func namedLine(_ id: String, face: String, mood: String?) -> Recording? {
        speaks() ? Voice.recordings(.sentence, meaning: id, in: pack).first { Fit.plays($0, face: face, mood: mood) } : nil
    }
}
