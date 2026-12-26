# <a id="architecture"></a>How Boop is built

This is Boop from the inside: how an event becomes a reaction, what we decided on the way, and what
those choices cost. What Boop does, seen from the outside, is the other guide: **[What to expect from
Boop](product.md)**.

## <a id="shape"></a>The idea: a transcript, and an agent loop that reads it

At the centre of Boop is a **transcript**, as in any agent. Everything that happens becomes one event
in it: a coding agent finished, you poked Boop, it started to rain. Boop has no other record of
events. When it needs to know how it feels, what it said lately or how your day is going, it reads
back over the transcript.

Everything else follows from that. Things on one side append events. Things on the other side read
them and act.

![Agents, your touch and your day write to the transcript. Plain rules update the screen at once. For events that matter, the context is built, the policy decides, and one Moment goes to the body. In Lively, the LLM writes the words a little later.](media/diagrams/architecture.svg)

Follow the picture from the left.

1. **Something happens**, and it is added to the transcript as one event with a strict schema.
2. **The core rules run at once.** They know which agents work and which one needs you, and they
   send the body the new state. This never waits for anything clever, so an
   approval reaches the screen even if everything after it fails.
3. **Is it worth a reaction?** Most events are not. A tool call is only a tool call. A finish, a
   poke or a failed test is.
4. **Boop builds the context:** everything that is true right now, such as the event, the last
   hour, its mood, and what it said lately. (In the code this is the `Page`.)
5. **The policy decides,** by answering eight small multiple-choice questions about that context. Which
   mood now? Which face? Ask for a high five? Say something?
6. **The answers become one Moment**, which goes to the body to be performed.

The body reports back what it played and what you did to it. Those are new events in the transcript, and the loop
goes round again.

### <a id="ai"></a>Where the AI is

The AI is what makes Boop lively. **Lively** is the way Boop is meant to be used, and setup picks it when
you have Claude Code or Codex. There, a large language model (LLM) is Boop's voice and its memory:

- **It writes what Boop says.** The jokes, the opinions about how a turn went, the small talk
  and the answers to you are all written for that moment, in the personality you picked.
- **It understands you.** It reads what you say to Boop, and can tell a joke from an insult.
- **It remembers you.** Each night the **dream** consolidates the day into long-term memory, and the next
  day's lines draw on it.

The LLM runs through the Claude Code or Codex you already use, so there is no new account.

