import BoopKit
import SwiftUI

/// A key pasted in Settings, under Lively: a row like the others, the field
/// under its words, and where to get one. It reads what the Keychain holds
/// off the main thread, since a Keychain prompt would freeze the popover.
struct KeyRow: View {
    let title: String
    let detail: String
    /// What's wrong with the saved key, in place of `detail`.
    var trouble: String?
    let docs: (title: String, url: URL)
    let read: @Sendable () -> String?
    let save: (String) async -> Bool
    @ViewState private var apiKey = ""
    /// The key the Keychain holds, as far as this row knows: nil until
    /// it's read.
    @ViewState private var savedKey: String?
    /// Typed in before the Keychain answered, which mustn't overwrite it.
    @ViewState private var keyEdited = false
    @ViewState private var keyFailed = false
    @FocusState private var keyFocused: Bool

    /// The field holds the key the Keychain has.
    private var keySaved: Bool {
        guard let savedKey, !savedKey.isEmpty else { return false }
        return Keychain.cleaned(apiKey) == savedKey
    }

    /// Something to save: a new key, or a blank field over a saved one.
    private var canSaveKey: Bool {
        guard let savedKey else { return false }
        let key = Keychain.cleaned(apiKey)
        return key != savedKey && !(key.isEmpty && savedKey.isEmpty)
    }

    private func saveKey() {
        let key = Keychain.cleaned(apiKey)
        Task {
            if await save(key) {
                savedKey = key
                apiKey = key
                keyFailed = false
            } else {
                keyFailed = true
            }
        }
    }

    var body: some View {
        // A trouble shows only while nothing new is typed in.
        let shown = keyFailed ? "Couldn't save the key in your Keychain. Try again, or check Keychain Access."
            : (canSaveKey ? nil : trouble) ?? detail
        DeskRows { DeskRow(title: title, sub: shown, trouble: keyFailed || (!canSaveKey && trouble != nil)) {
            Link(destination: docs.url) {
                HStack(spacing: Theme.hair) {
                    Text(docs.title)
                    Image(systemName: "arrow.up.right")
                }
            }
            .font(.deskButton).foregroundStyle(Theme.inkSoft)
        } below: {
            HStack(spacing: Theme.gapSnug) {
                RowField(title: "Your key", text: $apiKey, secret: true, focus: $keyFocused) { if canSaveKey { saveKey() } }
                    .onChange(of: apiKey) {
                        keyEdited = true
                        keyFailed = false
                    }
                if keySaved {
                    // Done, not disabled.
                    Label("Saved", systemImage: "checkmark")
                        .font(.detailStrong)
                        .foregroundStyle(Theme.sageInk)
                        .frame(height: Theme.target)
                        .transition(.opacity)
                } else {
                    // A blank field takes the key out, and says so.
                    Button(Keychain.cleaned(apiKey).isEmpty && savedKey?.isEmpty == false ? "Remove" : "Save", action: saveKey)
                        .buttonStyle(.desk(.ink, height: 36))
                        .disabled(!canSaveKey)
                }
            }
        } }
        .task {
            let read = read
            let key = await Task.detached { read() }.value ?? ""
            if !keyEdited { apiKey = key }
            savedKey = key
        }
    }
}

/// The field under a row's words: a name, a city, a key.
struct RowField: View {
    let title: String
    @Binding var text: String
    var secret = false
    var focus: FocusState<Bool>.Binding
    let submit: () -> Void

    var body: some View {
        Group {
            if secret { SecureField(title, text: $text) } else { TextField(title, text: $text) }
        }
        .font(.deskRow)
        .padding(.horizontal, Theme.gapMid)
        .frame(height: 36)
        .fieldBox(Theme.tabs, radius: 13, focus: focus)
        .onSubmit(submit)
    }
}

/// A choice of a few short words, as the tab bar draws one: segments on a
/// well, the chosen one lifted. Drawn here rather than the system's
/// segmented control, which draws grey in the popover's inactive window.
struct Segmented<Value: Hashable>: View {
    let label: String
    let options: [(value: Value, title: String)]
    @Binding var chosen: Value

    var body: some View {
        HStack(spacing: Theme.hair) {
            ForEach(options, id: \.value) { option in
                let on = option.value == chosen
                Button { withAnimation(.boopSettle) { chosen = option.value } } label: {
                    Text(option.title)
                        .font(.detailStrong)
                        .foregroundStyle(on ? Theme.ink : Theme.inkSoft)
                        .fixedSize()
                        .padding(.horizontal, Theme.gapMid).padding(.vertical, Theme.gapTight)
                        .liftedChip(on)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(Theme.hair)
        .background(Theme.well, in: RoundedRectangle(cornerRadius: Theme.wellRadius))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}
