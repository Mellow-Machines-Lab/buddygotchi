# <a id="ui"></a>What you see

Boop appears in two places: on its own little screen, and on your Mac. Both follow one idea. **The
black glass belongs to Boop, and anything lit up on it is meant for you.**

## <a id="ui-screen"></a>Boop's own screen

The screen is about the size of a large watch face, held sideways, and you read it from your chair.
So it shows few things, and each has a fixed place and one job.

<img src="media/map-base.svg" width="560" alt="The layout: the top line, Boop in the middle, the monitor and keys at its desk, and the row of small Boops along the bottom">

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
7. A live picture: a plan, changed files, helpers
8. Plain work

Exact positions, sizes and times are in the [screen guide](screen-guide.md), which the firmware is
built against.

</details>

## <a id="mac"></a>On your Mac

The Mac app has no Dock icon and sends no notifications. It shows itself in three places, from
quiet to detailed.

**In the menu bar** there is a tiny flat face. Its eyes are open while Boop is awake and shut
while it sleeps.

**At the side of the screen** there is the **stack**: a slim black bar with one small Boop for
each agent, each on its own light, with a short name under it that says which thread it is. Point
at the bar and it opens, with every full name and what each agent is doing. When an agent needs
you, its light and its name turn amber, the others dim, and a bubble says what it wants: "Wants to
run the tests", with **Open** and **Not now**. When one finishes, it says so for a few seconds and
keeps a small green tick until you look. If you prefer less, choose **Menu bar only**. The stack
goes, and the menu-bar face says the same news in a few words beside it.

| Picture | What it shows |
| --- | --- |
| <img src="../media/stack-open.png" width="260" alt="The stack opened: Login page, running the tests; Checkout, editing the header; Docs, resting; each beside its Boop"> | **You point at it.** Every full name, and what each is doing. |
| <img src="../media/stack-asks.png" width="260" alt="The stack at the edge of the screen: a Boop in amber light, with a bubble that says Checkout needs you, wants to run the tests, Open, Not now"> | **An agent needs you.** The others dim until you answer. |
| <img src="../media/stack-done.png" width="260" alt="The stack with a bubble that says Landing page is done, all 24 tests passed"> | **An agent is done.** It says so, then goes quiet. |

**The window** opens when you click the face. A live Boop sits at the top, in front of its own
colour. Under it is a page with three tabs: Now, your Boop by its name, and World. The whole window
follows the colour you pick for Boop, so a berry one has a berry window. While an agent needs you,
the top turns amber and says who.

| Picture | What it shows |
| --- | --- |
| <img src="../media/popover-now.png" width="170" alt="The Now tab: Boop over a list of agents, two of them amber and asking, two at work or resting"> | **Now.** Every agent and what it does, with the ones that need you on top, on solid amber from edge to edge. Each one at work sits at its desk and does that job; the ones that rest share a line. This Boop's owner calls it Mochi. |
| <img src="../media/popover-boop.png" width="170" alt="Mochi's own tab: level 7, 102 XP today, a ring for each of the last seven days, its medals and Close to you"> | **Your Boop.** Its level, today's XP, the last seven days, its medals, and how close it feels. |
| <img src="../media/popover-world.png" width="170" alt="The World tab: a globe, and a league with each one's own coloured Boop"> | **World.** Other people's Boops in their own colours, today's list and the weekly league. |

The one strong button in the window is **Open**, because the useful thing Boop can do is take you
to the agent.

You can also talk or type to Boop from here, hush it for half an hour, or read what it knows about
you.

| Picture | What it shows |
| --- | --- |
| <img src="../media/popover-talk.png" width="170" alt="Talk: Boop listens, a blue sound wave, and the words so far: Is the login page"> | **Talk.** Your words appear as you say them. Or type them: the first letter turns the mic off. |
| <img src="../media/popover-knows.png" width="170" alt="What Mochi knows: short notes under You, Your work, You and Mochi, with a pin and a bin beside each"> | **What it knows.** Read every note, pin one, or delete it. |

<details>
<summary>What each small Boop, and each line in the window, can say</summary>

| An agent that | In the window | On the stack |
| --- | --- | --- |
| Needs you | "Wants to run the tests", "Has a question", "Has a plan to read", in amber | Amber light, amber name, a bubble |
| Works | Its current step, or "Working for 12 minutes". At its desk, on its own light: running, typing, looking or waiting, as the board shows it | Awake on its own light. Point at the bar for its current step |
| Just finished | What it said: its own words for the result, else the first line of its reply. "Done" with neither | "… is done" and the same words, then a green tick |
| Can't use its account | "Claude can't get in", "Its account needs a look", in amber, on one agent for all of them | As one that needs you |
| Failed or stopped | "Stopped", "You stopped it", "Hit its limit" | A bubble, then the same tick |
| Rests | "Resting for 2 hours". While another works, two or more share a line with only their names; click it for each | Asleep |

An agent low on its limit gets two lines: "Claude has 8% left" over "Back Saturday night", or
"Codex has 25% left" over "Out Saturday at this pace". They show once beside the stack, for 8
seconds, and stay under the agents in the window until the limit starts over.

