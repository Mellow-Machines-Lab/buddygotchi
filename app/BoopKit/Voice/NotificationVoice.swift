import Foundation

extension Voice {
    /// The Mac uses prerecorded notification lines. Inputs are a closed
    /// set of situations and local preferences, never a title or message.
    public struct NotificationRotation {
        public struct Line: Equatable, Sendable {
            public let id: String
            public let explicit: Bool
        }

        private var roll: SplitMix64
        private var last = [String: String]()
        private var addressed = false

        public init(seed: UInt64) { roll = SplitMix64(seed: seed) }

        private static let routes: [String: [String]] = [
            "mail": ["plain__happy", "letter__calm", "majesty__happy"],
            "meeting": ["soon__focused", "time__happy", "majesty__calm"],
            "reminder": ["time__happy", "little__calm", "majesty__happy"],
            "invitation": ["invite__happy", "reply__curious", "majesty__happy"],
            "cancelled": ["plain__calm", "update__calm", "majesty__calm"],
            "briefing": ["day__calm", "today__happy", "majesty__calm"],
        ]

        public mutating func pick(_ kind: String, title: AddressTitle?, frequency: AddressFrequency,
                                  swearing: Bool, explicitMail: Bool) -> Line? {
            guard let pool = Self.routes[kind] else { return nil }
            if kind == "mail" && swearing && explicitMail {
                return Line(id: "notice.mail.explicit__excited", explicit: true)
            }
            // Sometimes follows the same one-in-three rule as AddressRotation.
            let named = title == .majesty && (frequency == .always || (!addressed && roll.chance(50)))
            let suffix: String
            if named {
                suffix = pool[2]
            } else {
                let first = roll.int(in: 0...1)
                suffix = pool[first] == last[kind] ? pool[1 - first] : pool[first]
            }
            addressed = named
            if !named { last[kind] = suffix }
            return Line(id: "notice." + kind + "." + suffix, explicit: false)
        }
    }
}
