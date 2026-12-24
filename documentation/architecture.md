# <a id="architecture"></a>How it works

## <a id="shape"></a>The idea: a diary, and something that reads it

At the centre of Boop is a diary. Everything that happens becomes one line in it: an agent
finished, you poked Boop, it started to rain. We call it the **transcript**. Boop has no other
record of events. When it needs to know how it feels, what it said lately or how your day is
going, it reads back over the diary.

Everything else follows from that. Things on one side write lines. Things on the other side read
them and act.

![Agents, your touch and your day write to the transcript. Plain rules update the screen at once. For events that matter, the page is gathered, the rules decide, and one Moment goes to the body. The optional writer adds words later.](media/diagrams/architecture.svg)

Follow the picture from the left.

1. **Something happens**, and it is written down as one short line with a strict shape.
2. **The core rules run at once.** They know which agents work and which one needs you, and they
   send the body a fresh picture of the world. This never waits for anything clever, so an
   approval reaches the screen even if everything after it fails.
3. **Is it worth a reaction?** Most lines are not. A tool call is only a tool call. A finish, a
   poke or a failed test is.
4. **Boop gathers a page:** everything that is true right now, such as the event, the last hour,
   its mood, and what it said lately.
5. **It decides,** by answering eight small multiple-choice questions about that page. Which mood
   now? Which face? Ask for a high five? Say something?
6. **The answers become one Moment**, which goes to the body to be performed.

The body reports back what it played and what you did to it. That is a new line in the diary, and
the circle closes.

### Is there an AI in it?

Less than you might think. The thing that decides is **ordinary code**: rules you can read. It
gives the same quality of answer offline, at once and for free. A language model comes in at two
places only, both through the Claude Code or Codex you already use:

- **The writer** puts Boop's reaction into words, if you turn on Lively. It never picks the mood,
  the action, or whether Boop may speak.
- **The dream** rewrites Boop's memory of you, once a night.

We split it like this because a face must be instant and right, while a language model is slow,
may be signed out, and may be wrong. So the face goes first, and the words follow when they come.

## <a id="flows"></a>Two events, followed through

### <a id="turn"></a>A long turn finishes

Claude worked for 16 minutes on "search". The tests failed once on the way, and then passed.

1. **Claude Code tells Boop.** Claude has *hooks*: points where it runs a small program of your
   choice. Ours writes one line to Boop and exits. It can't slow Claude down.

   ```json
   {"agent": "claude", "hook": "Stop", "session": "s1", "message": "All 48 search tests pass."}
   ```

2. **Boop writes it down, without the message.** It keeps a *reading* of the text, which is what
   kind of message it was, and lets the words go.

   ```json
   {"kind": "turn_end", "data": {"outcome": "done", "session": "s1"}}
   {"kind": "last_message", "data": {"kind": "done", "length": "sentence"}}
   ```

3. **The screen updates,** before anything is decided. Nobody works now.
4. **The diary line gets its facts.** Later steps read these, and never the sentence.

   ```
   claude finished turn 2 on "search": done, a very long turn, 3 tool calls, after a failed check
   {"length_ms": 969090, "checks_failed": 1, "comeback": "tests"}
   ```

5. **The rules decide.** The mood goes from calm to happy. The face is proud. Sixteen minutes is
   a big finish. Hold up a palm. Speak.
6. **One Moment goes to the board.** The board waits until it is free, then plays it: the leap,
   the gold, "Done, the hard way", the green sign.
7. **The board reports** that it played, and then that you tapped the palm. High five, +3 XP.

In Lively one more thing happens. The writer was woken at step 5, and a few seconds later Boop
adds a sentence of its own.

### <a id="approval"></a>An agent needs your OK

This path is short on purpose. No page, no questions, no Moment.

![Claude asks permission. The Mac marks it at once and tells the board, which turns amber and knocks. You press the button, the Mac opens the thread, and you answer in Claude.](media/diagrams/approval-flow.svg)

The core rules see the request and put it in the picture they send to the board. The board turns
amber and knocks. You press its button, and the Mac opens that thread. You answer in Claude.
Claude's next hook tells Boop that the wait is over.

