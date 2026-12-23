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

Five docs are the core. Read these, in this order, as far as the task needs:

| To know | Read |
| --- | --- |
| What Boop is and how to run it | [README.md](README.md) |
| The rules for working here | this file |
| The whole project on one page: the vision, how Boop behaves (Doing, Mood, Moment), the UI guidelines, the architecture, the rules, the status and what's next | [documentation/wiki.html](documentation/wiki.html) |
| The words to use | [documentation/words.md](documentation/words.md) |
| How everything is checked, every make target and tool | [internal/VERIFICATION.md](internal/VERIFICATION.md) |

Everything else is a reference beside the code it describes, and the wiki's
last part lists them: [characters/CHARACTER.md](characters/CHARACTER.md) for
what the pack holds, [CONTRIBUTING.md](CONTRIBUTING.md) for setting up a Mac and the packages'
repositories, each folder's
`README.md` (`firmware/`, `simulator/`, `linkkit/`, `internal/world/`, the
Studio, the tools), [internal/EVALS.md](internal/EVALS.md) for the evals,
[internal/TESTPASS.md](internal/TESTPASS.md) for the nightly test pass, and
the gel's rule book in `characters/boop/design/slime-blob/`. The board's
exact layout is [documentation/design/screen-guide.md](documentation/design/screen-guide.md).
There is no `plan/` folder: what's built is in the wiki's parts 3 to 5, and
what's next is its part 7.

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
| `documentation/`, `landing/` | The wiki, the screen guide, the words and media; the landing page, a repository of its own that this one ignores |

What ships never depends on `internal/`, and `make -C internal build` fails
if a Swift target imports one it doesn't declare. The packages depend on
nothing of Boop's. Delete code that nothing uses; git keeps it. When a whole idea goes, keep one document of it in `.archive/` (what it was, how it worked, examples, why it went), never its code.

## Commands

The root `Makefile` has only what the owner runs: `dev`, `bundle`, `demo`,
`flash`, `eval` and `clean`. Keep it that short: anything for agents, tests
or tools goes in `internal/Makefile`. `make dev` uses Bluetooth, so it's
the owner's. For agents:

```sh
git submodule update --init                           # first, in every new worktree
make -C internal build                                # everything Swift
make -C internal quick                                # while you work: the Swift and firmware tests, 2.5 to 3.5 min
make -C internal check                                # the tests that need no board or camera; not the board's build
make -C internal boards                               # the board's firmware, as CI builds it
make -C internal test                                 # the Swift tests
.build/debug/Boop --headless --state-dir DIR --debug  # the whole runtime with no UI or Bluetooth
.build/debug/Boop --snapshots DIR                     # the popover and onboarding as PNGs, then exits
make -C internal body                                 # Boop's body on the screen, in its real window, worked as a hand would
.build/debug/Boop --counts --state-dir DIR            # the daily counts' summary, numbers only, then exits
make -C internal demos                                # records each new or changed demo script
```

