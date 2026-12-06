import Foundation
import MellowHarness

/// What Boop may ask of you at a decision point: the few things it does
/// that need you, each an invite (a pose, the one touch it asks for, the
/// payoff). A decision point is a moment where the rules allow an ask at
/// all: a skit that has an invite, or a musing in a quiet stretch, with
/// the day's asks not spent and nothing in the way (`MomentOutput.invite`).
/// There, one question is asked: which action, or none. The rules answer
/// it by the table here, with no key; Jev, in its seat, may pick another
/// of the same options, or none. Everything else about a Moment stays the
/// rules'.
public enum Actions {
    /// The question's key, a seat of Jev's (`SeatedBrain.seats`).
    public static let questionKey = "react.action"
    /// The answer that asks nothing.
    public static let none = "none"

    /// One action: its name as an option, the invite it asks, and what it
    /// is, for the brain.
    public struct Action: Equatable, Sendable {
        public let id: String
        public let invite: Skit.Invite
        public let what: String
    }

    public static let highFive = Action(id: "high five", invite: Skit.Invite(pose: .palm, touch: .tap, payoff: .highfive),
                                        what: "NOW is a turn that finished well, or a fix: it holds a palm up to the glass for your tap, to share the win with you. "
                                            + "The ask for a win.")
    public static let pet = Action(id: "pet", invite: Skit.Invite(pose: .lean, touch: .stroke, payoff: .purr),
                                   what: "It leans its cheek on the glass for a stroke: it wants you close, or some comfort. For a quiet stretch, "
                                       + "your coming back, or a low moment; not the ask for a win.")
    public static let back = Action(id: "back turned", invite: Skit.Invite(pose: .back, touch: .stroke, payoff: .sigh),
                                    what: "It turns its back on you, sulking, and peeks over its shoulder. A stroke brings it round; "
                                        + "left alone it comes round by the next finished turn: it's upset, or cross.")

    public static let nose = Action(id: "nose", invite: Skit.Invite(pose: .nose, touch: .tap, payoff: .giggle),
                                    what: "It presses its nose to the glass for a tap, and giggles: MOOD is bright and it feels playful, "
                                        + "at a good moment or a quiet one.")
    public static let pickUp = Action(id: "pick me up", invite: Skit.Invite(pose: .up, touch: .lift, payoff: .wiggle),
                                      what: "It holds both arms up to be lifted off the desk: it missed you, or the day has been long and quiet. "
                                          + "The biggest ask: only when the person is free.")
    public static let grumpy = Action(id: "grumpy", invite: Skit.Invite(pose: .back, touch: .stroke, payoff: .sigh, times: 2),
                                      what: "It turns its back and stays grumpy: it shrugs the first stroke off, and only a second brings it round. "
                                          + "It's cross, and it wants you to mean it.")

    public static let all = [highFive, pet, back, nose, pickUp, grumpy]
    /// Those only a board that knows the newer asks plays (`DeviceInfo.newAsks`).
    static let newer: Set<String> = [nose.id, pickUp.id, grumpy.id]

    static let bright: Set<String> = ["happy", "proud"]
    static let cross = "cross", sad = "sad", lonely = "lonely"

    /// The actions offered at `skit` in `mood`, the rules' pick first; none
    /// for a skit with no invite. By the invite the pack gives the skit:
    ///
    /// | The pack's invite | Any other mood | Happy, proud | Sad | Lonely | Cross |
    /// | --- | --- | --- | --- | --- | --- |
    /// | The palm (a win, a fix) | high five, pet, nose | high five, nose, pet | pet, high five | pet, high five | high five, pet, grumpy |
    /// | The back (a failure) | back turned, pet | the same | the same | the same | grumpy, pet |
    /// | The lean (you back, a quiet stretch) | pet, nose, pick me up | nose, pet, pick me up | pet, pick me up | pick me up, pet | grumpy, pet |
    ///
    /// A board that doesn't know the newer asks (`newAsks` false) is
    /// offered none of them: the grumpy back is the back turned there.
    ///
    /// With a pet wished for today and not yet given (`petWish`), the pet
    /// is the ask: first wherever it's offered, but at the palm, where a
    /// win stays a high five.
    public static func offered(at skit: Skit, mood: String, newAsks: Bool = true, petWish: Bool = false) -> [Action] {
        guard let own = skit.invite else { return [] }
        var all: [Action]
        switch (own.pose, mood) {
        case (.palm, cross): all = [highFive, pet, grumpy]
        case (.palm, sad), (.palm, lonely): all = [pet, highFive]
        case (.palm, _): all = bright.contains(mood) ? [highFive, nose, pet] : [highFive, pet, nose]
        case (.back, cross), (.lean, cross): all = [grumpy, pet]
        case (.back, _): all = [back, pet]
        case (.lean, sad): all = [pet, pickUp]
        case (.lean, lonely): all = [pickUp, pet]
        case (.lean, _): all = bright.contains(mood) ? [nose, pet, pickUp] : [pet, nose, pickUp]
        // A pack's skit that asks a newer pose itself: that one, or a pet.
        case (.nose, _): all = [nose, pet]
        case (.up, _): all = [pickUp, pet]
        }
        if petWish, own.pose != .palm, let at = all.firstIndex(of: pet) { all.insert(all.remove(at: at), at: 0) }
        if newAsks { return all }
        return all.compactMap { $0 == grumpy ? back : newer.contains($0.id) ? nil : $0 }
    }

