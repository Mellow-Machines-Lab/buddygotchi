# Demos

Updated 2026-11-25. A demo is a short, scripted stretch of work that a
character lives through: an agent gets a task, you poke and talk to
Boop, and it reacts. Use demos to record videos, to show
Boop off, and to check that everything works end to end.

One script plays two ways: in the simulator's page and on a real board.
The script is the same in each.

## Write one

1. Make `characters/<pack>/demo/<name>.jsonl`. Copy a short one to
   start, such as `characters/boop/demo/dismiss.jsonl`.
2. Write one step, a line of the file, for each thing that happens
   (below).
3. Check it: `.build/debug/boopdev check` (after `make -C internal build`). It
   names each step the pack can't play, and the choices it can.
4. Record it: `make -C internal demos`. It records every demo whose
   script has changed since its recording, or has none, into
   `characters/<pack>/demo/recordings/<name>.json` (below, The same every
   time). Commit the recording with the script. No check fails on a
   stale one: `simulator/tools/demos.py check` lists them.
5. Watch it: `make demo NAME=<name>`.

This is all of Boop's `dismiss.jsonl`:

```json
// Twenty-five seconds: not now. The agent asks to run a command while
// you're busy with something else, and its request waits on the needs-you screen.
// You hold a finger on it for a second: it goes, though the agent still
// waits, a parcel in the line under the face. You allow it on the Mac a
// little later, and when the agent asks again, the screen comes back.
{"demo": 1, "title": "Not now"}
{"agent": "prompt", "text": "Set up the local database"}
{"brain": {"react.face": "curious"}}
{"agent": "run", "cmd": "brew install postgresql", "about": "Install Postgres", "ask": 8, "waits": true, "after": 1}
{"you": "hold", "after": 3, "note": "You hold a finger on the needs-you screen: not now"}
{"agent": "run", "cmd": "createdb app_dev", "about": "Create the database", "ask": 4, "after": 6}
{"agent": "reply", "text": "Postgres is installed and app_dev is created.", "after": 1}
{"brain": {"react.face": "pleased"}}
```

## Steps

Each line of the file is one JSON object. A line that starts with `//`
is a comment. The first line may be a header: `{"demo": 1, "title": "…"}`, and
`"agent": "codex"` if the script is Codex's (Claude is the default), and
`"start": "2026-10-31T09:00"` to start the demo's clock at that date and
time on the Mac playing it (a morning, a Friday, a holiday).

Every other line is a step, by one of three: the agent, you, or
Boop's brain.

