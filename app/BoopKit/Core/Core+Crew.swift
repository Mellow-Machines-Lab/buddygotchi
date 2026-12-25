import AgentHooks
import Foundation

/// What the Mac window's page needs of the agents, beside the board it runs:
/// when its work voices and agenda sign may play. This stays
/// local to the Mac. The board itself gets the same BoardState as ever.
public struct CrewSnapshot: Equatable, Encodable, Sendable {
    public enum Status: String, Encodable, Sendable {
        case working, waiting, done, failed, stopped
    }

    public struct Row: Equatable, Encodable, Sendable {
        /// The drawer's number for this session.
        public let id: Int
        public let status: Status
        /// Matches the board's `attn.id` when this request is in front.
        public let request: Int
        /// A local voice pool. Chat stays silent. Empty for requests,
        /// results and display-only activity.
        public let workKind: String
    }

    /// Local display only. Quantize slow decay to avoid rerendering
    /// identical desks for subpixel changes. No names or raw log data.
    public struct Spectrum: Equatable, Encodable, Sendable {
        let happy, proud, focused, cross, sad, lonely, company, playful, tired, tense: Double
        let temperament: Temperament?

        init(_ state: Feelings.State, temperament: Temperament?) {
            func q(_ f: Feelings.Feeling) -> Double { (state[f] * 32).rounded() / 32 }
            happy = q(.happy)
            proud = q(.proud)
            focused = q(.focused)
            cross = q(.cross)
            sad = q(.sad)
            lonely = q(.lonely)
            company = q(.company)
            playful = q(.playful)
            tired = q(.tired)
            tense = q(.tense)
            self.temperament = temperament
        }
    }

    public internal(set) var feelings: Spectrum?
    public let rows: [Row]
    public let working: Int
    public let waiting: Int
    /// The front agent's row (`Core.watched`): the one the work voices follow.
    public let watched: Int?
    /// Only the live Mac runtime opts in. The window also checks the
    /// board's current volume, face-down state and foreground reactions.
    public internal(set) var workSoundsAllowed = false
    /// Whether the window says its recorded work lines: false while the
    /// writer writes them and live speech says them (`Runtime.workLinesWriters`).
    public internal(set) var workVoices = true
    // Only permission to interrupt crosses here. The schedule belongs
    // to the Mac window, outside the agent roster and the board link.
    public internal(set) var agendaAllowed = false
    /// Whether you're at the Mac: an alert that keeps (the briefing, an
    /// invitation, a cancellation) waits for you, one with a time doesn't.
    public internal(set) var agendaHere = true
    public internal(set) var agendaVolume = 0
}

extension Core {
    /// A working desk rules out the asleep base. A nap can still be in
    /// effect underneath the work, so keep quiet until the person returns.
    /// Being away changes nothing else here.
    func allowsWorkSounds(for desks: CrewSnapshot, talk setting: Talk, at now: Int64) -> Bool {
        desks.working > 0 && desks.waiting == 0 && practice == nil &&
            config.volume > 0 && talk(setting, at: now) != .quiet &&
            !napping && !chatRests &&
            !along.onCall && !along.speaking && !showsListening(at: now)
    }

    func allowAgenda(_ desks: inout CrewSnapshot, talk setting: Talk, at now: Int64) {
        guard agendaHeld(waiting: desks.waiting > 0, at: now) == nil else { return }
        desks.agendaAllowed = true
        desks.agendaHere = !awayFromMac && !screenLocked
        if talk(setting, at: now) != .quiet { desks.agendaVolume = config.volume }
    }

    /// Why your alert's card may not show.
    enum AgendaHold: String, CustomStringConvertible {
        case needsYou = "something needs you", practice = "a practice runs"
        case moment = "a Moment holds the screen", asleep = "Boop sleeps for the night", call = "you're on a call"
        case speaking = "you're speaking", listening = "Boop is listening"
        var description: String { rawValue }
    }

    /// Why your alert's card may not show now, or nil: the one hush both
    /// the card (`allowAgenda`) and the rules' answer (`Runtime.alert`)
    /// go by. `waiting`: a request that needs you shows on the crew.
    func agendaHeld(waiting: Bool, at now: Int64) -> AgendaHold? {
        if waiting { return .needsYou }
        if practice != nil { return .practice }
        if reactionBlock != nil { return .moment }
        if napping { return .asleep }
        if along.onCall { return .call }
        if along.speaking { return .speaking }
        if showsListening(at: now) { return .listening }
        return nil
    }

    /// Whether a request that needs you shows on the crew (`crew`'s
    /// waiting rows), without making the crew.
    func crewWaits(at now: Int64) -> Bool {
        groups(at: now).shown.contains { rows[$0.key] != nil }
    }

    static let crewFinishMs: Int64 = 12_000

    struct CrewFinish {
        let at: Int64
        let status: CrewSnapshot.Status
    }

    /// Only an actual end to an open turn leaves a result. A silent agent,
    /// replay, a return from a helper and a desktop poll never do.
    func noteCrew(_ event: AgentEvent, change: SessionTracker.Change) {
        guard !readingBack.on else { return }
        noteCrewWork(event, change: change)
        let key = event.key
        switch change {
        case .turnEnded(let outcome, endedTurn: true):
            guard event.subagent == nil, event.notice == nil, event.hook != Core.agentGone else { return }
            let status: CrewSnapshot.Status = switch outcome {
            case .done: .done
            case .failed: .failed
            case .stopped: .stopped
            }
            crewFinishes[key] = CrewFinish(at: event.at, status: status)
            noteFinish(event, outcome)
        case .turnStarted, .sessionStarted, .sessionEnded, .asked, .callStarted, .callEnded(_, late: false):
            crewFinishes[key] = nil
            // A background call after its turn is over, or a late copy of a
            // request, starts nothing.
            switch change {
            case .callEnded, .asked: break
            default: finishes[key] = nil
            }
        default: break
        }
    }

