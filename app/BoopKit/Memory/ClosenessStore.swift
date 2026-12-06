import Foundation
import MellowHarness

/// Boop's closeness as it's kept: the model (`Closeness`) as one
/// `closeness.` key in the key-value store, beside the XP's, and the last
/// event read. It reads each event as it's logged, once, as `GrowthStore`
/// counts them. Touched only on `home`.
public final class ClosenessStore {
    public static let stateKey = "closeness.state"
    public static let lastSeqKey = "closeness.last_seq"
    public static let noticedKey = "closeness.noticed"

    let store: KeyValueStore
    let log: (String) -> Void
    /// The closeness as of the last event read: `now(at:)` fades it on.
    public private(set) var closeness: Closeness
    public private(set) var lastSeq: Int
    /// The Boop day the Mac last said Boop is lonely.
    public private(set) var noticed: String?

    public init(_ store: KeyValueStore, log: @escaping (String) -> Void = { _ in }) {
        self.store = store
        self.log = log
        closeness = store.string(Self.stateKey).flatMap { try? JSONDecoder().decode(Closeness.self, from: Data($0.utf8)) } ?? Closeness()
        lastSeq = store.int(Self.lastSeqKey) ?? 0
        noticed = store.string(Self.noticedKey)
    }

    /// The closeness at `now`, faded from the last event read.
    public func now(at now: Int64) -> Closeness { closeness.faded(to: now) }

    /// The transcript's numbering starts again when every file of it is
    /// gone: reading carries on from its last event (`GrowthStore.follow`).
    public func follow(transcriptAt seq: Int) {
        guard seq < lastSeq else { return }
        lastSeq = seq
        save()
    }

    /// Reads `e`, with its line's `facts`, on Boop day `day`. Returns
    /// whether the stage changed.
    @discardableResult
    public func read(_ e: Event, facts: [String: JSONValue]?, day: String) -> Bool {
        guard e.seq > lastSeq else { return false }
        lastSeq = e.seq
        let before = closeness
        closeness = closeness.reading(e, facts: facts, day: day)
        if closeness.stage != before.stage {
            log("closeness: \(before.stage) → \(closeness.stage), at \(Int(closeness.value.rounded()))")
        }
        save()
        return closeness.stage != before.stage
    }

    /// Whether the Mac's lonely notice is due on Boop day `day` at `now`:
    /// Boop at its loneliest, and not yet said today.
    public func noticeDue(day: String, at now: Int64) -> Bool {
        self.now(at: now).stage == .veryLonely && noticed != day
    }

    /// The Mac said it on `day`.
    public func noticedOn(_ day: String) {
        noticed = day
        save()
    }

    func save() {
        do {
            var values = [Self.lastSeqKey: String(lastSeq)]
            if let data = try? JSONEncoder().encode(closeness), let s = String(data: data, encoding: .utf8) { values[Self.stateKey] = s }
            if let noticed { values[Self.noticedKey] = noticed }
            try store.set(values)
        } catch {
            log("closeness: can't save: \(error)")
        }
    }
}
