# <a id="behaviour"></a>How Boop behaves

## <a id="model"></a>Three layers: Doing, Mood, Moment

Look at Boop at any time and you see three things at once. What it is **doing**, how it **feels**,
and what **just happened**. We call them Doing, Mood and Moment, and they are the one idea to
keep from this page.

![An afternoon as three lanes. Doing changes from chat to work to resting. Mood goes from calm to cross, back to calm, and then to happy. Moments are short beats on top.](media/diagrams/layers.svg)

**Doing** follows the facts: when an agent edits a file, Boop types, and when nobody works, it
rests. **Mood** follows the story, so when the tests fail Boop gets cross and stays cross for a
while. A **Moment** is one beat on top, a few seconds long: a flinch, a hop, a word, a held-up
sign.

The layers move at different speeds, and that is what makes Boop feel alive. A cross Boop can
still smile for a second when something goes right, and be cross again right after.

Boop also says things in three ways. Its **voice** is what you hear. A **sign** is a few words it
holds up. A **caption** in small grey letters gives the reason in plain words, such as "you
stroked Boop", so you never have to guess why it did something.

## <a id="doing"></a>While an agent works

Every turn starts as a **chat**. Boop leans toward the Mac and thinks along with the agent. If the
answer takes a while, it wonders, then drums its fingers, then sinks into a bored puddle. When
the answer comes, it nods.

If the agent starts to *do* something, the turn becomes **work**. It edits a file, runs a real
command or sends out a helper, and Boop's desk comes out. We made this distinction because the
two deserve different reactions. A quick question should get a nod. An hour of refactoring should
get a party.

| Picture | What it shows |
| --- | --- |
| <img src="../characters/boop/tests/golden-gel/chat/wondering.png" width="170" alt="Boop looks up and wonders, with no desk"> | **Chat.** No desk. It thinks along. |
| <img src="../characters/boop/tests/golden-gel/activities/typing-2400.png" width="170" alt="Boop types at a small keyboard"> | **Typing.** The agent edits. |
| <img src="../characters/boop/tests/golden-gel/activities/running-2400.png" width="170" alt="Boop sits back and watches its monitor"> | **Running.** A command runs, so Boop sits back and watches. |
| <img src="../characters/boop/tests/golden-gel/acts/build-fail.png" width="170" alt="Boop winces at a red monitor; the top line says build failed"> | **A failure.** A red monitor and a wince. |

With no agent at work, Boop rests: it breathes, blinks, looks around, and now and then stretches
or sneezes. After an hour of nothing, from an agent or your hands (ten minutes at night), it dozes off. If you come back, touch
it or speak to it, it wakes.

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
| Work: running | It runs a command, tests, a build, or a helper |
| Work: waiting | The agent's current step has been quiet for 20 seconds |
| Asleep | You are away, the Mac is locked, or nothing has happened for the doze time |
| Listening | You hold Boop's button, or the app's microphone button |
| No Mac | The board has heard nothing from the app for 30 seconds |

- **A turn becomes work** at its first edit, its first command that does more than look, or its
  first helper. Reads, searches, planning and commands such as `ls` and `grep` stay chat. After
  one minute, any turn that has used a tool counts as work.
- **With several agents** there is still one Doing. If any of them works, Boop works.
- **Tests, builds and pushes** get more: the monitor and the top line say what runs, then
  "passed" or "failed", and Boop hops or flinches.
- **Energy** is a separate, quiet dial: bright in the first hour of your day, tired at night or
  after long work with no rest. It shows only in the eyelids and the tempo.

</details>

## <a id="needs-you"></a>When an agent needs you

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

## <a id="moments"></a>When something happens

A **Moment** is Boop's reaction to one event: a face, a move, and sometimes a sound, a word or a
sign. Moments play one at a time and whole. Only your own hand or voice, or an agent that needs
you, may cut in. A line about what just happened doesn't cut in, but it doesn't dawdle either: once a
reaction has made its move and only holds its face, the line starts. A finish, a greeting and a
level still play to their end first.

### <a id="cheers"></a>How a turn ends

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