The evals run on the rules brain, with no key and no network
([internal/EVALS.md](internal/EVALS.md) §2). The mind's live test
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
- The mirror and the page of Boop's body on the screen are built with
  Emscripten (`brew install emscripten`) when they're stale. With none, a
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
[the wiki](documentation/wiki.html#model):
Boop shows three layers, **Doing**, **Mood** and **Moment**, and says
things on three channels, **voice**, **sign** and **narration**.

## Architecture rules

The rules that are easy to break, in full in
[the wiki](documentation/wiki.html#rules):

- Decisions and effects are separate: core and brain decide, outputs act.
- Everything goes through the transcript.
- The packages stay apart, and the harness is generic.
- Only Voice knows what Boop can say; only the memory store touches the
  memory files (`IDENTITY.md`, `MEMORY.md`, `MOOD.md`, `memory/<day>.md`),
  and the dream writes `MEMORY.md` again in one question to the person's
  own agent tool, whose judgement is the pack's `dream.md` (`DreamWrite`);
  only LinkKit knows Bluetooth or USB.
- The brain is never on the screen's path, and answers multiple choice only.
- The steering files are read-only at runtime.
- No code, commands, tool output, file contents or agent transcripts go
  to the brain: only readings, and your words to Boop. An agent's card
  and its offered lines go to the screen and the transcript, never to the
  brain. A note (the mind's, or an agent's over `boop-cards`) goes to the
  day's notes, which only the dream reads. What goes the other way, Boop's brief to
  the agent (`AgentBrief`), carries Boop's personality, mood and memory.
- Your hands and what else Boop notices of you at the Mac reach the board
  as tags and `ptr` (`Hands`, `Along`): that you type, scroll or listen,
  never what. Only a call, music and speaking starting and ending are
  events too, `signal`s in the transcript (`AlongSource`); the fast
  readings (your hands, scrolling, the pointer) never are. Nothing of
  either for the world or the daily counts. One exception, and only it:
  music on keeps Boop from dozing off and ends a nap (`Core.along`), a
  change of Doing alone.
- The world gets only `World.State`'s fields (`WorldTests` pins them): the
  buddy's name and level, its UTC offset, one of six activities,
  counts, its days in a row and its colour. Nothing before onboarding's world screen.
- "Needs you" and the screen priority are plain rules in the core.
- Codex's pre-routing permission hook is not human attention. Only a
  verified human-facing source may set `requiresUserInput` on its event;
  hook-only Codex approval alerts are unavailable. Do not infer an answer
  or play quick thanks from an unverified request, including on replay.
- The four client paths (Claude Code and Codex, CLI and desktop) share
  AgentHooks, the adapter and TurnMode. Keep Claude's context argument
  off the reviewed Codex command. A successful install is distinct from
  a real event received since launch. Run `internal/app/tools/check-clients.sh`.
- Codex Desktop recovery is opt-in, local and display-only. Keep history
  reads off the runtime queue, preserve native events, and never synthesize
  transcript entries, model context, approvals, finishes, or XP from a poll.
- The rules are the brain, and always answer (`RulesBrain`, `Actions`):
  no hosted model takes their place. A Moment's move and size, and the
  whole Moment at your lock or unlock, a working check-in and a boop from
  the world, are plain rules in one place (`MomentRule`), and so are when
  a Moment speaks (`Skits`) and which one thing an idle check-in may hold
  up (`IdleBeat`). What Boop notices of your day is the same: a source
  only reports (`SignalSource`), the rules pick a noticing and its line
  by labels and counts, never by a source's name (`Noticings`), and
  small talk is said or kept by the feelings alone (`Feelings.speaks`).
- The mind (`LiveMind`) is a writer and a reader on the person's own
  agent tool, never the brain: it gets the transcript's rows that the brain
  reads, and with them, for it alone, what each turn was about
  (`TurnDigest`): the start of your prompt and of the agent's last message,
  and at a turn worth words more of both, the agent's cards' words and its
  recap, all scrubbed and with no code, never in the transcript or the
  memory. It gets the mood's own steering (`steering/mood/`) when the mood
  changes. The
  rules react at once with face and motion and still decide the mood and
  when Boop may speak, and its session has no tools, hooks or MCP
  servers. It is woken at what is important or unusual
  (`MindPage.moment`). Where it can speak aloud (`Runtime.oneVoice`),
  every word and sound of Boop's voice is the mind's: the rules' Moment
  carries no take and no words of Boop's (`MomentOutput.oneVoice`), and
  wakes the mind where it would have spoken, the routine only as often
  as the routine rule lets it (`Asides.routineSays`). Whether a moment
  gets the mind's words is the feelings brain's speaking head's answer
  (`Feelings.Speaking`), asked of the brain as `react.speak` and read
  off the transcript alone: no timer or hourly count of lines is behind it.
  What Boop notices and your alerts are worded the same way: the rules
  decide that Boop notices, its face and the card; the mind gets only
  their facts (a category, a count, minutes until: `MindPage.noticed`,
  `MindPage.yourAlert`), never an app, a title or a message's words, and no
  recorded take plays, but your alert's where the mind fails it; a noticing
  plays only when the speaking head gives it words. A reminder of a
  request that waits on you is the one moment never left silent: in
  live speech the mind writes it, and with no line in 8 s the recorded
  nudge plays and the late line is dropped; with recorded takes the
  nudge plays at once (`Core.Reminder`, `Runtime.mindRemind`); neither
  plays if you left or another agent came in front meanwhile
  (`Core.reminded`). In live speech the lines about the front agent's
  work are the mind's too (`Runtime.mindWork`), told the kind of work
  alone; else the Mac window's recorded ones play. The mind's line is
  said by the tier's speaker, live speech or the recorded take that
  matches it (`TakeLadder`), with a short form
  on the sign (`MindPage.short`); its reading of your words is one of a few tags
  (`MindPage.Heard`).
- The device renders, reports and decides when a Moment plays, never what
  Boop does.
- The Mac's face is the board's firmware: the mirror is built from
  it, not checked in (`firmware/tools/mirror.sh`, which the builds run).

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
  together: `documentation/wiki.html` (its status table too), `documentation/words.md`,
  `characters/CHARACTER.md`, `internal/VERIFICATION.md`, `internal/EVALS.md`,
  and the README of the package or folder you changed.
- Every feature added, changed or removed updates its cases in
  [internal/TESTPASS.md](internal/TESTPASS.md) in that same commit: a
  feature with no case there isn't finished.
- Say each fact once, in the code where it can. Comments explain, they
  don't cite docs that might move.
- Removed code takes its docs with it.
- A plan lives in the wiki's part 7 until it is built, then moves into the
  part that describes it. The wiki links to a reference and never copies it.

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
