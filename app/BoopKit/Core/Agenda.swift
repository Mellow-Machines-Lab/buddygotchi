import CryptoKit
import Foundation
import MellowHarness

/// A projection for the Mac window only. Neither an agent event nor a
/// board state. EventKit and the clock are supplied by the caller.
public struct AgendaEntry: Equatable, Sendable {
    public enum Kind: String, Sendable, CaseIterable {
        case meeting, reminder, invitation, cancelled, briefing
    }
    public let id: String
    public let kind: Kind
    public let title: String
    public let time: Date
    public let alert: Date?

    public init(id: String, kind: Kind, title: String, time: Date, alert: Date? = nil) {
        self.id = id
        self.kind = kind
        self.title = String(title.prefix(160)).split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        self.time = time
        self.alert = alert
    }
}

/// Local delivery receipts survive a relaunch. Only fingerprints and
/// expiration times are persisted. A move is a new appointment time.
public struct Agenda: Sendable {
    public typealias Kind = AgendaEntry.Kind

    /// The calendars the meetings' noticings read (`CalendarSource`): those
    /// picked for your alerts, and only while the meeting alerts are on, so
    /// the one switch in Settings governs both.
    public static func meetingCalendars(_ picked: Set<String>, enabled: Set<Kind>) -> Set<String> {
        enabled.contains(.meeting) ? picked : []
    }

    public struct Sign: Equatable, Sendable {
        public let kind: Kind
        public let heading: String
        public let detail: String
        fileprivate let receipts: [String: Date]
        /// When what it's about is (the first, for several), and how many
        /// it's about: facts for its record, never its words.
        public var at: Date?
        public var count = 1

        /// Its own key: the fingerprints of what it's about, nothing else.
        public var key: String { receipts.keys.sorted().joined(separator: ",") }

        /// Its alert (`calendar_alert`), facts only: its kind, how many
        /// it's about, the minutes until it (if it has a time), and
        /// whether its line calls you by your title. Never a word of it.
        public func alert(at now: Date, addressed: Bool) -> Signal.Report? {
            var facts: [String: JSONValue] = ["kind": .string(kind.rawValue), "items": .int(Int64(count))]
            if let at { facts["minutes"] = .int(Int64(max(0, (at.timeIntervalSince(now) / 60).rounded(.up)))) }
            return Signal.Alert.report("calendar_alert", addressed: addressed, facts)
        }
    }

    /// The alert of a mail's card (`mail_alert`): whether its line calls
    /// you by your title, nothing else.
    public static func mailAlert(addressed: Bool) -> Signal.Report? {
        Signal.Alert.report("mail_alert", addressed: addressed)
    }

    private struct Ledger: Codable, Sendable {
        var known = [String: Date]()
        var seen = [String: Date]()
    }

    private var ledger: Ledger
    public private(set) var entries: [AgendaEntry] = []
    private var due = Set<String>()

    public init(saved: Data? = nil) {
        ledger = saved.flatMap { try? JSONDecoder().decode(Ledger.self, from: $0) } ?? Ledger()
    }

    public var saved: Data? { try? JSONEncoder().encode(ledger) }

    private func key(_ item: AgendaEntry, _ kind: String) -> String {
        let value = "\(kind)/\(Int(item.time.timeIntervalSince1970))/\(item.id)"
        return Data(SHA256.hash(data: Data(value.utf8))).base64EncodedString()
    }

    public mutating func replace(_ items: [AgendaEntry], at now: Date) {
        ledger.known = ledger.known.filter { $0.value > now }
        ledger.seen = ledger.seen.filter { $0.value > now }
        entries = items.sorted { $0.time == $1.time ? $0.id < $1.id : $0.time < $1.time }
        var armed = Set<String>()
        for row in entries {
            if row.kind == .meeting || row.kind == .invitation {
                ledger.known[key(row, "event")] = row.time
            } else if row.kind == .reminder {
                // A reminder first discovered in the past never rings.
                let id = key(row, "due")
                if row.time >= now || due.contains(id) { armed.insert(id) }
            }
        }
        due = armed
    }

    public mutating func delivered(_ sign: Sign) {
        ledger.seen.merge(sign.receipts) { _, new in new }
    }

    public func today(at now: Date, calendar: Calendar = .current) -> [AgendaEntry] {
        entries.filter { ($0.kind == .meeting || $0.kind == .reminder) &&
            $0.time >= now && calendar.isDate($0.time, inSameDayAs: now) }
    }

