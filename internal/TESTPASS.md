# Boop: the test pass

Updated 2026-12-21. The passes an agent runs, again and again, to find
what broke: every feature on the simulator, the board and the Mac app.
[VERIFICATION.md](VERIFICATION.md) says how each tool and level works;
this file says only what to run, in what order, and what a pass looks
like. A case names the test, scenario or code that owns the rule. Read the
rule there: this file never repeats it, and where they differ, the code
is right and this file needs the fix.

**When to run it.** The full run, every pass, is the nightly: it takes
hours, holds the board, and runs only when the owner asks for a test
pass, or on a schedule the owner set. Never start it while making a
change. A change or a pull request runs
[VERIFICATION.md](VERIFICATION.md) §1's loop, and from this file at most
the few cases that touch what changed (§5), by hand, with no loop.

**Keeping it current.** This file changes with the product, at a
feature's end, in the feature's docs commit ([CLAUDE.md](../CLAUDE.md),
Docs): a new feature adds its cases to the pass it belongs in, or a new
pass; a changed one has its cases fixed; a removed one takes its cases
with it. A case names where the rule lives, so most changes to a rule
need no edit here. A runner that finds a case out of date fixes nothing
mid-run: it leaves a crumb (§3).

## 1. Rules for the runner

The rules in [CLAUDE.md](../CLAUDE.md) hold ("Never do these",
"Environment notes"). The ones a test pass breaks most easily:

- **No Bluetooth.** Never `make dev`, never `open` an everyday `Boop.app`.
  Every rig below is USB or the simulator.
- **Never the everyday state.** Every app run takes a `--state-dir` under
  `/tmp`, short enough for a socket's path. Never write to `~/.claude`,
  `~/.codex` or `~/Library/Application Support/Boop`.
- **The board is shared.** Run `internal/tools/boopctl board` first. Wrap
  a flash or any run of several steps in `boopctl board hold -- CMD`. If
  the board stays held, skip the board passes, record them `BLOCKED` and
  go on.
- **Nothing here costs** but I15, the writer's live test, which spends a
  few small requests on the owner's plan: only when asked. Never look for
  a key.
- **No webcam** and no publishing, tagging or pushing. Those are the
  owner's.
- **Don't fix while you test.** Record the failure and go on, unless the
  owner asked for fixes in the same run.

## 2. Set up a run

```sh
git submodule update --init
make -C internal build
firmware/tools/pio.sh run -e native                       # the simulator's board, a few seconds when it's fresh
export TP=/tmp/boop-tp && rm -rf $TP && mkdir -p $TP
export TP_OUT=$HOME/.boop-testpass/$(date +%F)-$(git rev-parse --short HEAD) && mkdir -p $TP_OUT
```

Build both first, every run. A stale `.build/debug/Boop` fails in odd
ways (a demo "not in the pack"), and a stale simulator has no voice
(`ping` says `"card": "no pack"`).

### Rig S: the simulator's board, with the real app

No board, no Emscripten. The native simulator is a board on a serial
port, a bridge shares it, and the headless app drives it, as
`simulator/tools/demos.py`'s `record_one` does.

```sh
BOOP_SIM_PORT=$TP/port firmware/.pio/build/native/program --live &
.build/debug/linkkit-bridge --port $TP/port --socket $TP/usb.sock &
export BOOP_BRIDGE=$TP/usb.sock
internal/tools/boopctl ping                               # "fw": "sim", "card": "ok", and a "voice" id
```

### Rig B: the board

```sh
ls /dev/cu.usbmodem*                                      # phones show up here too
export BOOP_PORT=/dev/cu.usbmodemNNNN                     # the one `boopctl --port … ping` answers as "board": "amoled206"
internal/tools/boopctl board hold -- .build/debug/linkkit-bridge --port $BOOP_PORT --socket $TP/usb.sock &
export BOOP_BRIDGE=$TP/usb.sock
```

`boopctl run`, `perf`, `latency`, `soak`, `e2e`, `takes`, `card` and
`factory` open the port themselves: stop the bridge and unset
`BOOP_BRIDGE` before them.

### The app on a rig

```sh
.build/debug/Boop --headless --state-dir $TP/state --link usb:$TP/usb.sock --socket $TP/boop.sock \
  --brain rules --no-open --debug --demo pack:NAME        # one scripted stretch, then it exits
```

- `--demo pack:NAME` plays `characters/boop/demo/NAME.jsonl`; `--demo FILE`
  plays a script of your own. The step language is
  [characters/DEMOS.md](../characters/DEMOS.md): several sessions
  (`"session"`), helpers, asks' answers, touches, talk, waits. Write a
  short script in `$TP` when no pack demo fits a case, and never commit it.
- Without `--demo` the app stays up. Send it `{"dev":…}` lines
  (`Boop --help` lists them) with
  `printf '%s\n' '{"dev":"tap"}' | nc -U $TP/boop.sock`.
- A demo with no `--brain` asks no brain: the script's `brain` steps
  answer. `--brain rules` is the product: the rules answer, and the
  script's `brain` steps pass by (`demo: the brain answers…` in `boop.log`).

### Looking

| To see | Use |
| --- | --- |
| What the board thinks it shows | `internal/tools/boopctl state` (`dbg.state`: `base`, `mood`, `act`, `attn`, `invite`, `audio`) |
| The pixels | `internal/tools/boopctl shot`, then open the PNG it names |
| Every event, pass and line sent to the board | `$TP/state/debug.jsonl` (`DebugLog.swift` says each kind of line) |
| Which brain a pass had | A `pass` line's `brain`, `questions` and `answers` in `debug.jsonl`: `rules` |
| How an invite ended | The `event` line of `"kind":"invite"` in `debug.jsonl`: `answered`, `missed`, `late` or `cut` |
| What Boop did, by the hour | `internal/tools/boopctl day --state-dir $TP/state` |
| What was kept | `$TP/state/transcript/`, `MEMORY.md`, `memory/<day>.md`, `MOOD.md`, `daily-counts.jsonl`; `Boop --counts --state-dir $TP/state` |

Open every picture a case names. A green command with a wrong picture is
a failure.

## 3. Writing down what happened

Results stay out of git ([VERIFICATION.md](VERIFICATION.md) §7). Each run
appends to `$TP_OUT/results.md`, one line a case, and keeps its pictures
and logs beside it:

```
| A3 | PASS | | |
| F4 | FAIL | f4-state.json, f4.png | pet payoff played no purr; `invite.stage` stayed `pose` after the stroke |
| C2 | BLOCKED | | board held by boop-speech for 20 min |
| I14b | Free: `BOOP_TEST_FILTER=Asides internal/app/tools/run-tests.sh`, then `SentenceRotation`, `Sentences`, `Skit` | Green: a routine moment (a win that was not very long or hard-won, a first or second failed check, a first or second failed turn in a row on its thread, a short back that isn't the day's first) says its sentence when no routine moment spoke in the last 30 minutes and the day's speech hasn't faded; else it shows its text, a win says one word and a back moves in silence; a very long or hard-won win, a third failure (of a check, or of a thread's turns: `testAFinishSaysItsFailuresInARow`, with the writer off too) and a fix always speak; with no voice, a third failed turn shows a row that names the work, counts and says to look (`testAThirdFailedTurnSaysToLook`) | `Asides.routine`, `Asides.routineSays` |
| I14c | The owner's ears, Lively with a speech key saved: sit down for the first time in the day; let a turn of 10 minutes or more finish; let an agent fail three turns in a row on one thread; leave it idle for 15 minutes | A hello out loud each morning; a line that names the work and its minutes; a snarky line that names the agent and says to take a look; now and then a musing, some about nothing. A normal turn that finishes and one failure get mostly silence: at most a few words from the writer, once in 30 minutes, and no recorded line (one voice). A long line is said whole, and the sign shows a short form | `WriterAnswer.moment`, `writer/instructions.md` |
| I15 | SKIP | | spends the owner's plan, not asked |
```

- `PASS`, `FAIL` (the product is wrong), `BLOCKED` (the rig could not
  run it) or `SKIP` (the case says when it may be skipped). Nothing else.
- A `FAIL` says what was wanted, what came, and the command that shows
  it again. Copy the evidence into `$TP_OUT` first: `/tmp` is cleared.
- Start `results.md` with the commit, the date, the rigs used, the
  firmware `sha` from `boopctl ping` and whether a key was set.
- A case that fails twice the same way is one `FAIL`. One that fails
  once and passes twice more is a `FAIL` marked `flaky`, with a crumb.

**Frictions are not results.** A command in this file that no longer
runs as written, a tool that needed a workaround, a flaky step, a missing
tool: leave a breadcrumb at once and go on, by the rules in
`~/.claude/BREADCRUMBS.md` (`crumb.py add -C internal/TESTPASS.md --kind …`).
Never read or edit `.breadcrumbs/`. A wrong product behaviour is a
`FAIL`, never a crumb.

**The report** at the end of a run, to the owner: how many passed,
failed, blocked and skipped; each `FAIL` in one line; the crumbs left;
and where `$TP_OUT` is.

## 4. The passes

Run them in order. A1 to A3 are the gate: if one fails, report and stop,
since the rest would test a broken build. "Owns it" is where the rule lives.

### A. The free checks (no board, no key, about 15 min)

| # | Run | Pass when |
| --- | --- | --- |
| A1 | `make -C internal check` | Exit 0: Swift, firmware, tools, the simulator's goldens, the mirror |
| A2 | `make -C internal boards` | The AMOLED's firmware builds, as CI builds it |
| A3 | `.build/debug/boopdev eval --scripted` | Every scenario passes with the expect brain |
| A5 | `.build/debug/boopdev check` | No problem in the pack; read the notes |
| A6 | `(cd internal/world && npm ci && npm run typecheck && npm test)` | Green |
| A7 | `make -C internal sim-test` | Green (needs Emscripten and Node; `SKIP` without) |
| A8 | `/usr/bin/python3 simulator/tools/demos.py check` | Lists stale recordings: a note, never a failure |
| A9 | `internal/skills/doctor/doctor.sh --headless` | Checks 1 to 3 pass |

### B. The simulator's pictures (L1, no board)

`make -C internal sim` already compared the pinned shots in A1. This pass
is the looking, which nothing automates
([VERIFICATION.md](VERIFICATION.md) L1, step 2). The pictures are in
`/tmp/boop-sim/<checkout>/gel/<scenario>/`; the scenarios are
`characters/boop/tests/scenarios-gel/`, each with a comment that says what
its shots should show, and
[screen-guide.md](../documentation/design/screen-guide.md) has the screen's
rules.

| # | Open the shots of | Check |
| --- | --- | --- |
| B1 | `states`, `moods`, `transitions`, `layers`, `energy`, `colors`, `body` | Each look is the one its file names; nothing clipped; the oval holds |
| B2 | `acts`, `activities`, `stream`, `lane`, `sign`, `reasons`, `pictures`, `monitor` | Work's words and signs sit in their areas and can be read |
| B3 | `one-ui`, `agents`, `drawer`, `switch`, `done`, `notice`, `knock` | Pass G's pictures: the top line, the row, the list, who needs you |
| B4 | `chat`, `chat-question`, `chat-long`, `chat-to-work`, `chat-finish` | Pass H's pictures: off the desk in chat, at the desk in work |
| B5 | `invite-answered`, `invite-missed`, `invite-late`, `invite-cut`, `missed-high-five`, `behind-a-finish`, `nose`, `pick-me-up`, `grumpy`, `back`, `spin`, `hand`, `occasions` | Pass F's pictures: each pose, payoff, miss and held invite |
| B6 | `finish`, `fix`, `flop`, `comedy`, `xp`, `show`, `cards`, `replies`, `v1` | The finishes by size, "+XP" on a result, a card, a reply |
| B7 | `gestures`, `swipes`, `tilt`, `gaze`, `along`, `with-you`, `alone`, `pastimes`, `meme-*` | Touch, motion and you-at-the-Mac looks |
| B8 | `internal/tools/boopctl mirror --all` | The Mac's mirror, and the board on the screen as the app ships it, each draw every shot as the simulator does |

### C. The board alone (L2, Rig B without the bridge)

[VERIFICATION.md](VERIFICATION.md) L2 has each step's budget.

| # | Run | Pass when |
| --- | --- | --- |
| C1 | `internal/tools/boopctl board hold -- make flash`, then `boopctl ping` | `sha` is the commit under test, `ble` is not `conn`, `reset` is no trouble (`BoopDevice.troubledResets`), `card` and `voice` as pass I wants |
| C2 | `internal/tools/boopctl run` | Every `expect` passes, every shot is the simulator's, pixel for pixel, and its hello says it can do what the simulator's says (`hello_differs`) |
| C3 | `internal/tools/boopctl perf --motion` | Inside L2 step 3's numbers |
| C4 | `internal/tools/boopctl latency` | Inside `LATENCY_BUDGETS`, none lost |
| C5 | `internal/tools/boopctl factory --auto` | Pass on every line a machine can check |
| C6 | `internal/tools/boopctl soak --vol 1` (20 min; once a loop at most) | L2 step 5's ending: no reset, heap steady, the plain face back |
| C7 | On the profiling build, only after a change to drawing: L2 step 4's `perf --scenes` and `--plays`, then `make flash` again | Inside its budgets; the everyday build is back on the board |

### D. The pipeline (L4)

