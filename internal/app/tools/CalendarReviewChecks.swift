import Foundation

// Test doubles for the Settings model. Hold the permission reply until the
// view has gone away, as can happen when macOS takes keyboard focus.
enum EKEntityType { case event, reminder }
enum EKAuthorizationStatus { case notDetermined, fullAccess, writeOnly, restricted, denied }

struct ListStub {
    let calendarIdentifier: String
    var title: String { calendarIdentifier }
    var source: ListStub? { nil }
}

enum CalendarReader {
    static func eligible(_ list: ListStub) -> Bool { list.calendarIdentifier != "Excluded" }
}

final class EKEventStore {
    typealias Reply = @Sendable (Bool, Error?) -> Void
    nonisolated(unsafe) static var status = [EKEntityType: EKAuthorizationStatus]()
    nonisolated(unsafe) static var pending: (EKEntityType, Reply)?

    static func authorizationStatus(for type: EKEntityType) -> EKAuthorizationStatus {
        status[type] ?? .notDetermined
    }
    func calendars(for type: EKEntityType) -> [ListStub] {
        precondition(Self.status[type] == .fullAccess)
        return [type == .event ? "Calendar" : "Reminders", "Excluded"].map(ListStub.init)
    }
    func requestFullAccessToEvents(completion: @escaping Reply) { Self.pending = (.event, completion) }
    func requestFullAccessToReminders(completion: @escaping Reply) { Self.pending = (.reminder, completion) }
}

@MainActor final class AgendaController {
    static let shared = AgendaController()
    struct Mail {
        var asking = false
        func checkAccess() {}
    }
    var mail = Mail()
    var saved = [EKEntityType: Set<String>]()
    var writes = 0
    func refresh() {}
    func selected(_ type: EKEntityType) -> Set<String> { saved[type] ?? [] }
    func select(_ ids: Set<String>, for type: EKEntityType) {
        writes += 1
        saved[type] = ids
    }
}

@main struct CalendarReviewChecks {
    @MainActor static func main() async {
        let review = CalendarReview.shared
        let agenda = AgendaController.shared
        func settle(_ what: String, until done: () -> Bool) async {
            for _ in 0..<400 where !done() { try? await Task.sleep(for: .milliseconds(5)) }
            precondition(done(), what)
        }
        func answer(_ type: EKEntityType, _ granted: Bool) async {
            guard let (asked, reply) = EKEventStore.pending, asked == type else {
                preconditionFailure("Expected one permission request for the selected service")
            }
            EKEventStore.pending = nil
            EKEventStore.status[type] = granted ? .fullAccess : .denied
            reply(granted, nil)
            for _ in 0..<100 where review.busy { await Task.yield() }
            precondition(!review.requestingAccess)
        }

        review.refresh()
        await settle("The lists are read") { review.sections.count == 2 }
        precondition(EKEventStore.pending == nil && agenda.writes == 0)
        agenda.mail.asking = true
        review.ask(.event, selectAll: true)
        precondition(review.requestingAccess && EKEventStore.pending == nil)
        agenda.mail.asking = false
        review.ask(.event, selectAll: true)
        review.ask(.reminder, selectAll: true)
        precondition(review.requestingAccess)
        await answer(.event, true)
        await settle("A grant takes every list") { agenda.saved == [.event: ["Calendar"]] }
        review.refresh()
        await settle("The lists are named") { review.sections.first?.ids == ["Calendar"] }
        precondition(EKEventStore.pending == nil)
        review.ask(.reminder, selectAll: true)
        await answer(.reminder, false)
        EKEventStore.status[.reminder] = .notDetermined
        review.ask(.reminder, selectAll: false)
        await answer(.reminder, true)
        await settle("The reminders are named") { review.sections.last?.ids == ["Reminders"] }
        precondition(agenda.writes == 1 && agenda.selected(.reminder).isEmpty)
        print("PASS. No prompt on open, independent services, late grant, denial and individual selection.")
    }
}
