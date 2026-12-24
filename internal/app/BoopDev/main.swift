import AgentHooks
import BoopDevKit
import BoopKit
import Foundation
import MellowHarness

// Developer CLI (VERIFICATION.md §2): eval, check and hooks,
// as `usage` describes.

/// Each subcommand's usage, in the order `boopdev --help` lists them.
let usages: [(command: String, text: String)] = [
    ("feel", """
    boopdev feel TRANSCRIPT [--timeline] [--steering DIR]
        Replays a kept transcript (a state directory's transcript/ folder) through the feelings brain: at each
        pass, the mood the map set beside the mood the feelings alone would show; at each ask, how the feelings
        rank the asks; at each check-in, the whim Boop would have had; and the day's noticings played again,
        with every one said and with small talk weighed by the feelings. It reads a copy and writes nothing.
        --timeline prints every pass where something happened or the two moods differ.
    """),
    ("speak", """
    boopdev speak TRANSCRIPT [--timeline] [--moods] [--steering DIR]
        Replays a kept transcript (a state directory's transcript/ folder) through the feelings brain's speaking head
        beside the rules that decide when Boop talks today: at each moment that could get words, the rules' answer
        and the head's, how often they agree, and the most sentences either says in an hour. Each side counts its
        own answers as said, and the writer as never choosing silence. It reads a copy and writes nothing.
        --timeline prints every moment; without it, only those where the two differ. --moods lets the feelings
        bend the head's worth, which the rules have no like of.
    """),
    ("eval", """
    boopdev eval [--runs N] [--only TEXT] [--always] [--timeline] [--scenarios DIR] [--steering DIR] [--moments FILE]
    boopdev eval --brain jev [--runs N] [--only TEXT] [--always] [--timeline]
    boopdev eval --list [--runs N] [--always] [--only TEXT] [--scenarios DIR] [--steering DIR]
    boopdev eval --scripted [--only TEXT] [--always] [--timeline] [--scenarios DIR] [--steering DIR]
        --moments FILE adds each Moment sent, one a line, to FILE: diff two builds' files to see what changed.
        Runs the harness eval scenarios (internal/EVALS.md): hook-level steps on a virtual clock through a fresh
        pipeline, the real harness and outputs, and the rules brain, each pass checked against what it should come
        to (the reaction, what it says, how long the face holds and the mood), and each run against its whole-run
        checks. No key and no network. A must's failed run gets one re-run. A feel scenario has no exact checks
        on the brain's choices: its trajectory goes beside the run's file, for the judge (EVALS.md §2). --runs runs
        each scenario N times (default the scenario's own runs, else 1); it passes only if every run does.
        --always runs only the always scenarios, Boop's
        character. --timeline prints every pass of every run. --list prints each scenario with its case and runs,
        and runs nothing. --brain jev puts Jev in the rules' place, with theirs behind it, and says how much Jev
        decided: it needs BOOP_JEV_KEY, the network and a little money. --scripted runs each scenario once with the expect
        brain, which answers every pass as the scenario expects: what it checks is everything but the brain (that each
        step wakes the brain as it should, the screen, the whole-run checks it can meet). A scripted scenario, one that
        checks only the code's rules, runs only so. A scenario with a known gap is reported GAP when it fails, and doesn't
        fail the eval. Every event, view event and pass goes to the run's own file in /tmp/boop-eval, one JSON object a
        line. Exits 1 if any fails. The scenarios and steering default to the pack in use's (characters/CHARACTER.md §2):
        its evals/ and steering/.
    """),
    ("prompts", """
    boopdev prompts [--only TEXT] [--scenarios DIR] [--steering DIR] [--out FILE]
        What the brain is asked in every eval scenario: each scenario run once with the expect brain, as
        eval --scripted runs it, with no key, and each pass's step, line, state (HISTORY and NOW),
        questions and answers, as JSON, written to FILE, or printed without one. The scenarios and
        steering default to the pack in use's. Each question is kept once for every pass that asks it.
    """),
    ("check", """
    boopdev check [PACK…]
        Checks character packs as the engine reads them (characters/CHARACTER.md): character.json, the
        steering, the faces' files, the voice and every demo script, then its moods, what it uses and the
        studio (characters/charactergen.py --check). PACK is a pack's folder; without one, every pack in
        the repo's characters/. Prints each problem, which stops a pack from working, and each note,
        which doesn't. Exits 1 on a problem.
    """),
    ("memory", """
    boopdev memory write [--fixture FILE] [--only TEXT]
        Runs the dream's write over fixture nights (each a memory, the day's facts, its lines, any notes and what
        a person would accept), one question a night to your own Claude Code or Codex, as the app's dream asks
        it, and prints each answer, what it added and dropped, what code refused and the memory after it, for a
        person to judge the pack's memory/nightly-instructions.md by. Each night is a run on your plan. FILE defaults to the repo's
        internal/app/Tests/Fixtures/memory-nights.json.
    """),
    ("scenes", """
    boopdev scenes [--out DIR] [--shots N]
        Writes the simulator's scenario for every variant of the pack's scenes (characters/CHARACTER.md, "Scenes"),
        from the repo's root: run it after you add or change one, then `boopctl sim`. With --shots, N pictures
        evenly over each play and none pinned, to see how it moves: give --out a folder of your own.
    """),
    ("hooks", """
    boopdev hooks status|install|remove [claude|codex] --home DIR [--hook PATH]
        Boop's installer, against any HOME (tests use a temporary one). --hook defaults to the agent-hook
        next to boopdev.
    """),
]