    private func stamp(_ date: Date, now: Date, calendar: Calendar) -> String {
        let fmt = DateFormatter()
        fmt.calendar = calendar
        fmt.timeZone = calendar.timeZone
        fmt.setLocalizedDateFormatFromTemplate(calendar.isDate(date, inSameDayAs: now) ? "HHmm" : "MMMd HHmm")
        return fmt.string(from: date)
    }

    private func count(_ n: Int, _ noun: String) -> String { "\(n) \(noun)" + (n == 1 ? "" : "s") }

    /// Prefer time-critical cues. A delayed invitation is still useful.
    /// Lapsed meetings, old tasks and removed items never form a backlog.
    /// Away from the Mac (`here` false), only what has a time comes.
    public func next(at now: Date, enabled: Set<Kind>, calendar: Calendar = .current,
                     here: Bool = true, briefing: Bool = true) -> Sign? {
        var upcoming: AgendaEntry?
        var cancellations = [AgendaEntry]()
        var invitations = [AgendaEntry]()
        for row in entries where enabled.contains(row.kind) {
            let id = key(row, row.kind.rawValue)
            guard ledger.seen[id] == nil else { continue }
            let remaining = row.time.timeIntervalSince(now)
            switch row.kind {
            case .reminder:
                guard remaining <= 0, remaining > -60, due.contains(key(row, "due")) else { continue }
                return itemSign(row, now: now, calendar: calendar)
            case .meeting:
                let lead = row.alert ?? row.time.addingTimeInterval(-300)
                if remaining > 0 && now >= lead && upcoming == nil { upcoming = row }
            case .cancelled:
                if remaining > 0 && ledger.known[key(row, "event")] != nil { cancellations.append(row) }
            case .invitation:
                if remaining > 0 { invitations.append(row) }
            case .briefing: break
            }
        }
        if let upcoming { return itemSign(upcoming, now: now, calendar: calendar) }
        guard here else { return nil }
        for batch in [cancellations, invitations] {
            guard let first = batch.first else { continue }
            if batch.count == 1 { return itemSign(first, now: now, calendar: calendar) }
            var receipts = [String: Date]()
            for item in batch { receipts[key(item, item.kind.rawValue)] = item.time.addingTimeInterval(120) }
            let title = first.kind == .invitation ? count(batch.count, "invitation") : count(batch.count, "cancellation")
            let action = first.kind == .invitation ? "Respond in Calendar" : "Schedule updated"
            return Sign(kind: first.kind, heading: title, detail: action, receipts: receipts, at: first.time, count: batch.count)
        }
        let hour = calendar.component(.hour, from: now)
        guard briefing, enabled.contains(.briefing), (5..<12).contains(hour),
              let day = calendar.dateInterval(of: .day, for: now) else { return nil }
        let id = "day/\(Int(day.start.timeIntervalSince1970))"
        guard ledger.seen[id] == nil else { return nil }
        let rows = today(at: now, calendar: calendar)
        guard let first = rows.first else { return nil }
        let meetings = rows.filter { $0.kind == .meeting }.count
        let tasks = rows.count - meetings
        let heading = [meetings > 0 ? count(meetings, "meeting") : nil,
                       tasks > 0 ? count(tasks, "reminder") : nil].compactMap { $0 }.joined(separator: " · ")
        let label = first.title.isEmpty ? "First up" : first.title
        return Sign(kind: .briefing, heading: heading, detail: stamp(first.time, now: now, calendar: calendar) + " · " + label,
                    receipts: [id: day.end], at: first.time, count: rows.count)
    }

    private func itemSign(_ row: AgendaEntry, now: Date, calendar: Calendar) -> Sign {
        let text = switch row.kind {
        case .meeting: "Meeting soon"
        case .reminder: "Due now"
        case .invitation: "Invitation"
        case .cancelled: "Canceled"
        case .briefing: "Today"
        }
        let title = row.title.isEmpty ? (row.kind == .reminder ? "Reminder" : "Calendar event") : row.title
        return Sign(kind: row.kind, heading: stamp(row.time, now: now, calendar: calendar) + " · " + text,
                    detail: title, receipts: [key(row, row.kind.rawValue): row.time.addingTimeInterval(120)], at: row.time)
    }

    // A removed, completed, moved or declined item retracts even while
    // its previous sign is on screen.
    public func stillCurrent(_ sign: Sign, at now: Date) -> Bool {
        if sign.kind == .briefing { return !today(at: now).isEmpty }
        let live = entries.filter { $0.kind == sign.kind && $0.time > now.addingTimeInterval(sign.kind == .reminder ? -60 : 0) }
        return sign.receipts.keys.allSatisfy { id in live.contains { key($0, $0.kind.rawValue) == id } }
    }
}
