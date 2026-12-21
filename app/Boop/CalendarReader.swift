import BoopKit
import EventKit
import Foundation

/// Only the Mac reads these items. Neither the picker nor the reader
/// requests access as a side effect of refreshing the schedule.
@MainActor
final class CalendarReader {
    /// One worker, so one store, for the alerts and the meetings.
    private static let worker = CalendarWorker()

    /// The timed events from `start` to `end` in the calendars `ids`, as
    /// times only, for the calendar source (`CalendarSource.Watch`); nil
    /// while macOS doesn't allow the calendar or none is picked. It never
    /// asks for access.
    nonisolated static func meetings(in ids: Set<String>, from start: Date, to end: Date) async -> [CalendarSource.Meeting]? {
        await Self.worker.meetings(in: ids, from: start, to: end)
    }

    // CalDAV holiday feeds can be subscriptions even when their type is
    // CalDAV. An ordinary timed appointment has no separate holiday flag.
    nonisolated static func eligible(_ calendar: EKCalendar) -> Bool {
        calendar.type != .birthday && calendar.type != .subscription && !calendar.isSubscribed
    }

    /// An event the alerts and the meetings both go by: timed, not
    /// declined, and busy unless it's cancelled (a cancellation may free
    /// a formerly busy time; only the alerts keep those).
    nonisolated static func usable(_ event: EKEvent) -> Bool {
        !event.isAllDay && event.attendees?.first(where: { $0.isCurrentUser })?.participantStatus != .declined
            && (event.status == .canceled || event.availability != .free)
    }

    func read(events: Set<String>, reminders: Set<String>, now: Date,
              completion: @escaping @MainActor ([AgendaEntry]) -> Void) {
        Task {
            let rows = await Self.worker.read(events: events, reminders: reminders, now: now)
            // Access may have changed while the reminder request was in flight.
            let showEvents = !events.isEmpty && EKEventStore.authorizationStatus(for: .event) == .fullAccess
            let showReminders = !reminders.isEmpty && EKEventStore.authorizationStatus(for: .reminder) == .fullAccess
            completion(rows.filter { $0.kind == .reminder ? showReminders : showEvents })
        }
    }
}

