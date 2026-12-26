import Foundation
import LinkKit
import MellowHarness

/// The one place that plays a Moment: it sends it to the board, and its
/// sound with it. A recorded line needs nothing more, since the board says
/// it from its card. A written line comes in order: get its sound
/// (`voice`), wait until what plays has made its move (`free`), send the
/// Moment, then its sound. With no Moment there is no sound. All on `home`.
///
/// | What goes wrong | What you get |
/// | --- | --- |
/// | The sound takes longer than `LiveSpeaker.deadline` | The sign, with no voice |
/// | No speech key, no credits left, or a board whose firmware plays no speech | The nearest recording, and the sign |
/// | No body: the board you chose is gone | Nothing, and the row says so |
///
/// It plays on Boop's one body, whichever that is (`DeviceChooser`): the
/// board you chose, the simulator, or with neither the Mac.
final class MomentPlayer: @unchecked Sendable {
    private let home: DispatchQueue
    private let clock: () -> Int64
    private let log: (String) -> Void
    /// The board now: another one may take its place.
    private let board: () -> (link: DeviceLink, reactions: Reactions)
    /// Whether you're on a call, when every Moment is small.
    private let onCall: () -> Bool
    /// The board became busy, or free.
    private let busy: (Bool) -> Void
    /// What makes a line's sound, and what plays it; none where this
    /// launch makes no speech.
    var speaker: LiveSpeaker?
    var sounds: SoundPlayer?
    /// What each Moment that says anything tells you (`Moment.answer`), as it's sent, and the event
    /// it's about.
    var onWords: ((String, _ about: Int?) -> Void)?

    /// With no board on the link, each Moment as the message a board would
    /// have had: Boop in the Mac's own window plays it by itself.
    var boardless: ((String) -> Void)?

    /// How long each of the pack's clips moves (`CharacterPack.clipMs`).
    private let clipMs: () -> [String: Int]

    /// A Moment out on the board, until it ends.
    private struct Out {
        let key: Int
        /// How long after its start a line may take its place, or nil: whole.
        let settlesMs: Int?
        /// A line took its place once it had made its move, so it played.
        var gaveWay = false
    }
    /// The Moments out on the board and not yet ended, the one playing
    /// first, and when that one started. A word of the work stream isn't
    /// one: it covers nothing.
    private var out: [Out] = [], startedAt: Int64 = 0, lastKey = 0
    /// The lines whose sound is ready, waiting for the board: the first
    /// goes as it's free, or once its time is up.
    private var waiting: [(until: Int64, go: () -> Void)] = []

    init(home: DispatchQueue, clock: @escaping () -> Int64, log: @escaping (String) -> Void,
         board: @escaping () -> (link: DeviceLink, reactions: Reactions), onCall: @escaping () -> Bool,
         busy: @escaping (Bool) -> Void, clipMs: @escaping () -> [String: Int] = { [:] }) {
        self.home = home
        self.clock = clock
        self.log = log
        self.board = board
        self.onCall = onCall
        self.busy = busy
        self.clipMs = clipMs
    }

    /// Nothing is out on the board, or waits for it.
    var idle: Bool { out.isEmpty && waiting.isEmpty }

    // MARK: - A written line's voice

    /// Whether a Moment sent now has nowhere to play.
    var away: Bool { sounds?.folder == nil && !board().link.connected }

    /// Whether a line may start now: nothing plays on the board, or what
    /// plays is an invite, which holds its pose for you in silence, or has
    /// made its move and only holds its face.
    private var free: Bool { out.isEmpty || board().reactions.invite != nil || settlesIn.map { $0 <= 0 } ?? false }

    /// How long until the one Moment out has made its move
    /// (`Moment.settlesMs`), or nil when it plays whole or another waits
    /// behind it, which a line mustn't pass.
    private var settlesIn: Int64? {
        guard out.count == 1, let ms = out[0].settlesMs else { return nil }
        return startedAt + Int64(ms) - clock()
    }

    /// Gets the sound of `line` and hands it over once it may start (`free`),
    /// or at `until`. `over`: the line belongs to what the board shows now
    /// (a palm held up, a request that waits), so it waits for nothing.
    func voice(_ line: SpokenLine, over: Bool, until: Int64, _ done: @escaping (LiveSpeaker.Answer) -> Void) {
        guard !away else { return done(.away) }
        guard let speaker, let sounds, sounds.folder != nil || sounds.heard != nil || BoardSound.takes(board().link) else { return done(.refused) }
        let home = home, done = Handed(run: done)
        Task.detached { [weak self] in
            let answer = await speaker.sound(line)
            // Made ready to play while the line waits.
            if let sound = answer.sound { sounds.prepare(sound) }
            home.async {
                guard let self else { return }
                if over { return done.run(answer) }
                self.waiting.append((until, { done.run(answer) }))
                self.next()
            }
        }
    }

    /// Carries the callback, which only `home` runs, through the task.
    private struct Handed: @unchecked Sendable { let run: (LiveSpeaker.Answer) -> Void }

    /// Hands over the lines that may go: one as the board is free, which it
    /// then isn't, and every one whose time is up. One that waits for a
    /// move goes as that ends.
    private func next() {
        tick()
        guard !waiting.isEmpty, let ms = settlesIn, ms > 0 else { return }
        home.asyncAfter(deadline: .now() + .milliseconds(Int(ms) + 2)) { [weak self] in self?.tick() }
    }

