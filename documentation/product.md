# What to expect from Boop

Boop is a small creature for your desk. It watches your coding agents, tells you when one needs you,
and has feelings about how it goes. How it is made is the other guide: **[How Boop is
built](architecture.md)**.

## <a id="what"></a>What Boop is

You have three Claude Code sessions and a Codex thread running. One of them stopped ten minutes
ago to ask whether it may run a command, and you did not notice, because you were reading
something else. Everyone who works with coding agents knows this moment.

Boop is a small gel creature that sits on your desk and notices for you. When an agent works,
Boop works at its own tiny desk. When an agent needs you, Boop turns amber, knocks on the inside
of the glass, and says which one. When a long job finishes, it celebrates.

| Picture | What it shows |
| --- | --- |
| <img src="../characters/boop/tests/golden-gel/agents/three-agents.png" width="170" alt="Boop at its desk, with three small Boops under it, one for each agent"> | **It shows the work.** The big Boop follows one agent, and every agent has a small Boop below. |
| <img src="../characters/boop/tests/golden-gel/knock/1-knock.png" width="170" alt="Boop knocks on the glass under an amber line that says Ship the… needs your OK"> | **It tells you who needs you.** An amber line, a knock, and the thread's name. |
| <img src="../characters/boop/tests/golden-gel/behind-a-finish/low-sign.png" width="170" alt="A smug Boop holds a green sign: Ship it, +5 XP, that was fast"> | **It celebrates a finish.** With an opinion about how it went. |
| <img src="../characters/boop/tests/golden-gel/pick-me-up/arms-up.png" width="170" alt="Boop holds up both arms, asking to be picked up"> | **It is a pet.** It has moods, asks for a little attention, and remembers you. |

It is also a character. It gets proud, cross and lonely. It sulks if you poke it too much and
comes round if you say sorry. That half is as important as the first one: a status light would do
the first job, but nobody grows fond of a status light, and you stop looking at things you are
not fond of.

> **Boop only watches.** It never approves, denies or blocks anything an agent does. If Boop is
> closed or broken, your agents run exactly as before.

### <a id="parts"></a>What it is made of

![Agents report to the Mac app, which decides everything and tells the body what to show; the body sends your touch back. Your own Claude Code or Codex is the AI that writes its words and keeps its memory. The world is optional.](media/diagrams/parts.svg)

Boop is a **Mac app** that thinks, a **body** that performs, and an **AI** that gives it its words and its
memory.

The AI is the Claude Code or Codex you already have. In **Lively**, the way Boop is meant to be used,
it writes what Boop says, in the personality you pick, and it remembers you from day to day.

The app lives in your menu bar. It hears from your agents, decides what Boop feels and does, and
keeps its memory. The body is a small touchscreen board with a speaker, connected over Bluetooth
or USB. It draws Boop, plays its voice and answers your finger. With no board, the Mac is
its body: a menu-bar face, small Boops at the side of your screen, a window, and its voice from
the Mac's speakers. Boop watches the agents that run on this Mac. It can't see a session that runs
in the cloud.

**Boop speaks from the body you selected**, and from one place at a time. With a board selected,
only the board speaks. If that board drops off, Boop is quiet until it's back, and the app says so.
Choose **Disconnect**, and Boop moves to this Mac and speaks there. With no board, the Mac speaks
from the start. A board lying on its face keeps quiet, and so does the Mac.

**While an agent works, Boop now and then says a short recorded line about it**, such as "Running
tests" or "On it!". It does this on every body. In Lively with a voice key, the writer says these
lines instead.

**Who** Boop is sits apart from both, in a folder called the **character pack**: its looks, its
voice, its lines and its personality. The app and the board could run a different creature. Today
there is one, the blue gel slime.

### <a id="day"></a>A day with Boop

The quickest way to understand Boop is to follow it through a day. These pictures are what the
board really draws.

| Picture | What it shows |
| --- | --- |
| <img src="../characters/boop/tests/golden-gel/moods/happy.png" width="170" alt="A happy Boop"> | **9:02. You unlock the Mac.** Boop wakes, stretches and says hello. If it dreamed last night, it may tell you the dream. |
| <img src="../characters/boop/tests/golden-gel/chat/leaning-in.png" width="170" alt="Boop leans toward the Mac, thinking"> | **9:05. You ask Claude a question.** Boop leans toward the Mac and thinks along. No desk yet: this is only a chat. |
| <img src="../characters/boop/tests/golden-gel/chat-to-work/at-work.png" width="170" alt="Boop types at its desk; the top line says editing Nav.tsx +12"> | **9:06. Claude starts to edit.** Now it is work. The desk comes out and Boop types. |
| <img src="../characters/boop/tests/golden-gel/monitor/tests-failed.png" width="170" alt="Boop winces beside a red monitor; the top line says tests failed"> | **9:14. The tests fail.** Boop flinches and its monitor turns red. It is annoyed with the test, never with you. |
| <img src="../characters/boop/tests/golden-gel/fix/flat-on-the-glass.png" width="170" alt="Boop flops flat against the glass with a sign: tests fixed, +5 XP"> | **9:19. They pass.** It flops against the glass in relief. "Phew... Fixed." |
| <img src="../characters/boop/tests/golden-gel/knock/4-forehead-on-the-glass.png" width="170" alt="Boop presses its forehead and both palms to the glass"> | **9:31. An agent needs a yes or no.** You missed the knock, so Boop is now pressed to the glass. Press its button and that thread opens on the Mac. |
| <img src="../characters/boop/tests/golden-gel/invite-answered/palm-label.png" width="170" alt="Boop holds up a palm with the word tap"> | **9:48. A long turn finishes.** A big hop, "Nailed it", and a palm held up. Tap it for a high five. |
| <img src="../characters/boop/tests/golden-gel/with-you/music-jam-up.png" width="170" alt="Boop sways with its eyes shut and a music note"> | **11:30. You put music on.** Boop jams along. It knows that sound plays, never what. |
| <img src="../characters/boop/tests/golden-gel/moods/angry.png" width="170" alt="A cross Boop"> | **14:10. You poke it once too often.** Now it is cross. A stroke helps. "Sorry" helps more. |
| <img src="../characters/boop/tests/golden-gel/v1/ring-closed.png" width="170" alt="A gold rim and a sign: 100 XP today, day 12"> | **16:40. Today's ring is full.** 100 XP makes a good day, and this is the twelfth good day in a row. |
| <img src="../characters/boop/tests/golden-gel/layers/asleep-night.png" width="170" alt="Boop asleep"> | **23:00. You lock the Mac.** A wave, "good night", and it sleeps. While it sleeps, it dreams, and that is how it remembers you. |

### <a id="vision"></a>What we hold on to

Boop should be **a coworker and a pet, about equally**. The pet must never hide the work, and the
work must never turn the pet into a dashboard. Most design arguments end there. A few more
principles settle the rest:

- **Lively from the first minute.** You need no key and no new account. Boop's own words are
  written by the Claude Code or Codex you already have. Setup picks that if you have one. It uses
  a little of your plan, for the words and once a night to tidy Boop's memory. Pick Standard
  in setup and Boop uses none.
- **Calm.** If you can ignore a thing and lose nothing, it does not glow, rise or make a sound.
  Boop never nags and never scolds.
- **Nothing to study.** Setup is six steps with everything on, so you can press Next all the way.
  After that the screen says what to do.
