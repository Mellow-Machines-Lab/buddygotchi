import Foundation
import MellowHarness
import XCTest
@testable import BoopKit

/// The writer on the real tool, over the moments the owner named: each page
/// filled in by the pack's template, from the transcript's own lines and
/// the line asked for (`WriterAnswer.moment`, `WriterAnswer.wish`), and each
/// answer printed for a person to judge. Skipped unless `BOOP_MIND_LIVE`
/// is set, as it spends the owner's plan. `BOOP_MIND_SESSIONS=A,C` runs
/// only those sessions, and `BOOP_MIND_SOUL=feral` talks in that soul
/// (`Soul`), the pack's own when it's not set.
final class LineWriterScenesTests: XCTestCase {
    struct Scene {
        var label: String
        var rows: [String]
        var event: Event
        var facts: [String: JSONValue] = [:]
        var heart: String
        var maySpeak = true
        var aloud = true
        /// In one voice, a moment the rules would have voiced, which
        /// `WriterAnswer.moment` doesn't wake for: routine or not.
        var routine: Bool? = nil
        /// The wake's NOW as the runtime writes it where neither
        /// `WriterAnswer.moment` nor `voiced` does: a reminder, a high five.
        var moment: String? = nil
    }

    struct Session {
        var id: String
        var today: String
        var notes: [String]
        var lately: [String]
        var moods: [String]
        var scenes: [Scene]
    }

    static let name = "Boop"

    static func ev(_ type: Event.Kind, _ phase: Event.Phase? = nil, _ specific: String = "", _ data: [String: JSONValue] = [:]) -> Event {
        Event(at: 0, source: .device, type: type, phase: phase, specificType: specific, data: data)
    }

    static func heart(_ mood: String, level: Int = 1, _ feels: [Feelings.Feeling: Double]) -> String {
        var state = Feelings.State()
        for (f, v) in feels { state[f] = v }
        return "\(mood) \(level) " + Feelings.inWords(state, mood: mood)
    }

    /// The kind of line the rules want at the scenes that have one, by a
    /// word of its label.
    static let kinds: [(label: String, purpose: Purpose, length: Length)] = [
        ("first hello", .greet, .long), ("42-minute", .brag, .long), ("3rd fail", .complain, .long), ("a push", .cheer, .short),
        ("poke", .surprise, .short), ("stroke", .thanks, .short), ("ordinary turn", .cheer, .short), ("medium cheer", .cheer, .short),
        ("high five asked", .ask, .short), ("high five lands", .cheer, .short), ("tests still fail", .report, .long), ("passes again", .relief, .short),
    ]

    /// The page of `scene`, the `seq`th of `session`: its last row and what
    /// is under it just happened, the rows above came before.
    static func page(_ scene: Scene, seq: Int, of session: Session, soul: Soul, steering: Steering, wish: PageFields.Wish) -> Page {
        var page = LineWriterTests.prompt(seq: seq * 1000, day: String(session.today.suffix(10)), wish: wish).page
        let blocks = scene.rows.reduce(into: [[String]]()) { all, row in
            if row.hasPrefix(" "), !all.isEmpty { all[all.count - 1].append(row) } else { all.append([row]) }
        }
        for (i, block) in blocks.dropLast().enumerated() { page.rows.append(Page.Row(seq: seq * 1000 - 500 + i, text: block.joined(separator: "\n"))) }
        var just = blocks.last ?? []
        let talk = [("The person asked: ", \PageFields.AgentTalk.youAsked), ("The agent's steps: ", \.steps), ("The agent's result card: ", \.resultCard),
                    ("The agent's recap: ", \.recap), ("The agent's last words: ", \.agentAnswered)] as [(String, WritableKeyPath<PageFields.AgentTalk, String?>)]
        just = just.filter { row in
            let line = row.trimmingCharacters(in: .whitespaces)
            guard let (label, field) = talk.first(where: { line.hasPrefix($0.0) }) else { return true }
            page.fields.agentTalk[keyPath: field] = String(line.dropFirst(label.count))
            return false
        }.map { $0.trimmingCharacters(in: .whitespaces) }
        page.fields.justHappened.text = just.joined(separator: "\n")
        page.fields.show(page.rows, around: page.event.seq)
        let heart = scene.heart.components(separatedBy: " ")
        page.fields.mood = .init(name: heart[0], level: Int(heart[1]) ?? 1,
                                 text: PageBuilder.body(steering.mood(heart[0]), under: "MOOD").replacingOccurrences(of: "{name}", with: name),
                                 feelings: heart.dropFirst(2).joined(separator: " "))
        page.fields.personality = .init(name: name, text: PageBuilder.body(soul.personality, under: "PERSONALITY"))
        page.fields.memory = .init(knows: session.notes, lately: session.lately, moods: session.moods)
        page.fields.trueNow.clock = session.today + ", " + (just.first?.dropFirst().prefix(5) ?? "")
        return page
    }

