import AgentHooks
import Foundation
import MellowHarness
import LinkKit

/// What the core decided. The app hands each effect to the part that carries
/// it out: snapshots and the rules' reactions to the device link, what it
/// did by rule to the transcript, and a new day to the transcript's
/// pruning. The core can pick a recorded nudge for the front request.
/// It never synthesizes speech, writes files or talks to the device.
public enum CoreEffect: Equatable, Sendable {
    /// A new snapshot, sent because something on it changed.
    case state(BoardState)
    /// The session list changed but the snapshot didn't, as when a second
    /// idle session starts: only the popover and `debug.jsonl`'s `status`
    /// show it.
    case sessions
    /// What the rules did, as a `did`, or "needs you" as
    /// `needs_you_start` and `needs_you_end`, for the transcript:
    /// recorded after the event that caused it.
    case record(Event)
    /// Push-to-talk: turn the Mac's mic on or off, after `by`'s button.
    case listen(Bool, by: Core.Talker)
    /// A rule's reaction for the device, after the
    /// snapshot of the same input: a caption for why it woke, a nudge or
    /// push-to-talk's `stop_listening`, which play only
    /// if nothing is playing on the device (`if_free`) and which no brain
    /// waits on; or push-to-talk's `listening` after the app's mic button, which
    /// plays at once (`BoopDevice.play`).
    case reaction(Moment)
    /// A word of the work stream that comes forward (`WorkStream`): the
    /// `call` `do`'s `args`, sent to wait briefly in the device's queue.
    case call(JSONObject)
    /// Open a thread on the Mac, in the app it runs in: a tap while
    /// something needs you.
    case open(ThreadRef)
    /// Open what a result card links to: a web page, or a file shown in the
    /// Finder. A tap on the card.
    case openLink(String)
    /// One voice: a reminder of a request that waits on you, whose words
    /// the writer is woken for, with the recorded nudge as its fallback
    /// (`Core.Reminder`, `Core.reminded`). Nothing is recorded until one
    /// of them plays.
    case remind(Core.Reminder)

    /// The effect on one line, for replays and debug mode.
    public var summary: String {
        switch self {
        case .state(let s): "state " + s.jsonLine
        case .sessions: "sessions"
        case .record(let e): "record " + e.summary
        case .listen(let on, let by): "listen \(on ? "on" : "off") (\(by.rawValue))"
        case .reaction(let m): "do " + JSONObject([("name", .string(m.name)), ("args", .object(m.args))]).json
        case .call(let args): "do " + JSONObject([("name", .string(WorkStream.action)), ("args", .object(args))]).json
        case .open(let t): "open \(t.agent) \(t.session)"
        case .openLink: "open a card's link"
        case .remind(let r): "remind \(r.request), round \(r.nth), to the writer"
        }
    }
}
