import AppKit
import BoopKit
import EventKit
import SwiftUI

/// The request belongs to Settings, independent of the presenting view.
@MainActor
final class CalendarReview: ObservableObject {
    static let shared = CalendarReview()
    private var store: EKEventStore?
    @Published private(set) var sections = [Section]()
    @Published private(set) var busy = false
    private var failed = Set<EKEntityType>()

    // The menu bar owns the windows. This model outlives a hidden pane.
    var permissionPrompt: (Bool) -> Void = { _ in }

    struct Source: Identifiable {
        let id: String
        let name: String
    }

    struct Section {
        let type: EKEntityType
        let status: EKAuthorizationStatus
        let names: [Source]
        let failed: Bool
        var title: String { type == .event ? "Calendars" : "Reminder lists" }
        var ids: Set<String> { Set(names.map(\.id)) }
        var summary: String {
            if failed { return "Couldn’t check access. Try again or open System Settings." }
            switch status {
            case .fullAccess: return names.isEmpty ? "Access granted. No lists found." : "\(names.count) available"
            case .denied: return "Access is off in System Settings."
            case .restricted: return "Access is restricted on this Mac."
            case .writeOnly: return "Write-only access can’t show list names."
            default: return "Access hasn’t been requested."
            }
        }
    }

    var requestingAccess: Bool { busy || AgendaController.shared.mail.asking }

    private var visible = false

    func enter() {
        visible = true
        refresh()
    }

    func leave() {
        visible = false
        sections = []
        if !busy { store = nil }
    }

    /// The snapshot command renders Connections without querying accounts.
    func useSnapshotLists() {
        guard CommandLine.arguments.contains("--snapshots") else { return }
        sections = [
            Section(type: .event, status: .fullAccess,
                    names: [Source(id: "sample-work", name: "Work"), Source(id: "sample-home", name: "Home")],
                    failed: false),
            Section(type: .reminder, status: .fullAccess,
                    names: [Source(id: "sample-tasks", name: "Tasks"), Source(id: "sample-errands", name: "Errands")],
                    failed: false)
        ]
    }

    func refresh() {
        guard !CommandLine.arguments.contains("--snapshots") else { return }
        guard !busy else { return }
        AgendaController.shared.mail.checkAccess()
        AgendaController.shared.refresh()
        let current = EKEventStore()
        store = current
        sections = [EKEntityType.event, .reminder].map { type in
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

    func ask(_ type: EKEntityType, selectAll: Bool) {
        guard !requestingAccess, let store else { return }
        let status = EKEventStore.authorizationStatus(for: type)
        guard status == .notDetermined || status == .writeOnly else {
            refresh()
            return
        }
        busy = true
        permissionPrompt(true)
        let done: @Sendable (Bool, Error?) -> Void = { [weak self] granted, error in
            let didFail = error != nil
            Task { @MainActor in
                guard let self else { return }
                self.busy = false
                defer { self.permissionPrompt(false) }
                defer { if !self.visible { self.leave() } }
                if didFail { self.failed.insert(type) } else { self.failed.remove(type) }
                self.refresh()
                guard selectAll, granted, !didFail,
                      let section = self.sections.first(where: { $0.type == type }),
                      section.status == .fullAccess, !section.names.isEmpty else { return }
                let agenda = AgendaController.shared
                agenda.select(agenda.selected(type).union(section.ids), for: type)
            }
        }
        if type == .event { store.requestFullAccessToEvents(completion: done) }
        else { store.requestFullAccessToReminders(completion: done) }
    }
}

private extension AgendaEntry.Kind {
    var name: String {
        switch self {
        case .meeting: "Upcoming meetings"
        case .reminder: "Timed reminders"
        case .invitation: "Invitations awaiting a reply"
        case .cancelled: "Meeting cancellations"
        case .briefing: "Morning briefing"
        }
    }

    var icon: String {
        switch self {
        case .meeting: "clock"
        case .reminder: "bell"
        case .invitation: "envelope"
        case .cancelled: "calendar.badge.minus"
        case .briefing: "sunrise"
        }
    }
}

private extension CalendarReview.Section {
    var appName: String { type == .event ? "Calendar" : "Reminders" }
    var icon: String { type == .event ? "calendar" : "checklist" }
    var canRequest: Bool { status == .notDetermined || status == .writeOnly }
    var blocked: Bool { failed || status == .denied || status == .restricted }

    func selection(_ saved: Set<String>) -> String {
        if canRequest && !failed {
            return saved.isEmpty ? "Choose lists or connect all current lists." : "Reconnect to keep your selection."
        }
        guard !names.isEmpty else { return summary }
        let count = saved.intersection(ids).count
        return "\(count) of \(names.count) \(type == .event ? "calendars" : "lists")"
    }
}

private extension AgendaController {
    func alertToggle(_ kind: AgendaEntry.Kind) -> some View {
        Toggle(kind.name, isOn: Binding(get: { self.enabled.contains(kind) },
                                       set: { self.set(kind, on: $0) }))
            .toggleStyle(.boop).labelsHidden()
    }
}

/// Connections owns the permission lifecycle. Opening it never asks for
/// access. A request follows an explicit choice for one app or its lists.
struct ConnectionApps: View {
    @ObservedObject var model: AppModel
    @Binding var detail: SettingsDetail?
    @ObservedObject private var review = CalendarReview.shared
    @ObservedObject private var agenda = AgendaController.shared
    @ObservedObject private var mail = AgendaController.shared.mail

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.gap) {
            PaneSection("Apps") {
                Card(padding: Card<EmptyView>.rows) {
                    VStack(spacing: 0) {
                        SettingRow(icon: "envelope", title: "Apple Mail", detail: mail.connectionStatus,
                                   detailTone: mail.needsAccess ? Theme.clayInk : Theme.inkSoft) {
                            HStack(spacing: Theme.gapSnug) {
                                if !mail.enabled || mail.needsAccess {
                                    Button(mail.enabled ? "Reconnect" : "Connect") { mail.enable(review.permissionPrompt) }
                                        .buttonStyle(.rowFilled)
                                        .accessibilityLabel(mail.enabled ? "Reconnect Apple Mail" : "Connect Apple Mail")
                                }
                                if mail.enabled || mail.needsAccess {
                                    SettingsLink("Manage") { detail = .mail }
                                        .accessibilityLabel("Manage Apple Mail")
                                }
                            }
                        }
                        ForEach(review.sections, id: \.type) { section in
                            RowDivider()
                            sourceRow(section)
                        }
                    }
                }
            }
            Card(padding: Card<EmptyView>.rows) {
                SettingRow(icon: "sunrise", title: "Morning briefing", detail: "Today’s meetings and timed reminders.") {
                    HStack(spacing: Theme.gap) {
                        SettingsLink("Today") { detail = .today }
                        agenda.alertToggle(.briefing)
                    }
                }
            }
            if review.requestingAccess {
                ProgressView("Waiting for macOS…").controlSize(.small)
            } else if !model.usingSimulator || !BoardWindow.shared.isShown {
                Text("Show Boop on this Mac to receive personal alerts.").caption()
            }
        }
        .disabled(review.requestingAccess)
    }

