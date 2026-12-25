import AgentHooks
import Foundation
import LinkKit
import MellowHarness
import os

// How a launch is put together (`Runtime.init`): what the brain, the core,
// the board and the harness read of the runtime, each joined once it's whole.
extension Runtime {
    /// The closures the brain's outputs and the link call before the runtime
    /// is whole: each answers with nothing until `connectBrain` or
    /// `connectOutputs` gives it the runtime's. Only ever called on `home`.
    final class Wires {
        var talk: () -> Talk = { .default }
        var swears: () -> Bool = { false }
        var address: () -> AddressTitle? = { nil }
        var remembers: () -> Memory? = { nil }
        var queued: (Moment, Pending) -> Void = { _, _ in }
        var effected: ([CoreEffect]) -> Void = { _ in }
        var earned: (Int) -> (source: Growth.Source, xp: Int)? = { _ in nil }
        var quiet: () -> Bool = { true }
        var oneVoice: () -> Bool = { false }
        var meaning: () -> RecordingMatch? = { nil }
        var toWriter: (MomentOutput.Withheld) -> Void = { _ in }
        var statusWriters: () -> Bool = { false }
        var workLine: (LogView) -> String? = { _ in nil }
        var asksSpeak: () -> Bool = { false }
        var writerSpeaks: (Feelings.Speaking.Kind, LogView) -> Bool = { _, _ in true }
        var open: () -> [String: OpenConditions.Open] = { [:] }
        var running: () -> [String: Int64] = { [:] }
        var tellsAlert: () -> NoticingRules.Telling? = { nil }
        var whim: (LogView, [String], Bool) -> String? = { _, _, _ in nil }
        var speak: (NoticingRules.Noticing, Event, LogView) -> (say: Bool, share: Double)? = { _, _, _ in nil }
        var step: (Event, String) -> Feelings.Step? = { _, _ in nil }
        var mirror: (String) -> Void = { _ in }
    }

