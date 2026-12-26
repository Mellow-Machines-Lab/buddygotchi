import BoopKit
import SwiftUI

/// What Boop knows: the written memory as it is, a heading for each part
/// that has any, and the recent days last. Each note has a pin, which keeps
/// it from aging and from the dream's edits, and a bin, which says
/// "Forgotten. Undo" in the note's place for a few seconds before it's gone
/// for good. It reads what `Runtime.Status` read through the memory store,
/// so it follows a dream's write as the status does.
struct MemoryPane: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var forgets = PendingForgets.shared
    /// "Forget about me" was pressed once: it asks before it forgets.
    @ViewState private var confirmingForget = false
    /// Your city as you type it; nil while the row only says it.
    @ViewState private var cityDraft: String?
    @FocusState private var cityFocused: Bool

    var body: some View {
        SettingsPage(model: model, title: "What \(model.name) knows") {
            if let status = model.status { content(status) }
        }
    }

    @ViewBuilder private func content(_ status: Runtime.Status) -> some View {
        let notes = status.notes.filter { forgets.gone[$0.id] != $0.text }
        if notes.isEmpty, status.recently.isEmpty {
            Text("Nothing yet. \(model.name) learns while it sleeps.").font(.deskRow).foregroundStyle(Theme.inkSoft)
        }
        ForEach(WrittenMemory.Section.allCases, id: \.self) { section in
            let own = Self.pinnedFirst(notes.filter { $0.section == section })
            if !own.isEmpty {
                DeskPart(section.heading.replacingOccurrences(of: "Boop", with: model.name), spacing: Theme.gapTight) { ForEach(own, id: \.id, content: row) }
            }
        }
        DeskRows {
            if !status.recently.isEmpty { Recently(days: status.recently) }
            if let tool = status.settings.writer ?? status.writerTools.first {
                SwitchRow(title: "Learns at night", on: Binding(get: { status.settings.dreams }, set: { on in model.change { $0.dreams = on } }))
                    .help("Asks your \(tool.title) once a night what is worth keeping")
            }
            cityRow(status.settings)
        }
        VStack(spacing: Theme.gapTight) {
            if !notes.isEmpty || !status.recently.isEmpty { forgetAll }
            Text("It stays on this Mac. Only your agents read it.").font(.deskSub).foregroundStyle(Theme.inkSoft)
        }
        .frame(maxWidth: .infinity)
    }

    /// Where you are, for the weather: the city you typed, or a guess. An
    /// empty one goes back to the guess.
    private func cityRow(_ settings: AppSettings) -> some View {
        let lost = settings.weatherNotFound
        let known = settings.weatherCity.map { settings.weatherPlace?.found ?? $0 } ?? settings.weatherGuess?.found
        return DeskRow(title: cityDraft == nil ? "Your city, for the weather" : "Your city", sub: lost.map { "Can’t find “\($0)”" }, trouble: lost != nil) {
            if let draft = cityDraft {
                RowField(title: "City", text: Binding(get: { draft }, set: { cityDraft = $0 }), focus: $cityFocused, submit: saveCity)
                    .frame(width: 150)
                    .onExitCommand { cityDraft = nil }
                Button("Save", action: saveCity).buttonStyle(.deskSmall(.ink))
            } else {
                Button {
                    cityDraft = settings.weatherCity ?? ""
                    cityFocused = true
                } label: { Opens(value: lost == nil ? known ?? "Add" : "Change") }
                .buttonStyle(.plain)
                .help(settings.weatherCity == nil && known != nil ? "A guess. Click to change it" : "Change your city")
            }
        }
    }

    private func saveCity() {
        guard let draft = cityDraft else { return }
        model.change { $0.weatherCity = draft }
        cityDraft = nil
    }

    /// Forgetting it all, which asks first.
    @ViewBuilder private var forgetAll: some View {
        if confirmingForget {
            VStack(spacing: Theme.gapSnug) {
                Text("Forget the notes about you and your work, and your recent days? This can’t be undone.")
                    .font(.deskLine).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                AreYouSure(yes: "Forget", no: "Keep it") {
                    model.runtime?.forgetAboutYou()
                    confirmingForget = false
                } keep: { confirmingForget = false }
            }
        } else {
            QuietDanger(title: "Forget everything") { confirmingForget = true }
                .help("Forget the notes about you and your work, and your recent days")
        }
    }

    /// A section's notes, the pinned ones first, each kind in its order.
    static func pinnedFirst(_ notes: [WrittenMemory.Note]) -> [WrittenMemory.Note] {
        notes.filter(\.pinned) + notes.filter { !$0.pinned }
    }

    @ViewBuilder private func row(_ note: WrittenMemory.Note) -> some View {
        if forgets.pending.contains(note.id) {
            DeskRow(title: "Forgotten") { Button("Undo") { forgets.undo(note.id) }.buttonStyle(.deskSmall(.soft)) }
        } else {
            NoteRow(note: note) { model.runtime?.pinNote(note.id, !note.pinned) } forget: { forgets.forget(note.id, text: note.text, runtime: model.runtime) }
        }
    }

    /// The recent days are open, on a page they fold on.
    static let recentKey = "memory.recent"
}

