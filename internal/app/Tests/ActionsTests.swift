import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

/// The action at a decision point (`Actions`): what's offered by the
/// skit's invite and the mood, the rules' pick first; the question, asked
/// only where an ask may go through; and what a pick does to the Moment.
@MainActor final class ActionsTests: XCTestCase {
    typealias Facts = [String: JSONValue]

    static let finish = Event(at: 1000, source: .claude, type: .turn, phase: .end, specificType: "Stop")
    static let won: Facts = ["outcome": "done", "length_ms": 180_000, "length": "long", "tools": 3]
    static let failed: Facts = ["outcome": "failed", "length_ms": 180_000, "length": "long", "tools": 3]
    static let log = Transcript.log().view(now: 1000)

    func skit(_ pose: Skit.Invite.Pose?) -> Skit {
        Skit(id: "s", slots: [], invite: pose.map { Skit.Invite(pose: $0, touch: .stroke, payoff: .purr) })
    }

    /// Pins the table: by the skit's own invite and the mood, the rules'
    /// pick first; nothing for a skit with no invite. A board that doesn't
    /// know the newer asks is offered the first three only.
    func testWhatIsOfferedTheRulesPickFirst() {
        func ids(_ pose: Skit.Invite.Pose?, _ mood: String, newAsks: Bool = true) -> [String] {
            Actions.offered(at: skit(pose), mood: mood, newAsks: newAsks).map(\.id)
        }
        XCTAssertEqual(ids(.palm, "calm"), ["high five", "pet", "nose"])
        XCTAssertEqual(ids(.palm, "focused"), ["high five", "pet", "nose"])
        XCTAssertEqual(ids(.palm, "happy"), ["high five", "nose", "pet"])
        XCTAssertEqual(ids(.palm, "sad"), ["pet", "high five"], "low: closeness before a cheer")
        XCTAssertEqual(ids(.palm, "lonely"), ["pet", "high five"])
        XCTAssertEqual(ids(.palm, "cross"), ["high five", "pet", "grumpy"])
        XCTAssertEqual(ids(.back, "calm"), ["back turned", "pet"])
        XCTAssertEqual(ids(.back, "cross"), ["grumpy", "pet"], "cross: it wants you to mean it")
        XCTAssertEqual(ids(.lean, "calm"), ["pet", "nose", "pick me up"])
        XCTAssertEqual(ids(.lean, "proud"), ["nose", "pet", "pick me up"], "bright: playful first")
        XCTAssertEqual(ids(.lean, "sad"), ["pet", "pick me up"])
        XCTAssertEqual(ids(.lean, "lonely"), ["pick me up", "pet"], "it missed you")
        XCTAssertEqual(ids(.lean, "cross"), ["grumpy", "pet"], "still cross with you as you come back")
        XCTAssertEqual(ids(.nose, "calm"), ["nose", "pet"])
        XCTAssertEqual(ids(.up, "calm"), ["pick me up", "pet"])
        XCTAssertEqual(ids(nil, "calm"), [])
        // An older board: the palm, the lean and the back alone.
        XCTAssertEqual(ids(.palm, "happy", newAsks: false), ["high five", "pet"])
        XCTAssertEqual(ids(.palm, "cross", newAsks: false), ["high five", "pet", "back turned"])
        XCTAssertEqual(ids(.back, "cross", newAsks: false), ["back turned", "pet"])
        XCTAssertEqual(ids(.lean, "lonely", newAsks: false), ["pet"])
        XCTAssertEqual(ids(.lean, "cross", newAsks: false), ["back turned", "pet"])
        XCTAssertEqual(Actions.all.map(\.id), ["high five", "pet", "back turned", "nose", "pick me up", "grumpy"])
        XCTAssertEqual(Actions.grumpy.invite.times, 2)
        XCTAssertEqual(Actions.pickUp.invite.touch.touch, .pickup)
        XCTAssertEqual(Actions.newer, ["nose", "pick me up", "grumpy"])
    }

