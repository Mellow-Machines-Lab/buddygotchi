import AgentHooks
import BoopKit
import SwiftUI

/// Settings, inside the popover: the big switch first, Standard or Lively
/// (`Tier`), which is a step of its own to change (`LivelyPane`) and never
/// a control to flick; then five rows, the volume and four pages. What only
/// some need (its name, its body, updates, uninstalling) waits under More.
/// When the body has trouble, one strip at the top says so with its one
/// fix, and the rows say only the short state.
struct SettingsPane: View {
    @ObservedObject var model: AppModel
    var maxHeight: CGFloat
    /// "Go back to Standard" was pressed once: it asks before it does.
    @ViewState private var leaving = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PaneTitle(model.name) { model.goBack() }
            FittedScroll(maxHeight: maxHeight) {
                VStack(alignment: .leading, spacing: Theme.gapSection) {
                    if model.device.trouble != nil { troubleStrip(model.device) }
                    if let status = model.status {
                        if status.settings.tier == .lively, let soul = status.soul { lively(status, soul) } else { standard }
                    } else {
                        NoteCard("\(model.name) isn't running, so you can't change how it talks yet.")
                    }
                    rows
                }
                .padding(.horizontal, Theme.gutter)
                .padding(.bottom, Theme.gutter)
            }
        }
    }

    // MARK: Trouble

    /// The body's trouble, at full width, with its one fix: the rows below
    /// say only the short state.
    private func troubleStrip(_ device: AppModel.DeviceState) -> some View {
        Card(tone: Theme.clayInk) {
            HStack(alignment: .top, spacing: Theme.gapSnug) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.detail)
                    .foregroundStyle(Theme.clayInk)
                    .frame(width: Theme.iconColumn, height: SettingLine.firstLine)
                VStack(alignment: .leading, spacing: Theme.gapTight) {
                    Text(device.trouble ?? "").font(.bodyStrong).foregroundStyle(Theme.clayInk)
                        .frame(minHeight: SettingLine.firstLine)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(device.detail).font(.detail).foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if let more = device.more { MoreDetails(more) }
                    troubleFix(device.fix)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder private func troubleFix(_ fix: AppModel.DeviceState.Fix?) -> some View {
        switch fix {
        case .system(let label, let url)?:
            Button(label) { NSWorkspace.shared.open(url) }.buttonStyle(.row).padding(.top, Theme.gapTight)
        case .update?:
            // The write's progress is the firmware row's, under More.
            Button("Update its firmware") {
                model.pane = .more
                model.updateFirmware()
            }
            .buttonStyle(.row).padding(.top, Theme.gapTight)
            .disabled(model.firmwareWrite != .idle)
        case .showSimulator?:
            Button("Show it") { model.showSimulator() }.buttonStyle(.row).padding(.top, Theme.gapTight)
        case nil:
            EmptyView()
        }
    }

    // MARK: Standard or Lively

    private var standard: some View {
        VStack(alignment: .leading, spacing: Theme.gap) {
            SoulHero(face: "happy", line: "Nice!")
            Card(padding: Theme.gutter) {
                VStack(alignment: .leading, spacing: Theme.gapSnug) {
                    Text("Give \(model.name) a personality").font(.boopHeading)
                    Text("Right now it reacts with faces, sounds and a few recorded words. It can think for itself, "
                        + "with the Claude Code or Codex you already have.")
                        .font(.body).foregroundStyle(Theme.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Make \(model.name) lively") { model.pane = .lively }
                        .buttonStyle(.rowFilled)
                        .padding(.top, Theme.gapTight)
                }
            }
        }
    }

    private func lively(_ status: Runtime.Status, _ soul: Soul.Choice) -> some View {
        VStack(alignment: .leading, spacing: Theme.gap) {
            SoulHero(face: soul.face, line: soul.sample)
            Card(padding: Theme.gutter) {
                VStack(alignment: .leading, spacing: Theme.gapSnug) {
                    HStack(alignment: .top, spacing: Theme.gapSnug) {
                        VStack(alignment: .leading, spacing: Theme.hair) {
                            Text(soul.name).font(.boopHeading)
                            Text("Lively" + (status.settings.writer.map { ", with \($0.title)" } ?? ""))
                                .font(.body).foregroundStyle(Theme.inkSoft)
                        }
                        Spacer(minLength: 0)
                        Button("Change") { model.pane = .lively }.buttonStyle(.row)
                            .accessibilityLabel("Change its personality")
                    }
                    // The tool it thinks with is in trouble: said where its words are.
                    if status.writerSignedOut || status.writerTrouble != nil {
                        HStack(alignment: .firstTextBaseline, spacing: Theme.gapSnug) {
                            Text(status.writerTrouble ?? "\(status.settings.writer?.title ?? "It") is signed out.")
                                .font(.detail).foregroundStyle(Theme.clayInk)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if status.writerSignedOut { Button("Sign in") { model.signInToWriter() }.buttonStyle(.row) }
                        }
                    }
                }
            }
            if leaving {
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(model.name) keeps its faces, sounds and recorded words, and stops thinking for itself. "
                        + "\(soul.name) will be here if you come back.")
                        .font(.detail)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: Theme.gutter) {
                        Button("Go back") {
                            leaving = false
                            model.makeStandard()
                        }
                        .buttonStyle(.wordLink(Theme.clayInk))
                        Button("Stay lively") { leaving = false }.buttonStyle(.wordLink(Theme.inkSoft))
                    }
                }
            } else {
                Button("Go back to Standard") { leaving = true }.buttonStyle(.wordLink(Theme.inkSoft))
            }
        }
    }

    // MARK: The rows

    private var rows: some View {
        Card(padding: Card<EmptyView>.rows) {
            VStack(spacing: 0) {
                if model.status != nil {
                    volumeRow
                    RowDivider()
                }
                if AppModel.offersSimulator {
                    PageRow(icon: "bell", title: "Mail and calendar") {
                        CalendarReview.shared.schedule = false
                        model.pane = .alerts
                    }
                    RowDivider()
                }
                if model.status != nil {
                    PageRow(icon: "brain", title: "What \(model.name) knows about you") { model.pane = .memory }
                    RowDivider()
                }
                PageRow(icon: "terminal", title: "Agents", value: agentsNow.text, tone: agentsNow.tone) { model.pane = .agents }
                RowDivider()
                PageRow(icon: "ellipsis.circle", title: "More") { model.pane = .more }
            }
        }
    }

    /// The agents Boop hears, or what's wrong with one.
    private var agentsNow: (text: String, tone: Color) {
        let troubled = Agent.allCases.contains { agent in
            if model.hookErrors[agent] != nil { return true }
            switch model.hooks[agent] {
            case .outdated?, .unreadable?, .clientMissing?, .hooksOff?: return true
            default: return false
            }
        }
        if troubled { return ("Needs a look", Theme.clayInk) }
        let heard = Agent.allCases.filter { model.hooks[$0] == .installed }
        return heard.isEmpty ? ("None connected", Theme.clayInk) : (heard.map(\.displayName).joined(separator: ", "), Theme.inkSoft)
    }

    private var volumeRow: some View {
        let vol = model.status?.settings.volume ?? 6
        return SettingRow(icon: vol == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill", title: "Volume") {
            HStack(spacing: Theme.gapSnug) {
                StepSlider(value: Binding(get: { vol }, set: { vol in model.change { $0.volume = vol } }), most: 10)
                    .frame(width: 120)
                    .accessibilityLabel("Volume")
                Text(vol == 0 ? "Off" : "\(vol)")
                    .font(.detailStrong.monospacedDigit())
                    .foregroundStyle(Theme.inkSoft)
                    .frame(width: Theme.target, alignment: .trailing)
            }
        }
    }
}
