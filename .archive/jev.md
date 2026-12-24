# Jev: the hosted brain Boop used to have

Removed on 2026-12-20. The code is gone from the tree; git keeps it (the
last commit that has it is the parent of the commit that added this file).
This document keeps the idea: what Jev was, how it was wired, what it did in
real moments, what we measured, why it went, and how to build it again.

Built again on 2026-12-23, simpler, as a decision model behind the harness's
slot (`app/BoopKit/Decision/Jev.swift`, `PageBrain`). It isn't wired in: only
`boopdev eval --brain jev` asks it. The seats, the Settings row and the
notices below are still gone.

## 1. In one paragraph

Boop's brain answers multiple choice only. The rules brain (`RulesBrain`)
always answered every question, at once, on the Mac. Jev was an optional
second brain on top: TypeSafe's small hosted multiple-choice model
(`jev-latest`, https://docs.typesafe.ai/api). With the person's own API key,
and only in the Lively tier, Jev could replace the rules' answer to a few
questions ("seats"), if its answer came back in time. Slow, failing, absent
or wrong, it changed nothing a person saw: the rules' answers played.

## 2. Why it was removed

- It needed a separate paid key from a service most people do not have.
- It could only pick among options the rules already offered. It could
  not write a word. The gain over the rules was small and hard to hear.
- Michael's direction (2026-12-19/20) was "a much richer vocabulary" and
  live words, on the plan the person already pays for. The mind
  (`LiveMind`: one warm session a day on the person's own Claude Code or
  Codex) writes a line for the moment and reads what your words meant.
  The rules stay the brain.
- Two model paths side by side made the system hard to explain. One
  transcript, one brain (rules and feelings), one writer (the mind) is
  simpler.

## 3. Architecture

```
hook or touch
   │
   ▼
Core ──► transcript (one event) ──► TranscriptView (one line the brain reads)
                                         │
                                         ▼
                              Harness: a pass
                    state (one string) + questions (multiple choice)
                                         │
                                         ▼
                                  SeatedBrain
                     ┌───────────────────┴───────────────────┐
                     ▼                                       ▼
        RulesBrain: answers every            Jev: asked only at a decision
        question at once, no network         point, only its seats' questions,
                     │                       within the deadline less 300 ms
                     └──────────► merge ◄────────────────────┘
              Jev's answer replaces the rules' in a seat only when it is
              in time, names an offered option, and is sure enough
                                         │
                                         ▼
                        outputs act (MoodOutput, MomentOutput)
```

### The pieces

| Piece | Where it was | What it did |
| --- | --- | --- |
| `JevBrain` | `mellowharness/Sources/MellowHarness/JevBrain.swift` (still there, unused by Boop) | The client. One POST per pass to `https://api.typesafe.ai/v1/systemone` with `{"model","state","questions"}`. Each question is `{"type":"choice","criteria":{option: what},"instructions":{"question","about","judge_by"}}`. The reply is `{"answers":{key:{"choice","probabilities"}}}`. About 0.2 to 0.3 s. A 429, a 5xx or a dropped connection is tried once more after 300 ms, if the deadline allows. Only the HTTP status of a failure is logged |
| `SeatedBrain` | `app/BoopKit/Brains/SeatedBrain.swift` | The one brain every real launch had. Runs the rules first, then Jev in its seats, and merges |
| `JevKey` | `app/BoopKit/Brains/JevKey.swift` | The key from `BOOP_JEV_KEY`; the menu-bar app also read the Keychain (service `com.boopcomputer.boop`, account `jev`) |
| `BrainTrouble` | `app/BoopKit/Harness/BrainTrouble.swift` | When the popover said Jev was not helping |
| Runtime wiring | `Runtime+Brain.swift`, `Runtime.swift` | `readJevKey` off the main queue (a Keychain prompt must not stall events), `installJevKey`, `useBrain`, `reloadBrain(jevKey:)` when Settings saved a key, `jevAnswered` for trouble |
| Settings | `SettingsPane.swift`, `MenuBarApp.swift` | A "Jev API key" row under Lively; a notice on the Overview when Jev failed |
| Eval | `internal/app/BoopDevKit/Eval/`, `boopdev eval` | Scenarios run against Jev at three levels, under a daily request limit (`JevAllowance`) |

### Seats and decision points

- **Seats** (the questions Jev could answer in the rules' place): the
  mood (`mood`), the action Boop asks of you (`react.action`), a reply to
  your words (`react.reply`), and whether a written line is said aloud
  (`react.say`). The face, the sign, the move, the size and every other
  question stayed the rules'.
- **Decision points** (the only passes that asked Jev at all): a pass
  with an action to pick, a reply to pick, or a line due. At a decision
  point Jev was asked the mood too. A prompt, an agent's message, a touch
  or a check-in with nothing to ask never reached Jev. A change of mood
  alone could not trigger a call.
- **Reserved**: a recognised status question ("what are you doing?") is
  answered from the local desks. Jev was not asked for that reply.

### The rules for taking an answer

1. The rules answer first. Their answers are the pass's answers.
2. Jev gets the same state and only its seats' questions.
3. The limit is the pass's deadline (1.5 s) less a margin of 300 ms,
   timed from when the harness read the event. The margin exists because
   a busy Mac wakes a timer 100 ms late and more, and a pass that ends
   late is dropped whole, the rules' answers with it.
4. An answer is taken for a seat only if it names one of that question's
   options and is sure enough: probability at least 0.35 (`replyFloor`) for a
   reply (below it a reply is a guess, and the rules' stands), at least
   0.7 for say-or-keep, any probability for the mood and the action.
5. The pass's brain id in the transcript says who answered:
   `rules`, or `rules+jev:jev-latest:mood,react.action`.
6. A late or failed Jev is cancelled and reported, never waited for.

### What Jev read

One string, the same the rules' questions are built from. Only readings:
no code, commands, tool output, file contents or agent transcripts.

```
(the pack's guide)
PERSONALITY ...
MEMORY ...
MOOD ...
CONTEXT (how things stand. Background, not news: react to NOW.)
When: 14:00, Wednesday, day.
Boop: level 1; today's ring 0 of 100.
Agents: claude working on "landing" for 1 min.
HISTORY (oldest first)
just now: claude started turn 1 on "landing".
NOW (14:00)
You asked claude on "landing" for a fix, in a sentence, frustrated.
 Your words: "still broken", "keep happening".
```

Then the questions, for example `mood: calm | happy | focused | ...` and
`react.action: high five | pet | nose | none`.

For the action it also read three rows in CONTEXT: Busy or Free, how each
kind of ask last went, and Boop's wish.

### Tier, key and personality

- Lively was the one switch. Standard: a key gave Jev no seat. Lively
  with a key: Jev sat.
- A key found before anybody chose a tier made Boop Lively once.
  An explicit Standard won even with a saved key.
- The personality picker (Gentle, Cheeky, Grumpy, Provocative) was active
  only with Jev configured. Now it is active in Lively with no key.
- The key stayed in the login Keychain, read through `/usr/bin/security`.
  Headless runs and `boopdev` read only `BOOP_JEV_KEY`, never the Keychain.

### Trouble

- HTTP 401 or 403: "Jev didn't accept your key", shown at once.
- HTTP 402: "Jev is out of credit", shown at once.
- Anything else (slow, busy, offline): "Jev isn't answering", only after
  three failed passes in a row.
- One answer in time cleared it. A new key started the count again.
- In every case the text ended "Boop carries on without it", and it did.

## 4. Worked examples

**A. A win, and you are free.** Claude finishes a 20-minute turn with
tests passing after a failed check. The rules pick mood proud and action
high five. This is a decision point (an action is offered), so Jev is
asked `mood` and `react.action`. Jev answers in 250 ms: proud, pet. Pet
is among the offered actions, so Boop asks for a pet. Brain id:
`rules+jev:jev-latest:mood,react.action`.

**B. The same win, Jev slow.** Jev has not answered at 1.2 s. Its request
is cancelled. Boop asks for the high five, on time. Brain id: `rules`.
After three such passes in a row the popover says "Jev isn't answering".

**C. A prompt.** You send Claude a prompt that sounds fed up. No action,
reply or line is due, so this is not a decision point. Jev is not asked.
The rules pick the face.

**D. Your words to Boop.** You hold the button and say "good job today".
A reply is due, so Jev is asked `react.reply` and `mood`. It answers
"thanks" at 0.2, under the reply floor (0.35). The rules' reply stands; Jev's
mood, if it gave one, is taken.

**E. "What are you doing?"** The rules recognise a status question and
answer from the desks. Jev is not asked for the reply and cannot turn it
into a plain "yes".

**F. You are busy.** An agent is still working or waits on you
(`Actions.busy`). The rules offer no ask, and Jev, reading the Busy row,
was told the same. Measured with a key on 2026-12-05: Jev asked nothing
while you were busy and asked when you were free.

**G. No credit.** The account runs out. A poke still gets its face (a
poke never asks Jev). At your next words Jev is asked, returns 402, and
the popover says "Jev is out of credit" with a link to TypeSafe's docs.

## 5. The eval

- Scenarios are hook-level steps on a virtual clock through the real
  pipeline (`characters/boop/evals/`, `internal/EVALS.md`). They still
  exist and now run on the rules brain.
- Against Jev there were three levels. Quick: the must scenarios, Jev
  answering only the passes of steps that expect one, an expect brain
  the setup in between. Standard: every scenario once, every pass to Jev.
  Full: the same, with the `always` scenarios (Boop's character) 3 times.
- A daily limit of 2,500 real requests, counted across every command
  and worktree in `~/.boopdev/jev-requests.json`. A run was priced first
  with the expect brain and refused if it would not fit. A whole full run
  needed `BOOP_JEV_OVER_LIMIT=1`, set only when the owner said so.
- Feel scenarios had no exact checks: each run's trajectory went to a
  judge (`internal/judge/JUDGE.md`).

## 6. What worked, and what did not

Worked:
- The safety shape. Rules first, a deadline with a margin, option and
  confidence checks, and a silent fallback. In months of use a failing
  Jev never produced a silent or late Boop.
- Asking only at decision points kept requests few: about one per ask or
  reply, none for prompts and touches.
- Privacy: only readings left the Mac, and nothing without a key.

Did not:
- Multiple choice cannot give new words. The liveliness people wanted
  was vocabulary, and Jev had none.
- The differences from the rules' picks were subtle. Nobody could tell
  by watching whether Jev was on.
- A second key, a second bill and a second trouble notice for that small
  gain.

## 7. To build it again

1. `JevBrain` is still in MellowHarness. Any `Brain` works the same way.
2. Bring back a seated brain: run the rules, then the second brain on a
   subset of questions, inside `deadline - margin`, and merge by the
   rules in section 3. The rules' `Runtime.useBrain` is the one place
   that installs the brain; `Runtime.Options.brain` already lets another
   brain answer alone, which tests use.
3. Read the key off the runtime's queue, and never from an agent shell.
4. Report how the second brain did to the popover, never to the harness
   as a dropped pass.
5. Put its scenarios behind a request limit before any run.

The same seat idea could also host the mind: a seat is "a question a
slower, smarter answerer may improve if it is in time". Today the mind
is not a brain and takes no seat. It adds a line and a reading a beat
later.
