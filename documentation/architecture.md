# <a id="architecture"></a>How it works

## <a id="shape"></a>The idea: a diary, and something that reads it

At the centre of Boop is a diary. Everything that happens becomes one line in it: an agent
finished, you poked Boop, it started to rain. (In the code it is called the transcript.) Boop has
no other record of events. When it needs to know how it feels, what it said lately or how your day
is going, it reads back over the diary.

Everything else follows from that. Things on one side write lines. Things on the other side read
them and act.

![Agents, your touch and your day write to the diary. Plain rules update the screen at once. For events that matter, a snapshot is gathered, the rules decide, and one Moment goes to the body. The optional writer supplies the words a little later.](media/diagrams/architecture.svg)

Follow the picture from the left.

1. **Something happens**, and it is written down as one short line with a strict shape.
2. **The core rules run at once.** They know which agents work and which one needs you, and they
   send the body a fresh picture of the world. This never waits for anything clever, so an
   approval reaches the screen even if everything after it fails.
3. **Is it worth a reaction?** Most lines are not. A tool call is only a tool call. A finish, a
   poke or a failed test is.
4. **Boop gathers a snapshot:** everything that is true right now, such as the event, the last
   hour, its mood, and what it said lately.
5. **It decides,** by answering eight small multiple-choice questions about that snapshot. Which
   mood now? Which face? Ask for a high five? Say something?
6. **The answers become one Moment**, which goes to the body to be performed.

The body reports back what it played and what you did to it, and that is a new line in the diary.

### Is there an AI in it?

