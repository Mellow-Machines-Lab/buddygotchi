import CryptoKit
import Foundation

/// Names belong to conversations, not positions. Only compact aliases and
/// opaque keys are saved in the Mac's local store. Never save a recovered
/// chat's placeholder or use the current task description as its title.
struct CrewNames {
    private struct Entry: Codable {
        enum Source: Int, Codable { case title, agent, manual }
        var value: String
        var source: Source
        // Optional for stores created before rename tracking. Never save
        // the source title or the session ID as part of the fingerprint.
        var titleID: String?
        var followsRename: Bool?
    }

    private static let storageKey = "crew.names.v1"
    private static let limit = 512
    private var saved: [String: Entry] = [:]
    private var order: [String] = []
    private var provisional: [String: String] = [:]
    // A v1 entry can lack a title fingerprint. Preserve it until a real
    // title arrives, including when the only evidence is a recovered turn.
    private var legacy: Set<String> = []
    private var dirty = false
    var matches: [String: CrewTitles.Match] = [:]

    // A newer hook, another app session or a reused seat supersedes a
    // pending title read. Keep this projection out of the tracker.
    func title(of session: Core.Session) -> String? {
        if let match = matches[session.key], match.target == CrewTitles.Target(session) { return match.title }
        return session.name
    }

    private static func digest(_ key: String) -> String {
        Data(SHA256.hash(data: Data(key.utf8))).base64EncodedString()
    }

    mutating func load(_ store: KeyValueStore) {
        guard let raw = store.string(Self.storageKey),
              let records = try? JSONDecoder().decode([Record].self, from: Data(raw.utf8)) else { return }
        for r in records.suffix(Self.limit) where saved[r.id] == nil && CrewName.clean(r.entry.value) == r.entry.value {
            if r.entry.source != .manual && r.entry.titleID == nil { legacy.insert(r.id) }
            saved[r.id] = r.entry
            order.append(r.id)
        }
    }

    private struct Record: Codable {
        let id: String
        let entry: Entry
    }

    mutating func save(_ store: KeyValueStore) throws {
        guard dirty else { return }
        let records = order.compactMap { id in saved[id].map { Record(id: id, entry: $0) } }
        let data = try JSONEncoder().encode(records)
        try store.set([Self.storageKey: String(decoding: data, as: UTF8.self)])
        dirty = false
    }

    private mutating func put(_ value: String?, source: Entry.Source, id: String,
                              titleID: String? = nil, followsRename: Bool? = nil) {
        legacy.remove(id)
        order.removeAll { $0 == id }
        if let value {
            saved[id] = Entry(value: value, source: source, titleID: titleID, followsRename: followsRename)
            order.append(id)
            if order.count > Self.limit {
                let old = order.removeFirst()
                legacy.remove(old)
                saved.removeValue(forKey: old)
            }
        } else {
            saved.removeValue(forKey: id)
        }
        dirty = true
    }

    mutating func suggest(_ raw: String, for key: String) {
        let id = Self.digest(key)
        guard saved[id] == nil || (saved[id]?.source == .title && saved[id]?.followsRename != true),
              let name = Card.checkedShortName(raw).flatMap(CrewName.clean) else { return }
        put(name, source: .agent, id: id, titleID: saved[id]?.titleID)
    }

    func hasManualName(for key: String) -> Bool {
        saved[Self.digest(key)]?.source == .manual
    }

    @discardableResult mutating func rename(_ key: String, to raw: String?) -> Bool {
        let name = raw.flatMap(CrewName.clean)
        guard raw == nil || name != nil else { return false }
        put(name, source: .manual, id: Self.digest(key))
        provisional[key] = nil
        return true
    }

    mutating func labels(for sessions: [Core.Session], recovered: [String: CodexDisplay]) -> [String: String] {
        let ids = sessions.map { s in
            let title = recovered[s.key] == nil ? self.title(of: s) : nil
            let real = title?.isEmpty == false ? title : nil
            let id = Self.digest(s.key), titleID = real.map(Self.digest)
            let entry = saved[id]
            let changed = titleID != nil && entry?.titleID != nil && entry?.titleID != titleID
            let refresh = changed || (real != nil && legacy.contains(id))
            let priority = refresh ? -1 : (entry?.source.rawValue ?? -1)
            return (session: s, id: id, title: real, titleID: titleID, changed: changed, priority: priority)
        }
        // Preserve already assigned names through reordering, knocks and ends.
        // Resolve ties in arrival order, never in attention order.
        let ranked = ids.sorted { a, b in
            if a.priority != b.priority { return a.priority > b.priority }
            if a.session.order != b.session.order { return a.session.order < b.session.order }
            return a.session.key < b.session.key
        }
        var result: [String: String] = [:], used = Set<String>()
        var nextProvisional: [String: String] = [:]
        func unique(_ choices: [String]) -> String {
            for word in choices where used.insert(word.lowercased()).inserted { return word }
            var number = 2
            while true {
                let label = CrewName.numbered(choices.first ?? "Chat", number)
                if used.insert(label.lowercased()).inserted { return label }
                number += 1
            }
        }
        for (s, id, title, titleID, changed, priority) in ranked {
            if priority >= 0, let entry = saved[id] {
                let label = unique([entry.value])
                result[s.key] = label
                if entry.source != .manual && (label != entry.value || (entry.titleID == nil && titleID != nil)) {
                    put(label, source: entry.source, id: id, titleID: titleID ?? entry.titleID,
                        followsRename: entry.followsRename)
                }
                continue
            }
            guard let title else {
                let base = provisional[s.key] ?? s.name.flatMap(CrewName.clean) ?? CrewName.clean(s.project) ?? s.agent.rawValue
                let label = unique([base])
                result[s.key] = label
                nextProvisional[s.key] = label
                continue
            }
            var choices = CrewName.candidates(title: title, project: s.project, client: s.agent.rawValue)
            // A deliberate short title fits as written. Longer titles
            // continue to use the same language and width rules.
            if changed, CrewName.clean(title) == title, choices.first != "Front end", choices.first != "Back end" {
                choices = [title]
            }
            let label = unique(choices)
            result[s.key] = label
            // An old status card must not undo a rename on the next tick.
            put(label, source: .title, id: id, titleID: titleID, followsRename: changed ? true : nil)
        }
        provisional = nextProvisional
        return result
    }
}