## <a id="speeds"></a>Three speeds

The parts of Boop think at different speeds, and a slow one never holds up a fast one.

| Speed | Where | What it does |
| --- | --- | --- |
| **Reflex**, under a tenth of a second | The board | Answers your touch, blinks, breathes, plays what is waiting |
| **Reaction**, a fraction of a second | The rules on the Mac | Updates the screen, decides the mood and the Moment |
| **Thought**, seconds or more | Your own Claude Code or Codex | Writes a line, or a memory |

This is why a poke feels the same with a slow Mac, a bad network, or no Mac at all.

## <a id="brain"></a>How it decides

### The questions

Boop never has an open question to answer. It has eight multiple-choice ones, and code offers
only choices that make sense at that moment. The rules pick, and one more piece of code, the
**limits**, has the last word: no voice on a call, nothing over a request, no cheering in a low
mood.

What fits a moment is mostly not in the code at all. It is in the character's files, written in
plain words. "When you lock the Mac and Boop is cross, it snubs you" is one line in
[`manners.md`](../characters/boop/steering/manners.md):

```
- [lock cross] snub
```

So code says what is *true*, and the character's files say what Boop *does about it*. That keeps
Boop's personality in one place where a person can read and change it.

<details>
<summary>The eight questions</summary>

| Question | Choices |
| --- | --- |
| Which mood now? | Stay, or one that can follow from here |
| Which face? | The ordinary ones that fit the event. A rare one if it was earned |
| How to answer your words? | Yes, no, huh, hello, bye, thanks, ouch, comfort, giggle, a status, hush |
| Hold up a sign? | None, or a caption that fits |
| What is the spoken line for? | Nothing, or a purpose that has a true recording |
| How long is it? | A sound, a word, a sentence |
| Ask for a touch? | No, or one of the six invites |
| Say something of its own? | Speak, a short sound, or quiet. Lively only |

Each is one file in `app/BoopKit/Decision/Decisions/`. The slot can also hold a different kind of
model, which would answer the same questions with the rules behind it. We have tried one
(`JevDecision`), and only the evals use it.

</details>

<details>
<summary>What makes Boop stop and think</summary>

| Wakes a decision | Does not |
| --- | --- |
| You talk to Boop (always, even over a request) | A turn starting |
| A turn ends | A normal tool call |
| Your prompt to an agent | An agent asking for you: the core rules handle that |
| A failing test, or one that passes again | You leaving |
| A push that worked or failed | A signal of your day: it waits for a quiet moment, unless it is rain, snow or the end of a break |
| A touch | |
| You coming back, or answering an agent | |
| A quiet check-in, every 15 to 30 minutes | |

An event older than 10 seconds gets no reaction. Boop does not answer old news.

</details>

### <a id="feelings"></a>The feelings underneath

Seven moods are enough for the screen, but too coarse to choose well. A Boop that is happy and
*tired* should act differently from one that is happy and *playful*. So under the mood there are
ten quieter feelings, each a strength from none to full: happy, proud, cross, sad, lonely, wants
company, playful, tired, tense and focused.

Events push them up, and they fade at different speeds. Tension goes in minutes, and loneliness
takes hours. They also leak into each other: pride makes Boop a little playful. When the rules
have several good choices, such as three faces that all fit, the feelings tip the scale.

These strengths come from a **very small learned model**, a table of numbers that runs on the Mac.
We don't tune the numbers by hand. We describe Boop's feelings in plain words, in
[`feelings.md`](../characters/boop/steering/feelings.md): "The first poke is always friendly. More
pokes wear on it. A stroke calms it." A large model then judges many made-up moments by that text,
and the small one learns from its judgements. Nobody's real days are used.
[How to train it](../internal/tools/net/README.md).

### <a id="one-moment"></a>One event, one Moment

Every event gets at most one Moment. It has two halves. The **reflex** is what the event itself
earns: the hop, its size, the XP. The **thought** is what the decisions add: the face, the words, a
sign, an invite.

If the thought is late or fails, the reflex plays without it. So a finish is never lost, and Boop
never reacts twice to the same thing.