    /// The question offers those and `none`, last; the rules answer the
    /// first; a pick is the action named, `none` nothing, and anything
    /// else, or no answer, the rules' pick.
    func testTheQuestionAndItsPick() async throws {
        let win = skit(.palm)
        let q = try XCTUnwrap(Actions.question(at: win, mood: "calm", name: "Boop"))
        XCTAssertEqual(q.key, "react.action")
        XCTAssertEqual(q.options.map(\.name), ["high five", "pet", "nose", "none"])
        XCTAssertEqual(Actions.question(at: win, mood: "calm", newAsks: false, name: "Boop")?.options.map(\.name), ["high five", "pet", "none"])
        XCTAssertNil(Actions.question(at: skit(nil), mood: "calm", name: "Boop"))
        let rules = RulesBrain(seed: 1, facts: { _ in Self.won }, mood: { _ in ("calm", 1) })
        let ruled = try await rules.reading(now: Self.finish, log: Self.log).answer(state: "", questions: [q], deadline: .seconds(1))
        XCTAssertEqual(ruled[Actions.questionKey]?.choice, "high five")
        func picked(_ choice: String?) -> String? {
            Actions.picked(choice.map { [Actions.questionKey: Answer(choice: $0)] } ?? [:], at: win, mood: "calm")?.id
        }
        XCTAssertEqual(picked(nil), "high five", "no answer: the rules'")
        XCTAssertEqual(picked("pet"), "pet")
        XCTAssertNil(picked("none"))
        XCTAssertEqual(picked("back turned"), "high five", "not offered while calm: the rules'")
        XCTAssertEqual(picked("nose"), "nose")
        XCTAssertEqual(Actions.picked([Actions.questionKey: Answer(choice: "nose")], at: win, mood: "calm", newAsks: false)?.id, "high five",
                       "an older board: not offered")
        XCTAssertEqual(Actions.asking(Actions.pet, at: win).invite?.pose, .lean)
        XCTAssertNil(Actions.asking(nil, at: win).invite)
    }

    /// An output on the pack whose events' lines have `facts`, in `mood`.
    func output(_ facts: Facts, mood: String = "calm", sent: Sent, ledger: InviteLedger? = InviteLedger(), onCall: Bool = false,
                newAsks: Bool = false) -> MomentOutput {
        let react = MomentOutput(queue: { m, _ in sent.all.append(m) }, blocked: { nil }, speaks: { false },
                                 line: { _ in Line("", facts: facts) }, moodID: { _ in mood })
        react.inviting = MomentOutput.Inviting(board: { true }, newAsks: { newAsks }, onCall: { onCall }, ledger: { ledger }, care: { 3 })
        return react
    }

    final class Sent: @unchecked Sendable { var all: [Moment] = [] }

    func action(_ out: MomentOutput, _ e: Event = ActionsTests.finish) -> Question? {
        out.questions(now: e, log: Self.log).first { $0.key == Actions.questionKey }
    }

    /// Asked at a win and a failure, with the ask the pack's skit has
    /// first. Not asked where no ask may go through: on a call, with the
    /// day's asks spent, with nothing to ask by, at a short turn (no skit)
    /// or at a prompt.
    func testAskedOnlyWhereAnAskMayGoThrough() throws {
        try requirePack("boop")
        XCTAssertEqual(action(output(Self.won, sent: Sent()))?.options.map(\.name), ["high five", "pet", "none"])
        XCTAssertEqual(action(output(Self.failed, sent: Sent()))?.options.map(\.name), ["back turned", "pet", "none"])
        XCTAssertEqual(action(output(Self.won, mood: "sad", sent: Sent()))?.options.map(\.name), ["pet", "high five", "none"])
        XCTAssertNil(action(output(Self.won, sent: Sent(), onCall: true)), "on a call")
        var spent = InviteLedger()
        spent.askedToday = InviteLedger.mostADay
        XCTAssertNil(action(output(Self.won, sent: Sent(), ledger: spent)), "the day's asks are spent")
        XCTAssertNil(action(output(Self.won, sent: Sent(), ledger: nil)), "no ledger")
        let bare = MomentOutput(queue: { _, _ in }, blocked: { nil }, speaks: { false }, line: { _ in Line("", facts: Self.won) })
        XCTAssertNil(action(bare), "nothing to ask by")
        XCTAssertNil(action(output(["outcome": "done", "length_ms": 20_000, "length": "short", "tools": 1], sent: Sent())), "a short turn: no skit")
        XCTAssertNil(action(output([:], sent: Sent()), Event(at: 1000, source: .claude, type: .prompt, specificType: "UserPromptSubmit")), "a prompt")
    }

