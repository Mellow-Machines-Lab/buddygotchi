import Foundation
import MellowHarness

/// What you do to the board with a finger or a hand, which it answers at
/// once: eight touches. A poke is the `poke` event; the rest are the
/// `gesture` event, by its `specific_type`. The board finds more kinds than
/// these and plays each its own way; the Mac reads them as the eight
/// (`read`) and keeps the board's name beside (`Way`), whose own table
/// says what sets that way apart.
/// One table for each touch: whether it's care, the line the
/// brain reads and the narration.
public enum Touch: String, CaseIterable, Sendable {
    case poke, stroke, hold, shake, thump, pickup, swipe, facedown

    /// A touch done in a way the board has its own name for. Its table, below,
    /// has its words; the rules give a tickle and a ruffle a row of their own.
    public enum Way: String, Codable, Sendable { case nose, tickle, ruffle }

    /// The touch the board's gesture `wire` is (`ev gesture`'s `did`,
    /// render::Gesture's names and the app's `lean`, `swipe` and
    /// `facedown`), and whether it's that touch ending; nil for none.
    ///
    /// | The board says | The touch |
    /// | --- | --- |
    /// | `stroke`, `ruffle` (a stroke the wrong way) | stroke |
    /// | `lean` (a finger kept still) | hold |
    /// | `nose`, `tickle` (a poke with a place) | poke |
    /// | `dizzy` | shake |
    /// | `startle` (a thump on the desk, no rough handling) | thump |
    /// | `pickup`; `putdown` | pick-up; its end |
    /// | `swipe` | swipe |
    /// | `facedown`; `peekaboo` | face down; its end |
    ///
    /// A touch's own name reads as itself (the evals and demos say `hold`
    /// and `shake`).
    public static func read(_ wire: String) -> (touch: Touch, ended: Bool)? {
        switch wire {
        case "ruffle": (.stroke, false)
        case "lean": (.hold, false)
        case "nose", "tickle": (.poke, false)
        case "dizzy": (.shake, false)
        case "startle": (.thump, false)
        case "putdown": (.pickup, true)
        case "peekaboo": (.facedown, true)
        default: Touch(rawValue: wire).map { ($0, false) }
        }
    }

    /// The touch `e` is, or nil for an event that isn't one: a touch's end
    /// (a put-down, turned back up) is none.
    public init?(_ e: Event) {
        switch e.type {
        case .poke?: self = .poke
        case .gesture? where e.phase == nil: self.init(rawValue: e.specificType)
        default: return nil
        }
    }

    /// The touch that answered an invite (an `invite` event that ended
    /// `answered` or `late`): its tap a poke, its stroke a stroke; nil for
    /// any other event. It does what that touch does, once: its care XP
    /// (`Growth.source`), a stroke's soothing, you showing
    /// up and a touch in the daily counts. It's no `poke` or `gesture`
    /// event, so it plays nothing more and wakes no pass.
    public static func answering(_ e: Event) -> Touch? {
        guard e.type == .invite, Moment.Invite.End(rawValue: e.specificType)?.isYours == true else { return nil }
        return Skit.Invite.Touch(rawValue: e["touch"]?.string ?? "")?.touch
    }

    /// Care: the person touching the buddy itself. Never the drawer's
    /// swipe, turning it over or a thump on the desk.
    public var isCare: Bool {
        switch self {
        case .poke, .stroke, .hold, .pickup, .shake: true
        case .thump, .swipe, .facedown: false
        }
    }

    /// Rough handling: a shake. Still your touch, so it's company, but it
    /// earns no XP (`Growth.xp`).
    public var isRough: Bool { self == .shake }

    /// A gentle touch, which takes a levelled mood a level down
    /// (`MoodOutput.soothed`): a stroke, a swipe, a finger at rest.
    public var soothes: Bool { self == .stroke || self == .swipe || self == .hold }