## <a id="writer"></a>Where its own words come from

In Lively, Boop keeps one quiet conversation a day open with your Claude Code or Codex. It has no
tools and can't touch anything. It gets two things: who Boop is, from the soul you picked, and a
short page about the moment.

```
JUST HAPPENED
claude finished turn 9 on "docs-site": done, a very long turn, after 2 failed checks.
It took 27 min.

NOW: a turn of 27 minutes just finished.
May speak: yes, out loud. Two short sentences at most, 70 characters in all.
```

It answers with one small object:

```json
{"say": "search hated DATES? and claude still fixed it. knew it all along",
 "sign": "docs search works! told you", "face": "proud"}
```

An empty line means silence, and that is a fine answer. A line that takes longer than 12 seconds
is dropped, because by then the moment is over.

The writer does one more job: it reads what *you* said to Boop. Key words are a rough tool, and
the writer can tell that "you little monster" was a joke.

<details>
<summary>What it is told, and its limits</summary>

- **About the turn:** the start of your prompt and the agent's last words, with anything like a
  key or password removed and code left out. About 160 characters each for a routine turn, and
  about 1,500 in all for one that is worth words.
- **About the day:** what happened so far, as short lines. What you said to Boop. Plain facts,
  such as "a call" or "rain". Boop's mood and memory.
- **It goes to one place:** the agent tool you picked, on your own plan. That provider already has
  your prompts.
- **Cost.** There is no cap on how often it is asked. Boop's own sense of when to talk is the
  limit. We have not yet measured what a day costs a plan.
- **Trouble.** If the tool is signed out or its plan runs out, the writer rests for ten minutes,
  and Boop uses its recordings.
- **Finding a recording.** Boop measures on the Mac which of its recordings is closest in meaning
  to the line. If none is close, it says the plain word the rules chose, or makes a sound.

</details>

## <a id="memory"></a>How it remembers

The diary is kept for two weeks. So anything Boop should know for longer has to be taken out of
it. Small **readers** go through the diary, and each keeps one thing: today's XP, how close you
are, your usual hours. The dream keeps the one that needs judgement.

![By day, notes gather. At night, Boop asks your agent tool one question: write the memory again. Code checks the answer. In the morning the new page is used.](media/diagrams/dream.svg)

The dream is one question to your own Claude Code or Codex: here is the memory, here are the
day's notes, please write the page again. The model judges what is worth keeping. **Code keeps it
safe.** It holds on to every note you pinned, refuses private subjects such as health or money,
and refuses an answer that would empty the page.

The result is a plain text file, `MEMORY.md`. Boop's writer reads it, and so do your coding
agents, who get a short brief about Boop when a session starts.

<details>
<summary>When it dreams, and the files Boop keeps</summary>

Boop dreams once a sleep: after 2 hours of sleep at night, or 5 by day. If it has not dreamed for
two days, it asks at once. **Learns at night** in Settings turns this off.

Everything is in `~/Library/Application Support/Boop`.

| File | Holds | Kept |
| --- | --- | --- |
| `transcript/<day>.jsonl` | The diary | 14 days |
| `MEMORY.md` | The notes about you, and a line for each of the last days | Until rewritten or forgotten |
| `memory/<day>.md` | Notes that wait for a dream | Up to a week |
| `IDENTITY.md`, `MOOD.md` | Who this Boop is, and how it has felt | Always, 7 days |
| `boop.sqlite` | XP, closeness, your usual | Always |
| `daily-counts.jsonl`, `memory-days.json` | A row for each day | 400 days, 60 days |
| `history/` | Older copies of the memory | No limit yet |
| `settings.json`, `world.json` | Your choices, and your key to the world | Always, until you leave |
| `boop.log`, `bug-reports/` | Logs, and reports you made | Two files, the newest 20 |

**Forget everything** clears the notes about you and your work. It leaves XP, closeness, your
usual, `MOOD.md` and the logs.

</details>

## <a id="link"></a>How the Mac and the body share the work

The Mac decides *what*. The body decides *when*, and *how it looks*.