    private func sourceRow(_ section: CalendarReview.Section) -> some View {
        let saved = agenda.selected(section.type)
        let page: SettingsDetail = section.type == .event ? .calendar : .reminders
        return SettingRow(icon: section.icon, title: section.appName, detail: section.selection(saved),
                          detailTone: section.blocked ? Theme.clayInk : Theme.inkSoft) {
            if section.canRequest && saved.isEmpty {
                HStack(spacing: Theme.gapSnug) {
                    SettingsLink("Choose lists…") {
                        detail = page
                        review.ask(section.type, selectAll: false)
                    }.accessibilityLabel("Choose lists for \(section.appName)")
                    Button("Connect all") { review.ask(section.type, selectAll: true) }
                        .buttonStyle(.rowFilled)
                        .accessibilityLabel("Connect all \(section.title.lowercased())")
                }
            } else if section.canRequest {
                HStack(spacing: Theme.gapSnug) {
                    SettingsLink("Manage") { detail = page }
                        .accessibilityLabel("Manage \(section.appName)")
                    Button("Reconnect") { review.ask(section.type, selectAll: false) }
                        .buttonStyle(.rowFilled)
                        .accessibilityLabel("Reconnect \(section.appName)")
                }
            } else {
                SettingsLink("Manage") { detail = page }
                    .accessibilityLabel("Manage \(section.appName)")
            }
        }
    }
}

