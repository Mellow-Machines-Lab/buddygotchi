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
- 📦 **Shows every agent** as a small Boop under its desk. Its button opens the next one on the Mac: whoever needs you, then the one that finished last.
- 👉 **Pokes back** when you tap it, and answers when you hold its button and talk.
- 💭 **Dreams about your day**, and tells you the dream when you come back.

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

```mermaid
flowchart LR
  A["Your agents<br/>Claude Code, Codex"] -->|hooks, report only| M["The Mac app<br/>rules, mood, memory"]
  M -->|what to show and say| B["The board<br/>or your screen"]
  B -->|your touch and voice| M
  T["Your own Claude Code or Codex"] -.->|words, optional| M
```

For example, Claude asks to run `git push`:

1. Its hook tells the Mac app, which sends the board one short message.
2. The board turns amber, knocks, and says "needs your OK" with the thread's
   name.
3. You press Boop's button. That thread opens on your Mac.
4. You answer there, in Claude. Boop says thanks and goes back to its desk.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="documentation/media/popover-dark.png">
    <img src="documentation/media/popover-light.png" width="560" alt="Boop's window on the Mac: an agent that needs you, in amber, and every other agent; beside it, Boop's own page with its level and today's XP">
  </picture>
</p>

## The character

Boop is the engine, and a character is who lives on the board. There is one:
**[the gel slime](characters/boop/)**. It is overconfident, theatrical and
easily wounded, and always on your side. How a character is made is in
[characters/CHARACTER.md](characters/CHARACTER.md).

## Get started

### What you need

| You need | Why |
| --- | --- |
| 💻 **A Mac** | macOS 14 or later, with Command Line Tools 26 or later (`xcode-select --install`): Swift 6.2 and the macOS 26 SDK |
| 🐍 **A newer Python** | For flashing the board, unless you already have PlatformIO's `pio`: `brew install python` ([why](firmware/README.md#build-and-flash)). PlatformIO installs itself |
| 🟨 **A board** | The one below, and a USB cable that carries data. With none, Boop lives on your Mac (No board?, below) |
| 🧰 **Emscripten and Node 22+** | `brew install emscripten node`. Emscripten builds the board's firmware for the Mac. Node runs the page's tests. |
| 🤖 **Claude Code or Codex** | The agents Boop watches. One of them can also write Boop's words (Words of its own, below) |

### Supported board

| Board | Screen | Touch | Connects over |
| --- | --- | --- | --- |
| **Waveshare ESP32-S3-Touch-AMOLED-2.06** | 2.06" AMOLED, 410×502 | Capacitive | Bluetooth, USB |