| Step | What it does | Keys |
| --- | --- | --- |
| `{"agent": "prompt"}` | You give the agent its task | `text`; `reading`, what Apple Intelligence would make of it (`kind`, `tone`, `phrases`), so it reads the same on any Mac |
| `{"agent": "read"}` | The agent reads a file | `file` |
| `{"agent": "edit"}` | The agent edits a file: its size in lines, as agent-hook counts it from `old` and `new`, is the work stream's word (`edit +2 -140`) | `file`, `old`, `new` |
| `{"agent": "run"}` | The agent runs a command, tagged as agent-hook tags it (a check's topic, or `inspect` for one that only looks) | `cmd`, `about` (what it's for), `fails` (true or false), `ask` (it asks you first, and you allow it after this many seconds), `waits` (true: the step ends as it asks, and the steps after it play while it waits, such as a `hold`) |
| `{"agent": "todo"}` | The agent writes its to-do list (Claude's `TodoWrite`, Codex's `update_plan`): the line under the face counts it | `todos`, done of all (`"2/4"`) |
| `{"agent": "review"}` | The agent sends a helper until a `reply` `"by": "reviewer"` brings the first one still out back. Claude's only: Codex's hooks report no helpers | `task`, `prompt` |
| `{"agent": "compact"}` | The agent's context is full, so it compacts the conversation and goes on | `summary` (what its model writes of the work so far; required) |
| `{"agent": "reply"}` | The agent's turn ends with this message, which Boop reads as it reads any agent's last message: only its reading reaches the brain | `text`, `fails` (the turn failed: Claude's `StopFailure`; Codex has none) |
| `{"you": "poke"}` | You poke Boop | |
| `{"you": "gesture"}` | You touch Boop in a way it knows by itself: a `stroke` across its face, a boop on its `nose`, a `tickle` or a shake (`dizzy`). The board reacts by itself, as to a poke, and the app hears what it was | `kind` |
| `{"you": "answer"}` | You tap one of the two answers Boop's question shows in its lane: `a`, the left, or `b`, the right. The board ends its ask by itself, and the app hears the answer to the last question asked | `pick` |
| `{"you": "press"}` | You press BOOT while an agent waits for you or sits idle: the board hands you the next one, and it opens on the Mac | |
| `{"you": "hold"}` | You hold a finger on the needs-you screen for a second: the screen goes, though the agent still waits, and its next request shows again | |
| `{"you": "talk"}` | You hold the talk button, then it hears `text` | `text`, `hold` (seconds, 1.5) |
| `{"you": "back"}` | You come back to the Mac after `minutes` away: the clock jumps on by that long, as a `wait`'s does | `minutes` (60) |
| `{"you": "wait"}` | `minutes` pass at once: the demo's clock jumps on (headless Boop's, which every `make demo` plays on), so a long turn reaches its tiers (a minute, 5 and 15, where it may melt) and the quiet after it its own. The agent's process, one made up for each session, runs all through the demo, as its hooks say, so a request still waits however long passes, up to a silent day | `minutes` |
| `{"brain": {…}}` | How Boop reacts to the step above | the answers; `mood` sets its mood. After a prompt, `react.sign` is the caption it holds up, one its `signs.md` offers for the prompt's reading. At an idle check-in (after a `wait` past it), `react.sign` names the idle beat it holds up, whichever kind has that sign, whatever the order and the cap (`IdleBeat.every`): one of the pack's `asks.md` questions asks it, and a later step's `react.sign` may be a musing that needs a kept answer (`[cookie]`). After a `talk`, `react.reply` is its reply (`hello`, `status`, `thanks`…): the board plays the reply's clip, and its sign is `react.sign`, one of the pack's `replies.md` lines for that reply, else one looked up, or, for `status`, what the demo's agents are really doing, and asked about all of several, the board shows them in its drawer |
| `{"mood": "proud"}` | Boop's mood changes | |

On any agent step, `say` is what the agent says before it acts,
`"by": "reviewer"` makes it the helper's step, and `"session": "docs"`
makes it another session's of the same agent: a thread of its own,
working beside the first, started before its first step. A demo plays
several agents at once this way.

**A compact** comes in the middle of a turn, after the prompt and before
the reply, with more of the agent's steps after it. It needs its
`summary` and has no `say`: the context is full before the model can
speak, so put the words on the step after it. Every agent says the same
when it has compacted; the board shows nothing for it, and Boop has no
line for it. Boop sends that hook.

A back records the away, moves the clock on by the time away, then
records the back, as the Mac would after that long: being away shows
nothing on the board (no check-in greets the empty chair), and the
Mac's own keys and mouse would end an away left open.

**Timing.** Steps happen in order. `after` is how many seconds a step
waits after the one before it ends. An agent step also `takes` some
seconds. Without them, each takes about as long as it would.

