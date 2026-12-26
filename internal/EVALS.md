# Boop: harness evals

Updated 2026-12-20. How we check that the brain, Boop's rules, decides as Boop should: short
scenarios of agent work, run through the real pipeline (the transcript,
the core and the view), MellowHarness's `Harness` and Boop's outputs. A must
scenario checks each pass exactly; a feel scenario goes to a judge (§4, §5).

The mood question offers staying and every other lasting mood of the pack
([characters/CHARACTER.md](../characters/CHARACTER.md) §5): there is no
graph. How long a mood holds is code's, never the brain's: a mood fades on the
clock by its pack's `fade`, and an upset's level (cross's, sad's) is counted: what provokes it, and the steps making up takes off. A `wait` step
lets the fade run as the app's ticks do.

The brain is asked only a Moment's emotion and what it says (and, to your words,
the reply). Its move and its size are a rule's (`MomentRule`), and so is
the whole Moment at your lock or unlock, a working check-in and a boop
from the world, which wake no pass. An `expect` checks what played either
way: a step of the rules' is checked against the rule's own Moment, and
its scenario is `scripted`, as no the brain run could change it. A turn's start
with no `prompt` wakes no pass, so a step that expects one gives it a
prompt.

## 1. What an eval is

A scenario is a few hook-level steps on a virtual clock. Each run starts
fresh: a new core and view, an empty transcript kept in memory, the
scenario's mood (`calm`, the resting mood, unless the file says), set as
the dashboard would set it just before the first step, so HISTORY can
say how long Boop has been in it, and how much it says (normal unless the file says quiet),
held in code, with swearing on
(in the app it's the soul's, and only Menace does, so the upset skit swears
where its rule says, as it always has here). The runner (`Eval` in
`internal/app/BoopDevKit/Eval/Eval.swift`) wires them as the app does
(`Runtime.harness`), with the real `mood` and `react` outputs, except
that a Moment goes to a fake device, which answers at once with the
`ended` the step names, `done` unless it says otherwise (`reaction`,
§3), read as the app reads the device's (`Reactions`), so HISTORY shows
it as played. A `signal` step makes a signal (`Signal`, what Boop
notices of your day on the Mac), its condition kept open as the runtime
keeps it. What a signal's line says is pinned by `SignalsTests`. A step's
`failed: cut short: you tapped Boop` is the device's `cut` by a poke,
held as the app holds it: in progress while the pokes go on, done once
they stop; `failed: waited too long` is its `skipped`, `late`.

For each step it moves the clock a second at a time to the step's time,
ticking the pipeline as the app does, so check-ins and other timers
fire on the way, and hands each tick's view events that wake the brain
to the harness at that tick, so a check-in is answered when it comes.
Then it feeds the step's raw events to the pipeline, one input at a
time, and hands every view event that wakes the brain to the harness as
it's made, straight through without MellowHarness's loop (`Harness.respond`,
with `loop` off). The
clock starts at a fixed
Wednesday 14:00 UTC and stands still while the brain answers. Every hook
names the agent's process, as a real agent's hooks do, one made up for
each session, as each Remote Control thread has its own, and the
scenario's agents run all through it, their threads never archived, so
a request waits however long a step's `at` jumps, up to a silent day.