The Mac sends two kinds of message. A **state** says how the world is now. It is sent whole each
time, so a lost one does no harm. A **do** says "please play this". The board has its own queue: a
new Moment can cut in, wait its turn, or give up if it is no longer fresh.

We put the queue on the board so that a slow link can't make Boop late, and an animation can't
hide a request. The board also owns touch, so it can answer your finger before the Mac has heard
of it.

**One body, many screens.** The board's program is written once, in C++. The same code, built for
the web, draws the live Boop in the Mac app and in our simulator. What you see on the Mac is what
the board draws.

<details>
<summary>The messages, the board, and pairing</summary>

| Message | From | Says |
| --- | --- | --- |
| `state` | Mac | How things are, on every change and every 10 seconds |
| `do` | Mac | Play this. One `ended` always comes back |
| `blob` | Mac | A picture, in parts |
| `stream` | Mac | Speech, played as it arrives |
| `hello` | Board | Who I am, my version, what I can play |
| `ev` | Board | Something happened: a tap, a shake, the end of a Moment |

Each is one line of JSON, the same over Bluetooth and USB.

- **The board** is a Waveshare ESP32-S3 with a 2-inch AMOLED touchscreen, 502 by 410 pixels held
  sideways. It has a speaker, a motion sensor, one button we use, and a microSD card that holds the
  recorded voice.
- **Pairing.** Boop remembers the first board you tap over Bluetooth and takes only that one. The
  link itself is not encrypted, so someone nearby with the right tools could read a thread's name.
- **Updates.** The app carries the board's firmware and writes it over the USB cable.
- **The link is a package,** [LinkKit](../linkkit/README.md), with its own
  [specification](../linkkit/SPEC.md).

</details>

## <a id="pack"></a>What is general, and what is Boop

Boop is built from parts that don't know about it, so others can use them.