**Captions.** Any step can have a `note`: words for the viewer that
replace the words Boop makes from the step ("You poke Boop three times
while it's busy").

A key that a step doesn't take, or a value of the wrong type, stops the
demo with its line number. So does a brain answer the pack can't play.

## The brain's answers

A demo has no real brain. Boop does only what the rules do
(working, needs you, done) and what the script's brain steps say. Put a
brain step where a real brain would be asked: a turn that starts or
ends, a poke, talk, you coming back, or a check that fails or passes.

A brain step answers the questions that the real brain gets:

| Key | Choices |
| --- | --- |
| `react.face` | a mood of the pack that has a face, or `none` |
| `react.reply` | after talk only, its reply: `yes`, `no`, `huh`, `hello`, `bye`, `thanks`, `ouch`, `comfort`, `hehe`, `status` or `hush` |

The move (a finish, a wake-up, a notice), the size and what Boop says
are never a brain step's: the app's rules pick them from the step above
(`MomentRule`, and a skit's takes, `Skits`), as they do for the real
brain. Your lock or unlock, a working check-in and a
boop from the world play by rule alone, with no brain step.

The choices and what each means are in
`app/BoopKit/Outputs/MomentOutput.swift`. `boopdev check` lists them when
an answer is wrong.

## Play it

```sh
make demo                                              # asks which demo, then where it plays
make demo NAME=dismiss                                 # the simulator's page, from its recording, at once
make demo NAME=all                                     # every recorded demo in the page, one after another
make demo NAME=dismiss BOARD=usb:$TMPDIR/linkkit-bridge.sock # a real board
```

`make demo` with nothing else lists every demo, numbered, with its
title and length, and asks which one; then it asks where it plays: the
simulator's page or a real board. Given no terminal to ask in (an
agent's shell), it prints the list. `simulator/tools/demos.py list`
prints it too.

No real agent plays a demo: Boop sends the hooks the agent would, at
the script's times, in the page and on a board alike.

- **A real board** needs a bridge. The menu starts one when there's
  none; with `BOARD`, start `.build/debug/linkkit-bridge` in another
  terminal first. Quit the menu-bar app, so that only one app talks to
  the board.
- `make demo` plays the demo on the staged pack's build of the
  simulator (`simulator/web/build.sh`), on the face it gives the AMOLED
  board (Boop's gel), and builds it first when the firmware is newer.

## Film it

A demo is also the script of a video or a set of slides. Four more kinds
of step are for that, and `internal/tools/boopfilm` plays them three ways.

| Step | What it does | Keys |
| --- | --- | --- |
| `{"you": "accept"}` | A touch on the board itself, as a finger makes it: the one an invite asks for, by its `pose` (`palm`, a tap on the palm; `back` or `lean`, a stroke), or `"pose": "poke"`, a poke the board feels | `pose` |
| `{"you": "type"}`, `"scroll"`, `"dictate"` | You at the Mac, as its own readers report you. The step doesn't wait: give the next one an `after` | `seconds`; `way` (`down` or `up`) for a scroll |
| `{"you": "music"}`, `"call"`, `"lock"`, `"unlock"` | Music or a call starts or stops (music shows after 10 seconds, a call after 5); the Mac locks or unlocks | `on` |
| `{"film": "caption"}` | Words on the video | `text`, `where` (`top` or `low`), `seconds` |
| `{"film": "camera"}` | The shot from here: `wide` (the laptop and the board) or `close` (the board) | `shot`, `seconds` to move there |
| `{"film": "cut"}` | Hides everything from here to the next step, for time that passes | `text`, the clock it shows ("4 min later") |
| `{"film": "still"}` | A slide of the screen as it stands | `text`, `sub`, `where`, `back` (seconds earlier) |

A touch may be `"real": true`: in a shoot the script waits there for
your own finger, and anywhere else the step is made for you. An agent's
`run` may give `out`, what the terminal prints for it. The app does
nothing at a film step but note when it came.

```sh
internal/tools/boopfilm animatic high-five   # a rough video: the simulator's frames on a drawn desk (.build/film/)
internal/tools/boopfilm stills week          # a slide for each still
internal/tools/boopfilm shoot high-five      # on the real board, for a camera: a countdown, the agent's terminal in step, then another take
```

The animatic is for judging a video before it's filmed: the board's
screen in it is the firmware's own, and the desk, laptop and finger are
drawings. The film scripts are `high-five`, `there-there`, `grudges`,
`copies-me` and `week`.

## The same every time

- **The simulator's page plays a recording,** checked in beside its
  script: `characters/<pack>/demo/recordings/<name>.json`, every message
  the board was sent, with when. So a demo starts at once, the same each
  time. The firmware in the page draws it, so a change to the firmware
  shows at once; a change to what the app sends needs the demos recorded
  again, `make -C internal demos ALL=1`. The recording's format is in
  [simulator/README.md](../simulator/README.md), Demos.
- **A recording keeps the hash of its script.** When the script changes,
  the recording is out of date: `simulator/tools/demos.py check` lists
  it, no check fails, and `make demo` records it before it plays.
  `make -C internal demos` records every one that's out of date, several
  at once, each as long as it runs.
- **A recording's clock** starts at the script's `start`, else at 14:00
  on Tuesday 20 October 2026: an afternoon with no weekend or holiday to
  dress it, whenever it's recorded.
- **A board plays live.** The steps come in the same order, each at
  its time.