Pins, parts and quirks are in [the firmware's README](firmware/README.md).

### Three steps

Clone this repository with its submodules, and run everything from its
folder:

```sh
git clone --recurse-submodules https://github.com/Mellow-Machines-Lab/buddygotchi.git && cd buddygotchi
```

1. **Flash it.** Plug the board in over USB and run `make flash`. The first
   time, it installs PlatformIO and the ESP32 toolchain inside the checkout,
   which takes a few minutes. A `pio` already on your `PATH` is used instead.
2. **Run it.** From your own terminal, run `make bundle`, then
   `open .build/Boop.app`. The first build takes a few minutes.
3. **Meet Boop.** Setup is five short steps with everything already on: press
   Next, and turn off what you don't want. On "This is where I live", press
   Connect and tap Boop's screen when it asks. Then it lives in the menu bar.
   Restart open agent sessions, so they pick up Boop's hooks.

Then tap the screen to poke it. Press BOOT while an agent waits for you
and it opens that agent on the Mac; with nobody waiting, BOOT pokes it
too.

**No board?** Skip step 1, and in step 3 just press Next. Boop then lives on
your Mac: in the menu bar, and as one small Boop for each agent at the edge of
your screen. You can connect a board later, in Settings → More → Board.

### Words of its own

Boop is whole with no key and no account. There is one big choice, which setup
offers and Settings keeps. Lively is picked for you if you have Claude Code or
Codex:

| | Standard | Lively |
| --- | --- | --- |
| **Needs** | Nothing | Claude Code or Codex, signed in. It runs on your plan |
| **Words** | Recorded ones, picked by rules on your Mac | Its own, about what you and your agents do |
| **Personality** | Classic | The one you pick: Classic, Menace, Softie, Grump, Hype Man, Smart Mouth or Drill Sergeant |
| **Voice** | Recorded | Recorded, or a live one with your ElevenLabs key (Settings → More) |

### Following an agent

**Settings → Agents** says when Boop last heard from each agent since it
opened. If it still says "nothing heard yet", start a fresh turn. Codex may
ask you to review a changed hook in `/hooks`.

- **Codex approvals are off until you turn them on.** Codex's permission event
  can come before its automatic review, so Boop can't tell from it whether you
  are really needed. In **Settings → Agents**, turn on **Codex approvals** and
  allow Boop under Accessibility in System Settings. Boop then looks for
  "Needs approval" in the Codex app's sidebar, so keep one Codex window open
  with its sidebar showing. It never reads the chat or answers for you. A
  hidden thread, two threads with one name, and the Codex CLI are not seen.
- **Codex Desktop chats** that were already running when Boop opened show
  too, once Codex is connected. Boop reads recent
  turn IDs, times, status and tool types on your Mac, and skips message and
  command text. Those chats earn no XP and raise no alerts.
- **Cloud sessions are not seen,** because they run no hooks on your Mac.

### Everyday commands

| To | Run |
| --- | --- |
| Flash the firmware (over USB) | `make flash` |
| Build `Boop.app`, to open from Finder or put in Applications | `make bundle` (then `open .build/Boop.app`) |
| Work on Boop: the debug app (`TOOLS=1` opens the studio and the live dashboard beside it) | `make dev` ([CONTRIBUTING.md](CONTRIBUTING.md)) |
| Watch a demo: pick one and where it plays (the browser, a board, or an agent) | `make demo` ([characters/DEMOS.md](characters/DEMOS.md)) |

Start `make dev` from your own terminal: macOS stops anything that uses
Bluetooth from an editor's or an agent's shell. Debugging and the brain's
evals are in [CONTRIBUTING.md](CONTRIBUTING.md).

## What leaves your Mac

Boop never opens your files, and never sends the commands that run or their
output. In Lively, a command or a file name in what you or the agent wrote can
be sent (below). Never sent: your keystrokes, or any app's name, window title, page
address, mail subject, sender or meeting title.

This is everything that does leave, and what turns it on:

| Goes to | When | What |
| --- | --- | --- |
| **Your coding agent** (its provider) | As an agent's session starts, and its mood again each time the agent tells Boop its `status` | Who Boop is, its mood, and the notes in `MEMORY.md`, so the agent can offer Boop a line. In Lively, also your last three days: the hours you were there, up to three projects, what kept failing and where you sounded fed up |
| **Your own Claude Code or Codex**, for the dream | Once a sleep, or at once after two days with no dream, if you have either tool and **Learns at night** is on. It is on until you switch it off in Settings, or pick Standard in setup | The memory, the day's notes, and the day's lines: what agents did, by project and outcome, what kind of thing each prompt asked for and how it sounded, with a word or two of it ("still broken"), and what you said to Boop |
| **Your own Claude Code or Codex**, for Boop's words | Only in **Lively** | A short text at each moment worth words (below) |
| **ElevenLabs** | Only in **Lively**, with your key | Each line Boop says out loud, as text. A line may name a project |
| **The world of buddies** | Only once you join. Setup's last step has it on, and it starts when you press "Let's go!", unless you switch it off there. "In the world", under More in Settings, switches it off. The World tab also reads the public list (below) | Your buddy's name, colour, level and days in a row; your offset from UTC, which others see as its place and time on the globe; one word for what it does (coding, testing, idle…); and counts: turns, tests passed, ships, lines changed, XP. Also the waves you send, and which buddy's page you open |
| **Open-Meteo**, for the weather | Once the world has guessed your city, or you type one | A typed city's name once, to find it. Then coordinates every 15 minutes: the typed city's, or the guess's to about 10 km |
| **The people who make Boop** | Only if you email a bug report yourself | The zip that Boop made and showed you |

Boop can also ask your own Claude Code how much of its limit is left. Claude
Code gets that from its maker, as when you look at its usage yourself. Boop adds
nothing to it, and never sees your sign-in. It does this in Lively with Claude
Code, or once you switch on **Warn when Claude runs low** in Settings, under Agents. Codex's
is read from its logs on your Mac: the percent and the times, nothing else.

The first line of an agent's reply shows on your Mac as it finishes. It goes to
no board and is not kept.

### In Lively

At a moment worth words, Boop sends a text to the agent tool you picked, on
your plan. So it goes to the provider that already has your prompts. The
session has no hooks and none of your MCP servers. In Claude Code it has no
tools; in Codex it is read-only. The text holds:

- **What happened,** in lines like `claude started turn 1 on "landing".`
- **What the turn was about:** the first 160 characters of your prompt and up
  to 300 of the agent's last message. At a turn worth words (a long one, a
  third failure in a row), up to about 2,300 characters in all, with the
  agent's own steps, result and recap.