| Step | Fed to the pipeline as (the transcript's raw events) |
| --- | --- |
| `turn started` | A `turn` start (`UserPromptSubmit`) |
| `command` | A `tool` start of a `Bash` call with the step's `topic`, then its end at the same moment: `failed` as given (default false), with `error: exit_code` when it failed. `program` gives it a program (`git push`), and `half` plays only its `start` or `end`, for a command that runs a while: only then is it a work act, and a push's end is a pass of its own |
| `turn finished` | A `turn` end, `done` (`Stop`) |
| `turn failed` | A `turn` end, `failed` (`StopFailure`), with the step's `error` (default `other`; one from outside, `api_error` or `rate_limit`, only cuts the turn off) |
| `poke` | One poke from the device, a pass: steps a second apart make pokes in a row |
| `hush` | The app's Hush button: Boop is quiet for half an hour (`Core.quietForMs`); no line and no pass |
| `press` | BOOT, the board having handed you an agent: the core opens the next one in line (no pass; check it with `expect.opens`) |
| `gesture` | A touch on the board, its `kind`, one of the touches (`Touch`: `stroke`, `hold`, a finger kept still, `shake`, `pickup`, `swipe`, a quick stroke, `facedown`) or the board's own name for one (`tickle`, `nose`, `ruffle`), which it already reacted to: a line, as a poke. `dismiss` is a finger held on the needs-you screen: the request that shows stops showing (`Core.dismiss`, named by its number, as the board does), though its agent still waits |
| `signal` | A source's report: the step's `name` (one the catalog knows: `app`, `mail`, `rain`…), `phase` (`start` or `end` for a condition, none for a one-off) and `facts` (`{"category": "video"}`), as `{"dev":"signal"}` takes them. No pass: a noticing plays at a check-in or, news only right away, at once; small talk is said or kept by the rules' feelings (`RulesDecision.speaks`), as in the app (`195-small-talk`). An `alert` (`calendar_alert`, `mail_alert`) is answered at once in the asked lane, with no card in an eval |
| `to-do list` | The agent writes its to-do list, the step's `todos` (`3/7`: done, of all): a `TodoWrite` call's start with the counts, then its end |
| `edit` | An edit that removes the step's `count` lines (100 unless it says) and adds none, as the hooks count them: a turn's finish says `, 1,200 lines gone` once its edits removed 500 or more net |
| `helper started`, `helper returned` | The agent sends a helper off (`SubagentStart`), and it comes back (`SubagentStop`), the step's `helper` (`h1` unless it says) |
| `pokes` | Four pokes at once from the device (the step's `count`, if it says), each a pass: the step checks the last, `You poked Boop, the 4th in a row.`; `while it slept` for a first poke with no session open |
| `said` | What you said on push-to-talk, the step's `words`, after the device's button: a `talk` event, `You said to Boop: "…"` |
| `away` | You lock the screen and leave: a `presence` start, `locked`, since this moment, `You stepped away from the Mac.`, which wakes no pass |
| `back` | You unlock it: a `presence` end, `unlocked`, `You came back to the Mac after a long break.` with the break's band since the last `away` |
| `lock`, `unlock` | The screen locks or unlocks, however short: a `lock` start, or end since the last `lock`, each a line the rules answer with a bye or a hello's wave and no pass (`MomentRule.bye`, `hello`): `You locked the Mac, first time in a while.`, `You unlocked the Mac after 2 min.`. After an `away` the unlock has no line, so no pass: its `back` is the one reaction |
| `session started` | A Claude session opens with no turn (`SessionStart`, `startup`): Boop is awake and idle, not asleep. No line, so no pass |
| `compact` | The agent's context is compacted (`SessionStart`, `compact`): no line, and no pass |
| `needs you` | Claude asks to run a command: a `Bash` call's start, then its `PermissionRequest`. While it waits nothing wakes the brain but what you say |
| `answered` | The call you allowed finishes (`PostToolUse`): "needs you" clears, `You answered claude on "landing".` |
| `world` | Another buddy's gesture from the world, the step's `kind` (`boop` unless it says; `wave`, `heart`, `cheer`), `count` of them together, from Europe or Africa: a `world` event, `Someone in Europe or Africa booped Boop.`, which the rules answer with no pass (`MomentRule.world`) |
| `wait` | Nothing; only time passes: a check-in may come, the working one while a turn works, an idle check-in every 15 to 30 minutes for two hours after the last activity (all day with `here`), none while the Mac is locked. A mood's fade runs meanwhile |

Every event is Claude's, in project `landing`, in session `s1` or the
step's `session`, with the step's `workspace` if it has one.

**The check.** A step with `expect` is checked against the last pass
woken on the way to it and by it, so a `wait` checks the check-in its
ticks brought: an idle one, or while a thread works, the working
one. Each expectation is a set of acceptable values (`proud|happy`), so
a scenario holds wherever more than one answer is right. For `react`
and `mood`, a leading `!` takes values away from everything the
key may be: `!none` is any face, `!lonely` any lasting mood but lonely. Write the set the scenario means, not a
long list that checks little:

| Checked | Against |
| --- | --- |
| `react` | the brain's pick for the `react.face` question: `none` or an emotion |
| `move` | The move the Moment played. At an event the rule's pick (`MomentRule.move`): a finish (`success`, `failure` or `reply`), `wake up`, or `notice`, when your prompt says its name. To what you said the reply, the brain's `react.reply` pick (`huh` below the floor, and for the shrug a question gets); with the expect brain, the first reply listed is its answer. At your lock or unlock the wave: `wave` for the slight one, `bye` or `hello` for a real one. Or `none` when it played none or Boop didn't react |
| `intensity` | The Moment's size, the rule's pick (`MomentRule.size`; `small` to `big`: how long the emotion held and how big what it said), or `none` when Boop didn't react |
| `sign` | The sign the Moment held up: for a prompt's reading the brain's `react.sign` pick, from the pack's `sign-lines/everyday.md`; for what you said, the brain's `react.sign` pick among the reply's lines in the pack's `sign-lines/replies.md` (your words played back included) or, for `status`, the agents' facts (`StatusReply`). `some` for any, `none` for none, or words any of which it says, in any case (`still broken` passes `still broken :(`) |
| `said` | A take Boop said, by its text as the bubble shows it (`Tsk...`): the step passes when any of the `say`'s takes is one listed; `some` when it said anything, `none` when it said nothing. When it speaks is never the brain's: a skit (`Skits`), a reply's own words, a lock's wave; which take is Voice's pick. A scenario that names a text no take has doesn't load |
| `mood` | Boop's mood after the pass |
| `action` | The action picked at a decision point (`react.action`, `Actions`): `high five`, `pet`, `back turned`, `nose`, `pick me up`, `grumpy`, `none` for asking nothing, or `unasked` when the pass was no decision point. Only in a scenario with `"invites": true`, whose board plays every ask; with none, no pass asks it. The rules answer `none` only while you are in the middle of work (`Actions.busy`) |
| `offered` | Exactly the options the pass's `mood` question offered, as a set: staying in the mood it had, and every other lasting mood, lonely only when its gate allows |

A step fails if its pass was dropped (late, or an error), or if any
expectation doesn't hold. A step with `expect` that wakes no pass stops
the whole eval as broken. The evals ask the rules brain (`RulesDecision`), as
the app does: no key and no network. The writer (`LineWriter`) is no part of
them: its checks are `LineWriterTests`.

**The whole-run checks.** A scenario's `checks` are judged over every
pass of a run, checked or not, for how lively Boop stays: an animated
Boop that doesn't sit on one emotion, repeat itself or flail. Each is loose, there to catch a clear failure,
and to be tightened once Boop meets it (`Eval.judge`):

| Check | Fails when |
| --- | --- |
| `max_quiet_working` | The turn runs longer than this with no Moment played, counted from its start or the last Moment to the next or its end |
| `max_same_in_a_row` | More Moments than this in a row are the same emotion, animation and take (however long each held) |
| `mood_changes` | The mood changes a number of times outside this range (`1-3`, `2-` for 2 or more, `-2` for 2 at most) |
| `no_mood_bounce_within` | A mood changes back to the one it just left sooner than this |
| `reactions` | The run plays a number of Moments outside this range |
| `min_variety` | The run plays fewer different Moments (emotion, animation and take) than this |
| `words_said` | The share of the Moments played that said something falls outside this range |
| `signs_seen` | None of the signs it names (`"quiet day...|i ate a pixel"`) was held up at any pass: for what the brain does now and then, not at a given step |
| `moods_seen` | A mood it names (`"lonely"`, or several, each required, `"lonely|sad"`) was never the mood at any pass: one that came and faded between two steps still counts |

**Always and gaps.** An `always` scenario is a must that's Boop's character,
not a tuning target. A scenario with a `gap` is one Boop can't pass today,
with why and what would fix it: its failures are reported as `GAP` and
don't fail the eval, and when it passes in every run the report says to
take the gap out.

## 2. Running them

```sh
.build/debug/boopdev eval --only apology     # while working: the scenarios you touched
.build/debug/boopdev eval --only tests --timeline
.build/debug/boopdev eval                    # every scenario the rules brain runs
make eval                                    # the same, building boopdev first
.build/debug/boopdev eval --list             # every scenario's case and runs
.build/debug/boopdev eval --scripted         # every scenario with the expect brain: everything but the brain
.build/debug/boopdev eval --brain jev        # the same scenarios, with Jev in the rules' place: costs a little
.build/debug/boopdev prompts                 # the state and questions of every pass, as JSON
```

With the rules brain the action at a decision point is the feelings'
pick (`FeelingsNet.ask`), from what the moment offers
(`Actions.offered`). `boopdev feel DIR` replays a kept day through the
feelings, free, to see how a change to their numbers moves the asks and
the whims, and how many small talk lines it would say a day.

The feelings run on the numbers learned from the pack's words
([tools/net/README.md](tools/net/README.md)).

**The expect brain, and a demo for every scenario.** A demo is an eval
with its brain's answers written in. The expect brain (`ExpectBrain`)
answers each pass as its step expects: the step's own `brain` answers
first, else the first value of each `expect` set that the question
offers, else what the pipeline check would.
`--scripted` runs every scenario
once with it: what it checks is everything but the brain, that
each step wakes the brain as it says, that the moods it expects are
offered, and the whole-run check a run can fail without the brain
(`max_quiet_working`).

**Jev.** `--brain jev` puts Jev (`JevDecision`) in the rules' place, with
theirs behind it, as the runtime would (`PageBrain`). It needs
`BOOP_JEV_KEY` and the network, and spends the owner's money: about 260
requests and 4 cents for them all, with a limit of 2,000 requests a run
(`JevMeter`). Run it only when the owner asks. It ends with how many passes
Jev decided something at, how long it took and what went wrong. Its scenes
aren't all met, and its answers change a little from run to run: it's a
measure, not a check.

**Which to run.** The first two runs are free, and neither needs a key.

- Every change: `boopdev eval --scripted`.
- A change to the rules, the feelings or steering: `boopdev eval`, or
  `--only` on the scenarios it touches.

A scenario's own `runs` (§3) holds, and `--runs N` overrides it.

| Flag | Does |
| --- | --- |
| `--runs N` | Runs each scenario N times (default its own `runs`, else 1). It passes only if every run does |
| `--only TEXT` | Only the scenarios whose name contains TEXT (any case) or whose file name does |
| `--always` | Only the `always` scenarios |
| `--timeline` | Prints every pass of every run: when, the line, what Boop did and the mood after |
| `--list` | Prints each scenario with its file, name, runs, case, and whether it's `always` or a known gap, and runs nothing |
| `--scripted` | Runs each scenario once with the expect brain |
| `--scenarios DIR`, `--steering DIR` | Other scenarios or steering files; by default the repo's, found from the working directory or from `boopdev`'s own place |

The report gives each scenario's verdict (`pass`, `FAIL`, or `GAP` for a
known gap), with how many runs passed (`2/3 runs`) when there's more than
one; for one that failed, its gap and case, then each failing step and
whole-run check once, with what was wanted and what came. Then it gives
how many scenarios passed in every run, and how many known gaps failed. It exits 1 if any
scenario failed that isn't a known gap.
Every event, view event and pass of every run goes to a file of its own
in `/tmp/boop-eval` (files over a day old are cleared), one JSON
object a line, each pass with its whole state. `--timeline` prints every
pass as the eval runs.

`EvalTests` checks the runner without the brain: every scenario file reads and
has a case, a scripted brain that answers as `04-tests-fight-back` wants
passes it, one that stays quiet fails `05-pokes-glad-miffed-grumpy` with the report
saying why, a step's `reaction` shows in HISTORY as in progress, or not
at all when it didn't happen, a scenario starts in its `mood` and a
step's `offered` is what its pass offered, and each whole-run check
catches what it should.
Every scenario passes with the expect brain and plays as a demo the pack
can play, and a scenario's `start` shows in NOW's heading.

## 3. The scenario file

One JSON file per scenario in `characters/boop/evals/`, run in
file-name order:

`05-pokes-glad-miffed-grumpy.json`:

```json
{
  "name": "Pokes make Boop curious, then miffed, then fed up",
  "area": "touch",
  "case": "The person pokes Boop once, again a second later, and a third time a second after that. A poke is no skit: Boop says nothing. The first poke makes Boop curious or glad: a curious or happy face, and its mood stays calm or turns happy. The second, two in a row, leaves it a little miffed: an annoyed face, and its mood turns cross. The third, three in a row, makes it fed up: a grumpy face, and it stays cross, a level up, which the app counts. Four minutes later, when the agent starts a new turn, it has cooled by itself, a level or to calm, and doesn't react to the start with anything but a calm or annoyed face.",
  "always": true,
  "why": "PERSONALITY's Examples and react.face: one poke gets a cheeky grin (the temperament's Example: mischievous), two in a row an annoyed huff, three or more a grumpy face. MoodRules: 2 pokes in a row move calm to cross; how cross is the app's count, and it fades a level at a time. The first two pokes' reactions don't hold back the third. Taps play the device's own animations, so no reaction plays one. The mood question offers staying and every other mood but lonely",
  "steps": [
    {"event": "session started", "at": "0s"},
    {"event": "poke", "at": "0s", "expect": {"react": "curious|happy|excited|mischievous|amused", "move": "none", "offered": "calm|happy|focused|proud|cross|sad", "mood": "calm|happy", "said": "none"}},
    {"event": "poke", "at": "1s", "expect": {"react": "annoyed|grumpy", "move": "none", "mood": "cross", "said": "none"}},
    {"event": "poke", "at": "2s", "expect": {"react": "grumpy|angry|annoyed", "move": "none", "mood": "cross", "said": "none"}},
    {"event": "turn started", "at": "4m", "expect": {"react": "none|calm|annoyed", "mood": "cross|calm"}}
  ]
}
```

| Field | Meaning |
| --- | --- |
| `name` | What it checks, in a line |
| `area` | The part of Boop's life it is about: `finishes`, `checks`, `agents`, `talk`, `touch`, `asks`, `comings`, `quiet`, `days` or `moods` |
| `judge`, `reasonable`, `unreasonable` | A feel scenario's brief, in place of `case` and `why`: what matters, a range of fine answers, and what would be wrong (§4). Its steps check no choice of the brain's |
| `case` | A must's situation and what Boop should do in it, in plain words and no harness terms, so the steps can be rewritten to fit it when the harness changes |
| `why` | A must's reason: the spec or steering file that says so |
| `always` | `true` for Boop's character (§1): `--always` runs these |
| `scripted` | `true` for a scenario that checks the code's rules rather than the brain's choices (the screen's counts, which agent BOOT opens): it runs only with the expect brain, in `--scripted` and the unit tests, and a the brain run leaves it out. Never `always` |
| `runs` | How many runs it gets without `--runs`, when the default (§2) is too many or too few |
| `mood` | The mood the run starts in, any of the pack's moods: `calm` by default |
| `start` | When the run starts, a UTC date and time: `2026-10-31T09:00`. By default `Scenario.defaultStart`, a Wednesday at 14:00 |
| `signs` | The remembered lines the run may offer, each note's text and its line (`"You stay up late on Fridays.": "u stay up late fridays"`): what `Memory.felt` would offer, for an idle check-in's sign question |
| `seed` | When check-ins fall within their gaps, 1 unless the file says: the same seed repeats, and another is another day's timing with the same steps. The brain answers much the same at the same prompt, so runs of one seed are nearly one sample: to measure something across days, as `173`'s wishes, copy the file with other seeds into a directory for `--scenarios` |
| `hatched` | The day Boop hatched, `2026-09-01`, for its milestone days (`Days`) and how old it is: none by default |
| `days` | The digests kept (`DayDigest`, each with its `day` and `weekday`), what Boop notices from (`Notices`): none by default |
| `memory` | The written memory the run starts with, as the brain reads it in MEMORY: `notes`, each as `MEMORY.md` writes it without its id (`work · 2026-10-25 · "api" kept failing`), and `recently`, each a day and its line (`2026-10-25 · a long day`): none by default |
| `gap` | A known gap (§1): why Boop can't pass it today, and what would fix it. Never on an `always` scenario |
| `checks` | Whole-run checks (§1), any of `max_quiet_working` and `no_mood_bounce_within` (times, like `6m`), `max_same_in_a_row` and `min_variety` (counts), `mood_changes` and `reactions` (ranges, like `1-3`), `words_said` (a range of shares, like `0.5-`), `moods_seen` (moods, like `lonely`) and `signs_seen` (signs, any one of them) |
| `talk` | `normal` (the default) or `quiet`: how much it says, chosen in Settings |
| `closeness` | Closeness for the whole scenario, 0 to 100 (`Closeness`): under 40 is low, where lonely may begin. Without it Boop keeps none, and is never lonely |
| `here` | `true`: your hands are on the Mac all through it, but while you're away or it's locked, so idle check-ins go on and Boop doesn't doze (`Core.lastInputAt`). Without it nothing says when you last touched the Mac |
| `steps[].event` | One of the steps in §1 |
| `steps[].at` | Virtual time since the start, in `h`, `m` and `s`: `0s`, `2m30s`, `1h5m` |
| `steps[].topic`, `failed` | A command's topic and whether it failed |
| `steps[].error` | A failed turn's error class |
| `steps[].prompt` | What the person asked, on a `turn started`. The brain never sees it: it reaches NOW as its reading, counted (its length, whether it says the buddy's name, a tone its words plainly show) and labelled with the step's `reading` |
| `steps[].reading` | The prompt's reading, given by the step: its `kind` (`fix`, `feature`, `cleanup`, `refactor`, `tests`, `deploy`, `docs`, `question`, `carry_on`, `other`), its `tone` (`calm`, `frustrated`, `rushed`, `polite`, `playful`, `shouting`, `careful`) and its `phrases`, kept only if they're in the prompt. On a `turn finished`, the same for its `message`, from the message's lists: its `kind` (`done`, `partly`, `stuck`, `question`, `answer`, `other`) and `tone` (`calm`, `upbeat`, `apologetic`, `fawning`). |
| `steps[].message` | The agent's last message, on a `turn finished`. The brain never sees it: it reaches NOW as its reading, in the finish's line (`…, 1 tool call, fawning.`), counted (a stock line, an apology, what it claims of the turn, done, partly or stuck, and a question at its end) and labelled with the step's `reading`, with its phrases under `Its words:`. A failed turn has none, as with Claude's `StopFailure` |
| `steps[].workspace` | The thread's workspace, when it has one |
| `steps[].session` | Claude's session, `s1` unless it says: another session is another thread, working at the same time |
| `steps[].agent` | Whose step it is: `claude` (the default) or `codex`, whose hooks it then sends (a failed turn is Claude's alone: Codex has no hook for it) |
| `steps[].count` | How many pokes a `pokes` step makes, 4 unless it says; how many lines an `edit` removes; how many gestures a `world` step brings together |
| `steps[].todos` | A `to-do list` step's list, `3/7`: done, of all |
| `steps[].reaction` | How a Moment this step's passes start ends: `done` (the default), `in progress` (HISTORY keeps saying so), or `failed: <why>` (HISTORY leaves it out) |
| `steps[].brain` | The expect brain's answers for the step's passes, one choice a question as a demo's brain step has them (`{"react.face": "amused"}`), ahead of its `expect` |
| `steps[].expect.dream` | `told` when a pass of the step (a check-in's on the way included) answered the line that told the dream, `none` when none did |
| `steps[].expect.opens` | What a `press` opened, `agent thread` (`claude docs`), checked with no pass |
| `steps[].expect.idle`, `helpers`, `when`, `needs`, `todo`, `doing` | What the screen shows after the step, from the core's `state`, checked with no pass: how many sessions sit idle, how many helpers work (each a `\|` set of counts), tags that must all be on (`halloween\|morning`), whether the needs-you screen shows (`shown` or `none`), the working agent's to-do list (`3/7`, or `none`), and the Doing (`asleep`, `idle`, `working`) |
| `steps[].expect` | Any of `react` (the emotion), `move`, `intensity`, `said` (a take's text, or `some` or `none`), `mood`, `offered` and `sign`, each a `\|`-separated list |

A file with no `case`, an unknown key, event, personality, `expect` key
or check, a starting `mood`, or an expected `react`, `mood` or `offered`,
that isn't a mood (`none` is a `react` too), a `move` or `intensity`
that isn't one of its question's options or `none` (a `move` may
be a reply), a `said` that isn't a take's text, `some` or `none`, a bad
`at`, `reaction` or check value, a `prompt`, `reading` or `message` on a step that can't carry it, a
finish's `reading` with no `message`, a
`reading` whose kind or tone isn't one of its lists, or nothing
to check (no `expect` and no `checks`) doesn't load, and the error names
the file and step.

## 4. The scenarios

Read them on one page: `python3 internal/tools/behaviour.py --page FILE`
makes it, with what happens, what Boop must do and what it does, side by
side. `boopdev eval --list` prints them in the terminal.

Each has an `area`, the part of Boop's life it is about (`AREAS` in
`internal/tools/behaviour.py`), and is one of three kinds, which its fields say:

| Kind | Has | Checks |
| --- | --- | --- |
| Must | `case` and `why` | What would be plain wrong, exactly: a failed turn celebrated, a lonely Boop while an agent works |
| Taste | `judge`, `reasonable`, `unreasonable` | No choice of the brain's: a judge reads the run (§5). A step's `brain` answers stand in where the brain isn't asked. What the code decides stays exact: the screen, what's offered, a dream told, the quiet while working |
| Rule | `case`, `why` and `scripted` | The code's rules, with no brain: the screen, a lock's wave, the world |

To add one:

1. `python3 internal/tools/behaviour.py --new "A push at night" --area checks`
   starts the file.
2. Write its `case` in plain words first, then the steps (§3), and an
   `expect` only on what must hold. Say in `why` who says so.
3. `boopdev eval --only NUMBER --timeline` until it does what the case says.
4. `make -C internal behaviour RECORD=1`, and commit the file and the
   recording together. Nothing runs while a TODO or a missing area is left.

## 5. The judge

A run writes each scenario's trajectory beside its file in `/tmp/boop-eval`,
`….trajectories.jsonl`: per pass, the line the brain read, the mood, face, move, what
it said, the sign, the narration and which brain answered. A fresh Claude
session agent judges the feel ones against their briefs with
[judge/JUDGE.md](judge/JUDGE.md): reasonable, odd or unreasonable, with one line
why. It also looks across the runs for Boop going flat or passive, and for sameness. It isn't an API call, it needs no key,
and nothing of it is in CI. It isn't whoever wrote the prompt, and it reads no
steering.

The rules brain runs each scenario once. A must's failed run gets one re-run from the
runner, and an unreasonable verdict gets one by `--only`, to confirm before it
blocks.

Test the judge before you trust it: `judge/test/runs.jsonl` is made-up runs,
some plainly wrong (Boop celebrating a failed turn), and `expected.json` says
which. If it passes a bad one, fix that first.

## 6. The recording: has anything changed?

A scenario checks what must hold. It says nothing of the rest: another
sign, a bigger cheer or a new word passes. So everything Boop does in every
scenario is recorded, in `characters/boop/tests/behaviour.txt`: each
moment's face, move, words, size and lasting mood, and each Moment as the
board gets it. The rules brain does the same at the same steps every time,
so any difference comes from the change.

```sh
make -C internal behaviour              # play all, compare, and run every scenario's own checks
make -C internal behaviour RECORD=1     # keep what Boop does now
python3 internal/tools/behaviour.py --steering DIR     # other steering files, after a build
python3 internal/tools/behaviour.py --only pokes       # the files with this in their name
```

- **When.** With every change to the rules, the feelings, the steering, the
  signs, the takes' labels or the core. `make -C internal check` runs it.
- **It differs.** Read every line. One you didn't mean is a regression: fix
  it. When all are meant, record again and commit the recording with the
  change, so its diff says what the change does to Boop.
- **A new habit** gets a scenario of its own (§3), and then the recording
  holds it.
- **Not in it:** what the writer says (Lively's words are a model's, new
  each time), the drawing (the simulator's goldens hold that) and
  anything no scenario plays.