struct ConnectionDetail: View {
    @ObservedObject var model: AppModel
    let detail: SettingsDetail
    @ObservedObject private var review = CalendarReview.shared
    @ObservedObject private var agenda = AgendaController.shared
    @ObservedObject private var mail = AgendaController.shared.mail

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.gap) {
            switch detail {
            case .mail: appleMail
            case .today: schedule
            case .calendar, .reminders:
                if let section = review.sections.first(where: { $0.type == (detail == .calendar ? .event : .reminder) }) {
                    sources(section)
                }
            default: EmptyView()
            }
            if review.requestingAccess {
                ProgressView("Waiting for macOS…").controlSize(.small)
            } else {
                Button("Refresh") { review.refresh() }.buttonStyle(.row)
            }
        }
        .disabled(review.requestingAccess)
    }

    private var schedule: some View {
        PaneSection("Still ahead today") {
            if !model.usingSimulator {
                NoteCard("Show Boop on this Mac to see today’s schedule.")
            } else if agenda.today.isEmpty {
                NoteCard("No upcoming meetings or timed reminders from your selected lists.")
            } else {
                Card {
                    VStack(alignment: .leading, spacing: Theme.gap) {
                        ForEach(agenda.today, id: \.id) { row in
                            Button { AgendaController.open(row.kind) } label: {
                                HStack {
                                    Image(systemName: row.kind.icon).frame(width: Theme.iconColumn)
                                    Text(row.time, style: .time).monospacedDigit()
                                    Text(verbatim: row.title.isEmpty ? row.kind.name : row.title).fixedSize(horizontal: false, vertical: true)
                                    Spacer()
                                    Image(systemName: "arrow.up.right").foregroundStyle(Theme.inkSoft)
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }
                }
                Text("Select a meeting or reminder to open its app.").caption()
            }
        }
    }

    private var appleMail: some View {
        Group {
            Card(padding: Card<EmptyView>.rows) {
                SettingRow(icon: "envelope", title: "New mail", detail: mail.connectionStatus,
                           detailTone: mail.needsAccess ? Theme.clayInk : Theme.inkSoft) {
                    HStack(spacing: Theme.gapSnug) {
                        if mail.enabled {
                            Button("Disconnect") { agenda.stopMail() }.buttonStyle(.row)
                        }
                        if !mail.enabled || mail.needsAccess {
                            Button(mail.enabled ? "Reconnect" : "Connect") { mail.enable(review.permissionPrompt) }
                                .buttonStyle(.rowFilled)
                        }
                    }
                }
            }
            Text("Keep Apple Mail open. Boop checks unread message IDs every 30 seconds. The first check is silent.")
                .caption().fixedSize(horizontal: false, vertical: true)
            privacy("Automation")
        }
    }

    private func privacy(_ section: String) -> some View {
        Button("Open Privacy & Security") {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_" + section) {
                NSWorkspace.shared.open(url)
            }
        }.buttonStyle(.wordLink)
    }

    @ViewBuilder
    private func sources(_ section: CalendarReview.Section) -> some View {
        let type = section.type
        let ids = section.ids
        let selected = agenda.selected(type)
        let all = ids.isSubset(of: selected)
        let kinds: [AgendaEntry.Kind] = type == .event ? [.meeting, .invitation, .cancelled] : [.reminder]
        Card(padding: Card<EmptyView>.rows) {
            VStack(spacing: 0) {
                SettingRow(icon: section.icon, title: section.title, detail: section.selection(selected),
                           detailTone: section.blocked ? Theme.clayInk : Theme.inkSoft) {
                    if section.canRequest {
                        Button(selected.isEmpty ? "Choose lists…" : "Reconnect") {
                            review.ask(type, selectAll: false)
                        }.buttonStyle(.row)
                    } else if !ids.isEmpty {
                        Button(all ? "Deselect all" : "Select all") {
                            agenda.select(all ? [] : selected.union(ids), for: type)
                        }.buttonStyle(.row)
                    }
                }
                ForEach(section.names) { source in
                    RowDivider()
                    Toggle(isOn: Binding(get: { agenda.selected(type).contains(source.id) },
                                         set: { agenda.choose(source.id, type: type, on: $0) })) {
                        Text(verbatim: source.name).fixedSize(horizontal: false, vertical: true)
                    }
                    .toggleStyle(.checkbox)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Theme.gap).padding(.vertical, Theme.gapSnug)
                }
            }
        }
        if section.blocked {
            privacy(type == .event ? "Calendars" : "Reminders")
        }
        PaneSection("Alerts") {
            Card(padding: Card<EmptyView>.rows) {
                VStack(spacing: 0) {
                    ForEach(kinds, id: \.self) { kind in
                        if kind != kinds.first { RowDivider() }
                        SettingRow(icon: kind.icon, title: kind.name) {
                            agenda.alertToggle(kind)
                        }
                    }
                }
            }
            Text(type == .event ? "Boop uses a nearby calendar alert or gives you five minutes’ notice. All-day events stay quiet."
                                : "Timed reminders ring once when due. Overdue tasks stay quiet.")
                .caption().fixedSize(horizontal: false, vertical: true)
            Text("Today and the morning briefing include timed items from selected lists even when individual alerts are off.")
                .caption().fixedSize(horizontal: false, vertical: true)
        }
        if !agenda.events.isEmpty || !agenda.reminders.isEmpty {
            Button("Disconnect all calendars and reminder lists") { agenda.clearSources() }
                .buttonStyle(.wordLink)
        }
    }
}
