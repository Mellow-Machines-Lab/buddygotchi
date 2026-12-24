import BoopKit
import SwiftUI

/// What Boop knows, inside the popover: the written memory as it is, one
/// card for its notes with a heading for each section that has any, and
/// Recently in a card of its own. Each note has a pin, which keeps it from
/// aging and from the dream's edits, and Forget, which says "Forgotten.
/// Undo" in the note's place for a few seconds before it forgets it for
/// good. It reads what `Runtime.Status` read through the memory store, so
/// it follows a dream's write as the status does. The Boop tab's peek
/// opens it.
struct MemoryPane: View {
    @ObservedObject var model: AppModel
    var maxHeight: CGFloat
    @ObservedObject private var forgets = PendingForgets.shared
    /// "Forget about me" was pressed once: it asks before it forgets.
    @ViewState private var confirmingForget = false
    /// Your city as you type it; nil while the row only says it.
    @ViewState private var cityDraft: String?
    @FocusState private var cityFocused: Bool

    /// The room the caption under the scroll takes from it.
    private static let captionRoom: CGFloat = 44

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PaneTitle("What \(model.name) knows") { model.goBack() }
            FittedScroll(maxHeight: maxHeight - (model.status != nil ? Self.captionRoom : 0)) {
                VStack(alignment: .leading, spacing: Theme.gapSection) {
                    content
                }
                .padding(.horizontal, Theme.gutter)
                .padding(.bottom, Theme.gap)
            }
            // Pinned at the pane's foot, over the popover's footer, and only
            // while there's a memory it's true of.
            if let status = model.status {
                Text(WrittenMemory.readers(name: model.name, found: status.writerTools, writer: status.settings.writer,
                                           dreams: status.settings.dreams))
                    .caption()
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Theme.gutter + Theme.hair)
                    .padding(.top, Theme.gapTight)
                    .padding(.bottom, Theme.gap)
            }
        }
    }

    @ViewBuilder private var content: some View {
        if let status = model.status {
            Card(padding: Card<EmptyView>.rows) {
                VStack(alignment: .leading, spacing: 0) {
                    cityRow(status.settings)
                    if let tool = status.settings.writer ?? status.writerTools.first {
                        Hairline()
                        dreamRow(status.settings, asks: tool)
                    }
                }
            }
            let notes = status.notes.filter { forgets.gone[$0.id] != $0.text }
            if notes.isEmpty, status.recently.isEmpty {
                NoteCard("\(model.name) is still getting to know you. What it learns shows here after it dreams.")
            } else {
                if !notes.isEmpty { noteCard(notes) }
                if !status.recently.isEmpty {
                    PaneSection("Recently") { days(status.recently) }
                }
                forgetAll
            }
        } else {
            Card {
                Label("\(model.name) isn't running, so its memory can't be read now.", systemImage: "exclamationmark.triangle")
                    .font(.body).foregroundStyle(Theme.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Whether a dream may use your plan: the one thing Boop asks of your
    /// agent tool in Standard.
    private func dreamRow(_ settings: AppSettings, asks tool: WriterTool) -> some View {
        SettingRow(icon: "moon.zzz", title: "Learns at night",
                   detail: settings.dreams ? "While \(model.name) sleeps, it asks your \(tool.title) one question, on your plan, and writes these notes."
                       : "Off. \(model.name) asks \(tool.title) nothing at night, and learns nothing new.") {
            Toggle("Learns at night", isOn: Binding(get: { settings.dreams }, set: { on in model.change { $0.dreams = on } }))
                .toggleStyle(.boop).labelsHidden()
        }
    }

    /// Where you are, for the weather: the city you typed, or a guess, and
    /// Change to put it right. An empty one goes back to the guess.
    @ViewBuilder private func cityRow(_ settings: AppSettings) -> some View {
        let lost = settings.weatherNotFound
        let known = settings.weatherCity.map { settings.weatherPlace?.found ?? $0 } ?? settings.weatherGuess?.found
        let title = lost != nil ? "Can't find “\(lost!)”" : known.map { "You're in \($0)" } ?? "Where are you?"
        let detail = lost != nil ? "Try another spelling?"
            : known == nil ? "Add your city, and \(model.name) notices rain, snow and heat."
            : settings.weatherCity == nil ? "A guess, so \(model.name) notices rain, snow and heat."
            : "So \(model.name) notices rain, snow and heat."
        SettingRow(icon: "cloud.sun", title: title, detail: detail, detailTone: lost != nil ? Theme.clayInk : Theme.inkSoft) {
            if cityDraft == nil {
                Button(known == nil && lost == nil ? "Add" : "Change") {
                    cityDraft = settings.weatherCity ?? ""
                    cityFocused = true
                }
                .buttonStyle(.row)
                .accessibilityLabel("Change your city")
            }
        } below: {
            if let draft = cityDraft {
                HStack(spacing: Theme.gapSnug) {
                    RowField(title: "City", text: Binding(get: { draft }, set: { cityDraft = $0 }), focus: $cityFocused, submit: saveCity)
                    Button("Save", action: saveCity).buttonStyle(.row)
                    Button("Cancel") { cityDraft = nil }.buttonStyle(.quiet).font(.detailStrong)
                }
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
            VStack(alignment: .leading, spacing: 0) {
                Text("Forget the notes about you and your work, and your recent days? This can't be undone.")
                    .font(.detail).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: Theme.gutter) {
                    Button("Forget") {
                        model.runtime?.forgetAboutYou()
                        confirmingForget = false
                    }
                    .buttonStyle(.wordLink(Theme.clayInk))
                    Button("Keep it") { confirmingForget = false }.buttonStyle(.wordLink(Theme.inkSoft))
                }
            }
        } else {
            Button("Forget about me…") { confirmingForget = true }
                .buttonStyle(.wordLink(Theme.clayInk))
                .help("Forget the notes about you and your work, and your recent days")
        }
    }

    /// One card for every section with notes: its heading inside, its
    /// notes pinned first, a hairline between sections.
    private func noteCard(_ notes: [WrittenMemory.Note]) -> some View {
        let sections = WrittenMemory.Section.allCases.filter { section in notes.contains { $0.section == section } }
        return Card(padding: Card<EmptyView>.rows) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(sections.enumerated()), id: \.element) { i, section in
                    if i > 0 { Hairline() }
                    VStack(alignment: .leading, spacing: 0) {
                        SectionLabel(section.heading.replacingOccurrences(of: "Boop", with: model.name))
                            .padding(.top, Theme.gap).padding(.bottom, Theme.gapTight)
                        ForEach(Self.pinnedFirst(notes.filter { $0.section == section }), id: \.id) { note in
                            row(note)
                        }
                    }
                    .padding(.bottom, Theme.gapTight)
                }
            }
        }
    }

    /// A section's notes, the pinned ones first, each kind in its order.
    static func pinnedFirst(_ notes: [WrittenMemory.Note]) -> [WrittenMemory.Note] {
        notes.filter(\.pinned) + notes.filter { !$0.pinned }
    }

    @ViewBuilder private func row(_ note: WrittenMemory.Note) -> some View {
        if forgets.pending.contains(note.id) {
            HStack(spacing: Theme.gapSnug) {
                Text("Forgotten.").font(.body).foregroundStyle(Theme.inkSoft)
                Button("Undo") { forgets.undo(note.id) }
                    .buttonStyle(.wordLink)
                Spacer(minLength: 0)
            }
            .padding(.leading, Theme.gap).padding(.trailing, Theme.gapTight)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(note.text).font(.body).fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .padding(.vertical, Theme.gapTight)
                Spacer(minLength: Theme.gapTight)
                Button { model.runtime?.pinNote(note.id, !note.pinned) } label: {
                    Image(systemName: note.pinned ? "pin.fill" : "pin")
                        // A pinned pin in ink; the style's soft ink for the rest.
                        .foregroundStyle(note.pinned ? AnyShapeStyle(Theme.ink) : AnyShapeStyle(.foreground))
                }
                .buttonStyle(.quietIcon)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
                .help(note.pinned ? "Let it fade like the others" : "Keep it for good")
                .accessibilityLabel(note.pinned ? "Unpin" : "Pin")
                Button { forgets.forget(note.id, text: note.text, runtime: model.runtime) } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.quietIcon)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
                .help("Forget it")
                .accessibilityLabel("Forget")
            }
            // The icons' ink lines up with the card's padding.
            .padding(.leading, Theme.gap).padding(.trailing, Theme.gapTight)
        }
    }

    private func days(_ lines: [Runtime.Status.DayLine]) -> some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.gapSnug) {
                ForEach(lines) { entry in
                    DayRow(entry: entry, selectable: true)
                }
            }
        }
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
