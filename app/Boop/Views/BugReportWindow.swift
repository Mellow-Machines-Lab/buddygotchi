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
            guard let dir else { return self.phase = .failed("The report couldn't be saved.") }
            self.folder = dir
            DispatchQueue.global(qos: .userInitiated).async {
                let zip = try? BugReportZip.pack(dir).zip
                Task { @MainActor in
                    guard let zip else { return self.phase = .failed("The report is saved, but it couldn't be zipped. Zip its folder yourself and email that.") }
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
        VStack(alignment: .leading, spacing: Theme.gap) {
            switch model.phase {
            case .ready(let zip): ready(zip)
            case .failed(let why): failed(why)
            default: form
            }
        }
        .padding(Theme.gutter)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background(Theme.paper)
    }

    private var busy: Bool { model.phase == .working }

    private var form: some View {
        Group {
            VStack(alignment: .leading, spacing: Theme.gapTight) {
                Text("What went wrong?").font(.bodyStrong).foregroundStyle(Theme.ink)
                Text("What you did, what you expected, and what \(model.app.name) did instead.").caption()
            }
            TextEditor(text: $model.note)
                .font(.body)
                .foregroundStyle(Theme.ink)
                .scrollContentBackground(.hidden)
                .padding(Theme.gapSnug)
                .background(RoundedRectangle(cornerRadius: Theme.wellRadius).fill(Theme.lifted))
                .overlay(RoundedRectangle(cornerRadius: Theme.wellRadius).strokeBorder(Theme.hairlineStrong, lineWidth: 1))
                .focused($writing)
                .frame(minHeight: 110)
                .accessibilityLabel("What went wrong")
            Text("\(model.app.name) makes a zip on this Mac and opens an email to the Boop team for you to attach it to. Nothing is sent until you send that email. The zip holds \(model.app.name)'s logs and settings, what it remembers about you, and the last few days of what it saw (project folder names, tool names, short phrases from your prompts, words you said to it). No passwords, keys or files of yours.")
                .caption()
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            HStack(spacing: Theme.gapSnug) {
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                Button("Cancel") { model.close() }.buttonStyle(.row).keyboardShortcut(.cancelAction)
                Button(busy ? "Making it…" : "Make the report") { model.make() }
                    .buttonStyle(.rowFilled)
                    .keyboardShortcut(.return, modifiers: .command)
            }
            .disabled(busy)
        }
        .onAppear { writing = true }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.gapSnug) {
            Text("\(n)").font(.bodyStrong).foregroundStyle(Theme.inkSoft).frame(width: Theme.gap, alignment: .leading)
            Text(text).font(.body).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        }
    }

    @ViewBuilder private func ready(_ zip: URL) -> some View {
        Label("Your report is ready to email", systemImage: "checkmark.circle.fill")
            .font(.bodyStrong).foregroundStyle(Theme.sageInk)
        VStack(alignment: .leading, spacing: Theme.gapSnug) {
            step(1, "Finder is showing the report, a zip.")
            step(2, "An email to \(BugReportZip.teamAddress) is open, with what you wrote.")
            step(3, "Drag the zip from Finder into the email, then send it.")
        }
        Text("No email opened? Write to \(BugReportZip.teamAddress) from any mail and attach \(zip.lastPathComponent).")
            .caption().fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        Spacer(minLength: 0)
        HStack(spacing: Theme.gapSnug) {
            Button("Show the zip") { model.reveal(zip) }.buttonStyle(.row)
            Button("Open the email") { model.email(zip) }.buttonStyle(.row)
            Spacer()
            Button("Done") { model.close() }.buttonStyle(.rowFilled).keyboardShortcut(.defaultAction)
        }
    }

    @ViewBuilder private func failed(_ why: String) -> some View {
        Label("The report wasn't made", systemImage: "exclamationmark.triangle.fill")
            .font(.bodyStrong).foregroundStyle(Theme.clayInk)
        Text(why).font(.body).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 0)
        HStack(spacing: Theme.gapSnug) {
            if let folder = model.folder {
                Button("Show its folder") { model.reveal(folder) }.buttonStyle(.row)
            }
            Spacer()
            Button("Close") { model.close() }.buttonStyle(.row).keyboardShortcut(.cancelAction)
            Button("Try again") { model.make() }.buttonStyle(.rowFilled).keyboardShortcut(.defaultAction)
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
