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
  T["The AI<br/>your own Claude Code or Codex"] -->|its words and memory| M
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
3. **Meet Boop.** Setup is six short steps with everything already on: press
   Next, and turn off what you don't want. On "Where should I live?", pick
   My gadget, press Next, and tap Boop's screen when it asks. Then it lives in the menu bar.
   Restart open agent sessions, so they pick up Boop's hooks.

Then tap the screen to poke it. Press BOOT while an agent waits for you
and it opens that agent on the Mac; with nobody waiting, BOOT pokes it
too.

**No board?** Skip step 1, and in step 3 just press Next. Boop then lives on
your Mac: in the menu bar, and as one small Boop for each agent at the edge of
your screen. It speaks from the Mac's speakers, from the start. Got a board later? Pick My gadget at the top of Settings.

### Words of its own

In **Lively**, an AI writes what Boop says. It is the way to use Boop, and
setup picks it if you have Claude Code or Codex. It needs no new key or account.
**Standard** is the fallback, with recorded lines:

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

Boop never opens your files. It never sends the commands that run, their
output, your keystrokes, or any app's name, window title, mail subject, sender
or meeting title. It has no account and no analytics.

What does leave is a short list:

- **Your own coding agents** get a brief on Boop, with its notes about you.
  In Lively, short pieces of your prompts and your agents' answers go there
  too, so that Boop can write its own lines. Once a night, one question tidies
  its memory.
- **The world**, if you leave it on in setup, gets your Boop's name, level,
  UTC offset and a few counts. **Open-Meteo** gets a rough place, for the weather.
- **Only if you do it yourself:** ElevenLabs gets the lines to speak, with your
  key, and we get a bug report that you email.

[What leaves your Mac](documentation/product.md#privacy) has every destination,
exactly what it gets, how to stop it, and how to make Boop forget.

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

- **[What to expect from Boop](documentation/product.md)**: how it behaves,
  what you see, what it notices and what leaves your Mac
  ([as a designed page](https://htmlpreview.github.io/?https://github.com/Mellow-Machines-Lab/buddygotchi/blob/main/documentation/product.html)).
- **[How Boop is built](documentation/architecture.md)**: an event followed to
  the screen, and the decisions behind it
  ([as a designed page](https://htmlpreview.github.io/?https://github.com/Mellow-Machines-Lab/buddygotchi/blob/main/documentation/architecture.html)).
- **[documentation/](documentation/README.md)**: every other reference.
- **[characters/CHARACTER.md](characters/CHARACTER.md)**: what a
  character pack holds.
- **[characters/DEMOS.md](characters/DEMOS.md)**: how to write and
  record a demo, and play it in the browser, on a board or with a real
  agent.
