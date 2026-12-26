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

        /// Presses Connect, and waits until macOS has been asked, if it is to be.
        func connect(_ type: EKEntityType) async -> Task<Bool, Never> {
            let taking = Task { await review.takeAll(type) }
            for _ in 0..<20 { await Task.yield() }
            return taking
        }

        review.refresh()
        await settle("The lists are read") { review.sections.count == 2 }
        precondition(EKEventStore.pending == nil && agenda.writes == 0)
        agenda.mail.asking = true
        let early = await connect(.event).value
        precondition(!early && EKEventStore.pending == nil)
        agenda.mail.asking = false
        let events = await connect(.event)
        let second = await connect(.reminder).value
        precondition(!second && review.requestingAccess)
        await answer(.event, true)
        let granted = await events.value
        precondition(granted && agenda.saved == [.event: ["Calendar"]], "A grant takes every list")
        precondition(EKEventStore.pending == nil)
        let reminders = await connect(.reminder)
        await answer(.reminder, false)
        let refused = await reminders.value
        precondition(!refused && agenda.writes == 1)
        // Said no before: macOS doesn't ask again. Allowed since, in System
        // Settings: every list is taken with no question.
        let still = await connect(.reminder).value
        precondition(!still && EKEventStore.pending == nil && agenda.writes == 1)
        EKEventStore.status[.reminder] = .fullAccess
        let allowed = await connect(.reminder).value
        precondition(allowed && EKEventStore.pending == nil && agenda.selected(.reminder) == ["Reminders"])
        print("PASS. No prompt on open, independent services, late grant, denial and a yes in System Settings.")
    }
}
