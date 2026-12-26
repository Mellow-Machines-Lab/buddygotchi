# The net under Boop's feelings

Ten feelings, 0 to 1, weight which face, ask, whim and small talk Boop picks.
A small net works them out. Its numbers are learned from words you can edit.

```
 souls/*.md, moods/*.md, feelings.md      the words: what you change
        │  judge.py     a strong model scores every choice at the training mix's moments
        ▼
 race.py                trains one table a seed, keeps the best on moments it didn't learn from
        ▼
 characters/boop/steering/feelings.json   about 1,100 named numbers
        ▼
 app/BoopKit/Page/FeelingsNet.swift       the app reads it; no special cases in code
```

## To change what Boop does

1. Edit `characters/boop/steering/feelings.md` (or a soul, or a mood).
2. `make -C internal feelings`. It scores the moments by the new words (10 to
   30 minutes, on your own Claude plan) and trains (a minute). Run
   it again if it stops: it goes on from there.
3. Read what it prints: the score on hidden moments, and what moved.
4. `.build/debug/boopdev eval`, and `boopdev feel DIR` on a kept day.
5. `.venv/bin/python balance.py` here: whole days, and the owner's own answers.
6. `python3 internal/tools/net/mix.py keep`, and commit the scores with the numbers.

One number can also be changed by hand in `feelings.json`; the next training
writes over it.

## To make Boop livelier, or calmer

Change `bias` in `liveliness`, at the top of `feelings.json`, from -1 to 1. No
training is needed, and training leaves it alone. At 0 Boop does what it learned.
Higher makes doing nothing worth less, so it asks, moves and talks more. `at` leans
it at a moment: `"late": -1` takes 1 off late at night. The sum stays from -1 to 1,
and the limits hold at any value. `balance.py --lively 0.5` tries one number for
every moment first.

It is full by day, half while an agent works, and as learned late at night or
while Boop looks lonely. That follows the owner's picks between the same days
played both ways, and his wish for calm while agents work.

## The training mix

`mix/` holds the made-up moments and the judge's scores, in versions.
`versions.json` says what each version learns from and why it changed. A
version may add a set, drop moments, or change how much a set counts.

| Set | For |
| --- | --- |
| `v1`, and later ones | Learning |
| `choose` | Picking between nets, as often as you like |
| `hidden` | Measuring the last few, seldom. It never changes, and nothing learns from it |

To change the mix: make moments with `days.py`, `mix.py add NAME FILE`, add a
version to `versions.json` with its note, and teach. Keep the version only if
its net does better. An older version stays, so its net can be built again.
`mix.py check` (in `make -C internal tools-test`) fails when a set changed, or
a hidden moment is learned from.

Real days never go in `mix/`: they stay in `data/`, on one Mac, and only
check a net.

## How it works

| Step | What |
| --- | --- |
| Something happens | It pushes some feelings up or down. A push has less room the stronger the feeling is |
| It leaks | Some of a push goes to feelings near it: proud lifts playful |
| Time | Each feeling fades by its own half-life |
| Now | The hour, a long day, a day with no touch, and time since the last touch add to them |
| Temperament | A soul's temperament leans the pushes, the fades and the choices |
| A choice | Every face, ask and whim is one row: a bias, how it leans on each feeling, and on what is true now. The softmax of the rows is how likely each is |

Example: praise at a quiet moment pushes happy and "wants company". `pleased`
and `affectionate` lean on those two, so they come up more.

## What stays in code

Limits, not taste: asks a day, the time between two asks, no playful ask while
Boop is upset, none while an agent works or you're busy, and two high fives a
day, held up or asked. Training holds
those (`Rows.held`), and `FeelingsNetTests` checks them.

## The files

| File | What |
| --- | --- |
| `days.py` | Makes up whole days of events, and the moments in them. No real words are used |
| `judge.py` | Asks the model for a score of 0 to 10 for each choice |
| `tables.py`, `nets.py` | The names and numbers the app has, and the nets |
| `race.py` | Training and the score: 0 is a random pick, 100 the judge's best |
| `teach.py` | All of it, in order. `--bigger` trains a bigger net beside it |
| `balance.py` | Whole made-up days where the net decides: how often it asks, moves and talks. Fails at more than two high fives a day |
| `mix.py`, `mix/` | The training mix and its versions |
| `mix/taste.json` | The owner's own answers. `balance.py` tests a net on them, and nothing learns from them |
| `data/` | What a run is working on, and real days. On this Mac only |
