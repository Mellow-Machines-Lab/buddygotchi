# Boop: verification

Updated 2026-12-19. How we check that Boop works, including what's on its
screen, without a person watching, and every tool that does it.

Codex attention regression: `SessionTrackerTests` in AgentHooks covers
unverified permission hooks lasting two minutes, verified requests and an
unverified parallel request. `CodexAttentionTests` in the app covers the raw
hook through the pipeline, absence of an alert/answer trigger, event proof
round trips, and replay of an older inferred alert. A doctor pass checks
hook delivery only. A positive permission fixture sets
`requiresUserInput` explicitly. Neither Codex client supplies that evidence
in the raw permission hook. Keep the synthetic result separate from live
question delivery and automatic review.

For Mac sidebar approvals, the same suite covers exact unique titles,
renames, localized labels, a clipped or missing status, malformed and
oversized indexes, two observations, dismissal, stale turns, input
precedence, other agents, voice and the absence of synthetic answers.
For a live check, enable **Connections → Codex → Manage → Desktop approval
alerts**, grant macOS Accessibility to that build, and leave one Codex
window open. Observe a genuine **Needs approval** badge on a uniquely
named active hooked thread. Confirm one amber permission card and the
usual ding, then clear the request in Codex. Check a separate **Needs
input** question and automatic review with the switch both on and off.
Record an actual human-facing prompt separately from a fixture or a
successful read of other badges.

In both CLI and desktop fixtures, let a second call to the same tool finish
while the first waits. Only the matching result may dismiss the first call
when both IDs are known. In Codex, overlap a question with a verified
permission and resolve them in both orders. The remaining request must
stay visible without restarting its clock. A raw permission hook must
neither replace a live question nor produce a thank-you.
AgentHooks' `PlaceTests` also pins a blocked Git lookup and the four-worker
limit. The runtime uses background lookups during both live events and
startup replay; optional folder metadata must not freeze the app.

For Codex questions, run the AgentHooks suites `CodexInputWireTests`,
`SessionTrackerTests`, `MappingTests` and `WireTests` plus the app's
`CodexAttentionTests`. Check the acceptance receipt, stripped reply text,
session and call identity, overlapping waits, continued tool use, replay,
and cancellation without thanks. For a live Desktop check, observe the amber
desk through another tool call, answer the question, and verify one
`needs_you_start` and one `needs_you_end` in that session with no extra turn.
See G16 in `internal/TESTPASS.md` for the Fleet check.

For a Mac upgrade, keep the bundle ID and a consistent Apple signing
identity. Set `SIGN_IDENTITY` and `UPDATE_FROM` (the separately installed
app) for `app/tools/bundle.sh`. For an already built candidate, run
`sh app/tools/check-update-signature.sh "$installed" "$candidate"`.
This verifies both signatures and compares their designated requirements
in both directions for a signed installation. An outgoing ad hoc build
warns because macOS can ask again. App preferences never grant OS access.

For Lively checks run `LivelyStatusTests`, `LiveSpeakerTests`,
`KeychainTests`, `SeatedBrainTests`, `TemperamentTests` and `LiveLinesTests`.
G31 uses scripted answers and a local speech stub. For G31b pair
the activation tests in `LivelyStatusTests` with the badge tests in
`simulator/tests/crew.test.mjs`. Check the lighting over a live worker
and ensure Reduce Motion leaves just the status message. Inspect the
`settings-lively` and `overview-lively` snapshots in both appearances.
The in-app Check APIs button is a separate, potentially billable test.
It is never part of the automatic suite.

For the spectrum and personality changes run the Swift suites
`SpectrumTests`, `TemperamentTests`, `ExpressiveVoiceTests`, `FeelingsTests`,
`RulesBrainTests`, `SeatedBrainTests`, `ReplyTests`, `VoiceTests`, `LiveLinesTests`,
`MomentRuleTests`, `SentenceRotationTests` and the Fleet, quiet and lock tests.
The profile tests use scripted keys, a local writer and simulated answers.
The native window check validates the selected desk and its removal. Run
`node --test simulator/tests/crew*.test.mjs` with the matching simulator
assets. Use G28–G30 in `internal/TESTPASS.md` to assess the result by hand.

For request audio run `RuntimeTests.testRequestSpeechNegotiatesTheCardAndFollowsTheState`,
`VoiceTests`, `AsidesTests`, `SentenceRotationTests`, `CrewTests`, `ViewTests`,
`RulesBrainTests` and `HarnessTests`. Rebuild the simulator and run
`node --test simulator/tests/crew*.test.mjs` plus the native device and
gel tests. Check the matching ID, the sound samples and the unchanged
knock clock across a title update. A transcript record alone proves
dispatch only. Also try G14 with a real speaker and Quiet, a call,
mute and a reply during speech. Verify the three-round limit, delayed
return after display sleep, the 90-second idle pause and no catch-up
burst. A version 1 board must never be sent a ring.

Run `internal/app/tools/check-clients.sh` for the client boundary. It checks
CLI vs desktop for Claude Code and Codex from synthetic hook input to
routing, posture, approval semantics and finish. The reader suite creates
private temporary SQLite and rollout fixtures. The display suite checks
late launch, concurrent turns, helper-only activity, stale polls, opt-in,
and the boundary between presentation and the native transcript. No real
client, home folder history, network, simulator, or model key is required
for these tests. For live verification, record each client and version,
observe a fresh turn and a resumed turn, and compare Settings → Connections
with work and stop on screen. Keep the two kinds of evidence separate.

## 1. The loop

Every change goes around the same loop and stops at the first level that
fails:

```
 change ─► L0 unit tests ─► L1 simulator ─► flash ─► L2 device over USB ─► L3 webcam ─► commit
            (logic)          (look at the     │       (same pixels as       (the real panel,
                              PNGs)           │        the simulator?)       when authorised)
                                              └─ skip L2–L3 for Mac-only changes
```

L4 and L5 run when a change touches the pipeline or the brain. L6 needs
the owner. The whole product, case by case, is the nightly test pass,
[TESTPASS.md](TESTPASS.md), which uses these levels' tools.

| Level | Question | Needs |
| --- | --- | --- |
| L0 Unit tests | Is the logic right? | Nothing |
| L1 Simulator | Does the renderer draw what we meant? | Nothing: the device's drawing code builds on the Mac |
| L2 Device over USB | Does the board do and draw exactly that? | The board on USB |
| L3 Webcam | Does the real panel look right: colours, orientation, motion? | The board facing the camera, when authorised (§6) |
| L4 Pipeline | Does a real hook event reach the screen? | The board on USB; no Bluetooth |
| L5 Brain | Does Jev behave? | Jev's key in `BOOP_JEV_KEY` |
| L6 Owner | Bluetooth, touch, sound, real agents, how it feels | The owner |

The agent client workflow (`.github/workflows/clients.yml`) also runs the
Swift Crew tests and the Fleet and Focus gesture tests on every branch push
and pull request. The gesture suite needs only Node 22+.

CI (`.github/workflows/ci.yml`) runs what needs nothing on every push to
`main` and every pull request, all as Boop, the default pack, except
where it says:

- `make -C internal test`, on macOS 26.
- The Python tests that need only the standard library, on the Mac's own
  Python 3.9: `python3 characters/charactergen.py --check`, and the
  `unittest` suite in `internal/characters/`, and the Studio's on Node (the part of
  `make -C internal tools-test` without boopctl's venv or the webcam
  recorder).