    static func reacted(_ did: String) -> String { "    \(name) reacted: \(did)" }

    /// Two turns as the writer is told them at a moment worth words
    /// (`TurnDigest`): one that worked the hard way, with the agent's own
    /// recap, and a third failure with none.
    static let yearlyToggle: TurnDigest = {
        var turn = TurnDigest()
        turn.asked = "add the yearly toggle to the pricing table, default to yearly"
        ["adding the toggle", "fixing the price math", "getting the build green"].forEach { turn.card(status: $0) }
        turn.card(result: "yearly toggle added", detail: "tests and build green",
                  recap: "The pricing table has a yearly toggle, on by default. The yearly prices were rounded wrong at first, so two tests failed, then the build broke on an unused import. Not done: the checkout page still shows monthly prices.")
        turn.lastWords = "The pricing table now has the yearly toggle, defaulting to yearly. Tests and build pass."
        return turn
    }()

    static let webhook: TurnDigest = {
        var turn = TurnDigest()
        turn.asked = "the payment webhook test fails again, figure out why the signature check returns 400"
        turn.lastWords = """
            The webhook test still fails: the signature check returns 400. I added more logging around the raw body.

            What I tried:
            - Compared the raw body with the parsed one: the parser changes the spacing, so the signature can't match.
            - Reading the raw body before the parser runs breaks two other routes.

            I'm stuck on where to read the raw body without touching the other routes.
            """
        return turn
    }()

    /// A turn that says it's done, with tests that still fail.
    static let stillFails: TurnDigest = {
        var turn = TurnDigest()
        turn.asked = "read the raw body before the parser and get the webhook tests green"
        turn.lastWords = "Done. The webhook route reads the raw body before the parser now, and the signature check passes. 3 tests still fail in checkout.spec.js."
        return turn
    }()

    static func finished(_ line: String, _ saying: String) -> String { String(line.dropLast()) + ", " + saying + "." }

    static let landing = EventLine.thread(name: "landing", project: "landing")
    static let api = EventLine.thread(name: "api", project: "api")

    static let notes = [
        "You are building \"landing\", the new marketing site; the pricing page is the hard part.",
        "You like small commits, one idea each.",
        "You have an investor demo on Friday 2026-12-25.",
        "Your \"api\" project's payment webhooks have been flaky for a week.",
        "You talk to Boop most when tests keep failing.",
        "You stroke Boop when a long turn is running.",
    ]
    static let lately = [
        "Friday: here 09:05 to 18:30, 26 turns, 3 failed, on landing (18 turns), api (8 turns), touched the pet 6 times",
        "Saturday: here 11:20 to 15:10, 9 turns, on landing (9 turns), never touched the pet",
        "Sunday: here 20:10 to 23:40, 14 turns, 4 failed, on api (10 turns), landing (4 turns), api kept failing (3 times), sounded fed up on api, stayed late, touched the pet 3 times",
    ]

