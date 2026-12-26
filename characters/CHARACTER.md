# Characters: the pack spec

A **character pack** is one folder that says who the buddy is: its moods, how
it looks, how it sounds and how it talks. The **engine** (the Mac app, the
firmware and the simulator) knows none of that. There is one pack: Boop, the
gel slime, in `characters/boop/`.

Read §1 for the idea and one worked example. Read the rest when you change a
pack.

| To | Read |
| --- | --- |
| Change a mood, a face's meaning or how fast a mood fades | §4, §5 |
| Change how Boop talks, or add a soul | §7 |
| Change a line on a sign, or what Boop notices | §7, `sign-lines/everyday.md` |
| Change when a recorded take plays, or an invite | §8 |
| Draw a face, or know what the board asks of one | §9 |
| Change how the body moves | §15 |

## 1. The idea

The engine asks the pack four questions, at fixed points:

```mermaid
flowchart LR
  E["The engine<br/>what happened, and when to react"]
  E -->|Which moods, and what do they mean?| A["character.json"]
  E -->|How do you look in this state and mood?| B["firmware/ and rig/"]
  E -->|How do you sound?| C["voice/ and mac/takes.tsv"]
  E -->|Who are you, in words?| D["steering/"]
```

| Fixed by the engine | Decided by the pack |
| --- | --- |
| The states (§9), and when they change | How each state looks and sounds |
| That a mood is picked after an event, and which event moves it (`MoodRules`) | The moods' names, faces and fades |
| When Boop may speak | The takes, the signs and the souls |
| The protocol | |

### One moment, from the engine to the pack

The tests failed twice, and now they pass. This is what each side does:

1. **The engine reads the event.** Its rules call it `checkFixed`, a check that
   passes after it failed.
2. **`character.json` says it is a skit.** The skit `fix` lists that slot, so
   this moment gets a voice take, a clip and an invite:
   ```json
   {"id": "fix", "slots": ["checkFixed"], "clip": "flop",
    "invite": {"pose": "palm", "touch": "tap", "payoff": "highfive"}}
   ```
3. **`sign-lines/everyday.md` offers the sign.** The engine keeps the rows whose tags all
   hold, and picks one of those with the most tags:
   ```
   - [aside fix] {what}: green again.
   - [aside fix tests] Phew. The tests pass!
   - [aside fix hard tests] Finally! The tests pass.
   ```
   Two failures make it `hard`, so the last row wins.
4. **`recordings.jsonl` finds the recording.** Its label for
   `sentence.fix.tests-finally` needs a check fixed after two or more failures,
   which is true now. `mac/takes.tsv` has that take for the face that
   shows, and the board plays it from `voice/voice.bin`. A sentence said aloud
   shows on the sign, in place of step 3's words.
5. **`rig/clips/flop.json` moves the body.** Boop goes flat against the glass
   and slides down in relief.
6. **`firmware/` draws it all,** in the face the engine asked for, then holds
   up a palm. A tap plays `rig/clips/invite-highfive.json`.

With the writer on, its own words take the place of steps 3 and 4 (§7). The
rest is the same.

## 2. How the builds read it

The builds do not read `characters/boop/` directly. `python3
characters/charactergen.py --stage` first lays out what they need in
`.character-build/`, which git ignores:

- `firmware/`: the pack's own, with two headers made from its files,
  `moods.h` (§9) and `rig_tables.h` (§15).
- `pack/`: what the app bundles. It leaves out the firmware, the rig, the
  voice file, the tools and the tests.

`firmware/tools/pio.sh` and `make -C internal build` stage by themselves.

To see a change to the pack on a real Boop:

- **The Mac** reads its pack at launch. Restart the app.
- **The board's face** is compiled in. Flash it again.
- **The voice** is on the board's microSD card. Copy `voice/voice.bin` to the
  card as `boop/voice.bin` with a card reader. `internal/tools/boopctl card`
  does it over USB, slowly.

## 3. The folder

```
characters/boop/
  character.json          its name, moods, faces and skits            §4, §5
  steering/               who it is, in Markdown                      §7
    souls/classic.md  souls/<id>.md  writer/instructions.md  moods/<mood>.md  memory/nightly-instructions.md
    manners.md  words.md  feelings.md  feelings.json  sign-lines/everyday.md  sign-lines/replies.md  sign-lines/dreams.md
  voice/voice.bin         its recordings, for the board's card; built  §8
  mac/takes.tsv           the table of those recordings               §8
  mac/passing.tsv         the Mac's words for what the face does
  firmware/               its faces' code and art                     §9
  rig/                    its moves: looks.json, clips/<id>.json      §15 (the Mac reads each clip's `ms`: a line waits for it)
  demo/                   its demos                                   §13
  scenes/                 the shows it acts out                       §14
  studio/                 its preview in the Character Studio         §12
  design/ tools/ tests/ evals/   what it is made from and checked with
  LICENSE                 its own licence; without one, the repository's MIT
```

Three things are required: `character.json`, `steering/souls/classic.md` and
`firmware/`. Everything else is optional, and a pack without it does less. A
pack has both `voice/voice.bin` and `mac/takes.tsv`, or neither.

A pack commits its built files, but for the voice file: it's large, so git
ignores it and staging makes it from the recorded takes, in seconds, when it's
missing or of another version than `mac/takes.tsv`.

### Check the pack

```sh
make -C internal build && .build/debug/boopdev check   # does it play?
python3 characters/charactergen.py --check             # does it build?
make -C internal fw-test                               # its faces, on the Mac
```

- `boopdev check` says whether a pack **plays**. It reads the pack as the app
  does: moods, steering and its budgets, faces, voice and demos.
- `charactergen.py --check` says whether it **builds**. It also lists gaps:
  what the pack lacks that does not stop it, such as no signs.
- `fw-test` runs the engine's firmware tests on a stub face, and the pack's own.

A pack that passes all three works.

## 4. `character.json`

Boop's, cut to two of its 7 lasting moods, two of its 19 faces and one skit:

