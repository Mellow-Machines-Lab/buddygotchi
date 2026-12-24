import Foundation
@testable import BoopKit

/// The transcript's rows and the board's messages that didn't fit their
/// shape since the last look: the runner fails the test that made one, so no
/// code writes a row, or sends a Moment, that its shape doesn't list.
enum Misfits {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var found: [String] = []

    /// Listens for them, from now on.
    static func watch() {
        let note: (String) -> Void = { problem in lock.withLock { found.append(problem) } }
        TranscriptRows.onProblem = note
        BoardMoment.onProblem = note
    }

    /// Those found, each once, and forgets them: a test that makes a bad
    /// one on purpose takes them itself.
    static func taken() -> [String] {
        lock.withLock {
            defer { found = [] }
            return Array(Set(found)).sorted()
        }
    }
}