How a turn came out is first what it did, then what the agent says of it at its end. Boop reads
those words with patterns, so now and then it reads them wrong. That is why words alone never make a
big sad moment or change its mood:

- **A failure is a fact.** The turn ended on an error, or its last check was red and the agent did
  nothing more after it but look. Only then is Boop upset. When the agent still says it's done, the
  check was red before, or stays red on purpose: that gets a tilt.
- **"I couldn't fix this"**, with no such fact, gets a tilt of the head, and "stopped there".
- **"I fixed the layout, but the login test still fails"** gets the tilt too, with "not all done yet":
  no cheer and no sulk. So does a turn whose push was rejected.
- **A question is your turn**, whatever else the message says. It gets the tilt. Work that says what
  it did and then offers more is still work done.
- **Proof beats a footnote.** The checks all pass, and the agent adds "I left the docs for later".
  That is a win, a small one. A push proves only the push: "it went out, but the server failed to
  start in production" gets the tilt.
- **A chat has nothing to finish**, nor has a turn that only looked. "No, that doesn't work offline"
  is a good answer, so it gets the nod. "Backfill complete" is a job, so it is a win.

The story of a bug ("the login was still broken because...") is no give-up, and when Boop isn't sure,
it takes a plain finish.

An agent that is cut off has not failed. A usage limit, a busy server or a lost connection gets a
small sorry face and a sign that says which ("Claude hit its limit"). Boop's mood stays as it was.

After a Moment that matters, Boop may ask for something. It holds up a palm for a high five,
leans in its cheek, or turns its back until you stroke it. We call this an **invite**. Most are
light offers that last three seconds and cost nothing to ignore. Only about two a day are real
asks that wait for you. Boop never asks while you are in the middle of work, on a call or away.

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
| An agent runs low on its usage limit | The Mac says "Claude has 8% left" and when it is back, once beside the stack, and in the window until then. Boop remarks on it. Ask "how much Claude is left?" and it answers |
| An agent runs into its usage limit | A small sorry face, "Claude hit its limit", and no upset. The Mac says "Hit its limit", and later that the agent is back |
| An agent is cut off by its own servers or your connection | The same small face, and a sign that says what happened: "Claude lost the line" |
| An agent stops because it can't use its account: you are signed out, most often | A curious look, "Claude can't get in", and no upset. The Mac asks once, however many stopped. Claude Code only: Codex does not say why a turn failed |
| You answer an agent quickly | "Quick! Thanks", then only a nod for ten minutes |
| Another person's Boop sends a wave | A warm face, and who it was from |
| A holiday | A sign at your first hello, unless Boop is in a low mood |

</details>

## <a id="agents"></a>Several agents at once

Boop is one creature, so it follows one agent at a time: the **front agent**. That one is on the
stage, and the line at the top names it. All the others stand in a **row** along the bottom as
small Boops with names, like tabs.

You can pick who is in front with a tap or a swipe. Otherwise Boop chooses, and it only switches
for a reason you would agree with. An agent that needs you comes first, then a result that is on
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

## <a id="cards"></a>When an agent has something to show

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

