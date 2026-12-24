import Foundation
@testable import BoopKit

/// The transcript's rows that didn't fit their shape since the last look:
/// the runner fails the test that wrote one, so no code writes a row that
/// its shape doesn't list.
enum RowMisfits {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var found: [String] = []

    /// Listens for them, from now on.
    static func watch() {
        TranscriptRows.onProblem = { problem in lock.withLock { found.append(problem) } }
    }

    /// Those found, each once, and forgets them: a test that writes a bad
    /// row on purpose takes them itself.
    static func taken() -> [String] {
        lock.withLock {
            defer { found = [] }
            return Array(Set(found)).sorted()
        }
    }
}
