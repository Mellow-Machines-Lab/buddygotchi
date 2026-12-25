import BoopKit
import SwiftUI

/// Your key, pasted on Lively's Voice page: the field, Save, and where to get
/// one. It reads what the Keychain holds off the main thread, since a
/// Keychain prompt would freeze the popover.
struct KeyField: View {
    /// What's wrong with the saved key.
    var trouble: String?
    let docs: URL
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
        let wrong = keyFailed ? "Couldn't save the key in your Keychain. Try again, or check Keychain Access." : canSaveKey ? nil : trouble
        VStack(alignment: .leading, spacing: Theme.gapSnug) {
            HStack(spacing: Theme.gapSnug) {
                RowField(title: "Paste it here", text: $apiKey, secret: true, focus: $keyFocused) { if canSaveKey { saveKey() } }
                    .onChange(of: apiKey) {
                        keyEdited = true
                        keyFailed = false
                    }
                if keySaved {
                    // Done, not disabled.
                    Label("Saved", systemImage: "checkmark")
                        .font(.detailStrong)
                        .foregroundStyle(Theme.sageInk)
                        .frame(height: Theme.button)
                        .transition(.opacity)
                } else {
                    // A blank field takes the key out, and says so.
                    Button(Keychain.cleaned(apiKey).isEmpty && savedKey?.isEmpty == false ? "Remove" : "Save", action: saveKey)
                        .buttonStyle(.deskSmall(.ink))
                        .disabled(!canSaveKey)
                }
            }
            HStack(alignment: .firstTextBaseline) {
                Text(wrong ?? "It stays in your Keychain.").foregroundStyle(wrong == nil ? Theme.inkSoft : Theme.clayInk)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Theme.gapSnug)
                Button { Outside.open(docs) } label: {
                    HStack(spacing: Theme.hair) {
                        Text("Get a key")
                        Image(systemName: "arrow.up.right")
                    }
                }
                .buttonStyle(.plain).fontWeight(.semibold).foregroundStyle(Theme.ring).fixedSize()
            }
            .font(.deskSub)
        }
        .task {
            let read = read
            let key = await Task.detached { read() }.value ?? ""
            if !keyEdited { apiKey = key }
            savedKey = key
        }
    }
}

/// A row's field: a name, a city, a key.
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
        .padding(.horizontal, Theme.gapSnug)
        .frame(height: 28)
        .fieldBox(Theme.lifted, radius: Theme.wellRadius, focus: focus)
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
