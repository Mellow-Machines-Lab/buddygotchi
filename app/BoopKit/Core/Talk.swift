import Foundation

/// How much the character says, quiet or normal.
/// "Shh", the hush reply and the popover's button make it quiet for half
/// an hour, and then it's normal again (`Core.quiet`). Each has its check-in pace (`pace`). On Quiet `MomentOutput`
/// holds to it in code: a small moment or a finish says nothing, nothing
/// swears, and no idle beat comes but an agent waiting on you
/// (`IdleBeat`). Nothing in code holds a reaction back.
public enum Talk: String, CaseIterable, Codable, Sendable {
    case quiet, normal

    public static let `default` = Talk.normal

    /// How often it checks in, over the personality's pace, in its front
    /// matter's keys: quiet looks in less often, normal as the personality
    /// says.
    public var pace: String {
        switch self {
        case .quiet: "working_heartbeat: 480-720\nidle_heartbeat: 1800-3600"
        case .normal: ""
        }
    }
}
