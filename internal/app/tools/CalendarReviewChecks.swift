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

@MainActor final class EKEventStore {
    typealias Reply = @Sendable (Bool, Error?) -> Void
    static var status = [EKEntityType: EKAuthorizationStatus]()
    static var pending: (EKEntityType, Reply)?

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
        var windowChanges = [Bool]()
        review.permissionPrompt = { showing in
            precondition(review.requestingAccess == showing)
            precondition(EKEventStore.pending == nil, "The windows must get out of the way before the system asks")
            precondition(windowChanges.last != showing)
            windowChanges.append(showing)
        }
        func answer(_ type: EKEntityType, _ granted: Bool, failed: Bool = false) async {
            guard let (asked, reply) = EKEventStore.pending, asked == type else {
                preconditionFailure("Expected one permission request for the selected service")
            }
            EKEventStore.pending = nil
            EKEventStore.status[type] = granted ? .fullAccess : .denied
            precondition(windowChanges.last == true)
            reply(granted, failed ? CancellationError() : nil)
            for _ in 0..<100 where review.busy { await Task.yield() }
            precondition(!review.requestingAccess && windowChanges.last == false)
        }

        review.enter()
        precondition(EKEventStore.pending == nil && agenda.writes == 0)
        agenda.mail.asking = true
        review.ask(.event, selectAll: true)
        precondition(review.requestingAccess && EKEventStore.pending == nil)
        agenda.mail.asking = false
        review.ask(.event, selectAll: true)
        review.ask(.reminder, selectAll: true)
        review.leave()
        precondition(review.requestingAccess && review.sections.isEmpty)
        await answer(.event, true)
        precondition(review.sections.isEmpty && agenda.saved == [.event: ["Calendar"]])
        review.enter()
        precondition(review.sections.first?.ids == ["Calendar"] && EKEventStore.pending == nil)
        review.ask(.reminder, selectAll: true)
        await answer(.reminder, false)
        EKEventStore.status[.reminder] = .notDetermined
        review.ask(.reminder, selectAll: false)
        await answer(.reminder, true)
        precondition(agenda.writes == 1 && agenda.selected(.reminder).isEmpty)
        // macOS asks again after an update. Only the user's original
        // selection should survive reconnecting or a failed request.
        EKEventStore.status[.event] = .notDetermined
        agenda.saved[.event] = ["Original"]
        review.ask(.event, selectAll: false)
        await answer(.event, true)
        EKEventStore.status[.event] = .notDetermined
        review.ask(.event, selectAll: true)
        await answer(.event, false, failed: true)
        precondition(agenda.writes == 1 && agenda.selected(.event) == ["Original"])
        precondition(windowChanges == Array(repeating: [true, false], count: 5).flatMap { $0 })
        print("PASS. Prompt ordering, late grant, denial, failure, individual selection and reconnect.")
    }
}
