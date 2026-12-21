# Boop: the test pass

Updated 2026-12-06. The passes an agent runs, again and again, to find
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
- **Jev costs.** No case here needs a paid request unless it says
  **(key)**. Never look for the key: it is in `BOOP_JEV_KEY` or the case
  is `SKIP`. Never set `BOOP_JEV_OVER_LIMIT`.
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
  answer. `--brain rules` is the product with no key; `--brain jev` is
  the product with one.

### Looking

| To see | Use |
| --- | --- |
| What the board thinks it shows | `internal/tools/boopctl state` (`dbg.state`: `base`, `mood`, `act`, `attn`, `invite`, `audio`) |
| The pixels | `internal/tools/boopctl shot`, then open the PNG it names |
| Every event, pass and line sent to the board | `$TP/state/debug.jsonl` (`DebugLog.swift` says each kind of line) |
| Which brain a pass had | A `pass` line's `brain`, `questions` and `answers` in `debug.jsonl`. With a key the brain reads `jev:…` at a decision point (`SeatedBrain.decisions`) and `rules` elsewhere |
| How an invite ended | The `event` line of `"kind":"invite"` in `debug.jsonl`: `answered`, `missed`, `late` or `cut` |
| What Boop did, by the hour | `internal/tools/boopctl day --state-dir $TP/state` |
| What was kept | `$TP/state/transcript/`, `memory.md`, `daily-counts.jsonl`; `Boop --counts --state-dir $TP/state` |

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
| E6 | SKIP | | no BOOP_JEV_KEY |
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
| B3 | `agents`, `drawer`, `switch`, `done`, `notice`, `knock` | Pass G's pictures: who needs you, the drawer's rows, the parcels |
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
| D2 | Rig S, then each pack demo: `for n in $(ls characters/boop/demo/*.jsonl); do … --brain rules --demo pack:$(basename $n .jsonl); done`, a fresh `--state-dir` each | Exit 0 each; `boop.log` has no Moment skipped as a name the board doesn't play |
| D3 | `internal/tools/boopctl soak --pipeline --minutes 10 --vol 1` on the board | No reset, nothing left on screen, no checkpoint miss |
| D4 | `internal/tools/world_e2e.py http://localhost:8787`, with `npm run dev` in `internal/world/` | Two Boops join, see and boop each other, and leave |
| D5 | Rig S, the app up with no demo; send `{"dev":"presence",…}` lock, unlock, sleep and idle lines, and `{"dev":"along",…}` lines | The Moments `MomentRule` gives a lock and an unlock; your hands reach the board as tags only (`Hands`, `Along`); nothing of them in `transcript/` |

### E. The brain: no key, a key, and trouble

The rules must be the whole product. Jev only takes seats
(`SeatedBrain.seats`), at decision points (`SeatedBrain.decisions`).

| # | Do | Pass when | Owns it |
| --- | --- | --- | --- |
| E1 | Unset `BOOP_JEV_KEY`. Rig S, `--brain jev`, the demos `demo`, `finishes`, `the-cuss`, `there-there`, `high-five`, `lonely`, `talk-back` | Every one plays whole: moods change, finishes cheer by size, failures sulk, invites ask and pay off, asks ask, words get a reply. `debug.jsonl` shows no pass by Jev and no request left the Mac | `RulesBrain`, `RulesBrainTests`, `MoodRulesTests` |
| E2 | The same demos with `--brain rules`, then diff what the board was sent (`sent` lines) against E1 | The same Moments, in the same order | `SeatedBrain` |
| E3 | `.build/debug/boopdev eval --brain rules`: every scenario Jev would get, answered by the rules alone, free | Exit 0. Each failing scenario is one `FAIL`, with its "wanted … got …" line: there the product with no key does what the scenario calls wrong | `RulesBrain`, [EVALS.md](EVALS.md) §2 |
| E4 | `.build/debug/Boop --snapshots $TP/snap`; open `overview-no-key-*`, `settings-offline-nokey-*`, `settings-lively-*` and `overview-brain-trouble-*` | With no key: no trouble shown, and nothing says Boop is lesser. Trouble's words name the fix | `BrainTrouble`, `Snapshots.swift` |
| E5 | `BOOP_TEST_FILTER=SeatedBrain make -C internal test`, then `RulesBrain`, `Harness`, `Runtime` | Green: a slow, failing, absent or wrong Jev changes nothing a person sees | `SeatedBrainTests` |
| E6 | **(key)** `.build/debug/boopdev eval` (quick) | Every must passes; slowest pass under the deadline (`Harness.deadlineMs`) | [EVALS.md](EVALS.md) §2 |
| E7 | **(key)** Rig S, `--brain jev`, the demos of E1 | Each plays whole; Jev's id is on decision-point passes only, never on a prompt, a touch or a check-in with nothing to ask | `SeatedBrain.decisions` |
| E8 | A made-up key: `BOOP_JEV_KEY=not-a-key`, Rig S, `--brain jev`, the demo `high-five`. It sends Jev a few refused requests, which cost nothing | The demo plays as in E1, its invite asked and answered. Headless logs don't say why Jev failed: the trouble's kind and words are `RuntimeTests`' and E4's | `SeatedBrain`, `BrainTrouble.after` |
| E9 | **(key)** `.build/debug/boopdev eval --only ask --timeline` | Jev picks only among the offered actions, or none | `ActionsTests` |
| E10 | `BOOP_TEST_FILTER=FeelingsTests make -C internal test` | Green: each thing that happens moves its feeling, a good mood cushions, making up takes as much as the upset, a plain moment asks what the table asked, and no feeling means no whim | `FeelingsTests` |
| E11 | Rig S or Rig B, `--brain rules`: start a turn through `agent-hook`, then `{"dev":"advance","ms":20000}` on the socket until 30 minutes have passed | `debug.jsonl` has a `did` with a `whim` at a working check-in, at most one in 15 minutes; the board was sent a `do` with that whim's clip and the mood's face, and it ended `done`. A picture taken within a second shows the clip at the desk | `Whims`, `MomentOutput.ruled` |
| E12 | E11's run in the day (advance the clock to mid-morning first), then end the turn and advance an hour and a half in 30 s steps | A whim at an idle check-in, none while Boop dozes, none within a minute of another Moment | `Whims`, `Runtime+Buddies` |
| E13 | `.build/debug/boopdev feel DIR` on a copy of a state directory's `transcript/` | It prints the map's mood beside the feelings' own, the ask the feelings would pick at each decision point (none while busy), and the whims, and writes nothing to DIR | `Feel` |
| E14 | `BOOP_TEST_FILTER=FeelingsTests make -C internal test`, `BOOP_TEST_FILTER=InviteTests make -C internal test`, then `.build/debug/boopdev feel DIR` | Green: a small win only shows, a good one offers, a big one asks, and not twice in an hour or past 4 a day, and within 20 minutes of an offer or an ask it only shows; an offer has no word, waits 3 s, and going by it counts for nothing. The replay prints `show`, `offer` or `ask` at each decision point | `Feelings.askStep`, `InviteLedger.asking` |
| E15 | Rig S or Rig B: lock and unlock the Mac (or `PresenceDetector` events on the socket) a few times, some over 5 minutes apart; `internal/tools/boopctl sim` on a scenario with `dbg.clip` for `greet-wave`, `greet-big`, `bye-wave`, `bye-sleepy` | The `do` lines' `reply` or `clip` is one of the greeting's ways and never the same twice running; in the shots a side stretches out for `greet-wave`, `greet-big` spins, `bye-wave` slides to the edge, and `bye-sleepy` yawns and sinks; no hands | `MomentRule.Greeting`, `characters/boop/rig/clips/` |