```json
{
  "id": "boop",
  "name": "Boop",
  "version": "0.2.0",
  "default_mood": "calm",
  "startup_mood": "happy",
  "lasting": [
    {"id": "calm", "meaning": "Settled, the resting mood: nothing much is happening."},
    {"id": "cross", "meaning": "Cross: a failure, pokes or shakes that keep coming…",
     "levels": ["annoyed", "grumpy", "angry"], "fade": {"minutes": 6}}
  ],
  "moods": [
    {"id": "calm", "family": "settled", "face": "A calm face: all is well…"},
    {"id": "annoyed", "family": "frustration", "settles": "cross",
     "face": "An annoyed face: a small failure…", "face_not_for": "A win."}
  ],
  "skits": [
    {"id": "win", "slots": ["doneLong", "doneVeryLong"],
     "invite": {"pose": "palm", "touch": "tap", "payoff": "highfive"}}
  ]
}
```

| Key | Required | Meaning |
| --- | --- | --- |
| `id` | yes | Lower case, digits and `-`, at most 24 characters. The board reports it (§10) |
| `name` | yes | What the app shows |
| `version` | yes | At most 16 characters (§10) |
| `default_mood` | yes | The resting mood. Moods fade toward it, and an unknown mood reads as it |
| `startup_mood` | no | What the board shows before the Mac sends a mood. Without it, `default_mood` |
| `lasting` | yes | The moods the buddy settles into (§5) |
| `moods` | yes | Every face the Mac may ask for (§5). The order is the firmware's `Mood` order |
| `board_faces` | no | The rare meme faces, after `moods` in that order. A Moment shows one only where a rule names it (`RulesDecision.meme`). No rule names `squint` yet |
| `skits` | no | The moments with takes of their own (§8). Without it, only replies and waves have words |
| `acts` | no | What the pack draws while the tests, a push or a build run, in a sentence the brain reads. By kind, then `start`, `pass` and `fail`. `{name}` is the creature's |
| `studio` | no | Its preview in the Character Studio (§12) |

Unknown keys are ignored, so a newer pack loads in an older engine.

## 5. Moods

Two lists that are easy to mix up:

- **A lasting mood** (`lasting`) is how the buddy feels, for minutes. Boop has 7.
- **A face** (`moods`) is what the board draws under one name. Boop has 19. A
  Moment may show any of them for a few seconds.

They meet on the wire: the `state`'s `mood` is always a face, the one the
lasting mood rests in. Calm rests in `calm`. Cross rests in `annoyed`,
`grumpy` or `angry`, by its level.

### Example: Boop gets cross, and gets over it

| What happens | Lasting mood | Face on the wire |
| --- | --- | --- |
| A quiet afternoon | calm | `calm` |
| Two quick pokes | calm: an annoyed face, no more | `calm` |
| A third poke, and it means it | cross, level 2 | `grumpy` |
| You stroke it | cross, level 1 | `annoyed` |
| 6 minutes pass | calm | `calm` |

