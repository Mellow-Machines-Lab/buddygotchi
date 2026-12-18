import AgentHooks
import Foundation

extension Core {
    /// More specific than the four poses. Only this category survives a tool
    /// call. No command, file, prompt or card text goes into the audio path.
    enum CrewWork: String {
        case coding, designing, researching, writing, analyzing
        case testing, building, deploying, planning, reading

        /// The hooks already recognize commands and document edits on both
        /// clients. Never infer a build or tests just from a running shell.
        static func task(tool: String, topic: String?) -> Self? {
            switch topic {
            case "tests": return .testing
            case "build": return .building
            case "deploy": return .deploying
            case "docs": return .writing
            case Topic.inspect: return .reading
            default: break
            }
            switch ToolKind.of(tool) {
            case .edit: return .coding
            case .read, .search: return .reading
            case .web: return .researching
            case .planning: return .planning
            case .mcp, .other:
                // Connector capabilities, without looking at their arguments.
                let parts = Set(tool.lowercased().split { !$0.isLetter && !$0.isNumber })
                if !parts.isDisjoint(with: ["figma", "imagegen", "canva"]) { return .designing }
                if parts.contains("web"), !parts.isDisjoint(with: ["search", "fetch", "run"]) { return .researching }
                if parts.contains("analytics") { return .analyzing }
                return nil
            case .shell, .subagent: return nil
            }
        }

        /// A status can describe the task even between calls. A thread title
        /// is weaker evidence. Match whole words, never a fragment like
        /// "plan" in "planet" or "code" in "Codex".
        static func hint(_ label: String) -> Self? {
            let text = label.prefix(200).lowercased()
            for word in text.split(whereSeparator: { !$0.isLetter }) {
                switch word {
                case "design", "designing", "mockup", "wireframe", "illustrating", "prototyping": return .designing
                case "research", "researching", "investigating", "sources": return .researching
                case "analyzing", "analysing", "analysis", "analytics": return .analyzing
                case "coding", "debugging", "refactoring", "implementing": return .coding
                case "writing", "drafting", "copywriting", "rewriting", "translating": return .writing
                case "planning": return .planning
                case "reading": return .reading
                default: continue
                }
            }
            if text.contains("设计") || text.contains("設計") || text.contains("디자인") { return .designing }
            if text.contains("调研") || text.contains("研究") || text.contains("調査") || text.contains("연구") { return .researching }
            if text.contains("分析") || text.contains("분석") { return .analyzing }
            if text.contains("文案") || text.contains("撰写") || text.contains("執筆") || text.contains("집필") { return .writing }
            if text.contains("编程") || text.contains("コード修正") || text.contains("코딩") { return .coding }
            return nil
        }
    }

    /// Keep one task per turn across quiet stretches. Reading a file or
    /// updating a checklist shouldn't erase the task it supports. A test,
    /// build or deploy describes only the time the command is running.
    func noteCrewWork(_ event: AgentEvent, change: SessionTracker.Change) {
        let key = event.key
        switch change {
        case .sessionStarted, .sessionEnded, .turnStarted, .turnEnded:
            crewWork[key] = nil
        case .callStarted, .callEnded(nil, late: false):
            guard let tool = event.tool, let kind = CrewWork.task(tool: tool, topic: event.topic) else { return }
            switch kind {
            case .testing, .building, .deploying: break
            case .reading, .planning:
                if crewWork[key] == nil { crewWork[key] = kind }
            default: crewWork[key] = kind
            }
        default: break
        }
    }

    func workKind(of s: Session, chatting: Bool) -> String {
        guard desktopDisplay[s.key] == nil, s.pendingSince == nil else { return "" }
        if chatting { return "chat" }
        var fallback: CrewWork?
        for call in s.calls.values.sorted(by: { $0.order > $1.order }) {
            guard let kind = CrewWork.task(tool: call.tool, topic: call.topic) else { continue }
            if kind != .reading && kind != .planning { return kind.rawValue }
            if fallback == nil { fallback = kind }
        }
        if let card = cards.held[s.key]?.status, let kind = CrewWork.hint(card.text) { return kind.rawValue }
        if s.planMode { return CrewWork.planning.rawValue }
        let previous = crewWork[s.key]
        if let previous, previous != .reading && previous != .planning { return previous.rawValue }
        if let title = s.name, let kind = CrewWork.hint(title) { return kind.rawValue }
        return (fallback ?? previous)?.rawValue ?? "working"
    }
}
