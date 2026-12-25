import Foundation
import LinkKit

/// Boop's vocabulary on LinkKit (linkkit/SPEC.md is the
/// protocol under it): what Boop calls its device, the names it plays
/// beside the reactions' own (`Moment`), and what its `hello` and taps
/// mean to the app. The link itself, with its ids, `ended`s and transports,
/// is LinkKit's `DeviceLink`.
public enum BoopDevice {
    /// The `hello.app` of Boop's firmware.
    public static let app = "boop"
    /// Over Bluetooth the device advertises as `Boop-XXXX`.
    public static let blePrefix = "Boop"

    /// The name a board advertises for its `hello.id`: `b00p-54fe`
    /// advertises as `Boop-54FE`, the same two bytes of its address.
    public static func advertised(_ id: String) -> String? {
        id.firstIndex(of: "-").map { blePrefix + "-" + id[id.index(after: $0)...].uppercased() }
    }
    /// Push-to-talk's face after the Mac's Talk button, and its end when no
    /// reply is coming.
    public static let listening = "listening", stopListening = "stop_listening"
    /// When a Moment plays: push-to-talk's `listening` at once, cutting what
    /// plays, and so one that answers a touch, so a poke never goes
    /// unanswered behind a long one; but behind a finish or an invite in
    /// flight (`holdsTouch`) that waits its turn. The board's own instant
    /// answer to the touch plays before either. One the decisions had a part
    /// in waits its turn (`next`), as does one of the rules' own that holds
    /// up a sign or gold (a greeting, a level), worth reading. The rest
    /// plays only if nothing else does: a late reflex is worse than none.
    public static func play(_ moment: Moment, holdsTouch: Bool = false) -> Wire.Play {
        if moment.name == listening { return .now }
        return switch moment.reflex?.plays {
        case .atOnce: holdsTouch ? .next : .now
        case .inTurn: .next
        case nil: moment.sign != nil || moment.gold != nil ? .next : .ifFree
        }
    }
    /// Why the device drops the reactions waiting when push-to-talk starts:
    /// a reaction would end `listening`.
    public static let micOn = "mic_on"
    /// How long a brain reaction may wait in the device's queue: a
    /// late reaction is worse than none.
    public static let reactionTTL = 5000
    /// How long a finish may wait: it names its thread, and plays about 5 s,
    /// so three agents ending together each get theirs, in turn.
    public static let finishTTL = 15_000
    /// How long a finish plays at most: under 10 s with its words and the turn's
    /// name, then 5 s for a sign that comes after the name
    /// (`InviteTests.testAFinishPlaysInsideItsTime`).
    public static let finishPlaysMs = 14_800
    /// How long an invite may hold the device's queue once its Moment
    /// starts: the Moment, given as long as a finish plays, its pose's wait `ms`, and the payoff, the longer
    /// of its two endings (the board's `InviteShow::kPayoffMs`). A Moment
    /// queued meanwhile waits that long (`Reactions.ttl`).
    public static func inviteHoldsMs(_ ms: Int) -> Int { finishPlaysMs + ms + payoffMs }
    public static let payoffMs = 2400
    /// How long the answer to a touch may wait, behind a finish or an
    /// invite: your hand is answered at once, or by the body alone.
    public static let touchTTL = 1500
    /// How long the day's ring, a level or a medal may wait: it comes once,
    /// so it outlasts a few finishes ahead of it. The wire's longest.
    public static let goldTTL = 60_000
    /// How long `reaction` may wait in the device's queue.
    public static func ttl(_ reaction: Moment) -> Int {
        if reaction.gold != nil { return goldTTL }
        if reaction.reflex?.plays == .atOnce { return touchTTL }
        return finishes.contains(reaction.name) ? finishTTL : reactionTTL
    }
    /// The moments that are a turn's finish.
    public static let finishes: Set<String> = ["task_complete", "reply_ready"]
    /// How long a word of the work stream that comes forward may wait: it
    /// was news only just now.
    public static let callTTL = 1500

    /// The work stream's word that comes forward, as the board plays it.
    public static let call = "call"
    /// A `call`'s `args`: `word`, in the colour of lane `slot`, playing
    /// `style` (one the board's `render::CallStyle` knows).
    public static func call(_ word: String, style: String, slot: Int) -> JSONObject {
        ["a": .int(slot), "w": .string(word), "as": .string(style)]
    }

    /// The link to Boop's device over `transport`, or to none.
    public static func link(_ transport: Transport?, log: @escaping (String) -> Void = { _ in }) -> DeviceLink {
        DeviceLink(app: app, transport: transport, log: log)
    }

    /// The `do` id of the brain's finish a tap landed on, when the device
    /// says so (`data.on`): it only dipped the face, and
    /// the tap opens that thread.
    /// Whether a `tap` was BOOT (`src` `button`), not the screen.
    public static func button(tapped ev: DeviceEvent) -> Bool { ev.data["src"]?.string == "button" }

    /// What the touch's path would have made it, had it not landed where
    /// any touch is a tap: for the log, to read a real miss by.
    public static func was(tapped ev: DeviceEvent) -> String? { ev.data["was"]?.string }

    public static func finish(tapped ev: DeviceEvent) -> Int? {
        guard let on = ev.data["on"]?.int, (1...Wire.maxId).contains(on) else { return nil }
        return on
    }

    /// The number of the row a tap picked in the agents' drawer (`data.id`,
    /// a session's number there, as `list` sent it), or nil when it names
    /// none. A row's number fits 32 bits, as a request's does.
    public static func row(picked ev: DeviceEvent) -> Int? {
        guard let id = ev.data["id"]?.int, (1...Int(Int32.max)).contains(id) else { return nil }
        return id
    }