- **Private by design.** Boop never sends your code, your files or the commands that run. [What
  does leave your Mac](#privacy) is a short list.
- **Everything on the buddy.** No phone app, and no notifications in the corner of your screen.
- **For people who buy one ready-made.** After setup, nothing may need a terminal.

### <a id="read"></a>How to read this guide

This guide is Boop seen from the outside, and it needs no technical knowledge. **[How Boop
behaves](#behaviour)** is its character: what it does, feels and says, and why. **[What you
see](#ui)** goes through the screens. **[What Boop notices](#signals)** lists all that it reacts to,
and **[What leaves your Mac](#privacy)** is the short list of what goes elsewhere.

How it is made, and why it is made that way, is the other guide: **[How Boop is
built](architecture.md)**.

Each part tells the story first. Full lists are folded away under headings like the one below, so
you can skip them and come back when you need one.

<details>
<summary>The fifteen words that matter most</summary>

| Word | Means |
| --- | --- |
| Agent | Claude Code or Codex |
| Session, thread | One conversation with an agent |
| Turn | From your prompt to the end of the agent's answer |
| Finish | How a turn ended: done, failed, stopped |
| Front agent | The one agent Boop is following now |
| Needs you | An agent waits for your approval, your answer, or your look at a plan |
| Doing | What Boop is busy with |
| Mood | How Boop has felt for the last while |
| Moment | A few seconds of reaction to one event |
| Invite | Boop asks for a touch, such as a high five |
| Signal | One small fact about your day, such as "it started raining" |
| Noticing | A signal that Boop decides to remark on |
| Soul | One of seven personalities |
| Standard, Lively | Boop's two settings for words: recorded ones, or its own, written by your Claude Code or Codex |
| Board | Boop's physical body |

Every other word we use is in [words.md](words.md).

</details>

## <a id="behaviour"></a>How Boop behaves

### <a id="model"></a>Three layers: Doing, Mood, Moment

Look at Boop at any time and you see three things at once. What it is **doing**, how it **feels**,
and what **just happened**. We call them Doing, Mood and Moment, and they are the one idea to
keep from this guide.

![An afternoon as three lanes. Doing changes from chat to work to resting. Mood goes from calm to cross when the tests fail twice, back to calm when they pass, and then to happy. Moments are short beats on top.](media/diagrams/layers.svg)

**Doing** follows the facts: when an agent edits a file, Boop types, and when nobody works, it
rests. **Mood** follows the story, so when the tests keep failing Boop gets cross and stays cross
for a while. A **Moment** is one beat on top, a few seconds long: a flinch, a hop, a word, a
held-up sign.

The layers move at different speeds, and that is what makes Boop feel alive. A cross Boop can
still smile for a second when something goes right, and be cross again right after.

Boop also says things in three ways. Its **voice** is what you hear. A **sign** is a few words it
holds up. A **caption** in small grey letters gives the reason in plain words, such as "you
stroked Boop", so you never have to guess why it did something.

### <a id="speeds"></a>Three speeds: the reflex, the thought, the words

Boop does not do everything at once. It reacts at three speeds, and a slow one never holds up a
fast one.

| Speed | What you see | Who does it |
| --- | --- | --- |
| **At once**, under a tenth of a second | It answers your touch. It blinks and breathes | The body itself |
| **In a moment**, a fraction of a second | The amber for an agent that needs you. The hop, the face, the new mood | Plain rules on your Mac |
| **Later**, a few seconds or more | A sentence of its own, in Lively. A memory, overnight | Your own Claude Code or Codex |

This is why a poke feels the same with a slow Mac, a bad network, or no Mac at all.

A reaction to an event is always one Moment, in two parts. The **reflex** is what the event itself
earns: the hop, its size, the XP. The **thought** is what Boop adds: the face, a sign, an invite,
the words. In Lively the words join last, when they are written.

> **Example.** A long turn ends. Boop leaps at once, with the gold and a proud face, and holds up a
> palm. A few seconds later, once the leap is over, it says its sentence.

If the thought is late or fails, the reflex plays without it. So a finish is never lost, and Boop
does not react twice to the same thing.

### <a id="doing"></a>While an agent works

Every turn starts as a **chat**. Boop leans toward the Mac and thinks along with the agent. If the
answer takes a while, it wonders, then drums its fingers, then sinks into a bored puddle. When
the answer comes, it nods.

If the agent starts to *do* something, the turn becomes **work**. It edits a file, runs a real
command or starts a subagent, and Boop's desk comes out. We made this distinction because the
two deserve different reactions. A quick question should get a nod. An hour of refactoring should
get a party.

| Picture | What it shows |
| --- | --- |
| <img src="../characters/boop/tests/golden-gel/chat/wondering.png" width="170" alt="Boop looks up and wonders, with no desk"> | **Chat.** No desk. It thinks along. |
| <img src="../characters/boop/tests/golden-gel/activities/typing-2400.png" width="170" alt="Boop types at a small keyboard"> | **Typing.** The agent edits. |
| <img src="../characters/boop/tests/golden-gel/activities/running-2400.png" width="170" alt="Boop sits back and watches its monitor"> | **Running.** A command runs, so Boop sits back and watches. |
| <img src="../characters/boop/tests/golden-gel/acts/build-fail.png" width="170" alt="Boop winces at a red monitor; the top line says build failed"> | **A failure.** A red monitor and a wince. |

With no agent at work, Boop rests: it breathes, blinks, looks around, and now and then stretches
or sneezes. After an hour of nothing, from an agent or your hands (ten minutes at night), it dozes
off. If you come back, touch it or speak to it, it wakes.

If the Mac app goes away, Boop shows a small plug and "no Mac". It still answers your hand, and
after five minutes alone it falls asleep.

<details>
<summary>Every state, and exactly when it applies</summary>

| Doing | When |
| --- | --- |
| Resting | No agent works, and you are at the Mac |
| Chat: leaning in | A turn that has only talked or looked so far. Quiet for under 3 seconds |
| Chat: wondering, waiting, bored | Quiet for up to 10 seconds, up to 30, then longer |
| Work: typing | The agent edits, plans, or uses another tool |
| Work: looking | It reads, searches, or browses the web |
| Work: running | It runs a command, tests, a build, or a subagent |
| Work: waiting | The agent's current step has been quiet for 20 seconds |
| Asleep | You are away, the Mac is locked, or nothing has happened for the doze time |
| Listening | You hold Boop's button, or the app's microphone button |
| No Mac | The board has heard nothing from the app for 30 seconds |

- **A turn becomes work** at its first edit, its first command that does more than look, or its
  first subagent. Reads, searches, planning and commands such as `ls` and `grep` stay chat. After
  one minute, any turn that has used a tool counts as work.
- **With several agents** there is still one Doing. If any of them works, Boop works.
- **Tests, builds and pushes** get more: the monitor and the top line say what runs, then
  "passed" or "failed", and Boop hops or flinches.
- **Energy** is a separate, quiet dial: bright in the first hour of your day, tired at night or
  after long work with no rest. It shows only in the eyelids and the tempo.

</details>

### <a id="needs-you"></a>When an agent needs you

This is the one job that must never fail, so it is the simplest. An agent asks for your approval,
asks a question or shows a plan. At once the top line turns **amber** and says what kind of
answer it wants: "needs your OK", "has a question", "has a plan". Amber means this and nothing
else, anywhere in Boop.

Then Boop tries to get your attention the way a polite colleague would. It looks at you,
even when it was crying or resting its eyes. It knocks, waits, and comes a little closer.

![An approval that nobody answers: two knocks at once, a call at 2 seconds, a climb at 20, a second call at about 28 and a third about a minute later. Then it waits in silence.](media/diagrams/approval-times.svg)

After three rounds it stops making noise and simply stays amber. A question is gentler: a tilted
head, one soft tap and a short call.

Press the button on the board, tap the request, or click it on the Mac, and that agent's thread
opens. You answer *there*, in Claude or Codex. If you are quick, Boop says thanks. If you want
the request off the screen, hold a finger still on it for a second. Boop nods, with a small
"ok. later", as it does when you say "not now". That means "later", not "no":
the agent still waits, in a dim amber, and is in front again once nothing works. The request comes
back by itself one time, with one ring: when you return to the Mac after ten minutes or more, or
after half an hour. Hold it off again and it only waits.

A request that comes while Boop is hushed shows in amber and makes no sound. It rings once when the
hush ends.

Being away changes nothing: a request still rings when the Mac is locked, so you can hear it from
the kitchen. It is silent only if you hushed Boop, turned it down to zero, laid it on its face, or
are on a video call or speaking. Even then the request is on the screen, and after a call it rings.
If you come back to the Mac and one still waits, it rings once more.

There is one gap today, and it is Codex. Its questions always show. Its *approvals* show only for
the Codex app, only after you turn on a setting, and we have not yet seen it catch a real one.

<details>
<summary>The exact timing, and how Codex differs</summary>

| Kind | First | Second round | Third and last |
| --- | --- | --- | --- |
| Approval | Two knocks and a ding, and it calls out at about 2 seconds. It climbs at 20 seconds | After 26 to 30 seconds | 50 to 65 seconds later |
| Question | A head tilt and one soft tap, then it calls out | After 45 to 60 seconds | 70 to 90 seconds later |
| Plan | A finger to its chin, then it calls out | After 55 to 70 seconds | 90 to 110 seconds later |

- **With several requests,** the oldest is in front and the others wait first in the row. Only
  the front one makes a sound.
- **On a call, or while you speak,** the rounds stop. They go on 5 seconds after it is over.
- **Back after 10 minutes or more** with no hand on the Mac, you get one more round.
- **If you open the thread, or say "not now",** the next ring waits two and a half minutes, once.
- **A quick answer,** under a minute, earns a warm thank-you. For the next ten minutes a quick
  answer gets the nod alone. A later one may get a small nod. An answer in under a second and a
  half came from a rule on the Mac, not from you, and gets nothing.
- **A finish is not lost behind a request.** It plays when the request is over, if it is less than
  ten minutes old. Of several, one plays: a failure before a win, then the newest.
- **Your hello is not lost either.** Back after an hour to a request, you get it with your answer.
- **Time an agent waits on you is not work.** It doesn't make a turn longer, or its finish bigger.
- **Codex approvals need a switch.** Codex tells Boop about a permission *before* it has decided
  whether a person is needed, so Boop can't trust that event. Its questions show at once. For
  approvals in the Codex app, turn on **Settings → Agents → Codex approvals** and allow
  Accessibility. Boop then looks for "Needs approval" beside a chat's name in Codex's sidebar. It
  never reads the chat. Approvals of Codex in a terminal are not shown.

</details>

### <a id="moments"></a>When something happens

A **Moment** is Boop's reaction to one event: a face, a move, and sometimes a sound, a word or a
sign. Moments play one at a time and whole. Only your own hand or voice, or an agent that needs
you, may cut in. A line about what just happened doesn't cut in, but it doesn't dawdle either:
once a reaction has made its move and only holds its face, the line starts. A finish, a greeting
and a level still play to their end first.

#### <a id="cheers"></a>How a turn ends

The bigger the job, the bigger the reaction. A twenty-second edit gets a small hop and a
"Tidy". A half-hour turn that broke the build twice on the way gets a leap, a flood of gold and a
smug "Done, the hard way".

| Picture | What it shows |
| --- | --- |
| <img src="../characters/boop/tests/golden-gel/xp/finish.png" width="170" alt="Boop over a sign with a green tick: Api, +5 XP"> | **A small win.** A hop, the thread's name and what it earned. |
| <img src="../characters/boop/tests/golden-gel/finish/confetti.png" width="170" alt="Boop at its desk with confetti and a trophy"> | **A good one.** Confetti. |
| <img src="../characters/boop/tests/golden-gel/body/gold.png" width="170" alt="Boop with a trophy on its head and gold rays behind it"> | **A big one.** Gold and a trophy. |
| <img src="../characters/boop/tests/golden-gel/meme-scream-faint/silent_scream-move.png" width="170" alt="Boop in a silent scream, hands on its cheeks"> | **The third failure in a row.** The silent scream. |

Failures work the same way: a flinch, a red monitor, a sign in a clay red. Boop is upset on your
side, and never blames you. A chat gets only a nod, and if it ended with a question you have
not answered, one soft tap a minute later.

Boop judges a turn by what it did first, and by what the agent says of it second. A red check
that nobody fixed is a failure. "I couldn't fix this" is only words, so it gets a tilt of the head
and no sulk. And "I fixed the layout, but the login test still fails" gets no cheer.

An agent that is cut off has not failed. A usage limit, a busy server or a lost connection gets a
small sorry face and a sign that says which ("Claude hit its limit"). Boop's mood stays as it was.

After a Moment that matters, Boop may ask for something. It holds up a palm for a high five,
leans in its cheek, or turns its back until you stroke it. We call this an **invite**. Most are
light offers that last three seconds and cost nothing to ignore. Only about two a day are real
asks that wait for you. Boop never asks while you are in the middle of work, on a call or away.

<details>
<summary>How Boop knows how a turn went</summary>

Boop reads the agent's last message with patterns, so now and then it reads one wrong. That is why
words alone never make a big sad moment or change its mood.

| The turn | Boop |
| --- | --- |
| Ended on an error, or its last check was red and the agent did nothing more about it | A failure. Boop is upset |
| The agent says it's done, but the check was red before, or stays red on purpose | A tilt of the head |
| "I couldn't fix this", and nothing else shows a failure | A tilt, and "stopped there" |
| "I fixed the layout, but the login test still fails" | A tilt, and "not all done yet" |
| The push was rejected, or it went out and the agent says the server didn't start | A tilt, and no cheer |
| It ends with a question for you | A tilt. If it also says what it did, it is still work done |
| All checks pass, and "I left the docs for later" | A win, a small one |
| A chat, or a turn that only looked: "No, that doesn't work offline" | A nod. There was nothing to finish |

The story of a bug ("the login was still broken because...") is not giving up. When Boop isn't
sure, it takes a plain finish.

</details>

<details>
<summary>How big a finish is</summary>

The first row that fits wins. The sizes are lines in the character's own file,
[`manners.md`](../characters/boop/steering/manners.md), so they can change with no code.

| The turn | Size |
| --- | --- |
| A chat or a stopped turn | Small |
| One that says it couldn't, or that part of it isn't working, or that it can't tell, or that it's done over a red check, or whose push failed | Small, with no cheer, and "stopped there", "not all done yet" or "the push didn't go". After 5 minutes of work, Lively says what is left. With checks that pass, a small win that says "most of it", with no win word aloud and no high five |
| A win with a red check that never ran again | Small |
| A win while Boop is sad or cross | Small, and grudging |
| A win after a prompt of yours that sounded fed up | Small. Medium for a hard-won one of 5 minutes or more |
| It ended by asking you | Medium if it is a win of 5 minutes or more, else small. The soft tap for the question comes after |
| A win of 15 minutes or more, or a hard-won one of 5 or more | Big: the gold. Medium once the day has had three |
| A win just after a fix or a push that Boop already cheered | Small |
| It failed | Big from 1 minute on, else medium |
| A win of 5 minutes or more, or a hard-won one of 1 or more | Medium: confetti |
| Anything else | Small, however many came in a row |

"Hard-won" means that checks failed twice or more on the way.

</details>

<details>
<summary>The six invites</summary>

| Boop | You | It pays off with |
| --- | --- | --- |
| Holds a palm to the glass | Tap it | A high five |
| Leans its cheek in | Stroke it | A purr |
| Turns its back, and peeks | Stroke it | A sigh, and it comes round |
| Turns its back, and means it | Stroke it twice | It shrugs off the first |
| Presses its nose to the glass | Tap it | A giggle |
| Holds both arms up | Pick it up | A wiggle |

Each earns 3 XP. Boop's mood decides which: a happy Boop wants a high five, a lonely one wants to
be picked up, and a cross one turns its back. They are at least twenty minutes apart, and high
fives stop at two a day. If you miss
a real ask, Boop shrugs, and still accepts a late answer for two minutes, or until your next prompt.
Where it asks for a stroke, a tap is a pat and counts.

</details>

<details>
<summary>Coming, going, and the other events</summary>

| Event | Boop |
| --- | --- |
| You unlock the Mac or come back | A small greeting after minutes, a real hello after an hour, a big one after a day. On the day's first, or after two hours or more, it may ask to be close. The day's first hello is never lost, even if an agent needs you at that moment |
| You lock the Mac | A small silent wave. A real goodbye in the evening, after three hours or more at the Mac, or when you stop for the day about now, and not twice in an hour. At night, one "good night", and it sleeps; if you are back and gone again soon, a small wave |
| A check fails | Annoyed. The second in a row gets a deadpan stare, the third a silent scream. From the fourth on, a small face, and a word only after ten quiet minutes |
| A check passes after it failed | The flop against the glass, and "Phew... Fixed". In tests-first work only the turn's first one, and one that failed twice or more. The others get a small glad face |
| A push goes through | A cheer with a "shipped" sign, and 10 XP. "Shipped! Woo!" at most once in half an hour. The turn that ends right after says nothing more |
| A push fails | Annoyed. The turn that ends after it gets no cheer, unless a later push went out |
| An agent runs low on its usage limit | The Mac says "Claude has 8% left" and when it is back, once beside the sidebar, and in the window until then. Boop remarks on it. Ask "how much Claude is left?" and it answers |
| An agent runs into its usage limit | A small sorry face, "Claude hit its limit", and no upset. The Mac says "Hit its limit", and later that the agent is back |
| An agent is cut off by its own servers or your connection | The same small face, and a sign that says what happened: "Claude lost the line" |
| An agent stops because it can't use its account: you are signed out, most often | A curious look, "Claude can't get in", and no upset. The Mac asks once, however many stopped. Claude Code only: Codex does not say why a turn failed |
| You answer an agent quickly | "Quick! Thanks", then only a nod for ten minutes |
| Another person's Boop sends a wave | A warm face, and who it was from |
| A holiday | A sign at your first hello, unless Boop is in a low mood |

</details>

### <a id="agents"></a>Several agents at once

Boop is one creature, so it follows one agent at a time: the **front agent**. That one is on the
stage, and the line at the top names it. All the others stand in a **row** along the bottom as
small Boops with names, like tabs.

You can pick who is in front with a tap or a swipe on the board, or a click on the Mac.
Otherwise Boop chooses, and it only switches for a reason you would agree with. An agent that needs you comes first, then a result that is on
show, then your own pick, then whoever you spoke to last.

| Picture | What it shows |
| --- | --- |
| <img src="../characters/boop/tests/golden-gel/agents/three-agents.png" width="170" alt="A big Boop with a row of three named small Boops"> | **The front agent and the row.** |
| <img src="../characters/boop/tests/golden-gel/one-ui/twenty-agents.png" width="170" alt="In the row, Shipping is amber with a dot"> | **Another agent asks.** It turns amber in the row, with a dot, and keeps its place. |
| <img src="../characters/boop/tests/golden-gel/drawer/open.png" width="170" alt="A list of four Boops with what each does"> | **The list.** Pull up from the row to see everyone. |

When an agent in the row finishes, its name turns green, or clay if it failed, until you look at
it or two minutes pass. If you are away, it waits for you. The agent takes the whole stage only
when it matters: a turn of ten minutes or more, a hard win, a third failure in a row.

If its turn ends with a question for you, Boop tilts its head and holds up the name. A minute
later it taps the glass once, with the name again, and the board's button opens that thread first.
A plain chat reply shows in the row alone.

Every Boop is the colour you picked. The **light on the ground** under it says whose it is. Each
agent keeps its light colour everywhere, on the board and on the Mac.

<details>
<summary>Who is in front, exactly</summary>

1. The oldest agent that needs you. If you pick another agent after it asked, your pick holds for
   8 seconds.
2. An agent whose result is on show.
3. Your pick, while it works or holds a card, or for a minute.
4. The front agent that just finished, for about 10 seconds.
5. An agent whose card Boop holds.
6. The working agent you prompted last, then the one that finished last.

</details>

### <a id="cards"></a>When an agent has something to show

Boop can see *that* an agent works. It can't see what the work means. So agents can hand it more,
through a small tool: "fixing the overflow, step 2 of 5", a result, a note about you, or a small
**show**.

A show is the best of these. The agent picks one of six scenes and fills in the words, and Boop
acts it out. The agent says "the cloud bill is halved, $42 to $18", and Boop rides the falling
column down.

| Picture | What it shows |
| --- | --- |
| <img src="../characters/boop/tests/golden-gel/scene-it_moved-column/1-4.png" width="170" alt="Boop sits on a column that dropped from 42 to 18 dollars"> | **It moved.** A number changed. |
| <img src="../characters/boop/tests/golden-gel/scene-your_pick-signs/1-4.png" width="170" alt="Boop between two signs, quick and tidy"> | **Your pick.** A choice for you. |
| <img src="../characters/boop/tests/golden-gel/scene-stuck-unplugged/1-4.png" width="170" alt="A sad Boop with its plug fallen out"> | **Stuck.** Only you can clear it. |
| <img src="../characters/boop/tests/golden-gel/pictures/plan.png" width="170" alt="Boop holds a plan: step 3 of 5, 4 minutes left"> | **A live picture.** The plan so far. Boop makes this one by itself. |

The other three scenes are **ready** (something to open), **found it** (the cause of a problem)
and **one gap** (all done but one thing). A show comes up after the finish and stays for 15
seconds. Boop keeps its own judgement: an agent may offer it a line to say, and Boop may refuse.

<details>
<summary>The six scenes, and the pictures Boop makes itself</summary>

| Scene | For | Example |
| --- | --- | --- |
| Stuck | Only you can clear it | "The site signed me out" |
| Your pick | A choice | "Two ways to fix the menu": quick, or tidy |
| One gap | Done, but for one thing | "Phone view not checked" |
| It moved | A number changed | "The cloud bill is halved", $42 to $18 |
| Ready | Something to open | "Your sales page is ready" |
| Found it | The cause | "One old photo slows it" |

| Boop's own picture | When | Goes after |
| --- | --- | --- |
| The plan | The agent keeps a to-do list | 2 minutes with no change |
| The changes | 10 lines or 2 files changed | 30 seconds with no change |
| The subagents | Two or more are out | They are back |

</details>

### <a id="mood"></a>How Boop feels

Boop has seven moods: calm, happy, focused, proud, cross, sad and lonely. Each starts for a
reason you could name. A long job is done: happy. You called it stupid: sad. Nobody has touched it
for a couple of weeks: lonely.

Good moods fade in half an hour or less. **Low moods have three levels. They wear off slowly, and
making up is much faster.** Cross, for example, goes from annoyed to grumpy to angry. Poke Boop
four times in a row and it is properly angry (when it [only plays](#you) at the third, it takes
six). A stroke takes it down one level. "Sorry" takes it down two. If that was not enough, it
tells you: "You'll need more. Try saying sorry." And when it is enough, it does not jump back to
happy. It is calm, and a little dignified about it.

![Four pokes in a row make Boop angry. One stroke brings it down a level, to grumpy. Sorry brings it down two, to calm.](media/diagrams/making-up.svg)

A low mood colours everything else. A win while Boop is cross gets a grudging nod, and no
confetti.

<details>
<summary>The seven moods: what starts, soothes and ends each</summary>

| Mood | Starts when | Ends or eases when |
| --- | --- | --- |
| **Calm** | Nothing much happens. The resting mood | |
| **Happy** | A long turn is done, a check passes or a push goes out after it failed, you are kind, you come back | After 30 minutes, to calm |
| **Focused** | You sound frustrated, or a check fails while it is already a bit cross: it digs in | 3 minutes after the last agent stops |
| **Proud** | While Boop is not cross: a check passes after it failed twice or more. Or another long win while happy | After 15 minutes, to happy |
| **Cross**, three levels | A check that fails twice, a failed turn, pokes that keep coming, shaking. Failed checks alone never take it past the second level | One level every 6 minutes. Sorry or a fix takes two levels off. A stroke, kind words, thanks, your good news or any finished turn takes off one |
| **Sad**, three levels | Rude words, sad news, a very long turn that fails, an agent that gives up on a red check | One level every 10 minutes. Sorry takes two levels off. A stroke, kind words, thanks, your good news, a fix or a win of a minute or more takes off one |
| **Lonely**, three levels | Boop no longer feels close to you (see [closeness](#growth)) | As closeness grows. Kind words help at once |

- **A good mood is a cushion.** While Boop is happy, one failed check gets a put-out face, and the
  mood holds. Two quick pokes get one in any mood, and change nothing: the third makes it cross,
  unless it takes it as play.
- **Only what you can see moves it.** News that stays in the row moves no mood: another agent's
  checks and routine finishes. News that takes the stage does.
- **It forgives you only what you did.** After pokes, shakes or rude words it may ask for a sorry
  and says "I forgive you". After a failure it thanks you: "I needed that".
- **Being told to hush hurts nobody.** Boop goes quiet and its mood stays. Only a rude "shut up"
  does.

The rules are one table in the code, `MoodRules`.

</details>

<details>
<summary>All the faces: nineteen ordinary ones and the meme faces</summary>

A Moment can wear a face that differs from the mood.

| When things go well | When they don't | In between |
| --- | --- | --- |
| happy, excited, pleased, proud, amused, affectionate, mischievous | annoyed, grumpy, angry, sad, wounded, lonely, forlorn | calm, focused, curious, determined, surprised |

The **meme faces** are rare, for comic timing, and never come twice in a row:

| Face | Only when |
| --- | --- |
| Deadpan | The second failed check in a row |
| Side eye | An agent's steps keep failing |
| Smug | A fix, a win after failures, or praise for the work. "It knew all along" |
| Silent scream | The third failed check in a row, or a turn that fails after two failed checks |
| Faint | A very long turn fails, or an agent gives up on a red check. Or it plays dead at a run of pokes |

A sixth, the squint, is drawn, but nothing uses it yet.

</details>

### <a id="you"></a>What you can do to it

You touch Boop as you would touch a pet, and it answers at once, because the board handles touch
itself and tells the Mac afterwards.

**Poke** it and it says something friendly: "You rang?", "Hehe". Keep poking and it gets miffed
("Hey!"). At the third quick poke it is **either really cross, or playing**. Playing, it flops,
grins or huffs at you for show ("Oh, the cheek!"), and it is fine again. Really cross, it glares
and grumbles, and it stays cross until you make up. How it felt before the pokes decides.

**Tickle** it and it giggles, however long you keep on. **Stroke** it and it leans in, and a cross
Boop calms down. Rest a finger on its face and it dozes under it. **Pick it up** and it is
delighted, or wary while it is cross or sad. Shake it and it is dizzy, and you have earned what
comes next. Tilt it and the gel sloshes. Turn it **face down** and it goes dark and silent until you
turn it back.

You can also **talk to it**. Hold the button and speak. Boop turns to you and listens, and it
answers with a face, a word and a sign. Say "good morning" or "sorry". Ask "how many agents?" or
"what's Claude doing?", and it looks the answer up. Tell it your bad day and it comforts you. Ask
it to approve something, and it refuses: "that's ur job".

Or **type to it**, on the same page of the window. Boop hears typed words as it hears your voice,
and it needs no microphone for them.

Your speech becomes text on the Mac itself, and Boop keeps no audio.

<details>
<summary>Every gesture</summary>

| You | Boop |
| --- | --- |
| Tap its body | A poke |
| Tap its nose | A boop. A small secret |
| Wiggle a finger on one spot | Tickled: it giggles, and never gets cross |
| Stroke it | Leans in, and calms. Against the grain, it is ruffled: a playful protest |
| Rest a finger for a second | Leans into it, and dozes after 5 seconds |
| Pick it up, put it down | A happy lift, a settle |
| Shake it | Dizzy. If you keep going, cross, or a mock huff. While a request shows, its body wobbles and the request stays |
| Thump the desk | Startled, and no harm done |
| Turn it face down, and back | Do not disturb, then peekaboo |
| Press its button | Opens the next agent on the Mac: whoever needs you, then whoever finished last. Press again for the one after. With nobody waiting, a poke |
| Hold its button | Talk, for up to 30 seconds |
| Tap a request, a finish, a card or the top line | That thread opens on the Mac |
| Hold still on a request | Puts it off. The agent still waits, and asks once more later |
| Swipe across the row | The next agent |
| Pull up from the row, or tap "+N" | The list of all agents |
| Swipe a card down, or tap its × | Puts it away |

Your mouse is a finger too. Tap, stroke or rest it on the Boop in the Mac's window, and Boop
answers there and on its board. It counts once.

Without the Mac, Boop still answers your hand, but it earns nothing and is not remembered.

</details>

<details>
<summary>Cross, or only playing?</summary>

The first row that fits the third quick poke decides. The rows are in
[`manners.md`](../characters/boop/steering/manners.md).

| Before the pokes | Boop |
| --- | --- |
| It already played in the last two hours, and an agent works | Means it |
| It was lonely | Plays |
| It was cross, sad, tired or tense | Means it |
| Three such runs or more in the last four hours | Means it |
| You left it in peace for an hour | Plays |
| It was playful, happy or proud | Plays |
| Anything else | Means it, unless it wanted company |

A fourth poke is always meant: annoyed first, then grumpy, then angry. The same word rests for 8
seconds, and a sound fills in. The day's first touch gets a hello. While a finish shows, a touch
moves only the body.

</details>

<details>
<summary>What Boop understands when you talk</summary>

These are the instant answers. The phrases are in the character's own table,
[`words.md`](../characters/boop/steering/words.md), so they can change with no code. In Lively, the
writer then answers in its own words.

| You say something like | Boop |
| --- | --- |
| "what's claude doing?", "did the tests pass?", "how's the checkout going?" | Looks it up. "claude: 3/7 done", "tests failed", "checkout: done!". One word of a thread's name is enough. Of threads that share it, Boop takes the one with the most of your words |
| "did it work?", "which one was that?", "what did I miss?", "which ones finished?" | The newest result, or two or three by name, from the last hour. What came while you were away counts from your return |
| "is it finished?", "how much longer?" while it works | How far it is: its to-do list, else its minutes. Never an old check's result |
| "who needs me?", "what should I look at?" | Names what waits, both when two do, else what finished last. While something waits, "what does he want?" and "what do I do?" ask the same |
| "yes", "ok", "approve it" while an agent waits | Never answers for you. "that's ur job". With more to it ("ok shh", "ok thanks"), it answers the rest |
| "not now", "in a minute" while an agent waits | "ok. later", with no sound |
| "bye" while an agent waits | "psst, one waits" |
| "shh", "not a word", or only "stop" | A whisper, then quiet for 30 minutes. Your next words to it end that. "Calm down" is no order to be quiet: it only nods |
| "I'm on a call", "not now", "don't bother me" | The same quiet, shown on the sign with no word |
| "are you mad at me?" | Answers truthfully |
| "are you proud of me?", "is it my fault?" | Yes, unless it is cross. Never |
| "sorry", "just kidding" | Forgives you. "it's ok <3" |
| "you're stupid" | Is hurt |
| "shut up" | Is hurt, and goes quiet for 30 minutes |
| "you little weirdo", "lol you're so dumb" | Giggles: a fond tease is fun |
| "my grandma died", "bad day" | Comforts you, and is sad with you. "\*hug\*" |
| "I'm tired", "I'm terrified" | Comforts you, tells you to go slowly, and keeps its own mood |
| "ugh, this bug" | Grumbles along, on your side. "u got this" |
| "hi", "how are you?", "who are you?" | "hi hi!", "good, u?", "i'm boop!" |
| "bye", "good night" | Says bye |
| "thanks", "good job", "love you" | "anytime!", "i know ;)", "love u too" |
| "we did it", "phew", "wish me luck" | Cheers. "you got this!" While it is cross or sad: "ok, nice". It lifts Boop a level, but only a sorry gets "I forgive you" |
| "what do you eat?", "how old are you?" | Its own small answer. "ur bugs. yum", "old as goo" |
| "dance", "roll over" | "make me" |
| Any other question | A shrug. "beats me" |
| Anything else you tell it | A nod. "mm-hm" |
| A word or two that make no sense | "huh?" |

</details>

### <a id="with-you"></a>It keeps you company

Boop also goes along with *you*. When you type, it types, at your speed. When you scroll, it
looks where you scroll. When music plays, it jams with its eyes shut. When you dictate, it leans
in with a hand at its ear, and when your camera is on for a call, it keeps still and silent.

This rides on top of whatever else it does. So Boop may sit at an agent's desk, type at your
speed, and still look cross.

Boop can tell *that* you type or that music plays. It can't tell what.

### <a id="own"></a>What it does on its own

When little is happening, Boop does small things of its own accord. Mostly these are silent
**whims**: a hop, a yawn, a look round the room, a slow melt into a puddle. They come at least
fifteen minutes apart, so it stays alive without going off all the time.

Now and then it holds up something it remembers about you, reminds you of an agent that finished a
while ago, or shows a small thought of its own ("do fish nap?"). These signs come more than an hour
apart and eight a day at most, so a long quiet day has some left for the evening.

Left alone for hours, it keeps itself busy. It tries for you only once in two hours: a peek, a
hopeful look, a small "psst. nothing". A day at the Mac with no agent goes the same way, only
quieter. On a call it brings up nothing, and nothing plays to a locked Mac.

#### <a id="noticings"></a>It notices your day

Sometimes Boop remarks on what goes on around you.

> **Example.** You have worked in your editor for an hour. Boop stretches and holds up "an hour
> straight. break with me?" You take a real break, and when you come back it says "better? welcome
> back". Then it starts to rain: "hear that? rain".

We call these **noticings**. Other remarks come when messages pile up ("they're all writing at
once"), when you go back to a social app for the third time in an hour ("scrolling again, huh"),
or when a game is still running after ten at night.

A creature that comments on everything is a pest, so remarks are few and well apart. Boop stays
silent on a call, while you speak, and while an agent needs you. It only remarks on news. If you
start it in the rain, it will not announce the rain.

It notes only that something social, or a game, is in front. It can't see inside your browser at
all. Every remark is in [the list](#day-in).

#### <a id="alerts"></a>It can tell you of a meeting or mail

Boop also tells you when something in your calendar, reminders or Apple Mail is due. On the board
it gives a hop and holds up a sign: "meeting in 5 min. ready?" or "psst. new mail". It says what
kind of thing it is, and never a title or a sender, because other people can see your desk.

With no board, a small card under the menu-bar icon says it, with its title. Setup turns the three
on and macOS asks you about each. We have not yet tried the board's sign with a real calendar.
[The list](#alerts-in) has every alert.

### <a id="speaks"></a>When it speaks, and whose words

Boop's face reacts to nearly everything. Its *words* are rare, and that is on purpose. Most of
what agents do gets a look and nothing more.

#### <a id="speaking-head"></a>Is this worth words?

Right after a sentence, Boop is **talked out**, and that wears off over the next minutes. Big things
always get through: your own words to it, a very long turn, a fix, a third failure in a row. A
small thing has to wait for a longer silence.

![A moment is silent on a call. If it is of the always kind, it speaks. Otherwise it speaks only when its worth beats how talked out Boop is.](media/diagrams/speaking-head.svg)

#### <a id="whose-words"></a>Its own words, or recorded ones

Boop has two settings for words. **Lively** is the one we want you to use, and setup picks it if you
have Claude Code or Codex. **Standard** is for when you have neither, or want Boop to use none of your
plan. You can switch at any time.

**Lively** is Boop with an AI behind it. It uses the Claude Code or Codex you already have, and that
LLM writes what Boop says: what it thinks of a turn, its jokes, its answers to you. The line is
new each time, in character, and about what just happened. The face and the move come at once from
rules on your Mac, which also hold the mood and say when Boop must keep quiet. The words follow a few
seconds later. If your agent tool doesn't answer, a recording fills in.
When you said something to it, no recording does, as that would pass for an answer: Boop asks your
tool once more, and then shows "lost my train of thought. ask me again?".

![The rules react at once and wake the writer. Its line goes on the sign. You hear a recording that means the same, or a made voice if you added a speech key.](media/diagrams/writer-lines.svg)

In Lively the sign shows the writer's own words, and you hear a recording that means the same. If
none does, you hear a little sound that suits the face, never words that say something else. If
you add an ElevenLabs key, a made voice speaks the exact sentence instead. Lively uses your own
Claude or Codex plan. We have not yet measured how much.

What does it find to say in a quiet moment? What an agent finished and you haven't gone back to, or
a silly thought of its own. When an agent fails again and again, the tease is for the agent, and you
get it easy.

<details>
<summary>What Lively's lines hold to</summary>

- **The sign keeps the point.** A line too long for it is never cut in the middle. The last
  sentences that fit and stand alone stay, as the joke comes last: "dark mode SHIPPED. invoice PDF
  still white-on-white" shows "invoice PDF still white-on-white". If none can stand alone, a
  recording says it with no sign.
- **The recording is true too.** The writer picks it from a few that are true right then. One that
  thanks you, laughs or pities you plays only when your words did, or its face laughs. One you
  just heard rests.
- **The day's first hello is about one thing:** a big day you spoke of, what an agent finished
  while you were away, or the last thing you said or worked on. With none of these, it tells of
  something small it did alone.
- **No two alike.** Each line opens another way than the last few, and jokes about something else.
  That it is quiet is no news.
- **Never late.** A line about something that is over by the time it is written, such as a thread
  you closed or an agent you answered, is dropped.

</details>

**Standard** needs nothing. Boop speaks with recordings, thousands of them, in one consistent
little voice. Each recording carries a label that says what must be true for it to play. So Boop
can't say "the tests pass" when they don't.

<details>
<summary>How soon each kind of moment may speak (Lively)</summary>

| Kind | Which moments | After Boop's last sentence |
| --- | --- | --- |
| Always, you | Your words. A prompt that sounds fed up, or that names Boop. The day's first hello. You, back after days | At once |
| Always, the work | A turn of 10 minutes or more. One of 5 minutes or more that only partly works. A hard win of 5 minutes or more. A third failure in a row. A fix after two failures or more. A push, once in half an hour. An agent that gives up on a red check | At once |
| Cheer | A win that is medium or bigger | About 2 minutes |
| Company | A line about the work while an agent works, only with an ElevenLabs key | 8 to 12 minutes after the last one, none in a turn's first 5 |
| Musing | A quiet moment | About 12 minutes |
| Routine | A small finish, a first or second failure, a fix after one failure, a short break | About 30 minutes |
| Touch | Your hand | 3 seconds after its last sound |
| Never | Tool calls, progress, plain prompts | |

In Standard, simpler rules do the same job: a win, a failure, a fix and your return may get a
recorded word, and a routine one gets a full sentence at most every 30 minutes. A small win
between them gets one word now and then, at most every 10 minutes, and fewer as the day fills up.

</details>

<details>
<summary>Everything that keeps Boop quiet</summary>

| What | Effect |
| --- | --- |
| "Shh", or **Hush** on the Mac | 30 minutes with no voice. It still shows who needs you |
| Volume 0 | No sound. The words still go on the sign |
| Face down | Dark and silent. A request still lights the screen |
| A call, or you dictating | Silent |
| The Mac is locked | Whatever the agents do is shown and not spoken, in Lively too. A request still calls out |
| An agent needs you | Other words wait. Talk to Boop and it still answers, on the sign under the request |
| Another agent's routine finish | A nod, no words. A chat reply, nothing |
| You just had a spoken thank-you | The next answers get the nod, for ten minutes |
| Dozing, or low spirits in a quiet moment | No musings |

</details>

### <a id="souls"></a>Seven personalities

In Lively you also choose *who* Boop is. We call a personality a **soul**. It is the system
prompt for Boop's words, one readable text file: who this Boop is, how it sounds, where it stops, and a dozen worked examples.
Here is the same moment in all seven. A 27-minute turn just finished after two failed builds,
because the search index could not handle dates.

| Soul | Who it is | It says |
| --- | --- | --- |
| **Classic** | Cheeky, fond and a little smug | "search hated DATES? and claude still fixed it. knew it all along" |
| **Softie** | Sweet, quick to forgive, a little shy | "search works again! the index was just scared of dates, poor thing" |
| **Grump** | Huffs at everything, melts when you stroke it | "search works again. fine. don't tell claude i said good job" |
| **Hype Man** | Your loudest fan | "two red builds and claude STILL fixed search?! LET'S GOOO" |
| **Drill Sergeant** | Barks orders, secretly proud of you | "two failed inspections, then claude took the hill. OUTSTANDING" |
| **Smart Mouth** | Blunt, sarcastic, keeps it clean | "defeated by dates, twice. but search works now. told you" |
| **Menace** | Swears like a sailor, loves you though | "the index hated DATES? holy shit. claude fixed it though. HELL yes" |

A soul changes the words. The moods and the rules stay the same, though Softie, Grump and Smart
Mouth also lean a little toward faces of their own. Every soul drops the
act for sad news, and none is ever cruel about who someone is.

In every soul Boop is a pet and not an assistant. Ask it for a cover letter and it says: "me? i'm
a blob of gel. i don't even have hands. ask claude".

Standard is always Classic. To add a soul, add one file to
[`steering/souls/`](../characters/boop/steering/souls/).

### <a id="growth"></a>Growing together

**XP** is the one number people see. Good work earns it, and so does time with Boop. We use it at
three sizes. Today's XP fills a **ring**, which is full at 100. **Days in a row** counts full
rings, and forgives two missed days, so that a weekend breaks nothing. Every 500 XP is a
**level**. A level never drops, and it locks nothing away.

Beside that runs something you never see as a number: **closeness**. It grows when you touch Boop,
talk to it or answer its invites, and it fades slowly when you don't. When it is high, work earns
up to twice the XP. When it is low, Boop is lonely. One visit a day is enough to keep it content.
The Mac says it in words, from "adores you" to "further away than before", with
what it adds to your XP beside it.

<details>
<summary>What earns XP</summary>

| What happens | XP |
| --- | --- |
| A work turn finishes | 5 |
| Tests or a build pass after they failed | 5 |
| A push goes through | 10 |
| Time with Boop: a kind touch, an answered invite, your words | 3 each, at most 30 a day |

Closeness multiplies the first three by up to two. A day counts up to 1,000 XP and starts at 5 in
the morning.

</details>

**The world** is optional. If you let your Boop join, it appears on a globe with other people's
Boops. You see roughly where each one is, what it is busy with, and how it does in today's list
and the weekly league. You can send one a wave, a heart, a boop or a cheer, and theirs reacts.
Nobody sees your name, your projects or your words.

### <a id="memory-feel"></a>It remembers you

During the day Boop collects small notes. While it sleeps, it **dreams**. This is memory consolidation: it goes through the day
and rewrites its long-term memory, a short page about you, in three parts: *You*, *Your work*, and *You and Boop*. In
the morning it knows you a little better. It tells you a line of the dream at the day's first
hello.

> **Example.** An agent leaves the note "You are shipping the landing page on Friday". That night
> the dream files it under your work. On Thursday, in a quiet moment, Boop may bring it up.

The page is yours. Open **What Boop knows** on the Mac to read every note, pin one, or throw one
away. If you ask Boop to forget everything, the notes about you and your work go.

Your coding agents read it too. When a session starts, Claude or Codex gets a short brief about
Boop, with these notes in it, so they can use what Boop has learned.

Boop also learns your usual: how long your turns run, when you start, when you stop. That is where
remarks like "that was fast" and "you're early" come from.

## <a id="ui"></a>What you see

Boop appears in two places: on its own little screen, and on your Mac. Both follow one idea. **The
black glass belongs to Boop, and anything lit up on it is meant for you.**

### <a id="ui-screen"></a>Boop's own screen

The screen is about the size of a large watch face, held sideways, and you read it from your chair.
So it shows few things, and each has a fixed place and one job.

<img src="design/media/map-base.svg" width="560" alt="The layout: the top line, Boop in the middle, the monitor and keys at its desk, and the row of small Boops along the bottom">

The **top line** says who is in front and what they are doing, in words that make sense to
someone who is not watching the terminal: "running the tests", "editing Nav.tsx +12". **Boop** is
in the middle, big. Its little **monitor** shows the kind of work and turns red for a failure.
The **row** holds everyone else.

Things that matter for a moment borrow space and give it back. A finish holds up a **sign** in
Boop's hands, over the row. A live plan puts its step over Boop's head and its bars under the
desk. A show takes the whole stage. Only one large thing is up at a time.

<details>
<summary>What wins the space, top first</summary>

1. You talking to Boop
2. An agent that needs you
3. A show
4. A finish's sign
5. News from another agent
6. An agent you picked
7. A live picture: a plan, changed files, subagents
8. Plain work

Exact positions, sizes and times are in the [screen guide](design/screen-guide.md), which the firmware is
built against.

</details>

### <a id="mac"></a>On your Mac

The Mac app has no Dock icon and sends no notifications. It shows itself in three places, from
quiet to detailed.

**In the menu bar** there is a tiny flat face. Its eyes are open while Boop is awake and shut
while it sleeps.

**At the side of the screen** there is the **sidebar**: a slim black bar with one small Boop for
each agent, each on its own light, with a short name under it that says which thread it is. Point
at the bar and it opens, with every full name and what each agent is doing. When an agent needs
you, its light and its name turn amber, the others dim, and a bubble says what it wants: "Wants to
run the tests", with **Open** and **Not now**. When one finishes, it says so for a few seconds and
keeps a small green tick until you look. If you prefer less, turn **Sidebar** off in
Settings. The menu-bar face then says the same news in a few words beside it.

| Picture | What it shows |
| --- | --- |
| <img src="media/stack-open.png" width="260" alt="The sidebar opened: Login page, running the tests; Checkout, editing the header; Docs, resting; each beside its Boop"> | **You point at it.** Every full name, and what each is doing. |
| <img src="media/stack-asks.png" width="260" alt="The sidebar at the edge of the screen: a Boop in amber light, with a bubble that says Checkout needs you, wants to run the tests, Open, Not now"> | **An agent needs you.** The others dim until you answer. |
| <img src="media/stack-done.png" width="260" alt="The sidebar with a bubble that says Landing page is done, all 24 tests passed"> | **An agent is done.** It says so, then goes quiet. |

**The window** opens when you click the face. A live Boop sits at the top, in front of its own
colour. Under it is a page with three tabs: Now, your Boop by its name, and World. The whole window
follows the colour you pick for Boop, so a berry one has a berry window. While an agent needs you,
the top turns amber and says who.

| Picture | What it shows |
| --- | --- |
| <img src="media/popover-now.png" width="170" alt="The Now tab: Boop over a list of agents, two of them amber and asking, two at work or resting"> | **Now.** Every agent and what it does, with the ones that need you on top, on solid amber from edge to edge. Each one at work sits at its desk and does that job; the ones that rest share a line. This Boop's owner calls it Mochi. |
| <img src="media/popover-boop.png" width="170" alt="Mochi's own tab: level 7, 102 XP today, a ring for each of the last seven days, its medals and Close to you"> | **Your Boop.** Its level, today's XP, the last seven days, its medals, and how close it feels. |
| <img src="media/popover-world.png" width="170" alt="The World tab: a globe, and a league with each one's own coloured Boop"> | **World.** Other people's Boops in their own colours, today's list and the weekly league. |

The one strong button in the window is **Open**, because the useful thing Boop can do is take you
to the agent.

You can also talk or type to Boop from here, hush it for half an hour, or read what it knows about
you.

| Picture | What it shows |
| --- | --- |
| <img src="media/popover-talk.png" width="170" alt="Talk: Boop listens, a blue sound wave, and the words so far: Is the login page"> | **Talk.** Your words appear as you say them. Or type them: the first letter turns the mic off. |
| <img src="media/popover-knows.png" width="170" alt="What Mochi knows: short notes under You, Your work, You and Mochi, with a pin and a bin beside each"> | **What it knows.** Read every note, pin one, or delete it. |

<details>
<summary>What each small Boop, and each line in the window, can say</summary>

| An agent that | In the window | On the sidebar |
| --- | --- | --- |
| Needs you | "Wants to run the tests", "Has a question", "Has a plan to read", in amber | Amber light, amber name, a bubble |
| Works | Its current step, or "Working for 12 minutes". At its desk, on its own light: running, typing, looking or waiting, as the board shows it | Awake on its own light. Point at the bar for its current step |
| Just finished | What it said: its own words for the result, else the first line of its reply. "Done" with neither | "… is done" and the same words, then a green tick |
| Can't use its account | "Claude can't get in", "Its account needs a look", in amber, on one agent for all of them | As one that needs you |
| Failed or stopped | "Stopped", "You stopped it", "Hit its limit" | A bubble, then the same tick |
| Rests | "Resting for 2 hours". While another works, two or more share a line with only their names; click it for each | Asleep |

An agent low on its limit gets two lines: "Claude has 8% left" over "Back Saturday night", or
"Codex has 25% left" over "Out Saturday at this pace". They show once beside the sidebar, for 8
seconds, and stay under the agents in the window until the limit starts over.

**Who Boop follows.** With two agents or more, the front agent stands on a soft shade of its own
light, in the window and on the sidebar, and the window's header names it: "With Checkout". Click
another agent and Boop follows that one, on the board too. When all of them rest, none is marked.

The sidebar has six places. With more agents than that, five have one and "+N" lists the rest. Who
has a place goes by need: who needs you, who works, who just finished, then who rests. Where it
stands doesn't change: when Billing starts to work under "+2", it takes the place of the agent that
has rested longest, and no other moves. An agent keeps its place for a minute after its turn ends, and
the front agent always has one.
"+N" has a small light while one under it works, and is amber when one needs you. The short name is the agent's own when
it gives one, else a word or two of its thread's name: "Cut Boop's delay before it speaks" is
"Delay". Click a Boop, or its name, to go to its agent. Drag the bar to either side. It goes when
every agent rests and you have seen each finish. In a full-screen app it hides, and one that needs
you peeks in.

</details>

<details>
<summary>What the menu bar can say (with the sidebar off)</summary>

One thing at a time, the first that applies:

1. "Landing page needs you", "has a question", "has a plan", "Claude can't get in", or "3 need you"
2. A sound wave while you talk, then "Thinking"
3. "Landing page is done" or "hit its limit", for 5 seconds; "stopped" stays until you look
4. "Claude has 8% left", once, for 8 seconds
5. The name of the one agent at work, with a dot for each step of its plan

A right-click has Talk, Hush, the choice between sidebar and menu bar, Settings and Quit.

</details>

<details>
<summary>Every setting</summary>

| Setting | What it does | At first |
| --- | --- | --- |
| **Lively** | Boop writes its own words, with the personality you pick. Once on, it moves under **More**, and that row says "Lively is on" | On, if you have Claude Code or Codex |
| **Where Boop lives** | **This Mac**: up in the menu bar, and it speaks from the Mac. **My gadget**: the board on your desk. Only the one you pick speaks | This Mac |
| **My gadget** | Its page, there while Boop lives on it: reconnect, update or unpair the board, and **where Boop sits**, so it can look toward your screen and follow your pointer. Back on this Mac, the board stays paired | |
| **Sidebar** | Your agents at the side of the screen. It is the same wherever Boop lives | On |
| **Agents** | Connect, repair or disconnect Claude Code and Codex. **Codex approvals** | Codex approvals are off |
| **Volume** | 0 to 10, wherever Boop speaks: the board, or the Mac without one. The Mac's own volume counts there too. At 0 Boop is silent, and its sign still shows its words | 6 |
| **Name and colour** | Rename it, once a week (as often as you like in setup). Eight colours: blue, ocean, indigo, berry, forest, slate, graphite, pearl | Mochi, and blue |
| **What Boop knows** | Its notes about you, **Learns at night**, your city for the weather | Learns at night is on |
| **Mail and calendar** | Which calendars, reminders and mail Boop tells you of | All, once macOS lets it |
| **More → In the world** | Join or leave | On after setup |
| **More → Voice key** | Your ElevenLabs key, kept in the Keychain. Lively only | None |
| **More → Open at login** | | On after setup |
| **More → Report a bug** | Makes a file you can read, then opens an email. You send it, or you don't | |
| **More → Uninstall** | Takes the hooks out and quits. Boop's memory stays unless you delete it | |

One more place to live is built and hidden for now: **On screen**, a whole board in a small
window. Debug mode shows it.

</details>

<details>
<summary>Keyboard shortcuts, in the window</summary>

| Keys | Do |
| --- | --- |
| ⌘1, ⌘2, ⌘3 | Now, Boop, World |
| ⌘, | Settings |
| ⇧⌘M | What Boop knows |
| ⌘B | Report a bug, from the main page |
| ⌘[ or Esc | Back |

</details>

### <a id="setup"></a>Meeting Boop for the first time

Setup is six short steps, and everything is already on. You can press Next all the way to the
end. If you don't want something, you turn it off. Things that belong together share one row, with
"Choose" for the parts.

macOS asks its own questions one after the other, when you press Next on step 5. A "no" is fine:
that row says so and offers its place in System Settings, and Next goes on. Nothing goes to the
world before "Let's go!". Then the window shrinks into the menu bar, and the new face there blinks
twice.

| Picture | What it shows |
| --- | --- |
| <img src="media/setup-hello.png" width="260" alt="The first page: Boop in front of deep blue says Hi! I'm Mochi, over a name and eight colours"> | **Step 1.** Hello. |
| <img src="media/setup-manner.png" width="260" alt="Lively and Standard side by side, with a line each one says, and seven personalities under Lively"> | **Step 2.** Lively or Standard. |
| <img src="media/setup-home.png" width="260" alt="Two pictures to pick from: This Mac, with Boop in the menu bar, and My gadget, a board on a desk"> | **Step 3.** Where it lives. |
| <img src="media/setup-sidebar.png" width="260" alt="Meet the sidebar: a picture of it saying Checkout needs you, three lines on what it does, and a switch"> | **Step 4.** The sidebar. |
| <img src="media/setup-helps.png" width="260" alt="Three rows, all on: watch your agents, help with your day, talk with you"> | **Step 5.** What it does. |

<details>
<summary>The six steps</summary>

| Step | What happens | If you change it |
| --- | --- | --- |
| 1. Hi! I'm Mochi. | A name and a colour, both filled in | Type another, or pick another |
| 2. How should I be? | Lively, with the Classic personality. It says it uses a tiny bit of your plan | Another personality, or Standard. With no Claude Code or Codex it is Standard, and says what Lively needs |
| 3. Where should I live? | This Mac | My gadget. Next then looks for the board, and only then asks for Bluetooth. If it finds none, Boop stays on this Mac |
| 4. Meet the sidebar | It plays what the sidebar does: who is working, who needs you, who is done | Turn it off, and the menu bar tells you |
| 5. This is what I do | Watch your agents, help with your day (meetings, reminders, new mail) and talk with you | Turn a row off, or "Choose" to turn off a part |
| 6. Mochi is all set! | What is on, what is off with "Turn on", the world, and opening at login | Turn either off |

</details>

### <a id="ui-ideas"></a>The ideas behind the look

If you add anything to a screen, these are the ideas to hold it against.

- **Size follows who it is for.** Something you can ignore changes in place, quietly. Something
  for you may take space, as much as it deserves.
- **Light means it is for you.** A request glows, and so does a show. The monitor does not. The
  one exception is the soft light on the ground under each Boop, which says whose it is.
- **Each colour has one meaning.** Amber is "needs you". Green, clay red and orange are good,
  bad and not checked. Gold is a celebration. The other lights each belong to one agent.
- **Shape says who is talking.** Round things are Boop's. An agent's own card sits open on the
  black, with its name in the agent's colour. Only the monitor is square.
- **Say each thing once.** The monitor shows the kind of work, the top line shows this step, and
  the plan shows the progress. No two places repeat each other.
- **Energy, no costumes.** A tired Boop has heavy eyelids. It does not need a nightcap.
- **Never a cut.** Every change is a fade, a spring or a short move, because a creature does not
  jump from one pose to another.

A small detail earns its place only if it tells you something you would not know otherwise, it
lives in the place that owns that kind of thing, and you can see it from your chair.

The Mac app adds a few habits of its own:

- **Boop's colour is the window's.** The scene, the page's tint, its ink and its bars all turn
  with the colour you pick (`Tint`). Amber, sage, clay and the medals mean the same on any Boop,
  so they never turn. The sidebar and the menu bar stay black, as the board is.
- **One typeface,** SF Pro Rounded, at every size.
- **Few boxes.** Rows run the full width with a hairline between them, and only an offer or a
  choice has a box. The chosen one of a few words is a soft capsule. A row that needs you is amber
  from edge to edge.
- **Small Boops say something.** One is at its desk only when its agent is at work.
- **Each page has one strong button,** and a page with nothing to say says nothing.

### <a id="ui-words"></a>How it talks to you

Every string is short and warm, and sounds like a friend and not a manual. There are no numbers
that are not needed, no jargon except "XP", and few exclamation marks.

> **Example.** We write "82 today. Fill the ring and you're done for the day." We do not write "A
> full ring is 100. More doesn't count."

The words about work follow one more rule. They are a verb and the thing it is done to, in plain
language, because you should understand them with no terminal in sight.

<details>
<summary>The words for the work, and other languages</summary>

| The agent | Boop says | Never |
| --- | --- | --- |
| Searches | "searching TODO" | "grep" |
| Edits | "editing Core.swift +12" | only a file name |
| Runs tests | "running the tests" | the command line |
| Pushes | "pushing" | the branch or the remote |
| Starts a subagent | "helper at work" | "subagent" |
| Is quiet for a while | "thinking" | an empty line |
| Fails | "tests failed", in clay | an exit code |

A phrase stays for at least a second, so the line never flickers.

Names in Chinese, Japanese and Korean (登录测试, 日本語のバグ, 배송 확인) show everywhere a name can: the top
line, the row, the list and the signs. The [fonts](../firmware/README.md#display-text) are
shared by every build of the screen. Boop's own words and voice are in English.

In code and docs, one idea has one word: [words.md](words.md).

</details>

## <a id="signals"></a>What Boop notices

Boop notices five things. Your **agents** report what they do. Your **hand and voice** reach it
directly. Your **rhythm** at the Mac moves its body. Your **day** gives it something to remark on.
And your own **alerts** tell you of a meeting or mail.

Of your day it takes in kinds and counts, never content. Your agents' reports carry more: your
prompt, the agent's last message, and glimpses such as a file name. [What leaves your
Mac](#privacy) says what becomes of them. How each one is read is in [the architecture
guide](architecture.md#inputs).

### <a id="agents-in"></a>Your coding agents

Boop works with **Claude Code** and **Codex**, in the terminal and in their desktop apps. When you
connect one, it starts to tell Boop what it does. When a session starts, the agent also gets a
short brief: who Boop is, how it feels, and what it remembers about you. If Boop is closed, your
agent works as usual.

Boop sees only agents on this Mac. A session in the cloud is invisible to it.

<details>
<summary>Where Boop can take you</summary>

| It opens | How exactly |
| --- | --- |
| The Claude app: a project thread, a session, a Remote Control session | That very one |
| The Codex app | That very thread |
| tmux | The pane |
| iTerm2 and Terminal | The tab. macOS asks for permission once |
| Any other terminal or editor | The app comes to the front |
| A card's link | A page opens in the browser. A file is shown in Finder, and never run |

</details>

### <a id="rhythm"></a>Your rhythm at the Mac

These move Boop's body as they happen. All are on from the start and need no permission.

<details>
<summary>All nine</summary>

| You | How it is read | Boop |
| --- | --- | --- |
| Type | The time since your last key | Types along |
| Type fast | Keys in most of the last 2 seconds | Types faster |
| Scroll | The time and the direction | Looks that way |
| Read | Still hands, for up to 20 seconds | Reads along |
| Move the pointer | Its position. A board needs to be shown where it sits first | Follows it with its eyes |
| Sit where you sit | The same setting | Turns to the Mac when something needs you |
| Play music | Any app's sound for 45 seconds. macOS 14.2 or later | Jams, and stays awake |
| Dictate | Another app records, with no camera on. macOS 14.2 or later | Leans in, a hand at its ear |
| Take a call | A camera is on for 5 seconds | Still and silent |

A call with no camera looks like dictation to Boop. It is silent in both.

</details>

<details>
<summary>Coming and going</summary>

| Event | When | Boop |
| --- | --- | --- |
| Lock | The screen locks | A small wave. At night, good night |
| Unlock | Within 10 minutes | A small greeting |
| Away | 10 minutes locked or asleep, or 30 minutes untouched | Nothing, and it sleeps |
| Back | Your first key or move after that | A hello. The longer you were gone, the bigger |

</details>

### <a id="day-in"></a>Your day

Boop watches a few things in small ways: the weather, your calendar, how many messages wait, the
kind of app in front, how long you have been at it. When one of them is news, it looks for a line
that fits. If it has none, it stays quiet. So most of your day passes without a word.

The weather needs a city, typed under **What Boop knows** or guessed when you join the world. The
Claude, Codex and ChatGPT apps count as work. A browser is always just a browser to Boop, so a feed
or a film in one is never noticed.

<details>
<summary>Every situation Boop remarks on</summary>

| Situation | For example |
| --- | --- |
| 15 messages today | "busy day? so much mail!" |
| 3 in 10 minutes | "they're all writing at once" |
| No messages by the afternoon | "quiet inbox today. nice" |
| Back at a feed, a film or a game, the third time in an hour | "scrolling again, huh" |
| A film or a game after 22:00 | "one more game? it's late" |
| An hour of focus | "deep in the code today" |
| An hour at the Mac with no break | "an hour straight. break with me?" |
| Two hours | "still going? i'm worried" |
| A meeting of an hour or more is over | "long meeting. you made it" |
| The fourth meeting today | "4 meetings today. wow" |
| A free afternoon | "free afternoon. nice" |
| Rain starts, rain stops | "hear that? rain", "it cleared up out there" |
| Snow starts | "snow! look outside" |
| An agent is low on its limit, or going through it fast | "claude has 8% left. easy now", "codex runs out Saturday at this pace" |
| An agent's limit starts over after it ran out | "claude's back! where were we?" |
| It turns hot, or cold | "hot one today", "it's freezing out. brr" |
| The first time today in a kind of app (small talk) | "ooh, hacker mode", "movie? i'm in" |

**The limits.** Six a day, and three bits of small talk. Twenty minutes apart. Each line once a
day. How long you have been at it, an hour or two, is said once a day, in a line that then rests
five days, and no other remark waits for it. None on a call, while you speak, on a hush, face
down, away, or while an agent needs you. Most remarks wait for a quiet check-in. It comes every 15
to 30 minutes while you are at the Mac. Rain, snow and a limit are looked at sooner. In Lively the
writer makes up the line, the character's own shows when it has none, and Boop's sense of when to
talk sets the pace.

</details>

### <a id="alerts-in"></a>Your alerts

Boop can tell you of your own meetings, reminders and mail. Setup has them
all on and macOS asks you about each. You can change them in **Settings → Mail and calendar**.

On the board an alert is one small Moment: a hop, a sign ("meeting in 5 min. ready?") and a
caption ("a meeting in 5 min"). In Standard it is only shown. In Lively the writer may say a line,
from the same bare facts. A meeting's title, a sender or a subject never reaches the board.

<details>
<summary>The six alerts</summary>

| Alert | When | Reads |
| --- | --- | --- |
| Meeting soon | At its own alarm, or 5 minutes before | Calendar |
| Reminder due | When a timed reminder is due | Reminders |
| Invitation | One waits for your answer | Calendar |
| Cancelled | An event that Boop knew is cancelled | Calendar |
| Morning summary | Once, between 5:00 and noon | Calendar and Reminders |
| New mail | Unread mail in the Inbox, checked every 30 seconds | Apple Mail |

Boop only reads. A request from an agent, a call, your own voice or Boop lying face down holds an
alert back until it is over, if it is still news by then.

With a board, Boop acts the alert out, with a face and a line that never says the title. The hidden
**Boop on your screen** does the same. With no board, an alert is a small card under Boop's icon in the menu bar, with the title and time
and no sound. A click opens what it is about, and an invitation, a cancellation and the morning
summary show there too.

A separate **Windows trial** shows the same six from Outlook
([simulator/windows](../simulator/windows/README.md)). It is not yet checked on a live account.

</details>

### <a id="integrations"></a>Everything it connects to

<details>
<summary>Apps and services</summary>

| Works with | What for | At first |
| --- | --- | --- |
| Claude Code, Codex | Watching them | On after setup |
| Claude Code, Codex | Writing the memory at night | On, if you have one |
| Claude Code, Codex | Writing Boop's words (Lively) | On after setup, if you have one |
| iTerm2, Terminal, tmux | Opening the right tab | When you click |
| Dock badges | Counting messages | On |
| Open-Meteo | The weather | On once Boop has a city: joining the world gives it a guess |
| The world | Other people's Boops | Starts with "Let's go!", at the end of setup |
| ElevenLabs | A made voice, in Lively | Off until you add a key |
| Calendar, Reminders, Apple Mail | Alerts | On after setup, once macOS has asked you |
| Outlook | Alerts on Windows | A trial, on its own |

</details>

<details>
<summary>Every permission macOS may ask about</summary>

| Permission | Asked when | Without it |
| --- | --- | --- |
| Bluetooth | You press Connect for the board | Only USB works for the board |
| Microphone, Speech Recognition | In setup, or when you first talk to Boop | It can't hear you, but you can type to it |
| Automation: Terminal, iTerm2 | You first open a thread there | The app opens, but not the tab |
| Accessibility | You turn on Codex approvals | Boop can't see those approvals |
| Calendars, Reminders, Automation: Mail | In setup, or when you turn them on | No alerts from them |

Boop never asks for notifications, your location, screen recording, input monitoring or the
camera. It checks only *whether* a camera is on.

</details>

## <a id="privacy"></a>What leaves your Mac

Boop has no account and no analytics. It never opens your files. It never sends the commands that
run, their output or your keystrokes. The app names, window titles, senders and subjects it could
see on your Mac go nowhere either. What does leave goes to a few places.

![Inside the Mac: the transcript, memory and rules. On after setup, unless you say no: the brief to your coding agents, the nightly dream, the writer, the world and the weather. Only if you do it yourself: a made voice with your own key, and a bug report you send.](media/diagrams/privacy.svg)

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
| **Your Claude Code or Codex**, for the dream | Once a sleep, or at once after two days without one | The memory, the day's notes, and short lines of what happened: which project, how it ended, what kind of thing each prompt asked for and how it sounded, with a word or two of it, and what you said to Boop | What Boop knows → Learns at night |
| **Your Claude Code or Codex**, for the writer | In Lively, at moments worth words | The short text below | More → Lively |
| **ElevenLabs** | Lively only, with your key | Each spoken line, as text, with the feeling to say it in. A line may name a project | Remove the key, or turn Lively off |
| **The world**: your Boop | Only after you join: "Let's go!" at the end of setup, with its switch left on, or later | `World.State`: its name, colour, level and days in a row, your UTC offset, one word for what it does, and counts of turns, passed tests, ships, lines changed and XP. Also the waves you send, and which Boop's page you open | More → In the world |
| **The world**: the league | While the World tab is open. Never if you left the world, or said no to it in setup | A plain request, with nothing about you but your IP address, as for any website. Once you have joined, it also says which Boop asks. (A Boop set up before setup asked about the world can read the list before you answer) | Say "Not now" on the World tab |
| **Open-Meteo**, for the weather | Once Boop has a city: one you type, or the world's guess after you join | A city you typed, by name, once. Then its position every 15 minutes, or the guess's to about 10 km. The request names only Boop, with no account and no cookie | Clear the city you typed. If the world has guessed one, Boop uses that, and there is no switch for it yet |
| **The people who make Boop** | Only if you email a bug report yourself | The file Boop made and showed you | Don't send it |

Boop also asks your own Claude Code how much of its limit is left: in Lively with Claude Code, or once
you switch on **Warn when Claude runs low** under Settings → Agents. That is a request
Claude Code makes to its own maker, as when you open its usage page. Boop adds nothing to it, and never sees your sign-in.

Boop reads Codex's limit from its logs on your Mac: the percent and the times, nothing else.

</details>

<details>
<summary>What the writer and the dream are sent</summary>

**The writer** works only in Lively. At a moment worth words, Boop sends a text to the agent tool you
picked, on your plan. That provider already has your prompts. The text holds:

- **What happened,** in lines like `claude started turn 1 on "landing".`
- **What the turn was about:** up to 160 characters of your prompt and 300 of the agent's last
  message. At a turn worth words, such as a long one, up to about 2,300 in all, with the agent's own
  steps, result and recap.
- **What you said to Boop,** cut to 300 characters, and the last things you said on your last day
  with it.
- **Plain facts of your day:** that you are on a call, the kind of app in front, how many messages
  came, that a meeting runs, the weather.
- **Boop itself:** its personality, its mood, the notes in `MEMORY.md`, those no dream has read yet,
  and the last days' moods, with any words of yours they quote.

Boop does not keep the text of your prompts. It keeps only its reading (a fix, frustrated, in a
sentence) and a short phrase that shows the tone, such as "still broken".

**The dream** is one LLM call that writes the memory again. It uses the tool Boop thinks with, or in
Standard the first it finds. Claude Code runs its biggest model for it, and Codex the one you set for
your own work. With no agent tool, nothing is asked and your notes stay as they are.

</details>

<details>
<summary>The world, and a bug report</summary>

**The world** tells your Boop apart by a random id and key. It sees no name of yours, no project, no
code and none of your words. Others see your UTC offset as Boop's place and time on the globe. Switch
it off, and the server deletes your Boop as soon as it can be reached. Otherwise it forgets it 30 days
after it last heard from it.

**A bug report** (Settings → More, or ⌘B on the window's main page) is a zip made on your Mac. Boop
shows it in Finder and opens an email for you to attach it to. It holds:

- what you wrote, and how to reach you if you said
- Boop's logs and settings, without your city or your alert choices
- its memory with the older copies, and the numbers it keeps: XP, closeness and your usual
- three days of what Boop saw: project folder names, tool names, short phrases from your prompts, and
  what you said to Boop
- macOS's crash reports for Boop, and your Mac's model, macOS version, language and UTC offset

It holds no key, no password and none of your files.

</details>

<details>
<summary>What stays on your Mac, and how to forget it</summary>

Boop's memory is in `~/Library/Application Support/Boop`. **Forget everything**, on the page What Boop
knows, clears the notes about you and your work, the last days' lines, the day's notes, the older
copies of `MEMORY.md`, and the words, hours and threads kept for each day. These stay:

- the You and Boop notes, with plain counts of your care and your time here
- your usual: how long your turns and breaks are, when you start and stop
- Boop's moods, closeness and XP
- the logs, and any bug report you saved
- the transcript of events, for its two weeks

Forgetting one note takes it out of `MEMORY.md`, but not out of its older copies. [Every file Boop
keeps](architecture.md#memory) is in the architecture guide.

</details>
