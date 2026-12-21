import AgentHooks
import Foundation

/// The on-screen window can show several desks at once. This stays local
/// to the Mac. The ordinary board still gets the same StateSnapshot.
public struct CrewSnapshot: Equatable, Encodable, Sendable {
    public enum Status: String, Encodable, Sendable {
        case working, waiting, done, failed, stopped
    }

    public struct Row: Equatable, Encodable, Sendable {
        /// The drawer's number for this session, independent of its seat.
        public let id: Int
        public let status: Status
        public let title: String
        public let shortName: String
        /// Legacy label provenance. The Mac window prefers the current thread title.
        public internal(set) var manualName = false
        public let client: String
        /// This desk's chat stage or held activity. A quiet call (`act` waiting) is
        /// still work. Only `status` waiting asks for the person's help.
        public let act: String
        /// Matches the board's `attn.id` when this request is in front.
        public let request: Int
        public let kind: String
        /// Event times on the Mac's steady clock, in milliseconds. A new
        /// asker in the same session can change the request number while
        /// the session's uninterrupted wait keeps its original start.
        public let requestedAt: Int64?
        public let finishedAt: Int64?
        /// Only the live front request can invite a second look. The
        /// same deadline also drives its optional recorded line.
        public internal(set) var checkInAt: Int64?
        /// A local voice pool, independent of the pose. Chat stays silent.
        /// Empty for requests, results and display-only activity.
        public internal(set) var workKind = ""
        /// Brief local cue for a failed call on this desk. Never includes command text.
        public internal(set) var setbackAt: Int64?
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
    public let finished: Int
    /// The row the board follows, if it has a desk. A pin is the window's own.
    public let watched: Int?
    /// Moment IDs to rows, only for Moments with an exact session.
    public let owners: [Int: Int]
    /// The menu sample currently playing on the simulator, if any.
    public internal(set) var previewID: Int?
    /// Only the live Mac runtime opts in. The window also checks the
    /// board's current volume, face-down state and foreground reactions.
    public internal(set) var workSoundsAllowed = false
    // Only permission to interrupt crosses here. The schedule belongs
    // to the Mac window, outside the agent roster and the board link.
    public internal(set) var agendaAllowed = false
    public internal(set) var agendaVolume = 0
    public internal(set) var agendaSwearing = false
    public internal(set) var agendaAddress: AddressTitle?
    public internal(set) var agendaFrequency = AddressFrequency.sometimes
}

extension Core {
    /// A working desk rules out the asleep base. A nap can still be in
    /// effect underneath the work, so keep quiet until the person returns.
    func allowsWorkSounds(for desks: CrewSnapshot, talk setting: Talk, at now: Int64) -> Bool {
        desks.working > 0 && desks.waiting == 0 && practice == nil &&
            config.volume > 0 && talk(setting, at: now) != .quiet &&
            !awayForAlerts(at: now) && !chatRests &&
            !along.onCall && !along.speaking && !showsListening(at: now)
    }

    func allowAgenda(_ desks: inout CrewSnapshot, talk setting: Talk, at now: Int64) {
        guard desks.waiting == 0, practice == nil, desks.previewID == nil, reactionBlock == nil,
              !awayForAlerts(at: now), !along.onCall, !along.speaking, !showsListening(at: now) else { return }
        desks.agendaAllowed = true
        if talk(setting, at: now) != .quiet { desks.agendaVolume = config.volume }
    }

    /// Validate compact labels for clients that still use them.
    public static func shortDeskName(_ raw: String) -> String? { CrewName.clean(raw) }

