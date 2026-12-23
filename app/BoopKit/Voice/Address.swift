import Foundation

/// A recorded way to address the person. The buddy's own name is separate.
public enum AddressTitle: String, Codable, CaseIterable, Sendable {
    case majesty, boss, bro, bruh, myMan = "my-man", master, captain, chief
    case coach, legend, champ, bestie, fam, bigDawg = "big-dawg", darling, sweetheart

    public var title: String {
        self == .majesty ? "Your Majesty" : rawValue.replacingOccurrences(of: "-", with: " ").capitalized
    }

    /// Keep stored preferences readable even if this pack leaves a title out.
    public static let available = allCases.filter { title in
        Voice.AddressMoment.allCases.allSatisfy {
            Voice.address(title, at: $0, face: "happy", in: .active) != nil
        }
    }
}

public enum AddressFrequency: String, Codable, CaseIterable, Sendable {
    case sometimes, always
}

extension Voice {
    enum AddressMoment: String, CaseIterable { case welcome, thanks, finish }

    /// No borrowing a title, face or purpose from another line.
    static func address(_ title: AddressTitle, at moment: AddressMoment, face: String, mood: String? = nil, in pack: CharacterPack) -> Take? {
        let meaning = "address.\(title.rawValue).\(moment.rawValue)"
        return recordings(.sentence, meaning: meaning, in: pack).first { $0.moods == [face] && Fit.take($0, mood: mood) }
    }

    /// Sometimes gives roughly one in three eligible lines an address. A
    /// plain line always follows one with the title, even across desks.
    struct AddressRotation {
        private var last: AddressTitle?
        private var roll: SplitMix64

        init(seed: UInt64) { roll = SplitMix64(seed: seed) }

        mutating func pick(_ title: AddressTitle, frequency: AddressFrequency, at moment: AddressMoment,
                           face: String, mood: String? = nil, in pack: CharacterPack) -> Take? {
            guard let take = Voice.address(title, at: moment, face: face, mood: mood, in: pack) else { return nil }
            if frequency == .sometimes, last == title || !roll.chance(50) {
                last = nil
                return nil
            }
            last = title
            return take
        }
    }
}