| Part | Its one job | Where |
| --- | --- | --- |
| **AgentHooks** | Tells you what every coding agent is doing | [its own repository](https://github.com/Mellow-Machines-Lab/AgentHooks), here in `agent-hooks/` |
| **MellowHarness** | The general engine for the diary and the multiple-choice decisions | [its own repository](https://github.com/Mellow-Machines-Lab/MellowHarness), here in `mellowharness/` |
| **LinkKit** | Links a Mac app to a small gadget | `linkkit/` |
| **The engine** | Boop's rules, memory and Mac app | `app/`, `firmware/` |
| **The character pack** | Who Boop is: art, voice, lines, manners, souls | `characters/boop/` |

The engine asks the pack four things: which moods there are, how they look, how they sound, and
who you are. It decides everything else. To change what Boop says or how it takes things, you
edit the pack, and most of that is plain text. [CHARACTER.md](../characters/CHARACTER.md) has the
full contract, and [app/README.md](../app/README.md) maps the Mac app's code.

<a id="world"></a>**The world** is a small web server with a database (`internal/world/`). A Boop
joins with a random id and key, and sends a handful of numbers when they change. The server
forgets a Boop when it leaves, or 30 days after it was last heard from.

## <a id="privacy"></a>What leaves your Mac

Boop has no account and no analytics. It never sends your code, your files, the commands that
run, their output or your keystrokes. The app names, window titles, senders and subjects it could
see on your Mac go nowhere either.

![Inside the Mac: the diary, memory and rules. On from the start: the brief to your coding agents and the nightly dream. Only if you turn them on: the writer, a made voice, the world, the weather, and a bug report you send yourself.](media/diagrams/privacy.svg)

Two things are on from the start, and both go to tools you already use. Your coding agents get a
short brief about Boop, so that they can talk to it. And once a night, the dream goes to your own
Claude Code or Codex. Everything else waits for you to turn it on.

<details>
<summary>Every destination, what it gets, and how to stop it</summary>

| Goes to | When | What | Stop it with |
| --- | --- | --- | --- |
| **Your coding agent's provider** | A session starts. The mood again when an agent sends Boop a status | Who Boop is, its mood, its notes in `MEMORY.md`. In Lively, also three days of counts | Settings → Agents → Disconnect |
| **Your Claude Code or Codex**, for the dream | Once a sleep, or at once after two days without one | The memory, the day's notes and facts, and short lines of what happened | What Boop knows → Learns at night |
| **Your Claude Code or Codex**, for the writer | Lively only, at moments worth words | [The page above](#writer) | More → Lively |
| **ElevenLabs** | Lively only, with your key | Each spoken line, as text | Remove the key |
| **The world**: your Boop | Only after you join | `World.State`: its name, colour, level and days in a row, your UTC offset, one word for what it does, and counts of turns, passed tests, ships, lines changed and XP | More → In the world |
| **The world**: the league | While the World tab is open, also before you have decided whether to join | A plain request, with nothing about you but your IP address, as for any website | Choose "Not now" |
| **Open-Meteo**, for the weather | Once Boop has a city: one you type, or the world's guess after you join | The city's name once, then its rough position every 15 minutes | There is no switch yet |
| **The people who make Boop** | Only if you email a bug report yourself | The file Boop made and showed you | Don't send it |

The promise in full, in words for users, is in the [README](../README.md#what-leaves-your-mac). If
you change this table, change the README too.

</details>

## <a id="rules"></a>Rules we don't break

These hold the design together.

- **Boop only reports.** It never approves, denies or blocks. Its hooks always succeed, and if
  Boop is broken your agent does not notice.
- **The screen never waits for a decision.** An agent that needs you is shown by plain rules.
- **The rules always answer.** A model may add words. It may be late, wrong or missing, and Boop
  is still whole.
- **Everything goes through the diary.** Nothing else keeps a record of what happened.
- **A recorded line is never untrue.**
- **Your hands are never recorded.** That you type or scroll reaches the board and goes nowhere
  else.

<details>
<summary>The full list, for anyone who changes the code</summary>

**Deciding and acting**

- Decisions and effects are separate. The core and the brain decide, and outputs act.
- The brain answers multiple choice only. The writer adds words and a reading, and never picks the
  mood, an action, or whether Boop may speak.
- One event, one Moment. The rules fill its reflex and the decisions its thought, in one function
  (`MomentOutput.run`). Never send a second Moment to add words to the first.
- A Moment and its sound go together. Only `MomentPlayer` plays them.
- What fits a moment belongs in the pack's files, not in an `if`. Of the plain rules that stay in
  code, each sits in one place: a Moment's move and size in `MomentRule`, when it speaks in
  `Skits`, what an idle check-in holds up in `IdleBeat`, what is noticed in `NoticingRules`, and
  what may never happen in `Limits`.
- A noticing is decided from labels and counts, never from a source's name.
- The speaking head reads the transcript alone. No timer is behind it.
- A reminder is never left silent. If the writer has no line within 8 seconds, the recorded one
  plays. Neither plays once the request is gone or Boop must keep quiet (`Core.Reminder`,
  `Runtime.writerRemind`).

**Data**

- Strict for what Boop writes, forgiving for what comes from outside. A row that does not fit its
  shape is logged as wrong, and kept.
- Only readings reach a decision model: never code, commands, tool output, or an agent's card.
- The world gets `World.State` and nothing else. A test pins the fields.
- Of what Boop notices of you at the Mac, only kinds, counts and times are events. None of it goes
  to the world or the daily counts.
- The steering files are read-only at runtime.

**Agents**

- Claude Code and Codex, in the terminal and on the desktop, share one road: AgentHooks, the
  adapter and `TurnMode`. A successful install does not prove that events arrive.
- Codex's permission hook fires before its own review, so it never means that a person is needed.
  Only a verified source may set `requiresUserInput`.
- An approval seen in Codex's sidebar is only shown (`CodexApproval`). It writes no transcript
  row, earns no XP and gets no thanks. The same goes for Codex Desktop chats that Boop finds in
  Codex's own files.

**Ownership**

- Only `Voice` knows what Boop can say. Only `MemoryStore` touches the memory files. Only LinkKit
  knows Bluetooth or USB.
- The board draws, reports and times. It never decides what Boop does.
- The packages know nothing of Boop or of each other.
- What ships never depends on `internal/`. The build fails if it does.

</details>