    /// How a turn ended, for the Mac: the stack, the pill and the desk
    /// window say it.
    private func noteFinish(_ event: AgentEvent, _ outcome: AgentEvent.Outcome) {
        let how: SessionSummary.Finish.How = switch outcome {
        case .done: .done
        case .failed: event.error == "rate_limit" ? .limit : event.error == MomentRule.signedOutError ? .signedOut : .failed
        case .stopped: .stopped
        }
        if how == .limit { limitHits[event.agent] = event.at }
        if how == .done { signedOut[event.agent] = nil }
        if how == .signedOut {
            // Several stop at once: one says so. A new one only when that one has gone.
            switch signedOut[event.agent] {
            case .some(.none): break
            case .some(.some(let key)) where sessions[key] != nil: break
            default: signedOut[event.agent] = .some(event.key)
            }
        }
        guard let s = sessions[event.key] else { return }
        var then = SessionSummary(s, .idle)
        then.name = crewNames.title(of: s) ?? s.name
        // Its time is worked out once, as it ends: the wall clock drifts from
        // the steady one, and a finish whose time moved would be news again.
        let finish = SessionSummary.Finish(how, at: Date(timeIntervalSince1970: Double(wall(event.at)) / 1000), said: cards.held[event.key]?.result?.text)
        then.finish = finish
        finishes[event.key] = finish
        if how != .stopped { earlier = [then] + earlier.filter { $0.key != then.key }.prefix(Self.earlierKept - 1) }
        for key in finishes.keys where sessions[key] == nil { finishes[key] = nil }
    }

    /// Session `key`'s turn, just ended, failed or didn't by its line, for the Mac.
    func finishCame(out how: SessionSummary.Finish.How, for key: String) {
        guard let was = finishes[key]?.how, was == .done || was == .failed, was != how else { return }
        finishes[key]?.how = how
        if let i = earlier.firstIndex(where: { $0.key == key }) { earlier[i].finish?.how = how }
        if let finish = crewFinishes[key] { crewFinishes[key] = CrewFinish(at: finish.at, status: how == .failed ? .failed : .done) }
    }

    /// You put off signing in to `agent`: no one asks for it again until
    /// you've been back in.
    public func putOffSignIn(_ agent: Agent) {
        if signedOut[agent] != nil { signedOut[agent] = .some(nil) }
    }

    /// The first line of the last message of session `key`'s turn, just
    /// ended, where the agent handed over no words of its own. In memory
    /// and on the Mac only.
    public func lastWords(_ line: String, of key: String) {
        guard finishes[key] != nil, finishes[key]?.said == nil else { return }
        finishes[key]?.said = line
        if let i = earlier.firstIndex(where: { $0.key == key }) { earlier[i].finish?.said = line }
    }

    /// How many sessions' last turns are kept once they've gone.
    private static let earlierKept = 3

    /// Keep the result only while this same turn is the last thing the
    /// session did. A newer recovered desktop turn also takes its place.
    func tidyCrew(at now: Int64) {
        for key in crewWork.keys where sessions[key]?.turn.startedAt == nil || desktopDisplay[key] != nil {
            crewWork[key] = nil
        }
        for (key, finish) in crewFinishes where now - finish.at >= Self.crewFinishMs
            || sessions[key]?.turn.lastEndedAt != finish.at || desktopDisplay[key] != nil {
            crewFinishes[key] = nil
        }
    }

    // The title reader may only follow a desk that native events own.
    // A recovered placeholder is never a request to look up a title.
    func titleTargets(for desks: CrewSnapshot) -> [String: CrewTitles.Target] {
        let shown = Set(desks.rows.map(\.id))
        return sessions.compactMapValues { s in
            guard let id = rows[s.key], shown.contains(id), desktopDisplay[s.key] == nil else { return nil }
            return CrewTitles.Target(s)
        }
    }

    /// One row per session: those waiting, working, and those whose turn
    /// just ended (`crewFinishMs`), whose thread titles the title reader
    /// keeps a little longer.
    public func crew(at now: Int64) -> CrewSnapshot {
        let (shown, _, working, idle) = groups(at: now)
        let recent = idle.filter { s in
            guard let finish = crewFinishes[s.key] else { return false }
            return finish.at <= now && now - finish.at < Self.crewFinishMs
        }
        var list = [CrewSnapshot.Row]()
        func append(_ s: Session, _ status: CrewSnapshot.Status) {
            guard let id = rows[s.key] else { return }
            let chatting = status == .working && chatStage(of: s, at: now) != nil
            list.append(.init(id: id, status: status, request: status == .waiting ? s.request : 0,
                              workKind: status == .working ? workKind(of: s, chatting: chatting) : ""))
        }
        for s in shown { append(s, .waiting) }
        let waiting = list.count
        for s in working { append(s, .working) }
        let active = list.count
        for s in recent {
            if let finish = crewFinishes[s.key] { append(s, finish.status) }
        }
        let front = watched(at: now).flatMap { rows[$0] }
        return CrewSnapshot(rows: list, working: active - waiting, waiting: waiting,
                            watched: list.contains { $0.id == front } ? front : nil)
    }
}
