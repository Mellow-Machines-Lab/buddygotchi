import Foundation

/// The thread titles the title reader (`CrewTitles`) found for the agents
/// the Mac window lists, by session key. Kept out of the tracker.
struct CrewNames {
    var matches: [String: CrewTitles.Match] = [:]

    // A newer hook, another app session or a reused seat supersedes a
    // pending title read.
    func title(of session: Core.Session) -> String? {
        if let match = matches[session.key], match.target == CrewTitles.Target(session) { return match.title }
        return session.name
    }
}
