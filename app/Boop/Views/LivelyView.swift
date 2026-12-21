import BoopKit
import SwiftUI

extension LivelyStatus.Phase {
    /// The overview is a shortcut. The two services keep their own
    /// evidence in Settings, even when only one has been used.
    var title: String { "\(Tier.lively.title) · \(detail)" }

    private var detail: String {
        switch self {
        case .preparing: "Starting"
        case .unverified: "Unverified"
        case .checking: "Checking"
        case .ready: "Ready"
        case .active: "Active"
        case .jevActive: "Jev active"
        case .speechActive: "Voice active"
        case .partial: "Partial"
        case .fallback: "Check setup"
        }
    }

    var tone: Color {
        switch self {
        case .ready, .active, .jevActive, .speechActive: Theme.sageInk
        case .partial, .fallback: Theme.amberInk
        default: Theme.inkSoft
        }
    }

    var symbol: String {
        switch self {
        case .active, .speechActive: "waveform"
        case .jevActive: "sparkles"
        case .ready: "checkmark.circle"
        case .partial, .fallback: "exclamationmark.triangle"
        default: "circle.dotted"
        }
    }
}

struct LivelyView: View {
    let status: LivelyStatus
    let dirty: Bool
    let muted: Bool
    let runtime: Runtime?

    private var hint: String {
        if dirty { return "Showing saved keys. Save your changes before checking." }
        if status.checking { return "Waiting for the services to answer…" }
        if status.reading { return "Looking up your keys on this Mac…" }
        if !status.jev.available && !status.speech.available { return "Add a key below to check that service." }
        return "Checks may cost credits. Only a sample question and “Hi!” are sent. No sound plays."
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            panel(status.phase(at: context.date))
        }
    }

    private func panel(_ phase: LivelyStatus.Phase) -> some View {
        SettingRow(icon: phase.symbol, title: phase.title, detail: hint) {
            Button(status.checking ? "Checking…" : "Check APIs") { runtime?.checkLively() }
                .buttonStyle(.row)
                .disabled(dirty || runtime == nil || status.checking || status.reading ||
                          !(status.jev.available || status.speech.available))
        } below: {
            service("Jev", status.jev, mind: true)
            service("ElevenLabs", status.speech, mind: false)
            if muted {
                Text("Sound is muted. Speech checks still work.").font(.detail).foregroundStyle(Theme.amberInk)
            }
        }
    }

    private func service(_ name: String, _ service: LivelyStatus.Service, mind: Bool) -> some View {
        let waiting = service.checking || service.readingKey
        let tone = waiting ? Theme.inkSoft : service.failed ? Theme.clayInk :
            service.result == .success ? Theme.sageInk : Theme.inkSoft
        return VStack(alignment: .leading, spacing: Theme.hair) {
            HStack(spacing: Theme.gapTight) {
                Circle().fill(tone).frame(width: 7, height: 7)
                Text(name).font(.detailStrong)
                Spacer(minLength: 0)
                Text(label(service, mind: mind)).font(.detailStrong).foregroundStyle(tone)
                    .multilineTextAlignment(.trailing)
            }
            if let note = note(service, mind: mind) {
                Text(note).font(.detail).foregroundStyle(Theme.inkSoft).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func label(_ s: LivelyStatus.Service, mind: Bool) -> String {
        if s.checking { return "Checking…" }
        if s.readingKey { return "Reading key…" }
        switch s.result {
        case nil: return "Not checked"
        case .noKey: return "No key"
        case .disabled: return "Off"
        case .success:
            if s.fromCheck { return "Check passed" }
            return mind ? "Replied" : "Played"
        case .rejected: return "Key refused"
        case .noCredit: return "Out of credits"
        case .busy: return "Busy"
        case .unavailable: return "Unavailable"
        case .invalidResponse: return mind ? "Invalid reply" : "Invalid audio"
        case .playbackFailed: return "Playback failed"
        case .timeout: return "Timed out"
        }
    }

    private func note(_ s: LivelyStatus.Service, mind: Bool) -> String? {
        guard !s.checking, !s.readingKey else { return nil }
        if s.failed {
            let fallback = mind ? "Using local rules." : "Using text and recorded clips."
            switch s.result {
            case .noKey, .disabled: return fallback
            case .rejected: return "Check the key and its permissions. " + fallback
            case .noCredit: return "Top up or change the key. " + fallback
            case .playbackFailed: return "Check your Mac’s sound output."
            default: return fallback + " Try again shortly."
            }
        }
        if let used = s.usedAt {
            let time = used.formatted(date: .abbreviated, time: .shortened)
            return mind ? "Last decision · \(time)" : "Last live line · \(time)"
        }
        if let at = s.answeredAt {
            let time = at.formatted(date: .abbreviated, time: .shortened)
            return time + (mind ? " · Waiting for a decision." : " · Waiting for a live line.")
        }
        return mind ? "No Jev decision yet." : "No live line yet."
    }
}
