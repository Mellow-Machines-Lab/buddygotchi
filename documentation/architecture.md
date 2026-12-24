# <a id="architecture"></a>Architecture

## <a id="shape"></a>The shape

Data flows one way, in five steps: what happened becomes a **row** of the transcript; the rows
become one **page**; a decision model answers questions about the page; the rules and the
answers fill in one **Moment**; and one player sends it to the board, with its sound. A decision
model is the rules, unless another one is plugged in. The writer reads the same page and only
adds words. Three small packages do the general parts and know nothing about Boop or each other:
**agent-hooks** (reading the agents), **MellowHarness** (the multiple-choice brain) and
**LinkKit** (the link to the board).

![Inputs flow into the Mac app's transcript, the rules decide, outputs go to the board; the writer adds words to one side](media/diagrams/architecture.svg)

Which file does each step in the Mac app, and its tests, is in [app/README.md](../app/README.md).

| Component | Its one job | Code |
| --- | --- | --- |
| agent-hooks | Turns each agent's hook into one JSON line on a socket. Never waits, never blocks. | `agent-hooks/` |
| Signal sources | One small reader per thing on the Mac. Each only reports labels and facts. | `BoopKit/Signals`, readers in `app/Boop` |
| Intake | Scrubs a text and keeps only its reading: kind, tone, length, three short phrases. | `Prompt`, `Adapters` |
| Transcript | One file a day. Each kind of row has a strict shape, with an example. A row that does not fit is kept, and the log says what is wrong. Everything else reads from here. | `Transcript/`, `Harness/Transcript` |
| Core | Plain rules: the sessions, Doing, needs you, the front agent, energy. Sends `state`. | `Core` |
| View | Writes each event as a sentence, counts what repeats, decides what wakes a pass. | `TranscriptView`, `Derived` |
| The page | All that is true at one moment, for whoever decides or writes. A template turns it into text. | `Page/`: `PageBuilder`, `PageFields` |
| The decisions | One small file each: the question, its choices, the rule that answers it, and the field of the Moment it sets. | `Decision/Decisions/`, `Decisions.all` |
| The decision model | Answers the questions. The rules do, at once and free. Ten feelings weight their choices. | `DecisionModel`, `RulesDecision`, `MoodRules`, `Feelings` |
| Noticings | Which signal is news, its clip and its caption: the reflex. The face, the line and whether to say it are a decision: the thought. | `Decision/NoticingRules`, `Decisions/Notice` |
| The speaking head | Decides whether a moment gets words. | `Decision/SpeakingRules` |
| Outputs | Make the Moment in short steps: the face, the size, the line, the sign, what it asks. The limits no answer may break are in one file. | `Outputs/`: `MomentDraft`, `Limits`, `MomentRule`, `Skit` |
| Recorded lines | Each has a label: what it is for, how long it is, what it names, what must be true. A search finds the closest true one. | `steering/recordings.jsonl`, `LineRoom`, `RecordingSearch` |
| The writer | Writes the line and reads your words, on your own agent tool. | `Writer/`: `LineWriter`, `WriterAnswer`, `TurnDigest`; `WriterModel` |
| Speech | Makes a written line into sound. The voice is a small file of the pack. | `SpeechModel`, `LiveSpeaker`, `steering/speech/voice-card.json` |
| The player | The one place that plays a Moment: it sends the Moment, then its sound. A second Moment about the same event is turned away. A line waits at most 3 seconds for its sound, then shows with none. | `MomentPlayer`, `BoardMoment`, `BoardSound` |
| Memory | Readers that fold the transcript; the written memory; the dream. | `Memory` |
| LinkKit | The link to the body, the same over Bluetooth and USB. | `linkkit/`, `DeviceLink` |
| The board | Draws, plays sound, feels touch, and decides when each Moment plays. | `firmware/`, `characters/boop/firmware` |

## <a id="one-moment"></a>One Moment, two parts

One event gets one Moment at most. It has two parts, and either may be blank.

| Part | Holds | Filled by |
| --- | --- | --- |
| **The reflex** | The facts and the move: whose turn it was, how it ended, its length, the XP, the clip, a caption that says why, a face to fall back on | The rules, at once |
| **The thought** | The face, the words, the sign, the invite | The decisions, and nothing else of the Moment |

The thought goes on top: its face and its sign win over the reflex's. It cannot change a fact.

| What happened | Reflex | Thought | You see |
| --- | --- | --- | --- |
| A turn finished | The hop, "search", +5 XP | proud, "Done, the hard way", a palm | All of it, as one Moment |
| 3 mails in 10 minutes, and no words now | A look around, "mail: 3 in 10 min" | surprised | The look and the caption |
| The first game today, and Boop keeps it to itself | blank | blank | Nothing |
| The decisions failed at a finish | The hop, "search", the rules' face | blank | The finish, with no words |

The writer's line comes seconds later. It is the same Moment's thought, late: once for each
event, and with no reflex. Three things hold this: a decision's type lets it set only the
thought; one function, `MomentOutput.run`, makes every Moment about an event; and the player
turns a second one away (`Reactions.admits`). A test plays every scenario and fails if an event
gets two (`OneMomentTests`).

## <a id="flows"></a>Real flows, with example data

Five things that happen every day, each followed from the input to the screen. The lines are
from a real run of the app with no board (`Boop --headless --debug`), shortened.

### <a id="turn"></a>A turn finishes: the big cheer

Claude worked 16 minutes on "search". The tests failed once on the way, then passed.

1. **The hook.** Claude Code's Stop hook runs `agent-hook`. It writes one JSON line to Boop's
   socket, allows 50 ms, never waits for a reply and always exits successfully. It cannot slow or
   block the agent.

   ```
   {"agent":"claude","hook":"Stop","session":"s1","cwd":"/Users/me/src/search",
    "message":"The index updates as you type now, and all 48 search tests pass.", …}
   ```

2. **Intake.** The Mac scrubs the message, keeps only its **reading** and lets the text go. Two
   events go into today's transcript.

   ```json
   {"seq":40,"source":"claude","kind":"turn_end","data":{"outcome":"done","session":"s1"}}
   {"seq":42,"source":"claude","kind":"last_message","data":{"kind":"done","length":"sentence"}}
   ```

3. **The Core, at once.** Plain rules update the sessions and send the board a new `state`, before
   any brain is asked. Target: under 300 ms from hook to pixel.

   ```json
   {"t":"state","base":"idle","mood":"calm","busy":0,"idle":1,"who":"search","pips":"i0","when":["day"]}
   ```

4. **The view.** `TranscriptView` writes the event as a sentence and works out its facts. These
   facts are what every later rule reads.

   ```
   claude finished turn 2 on "search": done, a very long turn, 3 tool calls, after a failed check, saying it's done.
   facts: {"length_ms":969090, "checks_failed":1, "comeback":"tests", "mode":"work", "wins_in_a_row":0, …}
   ```

5. **The decision.** The page is built from the rows, and the rules answer every question about it
   at once. Its ten feelings come from what happened lately: a win after a failed check leaves it
   happy, proud and playful.

   ```
   mood: happy     react.face: proud
   feels: happy 1.0, proud 0.82, playful 0.75
   ```

6. **The outputs.** The pack's `manners.md` sizes it by what is true of the turn: 16 minutes is
   `[finish long] big`. The win skit picks a recorded take. The bubble and the sign never say the
   same sentence, so the sign stays the plain one: the name and the XP. The Moment goes to the
   board as a `do` (its shape is shown here; this run had no board).

   ```
   Boop's mood changed: calm → happy.
   Boop had a proud moment (big), playing a success, and said "Done, the hard way".
   {"t":"do","name":"task_complete","play":"next","ttl":5000,
    "args":{"outcome":"success","who":{"agent":"claude","thread":"search"},
            "say":{"take":"…"},"mood":"happy","loops":3}}
   ```

7. **The board.** LinkKit's queue plays the `do` when the Moment before it ends: the big hop, the
   gold, the take, then the green low sign with the name and the XP. The top line hides meanwhile,
   then says "done" for 2 minutes. It reports `ended` exactly once. The Mac never times what the
   board plays.

   ```json
   {"t":"ev","kind":"ended","data":{"id":558386703,"how":"done"}}
   ```

8. **In one voice, the writer.** The same Moment goes out with no take. The speaking head says
   "always" for a turn this long, so the writer is woken with the turn's rows, and its line is said
   a few seconds later, by a take or the live voice ([below](#writer) is such a page).

### A turn finishes: the little cheer

The same path, with a 40-second turn. Only the facts differ, and so every later step is smaller.

```
claude finished turn 1 on "search": done, a short turn, 1 tool call.
facts: {"length_ms":40327, "checks_failed":0, "wins_in_a_row":1, …}
mood: calm      react.face: happy
Boop had a happy moment (small), playing a success, and said "Tidy".
```

With no writer, a recorded word like this comes with most finishes, and the takes rotate. With
the writer, a win it cheers at asks for words: the writer is told the line wanted, "cheer, a
word or two", and the speaking head only keeps two about 2 minutes apart. A finish under a
minute is routine: words about once in 30 minutes, and "most get silence".

### An agent needs you

Claude wants to run `git push` and asks for your OK. This path is plain rules from end to end: no
brain is asked before the screen changes.

1. **The hook and the rule.** The permission hook arrives, and the Core marks the session as
   needing you.

   ```json
   {"seq":55,"source":"claude","kind":"tool_wait","data":{"asking":"permission","tool":"Bash","session":"s1"}}
   {"seq":56,"source":"boop","kind":"needs_you_start","data":{"agent":"claude","by":"rule","requires_user_input":true}}
   ```

2. **The screen.** The next `state` carries `attn`. The board puts the request in the amber capsule
   and knocks twice on the glass. The ring and the callout come about two seconds in.

   ```
   {"t":"state","base":"idle","mood":"happy","attn":{"agent":"claude","project":"search","kind":"approve","more":0},"pips":"n0", …}
   ```

3. **Nobody comes.** The knock climbs at 20 seconds. A reminder rings after 26 to 30 seconds and
   again 50 to 65 seconds later, three rounds at most. In live speech each round's line is the
   writer's, short and patient every time ("claude's been waiting on you for 4 minutes over on
   search"), with the recorded nudge if none comes in 8 seconds.

4. **You answer on the Mac.** The tool runs, the request ends, and a quick answer earns a
   thank-you.

   ```json
   {"seq":59,"source":"boop","kind":"needs_you_end","data":{"agent":"claude","outcome":"done"}}
   You answered claude on "search".   facts: {"answer_kind":"approve","quick":true}
   Boop had an affectionate moment (small), and said "Quick! Thanks".
   ```

### Your hand: a poke, a stroke, a shake, a pick-up

The board answers a touch itself, in under 80 ms, and tells the Mac afterwards. So a touch feels
the same with a slow Mac, or with none.

1. **The board.** Its firmware decides what the touch is and plays the reflex: a wiggle for a poke,
   a lean into a stroke, a slosh for a shake. Then it reports.

   ```json
   {"t":"ev","kind":"tap","did":"poked"}          {"t":"ev","kind":"gesture","did":"stroke"}
   ```

2. **The Mac reads it as one of seven touches** (`Touch`): poke, stroke, hold, shake, pick-up,
   swipe, face down.

   ```
   You poked Boop.     facts: {"in_a_row":1, "first_today":true}
   You stroked Boop.   facts: {"gesture":"stroke"}
   You shook Boop.     facts: {"gesture":"shake", "in_a_row":1}
   ```

3. **The rules add the feeling.** A small Moment with a face that fits the mood and the count.

   ```
   poke   → amused (small)             stroke → calm (small)
   shake  → surprised (small)          4 pokes in a row → cross, at its top level
   ```

4. **What it changes.**

| Touch | Counts as | Mood | XP |
| --- | --- | --- | --- |
| Poke | Care, until it repeats | A grin, then miffed, then fed up. Four in a row make it angry. | 3, as time with Boop |
| Stroke, a finger at rest | Care, and soothing | Takes one step off an upset. | 3 |
| Pick-up | Care: a hello | Adds to closeness. | 3 |
| Shake | Rough, but still company | A startle. Shakes that keep coming make it cross. | None |
| Swipe in the bar, face down | Not a touch of Boop | None. Face down is do not disturb. | None |

In one voice, a touch also wakes the writer for a reflex: a sound or a few words ("oof! rude"),
never a sentence, and not if Boop made a sound in the last 3 seconds.

### Your day: mail, rain and a meeting

A signal source reports; it never decides. What Boop does with a report is decided later, from
its labels and counts alone.

1. **Mail: counted, then maybe said.** The `badges` source sees a Dock badge rise. The report
   becomes a `signal` event with three labels and one fact. The view adds the counts.

   ```json
   {"source":"mac","kind":"signal","data":{"specific_type":"mail","by":"badges","new":1,
                                            "sort":"arrived","about":"other_people","weight":"small"}}
   Mail arrived: 3 today.   facts: {"count_today":3, "count_hour":3, "count_recent":3, "since_last_ms":60812}
   ```

   One mail is small talk, and three in an hour is not yet news. Lots today, or several in a few
   minutes, becomes a noticing at the next check-in: "they're all writing at once".

2. **Rain: news right away.** The `weather` source reports a condition starting. Its entry says it
   is news only right away, so the noticing plays at once.

   ```
   It started raining.   labels: sort started, about you, weight medium
   Boop had a curious moment (small): it noticed it started raining,
     holding up a sign: "hear that? rain", and said "Hear that? Rain".
   ```

3. **A meeting in 5 minutes: your alert.** The alerts ask to show a card. The rules answer at once:
   yes, unless an agent waits on you, you are on a call or you are speaking. With a board, there is no
   card: Boop makes one Moment of it, "meeting in 5 min. ready?", from the pack's `asked` rows. With
   Boop in the Mac window, a card shows with a ding. Either way only its facts are logged.

   ```json
   {"source":"mac","kind":"signal","data":{"specific_type":"calendar_alert","by":"calendar",
                                            "kind":"meeting","minutes":5,"items":1,"sort":"alert"}}
   Your alert showed: a meeting soon.
   ```

   The meeting's title is on the Mac window's card and nowhere else. In live speech the writer is told "a
   meeting in 5 minutes" and always says a line.

## <a id="speeds"></a>Three speeds

This split is why Boop always feels alive, with or without a network.

| Speed | Runs on | Handles | Never waits for |
| --- | --- | --- | --- |
| Reflex | The board | Touches, blinks, pastimes, the queue | The Mac |
| Reactive | The Mac's rules | A hook changing the screen, needs you, every rule-made Moment (a noticing too), the decisions | Any model |
| Deliberative | The writer, the dream | A line of its own and what your words meant; the memory, while asleep | Nothing, and nothing waits for it |

## <a id="signals"></a>Signals: what Boop notices of your day

A **source** is one small plug-in per thing on the Mac. It only reports; it never decides what
Boop does. A report carries three **labels** (sort, about, weight) and a few allowed facts,
never content. It becomes a `signal` event in the transcript. `Noticings` then decides from labels
and counts alone, never from a source's name.

| Source | Reads | Reports | Needs |
| --- | --- | --- | --- |
| along | The camera, sound and the mic, as "going with you" reads them | `on_call`, `music`, `speaking`, each a condition with a start and an end | Nothing |
| front_app | Which app is in front, as a category only, once it has been in front 30 s | `app`: your work (code, terminal, writing, design, numbers), a distraction (video, social, game) or neither. `focus`: your work kept up, short looks elsewhere included | Nothing |
| stretch | The Mac's idle time, lock and sleep | `stretch`: from your first key to a real break (5 minutes idle, a lock, sleep). `break`: only after a stretch of an hour or more | Nothing |
| badges | Every 30 s, the Dock badges of the mail and message apps that run | `mail` with `new`, how many arrived. Never which app. Also `mail_alert`, your new-mail alert | Nothing |
| calendar | Every minute, the start and end times of today's timed events in the calendars you picked | `meeting`, a condition while one runs. `free`, an afternoon with none left. `calendar_alert`, an alert with its kind and minutes | The alerts' calendar access |
| weather | Every 15 minutes, the weather now at your city, from Open-Meteo | `rain`, `snow`, `hot` (from 30 °C), `cold` (from 0 °C) | The world's guess at your city, or one you type |

- **Two parts each.** A source's **entries** are in `app/BoopKit/Signals/`: the report names, their
  labels, sentences and allowed facts. Its **reader** watches the Mac (`ReadingSource`; in
  `app/Boop/` when it needs AppKit). Headless runs and tests pass no readers and use
  `{"dev":"signal"}` lines.
- **Derived facts** are worked out when read (`Derived`): how many today, this hour, in 10 minutes,
  how long it lasted, what else was going on.
- **What Boop did not see is no news.** A thing already true at a source's first look, or one that
  ended while the Mac was locked or asleep, carries `unseen`. Nothing notices or feels it.
- **No signal wakes the brain.** Signals are read at the next check-in. One marked `prompt` (rain
  starting, you back from a break) is looked at right away.
- **Your alerts are signals too.** A card about to show is first an `alert` report, facts only. The
  rules answer at once; only one that really shows is logged. It spends none of the
  noticings' budget, but holds them for 5 minutes so no remark lands on top of it. With a board as
  Boop's body, `Runtime.tellAlert` makes its Moment, a noticing's in all but the limits
  (`NoticingRules.asked`). In the Mac window, `AgendaController` shows its card.
  ([Your alerts](behaviour.md#alerts).)
- **The feelings read them too.** Your work open an hour makes a pet or a pick-up a little
  likelier.

To add a source: add its entries and a reader, and hand the reader to the runtime in
`options.sources`. Add a threshold to `Noticings` only if it needs one, and its lines to the
pack's `sign-lines/everyday.md`.

## <a id="brain"></a>The page and the decisions

The aim: Boop feels like it thinks, with no key and no bill. Four ideas get there.

1. **Rules answer at once.** Anything that follows from the facts is code.
2. **Borrow the thinking that is already running.** The coding agent has read the whole turn, and
   you already pay for it. Through its card it offers Boop a line; as the writer, it writes Boop's
   own.
3. **Write ahead while asleep.** Slow thinking happens in the dream, when nobody waits.
4. **Boop keeps the judgement.** An agent offers; Boop's rules decide. Boop is on your side, not
   the agent's.

| Layer | What it does | Needs | Code |
| --- | --- | --- | --- |
| 1. Rules | The mood and its fades, the face at every event, sizes, moves, touches, locks. Ten feelings that weight faces, asks and whims, and decide when words come | Nothing | `RulesDecision`, `MoodRules`, `MomentRule`, `Feelings`, `Whims` |
| 2. The calling agent | Offers a line for the turn's end, says how you seemed, notes one thing worth remembering | The card tools | `AgentBrief`, `Card` |
| 3. The dream | Writes the memory while Boop sleeps, in one question to your own Claude Code or Codex | Your agent tool | `DreamWrite`, the pack's `memory/nightly-instructions.md` |
| 4. Skits | A recorded word at the few moments that call for one, an invite, a remark, an aside | Recorded takes | `Skit`, `InviteLedger`, `Remarks`, `Asides` |
| On top: the writer | Writes a line for the moment and reads what your words meant ([below](#writer)). A made voice says it with a speech key, else a matching recorded take (`NearestRecording`, [whose words](behaviour.md#whose-words)) | Lively, in Settings | `LineWriter`, `WriterAnswer` |

Each layer works without the ones below it, and Boop is whole with only the first.

**One page for both.** The decision model and the writer read the same page. Its fields are
declared once (`PageFields`), and each reader has a template beside the souls:
[`decision/page-template.md`](../characters/boop/steering/decision/page-template.md) and
[`writer/page-template.md`](../characters/boop/steering/writer/page-template.md). A template that
names a field that does not exist fails the pack's check. The decision's template cannot name
your words to an agent, or the agent's words to you. A new field is the writer's only, until
`PageFields.forDecision` names it.

| Part | Holds | Decision | Writer |
| --- | --- | --- | --- |
| PERSONALITY | Who Boop is, from its soul | All of it | In short |
| KNOWS, LATELY, MOODS | The memory, the last days | No | Yes |
| MOOD | The mood's own text, the feelings | Yes | Yes |
| TRUE NOW | The clock, a call, rain, who waits | Yes | Yes |
| RECENTLY | The last rows, oldest first | Yes | Yes, with Boop's own lines |
| AGENT TALK | What you asked, and how the agent answered | Never | Yes |
| JUST HAPPENED | The moment itself | Yes | Yes |

**The rules read the same page in numbers,** not its text. So a change to a soul's text changes
the writer, and any model that reads text, but not the rules.

**Add or remove a decision.** Each is one file in `Decision/Decisions/`, with its name in
`Decisions.all`. A choice is one line in that file. `Decision`'s comment has the table.

**Another model may decide.** Give the runtime a `DecisionModel`, and it answers the same
questions. The rules still answer every one, at once, so a model that is late, fails, is not
sure enough or picks what was not offered costs nothing: the rules' answer stands. Each
decision's file says how sure it must be (`floor`) and what stays the rules' (`rulesOnly`): a
question about your agents, a hush, whether now is a time to ask you anything, and any choice
that may be a note from memory. TypeSafe's Jev is built this way (`JevDecision`), but nothing in
the app turns it on: only `boopdev eval --brain jev` asks it. None is on today.

**The feelings.** Under the one mood on the screen, the rules keep ten strengths: happy, proud,
cross, sad, lonely, wants company, playful, tired, tense and focused. A small net works them out
from up to 64 moments of the last six hours, and each fades at its own rate. They never change
the mood shown. They weight which face, which ask and which whim Boop picks, and they bend the
speaking head. A soul's temperament leans the same choices ([souls](behaviour.md#souls)), and one rule keeps
a low mood from cheering (`Fit`).

> **Example.** A win after a failed check leaves Boop proud 0.82 and playful 0.75, so it asks for
> a high five. Three hours with no touch raise "wants company", so its next ask is a pet.
> `boopdev feel TRANSCRIPT` replays a kept day and prints the feelings at every pass.

**Learned feelings.** The ten feelings run on numbers learned from the pack's own words, with no
special case in code. You write what Boop should do in `steering/feelings.md`; a strong model
scores made-up moments by it; a small net of about 800 named numbers learns the scores
(`steering/feelings.json`, `FeelingsNet`). `make -C internal feelings` does it all
([how](../internal/tools/net/README.md)). The moments and their scores are the training mix, kept
in versions beside the trainer.

**When Boop asks.** The rules ask nothing while you are in the middle of work, which means an
agent still works or waits on you (`Actions.busy`). Most moments Boop only shows the feeling. A
real ask is rare: at most 10 a day, and after one it leaves you be for 20 minutes.

**Ask the Boop you see.** "Hey, what are you doing?" with no agent named is about the front
agent. The answer is a sign with a locally known task, check, progress or time. These status
answers never leave the Mac. That is Standard. In Lively the writer gets the same fact and says
it in its own few words, spoken and on the card, so you get one answer. If it has none within 8
seconds, the Standard card shows.

> **Example: what a pass reads.** The end of the page. A model reads it like this; the rules read
> the same facts.
>
> ```
> TRUE NOW
> Thursday, 14:00.
>
> RECENTLY
> [14:00] claude started turn 1 on "landing".
>
> JUST HAPPENED
> You asked claude on "landing" for a fix, in a sentence, frustrated.
>     Your words: "still broken", "keep happening".
> ```
>
> Then the questions, all multiple choice: the mood, the face, the reply, the sign, what the line
> is for, how long it is, what Boop asks of you, and whether it speaks.

## <a id="writer"></a>The writer

**A pet, not an AI.** In every soul a line is one thought and a twist of its own, about 8 to 14
words, asked for in at most 70 characters. Asked for an assistant's work, like a fact, advice or
writing, Boop turns it down as itself: "me? i'm a blob of gel. i don't even have hands. ask
claude".

The writer is your own Claude Code or Codex, kept open as one quiet session a day, with no
tools, no hooks and no MCP servers. It does two jobs: it **writes Boop's line** at a moment
worth words, and it **reads what your words meant**. It never picks the mood, an action, or
whether Boop may speak. The rules have already reacted before it is asked.

**It gets two things** (`Prompt`):

| Part | From | Holds |
| --- | --- | --- |
| The instructions, once a session | [`steering/writer/instructions.md`](../characters/boop/steering/writer/instructions.md), with the soul's `VOICE` and `EXAMPLES` | The format, the kinds of moment, what makes a good line, and how this soul sounds. |
| The page, at each moment | [`steering/writer/page-template.md`](../characters/boop/steering/writer/page-template.md) | The parts above, then NOW: why a line is wanted, what kind, and how it goes out. A part that has not changed is left out. |

> **Example: the cross mood's text.** (`steering/moods/cross.md`) "Its lines are short and put out.
> A failure is one more thing to be cross about. A win gets a grudging word, never a cheer. … Each
> time, it says in its own fresh words why it is cross and what would win it back, so the person
> is never stuck with a mad pet."

The end of a page, from the test that pins it (`filled-pages/turn-finished.writer.txt`), and an
answer, one line of JSON:

```
AGENT TALK
The person asked: Fix the checkout total.
The agent's last words: Fixed: the tax was added twice.

JUST HAPPENED
claude finished turn 1 on "shop": done, a long turn, 1 tool call.
It took 3 min.
[14:04] Boop's mood changed: calm → happy.
[14:04] Boop had a proud moment (medium), playing a success, and said "Look at us go!". It never got to show.

NOW: a turn just finished.
The line wanted: cheer, a word or two.
May speak: yes, out loud. Two short sentences at most, 70 characters in all.
SAY? FACE?
```

```json
{"say": "that tax was in there twice! gone now", "face": "proud"}
```

| Field | Is |
| --- | --- |
| `say` | The line, or "" for silence. A made voice says it, or the recorded take that means the same ([the ladder](behaviour.md#whose-words)). |
| `sign` | The same thought, short, for the little screen. With the recorded voice it carries the detail. |
| `face` | One of Boop's faces. |
| `heard`, `at` | Only for your words: kind, thanks, sorry, rude, joking, frustrated, sad_news or plain; and who they were for. This reading moves the mood in place of the rules' key words. |
| `note` | Rare: one sentence about you worth keeping. It goes to the day's notes, which the dream reads. |

With no live speech the page says that the voice is a recorded one, and asks for one short,
plain reaction. The rest is the same.

**Any text model can write.** A `WriterModel` gets the instructions and the page, and gives back
text. Claude Code and Codex keep one conversation, so they get only what is new
(`ConversationWriter`). A model that keeps nothing gets the whole page each time
(`WholePageWriter`).

**What the writer is told about a turn.** For it alone, AGENT TALK says what the turn was about
(`TurnDigest`): the start of your prompt, the steps the agent named, its result card and its last
words, scrubbed and with code left out. About 160 characters each for a routine turn, about
1,500 in all for a turn worth words. This goes to your own agent tool and nowhere else.

| Limit | Number |
| --- | --- |
| Wakes | One answer at a time, with no fixed gap and no hourly cap yet: how often it is woken is the speaking head's ([when Boop speaks](behaviour.md#speaking-head)). A new session each day, or after 200 turns. |
| Waiting | A wake waits 10 seconds for its answer (25 for a session's first). |
| Late answers | A line that comes more than 12 seconds after its moment is dropped. Then the take the rules chose is said. In live speech a reminder or an alert waits 8 seconds, then its recorded line plays; with recorded takes it plays at once. |
| Trouble | Signed out, an old tool or a plan's limit: ten minutes' rest, and Settings says why in a line. Nothing else a person sees changes. |
| Speed, measured once | Codex about 1.5 s a wake (`.archive/mind-live-run.md`). Claude Code about 3.3 s on average, over 18 moments on 2026-12-23. |

## <a id="memory"></a>Memory

**Everything goes through the transcript:** one file a day, every event in one shape. Each kind
of memory is a reader that folds the transcript and keeps a checkpoint, so each can be rebuilt.

| Reader | Keeps | Used for |
| --- | --- | --- |
| The day's | Today's tallies; when you last touched or talked to Boop | The XP caps, lonely, the noticings |
| Closeness | How close Boop feels to you, built by your time with it and fading slowly | Lonely, work's XP, the hello, the Mood card |
| Growth | XP by source, the ring, days in a row, the level | The Boop tab, the gold signs, the world |
| The dream's | Everything since the last dream: tallies and a journal of notable lines | The dream and the written memory |
| Your usual | Your turn lengths, first hour, breaks, wins a day | Remarks |
| The invite ledger | Invites asked, answered and missed | How often Boop invites |
| Daily counts | A row of numbers a day, never words | A summary you may choose to send |

**How a note gets into the written memory** (`MEMORY.md`):

1. **By day, notes gather.** The writer may leave one in its answer, and any agent may leave one
   through `boop-cards` (the `note` tool, or a result's `remember`). They wait in `memory/<day>.md`.

   ```
   You are shipping the landing page on Friday.
   ```

2. **Asleep, one question.** Boop asks your agent tool to write the memory again. It sends the
   pack's `memory/nightly-instructions.md`, the memory as it is, the notes, the day's facts and the
   transcript's lines.

3. **Code checks the answer.** It reads the form, keeps pinned notes, and refuses an answer that
   would empty the file. Then it removes the notes it read.

4. **In the morning, it is used.** The writer's page and the agents' brief carry the new memory.

With no agent tool, the notes wait up to a week. Two files sit beside it: `IDENTITY.md` says who
this Boop is (name, hatch day), and `MOOD.md` how it feels now and felt on the last days. Only
`MemoryStore` touches the memory files, in `~/Library/Application Support/Boop`.

**A dream happens** once a sleep, after Boop has slept 2 hours from a start at night (5 by day),
and at once if it has not dreamed in two days.

## <a id="link"></a>The link and the board

**LinkKit** carries six kinds of message, each one line of JSON of at most 512 bytes, the same
over Bluetooth and USB.

| Message | Way | What |
| --- | --- | --- |
| `state` | Mac → board | How things are now, sent whole on every change and every 10 s |
| `do` | Mac → board | Please play this. Exactly one `ended` comes back |
| `blob` | Mac → board | Bytes too many for one message, such as a show's picture |
| `stream` | Mac → board | Bytes that play as they come, on a named channel: Boop's spoken line, on the board's speaker |
| `hello` | board → Mac | Who it is, its firmware, and what it can play |
| `ev` | board → Mac | Something happened: a tap, a gesture, how a `do` ended |

**The queue lives on the board.** The board, not the Mac, decides when each `do` plays: `now` cuts
in, `next` waits up to its time to live, `if_free` plays only if nothing busy plays. So a Moment
is never late because of the link, and a touch is never skipped.

> **Example: when Moments meet.** Three agents finish together. Each finish waits its turn, up to
> 15 s, so each gets its hop. A needs-you that arrives cuts the playing Moment at once. A word
> from the work stream waits 1.5 s at most, then drops: it was news only just then.

**The board** is a Waveshare ESP32-S3-Touch-AMOLED-2.06: a 2.06" AMOLED held sideways,
capacitive touch, a speaker, a microSD card that holds the voice, a motion sensor, and one
button (BOOT).

| Firmware folder | Holds |
| --- | --- |
| `firmware/src/app` | Behaviour: the queue's rules, gestures, sound, what a touch is |
| `firmware/src/board` | One folder per board: the AMOLED's pins and drivers, and a hosted board, with no hardware |
| `firmware/src/render` | The drawing engine: canvas, fonts, the rig, the work stream |
| `characters/boop/firmware` | The gel slime's own renderer and art |

**One firmware, two builds.** The same C++ runs on the board and in the **simulator** (built to
WebAssembly, in a browser page or the Mac app). So what you see on the Mac is what the board
draws. With Boop on your screen, the popover shows that very Boop: one is running, and each
picture it draws goes to both windows. With a real board, the popover runs a quiet one of its
own, with no sound.

**Boop on your screen (debug).** With no board, Boop is the menu bar and the stack. In debug
mode (`make dev`, or `--debug`) setup and Settings also offer the simulator in a small window of
the app as Boop's body, the size of a real board. It is there until we remove it; one switched
on before keeps its switch. To the app it is a board: the same messages on the same link. Only
three places know which body it is: its window, where Boop sits (it looks at your pointer from
where it is on the screen), and the texts about a board's hardware. What you do to the window is
fed to the firmware as its touch chip, button and motion sensor would feed it, so the firmware's
own code says what a gesture is. `make -C internal mirror` holds its pixels to the simulator's,
and `boopctl run` holds the simulator to the real board's
([simulator/README.md](../simulator/README.md)).

## <a id="pack"></a>The character pack

The engine never knows who the buddy is. At a few fixed points it asks the pack four questions.

| The engine asks | The pack answers with |
| --- | --- |
| Which moods, and what does each mean? | `character.json`, `steering/moods/*.md` |
| How do you look in this state and mood? | `firmware/`, `rig/`, `design/` |
| How do you sound? | `voice/voice.bin` and `mac/takes.tsv` share a voice version. `steering/recordings.jsonl` labels each line. |
| Who are you? | `steering/`: personality, manners, signs, replies, asks, dreams |

Fixed by the engine: the states, when they change, the protocol. Decided by the pack: every
look, sound and word. The steering files are read-only at runtime. The pack also holds its
demos, evals and test pictures.

## <a id="world"></a>The world server

A small Hono app on Vercel with Postgres (`internal/world/`). A buddy joins with a random id and
key. The Mac sends its state on a change and reads the league while the World tab is open. The
server holds every limit, forgets a buddy 30 days after it was last seen, and deletes it at once
when it leaves (`DELETE /v1/buddies/me`). Switched off under More, the app makes that call, and
tries again until the server answers.

## <a id="privacy"></a>What leaves the Mac

Your code, files, commands, tool output and keystrokes go nowhere through Boop. This is all that
does leave:

| To | When | What |
| --- | --- | --- |
| Your coding agent's provider: the brief | As an agent's session starts | Who Boop is, its mood and its memory notes. In Lively, the last three days as counts |
| Your own Claude Code or Codex: the dream | Once a sleep, with either tool installed and Learns at night on (`AppSettings.dreams`, on by default) | The memory, the day's notes and the transcript's lines. The tool Boop thinks with, else the first found |
| Your own Claude Code or Codex: the writer | Only in Lively | What happened, as readings; the turn digest (the start of your prompt and the agent's last words, scrubbed, no code); what you say to Boop, cut to 300 characters; plain facts of your day; Boop's personality, mood and memory |
| ElevenLabs | Only in Lively, with your key | Each line Boop says aloud, as text |
| The world | Only if you join it, in setup or later, until you switch it off | `World.State`: the buddy's name, level, days in a row, colour, UTC offset (others see it as its place and time on the globe), one of six activities, and counts |
| Open-Meteo | Once the world has guessed your city, or you type one | A typed city's name once. Then coordinates every 15 minutes: the typed city's, or the guess's to about 10 km |
| The Boop team | Only when you email a bug report yourself | The zip Boop made and showed you: logs, settings, memory, crash reports, three days of what Boop saw |

Never, to anyone: an app's name, a window's or an event's title, a sender or a subject.

The full promise, in user-facing words, is in the [README](../README.md). A change to this table
must change the README too.

## <a id="rules"></a>Rules that are easy to break

- **Boop never approves, denies or blocks.** Hooks only report, and they fail open.
- **Decisions and effects are separate.** The Core and the brain decide. Outputs act.
- **Everything goes through the transcript.** Anything else is a log line.
- **The brain is never on the screen's path,** and answers multiple choice only. Plain rules in
  the Core keep the screen true at once, "needs you" and what wins the space among them.
- **The rules always answer.** They are the default, and what stands when another decision model
  is late, fails or picks what was not offered. The writer only adds words and a reading, a beat
  later or not at all; it never picks the mood, an action, or whether Boop may speak.
- **Strict for what Boop writes, forgiving for what comes from outside.** A row, a page, a label
  and a message to the board each have one declared shape with an example. A misfit is logged and
  still kept or sent. A hook or an old settings file is read gently.
- **One event, one Moment.** The rules fill its reflex and the decisions its thought, in one
  function. Never send a second Moment to add words to the first.
- **A Moment and its sound go together.** Only `MomentPlayer` plays them. With no Moment there is
  no sound.
- **A recorded line is never untrue.** Its label says what must be true (`needs`), and the search
  drops it when that is not so.
- **Only readings reach a decision model.** Never code, commands, tool output, or an agent's card.
- **Your hands are never an event.** Typing, scrolling and the pointer are tags on the board and
  nothing else. Of the rest Boop notices of you at the Mac, only a call, music and speaking
  starting and ending are events too: signals in the transcript. The app in front (by its
  category) and your work stretch are signals of their own sources: only a category and how long
  since your last key or mouse, never what you type or where. Nothing of any of it goes to the
  world or the daily counts. One exception: music keeps Boop awake.
- **The packages stay apart.** agent-hooks, MellowHarness and LinkKit know nothing of Boop or of
  each other.
- **Plain rules sit in one place each.** A Moment's move and size: `MomentRule`. When it speaks:
  `Skits`. What an idle check-in holds up: `IdleBeat`. What is noticed: `NoticingRules`, by labels
  and counts, never by a source's name. Its face and its line: `Decisions/Notice.swift`. Small
  talk: `FeelingsNet.speaks`.
- **The speaking head reads the transcript alone.** Whether a moment gets the writer's words is
  asked of the brain as `react.speak`. No timer and no hourly count of lines is behind it.
- **A reminder is never left silent.** A request that waits on you gets the writer's line in live
  speech, or the recorded nudge after 8 s with none; the late line is dropped. With recorded takes
  the nudge plays at once. Neither plays once the request is gone, another agent came in front, or
  Boop must keep quiet (a call, you speaking, volume zero) (`Core.Reminder`,
  `Runtime.writerRemind`).
- **The steering files are read-only at runtime.**
- **The four client paths share one road.** Claude Code and Codex, CLI and desktop, go through
  AgentHooks, the adapter and `TurnMode`. Claude's context argument stays off the reviewed Codex
  command. A successful install is not a real event received since launch.
- **Codex's pre-routing permission hook is not human attention.** Only a verified human-facing
  source may set `requiresUserInput`, so a hook alone never makes a Codex approval alert. An answer
  or quick thanks is never inferred from an unverified request, on replay either.
- **A Codex approval seen in the sidebar is display-only.** It needs its own yes
  (`AppSettings.codexApprovalAlerts`) and Accessibility. Boop reads chat names and badges there,
  never the chat, and never clicks. It makes no transcript entry, no answer and no XP, and it
  never goes to a decision model or the writer. A native question or a verified request wins over
  it (`CodexApproval`).
- **Codex Desktop recovery is local and display-only** ([Doing](behaviour.md#doing)). History reads stay off
  the runtime queue.
- **One owner each.** Only `Voice` knows what Boop can say. Only `MemoryStore` touches memory files.
  Only LinkKit knows Bluetooth or USB.
- **The board renders, reports and times.** It decides when a Moment plays, never what Boop does.
- **The world gets `World.State` and nothing else.** A test pins the fields.
- **What ships never depends on `internal/`.** The build fails if it does.