Credit running out (HTTP 402) and a failing server can't be made on
purpose: `BrainTrouble`'s tests in `RuntimeTests` and `HarnessTests` own
them, and E4 shows their words.

### F. Asks, invites and payoffs

An ask is the **action** at a decision point: an invite, which is a pose,
one touch and a payoff (`Actions`, six of them).

| # | Do | Pass when | Owns it |
| --- | --- | --- | --- |
| F1 | Rig S, demo `high-five` | The palm comes up after the fix, the `do` carries the invite with its payoff's take (`say`), and the touch ends it `answered`. The held invite and the late payoff are the scenarios `invite-missed` and `invite-late` (a headless demo's clock doesn't move the board's) | `InviteLedger`, firmware README "The invite" |
| F2 | A script per action in `Actions.all`: reach its row of `Actions.offered`'s table (the skit and the mood), then `{"you":"accept","pose":…}` before the turn's `reply`, which would take the invite back | The pose is the action's, the touch the action's, the payoff the action's (`Skit.Invite`); `grumpy` shrugs the first stroke off | `ActionsTests`, `InviteTests`, scenarios `nose`, `pick-me-up`, `grumpy`, `back` |
| F3 | A script that leaves three invites of one pose unanswered, then earns a fourth and fifth | Every second one is skipped (`thinAfter`); the label is back (`labelBackAfter`) | `InviteLedger` |
| F4 | A script with more wins in a Boop day than `InviteLedger.mostADay` | No invite past the day's count | `InviteLedger.mostADay` |
| F5 | Needs you, a hold-to-talk and a `now` reaction, each during a pose | The invite ends `cut`, the ledger unchanged | scenario `invite-cut` |
| F8 | While an agent works: a script that would earn an ask mid-turn | No ask while you work | eval `191-no-ask-while-you-work` |
| F9 | Rig B, by hand or with the owner: answer one of each pose with a real finger | The glow is where the touch lands; the payoff is at once | L6 |
| F10 | A board that answers `hello` without the newer asks (older firmware), if one is at hand | Only the first three actions are offered (`Actions.newer`) | `ActionsTests` |

### G. Several agents

