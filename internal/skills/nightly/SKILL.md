---
name: nightly
description: Boop's nightly — test the whole product, fix what is small and clear, test again, in rounds, then suggest what to simplify. Sonnet testers do the testing; the session that runs this skill triages, fixes and reports. Use only when the owner asks: "run the nightly", "test and fix overnight", "/nightly". Never start it on your own. For a test-only run, use the `test-pass` skill.
---

# Boop's nightly

A night of rounds: **test, triage, fix, test again**, until a round finds
nothing new to fix, then one look at the architecture, then a report the
owner reads in the morning. [internal/TESTPASS.md](../../TESTPASS.md) has
the cases, the rigs and the runner's rules, and
[VERIFICATION.md](../../VERIFICATION.md) the tools and budgets. This file
adds only the loop, the lanes and what may be fixed.

You are the lead. You never run a pass yourself: testers do, each an
`Agent` call with `model: "sonnet"`. You plan, check what they found, fix,
and write the report. A tester never edits the checkout.

## 1. Before the first round

1. A night is a thread of its own, new each time: in a session that has
   done other work, ask for a fresh one. Tell the owner what the night
   holds and for how long: the board (`internal/tools/boopctl board`),
   whether `BOOP_JEV_KEY` is set, and the length they gave (none given:
   three rounds at most). With no key the night never uses Jev. With one,
   the cases marked (key) run in the first round only.
2. Work in a worktree of your own, never in the main checkout:
   `git worktree add .claude/worktrees/nightly-$(date +%F) -b nightly/$(date +%F) origin/main`,
   then TESTPASS §2's setup there. Everything is tested and fixed on this
   branch. Other sessions' branches and worktrees are not yours to touch.
3. Start `$TP_OUT/findings.md`, the night's one list (§3), and
   `$TP_OUT/report.md`.

## 2. A round

### Test: six lanes, one tester each

Send the lanes together. Only lane 2 may hold the board. Each lane on
Rig S takes a `$TP` of its own (`/tmp/boop-tp-1`, `-3`, …).