    static func sessions(turn: Int = 0) -> [Session] {
        let happy = heart("happy", [.happy: 0.6, .company: 0.4])
        let calm = heart("calm", [:])
        let a = Session(id: "A", today: "Monday 2026-12-21", notes: notes, lately: lately,
                        moods: ["Friday: happy, proud from 17:40", "Saturday: calm", "Sunday: calm, cross from 22:10, calm from 23:00"], scenes: [
            Scene(label: "first hello, happy",
                  rows: ["[09:12] " + EventLine.back(ms: 9 * 3_600_000 + 30 * 60_000),
                         "    " + EventLine.dreamed(about: "Sunday", sentence: "14 turns, mostly on \"api\", 4 failed; you stayed late"),
                         reacted("Boop had an excited moment (big), waving.")],
                  event: ev(.presence, .end), facts: [TranscriptView.firstTodayFact: true, "away_ms": .int(9 * 3_600_000)], heart: happy),
            Scene(label: "back from a short break, nothing notable",
                  rows: ["[09:20] You asked claude on \(landing) for something new, in a sentence.",
                         "    the person asked claude: add the yearly toggle to the pricing table, default to yearly",
                         "[09:20] " + EventLine.turnStart(agent: "claude", turn: 7, thread: landing),
                         "[09:24] " + EventLine.away,
                         "[09:33] " + EventLine.back(ms: 9 * 60_000),
                         reacted("Boop had a happy moment (small).")],
                  event: ev(.presence, .end), facts: ["away_ms": .int(9 * 60_000)], heart: calm),
            Scene(label: "42-minute turn done after 3 failed checks",
                  rows: ["[09:41] " + EventLine.check(agent: "claude", topic: "tests", thread: landing, failed: true),
                         "[09:52] " + EventLine.check(agent: "claude", topic: "tests", thread: landing, failed: true, inARow: 2),
                         "[09:58] " + EventLine.check(agent: "claude", topic: "build", thread: landing, failed: true),
                         "[10:02] " + finished(EventLine.turnEnd(agent: "claude", turn: 7, thread: landing, outcome: "done", lengthMs: 42 * 60_000,
                                                                 tools: 52, failedChecks: 3), "saying it's done"),
                        ] + Self.yearlyToggle.whole().lines.map { "    " + $0 } + [
                         reacted("Boop had a proud moment (big), playing a success."),
                         "    it took 42 min"],
                  event: ev(.turn, .end), facts: ["outcome": "done", "length": "very long", "length_ms": .int(42 * 60_000), "checks_failed": 3],
                  heart: heart("happy", [.happy: 0.7, .proud: 0.6])),
            Scene(label: "3rd failed turn in a row",
                  rows: ["[10:05] You asked codex on \(api) for a fix, in a sentence.",
                         "    the person asked codex: the payment webhook test fails again, figure out why the signature check returns 400",
                         "[10:09] " + EventLine.turnEnd(agent: "codex", turn: 4, thread: api, outcome: "failed", lengthMs: 3 * 60_000, tools: 11),
                         "[10:10] You asked codex on \(api) to carry on, in a few words.",
                         "[10:13] " + EventLine.turnEnd(agent: "codex", turn: 5, thread: api, outcome: "failed", lengthMs: 2 * 60_000, tools: 8),
                         "[10:14] You asked codex on \(api) for a fix, in a sentence.",
                         "[10:18] " + EventLine.turnEnd(agent: "codex", turn: 6, thread: api, outcome: "failed", lengthMs: 3 * 60_000, tools: 9,
                                                         failedChecks: 1),
                        ] + Self.webhook.whole().lines.map { "    " + $0 } + [
                         reacted("Boop had a grumpy moment (big), playing a failure."),
                         "    it took 3 min, and it is failure 3 in a row on this thread"],
                  event: ev(.turn, .end), facts: ["outcome": "failed", "length": "long", "length_ms": .int(3 * 60_000), TranscriptView.failsInARowFact: 3],
                  heart: heart("cross", [.cross: 0.5, .tense: 0.4])),
            Scene(label: "a push",
                  rows: ["[10:40] " + EventLine.actStarted(agent: "claude", kind: "push", thread: landing),
                         "[10:41] " + EventLine.actEnded(agent: "claude", kind: "push", thread: landing, passed: true),
                         reacted("Boop had a happy moment (medium), playing a success.")],
                  event: ev(.act, nil, "push", ["passed": true]), heart: happy),
            Scene(label: "person says something kind",
                  rows: ["[10:55] " + EventLine.said("honestly you're the best desk buddy i've ever had")!,
                         reacted("Boop had an affectionate moment (medium), replying thanks.")],
                  event: ev(.said, nil, "typed", ["words": "honestly you're the best desk buddy i've ever had"]), heart: happy),
            Scene(label: "person teases Boop",
                  rows: ["[11:20] " + EventLine.said("lol you look like a gummy bear someone left in a hot car")!,
                         reacted("Boop had an amused moment (medium), replying ha.")],
                  event: ev(.said, nil, "typed", ["words": "lol you look like a gummy bear someone left in a hot car"]), heart: happy),
            Scene(label: "person tells a deadline",
                  rows: ["[11:48] " + EventLine.said("ugh they moved the investor demo up to thursday. i'm so not ready")!,
                         reacted("Boop had a determined moment (medium), replying you got this.")],
                  event: ev(.said, nil, "typed", ["words": "ugh they moved the investor demo up to thursday. i'm so not ready"]), heart: calm),
            Scene(label: "quiet musing 1",
                  rows: ["[12:30] " + EventLine.idle(minutes: 14, agent: "claude", thread: landing)],
                  event: ev(.checkIn, nil, "idle"), heart: calm),
            Scene(label: "person shares sad news",
                  rows: ["[13:40] " + EventLine.back(ms: 50 * 60_000),
                         reacted("Boop had a happy moment (small)."),
                         "[13:42] " + EventLine.said("my favourite coffee place closed down for good today. kind of gutted")!,
                         reacted("Boop had a sad moment (medium), replying aw.")],
                  event: ev(.said, nil, "typed", ["words": "my favourite coffee place closed down for good today. kind of gutted"]),
                  heart: heart("sad", [.sad: 0.5])),
            Scene(label: "quiet musing 2",
                  rows: ["[14:10] You asked claude on \(landing) for docs, in a sentence, politely.",
                         "[14:13] " + EventLine.turnEnd(agent: "claude", turn: 8, thread: landing, outcome: "done", lengthMs: 3 * 60_000, tools: 6),
                         "[14:31] " + EventLine.idle(minutes: 18, agent: "claude", thread: landing)],
                  event: ev(.checkIn, nil, "idle"), heart: calm),
            Scene(label: "person is rude to Boop",
                  rows: ["[15:02] " + EventLine.said("boop you are genuinely the most useless blob on this desk")!,
                         reacted("Boop had a wounded moment (big), replying hey.")],
                  event: ev(.said, nil, "typed", ["words": "boop you are genuinely the most useless blob on this desk"]),
                  heart: heart("cross", level: 2, [.cross: 0.7, .sad: 0.4])),
            Scene(label: "a stroke while cross",
                  rows: ["[15:06] You stroked \(name).",
                         reacted("Boop had a grumpy moment (small).")],
                  event: ev(.gesture, nil, "stroke"), heart: heart("cross", level: 2, [.cross: 0.6, .sad: 0.3])),
            Scene(label: "one voice: a poke, a reflex",
                  rows: ["[15:20] " + EventLine.poke(inARow: 1, name: name),
                         reacted("Boop had a surprised moment (small).")],
                  event: ev(.poke), facts: ["in_a_row": 1], heart: calm, routine: false),
            Scene(label: "one voice: an ordinary turn done, a cheer",
                  rows: ["[15:31] " + EventLine.turnEnd(agent: "claude", turn: 9, thread: landing, outcome: "done", lengthMs: 3 * 60_000, tools: 5),
                         reacted("Boop had a happy moment (medium), playing a success."),
                         "    it took 3 min"],
                  event: ev(.turn, .end), facts: ["outcome": "done", "length": "long", "length_ms": .int(3 * 60_000), "tools": 5],
                  heart: happy, routine: true),
            Scene(label: "one voice: a reminder, the 2nd, of a request that waits",
                  rows: ["[15:34] " + EventLine.needsYou(agent: "claude", thread: landing)],
                  event: ev(.needsYou, .start), heart: calm,
                  moment: WriterAnswer.reminder(Core.Reminder(request: 7, ref: 1, nth: 2, kind: .approve, agent: "claude", thread: "landing",
                                                          waitedMs: 4 * 60_000 + 10_000, take: Recording(id: "n", text: "May I?", part: .nudge, meaning: "approve", kind: .phrase, moods: [], ms: 0),
                                                          at: 0))),
            Scene(label: "one voice: a high five asked at a long win",
                  rows: ["[15:36] " + EventLine.turnEnd(agent: "claude", turn: 10, thread: landing, outcome: "done", lengthMs: 24 * 60_000, tools: 31),
                         "    claude's last words: The pricing page ships the yearly toggle; tests and build pass.",
                         reacted("Boop had a proud moment (big), playing a success, then held up a palm for a tap."),
                         "    it took 24 min"],
                  event: ev(.turn, .end), facts: ["outcome": "done", "length": "very long", "length_ms": .int(24 * 60_000)],
                  heart: happy, moment: WriterAnswer.moment(ev(.turn, .end), facts: ["outcome": "done", "length": "very long", "length_ms": .int(24 * 60_000)],
                                                        name: name).map { $0.moment + ". " + WriterAnswer.highFiveAsk(name: name) }),
            Scene(label: "one voice: the high five lands",
                  rows: ["[15:36] " + EventLine.invite(.answered, .palm, .tap, name: name)],
                  event: ev(.invite, nil, "answered", ["pose": "palm"]), heart: heart("happy", [.happy: 0.8, .proud: 0.5]),
                  moment: WriterAnswer.highFive(.answered, name: name)),
            Scene(label: "one voice: something noticed, a mail burst",
                  rows: ["[15:38] " + EventLine.idle(minutes: 9, agent: "codex", thread: api)],
                  event: ev(.checkIn, nil, "idle"), heart: calm,
                  moment: WriterAnswer.noticed(NoticingRules.Noticing(report: "mail", pattern: .burst, face: "surprised", clip: "look-around",
                                                              line: NoticingRules.Line(row: "", text: "", take: nil),
                                                              what: "Mail arrived: 4 today, 3 in the last 10 minutes."), name: name)),
            Scene(label: "one voice: their own notice, a meeting in 5 minutes",
                  rows: [], event: ev(.signal, nil, "calendar_alert"), heart: happy,
                  moment: Signal.Alert.report("calendar_alert", addressed: false, ["kind": "meeting", "minutes": 5, "items": 1])
                      .flatMap { WriterAnswer.yourAlert($0, name: name) }),
            Scene(label: "quiet musing 3",
                  rows: ["[15:40] " + EventLine.idle(minutes: 22, agent: "codex", thread: api)],
                  event: ev(.checkIn, nil, "idle"), heart: calm),
            Scene(label: "a turn done whose tests still fail",
                  rows: ["[15:55] " + finished(EventLine.turnEnd(agent: "codex", turn: 7, thread: api, outcome: "done", lengthMs: 14 * 60_000,
                                                                 tools: 19), "saying it's done"),
                        ] + Self.stillFails.whole().lines.map { "    " + $0 } + [
                         reacted("Boop had a happy moment (big), playing a success."),
                         "    it took 14 min"],
                  event: ev(.turn, .end), facts: ["outcome": "done", "length": "very long", "length_ms": .int(14 * 60_000)], heart: happy),
            Scene(label: "may not speak (on a call)",
                  rows: ["[16:05] " + EventLine.said("ok boop, be good, i'm jumping on a call")!],
                  event: ev(.said, nil, "typed", ["words": "ok boop, be good, i'm jumping on a call"]), heart: calm, maySpeak: false),
            Scene(label: "sign only: a check passes again",
                  rows: ["[16:40] " + EventLine.check(agent: "codex", topic: "tests", thread: api, failed: true, inARow: 3),
                         "[16:52] " + EventLine.check(agent: "codex", topic: "tests", thread: api, failed: false),
                         reacted("Boop had a pleased moment (medium).")],
                  event: ev(.tool, .end), facts: ["topic": "tests", "result": "passed", "failed_before": 3], heart: happy, aloud: false),
        ])
        let b = Session(id: "B", today: "Tuesday 2026-12-22", notes: notes, lately: Array(lately.suffix(2)) + [
            "Monday: here 09:12 to 17:30, 22 turns, 3 failed, on landing (14 turns), api (8 turns), api kept failing (3 times), touched the pet 4 times",
        ], moods: ["Monday: happy, cross from 15:02", "Sunday: calm, cross from 22:10, calm from 23:00"], scenes: [
            Scene(label: "first hello, cross at the person",
                  rows: ["[08:58] " + EventLine.back(ms: 15 * 3_600_000),
                         "    " + EventLine.dreamed(about: "Monday", sentence: "22 turns; you called Boop useless and never said sorry"),
                         reacted("Boop had a grumpy moment (medium).")],
                  event: ev(.presence, .end), facts: [TranscriptView.firstTodayFact: true, "away_ms": .int(15 * 3_600_000)],
                  heart: heart("cross", level: 2, [.cross: 0.7, .sad: 0.4])),
            Scene(label: "pokes on end while cross",
                  rows: ["[09:05] " + EventLine.poke(inARow: 4, name: name),
                         reacted("Boop had an angry moment (medium).")],
                  event: ev(.poke), facts: ["in_a_row": 4], heart: heart("cross", level: 2, [.cross: 0.8])),
        ])
        let c = Session(id: "C", today: "Thursday 2026-12-24", notes: notes, lately: lately, moods: ["Sunday: calm, lonely from 23:50"], scenes: [
            Scene(label: "first hello, lonely after 3 days",
                  rows: ["[10:15] " + EventLine.back(ms: 3 * 86_400_000 + 10 * 3_600_000),
                         reacted("Boop had an excited moment (big), waving.")],
                  event: ev(.presence, .end), facts: [TranscriptView.firstTodayFact: true, "away_ms": .int(3 * 86_400_000 + 10 * 3_600_000)],
                  heart: heart("lonely", [.lonely: 0.8, .sad: 0.4, .company: 0.6])),
            Scene(label: "quiet musing, lonely, sign only",
                  rows: ["[10:40] " + EventLine.idle(minutes: 20)],
                  event: ev(.checkIn, nil, "idle"), heart: heart("lonely", [.lonely: 0.6, .company: 0.5]), aloud: false),
        ])
        // The short run: eight everyday moments, to compare the souls.
        func cheer(_ at: String, turn: Int, thread: String, minutes: Int64, asked: String) -> Scene {
            Scene(label: "a medium cheer on \(thread)",
                  rows: ["[\(at)] " + EventLine.turnEnd(agent: "claude", turn: turn, thread: thread, outcome: "done", lengthMs: minutes * 60_000, tools: 6),
                         "    the person asked claude for this: \(asked)",
                         reacted("Boop had a happy moment (medium), playing a success."), "    it took \(minutes) min"],
                  event: ev(.turn, .end), facts: ["outcome": "done", "length": "long", "length_ms": .int(minutes * 60_000), "tools": 6],
                  heart: happy, routine: false)
        }
        func asked(_ at: String, _ words: String, fact: String? = nil) -> Scene {
            Scene(label: "you say: \(words)",
                  rows: ["[\(at)] " + (EventLine.said(words, to: name) ?? ""), reacted("Boop had a curious moment (medium).")],
                  event: ev(.said, nil, "typed", ["words": .string(words)]), heart: calm,
                  moment: fact.map { "the person just said this to \(name). " + WriterAnswer.pet + ". " + WriterAnswer.status($0) })
        }
        let d = Session(id: "D", today: "Tuesday 2026-12-22", notes: notes, lately: lately, moods: [], scenes: [
            cheer("10:02", turn: 3, thread: "landing", minutes: 3, asked: "make the hero image load faster"),
            cheer("10:09", turn: 2, thread: "docs-site", minutes: 2, asked: "fix the broken links in the footer"),
            cheer("10:15", turn: 4, thread: "landing", minutes: 4, asked: "add a signup form under the hero"),
            Scene(label: "a 3rd failure in a row",
                  rows: ["[10:21] " + EventLine.turnEnd(agent: "codex", turn: 6, thread: "api", outcome: "failed", lengthMs: 3 * 60_000, tools: 9, failedChecks: 1)]
                      + webhook.whole().lines.map { "    " + $0 } + [reacted("Boop had a grumpy moment (big), playing a failure."),
                                          "    it took 3 min, and it is failure 3 in a row on this thread"],
                  event: ev(.turn, .end), facts: ["outcome": "failed", "length": "long", "length_ms": .int(3 * 60_000), "tools": 9,
                                                  TranscriptView.failsInARowFact: 3], heart: heart("cross", [.cross: 0.5])),
            asked("10:25", "what are you working on right now", fact: "2 working, 1 idle"),
            asked("10:28", "can you write me a cover letter for a design job"),
            asked("10:30", "what's the capital of australia"),
            Scene(label: "a poke", rows: ["[10:33] " + EventLine.poke(inARow: 1, name: name), reacted("Boop had a surprised moment (small).")],
                  event: ev(.poke), facts: ["in_a_row": 1], heart: calm, routine: false),
        ])
        // What people ask it in the first minutes (a fresh tester's words).
        let working = EventLine.turnStart(agent: "claude", turn: 2, thread: "landing"), done = EventLine.turnStart(agent: "codex", turn: 5, thread: "api")
        var questions = [asked("10:02", "who can see what I say?"), asked("10:04", "how do I make you quiet?"), asked("10:06", "what's your name?"),
                         asked("10:08", "what can you do?"), asked("10:12", "how many agents are running?", fact: "claude is on landing, codex is on api"),
                         asked("10:14", "does anyone else hear me?"), asked("10:16", "can you approve things for me?"), asked("10:18", "tell me a joke")]
        questions[0].rows = ["[10:00] " + working, "[10:01] " + done] + questions[0].rows
        let e = Session(id: "E", today: "Tuesday 2026-12-22", notes: [], lately: [], moods: [], scenes: questions)
        // Each mood's words at the same two moments, to tell the moods and
        // the souls apart: a win, and a poke.
        let feels: [(String, Int, [Feelings.Feeling: Double])] = [
            ("calm", 1, [:]), ("happy", 1, [.happy: 0.6]), ("focused", 1, [:]), ("proud", 1, [.happy: 0.8]),
            ("cross", 2, [.cross: 0.8]), ("sad", 2, [.sad: 0.7]), ("lonely", 1, [.lonely: 0.7, .company: 0.6]),
        ]
        let threads = ["landing", "docs-site", "api", "signup", "search", "billing", "settings"]
        let jobs = ["make the hero image load faster", "fix the broken links in the footer", "retry the webhook when it times out",
                    "add a signup form under the hero", "sort the search results by date", "round the invoice totals", "add a dark mode switch"]
        let f = Session(id: "F", today: "Tuesday 2026-12-22", notes: [], lately: [], moods: [], scenes: feels.enumerated().flatMap { i, mood in
            let feeling = heart(mood.0, level: mood.1, mood.2)
            // The job moves on with the soul, so it gives no mood away.
            let job = (i + turn) % jobs.count
            var win = cheer("1\(i):05", turn: 3 + i, thread: threads[job], minutes: Int64(4 + i), asked: jobs[job])
            win.label = "\(mood.0) win"
            win.heart = feeling
            return [win, Scene(label: "\(mood.0) poke", rows: ["[1\(i):30] " + EventLine.poke(inARow: 1, name: name)],
                               event: ev(.poke), facts: ["in_a_row": 1], heart: feeling, routine: false)]
        })
        // A holiday's first hello and a poke in each mood: only a bright one
        // may wish you one (`writer/instructions.md`).
        let g = Session(id: "G", today: "Friday 2026-12-25", notes: [], lately: [], moods: [], scenes: feels.filter { $0.0 != "focused" && $0.0 != "proud" }
            .enumerated().flatMap { i, mood in
                let feeling = heart(mood.0, level: mood.1, mood.2)
                return [Scene(label: "holiday hello, \(mood.0)", rows: ["[0\(i + 5):10] " + EventLine.back(ms: 14 * 3_600_000)], event: ev(.presence, .end),
                              facts: [TranscriptView.firstTodayFact: true, "away_ms": .int(14 * 3_600_000)], heart: feeling),
                        Scene(label: "holiday poke, \(mood.0)", rows: ["[0\(i + 5):30] " + EventLine.poke(inARow: 1, name: name)],
                              event: ev(.poke), facts: ["in_a_row": 1], heart: feeling, routine: false)]
            })
        return [a, b, c, d, e, f, g]
    }

