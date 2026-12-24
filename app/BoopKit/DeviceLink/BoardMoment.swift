import Foundation
import LinkKit
import MellowHarness

/// The strict shape of a Moment's message to the board: the `args` of its
/// `do` (`Moment.args` writes them). The board reads each field by its name
/// and takes a misspelled one for a missing one, so every message is checked
/// here as it goes out. `example` has every field; `board-messages.jsonl`,
/// which this app's tests and the firmware's both read, has real ones.
///
/// A field added here needs the board's code to read it
/// (`Device::parse`, firmware/src/app/device.cpp): the firmware's test fails
/// until it does.
struct BoardMoment: CheckedShape, Equatable {
    /// The face, one of the pack's; none for the mood on the screen.
    var mood: String?
    /// How many times its design plays.
    var loops: Int?
    /// What it holds up; `low` in the lane under a clear face.
    var sign: String?
    var low: Bool?
    /// A celebration's words in gold, and what's before them.
    var gold: String?
    var mark: Mark?
    /// The XP it earned.
    var xp: Int?
    /// Why it plays, for the lane.
    var reason: String?
    /// The recorded take it says, and a second after it; `{}` says nothing.
    var say: Say?
    /// The clip that answers your words, or one of the pack's.
    var reply: String?
    var clip: String?
    /// The board's screen that shows the rest of an answer.
    var show: Screen?
    /// The first moment of your day.
    var greeting: Bool?
    /// Whose finished turn it is, how the turn ended, how long it was (0 to
    /// 3) and the design wanted.
    var who: Who?
    var outcome: Outcome?
    var turn: Int?
    var variant: Int?
    /// The touch it asks of you.
    var invite: Invite?
    /// The request a nudge is about, and whether it only rings.
    var attn: Int?
    var ring: Bool?

    enum Outcome: String, Codable { case success, failure }
    enum Mark: String, Codable { case ring, gold, silver, bronze }
    enum Screen: String, Codable { case drawer }

    struct Say: Codable, Equatable { var take: String?, then: String? }
    struct Who: Codable, Equatable { var agent: String, thread: String }
    struct Invite: Codable, Equatable {
        var skit: String
        var pose: Skit.Invite.Pose, touch: Skit.Invite.Touch, payoff: Skit.Invite.Payoff
        var label: String?
        var ms: Int
        var times: Int?, xp: Int?
        var say: String?
    }

    static let example = BoardMoment(
        mood: "excited", loops: 3, sign: "shop is done!", low: true, gold: "level 13!", mark: .ring, xp: 5, reason: "30 min of work",
        say: Say(take: "word.success.done__happy", then: "word.talk-yes.yes__happy"), reply: "thanks", clip: "bow", show: .drawer,
        greeting: true, who: Who(agent: "claude", thread: "shop"), outcome: .success, turn: 2, variant: 1,
        invite: Invite(skit: "win", pose: .palm, touch: .tap, payoff: .highfive, label: "high five!", ms: 6000, times: 2, xp: 3,
                       say: "word.talk-yes.yes__happy"),
        attn: 12, ring: true)

    func check() throws {
        try Self.hold("loops", loops, 1...Moment.maxLoops)
        try Self.hold("turn", turn, 0...Tags.tiers.count)
        try Self.hold("variant", variant, 1...255)
        try Self.hold("xp", xp, 0...999)
        try Self.hold("attn", attn, 1...Int(Int32.max))
        try Self.hold("invite.ms", invite?.ms, Moment.Invite.waits)
        try Self.hold("invite.times", invite?.times, 1...3)
        try Self.hold("invite.xp", invite?.xp, 0...999)
        if say?.then != nil, say?.take == nil { throw ShapeProblem("say.then: needs a take before it") }
        if mark != nil, gold == nil { throw ShapeProblem("mark: needs gold, the words it goes before") }
        if ring == true, attn == nil { throw ShapeProblem("ring: needs attn, the request it's for") }
    }

    private static func hold(_ field: String, _ value: Int?, _ range: ClosedRange<Int>) throws {
        guard let value, !range.contains(value) else { return }
        throw ShapeProblem("\(field): must be \(range.lowerBound) to \(range.upperBound)")
    }

    // MARK: Checking what goes out

    /// What's wrong with a Moment's `args`, or nil for ones that fit.
    static func problem(_ args: JSONObject) -> String? {
        do {
            _ = try read(args.fields.reduce(into: [:]) { $0[$1.key] = JSONValue($1.value) })
            return nil
        } catch {
            return "\(error)"
        }
    }

    /// Where a message that doesn't fit is told of in the tests, which fail
    /// on one; the app only notes it, and sends it as before.
    nonisolated(unsafe) static var onProblem: ((String) -> Void)?

    /// Checks a Moment as it's sent.
    static func report(_ moment: Moment, note: (String) -> Void) {
        guard let problem = problem(moment.args) else { return }
        note("board: a message doesn't fit its shape: \(moment.name).\(problem)")
        onProblem?("\(moment.name).\(problem)")
    }
}

extension JSONValue {
    /// The link's JSON as the harness's.
    init(_ json: JSON) {
        switch json {
        case .null: self = .null
        case .bool(let b): self = .bool(b)
        case .int(let n): self = .int(Int64(n))
        case .double(let d): self = .double(d)
        case .string(let s): self = .string(s)
        case .array(let items): self = .array(items.map(JSONValue.init))
        case .object(let o): self = .object(o.fields.reduce(into: [:]) { $0[$1.key] = JSONValue($1.value) })
        }
    }
}