- `make -C internal fw-test`, then `make -C internal mirror`, with
  Emscripten installed first: the Mac's mirror of the board and the board
  on the screen, both built, and each held to the simulator's pixels.
- `npm ci`, `npm run typecheck` and `npm test` in `internal/world/`, the
  world's server, on PGlite, on Linux.
- The board's firmware: the AMOLED's with Boop's gel face
  (`firmware/tools/pio.sh run -e amoled206`).

`Package.swift` needs Swift 6.2 or later (its `swift-tools-version`).
Boop is developed with Swift 6.4, and the runner's Swift (Xcode 26.6)
is older, so code must compile on both, and a test that times the wall
clock checks it only when `CI` isn't set.

## 2. The tools

Every tool prints its flags with `--help`: `internal/tools/boopctl
<command> --help`, `.build/debug/boopdev <command> --help`,
`.build/debug/Boop --help`, and each script below. `Boop` and `boopdev`
stop with their usage on a flag they don't take, `Boop` before anything
starts, so a typo can't launch the menu-bar app or run the whole eval.

**Make targets.** The root `Makefile` has the owner's everyday targets
and nothing else; `internal/Makefile` has the builds, tests and tools
agents use, run from the repo root as `make -C internal <target>`. Each target's comment says what it runs.

| Target | What it does |
| --- | --- |
| `make dev` | The debug app with `--debug`, on a folder of its own (`~/Library/Application Support/Boop-dev`), with the page of Boop's body on the screen beside it (`app/tools/simulator.sh`), (`internal/tools/dev.sh`). `TOOLS=1` adds the studio's server and the Character Studio, and `boopctl dash` in a Terminal window of its own. It starts on the board over Bluetooth, so it's the owner's; onboarding's act 4 and Settings' "On your screen" switch to a body on the screen (it needs Emscripten) and back, and the choice is kept. Its folder registers its own hook socket (`dev-Boop-dev.sock` in `~/.agent-hooks/sockets`) and keeps its own Jev key (Keychain account `dev-Boop-dev`), and it never changes the real hooks or the login item. `FRESH=1` starts the folder and its key afresh, so it's onboarding again. Ctrl-C stops the app, the studio's server and the dashboard |
| `make bundle` | `Boop.app` as it ships, in `.build/Boop.app` (`app/tools/bundle.sh`): a release build for Apple silicon and Intel, signed with the hardened runtime, ad hoc unless `SIGN_IDENTITY` names a Developer ID. It fails unless the binary links FoundationModels weak and asks for macOS 14.0 at least. Opening it uses Bluetooth, so that's the owner's; agents can check it with `Boop.app/Contents/MacOS/Boop --snapshots DIR` or `--headless`. It carries the page of Boop's body on the screen, the simulator in a window of the app's own (`app/Boop/BoardWindow.swift`, [simulator/README.md](../simulator/README.md)), so it needs Emscripten. On the screen it never uses Bluetooth, so an agent may open it on a folder of its own (`--state-dir`) and choose "No board? Put me on your screen" in onboarding's act 4 before anything looks for a board |
| `make demo` | Asks which demo and where it plays, then plays it: on the simulator's page from its checked-in recording, at once, on a board, or with a real agent (`simulator/tools/demos.py`, [characters/DEMOS.md](../characters/DEMOS.md)). `NAME=` plays one without asking, `NAME=all` every one in the page |
| `make flash` | Builds the firmware and uploads it to the board on USB ([firmware/README.md](../firmware/README.md)) |
| `make eval` | Every eval scenario against Jev at the full level (L5, [EVALS.md](EVALS.md) §2), only when the owner asks or before a release. It needs `BOOP_JEV_KEY`, and `BOOP_JEV_OVER_LIMIT=1`, which it never sets |
| `make clean` | Deletes every build's output. It keeps `internal/tools/.venv` and `firmware/.platformio-core` |
| `make -C internal build` | The Mac app, `boopdev`, the tests' runner, `agent-hook`, `linkkit-bridge`, `linkkit-flash` and `boop-cards`, then the page of Boop's body on the screen beside the binary (`.build/debug/simulator/`; with no Emscripten it warns and the build has a board only). Importing a target that isn't a declared dependency fails it ([internal/README.md](README.md), How it's wired) |
| `make -C internal app` | What `make dev` needs: the Mac app, `agent-hook` and `boopdev`, without the tests |
| `make -C internal simulator` | The board in a browser at `http://127.0.0.1:8206/`, alone, its USB on `/tmp/boop-sim-usb.sock` ([simulator/README.md](../simulator/README.md); several boards side by side with `serve.py --cable NAME=SOCKET`), and beside it the Character Studio at `/characters/studio/`. No Bluetooth, so agents may run it |
| `make -C internal quick` | While you work on a behavior change: `build`, Boop's Swift tests and the firmware's (the engine's and the gel's), about 1.5 min. Run `check` before you push |
| `make -C internal check` | The tests that need no board, camera or Jev key, one after another: `test`, `fw-test`, `tools-test`, `sim` and `mirror`, then the chosen pack staged again, as some stage Boop's. It's narrower than CI: it builds no board's firmware, which CI does and `boards` does. Run both to cover CI |
| `make -C internal boards` | The board's firmware, as CI builds it: the AMOLED's with Boop |
| `make -C internal test` | `make -C internal build`, then Boop's Swift tests through the XCTest shim, with Boop's pack (`internal/app/tools/run-tests.sh`: half the cores' runners side by side, six at most, each taking every Nth test, about a minute in all here; `BOOP_TEST_FILTER=Golden` runs only the tests whose `Class.method` contains `Golden`; the runner's generator fails on a `func test…()` outside a test case, and on finding fewer than its floor of tests, so a test file gone missing fails the build; a failing test stops the runner at once), then each package's own, one test at a time: `swift test --no-parallel --scratch-path .build/tests` in `agent-hooks/`, `mellowharness/` and `linkkit/`. That build now and then fails with "plugin for module 'TestingMacros' not found", a toolchain flake, even from a clean build folder, so the target retries that failure alone, up to eight tries in all |
| `make -C internal fw` | The board's firmware, the AMOLED's |
| `make -C internal fw-test` | The firmware's unit tests on the Mac (env `native`): in one `pio test -e native`, the engine's suites in `internal/firmware/test/`, on the stub face (`internal/firmware/stub_face.h`), and the chosen pack's `tests/firmware/`, which staging links beside them; then LinkKit's device library's own (`pio test -d linkkit/device -e native`). `pio.sh test` keeps each project's tests in its `.pio/test`, apart from `pio run`'s `.pio/build` |
| `make -C internal sim` | Every scenario in the simulator, against the goldens (L1): the gel face's, with Boop's pack, its pinned shots only (§4) |
| `make -C internal mirror` | The firmware's two WebAssembly builds the Mac app carries, against the native simulator: the Mac's mirror of the board ([characters/CHARACTER.md](../characters/CHARACTER.md) §9) and the board on the screen ([simulator/README.md](../simulator/README.md)). First that the simulator's README says what stands in for every part of the board's hardware (`simulator/tests/test_parity.py`); then each built when it's stale (`firmware/tools/mirror.sh --need`, `app/tools/simulator.sh --need`: a build's output, not checked in), the mirror's page's tests (`node --test characters/boop/tests/mirror/page.test.mjs`), and five gel scenarios on both and on the native simulator, the same pixel for pixel on all three (`internal/tools/boopctl mirror`; `--all` for every one). It needs Emscripten and Node |
| `make -C internal body` | Boop's body on the screen, end to end: `make -C internal app`, then `.build/debug/Boop --body-check` (L0). It shows the body on this Mac's screen for half a minute, so someone must be logged in; it needs Emscripten. Apart from `check` |
| `make -C internal demos` | Records each demo whose script has changed since its recording, or has none, into `characters/PACK/demo/recordings/` (`simulator/tools/demos.py record`); `NAMES=…` records those again, `ALL=1` every one. It needs the app, PlatformIO's native env (built once) and no board |
| `make -C internal sim-test` | The simulator's tests ([simulator/README.md](../simulator/README.md), Tests), with the page built for the staged pack (`simulator/web/build.sh`). It needs Emscripten and Node |
| `make -C internal e2e` | `make -C internal build`, then the pipeline check (L4) |
| `make -C internal tools` | Makes or refreshes `internal/tools/.venv` (pyserial, Pillow, Textual). `boopctl` runs it on its first run |
| `make -C internal tools-test` | The tools' own tests, with no board or camera: boopctl's, the Character Studio's logic and server's (`node --test characters/studio/tests/*.test.cjs`, so it needs Node), the webcam recorder's, `charactergen.py`'s (`internal/characters/`) and that the gel slime's tables are fresh (`slimegen.mjs --check`) |

