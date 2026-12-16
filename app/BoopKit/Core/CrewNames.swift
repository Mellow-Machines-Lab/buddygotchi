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
    }

    private static let storageKey = "crew.names.v1"
    private static let limit = 512
    private var saved: [String: Entry] = [:]
    private var order: [String] = []
    private var provisional: [String: String] = [:]
    private var dirty = false

    private static func digest(_ key: String) -> String {
        Data(SHA256.hash(data: Data(key.utf8))).base64EncodedString()
    }

    mutating func load(_ store: KeyValueStore) {
        guard let raw = store.string(Self.storageKey),
              let records = try? JSONDecoder().decode([Record].self, from: Data(raw.utf8)) else { return }
        for r in records.suffix(Self.limit) where saved[r.id] == nil && CrewName.clean(r.entry.value) == r.entry.value {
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

    private mutating func put(_ value: String?, source: Entry.Source, id: String) {
        order.removeAll { $0 == id }
        if let value {
            saved[id] = Entry(value: value, source: source)
            order.append(id)
            if order.count > Self.limit { saved.removeValue(forKey: order.removeFirst()) }
        } else {
            saved.removeValue(forKey: id)
        }
        dirty = true
    }

    mutating func suggest(_ raw: String, for key: String) {
        let id = Self.digest(key)
        guard saved[id] == nil || saved[id]?.source == .title,
              let name = Card.checkedShortName(raw).flatMap(CrewName.clean) else { return }
        put(name, source: .agent, id: id)
    }

    @discardableResult mutating func rename(_ key: String, to raw: String?) -> Bool {
        let name = raw.flatMap(CrewName.clean)
        guard raw == nil || name != nil else { return false }
        put(name, source: .manual, id: Self.digest(key))
        provisional[key] = nil
        return true
    }

    mutating func labels(for sessions: [Core.Session], recovered: [String: CodexDisplay]) -> [String: String] {
        let ids = sessions.map { (session: $0, id: Self.digest($0.key)) }
        // Preserve already assigned names through reordering, knocks and ends.
        // Resolve ties in arrival order, never in attention order.
        let ranked = ids.sorted { a, b in
            let first = saved[a.id]?.source.rawValue ?? -1, second = saved[b.id]?.source.rawValue ?? -1
            if first != second { return first > second }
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
        for (s, id) in ranked {
            if let entry = saved[id] {
                var base = entry.value
                if entry.source == .title, recovered[s.key] == nil, let title = s.name {
                    base = CrewName.repairedEnd(base, title: title)
                }
                let label = unique([base])
                result[s.key] = label
                if label != entry.value && entry.source != .manual {
                    put(label, source: entry.source, id: id)
                }
                continue
            }
            if recovered[s.key] != nil || s.name?.isEmpty != false {
                let base = provisional[s.key] ?? s.name.flatMap(CrewName.clean) ?? CrewName.clean(s.project) ?? s.agent.rawValue
                let label = unique([base])
                result[s.key] = label
                nextProvisional[s.key] = label
                continue
            }
            let choices = CrewName.candidates(title: s.name, project: s.project, client: s.agent.rawValue)
            let label = unique(choices)
            result[s.key] = label
            put(label, source: .title, id: id)
        }
        provisional = nextProvisional
        return result
    }
}