| # | Run | Pass when |
| --- | --- | --- |
| D1 | `make -C internal e2e` on the board | Every checkpoint; p95 hook to board under `LATENCY_P95_MS`; no `PRIVATE_` marker leaked |
| D2 | Rig S, then each pack demo: `for n in $(ls characters/boop/demo/*.jsonl); do … --brain rules --demo pack:$(basename $n .jsonl); done`, a fresh `--state-dir` each | Exit 0 each; `boop.log` has no Moment skipped as a name the board doesn't play; a demo that ends with Moments still waiting on the board leaves none to play for the next: they end `skipped (new_host)` at its hello |
| D3 | `internal/tools/boopctl soak --pipeline --minutes 10 --vol 1` on the board | No reset, nothing left on screen, no checkpoint miss |
| D4 | `internal/tools/world_e2e.py http://localhost:8787`, with `npm run dev` in `internal/world/` | Two Boops join, see and boop each other; stopped, each leaves by the server's own delete, and both are gone from the world (`world e2e: PASS`) |
| D5 | Rig S, the app up with no demo; send `{"dev":"presence",…}` lock, unlock, sleep and idle lines, and `{"dev":"along",…}` lines | The Moments `MomentRule` gives a lock and an unlock; with an agent open and Boop dozed off (night, 10 min of rest), the unlock wakes it (`base` idle at once), as coming back, a touch or your words do, and it dozes again after the same quiet; your hands reach the board as tags only (`Hands`, `Along`); nothing of them in `transcript/` (`CoreRulesTests.testYouShowingUpWakesItWithSessionsOpen`) |
| D6 | `BOOP_TEST_FILTER=BoardMessage internal/app/tools/run-tests.sh`, then `firmware/tools/pio.sh test -e native -f test_device` | Green: the Mac writes, and the board reads, every line of `internal/app/Tests/examples/board-messages.jsonl` | `BoardMoment`, `Device::parse` |

### E. The brain

The rules are the whole brain. The writer only adds a line and a reading
(pass I).

