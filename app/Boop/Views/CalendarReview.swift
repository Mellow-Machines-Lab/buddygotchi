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
            PaneTitle("Mail, Calendar and Reminders") { model.pane = .settings }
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

    private var alertSound: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Alert sound", systemImage: "speaker.wave.2").font(.headline)
            Toggle("Speak short alerts", isOn: Binding(get: { agenda.spoken }, set: { agenda.setSpoken($0) }))
            Text("Each alert starts with a ding. Turn off speech for just the ding. Quiet and mute silence both.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Toggle("Explicit mail announcement", isOn: Binding(get: { agenda.explicitMail && agenda.swearing },
                                                               set: { agenda.setExplicit($0) }))
                .disabled(!agenda.swearing || !agenda.spoken)
            Text(agenda.swearing ? "Mail only. Uses strong language. Other alerts stay gentle." :
                 "To use strong language for mail, first turn on Swearing in Boop settings.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var appleMail: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Apple Mail", systemImage: "envelope").font(.headline)
                Spacer()
                if mail.enabled && !mail.needsAccess {
                    Button("Disconnect") { agenda.stopMail() }
                } else {
                    Button(mail.enabled ? "Reconnect" : "Connect Apple Mail") { mail.enable() }
                }
            }
            Text(verbatim: mail.connectionStatus).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if mail.enabled && mail.needsAccess {
                Button("Disconnect") { agenda.stopMail() }
            }
            Text("Keep Apple Mail open. Boop checks unread message IDs every 30 seconds. The first check is silent.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func sources(_ section: CalendarReview.Section) -> some View {
        let type = section.type
        let ids = section.ids
        let selected = agenda.selected(type)
        let count = selected.intersection(ids).count
        let all = count == ids.count
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(section.title, systemImage: type == .event ? "calendar" : "checklist").font(.headline)
                Spacer()
                if section.status == .notDetermined || section.status == .writeOnly {
                    Button("Choose lists…") {
                        expanded.insert(type)
                        review.ask(type, selectAll: false)
                    }
                    Button("Connect all") {
                        expanded.remove(type)
                        review.ask(type, selectAll: true)
                    }.buttonStyle(.borderedProminent)
                } else if !ids.isEmpty {
                    Button(all ? "Deselect all" : "Select all") {
                        agenda.select(all ? [] : selected.union(ids), for: type)
                    }
                }
            }
            if ids.isEmpty {
                Text(section.summary).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                DisclosureGroup(isExpanded: Binding(get: { expanded.contains(type) }, set: { show in
                    if show { expanded.insert(type) } else { expanded.remove(type) }
                })) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(section.names) { source in
                            Toggle(isOn: Binding(get: { agenda.selected(type).contains(source.id) },
                                                 set: { agenda.choose(source.id, type: type, on: $0) })) {
                                Text(verbatim: source.name)
                            }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                } label: {
                    Text("\(count) of \(ids.count) selected").foregroundStyle(.secondary)
                }
            }
        }
    }

    private var preferences: some View {
        Group {
            if !model.usingSimulator || !BoardWindow.shared.isShown {
                Text("Show Boop on this Mac to receive alerts.").font(.detail).foregroundStyle(Theme.clayInk)
            }
            appleMail
            Divider()
            Text("Connect all selects the current lists in that group. Each service needs separate permission. Titles stay on this Mac.")
                .font(.callout).fixedSize(horizontal: false, vertical: true).foregroundStyle(.secondary)
            ForEach(review.sections, id: \.type) { section in
                sources(section)
            }
            if review.sections.contains(where: { !$0.ids.isEmpty }) && (!agenda.events.isEmpty || !agenda.reminders.isEmpty) {
                Button("Disconnect all lists") { agenda.clearSources() }.disabled(review.busy)
            }
            Divider()
            alertSound
            Divider()
            Text("On Boop").font(.headline)
            ForEach(AgendaEntry.Kind.allCases, id: \.self) { kind in
                Toggle(isOn: Binding(get: { agenda.enabled.contains(kind) },
                                     set: { agenda.set(kind, on: $0) })) {
                    Label(kind.name, systemImage: kind.icon)
                }
            }
            Text("Meetings use a nearby calendar alert or a five-minute heads-up. Reminders appear once when due. The briefing and Today include timed items from your selected lists, even when individual cues are off. Tap a sign to open the app or see today’s schedule.")
                .fixedSize(horizontal: false, vertical: true).font(.callout).foregroundStyle(.secondary)
            Text("Revoke access in System Settings → Privacy & Security.")
                .font(.callout).foregroundStyle(.secondary)
        }
    }
}