**Tools.**

- `internal/tools/boopctl`: the board over USB (`ping`, `state`, `shot`,
  `send`, `play`, `takes`, `card`), who has the board and
  what was flashed on it (`board`, below), a board's factory test,
  pass or fail (`factory`; `--auto` asks a person nothing), the scenarios (`sim`,
  `run`, and `mirror`), measurements (`perf`, `latency`, `soak`), the pipeline check
  (`e2e`), the webcam (`cam`), and the debug logs (`dash`, `day`). `--port` picks the
  serial port; without it, while a bridge runs (below), commands go
  through the bridge. `dash` reads only the app's `debug.jsonl` and what `Boop --counts` prints, and its
  keys are in its footer: `m` sets a lasting mood, `r` forces a pass, `p`
  previews on its own sim, `d` dreams now, `D` previews a dream and keeps
  nothing, `s` shows the prompt Jev read, `w` this week's daily counts
  (what `Boop --counts` prints), `t` the timeline of every line,
  and `b` asks for a bug report and copies its path
  (`{"dev":"report"}`; with `"zip":true` the app also zips it for
  mailing, as "Report a bug" does). A report gets the
  device's screen as `screen.png` when the app reaches its device through
  a socket (`about.json`'s `link` is `usb:SOCKET`).
- `.build/debug/boopdev`: `eval` (L5, [EVALS.md](EVALS.md)), `feel`
  (a kept transcript replayed through the feelings brain: the map's mood
  beside the feelings' own, the asks and the whims; it reads a copy), `check`
  (character packs, [CHARACTER.md](../characters/CHARACTER.md)),
  `read-check` (Apple Intelligence's readings of the samples in
  `internal/app/Tests/Fixtures/readings.json`, scored against floors),
  `memory write` (the dream's write, with Apple Intelligence's answers, over the
  fixtures in `internal/app/Tests/Fixtures/memory-nights.json`, for a
  person to judge it by), `memory gates` (its small questions scored
  against labels in `Fixtures/memory-gates.json`), `prompts` (what the brain reads in every
  eval scenario, with no key, as JSON) and `hooks` (Boop's
  hook installer, against any `--home`).
- `.build/debug/Boop`: the menu-bar app; `--headless --state-dir DIR`,
  the whole runtime with no UI or Bluetooth (L4); `--snapshots DIR`, the
  popover's panes, onboarding's acts and their states, gel frames and
  menu-bar icons as PNGs (L0); `--body-check`, Boop's body on the screen
  worked as a hand would (L0, `make -C internal body`). Besides the `{"dev":…}` lines `--help`
  lists, a headless socket takes `{"dev":"presence",…}`, the Mac's lock, the time since the last key (`key_idle_ms`, for your hands),
  sleep and idle time; `{"dev":"along",…}`, the rest of you at the Mac
  (`Along.Facts`): `scroll_idle_ms`, `pointer` [x, y]
  and its `display` [x, y, w, h], `sound` (who plays: `front`, `other` or
  `none`), `front` (a bundle id), `camera`, `mic` (another app records) and
  `copy`; and `{"dev":"anchor",…}`, where Boop sits: `place`
  (Settings' "Show Boop where it sits"; the next `{"dev":"tap"}` is the
  spot), `at` [x, y] with its `display`, or `clear`.
- `.build/debug/beacon` and `.build/debug/mellowharness-emit`, each built when wanted
  (`swift build --product beacon`):
  MellowHarness's worked example and its event sender
  ([mellowharness/README.md](../mellowharness/README.md)).
- `.build/debug/linkkit-bridge`: the USB bridge (below).
- `.build/debug/linkkit-flash`: writes firmware onto a board over USB
  through its ROM bootloader, without PlatformIO
  ([linkkit/ARCHITECTURE.md](../linkkit/ARCHITECTURE.md)); `make flash`
  still builds and uploads with PlatformIO.
- `agent-hooks`: agent-hooks' own command line, built in `agent-hooks/`
  with `swift build`. In tests, give it a temporary `HOME` and `--home`
  together, as for `boopdev hooks`.
- `python3 characters/charactergen.py`: `--check` and `--stage` a pack,
  and `--which` names the pack in use ([CHARACTER.md](../characters/CHARACTER.md) §2).
- `internal/tools/world_e2e.py URL`: two headless Boops, each with its own
  state folder and `HOME`, join the world at URL, see each other, boop
  each other and leave (L4). `npm run dev` in `internal/world/` serves a
  fake world on PGlite; the live one only when the owner asks. The Swift
  side's own tests, `WorldTests`, stub the network and never reach one.
- `internal/tools/cards/trial.py --models opus sonnet --out DIR`: do agents
  send good cards? Fixed tasks in a small fixture project
  (`internal/tools/cards/fixture/`) through real Claude Code sessions, one
  per model and per way of telling the agent, with `boop-cards` logging
  every card and sending none; then a scorecard (`--score DIR` writes it
  again). Each run is a real agent session, so it costs, and only when the
  owner asks. It reads no user settings, so no hooks run.
- The generators, each in its pack and writing into it, which its
  repository's `make` runs: `characters/boop/tools/voicegen/voicegen.py`
  (the voice file and the Mac's take table; SlimeBuddy's `make voice`;
  beside it `record.py`, which records takes with ElevenLabs, costs, and
  needs `ffmpeg`) and
  `characters/boop/tools/slimegen/slimegen.mjs` (the gel slime's tables
  and the pack's moods;
  [its README](../characters/boop/tools/slimegen/README.md)), and
  the engine's `firmware/tools/mirror.sh` (the Mac's mirror of the
  board, `characters/boop/mac/mirror/board.js`, with Emscripten;
  `--check` builds it again and compares), on `firmware/tools/wasm.sh`,
  which `simulator/web/build.sh` shares.
- `swift internal/tools/appicon/appicon.swift app/Boop/AppIcon.icns`:
  the app's placeholder icon; a second argument also writes a 1024-pixel
  PNG to look at.
- `internal/tools/fontgen/cjk.py` regenerates the [CJK bitmap](../firmware/README.md#display-text)
  from the pinned GNU Unifont archive. Normal builds use the checked-in bitmap.
- `internal/tools/fontgen/fontgen.py` (the device's Latin fonts) and
  `internal/tools/mediagen/mediagen.py` (the READMEs' GIFs, from real
  runs, [its README](tools/mediagen/README.md)), with
  `internal/tools/.venv/bin/python`.
- `internal/tools/webcam/webcam.sh`: the camera recorder
  ([its README](tools/webcam/README.md)); `boopctl cam` wraps it.
- `simulator/tools/demos.py`: the demos, which `make demo` asks you to
  choose from; `list`, `play`, `all`, `record` and `check`
  ([characters/DEMOS.md](../characters/DEMOS.md)).
- `internal/skills/doctor/doctor.sh`: checks from inside an agent that
  its hooks reach Boop; `--headless` against a throwaway app.

**A pack's own design checks** live with the pack: Boop's gel slime's in its
[VALIDATION.md](../characters/boop/design/slime-blob/VALIDATION.md) and
[slimegen's README](../characters/boop/tools/slimegen/README.md), and
Boop's recorded voice bank's in
[its README](../characters/boop/design/assets/boop-voice-v1/README.md).
None of them contacts Jev, a paid API or a device.

**Side by side.** Make targets can run at once, in one checkout or in
worktrees beside it. A stage replaces only the staged files that differ
([CHARACTER.md](../characters/CHARACTER.md) §2), the unit tests build
apart from the simulator (`fw-test`, above), and every tool keeps its
output under `/tmp/<tool's folder>/<checkout>/` (`checkout_tmp`),
`<checkout>` the checkout's folder name and a hash of its path:
`/tmp/boop-sim/`, `/tmp/boop-run/`, `/tmp/boop-e2e/`, `/tmp/boop-e2e-out/`,
`/tmp/boop-soak/`, `shot`'s picture, `cam`'s crop and clips, and
`mediagen`'s Beacon socket. An incremental native build is the clean one,
after a checkout or a merge too: PlatformIO decides by contents, not
dates. The board is one process's at a time (below), and so is
`boopctl e2e`'s.

**Sharing the port.** Only one process can open the serial port, so
LinkKit's bridge owns it and shares it on a Unix socket, by the rules in
[linkkit/SPEC.md](../linkkit/SPEC.md) §8. `make -C internal build` builds it; run it
in a terminal of its own:

```sh
.build/debug/linkkit-bridge                     # the only USB board here, on $TMPDIR/linkkit-bridge.sock
.build/debug/linkkit-bridge --port /dev/cu.usbmodem1101 --socket /tmp/my.sock
```

`boopctl` finds the bridge at `$BOOP_BRIDGE`, else at `linkkit-bridge`'s
own socket, and the app's USB link takes it as
`--link usb:$TMPDIR/linkkit-bridge.sock`; both can use the board at the
same time.

**Sharing the board.** Many sessions share one board, so everything that
talks to it over USB takes the board's lock first,
`/tmp/boop-board.lock` (`internal/tools/boopctl_lib/board.py`), one for
every board on the Mac: boopctl's serial link for each command, `e2e`
and `soak --pipeline` for as long as their bridge runs, and every
PlatformIO upload, `make flash` and `-e amoled206_profile` included.
A tool that finds it held prints who has it and waits up to a minute
(`BOOP_BOARD_WAIT=SECONDS`), then stops and says so. The simulator's
port needs no lock, and nor does a link through a bridge: whoever
started the bridge holds the board for it.

```sh
internal/tools/boopctl board                          # who has the board now, and the last uploads: when, env, commit, worktree
internal/tools/boopctl board hold -- sh -c 'firmware/tools/pio.sh run -e amoled206_profile -t upload && internal/tools/boopctl perf --scenes && make flash'
internal/tools/boopctl board hold -- .build/debug/linkkit-bridge   # a bridge started by hand
```

`board hold -- CMD` keeps the board through all of CMD, so no other
session flashes between its steps. Every upload is logged in
`/tmp/boop-board-flashes.log`, so `board` tells you whose firmware is on
the board. `linkkit-flash` and the Mac app take no lock: run
`linkkit-flash` under `board hold`.

## 3. The debug channel

Over USB the board takes every protocol message plus the `dbg.*`
messages that tests use. LinkKit answers the generic ones
([linkkit/SPEC.md](../linkkit/SPEC.md) §7) and Boop's app the rest
(`firmware/src/app/device_debug.cpp`). The board ignores them over Bluetooth.

The board handles waiting messages in order before it draws the next
frame, and a debug message ends the batch. So a reply reflects every
message before it, and injected input and clock steps land between frames
exactly as in the simulator.

**Why screenshots are exact.** The firmware and the simulator run the same
drawing code into the same 8-bit canvas. With a frozen clock and the same
scenario, a device screenshot and a simulator PNG are identical, pixel for
pixel, so any difference is a bug. A screenshot can't show colour
inversion, RGB/BGR order, rotation, the backlight or how the panel really
looks. That's L3's job.

## 4. Scenarios

A scenario is a JSON-lines file in Boop's pack,
`characters/boop/tests/scenarios-gel/`, played the same way in the
simulator and on the board. This is the start of `flop.jsonl`:

```
// The flop of relief (the pack's rig clip `flop`), played alone by
// dbg.clip; a fix's Moment plays it as fix.jsonl shows. It holds its
// breath, lets go flat against the glass with both palms on it, slides
// down, and peels off.
{"t": "dbg.reset"}
{"clock": 0}
{"t": "state", "base": "idle", "mood": "happy", "vol": 0, "when": ["day"]}
{"clock": 1000}
{"t": "dbg.clip", "name": "flop"}
{"clock": 1400}
{"shot": "holds-its-breath"}
{"clock": 2500}
{"shot": "flat-on-the-glass", "pin": true}
```

| Line | Meaning |
| --- | --- |
| `{"clock": ms}` | Freezes the clock at this time since the scenario started |
| A protocol message | Sent as if it came from the Mac: a `state`, or a `do` (the scenarios send `"play":"now"`, so each replaces the last at once, as a tool's does; `behind-a-finish.jsonl` queues them as the Mac does, `next` with its ttls) |
| A `dbg.` message | Sent as a debug request, such as `{"t":"dbg.pattern"}` |
| `{"input": {"press":"tap"}}` | Presses BOOT for 100 ms, or `"ms"`; 400 ms or more is push-to-talk (the scenarios write `"press":"hold"`) |
| `{"input": {"touch":[x,y]}}` | Touches the screen at (x, y) for 100 ms, or `"ms"` |
| `{"shot": "name"}` | Saves a screenshot as `name.png`. With `"pin": true`, it's compared with its golden (below) |
| `{"expect": {…}}` | Reads `dbg.state` once and fails on a mismatch. Only the keys given are compared, recursively |
| `// …` | A comment; blank lines are skipped too |

An `input` line doesn't move the clock: the press stays down until the
clock passes its length. Both runners send
`dbg.reset` first, so the board starts each scenario exactly as a fresh
simulator does.

Every screen and state the board draws
gets at least one scenario. Their pictures are the golden images in
`characters/boop/tests/golden-gel/<scenario>/`. The set is frozen small on purpose
while the gel's pictures are redesigned: each scenario pins one or two
shots, the ones that say the most about it (`"pin": true`), 85 in all,
and only those have a golden (`test_pins` holds it to that). Its other
shots are still taken, for a person to look at, the mirror and the board
(L1, L2), and every `expect` still runs. When the redesign settles, a new
small set is pinned. The gel's
invite has four, one for each way it ends: `invite-answered`,
`invite-missed`, `invite-late` and `invite-cut`, which `expect` the
stage `dbg.state`'s `invite` says, `missed-high-five` catches the
palm's miss partway, and `behind-a-finish`, where a busy board plays a
finish and then the low Moment queued behind it, with the Mac's ttls, so
the invite it carries still plays. The engine's own rules for it, with a
face that draws invites, are `test_device`'s invite tests. `knock` shows
each step of needs you's climbing knock, `flop` the flop of relief,
which `dbg.clip` plays, and `fix` the same flop as a fix's Moment brings
it, by its `clip`. `back` and `spin` show the rig's turn: the upset
skit's back with its look over the shoulder and the light passing across
its back, and the high five's spin.
`meme-deadpan-side-eye`, `meme-squint-smug` and `meme-scream-faint` show
the six meme faces at rest and in their moves, which `dbg.clip` plays.

## 5. The levels in detail

### L0: unit tests

Each suite says what it pins.

- **Swift (`make -C internal test`):** every part of the Mac app has
  tests; the harness and outputs run with a scripted brain and no network,
  and so does the eval runner ([EVALS.md](EVALS.md)). `CoreFuzzTests`
  plays random hooks through the pipeline and checks that HISTORY and the
  screen agree. `GoldenStateTests` runs ten eval scenarios (its `pinned`) with a scripted
  brain and checks every state it's sent against
  `characters/boop/tests/golden-states/`, byte for byte, so a change to
  how the prompt is built can't pass unnoticed without Jev. A deliberate
  change rewrites them:
  `BOOP_GOLDEN_RECORD=1 BOOP_TEST_FILTER=Golden .build/debug/BoopTests`
  (`BOOP_GOLDEN_OUT=DIR` keeps what a failing run built, to diff).
- **Display text:** Run `BOOP_TEST_FILTER=CJKDisplayTests. .build/debug/BoopTests`
  after the Swift build for thread names, card fields, signs and work
  labels. Include `PromptTests` and `DeviceLinkTests` for phrase selection
  and wire limits. In `make -C internal fw-test`, `test_face` checks CJK
  glyphs against the fallback, the advance of mixed-width text and
  the UTF-8 boundaries of cuts, wrapping and folding. For the screen
  check, see [TESTPASS.md](TESTPASS.md) G10.
- **agent-hooks (`swift test` in `agent-hooks/`, run by
  `make -C internal test`):** `AgentHooksTests`, on its own, against the
  real and synthetic payloads in its `Fixtures/`.
- **MellowHarness (`swift test` in `mellowharness/`, run by
  `make -C internal test`):** `MellowHarnessTests`, on its own with toy
  outputs and no Boop; `JevBrainTests`, Jev's request, answer and retry;
  `BeaconTests`, the worked example.
- **LinkKit's host (`swift test` in `linkkit/`, run by
  `make -C internal test`):** `LinkKitTests`, on its own, each test naming
  the [linkkit/SPEC.md](../linkkit/SPEC.md) section it pins.
- **LinkKit's device library (`pio test -d linkkit/device -e native`,
  run by `make -C internal fw-test`):** the library alone, with a fake app
  and nothing of Boop's: `test_queue`, `test_kit` and `test_helpers`, each
  test naming its [linkkit/SPEC.md](../linkkit/SPEC.md) section.
- **Firmware (`make -C internal fw-test`):** in
  `internal/firmware/test/`, the engine's suites, on a small stub face
  (`internal/firmware/stub_face.h`, `testface::StubFace`, wrapped by
  `wrapped_face.h`), so they test the engine and not a pack's art, whatever
  the pack: `test_gesture` (BOOT's, the touch's and the
  motion sensor's), `test_device` (messages, the queue's rules, the debug
  channel, inputs and latency), `test_behaviour` (the behaviour state
  machine, to the millisecond), `test_canvas` and `test_face` (the canvas
  and renderer), `test_push` (what reaches the AMOLED's panel), `test_voice`,
  `test_effects` (the sound effects) and `test_rig`. In Boop's pack,
  `test_gel`, which holds the gel slime's engine
  to every rule of its design ([its VALIDATION.md](../characters/boop/design/slime-blob/VALIDATION.md)).
- **The Mac app's look**, for Mac UI changes: run
  `.build/debug/Boop --snapshots DIR` and open every PNG and check:
  nothing clipped, no debug data, text readable, the Warm Terminal
  look, and nothing blurred or seamed: the panes and acts are drawn at
  2 pixels a point, as a Retina Mac shows them. The run fails by itself on
  low contrast. The run also fails if text twice as long leaves the
  Overview no taller: a value that's cut off (a session's row cuts its
  title at 2 lines and its place at 1, its whole text in the row's help;
  the needs-you card shows them in full), long reasons that move the
  needs-you card from the top of the pane, and a face that isn't on the
  left gutter in any Overview (a line that can't shrink would widen the
  column); and if any onboarding picture has its footprints or its main
  button at another height than the rest: onboarding's frame never moves.
  Each onboarding picture's face is a still in the look its act and state
  give it (napping, curious, sad when stuck, excited). It includes Unicode names,
  invalid names, every onboarding act (`onboarding-*`), a crowded Overview at
  a bounded height, the Boop tab (`boop-*`), the World tab with a buddy's
  card open, sent, off, loading and out of reach (`world-*`), and each pane
  at its longest values (`*-long*`).
  There are no goldens.
- **Several desks on the Mac.** Run `BOOP_TEST_FILTER=Crew make -C internal test`
  and the window check below. After building the staged pack with
  `simulator/web/build.sh`, run `node --test simulator/tests/crew*.test.mjs`.
  Alongside `crew.test.mjs`, `crew-board.test.mjs` checks firmware captures,
  all faces, knock timing and a nonblank first live frame for each desk state.
  Set `BOOP_CREW_DIST` to the signed trial's `Contents/Resources/simulator`
  to exercise the packaged firmware. `make -C internal sim-test` runs both Node suites.
  G27 checks title changes in the caption and row. G27a checks overflow,
  scrolling continuity, the fixed request badge and static labels during calls.
  `CrewRoutingTests` uses
  a temporary Codex name index, a synthetic Claude app record and a
  simulator transport. Verify a rename without another hook, duplicate
  titles, manual names, local cache migration and unchanged request timing.
  The Crew tests also exercise the Mac-only work sound permission,
  per-session key rhythms, solo and focused work, page changes, volume,
  stale state, interruptions and silence. G24a checks all 27 approved
  Soft Mechanical strikes at 22,050 Hz through the desk mixer. Listen with live test agents
  in an isolated simulator. One worker should sound less busy than three,
  and selecting a thumbnail should keep the page mix. Verify
  immediate priority for a knock and no keys after the last worker stops.
  G24b covers the two-poke mood change, softening an upset, signed
  reactions without local sound, and mood changes during work. Run
  `SpectrumTests`, `RulesBrainTests`, `LiveLinesTests`, the Crew board and
  desk tests, plus native `test_behaviour` and `test_gel`. Check the signed
  face before the read deadline and the new resting face after the fade.
  For G24c run the Crew tests against a fresh WebAssembly build. Check
  the gel moves and springs back during a sign, request and card with no
  panel touch events. Hold through a renderer switch and verify one desk
  gesture on release, no contact arc and no handoff to a new request.
  `crew-voices.test.mjs` exercises the local work bank, ten minutes each
  with one, two and nine workers, bounded two-voice overlap and a simulated
  audio output with the real WebAssembly board. Set `BOOP_CREW_DIST` to
  the installed simulator directory to check the bundled files. In a live
  check, keep the Mac active. After 90 seconds without input, work sounds
  pause. Look for white arcs and listen for varied short expressions.
  Verify that only a new worker can say “On it!” and that a failed check
  can earn a brief huff on its own desk. Empty lookups and permission
  denials stay quiet. A question or a completed task must take priority.
  `WorkStreamTests.testCrewSetbacksAreBriefAndBelongToOneDesk` covers
  expiry, recovery, isolation, timeouts and the end of the turn.
  The window check exercises one, four, five and nine desks, waits for two
  simultaneous breaks and one solo break, selects a waiting desk from the
  row while two requests are pending, and checks that rapid
  pokes stay in the same view. Two isolated rows verify the Mac receives
  two pokes and a stroke for the right desk without a panel tap or pick.
  The native check asserts the four menu actions and opens Settings
  through the menu callback. Only the test harness injects sample desks.
  With Reduce Motion off, check that a result and an approval come forward
  and an unanswered request returns. Use G19 for automatic selection, G20
  for an unanswered request and G21 for touches on the selected worker.
  For G21a, instrument WebKit canvas draws from the live panel and both
  sheets. Every enlarged body must come from the panel, including the first
  frame after a switch. Check touch ownership and a single audio source.
  Run G22 for the row and G23 for simultaneous alerts, cross-page reminders,
  drag ordering and taps during a queue change. G24 checks that the
  original blue rig and both working paws survive taps, including the
  frozen WebAssembly check for the resting control. Re-record the work
  sheets after a gel change. For G25 use a dedicated test account only.
  Open Settings → Connections from the menu bar and the board.
  Both routes must target the same resizable Settings window. Opening
  Connections must never ask for access. While macOS requests access,
  Settings and the floating board should step aside. Check that Settings
  returns to the same page and Mail stays reachable after a Calendar decision. Test a late permission callback after leaving
  the page. Only an approved Connect all may select the requested group.
  Exercise Connect all and Choose lists… independently for each permission.
  Verify one batch per selection, the scope of Deselect all and the saved counts.
  Run AgendaTests for the schedule and priority rules and
  `node --test simulator/tests/crew-agenda.test.mjs` for all six signs,
  the exact ding waveform, the gap before speech and a busy speaker.
  Run MemoryReaderTests to verify that both memory readers use the same
  background folder cache as the active threads. A slow Git metadata read
  during a turn must leave the alert queue free, including during replay.
  Run NotificationVoiceTests and simulator/tests/crew-agenda.test.mjs to
  exercise title rotation, the single Cuss preference, routing and interruption.
  Check that switching Cuss off cancels an explicit spoken line without
  dismissing the sign. Verify new Codex connections and opt-outs through
  the snapshot checks and L4a. Repairs preserve the saved preference.
  L4b checks the Boop profile and World leaderboard through both entry
  points. Inspect the settings-profile, settings-world, weekly board,
  offline, memory, window controls and buddy card fixtures in both themes.
  The snapshot check also verifies when the league opens and closes.
  Run `sh internal/app/tools/check-calendar-review.sh` for late permission
  replies, prompt ordering, reconnect and service isolation without real access
  or saved preferences. The native body check also hides and restores the
  floating window, checks the Standard and Lively accessibility labels,
  taps the on-screen sparkle at all three sizes and checks automatic dismissal.
  It also checks the icon over two live test desks without sending a pet.
  Run `sh internal/app/tools/check-mail-signals.sh` for synthetic Inbox filters
  and deduplication without permission requests. Use G25c and G25d with
  real arrivals on a test account, both with zero and two workers.
  Run ShowBoardTests for bounded image reads on the app queue.
  For G25e run python -m unittest discover -s simulator/windows/tests -v.
  The Windows job also runs simulator/windows/tests/webview_smoke.py with a
  synthetic board and a real WebView2 window. For live Outlook verification
  follow simulator/windows/README.md on a Windows PC.
  Verify taps report only a numeric receipt and leave the agent queue intact.
  The ordinary body and Node checks never request EventKit access.
  G25a and G25b check live account semantics and the first welcome of the day.
  For G26, hold the simulated side button on a worker
  other than the one the host watches. Verify the same live body, desk,
  name and dot stay on screen while a peer asks. Release and check the
  queue and the single host talk event pair. Test the still caption and
  a missing owner too. This display check requires no microphone.
  The Crew suites cover duplicate and wide labels,
  front-end and back-end names, repair of old automatic labels, manual overrides,
  restarts, shared-process routing, per-session activities, Moment ownership
  and timing for requests and results. Run G11 through G14 in `TESTPASS.md` for
  the live hand-off and shared sound. The window's rate measures the
  simulator on the Mac only.
- **Greetings, quick answers and wins.** Run the Swift suites
  `SentenceRotationTests`, `AsidesTests` and `MomentRuleTests` against the
  staged Boop pack. Run the native gel suite and rebuild the simulator
  before running `crew-board.test.mjs` with the voice card. Check for one
  timed cue per gesture, playback of the recorded line and return to the selected
  worker in G15. Speaker timbre and loudness need a physical board.
- **Recorded voice and Call me (beta).** From the repo root run
  `python3 characters/boop/tools/voicegen/record.py --tier 5 --dry-run`
  and `python3 -m unittest internal.characters.test_voice_sentences`.
  The dry run should list zero missing IDs. The tests check the two WAV
  hashes per exact-face take, matching scripts, the active title list,
  steering references, and the IDs and version shared by `mac/takes.tsv`
  and `voice/voice.bin`. Expect 4,592 source takes, 4,064 distinct IDs in
  the active pack and 528 title takes among them. Each of the 3,536
  shared recordings is available independently of Call me. Check that
  the 100 nudge takes cover each speaking face exactly once per script.
  See G14 for the three different openings, waits and handoffs.
  Run `BOOP_TEST_FILTER=AddressTests make -C internal test` against the
  staged pack, then repeat with `VoiceTests`, `SentenceRotationTests`,
  `SentencesTests` and `AsidesTests`. Check the exact face, fallback to
  the ordinary line, Lively priority, fades, mute, sleep and calls.
  Use G17–G18 in `TESTPASS.md` for the picker, transcript replay and
  spacing across desks. Check every active take for cuts or playback
  errors in the simulator. Record listening and pronunciation reviews
  separately. Physical playback needs the matching voice file on the card
  and the checks in section I.
- **Boop's body on the screen**, when its window, its page or the hand
  on it changes (`app/Boop/BoardWindow.swift`, `simulator/web/`): run
  `make -C internal body` and `make -C internal sim-test`. The first opens
  the real window with the real page in it and takes the app's place on
  its USB: the hello is one the app finds nothing wrong with (its pack,
  its voice, a boot of its own, no board to write firmware to); the panel
  is a board's 40.5 mm on a screen that says its size; a click on the
  screen and on the side button are taps; a double-click on the case a
  thump; carried by its case it's picked up and goes with the pointer,
  swung it's shaken, let go it's put down, wholly on the screen; face
  down from its menu and up with a click; and the board answers within a
  quarter second and draws 24 frames a second or more, on the screen and
  with its page hidden, where a page's own timers would run once a
  second. The second has the page's `Hand` checked against the firmware's
  gestures under Node, at both paces. A Mac busy with other builds may
  miss the pace: run it again alone before calling it a failure.

**Pass:** everything green. New code comes with tests.

### L1: simulator

1. `make -C internal sim` (or `internal/tools/boopctl sim <scenario>`)
   writes PNGs to `/tmp/boop-sim/<checkout>/gel/<scenario>/` (§2, Side by
   side) and compares the pinned ones with the goldens (§4). Unchanged
   pictures pass, and so does a shot that isn't pinned; a golden
   whose shot isn't pinned fails, as stale.
2. Open every new or changed picture and check it against the spec: the
   right screen and state, eyes centred and readable, text inside its
   area, palette colours, nothing clipped or overlapping. Most shots have
   no golden to fail, so open the shots of every
   scenario the change touches too.
3. Only then does `internal/tools/boopctl sim <scenario> --accept` update
   the pinned goldens and remove stale ones, with a one-line reason in the commit message (§7).

4. When what the gel board draws changes, the next build makes the Mac's
   mirror of the board and the board on the screen again, and
   `make -C internal mirror` checks each draws five scenarios' shots as
   the simulator does.

**Pass:** every golden matches, or the changed ones were looked at and
accepted; the mirror's shots and the board on the screen's, every one,
are the simulator's.

### L2: device over USB

1. `make flash`, then `internal/tools/boopctl ping`: `sha` must match the
   commit under test, and `ble` mustn't be `conn`. **One writer only:** a
   Mac app connected over Bluetooth keeps sending its own `state`, which
   silently replaces the test's.
2. `internal/tools/boopctl run`: every `expect` passes, every
   screenshot is identical to the simulator's, and the board's hello
   says it can do what the simulator's says (its `kit`, `does`, `face`,
   `invites` and `pack`; its name, firmware, boot and card are its own).
   It stops at once if the
   board says it's face down, which refuses Moments and hides the bar.
3. `internal/tools/boopctl perf --motion`: a frame drawn in every second
   while moving, no sampled frame taking over 40 ms to draw and push (the
   longer of the two, as the board pushes one frame while it draws the
   next), at
   least 60 KB minimum free heap (not checked on the simulator, whose
   `sha` is `sim` and which has no heap), and no reset (uptime keeps rising).
   The gel draws a frame on every due pass, so `fps` is the inverse of
   the draw time, at most 62 (a frame every 16 ms at the least).
4. When a change touches the loop, inputs or drawing speed:
   `internal/tools/boopctl latency`: every press, tap, mood change and
   `do` reaches the panel within its budget at the p95 and at worst, none
   lost (the budgets are in §8). On the
   AMOLED, with the `amoled206_profile` build flashed,
   `internal/tools/boopctl perf --scenes` (and again with `--sound`;
   `--only attention working` plays just those): each
   scene's slowest second reaches its frames a second, working draws no
   frame over 50 ms, at least 50 KB of internal heap stays free and the
   DAC has no write errors. `perf --plays` (`--only NAME…`) goes second by
   second through what plays once: a work act's sign, the bar and the
   heart, a tilt and a lean (driven by `dbg.imu` and `dbg.touch`)
   and the three finishes. A Mac on Bluetooth keeps sending its own `state`,
   so it starts each just after one, and `fps_min_clean` leaves out the
   seconds one came in; it has a budget only for the scenes `--scenes` has.
   The face's stages (`gel_parts`) include `hands_us`, a move's hands and
   their hit rings (the knock's), drawn after everything else. With no
   board, `internal/firmware/bench/bench.sh` plays the same scenes in the
   simulator's board on the Mac and prints each stage's microseconds a
   frame and the slowest second: the Mac's, on one core, for comparing a
   change with the build before, never for these budgets.
   Flash the everyday build (`make flash`) afterwards.
5. When a change could leak memory or wedge the board:
   `internal/tools/boopctl soak` (20 minutes by default, with one 35 s
   silence halfway) ends with no reset, the minimum heap within 2 KB of
   where it stood after the first minute, the board still answering, no
   audio errors, the plain face back with no Moment or emotion
   (within 75 s of calm), and one `ended` for every `do` it sent
   ([linkkit/SPEC.md](../linkkit/SPEC.md) §4), short only by as many messages
   as were lost; one skipped as a name the board doesn't play fails.

**Pass:** all of the above.

### L3: webcam

At bring-up, and when a new screen or a change in colour or motion lands,
if authorised (§6):

1. **Framing:** `internal/tools/boopctl cam frame` finds the screen by
   lighting it white and then turning the backlight off, and saves the
   crop to `/tmp/boop-cam/<checkout>/crop.json`, turned so USB-C is on the left
   (`--usb` says where it is otherwise). If it finds no screen, skip L3
   and say so.
2. **Pattern:** `internal/tools/boopctl cam pattern` samples the test
   pattern: red reads as red (blue means BGR order), white is brighter
   than black (otherwise it's inverted), the UP arrow is at the top and
   the black bar on the USB-C side (rotation). Fix the panel settings
   until it passes and record them in [firmware/README.md](../firmware/README.md).
3. **Clips:** `internal/tools/boopctl cam clip <name>` records up to 10 s
   of a live preset with the clock running (`idle`, `needs_you`, `cheer`
   then a line, or `tap`) and saves a contact sheet of cropped frames.
   Compare it with the simulator's pictures: recognisably the same,
   readable, the right colours, and moving smoothly with no tearing, stuck
   frames or flicker. `internal/tools/boopctl e2e --clip` films a short
   Claude session through the pipeline.

**Pass:** the pattern check passes and the clips match the spec. The
camera judges "looks right"; pixel accuracy comes from L2.

### L4: pipeline over USB

This checks the whole path, hook → app → board, without Bluetooth, which
an agent can't use. `make -C internal e2e` (`internal/tools/boopctl e2e`)
does all of it:

1. `linkkit-bridge` owns the serial port on `/tmp/boop-e2e/<checkout>/usb.sock`.
2. The app runs headless with its own state and sockets, never the
   everyday ones:
   `.build/debug/Boop --headless --state-dir /tmp/boop-e2e/<checkout>/state --link usb:/tmp/boop-e2e/<checkout>/usb.sock --socket /tmp/boop-e2e/<checkout>/boop.sock --brain scripted --name Pip --no-open --debug`.
   The scripted brain makes runs repeatable; `boopctl e2e --brain jev`
   asks Jev, with `BOOP_JEV_KEY`. The volume is 0, so a run is silent on
   the board.
3. The fixtures in `internal/app/Tests/Fixtures/hooks/e2e/` go through the
   real `agent-hook`, run as Boop installs it (`--keep-text`), with the
   run's socket and an empty home. Between payloads they hold
   checkpoints: `expect` (poll `dbg.state` until it matches, within
   `within_ms`, 2000 by default; `shot` on the line saves a screenshot),
   `expect_not` (no match for `for_ms`, or until `until_ms` after the last
   hook), `wait_ms`, and `advance_ms` (moves the app's clock).
4. Latency runs from launching `agent-hook` to the board's `rx.state` going
   up. A hook that changes nothing sends no `state` and is left out.
5. Afterwards it checks the view events' lines in `debug.jsonl` against
   the fixtures' `expect.json` (for the whole run, not named fixtures or
   `--clip`), that no `PRIVATE_` marker from the fixtures reached any app
   file but a call's glimpse (`PRIVATE_ARG_`, `PRIVATE_BRANCH_`: the
   command's words the board shows, kept on the Mac and never sent to
   Jev), and, from `boop.log`, how every Moment Jev made ended (none
   skipped as a name the board doesn't play, none cut short by Jev's own
   next one). One that waited in the queue, or was skipped for waiting past
   its 5 s (15 s for a finish), is fine.

**Pass:** every checkpoint matches, and p95 latency from hook to board is
under 300 ms (about 225 ms measured on the AMOLED over USB).

`internal/tools/boopctl soak --pipeline` loops the same fixtures for
`--minutes`, with a poke between rounds and a quiet minute at the end. It
fails on a board reset, a minimum-heap drift over 2 KB, audio errors, the
app exiting, or anything left on screen (not the plain face, or `attn` or
a Moment still set), and reports checkpoint misses. The CH340 now and then
drops bytes over a long run, so a debug request that loses its reply is
retried once and counted as a link glitch.

### L5: brain

1. First, with no key, `boopdev eval --scripted`: every scenario with the
   expect brain, so anything that fails is the pipeline's, the screen's or
   the scenario's, not Jev's. A code-only change that leaves prompts unchanged needs no
   Jev run. While working, `boopdev eval --only TEXT` (with `BOOP_JEV_KEY`)
   runs the scenarios the change touches. `boopdev eval` runs the quick level,
   for a change to steering or prompts broadly, and `--level standard` runs
   before a branch merges. `make eval` runs the full level only when the owner
   asks or before a release. All of them count against a daily limit of Jev
   requests. The levels, the limit and what a run reports are in
   [EVALS.md](EVALS.md) §2.
   After a change to the written memory's write or checks (`MemoryProposer`, `MemoryPipeline`, `MemoryEdits`),
   `boopdev memory write`, read case by case against each fixture's `accept`, and
   `boopdev memory gates` for a changed question.
   After a change to how prompts or last messages are read (the scrubber, the cues or the
   labeler's instructions), `boopdev read-check`, which fails under its
   floors, and the scenarios with prompts or messages again with `--labeler apple`.
   The scrubber's own corpora, `must-scrub.tsv` and
   `must-keep.txt` in `internal/app/Tests/Fixtures/scrubber/`, run with
   the unit tests; a secret format it missed goes in the first, and text
   it scrubbed by mistake in the second.
2. Read a sample of its passes (`--timeline`, or the run's file it names)
   against the steering files (`characters/boop/steering/`): are the Moments and
   mood changes in character and never nagging, and the words and how
   long each emotion holds right for what happened?

**Pass:** every scenario passes in every run, but for known gaps
([EVALS.md](EVALS.md) §1), and every `always` one does; no pass is dropped; the
slowest pass is under the 1.5 s deadline; and the sample reads well.

### L6: the owner

Only a person can check Bluetooth (`make dev`), real touches, sound
by ear (`boopctl takes`,
`takes --board-volume`, `takes --levels`, `play needs`), real Claude
Code and Codex sessions, the Mac app in the real menu bar, and how Boop
feels. A day of real
use under `make dev` reads back with
`internal/tools/boopctl day --state-dir ~/Library/Application\ Support/Boop-dev`:
what Boop did each hour and why, relaunches included.

## 6. Webcam

The camera is opt-in ([CLAUDE.md](../CLAUDE.md)), and its procedure is the
[`webcam-verify` skill](skills/webcam-verify/SKILL.md). Its
footage stays local, out of git. If framing fails, skip
L3 and report it.

## 7. Evidence

Evidence isn't kept in the repo. Work that needs a record says in its
commit message or pull request what was checked, how, and what it showed,
and anything accepted or changed and why. Raw logs, screenshots and
footage stay local, out of git, as the webcam's footage already does.

## 8. Budgets

The targets Boop is held to, from hook to screen. Where a package's spec
or Boop's code owns a number, that is the source and this
table only gathers them.

**How latency is measured.** The device times each input and message
from when it knew of it to the end of sending the first frame drawn
after it (`app::Latency`, read with `dbg.latency`): a press going down
(BOOT or a touch, which `boopctl latency` puts on the body), a poke's release, a `state` that changes the picture,
and a `do` as it starts to play, so not its wait in the queue. A frame
counts as sent when the AMOLED's push task has finished it, and in the
simulator when it's taken. Each kind keeps its
latest 32 samples for the p95 and the worst. `boopctl latency` adds the
wait before the device stamps it back: it finds the board's clock with
pings and times a press, a `state` and a `do` from when it sent them. A
poke counts from its release, including the 50 ms the device waits to be
sure the finger lifted.

| Path | Target | Source, and what checks it |
| --- | --- | --- |
| Agent event → pixel (the reactive speed: hook → rule → `state` or a rule's Moment, never waiting for the brain) | < 300 ms p95 | This table; `make -C internal e2e` fails over it (`LATENCY_P95_MS`, L4) |
| An input or a Mac message → the frame showing it (the device's reflex speed: a touch's feedback, blinks, the queue, needs you, never waiting for the Mac) | A press 80 ms p95 (100 at worst), a poke's release 80 ms, a `state` or a `do` 100 ms, on the device | `LATENCY_BUDGETS` in `internal/tools/boopctl_lib/`; `boopctl latency` on the board (L2), and `test_device`'s `test_the_redraw_cap_doesnt_delay_a_press` |
| Hook client | Single-digit ms. Connecting and writing share 50 ms for each app listening, then it gives up on it; it exits within 1 s whatever happens. It reads at most 256 KB and keeps fields of at most 200 characters | `HookSocket.send` and `agent-hook`'s `main.swift` in `agent-hooks/Sources/` |
| Hook entry timeout | 3 s in the agent's settings; never reached | `HookInstaller.timeout` in `agent-hooks/Sources/AgentHooks/` |
| Hook server | A connection is read until it closes, is quiet for 200 ms, or reaches 64 KB | `HookServer` in `agent-hooks/Sources/AgentHooks/` |
| Brain, per pass (the deliberative speed, which never blocks the reactive one) | Jev's answer within 1.5 s, one retry included; a late answer is dropped | `deadlineMs` in `mellowharness/Sources/MellowHarness/Harness.swift` |
| A Moment of Jev's wait in the queue | 5 s on the device (its `ttl`), then the device skips it; a finish 15 s, so three in a row each play | `BoopDevice.reactionTTL` and `finishTTL` in `app/BoopKit/DeviceLink/BoopDevice.swift` |
| An `ended` | The link gives up on it at the `do`'s `ttl` plus 60 s | [linkkit/SPEC.md](../linkkit/SPEC.md) §5 |
| An output's `run` | Logged if it takes over 300 ms | `outputSlowMs` in `mellowharness/Sources/MellowHarness/Harness.swift` |
| `state` keepalive | Every 10 s; the device gives up on the app after 30 s | [linkkit/SPEC.md](../linkkit/SPEC.md) §9, `kNoAppMs` in `firmware/src/app/behaviour.h` |
| Protocol message | At most 512 bytes; Boop caps each text field (`attn.project` 47 bytes, `who.thread` 50, the watched agent's `who` 28, …), so every `state` fits | [linkkit/SPEC.md](../linkkit/SPEC.md) §9 for the 512; Boop's caps in `app/BoopKit/Core/StateSnapshot.swift` (`maxSignBytes`, `maxThreadBytes`) |