| # | Do | Pass when | Owns it |
| --- | --- | --- | --- |
| E1 | Rig S, `--brain rules`, the demos `demo`, `finishes`, `the-cuss`, `there-there`, `high-five`, `lonely`, `talk-back` | Every one plays whole: moods change, finishes cheer by size, failures sulk, invites ask and pay off where the rules ask (none mid-turn: `high-five`'s fix asks nothing, F1), asks ask, words get a reply; in `high-five` a failed check's sign goes as the tests pass, never under "tests passed", and the fix's sign and XP follow at once. No request left the Mac | `RulesDecision`, `RulesDecisionTests`, `MoodRulesTests` |
| E3 | `.build/debug/boopdev eval`: every scenario, answered by the rules, free | Exit 0. Each failing scenario is one `FAIL`, with its "wanted … got …" line | `RulesDecision`, [EVALS.md](EVALS.md) §2 |
| E4 | `.build/debug/Boop --snapshots $TP/snap`; open `settings-*`, `lively-*` and `more-*` | Nothing says Boop is lesser in Standard, which offers "Make <name> lively" and shows no soul. The Live voice key is on More, only in Lively, and there is no other key | `Tier`, `Snapshots.swift` |
| E5 | `BOOP_TEST_FILTER=RulesDecision make -C internal test`, then `Harness`, `Runtime` | Green | `RulesDecisionTests` |
| E10 | `BOOP_TEST_FILTER=FeelingsTests make -C internal test` | Green: each thing that happens moves its feeling, a good mood cushions, making up takes as much as the upset, a plain moment asks what the table asked, and no feeling means no whim | `FeelingsTests` |
| E11 | Rig S or Rig B, `--brain rules`: start a turn through `agent-hook`, then `{"dev":"advance","ms":20000}` on the socket until 30 minutes have passed | `debug.jsonl` has a `did` with a `whim` at a working check-in, at most one in 15 minutes; the board was sent a `do` with that whim's clip and the mood's face, and it ended `done`. A picture taken within a second shows the clip at the desk | `Whims`, `MomentOutput.ruled` |
| E12 | E11's run in the day (advance the clock to mid-morning first), then end the turn and advance an hour and a half in 30 s steps | A whim at an idle check-in, none while Boop dozes, none within a minute of another Moment | `Whims`, `Runtime+Buddies` |
| E13 | `.build/debug/boopdev feel DIR` on a copy of a state directory's `transcript/` | It prints the map's mood beside the feelings' own, the ask the feelings would pick at each decision point (none while busy), and the whims, and writes nothing to DIR | `Feel` |
| E14 | `BOOP_TEST_FILTER=FeelingsTests make -C internal test`, `BOOP_TEST_FILTER=InviteTests make -C internal test`, then `.build/debug/boopdev feel DIR` | Green: a small win only shows, a good one offers, a big one asks, and not twice in an hour or past 4 a day, and within 20 minutes of an offer or an ask it only shows; an offer has no word, waits 3 s, and going by it counts for nothing. The replay prints `show`, `offer` or `ask` at each decision point | `Feelings.askStep`, `InviteLedger.asking` |
| E15 | Rig S or Rig B: lock and unlock the Mac (or `PresenceDetector` events on the socket) a few times, some over 5 minutes apart; `internal/tools/boopctl sim` on a scenario with `dbg.clip` for `greet-wave`, `greet-big`, `bye-wave`, `bye-sleepy` | The `do` lines' `reply` or `clip` is one of the greeting's ways and never the same twice running; in the shots a side stretches out for `greet-wave`, `greet-big` spins, `bye-wave` slides to the edge, and `bye-sleepy` yawns and sinks; no hands | `MomentRule.Greeting`, `characters/boop/rig/clips/` |
| E16 | `BOOP_TEST_FILTER=testALowMoodNeverCheersAtAnyMoment make -C internal test`, then `Fit`, `NearestRecording`; Rig S, `--brain rules`: make Boop sad ("I had a rough day"), then a routine win, a long win, a poke, "thank you", a quick answer to a waiting agent, your back | Green. While cross, sad or lonely no take cheers ("Ta-da", "Hooray", "Victory", "Love you too"), no face is happy or excited; a win is pleased or proud with a glum line or none; a hush leaves the mood alone; a sorry holds up no thanks sign; your back gets a slight hello, never "Well, look at you!", and while Boop misses you a lonely face, after days away too (never excited). Making up (the mood leaving its upset) is the one exception | `Fit`, `RulesDecision.colour`, `Asides.pool`'s `glum`, `NearestRecording` |
| E17 | Free: `BOOP_TEST_FILTER=Speaking internal/app/tools/run-tests.sh`, then `.build/debug/boopdev speak DIR` on a copy of a state directory's `transcript/` | Green: what is important always gets words, what is never worth them stays quiet, talk fades as Boop talks itself out, all talk shares one budget, a touch gets a reflex now and then, the same day answers the same. The replay prints the moments that could get words, how often the head answers as the rules, and the most sentences either says in an hour, and writes nothing to DIR | `Feelings.Speaking`, `SpeakingTests`, `SpeakingShadow` |
| E18 | `BOOP_TEST_FILTER=MoodRules internal/app/tools/run-tests.sh`, then `RulesDecision`; Rig S, `--brain rules`: four pokes, then a fifth and a shake; rude words during a long turn; a proud Boop whose agent gives up; "are you mad at me?" while cross and while calm | Green. No face while cross is milder than the one it rests in, and none in a run of pokes or shakes is softer than the one before; shakes that keep coming make it cross; rude words move a focused Boop, a give-up a proud one; it answers about its mood as its mood is. The first poke is always friendly, a poke never says "Aua!", a failed check never calms a very cross Boop, and a big win takes a step off a sad one | `MoodRules`, `RulesDecision.faces`, `testRoughHandsWearThin`, `testAskedAboutItsMoodItTellsTheTruth` |
| E19 | Two sessions on Rig S: let a check of the one that is not in front fail, then pass; then the front one's | Boop's mood and face stay for the other agent's checks and move for the front one's; any agent's finish still counts | `Core.elsewhere`, `testAnotherAgentsCheckProvokesNothing` |
| E20 | Rig S: say "bye", then lock; the same at night; then a first unlock of the day with an agent already asking, answer it, and come back from a break | After a bye the lock gets one small wave, no second goodbye, and at night it naps. The request shows first; the day's hello comes the next time you show up, once | `saidBye`, `TranscriptView.hello`, `testALockAfterYourByeIsNoSecondGoodbye`, `testARequestKeepsTheDaysHelloForLater` |
| E23 | Rig S, Standard: say "wish me luck", "I got the job!", "I'm back", "brb", "this bug is so annoying", "you suck", "how old are you?"; then, with two agents and one just done, "did it work?" | "good luck!" or the like; a cheer such as "yay!!", never a thank-you; a hello; a goodbye; a comfort, not a hurt Boop; a hurt Boop; a shrug. No "huh?" at the first six. "Did it work?" gets the newest result, not a count | `RulesDecision.Words`, `testItReadsYourWords` |
| E22 | Rig S: be rude to Boop, then say "hello" and "thanks"; the same while calm | Low, its signs are the pack's `low` ones ("oh. hi."), never "hi hi!"; calm, the plain ones | `characters/boop/steering/sign-lines/replies.md`, `testALowMoodAnswersWithNoChirpySign` |
| E21 | `internal/tools/boopctl sim` with a `do` of `wake_up` in each mood, a frame every 100 ms | It sinks, stretches up tall with one big yawn, trembles, drops back and shakes itself awake; one mouth at a time | `characters/boop/rig/clips/wake_up.json` |
| E24 | Rig S, and the board or the Mac window: lock the Mac, let an agent finish a turn of five minutes, unlock, and let another finish | Locked, the finish shows with no voice; unlocked, it speaks | `MomentOutput.macLocked`, `testAFinishWithTheMacLockedIsShownNotSaid` |
| E25 | The calm and the focused face side by side, in the simulator at 1x | Calm has a small smile and focused a small round mouth; you can tell them apart across a desk | `characters/boop/design/slime-blob/expressions.json`, slimegen |
| E26 | `BOOP_TEST_FILTER=TranscriptRows internal/app/tools/run-tests.sh`, then `PageTemplate` | Green: each kind of row has a full example, and a misspelled or unknown field is named; a template with a field that does not exist fails; the decision's template cannot name the agent talk; the pages match `internal/app/Tests/examples/filled-pages/` | `TranscriptRows`, `PageFields`, `PageTemplate` |
| E27 | `BOOP_TEST_FILTER=DecisionTests internal/app/tools/run-tests.sh` | Green: each decision fills its own field of the Moment; another model's answers count, and the rules' stand where it is late, fails, leaves one out or picks what was not offered | `Decisions.all`, `PageBrain` |
| E28 | `BOOP_TEST_FILTER=JevTests internal/app/tools/run-tests.sh`: Jev as the decision model, with a made-up server; no key and no network | Green: the request asks for one version by name, with the page and the questions alone; nothing private is in it; an unsure, late or failed answer leaves the rules'; what is the rules' alone is never asked; a model that is down rests; and no launch has Jev | `JevDecision`, `PageBrain`, `Decision.floor`, `Decision.rulesOnly` |

### F. Asks, invites and payoffs

An ask is the **action** at a decision point: an invite, which is a pose,
one touch and a payoff (`Actions`, six of them).

| # | Do | Pass when | Owns it |
| --- | --- | --- | --- |
| F1 | Rig S, `--brain rules`: a prompt, work until the turn is long, then its `Stop`, with no other agent working | Where the feelings ask (`Feelings.askStep`), the palm comes up after the finish, the `do` carries the invite with its payoff's take (`say`), and the touch ends it `answered`; where they only show, the pass answers `react.action` `none` and no invite goes. A fix mid-turn never asks, as an agent still works (F8): demo `high-five` shows the fix's face with no palm, and its `accept` lands as a poke. The held invite and the late payoff are the scenarios `invite-missed` and `invite-late` (a headless demo's clock doesn't move the board's) | `InviteLedger`, `Feelings.askStep`, `Actions.busy`, `InviteTests.testAWinInvites`, firmware README "The invite" |
| F2 | Not scriptable whole: a demo can't force the ask (a `brain` step may not answer `react.action`, which the rules alone answer), and its `accept` lands only `palm`, `back` and `lean`. So: the tests, then the scenarios on the simulator; on Rig B or in the Mac window, earn each ask by hand where you can (`Actions.offered`'s table: the skit and the mood) and touch the pose | Green; the scenarios' shots show each pose, its touch and its payoff (`Skit.Invite`); `grumpy` shrugs the first stroke off. While sad, or cross at level 2 or more, a win holds up no palm (a pet or the grumpy back instead): the feelings weigh it out (`Feelings.noPlay`). Each action reached by hand plays its own pose, touch and payoff | `ActionsTests`, `FeelingsTests.testAnUpsetNeverPlays`, `InviteTests`, scenarios `nose`, `pick-me-up`, `grumpy`, `back` |
| F3 | A script that leaves three invites of one pose unanswered, then earns a fourth and fifth | Every second one is skipped (`thinAfter`); the label is back (`labelBackAfter`) | `InviteLedger` |
| F4 | A script with more wins in a Boop day than `InviteLedger.mostADay` | No invite past the day's count | `InviteLedger.mostADay` |
| F5 | Needs you, a hold-to-talk and a `now` reaction, each during a pose; a new turn starting during a pose, and during the finish its invite waits behind (demo `finishes`) | The invite ends `cut`, the ledger unchanged; at a new turn the palm goes and a Moment waiting behind it plays at once, and an invite still behind its finish ends `skipped`, `stale`: no palm or grin over the new turn's work, no old check's sign after the last "done" or under "tests passed" (one that waited past its failure's showing still goes as the tests pass), nothing `skipped (full)`; a finish that carries its own invite still plays it | scenario `invite-cut`, test_device `test_a_new_turn_ends_the_last_turns_invite`, `test_a_failures_sign_goes_when_the_check_passes` |
| F6 | Rig S: `--demo pack:the-cheer`, then at once `--demo pack:the-cuss` on a fresh state dir | An end the board sends of the former session's queued invite ends nothing of the new one: `boop.log` says `device: invite win missed, not the invite asked: dropped`, and the new invite ends by its own touch | `Reactions.isAsked`, `InviteTests.testThroughTheRuntime` |
| F8 | While an agent works: a script that would earn an ask mid-turn | No ask while you work | eval `191-no-ask-while-you-work` |
| F9 | Rig B, by hand or with the owner: answer one of each pose with a real finger | The glow is where the touch lands; the payoff is at once | L6 |
| F10 | A board that answers `hello` without the newer asks (older firmware), if one is at hand | Only the first three actions are offered (`Actions.newer`) | `ActionsTests` |
| F11 | Rig S: earn an ask, and lock the Mac before it comes; the same with the Mac left alone | No ask while the Mac is locked or you're away | `Inviting.here`, `InviteTests` |

### G. Several agents

| # | Do | Pass when | Owns it |
| --- | --- | --- | --- |
| G1 | Rig S, demos `work-stream`, `handoff`, `helpers` | Two lanes side by side; a parcel for each finished agent; a mini for each helper, gone as it returns | `WorkStreamTests`, `DrawerTests`, scenarios `agents`, `stream` |
| G1d | Rig S: an agent asks for your OK; hold a finger on the screen; pull the list up; then answer in the agent. Then a turn that ends with a result card, and pull the list up at once | Put off, the top line and the agent's row say "still waiting", never "resting"; answered, "working". After the turn both say "done", never "working". A helper reads "helper at work" and "helper back" | `WatchTests`, `test_gel` |
| G1b | Scenario `pictures`; on a rig with a real agent, ask Claude for two helpers at once, then for one | Two: a card with each helper's job, dots while it works, a tick when done, the work's name in the bar. One: no helpers card | `PicturesTests`, AgentHooks' `ProgramTests` |
| G1c | Scenarios `scene-*`; then a rig with a real agent: ask it a question with two ways to go, and for a page to open | Boop acts out each scene, its words whole, the headline and the next step clear of the props; the agent picks `your_pick`, then `ready`, whose tap opens the page. The app's window shows no card | `SceneTests`, `ShowBoardTests` |
| G2 | A script: three sessions, one idle a while, one asking, one just done; then `{"you":"press"}` three times, and again 10 s later | The press order of eval `92-button-hands-over`; `--no-open` logs where each would open | `WatchTests`, eval `92` |
| G3 | A script: two sessions ask at once | The top line names the oldest in its amber capsule; the other waits in the row, first, in its own capsule (`attn.more` counts it); allowing one brings the next to the front | `Core+Watch`, `WatchTests`, scenario `agents` |
| G4 | A script: a Claude session and a Codex one (`"agent":"codex"` header in a second script, run in turn on one state folder) | Each is named as itself, on the board and in `debug.jsonl` | `AdapterTests`, e2e fixtures `claude/`, `codex/` |
| G5 | A script with eight sessions, long project and thread names, then a show up (its picture arrived) and the drawer open | `state` stays under the protocol's size, a show's picture's `b` counted (`StateSnapshot.fitTheLine` drops names first, the show after the names and lanes' words, and at the last the work act, the to-do list and the other lanes' calls); no "not sent" in boop.log; the show's picture shows; the list scrolls; names cut, never broken mid-character | `StateSnapshot` (`maxSignBytes`, `maxThreadBytes`, `fits`), `CollisionTests`, `DrawerTests` (`testEveryLineFitsWithManyAgents`) |
| G6 | `.build/debug/Boop --snapshots $TP/snap`; open `overview-crowded-*`, `overview-needs-you*`, `overview-*bounded*` | The Overview holds many sessions at a bounded height; the needs-you card is on top | `Snapshots.swift`, `ViewTests` |
| G6b | Free: `BOOP_TEST_FILTER=OneMoment internal/app/tools/run-tests.sh`, then Rig S with Lively off and the volume at 0: a win in under half your usual time | Green. One `do` for the finish and no second one about it: its sign is the task's name with the XP, then "that was fast" or the like, then the palm. `boop.log` never says `moment: a second one about event` | `MomentOutput.run`, `Reactions.admits`, scenario `behind-a-finish` |
| G7 | Two sessions finish within a second | Both finishes play, in turn (`BoopDevice.finishTTL`); none skipped | scenario `behind-a-finish` |
| G8 | Run `internal/app/tools/check-clients.sh`. In the Claude app, press Stop on a permission prompt and again while Claude thinks; click a session, then a project's thread | Claude Code CLI, Claude Code Desktop, Codex CLI and Codex Desktop each resume, work, route to the right thread and stop. A raw Codex permission event never asks for help. Stop sends Boop back to idle at once. The session opens as itself, the project's thread in its project | `ClientCompatibilityTests`, `CodexAttentionTests`, `ReplayTests` |
| G9 | With Codex connected, start Boop with a local Codex Desktop chat active, and let a second one finish. Then remove Codex under Settings → Agents | Both show with no switch to find. Count each turn once. A native stop wins over late reads. No recovered turn produces a finish, approval, or reward. With Codex removed, none is read. | `CodexDesktopReaderTests`, `CodexDesktopDisplayTests` |
| G10 | Make a temporary `$TP/cjk.jsonl` from the top line, row, list, finish, sign and card steps in B2–B3 and `cards.jsonl`. Use titles `登录测试`, `日本語のバグ` and `배송 확인`, the sign `A中あ한ｶ!`, and a long Chinese headline with Korean detail. Leave shots unpinned, update matching expectations and run `internal/tools/boopctl sim "$TP/cjk.jsonl"`. | Open the shots. The names are legible. The sign spans nine Latin columns. Wide letters do not overlap their neighbours. Both card lines end on whole characters, with `..` inside the limit when cut. | `CJKDisplayTests`, `PromptTests`, `DeviceLinkTests`, `test_face` |
| G11 | Rig S, scenario `one-ui`, then a script with one agent through these states: working with a to-do, asking for an OK, a question, a plan, a finish done with XP, a failed one, a chat reply, resting; then with a held picture up | The top line names the front agent with its lane dot and says, in order: the work's term and " · 3/7", "needs your OK" / "has a question" / "has a plan" in amber in a dark amber capsule, while a finish plays, no top line (its sign alone says the mark, the name and the XP, or its aside does, with the XP, only where the bubble did not say that sentence, or at volume 0 (`AsidesTests.testAFinishSaysItsAsideOnce`): never "done" over "The tests: Done at last.", nor a falling "done" with it), and none under a finish's trophy; another agent's finish never puts "done" on the front agent's line; then "done" in green, "failed" in clay, "replied", each for 2 minutes after its turn ended, a long turn's and one with an aside too, then "resting". Over the picture it sits on a near-black capsule. It stays inside the panel's corners; state words are never cut, and beside a long work term the name keeps about 14 columns and the term is cut with "…", the to-do list whole after it ("checkout-servi… running… · 3/7"). After a check's "tests passed" (or "push passed") it never says the check's call again ("running the tests", "deploying"), not even for a second: "thinking" as the result goes, the next call's words, and a long call's age only while that call runs ("tests · 4 min", never "running the · 4 min") | `test_strip`, `test_gel`, `test_behaviour` (`test_a_finishs_own_low_sign_stands_in_for_its_name`), `AsidesTests.testAWinsAsideIsItsFinishsSign`, `WatchTests` (`testTheFrontAgentSaysHowItsTurnEnded`), `WorkStreamTests` (`testAnActsEndEndsItsCall`, `testAChecksCallIsOverWithItsResult`, `testALongCallsAgeKeepsItsWords`), scenarios `one-ui`, `agents` |
| G12 | A script with 1, 2, 3, 6 and 20 sessions, two of them asking; on the 20, tap "+N" and scroll the list to its end | One agent: no row. Two or more: no title over the row; every agent sent is in the row, the front one too, its name white over a short bar in its lane's colour; the askers come first, each in its capsule, then the rest in the order sent; when the row does not fit, plain items go from the end, never the front one or an asker; still too wide, the capsules go short (no ask words) and then a plain front one goes, then the short capsules' names are cut further (two long names, e.g. "two-askers-docs" and "two-askers", which then read "tw…ocs" and "tw…ers", never the same words), all before an asker does; plain items dim, idle ones dimmer; names use all 9 columns and end in "…"; "+N" counts every agent left out, in amber when one it hides asks; the parts stand an equal gap apart, wider (up to 40 px) when there are few; each finger box is at least 87 px; the capsule's rim never crosses its small Boop; nothing in the panel's corners. The list's header says "20 Boops" and "2 need you", the askers' cells first in dark amber, the front agent's cell marked, three rows at a time, scrolling to the last | `test_strip`, `test_drawer`, `WatchTests` (`testMoreAgentsThanPips`), `DrawerTests`, scenarios `one-ui`, `drawer` |
| G12a | Six sessions: some at work, one resting. Watch the row for a minute, then open the list | Every body, big and small, is the colour picked for Boop. Under each small one is a light in its agent's colour, the same as its dot in the top line and its bar, no two alike, and the same in the list. Under the big one is a fainter light in the front agent's colour; pick another agent and it glides to that one's, with no flash. Down to one agent, it goes. Pick another body colour: every small Boop turns to it within a few seconds, and the lights stay. Now and then one at work looks round, hops, yawns or wiggles and goes back to typing, and never all at once; the resting one turns over in its sleep. One that needs you, is done or has failed only plays its own pose | `test_mini.cpp`, `WatchTests` |
| G13 | With three sessions, on Rig S and in the Mac window: tap another agent in the row, then the first one, then the front agent's own item; tap "+N"; tap a cell in the list; open it again and tap its close button; tap the top line; swipe across the bar; pull up from the bar | Each tap on another agent sends `ev agent watch` with its id and that agent comes to the front, and the row's order does not change, only the mark moves; the front agent's own item sends `ev agent open`; "+N" and the pull open the list; a cell sends `ev agent watch`, then the list shuts; the close button shuts it; the top line sends `ev agent open` and its thread opens (`--no-open` logs it); the swipe goes to the next agent. No tap is a poke, and none approves anything | `test_device`, `RuntimeTests` (`testTheBoardWatchesAndOpensAgentsOverTheWire`), `WatchTests` (`testWatchAndOpenByNumber`), scenarios `switch`, `drawer` |
| G14 | Queue permission, feedback and plan review in three threads. Tap another agent in the row, wait 8 s, then answer. Repeat with a lock, then with a few minutes of no input, then with Quiet and mute | The oldest request is the front agent. After the row tap the request waits first in the row and `attn` goes; 8 s on it is back at the front with no new event. Only the front request sounds; its reminders pause while it waits in the row and ring again after. Permission knocks twice and climbs at 20 s (26–30 s then 50–65 s between starts). Feedback taps once (45–60 s then 70–90 s). Plans show a document without knocks (55–70 s then 90–110 s). With normal sound hear up to three rounds, each a ding, one specific line and an optional shared pointer. Locked, with the display asleep or idle, the same rounds are heard. No late cues after a reply. Quiet skips speech and repeated rings. Mute silences everything | `WatchTests` (`testAPickHoldsARequestBackFor8Seconds`), `CodexAttentionTests`, `RuntimeTests`, listen on the Mac |
| G15 | Trigger a welcome after an absence, a quick acknowledgement and a successful finish on isolated sessions. Repeat with mute and while another request waits. | Each audible gesture uses a single cue. The worker resumes, mute stays silent and a pending request takes priority. |
| G16 | Start two Codex Desktop threads. Have the first post a structured question and continue with a tool call. Have the second post a question too. Answer the first and interrupt the second. | Only the first thread needs you at first and stays amber through the tool call. Then both wait. The reply clears just the first. In a separate run, answer after a minute and listen for neutral thanks. Finish a short work turn while waiting and then send a chat reply on a third thread. When all requests clear, the held work finish gets one word in place of thanks. Interrupt clears the second without a thank-you. Neither action creates a new turn. |
| G17 | In an isolated Mac simulator session in Lively, be Softie, Hype Man and Smart Mouth in turn, across a welcome, a verified quick answer and a successful finish each. Then Grump, then Standard | Softie says "Bestie", Hype Man "Captain" and Smart Mouth "Your Majesty" now and then, never twice running, with the matching face's take or in the writer's own line. A missing match keeps the ordinary line. Grump and Standard call you nothing. The buddy's own name never changes. Silent and muted cases stay silent. | `AddressTests`, `NearestRecordingTests`, Mac simulator. Check the speaker separately with the updated voice card. |
| G18 | In an isolated transcript, replay a recorded greeting with a `.globe.` take. Relaunch, alternate wins and hellos across two agents, and insert silent check-ins. Then interleave pickups with wins. Inspect the final recorded choices and the matching signs. Repeat on a simulator without a card. | The last 12 known spoken choices inform the next pick. Each aside rotates its sentences separately. With ordinary alternatives, six other spoken choices separate international lines. A lead sound plus its word counts once. Silence counts zero. A missing voice card leaves ordinary signs available. | `SentenceRotationTests`, `VoiceTests`, `AsidesTests`, Mac simulator |
| G19 | Right-click the board in the Mac window, open Settings and return. Start several threads, one with a saved desk name from an older build | The menu offers turning Boop over, Settings, Size and putting Boop away. The window shows the board's own picture, the top line, the row and the list, with nothing drawn over it; a saved desk name changes nothing | `BodyCheck`, `make -C internal body` |
| G20 | Queue two real requests. Leave the first unanswered and answer it during its return. Repeat after "shh" | The front request gets a check-in after eight seconds, with one waiting line if audible and no extra ding (in live speech, the writer's patient line; else a recorded check-in); approval's stronger knock comes at 20 seconds. An answer brings the next request to the front at once. Quiet skips speech | `CodexAttentionTests`, `RuntimeTests` (`testSimulatorPublishesTheFrontRequestAndPlaysOneWaitingLine`) |
| G21 | Three sessions. Let an agent that is not the front one finish done, another fail, and a third give a chat reply; then tap the done one in the row; wait 2 min for the others. Then interrupt (Esc) a turn of an agent that is not the front one | In the row the done one's name is green, the failed one's clay, the reply's warm white, their small Boops content, drooping and content; the list says "done", "failed", "replied". The front agent and the top line stay; the done one gets a small nod and a low sign naming it with its XP ("✓ <name> +7 XP"), the failed one a wince and "✗ <name>", with no trophy, words or crying face. One that matters plays whole instead, its name on the low sign and the top line hidden until it is over: a turn of 10 minutes or more, a hard-won one, the 3rd failure in a row, a give-up, and the finish held back while an agent needed you (`testAnotherAgentsFinishThatMattersPlaysWhole`, `testHeldWorkSpeaksOnceOnItsOwnDeskAfterAnotherAgentClears`). Nothing else of another agent's work shows on the stage (no word forward, no "-140", no check's sign "Uh oh. The tests failed."). When the front agent's own work turn ends while another works, the screen stays on it while its finish plays: its name and "done" over its own finish's sign, never the other's name with "done"; then it goes to the one at work. Another agent's tests never show on the front agent's top line (no `wact` in the state for them). The tap brings the done one to the front with "done" in the top line; the others go plain after 2 min. The stopped one is never drawn as done: its pip is `s` in the state, its small Boop rests and the list says "resting" | `WatchTests` (`testTheScreenStaysWithAFinishWhileItPlays`, `testAnotherAgentsActIsNotOnTheTopLine`, `WorkStreamTests.testAnotherAgentsWordsStayOffTheStage`, `AsidesTests.testAnotherAgentsNewsIsSmallAndNamed`, `test_behaviour`'s `test_a_face_for_another_agents_finish_carries_its_outcome`, `testASwipeAndNewsYouHaventSeen`, `testTwoAgentsInOneFolderGoByTheirThreads`), scenario `one-ui` |
| G21b | Two sessions: lock the Mac, let one finish and the other fail, wait 20 minutes, unlock | Both names still have their colour in the row at the unlock, and keep it for two minutes from then | `testNewsWaitsWhileYoureGone` |
| G21a | With three sessions: unplug the Mac (stop the app), hold BOOT to listen, let Boop speak a line, show a caption and a finished turn's low sign | No Mac: the plug and "no Mac" in the row's place, no top line. Listening: LISTENING over Boop, the top line hidden, the row stays. The bubble, the caption and the low sign each take the row's place, and the row comes back after | scenario `one-ui` (`no-mac`, `listening`, `bubble-over-the-row`) |
| G22 | No sessions open: first on a fresh state folder, then after three finished turns today | No top line and no row. With turns today the row's place says "3 turns today · 45 XP" (the ring's XP), grey and centred ("1 turn today", "15 XP today" with XP and no turn); with neither, nothing, and the Mac sends no `today` | `WatchTests` (`testTodayShowsWhileNoAgentIsOpen`), scenario `one-ui` (`nobody-working`) |
| G23 | A script with 8 sessions; the 8th asks for an OK; then tap the 7th in the list | The asker is among the 6 the state sends, in place of the last that doesn't need you, so it shows in the row, first; the agents shown before keep their places; the front agent is always among them; "+N" counts the rest. The 7th comes to the front from the list: scrolled to the bottom, the list's last cells fill (the 7th and 8th), however few rows a line carries | `DrawerTests.testEveryAgentCanBeReachedInTheList`, `WatchTests` (`testMoreAgentsThanPips`, `testThePipsWhileSomethingNeedsYou`, `testThePipsKeepTheirPlaces`), `Core.pipOrder` |
| G24 | Six sessions, one of each kind (working, asking, done, failed, idle), the row and then the list up for a minute; on Rig B too | Each small Boop is Boop's own body in the colour picked for it, looping its kind's pose: a typing bob, a bounce, a smile, a droop, a slow breath. A new row comes in whole; the small Boops hold still under the bubble, a caption or the low sign. The big Boop keeps its pace. On Rig B, C3's numbers hold with the row full | `test_mini`, `test_gel`, C3 |
| G25 | Use a dedicated account. Open Settings → You → Manage from the board and menu bar. Deny Connect all for one service and approve another. Simulate leaving before approval arrives. Try Choose lists… separately. Deselect one, refresh, relaunch, add a new list, then select and deselect all. | Opening never prompts. The prompt keeps Alerts open with Mail reachable afterward. A late grant completes the chosen Connect all exactly once for that service. Denial and Choose lists… never enroll a group. Counts match, exclusions persist and new lists stay off. Only authorized selections supply items. No contents reach logs, board events or agent sessions. |
| G25a | With and without agents, try a timed meeting, existing alarm, moved meeting, current-user invitation, explicit cancellation and disappearance. Complete or move a timed reminder before it rings. Try an old task, a date only, an all-day event, a declined invite and a subscription. | One cue per occurrence and kind. Only a known explicit cancellation gets a neutral sign. Removed or moved items withdraw. No catch-up from old tasks or ineligible sources. Taps open only the expected app. |
| G25b | Try the first morning return twice, including a relaunch. Block it with a question, lock, call or talk. Check Quiet, mute, CJK, Reduce Motion and a missed page heartbeat. | One briefing, only with you at the Mac, respecting speech and mute after the greeting with upcoming counts and the next timed item. Tap for Today. A higher-priority request keeps its place. Locked, a meeting or a timed reminder still shows and sounds; an invitation, a cancellation and the briefing wait for the unlock. No stranded sign. |
| G25c | On a test account, send a fresh message after the silent scan. Leave it unread. Try Standard, then the souls Smart Mouth and Menace, speech off, speech interrupted, a busy speaker, all five schedule signs, Quiet and a question. | Each eligible sign plays one two-note ding before optional speech. Missing recordings or disabled speech leave the ding. Quiet and mute silence both. No knock or replay on the next tick. Only Menace swears about mail. In Lively with a speech key (one voice), the ding comes with the band and the writer's line a few seconds later, and the band stays up over that line's Moment until it has played; with the writer failing (no tool answers), the recorded line plays whole at about 8 s with the band up, then the band goes |
| G25d | On a dedicated test account, open Mail, connect and refresh. Compare a pause with missing Automation permission. Try denial, old unread messages, a burst of new arrivals, mark read and unread, junk and trash, quit and restart Mail, lock, resume and disconnect. | The status distinguishes paused with access, permission needed and active watching. The first check and reconnections are silent. One cue per burst, at most once every 90 seconds. No Mail launch until tap. No message content or ID reaches logs, agents, the device or saved preferences. |
| G25e | On Windows, use the packaged kit with running classic Outlook, then separately with Microsoft Graph. Test each source in isolation, together, disconnected and after desktop lock. Try a sign tap, mute, a moved event, an unread burst and a reminders-only morning. | Both providers start disconnected. No old mail on first scan or unlock. Only selected signed-in sources deliver. One audible cue per eligible sign when unmuted. Tap opens the correct folder or web app. Windows smoke tests use no account. |
| G26 | Three sessions. Hold BOOT on the board, then the side button in the Mac window, while a request waits in the row; let go | While LISTENING shows, the top line hides and the row stays; the request stays in the row and can come to the front after. The board sends the talk events; the Mac window's are its board's | scenario `one-ui` (`listening`), `crew.test.mjs` (`Mac listening ends…`) |
| G27 | Rename a Codex chat between tool calls, then while it waits. Try a CJK title, two agents in one folder, and an old agent suggestion. Repeat on a linked Claude Desktop session and on a title-bearing CLI hook | The top line and the row take the new title, whole CJK characters, cut with "…" where needed; two agents in one folder go by their threads' titles. The front agent and the waiting deadline stay. No new turn or reminder | `WatchTests` (`testTwoAgentsInOneFolderGoByTheirThreads`), `CrewRoutingTests` (`testCodexRenameWithNoNewHookWhileWaiting`), `CJKDisplayTests` |
| G27a | In the Mac window with sound on: two working sessions, then switch the front agent; then a request, the list open, listening and Quiet; then an agenda item with and without agents | No typing sounds. The work voices are the front agent's only, while it works; they follow a switch, and stop for needs you, the list, listening and Quiet. The agenda sign shows as before, with or without agents | `crew.test.mjs` (`work voices follow only the Mac’s front agent while it works`), `crew-voices.test.mjs`, `crew-agenda.test.mjs`, `CrewTests` |
| G27b | Lively with a working speech key: one agent edits for 25 minutes, with no other Moment; then the same in Standard in the Mac window | In Lively a short spoken line about the kind of work (coding, testing), at a working check-in, a varied 2 to 3 minutes apart (now and then longer), on the board too; never progress, success or a report; no recorded work line. One `did` with `work_line` each, silences too. In Standard the recorded lines play, and the writer isn't asked | `Runtime.mindWork`, `OneVoiceTests` (`WorkLine`), `SpeakingTests.testAWorkLineKeepsItsOwnRest`, `OneVoiceTests.testWorkLinesComeEveryTwoToThreeMinutes`, `crew-voices.test.mjs` |
| G28 | On Standard, tap and stroke a working Boop, then try a quick run of taps and a long pause. Repeat while sad and during a waiting request. | Varied reactions, uninterrupted work, no cheerful teasing during distress. Speech rests at least 20 s between touch words. No tap approves anything. | SpectrumTests, ExpressiveVoiceTests, Mac simulator |
| G29 | Three sessions. Hold BOOT and ask "Hey, what are you doing?"; tap another agent in the row and ask again; ask about another agent by name; ask who needs you. Repeat in the Mac window | The first two answers are about the front agent at the start of listening. A named agent and "who needs you" use their own targets. An agent that is gone never hands its answer to another | `SpectrumTests`, `ReplyTests` |
| G30 | In isolated settings, in Lively, choose each soul with a temperament (Softie, Grump, Smart Mouth), then one with none (Hype Man), then go back to Standard and make it lively again. Also load a `settings.json` with `"tier":"lively","temperament":"grumpy"` and no soul. | A soul's temperament leans eligible choices. A soul with none keeps the pack's lean, and so does Standard, which keeps the choice: it is there when Boop is lively again. The old personality loads as the soul Grump. No model call but the writer's new session, no extra alerts, and none of them swears. | TemperamentTests |

### H. Chat mode and work mode

"The desk is the mode" (`TurnMode`).

| # | Do | Pass when | Owns it |
| --- | --- | --- | --- |
| H1 | A script: a prompt, a `read`, a `reply` | Chat all through: off the desk, leaning in; the finish names no thread and earns no XP | `TurnModeTests`, scenarios `chat`, `chat-finish` |
| H2 | A script: a prompt, a `read`, an `edit` | It turns to work at the edit and stays work to the end | scenario `chat-to-work` |
| H3 | A script: a prompt, a `run` that only looks (`inspect`), then a `wait` past `TurnMode.workAfterMs` | Chat until the wait, then work | `TurnMode.Calls.mode` |
| H4 | A script: a prompt, then silence in steps past each of `TurnMode.Stage`'s times | Lean, wondering, waiting, bored, in order | scenario `chat-long` |
| H5 | A script: a prompt whose turn sends a helper at once | Work from the helper's first call | `TurnMode.Calls.call` |
| H6 | H1 and H2 in turn on one state folder; `Boop --counts`, and the XP in `debug.jsonl`'s `status` | Only the work turn earned | `GrowthTests` |
| H7 | A chat turn and a work turn on two sessions at once | Each session's mode is its own; the board shows the watched one | `Core+Watch` |

### I. Spoken lines and the voice card

The board speaks only takes its card holds, and the card must match the
pack's `voice/voice.bin` (`ping`'s `voice` names the file it has).

| # | Do | Pass when | Owns it |
| --- | --- | --- | --- |
| I1 | `internal/tools/boopctl ping` on the board | `card` is `ok` and `voice` is the id of `characters/boop/voice/voice.bin` | `boopctl card`, `voicegen.py` |
| I2 | If not: `internal/tools/boopctl card` (minutes), then I1 | The card has the file; a cut-off copy goes on where it stopped | `boopctl card --help` |
| I3 | `internal/tools/boopctl takes --vol 1 --json > $TP_OUT/takes.json` | Every take plays, none missing, no audio error; mute is silent | `VoiceTests`, `test_voice` |
| I4 | `BOOP_TEST_FILTER=Sentences make -C internal test`, then `Voice`, `Remarks`, `Asides`, `Swear` | Green: every sentence the Mac may ask for is a take the card has | `SentencesTests` |
| I5 | Rig S or B, demos `talk-back`, `hush`, `the-cuss`, `high-five` | A reply speaks and shows its words; after "be quiet" faces play and nothing speaks, a lock or unlock inside the hush too, by "shh" or the popover's Hush (a slight wave, small, in a calm face, no sign); the cuss swears (its header says `"swears": true`), and any other demo never swears but in the soul Menace; a payoff says its word | `ReplyTests`, `QuietTests`, `SwearTests` |
| I6 | Replay small Moments and routine wins at several values of `spokenToday`. Check a faded recorded sentence. | The chance of a full line drops to 1 in 2 at eight spoken Moments and 1 in 4 at sixteen. A faded routine win keeps one word with sound enabled. | `AsidesTests.testTheDaysSpeechFades`, `AsidesTests.testARoutineMomentSpeaksNowAndThen` |
| I7 | A script that earns a remark (a run of three wins, the fifth win of the day) | One remark at most in `Remarks.every` skits | `RemarksTests`, `NormalsTests` |
| I8 | Rig S with an empty card: `BOOP_SIM_CARD=$TP/card` (an empty folder) before the simulator starts; demo `demo` | Nothing crashes; text shows where a take would speak; `Boop --snapshots`' `onboarding-4-body-joined-no-voice-*` is what onboarding says | `test_voice`, `Snapshots.swift` |
| I9 | The same rig, then `internal/tools/boopctl card` through the bridge | The file lands on the card and `ping` names it | `dbg.card` |
| I10 | Rig B, the owner's ears: `boopctl takes --levels 2 6 10`, `boopctl play needs` | Each level is louder than the last; no clipping, no click at a take's end | L6 |
| I11 | Volume 0 in a `state` (`--vol 0`), any speaking demo | Silent, and the words still show | scenario `sign` |
| I12 | `BOOP_TEST_FILTER=LiveLines make -C internal test` | Green: an agent's line at a finish only shows and the finish keeps its recorded take, live speech's request and key, and the last days as counts | `LiveLinesTests` |
| I13b | The owner's ears, in Lively: paste an ElevenLabs key into Settings → More → Live voice, with no `ELEVENLABS_API_KEY` and no key file, then pick Boop up. Then save a key with no credits left and pick it up again | The first pick-up's line is heard. The second is said by a recorded take, with the writer's words on the sign; `boop.log` says "the speech key is out of credits", and the Live voice row says so in clay until a line is heard again | `LiveLinesTests.testWhyTheSpeechServiceSaidNo` |
| I13 | The owner's ears, Lively with a speech key: pick Boop up, then finish a turn of a minute or more | The Mac says the writer's line in Boop's voice a second or two after the pick-up while the board shows it, a different line each time, a sound or a few words; at the finish no agent's offered line is said, as the writer is Boop's one voice. In Standard with the key still saved, nothing goes to the speech service | L6 |
| I13c | Free: `BOOP_TEST_FILTER=NearestRecording internal/app/tools/run-tests.sh` | Lively with no speech key makes no speech: the writer is asked out loud with the recorded voice's one line of steering, its line shows, a recorded take says it, and the record keeps the ladder's step. With a key the same answer is live speech. The two wakes differ in one line. A default take never names a fact, and every bucket has one. A matched take means the line: the night's 5 mismatches ("Mm? I'm up" for "you're relentless. i give up") fail `NearestRecording.means`, its 12 good matches pass. The writer's page says what the soul calls you, and only for a soul that does. Only Menace swears (`swears: true`); every other soul's words tell the writer not to at all | `NearestRecordingTests` |
| I13d | The owner's ears, Lively with no speech key, a board with the voice card: pick Boop up, poke it, finish a turn of ten minutes or more, fail a check three times, then read `boop.log` | Each time the board says a recorded line that fits (never one about something that didn't happen) a few seconds after the face, and the sign holds the writer's own words. `boop.log` has a `writer: shows a line, said by a take (match 0.xx)` or `(plain)` line for each, and no `speech:` request. Read each `match` beside its sign: a take that means something else wants `NearestRecording.means` tightened; many `plain` ones, loosened | `NearestRecording`, `Runtime.mindTakes` |
| I14 | Free: `BOOP_TEST_FILTER=LineWriter internal/app/tools/run-tests.sh` | Green (the live ones ask nothing without `BOOP_MIND_LIVE`): the page, the wake rules (a failed turn of 10 minutes or the 3rd in a row, not one of 5 to 10), a turn done told as finished and never as worked, with the start and the end of the agent's last words in its rows, a line aloud in any letters with a sign only a sign draws, the short form (a first sentence whole, else whole words with nothing left hanging), the feelings by name (a held low mood first, with the bright ones it damps left out), a day's new session, trouble that rests, the `heard` event in the feelings, and the runtime path with a stand-in session: the gist of your prompt under its reading's line, scrubbed before it's cut, a turn's digest under its last line (whole at a turn of ten minutes, a routine turn's only its result card and the start of its last words, no code, the recap in no event: `testTheDigestFollowsItsTurnsLastLine`), a line for the sign only while speech is in trouble, a moment that comes while an answer is on its way waiting its turn, the newest only, and one just after a wake woken at once, with no gap (`testAMomentJustAfterAWakeIsWokenForAtOnce`), what is important waiting never pushed out by a lesser moment, a line dropped over one just said with its `boop.log` line | L0 |
| I15 | Costs a few small requests on the owner's plan, so only when asked: `BOOP_MIND_LIVE=claude BOOP_TEST_FILTER=testLiveTool internal/app/tools/run-tests.sh`, then `codex` | Four wakes each answer one JSON object in under 10 s; "you're not useless at all" is read as kind and for Boop; the last line prints `unknown` for the person's name | L0 |
| I14d | Free: `BOOP_TEST_FILTER=OneVoice internal/app/tools/run-tests.sh` | Green: a line whose moment is over (a poke played after the pick-up it was woken for) is dropped, `writer: a newer moment has played, so its line is dropped`, and a fresh line waits on the board no longer than it stays fresh, even behind an invite; a mail burst 2 minutes after a line of the writer's plays its face, clip and caption with no words, spends no line and wakes no writer, and the next such one waits 20 minutes; small talk then is held (`no words for it now`); a noticing (small talk or news) keeps its face, clip and size with no take and no sign, leaves its words to the writer (news as a musing, small talk as the routine, which starts the routine rest), with what it noticed and never the pack's line, its record marked `mind_words` so the speaking head counts the writer's line, not the face, and still counts against its limits; through the runtime a dev line's `rain` start plays with no take and wakes the writer with "noticed something of the person's day: It started raining.", no row of the signal, and the writer's line plays; an alert in one voice answers that its words are the writer's, its record says so, and the writer is woken with "a meeting in 5 minutes" (none with the alerts' voice off); an alert the writer fails (no line, no answer, none in 8 s) plays its recorded take once, and a late line is dropped; planted in each source's noticing (a title, an app, a bundle id, a subject, a city) none reaches what the writer is told; with them planted in dev lines' reports and the city in Settings, none reaches the writer's page or the transcript, while rain, the mail and the heat do; in one voice a long win keeps its finish, face and invite with no take, no words on the sign and no payoff word, and wakes the writer once; every soul's sample lines are at most 70 characters, and each turns down an assistant's task (`SoulTests.testEverySoulsExamplesAreAnswersTheMindTakes`); asked "what are you working on", Lively gives one answer, the writer's, with no status card beside it, and the card alone if no line comes, while Standard shows the card (`testAStatusQuestionGetsOneAnswer`); a win it cheers at (a minute or more) wakes it with "A cheer: give it a voice", about 2 minutes after the last thing said or kept quiet, with no 30 minute rest; a small win wakes it only as the routine rule allows, a third failed check always; your answer to an agent's request plays its nod with no take and always wakes it for a short thanks ("A short thanks"), even inside the routine rest, the rules' thanks take kept to play if the writer has no answer, and starts no rest; a poke plays no take and wakes it as a reflex; a fix keeps its "fixed" sign and XP; a resting mind is no voice; through the runtime a pick-up wakes it as a reflex at most once in 30 s, an ordinary turn as routine once in 30 min, a late answer leaves the moment silent with no take played late; with no speech key a touch wakes it once in 10 min as before; a needs-you reminder wakes it with who waits, where, how long and which reminder, asks for a short, patient line ("never pressing", never "harder"), says it and plays no take, falls back to the recorded nudge at 8 s and drops the late line, plays neither line nor take if meanwhile the screen locked or another agent came in front, plays the recorded nudge with no speech key, one wake a round (rings stay, three at most), and on the Mac window one more at 8 s, the opening pair's check-in, as a patient reminder ("A patient check-in") whose fallback is the recorded check-in, none for an unverified Codex request; a high five asked wakes it with the ask (even inside the routine rest; an offer doesn't) and the palm waits 12 s, its answer and its miss wake it, a cut, an offer or another pose don't, and off the payoff's recorded word rides the invite | `MomentOutput.oneVoice`, `Runtime.oneVoice`, `WriterAnswer.voiced`, `Runtime.writerRemind`, `WriterAnswer.highFive`, `Noticings` |
| I14e | The owner's ears, Lively with a speech key saved: poke Boop, stroke it for a minute, let two short turns finish within a few minutes, then let one agent fail three turns in a row | One voice only: the face moves at once and no recorded word or sound of Boop's plays; a second or two later the poke gets a sound or a few words ("oof!"), the stroking a word now and then, the first short turn at most a few words and the second nothing, the third failure a real line. The needs-you alert still knocks at once; a second or two later the writer says who waits and where, a patient line in new words each round, or the recorded words if it is slow. When the feelings ask for a high five at a win, the writer asks for it aloud while the palm is up, and a tap gets a happy payoff line. With the speech key removed (as in Standard), one voice stays: recorded takes say the writer's lines (I13d), and each reminder round's recorded nudge plays at once | `oneVoice`, `writer/instructions.md` |
| I14f | Free: `BOOP_TEST_FILTER=OneVoice internal/app/tools/run-tests.sh`; then in Lively with the Mac at volume 0, say "who can hear me?" and "be quiet" | Green. Words to Boop get one answer on the sign, the writer's, and the rules' own only if none comes; a hush is answered at once. A dozing Boop muses about nothing, and a palm held up always has its words | `testMutedYourWordsGetOneAnswer`, `testNoMusingWhileItDozes`, `testAPalmHeldUpAlwaysGetsItsWords` |
| I15b | Costs 36 small requests on the owner's plan, so only when asked, after a change to `writer/instructions.md`, a mood file or to what a wake says: `BOOP_MIND_LIVE=claude BOOP_TEST_FILTER=testLineWriterScenes internal/app/tools/run-tests.sh` (`BOOP_MIND_DRY=1` instead prints the wakes and asks nothing; `BOOP_MIND_SESSIONS=A` runs one session; `D` is the short run, 8 everyday moments, to compare the souls; `E` is 8 things people ask in the first minutes, `F` a win and a poke in each of 7 moods, and `BOOP_MIND_SCENES=calm,cross` asks only the scenes so labelled) | Every answer is one JSON object. The first hello speaks in each mood; a line fits the MOOD part the last change of mood sent (short and put out while cross, small and wistful while lonely); the short break is silent; the long turn, the 3rd failure and the push name the agent, the project and how long; the turn done whose tests still fail gets no cheer, and the line says what fails; "May speak: no" is silent; the deadline gives a note with its date; the reminder names claude, landing and the minutes; the high five's ask names the win and its payoff is short and happy; the mail burst gets a short line or silence with no made-up sender; the meeting notice gets a short line with no made-up title; the musings differ, some about the work, some silly; a sign-only line fits the sign. Compare with `.archive/mind-live-run.md` | L0 |
| I16 | The owner's eyes, in Lively: say "you're not stupid at all" to Boop, then finish a long turn | A line of its own shows low on the sign a second or two after Boop's first reaction, different each time; `boop.log` has `writer:` lines; signed out of the tool, the Now tab says so at launch with a Sign in button, Settings says it in one line, and Boop carries on with its recorded words; Sign in opens the tool's own sign-in in Terminal, and the notice goes within about 30 s of signing in | L6 |
| I16b | Free: `BOOP_TEST_FILTER=LineWriter internal/app/tools/run-tests.sh`. Then, on a Mac whose Claude Code or Codex came from npm, open Boop from the Finder with it under Thinks with, in Lively | Green: an npm install under nvm is found and started with the Finder's short PATH, and one with no Node is "won't start", never a crash. In the app: Boop finds its own words; with Node gone, Settings says the tool is on this Mac but won't start | `testAnNpmInstallStartsFromTheFinder`, `MindTool.environment` |
| I17 | `.build/debug/Boop --snapshots $TP/snap`; open `onboarding-9-mind-*` and `lively-no-tool-*` | "Who should I be?" comes after the world's screen and leads to Lively: a soul is picked, the tool found is chosen (a switch only with both), three points (the tool it thinks with counts toward your plan, only a little, and what it sees: your code is cut out), what "Not now" still gives you, and "Think with <tool>" is the main button beside "Not now". With no tool it says what Lively needs, with a link to get each, "Look again" and "Next"; installing one and coming back to the window finds it | `MindAct`, `LivelyPane`, `OnboardingTests` |
| I17b | Free: `BOOP_TEST_FILTER=Soul internal/app/tools/run-tests.sh`, then `.build/debug/Boop --snapshots $TP/snap` and open `onboarding-9-mind-*` and `lively-*` | Green: the pack's souls are Classic (`souls/classic.md`) first, then each of `souls/*.md` by its file's name (Menace, Softie, Grump, Hype Man, Smart Mouth, Drill Sergeant), each with a name, an about, a voice and examples whose answers the writer takes, and Softie, Grump and Smart Mouth a heart; an unknown stored soul is Classic; the seed has the chosen soul and nothing of the other; a new soul ends the session and drops its line on the way, the next wake seeds a new session in the new soul without the old rows, and no memory file changes. The pictures: "Who should I be?" with the seven souls, each with its own face, a line it says and what it is like; Classic picked at first, or the one you have; the button "Think with <tool>", or "Be <soul>" once lively; Menace's line says it swears (the only one that does: I13c) | `SoulTests`, `MindAct`, `LivelyPane` |
| I17c | Costs about 36 small requests a soul (8 with `BOOP_MIND_SESSIONS=D`) on the owner's plan, so only when asked: `BOOP_MIND_SOUL=feral BOOP_MIND_LIVE=claude BOOP_TEST_FILTER=LineWriterScenes internal/app/tools/run-tests.sh`, then the other souls by their files' names (`gentle`, `grumpy`, `hype`, `provocative`, `sergeant`) (free first: `BOOP_MIND_DRY=1` prints every soul's page and the wakes) | Each soul keeps its own voice. Menace's lines swear freely, yell a word now and then, roast the agents and the person a little, and stay warm: no slur, nothing about who someone is or their body, nothing sexual, no threat, and comfort at sad news; the JSON reads as for Classic | `souls/feral.md`, `writer/instructions.md` |
| I18 | Free: `BOOP_TEST_FILTER=BoardSound internal/app/tools/run-tests.sh`, `(cd linkkit && swift test --scratch-path .build/tests --filter LinkStream)`, then `firmware/tools/pio.sh test -e native -f test_stream` | Green: the Mac's IMA ADPCM and the board's decode the same bytes the same way; only a board whose hello names `voice` gets a stream, its parts paced so a `state` goes between, and on USB no more than 2 KB ahead of how it plays, so a board that reads 1.4 KB a frame loses none at speech's rate or the USB audio test's twice it; a stream whose end is lost ends after 2 s with nothing coming, plays what came and is reported; the Mac speaks when there's no such board, the board says no, or the audio can't be made; the board starts at 300 ms (sooner with it all, later on a slow link), pauses on an underrun and goes on, and fades on a cut; the Mac's 16 kHz line keeps a 10 or 12 kHz tone from folding back (under -60 dB); `test_stream` prints the speech's signal to noise, about 26 dB for the codec and 27.5 dB the whole way at volumes 2, 6 and 10, the board's own noise 60 dB or more down | `BoardSoundTests`, `LinkStreamTests`, `test_stream` |
| I19 | Rig B over USB (the bridge, `Boop --headless --debug --link usb:…`), then the owner's `make dev` over Bluetooth: `internal/tools/boopctl audio-test --state-dir STATE` (Rig B; `make dev`'s needs no flag) | It prints one `audio:` line: its kB/s at least 8 (the speed 16 kHz needs; USB far more), 0 underruns, 0 parts lost. Bluetooth's number goes in the result | `boopctl audio-test`, `dev audio_test` |
| I20 | The owner's ears, a board with this firmware over Bluetooth, Lively with a speech key saved: poke Boop a few times, then let a long turn finish | Boop's lines come from the board, not the Mac, a second or two after its face moves, with no stutter or click and the mouth moving, and clean: no hiss or static on the highs that the Mac's own voice doesn't have (at volume 6 and 10; the recorded takes as loud as before, the lines about as loud as the takes); a recorded take that starts meanwhile stops the line, and the line a take; `boop.log` has `sent to the board` and an `audio:` line per line, `0 underruns`. With the simulator instead of the board, the Mac speaks | L6 |
| I21 | `BOOP_TEST_FILTER=RecordingSearch internal/app/tools/run-tests.sh`, then `NearestRecording` and `MomentPlayer` | Green: every recording has a label; a line whose `needs` are not true is never picked; a line waits at most 3 seconds for its sound, then shows with none; no Moment, no sound | `recordings.jsonl`, `RecordingSearch`, `MomentPlayer` |
| I22 | The owner's ears, Standard, the board with its voice card: finish a short and a long turn, fail one, fix a check, poke it, ask what the agents do | Each recorded line fits what happened and Boop's mood, and none says something untrue | `recordings.jsonl` |

### J. XP, the ring, the level and the league

`Growth` has the numbers; never copy them here.

| # | Do | Pass when | Owns it |
| --- | --- | --- | --- |
| J1 | `BOOP_TEST_FILTER=Growth make -C internal test`, then `World`, `Days`, `InARow`, `DailyCounts` | Green | `GrowthTests`, `WorldTests` |
| J2 | A script: a work turn that succeeds, a push that passes, a test that fails then passes, a stroke | Each earns its own amount (`Growth.Source`), "+XP" shows on the result, and a failed turn earns none | scenario `xp`, `Growth` |
| J3 | A script with enough wins to pass `Growth.perDay`, then `Growth.dayMost` | The ring's moment plays once, at the fill; XP stops at the day's most; care stops at `careMost` | `GrowthTests`, snapshots `boop-ring-full`, `boop-past-the-ring` |
| J4 | The same state folder, a `wait` into the next Boop day | Today is 0 again, all-time XP and the level are kept, the days in a row count goes up | `Days`, `InARow` |
| J5 | Restart the app on the same state folder | XP, level and ring are as they were (`GrowthStore`) | `GrowthTests` |
| J6 | `Boop --snapshots`; open `boop-*` and `world-*` | The Boop tab on its first day, third day, full ring, past the ring; the World tab with a card open, sent, off, loading and out of reach | `BoopPane`, `WorldPane` |
| J7 | D4, then read the fake world's league (`internal/world/README.md`, The API) | Both buddies are in this week's league with their XP; only `World.State`'s fields were sent | `WorldTests`, `internal/world` tests |
| J8 | `BOOP_WORLD_URL=http://localhost:8787`, Rig S, `{"dev":"world","shown":true}` | It joins only after the world screen | `WorldLink` |
| J8b | `BOOP_TEST_FILTER=World internal/app/tools/run-tests.sh`; then J8 with `{"dev":"world","shown":false}` first, `true` next, and `false` again; `Boop --snapshots`, open `onboarding-8-world-*`, `world-off-*` and `more-world-off-*` | Green. "Not now" sends nothing; joined, the switch off deletes the buddy from the fake world and its `world.json` goes. Setup has "Not now" beside "Join the world", the World tab offers to join, and More's "In the world" asks before it leaves | `WorldTests`, `WorldLink.leave`, `WorldAct`, `WorldPane`, `MorePane` |
| J9 | The same, `{"dev":"world","to":ID,"gesture":"boop"}` more times in an hour than `WorldGestures.perHour` | Only that many Moments play | `WorldGestures` |
| J10 | Stop the fake world mid-run, then start it | "Can't reach the world right now." and no crash; it joins again by itself | `WorldLink.troubleWords` |
| J11 | `BOOP_TEST_FILTER=Closeness make -C internal test`, then `MoodRules`, then `Feelings`; `.build/debug/boopdev eval --only 180`, then `--only 181` | Green: closeness builds with your time with Boop and fades slowly, lonely rests only while it's low, a day with no touch and no word, across days and away, feels lonely once you're back until you touch or talk to it (`testADayUntouchedIsLonely`), and work XP is multiplied by 1 to 2 | `ClosenessTests`, `MoodRulesTests`, evals `180`, `181` |
| J12 | `Boop --snapshots`; open `boop`, `boop-misses-you`, `boop-lonely`, `overview-lonely`, `world`, `world-week`, `slime-lonely`, `slime-forlorn` | The "Being close" row, the Mood card's sentence and what work earns, the lonely notice leading the card, the Today board with its crown, the week's league, and lonely's two faces | `BoopPane`, `OverviewPane`, `WorldPane` |
| J13 | A state folder seeded low (`ClosenessStore.stateKey`), Rig S, a stroke and an answered ask ten minutes apart | Boop rests lonely, each visit lifts closeness, and once the stage is content lonely ends; no bar or number shows anywhere | `Closeness`, `MoodOutput.byCloseness` |
| J14 | `BOOP_TEST_FILTER=MoodRules make -C internal test`, then `MoodRules`; `.build/debug/boopdev eval --only making-up --timeline`; `Boop --snapshots` and open `overview-mood-eased`, `overview-mood-very-cross` | Green. Four pokes make Boop angry; a stroke brings grumpy with "…Try saying sorry.", in the bubble or, at volume 0, on the low sign, never both (`AsidesTests.testNoAsideIsSaidTwice`); a second stroke brings annoyed with a line and no tip; sorry ends it in calm; kind words then make it happy; two pokes after that get a put-out or startled face, never a cheered one, and it stays happy. The card's title names the level and its help says what to do next | `MoodRules`, `Runtime.moodRules`, `Asides.makingUp`, eval `194` |
| J15 | Rig S or the board: poke four times, stroke once, look at the screen and the popover; stroke twice more; then call it stupid with the mic and stroke once | The same on the real body: the face steps down a level each time, the low sign shows the line, the popover says "That helped a little", and a hurt Boop needs kind words or more than one stroke | `MomentOutput`, `OverviewPane` |

### K. Limits and budgets

| # | Do | Pass when | Owns it |
| --- | --- | --- | --- |
| K1 | `.build/debug/boopdev eval --list` | Each scenario with its case and runs; nothing runs | [EVALS.md](EVALS.md) §2 |
| K2 | `BOOP_TEST_FILTER=Eval make -C internal test` | Green: every scenario reads and passes with the expect brain | `EvalTests` |
| K4 | `BOOP_TEST_FILTER=AgentToolModel make -C internal test` | Green: the dream's question to your own agent carries `--max-budget-usd` (`AgentToolModel.budgetUSD`), no tools, no hooks | `AgentToolModelTests` |
| K7 | `(cd internal/world && npm test)` already ran in A6; read its rate-limit tests' names | A 429 with its wait is honoured by the Mac (`WorldLink`, the `.status(429, …)` branch) | `WorldTests` |
| K8 | `boop.log` after any run | `steering: over budget` never appears (`Steering.overBudget`) | `PromptTests` |
| K9 | Any `state` in `debug.jsonl`'s `sent` lines, G5's above all; `grep "not sent" boop.log` | Each under the protocol's 512 bytes, and no line the link refused as over it | [linkkit/SPEC.md](../linkkit/SPEC.md) §9 |

### L. The Mac app: tabs, Settings, onboarding

An agent checks the look from pictures and the behaviour headless. Clicks
in the real popover need the owner, or the app with Boop on the screen
and screen control (L9).

| # | Do | Pass when | Owns it |
| --- | --- | --- | --- |
| L1 | `.build/debug/Boop --snapshots $TP/snap` | Exit 0: it fails by itself on low contrast, a clipped value, a moved onboarding frame ([VERIFICATION.md](VERIFICATION.md) L0, "The Mac app's look") | `Snapshots.swift` |
| L2 | Open every `overview-*` PNG, the Now tab in each state its name says, light and dark | One fixed size; mood first; nothing clipped; no debug data; the Mood card's why is one plain sentence, after a dream how it slept (`overview-mood-slept`), never the dream's own line; the header's "feeling …" is the card's own word ("a little cross", never "grumpy"); the words follow CLAUDE.md "The UI's words" | `OverviewPane`, `PopoverTextTests`, `NarrationTests` |
| L3 | Open `boop-*`, `world-*`, `memory*` | The Boop tab, the World tab and Memory in each state the names say | `BoopPane`, `WorldPane`, `MemoryPane` |
| L4 | Open every `settings-*`, `lively-*`, `agents-*`, `more-*` and `memory-*` PNG | Settings is one short page: Boop saying a line, the card for Standard (with "Make <name> lively") or Lively (its soul, its tool, Change, and "Go back to Standard" under it), then five rows: Volume, Mail and calendar, What <name> knows about you, Agents, More. Signed out of the tool, the card says so with Sign in. More holds the name, colour, body, login, bug report and uninstall. "Forget about me" is at the foot of `memory-*`, your city at its head. No Quiet, Call me, Swearing or Codex Desktop choice anywhere | `SettingsPane`, `LivelyPane`, `AgentsPane`, `MorePane`, `Tier` |
| L4b | Free: `BOOP_TEST_FILTER=RuntimeTests internal/app/tools/run-tests.sh`. Then the app (L9) on a folder whose `settings.json` has `"mind":"claude"`, `"tier":"quiet"`, `"addressTitle":"boss"` and `"swearing":true`, with alerts chosen in a build from before 2026-12-22 | Green: a tool to think with is Lively, whatever the old `tier` says, and the old keys go at the next change. In the everyday or `Boop-dev` folder the old alerts' choices are there under Mail and calendar, now in `settings.json`'s `alerts`, and an alert already shown doesn't show again; a folder of its own starts with none. A bug report's `settings.json` has no `alerts` and no `weatherGuess`. `SKIP` the app's part when it can't run | `AppSettings`, `AgendaController.open` |
| L5 | Open `onboarding-*`, every act and state | Each act's frame at one height; the no-board, Bluetooth-off, no-voice and mic-refused states read kindly. Act 4 asks "Where should I live?" with two cards, the desk or the screen, and nothing picked until you do; while it looks for a board, or Bluetooth is refused, "Put me on your screen instead" is beside the main button; a body on the screen has no FOUND badge and is clicked, never tapped. The agents' step says how to take the hooks out before it lists them, and that Codex's requests for your OK can't be seen yet; waiting for a hello, it says what could be wrong after 45 s, and with Codex connected that `/hooks` may need your OK. `9-mind-signed-out` says so with "Sign in" before the tool is picked; `7-small-things` asks how loud Boop should be, and all the way down is silent at once, setup's own sounds too; `7-small-things-mic-refused` has a button to the settings page. In the popover, a notice alone says why without Details; `overview-body-missing` offers the screen; `settings-alerts` with a board says they need the body on the screen, with a button. Live, on the board and on the screen: a tap in the middle of its face pairs it and does the first lesson, as one anywhere else does, and then Boop holds up "It's me!" with a happy face, whatever its mood. After the tap and the button its top line turns amber, with no talking needed, also when setup was quit and opened again in between | `OnboardingTests`, `Onboarding/` |
| L5a | Rig B or the Mac window, onboarding's lessons: do each as its card says, one after the other. Then again from the start, and after the first, tap its screen four times before you press the button | Each tap and press a lesson asks for pleases Boop, the practice request's too; a press too short to talk doesn't cross it. The four taps no lesson asked for make it grumpy, as the first card says | `Onboarding.Progress.asks`, `testOnlyThePokesSetupAsksForNeverWear` |
| L6 | Hooks, on a temporary home: `.build/debug/boopdev hooks install --home $TP/home`, `status`, `remove`, for `claude` and `codex` | Install adds only Boop's entries, status is healthy, remove takes out only Boop's and leaves another app's | `HookBackupTests`, `UninstallTests`, agent-hooks' tests |
| L7 | Settings' switches, headless: for each of `AppSettings`' keys, run its tests (`Swear`, `Along`, `Presence`, `CardInstaller`, `LoginItem`, `Rename`, `Keychain`, `Uninstall`, `Memory`) with `BOOP_TEST_FILTER` | Green | the test of each name |
| L8 | Headless, `--talk quiet` against `--talk normal`, the demo `demo` | Quiet says less (eval `122-quiet-says-little`), and shows as much | `QuietTests` |
| L9 | `make bundle`; open `.build/Boop.app --state-dir $TP/app` with screen control, choose "On your screen" in onboarding's act 4, finish onboarding, then click through each tab and each Settings row | Every row does what its label says; a switch survives a relaunch; Forget asks first; Rename saves; "On your screen" switches bodies; no Bluetooth prompt comes; while "Click my button" is the lesson to do, the button on the body's right edge is lit amber; the button beside Talk hushes at once and Quiet counts down. `SKIP` without screen control | [simulator/README.md](../simulator/README.md), "On your screen" |
| L10 | Memory: `{"dev":"dream_preview"}` then `{"dev":"dream_now"}` after a demo with talk | The preview keeps nothing; the dream writes `MEMORY.md` and `memory-days.json` (with an agent tool found, its answer, asked of the tool Boop thinks with in Lively, never another; with none, only the day's own line in Recently, and the notes stay); no secret from the script is in either | `WrittenMemoryTests`, `MemoryReaderTests`, `AgentToolModelTests` and `LineWriterTests` (`testTheDreamAsksTheToolThinksWithNames`), the scrubber's corpora |
| L10b | Free: `BOOP_TEST_FILTER=Memory internal/app/tools/run-tests.sh` | Green: the dream's page, its answer read as the whole memory (kept, added, dropped, pinned stays and a reword of it is refused, a copied " (pinned)" or "[days]" is not a new note, at most 8 notes a section, an answer missing a section's heading or a bad answer changes nothing), the day's notes from the writer and from agents, an unknown agent's under its own name (`testNotesGoIntoTheDaysFile`), a note left while the dream is asked waits for the next (`testANoteLeftWhileTheDreamIsAskedWaits`), `MOOD.md` following the mood and capped, and old file names taken over | `WrittenMemoryTests`, `MemoryReaderTests`, `MemoryTests` |
| L10c | Rig S with a temporary `HOME` whose agent has `boop-cards`: call its `note` tool with the argument `text`: "You want small commits." | `ok`; `$TP/state/memory/<today>.md` gains a line `HH:mm · claude · You want small commits.`; a private one ("You saw a doctor.") answers `not kept` and writes nothing | `CardTool.noteTool` |
| L10d | Costs a few requests on the owner's plan, so only when asked: `.build/debug/boopdev memory write` | Each fixture night's answer reads, and its memory after matches the night's `accept` | [VERIFICATION.md](VERIFICATION.md) |
| L14 | Bug reports: `BOOP_TEST_FILTER=BugReport make -C internal test`; then Rig S and `{"dev":"report","zip":true,"note":"a test"}` | Green; `boop.log` says `report: zipped …/bug-reports/boop-bug-report-….zip`; the zip holds `about.json` with the note, `note.txt`, `debug.jsonl`, `boop.log`, the memory files and `files.txt`. `Boop --snapshots`: `bug-report-*` show the window writing, ready to email and failed | `BugReportTests` |
| L11 | `.build/debug/Boop --counts --state-dir $TP/state` | Numbers and dates only | `DailyCountsTests` |
| L12 | Push-to-talk with no mic: `{"dev":"listen","on":true}`, `{"dev":"said","words":"how is it going"}` | Listening shows on the board; the reply is a `status` with what the agents are doing | `ReplyTests`, evals `126`, `127` |
| L13 | The agent's cards: `BOOP_TEST_FILTER=Cards make -C internal test`, `Show`, `CardInstaller`; scenario `cards` | Green; a card reaches the screen and the transcript, never the brain; a result's `recap` is one line within its limit, none with a secret in it | `CardsTests`, `app/BoopCards/` |

### M. The release kit

Build and check only. Publishing is the owner's
([the release skill](skills/release/SKILL.md), step 4).

| # | Do | Pass when | Owns it |
| --- | --- | --- | --- |
| M1 | `internal/skills/release/release.sh` (about ten minutes) | Both zips in `.build/release/`, named by `VERSION` | `release.sh` |
| M2 | Unzip `Boop-*.zip` in `$TP`; `codesign --verify --strict --deep` on the app; `Boop.app/Contents/MacOS/Boop --snapshots $TP/relsnap` | Verified; the pictures render; the version is `VERSION`'s | `app/tools/bundle.sh` |
| M3 | The same binary: `--headless --state-dir $TP/rel --link usb:$TP/usb.sock --brain rules --demo pack:demo` on Rig S | The shipped app plays a demo whole with no key | |
| M4 | Unzip `Boop-board-*.zip` | The four images in `firmware/`, `linkkit-flash`, `Flash Boop.command`, `card/boop/voice.bin`, and the card's file is the pack's `voice.bin` byte for byte | the release skill, step 3 |
| M5 | Board free: `internal/tools/boopctl board hold -- "$TP/kit/Flash Boop.command"`, then `boopctl ping` | It asks which port when several are plugged in; `fw` is `VERSION`; `sha` the release's commit; the face is up within a minute | `Flash Boop.command`, `linkkit-flash` |
| M6 | After M5: C2, C5 and I1 on the kit's firmware | As there | |
| M7 | The app's own update: `BOOP_TEST_FILTER=BoardFirmware make -C internal test` | Green: an older board or another pack's build is offered the update; the wrong board is refused before a write | `BoardFirmwareTests`, firmware README "Updating from the app" |
| M8 | `make flash` again at the end | The board is back on the commit under test, and `boopctl board` says so | |

Not covered by any agent: a factory-fresh board and a Mac that never had
Boop, Gatekeeper's "Open Anyway", and notarization
([RELEASING.md](RELEASING.md) §4).

### N. What only the owner can check

List these as `SKIP (owner)` and put them in the report, with anything
this run changed that makes one worth doing: Bluetooth and `make dev`,
real fingers on the glass, sound by ear, real Claude Code and Codex
sessions, the real menu bar, the webcam, and how it feels
([VERIFICATION.md](VERIFICATION.md) L6; [the wiki](../documentation/wiki.html#status)).

### O. Boop on your screen (no board)

Boop's body for anyone without a board is the simulator in a window of
the app's own, so it runs the board's firmware and every pass on Rig S
is its pass too: B, D2, D5, E, F, G, H, I5, J and K. This pass is what's
its own: the window, the hand on it, where it is, and the page the app
ships. Not for it: C and D1's board (its chips, its heap, its latency),
I1 to I3's card, M5's flashing, and Bluetooth. Its differences from a
board are a table in [simulator/README.md](../simulator/README.md), "The
board it simulates".

| # | Do | Pass when | Owns it |
| --- | --- | --- | --- |
| O1 | `make -C internal body` (half a minute; it shows the body on this Mac's screen) | `body: ok`: its hello is one the app finds nothing wrong with; a board's size on the screen; a click on its screen, its button, a double-click, a carry, a swing, a drop past the screen's edge, face down and up each felt as the board's own gesture; its pace kept on the screen and with its page hidden. `SKIP` with no Emscripten or nobody logged in | `BodyCheck.swift`, `BoardWindow.swift` |
| O2 | `BOOP_TEST_FILTER=OnScreenBody make -C internal test`, then `Along`, `DeviceLink` | Green: its shape and parts, a carry and a shake, kept wholly on a screen; Boop looks from where it is on the screen and the board's own anchor is left alone; the chooser | `OnScreenBodyTests`, `AlongTests`, `DeviceLinkTests` |
| O3 | A7 and B8 already ran: read their lines for `a hand's moves` and `screen` | The page's `Hand` gives the firmware each move at a pass every 4 ms and every 33; the page the app ships draws every shot as the simulator does | `web.test.mjs`, `boopctl mirror` |
| O4 | L9's app, with screen control: poke it, stroke it, hold its side button and talk, drag it by its case, swing it, double-click its case, turn it face down and up, choose each size, put it away and show it from Settings; move the pointer round it; trigger a needs-you from a real hook; quit and open it again | Each does what it does on a board; its eyes follow the pointer from where it is; a click on it leaves the app you were in in front; its place and size are kept. `SKIP` without screen control | [simulator/README.md](../simulator/README.md), "On your screen" |
| O5 | The app of L9 for a minute each, idle and at work: `top -pid` on Boop and its two WebKit processes | Report the numbers. At 30 frames a second it takes about a fifth of one core at work, most of it WebKit showing each frame, and a twentieth with its page hidden | `desk.html`'s `pace` |
| O6 | The app of L9 on your screen with its sound on, a Core Audio list of the apps playing sound beside it (a few lines of Swift over `kAudioHardwarePropertyProcessObjectList`); then a second app playing sound (`afplay -v 0.02` a system sound, a few times over) | Boop's own sound never counts as your music: its WebKit process (`com.apple.WebKit.GPU`) is on the list while it speaks, and `AlongReader` reads no sound for it after the first second. The other app's sound counts at once, and music shows after `Along.soundOnMs` | `AlongReader.swift` (`OwnSound`) |

### P. Noticings: what Boop notices of your day

Signals come from sources' readers in the app, or `{"dev":"signal",…}`
lines headless (VERIFICATION.md §2). A noticing is a `did` with a
`noticing` fact (`mail burst`) and its `noticing_line` in
`transcript/`; its `reason` names the cause. For each run: a fresh
`--state-dir` under `/tmp`, `--brain rules --link none` (or Rig S), a
`{"dev":"presence","idle_ms":0,"key_idle_ms":0}` line, and an agent at
work (`UserPromptSubmit`, then a `PreToolUse` and `{"dev":"advance","ms":60000}`
each minute) so that check-ins come.

| # | Do | Pass when | Owns it |
| --- | --- | --- | --- |
| P1 | Three `{"dev":"signal","name":"mail"}` lines 30 s apart, then work 10 minutes | One `mail burst` at a check-in within 10 minutes, its line from `[noticing mail burst]`, its reason "mail arrived…" | `Noticings`, `NoticingsTests` |
| P2 | `{"dev":"signal","name":"focus","phase":"start","facts":{"category":"code"}}`, then work 65 minutes | One `focus long` with "deep in the code today" or "you're really in it"; the event's data has the category and no app's name | `FrontAppSource`, `Noticings` |
| P3 | `{"dev":"signal","name":"stretch","phase":"start"}`, then work 125 minutes | `stretch long` past the hour, `stretch longer` past two hours, never `long` after `longer` | `StretchSource`, `Noticings` |
| P4 | `TZ=Europe/London` (or any zone where it's day) on the app's command line, so Boop is awake. On its socket: the presence line, a `UserPromptSubmit` hook (`{"agent":"claude","hook":"UserPromptSubmit","session":"s1","cwd":"/tmp/proj","ts":0}`), `{"dev":"signal","name":"stretch","phase":"start"}`; then 85 times a `PreToolUse` hook, `{"dev":"advance","ms":60000}`, a `PostToolUse` hook and the presence line; then `{"dev":"signal","name":"stretch","phase":"end"}`, `{"dev":"signal","name":"break","phase":"start"}`, 6 times `{"dev":"advance","ms":60000}`, the presence line and `{"dev":"signal","name":"break","phase":"end"}`. About a minute and a half | Two `did`s with a `noticing` in `transcript/`: `stretch long` near 64 minutes ("that's an hour. stretch?" or the like), then `break ended` at the break's end, at once (the break's end is news only right away), "better? welcome back" or the like. With an `on_call` start and end inside the break, no `break ended` | `StretchSource`, `Noticings` |
| P5 | Enough of P1 to P4 in one Boop day, back to back | At most 6 noticings a Boop day, each 20 minutes or more after the last, a row once a day; a held one logs `noticing: … held back, …` in `boop.log`, once while the same one stays held | `Noticings.held` |
| P6 | `{"dev":"signal","name":"on_call","phase":"start"}` (or `{"dev":"along","camera":true}`), then P1 | No noticing while the call is open; `held back, you're on a call or speaking` | `Noticings.overrides` |
| P7 | `BOOP_TEST_FILTER=SignalSources make -C internal test`, then `Signals`, `Noticings`, `Derived` | Green: the category table (a few apps a category, Messages and Slack chat, browsers and AI chat apps other) and each category's group, the 30 s hold, other ending the app and starting nothing, focus kept through a 3-minute look elsewhere and ended at 5, focus that moved from code to writing read as your work as a whole (one start logged, with code; at its hour only the untagged `[noticing focus long]` line fits), your work's app and focus ended at 5 minutes idle, the first look and a lock's or sleep's ends `unseen`, the stretch and its break, the tick's look handed to the stretch and each reader (dev presence lines drive them), labels per category, no app's name in any event; a prompt signal noticed at once, or at a check-in while it's still news (a start 15 minutes while on, an end 10), the rest at the next check-in; a start noticed only while it's open, a break with a call in it no rest, fresh since the check-in before, one situation once, one sit-down one start; the badge's parse (every app's in one `lsappinfo`) and rises (two looks to start from, a jump over 30 no news), the calendar's day (no soon of its own, back-to-back, nested and longer meetings, late is unseen, free a condition in the afternoon of a day with meetings, to the day's end, unseen at a relaunch), the weather's codes, two clear readings to end rain, rain to snow replaced, its hot and cold edges and Fahrenheit, Open-Meteo's questions and answers, and the reader, handed its city by the runtime: no network with no city, a not-found city asked once, an answer for a changed city dropped, an hour with no reading ending what's open, nothing after stop | `SignalSourcesTests`, `SignalsTests` |
| P8 | L9's app for an hour of real work (code in front, then a feed for a few minutes) | `transcript/` has `app` and `focus` signals with categories only, a `stretch` start; nothing names an app, a window or a page. `SKIP` when the app can't run | `FrontAppReader.swift`, `StretchSource.Watch` (fed by `Runtime.lookAtTheMac`) |
| P9 | `{"dev":"signal","name":"mail","facts":{"new":16}}` (a fresh state dir), then work until a check-in | One `mail many` within half an hour, `{n}` 16 if its row has one ("16 messages today. popular!") | `BadgesSource`, `Noticings` |
| P10 | L9's app with its mail reader reading a mail app's badge 4 hours and no `mail` signal today, then a check-in after 15:00. `SKIP` headless, where no reader runs | `mail quiet`: "quiet inbox today. nice" or the like | `Noticings.seen` |
| P11 | `{"dev":"signal","name":"calendar_alert","facts":{"kind":"meeting","minutes":5,"items":1,"addressed":"no"}}` | `boop.log` says `alert: calendar_alert shows`; the transcript has the `signal` with only those facts and one `did` with action `alert` and `noticing` `calendar_alert asked`; no `[noticing …]` line plays for it, and no `meeting_soon` signal ever comes (the alert's card is the one "soon"). A dev line has no card, so it shows at once; in the app only a card that really shows is logged | `Runtime.alertShown`, `Noticings.askedFacts` |
| P12 | `meeting` start, `{"dev":"advance","ms":3900000}`, `meeting` end, then work until a check-in | `meeting ended_long` at the next check-in: "long meeting. you made it" or the like | `CalendarSource`, `Noticings` |
| P13 | Four short meetings (start, advance 10 minutes, end), a fresh state dir | At the 4th end, `meeting many`: "4 meetings today. wow" or the like | `Noticings.overrides` |
| P14 | `{"dev":"signal","name":"free","phase":"start"}`, then work until a check-in | `free started` at the next check-in: "free afternoon. nice" or the like | `CalendarSource` |
| P15 | A fresh state dir. `rain` start, then 21 minutes later `rain` end; on another day `snow` start; `{"dev":"signal","name":"hot","phase":"start","facts":{"degrees":34}}` and work until a check-in; `{"dev":"advance","ms":1260000}`, then `cold` start with `degrees` -4 and work until a check-in (noticings are 20 minutes apart) | Rain and snow starting and ending at once (news only right away), heat and cold each at the next check-in after it: "it just started raining", "sun's back!", "snow! look outside", "hot one today" or "34 degrees outside. stay cozy", "-4 degrees outside. stay cozy" or the like | `WeatherSource`, `Noticings.number` |
| P16 | The app (L9) on a fresh `Boop-dev` folder: first with no calendar access, then Settings → You → Manage → Calendars → Connect all and allow, then Choose lists… with one calendar off | Before access: no prompt at launch (only Connect all asks), `boop.log` says `calendar: not allowed, or no calendar picked, so no meetings` once, no `meeting` or `free` signal. After: `calendar: reads the picked calendars' meetings`, then `meeting` signals only for the picked calendars' timed meetings (none from the one turned off, a subscription or birthdays). Then turn the Meeting alerts off in Settings: `calendar: not allowed, or no calendar picked, so no meetings` again and no more `meeting` or `free` signals; on again, they come back. `SKIP` when the app can't run | `MeetingsReader`, `CalendarReader.meetings` |
| P16b | `BOOP_TEST_FILTER=testTheDreamAsks internal/app/tools/run-tests.sh`; then `.build/debug/Boop --snapshots $TP/snap` and open `memory-*` and `onboarding-6-agents-*` | Green: with "Learns at night" off a dream asks no agent tool, and the day's notes wait. The switch is under Settings, What <name> knows about you, for a Mac with Claude Code or Codex only; the agents' step says the nightly question in plain sight, with the same switch beside it, and `6-agents-no-nights` shows it off | `MemoryPane`, `AppSettings.dreams` |
| P16c | `BOOP_TEST_FILTER=testForgettingReaches internal/app/tools/run-tests.sh` | Green: one note forgotten, or everything about you, is out of `agent-brief.json` at once, and the writer's session starts over without it; You and Boop stays | `Runtime+Memory.swift` |
| P17 | The app (L9) with no city typed, then "Singapore" under What <name> knows about you | None typed: with no guess from the world yet, no request to `open-meteo.com` (Little Snitch or `nettop -p Boop`); with one, "You're in <city>" marked as a guess, and only `api.open-meteo.com` every 15 minutes, its coordinates to a tenth of a degree. With the city, one to `geocoding-api` with only `name` and `count`, then the same with its coordinates; `settings.json` keeps `weatherPlace`. Then "Qxzvbl": one request to `geocoding-api`, none after, and the row says it can't find it. Emptied, the guess is back. `SKIP` when the app can't run | `WeatherReader`, `AppSettings.weatherAt`, `MemoryPane` |
| P18 | `BOOP_LIVE_BADGES=1 BOOP_TEST_FILTER=testLiveBadges .build/debug/BoopTests`, and `BOOP_LIVE_WEATHER=1 BOOP_TEST_FILTER=testLiveWeather .build/debug/BoopTests` | Each running mail app's badge as a number (none is 0, "1,125" is 1125); Singapore's code and temperature | `BadgesSource.badge`, `WeatherSource` |
| P19 | `{"dev":"signal","name":"rain","phase":"start","facts":{"unseen":"first look"}}` (as the weather reader reports rain already falling at its first reading, after a launch), then work until a check-in | No noticing of it: no "it just started raining"; the event's line says "…, before Boop looked." | `WeatherSource.Watch`, `Noticings.patterns` |
| P20 | `TZ=Europe/London`, a working agent as in P4; when `debug.jsonl` has a `did` with `check_in_face`, `{"dev":"advance","ms":20000}` and `{"dev":"signal","name":"rain","phase":"start"}`; work 19 minutes, then `rain` end; work 10 minutes | `rain started` at once (the check-in's face doesn't hold it back); `rain ended` held back (`noticing: rain ended held back, one played 19 min ago` in `boop.log`), then played at the first working check-in 20 minutes after `rain started` | `Noticings.seen`, `Runtime.ownStartHeld` |
| P21 | `TZ=Asia/Tokyo` (or any zone where it's day, not after 22:00), a working agent as in P4. `{"dev":"signal","name":"app","phase":"start","facts":{"category":"code"}}`, work 22 minutes; then the same with `app` end and start for `design`, then `music`, then `code` again, each in front 22 minutes or more | `app first` at most once for each of code, design and music (small talk: each one played or kept, a kept one gone for good), each with a line of its category's `[noticing app first …]` rows ("code time. let's go", "ooh, design time", "what are we listening to?" or the like), said aloud; nothing for code's second start (its line says "again: 2 times today"). One held back under 20 minutes says so in `boop.log` and plays at the next check-in | `FrontAppSource`, `Noticings.patterns` |
| P22 | Three headless days, each a fresh state dir driven as in P4 from 09:00 to 18:30 a minute at a time: a session and a few turns; a quiet day, a busy agent day (a turn every 10 to 15 minutes) and a day of many `app` switches, with `focus` and `mail` signals, then `.build/debug/boopdev feel DIR` on a copy of each one's `transcript/`; and `BOOP_TEST_FILTER=Noticings make -C internal test`, then `Feelings` | Small talk said at most 3 a Boop day, about 2 to 3 on the quiet day and about 1 on the agent day, each `did` with `noticing_small`, and `feel`'s "small talk the feelings weighed" line naming the kept ones; the stretch's and focus's noticings unaffected; a hot day (medium) never small talk; no pass asks a question about small talk (the feelings alone decide); tests green: three first opens in a morning still let `stretch long` and `rain started` play, and the six spent still let a first play, a kept first keeps its whole signal, the replayed quiet, agent and switching days each in their band | `Noticings.due`, `Feelings.notices`, `RulesDecision.speaks` |
| P23 | The alerts' unit tests: `BOOP_TEST_FILTER=Agenda make -C internal test`, then `testTheRuntimeAsksTheRulesAboutYourAlert`, `testAnAlertNeverShownSpendsNothing`, `testAnAlertSaysNothingOfTheCard`, `testTheAskedLane`, `testAnAlertIsNoNoticing` | Green, and `AgendaTests` unchanged from the alerts' branch: the card's text, line, timing and hush as before; asking logs nothing, a card shown is logged once per card (its key), facts only, its `did` once, and a card never shown leaves no trace; held on a call with `alert: calendar_alert held back, you're on a call` once per card in `boop.log`, shown once the call ends | `AgendaController`, `Runtime.alert`, `Runtime.alertShown` |
| P24 | `{"dev":"signal","name":"calendar_alert","facts":{"kind":"reminder"}}`, then three `mail` lines 30 s apart and work 25 minutes | The alert at once; no `mail burst` in the 5 minutes after it (`noticing: mail burst held back, your alert showed … min ago`), then one may play: an alert holds the noticings 5 minutes and spends none of their six and no 20 minutes. A line of the writer's holds them the same 5 minutes (`held back, Boop spoke … min ago`), never 20. The other way, the speaking head counts the alert's card and a played noticing as said: in Lively, no musing for about 12 minutes after either. In one voice no 5-minute hold, no 20 minutes and no say-or-keep apply: the speaking head says when a noticing plays (held, still news, while it gives no words), the six and the three a day stay, and the head counts the writer's line or silence, not the card or the face | `Noticings.Budget`, `Feelings.Speaking.said`, `testAlertsHoldTheNoticingsAWhile`, `testTheMindsLineHoldsTheNoticingsAWhile`, `testInOneVoiceTheSpeakingHeadSpacesThem`, `testInOneVoiceANoticingWaitsForTheHead`, `testANoticingAtACheckInIsBoopsPiece` |
| P25 | `{"dev":"signal","name":"mail_alert"}`, then three `mail` lines 30 s apart within 10 minutes, then work 30 minutes; then three more `mail` lines | No `mail burst` for the mail inside 10 minutes of the alert; the later three may make one | `Noticings.afterAlert`, `testNoBurstJustAfterAMailAlert` |
| P26 | The app (L9) with Calendars connected and a test meeting 6 minutes away, its title a made-up word | The Mac window's meeting card shows about 5 minutes before, as on the alerts' branch, with its spoken line; the board says nothing of "soon"; `grep -r <the word> transcript/ boop.log debug.jsonl` finds nothing | `AgendaController`, `MeetingsReader` |
| P27 | A Mac window card while an agent waits on you (a `PermissionRequest` hook), then the agent answered | No card while it waits; the card within a second or two after | `Core.agendaHeld` |
| P28 | The owner's ears, Lively with a speech key saved (one voice): P1's mail burst, then `rain` start, then P26's meeting card with its made-up title | Each noticing plays its face and clip with no recorded line and no words on the sign, and a moment later the writer's own line about it ("three already?", "rain!") or silence; one that comes just after Boop spoke plays its face, clip and caption alone (small talk waits: `held back, no words for it now` in `boop.log`); the meeting card shows as before with no recorded take, and the writer says a line of "a meeting in 5 minutes" without its title (with the tool Boop thinks with signed out mid-way, the card's recorded take plays a few seconds late instead). `grep -r <the word>` over the state dir (its `mind/` folder, `transcript/`, `boop.log`) finds nothing | `MomentOutput.oneVoice`, `WriterAnswer.noticed`, `WriterAnswer.yourAlert`, `AgendaController` |

## 5. How much to run

**For a change or a pull request:** a few cases, picked by what changed.
Run the cases of the rows that fit, not whole passes, once, and name the
ones that ran in the commit message or pull request. Skip a case that
needs the board when the change can't reach the board.

| Changed | Pick from |
| --- | --- |
| Anything | `make -C internal quick` while working, A1 before a push |
| `firmware/`, `characters/boop/` art or rig, `linkkit/device/` | B, C, D1, F1, I3 |
| `app/BoopKit/Core/`, `Transcript/`, `Page/`, `Decision/`, `Outputs/` | D2, E1 to E5, F, G, H |
| The one UI: the gel's `row`, `lane`, `drawer` or `mini`, the touch in `firmware/src/app/device.cpp`, `Core+Watch`, `BoardState` | B3, G11 to G14, G21 to G24 |
| The steering files, prompts | E |
| `app/BoopKit/Writer/`, `Feelings.Speaking`, `Runtime+Writer` | E17, I13c, I14, I14b, I14d |
| `Voice/`, the voice file, `sign-lines/everyday.md`, `sign-lines/replies.md` | I |
| `LiveSpeaker`, `BoardSound`, LinkKit's `stream`, `firmware/src/voice/stream.*` | I18, I19, I20 |
| `Growth`, `World/`, `internal/world/` | J, D4 |
| `app/Boop/Views/` | L |
| `app/Boop/BoardWindow.swift`, `app/BoopKit/DeviceLink/OnScreenBody.swift`, `simulator/web/`, `simulator/core/` | O1 to O3, A7; G27a for `simulator/web/crew*.js` |
| `app/Boop/AlongReader.swift` | O6 |
| `app/BoopKit/Signals/`, `Decision/NoticingRules.swift`, the readers in `app/Boop/`, `[noticing …]` rows | P |
| `VERSION`, `app/tools/`, `internal/skills/release/` | M |

**The nightly, when the owner asks for a test pass:** every pass, in
order, A to P, then again, for as long as the owner said (a night, a
day). C6's and D3's soaks may run longer in a long run: say how long in
the result.

- Each loop starts from a fresh `$TP` and a new `$TP_OUT`.
- Stop a loop at A's first failure. Past A, never stop at a failure:
  record it and finish the pass.
- When a case can't be run as written, leave a crumb, do the nearest
  thing that checks the same rule, and say in the result what you did.
- When a case and the code disagree about a rule, the code's tests
  decide. If the tests pass and the behaviour still looks wrong against
  [the wiki](../documentation/wiki.html#behaviour), it is a `FAIL` for the owner to
  judge.
- After three loops with the same results, stop and report, unless the
  owner gave a length: more loops show nothing new. A `flaky` case is a
  reason to go on.
- End every loop with the board on the everyday build of the commit
  under test (M8), the bridge and the simulator stopped, and `$TP`
  removed.