/// A note. Pointed at, it can be kept for good or forgotten; a kept one
/// always shows its pin.
private struct NoteRow: View {
    let note: WrittenMemory.Note
    let pin: () -> Void, forget: () -> Void
    @ViewState private var pointed = false

    var body: some View {
        HStack(alignment: .top, spacing: Theme.gapSnug) {
            Text(note.text).font(.deskRow).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 0) {
                Button(action: forget) { Image(systemName: "trash") }
                    .help("Forget it")
                    .accessibilityLabel("Forget")
                    .opacity(pointed ? 1 : 0)
                Button(action: pin) {
                    Image(systemName: note.pinned ? "pin.fill" : "pin")
                        .foregroundStyle(note.pinned ? AnyShapeStyle(Theme.ring) : AnyShapeStyle(.foreground))
                }
                .help(note.pinned ? "Let it fade like the others" : "Keep it for good")
                .accessibilityLabel(note.pinned ? "Unpin" : "Pin")
                .opacity(pointed || note.pinned ? 1 : 0)
            }
            .buttonStyle(.quietIcon)
            // The icons end on the page's edge, and stand on the first line.
            .padding(.trailing, -6).padding(.top, -3).padding(.bottom, -5)
        }
        .padding(.vertical, 9)
        .frame(minHeight: Theme.row)
        .background { if pointed { Rectangle().fill(Theme.raised).padding(.horizontal, -Theme.deskGutter) } }
        .overlay(alignment: .top) { Hairline() }
        .contentShape(Rectangle())
        .onHover { pointed = $0 }
    }
}

/// Its last few days, behind a click.
private struct Recently: View {
    let days: [Runtime.Status.DayLine]
    @ObservedObject private var open = OpenDetails.shared

    var body: some View {
        let shown = open.texts.contains(MemoryPane.recentKey)
        Button { withAnimation(.boopSettle) { open.toggle(MemoryPane.recentKey) } } label: {
            DeskRow(title: "Recently") {
                Image(systemName: "chevron.right").rotationEffect(.degrees(shown ? 90 : 0))
                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.inkSoft)
            }
        }
        .buttonStyle(.plain)
        if shown { ForEach(days) { DeskRow(title: $0.line, sub: $0.when) { EmptyView() }.textSelection(.enabled) } }
    }
}

/// The notes forgotten from the pane that can still be undone: each waits
/// a few seconds, then the runtime forgets it for good. Shared, as
/// `OpenDetails` is, because FittedScroll lays the pane out more than once
/// and each copy must show the same rows. A forget still waiting when the
/// app quits is not made: the note stays.
@MainActor
final class PendingForgets: ObservableObject {
    static let shared = PendingForgets()
    /// How long "Forgotten. Undo" stays before the forget is made.
    static let wait: Duration = .seconds(5)

    /// Forgotten, and still to be undone.
    @Published private(set) var pending: Set<Int> = []
    /// Forgotten for good, by id, with the text that was forgotten: hidden
    /// until the status no longer has them. The text keeps a new note that
    /// takes a forgotten one's id (ids are the highest + 1) from hiding too.
    @Published private(set) var gone: [Int: String] = [:]
    private var timers: [Int: Task<Void, Never>] = [:]

    func forget(_ id: Int, text: String, runtime: Runtime?) {
        pending.insert(id)
        timers[id]?.cancel()
        timers[id] = Task { [weak self] in
            try? await Task.sleep(for: Self.wait)
            guard let self, !Task.isCancelled, self.pending.contains(id) else { return }
            self.pending.remove(id)
            self.gone[id] = text
            self.timers[id] = nil
            runtime?.forgetNote(id)
        }
    }

    func undo(_ id: Int) {
        timers.removeValue(forKey: id)?.cancel()
        pending.remove(id)
    }

    /// Shows `id` as forgotten and waiting, with no timer, for a snapshot.
    func show(_ id: Int) { pending.insert(id) }
    /// Forgets every pending forget, made or not, for the next snapshot.
    func reset() {
        timers.values.forEach { $0.cancel() }
        (timers, pending, gone) = ([:], [], [:])
    }
}
