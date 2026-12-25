import AppKit
import BoopKit
import EventKit
import SwiftUI

/// The request belongs to Settings, independent of the presenting view.
@MainActor
final class CalendarReview: ObservableObject {
    static let shared = CalendarReview()
    /// Kept while macOS asks.
    private var store: EKEventStore?
    @Published private(set) var sections = [Section]()
    @Published private(set) var busy = false
    private var failed = Set<EKEntityType>()

    @Published var schedule = false

    struct Source: Identifiable, Sendable {
        let id: String
        let name: String
    }

    struct Section: Sendable {
        let type: EKEntityType
        let status: EKAuthorizationStatus
        let names: [Source]
        let failed: Bool
        var title: String { type == .event ? "Calendars" : "Reminders" }
        var ids: Set<String> { Set(names.map(\.id)) }
        var summary: String {
            if failed { return "Couldn’t check access. Try again or open System Settings." }
            switch status {
            case .fullAccess: return names.isEmpty ? "Access granted. No lists found." : "\(names.count) available"
            case .denied: return "Access is off in System Settings."
            case .restricted: return "Access is restricted on this Mac."
            case .writeOnly: return "Access is write-only, so the list names can’t show."
            default: return "Access hasn’t been requested."
            }
        }
    }

    var requestingAccess: Bool { busy || AgendaController.shared.mail.asking }

    /// The latest `refresh`, the only one whose answer counts.
    private var reading = 0

    func refresh() {
        guard !busy else { return }
        AgendaController.shared.mail.checkAccess()
        AgendaController.shared.refresh()
        Task { await read() }
    }

    /// Opening the calendars waits on macOS: not on the main thread.
    private func read() async {
        reading += 1
        let (latest, failed) = (reading, failed)
        let sections = await Task.detached(priority: .userInitiated) { Self.read(failed: failed) }.value
        guard latest == reading else { return }
        self.sections = sections
    }

    /// How each kind of list stands.
    private nonisolated static func read(failed: Set<EKEntityType>) -> [Section] {
        let current = EKEventStore()
        return [EKEntityType.event, .reminder].map { type in
            let status = EKEventStore.authorizationStatus(for: type)
            var names = [Source]()
            if status == .fullAccess {
                let lists = current.calendars(for: type).filter(CalendarReader.eligible)
                let counts = Dictionary(grouping: lists, by: { $0.title.lowercased() })
                for calendar in lists {
                    let title = calendar.title.isEmpty ? "Untitled" : calendar.title
                    let duplicate = (counts[calendar.title.lowercased()]?.count ?? 0) > 1
                    let name = duplicate ? title + " · " + (calendar.source?.title ?? "Account") + " · " + String(calendar.calendarIdentifier.suffix(4)) : title
                    names.append(Source(id: calendar.calendarIdentifier, name: name))
                }
                names.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            }
            return Section(type: type, status: status, names: names,
                           failed: failed.contains(type) && status != .fullAccess && status != .denied)
        }
    }

    /// Asks for the lists of `type`, if macOS hasn't asked yet, and takes
    /// them all; false when it may not read them.
    func takeAll(_ type: EKEntityType) async -> Bool {
        guard !requestingAccess else { return false }
        let status = EKEventStore.authorizationStatus(for: type)
        guard status == .notDetermined || status == .writeOnly else {
            await read()
            select(type)
            return status == .fullAccess
        }
        busy = true
        let store = EKEventStore()
        self.store = store
        let (granted, didFail) = await withCheckedContinuation { reply in
            let done: @Sendable (Bool, Error?) -> Void = { granted, error in reply.resume(returning: (granted, error != nil)) }
            if type == .event { store.requestFullAccessToEvents(completion: done) }
            else { store.requestFullAccessToReminders(completion: done) }
        }
        busy = false
        self.store = nil
        if didFail { failed.insert(type) } else { failed.remove(type) }
        AgendaController.shared.refresh()
        await read()
        guard granted, !didFail else { return false }
        select(type)
        return true
    }

    /// Every list of `type` there is, beside those picked.
    private func select(_ type: EKEntityType) {
        guard let section = sections.first(where: { $0.type == type }), section.status == .fullAccess, !section.names.isEmpty else { return }
        let agenda = AgendaController.shared
        agenda.select(agenda.selected(type).union(section.ids), for: type)
    }
}

private extension AgendaEntry.Kind {
    var name: String {
        switch self {
        case .meeting: "Meetings"
        case .reminder: "Due reminders"
        case .invitation: "Invitations"
        case .cancelled: "Cancelled meetings"
        case .briefing: "Morning summary"
        }
    }

    /// When it's told, for whoever points at it.
    var help: String {
        switch self {
        case .meeting: "At its own Calendar alert, or five minutes before"
        case .reminder: "Once, when it’s due"
        case .invitation: "Ones still waiting for your reply"
        case .cancelled: "When a meeting is called off"
        case .briefing: "The day’s timed items, even with the others off"
        }
    }
}

