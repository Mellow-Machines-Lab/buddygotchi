import AgentHooks
import BoopKit
import Foundation

// boop-cards: the tool server an agent talks to, to hand Boop a card
// (`CardTool`, `Card`). A Model Context Protocol server over stdio: the
// agent starts it, lists its tools and calls them. Each call is checked,
// sent to every app listening for hooks as one line, and answered "ok" at
// once, whether or not Boop is there: it never blocks an agent, and nothing
// it returns is worth depending on.
//
// `boop-cards [claude|codex]`: the agent that runs it, claude unless named,
// which is how it finds that agent's process, and so whose card it is.
//
// With BOOP_CARDS_LOG set, each call is also appended to that file as a
// JSON line, for the test that asks whether agents send good cards.

let environment = ProcessInfo.processInfo.environment
let logPath = environment["BOOP_CARDS_LOG"]
let agentName = CommandLine.arguments.dropFirst().first ?? "claude"
/// The agent that started this server: the first ancestor that isn't a shell.
let agentProcess = AgentProcess.find(agent: agentName, env: environment)

func reply(_ id: Any?, result: [String: Any]? = nil, error: (Int, String)? = nil) {
    guard let id else { return }  // a notification takes no answer
    var message: [String: Any] = ["jsonrpc": "2.0", "id": id]
    if let error { message["error"] = ["code": error.0, "message": error.1] } else { message["result"] = result ?? [:] }
    guard var data = try? JSONSerialization.data(withJSONObject: message) else { return }
    data.append(0x0A)
    FileHandle.standardOutput.write(data)
}

func log(_ entry: [String: Any]) {
    guard let logPath, var data = try? JSONSerialization.data(withJSONObject: entry, options: [.sortedKeys]) else { return }
    data.append(0x0A)
    if let handle = FileHandle(forWritingAtPath: logPath) {
        handle.seekToEndOfFile()
        handle.write(data)
        try? handle.close()
    } else {
        FileManager.default.createFile(atPath: logPath, contents: data)
    }
}

/// Boop's brief for agents, beside this server in its state folder, read
/// fresh each time: its mood moves while the session runs.
func brief() -> AgentBrief? { AgentBrief.read(server: CommandLine.arguments[0], environment: environment) }

/// A show: checked, sent to Boop when it's fine, and answered with what's
/// wrong when it isn't, so the agent calls again.
func show(_ args: [String: Any]) -> String {
    let (made, problems) = Show.make(args, book: brief()?.scenes)
    log(["ts": Int64(Date().timeIntervalSince1970 * 1000), "tool": "show", "args": args, "kept": made != nil,
         "problems": problems])
    guard let made else { return "not shown: " + problems.joined(separator: "; ") + ". Fix it and call show again." }
    let line = CardTool.line(made, process: agentProcess)
    for destination in HookSocket.destinations(environment: environment) { HookSocket.send(line, to: destination) }
    return "ok"
}

/// A note: checked, and sent to Boop for its next dream.
func note(_ args: [String: Any]) -> String {
    let text = (args["text"] as? String).flatMap(Card.note)
    log(["ts": Int64(Date().timeIntervalSince1970 * 1000), "tool": "note", "args": args, "kept": text != nil])
    guard let text else { return "not kept: a note is one plain sentence, at most \(Card.rememberMost) characters, and nothing private" }
    let line = CardTool.line(note: text, by: agentName)
    for destination in HookSocket.destinations(environment: environment) { HookSocket.send(line, to: destination) }
    return "ok"
}

func call(_ name: String, _ args: [String: Any], metadata: [String: Any]?) -> String {
    if name == "show" { return show(args) }
    if name == "note" { return note(args) }
    guard let kind = Card.Kind(rawValue: name) else { return "no such tool" }
    let card = Card.make(kind, args, faces: brief().map { Set($0.faces) })
    log(["ts": Int64(Date().timeIntervalSince1970 * 1000), "tool": name, "args": args, "kept": card != nil,
         "pid": agentProcess.map { Int($0.pid) } as Any? ?? NSNull()])
    // The one thing worth telling an agent: a call with nothing to show.
    guard let card else { return kind == .status ? "status needs `doing`: a few plain words" : "result needs `headline`: a few plain words" }
    // Host metadata belongs to this call. A single server may serve several
    // chats, so neither a model argument nor a launch-time variable can bind it.
    let line = CardTool.line(card, process: agentProcess, agent: Agent(rawValue: agentName), metadata: metadata)
    for destination in HookSocket.destinations(environment: environment) { HookSocket.send(line, to: destination) }
    return "ok"
}

while let text = readLine(strippingNewline: true) {
    guard let message = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any],
          let method = message["method"] as? String else { continue }
    let id = message["id"], params = message["params"] as? [String: Any] ?? [:]
    switch method {
    case "initialize":
        reply(id, result: ["protocolVersion": params["protocolVersion"] as? String ?? "2025-06-18",
                           "capabilities": ["tools": [String: Any]()],
                           "serverInfo": ["name": CardInstaller.name, "version": BoopVersion.current],
                           "instructions": CardTool.instructions + (brief()?.instructions ?? "")])
    case "ping":
        reply(id, result: [:])
    case "tools/list":
        reply(id, result: ["tools": CardTool.tools(scenes: brief()?.scenes)])
    case "tools/call":
        let name = params["name"] as? String ?? ""
        let said = call(name, params["arguments"] as? [String: Any] ?? [:], metadata: params["_meta"] as? [String: Any])
        // A status that worked answers with how Boop is, while the agent helps.
        let answer = said == "ok" && name == "status" ? (brief().flatMap { $0.on ? $0.mood : nil } ?? said) : said
        reply(id, result: ["content": [["type": "text", "text": answer]], "isError": said != "ok"])
    default:
        if id != nil { reply(id, error: (-32601, "method not found")) }
    }
}
