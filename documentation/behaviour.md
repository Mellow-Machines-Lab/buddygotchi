# <a id="behaviour"></a>How Boop behaves

## <a id="model"></a>Doing, Mood, Moment

Everything on the board is one of three layers. If you remember one thing from this page,
remember this table.

| Layer | What it is | Lasts | Who decides | Example |
| --- | --- | --- | --- | --- |
| Doing | What Boop is busy with. It follows the facts. | While the facts hold | Plain rules on the Mac, at once | At its desk, typing, because an agent edits |
| Mood | How Boop feels. It shades everything else. | Minutes | The rules | Proud after a hard win, for 15 minutes |
| Moment | A short beat on top when something happens. | Seconds | The board for a touch, the rules for the rest | A hop and "Done" when a turn finishes |

Boop speaks on three channels, and each has one owner:

| Channel | What it is | Example |
| --- | --- | --- |
| Voice | What Boop says aloud: a recorded take (a sound, a word, a short sentence), or in Lively a line made as it speaks. | "Phew... Fixed" |
| Sign | A caption Boop holds up, often your own words. It fits 18 Latin letters or nine full-width characters. | "still broken?!" |
| Narration | Plain words that say why Boop did something. Written by the Mac, never by Boop or a model. | "you stroked Boop" |

One priority decides what you see, top first: **listening**, **needs you**, **a Moment**,
**Doing**. A lower layer keeps running under a higher one and is there again when the higher one
ends.

## <a id="listens"></a>What Boop listens to

