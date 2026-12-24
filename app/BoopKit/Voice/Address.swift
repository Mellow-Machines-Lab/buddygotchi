import Foundation

/// A recorded way to address the person, which a soul picks (`Soul.calls`). The buddy's own name is separate.
public enum AddressTitle: String, Codable, CaseIterable, Sendable {
    case majesty, boss, bro, bruh, myMan = "my-man", master, captain, chief
    case coach, legend, champ, bestie, fam, bigDawg = "big-dawg", darling, sweetheart

    public var title: String {
        self == .majesty ? "Your Majesty" : rawValue.replacingOccurrences(of: "-", with: " ").capitalized
    }

    /// The titles this pack has takes for, a welcome, a thanks and a finish.
    public static let available = allCases.filter { title in
        ["welcome", "thanks", "finish"].allSatisfy { !Voice.recordings(.sentence, meaning: "address.\(title.rawValue).\($0)", in: .active).isEmpty }
    }
}

/// Uses your title in roughly one in three of the lines that could have
/// it. A plain line always follows one with the title, even across desks.
struct AddressRotation {
    private var last: AddressTitle?
    private var roll: SplitMix64
    /// How often, in a hundred; a test asks for every time.
    private let often: Int

    init(seed: UInt64, often: Int = 50) { (roll, self.often) = (SplitMix64(seed: seed), often) }

    mutating func uses(_ title: AddressTitle) -> Bool {
        guard last != title, roll.chance(often) else {
            last = nil
            return false
        }
        last = title
        return true
    }
}
