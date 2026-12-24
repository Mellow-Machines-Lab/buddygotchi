import Foundation
import LinkKit
import MellowHarness

/// The one place that plays a Moment: it sends it to the board, and its
/// sound with it. A recorded line needs nothing more, since the board says
/// it from its card. A written line comes in order: get its sound
/// (`voice`), wait until the board is free, send the Moment, then its
/// sound. With no Moment there is no sound. All on `home`.
///
/// | What goes wrong | What you get |
/// | --- | --- |
/// | The sound takes longer than `LiveSpeaker.deadline` | The sign, with no voice |
/// | No speech key, or no credits left | The nearest recording, and the sign |
/// | The board is away | Nothing, and the row says so |
final class MomentPlayer: @unchecked Sendable {
    /// What came of asking for a line's sound.
    enum Voiced: Equatable {
        case answered(LiveSpeaker.Answer)
        /// No board to say it on: the service wasn't asked.
        case away
    }

    private let home: DispatchQueue
    private let clock: () -> Int64
    private let log: (String) -> Void
    /// The board now: another one may take its place.
    private let board: () -> (link: DeviceLink, reactions: Reactions)
    /// Whether you're on a call, when every Moment is small.
    private let onCall: () -> Bool
    private let volume: () -> Int
    /// The board became busy, or free.
    private let busy: (Bool) -> Void
    /// What makes a line's sound, and what plays it; none where this
    /// launch makes no speech.
    var speaker: LiveSpeaker?
    var sounds: SoundPlayer?

    /// How many Moments are out on the board and not yet ended. A word of
    /// the work stream isn't one: it covers nothing.
    private(set) var open = 0
    /// The lines whose sound is ready, waiting for the board: the first
    /// goes as it's free, or once its time is up.
    private var waiting: [(until: Int64, go: () -> Void)] = []

    init(home: DispatchQueue, clock: @escaping () -> Int64, log: @escaping (String) -> Void,
         board: @escaping () -> (link: DeviceLink, reactions: Reactions), onCall: @escaping () -> Bool, volume: @escaping () -> Int,
         busy: @escaping (Bool) -> Void) {
        self.home = home
        self.clock = clock
        self.log = log
        self.board = board
        self.onCall = onCall
        self.volume = volume
        self.busy = busy
    }

    // MARK: - A written line's voice

    /// Whether a Moment sent now has nowhere to play.
    var away: Bool { sounds?.folder == nil && !board().link.connected }

    /// Whether a line may start now: nothing plays on the board, or what
    /// plays is an invite, which holds its pose for you in silence.
    private var free: Bool { open == 0 || board().reactions.invite != nil }

    /// Gets the sound of `line` and hands it over once the board is free,
    /// or at `until`. `over`: the line belongs to what the board shows now
    /// (a palm held up, a request that waits), so it waits for nothing.
    func voice(_ line: SpokenLine, over: Bool, until: Int64, _ done: @escaping (Voiced) -> Void) {
        guard !away else { return done(.away) }
        guard let speaker else { return done(.answered(.refused)) }
        let home = home, done = Handed(run: done)
        Task.detached { [weak self] in
            let answer = await speaker.sound(line)
            home.async {
                guard let self else { return }
                if over { return done.run(.answered(answer)) }
                self.waiting.append((until, { done.run(.answered(answer)) }))
                self.next()
            }
        }
    }

    /// Carries the callback, which only `home` runs, through the task.
    private struct Handed: @unchecked Sendable { let run: (Voiced) -> Void }

    /// Hands over the lines that may go: one as the board is free, which it
    /// then isn't, and every one whose time is up.
    private func next() {
        while let first = waiting.first, free || first.until <= clock() { waiting.removeFirst().go() }
    }

    /// Once a second, for a line whose time is up.
    func tick() { next() }

    // MARK: - Playing

    /// A rule's reaction: sent at once, after the
    /// `state` of the same input. It plays only if nothing plays on the
    /// device, or what plays is resting (`if_free`): a brain reaction's
    /// `say` playing would be cut, and a late rule reaction is worse than none, so the device
    /// skips it then. One holding up a sign waits its turn instead
    /// (`BoopDevice.play`), past an invite in flight too (`Reactions.ttl`).
    /// A waiting request admits only its own ring or voice. The board
    /// checks the ID again. Push-to-talk's `listening` plays at
    /// once (`BoopDevice.play`), and drops the reactions waiting there.
    func play(rule moment: Moment, _ ended: @escaping (DeviceLink.Outcome) -> Void = { _ in }) {
        let ttl = board().reactions.ttl(BoopDevice.reactionTTL, now: clock(), most: moment.waitsMs)
        send(moment, play: BoopDevice.play(moment), ttl: ttl, by: .rule) { _, outcome in ended(outcome) }
    }

    /// A reaction from the brain, sent at once to wait in the device's
    /// queue (`next`, for up to its `BoopDevice.ttl`, or past an invite in
    /// flight: `Reactions.ttl`), or to play at once when it answers a
    /// touch and no finish or invite is in flight
    /// (`BoopDevice.play(brain:finishing:)`), and its handle, ended once it's
    /// known how it went (read Boop's way by `Reactions`): at once when it
    /// can't be sent.
    func play(brain moment: Moment, _ pending: Pending) {
        let now = clock(), reactions = board().reactions, ttl = reactions.ttl(BoopDevice.ttl(moment), now: now)
        let id = send(moment, play: BoopDevice.play(brain: moment, finishing: reactions.holdsTouch), ttl: ttl, by: .brain) { id, outcome in
            if let id { reactions.ended(id) }
            if let end = reactions.read(outcome, pending) { pending.finish(end) }
        }
        guard let id else { return }
        if moment.behindFinish || BoopDevice.finishes.contains(moment.name) { reactions.sent(finishing: id) }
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
        BoardMoment.report(moment, note: log)
        var sent: Int?, unplayed = false
        open += 1
        busy(true)
        let id = link.do(moment.name, args: moment.args, play: play, ttl: ttl, by: sender, now: clock()) { [weak self] outcome in
            switch outcome {
            case .ended(let end): unplayed = end.how == .skipped
            case .failed: unplayed = true
            }
            if let self {
                open = max(0, open - 1)
                busy(open > 0)
            }
            ended(sent, outcome)
            self?.home.async { [weak self] in self?.next() }
        }
        sent = id
        if case .line(let line, let sound?) = moment.voice, let sounds {
            home.asyncAfter(deadline: .now() + Self.soundAfter) { [weak self] in
                guard let self else { return }
                // A run with a folder for a speaker needs no board.
                guard !unplayed || sounds.folder != nil else { return log("full voice: the board didn't show \"\(line.words)\", so it isn't said") }
                let volume = volume()
                Task.detached { await sounds.play(sound, volume: volume) }
            }
        }
        return id
    }

    /// On a call every Moment is small (`MomentRule.small`): played once,
    /// and a finish not sized by its turn, so nothing dances while your
    /// camera is on.
    func calmed(_ moment: Moment) -> Moment {
        guard onCall() else { return moment }
        var m = moment
        if let loops = m.loops { m.loops = min(loops, MomentOutput.sizes[MomentRule.small].loops) }
        if m.turn != nil { m.turn = 0 }
        return m
    }
}
