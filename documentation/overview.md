# <a id="what"></a>What Boop is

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

## <a id="parts"></a>What it is made of

![Agents report to the Mac app, which decides everything and tells the body what to show; the body sends your touch back. The world and your own agent tool are optional.](media/diagrams/parts.svg)

Boop is two things: a **Mac app** that thinks, and a **body** that performs.

The app lives in your menu bar. It hears from your agents, decides what Boop feels and does, and
keeps its memory. The body is a small touchscreen board with a speaker, connected over Bluetooth
or USB. It draws Boop, plays its voice and answers your finger. With no board, you still get the
app: a menu-bar face, small Boops at the side of your screen, and a window. Boop watches the
agents that run on this Mac. It can't see a session that runs in the cloud.

**Who** Boop is sits apart from both, in a folder called the **character pack**: its looks, its
voice, its lines and its personality. The app and the board could run a different creature. Today
there is one, the blue gel slime.

## <a id="day"></a>A day with Boop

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

## <a id="vision"></a>What we hold on to

Boop should be **a coworker and a pet, about equally**. The pet must never hide the work, and the
work must never turn the pet into a dashboard. Most design arguments end there. A few more
principles settle the rest:

- **Whole from the first minute.** You need no key and no new account. Plain rules on your Mac
  give Boop its moods, its timing and its recorded voice. Words it makes up itself are an extra,
  written by the Claude Code or Codex you already have. Setup picks that if you have one. It uses
  a little of your plan, for the words and once a night to tidy Boop's memory. Pick Standard
  in setup and Boop uses none.
- **Calm.** If you can ignore a thing and lose nothing, it does not glow, rise or make a sound.
  Boop never nags and never scolds.
- **Nothing to study.** Setup is five steps with everything on, so you can press Next all the way.
  After that the screen says what to do.
- **Private by design.** Boop never sends your code, your files or the commands that run. [What
  does leave your Mac](architecture.md#privacy) is a short list.
- **Everything on the buddy.** No phone app, and no notifications in the corner of your screen.
- **For people who buy one ready-made.** After setup, nothing may need a terminal.

## <a id="read"></a>How to read this guide

The next two parts need no technical knowledge. **[How Boop behaves](behaviour.md)** is its
character: what it does, feels and says, and why. **[What you see](design/guidelines.md)** goes
through the screens. **[How it works](architecture.md)** opens the hood. **[Everything Boop can
sense](signals.md)** is the complete catalogue of inputs and integrations.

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
