import Foundation

/// Whether the person is signed in to the tool the mind thinks with, asked
/// of the tool itself: its own status command, which sends no question and
/// costs nothing. Boop never sees or keeps a credential.
extension MindTool {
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

    /// Asks the first copy of the tool found, for ten seconds at most. It
    /// waits for the answer, so never on `home` or the main thread.
    public func signedIn() -> Bool? {
        guard let tool = executables().first else { return nil }
        let process = Process(), out = Pipe()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = statusArguments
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
        return readStatus(String(decoding: data, as: UTF8.self), exit: process.terminationStatus)
    }

    /// A script that signs in with the tool's own command, for Terminal to
    /// open; nil with no tool here. The path is quoted for the shell.
    public func signInScript() -> String? {
        guard let tool = executables().first else { return nil }
        let quoted = "'" + tool.replacingOccurrences(of: "'", with: "'\\''") + "'"
        return "#!/bin/sh\nexec \(quoted) \(signInArguments.joined(separator: " "))\n"
    }
}
