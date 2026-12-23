import Foundation
import XCTest
@testable import BoopKit

final class AgendaTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000 - 28_800) // 00:00 UTC
    private var morning: Date { now.addingTimeInterval(9 * 3600) }
    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 0)!
        return c
    }

    private func row(_ kind: AgendaEntry.Kind, _ offset: Double = 120, id: String = "secret-source", alert: Date? = nil) -> AgendaEntry {
        AgendaEntry(id: id, kind: kind, title: "Private\n\t日本报价", time: morning.addingTimeInterval(offset), alert: alert)
    }

    func testMorningOnceAfterDeliveryIncludingRelaunchAndNextDay() throws {
        var a = Agenda()
        a.replace([row(.meeting, 3600), row(.reminder, 600, id: "t"), row(.reminder,-90),
                   row(.meeting,86400)], at: morning)
        XCTAssertNil(a.next(at: now, enabled: [.briefing], calendar: utc))
        XCTAssertNil(a.next(at: morning, enabled: [.briefing], calendar: utc, briefing: false))
        let sign = try XCTUnwrap(a.next(at: morning, enabled: [.briefing], calendar: utc))
        XCTAssertEqual(sign.heading, "1 meeting · 1 reminder")
        XCTAssertTrue(sign.detail.contains("Private 日本报价"))
        XCTAssertEqual(a.next(at: morning, enabled: [.briefing], calendar: utc), sign)
        a.delivered(sign)
        let saved = try XCTUnwrap(a.saved)
        let json = String(decoding: saved, as: UTF8.self)
        XCTAssertFalse(json.contains("Private"))
        XCTAssertFalse(json.contains("secret-source"))
        var b = Agenda(saved: saved)
        b.replace(a.entries, at: morning)
        XCTAssertNil(b.next(at: morning, enabled: [.briefing], calendar: utc))
        XCTAssertNil(b.next(at: morning.addingTimeInterval(4*3600), enabled: [.briefing], calendar: utc))
        XCTAssertNotNil(b.next(at: morning.addingTimeInterval(86400), enabled: [.briefing], calendar: utc))
    }

    func testOnlyPreviouslyArmedRemindersRingAtDueTimeOnce() throws {
        var a = Agenda()
        a.replace([row(.reminder,-1),row(.reminder,2)], at: morning)
        XCTAssertNil(a.next(at: morning, enabled: [.reminder]))
        let due = morning.addingTimeInterval(2)
        let sign = try XCTUnwrap(a.next(at: due, enabled: [.reminder]))
        XCTAssertTrue(sign.heading.contains("Due now"))
        XCTAssertNil(a.next(at: due.addingTimeInterval(60), enabled: [.reminder]))
        a.delivered(sign)
        XCTAssertNil(a.next(at: due, enabled: [.reminder]))
        a.replace([], at: due)
        XCTAssertFalse(a.stillCurrent(sign, at: due))
    }

    func testRemovalOrMoveRetractsOldReminder() {
        var a = Agenda()
        a.replace([row(.reminder)], at: morning)
        a.replace([row(.reminder,500)], at: morning.addingTimeInterval(20))
        XCTAssertNil(a.next(at: morning.addingTimeInterval(120), enabled: [.reminder]))
        a.replace([], at: morning.addingTimeInterval(400))
        XCTAssertNil(a.next(at: morning.addingTimeInterval(500), enabled: [.reminder]))
    }

    func testMeetingLeadAndMoveReplacePriorDeadline() throws {
        var a = Agenda()
        a.replace([row(.meeting,301)], at: morning)
        XCTAssertNil(a.next(at: morning, enabled: [.meeting]))
        let first = try XCTUnwrap(a.next(at: morning.addingTimeInterval(1), enabled: [.meeting]))
        a.delivered(first)
        XCTAssertNil(a.next(at: morning.addingTimeInterval(2), enabled: [.meeting]))
        a.replace([row(.meeting,1200,alert: morning.addingTimeInterval(60))], at: morning)
        XCTAssertFalse(a.stillCurrent(first, at: morning))
        XCTAssertNil(a.next(at: morning.addingTimeInterval(59), enabled: [.meeting]))
        XCTAssertNotNil(a.next(at: morning.addingTimeInterval(60), enabled: [.meeting]))
        XCTAssertNil(a.next(at: morning.addingTimeInterval(1200), enabled: [.meeting]))
    }

    func testOnlyExplicitKnownCancellationAndNoFalseRemoval() throws {
        var a = Agenda()
        a.replace([row(.cancelled)], at: morning)
        XCTAssertNil(a.next(at: morning, enabled: [.cancelled]))
        a.replace([row(.meeting)], at: morning)
        a.replace([], at: morning)
        XCTAssertNil(a.next(at: morning, enabled: [.cancelled]))
        var b = Agenda(saved: a.saved)
        b.replace([row(.cancelled)], at: morning)
        XCTAssertNil(b.next(at: morning, enabled: [.meeting]))
        let sign = try XCTUnwrap(b.next(at: morning, enabled: [.cancelled]))
        XCTAssertTrue(sign.heading.hasSuffix("Canceled"))
        b.delivered(sign)
        XCTAssertNil(b.next(at: morning, enabled: [.cancelled]))
    }

    func testInvitationsCoalesceAndAcceptanceMovesToMeeting() throws {
        var a = Agenda()
        a.replace([row(.invitation),row(.invitation,300,id:"second")], at: morning)
        XCTAssertNil(a.next(at: morning, enabled: [.meeting]))
        let sign = try XCTUnwrap(a.next(at: morning, enabled: [.invitation]))
        XCTAssertEqual(sign.heading, "2 invitations")
        a.delivered(sign)
        a.replace([row(.meeting),row(.invitation,300,id:"second")], at: morning)
        XCTAssertFalse(a.stillCurrent(sign, at: morning))
        XCTAssertNil(a.next(at: morning, enabled: [.invitation]))
        XCTAssertEqual(a.next(at: morning, enabled: [.meeting])?.kind, .meeting)
    }

    func testSchedulePriorityAndOptOut() {
        var a = Agenda()
        a.replace([row(.meeting),row(.reminder,0,id:"r"),row(.invitation,180,id:"i")], at: morning)
        XCTAssertNil(a.next(at: morning, enabled: []))
        XCTAssertEqual(a.next(at: morning, enabled: Set(AgendaEntry.Kind.allCases))?.kind, .reminder)
        XCTAssertEqual(a.next(at: morning, enabled: [.meeting,.invitation,.briefing])?.kind, .meeting)
        XCTAssertEqual(a.next(at: morning, enabled: [.invitation,.briefing])?.kind, .invitation)
        let all = Set(AgendaEntry.Kind.allCases)
        XCTAssertEqual(a.next(at: morning, enabled: all, here: false)?.kind, .reminder)
        XCTAssertEqual(a.next(at: morning, enabled: [.meeting,.invitation,.briefing], here: false)?.kind, .meeting)
        XCTAssertNil(a.next(at: morning, enabled: [.invitation,.briefing], here: false), "it waits for you")
    }

    func testNoAgentRequiredButRequestsCallsAndMicrophoneComeFirst() {
        let rig = CoreRig()
        func snapshot(_ talk: Talk = .normal) -> CrewSnapshot {
            var s = rig.core.crew(at: rig.now)
            rig.core.allowAgenda(&s, talk: talk, at: rig.now)
            return s
        }
        XCTAssertTrue(snapshot().rows.isEmpty)
        XCTAssertTrue(snapshot().agendaAllowed)
        XCTAssertTrue(snapshot().agendaVolume > 0)
        XCTAssertEqual(snapshot(.quiet).agendaVolume, 0)
        _ = rig.core.setVolume(0, at: rig.now)
        XCTAssertEqual(snapshot().agendaVolume, 0)
        rig.core.along.onCall = true
        XCTAssertFalse(snapshot().agendaAllowed)
        rig.core.along.onCall = false
        XCTAssertTrue(snapshot().agendaHere)
        rig.core.screenLocked = true
        XCTAssertTrue(snapshot().agendaAllowed, "a meeting still calls you back")
        XCTAssertFalse(snapshot().agendaHere, "what keeps waits for you")
        rig.core.screenLocked = false
        rig.core.lastInputAt = rig.now - 600_000
        XCTAssertTrue(snapshot().agendaAllowed)
        XCTAssertTrue(snapshot().agendaHere, "still at the desk, reading")
        rig.core.lastInputAt = rig.now
        rig.core.napping = true
        XCTAssertFalse(snapshot().agendaAllowed, "asleep for the night")
        rig.core.napping = false
        rig.talk(true)
        XCTAssertFalse(snapshot().agendaAllowed)
        rig.talk(false)
        rig.wait(Core.replyWaitMs)
        XCTAssertTrue(snapshot().agendaAllowed)
        rig.send(.turnStart)
        rig.send(.needsYou, tool: "AskUserQuestion")
        XCTAssertFalse(snapshot().agendaAllowed)
    }
}