    /// What the pick does at a win: the rules' (or none given) asks the
    /// high five; `pet` asks the lean in its place, on the same skit;
    /// `none` asks nothing, and the Moment still plays.
    func testThePickDecidesTheAsk() throws {
        try requirePack("boop")
        func invite(_ choice: String?, mood: String = "calm") -> (pose: String?, played: Bool, fact: String?) {
            let sent = Sent()
            var answers: Answers = [MomentOutput.emotionKey: Answer(choice: "happy", probabilities: ["happy": 1])]
            if let choice { answers[Actions.questionKey] = Answer(choice: choice, probabilities: [choice: 1]) }
            let result = output(Self.won, mood: mood, sent: sent).run(answers, now: Self.finish, log: Self.log)
            return (sent.all.compactMap(\.invite).first?.pose.rawValue, !sent.all.isEmpty, result?.facts[InviteLedger.askedFact]?.string)
        }
        XCTAssertEqual(invite(nil).pose, "palm")
        XCTAssertEqual(invite("high five").pose, "palm")
        XCTAssertEqual(invite("pet").pose, "lean")
        XCTAssertEqual(invite("pet").fact, "lean", "the ledger counts the pose asked")
        let none = invite("none")
        XCTAssertNil(none.pose)
        XCTAssertNil(none.fact)
        XCTAssertTrue(none.played, "the win still plays")
        XCTAssertEqual(invite(nil, mood: "sad").pose, "lean", "low: the rules ask for a pet")
        XCTAssertEqual(invite("back turned", mood: "cross").pose, "back")
    }

    /// A board that knows the newer asks: the nose's tap, the lift and the
    /// grumpy back's two strokes go out as the invite's fields.
    func testTheNewerAsksGoToABoardThatKnowsThem() throws {
        try requirePack("boop")
        func invite(_ choice: String, _ facts: Facts, mood: String) -> Moment.Invite? {
            let sent = Sent()
            _ = output(facts, mood: mood, sent: sent, newAsks: true)
                .run([MomentOutput.emotionKey: Answer(choice: "happy", probabilities: ["happy": 1]),
                      Actions.questionKey: Answer(choice: choice, probabilities: [choice: 1])], now: Self.finish, log: Self.log)
            return sent.all.compactMap(\.invite).first
        }
        let nose = try XCTUnwrap(invite("nose", Self.won, mood: "happy"))
        XCTAssertEqual([nose.pose.rawValue, nose.touch.rawValue, nose.payoff.rawValue], ["nose", "tap", "giggle"])
        XCTAssertNil(nose.json.object?["times"], "one touch: not sent")
        let grumpy = try XCTUnwrap(invite("grumpy", Self.failed, mood: "cross"))
        XCTAssertEqual([grumpy.pose.rawValue, grumpy.touch.rawValue, grumpy.payoff.rawValue], ["back", "stroke", "sigh"])
        XCTAssertEqual(grumpy.json.object?["times"], .int(2))
        XCTAssertEqual(EventLine.inviting(.up, .lift), "held both arms up for a lift")
        XCTAssertEqual(EventLine.inviting(.nose, .tap), "pressed its nose to the glass for a poke")
        XCTAssertEqual(Signs.invite(RuntimeTests.steering.signs, touch: .lift), "pick me up")
    }

