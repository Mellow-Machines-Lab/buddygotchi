# Contributing to Boop

Thanks for helping. This file is the short version; the full rules are in
[CLAUDE.md](CLAUDE.md). It's written for coding agents (`AGENTS.md` is a link to
it), but every rule in it applies to people too.

## Build and test

You need macOS 14 or later and Command Line Tools 26 or later
(`xcode-select --install`; `swift --version` says 6.2 or later):
`Package.swift` asks for Swift 6.2, and the prompt's labels import
FoundationModels, which only the macOS 26 SDK has. Xcode 26 works but
isn't needed; the three packages alone need macOS 13. Flashing the board
(unless you already have PlatformIO's `pio`) and the dev tools
(`internal/tools/boopctl`: the dashboard, the day's report, the
simulator's snapshots) also need a newer Python than the Mac's own
(`brew install python`; [firmware/README.md](firmware/README.md#build-and-flash)). The simulator's page and the Mac's mirror of
the board also need Emscripten, to build the firmware for a browser (the
mirror, which the builds make when it's stale), and Node, to test them (`brew install emscripten node`). The
first firmware build downloads the ESP32 toolchain into the checkout,
which takes about five minutes.

The character's pack is here, in `characters/boop/`. Pixel, the second
character, is archived (CLAUDE.md, Repositories). Its generated files
are made again with its own tools: the gel's tables and art with
`node characters/boop/tools/slimegen/slimegen.mjs` (`--check` only
checks they're fresh), the voice with
`python3 characters/boop/tools/voicegen/voicegen.py`.

`agent-hooks/` and `mellowharness/` are packages kept in this repository,
as `linkkit/` is (CLAUDE.md, Repositories).

```sh
make dev                   # the debug app, with the simulator, the studio and the live dashboard
make bundle                # Boop.app as it ships, in .build/Boop.app
make bundle INTERNAL=1     # the internal build, with the simulator in a window of its own, in .build/internal/Boop.app
make -C internal build     # the Mac app, the dev tools and the hook client
make -C internal check     # the tests that need no board: the Swift, firmware and tools' tests, the goldens, the mirror
make -C internal boards    # the board's firmware, as CI builds it
make -C internal test      # Boop's Swift tests, then each package's
make -C internal sim-test  # the simulator: its core on the Mac, and in a browser's WebAssembly
```

The root `Makefile` has only what you run day to day; everything else,
the tests and the tools agents use to check their work, is in
`internal/` ([internal/README.md](internal/README.md)).

One thing that will surprise you:

- **Jev runs (`boopdev eval`) need your own key** in `BOOP_JEV_KEY`.
  `--brain scripted` runs the whole pipeline without one. To use the key
  you saved in Boop's Settings:

  ```sh
  BOOP_JEV_KEY=$(security find-generic-password -s com.boopcomputer.boop -a jev -w) .build/debug/boopdev eval
  ```

## Debugging and evals

| To | Run |
| --- | --- |
| Run Boop and print everything it sees and decides, with the simulator window inside, the studio and the live dashboard open | `make dev` |
| Go through the first launch's onboarding again, without touching your Boop | `make dev FRESH=1` |
| Show Boop with no board: onboarding's "No board? Use the simulator window" makes it Boop's body | `make dev FRESH=1` |
| Give someone without a board a Boop to try: the internal build, whose onboarding offers the simulator in a window of its own | `make bundle INTERNAL=1`, then zip and send `.build/internal/Boop.app` |
| See what it did on a day, and why (`--date YYYY-MM-DD`) | `internal/tools/boopctl day --state-dir ~/Library/Application\ Support/Boop-dev` |
| Check the brain against the eval scenarios (needs `BOOP_JEV_KEY`, above) | `.build/debug/boopdev eval` ([which level](internal/EVALS.md#2-running-them); `make eval` is the full one) |

`make dev` runs the debug app on a folder of its own,
`~/Library/Application Support/Boop-dev`, beside your everyday Boop: it
hears your agents' hooks too (the everyday Boop installs them; this one
never changes them, nor the login item), and keeps a Jev key of its own,
which you give it once in its Settings. It starts on your board over
Bluetooth; its Settings has a **Simulator** row, whose switch makes the
simulator window Boop's body and back, and onboarding offers the window
when there's no board. The choice is kept from launch to launch, and on
the simulator it never uses Bluetooth. Only one Boop can have the board,
so use the simulator or quit the everyday Boop. Ctrl-C stops the app, the
studio's server and the dashboard.

`make bundle INTERNAL=1` builds the internal build: Boop.app with what's
ours and not for buyers, for now the simulator, the board's firmware in a
window of the app's own. Its body is the board until you choose the
simulator, in onboarding ("No board? Use the simulator") or Settings'
Simulator row, and the choice is kept from launch to launch; on the board
it's the app as it ships. To give it to someone without a board, zip
`.build/internal/Boop.app` and send it. It's signed ad hoc until there's
a Developer ID, so the first time macOS refuses to open it: they choose
Open Anyway in System Settings → Privacy & Security. It's the real app,
so it installs its hooks into their Claude Code and Codex.

The dashboard shows the face, Boop's mood and memory, its automatic
Moments and the ones Jev decided, with the CONTEXT Jev last read. It can
force a mood or a Moment, and `d` dreams at once, so the dream and its
write show in seconds; `D` previews them and keeps nothing. `b` saves a bug
report, as ⌘B on the popover does, and with Boop on the simulator a
report gets the board's screen too.

How each level of checking works, from unit tests to the board, is in
[internal/VERIFICATION.md](internal/VERIFICATION.md).

## The packages

`linkkit/`, `agent-hooks/` and `mellowharness/` are Swift packages of
their own, kept in this repository ([CLAUDE.md](CLAUDE.md#repositories)).
Each builds and tests alone (`swift test` in its folder), names nothing
of Boop, and changes in the same commit as Boop's side of a change, with
its own docs.
