import BoopKit
import SwiftUI

/// A key pasted in Settings, under Lively: a row like the others, the field
/// under its words, and where to get one. It reads what the Keychain holds
/// off the main thread, since a Keychain prompt would freeze the popover.
struct KeyRow: View {
    let title: String
    var icon = "key"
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
        SettingRow(icon: icon, title: title, detail: shown,
                   detailTone: keyFailed || (!canSaveKey && trouble != nil) ? Theme.clayInk : Theme.inkSoft) {
            Link(destination: docs.url) {
                HStack(spacing: Theme.hair) {
                    Text(docs.title)
                    Image(systemName: "arrow.up.right")
                }
            }
            .font(.detail).foregroundStyle(Theme.inkSoft)
        } below: {
            HStack(spacing: Theme.gapSnug) {
                RowField(title: title, text: $apiKey, secret: true, focus: $keyFocused) { if canSaveKey { saveKey() } }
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
                        .buttonStyle(.row)
                        .disabled(!canSaveKey)
                }
            }
        }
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
        .font(.body)
        .padding(.horizontal, Theme.gapSnug)
        .frame(height: Theme.target)
        .fieldBox(Theme.paper, radius: Theme.wellRadius, focus: focus)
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
                        .font(on ? .bodyStrong : .bodyMedium)
                        .foregroundStyle(on ? Theme.ink : Theme.inkSoft)
                        .fixedSize()
                        .padding(.horizontal, Theme.gapSnug).padding(.vertical, Theme.hair)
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

/// A row that opens a page, with how things stand there in a few words.
struct PageRow: View {
    let icon: String
    let title: String
    var value: String?
    var tone: Color = Theme.inkSoft
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            SettingRow(icon: icon, title: title) {
                HStack(spacing: Theme.gapTight) {
                    if let value { Text(value).font(.detail).foregroundStyle(tone) }
                    Image(systemName: "chevron.right").font(.detailStrong).foregroundStyle(Theme.inkSoft)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A row with a switch.
struct SwitchRow: View {
    let icon: String
    let title: String
    var detail: String?
    @Binding var on: Bool

    var body: some View {
        SettingRow(icon: icon, title: title, detail: detail) {
            Toggle(title, isOn: $on).toggleStyle(.boop).labelsHidden()
        }
    }
}

/// What every settings line shares, whatever it holds.
enum SettingLine {
    /// The height of a title's first line, which its icon and control
    /// centre on.
    static let firstLine = Theme.gutter
}

/// One settings row: an icon, a title with its control at the trailing
/// edge, both on the title's first line, and under them a line of words
/// the row's whole width, so it wraps only when it must; and under the
/// words, at their edge, anything more (a field).
struct SettingRow<Trailing: View, Below: View>: View {
    let icon: String
    let title: String
    var detail: String?
    var detailTone: Color = Theme.inkSoft
    /// The raw detail under the plain words, behind Details.
    var more: String?
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var below: Below

    init(icon: String, title: String, detail: String? = nil, detailTone: Color = Theme.inkSoft, more: String? = nil,
         @ViewBuilder trailing: () -> Trailing, @ViewBuilder below: () -> Below) {
        self.icon = icon
        self.title = title
        self.detail = detail
        self.detailTone = detailTone
        self.more = more
        self.trailing = trailing()
        self.below = below()
    }

    var body: some View {
        HStack(alignment: .top, spacing: Theme.gapSnug) {
            Image(systemName: icon)
                .font(.body)
                .foregroundStyle(Theme.inkSoft)
                .frame(width: Theme.iconColumn, height: SettingLine.firstLine)
            VStack(alignment: .leading, spacing: Theme.hair) {
                HStack(alignment: .top, spacing: Theme.gapSnug) {
                    Text(title).font(.bodyMedium)
                        .frame(minHeight: SettingLine.firstLine)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    // Centred on the first line: a taller control reaches
                    // into the row's padding and never pushes the words down.
                    trailing.fixedSize()
                        .frame(height: SettingLine.firstLine)
                }
                if let detail {
                    Text(detail).font(.detail).foregroundStyle(detailTone)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let more { MoreDetails(more) }
                if Below.self != EmptyView.self {
                    VStack(alignment: .leading, spacing: Theme.gapTight) { below }
                        .padding(.top, Theme.gapTight)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, Theme.gap).padding(.vertical, Theme.gapSnug)
    }
}

extension SettingRow where Below == EmptyView {
    init(icon: String, title: String, detail: String? = nil, detailTone: Color = Theme.inkSoft, more: String? = nil,
         @ViewBuilder trailing: () -> Trailing) {
        self.init(icon: icon, title: title, detail: detail, detailTone: detailTone, more: more, trailing: trailing,
                  below: { EmptyView() })
    }
}
