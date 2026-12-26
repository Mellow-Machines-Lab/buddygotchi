import AppKit
import BoopKit
import SwiftUI

/// "Report a bug": a small window where the person says what went wrong,
/// and Boop makes a zip of what it knew for them to email to the people
/// who make Boop. Boop sends nothing itself: it shows the zip in Finder
/// and opens an email to the team in the person's own mail app, with what
/// they wrote, for them to drag the zip into and send.
@MainActor
final class BugReportModel: ObservableObject {
    enum Phase: Equatable {
        case writing
        case working
        /// The zip is made, shown in Finder, and the email is open.
        case ready(zip: URL)
        case failed(String)
    }

    @Published var note = ""
    @Published var phase = Phase.writing
    /// The report saved, whole, on this Mac: the zip's folder.
    @Published var folder: URL?

    unowned let app: AppModel
    var close: () -> Void = {}
    /// Opens a link or shows a file: the real ones, but in a test.
    var open: (URL) -> Void = { NSWorkspace.shared.open($0) }
    var reveal: (URL) -> Void = { NSWorkspace.shared.activateFileViewerSelecting([$0]) }

    init(app: AppModel) { self.app = app }

    private var words: String { note.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Saves the report with what was written: by the running Boop, or
    /// from its folder when it couldn't start.
    private func save(_ done: @escaping @MainActor (URL?) -> Void) {
        let note = words
        if let runtime = app.runtime {
            runtime.saveReport(note: note) { dir in Task { @MainActor in done(dir) } }
        } else if let stateDir = app.stateDir {
            let error = app.startError
            DispatchQueue.global(qos: .userInitiated).async {
                let dir = Runtime.saveReport(stateDir: stateDir, startError: error, note: note)
                Task { @MainActor in done(dir) }
            }
        } else {
            done(nil)
        }
    }

    /// Makes the report and its zip, shows the zip in Finder and opens the
    /// email to the team.
    func make() {
        guard phase != .working else { return }
        phase = .working
        save { [weak self] dir in
            guard let self else { return }
            guard let dir else { return self.phase = .failed("Your words are still here. Try again.") }
            self.folder = dir
            DispatchQueue.global(qos: .userInitiated).async {
                let zip = try? BugReportZip.pack(dir).zip
                Task { @MainActor in
                    guard let zip else { return self.phase = .failed("It’s saved on this Mac. Zip its folder yourself, and email that.") }
                    self.phase = .ready(zip: zip)
                    self.reveal(zip)
                    self.email(zip)
                }
            }
        }
    }

    func email(_ zip: URL) { open(BugReportZip.mail(note: words, zip: zip.lastPathComponent)) }
}

struct BugReportView: View {
    @ObservedObject var model: BugReportModel
    @FocusState private var writing: Bool

