import Foundation
import MellowHarness

/// What no answer may break, whoever decided: when a Moment may not play,
/// when it says nothing, and what a finish never holds up.
extension MomentOutput {
    /// Why nothing may play now, or nil. A reply to what you said shows
    /// over needs you; nothing else does.
    func stopped(_ about: Event?) -> String? { (Self.isTalk(about) ? replyBlocked ?? blocked : blocked)() }

    /// Whether Boop keeps its voice to itself: you're on a call, or the
    /// Mac's volume is at 0.
    var holdsVoice: Bool { inviting?.onCall() == true || macQuiet() }

    /// Whether it says nothing at a Moment about this, this big, with this
    /// move: on Quiet, nothing at a small moment, a touch or a finish.
    func silent(_ about: Event?, _ size: Size, move: String?) -> Bool {
        talk() == .quiet && (size.name == "small" || move != nil || about.flatMap(Touch.init) != nil)
    }

    /// Whether a moment is about the work stream: a check failing or
    /// fixed, or a push.
    static func workStream(_ about: Event, slot: RulesDecision.Slot?) -> Bool {
        slot.map { [.checkFailed, .checkFailing, .checkFixed, .failing].contains($0) } == true || pushed(about)
    }

    /// Whether another agent's news plays whole, as the front agent's
    /// would, on the sign that names it (`Feelings.Speaking.takesStage`).
    func playsWhole(_ about: Event, facts: [String: JSONValue]) -> Bool {
        Feelings.Speaking.takesStage(about, facts: facts, name: pack.name)
    }

    /// Another agent's news, while the screen follows the front agent: nothing
    /// of its work stream (a check, a fix, a push), and a routine finish small
    /// and named, so the top line stays the front agent's: a nod for a win,
    /// a wince for a failure, a tilt for a question, no words, trophy or
    /// invite, and whose it was in the row or on the board's sign, or
    /// nothing at all, as the pack says (`Manners`). `plays` false for
    /// anything else, which plays as ever.
    func otherAgents(_ about: Event, key: Int?, facts: [String: JSONValue], face: String, mood lasting: String?) -> (plays: Bool, result: OutputResult?) {
        guard let finish = MomentRule.finish(facts), finish != .stopped, let named = who(about) else { return (true, nil) }
        let way = manners.way(.card, MomentRule.finishTags(facts) + ["other"], mood: lasting)
        if way == "nothing" { return (false, nil) }
        let (outcome, move, did): (Moment.Outcome?, String, String) = switch finish {
        case .success: (.success, "nod", "nodding at")
        case .failure: (.failure, "wince", "wincing at")
        default: (nil, MomentRule.asks(facts) ? "tilt" : "nod", MomentRule.asks(facts) ? "tilting its head at the question in" : "nodding at")
        }
        let mood = finish == .failure ? Self.wince : face
        var reflex = Moment.Reflex(who: named, outcome: outcome, loops: 1, move: move)
        reflex.plays = .inTurn
        reflex.inRow = way == "row"
        if finish == .success, let (source, xp) = earned(about), source == .turns { reflex.xp = xp }
        let pending = Pending()
        queue(Moment(about: key, reflex: reflex, thought: .init(face: mood, voice: .nothing)), pending)
        return (false, .started("\(pack.name) had \(Self.article(mood)) \(mood.replacingOccurrences(of: "_", with: " ")) moment (small), "
                                    + "\(did) \(named.thread)'s finish.",
                                pending, facts: ["takes": .array([]), "other_agent": .string(named.thread)]))
    }

    /// A finish that names no thread, a chat turn's or a question back, is
    /// its move alone, with nothing held up. One that names its thread
    /// holds up that name, and nothing of the brain's.
    func limitSign(_ d: inout Draft) {
        if MomentRule.finish(d.m.facts) != nil, !MomentRule.namesTurn(d.m.facts), d.notice == nil, d.ruled == nil, !d.talk {
            d.reflex.who = nil
            d.thought.sign = nil
        }
        if d.reaction.who != nil { d.thought.sign = nil }
        // Cut off, its sign says who and why, in the pack's words, and no
        // writer's stand in for them.
        if d.ruled == nil, !d.talk, let error = MomentRule.cutOff(d.m.facts), let agent = d.about?.agent,
           let says = aside(Asides.cutOff, slot: .chat, facts: [Asides.errorFact: .string(error)], work: agent.shortName, calendar: [], mood: moodNow(d.log), swears: false) {
            (d.reflex.sign, d.reflex.low, d.thought.sign, d.sign, d.earnedSign) = (says, true, nil, says, says)
        }
    }
}