    /// Once a second too, for a line whose time is up.
    func tick() {
        while let first = waiting.first, free || first.until <= clock() { waiting.removeFirst().go() }
    }

    // MARK: - Playing

    /// Plays `moment`: the one way onto the board, whoever made it, after the
    /// `state` of the same input. When it plays is its own
    /// (`BoopDevice.play`), and so is how long it may wait, or past an
    /// invite in flight (`Reactions.ttl`). A second Moment about the same
    /// thing is turned away (`Reactions.admits`). `pending` is its record's
    /// handle, ended once it's known how it went (read Boop's way by
    /// `Reactions`): at once when it can't be sent. With none it's the
    /// core's, whose record is made already, and `ended` hears how it went.
    func play(_ moment: Moment, _ pending: Pending? = nil, _ ended: @escaping (DeviceLink.Outcome) -> Void = { _ in }) {
        let now = clock(), reactions = board().reactions
        guard reactions.admits(moment) else {
            log("moment: a second one about event \(moment.about ?? 0), so it doesn't play")
            pending?.finish(.failed("it had its Moment"))
            return
        }
        let ttl = reactions.ttl(BoopDevice.ttl(moment), now: now, most: moment.reflex?.plays == .atOnce ? BoopDevice.touchTTL : moment.thought?.waitsMs)
        var play = BoopDevice.play(moment, holdsTouch: reactions.holdsTouch)
        // A late thought takes the place of a face that only holds, rather
        // than wait behind it in the board's queue.
        if moment.reflex == nil, moment.thought != nil, let ms = settlesIn, ms <= 0 {
            play = .now
            out[0].gaveWay = true
        }
        let id = send(moment, play: play, ttl: ttl, by: pending == nil ? .rule : .brain) { id, outcome in
            if let id { reactions.ended(id) }
            if let pending, let end = reactions.read(outcome, pending) { pending.finish(end) }
            ended(outcome)
        }
        guard let id else { return }
        reactions.sent(id, finish: BoopDevice.finishes.contains(moment.name), atOnce: play == .now)
        if let thread = moment.who?.opens { reactions.sent(id, opens: thread, ttl: ttl, now: now) }
        if let invite = moment.invite { reactions.sent(id, inviting: invite, ttl: ttl, now: now) }
    }

    /// How long after its Moment a line's sound goes: a board that won't
    /// play the Moment (you put it face down) says so sooner.
    static let soundAfter: DispatchTimeInterval = .milliseconds(200)

    /// Sends `moment`, and then its sound: its `do`'s id, or nil when it
    /// can't go. `ended` runs once, with the id if there was one.
    @discardableResult
    private func send(_ moment: Moment, play: Wire.Play, ttl: Int, by sender: DeviceLink.Sender,
                      _ ended: @escaping (_ id: Int?, DeviceLink.Outcome) -> Void) -> Int? {
        let moment = calmed(moment), link = board().link
        let args = moment.args
        BoardMoment.report(moment.name, args, note: log)
        if let words = moment.answer { onWords?(words, moment.about) }
        var sent: Int?, unplayed = false
        lastKey += 1
        let key = lastKey
        if out.isEmpty || play == .now { startedAt = clock() }
        out.insert(Out(key: key, settlesMs: moment.settlesMs(clipMs())), at: play == .now ? 0 : out.count)
        busy(true)
        let id = link.do(moment.name, args: args, play: play, ttl: ttl, by: sender, now: clock()) { [weak self] outcome in
            switch outcome {
            case .ended(let end): unplayed = end.how == .skipped
            case .failed: unplayed = true
            }
            var outcome = outcome
            if let self, let i = out.firstIndex(where: { $0.key == key }) {
                if out[i].gaveWay, case .ended(var end) = outcome, end.how == .cut, end.why == "now" {
                    (end.how, end.why) = (.done, nil)
                    outcome = .ended(end)
                }
                out.remove(at: i)
                if i == 0 { startedAt = clock() }
                busy(!out.isEmpty)
            }
            ended(sent, outcome)
            self?.home.async { [weak self] in self?.next() }
        }
        sent = id
        if !link.connected {
            var args = args
            args["invite"] = nil  // its answer would be to a board's
            boardless?(Wire.do(id: 0, name: moment.name, play: play, ttl: ttl, args: args))
        }
        if case .line(let line, let sound?) = moment.voice, let sounds {
            home.asyncAfter(deadline: .now() + Self.soundAfter) { [weak self] in
                guard let self else { return }
                // A run with a folder for a speaker needs no board.
                guard !unplayed || sounds.folder != nil else { return log("full voice: the board didn't show \"\(line.words)\", so it isn't said") }
                Task.detached { await sounds.play(sound) }
            }
        }
        return id
    }

    /// On a call every Moment is small (`MomentRule.small`): played once,
    /// so nothing dances while your
    /// camera is on.
    func calmed(_ moment: Moment) -> Moment {
        guard onCall() else { return moment }
        var m = moment
        let once = { (loops: Int) in min(loops, MomentOutput.sizes[MomentRule.small].loops) }
        m.reflex?.loops = moment.reflex?.loops.map(once)
        m.thought?.loops = moment.thought?.loops.map(once)
        return m
    }
}
