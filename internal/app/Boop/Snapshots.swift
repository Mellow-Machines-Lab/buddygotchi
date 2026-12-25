import AgentHooks
import AppKit
import BoopKit
import CoreBluetooth
import LinkKit
import MellowHarness
import SwiftUI

/// `Boop --snapshots DIR`: renders the popover's panes and the menu-bar
/// icons to PNGs, in light and dark, from fixed fixtures, then exits
/// (VERIFICATION.md L0). No runtime, no Bluetooth, and the
/// agents' settings it reads are in a throwaway HOME.
@MainActor
enum Snapshots {
    /// `--only now,tip-volume`: the pictures whose names start so, for a
    /// quick look while you work. The checks of all of them need them all.
    private static var only: [String] = []
    private static func wants(_ name: String) -> Bool { only.isEmpty || only.contains { name.hasPrefix($0) } }

    static func run(_ args: Arguments) -> Never {
        guard let dir = args["--snapshots"] else { fail("--snapshots needs a directory") }
        let out = URL(fileURLWithPath: dir)
        only = args["--only"]?.split(separator: ",").map(String.init) ?? []
        GlobePictures.shared.waits = true
        checkContrast()
        checkSetupNames()
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        do {
            try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
            let home = FileManager.default.temporaryDirectory.appendingPathComponent("boop-snapshots-\(getpid())")
            try FileManager.default.createDirectory(at: home.appendingPathComponent(".claude"), withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: home) }
            // The installer refuses without an agent-hook to call, so give it one.
            let hook = home.appendingPathComponent("bin/\(HookInstaller.client)")
            try FileManager.default.createDirectory(at: hook.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("#!/bin/sh\n".utf8).write(to: hook)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: hook.path)
            let installer = HookInstaller.boop(home: home, hookPath: hook.path)
            let unbuilt = HookInstaller.boop(home: home, hookPath: home.appendingPathComponent("bin/missing").path)
            checkStatusPublishing(installer)

            // Boop itself, when the build can show it.
            let gelState = BoardState(doing: "working", activity: "terminal", mood: "happy", attn: nil, working: 1, vol: 6)
            /// Where each onboarding picture's drops start and its
            /// main button ends, in pixels: the same in every one.
            var onboardingFrames: [(name: String, marks: Int?, bar: Int?)] = []
            OnboardingSound.enabled = false
            if SlimeFeed.canShow {
                checkSlimeHandOver()
                try checkSlimeFadesIn()
                try checkSlimeHiddenHoldsState()
                // Every look onboarding uses, through the board's engine:
                // one it doesn't show as asked fails here.
                for (name, look) in BoardState.onboardingLooks {
                    stages[look.jsonLine] = try SlimeSnapshots.image(look, to: out.appendingPathComponent("slime-onboarding-\(name).png"), free: true)
                }
                _ = try SlimeSnapshots.image(gelState, to: out.appendingPathComponent("slime-working.png"))
                let gelAttention = BoardState(doing: "working", mood: "surprised",
                    attn: .init(agent: "codex", project: "Boop", more: 0, id: 1), working: 1, vol: 6)
                _ = try SlimeSnapshots.image(gelAttention, to: out.appendingPathComponent("slime-needs-you.png"))
                // Lonely's two faces, by closeness's stage.
                for face in ["lonely", "forlorn"] {
                    _ = try SlimeSnapshots.image(BoardState(doing: "idle", mood: face, attn: nil, working: 0, vol: 6), to: out.appendingPathComponent("slime-\(face).png"))
                }
                try checkTyping(installer)
                warmSmallBoops()
            }
            for dark in [false, true] {
                try? installer.remove(.claude)  // the light pictures left it in
                /// The window on `pane` and `tab`, at its one size. An everyday
                /// state is `whole`: nothing cut off, nothing to scroll.
                func shot(_ name: String, _ model: AppModel, pane: Pane, tab: Tab = .now, whole: Bool = true, height: CGFloat = Theme.height, tip: Tip? = nil) {
                    guard wants("\(name)-\(dark ? "dark" : "light")") else { return }
                    (model.pane, model.tab) = (pane, tab)
                    PointedTip.shared.tip = tip
                    do { try stage(LiveBoop.snapshot(model.status, Now(model).look.mood)); try stage(model.status?.snapshot) } catch { fail("snapshots: \(name): \(error)") }
                    let rep = render(PopoverView(model: model, height: height), "\(name)-\(dark ? "dark" : "light")", dark: dark, to: out, whole: whole)
                    guard rep.size == NSSize(width: Theme.width, height: height) else {
                        fail("snapshots: \(name) is \(rep.size), not the window's one size")
                    }
                }
                for (name, model) in overviews(installer) { shot("now-\(name)", model, pane: .overview, whole: !name.hasPrefix("long")) }
                // The window in each of its Boop's colours.
                for color in BuddyColor.all {
                    var its = status(sessions: [["claude", "jetpack", "idle"], ["codex", "landing", "idle"]])
                    its.settings.color = color.id
                    its.snapshot.color = color.id
                    shot("boop-in-\(color.name.lowercased())", model(installer, status: its), pane: .overview, tab: .boop)
                }
                // On a small screen: what's under the scene folds, and then scrolls.
                for name in ["crowded", "needs-you", "long"] {
                    if let small = overviews(installer).first(where: { $0.0 == name })?.1 {
                        shot("small-\(name)", small, pane: .overview, whole: false, height: 560)
                    }
                }
                // Every agent, unfolded.
                if let crowded = overviews(installer).first(where: { $0.0 == "crowded" })?.1 {
                    OpenDetails.shared.show(AgentList.moreKey)
                    shot("now-crowded-open", crowded, pane: .overview, whole: false)
                    OpenDetails.shared.foldLists()
                }
                for (name, phase, words) in [("listening", TalkState.Phase.listening, "Is the login page"), ("listening-start", .listening, ""), ("thinking", .thinking, Long.question),
                                             ("answer", .answer("Nearly. It runs the tests now."), Long.question), ("nothing", .nothing, "")] {
                    let talking = model(installer, status: status(sessions: [["claude", "jetpack", "work"]], listening: phase == .listening))
                    talking.talk.start()
                    if phase == .listening { for level in [0.2, 0.5, 0.9, 0.6, 0.3, 0.7, 1, 0.8, 0.4, 0.2, 0.6, 0.9, 0.5] as [Float] { talking.talk.voice.heard(level) } }
                    (talking.talk.phase, talking.talk.words) = (phase, words)
                    shot("talk-\(name)", talking, pane: .overview)
                }
                // Typed instead: the words on their way, and the next ones under an answer.
                for (name, phase, draft) in [("typing", TalkState.Phase.typing, "is the login page done yet?"), ("typing-long", .typing, Long.question),
                                             ("typing-next", .answer("Nearly. It runs the tests now."), "and Checkout?")] {
                    let typing = model(installer, status: status(sessions: [["claude", "jetpack", "work"]]))
                    (typing.talk.phase, typing.talk.draft) = (phase, draft)
                    shot("talk-\(name)", typing, pane: .overview)
                }
                let noMic = model(installer, status: status(micTrouble: "Allow Boop in System Settings, Privacy & Security, Microphone."))
                noMic.talk.start()
                shot("talk-no-mic", noMic, pane: .overview)
                // The Boop tab: the ring part full in two tints, full, past
                // 100, and on the first day.
                var part = status(growth: Growth(xp: 3_164, today: 64, care: 9))
                part.todayBy = [.turns: .init(n: 8, xp: 40), .ships: .init(n: 1, xp: 10), .fixes: .init(n: 1, xp: 5), .care: .init(n: 3, xp: 9)]
                part.daysInARow = 12
                (part.closeness, part.closeEarns) = (Closeness(value: 70).line, Closeness(value: 70).earns)
                part.bonusXP = 38
                part.growth = Growth(xp: 3_202, today: 102, care: 9)
                part.world?.link.medals = .init(gold: 1, silver: 2, bronze: 1)
                shot("boop", model(installer, status: part), pane: .overview, tab: .boop)
                var full = status(growth: Growth(xp: 3_200, today: 100, care: 12))
                full.todayBy = [.turns: .init(n: 16, xp: 80), .ships: .init(n: 1, xp: 10), .care: .init(n: 4, xp: 12)]
                full.daysInARow = 13
                shot("boop-ring-full", model(installer, status: full), pane: .overview, tab: .boop)
                var past = status(growth: Growth(xp: 3_340, today: 240, care: 30))
                past.todayBy = [.turns: .init(n: 36, xp: 180), .ships: .init(n: 3, xp: 30), .care: .init(n: 10, xp: 30)]
                shot("boop-past-the-ring", model(installer, status: past), pane: .overview, tab: .boop)
                // Closeness at its other stages: missing you, and at its
                // loneliest, with the Mac's lonely notice on.
                var missing = status(mood: "lonely", growth: Growth(xp: 3_164, today: 52, care: 0))
                missing.todayBy = [.turns: .init(n: 6, xp: 30), .ships: .init(n: 1, xp: 10)]
                (missing.closeness, missing.closeEarns) = (Closeness(value: 30).line, Closeness(value: 30).earns)
                missing.bonusXP = 12
                shot("boop-misses-you", model(installer, status: missing), pane: .overview, tab: .boop)
                var lonely = missing
                (lonely.closeness, lonely.closeEarns) = (Closeness(value: 8).line, Closeness(value: 8).earns)
                (lonely.bonusXP, lonely.lonelyNotice) = (4, "2026-11-08")
                lonely.snapshot.mood = "forlorn"
                shot("boop-lonely", model(installer, status: lonely), pane: .overview, tab: .boop)
                shot("now-lonely", model(installer, status: lonely), pane: .overview)
                var newborn = status(growth: Growth())
                (newborn.notes, newborn.week) = ([], [.init(day: "2026-11-08", xp: 0, today: "2026-11-08")])
                shot("boop-first-day", model(installer, status: newborn), pane: .overview, tab: .boop)
                shot("boop-long", model(installer, status: longOverview(installer).status), pane: .overview, tab: .boop, whole: false)
                // The third day: four dashed days before the first ring, the first one full.
                var young = status(growth: Growth(xp: 160, today: 12))
                young.week = [("2026-11-06", 100), ("2026-11-07", 48), ("2026-11-08", 12)].map { .init(day: $0, xp: $1, today: "2026-11-08") }
                shot("boop-third-day", model(installer, status: young), pane: .overview, tab: .boop)
                // The World tab: the league; a buddy's card open, sent, sending
                // and failed; your own; a small league; off.
                shot("world", model(installer, status: status()), pane: .overview, tab: .world)
                OpenDetails.shared.show(WorldPane.moreKey)
                shot("world-more", model(installer, status: status()), pane: .overview, tab: .world, whole: false)
                OpenDetails.shared.foldLists()
                let week = model(installer, status: status())
                week.worldBoard = .week
                shot("world-week", week, pane: .overview, tab: .world)
                var withCard = status()
                withCard.world?.link.profile = Self.bean
                let card = model(installer, status: withCard)
                card.worldPick = "b-bean"
                shot("world-card", card, pane: .overview, tab: .world)
                card.worldSent["b-bean"] = .init(sent: [.wave])
                shot("world-card-sent", card, pane: .overview, tab: .world)
                card.worldSent["b-bean"] = .init(sending: .boop)
                shot("world-card-sending", card, pane: .overview, tab: .world)
                card.worldSent["b-bean"] = .init(failed: .boop)
                shot("world-card-failed", card, pane: .overview, tab: .world)
                var small = status()
                small.world?.link.league = World.League(week: "2026-11-23", endsAt: ISO8601DateFormatter().string(from: Date().addingTimeInterval(86_400 * 4)),
                                                        total: 3, awake: 2, withXP: 2,
                                                        rows: [.init(place: 1, id: "b-me", name: "Mochi", level: 2, color: 0, activity: .coding, xp: 85),
                                                               .init(place: 2, id: "b-pip", name: "Pip", level: 1, color: 0, activity: .idle, xp: 40),
                                                               .init(place: 3, id: "b-dot", name: "Dot", level: 1, color: 0, activity: .asleep, xp: 0)],
                                                        me: .init(place: 1, xp: 85, topPercent: 50, ahead: nil, behind: .init(id: "b-pip", name: "Pip", by: 45)))
                shot("world-small", model(installer, status: small), pane: .overview, tab: .world)
                let mine = model(installer, status: status())
                mine.worldPick = "b-me"
                shot("world-card-you", mine, pane: .overview, tab: .world)
                // What other buddies did: one held, one that didn't play, and many.
                var held = status()
                held.world?.link.today.insert(.init(counts: [.init(kind: .heart, n: 1)], region: .americas, held: true,
                                                    at: Calendar.current.startOfDay(for: Date()).addingTimeInterval(11 * 3600)), at: 0)
                let heldBack = model(installer, status: held)
                heldBack.worldBoard = .arrivals
                shot("world-arrivals-held", heldBack, pane: .overview, tab: .world)
                var many = status()
                let start = Calendar.current.startOfDay(for: Date())
                // In steps, with their types: as one expression it's too slow
                // for CI's compiler to type-check.
                let kinds: [World.GestureKind] = [.boop, .wave, .heart]
                var arrivals: [WorldLink.Arrival] = (0..<9).map { (i: Int) -> WorldLink.Arrival in
                    WorldLink.Arrival(counts: [.init(kind: kinds[i % 3], n: 1 + i % 2)], region: World.Region.allCases[i % 3],
                                      at: start.addingTimeInterval(Double(12 * 3600 - i * 1800)))
                }
                arrivals.append(WorldLink.Arrival(counts: [.init(kind: .boop, n: 4)], region: nil, plays: false,
                                                  at: start.addingTimeInterval(3600)))
                many.world?.link.today = arrivals
                let came = model(installer, status: many)
                came.worldBoard = .arrivals
                shot("world-arrivals-many", came, pane: .overview, tab: .world)
                // The world from before, and it isn't answering now.
                var stale = status()
                stale.world?.link.trouble = "the world didn't answer"
                shot("world-stale", model(installer, status: stale), pane: .overview, tab: .world)
                // On, and not in it yet.
                var joining = status()
                joining.world?.inWorld = false
                joining.world?.link.joined = false
                shot("world-joining", model(installer, status: joining), pane: .overview, tab: .world)
                // On, never joined, and the Mac offline: the trouble, said once.
                joining.world?.link.league = nil
                joining.world?.link.today = []
                joining.world?.link.trouble = "the world didn't answer"
                shot("world-joining-trouble", model(installer, status: joining), pane: .overview, tab: .world)
                var loading = status()
                loading.world?.link.league = nil
                loading.world?.link.today = []
                shot("world-loading", model(installer, status: loading), pane: .overview, tab: .world)
                loading.world?.link.trouble = "the world didn't answer"
                shot("world-trouble", model(installer, status: loading), pane: .overview, tab: .world)
                var nowhere = status()
                nowhere.world = nil
                shot("world-unreachable", model(installer, status: nowhere), pane: .overview, tab: .world)
                var worldless = status()
                worldless.settings.answerWorld(join: false)
                shot("world-off", model(installer, status: worldless), pane: .overview, tab: .world)
                shot("more-world-off", model(installer, status: worldless), pane: .more)
                let stuck = model(installer, status: nil)
                stuck.startError = AppModel.startProblem(Runtime.OpenError.locked("/tmp/boop"))
                shot("world-not-running", stuck, pane: .overview, tab: .world)
                // What Boop knows: with notes, with a section still empty, with none.
                shot("memory", model(installer, status: status()), pane: .memory)
                var partly = status()
                partly.settings.weatherGuess = .init(city: "London", latitude: 51.5, longitude: -0.1)
                partly.notes.removeAll { $0.section == .work }
                shot("memory-partly", model(installer, status: partly), pane: .memory)
                var noDreams = status()
                noDreams.writerTools = [.claude]
                noDreams.settings.dreams = false
                shot("memory-dreams-off", model(installer, status: noDreams), pane: .memory)
                var unknown = status()
                (unknown.notes, unknown.recently) = ([], [])
                (unknown.settings.weatherCity, unknown.settings.weatherNotFound) = ("Lodnon", "Lodnon")
                shot("memory-empty", model(installer, status: unknown), pane: .memory)
                var longMemory = status(name: Long.name)
                (longMemory.notes, longMemory.recently) = (longNotes, longDays)
                shot("memory-long", model(installer, status: longMemory), pane: .memory, whole: false)
                shot("memory-not-running", model(installer, status: nil), pane: .memory)
                // A note just forgotten, its Undo still there, and a second pinned note first.
                var forgetting = status()
                forgetting.notes.append(.init(id: 14, section: .you, days: ["2026-10-21"], pinned: true, text: "You call the board \"the slime\"."))
                PendingForgets.shared.show(12)
                shot("memory-forget-pending", model(installer, status: forgetting), pane: .memory)
                PendingForgets.shared.reset()
                let settings = model(installer, status: status(sessions: [["codex", "landing", "work"]]))
                try? installer.install(.claude)
                settings.refreshHooks()
                settings.restartAgents = true
                settings.status?.settings.board = "b00p-01dd"  // the board it remembered
                shot("settings", settings, pane: .settings)
                shot("colour", settings, pane: .colour)
                shot("board", settings, pane: .board)
                for tip in Tip.allCases {
                    shot("tip-\(tip)", settings, pane: [.world, .mac, .board, .lively, .login, .bug, .uninstall].contains(tip) ? .more : tip == .sits ? .board : .settings, tip: tip)
                }
                PointedTip.shared.tip = nil
                // No tool on this Mac to think with: what Lively needs.
                shot("lively-no-tool", settings, pane: .lively)
                // The step to Lively, with one tool and with both; then Lively, signed out too.
                settings.status?.writerTools = [.claude]
                shot("lively", settings, pane: .lively)
                var feral = status(sessions: [["codex", "landing", "work"]])
                (feral.settings.writer, feral.writerTools, feral.settings.soul) = (.claude, [.claude, .codex], "feral")
                let menace = model(installer, status: feral)
                shot("lively-change", menace, pane: .lively)
                shot("settings-lively", menace, pane: .settings)
                shot("more-lively", menace, pane: .more)
                shot("voice", menace, pane: .voice)
                menace.status?.writerSignedOut = true
                shot("settings-lively-signed-out", menace, pane: .settings)
                shot("agents", settings, pane: .agents)
                try checkCodexApprovals(installer) { shot("agents-codex-\($0)", $1, pane: .agents) }
                shot("more", settings, pane: .more)
                // The page behind Mail and calendar, as this Mac's access has it.
                shot("mail", settings, pane: .alerts)
                // Renaming: the field under the Name row, and a week's wait after.
                let renaming = model(installer, status: status())
                renaming.renameDraft = "Mochi Jr"
                shot("colour-renaming", renaming, pane: .colour)
                renaming.renameDraft = "Mochi: the second"
                shot("colour-renaming-issue", renaming, pane: .colour)
                var locked = status()
                locked.nextRename = Date().addingTimeInterval(4 * 86_400)
                shot("colour-rename-locked", model(installer, status: locked), pane: .colour)
                // Shown in the world as "a buddy".
                var hidden = status()
                hidden.world?.link.nameHidden = true
                shot("colour-world-name-hidden", model(installer, status: hidden), pane: .colour)
                try? installer.remove(.claude)
                shot("agents-no-hook", model(unbuilt, status: status()), pane: .agents)
                // A copy on another folder tried to connect Claude, and the
                // Overview's notice was closed: the row still says why.
                let failed = model(installer, status: status(), ownsHooks: false)
                failed.install(.claude)
                failed.dismissHookError(.claude)
                shot("agents-hook-failed", failed, pane: .agents)
                    // The body away and Claude's hooks needing a repair.
                let offline = model(installer, status: status(connected: false, brain: "rules"))
                offline.hooks[.claude] = .outdated
                shot("settings-offline-nokey", offline, pane: .settings)
                // Claude's hooks turned off by the person: only Remove.
                let off = model(installer, status: status())
                off.hooks[.claude] = .hooksOff(installer.configURL(.claude).path)
                shot("agents-hooks-off", off, pane: .agents)
                let stopped = model(installer, status: nil)
                stopped.startError = AppModel.startProblem(Runtime.OpenError.locked("/tmp/boop"))
                shot("settings-not-running", stopped, pane: .settings)
                // Opening at login waits for System Settings, and a bare binary can't.
                let approval = model(installer, status: status())
                approval.loginItem = LoginItem(state: { .needsApproval }, set: { _ in })
                approval.refreshLoginItem()
                shot("more-login-approval", approval, pane: .more)
                let bare = model(installer, status: status())
                bare.loginItem = .unavailable
                bare.refreshLoginItem()
                shot("more-login-unavailable", bare, pane: .more)
                // The board runs older firmware than the app carries, and then it's being written.
                let behind = model(installer, status: status())
                behind.boardFirmware = [BoardFirmware(board: fixtureBoard, chip: .esp32s3, flashSize: 16 << 20, version: "1.1.0", sha: "abc1234")]
                shot("board-firmware-offer", behind, pane: .board)
                behind.firmwareWrite = .writing(0.42)
                shot("board-firmware-writing", behind, pane: .board)
                behind.firmwareWrite = .failed("plug Mochi’s body into this Mac with a USB cable that carries data, then try again.")
                shot("board-firmware-failed", behind, pane: .board)
                shot("settings-bluetooth-off", model(installer, status: status(connected: false, linkTrouble: bluetooth(.poweredOff))),
                     pane: .settings)
                // Its body on the screen (the simulator), which has a switch while it's on.
                let simulated = model(installer, status: status())
                simulated.usingSimulator = true
                shot("more-on-screen-on", simulated, pane: .more)
                // A card with another pack than the app's, and no card or pack: no voice.
                shot("settings-old-voice", model(installer, status: status(voice: "0123456789abcdef")), pane: .settings)
                shot("settings-no-voice", model(installer, status: status(voice: "none")), pane: .settings)
                // Firmware too old for the kit: the looks, but no reactions (linkkit/SPEC.md §6).
                shot("settings-old-firmware", model(installer, status: status(deviceTrouble: "the device's firmware is too old for this app: flash it")),
                     pane: .settings)

                // The longest name, and the longest words in each row.
                let longSettings = model(installer, status: status(connected: true, name: Long.name, deviceTrouble: Long.detail), ownsHooks: false)
                longSettings.status?.settings.board = "b00p-01dd"
                longSettings.hookErrors[.claude] = Long.detail
                longSettings.loginItemError = Long.detail
                longSettings.boardFirmware = [BoardFirmware(board: fixtureBoard, chip: .esp32s3, flashSize: 16 << 20, version: "1.1.0-rc.12+abcdef1234", sha: "abc1234")]
                longSettings.firmwareWrite = .failed(Long.detail)
                shot("settings-long", longSettings, pane: .settings, whole: false)
                shot("agents-long", longSettings, pane: .agents, whole: false)
                shot("more-long", longSettings, pane: .more, whole: false)
                shot("board-long", longSettings, pane: .board, whole: false)

                // "Report a bug": being written, ready to email, and not made.
                let reporter = model(installer, status: status())
                let phases: [(String, BugReportModel.Phase)] = [
                    ("writing", .writing),
                    ("ready", .ready(zip: URL(fileURLWithPath: "/tmp/bug-reports/boop-bug-report-2026-12-06-101530.zip"))),
                    ("failed", .failed("Your words are still here. Try again.")),
                ]
                for (name, phase) in phases {
                    guard wants("bug-report") else { continue }
                    let bug = BugReportModel(app: reporter)
                    bug.note = "The face froze after I plugged the board in. It came back when I quit Boop and opened it again."
                    bug.phase = phase
                    render(BugReportView(model: bug), "bug-report-\(name)-\(dark ? "dark" : "light")", dark: dark, to: out)
                }

                let bareHome = home.appendingPathComponent("no-agents")
                try FileManager.default.createDirectory(at: bareHome, withIntermediateDirectories: true)
                let noAgents = HookInstaller.boop(home: bareHome, hookPath: hook.path)
                // Codex alone.
                let codexHome = home.appendingPathComponent("codex-alone")
                try FileManager.default.createDirectory(at: codexHome.appendingPathComponent(".codex"), withIntermediateDirectories: true)
                let codexAlone = HookInstaller.boop(home: codexHome, hookPath: hook.path)
                for (name, onboarding) in onboardings(installer, noAgents: noAgents, codexAlone: codexAlone, unbuilt: unbuilt) {
                    let picture = "onboarding-\(name)-\(dark ? "dark" : "light")"
                    guard wants(picture) else { continue }
                    // Setup opens whole too, but for a name or words at their longest and details you open.
                    let whole = !["long", "unbroken", "what-gets-added"].contains { name.contains($0) }
                    try stage(onboarding.look)
                    let rep = render(OnboardingView(model: onboarding), picture, dark: dark, to: out, whole: whole)
                    onboardingFrames.append((picture, onboardingMarksTop(rep), onboardingBarFoot(rep)))
                }
                // A full league with your own row far under it.
                var far = status()
                if var board = far.world?.link.league?.today, var me = board.me {
                    let first = board.rows[0]
                    board.rows = (1...10).map { .init(place: $0, id: "b-\($0)", name: "Buddy \($0)", level: 4, color: 0, activity: .coding, xp: 260 - 10 * $0) }
                        + [.init(place: 14, id: "b-me", name: "Mochi", level: 7, color: first.color, activity: .coding, xp: 96)]
                    me.place = 14
                    board.me = me
                    far.world?.link.league?.today = board
                }
                shot("world-far", model(installer, status: far), pane: .overview, tab: .world)
                if wants("stack") { renderStacks(installer, dark: dark, to: out) }
                renderIcons(dark: dark, to: out)
            }
            if !onboardingFrames.isEmpty { checkOnboardingFrame(onboardingFrames) }
            guard cutOff.isEmpty else { fail("snapshots: cut off in a scroll view:\n" + cutOff.joined(separator: "\n")) }
        } catch {
            fail("snapshots: \(error)")
        }
        exit(0)
    }

    // MARK: Onboarding's frame

    /// Every onboarding picture has its drops' top and its main
    /// button's foot at one height: the frame doesn't move from act to
    /// act, or state to state, whatever an act holds. The finale has no drops.
    static func checkOnboardingFrame(_ frames: [(name: String, marks: Int?, bar: Int?)]) {
        guard let first = frames.first, let marks = first.marks, let bar = first.bar else {
            fail("snapshots: onboarding: no drops or main button in \(frames.first?.name ?? "any picture")")
        }
        // Half a point either way, for antialiasing.
        let off = frames.filter { frame in
            guard let b = frame.bar else { return true }
            // The finale's trophy is up where the drops were, so it has none.
            if frame.name.hasPrefix("onboarding-10-finale") { return frame.marks != nil || abs(b - bar) > 1 }
            guard let m = frame.marks else { return true }
            return abs(m - marks) > 1 || abs(b - bar) > 1
        }
        guard off.isEmpty else {
            fail("snapshots: onboarding's frame moves: drops at \(marks) px and the button's foot at \(bar) px in \(first.name), but "
                 + off.map { "\($0.name) \($0.marks.map(String.init) ?? "none")/\($0.bar.map(String.init) ?? "none")" }.joined(separator: ", "))
        }
        print("onboarding frame: \(frames.count) pictures, drops at \(CGFloat(marks) / scale) pt, "
              + "the main button's foot at \(CGFloat(bar) / scale) pt in every one")
    }

    /// Whether a pixel isn't the paper.
    private static func inked(_ rep: NSBitmapImageRep, _ x: Int, _ y: Int, paper: NSColor) -> Bool {
        guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return false }
        return abs(c.redComponent - paper.redComponent) + abs(c.greenComponent - paper.greenComponent)
            + abs(c.blueComponent - paper.blueComponent) > 0.08
    }

    /// The drops' first row, across the window's middle.
    static func onboardingMarksTop(_ rep: NSBitmapImageRep) -> Int? {
        guard let paper = rep.colorAt(x: 2, y: 2)?.usingColorSpace(.sRGB) else { return nil }
        let px = { (pt: CGFloat) in Int(pt * scale) }
        return (0..<px(40)).first { y in stride(from: px(280), to: px(440), by: 1).contains { inked(rep, $0, y, paper: paper) } }
    }

    /// The main button's last inked row, up from the window's foot, just
    /// inside its right end.
    static func onboardingBarFoot(_ rep: NSBitmapImageRep) -> Int? {
        guard let paper = rep.colorAt(x: 2, y: rep.pixelsHigh - 3)?.usingColorSpace(.sRGB) else { return nil }
        let x = Int((OnboardingView.size.width - OnboardingView.side - Theme.buttonMain / 2) * scale)
        return stride(from: rep.pixelsHigh - 1, to: rep.pixelsHigh / 2, by: -1).first { inked(rep, x, $0, paper: paper) }
    }

    /// Onboarding's acts, and the states of them worth seeing, each on a
    /// model of its own.
    /// `noAgents` finds neither agent, `codexAlone` one; `unbuilt` has no agent-hook to call.
    static func onboardings(_ installer: HookInstaller, noAgents: HookInstaller, codexAlone: HookInstaller, unbuilt: HookInstaller) -> [(String, OnboardingModel)] {
        func at(_ act: Onboarding.Act, status: Runtime.Status? = nil, installer: HookInstaller = installer,
                _ set: (OnboardingModel) -> Void = { _ in }) -> OnboardingModel {
            let app = model(installer, status: status)
            app.setup.name = act.index >= Onboarding.Act.makeMeYours.index ? "Mochi" : ""
            let onboarding = OnboardingModel(app: app, act: act, stateDir: URL(fileURLWithPath: "/tmp/boop-snapshots-onboarding"))
            set(onboarding)
            onboarding.feed.stillStage = { stages[staged($0).jsonLine] }
            onboarding.greeted = true
            return onboarding
        }
        var noNights = status()
        noNights.settings.dreams = false
        let firmware = [BoardFirmware(board: fixtureBoard, chip: .esp32s3, flashSize: 16 << 20, version: "1.1.0", sha: "abc1234")]
        let behind = at(.body, status: status()) {
            $0.body = .joined
            $0.app.boardFirmware = firmware
        }
        return [
            ("1-hello", at(.hello)),
            ("2-what-i-do", at(.whatIDo)),
            ("3-name", at(.makeMeYours)),
            ("3-name-invalid", at(.makeMeYours) { $0.app.setup.editName("Mochi: Pip") }),
            ("3-name-unicode", at(.makeMeYours) { $0.app.setup.editName("우리의작은친구말랑이") }),
            ("4-body-intro", at(.body)),
            ("4-body-looking", at(.body, status: status(connected: false)) { $0.body = .looking }),
            ("4-body-bluetooth-off", at(.body, status: status(connected: false, linkTrouble: bluetooth(.poweredOff))) {
                $0.body = .looking
            }),
            // Refused at macOS's prompt: Privacy & Security, not Bluetooth's own settings.
            ("4-body-bluetooth-refused", at(.body, status: status(connected: false, linkTrouble: bluetooth(.unauthorized))) {
                $0.body = .looking
            }),
            ("4-body-found", at(.body, status: status()) { $0.body = .looking }),
            ("4-body-cant-start", at(.body) {
                $0.body = .looking
                $0.app.startError = AppModel.startProblem(Runtime.OpenError.locked("/tmp/boop"))
            }),
            ("4-body-joined", at(.body, status: status()) { $0.body = .joined }),
            ("4-body-joined-hungry", behind),
            // The update eating, and one that couldn't.
            ("4-body-joined-feeding", at(.body, status: status()) {
                $0.body = .joined
                $0.app.boardFirmware = firmware
                $0.app.firmwareWrite = .writing(0.42)
            }),
            ("4-body-joined-feed-failed", at(.body, status: status()) {
                $0.body = .joined
                $0.app.boardFirmware = firmware
                $0.app.firmwareWrite = .failed("plug Mochi’s body into this Mac with a USB cable that carries data, then try again.")
            }),
            ("4-body-joined-no-voice", at(.body, status: status(voice: "none")) { $0.body = .joined }),
            // Debug mode asks where to live; then the desk, picked.
            ("4-body-pick", at(.body) { $0.simulatorHere = true }),
            ("4-body-on-desk", at(.body) {
                $0.simulatorHere = true
                $0.home = .desk
            }),
            // On the screen, chosen above.
            ("4-body-on-screen", at(.body) {
                $0.simulatorHere = true
                $0.app.startOnSimulator = true
            }),
            ("4-body-on-screen-looking", at(.body, status: status(connected: false)) {
                $0.app.startOnSimulator = true
                $0.body = .looking
            }),
            ("4-body-on-screen-found", at(.body, status: status()) {
                $0.app.startOnSimulator = true
                $0.body = .looking
            }),
            ("4-body-on-screen-joined", at(.body, status: status()) {
                $0.app.startOnSimulator = true
                $0.body = .joined
            }),
            ("5-how-to-on-screen", at(.howTo, status: status()) {
                $0.app.startOnSimulator = true
                $0.body = .joined
                $0.progress.lessons = [.tap]
            }),
            ("5-how-to-on-screen-done", at(.howTo, status: status(brain: "rules")) {
                $0.app.startOnSimulator = true
                $0.body = .joined
                $0.progress.lessons = [.tap, .button, .amber, .talk]
                $0.talk = .heard("Hi Boop")
            }),
            // Back from act 5 after "I don't have my Boop yet", or a launch past the board.
            ("4-body-back-after-skipping", at(.howTo, status: status(connected: false)) { $0.progress.move(to: .body) }),
            ("5-how-to", at(.howTo, status: status()) {
                $0.body = .joined
                $0.progress.lessons = [.tap]
            }),
            // Two done, and the practice request on its top line in amber.
            ("5-how-to-amber", at(.howTo, status: status()) {
                $0.body = .joined
                $0.progress.lessons = [.tap, .button]
                $0.progress.practiceUp = true
            }),
            ("5-how-to-no-board", at(.howTo, status: status(connected: false))),
            ("5-how-to-talk", at(.howTo, status: status()) {
                $0.body = .joined
                $0.progress.lessons = [.tap, .button, .amber]
            }),
            ("5-how-to-heard-nothing", at(.howTo, status: status()) {
                $0.body = .joined
                $0.progress.lessons = [.tap, .button, .amber]
                $0.talk = .nothing
            }),
            // What it heard.
            ("5-how-to-heard", at(.howTo, status: status(brain: "rules")) {
                $0.body = .joined
                $0.progress.lessons = [.tap, .button, .amber, .talk]
                $0.talk = .heard("Hi Boop, can you hear me from all the way over here on my desk?")
            }),
            // All four done.
            ("5-how-to-all-done", at(.howTo, status: status(brain: "rules")) {
                $0.body = .joined
                $0.progress.lessons = [.tap, .button, .amber, .talk]
                $0.talk = .heard("Hi Boop")
            }),
            ("6-agents", at(.agents, status: status()) { $0.app.setup.agents = [.claude] }),
            ("6-agents-no-nights", at(.agents, status: noNights) { $0.app.setup.agents = [.claude] }),
            // Neither agent on this Mac; the agent-hook missing; a hook that couldn't go in.
            ("6-agents-none", at(.agents, status: status(), installer: noAgents)),
            ("6-agents-codex", at(.agents, status: status(), installer: codexAlone) { $0.app.setup.agents = [.codex] }),
            ("6-agents-client-missing", at(.agents, status: status(), installer: unbuilt) { $0.app.setup.agents = [.claude] }),
            ("6-agents-hook-error", at(.agents, status: status()) {
                $0.app.setup.agents = [.claude]
                $0.app.hookErrors[.claude] = "couldn't write ~/.claude/settings.json: permission denied"
            }),
            ("6-agents-what-gets-added", at(.agents, status: status()) {
                $0.app.setup.agents = [.claude]
                $0.showHooks = true
            }),
            ("6-agents-hello", at(.agents, status: status()) { $0.connected = true }),
            ("6-agents-heard", at(.agents, status: status()) {
                $0.connected = true
                $0.progress.heard = "claude"
            }),
            // The tour: the words fell, and the turn finished.
            ("6-agents-tour", at(.agents, status: status(base: "idle", sessions: [["claude", "landing", "idle", "Tidy the README"]])) {
                $0.body = .joined
                $0.connected = true
                $0.progress.heard = "claude"
                $0.progress.tour = [.words]
            }),
            ("6-agents-tour-on-screen", at(.agents, status: status(base: "idle", sessions: [["claude", "landing", "idle", "Tidy the README"]])) {
                $0.app.startOnSimulator = true
                $0.body = .joined
                $0.connected = true
                $0.progress.heard = "claude"
                $0.progress.tour = [.words]
            }),
            ("6-agents-tour-done", at(.agents, status: status(base: "idle", sessions: [["claude", "landing", "idle"]])) {
                $0.body = .joined
                $0.connected = true
                $0.progress.heard = "claude"
                $0.progress.tour = Set(Onboarding.Progress.Tour.allCases)
            }),
            ("7-small-things", at(.smallThings, status: status()) { $0.app.status?.writerTools = [.claude] }),
            ("7-small-things-no-tool", at(.smallThings, status: status())),
            ("7-small-things-silent", at(.smallThings, status: status(vol: 0))),
            ("7-small-things-login-off", at(.smallThings, status: status()) {
                $0.app.loginItem = LoginItem(state: { .off }, set: { _ in })
                $0.app.refreshLoginItem()
            }),
            ("7-small-things-off", at(.smallThings, status: status(vol: 0)) {
                $0.app.loginItem = LoginItem(state: { .off }, set: { _ in })
                $0.app.refreshLoginItem()
            }),
            ("7-small-things-mic-allowed", at(.smallThings, status: status()) { $0.mic = .allowed }),
            ("7-small-things-mic-asking", at(.smallThings, status: status()) { $0.mic = .asking }),
            ("7-small-things-mic-refused", at(.smallThings, status: status()) {
                $0.mic = .refused("Allow Boop in System Settings → Privacy & Security → Microphone.")
            }),
            ("7-small-things-login-approval", at(.smallThings, status: status()) {
                $0.app.loginItem = LoginItem(state: { .needsApproval }, set: { _ in })
                $0.app.refreshLoginItem()
            }),
            // Act 5's push-to-talk had the mic allowed: no card for it.
            ("7-small-things-mic-allowed-before", at(.smallThings, status: status()) { $0.askMic = false }),
            // `make dev`'s bare binary, which can't open at login.
            ("7-small-things-from-terminal", at(.smallThings, status: status()) {
                $0.app.loginItem = .unavailable
                $0.app.refreshLoginItem()
            }),
            // The longest name wherever an act says it, and the longest words heard.
            ("3-name-long", at(.makeMeYours) { $0.app.setup.editName(Long.name) }),
            ("3-name-unbroken", at(.makeMeYours) { $0.app.setup.editName(Long.unbroken) }),
            ("4-body-long", at(.body, status: status(connected: false, name: Long.name)) { $0.app.setup.name = Long.name }),
            ("4-body-long-unbroken", at(.body, status: status(connected: false, name: Long.unbroken)) { $0.app.setup.name = Long.unbroken }),
            ("4-body-long-no-voice", at(.body, status: status(name: Long.name, voice: "none")) {
                $0.app.setup.name = Long.name
                $0.body = .joined
            }),
            ("5-how-to-long", at(.howTo, status: status(name: Long.name, brain: "rules")) {
                $0.app.setup.name = Long.name
                $0.body = .joined
                $0.progress.lessons = [.tap, .button, .amber]
                $0.talk = .heard(Long.thread + " " + Long.thread)
            }),
            ("5-how-to-long-unbroken", at(.howTo, status: status(name: Long.unbroken)) {
                $0.app.setup.name = Long.unbroken
                $0.body = .joined
                $0.progress.lessons = [.tap, .button, .amber]
            }),
            // No name in acts 6 and 7: their longest words are errors.
            ("6-agents-long", at(.agents, status: status(name: Long.name)) {
                $0.app.setup.name = Long.name
                $0.connected = true
                $0.progress.heard = "claude"
                $0.app.hookErrors[.codex] = Long.detail
            }),
            ("7-small-things-long", at(.smallThings, status: status(name: Long.name)) {
                $0.app.setup.name = Long.name
                $0.app.loginItemError = Long.detail
                $0.mic = .refused(Long.detail)
            }),
            ("8-world", at(.world, status: status())),
            ("8-world-long", at(.world, status: status(name: Long.name)) { $0.app.setup.name = Long.name }),
            ("8-world-unbroken", at(.world, status: status(name: Long.unbroken)) { $0.app.setup.name = Long.unbroken }),
            // Who it should be: both tools here, one with another soul picked, and none.
            ("9-mind", at(.mind, status: status()) { $0.app.status?.writerTools = [.claude, .codex] }),
            ("9-mind-one-tool", at(.mind, status: status()) {
                $0.app.status?.writerTools = [.claude]
                $0.soul = "feral"
            }),
            // The one tool here is signed out: said before it's picked.
            ("9-mind-claude", at(.mind, status: status()) { $0.app.status?.writerTools = [.claude] }),
            ("9-mind-codex", at(.mind, status: status()) { $0.app.status?.writerTools = [.codex] }),
            ("9-mind-signed-out", at(.mind, status: status()) {
                $0.app.status?.writerTools = [.claude]
                $0.app.status?.writerReady = [.claude: .signedOut]
            }),
            ("9-mind-none", at(.mind, status: status())),
            ("9-mind-long", at(.mind, status: status(name: Long.name)) {
                $0.app.setup.name = Long.name
                $0.app.status?.writerTools = [.claude, .codex]
                $0.soul = "hype"
            }),
            ("10-finale-long", at(.finale, status: status(name: Long.name)) { $0.app.setup.name = Long.name }),
            ("10-finale-unbroken", at(.finale, status: status(connected: false, name: Long.unbroken)) { $0.app.setup.name = Long.unbroken }),
            // A board: the drawer's tip.
            ("10-finale", at(.finale, status: status())),
            // A body on the screen: a click, and where to switch once a board comes.
            ("10-finale-on-screen", at(.finale, status: status()) { $0.app.startOnSimulator = true }),
            // After "I don't have my Boop yet": the Mac's way of each tip.
            ("10-finale-no-board", at(.finale, status: status(connected: false))),
        ]
    }

    /// Reading Codex's sidebar has a yes of its own: a repair keeps it, and
    /// disconnecting forgets it.
    static func checkCodexApprovals(_ installer: HookInstaller, _ shot: (String, AppModel) -> Void) throws {
        try FileManager.default.createDirectory(at: installer.home.appendingPathComponent(".codex"), withIntermediateDirectories: true)
        let model = model(installer, status: status(sessions: [["codex", "landing", "work"]]))
        model.install(.codex)
        guard model.hooks[.codex] == .installed, !model.codexApprovalAlerts else { fail("agents: connecting Codex turned its approvals on") }
        shot("off", model)
        model.change { $0.codexApprovalAlerts = true }
        model.install(.codex)
        guard model.codexApprovalAlerts else { fail("agents: a repair forgot the approvals' yes") }
        shot("on", model)
        model.remove(.codex)
        guard !model.codexApprovalAlerts else { fail("agents: disconnecting Codex kept its approvals on") }
        model.install(.codex)
        guard !model.codexApprovalAlerts else { fail("agents: connecting again turned Codex's approvals on") }
        model.remove(.codex)
        print("agents: Codex's approvals kept their own yes")
    }

    /// The views' status changes only while the popover or onboarding
    /// shows it, only when something they show changed, and never for the
    /// work stream's lanes, which change every few hundred milliseconds
    /// while an agent works. The menu-bar icon reads the latest all along.
    static func checkStatusPublishing(_ installer: HookInstaller) {
        let model = model(installer, status: nil)
        var published = 0
        let watch = model.$status.dropFirst().sink { _ in published += 1 }
        defer { watch.cancel() }
        // One session, the same each time, as the runtime keeps it: only the lanes move.
        let session = status(sessions: [["claude", "jetpack", "work"]])
        func lanes(_ count: Int) -> Runtime.Status {
            var working = session
            working.snapshot.calls = [.init(slot: 0, count: count, word: "Read")]
            return working
        }
        model.take(lanes(1))
        guard published == 0, model.latest?.snapshot.calls == [], FaceMood(model.latest) == .working else {
            fail("snapshots: a closed popover's status changed, or kept the lanes")
        }
        model.shown = true
        guard published == 1, model.status == model.latest else { fail("snapshots: the popover opened on a stale status") }
        model.take(lanes(2))
        guard published == 1 else { fail("snapshots: the work stream's lanes changed the popover's status") }
        model.take(status(base: "asleep"))
        guard published == 2 else { fail("snapshots: the popover missed a change") }
        model.shown = false
        model.take(lanes(3))
        guard published == 2 else { fail("snapshots: a closed popover's status changed") }
        model.onboardingShown = true
        guard published == 3, model.status == model.latest else { fail("snapshots: onboarding showed a stale status") }
        // Onboarding's own slime is fed its snapshot, so it keeps the lanes:
        // the agent's work shows on it after the hello.
        model.take(lanes(4))
        guard published == 4, model.status?.snapshot.calls.first?.count == 4 else {
            fail("snapshots: onboarding's status lost the work stream's lanes")
        }
        print("status: published only when shown and changed, without the lanes but for onboarding")
    }

    /// One Boop for each feed, which every view showing it draws, as
    /// onboarding's acts change: a new view starts with its last picture,
    /// and the view before, going after the new one came, can't hide it.
    static func checkSlimeHandOver() {
        let feed = SlimeFeed(), old = SlimeFaceView(), new = SlimeFaceView()
        defer { feed.close() }
        feed.preload()
        let page = feed.quiet
        feed.add(old)
        feed.update(.onboarding(), visible: true, from: old)
        SlimeSnapshots.wait { old.isDrawn }
        feed.add(new)
        feed.remove(old)
        guard let page, feed.quiet === page, new.isDrawn, feed.holder === new else {
            fail("snapshots: Boop didn't carry on into the next view")
        }
        feed.remove(new)
        guard feed.quiet === page, feed.holder == nil else { fail("snapshots: Boop is still shown in a view that went") }
        print("slime: one Boop, handed from view to view")
    }

    /// A view is clear until the board's first picture, which
    /// fades in over `SlimeFaceView.fadeIn` (0.25 s), so the slime never
    /// pops in; and it shows Boop without the board's lane.
    static func checkSlimeFadesIn() throws {
        guard SlimeFaceView.fadeIn == 0.25 else { fail("snapshots: the slime's fade-in isn't 0.25 s") }
        let feed = SlimeFeed(), view = SlimeFaceView()
        // In a window, off screen: a layer in none drops its animation as
        // soon as it's committed, so whether it's seen would be luck.
        let window = NSWindow(contentRect: NSRect(x: -20000, y: 0, width: 56, height: 56), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { feed.close(); window.close() }
        window.contentView = view
        window.orderFrontRegardless()
        feed.add(view)
        guard view.layer?.opacity == 0 else { fail("snapshots: the slime shows before it has drawn") }
        feed.update(.onboarding(), visible: true, from: view)
        SlimeSnapshots.wait { view.isDrawn }
        guard view.isDrawn, view.layer?.opacity == 1,
              NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || view.layer?.animation(forKey: "fade") != nil else {
            fail("snapshots: the slime never faded in after its first picture")
        }
        guard view.shows.width == 1, view.shows.height < 0.9 else { fail("snapshots: Boop's view shows the board's lane: \(view.shows)") }
        print("slime: clear until the board's first picture, then fades in")
    }

    /// The popover's quiet board, off screen, is sent no `state`, the
    /// pointer's up to 4 a second: the latest waits, and goes before the
    /// next `do` or as the popover opens.
    static func checkSlimeHiddenHoldsState() throws {
        let feed = SlimeFeed(mirrorsBoard: true), view = SlimeFaceView()
        defer { feed.close() }
        feed.add(view)
        feed.update(.onboarding(), visible: true, from: view)
        SlimeSnapshots.wait { view.isDrawn }
        guard view.isDrawn else { fail("snapshots: the popover's slime never drew") }
        feed.show(false)
        feed.send(BoardState.onboarding().jsonLine)
        guard feed.stateHeld else { fail("snapshots: the popover's quiet board off screen was sent a state") }
        feed.send(Wire.do(id: 1, name: "react", play: .next, ttl: 5000, args: [:]))
        guard !feed.stateHeld else { fail("snapshots: a do went to the quiet board before the state it plays on") }
        feed.send(BoardState.onboarding().jsonLine)
        feed.show(true)
        guard !feed.stateHeld else { fail("snapshots: the popover opened on Boop's old state") }
        print("slime: off screen, the popover's quiet board holds its latest state")
    }

    /// A pane drawn whole has no scroll view cut short: with scroll bars
    /// always shown, one would take their width and cut off its last lines.
    static func checkNothingScrolls(_ view: NSView, _ name: String) {
        for scroll in descendants(view).compactMap({ $0 as? NSScrollView }) {
            let content = scroll.documentView?.frame.height ?? 0
            if content > scroll.contentView.bounds.height + 1 {
                cutOff.append("\(name): \(Int(content)) pt in \(Int(scroll.contentView.bounds.height))")
            }
        }
    }

    /// The everyday pictures that don't show all of themselves, all told at the end.
    private static var cutOff: [String] = []

    static func descendants(_ view: NSView) -> [NSView] { view.subviews + view.subviews.flatMap(descendants) }

    /// The setup field uses the memory name's
    /// character limit and catches its forbidden separators before save.
    static func checkSetupNames() {
        var draft = SetupDraft()
        for character in ["가", "é", "👨‍👩‍👧‍👦"] {
            let full = String(repeating: character, count: 23)
            draft.editName(full + character)
            guard draft.name == full, draft.name.count == 23, draft.canContinueName else {
                fail("snapshots: setup cut a Unicode name before 23 characters")
            }
        }
        draft.editName("e\u{301}\nPip")
        guard draft.name == "é Pip" else { fail("snapshots: setup name cleanup changed") }
        for invalid in ["", "   ", "Pip: Bo", "Pip · Bo"] {
            draft.editName(invalid)
            guard !draft.canContinueName else { fail("snapshots: setup accepted an invalid name") }
        }
        print("setup names: Unicode limits, cleanup and validation pass")
    }

    /// The key window, though this process may never come forward: a view
    /// gives a field the focus, and Return to the default button, only there.
    private final class KeyWindow: NSWindow {
        override var isKeyWindow: Bool { true }
        override var canBecomeKey: Bool { true }
    }

    /// The Talk page's field, worked by real key presses in a window off
    /// screen: it has the focus, a letter ends listening, and Return sends once.
    static func checkTyping(_ installer: HookInstaller) throws {
        func problem(_ what: String) -> NSError {
            NSError(domain: "Snapshots", code: 2, userInfo: [NSLocalizedDescriptionKey: "typing to Boop: \(what)"])
        }
        let model = model(installer, status: status(sessions: [["claude", "jetpack", "work"]]))
        try stage(LiveBoop.snapshot(model.status, Now(model).look.mood)); try stage(model.status?.snapshot)
        model.pane = .overview
        model.talk.start()
        let window = KeyWindow(contentRect: NSRect(x: -4000, y: -4000, width: Theme.width, height: Theme.height),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: PopoverView(model: model, height: Theme.height))
        window.makeKeyAndOrderFront(nil)
        window.makeKey(); NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
        defer { window.close() }
        func settle(_ done: () -> Bool) -> Bool {
            let deadline = Date().addingTimeInterval(3)
            while !done(), Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
            return done()
        }
        func press(_ key: String, code: UInt16) {
            guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: window.windowNumber, context: nil, characters: key,
                                               charactersIgnoringModifiers: key, isARepeat: false, keyCode: code) else { return }
            NSApp.sendEvent(event)
        }
        var phases: [TalkState.Phase] = []
        let watch = model.talk.$phase.removeDuplicates().sink { phases.append($0) }
        defer { watch.cancel() }
        guard settle({ window.firstResponder is NSTextView }) else { throw problem("the field has no focus as the page opens: \(String(describing: window.firstResponder))") }
        for (key, code) in [("h", 4), ("i", 34)] as [(String, UInt16)] { press(key, code: code) }
        guard settle({ model.talk.draft == "hi" }) else { throw problem("two letters left \"\(model.talk.draft)\"") }
        guard model.talk.phase == .typing else { throw problem("the page still listens") }
        press("\r", code: 36)
        guard settle({ model.talk.phase == .thinking }), model.talk.words == "hi", model.talk.draft.isEmpty else { throw problem("Return sent nothing: \(phases) \(model.talk.words) \(model.talk.draft.debugDescription)") }
        _ = settle { false }
        guard phases == [.listening, .typing, .thinking] else { throw problem("Return did more than send: \(phases)") }
        // The next one, while the answer to the first is still up.
        model.talk.answered("Hey you.")
        press("k", code: 40)
        guard settle({ model.talk.draft == "k" }), model.talk.phase == .answer("Hey you.") else {
            throw problem("the field lost the focus, or the answer went, before the next words")
        }
        model.endTalk()
        guard model.talk.draft.isEmpty else { throw problem("Cancel kept the words") }
        print("typing to Boop: the field has the focus, a letter ends listening, Return sends once")
    }

    /// Boop on nothing in each state the window's scene shows, drawn before
    /// a picture that has it (`stage`): drawing waits on the run loop,
    /// which a view being laid out can't.
    static var stages: [String: NSImage] = [:]

    static func stage(_ state: BoardState?) throws {
        guard SlimeFeed.canShow else { return }
        let state = staged(state ?? LiveBoop.waking), line = state.jsonLine
        guard stages[line] == nil else { return }
        stages[line] = try SlimeSnapshots.image(state, to: FileManager.default.temporaryDirectory.appendingPathComponent("boop-stage-\(getpid()).png"), free: true)
    }

    /// The needs-you words are the board's own screen; the window says them itself.
    private static func staged(_ state: BoardState) -> BoardState {
        var state = state
        state.attn = nil
        return state
    }

    /// Every small Boop the pictures show, drawn before the first of them.
    static func warmSmallBoops() {
        let looks = [SmallBoop.awake, .happy, .asking, .asleep, SmallBoop(mood: "faint"), SmallBoop(mood: "calm"), SmallBoop(mood: "lonely"), SmallBoop(mood: "proud"), SmallBoop(mood: "sad")] + SmallBoop.desks + Tip.allCases.map(\.look) + packSouls.map { SmallBoop(mood: $0.face) }
        let wanted = [0, 3, 5, 6].flatMap { color in Set(looks).map { (look: $0, color: color) } }
        SlimeStills.shared.want(wanted.map { $0.look.snapshot(color: $0.color) })
        func drawn() -> Bool { wanted.allSatisfy { SlimeStills.shared.cut($0.look, $0.color) != nil } }
        SlimeSnapshots.wait { drawn() }
        guard drawn() else { fail("snapshots: a small Boop didn't draw") }
        print("small Boops: \(wanted.count) drawn")
    }

    static func model(_ installer: HookInstaller, status: Runtime.Status?, link: LinkSetting = .bluetooth,
                      ownsHooks: Bool = true) -> AppModel {
        // Fixtures only: never the real Keychain, and a copy's entry if saved.
        let model = AppModel(installer: installer,
                             cards: CardInstaller(home: installer.home, serverPath: installer.hookPath + "-cards"),
                             ownsHooks: ownsHooks, link: link,
                             speechAccount: Keychain.speechAccount(for: URL(fileURLWithPath: "/tmp/boop-snapshots")))
        model.slime.stillStage = { stages[staged($0).jsonLine] }
        model.status = status
        model.readSpeechKey = { nil }
        model.boardFirmware = []  // fixtures only: never the bundle's
        // Fixtures only: never the real login item. On, as after setup.
        model.loginItem = LoginItem(state: { .on }, set: { _ in })
        model.refreshLoginItem()
        return model
    }

    /// Bluetooth's trouble as the app's transport says it: it's named for
    /// the board's prefix.
    static func bluetooth(_ state: CBManagerState) -> TransportTrouble? { BLETransport.trouble(state, appName: BoopDevice.blePrefix) }

    /// `sessions` are agent, project, `wait`, `work` or `idle`, and
    /// optionally the thread's name and its workspace.
    static func status(base: String = "working", sessions rows: [[String]] = [], vol: Int = 6,
                       connected: Bool = true,
                       name: String = "Mochi", brain: String = "rules",
                       mood: String = MoodOutput.initial,
                       listening: Bool = false, micTrouble: String? = nil, voice: String? = nil,
                       linkTrouble: TransportTrouble? = nil, deviceTrouble: String? = nil,
                       growth: Growth? = Growth(xp: 1_182, today: 82)) -> Runtime.Status {
        let statuses: [String: SessionSummary.Status] = ["wait": .waiting, "work": .working, "idle": .idle]
        // Each in its agent's own app, so its row opens it.
        // Each waited, worked or rested a few minutes more than the one
        // before; those working are each at a call of their own, in their
        // lanes, and the first has a to-do list.
        let words = ["running the tests", "editing the header", "looking through the code", "thinking", "building", "reading"]
        var working = 0, sessionsWaiting = 0
        let sessions = rows.enumerated().map { i, row in
            var s = SessionSummary(agent: row[0], project: row[1], name: row.count > 3 && !row[3].isEmpty ? row[3] : nil,
                                   workspace: row.count > 4 ? row[4] : nil, status: statuses[row[2]]!,
                                   thread: ThreadRef(agent: row[0], session: "s\(i)",
                                                     app: row[0] == "claude" ? "com.anthropic.claudefordesktop" : "com.openai.codex",
                                                     appSession: "local_\(i)"),
                                   since: Date().addingTimeInterval(-Double(60 * (2 + 5 * i))))
            // Waiting on a yes or no, then a question, then a plan.
            if s.status == .waiting {
                s.asks = [.approve, .question, .plan][sessionsWaiting % 3]
                s.request = sessionsWaiting + 1
                if s.asks == .approve { s.wants = "run the tests" }
                sessionsWaiting += 1
            }
            if s.status == .working {
                s.word = words[working % words.count]
                s.act = [.running, .typing, .looking, .typing, .running, .looking][working % words.count]
                s.slot = working < 4 ? working : nil
                if working == 0 { s.todo = BoardState.Todo(done: 3, total: 7) }
                working += 1
            }
            return s
        }
        let wait = sessions.filter { $0.status == .waiting }
        let snapshot = BoardState(
            doing: base, mood: mood,
            // Cut as the core cuts it for the device; the popover shows it whole.
            attn: wait.first.map {
                BoardState.Attention(agent: $0.agent, project: BoardState.clip($0.project, marked: true),
                                        name: $0.name.map { BoardState.clip($0, marked: true) } ?? "", more: wait.count - 1,
                                        kind: $0.asks)
            },
            working: sessions.filter { $0.status == .working }.count, vol: vol)
        var status = Runtime.Status(name: name, snapshot: snapshot, sessions: sessions, connected: connected,
                              device: connected && deviceTrouble == nil ? DeviceInfo(id: "b00p-54fe", fw: "1.0.0", voice: voice) : nil,
                              linkTrouble: linkTrouble, deviceTrouble: deviceTrouble,
                              brain: brain,
                              listening: listening, micTrouble: micTrouble, growth: growth)
        // Its age and its memory's recent days, read the day after.
        (status.settings.color, status.settings.volume) = (snapshot.color, snapshot.vol)
        status.souls = packSouls
        if snapshot.doing == "asleep" { status.doingReason = Narration.sleeping(noAgents: false, napping: false, dozeMs: 3_600_000, name: name) }
        status.week = zip(["2026-11-02", "2026-11-03", "2026-11-04", "2026-11-05", "2026-11-06", "2026-11-07", "2026-11-08"],
                          [100, 64, 100, 100, 0, 100, growth?.today ?? 0]).map { .init(day: $0, xp: $1, today: "2026-11-08") }
        status.world = world(name: name)
        status.settings.answerWorld(join: true)
        status.recently = [.init(day: "2026-10-21", line: "A long day on \"api\"; the tests finally passed. You stroked \(name) 4 times.",
                                 today: "2026-10-22"),
                           .init(day: "2026-10-20", line: "Three turns broke on \"api\". You said \"still broken\".", today: "2026-10-22")]
        status.notes = [.init(id: 3, section: .you, days: ["2026-10-20"], text: "You work late most nights, and you say please to claude."),
                        .init(id: 12, section: .work, days: ["2026-10-21"], text: "\"api\": you and claude fixed the failing tests on Tuesday."),
                        .init(id: 9, section: .boop, days: ["2026-10-14", "2026-10-21"], pinned: true,
                              text: "You stroke \(name) when you sit down in the morning.")]
        return status
    }

    /// The pack's souls, as Settings and onboarding list them.
    static let packSouls = ((try? Steering(directory: CharacterPack.active.directory.appendingPathComponent("steering")))?.souls ?? [])
        .map(\.choice)

    /// A world of a few hundred buddies, a sample of them spread over the
    /// time zones, and what two of them did for Boop today, with more that
    /// didn't play on the board.
    static func world(name: String) -> Runtime.WorldStatus {
        let rows: [World.League.Row] = [
            .init(place: 1, id: "b-bean", name: "Bean", level: 9, color: 3, activity: .shipping, xp: 512, utcOffset: 540),
            .init(place: 2, id: "b-nori", name: "Nori", level: 6, color: 5, activity: .coding, xp: 468, utcOffset: -300),
            .init(place: 3, id: "b-me", name: name, level: 7, color: 0, activity: .coding, xp: 431),
            .init(place: 4, id: "b-rex", name: "Rex", level: 11, color: 6, activity: .asleep, xp: 390, utcOffset: -480),
            .init(place: 5, id: "b-tofu", name: "Tofu", level: 4, color: 0, activity: .testing, xp: 344, utcOffset: 60),
            .init(place: 6, id: "b-pip", name: "Pip", level: 23, color: 0, activity: .shipping, xp: 301, utcOffset: 330),
            .init(place: 7, id: "b-miso", name: "Miso", level: 2, color: 0, activity: .asleep, xp: 255, utcOffset: 600),
        ]
        var league = World.League(week: "2026-11-23", endsAt: ISO8601DateFormatter().string(from: Date().addingTimeInterval(2.5 * 86_400)),
                                  total: 1_302, awake: 214, withXP: 1_240, rows: rows,
                                  me: .init(place: 3, xp: 431, topPercent: 18,
                                            ahead: .init(id: "b-nori", name: "Nori", by: 37), behind: .init(id: "b-rex", name: "Rex", by: 41)))
        // The Today board: another order, yesterday's first with its crown.
        let order = [("b-nori", 164), ("b-bean", 120), ("b-me", 96), ("b-rex", 85), ("b-tofu", 61), ("b-pip", 40), ("b-miso", 0)]
        league.today = .init(withXP: 412, rows: order.enumerated().compactMap { i, o in
            rows.first { $0.id == o.0 }.map { .init(place: i + 1, id: $0.id, name: $0.name, level: $0.level, color: $0.color, activity: $0.activity, xp: o.1, utcOffset: $0.utcOffset) }
        }, crown: .init(day: "2026-11-07", id: "b-bean", name: "Bean", xp: 236),
           me: .init(place: 3, xp: 96, ahead: .init(id: "b-bean", name: "Bean", by: 24), behind: .init(id: "b-rex", name: "Rex", by: 11)))
        let today = Calendar.current.startOfDay(for: Date())
        var link = WorldLink.Status(joined: true, shownName: name, league: league, today: [
            .init(counts: [.init(kind: .wave, n: 1)], region: .asiaOceania, at: today.addingTimeInterval(10 * 3600 + 42 * 60),
                  fromID: "b-bean", fromName: "Bean"),
            .init(counts: [.init(kind: .cheer, n: 3)], region: nil, at: today.addingTimeInterval(9 * 3600 + 15 * 60)),
            .init(counts: [.init(kind: .boop, n: 3), .init(kind: .wave, n: 1)], region: nil, plays: false,
                  at: today.addingTimeInterval(8 * 3600)),
        ])
        link.nameHidden = false
        link.id = "b-me"
        return Runtime.WorldStatus(inWorld: true, utcOffset: 60, link: link)
    }

    /// Bean's profile, as the server gives it to Mochi.
    static let bean = World.Profile(id: "b-bean", name: "Bean", level: 9, color: 3, region: .asiaOceania, utcOffset: 540, activity: .shipping,
                                    daysInARow: 21, medals: .init(gold: 3, silver: 1), week: .init(xp: 512, place: 1), bestWeek: 640,
                                    today: .init(turns: 11, ships: 2, testsPassed: 4),
                                    between: .init(fromThem: .init(kind: "wave", at: ISO8601DateFormatter().string(from: Date().addingTimeInterval(-86_400))),
                                                   fromYou: nil, youBeatThem: "2026-11-09"))

    static func overviews(_ installer: HookInstaller) -> [(String, AppModel)] {
        [
            // Claude's hooks in place, so the empty list names it.
            ("asleep", {
                let m = model(installer, status: status(base: "asleep"))
                m.hooks[.claude] = .installed
                return m
            }()),
            // No agent's hooks connected: nothing can reach Boop.
            ("no-hooks", model(installer, status: status(base: "asleep"))),
            // Setup connected Claude but couldn't change Codex's config.
            ("hook-failed", {
                let m = model(installer, status: status(base: "asleep"))
                m.hooks[.claude] = .installed
                m.hookErrors[.codex] = "features is an inline table"
                m.restartAgents = true
                return m
            }()),
            ("working", model(installer, status: status(sessions: [
                ["codex", "landing", "work"], ["codex", "buddygotchi", "work", "", "main"],
                ["claude", "buddygotchi", "work", "", "cheer-thread-name"], ["claude", "buddygotchi", "work", "", "heartbeat-fix"],
                ["claude", "jetpack", "work"], ["claude", "notes", "idle"],
            ], mood: "determined"))),
            ("needs-you", model(installer, status: status(sessions: [
                ["codex", "landing-page-redesign-v2", "wait", "Fix the hero image on mobile", "fix-nav"], ["claude", "jetpack", "wait"],
                ["codex", "buddygotchi", "work"], ["claude", "notes", "idle"],
            ]))),
            // A long project and a long branch: under one another, in full.
            ("needs-you-long", model(installer, status: status(sessions: [
                ["claude", "buddygotchi-landing-page", "wait", "", "claude/very-long-branch-name-for-the-hero"],
                ["codex", "jetpack", "wait"],
            ]))),
            // One's finish is news, one hit its limit, one stopped, the rest rest.
            ("finished", {
                // It ended while Boop watched, so it's news.
                let m = model(installer, status: finishes()), done = m.status!
                var before = done
                for i in before.sessions.indices { before.sessions[i].finish = nil }
                m.take(before)
                m.take(done)
                m.status = done
                return m
            }()),
            ("resting", model(installer, status: status(base: "idle", sessions: [["claude", "jetpack", "idle"], ["codex", "landing", "idle"]]))),
            // Its 50th day.
            ("celebrating", {
                var s = status(sessions: [["claude", "jetpack", "work"]])
                s.celebrating = [Narration.Celebrating(why: "Mochi is 50 days old today")]
                return model(installer, status: s)
            }()),
            // Music plays: the Mood card says Boop likes it.
            ("music", {
                var s = status(base: "idle", sessions: [["claude", "jetpack", "idle"]])
                s.snapshot.when = ["day", "music"]
                return model(installer, status: s)
            }()),
            ("offline", {
                let m = model(installer, status: status(base: "idle", sessions: [["claude", "jetpack", "idle"]],
                                                        vol: 0, connected: false))
                m.restartAgents = true
                return m
            }()),
            ("not-running", {
                let m = model(installer, status: nil)
                m.startError = AppModel.startProblem(Runtime.OpenError.locked("/tmp/boop"))
                return m
            }()),
            ("waking-up", model(installer, status: nil)),
            ("listening", model(installer, status: status(sessions: [["claude", "jetpack", "work"]], listening: true))),
            ("unclean-exit", {
                var crashed = status(base: "idle", sessions: [["claude", "jetpack", "idle"]])
                crashed.uncleanExit = true
                return model(installer, status: crashed)
            }()),
            ("cant-hear", model(installer, status: status(base: "idle", sessions: [["claude", "jetpack", "idle"]],
                                                          micTrouble: "Allow Boop in System Settings → Privacy & Security → Microphone."))),
            ("mind-signed-out", {
                var out = status(base: "idle", sessions: [["claude", "jetpack", "idle"]])
                (out.settings.writer, out.writerTools, out.writerSignedOut) = (.claude, [.claude], true)
                return model(installer, status: out)
            }()),
            // No card, or no voice file on it.
            ("no-voice", model(installer, status: status(base: "idle", sessions: [["claude", "jetpack", "idle"]], voice: "none"))),
            // Bluetooth refused at the first launch's prompt.
            ("no-bluetooth", model(installer, status: status(base: "idle", sessions: [["claude", "jetpack", "idle"]],
                                                             connected: false, linkTrouble: bluetooth(.unauthorized)))),
            // The board is unplugged, or somewhere else, for a while.
            ("body-missing", {
                let m = model(installer, status: status(base: "idle", sessions: [["claude", "jetpack", "idle"]], connected: false))
                m.bodyMissedFrom = Date(timeIntervalSinceNow: -3600)
                return m
            }()),
            ("no-device", model(installer, status: status(base: "idle", sessions: [["claude", "jetpack", "idle"]],
                                                          connected: false), link: .none)),
            // Muted, under the longest kind of name.
            ("all-chips", model(installer, status: status(sessions: [["claude", "jetpack", "work"]], vol: 0,
                                                          name: "Wobblebottom McSnugs"))),
            // Quiet for a while: its countdown chip, and no Hush button beside Talk.
            ("quiet-for-a-while", {
                let m = model(installer, status: status(sessions: [["claude", "jetpack", "work"]]))
                m.status?.quietUntil = Date().addingTimeInterval(23 * 60 + 10)
                return m
            }()),
            // Every value at its longest (Long).
            ("long", longOverview(installer)),
            // What you said to it as the mood's reason, as far as a reason
            // quotes it: the pane scrolls it, under a header that stays.
            ("long-words", {
                var s = status(sessions: [["claude", "jetpack", "work"]])
                s.moodReason = Long.said
                return model(installer, status: s)
            }()),
            // A cross Boop: why, then what you can do about it (the pack's hint).
            ("mood-hint", {
                var s = status(sessions: [["claude", "jetpack", "work"]], mood: "grumpy")
                s.moodReason = Narration(cause: "You poked it three times in a row.")
                s.moodLevel = 2
                // Every secondary line too, as a busy day shows them.
                s.closeness = Closeness(value: 50).line
                s.snapshot.energy = "bright"
                s.doingReason = Narration(cause: "It's typing along with you.")
                return model(installer, status: s)
            }()),
            // The mood came with a dream: how it slept, never the dream's line.
            ("mood-slept", {
                var s = status(sessions: [["claude", "jetpack", "work"]], mood: "happy")
                s.moodReason = Long.slept
                return model(installer, status: s)
            }()),
            // A very cross Boop after one stroke: the level in the title, and
            // what the stroke did and what to do next.
            ("mood-eased", {
                var s = status(sessions: [["claude", "jetpack", "work"]], mood: "grumpy")
                s.moodReason = Narration(cause: "You poked it four times in a row.")
                (s.moodLevel, s.moodEased) = (2, true)
                return model(installer, status: s)
            }()),
            ("mood-very-cross", {
                var s = status(sessions: [["claude", "jetpack", "work"]], mood: "angry")
                s.moodReason = Narration(cause: "You poked it four times in a row.")
                s.moodLevel = 3
                return model(installer, status: s)
            }()),
            // An agent waiting while what you said is the reason: the card comes first.
            ("needs-you-said", {
                var s = status(sessions: [["claude", "jetpack", "wait"]])
                s.moodReason = Long.said
                return model(installer, status: s)
            }()),
            // The longest feeling, a level over a thousand and the longest
            // name: the header's status line is cut, never the popover.
            ("long-mood", model(installer, status: status(sessions: [["claude", "jetpack", "work"]], name: Long.name,
                                                          mood: Long.mood, growth: Growth(xp: 123_400)))),
            // Every notice, each with its longest words, Details open, and
            // the rest unfolded.
            ("long-notices-open", {
                let m = longNotices(installer)
                OpenDetails.shared.show(NoticeStrip.foldKey(m))
                return m
            }()),
            // Every notice, each with its longest words, Details open.
            ("long-notices", longNotices(installer)),
            // An agent low on its limit, under the list.
            ("limits", {
                var s = finishes()
                s.limits = [limit(.claude, .low, left: 8)]
                return model(installer, status: s)
            }()),
            ("signed-out", model(installer, status: signedOut())),
            // Many sessions, a long project, two in one project told apart
            // by their threads' names, and one needing you from no folder.
            ("crowded", model(installer, status: status(sessions: [
                ["codex", "unknown", "wait"], ["claude", "jetpack", "work", "Add offline sync"],
                ["claude", "jetpack", "work", "Fix the flaky login test"],
                ["codex", "buddygotchi-landing-page-redesign", "work"], ["claude", "notes", "work"],
                ["codex", "landing", "idle"], ["claude", "dotfiles", "idle"], ["claude", "blog", "idle"],
                ["codex", "scratch", "idle"], ["claude", "archive", "idle"],
            ]))),
        ]
    }

    /// Four agents: one done, one stopped by an error, one at its limit, one at work.
    static func finishes() -> Runtime.Status {
        var s = status(sessions: [["claude", "boop-website", "idle", "Landing page"], ["codex", "api", "idle", "Billing"],
                                  ["claude", "jetpack", "idle", "Prices"], ["claude", "boop-website", "work", "Login page"]])
        s.sessions[0].finish = .init(.done, at: Date(), said: "All 24 tests passed")
        s.sessions[1].finish = .init(.failed, at: Date(), said: "The build broke")
        s.sessions[2].finish = .init(.limit, at: Date(), said: nil)
        return s
    }

    /// How an agent stands with its limit.
    static func limit(_ agent: Agent, _ stage: LimitsSource.Stage, left: Int) -> LimitsSource.Standing {
        .init(agent: agent, stage: stage, left: left, resetsAt: 0, back: "Saturday night", gone: stage == .fast ? "Saturday" : nil)
    }

    /// Two of Claude's stopped, signed out: one says so.
    static func signedOut() -> Runtime.Status {
        var s = status(sessions: [["claude", "boop-website", "idle", "Checkout"], ["codex", "api", "work", "Billing"], ["claude", "jetpack", "idle", "Prices"]])
        for i in [0, 2] { s.sessions[i].finish = .init(.signedOut, at: Date()) }
        s.sessions[0].wantsSignIn = true
        return s
    }

    /// The stack on the side, in each of its states, on a wallpaper.
    static func renderStacks(_ installer: HookInstaller, dark: Bool, to out: URL) {
        let working = [["claude", "boop-website", "work", "Login page"], ["codex", "api", "work", "Checkout"], ["claude", "notes", "idle", "Docs"]]
        let asking = [["codex", "api", "wait", "Checkout"], ["claude", "boop-website", "work", "Login page"], ["claude", "notes", "idle", "Docs"]]
        let many = asking + ["Prices", "Search", "Icons", "Billing", "Mail", "Logs"].map { ["claude", "jetpack", "work", $0] }
        func one(_ name: String, _ status: Runtime.Status, left: Bool = false, _ set: (StackState, [SessionSummary]) -> Void = { _, _ in }) {
            let model = model(installer, status: status)
            model.take(status)
            let stack = StackWindow(model: model, openSettings: {}, openWindow: {}), state = stack.state
            state.places = StackPlaces(status.sessions, finished: model.news.unseen)
            state.left = left
            set(state, state.places.shown)
            // Its two windows as they stand on the screen.
            let size = CGSize(width: 360, height: max(StackView.size(state).height, state.moreOpen ? 760 : 250)), bar = StackView.barHeight(state.places)
            let i = state.beside.map { says in state.places.shown.firstIndex { $0.key == says.key } ?? state.places.shown.count }
            render(ZStack(alignment: left ? .leading : .trailing) {
                StackView(model: model, state: state, stack: stack).frame(width: size.width, height: size.height)
                if state.beside == .open {
                    StackBeside(model: model, says: .open, stack: stack)
                } else if let says = state.beside, let i {
                    StackBeside(model: model, says: says, stack: stack)
                        .offset(x: (left ? 1 : -1) * (StackView.bar + 8 - StackBeside.margin), y: StackView.middle(of: i, in: state.places) - bar / 2)
                }
            }.frame(width: size.width, height: size.height)
                .background(LinearGradient(colors: [Color(hex: "#D9CBD6"), Color(hex: "#7C74A0")], startPoint: .top, endPoint: .bottom)),
                   "stack-\(name)-\(dark ? "dark" : "light")", dark: dark, to: out)
        }
        one("working", status(sessions: working))
        one("left", status(sessions: working), left: true)
        one("pointed", status(sessions: working)) { ($0.open, $0.pointed) = (true, $1[0].key) }
        one("pointed-left", status(sessions: working), left: true) { ($0.open, $0.pointed) = (true, $1[0].key) }
        one("asks", status(sessions: asking)) { $0.saying = $1[0].key }
        one("asks-left", status(sessions: asking), left: true) { $0.saying = $1[0].key }
        one("asks-pointed", status(sessions: asking)) { ($0.open, $0.pointed) = (true, $1[0].key) }
        one("many-pointed", status(sessions: many)) { ($0.open, $0.pointed) = (true, $1[1].key) }
        one("two-ask", status(sessions: [["claude", "jetpack", "wait", "Prices"]] + asking)) { $0.saying = $1[0].key }
        one("done", finishes()) { $0.saying = $1.first { $0.finish != nil }?.key }
        var replied = finishes()
        replied.sessions[0].finish?.said = "Paying by card works again, and the cart keeps what you put in it."
        one("done-reply", replied) { $0.saying = $1.first { $0.finish != nil }?.key }
        one("limit", status(sessions: working)) { state, _ in state.limit = limit(.claude, .low, left: 8) }
        one("limit-pace", status(sessions: working)) { state, _ in state.limit = limit(.codex, .fast, left: 25) }
        one("signed-out", signedOut()) { $0.saying = $1[0].key }
        one("many", status(sessions: many))
        one("many-open", status(sessions: many)) { state, _ in state.moreOpen = true }
        one("crowd-open", status(sessions: many + many.map { $0.dropLast() + [$0[3] + " two"] })) { state, _ in state.moreOpen = true }
        one("full-screen", status(sessions: asking)) { state, _ in state.peeking = true }
        one("dragging", status(sessions: working)) { state, _ in state.dragging = true }
        one("long", status(sessions: [["claude", Long.project, "wait", Long.thread, Long.workspace], ["codex", Long.project, "work", Long.thread]])) { $0.saying = $1[0].key }
    }

    // MARK: Long values

    /// The longest each value gets, or longer than it's likely to, so a
    /// snapshot shows the worst case. The reasons are `Narration`'s own, made
    /// from the events that bring them.
    enum Long {
        /// A name's limit, `SetupDraft`'s 23 characters.
        static let name = "Wobblebottom McSnugs Jr"
        /// No spaces to wrap at.
        static let unbroken = String(repeating: "W", count: 23)
        static let thread = "Fix the flaky login test that only fails on the second run after a cold start on CI"
        static let project = "buddygotchi-landing-page-redesign-v2"
        static let workspace = "claude/very-long-branch-name-for-the-hero-section"
        static let question = "Is the login page done yet, or is it still running the tests?"
        /// No mood of a pack is longer.
        static let mood = "affectionate"
        /// A note at `NoteRules.maxLength`, 140 characters.
        static let note = String(repeating: "You keep the tests green before lunch, and you say please to claude. ", count: 2).prefix(140).description
        /// A path and an error, as macOS and the hooks say them.
        static let detail = "The file ~/Library/Application Support/Boop/some-rather-long-folder-name/settings.json couldn't be read: "
            + "The operation couldn't be completed. (NSCocoaErrorDomain error 257: permission denied.)"
        /// A line a day of the written memory.
        static let day = "A long day on \"\(project)\"; the tests finally passed after three broken turns. You stroked \(name) 4 times and said \"still broken\" twice."

        private static let thread_: [String: JSONValue] = ["agent": .string("claude"), "workspace": .string(workspace)]
        private static func event(_ type: Event.Kind, _ specific: String = "", phase: Event.Phase? = nil, data: [String: JSONValue] = [:]) -> Event {
            Event(at: 0, source: .device, type: type, phase: phase, specificType: specific, data: data)
        }

        /// A dream that lifted its mood, as the card says it.
        static var slept: Narration? {
            let log = Transcript.log()
            let back = log.append(event(.presence, "unlocked", phase: .end), now: 1)
            _ = log.append(Event(at: 2, source: Event.harness, kind: Event.did,
                                 data: ["action": .string(MoodOutput.outputName), "for": .int(Int64(back.seq)), "ok": true,
                                        "from": "calm", "to": "happy"]), now: 2)
            let dream = EventLine.dreamed(about: "the last 2 days", sentence: "you stroked it 4 times; 7 turns on \"api\", 3 failed", name: name)
            return MoodOutput.reason(MoodOutput.choice(), log.view(now: 3)) { _ in
                Line("", facts: [TranscriptView.dreamToldFact: .string(dream)])
            }
        }

        /// A work act, on its branch.
        static var act: Narration? {
            Narration.of(event(.act, "tests", phase: .start), line: Line("", facts: ["thread": .object(thread_)]), name: name)
        }

        /// What you asked, on its branch.
        static var asked: Narration? {
            Narration.of(event(.prompt, data: ["kind": "carry_on", "tone": "frustrated", "length": "sentence"]),
                         line: Line("", facts: ["thread": .object(thread_)]), name: name)
        }

        /// What you said, at its limit (`HookLine.maxMessage`), as a reason keeps it.
        static var said: Narration? {
            let words = String(repeating: "can you hear me from all the way over here on my desk ", count: 40).prefix(2_000).description
            return Narration.of(event(.said, "mic"), line: Line("", facts: ["words": .string(words)]), name: name)
        }
    }

    /// Every notice, each with its longest words, Details open: two show, and the rest fold.
    static func longNotices(_ installer: HookInstaller) -> AppModel {
        var s = status(sessions: [["claude", "jetpack", "idle"]], name: Long.name,
                       micTrouble: Long.detail, deviceTrouble: Long.detail)
        s.uncleanExit = true
        let m = model(installer, status: s)
        m.hookErrors[.codex] = Long.detail
        m.restartAgents = true
        OpenDetails.shared.show(Long.detail)
        return m
    }

    static func longOverview(_ installer: HookInstaller) -> AppModel {
        var s = status(sessions: [
            ["claude", Long.project, "wait", Long.thread, Long.workspace],
            ["codex", Long.project, "wait", "", Long.workspace],
            ["claude", Long.project, "work", Long.thread, Long.workspace],
            ["claude", "unknown", "work", Long.thread],
            ["codex", Long.project, "idle", "", Long.workspace],
        ], vol: 0, name: Long.name, mood: Long.mood)
        s.quietUntil = Date().addingTimeInterval(29 * 60)
        // A prompt's: the longest reason but your own words (long-words).
        s.moodReason = Long.asked
        s.doingReason = Long.act
        s.celebrating = [Narration.Celebrating(why: "\(Long.name) became a Buddy today, and it's its birthday")]
        s.growth = Growth(xp: 123_456)
        s.notes = longNotes
        s.recently = longDays
        return model(installer, status: s)
    }

    static let longNotes: [WrittenMemory.Note] = [
        .init(id: 3, section: .you, days: ["2026-10-20"], text: Long.note),
        .init(id: 12, section: .work, days: ["2026-10-21"], text: "\"\(Long.project)/\(Long.workspace)\": " + Long.note.prefix(50)),
        .init(id: 9, section: .boop, days: ["2026-10-14"], pinned: true, text: Long.note),
    ]

    static let longDays: [Runtime.Status.DayLine] = [
        .init(day: "2026-10-21", line: Long.day, today: "2026-10-22"),
        .init(day: "2026-10-20", line: Long.day, today: "2026-10-22"),
    ]

    /// The board the fixtures' device is, so firmware offered for it is
    /// offered: one that doesn't say is the AMOLED (`BoardFirmware.board(of:)`).
    static let fixtureBoard = "amoled206"

    // MARK: Contrast

    /// The window's contrast rules, checked on every run, for each of Boop's
    /// colours in both appearances: each text tone at least 4.5:1 on
    /// everything it sits on (the page, a card, what's chosen, a field); the
    /// filled buttons' labels 4.5:1 on their fills, pressed too; the filled
    /// button 3:1 on a card, so it outweighs an outlined one; shapes that
    /// carry meaning 3:1 on the page and a card (WCAG 1.4.11); and what's
    /// said on the scene 4.5:1 where it's written, and on black and amber.
    static func checkContrast() {
        var pairs: [(String, String, String, Double)] = []
        for color in BuddyColor.all {
            for dark in [false, true] {
                let look = "\(color.name)'s \(dark ? "dark" : "light")"
                func hex(_ tone: Tone) -> String { Tone.hex(tone, color.id, dark: dark) }
                for (name, tone) in [("ink", Tone.ink), ("inkSoft", .inkSoft), ("sageInk", .sageInk), ("clayInk", .clayInk)] {
                    for (on, surface) in [("page", Tone.paper), ("card", .raised), ("chosen", .well), ("field", .field)] {
                        pairs.append(("\(name) on \(look) \(on)", hex(tone), hex(surface), 4.5))
                    }
                }
                pairs += [("a button's label on \(look) fill", hex(.paper), hex(.ink), 4.5),
                          ("a button's label on \(look) pressed fill", hex(.paper), hex(.fillPressed), 4.5),
                          ("a filled button on \(look) card", hex(.ink), hex(.raised), 3),
                          ("setup's needs you on \(look) wash", hex(.inkSoft), hex(.amberWash), 4.5),
                          ("a row's own words on \(look) page", hex(.ring), hex(.paper), dark ? 4.5 : 4)]
                // Needs you's dot, the ring and a full one (and a done step's
                // circle), a switch that's off, and the medals.
                for (name, tone) in [("needs you's dot", Tone.amberSignal), ("the ring", .ring), ("a full ring", .sageSignal), ("a switch that's off", .controlOff),
                                     ("something new's dot", .careSignal), ("gold", .gold), ("silver", .silver), ("bronze", .bronze)] {
                    pairs += [("\(name) on \(look) page", hex(tone), hex(.paper), 3), ("\(name) on \(look) card", hex(tone), hex(.raised), 3)]
                }
                // What's on the scene is written down to its middle.
                let middle = mix(hex(.skyFoot), 0.5, over: hex(.skyTop))
                for (name, words) in [("white", "#FFFFFF"), ("soft words", hex(.skySoft))] {
                    pairs += [("\(name) on \(look) scene", words, hex(.skyTop), 4.5), ("\(name) half down \(look) scene", words, middle, 4.5)]
                }
                pairs += [("soft words on \(look) deep scene", hex(.skySoft), hex(.skyDeep), 4.5),
                          ("the words in \(look) talk field", hex(.skySoft), mix("#FFFFFF", 0.14, over: hex(.skyDeep)), 4.5)]
                pairs.append(("a button's word on \(look) scene", "#FFFFFF", mix("#FFFFFF", 0.14, over: middle), 4.5))
            }
        }
        // A quarter down, where who needs you is written.
        let amber = mix(Palette.amberSkyFoot, 0.25, over: Palette.amberSkyTop)
        pairs += [("needs you on the night", Palette.amber, Palette.night, 4.5), ("soft words on the night", Palette.nightSoft, Palette.night, 4.5),
                  ("who needs you", Palette.onAmber, Palette.amber, 7), ("what it wants", Palette.onAmberSoft, Palette.amber, 4.5),
                  ("who needs you, on the scene", Palette.amberSkySoft, amber, 4.5), ("a button's word on the amber scene", "#FFFFFF", mix("#FFFFFF", 0.14, over: amber), 4.5),
                  ("its Open", Palette.onAmberLabel, Palette.onAmber, 7)]
        let low = pairs.compactMap { what, fg, bg, least -> String? in
            let ratio = contrast(fg, bg)
            return ratio < least ? "\(what) is \(String(format: "%.2f", ratio)):1, under \(least):1" : nil
        }
        if !low.isEmpty { fail("snapshots: contrast: \(low.joined(separator: "; "))") }
        print("contrast: \(pairs.count) pairs pass")
    }

    /// `fg` at `alpha` over `bg`, as SwiftUI's opacity composites it.
    static func mix(_ fg: String, _ alpha: Double, over bg: String) -> String {
        let (f, b) = (NSColor(hex: fg), NSColor(hex: bg))
        let c: (CGFloat, CGFloat) -> Int = { x, y in
            let foreground = alpha * Double(x)
            let background = (1 - alpha) * Double(y)
            return Int(((foreground + background) * 255).rounded())
        }
        return String(format: "#%02X%02X%02X", c(f.redComponent, b.redComponent),
                      c(f.greenComponent, b.greenComponent), c(f.blueComponent, b.blueComponent))
    }

    static func contrast(_ a: String, _ b: String) -> Double {
        func luminance(_ hex: String) -> Double {
            let c = NSColor(hex: hex)
            let lin = { (v: CGFloat) -> Double in
                let v = Double(v)
                return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * lin(c.redComponent) + 0.7152 * lin(c.greenComponent) + 0.0722 * lin(c.blueComponent)
        }
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    // MARK: Rendering

    private static let window = NSWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)

    /// `whole`: tall enough for all of it, so nothing in it may scroll.
    @discardableResult
    static func render<V: View>(_ view: V, _ name: String, dark: Bool, to dir: URL, whole: Bool = false) -> NSBitmapImageRep {
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let host = NSHostingView(rootView: view
            .environment(\.colorScheme, dark ? .dark : .light)
            .environment(\.stillMotion, true)
            .environment(\.displayScale, scale)
            .environment(\.controlActiveState, .key))
        host.appearance = appearance
        window.appearance = appearance
        window.contentView = host
        // Size to the content, twice: scroll panes measure themselves on
        // the first pass and settle on the second. A turn of the run loop
        // between passes is all they need; a longer wait changes no pixel.
        for _ in 0..<3 {
            host.layoutSubtreeIfNeeded()
            let size = host.fittingSize
            host.frame = CGRect(origin: .zero, size: size)
            window.setContentSize(size)
            RunLoop.main.run(until: Date().addingTimeInterval(0.005))
        }
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        if whole { checkNothingScrolls(host, name) }
        // At Retina's 2 pixels a point, as most Macs show it, so blur and
        // seams a 1× picture hides show.
        let rep = bitmap(host.bounds.size, scale: scale)
        host.cacheDisplay(in: host.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { fail("snapshots: \(name) has no PNG") }
        let url = dir.appendingPathComponent("\(name).png")
        do { try png.write(to: url) } catch { fail("snapshots: can't write \(url.path): \(error)") }
        print("\(name).png \(Int(host.bounds.width))×\(Int(host.bounds.height)) pt at \(Int(scale))×")
        return rep
    }

    /// Pixels a point in the panes' and onboarding's pictures.
    static let scale: CGFloat = 2

    /// Every face and pill the menu bar shows, on a light or a dark bar, at 4 pixels a point.
    static func renderIcons(dark: Bool, to dir: URL) {
        let sessions = status(sessions: [["codex", "api", "wait", "Checkout"], ["claude", "boop-website", "work", "Login page"]]).sessions
        let done = finishes().sessions
        let faces: [MenuBarFace] = [.open, .asleep, .hushed, .crossed]
        let pills: [MenuBarPill] = [.needsYou([sessions[0]]), .needsYou(sessions), .done([done[0]]), .done([done[1]]), .done([done[2]]), .done([done[0], done[0]]), .done(Array(done.prefix(2))),
                                    .progress(sessions[1], done: 2, of: 4), .listening, .thinking]
        let images = faces.map { MenuBarIcon.image($0) }
            + pills.map { MenuBarIcon.image($0, levels: [0.3, 0.9, 0.5, 1, 0.4]) } + [MenuBarIcon.image(pills[0], words: false)]
        let row: CGFloat = 28, size = NSSize(width: 260, height: row * CGFloat(images.count)), ink = dark ? NSColor.white : .black
        let rep = bitmap(size, scale: 4)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor(hex: dark ? "#2A2430" : "#FBF0E6").setFill()
        NSRect(origin: .zero, size: size).fill()
        for (i, image) in images.enumerated() {
            let rect = NSRect(x: 12, y: size.height - row * CGFloat(i + 1) + (row - image.size.height) / 2, width: image.size.width, height: image.size.height)
            guard image.isTemplate else { image.draw(in: rect); continue }
            NSImage(size: image.size, flipped: false) { r in
                image.draw(in: r)
                ink.set()
                r.fill(using: .sourceAtop)
                return true
            }.draw(in: rect)
        }
        NSGraphicsContext.restoreGraphicsState()
        let name = "menubar-\(dark ? "dark" : "light")"
        guard let png = rep.representation(using: .png, properties: [:]) else { fail("snapshots: \(name) has no PNG") }
        do { try png.write(to: dir.appendingPathComponent("\(name).png")) } catch { fail("snapshots: \(error)") }
        print("\(name).png")
    }

    private static func bitmap(_ size: NSSize, scale: CGFloat) -> NSBitmapImageRep {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale),
                                         pixelsHigh: Int(size.height * scale), bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0) else { fail("snapshots: no icon bitmap") }
        rep.size = size
        return rep
    }
}