    /// The brain's line for it, which the board already answered; a poke's
    /// and a shake's are their own, by the run (`EventLine.poke`, `shake`).
    public func line(name: String = CharacterPack.active.name) -> String? {
        switch self {
        case .poke, .shake: nil
        case .stroke: "You stroked \(name)."
        case .hold: "You held a finger still on \(name), and it leaned into it."
        case .swipe: "You swiped \(name), a quick stroke."
        case .thump: "Something thumped the desk by \(name)."
        case .pickup: "You picked \(name) up."
        case .facedown: "You turned \(name) face down."
        }
    }

    /// The narration's cause and the board's caption, `{name}` where the
    /// buddy's name goes (`Narration.fit`), or none where the screen says it
    /// already; nil for a poke, whose narration counts the run
    /// (`Narration.of`). The board says its own words as it plays a touch,
    /// before the Mac has heard of it (firmware's `app/touch_reason.h`): a
    /// test holds these to the board's for the touches it names the same way.
    public var narration: (cause: String, fact: String?)? {
        switch self {
        case .stroke: ("You stroked it.", "you stroked {name}")
        case .hold: ("You held a finger on it.", "you held {name}")
        case .shake: ("You shook it.", "you shook {name}")
        case .thump: ("Something thumped the desk.", "a thump nearby")
        case .pickup: ("You picked it up.", "you picked {name} up")
        case .facedown: ("You turned it face down.", "you turned {name} over")
        case .swipe: ("You swiped it.", nil)
        case .poke: nil
        }
    }
}

extension Touch {
    /// What the person did in the touch `e`, by its line's `facts`, as the
    /// writer is told it.
    public static func told(_ e: Event, facts: [String: JSONValue], name: String) -> String? {
        if let way = Way(e) { return way.told(name: name, again: (facts[Way.ticklesFact]?.int ?? facts["in_a_row"]?.int ?? 1) > 1) }
        return Touch(e).map { touch in
            switch touch {
            case .poke: (facts["in_a_row"]?.int ?? 1) > 1 ? "the person keeps poking \(name)" : "the person poked \(name), once, to say hi"
            case .stroke, .hold: "the person is stroking \(name)"
            case .shake: "the person is shaking \(name)"
            case .thump: "something thumped the desk by \(name)"
            case .pickup: "the person just picked \(name) up"
            case .swipe: "the person swiped across \(name)"
            case .facedown: "the person turned \(name) face down"
            }
        }
    }
}

extension Touch.Way {
    /// The way `e` was done, or nil for a plain touch and any other event.
    public init?(_ e: Event) {
        guard Touch(e) != nil, let way = e["way"]?.string else { return nil }
        self.init(rawValue: way)
    }

    /// How many tickles came in a row, in a tickle's line's facts. They are
    /// no pokes in a row: those wear on it.
    static let ticklesFact = "tickles"

    /// The brain's line for it, in place of its touch's.
    public func line(name: String) -> String {
        switch self {
        case .nose: "You booped \(name) on the nose"
        case .tickle: "You tickled \(name)"
        case .ruffle: "You stroked \(name) the wrong way, and it bristled"
        }
    }

    /// What the person did, as the writer is told it.
    func told(name: String, again: Bool) -> String {
        switch self {
        case .nose: again ? "the person keeps booping \(name) on the nose" : "the person booped \(name) on the nose, once, to say hi"
        case .tickle: again ? "the person keeps tickling \(name), and it can't stop laughing" : "the person is tickling \(name)"
        case .ruffle: "the person ruffled \(name), a stroke the wrong way, to tease it"
        }
    }

    /// Its own cause and caption, in the board's words, in place of its touch's.
    public var narration: (cause: String, fact: String) {
        switch self {
        case .nose: ("You booped its nose.", "you booped {name}")
        case .tickle: ("You tickled it.", "you tickled {name}")
        case .ruffle: ("You stroked it the wrong way.", "you ruffled {name}")
        }
    }
}
