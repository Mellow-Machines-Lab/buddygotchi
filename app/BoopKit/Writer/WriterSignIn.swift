import Foundation

/// Whether a tool found on this Mac can be thought with.
public enum WriterReadiness: Equatable, Sendable {
    case ready, signedOut
    /// It's installed but doesn't run (`WriterError.cantStart`).
    case cantStart
}

/// Whether the person is signed in to the tool the writer thinks with, asked
/// of the tool itself: its own status command, which sends no question and
/// costs nothing. Boop never sees or keeps a credential.
extension WriterTool {
    var statusArguments: [String] { self == .claude ? ["auth", "status"] : ["login", "status"] }
    var signInArguments: [String] { self == .claude ? ["auth", "login"] : ["login"] }

    /// What the status command's output says: nil when it says neither (an
    /// older tool without the command), so nobody is told to sign in on a guess.
    func readStatus(_ output: String, exit: Int32) -> Bool? {
        switch self {
        case .claude:
            guard let start = output.firstIndex(of: "{"), let end = output.lastIndex(of: "}"), start < end,
                  let o = (try? JSONSerialization.jsonObject(with: Data(output[start...end].utf8))) as? [String: Any] else { return nil }
            return o["loggedIn"] as? Bool
        case .codex:
            if output.lowercased().contains("not logged in") { return false }
            return exit == 0 && output.lowercased().contains("logged in") ? true : nil
        }
    }

    /// Asks the first copy of the tool found, for ten seconds at most; nil
    /// when it can't say. It waits for the answer, so never on `home` or the
    /// main thread.
    public func readiness() -> WriterReadiness? { executables().first.flatMap { readiness(of: $0) } }

    func readiness(of tool: String, environment: [String: String]? = nil) -> WriterReadiness? {
        let process = Process(), out = Pipe()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = statusArguments
        process.environment = environment ?? Self.environment(for: tool)
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        process.standardInput = FileHandle.nullDevice
        // Codex answers on the error output.
        process.standardOutput = out
        process.standardError = out
        do { try process.run() } catch { return nil }
        let late = DispatchWorkItem { process.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 10, execute: late)
        let data = out.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        late.cancel()
        if Self.neverRan(process.terminationStatus) { return .cantStart }
        return readStatus(String(decoding: data, as: UTF8.self), exit: process.terminationStatus).map { $0 ? .ready : .signedOut }
    }

    /// A script that signs in with the tool's own command, for Terminal to
    /// open; nil with no tool here. The path is quoted for the shell.
    public func signInScript() -> String? {
        guard let tool = executables().first else { return nil }
        func quoted(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let path = Self.environment(for: tool)["PATH"] ?? ""
        return "#!/bin/sh\nPATH=\(quoted(path)):\"$PATH\"\nexport PATH\nexec \(quoted(tool)) \(signInArguments.joined(separator: " "))\n"
    }
}