| # | Do | Pass when | Owns it |
| --- | --- | --- | --- |
| G1 | Rig S, demos `work-stream`, `handoff`, `helpers` | Two lanes side by side; a parcel for each finished agent; a mini for each helper, gone as it returns | `WorkStreamTests`, `DrawerTests`, scenarios `agents`, `stream` |
| G2 | A script: three sessions, one idle a while, one asking, one just done; then `{"you":"press"}` three times, and again 10 s later | The press order of eval `92-button-hands-over`; `--no-open` logs where each would open | `WatchTests`, eval `92` |
| G3 | A script: two sessions ask at once | The needs-you screen names one and counts the other (`more`); allowing one shows the next | `Core+Watch`, scenario `agents` |
| G4 | A script: a Claude session and a Codex one (`"agent":"codex"` header in a second script, run in turn on one state folder) | Each is named as itself, on the board and in `debug.jsonl` | `AdapterTests`, e2e fixtures `claude/`, `codex/` |
| G5 | A script with eight sessions, long project and thread names | `state` stays under the protocol's size; the drawer scrolls; names cut, never broken mid-character | `StateSnapshot` (`maxSignBytes`, `maxThreadBytes`), `CollisionTests` |
| G6 | `.build/debug/Boop --snapshots $TP/snap`; open `overview-crowded-*`, `overview-needs-you*`, `overview-*bounded*` | The Overview holds many sessions at a bounded height; the needs-you card is on top | `Snapshots.swift`, `ViewTests` |
| G7 | Two sessions finish within a second | Both finishes play, in turn (`BoopDevice.finishTTL`); none skipped | scenario `behind-a-finish` |
| G8 | Run `internal/app/tools/check-clients.sh` | Claude Code CLI, Claude Code Desktop, Codex CLI and Codex Desktop each resume, work, route to the right thread and stop. A raw Codex permission event never asks for help. | `ClientCompatibilityTests`, `CodexAttentionTests`, `ReplayTests` |
| G9 | Start with an active local Codex Desktop chat, enable recovery, let a second one finish and disable recovery | Count each turn once. A native stop wins over late reads. No recovered turn produces a finish, approval, or reward. | `CodexDesktopReaderTests`, `CodexDesktopDisplayTests` |
| G10 | Make a temporary `$TP/cjk.jsonl` from the drawer, finish, sign and card steps in B2–B3 and `cards.jsonl`. Use titles `登录测试`, `日本語のバグ` and `배송 확인`, the sign `A中あ한ｶ!`, and a long Chinese headline with Korean detail. Leave shots unpinned, update matching expectations and run `internal/tools/boopctl sim "$TP/cjk.jsonl"`. | Open the shots. The names are legible. The sign spans nine Latin columns. Wide letters do not overlap their neighbours. Both card lines end on whole characters, with `..` inside the limit when cut. | `CJKDisplayTests`, `PromptTests`, `DeviceLinkTests`, `test_face` |
| G11 | Run the isolated window check with one, five and nine desks. Try reduced motion and ten sessions with overlapping finishes. | Test desks stay local and silent. Work speeds up at two and four workers. Chat and quiet tools stay white. Success cycles through four celebrations and five breaks with a muted green check. Reduced motion skips to still tea. Failures and stops keep their own marks. A thumbnail selects its desk, the header opens its session and a row swipe reaches the tenth. Results expire within 12 seconds. A solo break yields to cards and shows. | `CrewTests`, `crew.test.mjs`, `BodyCheck` |
| G12 | Give two sessions the same title. Select each, then rename one in the agent app using a CJK title. Repeat with a saved legacy label and a later status suggestion. | The matching thread title updates in both places. The original dot and selection stay with the session ID. No other desk changes target or repeats a knock. | `CrewNameTests`, `CrewRoutingTests`, `crew.test.mjs` |
| G13 | Try three taps on the main Boop, stroke it and tap a different thumbnail. With ten isolated desks, swipe the row and tap the yellow count. | The third poke gets a grumpy face. A stroke soothes it. Thumbnails switch without petting. A waiting desk keeps its knock and timer. Only the title opens a session. Each real touch reaches care once. | `CrewTests`, `crew.test.mjs`, `BodyCheck` |
| G14 | Queue permission, feedback and plan review in three threads. Switch desks. Keep the Mac active through the repeats, then answer and switch desks. Repeat with a lock or 90 s of idle time. Return and answer. Repeat with Quiet and mute. | Each desk keeps its timer. Only the front desk sounds. Permission knocks twice and climbs at 20 s (26–30 s then 50–65 s between starts). Feedback taps once (45–60 s then 70–90 s). Plans show a document without knocks (55–70 s then 90–110 s). With normal sound and a matching card hear up to three rounds, each a ding, one specific line and an optional shared pointer. Check the correct label and no stray knock on handoff. The next desk starts its own sequence. During absence the card stays visible and silent. The next remaining round waits at least 5 s after return. No late cues after a reply. Quiet skips speech and repeated rings. Mute silences everything. | `CodexAttentionTests`, `RuntimeTests`, `crew-board.test.mjs`, listen on the Mac |
| G15 | Trigger a welcome after an absence, a quick acknowledgement and a successful finish on isolated sessions. Repeat with mute and while another request waits. | Each audible gesture uses a single cue. The worker resumes, mute stays silent and a pending request takes priority. |
| G16 | Start two Codex Desktop threads. Have the first post a structured question and continue with a tool call that goes through automatic permission review. Have the second post a question too. Answer the first and interrupt the second. | Only the first desk turns amber initially and stays amber through the tool call. Automatic review adds no approval or thank-you. Then both desks wait. The reply clears just the first desk. In a separate run, answer after a minute and listen for neutral thanks. Finish a short work turn while waiting and then send a chat reply on a third desk. When all requests clear, the held work finish gets one word in place of thanks. Interrupt clears the second without a thank-you. Neither action creates a new turn. |
| G16a | Enable Desktop approval alerts in Connections → Codex → Manage. With Accessibility granted, leave one Codex window open and a genuine Needs approval row visible for two reads. Use a unique title. Add a separate Needs input question. Dismiss the approval, scroll away and back, then clear it in Codex. Try a duplicate title and repeat with alerts off. | Only the matching desktop worker changes to an approval desk. The question keeps its identity. No duplicate ding on refresh or after dismissal. No inferred thanks. Ambiguous titles, automatic review and recovery-only chats stay silent. Questions still work with the switch off. Record the actual badge separately from a simulated status. | `CodexAttentionTests`, `SessionTrackerTests`, live Mac check |
| G16b | Connect Codex with chat recovery enabled. Turn recovery off, turn approval alerts on, repair and disconnect. Reconnect. | Recovery never grants approval access. Repair preserves both choices independently. Disconnect and reconnect leave approval alerts off. No automatic system prompt. | `Boop --snapshots`, `CodexAttentionTests` |
| G17 | In an isolated Mac simulator session, open Settings → My Boop → Call me. Check the default and eight available titles. Choose Captain and click Try three times, letting each sample finish. Test Sometimes, Always and Off across a welcome, a verified quick answer and a successful finish. Relaunch with a title selected. Repeat with a saved title outside the active pack, such as Chief. | Off is the default. Try cycles through all three samples. A supported title survives relaunch and leaves the public buddy name unchanged. Sometimes spaces eligible lines across desks. Always replaces each eligible line once with the matching face’s take. A missing match keeps the ordinary line. An archived title shows Off. Silent and muted cases stay silent. | `AddressTests`, Mac simulator. Check the speaker separately with the updated voice card. |
| G18 | In an isolated transcript, replay a recorded greeting with a `.globe.` take. Relaunch, alternate wins and hellos across two desks, and insert silent check-ins. Then interleave pickups with wins. Inspect the final recorded choices and the matching signs. Repeat on a simulator without a card. | The last 12 known spoken choices inform the next pick. Each aside rotates its sentences separately. Full welcomes are in English. Other languages appear only in brief greetings and exclamations. With ordinary alternatives, six other spoken choices separate international lines, including the original “Ciao”. A lead sound plus its word counts once. Silence counts zero. A missing voice card leaves ordinary signs available. | `SentenceRotationTests`, `VoiceTests`, `AsidesTests`, Mac simulator |
| G19 | Right-click the board, open Settings and return. Start several threads with a saved legacy grid preference. Let two tasks finish together, then let a different worker request help. Repeat with Reduce Motion. | The menu offers turning Boop over, Settings, Size and putting Boop away. The row appears automatically. Nearly simultaneous finishes share a close-up. A waiting worker takes priority. Reduce Motion suppresses automatic zoom. | `crew.test.mjs`, `--body-check`, Mac simulator |
| G20 | Queue two real requests. Leave the first unanswered and answer it during its return. Repeat with Reduce Motion and Quiet. | Each front desk gets a check-in after eight seconds, with one waiting phrase if audible and no extra ding. Only approval zooms in on the stronger knock at 20 seconds. Answers interrupt immediately. Reduce Motion prevents automatic zooms. Quiet skips speech. No missed zoom replays. | `CodexAttentionTests`, `crew.test.mjs`, `--body-check` |
| G21 | Select a working desk other than the watched one. Tap once, three times quickly, then stroke. Let a peer ask a question. Switch to that desk, then try one session and Reduce Motion. | The working body responds continuously and settles into its latest activity. Only the touched desk receives each pet. A peer’s yellow count stays visible. Its knock, timer and request survive the switch. There is no second voice, accidental open or replay of the touch. The row, solo and still poses keep their usual controls. |
| G21a | Switch desks during work, listening, two queued requests, a win, tea, failure and stop. Tap during tea. Try Reduce Motion, transitions between desks and the tenth desk alone on page two. | From the first frame every enlarged body uses the live firmware panel. The Done sign leaves the eyes visible. Only thumbnails may use captured poses in the Mac window. A failed secondary display leaves the primary board visible. | `crew-board.test.mjs`, `crew.test.mjs`, Mac WebKit |
| G22 | Try the row with two, five, nine and ten desks. Tap two thumbnails with the same title and drag a worker. Start work, finish it, and queue two questions. Remove a thread mid-touch. Try a swipe and the yellow count. | Selection follows the ID and dot colour. The gel stays blue. Working desks keep their manual order until activity changes. Oldest waiting desk takes priority. A tenth request is reachable. No stale touch, extra sound, open or approval. The single worker returns to the original live board. | `crew.test.mjs`, `BodyCheck`, Mac simulator |
| G23 | Let seat ten ask for approval, select a peer, then wait for the check-in and climb. Queue simultaneous requests and add a question during a thumbnail tap. Finish the selected worker while another waits. Test a long drag between workers on a full page and return from solo. | The check-in and climb return to the right ID. Ties follow request number. The tap gets its grace period and the outstanding request takes priority over a break. Dragging reorders workers, arrows change pages and a surviving ID keeps its dot colour. | `crew.test.mjs`, Mac simulator |
| G24 | Tap, triple-tap and stroke a typing, reading or running worker in solo and with a row. Try a tool wait, an approval and mute. | Blue bodies, a dot per thread and a pale selection line. During taps the live face responds, both paws keep moving and the key rhythm continues. Waits rest the paws and genuine alerts take priority. | `crew-board.test.mjs`, `crew.test.mjs`, Mac simulator |
| G24a | Try Soft Mechanical in Studio and on the Mac with one, three and nine working desks. Change volume, switch desks, pause work and introduce a knock. | Short muted contacts and a quiet release. The 27 desk strikes match their approved PCM. Timing and per-desk pitches persist, volume scales once, and alerts interrupt cleanly. Physical key contacts stay silent. | `crew.test.mjs`, Mac simulator, Studio |
| G24b | Poke a calm working desk twice within a second. Stroke an upset Boop. While a sad or cross sign is up, change the resting mood. Repeat with speech off and a real request. | The second tap follows the new mood, regardless of its earlier face suggestion. Comfort can soften the expression. Paws continue typing. The face matches the sign throughout its read time and then returns to the latest mood. A real request takes priority. | Swift mood and Moment tests, Crew, native behaviour and gel tests |
| G24c | In the Mac row, stroke through both ends of a sign. Drag while the front request is knocking and on a second waiting desk. Change the request while holding, start listening and try Reduce Motion. | The gel follows the stroke with no arc. The sign and knock keep their timing. A completed stroke reaches its desk once. Nothing opens or dismisses. A new request or listening ends the drag. Reduce Motion holds the pose. |
| G25 | Use a dedicated account. Open Settings → Connections from the board and menu bar. Deny Connect all for one service and approve another. Simulate leaving before approval arrives. Try Choose lists… separately. Deselect one, refresh, relaunch, add a new list, then select and deselect all. | Opening never prompts. Both windows step aside for the system prompt. Settings returns to Connections with Mail reachable after either choice. Reconnect preserves existing selections without adding lists. A late grant completes the chosen Connect all exactly once for that service. Denial and Choose lists… never enroll a group. Counts match, exclusions persist and new lists stay off. Only authorized selections supply items. No contents reach logs, board events or agent sessions. |
| G25a | With and without agents, try a timed meeting, existing alarm, moved meeting, current-user invitation, explicit cancellation and disappearance. Complete or move a timed reminder before it rings. Try an old task, a date only, an all-day event, a declined invite and a subscription. | One cue per occurrence and kind. Only a known explicit cancellation gets a neutral sign. Removed or moved items withdraw. No catch-up from old tasks or ineligible sources. Taps open only the expected app. |
| G25b | Try the first morning return twice, including a relaunch. Block it with a question, lock, call or talk. Check Quiet, mute, CJK, Reduce Motion and a missed page heartbeat. | One briefing respecting speech and mute after the greeting with upcoming counts and the next timed item. Tap for Today. A higher-priority request keeps its place. No unattended sound or stranded sign. |
| G25c | On a test account, send a fresh message after the silent scan. Leave it unread. Change Call me between Off, Your Majesty and another title. Try Cuss on, off and switched off mid-alert, Ding only, speech interrupted, a busy speaker, all five schedule signs, Quiet and a question. | Each eligible sign plays one two-note ding before optional speech. Missing recordings or disabled speech leave the ding. Quiet and mute silence both. No knock or replay on the next tick. Cuss alone controls strong language in reactions and spoken mail. Switching it off cancels explicit speech and leaves the sign available. |
| G25d | On a dedicated test account, open Mail, connect and refresh. Compare a pause with missing Automation permission. Try denial, old unread messages, a burst of new arrivals, mark read and unread, junk and trash, quit and restart Mail, lock, resume and disconnect. | The status distinguishes paused with access, permission needed and active watching. Losing permission pauses reading and keeps the Mail opt-in until Disconnect. The first check and reconnections are silent. One cue per burst, at most once every 90 seconds. No Mail launch until tap. No message content or ID reaches logs, agents, the device or saved preferences. |
| G25e | On Windows, use the packaged kit with running classic Outlook, then separately with Microsoft Graph. Test each source in isolation, together, disconnected and after desktop lock. Try a sign tap, mute, a moved event, an unread burst and a reminders-only morning. | Both providers start disconnected. No old mail on first scan or unlock. Only selected signed-in sources deliver. One audible cue per eligible sign when unmuted. Tap opens the correct folder or web app. Windows smoke tests use no account. |
| G26 | Select a reader while the Mac watches a different worker. Hold BOOT, tap a thumbnail and queue a question. Try a short press, Reduce Motion, a removed session and a failed mic. | One listening gesture on the selected worker, same dot, name and desk. Still poses use a caption. Only the host sends talk events. The question stays visible and can come forward after release. A removed thread never hands listening to another seat. | `crew.test.mjs`, `crew-board.test.mjs`, Mac simulator |
| G27 | Rename a Codex chat between tool calls, then while it waits. Try a CJK title, two projects named Architect, an old agent suggestion and a saved legacy desk name. Repeat on a linked Claude Desktop session and on a title-bearing CLI hook. | The full title refreshes. It takes priority over saved labels. Selection, marker and waiting deadline survive. No new turn or reminder. | `CrewRoutingTests`, `crew.test.mjs`, Mac simulator |
| G27a | Try short and long titles in the caption and row with three and nine desks. Tap both lines below Boop, the old title position and the keyboard. Poll the same roster, switch desks and tap a moving title beside a pending request. Try Reduce Motion and a call. | Long titles pause at both ends. Polls preserve progress. Switching or renaming restarts the caption. Only the caption opens a thread. Short titles and reduced motion stay still. The arrow opens the selected thread and the yellow badge cycles requests. | `crew.test.mjs`, Mac WebKit |
| G28 | On Standard, tap and stroke a working Boop, then try a quick run of taps and a long pause. Repeat while sad and during a waiting request. | Varied reactions, uninterrupted work, no cheerful teasing during distress. Speech rests at least 20 s between touch words. No tap approves anything. | SpectrumTests, ExpressiveVoiceTests, Crew tests, Mac simulator |
| G29 | Select a worker. Hold BOOT, ask “Hey, what are you doing?” and let Boop switch desks. Ask about another agent by name and then ask who needs you. | The local sign follows the original desk on a direct question. A missing desk never transfers to a peer. Named and fleet-wide questions use their own targets. | SpectrumTests, ReplyTests, native body check |
| G30 | In isolated settings use a synthetic key and scripted Jev. Change all four personalities, remove the key and return to Standard. Simulate a late model. | The rules answer regardless of model failure. A profile biases eligible choices only while active. No surprise paid calls, old lines from another style, extra alerts or change to Swearing. | TemperamentTests, SeatedBrainTests |
| G31 | In isolated Lively settings, supply stubbed Jev and speech clients. Save, check twice quickly, swap a key mid-check, then try missing, refused, empty, slow and over-quota responses. Compare a rejected choice, an accepted decision, a recorded clip and live playback. Advance five minutes and switch to Standard. | Saved alone never verifies. Checks are silent, use fixed samples, coalesce and never create passes. Show each outcome and fallback independently. Only actual use changes activity. Ignore old results, let recent use expire, and clear both on Standard. | `LivelyStatusTests`, `LiveSpeakerTests`, `SeatedBrainTests` |
| G31a | Try Standard and Lively at all three Mac simulator sizes. Tap the on-screen sparkle twice, then once and wait. Drag from it and from the bezel. Try listening and an incoming mail sign. Use synthetic service results and age each by five minutes. Test a long title, a question, then turn the case over. | One outlined sparkle means Standard and a cluster means Lively. Listening and mail hide the icon. The label expands on tap and closes on another tap or after three seconds. Only a bezel drag moves the case. The icon never pets Boop. The title and alert stay clear. The label on the front agrees with the overview, ages without a new request, and disappears on the back. No extra API calls. | `LivelyStatusTests`, `--body-check`, Mac simulator |
| G31b | With local stubs, confirm Jev alone, then voice. Check again, age recent use, change the tier, then reconfirm. Try both response orders, a different display name, Reduce Motion, an incoming question and tapping the sparkle during a power-up. | First success of both services per setup lights the upper-left sparkle once. A short, silent flourish surrounds the live gel. The label follows the tier name. No replay on a poll, repeat check or expiry. A tap reveals precise status. Reduce Motion keeps a still message. Requests take priority and no stale flourish plays after 12 seconds. No change to work, XP or audio. | `LivelyStatusTests`, `crew.test.mjs`, Mac simulator |
| G32 | Let one and then nine workers run. Try a happy and a low mood, a failed test, an empty search and a permission denial. Trigger a question during a hum. | Keys continue between occasional expressions. No task narration. A failed test can elicit a brief sound from its own desk. The empty search and denial cause no setback sound. A question interrupts the background. | `crew-voices.test.mjs`, `WorkStreamTests`, Mac simulator |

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
| I5 | Rig S or B, demos `talk-back`, `hush`, `the-cuss`, `high-five` | A reply speaks and shows its words; after "be quiet" faces play and nothing speaks; the cuss swears only with swearing on; a payoff says its word | `ReplyTests`, `QuietTests`, `SwearTests` |
| I6 | Replay small Moments and routine wins at several values of `spokenToday`. Check a faded recorded sentence. | The chance of a full line drops to 1 in 2 at eight spoken Moments and 1 in 4 at sixteen. A faded routine win keeps one word with sound enabled. | `AsidesTests.testTheDaysSpeechFades`, `AsidesTests.testAFadedWinKeepsOneWord` |
| I7 | A script that earns a remark (a run of three wins, the fifth win of the day) | One remark at most in `Remarks.every` skits | `RemarksTests`, `NormalsTests` |
| I8 | Rig S with an empty card: `BOOP_SIM_CARD=$TP/card` (an empty folder) before the simulator starts; demo `demo` | Nothing crashes; text shows where a take would speak; `Boop --snapshots`' `4-body-joined-no-voice` is what onboarding says | `test_voice`, `Snapshots.swift` |
| I9 | The same rig, then `internal/tools/boopctl card` through the bridge | The file lands on the card and `ping` names it | `dbg.card` |
| I10 | Rig B, the owner's ears: `boopctl takes --levels 2 6 10`, `boopctl play needs` | Each level is louder than the last; no clipping, no click at a take's end | L6 |
| I11 | Volume 0 in a `state` (`--vol 0`), any speaking demo | Silent, and the words still show | scenario `sign` |
| I12 | `BOOP_TEST_FILTER=LiveLines make -C internal test` | Green: a night's line is said once and a moment's several lines in turn, each event maps to its moments, the pick says or keeps it, the hour's budget holds, the rules say an agent's line only at a finish worth it | `LiveLinesTests` |
| I13b | The owner's ears: paste an ElevenLabs key into Settings' Speech key (Lively), with no `ELEVENLABS_API_KEY` and no key file, then pick Boop up. Then save a key with no credits left and pick it up again | The first pick-up is heard. The second is only shown; `boop.log` says "the speech key is out of credits", and the Speech key row says so in clay until a line is heard again | `LiveLinesTests.testWhyTheSpeechServiceSaidNo` |
| I13 | The owner's ears, Lively chosen in Settings with a speech key: pick Boop up, then finish a turn of a minute or more | The Mac says a line in Boop's voice within about a second while the board shows it; `boop.log` has a `full voice:` line for each decision; a second pick-up says a different line and a fourth says nothing; an agent's tests passing again and a push each get a line | L6 |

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
| J9 | The same, `{"dev":"world","to":ID,"gesture":"boop"}` more times in an hour than `WorldGestures.perHour` | Only that many Moments play | `WorldGestures` |
| J10 | Stop the fake world mid-run, then start it | "Can't reach the world right now." and no crash; it joins again by itself | `WorldLink.troubleWords` |
| J11 | `BOOP_TEST_FILTER=Closeness make -C internal test`, then `MoodRules`; `boopdev eval --brain rules` on `180` and `181` | Green: closeness builds with your time with Boop and fades slowly, lonely rests only while it's low, and work XP is multiplied by 1 to 2 | `ClosenessTests`, `MoodRulesTests`, evals `180`, `181` |
| J12 | `Boop --snapshots`; open `boop`, `boop-misses-you`, `boop-lonely`, `overview-lonely`, `world`, `world-week`, `slime-lonely`, `slime-forlorn` | The "Closeness bonus" row, the Mood card's sentence and what work earns, the lonely notice leading the card, the Today board with its crown, the week's league, and lonely's two faces | `BoopPane`, `OverviewPane`, `WorldPane` |
| J13 | A state folder seeded low (`ClosenessStore.stateKey`), Rig S, a stroke and an answered ask ten minutes apart | Boop rests lonely, each visit lifts closeness, and once the stage is content lonely ends; no bar or number shows anywhere | `Closeness`, `MoodOutput.byCloseness` |
| J14 | `BOOP_TEST_FILTER=MoodRules make -C internal test`, then `MoodMap`; `boopdev eval --brain rules --only making-up --timeline`; `Boop --snapshots` and open `overview-mood-eased`, `overview-mood-very-cross` | Green. Four pokes make Boop angry; a stroke brings grumpy with the low sign "…Try saying sorry."; a second stroke brings annoyed with a line and no tip; sorry ends it in calm; kind words then make it happy; two pokes after that get an annoyed face and it stays happy. The card's title names the level and its help says what to do next | `MoodMap`, `Runtime.moodRules`, `Asides.makingUp`, eval `194` |
| J15 | Rig S or the board: poke four times, stroke once, look at the screen and the popover; stroke twice more; then call it stupid on Talk and stroke once | The same on the real body: the face steps down a level each time, the low sign shows the line, the popover says "That helped a little", and a hurt Boop needs kind words or more than one stroke | `MomentOutput`, `OverviewPane` |

