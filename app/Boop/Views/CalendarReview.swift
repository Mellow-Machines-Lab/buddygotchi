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

    @Published var schedule = false

    struct Source: Identifiable {
        let id: String
        let name: String
    }

    struct Section {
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

    func refresh() {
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
        let done: @Sendable (Bool, Error?) -> Void = { [weak self] granted, error in
            let didFail = error != nil
            Task { @MainActor in
                guard let self else { return }
                self.busy = false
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

    var detail: String? {
        switch self {
        case .meeting: "At its own Calendar alert, or five minutes before."
        case .reminder: "Once, when it's due."
        case .invitation, .cancelled: nil
        case .briefing: "Your lists' timed items, even with the others off."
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

struct CalendarReviewView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var review = CalendarReview.shared
    @ObservedObject private var agenda = AgendaController.shared
    @ObservedObject private var mail = AgendaController.shared.mail
    @ViewState private var expanded = Set<EKEntityType>()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PaneTitle("Mail, Calendar and Reminders") { model.goBack() }
                .disabled(review.requestingAccess)
            HStack {
                Picker("Personal alerts", selection: $review.schedule) {
                    Text("Alerts").tag(false)
                    Text("Today").tag(true)
                }.labelsHidden().pickerStyle(.segmented)
                Button("Refresh") { review.refresh() }.buttonStyle(.row)
            }
            .disabled(review.requestingAccess)
            .padding(.horizontal, Theme.gutter)
            .padding(.bottom, Theme.gapSnug)
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.gap) {
                    if review.schedule { schedule } else { preferences }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.gutter)
                .padding(.bottom, Theme.gutter)
                .disabled(review.requestingAccess)
            }
            if review.requestingAccess {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Waiting for macOS…").font(.detail)
                }.padding(.horizontal, Theme.gutter)
            }
        }
        .onAppear { review.enter() }
        .onDisappear { review.leave() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if model.pane == .alerts && !review.requestingAccess { review.refresh() }
        }
    }

    private var schedule: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Still ahead today").font(.title2.bold())
            if agenda.today.isEmpty {
                Text("No upcoming meetings or timed reminders from your selected lists.").foregroundStyle(.secondary)
            }
            ForEach(agenda.today, id: \.id) { row in
                Button { AgendaController.open(row.kind) } label: {
                    HStack {
                        Image(systemName: row.kind.icon).frame(width: 20)
                        Text(row.time, style: .time).monospacedDigit()
                        Text(verbatim: row.title.isEmpty ? row.kind.name : row.title).lineLimit(2) // cut: a long event title takes two lines at most
                        Spacer()
                        Image(systemName: "arrow.up.right").foregroundStyle(.secondary)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            Text("Select a row to open Calendar or Reminders.").font(.callout).foregroundStyle(.secondary)
        }
    }

    private var appleMail: some View {
        SettingRow(icon: "envelope", title: "Apple Mail",
                   detail: mail.enabled || mail.needsAccess || mail.asking ? mail.connectionStatus
                       : "\(model.name) tells you about mail that comes in from now on, while Apple Mail is open.") {
            HStack(spacing: Theme.gapSnug) {
                if mail.enabled { Button("Disconnect") { agenda.stopMail() }.buttonStyle(.row) }
                if !mail.enabled || mail.needsAccess {
                    Button(mail.enabled ? "Reconnect" : "Connect") { mail.enable() }.buttonStyle(.row)
                }
            }
        }
    }

    private func sources(_ section: CalendarReview.Section) -> some View {
        let type = section.type, ids = section.ids
        let selected = agenda.selected(type)
        let count = selected.intersection(ids).count
        let all = count == ids.count
        let open = expanded.contains(type)
        return SettingRow(icon: type == .event ? "calendar" : "checklist", title: section.title,
                          detail: ids.isEmpty ? section.summary : "\(count) of \(ids.count) selected") {
            HStack(spacing: Theme.gapSnug) {
                if section.status == .notDetermined || section.status == .writeOnly {
                    Button("Choose lists…") {
                        expanded.insert(type)
                        review.ask(type, selectAll: false)
                    }.buttonStyle(.row)
                    Button("Connect all") {
                        expanded.remove(type)
                        review.ask(type, selectAll: true)
                    }.buttonStyle(.rowFilled)
                } else if !ids.isEmpty {
                    Button(open ? "Done" : "Choose lists…") {
                        if open { expanded.remove(type) } else { expanded.insert(type) }
                    }.buttonStyle(.row)
                    Button(all ? "Deselect all" : "Select all") {
                        agenda.select(all ? [] : selected.union(ids), for: type)
                    }.buttonStyle(.row)
                }
            }
        } below: {
            if open {
                ForEach(section.names) { source in
                    Toggle(isOn: Binding(get: { agenda.selected(type).contains(source.id) },
                                         set: { agenda.choose(source.id, type: type, on: $0) })) {
                        Text(verbatim: source.name)
                    }
                }
            }
        }
    }

    @ViewBuilder private var preferences: some View {
        if !model.usingSimulator || !BoardWindow.shared.isShown {
            // The board has no room for a mail or a meeting: its body on the
            // screen shows them.
            HStack(alignment: .firstTextBaseline, spacing: Theme.gapSnug) {
                Text("\(model.name) shows these only while it lives on your screen.").font(.detail).foregroundStyle(Theme.clayInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if AppModel.offersSimulator {
                    Button(model.usingSimulator ? "Show it" : "Put it there") {
                        if model.usingSimulator { model.showSimulator() } else { model.useSimulator() }
                    }
                    .buttonStyle(.row)
                }
            }
        }
        PaneSection("Read from") {
            Card(padding: Card<EmptyView>.rows) {
                VStack(spacing: 0) {
                    appleMail
                    ForEach(review.sections, id: \.type) { section in
                        RowDivider()
                        sources(section)
                    }
                }
            }
            if review.sections.contains(where: { !$0.ids.isEmpty }) && !(agenda.alerts.calendars.isEmpty && agenda.alerts.reminders.isEmpty) {
                Button("Disconnect all lists") { agenda.clearSources() }.buttonStyle(.row).disabled(review.busy)
            }
            Text("Connect all picks every list you have now. Titles stay on this Mac. To take access away, open System Settings, Privacy & Security.")
                .caption().fixedSize(horizontal: false, vertical: true)
        }
        PaneSection("Tell me about") {
            Card(padding: Card<EmptyView>.rows) {
                VStack(spacing: 0) {
                    ForEach(AgendaEntry.Kind.allCases, id: \.self) { kind in
                        SwitchRow(icon: kind.icon, title: kind.name, detail: kind.detail,
                                  on: Binding(get: { agenda.alerts.kinds.contains(kind) }, set: { agenda.set(kind, on: $0) }))
                        RowDivider()
                    }
                    SwitchRow(icon: "speaker.wave.2", title: "Speak short alerts",
                              detail: "Each alert starts with a ding. Turn this off for the ding alone.",
                              on: Binding(get: { agenda.alerts.spoken }, set: { agenda.setSpoken($0) }))
                }
            }
        }
    }
}
