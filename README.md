<p align="center">
  <img src="documentation/media/boop.gif" width="440" alt="Boop's face on the board: napping, working along, an amber 'Claude needs you' screen, running tests, then a trophy for a big finish">
</p>

<h1 align="center">Boop</h1>

<p align="center">
  <b>A little creature for your desk that keeps an eye on your AI coding agents.</b>
</p>

<p align="center">
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-black?logo=apple">
  <img alt="Swift 6.2 or later" src="https://img.shields.io/badge/Swift-6.2%2B-F05138?logo=swift&logoColor=white">
  <img alt="ESP32" src="https://img.shields.io/badge/board-ESP32-E7352C?logo=espressif&logoColor=white">
  <img alt="MIT licence" src="https://img.shields.io/badge/licence-MIT-blue">
</p>

You've got three Claude sessions and two Codex threads going, and one of
the Claude sessions has been waiting on you for ten minutes. Boop noticed.

- 💤 **Naps** while no agent is open.
- ⌨️ **Works along** while they work: tests, the terminal, planning.
- 🟧 **Lights up amber** and knocks when Claude Code needs your approval, and says who.
- 🏆 **Celebrates** a finish that earns it, and grumbles at a failed test (never at you).
- 📦 **Counts who's done** under its face, and its button hands you the next one: whoever needs you, then the agent that finished last, at its thread on the Mac.
- 👉 **Pokes back** when you tap it, and answers when you hold its button and talk.
- 💭 **Dreams about your day**, and tells you the dream when you come back, and gets sleepy at night.

It has moods of its own, and there's no reset button. It only watches:
it never approves, denies or blocks anything an agent does.

