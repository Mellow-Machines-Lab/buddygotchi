import AppKit
import BoopKit
import EventKit
import SwiftUI

/// The two explicit access buttons are the only permission prompts.
@MainActor
final class CalendarReview: NSObject, ObservableObject, NSWindowDelegate {
    static let shared = CalendarReview()
    private var window: NSWindow?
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

    // Opening this window never initiates a permission request.
    func show(schedule: Bool = false) {
        self.schedule = schedule
        if window == nil {
            let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 495, height: 630),
                                 styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            panel.title = "Boop · Mail, Calendar and Reminders"
            panel.isReleasedWhenClosed = false
            panel.isRestorable = false
            panel.contentView = NSHostingView(rootView: CalendarReviewView(review: self))
            panel.contentMinSize = NSSize(width: 435, height: 400)
            panel.center()
            panel.delegate = self
            window = panel
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        refresh()
    }

    func windowWillClose(_ notification: Notification) {
        sections = []
        store = nil
        window = nil
    }

    func close() { window?.performClose(nil) }

    func refresh() {
        guard window != nil, !busy else { return }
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
        guard !busy, let store, let panel = window else { return }
        let status = EKEventStore.authorizationStatus(for: type)
        guard status == .notDetermined || status == .writeOnly else {
            refresh()
            return
        }
        busy = true
        let done: @Sendable (Bool, Error?) -> Void = { [weak self, weak panel] granted, error in
            let didFail = error != nil
            Task { @MainActor in
                guard let self else { return }
                self.busy = false
                guard let panel, self.window === panel else { self.refresh(); return }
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

private struct CalendarReviewView: View {
    @ObservedObject var review: CalendarReview
    @ObservedObject private var agenda = AgendaController.shared
    @ObservedObject private var mail = AgendaController.shared.mail
    @ViewState private var expanded = Set<EKEntityType>()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Calendar and Reminders", selection: $review.schedule) {
                Text("Alerts").tag(false)
                Text("Today").tag(true)
            }.labelsHidden().pickerStyle(.segmented)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if review.schedule { schedule } else { preferences }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 8)
            }
            Divider()
            HStack {
                if review.busy { ProgressView().controlSize(.small); Text("Waiting for macOS…") }
                Spacer()
                Button("Refresh") { review.refresh() }.disabled(review.busy)
                Button("Done") { review.close() }.keyboardShortcut(.defaultAction)
            }
        }.padding(20).frame(minWidth: 435, minHeight: 400)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            review.refresh()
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
                        Text(verbatim: row.title.isEmpty ? row.kind.name : row.title).lineLimit(2)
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
                if mail.enabled {
                    Button("Disconnect") { agenda.stopMail() }
                } else {
                    Button("Connect Apple Mail") { mail.enable() }
                }
            }
            Text(verbatim: mail.status).foregroundStyle(.secondary)
            Text("Keep Mail open. Boop checks new unread mail every 30 seconds and gets only message IDs. The first check is silent.")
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
        }.disabled(review.busy)
    }

    private var preferences: some View {
        Group {
            Text("What should I watch?").font(.title2.bold())
            appleMail
            Divider()
            Text("Connect all selects the current lists after you allow access. Boop only reads them. Titles stay on this Mac.")
                .font(.callout).fixedSize(horizontal: false, vertical: true).foregroundStyle(.secondary)
            ForEach(review.sections, id: \.type) { section in
                sources(section)
            }
            if !agenda.events.isEmpty || !agenda.reminders.isEmpty {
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