    /// The question at `skit` in `mood`, for `name`, or nil with nothing
    /// to offer.
    ///
    /// `busy`, the person is in the middle of work (`Actions.busy`): none
    /// comes first, so the rules ask nothing then, as Jev is told to.
    public static func question(at skit: Skit, mood: String, newAsks: Bool = true, petWish: Bool = false, busy: Bool = false,
                                name: String) -> Question? {
        let actions = offered(at: skit, mood: mood, newAsks: newAsks, petWish: petWish)
        // The wish is the same ask, not a second one: the pet's option says so.
        let wished = " \(name) wished for a pet today and hasn't had it: the ask to make now."
        func option(_ a: Action) -> Option { Option(a.id, a.what + (petWish && a == pet && skit.invite?.pose != .palm ? wished : "")) }

        guard !actions.isEmpty else { return nil }
        return Question(key: questionKey,
                        text: "Does \(name) ask you for a touch now, and how? It asks with its body and waits; you may answer or not. "
                            + "A few asks a day are right: ask when this moment is worth one and the person looks free for it.",
                        about: "NOW, CONTEXT and HISTORY", judgeBy: "MOOD and PERSONALITY, then whether the person is busy",
                        options: (busy ? [] : actions.map(option)) + [Option(none, "It asks nothing: CONTEXT says other agents are still working or the person sent a prompt "
                                          + "in the last few minutes, so they are in the middle of work; or CONTEXT's Asks row says "
                                          + "the last asks went unanswered. Not when the person is free and this moment is worth one.")]
                            + (busy ? actions.map(option) : []))
    }

    /// What `answers` picked at `skit` in `mood`: the action named, if
    /// it's offered there; nil for `none`. With no answer, or one not
    /// offered, the rules' pick, the first offered.
    public static func picked(_ answers: Answers, at skit: Skit, mood: String, newAsks: Bool = true, petWish: Bool = false,
                              busy: Bool = false) -> Action? {
        let actions = offered(at: skit, mood: mood, newAsks: newAsks, petWish: petWish)
        guard let choice = answers[questionKey]?.choice else { return busy ? nil : actions.first }
        if choice == none { return nil }
        return actions.first { $0.id == choice } ?? actions.first
    }

    /// `skit` asking `action` in its own invite's place, or nothing.
    public static func asking(_ action: Action?, at skit: Skit) -> Skit {
        Skit(id: skit.id, slots: skit.slots, clip: skit.clip, invite: action?.invite)
    }

    /// A pose as CONTEXT names it: the ask the person knows it by.
    static let poseWords: [(Skit.Invite.Pose, String)] = [(.palm, "high five"), (.lean, "pet"), (.back, "back turned"),
                                                          (.nose, "nose"), (.up, "pick me up")]

    /// CONTEXT's Asks row, from the invite ledger: how many today, and
    /// how each kind of ask last went, so the brain can ask what the
    /// person answers and leave what they let go by: "Asks: 4 of 10
    /// today. high five: answered 3 times; pet: the last 2 unanswered."
    /// Nil with none ever asked.
    public static func row(_ ledger: InviteLedger?) -> String? {
        guard let ledger, ledger.asked > 0 else { return nil }
        let each = poseWords.compactMap { pose, words -> String? in
            guard let p = ledger.poses[pose.rawValue] else { return nil }
            if p.missedInARow > 0 { return "\(words): the last \(p.missedInARow == 1 ? "one" : "\(p.missedInARow)") unanswered" }
            return p.answered > 0 ? "\(words): answered \(ContextSection.times(p.answered))" : nil
        }
        return "Asks: \(ledger.askedToday) of \(InviteLedger.mostADay) today." + (each.isEmpty ? "" : " " + each.joined(separator: "; ") + ".")
    }

    /// CONTEXT's Free or Busy row, from the agents: whether the person is in the
    /// middle of work, said plainly, since an ask needs their hand. Busy
    /// while any agent works or waits on them; free once none does, and
    /// for how long. Nil with no agent open.
    /// Whether the person is in the middle of work: an agent works, or
    /// waits on them.
    public static func busy(_ agents: [StatusReply.Agent]) -> Bool {
        agents.contains { $0.needsYou || $0.workingSince != nil }
    }

    public static func free(_ agents: [StatusReply.Agent], at now: Int64) -> String? {
        guard !agents.isEmpty else { return nil }
        let waiting = agents.filter(\.needsYou).count, working = agents.filter { !$0.needsYou && $0.workingSince != nil }.count
        if waiting > 0 { return "Busy: \(waiting == 1 ? "an agent waits" : "\(waiting) agents wait") on you." }
        if working > 0 { return "Busy: you're in the middle of work, \(working == 1 ? "an agent is" : "\(working) agents are") still working." }
        let rested = agents.compactMap(\.restingSince).max().map { now - $0 }
        return "Free: no agent is working" + (rested.map { ", none for \(ContextSection.span($0))" } ?? "") + "."
    }
}
