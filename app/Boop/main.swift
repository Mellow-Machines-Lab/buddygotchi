import AppKit
import BoopKit
import Foundation
import MellowHarness
import LinkKit

// The Boop app. With no arguments it's the menu-bar app on Bluetooth.
// `--headless` runs the same runtime with no UI and no Bluetooth, for tests
// and agents (VERIFICATION.md L4).

let usage = """
    usage: Boop [--state-dir DIR] [--link ble|usb:SOCKET|none] [--debug]
               The menu-bar app. The owner runs this; it uses Bluetooth by default, until the simulator
               is made its body in onboarding or Settings: a board on the screen, in a window of
               its own, which it keeps from launch to launch. With a --state-dir
               other than the everyday one it never installs or repairs the hooks in ~/.claude and
               ~/.codex: they keep reporting to the everyday app's socket, and to this one's too, which
               it lists in ~/.agent-hooks/sockets as dev-<folder>.sock. A first launch on a new folder is
               onboarding (make dev FRESH=1).
           Boop --headless --state-dir DIR [--link usb:SOCKET|none] [--socket PATH]
                [--talk quiet|normal] [--brain rules|scripted|none] [--name NAME]
                [--no-open] [--debug] [--speech-to DIR] [--mind claude|codex] [--demo FILE|pack|pack:NAME [--live] [--shoot] [--record FILE]]
               No UI and no Bluetooth. The hook socket defaults to DIR/boop.sock. A new state directory
               is set up with --name (default Boop). --talk overrides the saved one for this run only.
               The world of buddies only with BOOP_WORLD_URL set: npm run dev in internal/world serves a
               fake one on http://localhost:8787.
               --brain rules (the default) has the rules brain answer every pass, with no network.
               --brain scripted answers every pass the same way: an excited "Go", for pipeline checks.
               --brain none asks no brain at all: only the rule reactions, and dev lines' answers. Your prompts are
               counted only.
               Stops cleanly on SIGINT or SIGTERM. {"dev":"advance","ms":N} on the socket moves the clock forward,
               and {"dev":"tap"} stands in for a tap on the board. A tap while something needs you opens that
               thread on this Mac; --no-open only logs where it would have opened.
               --speech-to DIR writes full voice's audio there, a file a line; without it no speech is made.
               --mind TOOL thinks with your own Claude Code or Codex for this run; without it the writer is off.
               Every event goes to DIR/transcript/<date>.jsonl, read back at the next launch.
               --demo plays a demo script (pack: the character pack's own, demo/demo.jsonl; pack:NAME its
               demo/NAME.jsonl) and stops when it's over; with a link it waits for the device first. It runs with
               no brain unless --brain says one: the script says how Boop reacts; with one, the brain answers and the
               script's brain steps pass by. With --live a real agent plays
               the script's agent, its hooks coming to the socket, and the rest keeps to its pace; the line due
               now is in DIR/demo-cursor. With --shoot the demo is played for a camera: at a touch marked
               real it waits for your own finger on the board. --record writes every line the device was sent, with when and what was
               happening, for the simulator's page to play back.
           --debug prints everything to this terminal as it happens: each hook and the raw event Boop made
               of it, every line sent to the device, and every view event, pass (with the brain's whole state) and
               action. The events, view events and passes also go to DIR/debug.jsonl, started afresh each
               launch, with the lines sent to the device, status changes and the questions (boopctl dash
               reads it). The last 10 launches' files are kept as DIR/debug.1.jsonl (the latest) to
               debug.10.jsonl, and boopctl day sums them all up by the hour. The brain's state never reaches boop.log.
           Headless, or with --debug, the hook socket also takes {"dev":…} lines from boopctl dash: "answer"
               (a forced pass), "mood", "dream_now" (Boop dreams now: the dream, then its write) and
               "dream_preview" (what dreaming now would do, to debug.jsonl, nothing kept);
               and for push-to-talk with no mic, "listen" (the app's button,
               {"dev":"listen","on":true}) and "said" (what the mic heard, {"dev":"said","words":"…"});
               and for the world, "world": {"dev":"world","shown":true} (onboarding's world screen),
               "tab":true (the World tab) and "to":ID,"gesture":"boop";
               and for the board's speaker, "audio_test": {"dev":"audio_test","seconds":5} (test sound to the
               board as fast as the link takes it; boop.log's "audio:" line is the board's report, boopctl audio-test);
               and headless, for you at the Mac, "along": {"dev":"along","scroll_idle_ms":0}, "scroll" ("up"|"down"),
               "pointer":[x,y] (and "display":[x,y,w,h]), "sound", "camera" and "mic"
               (true or false); "signal", what Boop noticed of your day, as a source reports it:
               {"dev":"signal","name":"mail"}, "phase" ("start"|"end", a condition's), "sort", "about" and "weight"
               (the catalog's unless given) and "facts":{…}; and "anchor": {"dev":"anchor","place":true} (the next "tap" is where Boop
               sits), "at":[x,y] or "clear":true.
           Boop --counts [--state-dir DIR] [--days N]
               Prints a summary of the last N days (7) from DIR/daily-counts.jsonl, then exits: numbers and dates only,
               no words, threads or notes, for you to send or not. Nothing leaves the Mac by itself. Starts nothing.
           Boop --snapshots DIR [--only NAME,NAME]
               Renders the window's pages, the stack and the menu bar to PNGs from fixtures, then exits.
               No runtime, no Bluetooth.
           Boop --body-check
               Works the stack in its window, borrowing the pointer for a few seconds, then puts Boop's body on
               the screen, the simulator, for half a minute, and works it as a hand would (a tap, its button,
               carried, shaken, knocked, turned over, each size) and checks what its board says and where the window is, then exits. No runtime, no Bluetooth, no sound.
           Boop --window-check [--pictures DIR]
               Works the live Boop in the app's own window as a mouse would, in a window off every screen, then exits;
               with DIR, its pictures go there. No runtime, no Bluetooth, no sound.
           Boop --walk SCRIPT --state-dir DIR [--setup]
               Works the app's window, or setup's, from a script (Walk.swift lists its steps) on a runtime with a home of
               its own. No Bluetooth, no sound, no real agent.
           A flag the chosen way doesn't take stops Boop with this usage, before anything starts.
    (boop \(BoopVersion.current))
    """

