import Foundation
import XCTest
@testable import BoopKit

/// The creature's name, as the engine writes it in the lines
/// the tests check.
var creature: String { CharacterPack.active.name }

/// The brain's questions, in order: never what to say.
var askedKeys: [String] {
    ["mood", MomentOutput.emotionKey]
}