Code runs all of it: `MoodRules` says which event starts a mood, raises its
level or eases it, and the pack's `fade` says how long it lasts. No model
picks a mood. [Mood](../documentation/product.md#mood) has the rules
for making up.

Each face in `moods`:

| Key | Required | Meaning |
| --- | --- | --- |
| `id` | yes | Its name: lower case and `_` |
| `face` | yes | What it means for one Moment |
| `settles` | unless a lasting mood has its name | The lasting mood this face reads as |
| `face_not_for` | no | When the face is wrong |
| `family` | no | A group of related faces, for designers. The engine does not read it |

Each mood in `lasting`:

| Key | Required | Meaning |
| --- | --- | --- |
| `id` | yes | Its name. It rests in the face of that name, unless it has `levels` |
| `meaning` | yes | When the buddy is in it, in plain words |
| `not_for` | no | When the mood is wrong |
| `fade` | no | It leaves after `minutes`, to `to` (the resting mood without it). `holds` stops the clock while an agent is `working` or you are `away` |
| `levels` | no | The face at each level, mildest first |
| `names` | no | What the Mood card calls each level: "A little cross", "Cross", "Very cross" |
| `hint` | no | For the person: what they can do about it, in a pet's terms, with no minutes. `{name}` is the buddy's name |
| `hints` | no | The hint at each level, over `hint` |
| `eased_hint` | no | What the card says when a stroke or a word helped and was not enough |

A mood named `lonely` belongs to closeness: it can begin only while closeness
is low, closeness sets its level, and it ends when closeness is no longer low.
Two other things end it sooner. Kind words make Boop happy. A very long turn
that fails, or an agent that gives up on a red check, makes it sad.

## 7. Steering

The files that say who the buddy is, in plain Markdown. They are read-only
while the app runs.

| File | Needed | Holds | Read by |
| --- | --- | --- | --- |
| `souls/classic.md` | yes | Who it is, and its own way of talking | The writer, the agents' brief; its front matter, the rules |
| `souls/<id>.md` | no | Another way of talking | The writer, the agents' brief |
| `decision/page-template.md` | no | What a decision model reads, with blanks (`PageFields`) | A model that decides. The rules read the same facts in numbers |
| `writer/page-template.md` | no | What the writer reads at each moment, with blanks | The writer |
| `writer/instructions.md` | no | How the writer answers: what makes a good line, and the JSON | The writer. Without it, the pack has no writer |
| `moods/<mood>.md` | no | How it is and sounds in one mood, and what wins it back | The writer, when the mood changes. A missing one reads as the resting mood's |
| `speech/voice-card.json` | no | The made voice: the service, the model, the voice, its pitch and pace | Live voice |
| `recordings.jsonl` | no | A label for each recorded line (§8) | The search |
| `memory/nightly-instructions.md` | no | How the memory is written again each night | The dream. Without it, no dream writes |
| `manners.md` | no | What it does at a lock, an unlock, a hello, a check-in, a run of pokes, an answered agent, another Boop's wave and an idle sign, and how it takes a finish: its size, its card, which line fits and whether it may ask for a touch, by mood and moment | The rules |
| `words.md` | no | What you may say to it, and the reply each phrase gets | The rules |
| `feelings.md` | no | What moves it to a face, an ask, a whim or small talk, in your words | The training, never the app |
| `feelings.json` | no | The numbers learned from those words, the souls and the moods | The rules |
| `sign-lines/everyday.md` | no | The captions it holds up, and what it says of a moment | The rules |
| `sign-lines/replies.md` | no | What it holds up when you talk to it | The rules |
| `sign-lines/dreams.md` | no | What it holds up as it tells a dream | The rules |

The rules never read prose. They answer from the page's facts. So a change
to `souls/classic.md`'s text changes what Boop says, never when it reacts. Some files
have a budget in tokens (`Steering.Budget`). `boopdev check` measures them,
and the app logs a file that is over and still uses it.

### A soul

`souls/classic.md` and each file in `souls/` have the same parts. A new soul is one new
file and no code. Cut from `souls/grumpy.md`:

```markdown
---
name: Grump
about: Huffs at everything and hates being interrupted. Melts when you stroke it.
temperament: grumpy
face: grumpy
sample: a whole yearly toggle. and it works. fine. up top. quickly
---
PERSONALITY
Boop is gruff, easily put out and always on the person's side…
At heart Boop is grumpy: easily annoyed by interruptions, but it softens with a stroke…
Where it has a take, it shows:
- A win gets a grudging nod, and a proud face it tries to hide.

VOICE
A small grump of a pet: a tiny old man in a blob's body…
- Put out, dry, fond underneath: "codex broke login. again. of course it did".
Where it stops. No swearing, not even damn or hell. No slurs, ever…

EXAMPLES
(worked moments: what the writer is told, and the line this soul answers with)
```

| Part | Says |
| --- | --- |
| `name`, `about` | What onboarding and Settings show |
| `sample`, `face` | The line it says there, and the mood it says it in (`happy` with none) |
| `swears` | Optional: `true` lets it swear, in the writer's words and the recorded takes |
| `calls` | Optional: a title it uses for you now and then, such as `bestie` (`AddressTitle`) |
| `temperament` | Optional: `gentle`, `grumpy` or `provocative`. It leans the rules where they have a choice (`Temperament`) |
| `PERSONALITY` | Who it is. The opening and the "At heart" sentence also go to the agents' brief |
| `VOICE` | How it sounds, and where it stops |
| `EXAMPLES` | The same moments as in `souls/classic.md`, in this voice, so every answer format is shown |

A soul changes the words, and its temperament leans the rules. The faces, the
moods, the memory and the recorded voice stay the same.

`souls/classic.md` alone also sets the check-ins, in its front matter:
`working_heartbeat` (seconds between check-ins on a turn, Boop's `240-360`)
and `idle_heartbeat` (seconds between idle ones, Boop's `900-1800`).

### `manners.md`

One row is `- [moment tags] way`, such as `[lock cross] snub`. The first row
whose tags all hold wins, so the order is the priority. The file's comment
lists the moments, their tags and their ways. A mood's id, or `low`, may be a
tag of any row: to have a sad Boop turn away at your lock too, add
`- [lock sad] snub` above the plain rows.

A finish has four moments here: `finish` (how big), `card` (where another
agent's says whose it was), `line` (which of an agent's lines fit) and `ask`
(whether it may ask for a touch, such as a high five). `[finish win sad] small`
keeps a sad Boop's win small; take it out and a win of 15 minutes is a gold
rush again. `[card chat other] nothing` leaves another agent's chat reply to
the row. `partly` is a turn whose last message says part of it isn't
working, or whose push failed, or a win or a "done" with a check still red, and `fedup` one
whose prompt of yours sounded fed up. `[finish partly] small` stands above every
win, so gold and confetti want no sign of a part missing, and `[ask win partly] no`
keeps the high five for work that is all there. `often` is a day that
had three gold rushes already: `[finish win huge often] medium` keeps gold rare.

`lock` and `ask` keep it from nagging: `[lock said] slight` says good night
once, `[lock waved] slight` keeps a real goodbye to one an hour, the plain
`[lock] slight` gives a coffee a small wave, `[ask quiet reached] no` and
`[ask look reached] no` keep a Boop left alone to one try for you in 2 hours,
and `[ask back] no` keeps a hello's ask to the day's first and to hours away.

`thanks` is your answer to an agent. `[thanks again] nod` keeps the words off
it for ten minutes after a spoken one, and `[thanks instant] nothing` lets an
answer faster than a hand go by.

`poked` is the third quick poke or shake: `play` is a big mock huff that moves
no mood, `cross` is meant. Its tags are what Boop felt before the run
(`playful`, `tired`, `tense`…), whether an agent works, and the runs before it.
`[poked rested] play` stands above `[poked working] cross`, so a run after a
good while is play at work too, and `[poked acted working] cross` keeps that to
one in two hours: over a workday both happen.
`[poked tired] cross` means a tired Boop has no patience; put `- [poked] play`
in place of the last row for a Boop that nearly always plays. Lines for the two
are apart: `poked_lots` when it's meant, `poked_play` when it isn't.

`limit` says from what percent left Boop first tells you of an agent's limit:
`[limit] 10`, and `[limit fast] 50` where it would run out early at this pace.

### `feelings.md` and `feelings.json`

Write what Boop should do in `feelings.md`, in plain words. `make -C internal
feelings` has a model score made-up moments by it, trains a small net on the
scores, and writes `feelings.json`
([how](../internal/tools/net/README.md)). The app reads only the numbers.

### Lines with tags

`sign-lines/everyday.md`, `sign-lines/replies.md` and `sign-lines/dreams.md` share one form: `- [tags] words`. A
line fits only when all its tags hold. The words may have slots, such as
`{words}` (a phrase of yours).

**Example.** You type "this is still broken, again" to an agent at 23:00. The
reading is: a fix, frustrated, "still broken". These lines fit:

```
- [frustrated] {words}?!     → "still broken?!"
- [fix frustrated] bug, again
- [fix night] bugs at night?
```

Lines with your own words come first (at most three), then tagged lines, then
plain ones. Up to six are offered, and the rules pick one.

The kinds of line in `sign-lines/everyday.md`:

| Tag | When Boop uses it | Slots |
| --- | --- | --- |
| a prompt's reading: `fix`, `frustrated`, `named`, `essay`… | It reacts to your prompt | `{words}`, `{WORDS}` |
| `idle` | A musing, in a quiet stretch. Half of those that fit rest once shown, so a dozen or more keep Boop from repeating itself. `[idle missed]` calls you, after 2 hours with no touch or word | `{turns}`, `{thread}` |
| `notice waiting` | A thread's turn ended a while ago and you haven't been back. It may have failed, so say it has news, never that it is done. `[notice waiting asked]` when it ended by asking you something | `{thread}` |
| `special` | The first hello of a special day. A line with no words holds up nothing, as `[special low]` does | `{day}` |
| `world`, `world boop`, `world wave`, `world heart`, `world cheer` | Another buddy reaches out | |
| `invite tap`, `invite stroke`, `invite lift` | The word beside the place to touch | |
| `lost` | You said something and the writer had no answer, twice. The first such line, held low with no sound. Never one that could pass for an answer | |
| `remark <which>` | How now differs from your usual: `fast`, `slow`, `run`, `five`, `ten`, `best`, `lateOne`, `first`, `early`, `late`, `soon`, `longBreak` | `{n}` |
| `aside <moment>` | One sentence about what just happened (below). `{what}` may be "writing the report", "the tests" or "Fix Safari export": read your row with all three | `{what}`, `{n}` |
| `noticing <report> <pattern>` | It notices something of your day (below) | `{n}` |

A remark's or a noticing's row may name its recorded sentence with `take=<id>`
(§8). What Boop says at any other moment is found by its label. The calendar's
tags work in every file: `morning`, `night`, `friday` and the special days.

**An aside** is held low. `{what}` is the check ("the tests") or what the turn
was about ("writing the report"), so a row must read well with either: no "is".
The moments are `win`, `upset`, `fix` and `oops` (a first or second failed
check). More tags narrow a row: `long`, `hard`, `glum`, `partly`, `check`,
`stuck`, `again`, `swear`. A win with a part missing takes only `partly` rows. Some moments are for the voice alone and show no sign:
`back`, `ship`, `goodnight`, `pet`, `woken`, `lifted`, `quick`, `boom`,
`better`. `still_cross`, `still_sad` and `made_up` are for making up.

**A noticing** names a signal, then a pattern: `again`, `late`, `ended_long`,
`many`, `burst`, `ended`, `first`, `started`, `arrived`, `longer`, `long`,
`quiet`, or `asked`, your own alert told on the board (`{n}` is the minutes
left, and a row has no take). More tags must match the report's facts, as in
`[noticing focus long code] deep in the code today`. **A pattern with no row
never plays, so these rows decide what Boop notices at all.**

Limits:

| Line | At most |
| --- | --- |
| A sign | 18 Latin columns and 36 UTF-8 bytes. A full-width character takes two columns |
| An aside, a noticing or the writer's sign | 50 characters, in two rows of 26. A longer line of the writer's keeps the last whole sentences that fit (`WriterAnswer.fitted`), so end on the joke |
| A phrase of yours in a reply | 12 characters |

Keep the pack's own lines in printable ASCII. Your phrases may also hold
[Chinese, Japanese and Korean text](../firmware/README.md#display-text).

### `words.md`

One row is `- [reply tags] phrase | phrase`, such as `- [thanks luck] wish me luck |
fingers crossed`. The first row with a phrase that is in your words wins, so the
order is the priority. The file's comment has the format: sets of words
(`<good>`), a gap (`...`), "the whole of it" (`=`), "only in a question" (`?`),
and how a "not" turns a word round. Code knows these rules and no phrase.

The tags after the reply pick its sign in `sign-lines/replies.md`, its recording,
its face and what it does to the mood. For example, `[comfort sad]` makes Boop
sad with you, `[comfort worn]` lets it say "slowly", and `[comfort code]` puts
it on your side against the work, with a grumble. `[hehe about food]` is its own
answer to what it eats: the sign says it, and the voice only giggles.

A thread is named by its whole name, or by one word of it that is no ordinary
word. When several are, the one with the most of your words is meant. The ordinary ones are in `[common]` and in the sets.

With no row, a question gets a shrug (`dunno`), a few plain words an "mm-hm"
(`listen`), and the rest a `huh`. To teach Boop a phrase, add it to the row that
fits, and to `internal/app/Tests/examples/words/said.tsv`.

### `sign-lines/replies.md` and `sign-lines/dreams.md`

**Replies.** When you talk to Boop, its answer is one of 11 replies: yes, no,
huh, hello, bye, thanks, ouch, comfort, hehe, status or hush. A line's first
tag is the reply, and more tags narrow it: `[hello morning] morning!`,
`[bye working] i got this`, `[bye waiting] psst, one waits`. While Boop is cross, sad or lonely, a `low` line
beats the plain ones: `[hello low] oh. hi.` in place of "hi hi!". The tags of
your words' row in `words.md` narrow it too: "never mind" gets a `small` line, good news a `news` line,
`[thanks news] go you!`, and a sorry a `sorry` one. A `huh` plays as `dunno` at
a question, and as `listen` at something you told it. "Happy halloween" gets a
`holiday` line back.
A `status` reply needs no line: it holds up a fact, such as `2 working, 1 idle`.
A `hush` makes Boop quiet for half an hour. The `bye` lines also show at your
lock of the Mac.

**Dreams.** The tags are about you (`fond`, `distant`, `here`, `late`), the
agents (`failed`, `clean`, `long`, `quiet`, `poked`) and the calendar. Put
the lines about you first: the file's order counts.

## 8. Voice (optional)

A pack with a voice has recorded **takes**. The rules decide when Boop speaks.
The pack decides what there is to say. A pack without a voice shows faces and
plays sound effects.

| File | Is |
| --- | --- |
| `voice/voice.bin` | The recordings, on the board's microSD card |
| `mac/takes.tsv` | The table the Mac picks from. Its first line after the comments is the voice's version |

One row of the table, with its columns named:

```
id        sentence.fix.tests-pass__happy
text      Phew. The tests pass!
part      sentence
meaning   fix.tests-pass
kind      phrase
moods     happy pleased amused affectionate excited proud mischievous smug
(empty)
ms        1806
```

| Part | Its meaning column | Plays |
| --- | --- | --- |
| `skit` | The skit's id | A sound, a word or a phrase |
| `reply` | The reply's name, or `dunno` | The same, to your words |
| `nudge` | The request's kind (`approve`, `question`, `plan`) or `shared` | A short call |
| `sentence` | The sentence's id | A whole sentence |

**When a take fits is its label's to say.** `steering/recordings.jsonl` has one
row for each line, and a second row for a line that suits two moments:

```json
{"line": "sentence.win.finally", "words": "Phew. Finally done!", "purpose": "relief", "needs": ["finished", "finished_long"], "say_when": "A long task is done at last, after a lot of time."}
```

| Field | It says |
| --- | --- |
| `line`, `words` | Which take: `<part>.<meaning>` and its words, `{title}` where it says yours |
| `purpose` | What the line is for: `cheer`, `relief`, `report`, `yes`, … (`Purpose`) |
| `subject` | What it names, if anything: `tests`, `plan`, `mail`, … (`Subject`) |
| `needs` | What must be true before Boop may say it (`Fact`). `retired` is never true |
| `say_when` | When it fits, in one plain sentence, for the search by meaning |
| `reads` | Only where the spoken words would look like a typo: how they're written on a screen. The Japanese "Are?" reads "Aré?" |

A new line needs its recording and its row, and no code. `boopdev check` names a
row that doesn't fit and a take with no row.

**How a take is picked.** First the limits: the search (`RecordingSearch`) keeps
the takes that are true now, name the moment's own subject or none, and were
recorded for the face that shows. Then the wish: each take left gets points for
the purpose and the length asked for, for how closely it fits, and for not having
been said lately, and the best one is said. With none left, Boop says nothing.
A swear plays only when failures pile up, and only for a soul that swears.

**Under a line of the writer's** (`NearestRecording`) the writer writes its sign first,
then copies one of the few true takes it is shown, or a take that means the line is found,
or else a sound plays. To your words, a take that needs `praised`, `joked`, `playful` or `person_sad`
must agree with how the writer read them (`heard`), or with a face that laughs. Which sounds is the labels' to say: `written_bright`, `written_soft` and
`written_cross` in `needs` are the three kinds of face a line may have.

A new voice file is a new version. A board whose card has the old one stays
silent until you copy the new one.

### Skits

`skits` in `character.json` names the moments with takes of their own, and the
rules' slots they play at (`RulesDecision.Slot`). Boop has four:

| Skit | Plays when | Then it asks for |
| --- | --- | --- |
| `win` | A turn of a minute or more is done | A tap on its palm: a high five |
| `upset` | A turn fails, or a check fails the third time in a row | A stroke on its back: a sigh |
| `fix` | A check passes after it failed, but for a small fix after another in the same turn (with the clip `flop`) | A tap on its palm |
| `back` | You are back after a break | A stroke on its cheek: a purr |

| Key | Holds |
| --- | --- |
| `id` | At most 15 letters, digits or dashes |
| `slots` | The slots it plays at. A slot belongs to one skit |
| `clip` | Optional: a clip of the rig (§15) that starts with the face. At most 15 letters, digits or dashes |
| `invite` | Optional: a `pose` (`palm`, `lean`, `back`, `nose`, `up`), the `touch` it wants (`tap`, `stroke`, `lift`), the `payoff` (`highfive`, `purr`, `sigh`, `giggle`, `wiggle`), and `times`, 1 to 3 |

The pack does not load if one of these is wrong. The skit says which kind of
moment may ask. Which action Boop asks there, or none, follows its mood
(`Actions`).

**How often Boop invites** is code's (`Feelings.asksADay`, `InviteLedger`): 2
full asks a day, an hour apart. Past that, a strong wish is only an *offer*: the
pose for 3 seconds, with no word, and no miss if it goes by. For 20 minutes
after an ask or an offer, Boop asks nothing. Whatever decides, 10 asks a day is
the most, and there are none on a call or while something needs you. After 3
misses in a row of a pose, it skips every second ask of it. An ask waits 6
seconds, or 12 the very first time. The
label shows until you have answered that pose 5 times. The board says how each
ended: `answered`, `missed`, `late` or `cut`.

### Sentences

A take of part `sentence` is a whole line. For a remark or a noticing, where
the board's voice has a row's sentence in the face that shows, only such rows
are picked from. The board says that sentence and shows that row's text, so the
voice and the sign agree.

Boop remembers its last 12 spoken choices and prefers others. After a phrase
from abroad ("Yatta!"), it prefers ordinary ones for the next six.

### Where the recordings come from

The board's voice is built by `tools/voicegen/` from recordings kept in the
pack. Each bank has its plan and manifest beside it:

| Bank, in `boop/design/assets/` | Holds | Used by |
| --- | --- | --- |
| [`boop-voice-v1`](boop/design/assets/boop-voice-v1/README.md) | Every take of the board's voice, and the titles. How to record more is there | `voice.bin`, `takes.tsv` |
| [`boop-work-v1`](boop/design/assets/boop-work-v1/README.md) | "Tap tap. Coding!": lines while an agent works | Every body, streamed from the Mac, where live speech does not say them |
| [`boop-notifications-v1`](boop/design/assets/boop-notifications-v1/plans/notifications.json) | Your alerts' lines (mail, a meeting, a reminder…). The one swear for mail needs a soul that swears | The Windows companion |

Neither of the last two is on the board's card. They change neither the
board's voice version nor the protocol, and no text goes to a voice service
when they play.

## 9. Faces

A **face** here is the code that draws the character on the board, and makes
its sounds. The engine says what to show: a state and a mood. The face decides
how it looks. It is a C++ class behind `render::Face`
(`firmware/src/render/face.h`), and that header is the exact contract.

```mermaid
flowchart LR
  M["Mac: state<br/>base working, act terminal, mood cross"] --> F["render::Face"]
  D["Mac: do<br/>task_complete, happy, sign"] --> F
  T["Board: a touch"] --> F
  F --> S["The screen"]
  F --> C["Sounds, by cue"]
```

### Every state a face is asked for

The engine asks for any of the pack's moods with any of these 21 states, and a
face must answer for all of them. It may draw the same design for several. The
names are the firmware's (`firmware/src/render/types.cpp`), and
`charactergen.py --check` holds this table to them.

**Looks** draw a Doing or an activity. Each lasts until the next one, and
shows when no Moment plays.

| State | When it shows | Sent by |
| --- | --- | --- |
| `idle` | Agents are open, and none is working | the Mac |
| `asleep` | You are away or the Mac is locked with no agent open, or all has rested for an hour by day, 10 minutes at night, your hands too | the Mac |
| `working` | An agent works, with nothing more exact to show. In chat mode, `act` says the stage (below) | the Mac |
| `tool_use` | Typing: an agent edits, plans or uses any other tool | the Mac |
| `analyzing` | Looking: an agent reads or searches | the Mac |
| `terminal` | Running: a command, the tests, a build, or helpers at work | the Mac |
| `waiting` | A tool takes its time. Nothing is asked of you | the Mac |
| `needs_you` | An agent waits for your approval or answer | the Mac |
| `planning` | No longer sent. The gel shows typing | no one |
| `searching` | No longer sent. The gel shows looking | no one |
| `testing` | No longer sent. The gel shows running | no one |
| `delegating` | No longer sent. The gel shows running | no one |
| `no_app` | No longer shown. With the Mac lost, the board shows `idle` with a plug, then `asleep` | no one |

**Moments' animations** play once over the look, or `loops` times (1 to 6),
then go.

| State | When it plays | Sent by |
| --- | --- | --- |
| `task_complete` | A work turn ends: the finish. `outcome` is `success` or `failure`, and `loops` its size: 1 small, 2 medium, 3 big | the Mac |
| `wake_up` | You come back after a long break | the Mac |
| `notice` | You named it in your prompt. It looks up at you | the Mac |
| `reply_ready` | No longer sent. A chat's end is a nod, a wince or a tilt: a `react` with its `reply` | no one |
| `gesture` | The board's own answer to a touch, one variation each: `handoff`, `stroke`, `ruffle`, `nose`, `tickle`, `dizzy`, `pickup`, `putdown`, `startle`, `peekaboo` (`render::Gesture`) | the board |
| `poked` | A poke | the board |
| `tap_spam` | The third poke in a row, and each after | the board |
| `listening` | You hold the button to talk, until the reply | the board |

A state a face does not know draws `idle`.

**Things that are not states.** They change how the look above is drawn:

| What | On the wire | Is |
| --- | --- | --- |
| A chat's stage | `act`: `chat_lean`, `chat_wondering`, `chat_waiting`, `chat_bored` | How long a chat has been quiet. The gel leaves its desk and deals a thinking move |
| A Moment with no animation | `react` | The look in another emotion for a while, maybe with a `reply` or a `clip` |
| A word of the work stream | `call` | Brought forward from the monitor |
| A work act | `wact` | The tests, a push or a build runs, then passed or failed. The gel shows it on the monitor and in the top line, and hops or flinches |

### What a face must do

- **Draw every state in every mood.**
- **Say how long each design is** (`loopMs`), and when the voice may start
  (`voiceMs`). A Moment with no length plays nothing.
- **Move with the engine:** blink, open the mouth while the voice speaks, press
  down under a finger.
- **Leave room for the lane,** the bottom 48 px of the 320 × 240 canvas: the
  row of agents and the caption.
- **Give its sounds** (`clips`) and when each plays (`cues`).

### What a face may do

Each has a default in `face.h`, so a simple face can leave it out.

| It may | Through | The gel |
| --- | --- | --- |
| Have several designs for a state | `variants`, `pick` | Yes. Never the same Moment's twice running |
| Choose a design by tags | `when`, `after` | Yes (below) |
| Say where its body is, so a touch there is Boop's | `bodyAt`, `barTop` | Its last frame's outline, and 12 px round it |
| Follow a finger, lean into it, slosh with a tilt | `finger`, `lean`, `tilt` | Yes |
| Draw the agents: the top line, the row, the list | `Strip`, `rowAt`, `drawer` | Yes, as small Boops |
| Hold an agent's card | `card`, `cardAt` | Yes, open on the black: its name, its title, and Boop beside it |
| Hold up a sign, a low sign, a finished turn's name | `SignShow`, `DoneShow` | Yes |
| Draw the work stream | `watch` | Yes, on the desk's monitor |
| Ask harder the longer you wait | `designMs` in needs you | The knock climbs at 20 seconds |
| Play an invite | `drawsInvites` | Yes |

The exact layout of the gel's screen is in the
[screen guide](../documentation/design/screen-guide.md).

### Whose touch is it?

1. A touch that **starts on the body** is Boop's: a poke, a stroke, a tickle, a
   lean.
2. One that **starts in the bar** (from `barTop` down) is the bar's: another
   agent, "+N", a swipe, or a pull up for the list.
3. One that **starts anywhere else** is the screen's: a swipe between agents, or
   nothing. A tap on the top line opens the front agent's thread.
4. While something needs you, a tap anywhere above the bar opens that thread. A
   finger held for a second dismisses it, till it asks once more
   (`Core.recall`).

A face that does not say where its body is counts as all body. The timings are
in `firmware/src/app/touch_gesture.h`.

### Tags

A tag is a fact that is true now (`state.when`). A design that needs tags
shows only while all of them are on. All of them are in
`firmware/src/render/tags.h`.

| Kind | Tags |
| --- | --- |
| Part of the day | `morning`, `day`, `evening`, `night` |
| Special days | `friday`, `newyear`, `valentines`, `halloween`, `winter`, `programmers`, `lunar`, `party` |
| How long it has worked or rested | `tier1` (1 minute), `tier2` (5), `tier3` (15) |
| How many agents work, added by the board | `busy` (2 or 3), `frantic` (4 or more) |
| You at the Mac | `typing`, `typingfast`, `reading`, `scrolling`, `scrollup`, `scrolldown`, `music`, `oncall`, `speaking` |
| Where the Mac's screen is | `macleft`, `macright`, `macup` |

Add a new tag at the end, so no pack's numbering moves.

### The pack's files

**On the board.** The staged `firmware/` (§2) is compiled into the build:

- `src/render/<face>/`: a folder for each face. Boop's is `gel`.
- `src/render/make_face.cpp`: `render::makeFace()`, which makes one. The
  board's face must draw into the panel's own pixels (`drawsNative`).
- `include/moods.h`: made by staging from `character.json`. Look a mood up by
  its name, never its number.
- `include/rig_tables.h`: made by staging from `rig/` (§15).

**On the Mac.** The pack needs nothing more. The Mac app shows the simulator,
which is the same firmware in a web page, so the Mac's face is always the
board's. With Boop on the screen, the popover shows that very Boop; with a
real board, a quiet one that makes no sound and never answers the Mac
([simulator/README.md](../simulator/README.md), One Boop in every window).
Built without Emscripten, the window draws only the eyes.

## 10. Who's on the board

The board's `hello` names the pack its firmware was built with:
`"pack":"boop 0.2.0"`. If that is not the Mac's pack and version, the Mac:

- says so in the popover ("Other character") and in its log
- keeps working: the board shows its startup mood for one it does not have
- speaks only if the card's voice is the app's (§8), which is a check of its own
- offers its own firmware for the board in Settings
  ([firmware/README.md](../firmware/README.md#updating-from-the-app))

Firmware too old to name its pack counts as the Mac's.

## 12. The studio (optional)

The [Character Studio](studio/README.md) plays the pack in a browser: every
clip, every face, and every skit with its invite answered or missed. It reads
them from the pack's files, so a pack needs nothing more to be in it.

A pack may add its own tools to a card, with `studio` in `character.json`:

```json
"studio": [
  {"id": "board-gel", "board": "gel", "icon": "studio/icon.svg",
   "scripts": ["design/slime-blob/sound/sfx.js", "studio/adapter.js"],
   "captures": "studio/review-sets.json",
   "families": {"settled": {"label": "Settled · low stimulation", "colour": "#7fb7a4"}}}
]
```

| Key | Is |
| --- | --- |
| `id` | The card's name. For a face's own card, `board-<face>` |
| `board` | Optional: the face the card is for |
| `scripts`, `styles` | Files the page loads, in order. One registers the adapter ([how](studio/README.md)) |
| `families` | Optional: a label and a colour for each `family` of the moods |
| `captures` | Optional: the only clip names the studio may save |
| `label`, `about`, `icon` | Optional: the card's text and image |

## 13. Demos (optional)

A demo is a script, `demo/<name>.jsonl`: agent work, touches and talk, in the
pack's own moods and words. Its recording, `demo/recordings/<name>.json`, is
what the board was sent as it played, and the simulator's page plays that at
once. How to write, record and play one: [DEMOS.md](DEMOS.md).

## 14. Scenes (optional)

A scene is one thing a show can mean, such as "it moved". A variant is one way
to act it out. An agent picks the scene. The Mac picks the variant, a different
one each time. Neither needs new code or a new flash of the board: the board
plays whatever script it gets.

```
scenes/scenes.json              the scenes, in the order they are asked
scenes/it_moved/column.json     a variant: Boop rides a column
scenes/it_moved/balloon.json    another: drop the file in, and it is in the mix
```

**To add a variant,** write `scenes/<scene>/<name>.json`, then:

1. Run `make -C internal build`, then `.build/debug/boopdev scenes`. It writes the
   variant's scenario from the scene's examples.
2. Run `internal/tools/boopctl sim scene-<scene>-<name>` and look at the pictures.
   `boopdev scenes --shots 8 --out DIR` gives more of them.
3. Run it again with `--accept`. `SceneTests` checks the rest.

**To add a scene,** add it to `scenes.json` with its question, the facts it
needs and an example, and write one variant. The agents' tool lists it by
itself. Keep to seven at most, so an agent still picks well: a new look is a
variant.

A variant is a play of `length` seconds, then `rest` seconds still:

```json
{"length": 4, "rest": 5,
 "items": [
   {"box": [440, 6], "x": 251, "y": 311, "ink": "floor"},
   {"boop": true, "x": 180, "scale": 0.4, "face": [[0, "focused"], [1.5, "proud"]],
    "y": [[1, 200], [1.6, 280, "back"]]},
   {"words": "{to}", "big": true, "x": 372, "y": 234, "ink": "good",
    "when": {"change": "better"}}
 ]}
```

| Part | What it says |
| --- | --- |
| The page | 502 by 410. Keep props between y 78 and 328: the headline is above, the next step below. The floor is y 308 |
| An item | One of `boop` (its foot at x, y), `box` `[w, h]`, `path`, `disk`, `words`, `rope`, or a `group` of them round one place. Those before `boop` are behind it |
| A track | A number that stays, or keys: `[seconds, value, ease]`. The eases are `smooth`, `steady`, `hold`, `back`, `fall` and `slow` |
| What has tracks | `x`, `y`, `scale`, `turn` and `alpha`; a box's `w` and `h`; Boop's `squash`, `lean`, `face`, `gazeX` and `gazeY` |
| `{to}`, `{choices.0}` | The agent's words for that fact |
| `{"of": "to", "by": 1.1, "plus": 12}` | A number from a fact. The larger of the numbers counts as 100 |
| `when` | On the file or an item: the facts it is for. A number counts how many there are |
| `line` | An outline that wide, in place of a filled shape |
| `ink` | `ink`, `dim`, `good`, `bad`, `gap`, `lane` (the agent's), or one of `scenes.json`'s |

## 15. The rig (optional)

The rig is how the body moves. At any instant the character is one number on
each of a few **channels**, such as `squash` or `gazeX`. A **clip** is a file
that moves some channels over time. The engine mixes the clips and the face
draws the result.

```mermaid
flowchart LR
  L["The look's clip, looping<br/>breathe"] --> X["The mixer"]
  M["A Moment's clip, once<br/>flop"] --> X
  X -->|a value on each channel| G["The face draws the pose"]
```

### Channels

| Part | Channels |
| --- | --- |
| Body | `squash`, `lean`, `lift`, `x`, `reach`, `melt`, `turn` (500 is its back to you, 1000 a whole spin) |
| Eyes | `eyeOpenL`, `eyeOpenR` (or `eyeOpen` for both), `eyeSize`, `gazeX`, `gazeY` |
| Mouth | `mouthOpen` |
| The glass it lives behind | `glass`, `patch`, `patchX`, `patchY` |
| Each hand | `handLX`, `handLY`, `handLSize`, `handLShape`, `handLGlass`, and the same with `R` |

Every value is a whole number, in thousandths. `lift`, `x` and the hands' `X`
and `Y` are in pixels. `kChannelInfo` in `firmware/src/render/rig/rig.h` has
each one's range and rest.

### A clip

`clips/<id>.json`. This one would be a small hop with a glance up, over one
second:

```json
{
  "about": "A small hop with a glance up.",
  "group": "moments",
  "ms": 1000,
  "tracks": {
    "lift":  [[0, 0], [460, 2], [560, 20, "out"], [760, 0, "in"], [1000, 0]],
    "gazeY": [[0, 0], [190, 0], [230, -600, "out"], [520, 0], [1000, 0]]
  },
  "cues": [[760, "body_contact"]]
}
```

Read a key as `[time in ms, value, ease]`. So `lift` is 20 px at 560 ms and
back to 0 at 760 ms, where the landing's sound plays.

| Key | Required | Meaning |
| --- | --- | --- |
| `ms` | yes | Its length, 1 to 60000 |
| `tracks` | no | For each channel, its keys in order of time. The ease is `linear`, `in`, `out` or `inout` (the default) |
| `loop` | no | Whether it loops. A loop starts and ends on the same value |
| `additive` | no | `true` by default: its values add to the pose, so it plays in any mood. `false`: they replace it |
| `cues` | no | `[ms, name]`: a sound, by name |
| `group` | no | Where the studio lists it: `bases`, `work_poses`, `moments`, `touch_answers`, `pastimes`, `with_you` |
| `about` | no | What it is, for people |

**A clip can reuse another** at a size and a pace, with `of` in place of
`tracks`. Boop's small wave is its `wave` at about a third of the size, over a
second:

```json
{"about": "A small wave at your lock.", "group": "moments", "of": "wave", "size": 350, "ms": 1000}
```

A pack has at most 255 clips. A track or a clip's cues have at most 255 each.

### Names the engine and the gel look for

Most clips play because their name matches something. A clip that is missing
leaves the body still.

| Name | Plays |
| --- | --- |
| `reply-<name>` | With that reply, or a Moment's `clip` of that name. Also a chat's end: `reply-nod`, `reply-nod-full`, `reply-nod-relieved`, `reply-wince`, `reply-tilt`, `reply-tap` |
| `greet-…`, `bye-…`, `reply-wave` | At a hello or a bye (`MomentRule.Greeting`) |
| `ack-…` | As a thank-you for a quick answer |
| `invite-<pose>`, then `-wait`, `-miss`, `-late` | An invite's pose, its loop and its ends |
| `invite-<payoff>` | Your touch on it |
| `knock`, `knock-climb` | While an agent needs your OK |
| `idle-<mood>` | Now and then at rest, one for each lasting mood. The gel needs all of them |
| `face-<face>` | A meme face's own move (`_` becomes `-`) |
| `think-<name>` | Chat's thinking moves, drawn for the Mac on the right and mirrored for the left |
| `type-along`, `jam`, `speak-along`, `on-call` | While you do that at the Mac |
| `notice` | As your prompt names Boop |
| any other | By name, as a skit's `clip` (`flop`) or in the gel's table of pastimes (`render/gel/pastimes.h`) |

### `looks.json`

The clip that loops under everything, for each look. Boop's:

```json
{
  "idle": {"clip": "breathe"},
  "working": {"clip": "work",
              "tiers": {"tier1": "work-easy", "tier2": "work-focused", "tier3": "work-zone"},
              "acts": {"analyzing": "work-looking", "terminal": "work-running", "waiting": "work-waiting"}},
  "asleep": {"clip": "doze"}
}
```

`tiers` swaps the clip by how long the work has run. `acts` swaps it by the
activity, and wins over a tier. The gel eases from one to the next over 400 ms.

### How it plays

- **The mixer** starts each channel at rest, loops the look's clip, and adds
  Moments' clips over it. A clip eases in and out over 150 ms.
- **What is worn or held** rides the body: the face reports where the crown,
  the hands and the eyes are (`rig::Anchors`), and draws them through the
  layer stack (`render/rig/layers.h`).
- **The gel adds its own art and springs.** Each mood's face, its scenes and
  its response to a poke are its own code, not the rig's. Its motion layer
  stretches the body with speed and lets the face trail it, so a clip keys
  only the main pose. The rule book is
  [the slime's design folder](boop/design/slime-blob/README.md).

`charactergen.py --check` names each mistake with its file and key, such as
`rig/clips/hop.json: tracks.lift[2]: …`.

## Not yet

- The gel's expressions, scenes and springs are its own code, not the rig's.
- A face is C++. A face made of pictures would let someone draw a character
  with no code.