/// The character pack bundled with the app, as the build staged it
/// (characters/CHARACTER.md §2).
func bundledCharacter() -> CharacterPack {
    guard let folder = bundledPack else {
        fail("the character pack is missing from the app: build it with make dev, or make bundle, which stage it")
    }
    do { return try CharacterPack(directory: folder) } catch { fail("the app's character pack is broken: \(error)") }
}

/// The folder of the character pack the app holds. In `Boop.app` it's in
/// Contents/Resources, where
/// `make bundle` puts it: SwiftPM's `Bundle.module` looks at the top of the
/// app, where code signing allows nothing, and when that fails falls back
/// to the build folder, which on the Mac that built it would quietly
/// work. A bare binary uses SwiftPM's resource bundle beside it.
let bundledPack = AboutThisMac.isApp()
    ? Bundle.main.url(forResource: "pack", withExtension: nil)
    : Bundle.module.url(forResource: "pack", withExtension: nil)

/// The steering folder of a character pack, the app's by default.
func bundledSteering(_ pack: CharacterPack = .active) -> Steering {
    let url = pack.directory.appendingPathComponent("steering")
    do { return try Steering(directory: url) } catch { fail("\(pack.id)'s steering folder is broken: \(error)") }
}

/// The transport for `link`: over Bluetooth, the first board it finds, or
/// the one named `only`.
func transport(_ link: LinkSetting, only: String? = nil, log: LogFile) -> Transport? {
    switch link {
    case .bluetooth: BLETransport(prefix: BoopDevice.blePrefix, only: only, log: { log.write((only.map { "\($0): " } ?? "") + $0) })
    case .usb(let path): SocketTransport(path: path)
    case .none: nil
    }
}

/// The runtime's options on `stateDir`: the device over `link`, the log in
/// `log`, in debug mode everything printed to the terminal, and with
/// `devLines` the dashboard's `{"dev":…}` lines taken. The menu-bar app and `--headless` both start from these.
func runtimeOptions(stateDir: URL, socketPath: String, link: LinkSetting, debug: Bool, devLines: Bool,
                    mac: SlimeFeed? = nil, log: LogFile) -> Runtime.Options {
    // The board over Bluetooth, or the simulator on the screen, when onboarding
    // or Settings makes it Boop's body. Over Bluetooth, the one Boop takes only
    // the board it remembered, and narrows to the first one tapped.
    let remembered = AppSettings.load(from: stateDir).board.flatMap(BoopDevice.advertised)
    let board = transport(link, only: remembered, log: log)
    // The simulator to choose, in a window of the app's own, where the build
    // has it, and with `mac`, the app's own Boop, the Mac while no board is chosen.
    var body = board, chooser: DeviceChooser?
    if AppModel.hasSimulator, board != nil || mac != nil {
        let makeMac: (@Sendable () -> Transport)? = mac.map { feed in { @Sendable in MacLink(feed) } }
        chooser = DeviceChooser(board: board, simulator: { BoardLink() }, mac: makeMac,
                                selected: remembered != nil || !(board is BLETransport), log: { log.write($0) })
        body = chooser
    }
    var options = Runtime.Options(stateDir: stateDir, socketPath: socketPath, link: body, steering: bundledSteering())
    // At a dream, your own agent tool writes the memory: the one Settings picks.
    options.agentTool = { chosen, folder in AgentToolModel.find(folder: folder, chosen: chosen) }
    // Full voice may speak on the Mac, if Settings turns it on.
    options.liveSpeech = true
    // What it says to itself while an agent works.
    options.workLines = bundledPack?.appendingPathComponent("work")
    // The writer may think with your own agent tool, if Settings picks one.
    options.writerSession = { tool, seed, folder in tool.session(seed: seed, folder: folder) }
    options.writerReadiness = { $0.readiness() }
    // Its key: the one pasted in Settings, kept in the Keychain.
    options.readSpeechKey = { saved in LiveSpeaker.key(saved: saved) }
    if let ble = board as? BLETransport {
        options.chooseBoard = { [chooser] only in
            ble.take(only: only)
            chooser?.selectBoard(only != nil)
        }
    }
    options.log = { log.write($0) }
    options.debug = debug
    options.debugPrint = { log.echo($0) }
    options.devLines = devLines
    options.readsHandsOften = true
    return options
}

