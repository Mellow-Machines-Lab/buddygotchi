import AgentHooks
import Foundation
import XCTest
@testable import BoopKit

/// What the Mac says of your agents, in the window, on the stack and in
/// the menu bar: the words, who comes first, and what's news.
final class AgentWordsTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_793_000_000)

    private func agent(_ name: String, _ status: SessionSummary.Status = .working, finish: SessionSummary.Finish.How? = nil,
                       at ended: TimeInterval = 0, in project: String = "boop") -> SessionSummary {
        var s = SessionSummary(agent: "claude", project: project, name: name, status: status)
        s.finish = finish.map { .init($0, at: now.addingTimeInterval(ended)) }
        return s
    }

    // MARK: The short names on the stack

    func testAShortNameSaysWhatAThreadIsAbout() {
        for (title, short) in ["Tune Boop's reactions like a user": "Reactions", "Tidy up Boop\u{2019}s Mac and board design": "Mac",
                               "Cut Boop's delay before it speaks": "Delay", "Make Boop's screens look stunning": "Screens",
                               "Plan a nightly Boop tuning skill": "Nightly", "Check mail alerts": "Mail alerts", "Login page": "Login page",
                               "Redesign Boop's onboarding flow": "Onboarding", "Find Agent HUD features": "Agent HUD", "fix login": "fix login"] {
            XCTAssertEqual(StackNames.of([agent(title)]).values.first, short, title)
        }
        // Nothing but small words, one long word, and a script with no spaces: cut, never empty.
        for title in ["Make it like this and that for you", "Internationalisation", "\u{4FEE}\u{590D}\u{767B}\u{5F55}\u{9875}\u{9762}\u{7684}\u{9519}\u{8BEF}"] {
            let name = StackNames.of([agent(title)]).values.first ?? ""
            XCTAssertTrue(name.count > 1 && BoardState.width(name) <= StackNames.most, "\(title): \(name)")
        }
    }

    func testTwoShortNamesReadApartWhateverTheirOrder() {
        let a = agent("Update the checkout page in Safari"), b = agent("Review the checkout page for tablets")
        let names = StackNames.of([a, b])
        XCTAssertEqual(Set(names.values.map { $0.lowercased() }).count, 2, "\(names)")
        XCTAssertEqual(StackNames.of([b, a]), names)
        var own = b
        own.topic = "Side stack"
        XCTAssertEqual(StackNames.of([a, own])[own.key], "Side stack", "the agent's own")
    }

    // MARK: Words

    func testWhatAnAgentIsAt() {
        var s = agent("Checkout")
        XCTAssertEqual(s.doing(at: now), "Working")
        s.word = "running the tests"
        XCTAssertEqual(s.doing(at: now), "Running the tests")
        s.status = .waiting
        XCTAssertEqual(s.doing(at: now), "Waiting for you")
        s.wants = "run the tests"
        XCTAssertEqual(s.doing(at: now), "Wants to run the tests")
        XCTAssertEqual(s.callsYou, "Checkout needs you")
        s.asks = .question
        XCTAssertEqual(s.callsYou, "Checkout has a question")
        XCTAssertEqual(s.doing(at: now), "Has a question")
        XCTAssertTrue(s.needsYou)
        s.dismissed = true
        XCTAssertFalse(s.needsYou, "put off")
    }

    /// A finish reads as one for an hour, then the agent rests.
    func testHowATurnEnded() {
        let done = agent("Landing page", .idle, finish: .done)
        XCTAssertEqual(done.news, "Landing page is done")
        XCTAssertEqual(done.doing(at: now.addingTimeInterval(3599)), "Done")
        XCTAssertEqual(done.doing(at: now.addingTimeInterval(3600)), "Resting")
        XCTAssertEqual(agent("Billing", .idle, finish: .failed).news, "Billing stopped")
        XCTAssertEqual(agent("Prices", .idle, finish: .limit).news, "Prices hit its limit")
        XCTAssertNil(agent("Docs", .idle, finish: .stopped).news, "you know you stopped it")
    }

    func testAnAgentWithNoNameTakesItsProject() {
        XCTAssertEqual(agent("", in: "api").title, "api")
        XCTAssertEqual(agent("", in: "unknown").title, "Untitled")
        XCTAssertEqual(agent("Login", in: "api").place, "api, Claude Code")
        XCTAssertEqual(agent("", in: "api").place, "Claude Code", "said once")
    }

    // MARK: The stack

    func testTheStackPutsWhoNeedsYouFirst() {
        let all = [agent("rests", .idle), agent("works"), agent("done", .idle, finish: .done), agent("asks", .waiting)]
        XCTAssertEqual(StackPlaces(all, finished: [all[2].key]).shown.map(\.title), ["asks", "works", "done", "rests"])
    }

    func testTheStackHasSixPlaces() {
        let six = (1...6).map { agent("\($0)") }
        XCTAssertEqual(StackPlaces(six).shown.count, 6)
        XCTAssertEqual(StackPlaces(six).more, [])
        let nine = StackPlaces((1...9).map { agent("\($0)") })
        XCTAssertEqual(nine.shown.count, 5, "the sixth place is +4")
        XCTAssertEqual(nine.more.count, 4)
    }

    func testTheStackGoesWhenEveryAgentRests() {
        let rests = agent("a", .idle, finish: .done)
        XCTAssertEqual(StackPlaces([rests]).shown, [])
        XCTAssertEqual(StackPlaces([rests], finished: [rests.key]).shown.count, 1, "until you've seen its finish")
    }

    // MARK: News

    func testAFinishIsNewsUntilYouSeeIt() {
        var news = AgentNews()
        let before = agent("old", .idle, finish: .done, at: -60)
        news.take([before, agent("a")], at: now)
        XCTAssertEqual(news.unseen, [], "what was so when Boop started is no news")
        let done = agent("a", .idle, finish: .done)
        news.take([before, done], at: now)
        XCTAssertEqual(news.finished(in: [before, done], at: now), [done])
        XCTAssertEqual(news.changes(after: now), now.addingTimeInterval(AgentNews.showFor))
        let later = now.addingTimeInterval(AgentNews.showFor)
        XCTAssertEqual(news.finished(in: [before, done], at: later), [], "it shows for a moment")
        XCTAssertEqual(news.unseen, [done.key], "and stays unseen")
        news.saw(done.key)
        XCTAssertEqual(news.unseen, [])
    }

    /// The wall clock drifts from the core's: a finish keeps the time it
    /// had, or each drift would be news again.
    func testAFinishKeepsItsTimeAsTheClocksDrift() throws {
        let rig = CoreRig()
        rig.send(.turnStart)
        rig.send(.turnEnd)
        let before = try XCTUnwrap(rig.core.sessionList(at: rig.now).first?.finish)
        rig.core.wallOffsetMs += 3
        XCTAssertEqual(rig.core.sessionList(at: rig.now).first?.finish, before)
    }

    func testANewTurnTakesTheNewsAway() {
        var news = AgentNews()
        news.take([agent("a")], at: now)
        news.take([agent("a", .idle, finish: .done)], at: now)
        news.take([agent("a")], at: now)
        XCTAssertEqual(news.unseen, [])
    }

    /// A finish goes on its own; a stop stays until you look.
    func testAStopStaysUntilYouLook() {
        var news = AgentNews()
        let a = agent("a", .idle, finish: .done), b = agent("b", .idle, finish: .failed)
        news.take([agent("a"), agent("b")], at: now)
        news.take([a, b], at: now)
        XCTAssertEqual(pill([a, b], news: news)?.words, "2 agents stopped")
        let later = now.addingTimeInterval(AgentNews.showFor)
        XCTAssertEqual(MenuBarPill.now([a, b], news: news, listening: false, stack: false, at: later)?.words, "b stopped")
        news.saw(b.key)
        XCTAssertNil(MenuBarPill.now([a, b], news: news, listening: false, stack: false, at: later))
    }

    // MARK: The menu bar

    private func pill(_ sessions: [SessionSummary], news: AgentNews = AgentNews(), listening: Bool = false, stack: Bool = false) -> MenuBarPill? {
        MenuBarPill.now(sessions, news: news, listening: listening, stack: stack, at: now)
    }

    func testTheMenuBarSaysOneThing() {
        XCTAssertNil(pill([agent("a"), agent("b", .idle)]), "nothing to say, so its face alone")
        XCTAssertEqual(pill([agent("Checkout", .waiting)], listening: true)?.words, "Checkout needs you", "who needs you comes first")
        XCTAssertEqual(pill([agent("a", .waiting), agent("b", .waiting)])?.words, "2 need you")
        XCTAssertEqual(pill([agent("a")], listening: true), .listening)
        XCTAssertNil(pill([agent("a", .waiting)], stack: true), "the stack says it")
    }

    func testALongNameIsCutInTheMenuBar() {
        XCTAssertEqual(pill([agent("Fix the flaky login test", .waiting)])?.words, "Fix the flaky login\u{2026} needs you")
    }

    func testTheMenuBarShowsStepsOfAShortList() {
        var s = agent("Login page")
        s.todo = .init(done: 2, total: 4)
        XCTAssertEqual(pill([s]), .progress(s, done: 2, of: 4))
        XCTAssertEqual(pill([s])?.dots, [true, true, false, false])
        XCTAssertNil(pill([s, agent("b")]), "two at work")
        s.todo = .init(done: 2, total: 12)
        XCTAssertNil(pill([s]), "too many dots")
    }

    /// Two that ended are done only when both are.
    func testTwoFinishesAreDoneOnlyWhenBothAre() {
        let a = agent("a", .idle, finish: .done), b = agent("b", .idle, finish: .failed)
        XCTAssertEqual(MenuBarPill.done([a, a]).words, "2 agents are done")
        XCTAssertEqual(MenuBarPill.done([a, a]).face, .glad)
        XCTAssertEqual(MenuBarPill.done([a, b]).words, "2 agents stopped")
        XCTAssertEqual(MenuBarPill.done([a, b]).face, .sad)
    }

    /// A finish that comes back from behind a late request is no news.
    func testAFinishBackFromBehindARequestIsNoNews() {
        var news = AgentNews()
        news.take([agent("a")], at: now)
        news.take([agent("a", .idle, finish: .done)], at: now)
        news.saw(agent("a").key)
        news.take([agent("a", .waiting)], at: now)
        news.take([agent("a", .idle, finish: .done)], at: now)
        XCTAssertEqual(news.unseen, [])
        news.take([agent("a", .idle, finish: .done, at: 60)], at: now)
        XCTAssertEqual(news.unseen, [agent("a").key], "another turn's is")
    }

    /// Its card says how long, in words, and an agent rests an hour after
    /// its finish.
    func testHowLongItHasStood() {
        var s = agent("Checkout")
        s.since = now.addingTimeInterval(-12 * 60)
        XCTAssertEqual(s.standing(at: now), "Working for 12 minutes")
        s.since = now
        XCTAssertEqual(s.standing(at: now), "Just started")
        s.status = .waiting
        XCTAssertEqual(s.standing(at: now), "Needs you")
        XCTAssertFalse(agent("a", .idle, finish: .done, at: -60).isResting(at: now))
        XCTAssertTrue(agent("a", .idle, finish: .done, at: -3600).isResting(at: now))
        XCTAssertTrue(agent("a", .idle).isResting(at: now))
        XCTAssertFalse(agent("a").isResting(at: now))
    }

    /// One that Boop can't open says where to go.
    func testWhatItAsksSaysWhereWhenBoopCantOpenIt() {
        var s = agent("Checkout", .waiting)
        s.wants = "run the tests"
        XCTAssertNil(s.target)
        XCTAssertEqual(s.askLine, "In boop, Claude Code: wants to run the tests")
    }
}