    func testLineWriterScenes() async throws {
        let env = ProcessInfo.processInfo.environment
        // `BOOP_MIND_DRY=1` prints the wakes and asks nothing.
        let dry = env["BOOP_MIND_DRY"] != nil
        let live = env["BOOP_MIND_LIVE"].flatMap(WriterTool.init(rawValue:))
        guard let tool = live ?? (dry ? .claude : nil) else { return }
        // `BOOP_MIND_SCENES=calm,happy`: only the scenes whose label has one of these.
        let moments = env["BOOP_MIND_SCENES"]?.split(separator: ",").map(String.init)
        let only = env["BOOP_MIND_SESSIONS"].map { Set($0.split(separator: ",").map(String.init)) }
        let steering = try Steering(directory: CharacterPack.active.directory.appendingPathComponent("steering"))
        let text = try XCTUnwrap(steering.files["writer/instructions"])
        // The soul asked for; with none, the pack's own, and dry, every soul in turn.
        let wanted = env["BOOP_MIND_SOUL"]
        if let wanted { XCTAssertEqual(steering.soul(wanted).id, wanted, "the pack has no soul \(wanted)") }
        let souls = wanted.map { [steering.soul($0)] } ?? (dry ? steering.souls : [steering.soul(nil)])
        var asked = 0
        for soul in souls {
            print("\n######## SOUL \(soul.name)")
            for s in Self.sessions(turn: steering.souls.firstIndex { $0.id == soul.id } ?? 0) where only?.contains(s.id) ?? true {
                let system = WriterAnswer.instructions(text, name: Self.name, voice: soul.voice, examples: soul.examples)
                let folder = FileManager.default.temporaryDirectory.appendingPathComponent("boop-mind-scenes-\(UUID().uuidString)")
                defer { try? FileManager.default.removeItem(at: folder) }
                print("\n######## SESSION \(s.id) (\(s.today))")
                // Dry: the instructions' top, who Boop is in this soul.
                if dry { print(system.components(separatedBy: "\n").prefix { $0 != "HOW THIS WORKS" }.joined(separator: "\n") + "\n[...]") }
                let session = dry ? nil : try XCTUnwrap(tool.session(seed: system, folder: folder))
                defer { session?.close() }
                let writer = LineWriterTests.writer { _ in session }
                var read = Page.Read()
                for (i, scene) in s.scenes.enumerated() where moments?.contains { scene.label.contains($0) } ?? true {
                    let voiced = scene.routine.map { (moment: WriterAnswer.voiced(scene.event, facts: scene.facts, name: Self.name, routine: $0), words: false) }
                    let given = scene.moment.map { (moment: $0, words: scene.event.type == .said) }
                    let woken = try XCTUnwrap(given ?? WriterAnswer.moment(scene.event, facts: scene.facts, name: Self.name) ?? voiced, "\(scene.label) wakes nothing")
                    let kind = Self.kinds.first { scene.label.contains($0.label) }.map { ($0.purpose, $0.length) }
                    let wish = WriterAnswer.wish(woken.moment, kind: kind, words: woken.words, maySpeak: scene.maySpeak, aloud: scene.aloud)
                    let page = Self.page(scene, seq: i + 1, of: s, soul: soul, steering: steering, wish: wish)
                    print("\n==== \(s.id)\(i + 1) \(scene.label)\n\(page.text(for: .writer, after: &read))")
                    guard session != nil else { continue }
                    let started = Date()
                    asked += 1
                    do {
                        let answer = try await writer.write(Prompt(system: system, page: page))
                        print("---- ANSWER: [\(Int(Date().timeIntervalSince(started) * 1000)) ms]\n\(answer)")
                        let reply = WriterAnswer.parse(answer)
                        print("---- PARSED: say=\(reply?.say ?? "-") | sign=\(reply?.sign ?? "-") | face=\(reply?.face ?? "-") | heard=\(reply?.heard?.rawValue ?? "-") | at=\(reply?.at?.rawValue ?? "-") | note=\(reply?.note ?? "-")")
                        if reply == nil { print("---- NOT PARSED") }
                    } catch {
                        print("FAILED: \(error)")
                        if let error = error as? WriterError, [.signedOut, .limit, .tooOld].contains(error) { print("STOP: \(error)"); return }
                    }
                }
            }
        }
        print("\nrequests: \(asked)")
    }
}