The stack has six places, then "+N", which lists the rest. The short name is the agent's own when
it gives one, else a word or two of its thread's name: "Cut Boop's delay before it speaks" is
"Delay". Click a Boop, or its name, to go to its agent. Drag the bar to either side. It goes when
every agent rests and you have seen each finish. In a full-screen app it hides, and one that needs
you peeks in.

</details>

<details>
<summary>What the menu bar can say (with the stack off)</summary>

One thing at a time, the first that applies:

1. "Landing page needs you", "has a question", "has a plan", "Claude can't get in", or "3 need you"
2. A sound wave while you talk, then "Thinking"
3. "Landing page is done" or "hit its limit", for 5 seconds; "stopped" stays until you look
4. "Claude has 8% left", once, for 8 seconds
5. The name of the one agent at work, with a dot for each step of its plan

A right-click has Talk, Hush, the choice between stack and menu bar, Settings and Quit.

</details>

<details>
<summary>Every setting</summary>

| Setting | What it does | At first |
| --- | --- | --- |
| **Lively** | Boop writes its own words, with the personality you pick. Once on, it moves under **More**, and that row says "Lively is on" | On, if you have Claude Code or Codex |
| **Show my agents** | On the side, or in the menu bar only | On the side |
| **Agents** | Connect, repair or disconnect Claude Code and Codex. **Codex approvals** | Codex approvals are off |
| **Volume** | 0 to 10, for the Mac and the board | 6 |
| **Name and colour** | Rename it, once a week (as often as you like in setup). Eight colours: blue, ocean, indigo, berry, forest, slate, graphite, pearl | Mochi, and blue |
| **What Boop knows** | Its notes about you, **Learns at night**, your city for the weather | Learns at night is on |
| **Mail and calendar** | Which calendars, reminders and mail Boop tells you of | All, once macOS lets it |
| **More → Board** | Connect, update or unpair the board | |
| **More → In the world** | Join or leave | On after setup |
| **More → Where Boop sits** | Lets it look toward your screen and follow your pointer | Not set |
| **More → Voice key** | Your ElevenLabs key, kept in the Keychain. Lively only | None |
| **More → Open at login** | | On after setup |
| **More → Report a bug** | Makes a file you can read, then opens an email. You send it, or you don't | |
| **More → Uninstall** | Takes the hooks out and quits. Boop's memory stays unless you delete it | |

In debug mode there is one more: **Boop on this Mac**, its body in a small window.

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

## <a id="setup"></a>Meeting Boop for the first time

Setup is five short steps, and everything is already on. You can press Next all the way to the
end. If you don't want something, you turn it off. Things that belong together share one row, with
"Choose" for the parts.

macOS asks its own questions one after the other, when you press Next on step 4. A "no" is fine:
that row says so and offers its place in System Settings, and Next goes on. Nothing goes to the
world before "Let's go!". Then the window shrinks into the menu bar, and the new face there blinks
twice.

| Picture | What it shows |
| --- | --- |
| <img src="../media/setup-hello.png" width="260" alt="The first page: Boop in front of deep blue says Hi! I'm Mochi, over a name and eight colours"> | **Step 1.** Hello. |
| <img src="../media/setup-manner.png" width="260" alt="Lively and Standard side by side, with a line each one says, and seven personalities under Lively"> | **Step 2.** Lively or Standard. |
| <img src="../media/setup-helps.png" width="260" alt="Three rows, all on: watch your agents, help with your day, talk with you"> | **Step 4.** What it does. |

<details>
<summary>The five steps</summary>

| Step | What happens | If you change it |
| --- | --- | --- |
| 1. Hi! I'm Mochi. | A name and a colour, both filled in | Type another, or pick another |
| 2. How should I be? | Lively, with the Classic personality. It says it uses a tiny bit of your plan | Another personality, or Standard. With no Claude Code or Codex it is Standard, and says what Lively needs |
| 3. This is where I live | The app and the sidebar | Just the app. "Connect" is for people with the board: only then does it ask for Bluetooth |
| 4. This is what I do | Watch your agents, help with your day (meetings, reminders, new mail) and talk with you | Turn a row off, or "Choose" to turn off a part |
| 5. Mochi is all set! | What is on, what is off with "Turn on", the world, and opening at login | Turn either off |

</details>

## <a id="ui-ideas"></a>The ideas behind the look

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
  so they never turn. The stack and the menu bar stay black, as the board is.
- **One typeface,** SF Pro Rounded, at every size.
- **Few boxes.** Rows run the full width with a hairline between them, and only an offer or a
  choice has a box. The chosen one of a few words is a soft capsule. A row that needs you is amber
  from edge to edge.
- **Small Boops say something.** One is at its desk only when its agent is at work.
- **Each page has one strong button,** and a page with nothing to say says nothing.

## <a id="ui-words"></a>How it talks to you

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
| Sends a helper | "helper at work" | "subagent" |
| Is quiet for a while | "thinking" | an empty line |
| Fails | "tests failed", in clay | an exit code |

A phrase stays for at least a second, so the line never flickers.

Names in Chinese, Japanese and Korean (登录测试, 日本語のバグ, 배송 확인) show everywhere a name can: the top
line, the row, the list and the signs. The [fonts](../../firmware/README.md#display-text) are
shared by every build of the screen. Boop's own words and voice are in English.

In code and docs, one idea has one word: [words.md](../words.md).

</details>