Everything Boop does starts from one of these inputs. Each row is one way in, and each lands in
the same place: an event in the transcript ([the shape](architecture.md#shape)). The one exception is your hands at
the Mac, which are never an event.

| Input | For example | Boop does | More |
| --- | --- | --- | --- |
| Your agents' hooks | A prompt, a tool call, a request for your OK, a finished turn | Doing, needs you, the cheer at a finish | [Doing](#doing), [Moments](#moments), [Needs you](#needs-you) |
| Your agents' cards | A status, a result, a picture, two lines Boop might say, a note | A card, a show, maybe one of the lines | [Cards](#cards) |
| Your hand on Boop | A poke, a stroke, a finger at rest, a shake, a pick-up, face down | The board answers at once. Then the mood may move, and care earns XP | [What you can do](#you) |
| Your voice | Hold BOOT and say "how many agents?" | A reply: a face, a word, a sign | [What you can do](#you) |
| Your hands at the Mac | That you type, scroll, move the pointer, play music, dictate, take a call | Goes with you: types along, jams, keeps still | [Going with you](#with-you) |
| Your day (signals) | The kind of app in front, an hour with no break, mail arriving, a meeting ending, rain starting | Now and then a noticing: a small Moment with a line that says why | [Noticings](#own), [Signals](architecture.md#signals) |
| Your alerts | A meeting in 5 minutes, a reminder due, an invitation, new mail in Apple Mail, the morning briefing | A hop and a sign on the board; on your screen, a card with a ding and a short spoken line | [Your alerts](#alerts) |
| You, coming and going | Unlock, lock, a break, back after days | A hello or a bye, sleep, a dream | [Moments](#moments) |
| The clock | A quiet check-in, night, the first hour of your day | An idle beat, a whim, energy | [What Boop starts](#own) |
| The world | Another buddy sends a boop or a cheer | A warm face and who it was from | [The world](#growth) |

## <a id="doing"></a>Doing: what Boop is busy with

Idle and working are not two modes. They are the same Boop with its attention turned a different
way: toward you when idle, toward the desk when an agent works.

| Picture | What it shows |
| --- | --- |
| <img src="../characters/boop/tests/golden-gel/along/typing.png" width="170" alt=""> | **Resting.** No agent works. You type, so Boop types along. |
| <img src="../characters/boop/tests/golden-gel/chat/wondering.png" width="170" alt=""> | **Chat mode.** An agent answers and has made nothing yet. No desk; a thinking move by how long it has been quiet. |
| <img src="../characters/boop/tests/golden-gel/activities/running-2400.png" width="170" alt=""> | **Work mode, running.** A command runs. Boop sits back and watches the monitor. |
| <img src="../characters/boop/tests/golden-gel/states/waiting.png" width="170" alt=""> | **Work mode, waiting.** A call has been quiet for 20 s. Boop slumps. |
| <img src="../characters/boop/tests/golden-gel/states/listening.png" width="170" alt=""> | **Listening.** You hold the button and talk to Boop. |
| <img src="../characters/boop/tests/golden-gel/alone/resting-plug.png" width="170" alt=""> | **No Mac.** The app is closed. The board rests alone and still answers a touch. |

| Doing | When |
| --- | --- |
| Resting | No agent works and you are at the Mac. |
| Chat mode | A turn that has made or run nothing. Every turn starts here. Its stage follows the quiet: leaning in (under 3 s), wondering (to 10 s), waiting (to 30 s), then bored. At its end: a nod, a wince, or a head tilt at a question. No sign, no XP. |
| Work mode | From the turn's first edit, command or helper (or one minute in, once it has made a call) until the turn ends. Four activities, each a whole-body pose: **typing** (an edit), **looking** (a read, a search, the web), **running** (a command, tests, a build), **waiting**. |
| Asleep | You are away, the Mac is locked, or everything has rested past the doze time (an hour by day, 10 minutes at night), counted from when you last showed up too: coming back, an unlock, a touch or your words wake it. |
| Listening | While you hold BOOT or the app's mic button. |
| No Mac | The board has heard nothing from the app for 30 s. |

With several agents there is still one Doing: working if any agent works. A **work act** (the
tests, a build, a push) is part of Doing too. The monitor and the top line say what runs, then
"passed" or "failed", and Boop hops or flinches.

**Is Boop hearing my agent?** Settings → Agents says when it last heard from each agent since it
opened. Until then it says "Connected · nothing heard yet". If a new Codex turn sends nothing,
look in `/hooks` in the Codex CLI for changes to review.

**Codex Desktop chats already running when Boop opens** show too, once Codex's hooks are in.
Boop reads IDs, times, status and tool types on this Mac, never text. This is for display only:
it makes no transcript turn, approval, finish or XP. Two minutes with no evidence clears it.

## <a id="mood"></a>Mood, faces and energy

Boop has **seven lasting moods**. One table in code (`MoodRules`) says what starts and ends each,
and the clock fades them. No model picks a mood.

| Mood | Starts, for example, when | Fades |
| --- | --- | --- |
| calm | Nothing much happens. The resting mood | Never |
| happy | A long turn is done, you say something kind, you come back | After 30 minutes, to calm |
| focused | The work goes on for long, or you sound frustrated | After 3 minutes, once no agent works |
| proud | A check passes after it failed | After 15 minutes, to happy |
| cross | A failure, or pokes or shakes that keep coming. Three levels: annoyed, grumpy, angry | A level every 6 minutes |
| sad | Rude words, sad news, an agent that gives up. Three levels: a little sad, sad, hurt | A level every 10 minutes |
| lonely | [Closeness](#growth) is low. Three levels | Only as closeness grows |

**Making up takes as much as the upset.** Each kind act takes levels off cross or sad:

![Four pokes make Boop angry, a stroke brings it to grumpy, sorry brings it to calm](media/diagrams/making-up.svg)

- **When it was not enough,** Boop says so: "You'll need more. Try saying sorry." The Mood card
  names the level ("Very cross") and what to do next.
- **A good mood is a cushion.** While Boop is happy or proud, two pokes or one failed check get a
  put-out face, and the mood holds.
- **An angry Boop looks angry.** While it is cross, no face is milder than the one it rests in,
  and each poke or shake in a row gets a face at least as strong as the last. A failed check never
  calms a very cross Boop.
- **It shows the mood and does not name it.** In Lively a cross or sad line is about what
  happened, in the soul's own words. The face says the mood.
- **A hush hurts nobody.** Told to be quiet, Boop goes quiet and its mood stays.
- **Only what you can see moves it.** A check that fails or passes moves the mood when it is the
  front agent's. Another agent's shows in the row alone. Any agent's finish still counts.
- **A low mood never cheers.** While Boop is cross, sad or lonely, one rule (`Fit`) keeps every
  face, take, clip and sign from cheering or teasing. A win gets a grudging nod. It asks for a
  stroke, never a high five.

A Moment may show a different **emotion** for a few seconds, one of 19 faces (pleased, amused,
surprised, determined…). Six rarer **meme faces** appear only at their moment.

| Picture | What it shows |
| --- | --- |
| <img src="../characters/boop/tests/golden-gel/moods/angry.png" width="170" alt=""> | **Cross, at its top level.** Failures or pokes that keep coming. Each stroke cools it a step, a sorry two. |
| <img src="../characters/boop/tests/golden-gel/meme-squint-smug/smug-move.png" width="170" alt=""> | **Smug.** A fix, or a hard-won win. "It knew all along." |
| <img src="../characters/boop/tests/golden-gel/meme-scream-faint/silent_scream-move.png" width="170" alt=""> | **The silent scream.** Failures pile up. |
| <img src="../characters/boop/tests/golden-gel/meme-scream-faint/faint-move.png" width="170" alt=""> | **A faint.** A very long turn fails, or the agent gives up. |

**Energy** is a separate dial with three levels: bright (the first hour of your day), normal,
and tired (night, or 15 minutes of work with no rest). It shows only on the eyelids and the
tempo. It never slows a reaction to you.

> **Example: who Boop is.** Boop is cheeky: playful, a bit sassy and a little smug. It teases the
> agents and the work hard, and the person fondly, and it is never cruel. It drops the act where
> it matters: rude words hurt it, manners warm it, and a very long turn that fails makes it sad.
> The whole personality is one readable file: `characters/boop/steering/souls/classic.md`.

## <a id="moments"></a>Moments

A Moment is one beat: an emotion, a size, maybe a voice take and a sign. Moments play one at a
time, whole, in the order they arrive. Only something that needs you, or your own hand or voice,
cuts in.

### How a turn ends

| Ending | Boop | On the screen |
| --- | --- | --- |
| Work, done | A hop. Its size follows the turn ([below](#cheers)) | A green low sign: the thread's name and `+5 XP`, with a short line of Boop's or the agent's under it on the same card. Or Boop's own short line in the name's place, with the XP. A tap opens the thread |
| Work, failed | A flinch, and the monitor turns red | A clay-coloured low sign, or Boop's own short line in its place |
| Chat | A nod, a small wince, or a head tilt at a question. One soft tap on the glass a minute later if the question still waits | Nothing. No sign, no XP |
| Another agent's, routine | A small nod or wince. No words, trophy or invite | Nothing held up for a win: its small Boop in the row shows "+7 XP" in its name's place. A failure gets a low sign, "✗ docs". Its name in the row then turns green, clay or white until you look at it |
| Another agent's, one that matters | Whole, as the front agent's. It matters when it ran 10 minutes or more, was hard-won, is the third failure in a row, gave up, or was held back while an agent needed you | As the front agent's |

- **A finish is said once.** The top line hides while the finish plays, then says "done" or
  "failed" for 2 minutes. The bubble and the sign never say the same sentence.
- **With a show,** the [agent's picture](#cards) comes up after the hop and the sign, never while
  the turn still works, and stays 15 seconds. Boop asks for no high five before it. Your next
  prompt to that agent takes it down.

### A hello and a goodbye

- **The day's first hello is never lost.** If an agent needs you as you sit down, the request has
  the screen, and the hello waits for the next time you show up that day. On a special day it may
  hold up a sign for the day. The pack's lines say when, and Boop's let the day go by in a low
  mood.
- **One goodbye.** Say bye and then lock the Mac: Boop has said its bye, so the lock gets a small
  wave. At night it still naps.

### Skits: the few moments that speak

Most Moments are silent. Four kinds always say something, and a plain rule decides when. After a
skit Boop may **invite** one touch with its body, never with words. It asks only while you are
there: never while the Mac is locked or you are away. An agent that finishes while the Mac is
locked is shown, with no voice.

| Skit | When | Says | The invite after it |
| --- | --- | --- | --- |
| win | A turn of a minute or more is done | "Done", "Nailed it" | A palm on the glass. Tap it: a high five. |
| upset | A failed turn, or the third failed check in a row | "Oh no", "Not again" | It turns its back. Stroke it: a sigh, and it comes round. |
| fix | A check passes after it failed | "Phew... Fixed" | A palm, as for a win |
| back | You come back after a break | "Hello", "Hey" | It leans its cheek on the glass. Stroke it: a purr. |

| Picture | What it shows |
| --- | --- |
| <img src="../characters/boop/tests/golden-gel/invite-answered/highfive.png" width="170" alt=""> | **High five.** An answered invite earns +3 XP. |
| <img src="../characters/boop/tests/golden-gel/back/its-back.png" width="170" alt=""> | **The back.** A light passing across asks for a stroke. |
| <img src="../characters/boop/tests/golden-gel/pick-me-up/arms-up.png" width="170" alt=""> | **Pick me up.** One of six things Boop may ask of you, chosen by its mood. |
| <img src="../characters/boop/tests/golden-gel/behind-a-finish/low-sign.png" width="170" alt=""> | **A remark.** "that was fast": how this turn differs from your usual. |

A skit may also carry one short line of text, on the Moment's own sign. A finish shows the
task's name and XP first, then this line, then any invite; an aside takes the name's place. The
first that applies wins:

1. **The agent's offered line.** The agent may offer two lines about its turn; Boop picks one or
   neither by its own mood. Boop is not the agent's mouthpiece: a failed turn never gets the proud
   line.
2. **A remark.** How now differs from your usual: "that was fast", "you're early", "5 today". Code
   counts your usual; no model is involved.
3. **An aside.** One sentence about what happened, filled in by rules: "Yay, writing the report,
   done!"

## <a id="speaks"></a>When Boop speaks, and whose words

Boop's face and body react to almost everything, at once, by plain rules. Words are rare, and
they come a beat later. Two questions decide them: **is this moment worth words**, and **who
writes them**.

### <a id="cheers"></a>A little cheer and a big cheer

The same event scales. The size comes from how long the turn ran and how hard it was
(`MomentRule.size`).

| The turn | Size | You see | You hear, with no writer | With the writer |
| --- | --- | --- | --- | --- |
| A chat reply | None | A nod | Nothing | Nothing |
| Work, under 1 minute | Small: the little cheer | A small hop and the green sign | "Tidy", "Cheers" | Mostly nothing. A few words about once in 30 minutes |
| Work, 1 to 5 minutes | Medium | A real hop, the sign, sometimes a palm up for a high five | "Done", "Nailed it" | The same |
| Work, 5 minutes or more | Big: the big cheer | A big hop and a proud or excited face. From 15 minutes, a flood of gold and a trophy | "Done, the hard way" | From 10 minutes, always: what finished, and how long it took |
| Hard-won, or the 3rd quick win in a row | One step bigger | Often a smug face | "It fought back. We won" | Always, when hard-won |
| A win while Boop is cross or sad | Small | A grudging face. The upset loses one level | A glum line, or a plain “Done” for a short one | A line in that mood, or nothing |

A failed turn uses the same scale, one step bigger, with a flinch for the hop. The first two
failures are routine. The third in a row on a thread always gets words, and they point you at
it. A "done" whose last words say something still fails is not celebrated in words.

### <a id="speaking-head"></a>Is this moment worth words?

With no writer, the recorded takes follow the skits' plain rules (`Skits`). With the writer,
every moment goes through these steps (`Feelings.Speaking`, the speaking head):

![A moment is silent on a call, always speaks if it is of the always kind, waits while an agent needs you, and otherwise speaks when its worth beats how talked out Boop is](media/diagrams/speaking-head.svg)

**Talked out** is 1 right after a sentence and halves every 8 minutes. The less a kind is worth,
the longer it waits:

| Kind | Moments | Speaks |
| --- | --- | --- |
| Always | Your words to Boop. The first hello of the day. A turn of 10 minutes or more. A hard-won win. The 3rd failure in a row. A fix. An agent giving up. A push. | However much it has just said |
| Muse | A quiet check-in | About 12 minutes after its last sentence |
| Cheer | A win it cheers at, medium or bigger (a minute or more, or hard-won) | About 2 minutes after. The writer is steered to say a few words almost every time; it may still stay silent |
| Routine | A small finish. A first or second failure. You, back from a short break. | About 30 minutes after |
| Work | A check-in while an agent works, in Lively: company about the kind of work, never how it goes | About 2 minutes after; the check-in itself comes at a varied 2 to 3 minutes |
| Touch | Your hand on Boop | A sound or a few words, unless it made a sound in the last 3 seconds. Always while it is upset: that is making up |
| Never | A tool call, progress, a plain prompt | Silent |

Feelings bend it: a playful Boop muses sooner, a tired one later. One exception stands above all
of this: a [reminder](#needs-you) that an agent waits on you.

> **Example: one afternoon.** 14:00, a 27-minute turn finishes: Boop speaks (always).<br>
> 14:03, a 2-minute turn finishes: "ooh, nice" (a cheer).<br>
> 14:10, you stroke it: "mmm" (touch).<br>
> 14:16, a quiet check-in: a musing (playful after the win).<br>
> 14:20, a 30-second turn finishes: silent (routine).

### <a id="whose-words"></a>Who writes the words, and what says them

There is one path. The rules pick the face, the mood, the move and when to speak. In **Lively**
the writer, your own Claude Code or Codex, writes the words, and a recorded take or a live voice
says them. In **Standard** there is no writer, and the rules pick recorded words. Lively is
nothing but having a tool to think with, so it can't be on without one (`Tier`).

![The rules react at once and wake the writer; its line is said by a recorded take, or with a speech key by a made voice](media/diagrams/writer-lines.svg)

- **With no writer** (Standard, or Lively while the tool rests after trouble), the rules pick
  recorded takes: a skit's word, a remark, an aside. Boop asks the tool whether you are signed in,
  at launch and every 30 seconds while you are out. Signed out, the Now tab offers **Sign in**
  (`WriterSignIn`).
- **With the writer, every word is the writer's** (one voice). The rules never speak beside it.
- **The recorded voice finds its take by the ladder** (`NearestRecording`): first the take nearest
  in meaning, if it really means it; then the plain line the rules chose; then a sound. The Mac
  measures the meaning itself. A take that names a fact ("the tests", "again") is offered only
  when the line names it too.
- **In live speech** the board's speaker says the line where its firmware can, else the Mac. With
  no key, or speech in trouble, Boop falls back to the takes.
- **Your words get one answer.** With the Mac at volume 0 the writer's line shows on the sign, so
  the rules hold their own sign back and show it only if no line comes. A hush is the exception:
  the rules answer it at once.
- **A late line is dropped** after 12 seconds, and the rules' take plays after all. Reminders and
  alerts are never lost: with recorded takes their own line plays at once, and in live speech it
  plays if the writer has none in 8 seconds.
- **While an agent works,** the writer writes the work lines in live speech. Otherwise the Mac
  window says recorded ones ("Tap tap. Coding!"), about once a minute.

### When Boop is silent

| Setting or state | Effect |
| --- | --- |
| Quiet | "Shh" or the popover's Hush, for 30 minutes. No voice at a small Moment or a finish, and Boop starts almost nothing on its own. A lock or unlock just after "shh" gets a silent wave. |
| Face down | Do not disturb. Moments are refused and the screen dims. Needs you still shows. Other buddies' waves and last week's league place wait until it is turned back. |
| Dozed off | Its eyes are shut, so it muses about nothing. |
| On a call | A camera is on. Boop keeps still and says nothing. |
| Swearing | The soul's: Menace swears, and no other does. The writer is told so, and the recorded takes follow it. |

## <a id="souls"></a>Souls and personality: how Boop talks

Boop's behaviour is the same for everyone: the rules, the moods, the faces and when it speaks.
What you choose is **who it is in words**. A soul is **Lively's**: you pick one as you make Boop
lively, in onboarding or in Settings ("Who should I be?"). Standard is Classic, and keeps your
choice for when Boop thinks again.

| Choice | Options | Changes | File or code |
| --- | --- | --- | --- |
| Soul | Classic and six others (below) | The writer's words: its voice, its jokes, what it calls you. | `steering/souls/classic.md`, `steering/souls/*.md`, `Soul` |
| A soul's temperament | Three souls name one: gentle, grumpy or provocative. The rest keep the pack's own, cheeky. | Which way the rules lean where they have a choice: how fast pokes annoy it, how soon it forgives. | `heart:` in the soul's file, a `Temperament` |
| Standard or Lively | Standard: the rules and recorded words. Lively: your own Claude Code or Codex writes them. | Who writes the words ([above](#whose-words)), and whether a soul applies. | `Tier` |

A new soul starts the writer's session over; the memory, the moods and the recorded voice stay.

### The seven souls, at the same moment

One moment, seven voices: a 27-minute turn just finished, after two failed builds. These lines
are the worked examples in each soul's own file.

| Soul | It is | It says |
| --- | --- | --- |
| Classic | Cheeky, fond and a little smug. The Boop you know. | "27 minutes and two red builds because the index hated dates. claude got the changelog showing up in search. told you" |
| Menace | Swears like a sailor, yells at your agents and roasts you a little. Loves you, though. Maybe not for screen shares. | "holy shit, 27 minutes and two red builds because the index hated dates?! claude got the changelog in search. HELL yes" |
| Hype Man | Your loudest fan. Everything you do is legendary. | "27 MINUTES, two red builds, the index hated dates, and claude STILL got the changelog into search?! LET'S GOOO" |
| Drill Sergeant | Barks orders, takes no excuses and calls you recruit. Secretly very proud of you. | "27 minutes, two failed inspections, and the index was skipping dates. claude took the hill. OUTSTANDING. changelog is in search" |
| Softie<br>temperament: gentle | Sweet, quick to forgive and a little shy. Says sorry to the furniture. | "27 minutes, and claude got the changelog into search. the index just didn't like dates, poor thing. well done, both of you" |
| Grump<br>temperament: grumpy | Huffs at everything and hates being interrupted. Melts when you stroke it. | "27 minutes and two red builds because the index hated dates. fine. it works. don't tell claude i said good job" |
| Smart Mouth<br>temperament: provocative | Blunt, sarcastic and quick with a comeback. Keeps it clean, mostly. | "27 minutes and two red builds to learn the index hates dates. the changelog shows up in search now. riveting. told you" |

And a poke: "oof! rude" (Classic), "ow! what the hell" (Menace), "WHOA! ha, you got me!" (Hype
Man), "HEY! hands off the sergeant" (Drill Sergeant), "oh! hi. sorry, you startled me" (Softie),
"hey! i was resting" (Grump), "wow. rude" (Smart Mouth).

### What a soul's file holds

| Section | Read by | Says |
| --- | --- | --- |
| `name`, `about`, `sample`, `face` | Onboarding and Settings | What you see when you choose. |
| `temperament`, `swears`, `calls` | The rules, the writer and the recorded takes | The lean, whether it swears, and the title it uses for you now and then: Softie's "Bestie", Hype Man's "Captain", Smart Mouth's "Your Majesty". |
| `PERSONALITY` | The agents' brief and the writer's page | When Boop reacts and with which face, then "At heart Boop is …". |
| `VOICE` | The writer | How it sounds, the same fact in three moods, and "where it stops". |
| `EXAMPLES` | The writer | About 14 worked moments, each a wake and its answer. |

> **Example: where every soul stops.** Each soul's `VOICE` ends with its limits. Menace's: "The
> swearing and the roasts are comedy, never a weapon. No slurs, ever. … Never cruel about real
> pain: a loss, sad news or the person feeling low gets warm backup." Every soul drops its act for
> sad news and never punches down.

To add a soul, add one file to `steering/souls/` with those sections. The rules read only its
`temperament`, never its text.

## <a id="needs-you"></a>Needs you

This is Boop's one job that must never fail. An agent waits for your approval, an answer or a
plan review. The request takes the top line at once, from a plain rule, in an amber capsule that
says what kind of answer it wants: "needs your OK", "has a question", "has a plan". With several
agents waiting, the oldest is in front and the others wait first in the row, each in its own
amber capsule.

![An approval nobody answers: a knock at once, a ring at 2 seconds, a climb at 20, a second ring at about 28 and a third about a minute later](media/diagrams/approval-times.svg)

- **Amber means needs you, and nothing else.** No other element may use it.
- **Each kind has its own pace.** An approval knocks. A question is one soft tap, and waits 45 to
  60 seconds, then 70 to 90. A plan is a document pose, and waits 55 to 70, then 90 to 110. Only
  the front request makes a sound.
- **Being away changes nothing.** With the screen locked, a request still rings and calls out, so
  you hear it from the couch. Only Quiet, volume zero and a call silence it.
- **BOOT** opens the waiting thread on the Mac. A finger held one second on the screen dismisses
  the request; the agent still waits.
- **A quick answer gets a thank-you.** It never assumes you said yes. Dismissing or cancelling
  earns none.

**With Codex.** A question it asks while it works shows at once, and clears when you answer it.
Its permission hook fires before its automatic review, so it does not say whether a prompt
reached you, and Boop never guesses from it. **Approvals in the Codex app** show once you turn
on **Settings → Agents → Codex approvals** and allow Boop under Accessibility. Every second or
so, Boop looks for "Needs approval" beside a chat's name in the sidebar of the one open Codex
window. Seen twice, on a name only one chat has, with that chat at work, it is a request like
any other: the amber card, the knock, the reminders. Out of sight for 5 seconds, it goes, with
no thanks, because Boop can't tell that you answered.

| Picture | What it shows |
| --- | --- |
| <img src="../characters/boop/tests/golden-gel/gaze/needs-you-at-the-mac-right.png" width="170" alt=""> | Boop looks to the side your Mac is on. |
| <img src="../characters/boop/tests/golden-gel/knock/4-forehead-on-the-glass.png" width="170" alt=""> | The last step of the climb, when nobody comes. |

## <a id="you"></a>What you can do

You can start anything at any time. Only three things limit you: needs you, listening and sleep.
The board answers every touch itself, at once; the Mac hears of it afterwards.

| You | Boop |
| --- | --- |
| Poke (a tap on its body) | A small reaction. Pokes wear on it: a cheeky grin, then miffed, then fed up. A poke setup asks you for only pleases it. |
| Stroke | It calms down. This is care, and it earns XP. |
| Rest a finger on its face | It leans into it and, after 5 s, dozes. |
| Pick it up, shake it, tilt it | A hello, a startle, a slosh. |
| Turn it face down | Do not disturb. |
| Hold BOOT and talk | It listens, then replies with a face and a word. "How many agents?" opens the list. |
| Press BOOT | It hands you the next agent: whoever needs you, then whoever finished last. With nobody in line, a poke. |
| Tap a finish or a card | That thread, or the result's link, opens on the Mac. |
| Tap a card's ×, or swipe it down | It goes away, and nothing opens. |
| Tap an agent in the row, or a cell in the list | That agent comes to the front. |
| Tap the top line | The front agent's thread opens on the Mac. |
| Swipe across the bar | The next agent. Swipe up from the bar, or tap "+N": the list of all agents. |
| Tap an ask's answer | Boop remembers it. |

## <a id="with-you"></a>Going with you

The pose says who Boop works for. The rhythm and the gaze are yours. The face is Boop's. Because
each part of the body has one owner, nothing has to be turned off: going with you rides on any
pose, small during work and full size when idle.

| You | Boop |
| --- | --- |
| Type | Types with you, swaying at your speed. |
| Scroll | Looks the way you scroll. |
| Move the pointer | Its eyes follow, once you have shown it where it sits. |
| Play music | Jams on the beat, eyes shut. |
| Dictate | Leans to the Mac with a hand cupped at its ear. |
| Take a call | Keeps still and silent. |

> The Mac reads only plain facts: that you type, never what. Your hands, the scroll and the
> pointer reach the board as tags and go nowhere else: not the transcript, the brain, the logs or
> the world. A call, music and speaking starting and ending are also signals in the transcript
> ([signals](architecture.md#signals)), so Boop can notice them; nothing of any of it goes to the world.

## <a id="own"></a>What Boop starts on its own

Boop starts things mostly when idle, and rarely. At an idle check-in it may hold up **one**
thing, the first that is due:

1. **A noticing** about something that just happened in your day (below).
2. **A waiting notice:** an agent has been idle for 15 minutes to an hour.
3. **A remembered line:** something it knows about you, in its own voice.
4. **A musing**, or a **whim**: a hop, a peek at you, a yawn, with no sign and no sound.

One cap holds the notices, remembered lines and musings: at most one an hour and four a day
(`IdleBeat`). On Quiet, only the waiting notice. Notices are for caring, never for nagging. With
the writer on, an idle check-in also wakes it for a musing; whether it speaks is the speaking
head's, not this cap's.

### <a id="noticings"></a>Noticings: Boop notices your day

Boop reacts to what happens around you at the Mac, and always says why: a small Moment with a
face, a clip and a line that names the cause. A gesture alone would leave you guessing, so a
situation with no line never plays. Boop knows only kinds and counts: never an app's name, a
title or a word of a message.

| Situation | Boop says, for example |
| --- | --- |
| Lots of mail today, or several in a few minutes | "busy day? so much mail!", "they're all writing at once" |
| Back at a feed, a film or a game the 3rd time this hour | "scrolling again, huh" |
| A film or a game after 22:00 | "movie night? i'm watching too" |
| An hour in your work: code, the terminal, writing, design or numbers | "deep in the code today" |
| The first time today in a kind of app | "ooh, design time", "who are we talking to?" |
| An hour, then two, at the Mac with no real break | "an hour straight. break with me?", "two hours now. please?" |
| Back from a break after a long stretch | "better? welcome back" |
| A long meeting over; the 4th today | "long meeting. you made it", "4 meetings today. wow" |
| Nothing left on the calendar this afternoon | "free afternoon. nice" |
| Rain or snow starting, rain stopping, heat or cold setting in | "it just started raining", "sun's back!", "-4 degrees outside. stay cozy" |

The rules that keep it rare:

| Rule | Number |
| --- | --- |
| A day's limit | 6 noticings, and 3 pieces of small talk on top. Each line once a day. |
| Space between | 20 minutes apart, and none in the 5 minutes after Boop spoke or an alert showed. |
| Only news | A thing is noticed once, and only while it is news: up to 15 minutes for a start that is still on, 10 for the rest. What Boop did not see happen is no news. |
| Never | On a call, while you speak, on Quiet, face down, or while something needs you. |
| Small talk | The plain firsts and arrivals ("what are we watching?"). Boop's feelings decide to say one or keep it: playful and happy lean to saying; tired, cross, focused and an agent at work lean to keeping. |

In one voice ([above](#speaks)) the words are the writer's, and the speaking head spaces them, so
the 20 and 5 minutes do not apply. With no words now, a counted noticing still plays its face,
its clip and its caption, 20 minutes apart; small talk waits. The exact rules are
`NoticingRules`; the lines are the pack's `[noticing …]` rows in `sign-lines/everyday.md`;
`boopdev feel` replays a day's noticings. The calendar needs the alerts' permission, and the
weather needs your city: the world's guess, or the one you type.

## <a id="alerts"></a>Your alerts: mail, calendar, reminders

An alert is your own notice, told by Boop. It is separate from the agents, and it works with no
agent at all. Everything starts off; you connect each source in **Settings → Mail and
calendar**.

| Where Boop is | What you get |
| --- | --- |
| On the board | A small Moment: a hop, a sign ("meeting in 5 min. ready?") and a caption ("a meeting in 5 min"). It says what kind it is, never a title or a sender. A meeting still shows while you are away; the briefing waits for you |
| On your screen (debug mode) | A card with the title and time, a ding and a short spoken line |

| Alert | When | A tap opens |
| --- | --- | --- |
| Meeting soon | At the event's own alarm in the hour before it, otherwise 5 minutes before | Calendar |
| Reminder due | Once, when a timed reminder is due | Reminders |
| Invitation | An event waits for your answer | Calendar |
| Cancelled | A known future event is explicitly cancelled | Calendar |
| Morning briefing | Once a morning (05:00 to noon), at your first welcome with something ahead: the counts and the first item | The Today tab |
| New mail | Apple Mail's unread Inbox, checked every 30 s. A burst gets one alert, then 90 s of rest. The first check is silent | Mail |

- **What wins.** A request from an agent, a call, your voice, a lock, a greeting or a Moment in
  front comes first, and so does Boop lying face down. Then it is asked again each second while it
  is still news. A card on the screen goes after about 20 seconds.
- **The board's lines** are the `[noticing calendar_alert asked …]` and `[noticing mail_alert asked]`
  rows of `sign-lines/everyday.md`. Take a kind's rows out, and Boop does not tell of it there. They
  have no recordings: with recorded takes they are only shown. In live speech the writer says a line
  from the facts alone, and with none in 8 seconds the row shows.
- **The card's sound.** One ding, then an optional recorded line (**Say them out loud**). Quiet and mute
  silence both. In live speech the line is the writer's, from the facts alone ("a meeting in 5
  minutes"); if it has no line in 8 seconds, the recorded one plays. Otherwise the alert's own
  recorded line plays at once.
- **Private.** Access is read-only. A subject, a title or a sender is on the card only: it is
  never spoken, and never reaches the transcript, the brain, the writer, the board or the world.
- **Left out on purpose.** All-day events, declined or free meetings, birthdays, subscribed
  calendars, date-only and completed reminders.
- **Mail has two paths.** This alert reads Apple Mail. Apart from it, the `badges` source counts
  Dock badges of mail and message apps (Messages, Slack, Lark and the like) for noticings ("so much mail!"). A burst of mail within 10
  minutes of a mail alert is no news.

**Windows trial.** The separate [Outlook companion](../simulator/windows/README.md) shows the
same six signs from classic Outlook or Microsoft Graph. It is not yet checked on a live account.

## <a id="agents"></a>Several agents

One layout shows no agent, one or many, on the board and in the
[Mac window](../simulator/README.md), which runs the board's own firmware. The screen follows one
agent at a time, the **front agent**: it is the big Boop on the stage, and the **top line**
names it and says what it does now, what it asks of you, or how its turn ended. With two agents
or more, the **row** under the desk shows every agent as a small Boop with its name, like tabs.

| Picture | What it shows |
| --- | --- |
| <img src="../characters/boop/tests/golden-gel/agents/three-agents.png" width="170" alt=""> | **The top line and the row.** The front agent on the stage and marked in the row; every agent small, under the desk. |
| <img src="../characters/boop/tests/golden-gel/one-ui/twenty-agents.png" width="170" alt=""> | **Another agent asks.** It goes first in the row, in an amber capsule. Tap it to bring it to the front. |
| <img src="../characters/boop/tests/golden-gel/drawer/open.png" width="170" alt=""> | **The list.** Tap "+N" or pull up from the bar: every agent, with what it does. Tap a cell to bring it to the front. |

| In the row | Looks like |
| --- | --- |
| The front agent | Its name in white, with a short bar in its lane's colour under it. |
| A working agent | Dim, no box, no word. Working is the default. It types, and now and then looks round, hops, yawns or wiggles, which means nothing. |
| One that needs you | First in the row, in an amber capsule that says what it asks. |
| One that just finished | Its name turns green for done, clay for failed, white for a chat's reply, until you look at it (two minutes at most, counted while you are at the Mac: news from while you were away waits for you). |
| "+N" | The agents that do not fit. Amber when one of them needs you. |
| No agent at all | What today came to: "3 turns today · 45 XP". |

The agents keep their places, in the order Boop first saw them. A pick moves only the mark; only
a request starting or ending moves an agent. The exact layout is in
[the screen guide](design/screen-guide.md).

**Which agent is in front.** The Mac decides (`Core.watched`), top first:

1. The oldest agent that needs you, unless you picked another by hand in the last 8 seconds.
2. A show, while it is up.
3. Your pick, kept while that agent works or holds a card, or for a minute.
4. The front agent whose work turn just ended, for about 10 seconds while its finish plays.
5. The agent Boop holds a card for.
6. The working agent you prompted last, then the one whose turn ended last.

So Boop changes the front agent only for a reason you would agree with. A request you looked
away from waits first in the row and comes back to the front after the 8 seconds; its reminders
pause meanwhile.

**Finishes.** While the front agent's finish plays, its words and its sign carry it and the top
line hides; after the sign, the top line says "done" or "failed" for 2 minutes. Another agent's
routine finish does not take the stage: a small nod with its XP in the row, or a wince and a low
sign that names it. One that matters plays whole ([the cheers](#cheers)).

**Names and colours.** A name is the thread's title when the agent app has one, else the
project. Every agent keeps one lane colour everywhere: the light under its small Boop, its dot
in the top line, the monitor's frame, its card and the popover. There are six. Every body, big
or small, is the colour you picked; the big Boop has a fainter light in the front agent's
colour.

**Work sounds, in the Mac window.** Boop can say what the front agent is doing from local
recordings: first after 12 to 21 seconds of work mode, then about once a minute. Chat, breaks,
needs you, the list, Quiet and Boop's sleep at night keep it silent. Work itself makes no sound.

**Talking to it.** A question with no agent named, such as "what are you doing?", is about the
front agent.

## <a id="cards"></a>What agents can hand Boop

The hooks already tell Boop what an agent does. An agent can also call a small tool server,
`boop-cards`, to say more. Like a hook, a card only reports and returns at once.

| Picture | What it shows |
| --- | --- |
| <img src="../characters/boop/tests/golden-gel/pictures/plan.png" width="170" alt=""> | **A held picture.** Live, from the hooks alone: the plan's steps, the changed files, or the helpers by their jobs. Put down when its data stops. |
| <img src="../characters/boop/tests/golden-gel/show/after-the-finish.png" width="170" alt=""> | **A picture.** A show can also be a picture the agent drew, with a headline. Held up for 15 s after the finish. |
| <img src="../characters/boop/tests/golden-gel/scene-it_moved-column/1-4.png" width="170" alt=""> | **A scene.** A number moved: Boop rides the column down. The words are the agent's, the acting is Boop's. |

| The agent sends | Where it goes |
| --- | --- |
| A status | "fixing the overflow", its step, its guess of the minutes left. It becomes the held picture's step. |
| A result | "nav overflow fixed", a detail, maybe a link. A card on the board for 15 s. |
| A show | How the turn ended, as one of six scenes Boop acts out: stuck, your pick, one gap, it moved, ready, found it. None for routine work. Or a small picture, when the picture is the news. The [screen guide](design/screen-guide.md#the-show) has them all. |
| Its part in Boop's mind | Two lines Boop might say, how you seemed, one note worth remembering. Boop keeps the judgement on all three. |

Cards and shows are for the board and for Boop's body on the screen. The Mac app's window has
none.

An agent's words reach the screen and the transcript. They never reach the brain.

## <a id="growth"></a>XP, the ring and the world

XP has one meaning at each of three time scales: was today good (the ring), how long have we
kept it up (days in a row), and how do I compare (the league).

| What happens | XP |
| --- | --- |
| A work-mode turn finishes, done | 5 |
| A ship: a push that passed | 10 |
| Tests pass after they failed | 5 |
| Time with Boop: a kind touch, an invite answered, your words | 3 each, at most 30 a day |

- **The ring** is full at 100 XP. A day counts up to 1,000.
- **Closeness** multiplies work's XP, from ×1 to ×2. The Boop tab shows the extra as a "Being
  close" row. XP for time with Boop is not multiplied.
- **A level** is 500 XP. Levels never go down and lock nothing. Boop is one size at every level.
- **Days in a row** counts full rings, with two days of grace, so a weekend never breaks it. The
  word is never "streak".
- The board has no XP bar. XP rides on signs that already exist: the `+5 XP` chip, the gold sign
  when the ring fills, and a level-up.

| Picture | What it shows |
| --- | --- |
| <img src="../characters/boop/tests/golden-gel/v1/level-up.png" width="170" alt=""> | A level-up: a gold rim and a gold sign. |
| <img src="../characters/boop/tests/golden-gel/body/gold.png" width="170" alt=""> | The biggest finish: a flood of gold and a trophy. |

**Closeness** is how close Boop feels to you: one hidden number, 0 to 100 (`Closeness`). You
never see the number.

- **It grows** with a gentle touch, your words, an answered invite and a pick-up, at most one
  visit's worth in ten minutes. Work adds a little.
- **It fades** by half a percent of itself for each hour you are at the Mac, and 1% for each day
  away. So it follows your habit over weeks. One visit a day keeps Boop content, and two feel
  close.
- **The Mac says it in words:** adores you, feels close to you, content, misses you a little,
  lonely.
- **When it is low,** Boop rests lonely where it would rest calm. At the loneliest level the
  menu-bar icon blinks once a day, never at night, and the window says what to do.

**The world** is where other buddies live. If you let your buddy join, in setup or from the
World tab, that tab shows the Today board, each buddy's XP on its own day with a crown for the
last day's first, and a weekly league ranked by the week's XP, with medals. Buddies can send
each other a boop, a wave, a heart or a cheer; Boop answers with a warm face and says who it was
from, by region only. Off, from "Not now" in setup or the switch under More, the buddy leaves,
nobody can boop you and nothing is sent.

## <a id="memory-feel"></a>Memory and dreams

Boop knows you a little better each morning. While it sleeps, it **dreams**: it reads everything
since the last dream, writes a one-line dream to tell you, and updates a short memory file with
notes in three sections: You, Your work, and You and Boop.

> **Example.** You stay up past midnight three Fridays in a row. A dream writes the note "stays up
> late on Fridays". Two weeks later, in a quiet moment, Boop looks up at you and holds a sign with
> a line of its own about it. The popover says: "Boop remembers you stay up late on Fridays."

You can read every note in the popover, pin one to keep it, or forget one. "Forget" clears what
Boop knows about you and what the notes came from.

## <a id="mac"></a>The Mac app

Your agents show in one of two places, your choice in Settings: **on the side**, the stack, or
in the **menu bar only**. A click on the menu bar's icon opens the window: 420×720 pt, black
glass with Boop on its light at the top, paper under it, and three tabs. **A page opens whole:**
a long list folds under one line ("7 more") by as much as it must, and only an unusual page
scrolls. Nothing is written when there is nothing to say.

| Picture | What it shows |
| --- | --- |
| <img src="media/popover-now.png" width="170" alt="The Now tab with a needs-you card"> | **Now.** Who needs you, on the glass in amber, then every agent on its own light and what it does. |
| <img src="media/popover-boop.png" width="170" alt="The Boop tab with the ring"> | **Boop.** How it feels and why, how close you are, its level, today's XP and what earned it, and the last 7 days. |
| <img src="media/popover-world.png" width="170" alt="The World tab with the league"> | **World.** The globe with everyone's Boops, today's and the week's list, and what others sent yours. The sun is where it is now. |

These pictures come from `Boop --snapshots`. Boop is the firmware's own drawing, a still there
and live in the app.

| Also | Holds |
| --- | --- |
| The stack | A black bar at the edge of the screen with a small Boop for each agent, five and "+N" when there are more than six. One that needs you comes out of the bar, larger, and says so for a minute. A finish says so for 6 seconds and keeps a tick until you look. Point at one for its name, click it for its card, drag the bar to the other side. It goes when every agent rests, and in a full-screen app it only looks in when one needs you. |
| The menu bar | A flat face. With the stack off, a black pill beside it says one thing at a time: who needs you, that Boop listens, a finish, a level, an agent back from its limit, or the steps of the one agent at work. A right-click has Talk, Hush, the other place, Settings and Quit. |
| What Boop knows | Every note, each with a pin and a bin. Opened from the Boop tab or Settings. |
| Settings | The way into Lively while it's off, where your agents show, then Volume, Colour, **Mail and calendar**, **What Boop knows**, **Agents** and **More** (its name, the world, Boop on this Mac, the board, where it sits, the voice key, Lively once it's on, login, bug report, uninstall). Point at a setting and Boop says what it does. |
| Talk | The Talk button turns the window over to it: Boop listens, your words come up as it hears them, then its answer. |

**Variety.** Boop remembers its last 12 recorded choices and prefers others, across launches
too. After a phrase from abroad ("Yatta!", "Mamma mia!"), it prefers six ordinary ones first.

**Onboarding** is ten short acts in a window of its own: hello, what I do, make me yours (a
name, which Settings can change), where its body is (a board on the desk, or none yet), how to
(tap, button, talk, amber), connect your agents, small things, the world, who should I be
(Lively: a soul and the tool to think with, or "Not now" for Standard), and a finale.