### K. Limits and budgets

| # | Do | Pass when | Owns it |
| --- | --- | --- | --- |
| K1 | `.build/debug/boopdev eval --list` | Each level's total, and today's count of `JevAllowance.dailyLimit` | [EVALS.md](EVALS.md) §2 |
| K2 | `BOOP_TEST_FILTER=Eval make -C internal test` | Green: a run over what's left is refused before any request, a run that reaches the limit stops and reports, an unreadable count refuses | `EvalTests`, `JevAllowance` |
| K4 | `BOOP_TEST_FILTER=AgentToolModel make -C internal test` | Green: the dream's question to your own agent carries `--max-budget-usd` (`AgentToolModel.budgetUSD`), no tools, no hooks | `AgentToolModelTests` |
| K5 | Rig S, `--brain jev` with no key, any long demo; count requests | None: no key, nothing leaves (README, "What leaves your Mac") | `JevKey` |
| K6 | **(key)** E7's run: count Jev's passes in `debug.jsonl` against the demo's decision points | One request a decision point, a retry inside the deadline at most; none at other passes | `SeatedBrain.decisions`, `JevBrainTests` |
| K7 | `(cd internal/world && npm test)` already ran in A6; read its rate-limit tests' names | A 429 with its wait is honoured by the Mac (`WorldLink`, the `.status(429, …)` branch) | `WorldTests` |
| K8 | `boop.log` after any run | `steering: over budget` never appears (`Steering.overBudget`) | `PromptTests` |
| K9 | Any `state` in `debug.jsonl`'s `sent` lines, G5's above all | Each under the protocol's 512 bytes | [linkkit/SPEC.md](../linkkit/SPEC.md) §9 |