    static let size = CGSize(width: 460, height: 400)

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.gapMid) {
            switch model.phase {
            case .ready(let zip): ready(zip)
            case .failed(let why): failed(why)
            default: form
            }
        }
        .padding(.horizontal, Theme.deskGutter).padding(.top, 14).padding(.bottom, 18)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background(Theme.paper)
        .boopWindow(model.app.color)
    }

    private var busy: Bool { model.phase == .working }

    private func heading(_ title: String, _ line: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.deskHeading).foregroundStyle(Theme.ink)
            Text(line).caption().fixedSize(horizontal: false, vertical: true)
        }
    }

    /// A row of what the zip holds, or never does.
    private func holds(_ name: String, _ what: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.gap) {
            Text(name).font(.body).foregroundStyle(Theme.ink).frame(width: 134, alignment: .leading)
            Text(what).caption().fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 10)
    }

    private var form: some View {
        Group {
            heading("What went wrong?", "What you did, what you expected, and what \(model.app.name) did instead.")
            TextEditor(text: $model.note)
                .font(.body)
                .foregroundStyle(Theme.ink)
                .scrollContentBackground(.hidden)
                .padding(.horizontal, 7).padding(.vertical, 10)
                .fieldBox(radius: Theme.wellRadius, focus: $writing)
                .frame(height: 112)
                .accessibilityLabel("What went wrong")
            VStack(spacing: 0) {
                holds("Goes in the zip", "Logs, settings, what \(model.app.name) remembers of you, and a few days of what it saw: project and tool names, short bits of your prompts, your words to it")
                Hairline()
                holds("Never", "Passwords, keys or your files")
            }
            Spacer(minLength: 0)
            HStack(spacing: Theme.gapSnug) {
                Text("Nothing leaves until you send it.").caption()
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                Button("Cancel") { model.close() }.buttonStyle(.deskSmall(.soft)).keyboardShortcut(.cancelAction)
                Button(busy ? "Making it…" : "Make the report") { model.make() }
                    .buttonStyle(.deskSmall(.ink))
                    .keyboardShortcut(.return, modifiers: .command)
            }
            .disabled(busy)
        }
        .onAppear { writing = true }
    }

    /// What's left to do, with its button beside it.
    private func step(_ n: Int, _ text: String, _ button: String, _ act: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Text("\(n)").font(.detail.weight(.semibold)).foregroundStyle(Theme.ink)
                .frame(width: 20, height: 20).background(Theme.well, in: Circle())
            Text(text).font(.body).foregroundStyle(Theme.ink)
            Spacer()
            Button(button, action: act).buttonStyle(.deskSmall(.soft))
        }
        .frame(height: 46)
    }

    @ViewBuilder private func ready(_ zip: URL) -> some View {
        heading("Your report is ready", "Two things left to do.")
        VStack(spacing: 0) {
            step(1, "Drag the zip into the email", "Show the zip") { model.reveal(zip) }
            Hairline()
            step(2, "Send it", "Open the email") { model.email(zip) }
        }
        Text("No email open? Write to \(BugReportZip.teamAddress)\nand attach \(zip.lastPathComponent).")
            .caption().fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        Spacer(minLength: 0)
        HStack {
            Spacer()
            Button("Done") { model.close() }.buttonStyle(.deskSmall(.ink)).keyboardShortcut(.defaultAction)
        }
    }

    @ViewBuilder private func failed(_ why: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "exclamationmark.circle").font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.clayInk).accessibilityHidden(true)
            heading("The report wasn’t \(model.folder == nil ? "saved" : "zipped")", why)
        }
        Spacer(minLength: 0)
        HStack(spacing: Theme.gapSnug) {
            if let folder = model.folder {
                Button("Show its folder") { model.reveal(folder) }.buttonStyle(.deskSmall(.soft))
            }
            Spacer()
            Button("Close") { model.close() }.buttonStyle(.deskSmall(.soft)).keyboardShortcut(.cancelAction)
            Button("Try again") { model.make() }.buttonStyle(.deskSmall(.ink)).keyboardShortcut(.defaultAction)
        }
    }
}

/// The one "Report a bug" window.
@MainActor
final class BugReportWindow: NSObject, NSWindowDelegate {
    static let shared = BugReportWindow()
    private var window: NSWindow?
    private var model: BugReportModel?

    /// Shows the window in front; a report half written stays as it was.
    func show(app: AppModel) {
        if window == nil {
            let model = BugReportModel(app: app)
            model.close = { [weak self] in self?.window?.close() }
            let window = NSWindow(contentViewController: NSHostingController(rootView: BugReportView(model: model)))
            window.styleMask = [.titled, .closable]
            window.title = "Report a bug"
            window.isReleasedWhenClosed = false
            window.setContentSize(BugReportView.size)
            window.center()
            window.delegate = self
            (self.window, self.model) = (window, model)
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    /// Closed: the next one starts afresh, but while a report is being made.
    func windowWillClose(_ notification: Notification) {
        guard model?.phase != .working else { return }
        (window, model) = (nil, nil)
    }
}