    /// Logs every line sent to the board, and hands it to the board's mirror.
    static func logSends(on link: DeviceLink, _ options: Options, wires: Wires, emit: @escaping (String) -> Void) {
        let clock = options.clock, log = options.log, debug = options.debug
        // boop.log leaves out a `state` sent again unchanged (the keepalive,
        // a reply to `hello`), which debug.jsonl keeps.
        var lastState: String?, lastSent: String?
        let sent = options.onDeviceLine
        link.onSend = { line, sender in
            sent?(line)
            // Speech for the board's speaker is the board's alone, and
            // only its start and end are logged, never its sound.
            if line.hasPrefix(#"{"t":"stream""#) {
                if !line.contains(#","d":""#) { emit(DebugLog.sent(line, by: sender, at: clock())) }
                return
            }
            wires.mirror(line)
            // The logs and a bug report keep no timeline of you at the
            // Mac: a `state` is logged without its pointer and the tags
            // of what you scroll, play or record, and one that changed
            // only those isn't logged again.
            // A show's picture goes to the board and its mirror, never to
            // a log: its parts are logged without their bytes.
            if line.hasPrefix(#"{"t":"blob""#), let cut = line.range(of: #","d":""#) {
                let kept = String(line[..<cut.lowerBound]) + "}"
                emit(DebugLog.sent(kept, by: sender, at: clock()))
                return
            }
            let kept = BoardState.unnoticed(line)
            let isState = line.hasPrefix(#"{"t":"state""#)
            let changed = kept != lastState
            if isState, !changed, line != lastSent { return lastSent = line }
            if isState { (lastSent, lastState) = (line, kept) }
            emit(DebugLog.sent(kept, by: sender, at: clock()))
            guard debug, changed else { return }
            log("link \(sender == .brain ? "brain" : "rules") → " + kept)
        }
    }

    /// The buddy's part of the brain, reading the runtime through its wires.
    static func setUpBuddy(_ buddy: Buddy, rig: Rig, core: Core, _ options: Options,
                           temperament: OSAllocatedUnfairLock<Temperament?>, wires: Wires) -> BuddySetup {
        let link = rig.link, time = options.time, log = options.log
        var writer = BuddySetup(buddy: buddy, steering: rig.steering,
                        reactions: rig.reactions, queue: { wires.queued($0, $1) },
                        speaks: { (link.hello.map { DeviceInfo($0).hasTheVoice } ?? true) && !core.along.onCall && !core.along.speaking },
                        talk: { wires.talk() }, effects: { wires.effected($0) })
        writer.seed = options.seed
        writer.remember({ wires.remembers() })
        writer.swears = { wires.swears() }
        writer.temperament = { temperament.withLock { $0 } }
        writer.address = { wires.address() }
        writer.earned = { wires.earned($0) }
        // A skit's invite: only to a board that plays them, by the
        // memory's ledger, and with the XP care would add now.
        writer.inviting = MomentOutput.Inviting(board: { link.hello.map { DeviceInfo($0).invites } ?? false },
                                              newAsks: { link.hello.map { DeviceInfo($0).newAsks } ?? false },
                                              onCall: { core.along.onCall },
                                              ledger: { wires.remembers().map { $0.invites.state ?? InviteLedger() } },
                                              care: { core.growth()?.adds(.care) ?? 0 })
        writer.inviting?.busy = { Actions.busy(core.status(at: $0, results: [:])) }
        writer.inviting?.here = { !core.screenLocked && !core.awayFromMac }
        writer.inviting?.showing = { core.hasBoardShow }
        writer.macLocked = { core.screenLocked }
        // A skit's remark: against your usual, the memory's.
        writer.remarking = MomentOutput.Remarking(normals: { wires.remembers()?.normals.state },
                                                minutes: { time.minutesIntoBoopDay(core.wall($0)) })
        writer.macQuiet = { core.along.onCall || core.along.speaking || wires.quiet() }
        // One voice: the writer's, once it's whole (`oneVoice`).
        writer.meaning = { wires.meaning() }
        writer.oneVoice = { wires.oneVoice() }
        writer.toWriter = { wires.toWriter($0) }
        writer.statusWriters = { wires.statusWriters() }
        writer.workLine = { wires.workLine($0) }
        writer.asksSpeak = { wires.asksSpeak() }
        writer.writerSpeaks = { wires.writerSpeaks($0, $1) }
        // The conditions true now, and the sources that run, once the
        // runtime is whole.
        writer.open = { wires.open() }
        writer.running = { wires.running() }
        writer.tellsAlert = { wires.tellsAlert() }
        writer.log = log
        // Whims: the feelings brain's, once the rules brain is in.
        writer.whim = { wires.whim($0, $1, $2) }
        // Small talk said or kept: the feelings brain's, the same way.
        writer.speak = { wires.speak($0, $1, $2) }
        writer.inviting?.step = { wires.step($0, $1) }
        return writer
    }

    /// The wires the brain reads, once the transcript is read back.
    func connectBrain(_ wires: Wires) {
        wires.meaning = { [weak self] in self?.takeMatchMade ?? nil }
        wires.oneVoice = { [weak self] in self?.oneVoice ?? false }
        wires.asksSpeak = { [weak self] in self?.lineWriter != nil }
        wires.writerSpeaks = { [weak self] kind, log in self?.writerSpeaks(kind, log: log) ?? true }
        wires.toWriter = { [weak self] in self?.writerVoiced($0) }
        wires.statusWriters = { [weak self] in self?.statusWriters ?? false }
        wires.workLine = { [weak self] in self?.writerWorkLine($0) }
        view.workPace = { [weak self] in
            guard let self, workLinesWriters, core.talk(talk, at: options.clock()) != .quiet else { return nil }
            return Feelings.Speaking.companyPaceMs
        }
        wires.open = { [weak self] in self?.openConditions.open ?? [:] }
        wires.running = { [weak self] in self?.sourcesRunning ?? [:] }
        wires.tellsAlert = { [weak self] in self?.tellsAlert }
        wires.whim = { [weak self] log, ids, working in self?.rules?.whim(log, among: ids, working: working) }
        wires.speak = { [weak self] n, at, log in self?.rules?.speaks(n, at: at.seq, log: log) }
        wires.step = { [weak self] e, ask in self?.rules?.askStep(at: e.seq, ask: ask) }
        wires.quiet = { [weak self] in (self?.core.config.volume ?? 0) == 0 }
    }

    /// The wires that act or read what the launch set up last.
    func connectOutputs(_ wires: Wires) {
        wires.talk = { [weak self] in self?.talk ?? .default }
        wires.address = { [weak self] in
            guard let self, let title = soul.calls, core.config.volume > 0,
                  rig.link.connected, rig.latest?.doing != "asleep", rig.latest?.attn == nil else { return nil }
            return title
        }
        wires.swears = { [weak self] in self?.swears ?? false }
        wires.remembers = { [weak self] in self?.remembers }
        wires.queued = { [weak self] reaction, pending in self?.player.play(reaction, pending) }
        wires.effected = { [weak self] fx in self?.run(fx) }
        wires.mirror = { [weak self] line in self?.onBoardLine?(line) }
        player.boardless = { [weak self] line in self?.onBoardLine?(line) }
    }

    /// Live speech, and a sound player for its sounds.
    func startLiveSpeech() {
        let log = options.log
        let read = options.readSpeechKey, account = Keychain.speechAccount(for: options.stateDir)
        do {
            let card = try VoiceCard.load(steering: core.config.pack.directory.appendingPathComponent("steering"))
            player.sounds = SoundPlayer(card: card, folder: options.speechFolder, board: boardVoice(), note: { log($0) })
            player.speaker = LiveSpeaker(card: card, key: { read { Keychain.speechKey(account: account) } }, note: { log($0) },
                                         trouble: { [weak self] words in
                                             self?.home.async { [weak self] in
                                                 guard let self, speechTrouble != words else { return }
                                                 speechTrouble = words
                                                 changed()
                                             }
                                         })
        } catch { log("full voice: off, \(error)") }
    }

    /// Memory picks up where it stopped: the files' events it missed,
    /// read as the day they came, then a dream not yet told logged again
    /// if its event has left the log. Its days close from the next input.
    func startMemory(in values: KeyValueStore, files memory: MemoryStore, transcript: Log, logNow: LogView) {
        let log = options.log
        // The dream's model: your own agent tool, the one chosen in
        // Settings as it is when it dreams, else none, and the day's
        // notes wait. They wait too while you have dreams switched off.
        let dreamFolder = options.stateDir.appendingPathComponent("dream")
        let find = options.agentTool
        let agentTool = { @Sendable [weak self] () -> DreamModel? in
            guard let find, let self else { return nil }
            let asks = { (self.settings.dreams, self.writerTool) }
            let (may, chosen) = DispatchQueue.getSpecific(key: onHome) == true ? asks() : home.sync(execute: asks)
            return may ? find(chosen, dreamFolder) : nil
        }
        let remembers = Memory(store: values, time: options.time, writer: agentTool, prompt: rig.steering.files[Steering.nightly] ?? "", files: memory,
                               queue: home, places: places, note: log)
        remembers.follow(transcriptAt: transcript.lastSeq)
        let folder = options.stateDir.appendingPathComponent(Transcript.folderName)
        let missed = Transcript.events(in: folder, after: remembers.seq, from: remembers.from)
        let lines = home.sync { [harness] in Dictionary(missed.compactMap { e in harness.line(e.seq).map { (e.seq, $0) } }) { a, _ in a } }
        remembers.catchUp(missed, lines: { lines[$0] })
        remembers.launched()
        remembers.relog(unlessIn: logNow)
        home.sync { remembers.attach(to: pipeline) }
        remembers.countsSample = { [weak self] in
            self.map { ($0.talk == .quiet, $0.settings.volume, $0.growth.growth.level) } ?? (false, 0, 1)
        }
        self.remembers = remembers
    }

    /// What the core reads of the runtime.
    func connectCore() {
        let clock = options.clock
        // The core reads today's ring where the growth store keeps it. Weak: the runtime holds the core.
        core.growth = { [weak self] in self.flatMap { $0.showsGrowth ? $0.growthNow : nil } }
        core.turnsToday = { [weak self] in
            self.flatMap { $0.showsGrowth ? $0.growth.todayBy(on: $0.options.time.boopDay($0.options.wallClock()))[.turns]?.n ?? 0 : nil }
        }
        core.closeness = { [weak self] in self.flatMap { $0.showsGrowth ? $0.closeness.now(at: $0.options.clock()) : nil } }
        core.daysInARow = { [weak self] in self.map { $0.growth.daysInARow(on: $0.options.time.boopDay($0.options.wallClock())) } ?? 0 }
        core.onScreen = { [weak rig] in rig?.transport?.name == "simulator" }
        core.canRing = { [weak board = rig.link] in
            board?.hello.map { DeviceInfo($0).repeatRing } ?? false
        }
        core.oneVoice = { [weak self] in self?.oneVoice ?? false }
        core.nudgeTalk = { [weak self] in
            guard let self, rig.link.connected, let hello = rig.link.hello else { return nil }
            let device = DeviceInfo(hello)
            guard device.nudges, device.voice == Recording.voiceVersion, device.hasThePack else { return nil }
            return self.talk
        }
        // The core reads the mood's face where the mood output keeps it.
        // Weak: the harness holds the core.
        let mood = rig.mood!, pack = core.config.pack
        // A board whose firmware has an older pack has no face for lonely's
        // last level, and would draw calm: it gets lonely's first until
        // it's updated, which the app offers.
        let boardLink = rig.link
        core.mood = { [weak harness = self.harness, weak boardLink] in
            let face = harness.map { MoodOutput.face(mood, $0.log.view(now: clock()), pack: pack) } ?? pack.restingFace(mood.start)
            let lonely = pack.lasting(MoodOutput.missing)?.faces ?? []
            let older = boardLink?.hello.map { !DeviceInfo($0).hasThePack } ?? false
            return older && face != lonely.first && lonely.contains(face) ? lonely.first ?? face : face
        }
    }

    /// What the board says.
    func followTheBoard() {
        let clock = options.clock, log = options.log
        // The device's taps and push-to-talk; the link leaves out those
        // of a device whose firmware doesn't fit.
        rig.link.onEvent = { [weak self] ev in self?.deviceEvent(ev) }
        // A hello (the first on a link, or one that says something new):
        // log who the device is, and show it what's true now.
        // The board has a show's picture: its state names it now.
        rig.link.onBlob = { [weak self] id in
            guard let self, showBlobs.arrived(id), let latest = rig.latest else { return }
            options.log("device: has the show's picture (blob \(id))")
            show(latest)
        }
        // The board's report on the speech it played: one line in boop.log.
        rig.link.onStream = { report in log(BoardSound.logLine(report)) }
        rig.link.onHello = { [weak self] hello in
            DeviceInfo(hello).logLines.forEach(log)
            // Which way up it lies is the board's to say again.
            self?.pipeline.hello(at: clock())
            // A board that says hello may have restarted: it has no picture.
            self?.showBlobs.forget()
            if let self, let latest = rig.latest { self.show(latest) }
            self?.playGrowthDue(at: clock(), hello: true)
        }
    }

    /// What each pass and each row brings.
    func followTheHarness() {
        // A pass can change a mood, which its device and the menu bar show.
        harness.on(Event.did) { [weak self] e in
            guard let self, e.action == MoodOutput.outputName, e["ok"]?.bool == true else { return }
            run(core.stateChanged(at: options.clock()))
            writeBrief()
        }
        // A dream's write changes what the brief remembers.
        harness.on(Event.Kind.memory.rawValue) { [weak self] _ in self?.writeBrief() }
        writeBrief()
        harness.onPass = { [weak self] pass in self?.passed(pass) }
        pipeline.onRow = { [weak self] e, line in self?.writerRow(e, line) }
        // Every event as it's logged: the growth store counts each once, and
        // caps the day at its ring; the world adds its counts.
        harness.on("*") { [weak self] e in
            self?.grow(e)
            self?.worldHeard(e)
        }
    }
}