let version = "(boop \(BoopVersion.current))"
/// Indented under "usage:", as each command's own lines are under it.
func indented(_ text: String) -> String {
    text.split(separator: "\n", omittingEmptySubsequences: false).map { "  " + $0 }.joined(separator: "\n")
}
let usage = "usage:\n" + usages.map { indented($0.text) }.joined(separator: "\n") + "\n"
    + "Each command prints its own usage with --help, and stops on a flag it doesn't take.\n" + version

/// The `agent-hook` built next to boopdev.
let builtHook = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
    .appendingPathComponent(HookInstaller.client)

/// A subcommand's arguments, checked against what it takes (VERIFICATION.md
/// §2): --help prints its usage and exits, and anything else stops it.
func arguments(_ command: String, _ args: [String], options: Set<String> = [], flags: Set<String> = [],
               words: Int = 0) -> Arguments {
    let text = "usage:\n" + indented(usages.first { $0.command == command }?.text ?? "") + "\n" + version
    return Arguments.parse(args, options: options, flags: flags, words: words, command: "boopdev \(command)", usage: text)
}

/// The Boop repo: the nearest folder with `characters/charactergen.py` above
/// the working directory, or else above boopdev itself (`.build/debug`).
func findRepo() -> URL? {
    let starts = [URL(fileURLWithPath: FileManager.default.currentDirectoryPath),
                  URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent()]
    for start in starts {
        var dir = start.standardizedFileURL
        for _ in 0..<8 {
            if FileManager.default.fileExists(atPath: dir.appendingPathComponent("characters/charactergen.py").path) { return dir }
            dir = dir.deletingLastPathComponent()
        }
    }
    return nil
}

