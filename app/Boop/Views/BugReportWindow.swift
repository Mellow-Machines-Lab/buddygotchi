import AppKit
import BoopKit
import SwiftUI

/// "Report a bug": a small window where the person says what went wrong
/// and sends it, with a snapshot of what Boop knew, to the people who make
/// Boop (`BugReportUpload`). Nothing leaves the Mac until they press Send,
/// and the window says what goes. "Save only" keeps the report on the Mac,
/// shown in Finder with its path copied, to hand to an agent.
@MainActor
final class BugReportModel: ObservableObject {
    enum Phase: Equatable {
        case writing
        case working
        /// It reached the team; `emailed` is false when their server kept
        /// it but its mail didn't go.
        case sent(id: String, emailed: Bool)
        /// It didn't go: why, and the zip to send by hand.
        case failed(String, zip: URL?)
    }

    @Published var note = ""
    @Published var contact = UserDefaults.standard.string(forKey: BugReportModel.contactKey) ?? ""
    @Published var phase = Phase.writing
    /// The last report saved, whole, on this Mac.
    @Published var folder: URL?
    static let contactKey = "bugReportContact"

    unowned let app: AppModel
    var close: () -> Void = {}

    init(app: AppModel) { self.app = app }

    /// Saves the report with what was written: by the running Boop, or
    /// from its folder when it couldn't start.
    private func save(_ done: @escaping @MainActor (URL?) -> Void) {
        let (note, contact) = (note.trimmingCharacters(in: .whitespacesAndNewlines), contact.trimmingCharacters(in: .whitespacesAndNewlines))
        UserDefaults.standard.set(contact, forKey: Self.contactKey)
        if let runtime = app.runtime {
            runtime.saveReport(note: note, contact: contact) { dir in Task { @MainActor in done(dir) } }
        } else if let stateDir = app.stateDir {
            let error = app.startError
            DispatchQueue.global(qos: .userInitiated).async {
                let dir = Runtime.saveReport(stateDir: stateDir, startError: error, note: note, contact: contact)
                Task { @MainActor in done(dir) }
            }
        } else {
            done(nil)
        }
    }

    func send() {
        guard phase != .working else { return }
        phase = .working
        save { [weak self] dir in
            guard let self else { return }
            guard let dir else { return self.phase = .failed("The report couldn't be saved.", zip: nil) }
            self.folder = dir
            BugReportUpload.deliver(dir) { result, zip in
                Task { @MainActor in
                    switch result {
                    case .success(let sent): self.phase = .sent(id: sent.id, emailed: sent.emailed)
                    case .failure(let failure): self.phase = .failed(failure.description, zip: zip)
                    }
                }
            }
        }
    }

    /// The report kept on this Mac only: shown in Finder, its path copied.
    func saveOnly() {
        guard phase != .working else { return }
        phase = .working
        save { [weak self] dir in
            guard let self else { return }
            self.phase = .writing
            guard let dir else { return NSSound.beep() }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(dir.path, forType: .string)
            NSWorkspace.shared.activateFileViewerSelecting([dir])
            self.close()
        }
    }

    func reveal(_ url: URL) { NSWorkspace.shared.activateFileViewerSelecting([url]) }

    /// A mail to the team in the person's own mail app, for a zip that
    /// didn't go: they attach the file Finder shows.
    func mailByHand(_ zip: URL?) {
        if let zip { reveal(zip) }
        var link = URLComponents(string: "mailto:\(BugReportUpload.teamAddress)")!
        link.queryItems = [URLQueryItem(name: "subject", value: "Boop bug report"),
                           URLQueryItem(name: "body", value: "\(note)\n\n(Attach the zip that Finder shows.)")]
        if let url = link.url { NSWorkspace.shared.open(url) }
    }
}

struct BugReportView: View {
    @ObservedObject var model: BugReportModel
    @FocusState private var writing: Bool

    static let size = CGSize(width: 460, height: 430)

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.gap) {
            switch model.phase {
            case .sent(let id, let emailed): sent(id: id, emailed: emailed)
            case .failed(let why, let zip): failed(why, zip: zip)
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
            TextField("Your name or email, if you'd like a reply (optional)", text: $model.contact)
                .textFieldStyle(.plain)
                .font(.body)
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, Theme.gapSnug)
                .frame(height: Theme.target + 4)
                .background(RoundedRectangle(cornerRadius: Theme.wellRadius).fill(Theme.lifted))
                .overlay(RoundedRectangle(cornerRadius: Theme.wellRadius).strokeBorder(Theme.hairlineStrong, lineWidth: 1))
            Text("Send goes to the people who make Boop, with a snapshot: \(model.app.name)'s logs and settings, what it remembers about you, and the last few days of what it saw (project folder names, tool names, short phrases from your prompts, words you said to it). No passwords, keys or files of yours.")
                .caption()
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            HStack(spacing: Theme.gapSnug) {
                Button("Save only") { model.saveOnly() }
                    .buttonStyle(.row)
                    .help("Keep the report on this Mac: shown in Finder, its path copied, to hand to an agent")
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                Button("Cancel") { model.close() }.buttonStyle(.row).keyboardShortcut(.cancelAction)
                Button(busy ? "Sending…" : "Send") { model.send() }
                    .buttonStyle(.rowFilled)
                    .keyboardShortcut(.return, modifiers: .command)
            }
            .disabled(busy)
        }
        .onAppear { writing = true }
    }

    @ViewBuilder private func sent(id: String, emailed: Bool) -> some View {
        Label("Sent. Thank you.", systemImage: "checkmark.circle.fill")
            .font(.bodyStrong).foregroundStyle(Theme.sageInk)
        Text("The Boop team has your report" + (model.contact.isEmpty ? "." : ", and can reply to you."))
            .font(.body).foregroundStyle(Theme.ink)
        Text("Report \(id.prefix(8))").caption().textSelection(.enabled)
        Spacer(minLength: 0)
        HStack(spacing: Theme.gapSnug) {
            if let folder = model.folder {
                Button("Show what was sent") { model.reveal(folder) }.buttonStyle(.row)
            }
            Spacer()
            Button("Done") { model.close() }.buttonStyle(.rowFilled).keyboardShortcut(.defaultAction)
        }
    }

    @ViewBuilder private func failed(_ why: String, zip: URL?) -> some View {
        Label("The report didn't go", systemImage: "exclamationmark.triangle.fill")
            .font(.bodyStrong).foregroundStyle(Theme.clayInk)
        Text(why).font(.body).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
        Text("It's saved on this Mac. You can try again, or email it to \(BugReportUpload.teamAddress).")
            .caption().fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        Spacer(minLength: 0)
        HStack(spacing: Theme.gapSnug) {
            if zip != nil || model.folder != nil {
                Button("Email it instead") { model.mailByHand(zip) }.buttonStyle(.row)
                    .help("Shows the file in Finder and opens a mail to the Boop team: attach the file")
            }
            Spacer()
            Button("Close") { model.close() }.buttonStyle(.row).keyboardShortcut(.cancelAction)
            Button("Try again") { model.send() }.buttonStyle(.rowFilled).keyboardShortcut(.defaultAction)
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

    /// Closed: the next one starts afresh, but while a send is under way.
    func windowWillClose(_ notification: Notification) {
        guard model?.phase != .working else { return }
        (window, model) = (nil, nil)
    }
}