struct CalendarReviewView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var review = CalendarReview.shared
    @ObservedObject private var agenda = AgendaController.shared
    @ObservedObject private var mail = AgendaController.shared.mail
    @ViewState private var expanded = Set<EKEntityType>()

    var body: some View {
        SettingsPage(model: model, title: review.schedule ? "Today" : "Mail and calendar", waiting: review.requestingAccess, folds: 1) {
            Group { if review.schedule { schedule } else { preferences } }.disabled(review.requestingAccess)
            if review.requestingAccess {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Waiting for macOS").font(.deskLine)
                }
            }
        }
        .onAppear { review.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if model.pane == .alerts && !review.requestingAccess { review.refresh() }
        }
    }

    @ViewBuilder private var schedule: some View {
        if agenda.today.isEmpty {
            Text("Nothing more today").font(.deskRow).foregroundStyle(Theme.inkSoft).frame(minHeight: 38)
        } else {
            DeskRows {
                ForEach(Array(agenda.today.enumerated()), id: \.offset) { _, row in
                    Button { AgendaController.open(row.kind) } label: {
                        DeskRow(title: row.title.isEmpty ? row.kind.name : row.title) {
                            Text(row.time, style: .time).font(.deskRow.monospacedDigit()).foregroundStyle(Theme.inkSoft)
                        }
                    }
                    .buttonStyle(.plain)
                    .help("Open it in Calendar or Reminders")
                }
            }
        }
        Button("Settings") { review.schedule = false }.buttonStyle(.desk(.soft))
    }

    private var appleMail: some View {
        DeskRow(title: "Apple Mail", sub: mail.enabled || mail.needsAccess || mail.asking ? mail.connectionStatus : nil, trouble: mail.needsAccess) {
            HStack(spacing: Theme.gapSnug) {
                if mail.enabled { Button("Disconnect") { agenda.stopMail() } }
                if !mail.enabled || mail.needsAccess { Button(mail.enabled ? "Reconnect" : "Connect") { mail.enable() } }
            }
            .buttonStyle(.deskSmall(.soft))
        }
        .help("Mail that comes in from now on, while Apple Mail is open")
    }

    /// A kind of list: Connect, which takes them all, then how many are
    /// read, and under it each one to choose.
    private func sources(_ section: CalendarReview.Section) -> some View {
        let type = section.type, ids = section.ids
        let selected = agenda.selected(type), count = selected.intersection(ids).count
        let open = expanded.contains(type), unasked = section.status == .notDetermined || section.status == .writeOnly
        return DeskRow(title: section.title, sub: ids.isEmpty && (!unasked || section.failed) ? section.summary : nil, trouble: section.failed) {
            if unasked {
                Button("Connect") { Task { _ = await review.takeAll(type) } }.buttonStyle(.deskSmall(.soft))
            } else if !ids.isEmpty {
                Button {
                    withAnimation(.boopSettle) { if open { expanded.remove(type) } else { expanded.insert(type) } }
                } label: { Opens(value: "\(count) of \(ids.count)") }
                .buttonStyle(.plain)
            }
        } below: {
            if open {
                VStack(alignment: .leading, spacing: Theme.gapSnug) {
                    ForEach(section.names) { source in
                        Toggle(isOn: Binding(get: { agenda.selected(type).contains(source.id) },
                                             set: { agenda.choose(source.id, type: type, on: $0) })) {
                            Text(verbatim: source.name).font(.deskLine)
                        }
                    }
                    Button(count == ids.count ? "None of them" : "All of them") {
                        agenda.select(count == ids.count ? [] : selected.union(ids), for: type)
                    }
                    .buttonStyle(.deskSmall(.soft))
                }
                .padding(.bottom, Theme.gapMid)
            }
        }
    }

    /// What the lists you chose can tell of.
    private var kinds: [AgendaEntry.Kind] {
        let meets = !agenda.alerts.calendars.isEmpty, reminds = !agenda.alerts.reminders.isEmpty
        return AgendaEntry.Kind.allCases.filter { kind in
            switch kind {
            case .meeting, .invitation, .cancelled: meets
            case .reminder: reminds
            case .briefing: meets || reminds
            }
        }
    }

    @ViewBuilder private var preferences: some View {
        DeskRows {
            ForEach(review.sections, id: \.type) { sources($0) }
            appleMail
        }
        // Once there's something to tell of.
        if !kinds.isEmpty {
            DeskPart("Tell me about") {
                ForEach(kinds, id: \.self) { kind in
                    SwitchRow(title: kind.name, on: Binding(get: { agenda.alerts.kinds.contains(kind) }, set: { agenda.set(kind, on: $0) }))
                        .help(kind.help)
                }
            }
        }
        if agenda.alerts.picked {
            SwitchRow(title: "Say them out loud", on: Binding(get: { agenda.alerts.spoken }, set: { agenda.setSpoken($0) }))
                .help("Off, each one is only shown")
        }
    }
}
