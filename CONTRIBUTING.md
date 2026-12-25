# Contributing to Boop

Thanks for helping. This file is the short version; the full rules are in
[CLAUDE.md](CLAUDE.md). It's written for coding agents (`AGENTS.md` is a link to
it), but every rule in it applies to people too.

## Build and test

Use macOS 14 or later and Swift 6.2 or later (Command Line Tools 26,
`xcode-select --install`, or Xcode 26). Flashing the board
(unless you already have PlatformIO's `pio`) and the dev tools
(`internal/tools/boopctl`: the dashboard, the day's report, the
simulator's snapshots) also need a newer Python than the Mac's own
(`brew install python`; [firmware/README.md](firmware/README.md#build-and-flash)). The simulator's page, which
is also the Boop the Mac app shows, needs Emscripten, to build the firmware
for a browser (the builds make it when it's stale), and Node 22+ to run the web
tests (`brew install emscripten node`). The
first firmware build downloads the ESP32 toolchain into the checkout,
which takes about five minutes.

The character's pack is here, in `characters/boop/`. Its generated files
are made again with its own tools: the gel's tables and art with
`node characters/boop/tools/slimegen/slimegen.mjs` (`--check` only
checks they're fresh), the voice with
`python3 characters/boop/tools/voicegen/voicegen.py`.

`agent-hooks/` and `mellowharness/` are submodules, each a repository
of its own: clone with `--recurse-submodules`, or run
`git submodule update --init` in a clone or worktree that has them
empty. A change to one of them is a pull request in its own repository
(CLAUDE.md, Repositories).

```sh
make dev                   # the debug app (TOOLS=1: the studio and the live dashboard too)
make bundle                # Boop.app as it ships, in .build/Boop.app
make -C internal build     # the Mac app, the dev tools and the hook client
make -C internal check     # the tests that need no board: the Swift, firmware and tools' tests, the goldens, the Boop the Mac app shows
make -C internal boards    # the board's firmware, as CI builds it
make -C internal test      # Boop's Swift tests, then each package's
make -C internal sim-test  # the simulator: its core on the Mac, and in a browser's WebAssembly
make -C internal body      # Boop's body on the screen, in its real window, worked as a hand would
```

The root `Makefile` has only what you run day to day; everything else,
the tests and the tools agents use to check their work, is in
`internal/` ([internal/README.md](internal/README.md)).

## Four-client checks

Run `internal/app/tools/check-clients.sh` from the root after initializing
submodules. It builds the app's test runner, then requires all four named
client cases, the Desktop recovery checks, attention and replay. GitHub
Actions runs this check on every branch push and pull request. It checks
each pushed tip. A local hook can check each commit before it leaves your Mac.

To enable it in a single-worktree clone with no existing hooks, run
`git config --local core.hooksPath internal/git-hooks`. In a linked worktree
with worktree configuration already enabled, use `--worktree` instead.
Keep existing hooks and call the scripts from them if you already have some.
If Git uses an older Swift, set `boop.swiftBin` in the same scope to the
directory containing your Swift 6.2+ executable. The hooks build the working
tree, so stage source edits first. The local push check runs for HEAD.
Other refs are checked on GitHub.

## Debugging and evals

| To | Run |
| --- | --- |
| Run Boop and print everything it sees and decides | `make dev` |
| The same, with the Character Studio and the live dashboard open | `make dev TOOLS=1` |
| Go through the first launch's onboarding again, without touching your Boop | `make dev FRESH=1` |
| Show Boop with no board: onboarding's "No board? Put me on your screen" gives it a body there | `make dev FRESH=1` |
| Give someone without a board a Boop to try | `make bundle`, then zip and send `.build/Boop.app`: its onboarding offers the same |
| See what it did on a day, and why (`--date YYYY-MM-DD`) | `internal/tools/boopctl day --state-dir ~/Library/Application\ Support/Boop-dev` |
| Check the brain against the eval scenarios | `.build/debug/boopdev eval` ([how](internal/EVALS.md#2-running-them)) |

`make dev` opens the debug app, **Boop Dev**, on a folder of its own,
`~/Library/Application Support/Boop-dev`, beside your everyday Boop: it
hears your agents' hooks too. It changes them only when you press Connect,
Repair or Remove in its Settings, which also puts this build's hook helpers
in place for both, and never the login item. It keeps a speech key of its
own, which you give it once in its Settings. It starts on your board over
Bluetooth; its Settings has **On your screen**, whose switch gives Boop a
body on the Mac's screen and takes it back to the board, and onboarding
offers it when there's no board. The choice is kept from launch to launch,
and on the screen it never uses Bluetooth. Only one Boop can have the board,
so use the screen or quit the everyday Boop.
Ctrl-C stops the app, the studio's server and the dashboard.

Boop Dev is put together as the release is, by the same script
(`app/tools/assemble.sh`), and macOS asks for its permissions in its own
name. Run `make -C internal dev-cert` once on each Mac: it makes a
certificate that signs every build, so macOS keeps those permissions. With
none, it asks again after a rebuild. What still differs from `make bundle`:

| | Boop Dev | Boop.app |
| --- | --- | --- |
| Build | Debug, for this Mac's chip, with `--debug` | Release, Apple silicon and Intel |
| Name, folder, permissions | Its own | The everyday ones |
| The board's firmware | None, so it never offers an update | Carried |
| Opening at login, repairing the hooks at launch, uninstalling | Never | Yes |
| Your shell's variables | It gets them, but for `PATH` | None |
| Signed by | Your own certificate | Ad hoc, until there's a Developer ID |

**Boop on your screen** is in every build of Boop.app: the simulator,
the board's own firmware, in a small window of the app's own, the size of
a board ([simulator/README.md](simulator/README.md), On your screen). Its
body is the board until you choose the screen, in onboarding ("No board?
Put me on your screen") or Settings, and the choice is kept. To give Boop
to someone without a board, zip `.build/Boop.app` and send it. It's
signed ad hoc until there's a Developer ID, so the first time macOS
refuses to open it: they choose Open Anyway in System Settings → Privacy
& Security. It's the real app, so it installs its hooks into their
Claude Code and Codex. A change to its window, its page or the firmware's
gestures runs `make -C internal body` and `make -C internal sim-test`
([internal/VERIFICATION.md](internal/VERIFICATION.md) L0).

The dashboard shows the face, Boop's mood and memory, its automatic
Moments and the ones the brain decided. It can
force a mood or a Moment, and `d` dreams at once, so the dream and its
write show in seconds; `D` previews them and keeps nothing. `b` saves a bug
report, as ⌘B on the popover does, and with Boop on the simulator a
report gets the board's screen too.

Which file does what in the Mac app is in [app/README.md](app/README.md).
How each level of checking works, from unit tests to the board, is in
[internal/VERIFICATION.md](internal/VERIFICATION.md).

## Working across the repositories

Which repository holds what is in [CLAUDE.md](CLAUDE.md#repositories).

`agent-hooks/` and `mellowharness/` are git submodules: each is a
clone of its own repository, and this one records which commit it's on.
Contributors work in those repositories directly; this one only bumps.

**Setting up.** A fresh clone needs `git clone --recurse-submodules`, and
**every new worktree**, the app's included, starts with both folders
empty: run this in it before anything else, or the build can't find the
packages:

```sh
git submodule update --init
```

To push from a submodule (the owner's, when asked), point it at the SSH
alias that can write to the organisation:

```sh
git -C agent-hooks remote set-url --push origin git@github-fdsa:Mellow-Machines-Lab/AgentHooks.git
git -C mellowharness remote set-url --push origin git@github-fdsa:Mellow-Machines-Lab/MellowHarness.git
```

**Changing a package.** A submodule is checked out on no branch, and a
commit made there is easy to lose. So:

1. In the submodule, start a branch from its `main`:
   `git -C agent-hooks switch -c <branch> origin/main`.
2. Commit there, with the package's own docs (the table below) in the
   same commit.
3. Push the branch and open a pull request in the package's
   repository; it's squash-merged there. Only the owner pushes, or says
   to.
4. Bump this repository to the merged commit (below), in the same commit
   as Boop's side of the change.

Until the package's change is merged, this repository may point at the
branch's commit while you work, but never commit a pointer to a commit
that isn't pushed: `git push --recurse-submodules=check` refuses to.

**Bumping.** To take a package's newer commits, contributors' included:

```sh
git -C agent-hooks fetch && git -C agent-hooks checkout origin/main
git add agent-hooks && git commit
```

The message says what came in: `agent-hooks: bump to <short sha>`, then
each new commit's subject (`git -C agent-hooks log --oneline OLD..NEW`).

**Releasing** is separate from pushing, and only when the owner asks: tag
any commit on the package's `main` as a version, and push the tag. Apps
using the package (`from: "1.0.0"`) see it then.

```sh
git -C agent-hooks tag 1.1.0 <commit> && git -C agent-hooks push origin 1.1.0
```
