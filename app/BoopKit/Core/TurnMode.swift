import AgentHooks
import MellowHarness

/// Whether a turn is chat or work: the desk is the mode. Every turn starts
/// as chat, Boop off its desk and leaning in to your Mac; it turns to work
/// at its first call that makes or runs something (`works`), or once a
/// turn that has made a call has run `workAfterMs`, and stays work until
/// it ends. Only work sits at the desk, plays a finish that names its
/// thread and earns XP. The one rule the core (Doing) and the transcript
/// view (the finish's facts) both keep.
public enum TurnMode: String, Sendable {
    case chat, work

    /// A turn that has made a call turns to work this long after it started.
    public static let workAfterMs: Int64 = 60_000

    /// Whether a call makes or runs something: an edit, a shell command
    /// that doesn't only look (`inspect`), or a helper (agent-hooks'
    /// `ToolKind`). Reads, searches, the web, planning, a connector's tools
    /// and any other tool don't.
    public static func works(tool: String?, topic: String?) -> Bool {
        switch ToolKind.of(tool) {
        case .edit, .subagent: return true
        case .shell: return topic != Topic.inspect
        case .read, .search, .web, .planning, .mcp, .other: return false
        }
    }

    /// The mode a finish's line `facts` tell: work when they don't say,
    /// as every finish was before chat.
    public static func of(_ facts: [String: JSONValue]) -> TurnMode {
        facts["mode"]?.string.flatMap(TurnMode.init(rawValue:)) ?? .work
    }

    /// What a turn has called so far, which its mode goes by.
    struct Calls: Equatable {
        /// When the turn these are of started.
        var turn: Int64?
        var called = false, worked = false

        /// A call starting in the turn that started at `turn`, by the main
        /// agent or a helper (`helper`), whose every call is work: a turn
        /// of its own starts from nothing.
        mutating func call(tool: String?, topic: String?, helper: Bool, turn: Int64?) {
            if turn != self.turn { self = Calls(turn: turn) }
            called = true
            if helper || TurnMode.works(tool: tool, topic: topic) { worked = true }
        }

        /// The mode at `now` of the turn that started at `turn`, nil for
        /// none (a helper working on after its turn ended).
        func mode(turn: Int64?, at now: Int64) -> TurnMode {
            guard turn == self.turn else { return .chat }
            let long = turn.map { called && now - $0 >= TurnMode.workAfterMs } ?? false
            return worked || long ? .work : .chat
        }
    }

    /// How long chat has been quiet, as the board shows it off the desk:
    /// leaning in, then wondering, then waiting, then bored, by the time
    /// since its session's last event. The raw values are the wire's `act`.
    public enum Stage: String, CaseIterable, Sendable {
        case lean = "chat_lean", wondering = "chat_wondering", waiting = "chat_waiting", bored = "chat_bored"

        /// The stage after `quietMs` with nothing heard.
        public static func after(quietMs: Int64) -> Stage {
            quietMs < 3000 ? .lean : quietMs < 10_000 ? .wondering : quietMs < 30_000 ? .waiting : .bored
        }
    }
}
