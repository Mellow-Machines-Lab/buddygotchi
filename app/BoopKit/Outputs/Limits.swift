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

    /// Whether it says nothing at a Moment this big, with this move: on
    /// Quiet, nothing at a small moment or a finish.
    func silent(_ size: Size, move: String?) -> Bool {
        talk() == .quiet && (size.name == "small" || move != nil)
    }

    /// Whether a moment is about the work stream: a check failing or
    /// fixed, or a push.
    static func workStream(_ about: Event, slot: RulesDecision.Slot?) -> Bool {
        slot.map { [.checkFailed, .checkFailing, .checkFixed, .failing].contains($0) } == true || pushed(about)
    }

    /// Whether another agent's finish plays whole, as the front agent's
    /// would, on the sign that names it: one the speaking head finds
    /// important (`Feelings.Speaking.kind`), and the one held back while an
    /// agent needed you, which plays once that clears.
    func playsWhole(_ about: Event, facts: [String: JSONValue]) -> Bool {
        facts[TranscriptView.missedFact] == true || Feelings.Speaking.kind(about, facts: facts, name: pack.name) == .always
    }

    /// Another agent's news, while the screen follows the front agent: nothing
    /// of its work stream (a check, a fix, a push), and a routine finish small
    /// and named, so the top line stays the front agent's: a nod for a win,
    /// a wince for a failure, no words, trophy or invite, and what it
    /// earned in the row or on the board's sign, as the pack says
    /// (`Manners`). Nil for anything else, which plays as ever.
    func otherAgents(_ about: Event, key: Int?, facts: [String: JSONValue], face: String, mood lasting: String?) -> OutputResult? {
        guard MomentRule.namesTurn(facts), let finish = MomentRule.finish(facts), finish == .success || finish == .failure,
              let named = who(about) else { return nil }
        let won = finish == .success
        let mood = won ? face : Self.wince
        var reflex = Moment.Reflex(who: named, outcome: won ? .success : .failure, loops: 1, move: won ? "nod" : "wince")
        reflex.plays = .inTurn
        reflex.inRow = manners.way(.card, MomentRule.finishTags(facts) + ["other"], mood: lasting) == "row"
        if won, let (source, xp) = earned(about), source == .turns { reflex.xp = xp }
        let pending = Pending()
        queue(Moment(about: key, reflex: reflex, thought: .init(face: mood, voice: .nothing)), pending)
        let did = "\(pack.name) had \(Self.article(mood)) \(mood.replacingOccurrences(of: "_", with: " ")) moment (small), "
            + (won ? "nodding at" : "wincing at") + " \(named.thread)'s finish."
        return .started(did, pending, facts: ["takes": .array([]), "other_agent": .string(named.thread)])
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
        // Signed out, its sign says who, in the pack's words, and no
        // writer's stand in for them.
        if d.ruled == nil, !d.talk, MomentRule.signedOut(d.m.facts), let agent = d.about?.agent,
           let says = aside(Asides.signedOut, slot: .chat, facts: [:], work: agent.shortName, calendar: [], mood: moodNow(d.log), swears: false) {
            (d.reflex.sign, d.reflex.low, d.thought.sign, d.sign, d.earnedSign) = (says, true, nil, says, says)
        }
    }
}