- **What you said to Boop** while you held its button, cut to 300 characters,
  and the last things you said on your last day with it.
- **Plain facts of your day:** that you're on a call, the kind of app in front,
  how many messages came, that a meeting runs, the weather.
- **Boop itself:** its personality, its mood, the notes in `MEMORY.md`, those
  no dream has read yet, and the last days' moods, with any words of yours they quote.

Anything shaped like a key or a password is taken out first, and so are blocks
of code. A command or a file name inside a sentence stays. Boop keeps the text of your prompts in neither its transcript nor its
memory. It keeps only its reading (a fix, frustrated, in a sentence) and a
short phrase that shows the tone, such as "still broken".

### The dream

While Boop sleeps, it asks your agent tool one question: to write its memory
again. After two days with no dream, it asks at once, even while you work. It
uses the tool Boop thinks with, or in Standard the first it finds, on your
plan. Claude Code runs its biggest model, and Codex the one you set for your
own work. It runs with no tools and no hooks. With no agent tool, nothing is
asked and your notes stay as they are. Recently still gets a line for the day,
which Boop's own code writes.

### The world, the weather and bug reports

- **The world** tells your buddy apart by a random id and key, and nothing
  about you. It sees no name of yours, project, code or words. Switch it off
  and the server deletes your buddy, as soon as it can be reached. Otherwise it
  forgets your buddy 30 days after the last time it was sent
  ([internal/world/README.md](internal/world/README.md)). The World tab reads
  the league while it is open. That request sends nothing about you, but the
  server sees your IP address. Once you say no, in setup or on the tab, or
  leave, the tab asks for nothing. A Boop from before setup asked about the
  world can read it until you answer.
- **The weather** request names only Boop, with no account and no cookie.
  Open-Meteo sees your IP address, as any site does. The guess is the city
  the world's server sees your IP address in, and the server doesn't keep it.
  Type your own in Settings, under "What Boop knows"; empty, it's the guess
  again. The guess stays when you leave the world, so the weather goes on.
- **A bug report** (Settings → More, or ⌘B on the window's main page) is a zip
  made on your Mac. Boop shows it in Finder and opens an email for you to
  attach it to. It holds:
  - what you wrote, and how to reach you if you said
  - Boop's logs and settings, without your city or your alert choices
  - its memory with the older copies, and the numbers it keeps: XP, closeness
    and your usual
  - three days of what Boop saw: project folder names, tool names, short
    phrases from your prompts, and what you said to Boop
  - macOS's crash reports for Boop, and your Mac's model, macOS version,
    language and offset from UTC

  It holds no key, no password and none of your files.

### What stays, and how to forget it

Boop's memory is in `~/Library/Application Support/Boop`: `MEMORY.md`, the
day's notes, and two files of counts. One of them, `memory-days.json`, also
keeps some of what you said to Boop. Neither file is sent, but for a bug report
and, in Lively, the last three days as counts (above). `Boop --counts` prints a
summary with no words, which you may choose to send.

**Forget everything** clears You, Your work and Recently, the day's notes, the
older copies of `MEMORY.md`, and the words, hours and threads kept for each
day. These stay:

- You and Boop, with plain counts of your care and your time here
- your usual (how long your turns and breaks are, when you start and stop)
- Boop's moods, closeness and XP
- the logs, and any bug report you saved

Forgetting one note takes it out of `MEMORY.md`, but not out of its older
copies. The transcript is not memory. It stays for two weeks.

## Uninstall

In Boop's Settings, under More, choose **Uninstall**. Boop takes its
hooks out of Claude Code and Codex (unless another installed app needs
them), stops opening at login, moves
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

- **[documentation/](documentation/README.md)**: how Boop behaves, what you
  see, how it works, everything it can sense and where it stands, one page each. Or
  [all of it as one designed page](https://htmlpreview.github.io/?https://github.com/Mellow-Machines-Lab/buddygotchi/blob/main/documentation/wiki.html).
- **[characters/CHARACTER.md](characters/CHARACTER.md)**: what a
  character pack holds.
- **[characters/DEMOS.md](characters/DEMOS.md)**: how to write and
  record a demo, and play it in the browser, on a board or with a real
  agent.