> **Would you like a ready-made Boop?** The software is free and stays MIT.
> If you'd rather not flash a board yourself,
> [let us know →](https://tally.so/r/ZjprM5?src=readme)

<p align="center">
  <img src="documentation/media/moods.gif" width="720" alt="Boop in eight of its faces, each labelled">
</p>

A menu-bar app on your Mac does the thinking, and a cheap ESP32 board
with a screen is the body:

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="documentation/media/popover-dark.png">
    <img src="documentation/media/popover-light.png" width="560" alt="Boop's menu-bar popover: every session and what it's doing, then a 'needs you' card naming who's waiting">
  </picture>
</p>

## The character

Boop is the engine; a character is who lives on the board. There is one,
and its pack is in this repository:

| | Character | Board |
| --- | --- | --- |
| <img src="documentation/media/boop.gif" width="260" alt="The gel slime on the AMOLED board"> | **[The gel slime](characters/boop/)**: a gel slime, Boop's own. Overconfident, theatrical and easily wounded, and always on your side | Waveshare ESP32-S3-Touch-AMOLED-2.06 |


## Get started

### What you need

| You need | Why |
| --- | --- |
| 💻 **A Mac** | macOS 14 or later, with Command Line Tools 26 or later (`xcode-select --install`): Swift 6.2 and the macOS 26 SDK |
| 🐍 **A newer Python** | For flashing the board, unless you already have PlatformIO's `pio`: `brew install python` ([why](firmware/README.md#build-and-flash)). PlatformIO installs itself |
| 🟨 **A board** | The one below, and a USB cable that carries data. With none, Boop can live on your screen (No board?, below) |
| 🧰 **Emscripten and Node 22+** | `brew install emscripten node`. Emscripten builds the board's firmware for the Mac. Node captures Boop's poses for Fleet and Focus on your screen. |
| 🔑 **A Jev key** | Optional. Boop's own rules always pick how it reacts, on your Mac, with the same moods and the same celebrations. [Jev](https://docs.typesafe.ai/api), TypeSafe's small hosted model, can pick a finer mood, face, reply or word on top, when it answers in time. It needs a key from TypeSafe, which may cost money. In Boop's Settings, choose Lively under Standard or Lively, and add the key there |

### Supported board

| Board | Screen | Touch | Connects over |
| --- | --- | --- | --- |
| **Waveshare ESP32-S3-Touch-AMOLED-2.06** | 2.06" AMOLED, 410×502 | Capacitive | Bluetooth, USB |

The AMOLED runs the gel slime.

Pins, parts and quirks are in [the firmware's README](firmware/README.md).

### Three steps

Clone this repository with its submodules, and run everything from its
folder:

```sh
git clone --recurse-submodules https://github.com/Mellow-Machines-Lab/buddygotchi.git && cd buddygotchi
```

1. **Flash it.** Plug the board in over USB and run `make flash`. It
   finds the board, and fetches the character's pack the
   first time. The first time, it installs PlatformIO
   and the ESP32 toolchain inside the checkout, which takes a few
   minutes; a `pio` already on your `PATH` is used instead.
2. **Run it.** From your own terminal, run `make bundle`, then
   `open .build/Boop.app`. The first build takes a few minutes, then
   Boop says hello in a window of its own.
3. **Meet Boop.** It walks you through what it does, gets a name, finds
   its body on your desk (tap its screen when it asks), shows you how to
   use it, and connects your agents.
   Then it lives in the menu bar. Restart open agent sessions so they
   pick up Boop's hooks.

Then tap the screen to poke it. Press BOOT while an agent waits for you
and it opens that agent on the Mac; with nobody waiting, BOOT pokes it
too.

**No board?** Skip step 1, and in step 3 choose "No board? Put me on your
screen". Boop's body is then a small board on your Mac's screen, the size
of the real one, running the board's own firmware: the same faces, voice
and touches, and its eyes follow your pointer from where it sits. Click
its screen to poke it, press the button on its side for BOOT, drag it by
its case to carry it, and right-click it for more
([simulator/README.md](simulator/README.md), On your screen).

Right-click Boop or open the menu bar and choose **Settings…**. Both open
the same window. The menu bar keeps the **Now**, **Boop** and **World**
tabs. You can also open the same two views from **Settings → My Boop**.
**Boop** shows mood, level, XP, streaks, medals and memory. **World**
shows the daily and weekly leaderboards, buddy profiles and gestures.
Opening My Boop alone does not fetch the leaderboard.

**My Boop** also has the name, color, how to address you, Standard or
Lively, and App & Privacy. **Sound & Display** has volume,
Talk, the alert sound and **Show Boop** to switch between the Mac and a
physical board. **Cuss** allows strong language in reactions and spoken
mail alerts. It keeps the previous general swearing preference. Leave it
off for clean language, or choose **Ding only** to silence personal alert
speech. **Connections** has your agents, Apple Mail, Calendar, Reminders
and morning briefing. Each app asks for access separately when you connect it.

**Which character.** A clone runs Boop's own character, the gel slime,
on the AMOLED board ([characters/CHARACTER.md](characters/CHARACTER.md)
§2).

### Following an agent

In **Settings → Connections**, the last hook time tells you when Boop last
heard directly from each agent since launch. Try a fresh turn if it still
says “waiting for activity.” Codex may ask you to review a changed hook in
`/hooks`. Codex can send a permission hook before automatic review. Boop
ignores that signal for alerts and never thanks you for an automatic approval.

On Mac, turn on **Connections → Codex → Manage → Desktop approval alerts**
and allow Boop in **System Settings → Privacy & Security → Accessibility**.
This is a separate opt-in. With a single Codex window open, keep the thread
visible in its sidebar. Boop checks for **Needs approval** twice, about a
second apart. It pairs the complete title with one active Desktop thread
using the local Codex title index. Hidden rows, duplicate titles, CLI
sessions and recovery-only chats cannot start an approval alert. This
reader never opens a chat, reads its messages or answers a request.
**Needs input** questions continue to use the normal hook, even with
this switch off.

Under **Connections → Codex**, **Show chats already in progress** is
selected when you set up a new connection. Clear it before connecting if
you prefer. Existing installations and repairs keep your choice. With
the option on and Codex hooks installed, Boop checks recent local turn IDs, times,
status and tool types. If the local index lags behind, it scans a bounded
part of the corresponding session file for those events. The recovery
reader skips message and command text. The activity can change Boop's
pose and session count. It earns no XP and triggers no approval or finish.
A stopped turn clears, and two minutes without fresh evidence clears a
recovered pose. Cloud sessions and older history with no current work
stay out. Turn the switch off to stop reading this data.

### Everyday commands

| To | Run |
| --- | --- |
| Flash the firmware (over USB) | `make flash` |
| Build `Boop.app`, to open from Finder or put in Applications | `make bundle` (then `open .build/Boop.app`) |
| Work on Boop: the debug app (`TOOLS=1` opens the studio and the live dashboard beside it) | `make dev` ([CONTRIBUTING.md](CONTRIBUTING.md)) |
| Watch a demo: pick one and where it plays (the browser, a board, or an agent) | `make demo` ([characters/DEMOS.md](characters/DEMOS.md)) |

Start `make dev` from your own terminal: macOS stops anything that uses
Bluetooth from an editor's or an agent's shell. No board? `make dev FRESH=1`
and onboarding's "No board? Put me on your screen" gives it a body there. Debugging and the brain's
evals are in [CONTRIBUTING.md](CONTRIBUTING.md).

## What leaves your Mac

To the world of buddies: your buddy's name,
its level, its days in a row and its colour, your offset from UTC (not your country or time zone),
what it's doing in one word (coding, testing, shipping, waiting, idle,
asleep), and counts: turns, tests passed, ships, lines changed, and today's
XP. Other buddies see these in the weekly league, on the Today board and on your buddy's card,
with its week's XP, its place and its medals. A random id and key, made when it joins, tell your buddy apart; nothing
about you does. The world server keeps it while your buddy sends, and
forgets it 30 days after the last, or at once when you leave the world
(internal/world/README.md). Nothing goes before onboarding's world screen,
and nothing with the world off: then you can still look at the world, but
you aren't in it and nobody can boop you. Your name, projects, code, what
you say and Boop's memory never go.

To Jev, nothing unless you choose Lively in Settings and add a Jev key. Without them, Boop's rules decide on your Mac and nothing goes anywhere. With one, each time Boop thinks, it
sends TypeSafe a short text: what's been happening, in lines like
`claude started turn 1 on "landing".`, and Boop's personality, mood and
memory (MEMORY).
Your prompts don't: Boop reads each one on your Mac, after taking out
anything that looks like a key or a password, and sends only what it
made of it (a fix, frustrated, in a sentence) and up to three short
phrases of yours, such as "still broken". The agent's last message is
read the same way, and only what Boop made of it goes (it's done, it
couldn't finish, it asks you something, apologetic) with up to three
of its phrases, such as "absolutely right". On macOS 26 with Apple
Intelligence on, Apple Intelligence reads them; otherwise Boop only
counts them (how long, whether you said Boop's name, a "please", a
"sorry"). One thing in your own words goes, cut to 300 characters:
what you say to Boop when you hold its button. Your files, commands and
tool output never do.

Your coding agent is
told who Boop is, its mood and the notes in `memory.md` as its session
starts, so it can offer Boop a line in its own voice; that goes into the
agent's context, and so to its provider. The lines and the note it hands
back stay on your Mac.

Full voice is a part of Lively, Settings' second choice. In Lively, the same
brief also carries the last three days as counts (when you were here, how
many turns, the project you were mostly on), the dream asks your agent for
tomorrow's lines from the same facts, and each line Boop says out loud is
sent as text to ElevenLabs to be spoken: a line may name a project.

In **Settings → My Boop → Lively services → Manage**, **Saved** means the key is in Keychain.
Choose **Check APIs** to try the configured services. Jev gets a sample
question and ElevenLabs gets “Hi!” for a silent audio check. These tests
can cost credits. Neither gets your chat during the check. **Ready** means
both services answered. The first time both succeed with this setup,
the sparkle lights up and Boop celebrates on screen. With Reduce Motion,
you see a still message. Tap the sparkle inside the Mac screen to see
the mode for three seconds. One outlined sparkle means Standard. A cluster
of sparkles means Lively. Tap again to close. In Lively, the label and
the overview badge show which service
Boop used in the last five minutes. Click the overview badge to check the
last decision and live line. An ordinary tap or a recorded greeting can stay entirely local.

At each dream, while that switch is on, Boop
asks your own Claude Code or Codex the dream's small questions, on your
plan: what you said to Boop since the last dream and the notes it may
keep go to that agent's provider, the one that already has your prompts.
It runs with no tools and no hooks, keeps no session, and never runs
while a turn of yours does. Off, Apple Intelligence on your Mac asks them,
or code alone.

The notes and day lines in `memory.md` go to Jev as MEMORY with each
request, with any words of yours and project names they quote, and a note's
short line may go as an option for a sign. The digest of each dream
stays on your Mac: `memory-days.json`, beside `memory.md`, holds the counts
of each dream and what you said to Boop, up to 60 dreams, with the notes the
dreams wrote and their short lines. `daily-counts.jsonl`, beside it, holds a
row a day of numbers only (touches, needs-you times…). Nothing sends
it: `Boop --counts` prints a summary with no words, threads or notes, which
you may choose to send.

A bug report goes only if you email it yourself. "Report a bug"
(**My Boop → App & Privacy** or ⌘B in the popover) makes a zip on your Mac, shows it in Finder and opens
an email to the people who make Boop for you to attach it to; Boop sends
nothing. The zip holds what you wrote and a snapshot: Boop's logs and
settings, its memory (`memory.md` and the files beside it), macOS's crash
reports for Boop, and the last three days of what it saw, with the names
of your project folders and tools, short phrases from your prompts and
what you said to Boop. No key or password is in it, and none of your
files. The window says this before it makes one.

Forget clears You, Your work and Recently, and what they came from: what you
said, your hours, threads and tones in the digests, the lines of notes gone,
any note it quoted you in, and older copies of `memory.md`. You and Boop stays,
as do the counts of your care (strokes, pokes, talks) and of how much you were
here (minutes, prompts, turns), which name nothing. The transcript isn't
memory, and stays for its two weeks.

## Uninstall

In **Settings → My Boop → App & Privacy**, choose **Uninstall…**. Boop takes its
hooks out of Claude Code and Codex (unless another app that listens to
them is installed, which keeps them), stops opening at login, moves
`Boop.app` to the Trash and quits. Its memory stays in
`~/Library/Application Support/Boop`, so a Boop installed again
remembers; delete that folder to forget it too.

Without the app, from this folder, this takes the hooks out:

```sh
.build/debug/boopdev hooks remove --home ~
```

Run `swift build --product boopdev` first if `.build/` is gone.

## Built from open packages

Boop stands on small packages that know nothing about it. Each one is
useful on its own:

| | Package | What it does | How it works |
| --- | --- | --- | --- |
| 🪝 | [agent-hooks](agent-hooks/README.md) ([repo](https://github.com/Mellow-Machines-Lab/AgentHooks)) | Tells you what every coding agent is doing, and which one needs you | [ARCHITECTURE.md](agent-hooks/ARCHITECTURE.md) |
| 🧠 | [MellowHarness](mellowharness/README.md) ([repo](https://github.com/Mellow-Machines-Lab/MellowHarness)) | Gives anything a personality with Markdown and multiple choice | [ARCHITECTURE.md](mellowharness/ARCHITECTURE.md) |
| 📡 | [LinkKit](linkkit/README.md) (in this repository for now) | Links your Mac app to a little gadget, over Bluetooth or USB | [ARCHITECTURE.md](linkkit/ARCHITECTURE.md) |

## Learn more

- **[The wiki](https://htmlpreview.github.io/?https://github.com/Mellow-Machines-Lab/buddygotchi/blob/main/documentation/wiki.html)**:
  the whole project on one page: what Boop is for, how it behaves, the
  screen's design rules, how it is built, and where it stands.
- **[characters/CHARACTER.md](characters/CHARACTER.md)**: what a
  character pack holds.
- **[characters/DEMOS.md](characters/DEMOS.md)**: how to write and
  record a demo, and play it in the browser, on a board or with a real
  agent.