Two faster parts work beside it, on your Mac. A [very small trained model](#feelings) holds Boop's
feelings and ranks its choices. The policy, which is rules you can read, picks the mood and the
action. We split it like this because a face must be instant, and an LLM takes a few seconds. So
the face goes first, and the words follow. That gives Boop its [three speeds](product.md#speeds).

With no agent tool, or in **Standard**, Boop falls back to recorded lines. It still works, but the
words are no longer its own.

## <a id="flows"></a>Two events, followed through

### <a id="turn"></a>A long turn finishes

Claude worked for 16 minutes on "search". The tests failed twice on the way, and then passed.

1. **Claude Code tells Boop.** Claude has *hooks*: points where it runs a small program of your
   choice. Ours writes one line to Boop and exits. It can't slow Claude down.
2. **Boop adds an event to the transcript.** It does not copy Claude's answer. It notes what kind of
   answer it was, such as "done, one sentence".
3. **The screen updates,** before anything is decided. Nobody works now.
4. **The event gets its facts:** a very long turn, three steps, two failed checks, and a comeback.
5. **The rules decide.** The mood goes from calm to happy. The face is proud. Sixteen minutes is
   a big finish. Hold up a palm. Speak.
6. **One Moment goes to the board.** The board waits until it is free, then plays it: the leap,
   the gold, "Done, the hard way", the green sign.
7. **The board reports** that it played, and then that you tapped the palm. High five, +3 XP.

In Lively, the leap and the gold still come at once, but the words are the writer's. It was woken
at step 5, and a few seconds later, once the leap is over, Boop says its sentence in place of the
recorded one. If the
writer has no answer, Boop plays the recording. Your own words to Boop are asked about once more, in
a new conversation, and then Boop says on the sign that it has no answer.

<details>
<summary>The same steps, as data</summary>

What Claude's hook sends:

```json
{"agent": "claude", "hook": "Stop", "session": "s1", "message": "All 48 search tests pass."}
```

What the transcript keeps:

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

This path is short on purpose. It skips the context, the policy and the Moment.

![Claude asks permission. The Mac marks it at once and tells the board, which turns amber and knocks. You press the button, the Mac opens the thread, and you answer in Claude.](media/diagrams/approval-flow.svg)

Claude's next hook tells Boop that the wait is over, and the amber goes.

## <a id="inputs"></a>What goes in

Everything Boop knows comes in through a source, and a source only *reports*. It never decides what
Boop does. What a person notices of all this is in [the product guide](product.md#signals). This is
how each one is read.

### <a id="agents-how"></a>The agents' hooks

When you connect an agent, Boop adds a tiny program to that agent's hooks. The agent runs it at set
moments, it writes one line to Boop, and it exits.

<details>
<summary>Claude Code: all 15 hooks</summary>

| Hook | What it tells Boop |
| --- | --- |
| `SessionStart` | An agent is here |
| `UserPromptSubmit` | You asked for something. A turn starts |
| `PreToolUse` | A tool call starts |
| `PostToolUse` | It ended |
| `PostToolUseFailure` | It failed |
| `PermissionRequest` | It needs your approval |
| `Notification` | It needs you, or it is idle |
| `Elicitation` | One of its tools asks you something |
| `ElicitationResult` | You answered that |
| `Stop` | The turn is done |
| `StopFailure` | The turn failed, and why: a usage limit, an overload, a full context |
| `Interrupt` | You stopped it |
| `SubagentStart` | It started a subagent |
| `SubagentStop` | The subagent is done |
| `SessionEnd` | The session closed |

</details>

<details>
<summary>Codex: all 9 hooks, and two extra sources</summary>

| Hook | What it tells Boop |
| --- | --- |
| `SessionStart` | An agent is here |
| `UserPromptSubmit` | A turn starts, or you answered its question |
| `PreToolUse` | A tool call starts |
| `PostToolUse` | It ended. For its "ask the user" tool, it has a question for you |
| `PermissionRequest` | Kept as information only. Codex has not yet decided whether it needs you |
| `Stop` | The turn is done |
| `Interrupt` | You stopped it |
| `PostCompact` | It compacted its context |
| `SessionEnd` | The session closed |

Codex has no hook for a turn that failed or for subagents, so Boop can't show those.

| Extra source | What it adds | At first |
| --- | --- | --- |
| Codex's own local files | Desktop chats that send no hooks, as "Chat" and four characters. Only ids, times, status and tool types are read. No alerts, finishes or XP. From its session logs, only the lines that count its limit: percent and times | On, once Codex is connected |
| Codex's sidebar | "Needs approval" beside a chat's name. It needs Accessibility, one Codex window and a visible sidebar. Not yet seen with a real approval | Off |

</details>

<details>
<summary>How Boop knows that an agent needs you</summary>

| Sign | Agent |
| --- | --- |
| A permission request | Claude Code |
| A notification that it waits for a permission or an answer | Claude Code |
| A tool of the agent's asks a question | Claude Code |
| A call to its "ask the user" tool | Codex |
| "Needs approval" in the sidebar | Codex app, when switched on |

A turn that simply ends with a question is not "needs you". Boop tilts its head, and taps the
glass once if you have not answered a minute later.

</details>

### <a id="cards-in"></a>What agents hand over

Hooks say what an agent does. The `boop-cards` MCP tools let it say what that means. They come with the
hooks when you connect an agent. Every call only reports, and returns at once.

<details>
<summary>The four tools</summary>

| Tool | Carries | Where it goes |
| --- | --- | --- |
| `status` | What it does now, in 24 characters. The step, and its guess of the minutes left | The live plan picture, if the agent keeps a to-do list, and the agent's line on the Mac |
| `result` | How it went: a headline, a detail, a link | A card for 15 seconds after the finish |
| `show` | One of the six scenes, a small drawing, or a picture | The whole stage for 15 seconds after the finish |
| `note` | One lasting fact about you | The next dream |

A `result` may also carry a short recap for the writer, two lines that Boop might say, how you
seemed, and something to remember. Boop decides what to use.

</details>

### <a id="signals-how"></a>The signals of your day

Seven small **sources** watch one thing each, such as the weather. What a source reports is a
**signal**. When one is news, Boop looks in its character's file for a line that fits, and if
there is none it stays quiet. So that file,
[`everyday.md`](../characters/boop/steering/sign-lines/everyday.md), decides what Boop cares about.

![A source reports a bare fact. It becomes a signal with labels. Rules ask if it is news. If the character has a line for it, Boop remarks on it.](media/diagrams/noticing.svg)

<details>
<summary>All 22 signals, from 7 sources</summary>

| Source | Signal | Means | Reads |
| --- | --- | --- | --- |
| **Along** | `on_call` | A call, start and end | Whether a camera is on |
| | `music` | Sound plays, start and end | Whether an app plays sound |
| | `speaking` | You dictate, start and end | Whether another app records |
| **Front app** | `app` | A kind of app is in front | The front app's category, after 30 seconds |
| | `focus` | You keep at your work | The same. Short looks elsewhere are allowed |
| **Stretch** | `stretch` | From your first key to a real break | Idle time, lock and sleep |
| | `break` | A break after an hour or more | The same |
| **Badges** | `mail` | Messages arrived, and how many | The red numbers on the Dock icons of 18 mail and message apps, every 30 seconds |
| | `mail_alert` | Your new-mail alert was shown | |
| **Calendar** | `meeting` | A meeting, start and end | The times of today's events, in the calendars you picked |
| | `free` | Nothing left this afternoon | The same |
| | `calendar_alert` | A meeting or reminder alert was shown | |
| **Weather** | `rain` | Rain, start and end | [Open-Meteo](https://open-meteo.com), every 15 minutes, for your city |
| | `snow` | Snow, start and end | The same |
| | `hot` | 30 °C or more | The same |
| | `cold` | 0 °C or less | The same |
| **Limits** | `claude_low`, `codex_low` | 10% or less of its plan's limit is left | Codex's own logs, each minute it works. Claude Code itself, asked at most every 10 minutes while it works |
| | `claude_fast`, `codex_fast` | At this pace a weekly limit runs out well before it starts over, with half or less left | The same |
| | `claude_out`, `codex_out` | Nothing left, until it starts over | The same |

The kinds of app are code, terminal, writing, design, numbers, video, social, game, photos, music,
chat, meeting, mail, calendar, learning, agents and browser. The Claude, Codex and ChatGPT apps are
"agents", which count as your work. A browser is only ever "browser", neither work nor a
distraction, so a feed or a film in one is never noticed. Any other app is "other", which reports
nothing.

The calendar source reads the calendars you pick in **Settings → Mail and calendar**. The weather
needs a city, typed under **What Boop knows** or guessed when you join the world.

**An agent's limit.** Codex writes its count in its logs on this Mac. For Claude, Boop runs your
own Claude Code, which answers with its count. No turn is spent, and Boop never sees your sign-in.
Codex's is read from the start. Claude's is read once Claude Code is what Boop thinks with
(Lively), or once you switch it on. Each has its switch under **Settings → Agents**. A limit for
one model is not counted. The percents that count as low are the pack's, in
[`manners.md`](../characters/boop/steering/manners.md).

Something Boop did not see happen, such as rain that was already falling when it started, is
marked `unseen` and never remarked on.

</details>

## <a id="decisions"></a>The decisions, and why

Seven choices shape everything else. Each one costs us something.

**Boop only watches.** A desk pet must never be the reason that an agent stops. So its hooks always
succeed, and a broken Boop goes unnoticed. *The price:* you still answer in Claude or Codex. Boop can
only take you there.

**One transcript, and everything reads it.** Mood, memory, XP and remarks all come from the same
events. So two parts of Boop can't disagree about what happened, and we can replay a made-up day as an
eval. *The price:* everything new needs a strict schema first.

**An LLM gives Boop its words, and rules give it its reflexes.** Each does what it is best at. The LLM
is funny, knows the story and remembers you. The rules are instant and show an approval at once. *The
price:* the words come a few seconds after the face, and somebody has to write the rules.

**A fixed action space, never open questions.** The policy can only pick from actions that make sense at
that moment. So a bad pick is only odd, never out of bounds. It also means that we can swap in another
decision model, and it answers the same questions. *The price:* Boop can't do what nobody thought to offer.

**Code says what is true, and the character's files say what to do about it.** Personality is a matter
of taste, so it lives in plain-text steering files that are easy to read and change. *The price:* to know why Boop did something,
you look in two places.

**The Mac thinks, and the board performs.** The board has its own queue and its own touch, so a slow
link can't make it late. *The price:* the Mac asks for a Moment, and can't be sure when it plays.

**One body for every screen.** The board's program also draws Boop on the Mac and in our tests. What we
check is what you get. *The price:* the Mac app needs a web view and one more build step.

Ideas that we built and then dropped are in [`.archive/`](../.archive/), each with the reason.

## <a id="brain"></a>How it decides

### <a id="questions"></a>The questions

Boop's action space is eight multiple-choice questions. Code offers only the choices that make sense
at that moment (action masking). The rules pick, and the **guardrails** (`Limits` in the code) have the
last word: no voice on a call, and nothing over a request but an answer to
you.

What fits a moment is mostly not in the code at all. It is in the character's steering files,
written in plain words. "When you lock the Mac and Boop is cross, it snubs you" is one line in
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

Each is one file in `app/BoopKit/Decision/Decisions/`. The policy can be swapped for another
decision model, which answers the same questions with the rules as its fallback. We have tried one
(`JevDecision`), and only our evals use it.

</details>

<details>
<summary>What makes Boop stop and think</summary>

| Triggers the policy | Does not |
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
the rules have several good choices, such as three faces that all fit, the feelings rank them.

These strengths come from a **very small trained model**, about 1,100 parameters with a softmax over the
choices, and it runs on the Mac. We don't set the parameters by hand. We describe Boop's feelings in plain words, in
[`feelings.md`](../characters/boop/steering/feelings.md): "The first poke is always friendly … Many
wear on it. A stroke calms it." An LLM judge then scores
many synthetic moments by that text, and the small model is trained on those labels. This is a form of
distillation. We measure it on a held-out set, and it never trains on anybody's real days.

One bias is ours to set, and training leaves it alone: **liveliness**, how readily Boop asks,
moves and talks. It sits beside the trained parameters, in
[`feelings.json`](../characters/boop/steering/feelings.json). Turn it up and Boop does something
more often, turn it down and it sits still. It can lean at a moment too: it is lower while an
agent works, late at night and when Boop is lonely. The guardrails hold either way: never more than
two high fives a day.

### <a id="tuning"></a>How we tune and evaluate it

Most of Boop's behaviour is a matter of taste, so we tune it against real days. When its owner
asks, a coding agent reads a day of what Boop really did and looks for what felt off: a joke told
twice, a cheer that was too big. It tries small fixes in the character's files, and shows each one
before and after. The owner accepts or rejects, and nothing changes before that. The day stays on
the Mac and on the owner's private page.

To keep one fix from breaking something else, we run a regression suite on every change: more than a
hundred eval scenarios, such as "the tests fail three times". Everything Boop does in them is recorded,
so any difference shows. The detail is in
[EVALS.md](../internal/EVALS.md#6-the-recording-has-anything-changed).

## <a id="writer"></a>Where its own words come from

This is the heart of Lively: an LLM that plays Boop. We call it the **writer**. Boop keeps one quiet
conversation a day open with your Claude Code or Codex. In Claude
Code that conversation has no tools at all. In Codex it is read-only and can't change anything. It
gets two things. The system prompt says who Boop is, from the soul you picked. Then each message gives
the context of one moment:

```
JUST HAPPENED
claude finished turn 9 on "docs-site": done, a very long turn, after 2 failed checks.
It took 27 min.

NOW: a turn of 27 minutes just finished.
May speak: yes, out loud. Two short sentences at most, 70 characters in all.
```

The message also has **RECENTLY**, the newest 40 rows of the day. The transcript keeps every event,
and the message's template names the groups it wants:

```
{recent.rows_with_boops_words: prompts, finishes, failures, waits, touch, talk, boop, day}
```

Left out are `checks` (each build and test run), `starts` (a turn starting), `checkins` ("still
working") and `apps` (the app in front). A check that fails is in `failures`, so it stays. Only the
template chooses. The rules, the memory and the dream read the whole transcript.

It answers in JSON:

```json
{"say": "search hated DATES? and claude still fixed it. knew it all along",
 "sign": "docs search works! told you", "face": "proud"}
```

The face is a suggestion for the moment the line is said. The mood and the move stay the rules'.

An empty line means silence, and that is a fine answer. A line that takes longer than 12 seconds
times out and is dropped, because by then the moment is over.

The writer does one more job: it reads what *you* said to Boop. Key words are a rough tool, and
the writer can tell that "you little monster" was a joke.

<details>
<summary>Its limits, and what happens without it</summary>

Exactly what it is told is in [What leaves your Mac](product.md#privacy).

- **Cost.** There is no cap on how often it is asked. Boop's own sense of when to talk is the
  limit. We have not yet measured what a day costs a plan.
- **Trouble.** If the tool is signed out or its plan runs out, the writer rests for ten minutes,
  and Boop uses its recordings.
- **Finding a recording.** The writer sees a few recordings that are true at that moment, and picks
  one that means its line. If it picks none, Boop searches on the Mac by sentence embedding for one close in meaning. If none
  is close, it makes a sound.

</details>

## <a id="memory"></a>How it remembers

The transcript is kept for two weeks. So anything Boop should know for longer has to move to
**long-term memory**. Small **readers** go through the transcript, and each keeps one thing: today's XP, how close you
are, your usual hours. The dream keeps the one that needs judgement.

![By day, notes gather. At night, one LLM call writes the long-term memory again. Code validates the output. In the morning the new memory is used.](media/diagrams/dream.svg)

The dream is one LLM call, through your own Claude Code or Codex. The prompt holds the memory and
the day's notes, and asks for the page to be written again. The LLM judges what is worth keeping. **Code validates
the output.** It holds on to every note you pinned, refuses private subjects such as health or money,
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
| `transcript/<day>.jsonl` | The transcript: every event | 14 days |
| `MEMORY.md` | The notes about you, and a line for each of the last days | Until rewritten or forgotten |
| `memory/<day>.md` | Notes that wait for a dream | Up to a week |
| `IDENTITY.md`, `MOOD.md` | Who this Boop is, and how it has felt | Always, 7 days |
| `boop.sqlite` | XP, closeness, your usual | Always |
| `daily-counts.jsonl`, `memory-days.json` | A row for each day | 400 days, 60 days |
| `history/` | Older copies of the memory | No limit yet |
| `settings.json`, `world.json` | Your choices, and your key to the world | Always, until you leave |
| `boop.log`, `bug-reports/` | Logs, and reports you made | Two files, the newest 20 |

What **Forget everything** clears is in [What leaves your Mac](product.md#privacy).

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

**One body at a time.** Boop speaks from the body you selected, so there is never more than one on
the link (`DeviceChooser`).

| What is selected | Boop's body, and its speaker |
| --- | --- |
| A real board | The board. The Mac's Boop is a silent mirror of it. While the board is away nothing speaks, and the app says it's disconnected |
| The simulator, chosen | Its window, on the Mac's speakers. No real board is looked for |
| No board, or one you disconnected | The Mac: the Boop behind the app's window, which runs whether or not the window is open |

The Mac as the body gets the same `state` and `do` lines as a board and answers with the same
events. The rest of the app still counts it as no board: Settings says so, and the transcript has no
connection in it. A line cut off by a change of body is not said again.

**Every body is told the same things.** Each one names the `voice` stream in its `hello`, so the
Mac's speech, and the recorded lines Boop says while an agent works (`WorkLines`), go down the link
to a board, the simulator and the Mac's own Boop alike. A work line is a sound of the work, like a
sound effect. It is not a Moment, waits until nothing else plays, and leaves no row in the
transcript.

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
| **MellowHarness** | The generic agent harness: the transcript, and the multiple-choice decisions | [its own repository](https://github.com/Mellow-Machines-Lab/MellowHarness), here in `mellowharness/` |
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

## <a id="rules"></a>Rules we don't break

These hold the design together.

- **Boop only reports.** It never approves, denies or blocks. Its hooks always succeed, and if
  Boop is broken your agent does not notice.
- **The screen never waits for a decision.** An agent that needs you is shown by plain rules.
- **The rules always answer.** The LLM may be late, wrong or signed out, and Boop still reacts at
  once, with a recorded line in place of its own.
- **Everything goes through the transcript.** Boop reacts to nothing that is not written there.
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
- The feelings model is trained, never edited by hand. [Its README](../internal/tools/net/README.md)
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