The exact tools and their limits are in [the catalogue](signals.md#cards-in).

## <a id="mood"></a>How Boop feels

Boop has seven moods: calm, happy, focused, proud, cross, sad and lonely. Each starts for a
reason you could name. A long job is done: happy. You called it stupid: sad. Nobody has touched it
for a couple of weeks: lonely.

Good moods fade in half an hour or less. **Low moods have three levels. They wear off slowly, and
making up is much faster.** Cross, for example, goes from annoyed to grumpy to angry. Poke Boop
four times in a row and it is properly angry (when it [only plays](#you) at the third, it takes six). A stroke takes it down one
level. "Sorry" takes it down two. If that was not enough, it tells you: "You'll need more. Try
saying sorry." And when it is enough, it does not jump back to happy. It is calm, and a little
dignified about it.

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
- **Being told to hush hurts nobody.** Boop goes quiet and its mood stays. Only a rude "shut up" does.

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

## <a id="you"></a>What you can do to it

You touch Boop as you would touch a pet, and it answers at once, because the board handles touch
itself and tells the Mac afterwards.

**Poke** it and it says something friendly, a different thing each time: "You rang?", "Hehe". Keep
poking and it gets miffed ("Hey!"). At the third quick poke it is **either really cross, or playing**.
Playing, it plays dead, grins or huffs at you for show ("Oh, the cheek!"), and it is fine again. Really
cross, it glares and grumbles ("Basta"), and it stays cross until you make up. How it felt before
decides, in `manners.md`: one you left in peace for an hour plays, and so does a playful, happy or
lonely one. A sad, tired or tense one means it, and so does one you poked a lot in the last four
hours. While an agent works it plays once in two hours, so over a workday you get both. A fourth poke
is always meant: annoyed first, then grumpy, then angry. The same word rests for 8 seconds, and a sound fills in. The
day's first touch gets a hello. While a finish shows, a touch moves only the body.

**Tickle** it and it giggles, however long you keep on: a tickle never makes it cross. **Stroke** it
and it leans in, and a cross Boop calms down. Stroke it the wrong way and it bristles, half in play:
that makes nothing up. Rest a finger on its face and it dozes under it. **Pick it up** and it is
delighted, or wary while it is cross or sad.
Shake it and it is dizzy, and you have earned what comes next. Tilt it and the gel sloshes. Turn
it **face down** and it goes dark and silent until you turn it back.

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

## <a id="with-you"></a>It keeps you company

Boop also goes along with *you*. When you type, it types, at your speed. When you scroll, it
looks where you scroll. When music plays, it jams with its eyes shut. When you dictate, it leans
in with a hand at its ear, and when your camera is on for a call, it keeps still and silent.

This rides on top of whatever else it does. So Boop may sit at an agent's desk, type at your
speed, and still look cross.

Boop can tell *that* you type or that music plays. It can't tell what.

## <a id="own"></a>What it does on its own

When little is happening, Boop does small things of its own accord. Mostly these are silent
**whims**: a hop, a yawn, a look round the room, a slow melt into a puddle. They come at least
fifteen minutes apart, so it stays alive without going off all the time. Now and then it holds up
something it remembers about you, or reminds you of an agent that has waited for a while. What it
brings up rests for two weeks. In a quiet stretch it holds up a small thought of its own ("do fish
nap?"), and the ones you just saw wait their turn. Signs like these come well over an
hour apart and eight a day at most, so a long quiet day has some left for the evening. On a call it brings up nothing.

Left alone for hours, it keeps itself busy and tries for you only now and then: a peek, a hopeful
look, a small "psst. nothing" or a lean in for a pet, one of them in two hours at most. A day at the Mac with no agent goes the same way, only quieter.
Nothing plays to a locked Mac.

### <a id="noticings"></a>It notices your day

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
all. Every signal and every remark is in [the catalogue](signals.md#signals).

### <a id="alerts"></a>It can tell you of a meeting or mail

Boop also tells you when something in your calendar, reminders or Apple Mail is due. On the board
it gives a hop and holds up a sign: "meeting in 5 min. ready?" or "psst. new mail". It says what
kind of thing it is, and never a title or a sender, because other people can see your desk.

With no board, a small card under the menu-bar icon says it, with its title. Setup turns the three on
and macOS asks you about each. We have not yet tried the board's sign with a real calendar. [The catalogue](signals.md#alerts-in) has every alert.

## <a id="speaks"></a>When it speaks, and whose words

Boop's face reacts to nearly everything. Its *words* are rare, and that is on purpose. Most of
what agents do gets a look and nothing more.

### <a id="speaking-head"></a>Is this worth words?

Right after a sentence, Boop is **talked out**, and that wears off over the next minutes. Big things
always get through: your own words to it, a very long turn, a fix, a third failure in a row. A
small thing has to wait for a longer silence.

![A moment is silent on a call. If it is of the always kind, it speaks. Otherwise it speaks only when its worth beats how talked out Boop is.](media/diagrams/speaking-head.svg)

### <a id="whose-words"></a>Recorded words, or its own

Boop has two settings for words.

**Standard** is the default. Boop speaks with recordings, thousands of
them, in one consistent little voice. Each recording carries a label that says what must be true
for it to play. So Boop can't say "the tests pass" when they don't.

**Lively** gives Boop words of its own. It borrows the Claude Code or Codex you already have and
asks it for one short line, in character, about what just happened. The rules still decide the
mood, the face and whether Boop may speak at all. The model only writes the line. The face and
the move come at once, and the words follow a few seconds later. If your agent tool doesn't answer,
a recording fills in.

![The rules react at once and wake the writer. Its line is said by the closest recording, or by a made voice if you added a speech key.](media/diagrams/writer-lines.svg)

In Lively the sign shows the writer's own words, in two short rows. With them you hear a recording
that means the same, which the writer picks from a few that are true right then. When none does,
you hear a little sound that suits the face, never words that say something else. A recording thanks
you, laughs or pities you only when your words did, or its face laughs. A recording just
said rests. If you add an ElevenLabs key, it speaks the exact sentence instead. Lively uses your own Claude or
Codex plan. We have not yet measured how much.

A line too long for the sign is never cut in the middle. The sign keeps the last sentences that fit
and stand alone, as the joke comes last. "dark mode SHIPPED. invoice PDF still white-on-white"
shows "invoice PDF still white-on-white". When none can stand alone, a recording says it with no sign.

The day's first hello is about one thing: a big day you spoke of, what an agent finished while you
were away, or the last thing you said or worked on. With none of these, it tells of something small
it did alone.

What it finds to say in a quiet moment is what an agent finished and you haven't gone back to, told
once, or a silly little thought of its own. Each line is told apart from its last few: it opens another
way and jokes about something else. That it is quiet is no news. Left alone for hours it keeps
itself busy, and only now and then asks for you. When an agent fails again and again, the tease is
for the agent, and you get it easy. When you answer an agent, it
thanks or teases *you*, or says nothing. A line about something that is over by the time it is written,
a thread you closed or an agent you answered, is dropped.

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
recorded word, and a routine one gets a full sentence at most every 30 minutes. A small win between them gets one
word now and then, at most every 10 minutes, and fewer as the day fills up.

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

## <a id="souls"></a>Seven personalities

In Lively you also choose *who* Boop is. We call a personality a **soul**, and each is one
readable text file: who this Boop is, how it sounds, where it stops, and a dozen worked examples.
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

## <a id="growth"></a>Growing together

**XP** is the one number people see. Good work earns it, and so does time with Boop. We use it at
three sizes. Today's XP fills a **ring**, which is full at 100. **Days in a row** counts full
rings, and forgives two missed days, so that a weekend breaks nothing. Every 500 XP is a
**level**. A level never drops, and it locks nothing away.

Beside that runs something you never see as a number: **closeness**. It grows when you touch Boop,
talk to it or answer its invites, and it fades slowly when you don't. When it is high, work earns
up to twice the XP. When it is low, Boop is lonely. One visit a day is enough to keep it content.
The Mac says it in words, from "adores you" to "further away than before".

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

## <a id="memory-feel"></a>It remembers you

During the day Boop collects small notes. While it sleeps, it **dreams**: it goes through the day
and rewrites a short page about you, in three parts: *You*, *Your work*, and *You and Boop*. In
the morning it knows you a little better. It tells you a line of the dream at the day's first
hello. If that was cut short, by your next poke too, it tries once more within the hour, ten
minutes later or more, and only while it isn't cross or sad.

> **Example.** An agent leaves the note "You are shipping the landing page on Friday". That night
> the dream files it under your work. On Thursday, in a quiet moment, Boop may bring it up.

The page is yours. Open **What Boop knows** on the Mac to read every note, pin one, or throw one
away. If you ask Boop to forget everything, the notes about you and your work go.

Your coding agents read it too. When a session starts, Claude or Codex gets a short brief about
Boop, with these notes in it, so they can use what Boop has learned.

Boop also learns your usual: how long your turns run, when you start, when you stop. That is where
remarks like "that was fast" and "you're early" come from. It counts wins in a row only at 3,
5, 10 and 25, and says none of the others again for two days.