    func renameDesk(_ id: Int, to name: String?, at now: Int64) -> Bool {
        guard let key = rows.first(where: { $0.value == id })?.key,
              crew(at: now).rows.contains(where: { $0.id == id }) else { return false }
        return crewNames.rename(key, to: name)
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
        if event.subagent == nil {
            switch change {
            case .sessionStarted, .sessionEnded, .turnStarted, .turnEnded, .asked:
                crewSetbacks[event.key] = nil
            case .callEnded(_, late: false) where event.kind == .tool:
                // As in WorkStream, a denied request or an empty search isn't a snag.
                let checkFailed = event.failed == true && event.error != ToolError.denied
                    && event.topic.map(TranscriptView.checks.contains) == true
                let snag = WorkStream.climbs(event) || event.error == ToolError.timeout || checkFailed
                crewSetbacks[event.key] = snag ? event.at : nil
            default: break
            }
        }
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
        case .turnStarted, .sessionStarted, .sessionEnded, .asked, .callStarted, .callEnded(_, late: false):
            crewFinishes[key] = nil
        default: break
        }
    }

    /// Keep the result only while this same turn is the last thing the
    /// session did. A newer recovered desktop turn also takes its place.
    func tidyCrew(at now: Int64) {
        for (key, at) in crewSetbacks where now - at >= 5000 || sessions[key]?.turn.startedAt == nil
            || desktopDisplay[key] != nil {
            crewSetbacks[key] = nil
        }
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

    /// One row per session. The window handles paging, so even the tenth
    /// request stays individually addressable. Never infer one from a pip.
    public func crew(at now: Int64, opens: [Int: ThreadRef] = [:]) -> CrewSnapshot {
        let (shown, _, working, idle) = groups(at: now)
        let remind = !shown.isEmpty && onScreen() && !awayForAlerts(at: now) &&
            !along.speaking && !along.onCall && !showsListening(at: now)
        let recent = idle.filter { s in
            guard let finish = crewFinishes[s.key] else { return false }
            return finish.at <= now && now - finish.at < Self.crewFinishMs
        }
        let activeDesks = shown + working + recent
        let labels = crewNames.labels(for: activeDesks, recovered: desktopDisplay)
        var list = [CrewSnapshot.Row]()
        var desks = [String: Int]()
        func append(_ s: Session, _ status: CrewSnapshot.Status, finishedAt: Int64? = nil) {
            guard let id = rows[s.key], let label = labels[s.key] else { return }
            desks[s.key] = id
            // Keep the longer name locally. Only the board has a 50-byte field.
            let title = crewNames.title(of: s) ?? (s.project.isEmpty ? s.agent.displayName : s.project)
            let chat = status == .working ? chatStage(of: s, at: now) : nil
            let act = status == .working ? chat?.rawValue ?? held[s.key]?.act.rawValue : nil
            let work = status == .working ? workKind(of: s, chatting: chat != nil) : ""
            let setback = crewSetbacks[s.key].flatMap { (0..<5000).contains(now - $0) ? $0 : nil }
            list.append(.init(id: id, status: status, title: String(title.prefix(200)), shortName: label,
                              manualName: crewNames.hasManualName(for: s.key),
                              client: s.agent.rawValue, act: act ?? "working",
                              request: status == .waiting ? s.request : 0,
                              kind: status == .waiting ? Self.kind(of: s).rawValue : "",
                              requestedAt: status == .waiting ? s.needsSince : nil, finishedAt: finishedAt,
                              checkInAt: remind && status == .waiting ? nudges.checkInAt(for: s.request) : nil,
                              workKind: work, setbackAt: work.isEmpty || chat != nil ? nil : setback))
        }
        for s in shown { append(s, .waiting) }
        let waiting = list.count
        for s in working { append(s, .working) }
        let active = list.count
        for s in recent {
            if let finish = crewFinishes[s.key] { append(s, finish.status, finishedAt: finish.at) }
        }
        let owners = opens.compactMapValues { thread -> Int? in
            guard let agent = Agent(rawValue: thread.agent) else { return nil }
            return desks[SessionFold.key(agent, thread.session)]
        }
        return CrewSnapshot(rows: list, working: active - waiting, waiting: waiting, finished: list.count - active,
                            watched: watched(at: now).flatMap { desks[$0] }, owners: owners)
    }
}
