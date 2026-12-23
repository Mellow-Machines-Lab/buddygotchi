import Foundation

/// A recorded way to address the person, which a soul picks (`Soul.calls`). The buddy's own name is separate.
public enum AddressTitle: String, Codable, CaseIterable, Sendable {
    case majesty, boss, bro, bruh, myMan = "my-man", master, captain, chief
    case coach, legend, champ, bestie, fam, bigDawg = "big-dawg", darling, sweetheart

    public var title: String {
        self == .majesty ? "Your Majesty" : rawValue.replacingOccurrences(of: "-", with: " ").capitalized
    }

    /// The titles this pack has takes for.
    public static let available = allCases.filter { title in
        Voice.AddressMoment.allCases.allSatisfy {
            Voice.address(title, at: $0, face: "happy", in: .active) != nil
        }
    }
}

extension Voice {
    enum AddressMoment: String, CaseIterable { case welcome, thanks, finish }

    /// No borrowing a title, face or purpose from another line.
    static func address(_ title: AddressTitle, at moment: AddressMoment, face: String, mood: String? = nil, in pack: CharacterPack) -> Take? {
        let meaning = "address.\(title.rawValue).\(moment.rawValue)"
        return recordings(.sentence, meaning: meaning, in: pack).first { $0.moods == [face] && Fit.take($0, mood: mood) }
    }

    /// Gives roughly one in three eligible lines an address. A
    /// plain line always follows one with the title, even across desks.
    struct AddressRotation {
        private var last: AddressTitle?
        private var roll: SplitMix64
        /// How often, in a hundred; a test asks for every time.
        private let often: Int

        init(seed: UInt64, often: Int = 50) { (roll, self.often) = (SplitMix64(seed: seed), often) }

        mutating func pick(_ title: AddressTitle, at moment: AddressMoment,
                           face: String, mood: String? = nil, in pack: CharacterPack) -> Take? {
            guard let take = Voice.address(title, at: moment, face: face, mood: mood, in: pack) else { return nil }
            if last == title || !roll.chance(often) {
                last = nil
                return nil
            }
            last = title
            return take
        }
    }
}