/// Appends to `DIR/boop.log`, and echoes to stderr when asked. `echo`
/// prints to stderr alone, for what must stay out of the file. One past
/// 5 MB is moved aside first (`BoopLog.rotate`).
final class LogFile: @unchecked Sendable {
    let url: URL
    let handle: FileHandle?
    let echo: Bool
    let lock = NSLock()
    let format: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    init(directory: URL, echo: Bool) {
        let fm = FileManager.default
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        url = directory.appendingPathComponent("boop.log")
        BoopLog.rotate(in: directory)
        if !fm.fileExists(atPath: url.path) { fm.createFile(atPath: url.path, contents: nil) }
        handle = try? FileHandle(forWritingTo: url)
        _ = try? handle?.seekToEnd()
        self.echo = echo
        // What ran, at the top of each launch's lines.
        write("boop: " + AboutThisMac.line)
    }

    func write(_ message: String) {
        lock.withLock {
            let line = stamped(message)
            // The throwing write: the old one raises an Objective-C exception
            // (a crash) on any error, such as a full disk.
            try? handle?.write(contentsOf: line)
            if echo { try? FileHandle.standardError.write(contentsOf: line) }
        }
    }

    func echo(_ message: String) {
        lock.withLock { try? FileHandle.standardError.write(contentsOf: stamped(message)) }
    }

    /// The message as a line, after the time. Only under `lock`.
    private func stamped(_ message: String) -> Data {
        Data((format.string(from: Date()) + " " + message + "\n").utf8)
    }
}

// The ways to run Boop and what each takes. Anything else stops with the
// usage: a mistyped flag would otherwise start the menu-bar app, which uses
// Bluetooth and repairs the real hooks.
let raw = Array(CommandLine.arguments.dropFirst())
let (launchHeadless, launchSnapshots, launchCounts) = (raw.contains("--headless"), raw.contains("--snapshots"), raw.contains("--counts"))
let (launchBodyCheck, launchWindowCheck) = (raw.contains("--body-check"), raw.contains("--window-check"))
let (launchOptions, launchFlags): (Set<String>, Set<String>) =
    launchHeadless ? (["--state-dir", "--link", "--socket", "--talk", "--brain", "--name", "--demo", "--record", "--speech-to", "--mind"],
                      ["--headless", "--debug", "--no-open", "--live", "--shoot"])
    : launchSnapshots ? (["--snapshots", "--only"], [])
    : launchBodyCheck ? ([], ["--body-check"])
    : launchWindowCheck ? (["--pictures"], ["--window-check"])
    : raw.contains("--walk") ? (["--walk", "--state-dir"], ["--setup"])
    : launchCounts ? (["--state-dir", "--days"], ["--counts"])
    : (["--state-dir", "--link"], ["--debug"])
let args = Arguments.parse(raw, options: launchOptions, flags: launchFlags, command: "boop", usage: usage)
if launchCounts {
    let dir = args["--state-dir"].map { URL(fileURLWithPath: $0) } ?? AppSettings.defaultStateDir()
    guard let days = Int(args["--days"] ?? "7"), days > 0 else { fail("--days is a count, 1 or more") }
    print(DayCounts.summary(MemoryStore.counts(in: dir), days: days))
    exit(0)
}
CharacterPack.use(bundledCharacter())
if launchHeadless { Headless.run(args) }
if launchSnapshots { MainActor.assumeIsolated { Snapshots.run(args) } }
if launchBodyCheck { MainActor.assumeIsolated { BodyCheck.run() } }
if launchWindowCheck { MainActor.assumeIsolated { WindowCheck.run(pictures: args["--pictures"].map { URL(fileURLWithPath: $0) }) } }
if args["--walk"] != nil { MainActor.assumeIsolated { Walk.run(args) } }
MenuBarApp.run(args)
