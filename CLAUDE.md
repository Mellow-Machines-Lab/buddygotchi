# Boop Agent Instructions

These instructions apply to the whole repo. `AGENTS.md` is a link to
`CLAUDE.md`: edit `CLAUDE.md` only. It's
an index: each fact lives in the doc it points to.

## What Boop is

Boop is a small desk creature with a personality of its own that watches
your Claude Code and Codex agents. It grunts, huffs and says the odd word,
tells you when an agent needs your approval on the Mac, and celebrates
work that earns it. It never approves anything. A Mac app does the thinking; a
cheap ESP32 board with a screen is the body.

## Where to read

Two guides explain Boop, and each fact is in one of them.
**[product.md](documentation/product.md)** is what to expect from Boop, seen
from the outside. **[architecture.md](documentation/architecture.md)** is how
it is built, and why. Read the chapter to understand a thing, and its
reference, beside the code, before you change it.
[documentation/README.md](documentation/README.md) is the same list for people.

| Topic | The chapter | The reference, for a change |
| --- | --- | --- |
| What Boop is, and a day with it | [product.md](documentation/product.md#what) | [README.md](README.md): how to run it |
| How Boop behaves: Doing, Mood, Moment, the three speeds, words, agents, XP | [product.md](documentation/product.md#behaviour) | [CHARACTER.md](characters/CHARACTER.md): a mood, a line, a soul, a take, a face, a clip |
| What you see: the board, the Mac app, setup | [product.md](documentation/product.md#ui) | [screen-guide.md](documentation/design/screen-guide.md): what the board shows, and where. `characters/boop/design/slime-blob/`: how the gel moves |
| What Boop notices, its alerts, integrations and permissions | [product.md](documentation/product.md#signals) | [CHARACTER.md](characters/CHARACTER.md): the noticings' lines |
| What leaves the Mac, and forgetting | [product.md](documentation/product.md#privacy) | |
| How it is built: an event followed to the screen, the decisions, the rules | [architecture.md](documentation/architecture.md) | [app/README.md](app/README.md): which file does what in the Mac app, and its tests. The firmware, the simulator, the world: that folder's `README.md`. The link: [linkkit/SPEC.md](linkkit/SPEC.md) |
| What goes in: hooks, the card tools, signals | [architecture.md](documentation/architecture.md#inputs) | [app/README.md](app/README.md) |
| The words to use | [words.md](documentation/words.md) | |
| Where it stands, and what is next | [status.md](documentation/status.md) | |
| How everything is checked, every make target and tool | [VERIFICATION.md](internal/VERIFICATION.md) | [EVALS.md](internal/EVALS.md): the brain's choices. [TESTPASS.md](internal/TESTPASS.md): the test pass |
| Your Mac's setup, the packages' repositories | [CONTRIBUTING.md](CONTRIBUTING.md) | |

`documentation/product.html` and `architecture.html` are the guides as designed
pages. They are made from the Markdown (`make -C internal guides`), so never
read or edit them.

## Repo layout

| Path | What it is |
| --- | --- |
| `app/` | What ships on the Mac: the menu-bar app (`Boop`) and `BoopKit`, with the world's client in `app/BoopKit/World/`, and `boop-cards`, the tool server agents hand Boop cards through (`app/BoopCards/`) |
| `firmware/` | PlatformIO firmware for the board |
| `linkkit/` | The device link, a package of its own: protocol, host library, device library ([SPEC](linkkit/SPEC.md)) |
| `agent-hooks/`, `mellowharness/` | Submodules: reading agents' hooks, and the brain's harness. Each depends on nothing else here |
| `characters/` | The pack contract, `charactergen.py`, the Studio, and the character's pack itself, `characters/boop/`: the gel slime's words, art, firmware, sounds and evals |
| `simulator/` | The board with no board, for development, tests and demos |
| `internal/` | Everything that doesn't ship: tests, evals, `boopdev`, tools (`boopctl`), skills ([README](internal/README.md)) |
| `internal/world/` | The world's server: Hono on Vercel, Postgres, PGlite in its tests (`npm test` there; [README](internal/world/README.md)) |
| `documentation/`, `landing/` | The two guides, the screen guide, the words and media; the landing page, a repository of its own that this one ignores |

What ships never depends on `internal/`, and `make -C internal build` fails
if a Swift target imports one it doesn't declare. The packages depend on
nothing of Boop's. Delete code that nothing uses; git keeps it. When a whole
idea goes, keep one document of it in `.archive/` (what it was, how it worked,
examples, why it went), never its code.

## Commands

The root `Makefile` has only what the owner runs: `dev`, `bundle`, `demo`,
`flash`, `eval` and `clean`. Keep it that short: anything for agents, tests
or tools goes in `internal/Makefile`. `make dev` uses Bluetooth, so it's
the owner's. For agents:

```sh
git submodule update --init                           # first, in every new worktree
make -C internal build                                # everything Swift
make -C internal quick                                # while you work: the Swift and firmware tests, 2.5 to 3.5 min
make -C internal behaviour                            # everything Boop does in the eval scenarios, against its recording
make -C internal check                                # the tests that need no board or camera; not the board's build
make -C internal boards                               # the board's firmware, as CI builds it
make -C internal test                                 # the Swift tests
.build/debug/Boop --headless --state-dir DIR --debug  # the whole runtime with no UI or Bluetooth
.build/debug/Boop --snapshots DIR                     # the Mac's window, stack and onboarding as PNGs, then exits
make -C internal body                                 # the stack and Boop's body on the screen, in their real windows, worked as a hand would
.build/debug/Boop --counts --state-dir DIR            # the daily counts' summary, numbers only, then exits
make -C internal demos                                # records each new or changed demo script
```

The evals run on the rules brain, with no key and no network
([internal/EVALS.md](internal/EVALS.md) §2). The writer's live test
(`BOOP_MIND_LIVE`) spends the owner's plan: run it only when asked.

A demo's recording is made when the demo is wanted (`make -C internal
demos`, `ALL=1` for every one, then commit the pack's `demo/recordings/`):
no check fails on a stale one, and `simulator/tools/demos.py check` lists them.

## Environment notes

- No Xcode, so bare `swift test` runs nothing of Boop's: use `make -C internal test`.
- `@State` doesn't compile here: write `@ViewState` (`app/Boop/Views/ViewState.swift`).
- A SwiftPM failure before compiling, with module-cache errors, wants a
  rerun outside the sandbox, not a look at the source.
- Never read the Keychain from an agent shell, and don't go looking for
  the speech key. `Boop --headless` reads none.
- Firmware C++ style is `firmware/.clang-format`; format new and rewritten
  files with `/Library/Developer/CommandLineTools/usr/bin/clang-format -i`.
- Call PlatformIO through `firmware/tools/pio.sh` (the make targets do).
- The build's scripts run on `/usr/bin/python3` (3.9): keep them to it. The
  tools use `internal/tools/.venv`, which `boopctl` makes.
- The Boop the Mac app shows, on the screen and in its own windows, is
  built with Emscripten (`brew install emscripten`) when it's stale. With none, a
  debug build warns and goes on, with no face in the popover and no body
  on the screen; `make bundle` and `make -C internal mirror` fail.
- Other sessions share the board: USB work takes its lock, `boopctl board`
  says who has it, `boopctl board hold -- CMD` keeps it.
- A worktree is removed once its branch is merged into main
  (`git worktree remove`, then `git branch -d`), so `.claude/worktrees/`
  holds only work in progress.
- A Unix socket's path has room for 103 bytes: give `Boop --headless` a
  short state directory, under `/tmp`.

## Repositories

Boop is three public repositories; the steps for working across them are in
[CONTRIBUTING.md](CONTRIBUTING.md#working-across-the-repositories).

| Repository | Here at | What goes in it |
| --- | --- | --- |
| Mellow-Machines-Lab/buddygotchi | the root | Boop's engine, LinkKit, the character's pack, tools, tests and docs |
| Mellow-Machines-Lab/AgentHooks | `agent-hooks/` | Reading agents' hooks. Nothing of Boop |
| Mellow-Machines-Lab/MellowHarness | `mellowharness/` | The generic multiple-choice brain. Nothing of Boop |

Boop is one character, the gel slime, on one board, the AMOLED
(`amoled206`), and its pack is here, in `characters/boop/`: a change to
what Boop does or draws is one commit in this repository. The pack came
from Mellow-Machines-Lab/SlimeBuddy (its `main-v2` at `a96500c`), which
keeps its history and takes no more changes.

- Anything another app could use about hooks goes in AgentHooks, about a
  personality brain in MellowHarness.
- A change that spans repositories lands in a package first, then here.
  Never commit a pointer to a commit that isn't pushed.
- Every repository squash-merges. **Only the owner pushes, tags or
  force-pushes, or says to.**

## Never do these

- **Don't launch the Boop app with Bluetooth, or run `bleak`, from an agent
  shell.** macOS kills the process on its first Bluetooth use. For live
  checks, use USB: `.build/debug/linkkit-bridge` plus
  `Boop --headless --state-dir DIR --link usb:$TMPDIR/linkkit-bridge.sock`
  ([internal/VERIFICATION.md](internal/VERIFICATION.md) L4). Ask the owner to run
  `make dev` for Bluetooth.
- **Don't modify `~/.claude`, `~/.codex`, or the everyday app's state from
  tests.** Use a temporary `HOME` and isolated state directories, and give
  the installers `--home` too: `NSHomeDirectory()` ignores `HOME`.
- **Don't let Boop approve, deny or block anything an agent does.** Hooks
  only report, and they fail open.
- **Don't use the webcam unless the owner asks** (below).

## Words

One concept, one word, in code, comments, the prompt and docs. Wire and
on-disk keys keep their names. The table of words is
[documentation/words.md](documentation/words.md): read it before you name
something new or write text a person reads, and add a row only for a new
concept. The model the words name is in
[how Boop behaves](documentation/product.md#model):
Boop shows three layers, **Doing**, **Mood** and **Moment**, and says
things on three channels, **voice**, **sign** and **narration**.

## Architecture rules

[architecture.md](documentation/architecture.md#rules) has these in full, with the reasons
and the code's names. Read it before you change the core, the page, a decision,
the writer, the hooks or the link.

- Decisions and effects are separate: core and the decisions decide, outputs
  act.
- Everything goes through the transcript, and each kind of row has a strict
  shape.
- Whoever decides or writes reads one page, filled from a template beside
  the souls. A decision is one file in `app/BoopKit/Decision/Decisions/`.
- The packages stay apart, and the harness is generic.
- Only Voice knows what Boop can say, only the memory store touches the
  memory files, and only LinkKit knows Bluetooth or USB.
- The rules decide by default, and always answer. Another decision model may
  answer the same questions, hosted or not, and the rules' answer stands
  when it is late or wrong. None is ever on the screen's path, and each
  answers multiple choice only.
- The writer only writes words and reads yours, on the person's own agent
  tool. It never picks the mood, an action or whether Boop may speak.
- No code, commands, tool output, file contents or agent transcripts go to
  a decision model: only readings, and your words to Boop. An agent's card
  never goes to it. The writer also gets the turn digest, scrubbed and with
  no code.
- One event gets one Moment: the rules fill its reflex, the decisions its
  thought. Never send a second one to add words to the first.
- Only `MomentPlayer` plays a Moment and its sound. A recorded line is never
  untrue: its label says what must hold.
- What Boop notices of you at the Mac is that you type, scroll or listen,
  never what. None of it goes to the world or the daily counts.
- The world gets only `World.State`'s fields (`WorldTests` pins them), and
  nothing before "Let's go!" on setup's last step.
- The steering files are read-only at runtime.
- Codex's pre-routing permission hook is not human attention: only a
  verified human-facing source may set `requiresUserInput`. Codex Desktop
  recovery is display-only: it never makes transcript entries, approvals,
  finishes or XP. An approval seen in Codex's sidebar (opt-in, through
  Accessibility) is display-only too: no click, no chat text, no inferred
  answer, nothing to the transcript or a model.
- The four client paths share AgentHooks, the adapter and TurnMode. After a
  change there, run `internal/app/tools/check-clients.sh`.
- The device renders, reports and decides when a Moment plays, never what
  Boop does.
- The Mac's face is the board's firmware, one build of it for every window
  (`app/tools/simulator.sh`, which the builds run; not checked in). With
  Boop on the screen, the popover shows that very Boop, never a second one.

## The UI's words

Every string a person reads, on the Mac or the board: short and warm, with
no numbers that aren't needed. Talk like a friend, not a manual: "82
today. Fill the ring and you're done for the day," not "A full ring is
100. More doesn't count." No game jargon but XP, the one unit people see, and no exclamation spam.

## Docs

The code is the source of truth. Docs are updated once per finished
feature, in one commit at its end, not in every commit. This keeps a
behavior change small.

- In the same commit, fix only what would mislead the next agent at once:
  a command in this file that no longer runs as written, or a rule here
  that is no longer true.
- At a feature's end, grep the docs for what changed and update them
  together: the guide's chapter and its reference (the table above),
  `documentation/status.md`, `documentation/words.md`, and the README of the
  package or folder you changed. Then run `make -C internal guides`.
- Every feature added, changed or removed updates its cases in
  [internal/TESTPASS.md](internal/TESTPASS.md) in that same commit: a
  feature with no case there isn't finished.
- Say each fact once, in the code where it can. Comments explain, they
  don't cite docs that might move. What a person meets goes in `product.md`,
  what happens inside goes in `architecture.md`, and never in both. The README's
  "What leaves your Mac" is a summary of `product.md`'s: keep it true.
- Write docs to be read fast: short sentences, the point first, a table for
  rules, a small diagram for a flow, and one worked example with real values.
  Replace old text, don't add beside it.
- Tests read the docs (`internal/tools/tests/test_docs.py`): every link leads
  somewhere, every code name in backticks is still in the code, and the
  guides' pages are fresh. Others read `characters/CHARACTER.md` §9's state table and
  `internal/VERIFICATION.md`'s tool list. Code cites `CHARACTER.md`'s section
  numbers, and the guides' and the screen guide's headings, so keep them.
- Removed code takes its docs with it.
- A plan lives in `documentation/status.md` until it is built, then moves into
  the guide that describes it. There is no `plan/` folder. A page links to a
  reference and never copies it.

## Checking your work

Use the loop in [internal/VERIFICATION.md](internal/VERIFICATION.md) §1, and
report only checks that actually ran and passed, in the commit message or
pull request. Before trusting anything that depends on hooks, run the
`doctor` skill. Webcam verification only when the owner asks.

[internal/TESTPASS.md](internal/TESTPASS.md) is the agent-run test pass.
Its full run is a nightly that takes hours and holds the board: start it
only when the owner asks for a test pass (the `test-pass` skill). For a
change or a pull request, run at most the few cases its §5 picks for
what changed. The `nightly` skill is that run with fixes: test, fix and
test again on a branch of its own, also only when the owner asks.

The `tune` skill is for behaviour: it reads a day of the owner's real use,
tries small fixes in the steering files, and gives the owner a page to
accept or reject each one. It changes nothing before that answer. Run it
only when the owner asks.

A change to what Boop does runs `make -C internal behaviour`. Read every
line that differs: one you didn't mean is a regression. When all are
meant, record it (`RECORD=1`) in the same commit
([internal/EVALS.md](internal/EVALS.md) §6).