    /// CONTEXT's Asks row, from the ledger: the day's count, and how each
    /// kind of ask last went.
    func testTheAsksRow() {
        XCTAssertNil(Actions.row(nil))
        var l = InviteLedger()
        XCTAssertNil(Actions.row(l), "none ever")
        l.asked = 9
        l.askedToday = 4
        XCTAssertEqual(Actions.row(l), "Asks: 4 of 10 today.")
        l.poses["palm"] = InviteLedger.Pose(answered: 3, missedInARow: 0, skipped: false)
        l.poses["lean"] = InviteLedger.Pose(answered: 1, missedInARow: 2, skipped: false)
        l.poses["up"] = InviteLedger.Pose(answered: 0, missedInARow: 1, skipped: false)
        l.poses["nose"] = InviteLedger.Pose()
        XCTAssertEqual(Actions.row(l), "Asks: 4 of 10 today. high five: answered 3 times; pet: the last 2 unanswered; pick me up: the last one unanswered.")
    }

    /// CONTEXT's Free or Busy row, from the agents.
    func testTheFreeRow() {
        func agent(working: Int64? = nil, resting: Int64? = nil, needs: Bool = false) -> StatusReply.Agent {
            var a = StatusReply.Agent(agent: "claude", places: ["api"])
            a.workingSince = working
            a.restingSince = resting
            a.needsYou = needs
            return a
        }
        let now: Int64 = 20 * 60_000
        XCTAssertNil(Actions.free([], at: now))
        XCTAssertEqual(Actions.free([agent(resting: now - 6 * 60_000), agent(resting: now - 9 * 60_000)], at: now), "Free: no agent is working, none for 6 min.")
        XCTAssertEqual(Actions.free([agent(working: 0), agent(resting: 0)], at: now), "Busy: you're in the middle of work, an agent is still working.")
        XCTAssertEqual(Actions.free([agent(working: 0), agent(working: 0)], at: now), "Busy: you're in the middle of work, 2 agents are still working.")
        XCTAssertEqual(Actions.free([agent(working: 0, needs: true)], at: now), "Busy: an agent waits on you.")
    }

    /// A pet wished for and not yet given is the ask, but at a win.
    func testAPetWishIsTheAsk() {
        func offered(_ pose: Skit.Invite.Pose, _ mood: String = "calm") -> [String] {
            Actions.offered(at: Skit(id: "s", slots: [], invite: Skit.Invite(pose: pose, touch: .tap, payoff: .highfive)), mood: mood, petWish: true).map(\.id)
        }
        XCTAssertEqual(offered(.palm), ["high five", "pet", "nose"], "a win stays a high five")
        XCTAssertEqual(offered(.back), ["pet", "back turned"])
        XCTAssertEqual(offered(.lean, "lonely"), ["pet", "pick me up"])
        XCTAssertEqual(offered(.lean, "cross"), ["pet", "grumpy"])
        let win = Skit(id: "s", slots: [], invite: Skit.Invite(pose: .lean, touch: .stroke, payoff: .purr))
        let pet = Actions.question(at: win, mood: "calm", petWish: true, name: "Boop")?.options.first
        XCTAssertEqual(pet?.name, "pet")
        XCTAssertTrue(pet?.what.contains("wished for a pet today") == true)
    }

    /// In the middle of work the rules ask nothing: none comes first, and
    /// with no answer nothing is asked.
    func testBusyAsksNothingByRule() throws {
        let win = Skit(id: "s", slots: [], invite: Skit.Invite(pose: .palm, touch: .tap, payoff: .highfive))
        let q = try XCTUnwrap(Actions.question(at: win, mood: "calm", busy: true, name: "Boop"))
        XCTAssertEqual(q.options.map(\.name), ["none", "high five", "pet", "nose"])
        XCTAssertNil(Actions.picked([:], at: win, mood: "calm", busy: true))
        XCTAssertEqual(Actions.picked([Actions.questionKey: Answer(choice: "pet")], at: win, mood: "calm", busy: true)?.id, "pet", "Jev may still ask")
        var working = StatusReply.Agent(agent: "claude", places: ["api"])
        XCTAssertFalse(Actions.busy([working]))
        working.workingSince = 0
        XCTAssertTrue(Actions.busy([working]))
    }
}
