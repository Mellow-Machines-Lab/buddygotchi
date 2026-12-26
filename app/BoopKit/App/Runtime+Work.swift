import Foundation
import LinkKit

// The lines Boop says to itself while an agent works (`WorkLines`). On `home`.
extension Runtime {
    /// Reads the lines' takes, where this launch says any.
    func startWorkLines() {
        guard let folder = options.workLines else { return }
        do { workLines = try WorkLines(folder: folder, seed: UInt64.random(in: .min ... .max)) } catch { options.log("work lines: none, \(error)") }
    }

    /// Every tick: says the next line, if one is due and it may. It's a
    /// sound of the work, as the sound effects are, not a Moment: Boop's
    /// face goes on with the work, and any Moment has the floor first. So
    /// it's the same on every body, and no row of the transcript.
    /// With live speech the writer says the work lines instead (`writerWorkLine`).
    func workLine(at now: Int64) {
        guard workLines != nil else { return }
        guard BoardSound.takes(rig.link), rig.link.streaming == nil, !workLinesWriters, !view.isFaceDown, player.idle, showsWork,
              let work = writerWork(at: now), let row = core.rows[work.key] else {
            workLines?.rest()
            return
        }
        let feels = { [self] () -> Feelings.State? in core.screenLocked ? nil : rules?.feels(harness.log.view(now: now))?.feels }
        guard let take = workLines?.next(work.kind, of: row, mood: rig.latest?.mood, temperament: effectiveTemperament,
                                         at: now, feels: feels) else { return }
        if speakOnBoard(take.samples) { options.log("work line: \"\(take.text)\"") }
    }

    /// The board shows the work itself: no request, card, show or list over it.
    private var showsWork: Bool {
        guard let state = rig.link.state else { return false }
        return state["base"]?.string == "working" && (state["busy"]?.int ?? 0) > 0
            && ["attn", "card", "show", "list"].allSatisfy { state[$0] == nil || state[$0] == .null }
    }
}