Less than you might think. What decides is **rules you can read**, helped by one very small learned
table that [breaks ties](#feelings). Both run on your Mac, offline, at once and for free. A large
language model comes in at two places only, through the Claude Code or Codex you already use:

- **The writer** puts Boop's reaction into words, in Lively. It never picks the mood,
  the action, or whether Boop may speak.
- **The dream** rewrites Boop's memory of you, once a night.

We split it like this because a face must be instant and right, while a language model is slow,
may be signed out, and may be wrong. So the face goes first, and the words follow when they come.

## <a id="flows"></a>Two events, followed through

### <a id="turn"></a>A long turn finishes

Claude worked for 16 minutes on "search". The tests failed twice on the way, and then passed.

1. **Claude Code tells Boop.** Claude has *hooks*: points where it runs a small program of your
   choice. Ours writes one line to Boop and exits. It can't slow Claude down.
2. **Boop writes a line in the diary.** It does not copy Claude's answer. It notes what kind of
   answer it was, such as "done, one sentence".
3. **The screen updates,** before anything is decided. Nobody works now.
4. **The line gets its facts:** a very long turn, three steps, two failed checks, and a comeback.
5. **The rules decide.** The mood goes from calm to happy. The face is proud. Sixteen minutes is
   a big finish. Hold up a palm. Speak.
6. **One Moment goes to the board.** The board waits until it is free, then plays it: the leap,
   the gold, "Done, the hard way", the green sign.
7. **The board reports** that it played, and then that you tapped the palm. High five, +3 XP.

In Lively, the leap and the gold still come at once, but the words are the writer's. It was woken
at step 5, and a few seconds later, once the leap is over, Boop says its sentence in place of the
recorded one. If the
writer has no answer, Boop plays the recording.

<details>
<summary>The same steps, as data</summary>

What Claude's hook sends:

```json
{"agent": "claude", "hook": "Stop", "session": "s1", "message": "All 48 search tests pass."}
```

What the diary keeps:

```json
{"kind": "turn_end", "data": {"outcome": "done", "session": "s1"}}
{"kind": "last_message", "data": {"kind": "done", "length": "sentence"}}
```

The facts that the decisions read:

```
claude finished turn 2 on "search": done, a very long turn, 3 tool calls, after 2 failed checks
{"length_ms": 969090, "checks_failed": 2, "comeback": "tests"}
```

</details>

### <a id="approval"></a>An agent needs your OK

This path is short on purpose. It skips the snapshot, the questions and the Moment.

![Claude asks permission. The Mac marks it at once and tells the board, which turns amber and knocks. You press the button, the Mac opens the thread, and you answer in Claude.](media/diagrams/approval-flow.svg)

Claude's next hook tells Boop that the wait is over, and the amber goes.

## <a id="speeds"></a>Three speeds

The parts of Boop think at different speeds, and a slow one never holds up a fast one.

| Speed | Where | What it does |
| --- | --- | --- |
| **At once**, under a tenth of a second | The board | Answers your touch, blinks, breathes, plays what is waiting |
| **In a moment**, a fraction of a second | The rules on the Mac | Updates the screen, decides the mood and the Moment |
| **Later**, seconds or more | Your own Claude Code or Codex | Writes a line, or a memory |

This is why a poke feels the same with a slow Mac, a bad network, or no Mac at all.

## <a id="brain"></a>How it decides

### The questions

Boop never has an open question to answer. It has eight multiple-choice ones, and code offers
only choices that make sense at that moment. The rules pick, and one more piece of code, the
**limits**, has the last word: no voice on a call, and nothing over a request but an answer to
you.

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
| Hold up a sign? | None, or a few words that fit |
| What is the spoken line for? | Nothing, or a purpose that has a true recording |
| How long is it? | A sound, a word, a sentence |
| Ask for a touch? | No, or one of the six invites |
| Say something of its own? | Speak, a short sound, or quiet. Lively only |

Each is one file in `app/BoopKit/Decision/Decisions/`. The slot can also hold a different kind of
model, which would answer the same questions with the rules behind it. We have tried one
(`JevDecision`), and only our automatic tests of Boop's choices use it.

</details>

<details>
<summary>What makes Boop stop and think</summary>

| Wakes a decision | Does not |
| --- | --- |
| You talk to Boop (always, even over a request) | A turn that starts with no words of yours |
| A turn ends | A normal tool call |
| Your prompt to an agent | An agent asking for you: the core rules handle that |
| A failing test, build or deploy, or one that passes again | You leaving |
| A push that worked or failed | A signal of your day: it waits for a quiet moment, unless it is rain or snow |
| A touch | |
| You coming back, or answering an agent | |
| A quiet check-in, every 15 to 30 minutes. None when you are away, or two hours after the last thing you or an agent did | |

An event older than 10 seconds gets no reaction.

</details>

### <a id="feelings"></a>The feelings underneath

Seven moods are enough for the screen, but too coarse to choose well. A Boop that is happy and
*tired* should act differently from one that is happy and *playful*. So under the mood there are
ten quieter feelings, each a strength from none to full: happy, proud, cross, sad, lonely, wants
company, playful, tired, tense and focused.

Events push them up or down, and they fade at different speeds. Tension goes in minutes, and
loneliness takes hours. They also leak into each other: pride makes Boop a little playful. When
the rules have several good choices, such as three faces that all fit, the feelings tip the scale.

These strengths come from a **very small learned model**, a table of numbers that runs on the Mac.
We don't tune the numbers by hand. We describe Boop's feelings in plain words, in
[`feelings.md`](../characters/boop/steering/feelings.md): "The first poke is always friendly … Many
wear on it. A stroke calms it." A large model then judges many made-up moments by that text,
and the small one learns from its judgements. It never learns from anybody's real days.

One number is ours to set, and training leaves it alone: **liveliness**, how readily Boop asks,
moves and talks. It sits beside the learned ones, in
[`feelings.json`](../characters/boop/steering/feelings.json). Turn it up and Boop does something
more often, turn it down and it sits still. It can lean at a moment too: it is lower while an
agent works, late at night and when Boop is lonely. The limits hold either way: never more than
two high fives a day.

### <a id="one-moment"></a>One event, one Moment

Every event gets at most one Moment, in two parts. The **reflex** is what the event itself earns:
the hop, its size, the XP. The **thought** is what the decisions add: the face, a sign, an invite,
the words. In Lively the words join last, when the writer has them.

If the thought is late or fails, the reflex plays without it. So a finish is never lost, and Boop
does not react twice to the same thing.

### <a id="tuning"></a>How we tune it

Most of Boop's behaviour is a matter of taste, so we tune it against real days. When its owner
asks, a coding agent reads a day of what Boop really did and looks for what felt off: a joke told
twice, a cheer that was too big. It tries small fixes in the character's files, and shows each one
before and after. The owner accepts or rejects, and nothing changes before that. The day stays on
the Mac and on the owner's private page.

To keep one fix from breaking something else, more than a hundred small stories are played on every
change, such as "the tests fail three times". Everything Boop does in them is recorded, so any
difference shows. ([How that works](../internal/EVALS.md#6-the-recording-has-anything-changed).)

## <a id="writer"></a>Where its own words come from

In Lively, Boop keeps one quiet conversation a day open with your Claude Code or Codex. In Claude
Code that conversation has no tools at all. In Codex it is read-only and can't change anything. It
gets two things: who Boop is, from the soul you picked, and a short account of the moment.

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

The face is a suggestion for the moment the line is said. The mood and the move stay the rules'.

An empty line means silence, and that is a fine answer. A line that takes longer than 12 seconds
is dropped, because by then the moment is over.

The writer does one more job: it reads what *you* said to Boop. Key words are a rough tool, and
the writer can tell that "you little monster" was a joke.

<details>
<summary>What it is told, and its limits</summary>

- **About the turn:** the start of your prompt, the agent's last words, and the steps, result and
  recap it handed Boop. Blocks of code and anything like a key or password are cut out. A routine
  turn gives up to 160 characters of your prompt and 300 of the agent's. One worth words gives up
  to about 2,300 in all.
- **About the day:** what happened so far, as short lines. What you said to Boop, and the last
  things you said on your last day with it. The notes no dream has read yet. Plain facts,
  such as "a call", "rain" or the kind of app in front. Boop's mood and memory.
- **It goes to one place:** the agent tool you picked, on your own plan. That provider already has
  your prompts.
- **Cost.** There is no cap on how often it is asked. Boop's own sense of when to talk is the
  limit. We have not yet measured what a day costs a plan.
- **Trouble.** If the tool is signed out or its plan runs out, the writer rests for ten minutes,
  and Boop uses its recordings.
- **Finding a recording.** The writer sees a few recordings that are true at that moment, and picks
  one that means its line. If it picks none, Boop looks on the Mac for one close in meaning. If none
  is close, it makes a sound.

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

Almost everything is in `~/Library/Application Support/Boop`. An ElevenLabs key is in the Keychain.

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

**Forget everything** clears the notes about you and your work. It leaves the You and Boop
notes, XP, closeness, your usual, `MOOD.md`, the logs and saved bug reports. The diary also stays,
for its two weeks.

</details>

## <a id="link"></a>How the Mac and the body share the work

The Mac chooses what Boop does. The body picks the moment to play it, and draws it.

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
  link itself is not encrypted, so someone nearby with the right tools could read what Boop's
  screen shows, or send it messages.
- **Updates.** The app carries the board's firmware and writes it over the USB cable.
- **The link is a package,** [LinkKit](../linkkit/README.md), with its own
  [specification](../linkkit/SPEC.md).

</details>

## <a id="pack"></a>What is general, and what is Boop

Three of Boop's parts know nothing about it, so others can use them.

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
joins with a random id and key, and sends a handful of numbers when they change, or every ten
minutes. The server
forgets a Boop when it leaves, or 30 days after it was last heard from.

## <a id="privacy"></a>What leaves your Mac

Boop has no account and no analytics. It never opens your files. It never sends the commands that
run, their output or your keystrokes. The app names, window titles, senders and subjects it could
see on your Mac go nowhere either. What does leave goes to a few places.

![Inside the Mac: the diary, memory and rules. On after setup, unless you say no: the brief to your coding agents, the nightly dream, the writer, the world and the weather. Only if you do it yourself: a made voice with your own key, and a bug report you send.](media/diagrams/privacy.svg)

Setup has most of this on, and you can turn it off there or later. Three things go to tools you
already use. When a session starts, your **coding agents** get a short brief: who Boop
is, its mood, and its notes about you. Once a night, the **dream** goes to your own Claude Code or
Codex. And in Lively, short pieces of your prompts and your agents' answers go to that same tool,
for Boop's **words**. Blocks of code, and anything that looks like a key or a password, are cut
out first. A command or a file name inside a sentence can still be in them. Pick Standard in
setup, and the dream and the writer are both off.

Two things go elsewhere. **The world** gets your Boop's name and a few counts, from the moment you
press "Let's go!". Leave its switch off and it gets nothing. Joining also gives Boop a rough guess
of your city, for **the weather**. That is the one edge that is not as tidy as we want: once there
is a guess, the weather has no off switch.

<details>
<summary>Every destination, what it gets, and how to stop it</summary>

| Goes to | When | What | Stop it with |
| --- | --- | --- | --- |
| **Your coding agent's provider** | A session starts. The mood again when an agent sends Boop a status | Who Boop is, its mood, its notes in `MEMORY.md`. In Lively, also your last three days: the hours you were there, up to three projects, what kept failing and where you sounded fed up | Settings → Agents → Disconnect |
| **Your Claude Code or Codex**, for the dream | Once a sleep, or at once after two days without one | The memory, the day's notes, and short lines of what happened: which project, how it ended, what kind of thing each prompt asked for and how it sounded, and what you said to Boop | What Boop knows → Learns at night |
| **Your Claude Code or Codex**, for the writer | In Lively, at moments worth words | [The account above](#writer) | More → Lively |
| **ElevenLabs** | Lively only, with your key | Each spoken line, as text, with the feeling to say it in. A line may name a project | Remove the key, or turn Lively off |
| **The world**: your Boop | Only after you join: "Let's go!" at the end of setup, with its switch left on, or later | `World.State`: its name, colour, level and days in a row, your UTC offset, one word for what it does, and counts of turns, passed tests, ships, lines changed and XP. Also the waves you send, and which Boop's page you open | More → In the world |
| **The world**: the league | While the World tab is open. Never if you left the world, or said no to it in setup | A plain request, with nothing about you but your IP address, as for any website. Once you have joined, it also says which Boop asks. (A Boop set up before setup asked about the world can read the list before you answer) | Say "Not now" on the World tab |
| **Open-Meteo**, for the weather | Once Boop has a city: one you type, or the world's guess after you join | The city's name once, then its rough position every 15 minutes | Clear the city you typed. If the world has guessed one, Boop uses that, and there is no switch for it yet |
| **The people who make Boop** | Only if you email a bug report yourself | The file Boop made and showed you | Don't send it |

Boop also asks your own Claude Code how much of its limit is left, if you let it. That is a request
Claude Code makes to its own maker, as when you open its usage page. Boop adds nothing to it.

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
- **Everything goes through the diary.** Boop reacts to nothing that is not written there.
- **A recorded line is never untrue.**
- **Your hands are never recorded.** That you type or scroll reaches the board and goes nowhere
  else.

<details>
<summary>The full list, for anyone who changes the code</summary>

**Deciding and acting**

- Decisions and effects are separate. The core and the decisions decide, and outputs act.
- A decision answers multiple choice only. The writer adds words and a reading, and never picks
  the mood, an action, or whether Boop may speak.
- One event, one Moment. The rules fill its reflex and the decisions its thought, in one function
  (`MomentOutput.run`). Never send a second Moment to add words to the first.
- A Moment and its sound go together. Only `MomentPlayer` plays them.
- What fits a moment belongs in the pack's files, not in an `if`. Of the plain rules that stay in
  code, each sits in one place: a Moment's move and size in `MomentRule`, when it speaks in
  `Skits`, what an idle check-in holds up in `IdleBeat`, what is noticed in `NoticingRules`, and
  what may never happen in `Limits`.
- A noticing is decided from labels and counts, never from a source's name.
- The feelings net is trained, never edited by hand. [Its README](../internal/tools/net/README.md)
  says how.
- The part that decides when to talk (the *speaking head*) reads the transcript alone. No timer is
  behind it.
- A reminder is never left silent. If the writer has no line within 8 seconds, the recorded one
  plays. Neither plays once the request is gone or Boop must keep quiet (`Core.Reminder`,
  `Runtime.writerRemind`).

**Data**

- Strict for what Boop writes, forgiving for what comes from outside. A row that does not fit its
  shape is logged as wrong, and kept.
- Only readings, and your words to Boop, reach a decision model: never code, commands, tool output,
  or an agent's card.
- About you, the world gets the join (a name and a UTC offset), `World.State` and the waves you
  send. A test pins the fields of `World.State`.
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