| Lane | Asks | Runs | A finding is |
| --- | --- | --- | --- |
| 1. Does it work | Features, bugs, crashes | TESTPASS A, D2, D4, D5, E to K, M1 to M4 | A `FAIL`; a crash or an error in `boop.log` no case names |
| 2. Is it fast | Lag, on the board and the Mac | TESTPASS C, D1, D3, I1 to I3, O5; M5, M6 and M8 in the first round only | A number outside VERIFICATION §8's budgets, or worse than the last night's `$TP_OUT` by a tenth |
| 3. Does it look right | Every surface | TESTPASS B, L1 to L5, L9, O1 to O4: every picture opened | A break of [screen-guide.md](../../../documentation/design/screen-guide.md), [the wiki's UI part](../../../documentation/wiki.html#ui): clipped, crowded, off the grid, low contrast |
| 4. Does it hang together | The product as its owner meets it | No cases. Read the README as a new owner, then live a day: onboarding's pictures in order, then the demos `demo`, `work-stream`, `high-five`, `talk-back`, `lonely` on Rig S with `boopctl shot` and `state` in a loop while each plays, then the popover as `Boop --snapshots` draws those moments. A demo's first comment says what it should show; what a headless clock can't show (TESTPASS F1) is read from the scenario's shots | A **confusion**, told as what the person sees and why it trips them: two things asking at once, a Moment with no visible cause, the board and the Mac saying different things, a word for one thing in two places, a setting whose effect can't be seen, a dead end, a feature nothing introduces. Say for each whether something written already calls it wrong (the README, the wiki, `words.md`) or it is a matter of taste |
| 5. Does it read as a person wrote it | Every word a person reads | The words, not the layout. On the Mac: every string in `Boop --snapshots`' pictures, and the ones no picture reaches (`app/Boop/Views/`, `Notices`, `Narration`, `Tier`, `Card`, the menu, the bug report's email). On the board: the pack's `steering/signs.md` and `replies.md`, the firmware's own strings, and B2's shots. What others read first: README's top, the release's `notes.md`, `Flash Boop.command`. And the prompts that write text a person sees (`steering/`, `LiveLines`, `AgentBrief`, the dream's): the instructions, and what they made, in the trajectories of `boopdev eval --brain rules` and in `memory.md` after L10 | A line that fails "Read as a person wrote it" below, with the line as it is, where it shows, and a rewrite. A prompt that asks for such writing, or lets it through |
| 6. Is it good to work on | Docs, tools, the checkout | In a fresh clone under `/tmp`: every command of README, CONTRIBUTING and CLAUDE.md "Commands" as written (build, quick, check, boards, sim-test, the world's tests, snapshots, counts, body, demos, bundle), but none that is the owner's or touches the board (`make dev`, `demo`, `flash`, `eval`, the release script, anything that pushes or publishes); `--help` of `boopctl`, `boopdev`, `boopfilm`; each doc's links, anchors, paths in backticks, make targets and flags against the tree; TESTPASS's own cases against the code they name | A command that doesn't run as written, a doc that says what the code no longer does, a dead link, a tool that errors or misleads, a slow or flaky step, a case out of date |

**Read as a person wrote it** (lane 5). Say the line aloud to a friend
at the next desk. It fails if you wouldn't say it that way. The usual
tells of text a model wrote:

- A dash, a colon or a semicolon joining two thoughts that want two
  sentences. "Not this, but that" where "that" alone says it.
- Things in threes, an opener that says nothing ("Here's", "Let's",
  "Just", "Simply"), a closing line that repeats the one before.
- Dressed-up words: seamless, effortless, ensure, enable, leverage,
  delightful, journey, magic. A plain verb is there to use.
- Telling the person what they can see, or how to feel about it.
- A hedge or a softener on a plain fact, an exclamation mark doing the
  work of a word, Title Case on a sentence.
- More words than the thought. If a word can go and nothing is lost, it goes.

A rewrite is short, says one thing, keeps the meaning and the words of
[words.md](../../../documentation/words.md), and fits its place (the
strip's and a sign's lengths are the wiki's). Good and plain is better
than clever.

Lane 2's rule: a Mac number says nothing about the board. Speed on the
board is measured on the board, before and after.

**The brief for a tester.** Give it: the worktree's path, its lane's row,
its `$TP`, `$TP_OUT`, and these lines.

> Read `internal/TESTPASS.md` §1 to §3 first and keep its rules. Run your
> lane. Fix nothing and edit nothing in the checkout. Write each finding
> to `$TP_OUT/lane-N.md` as §3 of the nightly skill says, with its
> evidence copied beside it. Open every picture you name. Leave a
> breadcrumb for a friction of the run itself. Report only what you ran
> and saw: a guess is marked as a guess. End with the counts and the
> cases you could not run. Stop every process you started, by
> its own pid, never by name: other sessions run simulators too.

### Triage: you, not a tester

Copy each lane's findings into `findings.md`, the same thing found twice
as one. **See each one yourself before it counts**: run its command, open
its picture. A tester can be wrong. Then give each a class:

- **fix**: small and clear. What's right is already written down, in a
  test, a rule of the code, the wiki, the screen guide or `words.md`.
  The fix stays inside one package and one feature.
- **owner**: anything of taste or of what Boop does: a new behaviour, a
  changed mood, timing or look, a rewrite of a screen's layout, a line of
  Boop's own that has a recorded take (new words mean a new recording).
  Also the submodules, the wire protocol, the pack's art and sound,
  anything under "Never do these", and a fix that would pass about 150
  changed lines. Write what you would do, with the pictures.
- **Words** follow the same split. A rewrite of the Mac app's or the
  board's own strings is a **fix** when the meaning stays: one commit a
  screen, its tests' strings with it. A prompt or a steering file is a
  **fix** only with `BOOP_JEV_KEY` set: run its eval
  ([EVALS.md](../../EVALS.md) §2) and put a few lines it wrote before and
  after in the commit. With no key it is the **owner**'s.
- **suggest**: a finding whose cause is the shape of the code. It waits
  for §4.
- **not a finding**: say why in one line and keep the line.

### Fix

One finding, one commit, in the worktree. For each:

1. Where a test can own the rule, write the test first and see it fail.
2. Fix it. `make -C internal quick` before the commit.
3. The docs and TESTPASS's cases in the same commit, by CLAUDE.md "Docs".
4. The commit's message names the finding (`F12`) and the checks that ran.

A change to drawing or to the firmware's timing is not fixed until lane
2's numbers on the board say so: flash the branch through
`boopctl board hold`, measure, and write both numbers in the commit.

### Test again

Send a fresh tester the fixed findings: each one's own command, plus the
cases TESTPASS §5's table picks for the paths the round changed. Fixed
and passing: mark it `fixed` with the commit. A rewrite is read again cold: the tester gets the
screen, not which lines changed, and it passes when none is flagged.
Still failing: one more
try. Failing after that: `git revert` the commit, class it **owner**, and
say what was tried.

End the round with `make -C internal check` green on the branch, and
no simulator or bridge of a tester's left running (`pgrep -fl 'native/program|linkkit-bridge'`).

### The next round, or the end

A next round runs lanes 1 and 2 whole, and lanes 3 to 6 only over what
the round before changed. Stop when a round gives no new **fix**, after
three rounds with no length given, or at the owner's time. A gate
failure (TESTPASS A1 to A3) that you can't fix in one try ends the
night: report it.

## 3. A finding

One block each in `findings.md`, numbered `F1`, `F2`, … for the night:

```
### F12 · lane 3 · fix · fixed 3a1b2c4
Wanted: the Mood card's last line whole (the wiki, "The Mac app").
Came: cut after "today" in overview-lonely-dark.png.
Shows it: .build/debug/Boop --snapshots $TP/snap; open overview-lonely-dark.png
Evidence: f12-before.png, f12-after.png
```

The state is `new`, `fixed <commit>`, `owner`, `suggest`, `reverted` or
`not a finding`. Lane 4 writes "A person sees" and "It trips them
because" in place of wanted and came.

## 4. The architecture, once, at the end

Yours to do, not a tester's, and only reading. Look at where the night
pointed: the files the fixes touched most, findings with one cause,
rules of [the wiki](../../../documentation/wiki.html#rules) that a fix had to
work round, code and docs that say one thing twice, tools nothing ran.
Write at most five suggestions, the biggest win first, each with what to
change, what it would remove or make simpler, about how big it is, and
what could break. **Change nothing for them**, however small it looks.

## 5. The report and how the night ends

`$TP_OUT/report.md`, and the same to the owner, short enough to read in
two minutes:

1. The branch, the rounds run, and the counts: found, fixed, for the
   owner, suggested.
2. **Fixed**: one line each, with the commit and how it was tested again.
3. **For you to decide**: one line each, the most worth doing first, with
   its pictures.
4. **Suggestions** from §4.
5. What only the owner can check (TESTPASS N), named only where the
   night's fixes make one worth doing.
6. The crumbs left, and where `$TP_OUT` is.

Then leave things as TESTPASS §5's last line says, with one difference:
the board goes back on `main`'s build, not the branch's. Push the branch
and open a pull request with the report as its text, and give the owner
its link. Never merge it. Merging, and flashing the fixes for everyday
use, are the owner's. The worktree stays until the pull request is
merged or closed.
