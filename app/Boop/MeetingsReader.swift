import BoopKit
import EventKit
import Foundation

/// The reader of the calendar's meetings (`CalendarSource`): every minute,
/// the timed events of the calendars you picked for your alerts (Settings
/// → Mail, Calendar and Reminders, which hands them over while the
/// meeting alerts are on: `pick`, `Agenda.meetingCalendars`) from
/// today's start to its end, as times only, through the alerts' own
/// reader (`CalendarReader`), read again only when the calendar or the
/// picks change or a new day starts.
/// It never asks for access: the alerts' Calendar review is the one prompt.
/// Until macOS allows the calendar, or with none picked, it reads nothing,
/// so Boop never mentions a meeting. Nothing reads or keeps a title, a
/// place, a person or a calendar's name. Tests and the headless runtime
/// never make one.
final class MeetingsReader: ReadingSource, @unchecked Sendable {
    let source: any SignalSource.Type = CalendarSource.self
    /// The watch and what was read live on the ticker's queue.
    private let ticker = Ticker("boop.calendar", every: 60)
    private var watch = CalendarSource.Watch()
    /// Today's meetings as last read, the day and the picks they're of;
    /// nil once the calendar changed.
    private var meetings: (day: Date, ids: Set<String>, all: [CalendarSource.Meeting])?
    private var inFlight = false
    private var changes: NSObjectProtocol?
    private let log: @Sendable (String) -> Void
    private let reads = ReadingFlag()
    private var said: String?
    /// The calendars picked, on the ticker's queue.
    private var ids = Set<String>()

    init(log: @escaping @Sendable (String) -> Void) {
        self.log = log
    }

    func start(report: @escaping @Sendable (Signal.Report) -> Void) {
        ticker.queue.async { [self] in
            changes = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: nil, queue: nil) { [weak self] _ in
                self?.ticker.queue.async { self?.meetings = nil }
            }
        }
        ticker.start { [weak self] in self?.look(report) }
    }

    func stop() {
        ticker.stop { [self] in
            if let changes { NotificationCenter.default.removeObserver(changes) }
            changes = nil
            meetings = nil
            reads.set(false)
        }
    }

    /// Once the calendar is allowed, some picked and read.
    var reading: Bool { reads.on }

    /// The calendars you picked for your alerts, from their controller.
    func pick(_ ids: Set<String>) {
        ticker.queue.async { [self] in
            guard ids != self.ids else { return }
            self.ids = ids
            meetings = nil
        }
    }

    /// On the ticker's queue.
    private func look(_ report: @escaping @Sendable (Signal.Report) -> Void) {
        let now = Date(), day = Calendar.current.startOfDay(for: now), ids = self.ids
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess, !ids.isEmpty else {
            meetings = nil
            return readsNone()
        }
        if let meetings, meetings.day == day, meetings.ids == ids { return watched(meetings.all, at: now, report) }
        guard !inFlight, let end = Calendar.current.date(byAdding: .day, value: 1, to: day) else { return }
        inFlight = true
        Task { [weak self] in
            let all = await CalendarReader.meetings(in: ids, from: day, to: end)
            self?.ticker.queue.async { [weak self] in
                guard let self else { return }
                inFlight = false
                guard !ticker.stopped else { return }
                guard let all else { return readsNone() }
                meetings = (day, ids, all)
                reads.set(true)
                note("calendar: reads the picked calendars' meetings")
                watched(all, at: now, report)
            }
        }
    }

    private func watched(_ all: [CalendarSource.Meeting], at now: Date, _ report: @Sendable (Signal.Report) -> Void) {
        // The time zone as it is now: you may have flown.
        for r in watch.reports(all, at: Int64(now.timeIntervalSince1970 * 1000), time: LocalTime()) { report(r) }
    }

    private func readsNone() {
        reads.set(false)
        note("calendar: not allowed, or no calendar picked, so no meetings")
    }

    /// Says `line` once while it holds.
    private func note(_ line: String) {
        guard line != said else { return }
        said = line
        log(line)
    }
}