/// Keep the synchronous EventKit query and its store off the UI thread.
/// Only immutable projections leave the worker and the reminder callback.
private actor CalendarWorker {
    private var store: EKEventStore?
    private var pending: (id: UUID, token: Any, reply: CheckedContinuation<[AgendaEntry], Never>)?

    func read(events: Set<String>, reminders: Set<String>, now: Date) async -> [AgendaEntry] {
        guard pending == nil else { return [] }
        let readEvents = !events.isEmpty && EKEventStore.authorizationStatus(for: .event) == .fullAccess
        let readReminders = !reminders.isEmpty && EKEventStore.authorizationStatus(for: .reminder) == .fullAccess
        guard readEvents || readReminders else { store = nil; return [] }
        let current = store ?? EKEventStore()
        store = current
        guard let end = Calendar.current.date(byAdding: .day, value: 14, to: now) else { return [] }
        let range = now.addingTimeInterval(-120)..<end

        func selected(_ kind: EKEntityType, _ ids: Set<String>) -> [EKCalendar] {
            current.calendars(for: kind).filter {
                ids.contains($0.calendarIdentifier) && CalendarReader.eligible($0)
            }
        }
        // Never pass an empty selection to an EventKit predicate.
        var rows = [AgendaEntry]()
        if readEvents {
            let calendars = selected(.event, events)
            if !calendars.isEmpty {
                let query = current.predicateForEvents(withStart: range.lowerBound, end: end, calendars: calendars)
                rows = current.events(matching: query).compactMap { Self.event($0, in: range) }
            }
        }
        guard readReminders, EKEventStore.authorizationStatus(for: .reminder) == .fullAccess else { return rows }
        let tasks: [AgendaEntry] = await withCheckedContinuation { reply in
            requestReminders(reminders, in: range, reply: reply)
        }
        return rows + tasks
    }

    func meetings(in ids: Set<String>, from start: Date, to end: Date) -> [CalendarSource.Meeting]? {
        guard !ids.isEmpty, EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return nil }
        let current = store ?? EKEventStore()
        store = current
        let calendars = current.calendars(for: .event).filter { ids.contains($0.calendarIdentifier) && CalendarReader.eligible($0) }
        // Never pass an empty selection to an EventKit predicate.
        guard !calendars.isEmpty else { return [] }
        let events = current.events(matching: current.predicateForEvents(withStart: start, end: end, calendars: calendars))
        return events.compactMap { e in
            // As the alerts read them, and not cancelled.
            guard CalendarReader.usable(e), e.status != .canceled, let from = e.startDate, let to = e.endDate else { return nil }
            let m = CalendarSource.Meeting(start: Int64(from.timeIntervalSince1970 * 1000), end: Int64(to.timeIntervalSince1970 * 1000))
            return m.end > m.start && m.end - m.start <= CalendarSource.longestMeetingMs ? m : nil
        }
    }

    private func requestReminders(_ ids: Set<String>, in range: Range<Date>,
                                  reply: CheckedContinuation<[AgendaEntry], Never>) {
        guard let store else { reply.resume(returning: []); return }
        let lists = store.calendars(for: .reminder).filter {
            ids.contains($0.calendarIdentifier) && CalendarReader.eligible($0)
        }
        guard !lists.isEmpty else { reply.resume(returning: []); return }
        let query = store.predicateForIncompleteReminders(withDueDateStarting: range.lowerBound,
                                                          ending: range.upperBound, calendars: lists)
        let id = UUID()
        let token = store.fetchReminders(matching: query) { @Sendable [weak self] results in
            let items = results?.compactMap { Self.reminder($0, in: range) } ?? []
            Task { await self?.finish(id, items) }
        }
        pending = (id, token, reply)
        Task {
            try? await Task.sleep(for: .seconds(5))
            finish(id, nil)
        }
    }

    // A slow Reminders account cannot hold up Calendar indefinitely.
    private func finish(_ id: UUID, _ items: [AgendaEntry]?) {
        guard let request = pending, request.id == id else { return }
        pending = nil
        if items == nil { store?.cancelFetchRequest(request.token) }
        request.reply.resume(returning: items ?? [])
    }

    private static func event(_ event: EKEvent, in range: Range<Date>) -> AgendaEntry? {
        guard CalendarReader.usable(event), let start = event.startDate, range.contains(start) else { return nil }
        let status = event.attendees?.first(where: { $0.isCurrentUser })?.participantStatus
        let kind: AgendaEntry.Kind = event.status == .canceled ? .cancelled : status == .pending ? .invitation : .meeting
        // The occurrence date follows a detached instance even after a move.
        let original = event.occurrenceDate ?? start
        let id = "E:\(event.calendarItemIdentifier):\(Int(original.timeIntervalSince1970))"
        let alert = event.alarms?.compactMap { alarm -> Date? in
            guard alarm.proximity == .none, alarm.type == .display || alarm.type == .audio else { return nil }
            let time = alarm.absoluteDate ?? start.addingTimeInterval(alarm.relativeOffset)
            return (start.addingTimeInterval(-3600)..<start).contains(time) ? time : nil
        }.max()
        return AgendaEntry(id: id, kind: kind, title: event.title ?? "", time: start, alert: alert)
    }

    private static func reminder(_ item: EKReminder, in range: Range<Date>) -> AgendaEntry? {
        // EventKit due components are Gregorian. A floating due time follows
        // the local zone. A date alone must never become a midnight chime.
        guard !item.isCompleted, let parts = item.dueDateComponents, parts.hour != nil else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = parts.timeZone ?? .current
        guard let due = calendar.date(from: parts), range.contains(due) else { return nil }
        let id = "R:\(item.calendarItemIdentifier):\(Int(due.timeIntervalSince1970))"
        return AgendaEntry(id: id, kind: .reminder, title: item.title ?? "", time: due)
    }
}