func eval(_ raw: [String]) async {
    let args = arguments("eval", raw, options: ["--runs", "--only", "--scenarios", "--steering", "--brain", "--moments"],
                         flags: ["--always", "--list", "--timeline", "--scripted"])
    // The pack in use's scenarios and steering (characters/CHARACTER.md §2), unless given.
    func path(_ option: String, _ inPack: String) -> URL {
        if let given = args[option] { return URL(fileURLWithPath: given) }
        return CharacterPack.active.directory.appendingPathComponent(inPack)
    }
    var list: [Scenario]
    let scenarios = path("--scenarios", "evals")
    do { list = try Scenario.load(directory: scenarios) } catch { fail("can't read the scenarios: \(error)") }
    if let only = args["--only"] {
        list = list.filter { $0.name.localizedCaseInsensitiveContains(only) || $0.file.contains(only) }
    }
    if args.has("--always") { list = list.filter(\.always) }
    guard !list.isEmpty else { fail("no scenarios in \(scenarios.path)") }
    // A scripted scenario checks the code's rules: only the expect brain runs it.
    let scripted = args.has("--scripted"), listing = args.has("--list")
    if !scripted {
        let forRules = list.filter { !$0.scripted }
        guard !forRules.isEmpty else { fail("\(list.map(\.file).joined(separator: ", ")): scripted, so run with --scripted") }
        if forRules.count < list.count, !listing { print("\(list.count - forRules.count) scripted scenario\(list.count - forRules.count == 1 ? "" : "s") left out: --scripted runs them") }
        if !listing { list = forRules }
    }
    let steering: Steering
    do { steering = try Steering(directory: path("--steering", "steering")) } catch { fail("\(error)") }
    let given = args["--runs"].map { Int($0) }
    if let given, (given ?? 0) < 1 { fail("--runs is a count, 1 or more") }
    func planOf(_ s: Scenario) -> Eval.Plan {
        scripted ? .scripted : Eval.plan(s, given: given.flatMap { $0 }) ?? .scripted
    }
    if listing {
        for s in list {
            print("\(s.file)\(s.always ? "  [always]" : s.scripted ? "  [scripted]" : s.gap != nil ? "  [gap]" : "")\(s.talk == .default ? "" : "  [\(s.talk.rawValue)]")  \(s.name)")
            let runs = planOf(s).runs
            print(s.scripted ? "    expect brain only" : "    \(runs) run\(runs == 1 ? "" : "s")")
            print("    \(s.story)")
            if let gap = s.gap { print("    gap: \(gap)") }
        }
        exit(0)
    }
    let plan = list.map { ($0, planOf($0)) }
    let brain = ExpectBrain()
    var runner = Eval(brain: brain, steering: steering)
    runner.rules = !scripted
    let meter = JevMeter()
    switch args["--brain"] ?? "rules" {
    case "rules": break
    case "jev" where !scripted:
        guard let key = JevDecision.key() else { fail("--brain jev needs a key in \(JevDecision.keyVariable)") }
        runner.model = meter.jev(key: key)
        runner.modelLog = { meter.note($0) }
    case let other: fail(scripted ? "--brain and --scripted don't go together" : "--brain is rules or jev, not \(other)")
    }
    let log = evalDebugLog()
    DebugLog.start(log)
    runner.debugLog = log
    let brainName = scripted ? "expect" : runner.model.map { "\($0.id) and rules" } ?? "rules"
    print("\(plan.count) scenario\(plan.count == 1 ? "" : "s") with the \(brainName) brain")
    print("every event, view event and pass goes to \(log.path)")
    var results: [[Eval.Result]] = []
    var gapsFailed = 0
    var failed = false
    let trajectories = log.deletingPathExtension().appendingPathExtension("trajectories.jsonl")
    var judged = 0
    let moments = args["--moments"].map { URL(fileURLWithPath: $0) }
    func play(_ scenario: Scenario) async -> Eval.Result {
        if let moments {
            runner.onMoment = { at, m in LineFile.append("\(scenario.file) \(at) \(m.name) \(m.args.json)", to: moments) }
        }
        do {
            let result = try await runner.run(scenario)
            if !scripted { LineFile.append(JSONLine.encode(Eval.trajectory(result, scenario: scenario)), to: trajectories) }
            return result
        } catch { fail("\(error)") }
    }
    for (scenario, plan) in plan {
        var rs: [Eval.Result] = []
        for _ in 1...plan.runs { rs.append(await play(scenario)) }
        // A must's failure gets its one re-run, to confirm before it blocks.
        if plan.rerunsOnFailure, rs.contains(where: { !$0.passed }) {
            for line in Eval.report(rs, story: scenario.story) { print(line) }
            let again = await play(scenario)
            print("  re-run: \(again.passed ? "passed, so it doesn't block" : "failed again")")
            rs = [again]
        }
        results.append(rs)
        if scenario.brief != nil, !scripted { judged += 1 }
        if !rs.allSatisfy(\.passed) {
            if scenario.gap != nil { gapsFailed += 1 } else { failed = true }
        }
        for line in Eval.report(rs, story: scenario.story, gap: scenario.gap, judged: scenario.brief != nil && !scripted) { print(line) }
        if args.has("--timeline") {
            for (i, r) in rs.enumerated() {
                print("  run \(i + 1)\(r.passed ? "" : " (failed)"):")
                for line in Eval.timeline(r) { print(line) }
            }
        }
    }
    print(Eval.summary(results, gaps: gapsFailed) + " in every run with the \(brainName) brain")
    if runner.model != nil { print(meter.summary(results.flatMap { $0 }.flatMap(\.timeline))) }
    if judged > 0 { print("feel: \(judged) for the judge; each run's trajectory: \(trajectories.path)") }
    print("every event and pass, with its state: \(log.path)")
    exit(failed ? 1 : 0)
}

func prompts(_ raw: [String]) async {
    let args = arguments("prompts", raw, options: ["--only", "--scenarios", "--steering", "--out"])
    // The pack in use's scenarios and steering (characters/CHARACTER.md §2), unless given.
    func path(_ option: String, _ inPack: String) -> URL {
        if let given = args[option] { return URL(fileURLWithPath: given) }
        return CharacterPack.active.directory.appendingPathComponent(inPack)
    }
    var list: [Scenario]
    do { list = try Scenario.load(directory: path("--scenarios", "evals")) } catch { fail("can't read the scenarios: \(error)") }
    if let only = args["--only"] {
        list = list.filter { $0.name.localizedCaseInsensitiveContains(only) || $0.file.contains(only) }
    }
    let steeringDir = path("--steering", "steering")
    let steering: Steering
    do { steering = try Steering(directory: steeringDir) } catch { fail("\(error)") }
    // Questions once each, by their index; a pass names them.
    var questions: [[String: Any]] = []
    var questionIndex: [String: Int] = [:]
    func index(_ q: Question) -> Int {
        let options = q.options.map { ["name": $0.name, "what": $0.what, "not_for": $0.notFor ?? NSNull()] as [String: Any] }
        let value: [String: Any] = ["key": q.key, "text": q.text, "about": q.about, "judge_by": q.judgeBy, "options": options]
        let id = JSONLine.encode(value)
        if let i = questionIndex[id] { return i }
        questions.append(value)
        questionIndex[id] = questions.count - 1
        return questions.count - 1
    }
    var scenarios: [String: [[String: Any]]] = [:]
    for scenario in list {
        var passes: [[String: Any]] = []
        var runner = Eval(brain: ExpectBrain(), steering: steering)
        runner.onPass = { step, p in
            var pass: [String: Any] = ["step": step, "line": p.line ?? "",
                                       "answers": p.answers.mapValues(\.choice)]
            if let held = p.held { pass["held"] = held }
            if let dropped = p.dropped { pass["dropped"] = dropped }
            if let prompt = p.prompt {
                pass["state"] = prompt
                pass["questions"] = p.questions.map(index)
            }
            passes.append(pass)
        }
        do { _ = try await runner.run(scenario) } catch { fail("\(error)") }
        scenarios[(scenario.file as NSString).deletingPathExtension] = passes
    }
    let folder = steeringDir.standardizedFileURL.deletingLastPathComponent()
    let pack = (try? CharacterPack(directory: folder))?.id ?? folder.lastPathComponent
    let data = JSONLine.encode(["pack": pack, "questions": questions, "scenarios": scenarios] as [String: Any])
    guard let out = args["--out"].map({ URL(fileURLWithPath: $0) }) else {
        print(data)
        return
    }
    do {
        try (data + "\n").write(to: out, atomically: true, encoding: .utf8)
    } catch { fail("can't write \(out.path): \(error)") }
    let count = scenarios.values.reduce(0) { $0 + $1.count }
    print("\(out.path): \(count) passes in \(scenarios.count) scenarios, \(questions.count) questions")
}

/// A file of the run's own, so runs side by side
/// don't write over each other. Runs over a day old are cleared away.
func evalDebugLog() -> URL {
    let dir = URL(fileURLWithPath: "/tmp/boop-eval")
    let fm = FileManager.default
    let dayAgo = Date().addingTimeInterval(-86_400)
    for file in (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
    where (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate).flatMap { $0 < dayAgo } == true {
        try? fm.removeItem(at: file)
    }
    let stamp = DateFormatter()
    stamp.dateFormat = "yyyyMMdd-HHmmss"
    return dir.appendingPathComponent("\(stamp.string(from: Date()))-\(getpid()).jsonl")
}

func hooks(_ raw: [String]) {
    let args = arguments("hooks", raw, options: ["--home", "--hook"], words: 2)
    guard let action = args.words.first, ["status", "install", "remove"].contains(action) else {
        fail("boopdev hooks: status, install or remove?")
    }
    // Never the real HOME by default: tests use a temporary one.
    guard let home = args["--home"] else { fail("boopdev hooks: pass --home DIR") }
    let installer = HookInstaller.boop(home: URL(fileURLWithPath: home), hookPath: args["--hook"] ?? builtHook.path)
    var agents = Agent.allCases
    if args.words.count > 1 {
        guard let agent = Agent(rawValue: args.words[1]) else { fail("boopdev hooks: the agent is claude or codex") }
        agents = [agent]
    }
    for agent in agents {
        do {
            switch action {
            case "install": try installer.install(agent)
            case "remove": try installer.remove(agent)
            default: break
            }
        } catch {
            fail("\(agent.rawValue): \(error.localizedDescription)")
        }
        print("\(agent.rawValue): \(installer.health(agent))")
    }
}

func check(_ raw: [String]) {
    let args = arguments("check", raw, words: Int.max)
    // The repo: the nearest folder with characters/charactergen.py above here, or above boopdev.
    let repo = [FileManager.default.currentDirectoryPath, CommandLine.arguments[0]].lazy.compactMap { start -> URL? in
        var dir = URL(fileURLWithPath: start).resolvingSymlinksInPath().standardizedFileURL
        for _ in 0..<8 {
            if FileManager.default.fileExists(atPath: dir.appendingPathComponent("characters/charactergen.py").path) { return dir }
            dir = dir.deletingLastPathComponent()
        }
        return nil
    }.first
    var packs = args.words.map { URL(fileURLWithPath: $0).standardizedFileURL }
    if packs.isEmpty {
        guard let repo else { fail("boopdev check: no repo here; name a pack's folder") }
        let folder = repo.appendingPathComponent("characters")
        packs = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { FileManager.default.fileExists(atPath: $0.appendingPathComponent("character.json").path) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
    var failed = false
    for pack in packs {
        let found = PackCheck(pack)
        failed = failed || !found.problems.isEmpty
        print("\(pack.lastPathComponent): " + (found.problems.isEmpty ? "ok" : "\(found.problems.count) problem\(found.problems.count == 1 ? "" : "s")"))
        for p in found.problems { print("  problem: \(p)") }
        for n in found.notes { print("  note: \(n)") }
    }
    // The moods, what the pack uses and the studio, as charactergen.py checks them.
    fflush(stdout)
    if let repo {
        for each in args.words.isEmpty ? [nil] : packs.map(Optional.some) {
            let python = Process()
            python.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
            python.arguments = [repo.appendingPathComponent("characters/charactergen.py").path, "--check"] + (each.map { [$0.path] } ?? [])
            do { try python.run() } catch { fail("boopdev check: can't run charactergen.py: \(error)") }
            python.waitUntilExit()
            failed = failed || python.terminationStatus != 0
        }
    }
    exit(failed ? 1 : 0)
}

/// `boopdev memory write`: the dream's write over fixture nights, each one
/// question to your own agent tool, as the app's dream asks it. It spends
/// your plan.
func memory(_ raw: [String]) async {
    let args = arguments("memory", raw, options: ["--fixture", "--only"], words: 1)
    guard args.words == ["write"] else { fail("boopdev memory: the command is write\n\(usage)") }
    guard let repo = findRepo() else { fail("boopdev memory write: no repo here") }
    guard let data = try? Data(contentsOf: args["--fixture"].map { URL(fileURLWithPath: $0) }
                               ?? repo.appendingPathComponent("internal/app/Tests/Fixtures/memory-nights.json")),
          let nights = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else {
        fail("boopdev memory write: can't read the fixture; pass --fixture FILE")
    }
    guard let prompt = try? String(contentsOf: repo.appendingPathComponent("characters/boop/steering/memory/nightly-instructions.md"), encoding: .utf8) else {
        fail("boopdev memory write: no memory/nightly-instructions.md in the pack's steering")
    }
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("boopdev-dream")
    guard let model = AgentToolModel.find(folder: folder) else { fail("boopdev memory: no claude or codex found") }
    print("the model: \(model.tool.rawValue) at \(model.executable)")
    for night in nights {
        let name = night["name"] as? String ?? "?"
        if let only = args["--only"], !name.localizedCaseInsensitiveContains(only) { continue }
        guard let day = night["day"] as? String, let certain = night["certain"] as? String,
              let memory = WrittenMemory.from(notes: night["memory"] as? [String] ?? []) else {
            fail("boopdev memory write: \(name) doesn't read")
        }
        let transcript = (night["yesterday"] as? [String] ?? []).map { DreamWrite.Row(at: String($0.prefix(5)), line: String($0.dropFirst(6))) }
        let input = DreamWrite.Input(memory: memory, day: day, weekday: LocalTime().weekday(of: day), facts: certain,
                                     notes: night["notes"] as? [String] ?? [], transcript: transcript)
        let started = Date()
        let reply = await model.run(DreamWrite.page(input, prompt: prompt))
        print("== \(name)  (\(Int(Date().timeIntervalSince(started) * 1000)) ms)")
        print("   accept: \(night["accept"] as? String ?? "")")
        guard let reply else { print("   no answer"); continue }
        print("   answer:\n" + reply.split(separator: "\n").map { "     " + $0 }.joined(separator: "\n"))
        guard let (after, report) = DreamWrite.read(reply, memory: memory, day: day, fallback: "a day") else { print("   NOT READ: the memory stays as it is"); continue }
        print("   added \(report.added), dropped \(report.dropped), kept \(report.kept), signs \(report.signs.count)")
        for r in report.refused { print("   REFUSED \(r.why): \(r.line)") }
        print("   after:\n" + after.markdown.split(separator: "\n").filter { $0.hasPrefix("- ") }.map { "     " + $0 }.joined(separator: "\n"))
    }
}

/// `boopdev feel`: a kept transcript through the feelings brain (`Feel`).
func feel(_ raw: [String]) {
    let args = arguments("feel", raw, options: ["--steering"], flags: ["--timeline"], words: 1)
    guard let folder = args.words.first else { fail("boopdev feel: give a transcript folder\n\(usage)") }
    let timeline = args.has("--timeline")
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    let steeringDir = args["--steering"].map { URL(fileURLWithPath: $0) } ?? root.appendingPathComponent("characters/boop/steering")
    let steering: Steering
    do { steering = try Steering(directory: steeringDir) } catch { fail("\(error)") }
    let time = LocalTime()
    let report: Feel.Report
    do { report = try Feel.run(transcript: URL(fileURLWithPath: folder), steering: steering, time: time) } catch { fail("\(error)") }
    func clock(_ at: Int64) -> String {
        let m = LocalTime.minutes(of: time.clock(at)) ?? 0
        return String(format: "%02d:%02d", m / 60, m % 60)
    }
    func strengths(_ s: Feelings.State) -> String {
        let strong = Feelings.Feeling.allCases.filter { s[$0] >= 0.1 }.sorted { s[$0] > s[$1] }
        return strong.isEmpty ? "nothing strong" : strong.map { "\($0.name) \(String(format: "%.2f", s[$0]))" }.joined(separator: ", ")
    }
    print("\(clock(report.from)) to \(clock(report.to)): \(report.passes.count) passes, \(report.checkIns) check-ins")
    if timeline {
        for p in report.passes where !p.read.isEmpty || p.mood != p.feels.mood {
            let read = p.read.isEmpty ? p.kind : p.read.map(\.rawValue).joined(separator: "+")
            print("  \(clock(p.at))  \(read.padding(toLength: 22, withPad: " ", startingAt: 0)) map: \(p.mood.padding(toLength: 8, withPad: " ", startingAt: 0)) feels: \(p.feels.mood.padding(toLength: 8, withPad: " ", startingAt: 0)) \(strengths(p.feels))")
        }
    }
    // How often the feelings' own mood is the map's.
    let same = report.passes.filter { $0.mood == $0.feels.mood }.count
    print("the feelings' mood is the map's at \(same) of \(report.passes.count) passes")
    var pairs: [String: Int] = [:]
    for p in report.passes where p.mood != p.feels.mood { pairs["map \(p.mood), feelings \(p.feels.mood)", default: 0] += 1 }
    for (pair, n) in pairs.sorted(by: { $0.value > $1.value }) { print("  \(n)  \(pair)") }
    var read: [String: Int] = [:]
    for p in report.passes { for h in p.read { read[h.rawValue, default: 0] += 1 } }
    print("what happened: " + read.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
    print("signals: " + report.signals.sorted { $0.value > $1.value }.map { "\($0.key.rawValue) \($0.value)" }.joined(separator: ", "))
    print("noticings: \(report.noticed.count)")
    for n in report.noticed { print("  \(clock(n.at))  \(n.key.padding(toLength: 18, withPad: " ", startingAt: 0)) \(n.line)") }
    // Played again: what the rules alone would say, and the feelings.
    func noticings(_ name: String, _ all: [Feel.Replayed]) {
        print("noticings played again, \(name): \(all.count), \(all.filter(\.small).count) of them small talk")
        for n in all {
            let p = n.p.map { String(format: " (say %.2f)", $0) } ?? ""
            print("  \(clock(n.at))  \(n.key.padding(toLength: 18, withPad: " ", startingAt: 0)) \(n.line)\(p)")
        }
    }
    noticings("every one said", report.everyOne)
    noticings("small talk weighed", report.weighed)
    let asked = report.weighed.filter(\.small) + report.kept
    print("small talk the feelings weighed: \(asked.count), said \(asked.count - report.kept.count), "
        + "expected \(String(format: "%.1f", asked.compactMap(\.p).reduce(0, +))) (each one's share of saying, added up)")
    print("small talk the feelings kept: \(report.kept.count)")
    for n in report.kept { print("  \(clock(n.at))  \(n.key.padding(toLength: 18, withPad: " ", startingAt: 0)) \(n.line) (say \(String(format: "%.2f", n.p ?? 0)))") }
    let asks = report.passes.filter { $0.asked != nil }
    let agree = asks.filter { $0.asked == $0.pick }.count
    let did = asks.filter { $0.asked != Actions.none }.count
    let steps = Feelings.Step.allCases.map { s in "\(s.rawValue) \(asks.filter { $0.step == s }.count)" }.joined(separator: ", ")
    print("decision points: \(asks.count). The day's brain asked at \(did); the feelings: \(steps); the same pick at \(agree)")
    for p in asks {
        let top = p.ask.prefix(4).map { "\($0.name) \(String(format: "%.2f", $0.score))" }.joined(separator: ", ")
        print("  \(clock(p.at))  \(p.mood.padding(toLength: 8, withPad: " ", startingAt: 0)) \(p.busy ? "busy" : "free")  then: \((p.asked ?? "").padding(toLength: 10, withPad: " ", startingAt: 0)) feelings: \(p.step.rawValue.padding(toLength: 6, withPad: " ", startingAt: 0)) \((p.pick ?? "").padding(toLength: 10, withPad: " ", startingAt: 0)) (\(top))")
    }
    print("whims: \(report.whims.count), at \(report.room) check-ins with room of \(report.checkIns)")
    for w in report.whims {
        print("  \(clock(w.at))  \(w.working ? "working" : "idle   ")  \(w.id.padding(toLength: 8, withPad: " ", startingAt: 0)) \(w.mood): \(strengths(w.feels))")
    }
}

/// `boopdev speak`: a kept transcript through the speaking head, beside the rules (`SpeakingShadow`).
func speak(_ raw: [String]) {
    let args = arguments("speak", raw, options: ["--steering"], flags: ["--timeline", "--moods"], words: 1)
    guard let folder = args.words.first else { fail("boopdev speak: give a transcript folder\n\(usage)") }
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    let steeringDir = args["--steering"].map { URL(fileURLWithPath: $0) } ?? root.appendingPathComponent("characters/boop/steering")
    let steering: Steering
    do { steering = try Steering(directory: steeringDir) } catch { fail("\(error)") }
    let time = LocalTime()
    let report: SpeakingShadow.Report
    do { report = try SpeakingShadow.run(transcript: URL(fileURLWithPath: folder), steering: steering, time: time, moods: args.has("--moods")) } catch { fail("\(error)") }
    func clock(_ at: Int64) -> String {
        let m = LocalTime.minutes(of: time.clock(at)) ?? 0
        return String(format: "%02d:%02d", m / 60, m % 60)
    }
    func pad(_ s: String, _ n: Int) -> String { s.padding(toLength: n, withPad: " ", startingAt: 0) }
    let rows = report.rows
    print("\(clock(report.from)) to \(clock(report.to)): \(rows.count) moments that could get words")
    guard !rows.isEmpty else { return }
    print("the head answers as the rules at \(report.same) of \(rows.count) (\(report.same * 100 / rows.count)%)")
    for kind in Feelings.Speaking.Kind.allCases {
        let of = rows.filter { $0.kind == kind }
        guard !of.isEmpty else { continue }
        let spoke = { (side: (SpeakingShadow.Row) -> Feelings.Speaking.Choice) in of.filter { side($0) != .quiet }.count }
        print("  \(pad(kind.rawValue, 8)) \(of.count) moments; words: rules \(spoke { $0.rules }), head \(spoke { $0.head }); the same at \(of.filter { $0.rules == $0.head }.count)")
    }
    print("most sentences in an hour: rules \(report.mostAnHour { $0.rules }), head \(report.mostAnHour { $0.head })")
    let shown = args.has("--timeline") ? rows : rows.filter { $0.rules != $0.head }
    for r in shown {
        print("  \(clock(r.at))  \(pad(r.kind.rawValue, 8)) rules: \(pad(r.rules.rawValue, 6)) head: \(pad(r.head.rawValue, 6)) talked out \(String(format: "%.2f", r.talkedOut)), just spoke \(String(format: "%.2f", r.justSpoke))\(r.upset ? ", upset" : "")  \(r.line.prefix(70))")
    }
}

/// `boopdev scenes`: the simulator's scenario for each of the pack's scenes (`SceneScenarios`).
func scenes(_ raw: [String]) {
    let args = arguments("scenes", raw, options: ["--out", "--shots"], flags: [], words: 0)
    let folder = URL(fileURLWithPath: args["--out"] ?? "characters/boop/tests/scenarios-gel")
    do {
        let made = try SceneScenarios.all(CharacterPack(directory: URL(fileURLWithPath: "characters/boop")), shots: args["--shots"].flatMap(Int.init))
        for (name, text) in made { try Data(text.utf8).write(to: folder.appendingPathComponent("\(name).jsonl")) }
        print("\(made.count) scenarios in \(folder.path)")
    } catch { fail("boopdev scenes: \(error)") }
}

let args = Array(CommandLine.arguments.dropFirst())
switch args.first {
case "memory":
    await memory(Array(args.dropFirst()))
case "eval":
    await eval(Array(args.dropFirst()))
case "prompts":
    await prompts(Array(args.dropFirst()))
case "check":
    check(Array(args.dropFirst()))
case "hooks":
    hooks(Array(args.dropFirst()))
case "feel":
    feel(Array(args.dropFirst()))
case "speak":
    speak(Array(args.dropFirst()))
case "scenes":
    scenes(Array(args.dropFirst()))
case nil, "-h", "--help", "help":
    print(usage)
case let command?:
    fail("boopdev: no command \(command)\n\(usage)")
}
