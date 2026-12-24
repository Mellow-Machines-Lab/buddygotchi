# <a id="what"></a>What Boop is

You run several Claude Code and Codex sessions. One of them has waited ten minutes for your
approval, and you did not see it. Boop sits beside your screen and saw it.

| Picture | What it shows |
| --- | --- |
| <img src="../characters/boop/tests/golden-gel/stream/edit.png" width="170" alt="Boop typing at its desk"> | **It shows the work.** An agent edits a file, and Boop works along. |
| <img src="../characters/boop/tests/golden-gel/knock/1-knock.png" width="170" alt="Boop knocks on the glass; the request in the amber top line"> | **It tells you who needs you.** Amber, a knock on the glass, and the thread's name. |
| <img src="../characters/boop/tests/golden-gel/xp/finish.png" width="170" alt="Boop happy with a green sign that names the finished thread"> | **It celebrates a finish.** A hop, the thread's name and what it earned. |
| <img src="../characters/boop/tests/golden-gel/pick-me-up/arms-up.png" width="170" alt="Boop with its arms up, asking to be picked up"> | **It is a pet.** It has moods, asks for a touch now and then, and remembers you. |

Boop does three jobs at once, and it never stops doing any of them:

- **It watches your agents.** It shows what they do, who waits for you, and who finished.
- **It stays with you.** It types when you type, listens when you talk, and naps when you leave.
- **It has feelings of its own.** A long win makes it proud. Too many pokes make it cross.

> **Boop only watches.** It never approves, denies or blocks anything an agent does. Its hooks
> only report, and if Boop is closed or broken the agents run exactly as before.

## <a id="vision"></a>The vision

These are the owner's decisions. A new feature must fit all of them.

| Principle | What it means |
| --- | --- |
| A coworker and a pet, about equally | Every screen serves the work or the bond. The work is never hidden by the pet, and the pet is never a dashboard. |
| For people who buy a ready-made Boop | Not for people who flash their own board. Nothing may need a terminal after setup. |
| Whole from the first minute | No key, no account, no bill. Boop's rules give it its full personality on the Mac. Words of its own are an optional extra, written by the Claude Code or Codex you already have. |
| Nothing to be taught | The screen says what to do, or a touch does the obvious thing. |
| Everything on the buddy | No phone app, no notifications elsewhere. One buddy on one desk; other buddies live in the world. |
| Private by design | No code, commands or agent output leave the Mac. The Mac's mic is on only while you hold the button. |
| Calm | If you can ignore a thing and lose nothing, it does not rise, glow or make a sound. Boop never nags and never scolds. |

## <a id="parts"></a>The parts

![Agents report to the Mac app, which drives the board; the Mac app also talks to the world server](media/diagrams/parts.svg)

Who Boop is (its moods, faces, voice and words) is a **character pack**, kept apart from the
engine. There is one pack: the gel slime, `characters/boop/`.

## <a id="day"></a>A day with Boop

The fastest way to understand Boop is to follow one day. Every picture below is the real
firmware's output, taken from the repository's test pictures.

| Picture | What it shows |
| --- | --- |
| <img src="../characters/boop/tests/golden-gel/moods/happy.png" width="170" alt=""> | **9:02. You unlock the Mac.** Boop wakes, stretches, and says hello. If it dreamed last night, it tells you the dream in one line. |
| <img src="../characters/boop/tests/golden-gel/chat/leaning-in.png" width="170" alt=""> | **9:05. You ask Claude a question.** Every turn starts in *chat mode*: Boop leans toward the Mac and thinks along. The top line names each call. |
| <img src="../characters/boop/tests/golden-gel/chat-to-work/at-work.png" width="170" alt=""> | **9:06. Claude starts to edit.** The first call that makes or runs something turns the turn into *work mode*: the desk comes out and Boop types. |
| <img src="../characters/boop/tests/golden-gel/monitor/tests-failed.png" width="170" alt=""> | **9:14. The tests fail.** Boop flinches, the monitor turns red and the top line says "tests failed". It grumbles at the test, never at you. |
| <img src="../characters/boop/tests/golden-gel/fix/flat-on-the-glass.png" width="170" alt=""> | **9:19. They pass.** A relieved flop against the glass, "Phew... Fixed", and +5 XP. |
| <img src="../characters/boop/tests/golden-gel/knock/1-knock.png" width="170" alt=""> | **9:31. Codex needs a yes or no.** The request takes the top line in amber and Boop knocks on the glass. Press the button and that thread opens on the Mac. |
| <img src="../characters/boop/tests/golden-gel/invite-answered/palm-label.png" width="170" alt=""> | **9:48. A long turn finishes.** Boop says "Nailed it" and holds up a palm. Tap it for a high five. |
| <img src="../characters/boop/tests/golden-gel/with-you/music-jam-up.png" width="170" alt=""> | **11:30. You put music on.** Boop jams along. It knows only that sound plays, never what. |
| <img src="../characters/boop/tests/golden-gel/nose/nose-on-the-glass.png" width="170" alt=""> | **14:10. A quiet stretch.** Boop presses its nose to the glass. Tap it for a boop. If you miss it, it shrugs and moves on. |
| <img src="../characters/boop/tests/golden-gel/v1/ring-closed.png" width="170" alt=""> | **16:40. Today's ring is full.** 100 XP makes a good day. The gold sign also counts your days in a row. |
| <img src="../characters/boop/tests/golden-gel/energy/tired.png" width="170" alt=""> | **22:15. It is late.** Heavy eyelids and a slower tempo. Boop needs no nightcap to say what time it is. |
| <img src="../characters/boop/tests/golden-gel/layers/asleep-night.png" width="170" alt=""> | **23:00. You lock the Mac.** A wave, "good night", and it sleeps. While it sleeps it dreams, and the dream updates what it remembers of you. |