### L. The Mac app: tabs, Settings, onboarding

An agent checks the look from pictures and the behaviour headless. Clicks
in the real popover need the owner, or the app with Boop on the screen
and screen control (L9).

| # | Do | Pass when | Owns it |
| --- | --- | --- | --- |
| L1 | `.build/debug/Boop --snapshots $TP/snap` | Exit 0: it fails by itself on low contrast, a clipped value, a moved onboarding frame ([VERIFICATION.md](VERIFICATION.md) L0, "The Mac app's look") | `Snapshots.swift` |
| L2 | Open every `overview-*` PNG, the Now tab in each state its name says, light and dark | One fixed size; mood first; nothing clipped; no debug data; the words follow CLAUDE.md "The UI's words" | `OverviewPane`, `PopoverTextTests` |
| L3 | Open `boop-*`, `world-*`, `memory*` | The Boop tab, the World tab and Memory in each state the names say | `BoopPane`, `WorldPane`, `MemoryPane` |
| L4 | Inspect light and dark settings snapshots, including setup and repair. | Only My Boop, Sound & Display and Connections in the sidebar. My Boop opens Lively services and App & Privacy. Sound & Display has one Cuss switch. Connections groups both agents and all three apps. | `SettingsPane`, `CalendarReview`, `Snapshots.checkSettings` |
| L4a | On a test profile open Settings via the menu bar and board. Resize, switch apps, reopen, close with ⌘W. Connect Codex, opt out and repair. Reconnect with the option cleared. | One normal window stays live with the popover closed. New setup offers running chats, selected by default. Existing choices survive updates and repairs. No agent or app access changes just from opening Settings. | Mac app and isolated `--snapshots` checks |
| L4b | Open My Boop → Boop, follow its memory link and go back. Compare with the menu-bar Boop tab. Open World from both surfaces and switch between Today and This week. Inspect a buddy card, close one window and then the other. | Mood, level, streaks, medals, XP rings, notes, gestures and arrivals keep their original views. The profile and league stay live while either World view remains open. My Boop alone does not fetch the league. | Isolated snapshots, WorldTests, GrowthTests, ClosenessTests, MoodRulesTests and MoodMapTests |
| L5 | Open `onboarding-*`, every act and state | Each act's frame at one height; the no-board, Bluetooth-off, no-voice and mic-refused states read kindly | `OnboardingTests`, `Onboarding/` |
| L6 | Hooks, on a temporary home: `.build/debug/boopdev hooks install --home $TP/home`, `status`, `remove`, for `claude` and `codex` | Install adds only Boop's entries, status is healthy, remove takes out only Boop's and leaves another app's | `HookBackupTests`, `UninstallTests`, agent-hooks' tests |
| L7 | Settings' switches, headless: for each of `AppSettings`' keys, run its tests (`Swear`, `Quiet`, `Along`, `Presence`, `CardInstaller`, `LoginItem`, `Rename`, `Keychain`, `Uninstall`, `Memory`) with `BOOP_TEST_FILTER` | Green | the test of each name |
| L8 | `--talk quiet` against `--talk normal`, the demo `demo` | Quiet says less (eval `122-quiet-says-little`), and shows as much | `QuietTests` |
| L9 | `make bundle`; open `.build/Boop.app --state-dir $TP/app` with screen control, choose "No board? Put me on your screen" in onboarding's act 4, finish onboarding, then click through each tab and each Settings row | Every row does what its label says; a switch survives a relaunch; Forget asks first; Rename saves; "On your screen" switches bodies; no Bluetooth prompt comes. `SKIP` without screen control | [simulator/README.md](../simulator/README.md), "On your screen" |
| L10 | Memory: `{"dev":"dream_preview"}` then `{"dev":"dream_now"}` after a demo with talk | The preview keeps nothing; the dream writes `memory.md` and `memory-days.json`; no secret from the script is in either | `MemoryPipelineTests`, `WrittenMemoryTests`, the scrubber's corpora |
| L14 | Bug reports: `BOOP_TEST_FILTER=BugReport make -C internal test`; then Rig S and `{"dev":"report","zip":true,"note":"a test"}` | Green; `boop.log` says `report: zipped …/bug-reports/boop-bug-report-….zip`; the zip holds `about.json` with the note, `note.txt`, `debug.jsonl`, `boop.log`, the memory files and `files.txt`. `Boop --snapshots`: `bug-report-*` show the window writing, ready to email and failed | `BugReportTests` |
| L11 | `.build/debug/Boop --counts --state-dir $TP/state` | Numbers and dates only | `DailyCountsTests` |
| L12 | Push-to-talk with no mic: `{"dev":"listen","on":true}`, `{"dev":"said","words":"how is it going"}` | Listening shows on the board; the reply is a `status` with what the agents are doing | `ReplyTests`, evals `126`, `127` |
| L13 | The agent's cards: `BOOP_TEST_FILTER=Cards make -C internal test`, `Show`, `CardInstaller`; scenario `cards` | Green; a card reaches the screen and the transcript, never the brain | `CardsTests`, `app/BoopCards/` |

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
| O6 | The app of L9 on your screen with its sound on, a Core Audio list of the apps playing sound beside it (a few lines of Swift over `kAudioHardwarePropertyProcessObjectList`); then a second app playing sound (`afplay -v 0.02` a system sound, a few times over) | Boop's own sound never counts as your music: its WebKit process (`com.apple.WebKit.GPU`) is on the list while it speaks, and `AlongSignals` reads no sound for it after the first second. The other app's sound counts at once, and music shows after `Along.soundOnMs` | `AlongSignals.swift` (`OwnSound`) |

## 5. How much to run

**For a change or a pull request:** a few cases, picked by what changed.
Run the cases of the rows that fit, not whole passes, once, and name the
ones that ran in the commit message or pull request. Skip a case that
needs the board when the change can't reach the board.

| Changed | Pick from |
| --- | --- |
| Anything | `make -C internal quick` while working, A1 before a push |
| `firmware/`, `characters/boop/` art or rig, `linkkit/device/` | B, C, D1, F1, I3 |
| `app/BoopKit/Core/`, `Outputs/`, `Brains/` | D2, E1 to E5, F, G, H |
| The steering files, prompts | E, and E6 with a key |
| `Voice/`, the voice file, `signs.md`, `replies.md` | I |
| `Growth`, `World/`, `internal/world/` | J, D4 |
| `app/Boop/Views/` | L |
| `app/Boop/BoardWindow.swift`, `OnScreenBody.swift`, `simulator/web/`, `simulator/core/` | O1 to O3, A7 |
| `app/Boop/AlongSignals.swift` | O6 |
| `VERSION`, `app/tools/`, `internal/skills/release/` | M |

**The nightly, when the owner asks for a test pass:** every pass, in
order, A to O, then again, for as long as the owner said (a night, a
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