    /// The first row the board's drawer wants (`data.from`, the place in
    /// the list it has scrolled to), 0 when it names none.
    public static func rows(from ev: DeviceEvent) -> Int {
        guard let from = ev.data["from"]?.int, (0...999).contains(from) else { return 0 }
        return from
    }

    /// The number of the request a finger held on the needs-you screen
    /// dismisses (`data.attn`, the `attn.id` it showed as the touch began),
    /// or nil when the gesture names none. A request's number fits 32 bits.
    public static func request(held ev: DeviceEvent) -> Int? {
        guard let attn = ev.data["attn"]?.int, (1...Int(Int32.max)).contains(attn) else { return nil }
        return attn
    }
}

/// What Boop's device says of itself in its `hello`.
public struct DeviceInfo: Equatable, Sendable {
    /// `b00p-7f3a`: which Boop this body is.
    public var id: String
    public var fw: String
    /// The version of the voice file on its card, `none`
    /// with no card or none readable, or nil from firmware that doesn't say.
    public var voice: String?
    /// The character pack its firmware was built with, as `id version`
    /// (`boop 0.1.0`), or nil from firmware that doesn't say.
    public var pack: String?
    /// Why it last restarted, in a word (`power`, `watchdog`, `panic`…), or
    /// nil from firmware that doesn't say.
    public var reset: String?
    /// Which board it is (`amoled206`), or nil from firmware that doesn't
    /// say (`BoardFirmware.board(of:)` works it out).
    public var board: String?
    /// Whether it plays a skit's invite (`Moment.invite`) and says how it
    /// ended (`ev invite`): its `"invites":1`. The Mac sends none to a
    /// board that doesn't say so.
    public var invites: Bool
    /// Whether it also knows the newer asks: the nose, the arms up, a lift
    /// and an invite's `times` (its `"invites":2`). To an older board the
    /// Mac sends only the first three poses (`Actions.offered`).
    public var newAsks: Bool
    /// Older firmware treats every say as a reply to the mic, even a stale one.
    public var nudges = false
    public var repeatRing = false

    public init(id: String, fw: String, voice: String? = nil, pack: String? = nil, reset: String? = nil,
                board: String? = nil, invites: Bool = false, newAsks: Bool = false) {
        self.id = id
        self.fw = fw
        self.voice = voice
        self.pack = pack
        self.reset = reset
        self.board = board
        self.invites = invites
        self.newAsks = newAsks
    }

    /// Restarts that mean something went wrong on the board: a crash, a
    /// loop stuck past the watchdog, power sagging, or a reason it can't
    /// name. A power-up, the button, a flash over USB or a restart it asked
    /// for are ordinary.
    public static let troubledResets: Set<String> = ["panic", "watchdog", "brownout", "other"]

    public init(_ hello: Hello) {
        // `id version`.
        self.init(id: hello.id, fw: hello.fw, voice: hello.fields["voice"]?.string, pack: hello.fields["pack"]?.string,
                  reset: hello.fields["reset"]?.string, board: hello.fields["board"]?.string,
                  invites: (hello.fields["invites"]?.int ?? 0) >= 1, newAsks: (hello.fields["invites"]?.int ?? 0) >= 2)
        let version = hello.fields["nudge"]?.int ?? 0
        nudges = version >= 1
        repeatRing = version >= 2
    }

    /// Whether it plays the takes the app picks from: its card has the
    /// same pack as `Recording.all`, or it doesn't say.
    public var hasTheVoice: Bool { voice.map { $0 == Recording.voiceVersion } ?? true }

    /// The app's character pack, as `pack` names one.
    public static var appPack: String { "\(CharacterPack.active.id) \(CharacterPack.active.version)" }

    /// Whether its firmware was built with the app's character pack, or it
    /// doesn't say. With another, it still works: a mood it doesn't have
    /// draws its startup mood, and the voice has a check of its own.
    public var hasThePack: Bool { pack.map { $0 == Self.appPack } ?? true }

    /// Whether its firmware was built with the app's character, whatever
    /// its version, or it doesn't say: then it draws what the app's
    /// mirror of the board draws.
    public var hasTheCharacter: Bool { pack.map { $0.split(separator: " ").first.map(String.init) == CharacterPack.active.id } ?? true }

    /// What the log says when it says hello: who it is, and when its
    /// character pack or its card's voice isn't the app's.
    var logLines: [String] {
        ["device: \(id) firmware \(fw)" + (pack.map { " pack \($0)" } ?? "") + (voice.map { " voice \($0)" } ?? "")]
            + (reset.map { Self.troubledResets.contains($0) ? ["device: it restarted after a \($0)"] : [] } ?? [])
            + (hasThePack ? [] : ["device: its firmware is built with the \(pack!) character pack, the app runs "
                                  + "\(Self.appPack): some of its faces won't match the app's moods"])
            + (hasTheVoice ? [] : ["device: its card's voice is \(voice!), the app's \(Recording.voiceVersion): "
                                   + "Boop says nothing until they match"])
    }
}

/// `--link` values: `usb:<bridge socket>`, `ble` or `none`.
public enum LinkSetting: Equatable, Sendable {
    case usb(String)
    case bluetooth
    case none

    public init?(_ text: String) {
        if text.hasPrefix("usb:"), text.count > 4 {
            self = .usb(String(text.dropFirst(4)))
        } else if text == "ble" {
            self = .bluetooth
        } else if text == "none" {
            self = .none
        } else {
            return nil
        }
    }
}

extension DeviceLink.Sender {
    /// Who sent a message, for `debug.jsonl`'s `by` and boop.log: the
    /// core's rules (every `state`, the reactions, push-to-talk), or the
    /// brain's reactions.
    public static let rule: Self = "rule"
    public static let brain: Self = "brain"
}
