# Boop Simulator

Updated 2026-12-17. A board with no board: the firmware's own code in a
web page, for development, tests and demos, and, in a window of the Mac
app's own, Boop's body on your screen for anyone without one. It's
Boop's only. Its page and core ship in Boop.app; nothing here is in the
firmware.

```sh
brew install emscripten node # the web firmware and the Mac window's desk artwork
make -C internal simulator   # builds it, then serves http://127.0.0.1:8206/
```

It draws the staged pack's face, Boop's gel, on the AMOLED board. Add
`?zoom=2` for a bigger one. It uses no Bluetooth, so an agent's shell may
run it.

**The Character Studio alongside.** The same server serves the
[Character Studio](../characters/studio/README.md) at
`http://127.0.0.1:8206/characters/studio/`, which the page's link opens:
the character's moves, faces and moments. The studio's board is this
`Board` too, one of its own: the server serves the page's files again at
`/simulator/`, where the studio looks for them
([characters/studio/README.md](../characters/studio/README.md), On the
board). It is the studio's only server: with `--capture-dir DIR` it saves
the review clips a pack's tools record, only from its own page, and closes
an upload gone quiet for 15 s (`--upload-quiet SECONDS`);
`--characters DIR` serves another folder of packs, and `--voice FILE` puts
another voice file on the board's card than the chosen pack's.

**On your screen.** In the Mac app the simulator is Boop's body for
anyone without a board: a small board on the screen, the size a board is
on a desk, over every app and Space, in every build of Boop.app.
Onboarding offers it when there's no board ("No board? Put me on your
screen"). In **Settings → Sound & Display → Show Boop**, choose **On this Mac**
or **Physical board**. Both use your real hooks and brain
(`DeviceChooser`, in `app/BoopKit/DeviceLink/`).
The choice is kept from launch to launch, and on the screen the app
never uses Bluetooth. The same board messages pass through `BoardLink`.
The Mac's window also receives a local list of active desks. Boop looks at your
pointer from where it is on the screen (`Anchor.onScreen`), which moves
with it. The browser's page and its USB socket are for the tools
(`boopctl sim`, the studio, `Boop --headless --link usb:…`), not the app.

**Connections on the Mac.** Right-click Boop and choose **Settings…** or
open Settings from the menu bar. Both open the same window. **Connections**
shows Claude Code and Codex under **Agents**, and Apple Mail, Calendar and
Reminders under **Apps**. Opening this tab checks access without prompting.

Choose **Set up** beside Codex. **Show chats already in progress** starts
selected. Turn it off before clicking **Connect** to rely on hooks alone.
For an existing connection, choose **Manage** beside Codex to change it.
Updates and automatic repairs preserve your saved choice. While enabled,
Boop checks recent local Codex Desktop turn IDs, times, status and tool
types to show running chats it missed. It skips messages and commands.
Recovered activity changes the display only. It cannot trigger approvals
or completions.

**Personal alerts (Mac trial).** In **Connections**, choose the app to
connect. Settings and the floating Boop step aside for the macOS prompt.
Settings returns to the same page after you answer. If an update requires
consent again, **Reconnect** reuses your saved list choices or Mail opt-in.
After a denial, allow access in **System Settings → Privacy & Security**
and return to Boop. Each app’s detail page also has a **Refresh** button.

- Leave Apple Mail open and choose **Connect** or **Reconnect** beside it.
  If macOS denied access, check **System Settings → Privacy & Security →
  Automation**. The first check is silent. Boop checks for new unread
  Inbox arrivals about every 30 seconds and groups bursts for 90 seconds.
  During a pause, access can remain granted.
- Calendars and reminder lists each need their own macOS permission.
  **Connect all** selects the current eligible lists in that group after
  approval. You can finish setting up the other services on the same page.
  **Choose lists…** lets you pick individually. Choose **Manage** to change
  alert types or use **Select all** and **Deselect all**. New lists stay off.

Mail filters the Inbox for recent unread messages, excluding junk and
deleted items. Only numeric IDs return to Boop. A restart or pause
resets the silent baseline. To test delivery, wait for the first scan,
send yourself a message and leave it unread for a full check.

Meeting, invitation, cancellation and timed reminder signs open Calendar
or Reminders. Tap the morning briefing or choose **Today** beside
**Morning briefing** in Connections to see upcoming timed items.
The Mac window reads a rolling 14-day schedule, refreshes after store
changes and checks once per minute as a fallback. The page sees only the
current sign. No meeting or task enters the agent roster or device link.

All six signs share a single two-note ding with the
[Windows companion](windows/README.md). Under **Settings → Sound & Display
→ Personal alerts**, choose **Ding only** or **Ding + voice**. Quiet and
mute silence both sounds. The Mac waits up to 2.4 seconds for a busy
speaker and drops interrupted playback.

**Cuss** on the same tab controls strong language in reactions and spoken
mail. It starts off. Upgrades keep the previous **Swearing** setting and
ignore the retired mail switch. If Swearing was on, spoken mail now uses
the explicit recording too. Calendar alerts, reminders and the morning
briefing stay gentle.

**Threads (Mac trial).** Boop follows active sessions automatically.
With two or more sessions, one large Boop sits above a row of up to
nine thumbnails per page. Each session has a named desk. A helper shares its parent's
desk. White names mean work, including a chat or a wait for a tool.
Each desk follows its own activity. The workers share Boop's mood and
move at different points in the cycle. Work speeds up to 1.25× with
two or three workers and 1.6× with four or more.

Tap the sparkle inside the upper-left corner of the Mac screen for the
mode and service status. Tap again to close, or wait three seconds. One
outlined sparkle means **Standard**. A cluster means **Lively**. The icon
steps aside for listening, notifications and the board’s own action band.
The bezel remains free for dragging. Lavender means starting, unverified
or checking, blue means
ready, mint means recent use and coral means a service needs attention.
The worker above the thread row is about 9% larger while typing and
makes room for the microphone when listening. The Lively label follows
the same service results as Settings. **Ready** means both services have
answered. **Jev active**, **Voice active** and **Active** reflect actual
use of Jev, speech or both within five minutes. **Partial** or **Check
setup** means you can check the individual results in **Settings → My Boop
→ Lively services → Manage**.

After Jev and speech both succeed, the Mac can send one optional caption
alongside the badge state. The first confirmation per launch or changed
setup starts a silent 3.2-second power-up. A spark travels from the badge
to the live gel. Starburst, Orbit and Aurora take turns without immediate
repeats. The words come from the selected tier. Tapping the sparkle during
the effect reveals the precise status. Reduce Motion keeps the caption still.
If a question or other foreground action owns the display, a pending
celebration can wait up to 12 seconds. An interruption ends it. Ordinary
polls, repeated checks, reconnects and activity expiry never request a replay.

In the Mac trial, each active desk has a keyboard pitch and its own
rhythm. A single worker usually starts a group of two or three taps every
one to two seconds, with occasional longer runs. Looking things up, chatting
and running a command sound lighter. Waiting on a tool, waiting for an
answer, and finished desks are silent. The current page shares one speaker.
The keys indicate activity, not the exact timing or number of tool calls.
Quiet, temporary hush, mute, a call, listening, sleep, turning Boop over
or an attention request pauses the keys.

In the Mac window, routine work sounds like a little creature concentrating.
Two white arcs identify the speaker. Expect hums, sighs, huffs and an
occasional cheer or playful “vroom vroom” according to Boop’s mood.
The first sound is due after 16–28 seconds of working, then every 75–120
seconds per eligible worker. Only a new worker can occasionally say “On it!”
The oldest due desk goes first. A room normally spaces starts by 24–40
seconds. A second due desk can sometimes join the final 140 ms of a sound.
Quiet, calls, sleep, 90 seconds without input and Needs You silence the
background. Foreground sounds and touches interrupt it.

A failed call or timeout can prompt a brief “Aiya!” or “Oof” on that desk
before its next routine sound. It has five seconds to play and respects the
room pause. Empty searches and denied requests do not trigger this reaction.
All 11 work categories share the same expression bank. Chat and display-only
recovered sessions stay quiet. Edits and execution enter work immediately.
A turn with only research or similar lookup tools enters work after a minute.
Ask Boop directly for a description of its task. Background playback is local.

In a live session only the first waiting desk rings and speaks. Each
round has one or two lines. There are at most three rounds. An idle
Mac keeps the yellow desk and pauses its sound. Returning, renaming
the thread and switching desks all preserve the original wait timer.
Short work wins can say a single word. A quiet chat reaction goes to the
desk that replied. See G14 and G16 in `internal/TESTPASS.md`.

A yellow name and bubble mark a question, approval or plan review.
Select a desk to see what it needs and, after five seconds, how long
it has waited. Only the first request makes sound. Permission
knocks twice and climbs once at 20 seconds. A question gets one soft
tap and a tilt. A plan gets a document and a thinking pose. All three
ding. Other desks wait quietly. When the next request moves up,
its opening starts fresh and its elapsed
time still counts from the original request. Answer in the agent.
Raw Codex permission hooks never turn a desk yellow.

Success earns a muted green check. The window cycles through four
celebrations and five breaks, including tea, a stretch and a melt.
The Done sign lasts 2.2 seconds, or 3 seconds for the hiccup.
Reduced motion and calls keep the poses still and skip straight to tea.
A coral cross means failed and a square means stopped. Each result
stays up to 12 seconds from the end of the turn, regardless of read status.

Idle sessions stay in the ordinary drawer. A single worker uses the ordinary
view. A solo success can show a break if the screen is free. Cards, pictures,
shows, requests, sleep, listening and the drawer take precedence over
that solo break. Click the title below the resting Boop to open its session.

The window shows the session title supplied to the Mac window
(up to 200 characters). A title that fits stays still. A longer title
pauses at each end as it scrolls. Tap a thumbnail to read its title from
the start below the large Boop. The dot, open arrow and yellow request
count stay in place. Reduce Motion and calls keep the labels still.
While the title is missing you may see a project or temporary chat number.

To change a thread title, rename it in the agent app. The window prefers
the current title even if an older trial saved a custom label. Right-click
Boop and choose **Size** to enlarge the window.

An agent can optionally include a topic in its existing `status` call
as `short_name`. No other model call or subscription is needed. The first
accepted suggestion replaces an automatic short name. The window prefers
the actual title over both kinds of automatic label.
Codex Desktop needs a matching host thread ID. A shared process or a
guess from the only active desk cannot assign a name. The Mac keeps
up to 512 names with hashed session keys and their source in its own
local store. Temporary names are never saved.

Tap a thumbnail to bring its Boop forward. Tap or stroke the large Boop
to interact with it. A waiting Boop keeps its alert and briefly lights
up around the edges. The selected title and activity form a two-line
caption beneath Boop. Click either line to open that session on the Mac.
**Needs approval**, **Needs input** and **Review plan** tell you which
action is waiting. Drag working thumbnails to rearrange them. Use the
arrows or swipe across the row to change pages. Tap the yellow count
to cycle through requests, including those on other pages.

New work comes forward when no request is pending. The oldest pending
request takes priority. The front request gets an opening
close-up (3.6 seconds for approval, 3 for feedback or a plan). If the
request is still waiting eight seconds after reaching the front, Boop
shows that desk for another 3.6 seconds with “Still waiting for you!”
The Mac uses the second line of the opening round for a short recorded
phrase such as “When you're ready”. This adds no ring. Boop also shows
the existing approval climb up close at 20 seconds. Feedback and plans
keep their gentle follow-up poses at desk size. A reply or dismissal
ends the close-up. Missed close-ups never queue up for later.

Each fresh win follows its own celebration for 2.2–3 seconds. A failure
gets 2.5 seconds. Results within four seconds share one close-up.
Chat replies and stopped turns stay at their desks. An acknowledgement
has a 60% chance of a close-up. A worker speaking has a 20% chance
and the later break after a win has a 10% chance. Those last two share
a 45–90 second pause. Reduce Motion, calls, resting the
body face down, sleep and listening suspend automatic close-ups.

All Boops stay blue. Match the dot beside the selected title to the
one on its thumbnail. A working Boop can react to a tap while its paws
keep typing. Reading and running use softer strokes. Tool waits rest
the paws. A touch never answers a request.

Hold the side button to talk. The selected thread stays in front while
its Boop listens. Requests remain visible and can come forward after
release. A direct “What are you doing?” refers to the thread selected
when listening began. A missing desk never transfers a question to a
peer. Named projects and fleet questions keep their own scope.
The local status sign never sends speech or instructions to an agent.

The Mac checks active Codex and linked Claude Desktop names once a
second. Claude Code in a terminal updates on the next hook with a title.
Renaming preserves the selection and the original request timer.

`Core.crew(at:opens:)` uses the board's groups and the drawer's row IDs.
`Runtime.onCrew` carries the list to the local WebKit page only.
Every enlarged Boop uses the live 502 × 410 firmware panel from the first
frame, including switches, zooms, waits, results and breaks.
`web/crew.js` uses the primary board for a matching request or Moment.
Otherwise one silent `web/crew-focus.js` instance renders the selected desk.
The main frame loop drives it. It has no voice card, microphone or host link.
If that instance fails to load, the primary board takes the screen.
Reduce Motion holds a full-resolution pose. Thumbnails use captures
timed by `web/crew-motion.js`.
For each desk, recent tap pressure fades between gestures. The optional
`feelings` snapshot supplies ten local weights and, only with an active
Lively profile, a temperament. The live face and work delivery use those
weights. An optional `face` on a desk gesture lets the host match a voice
to the face already performed. Only valid gesture-specific faces are
recorded as `desk_face`. This is a suggestion. The Mac checks it against the
mood after processing the touch. A changed mood supersedes a local touch
face without stopping the worker’s paws. A matching signed Moment uses the
primary board until the sign clears. Real requests still take priority.
None of these fields change USB.

Each desk keeps its own three-second poke run. A live body touch goes
through `Runtime.petDesk` into the shared care and mood rules. It never
presses the underlying board’s card, finish or request. During a sign or
a request, the enlarged gel follows a stroke while keeping its expression.
If a sign starts or ends mid-stroke, the same gesture follows the same
desk onto its new renderer. A replacement request cannot inherit it.
Reduce Motion holds the pose. No contact arc is drawn.
With Node 22+, `web/crew-art.mjs` records the built firmware into
`web/dist/` as `crew.png` and a `crew-*.png` sheet for each face listed
in `crew-faces.json`.
The Mac mixes the Soft Mechanical keys from Boop’s sound bank into idle
audio buffers on the board’s existing speaker. Speech, reactions and
alerts have priority. Switching desks never repeats a knock.
The board protocol is unchanged. The physical build shares the gel renderer.

**Its window** (`app/Boop/BoardWindow.swift`) draws the case and is the
hand. In the ordinary view the firmware reads the screen as it reads
a board's touch chip, button and motion sensor.

| You | The board feels |
| --- | --- |
| Click or drag on the screen | A finger on the panel: a poke, a stroke, a hold, a drag up for the drawer |
| Press the button on its side | BOOT; hold it to talk |
| Drag it by its case | Picked up as it starts to move, carried, and put down where you let go, wholly on the screen |
| Swing it back and forth while you carry it | A shake |
| Double-click the case | A thump |
| Right-click, Turn face down | Turned onto its face (do not disturb); a click on its back turns it up |
| Right-click, Size | The board's own size, or 1.5 or 2 times it |
| Right-click, Put Boop away | Unplugged. Choose **Settings → Sound & Display → Window controls → Show Boop** to bring it back. |

`app/tools/simulator.sh` puts the page, the core and the pack's voice in
Boop.app's Resources (`make bundle`) and beside a debug binary
(`.build/debug/simulator/`, `make -C internal build` and `app`), building
the page first when it's stale, with no browser, server or socket. The
page tells the app each line the board says, and each power-on as the
cable plugged in afresh, and the app sends the board its lines by
script. The board in it runs at a board's pace, 30 frames a second, on a
timer a hidden page doesn't slow (`Board.awake`, `Board.pace`), so it
keeps time behind a locked screen. A build made with no Emscripten has no
body on the screen and offers none.

## One core, two builds

```
                        ┌─ boop-sim.wasm ── the page (web/): <boop-simulator>
 simulator/core/ ───────┤
 the simulated board    └─ native build ─── the Mac: tests, tools, CI, with no browser
```

**The core** (`core/`) is the firmware's portable code (`render/`, `app/`
and `voice/`) and LinkKit's device library, with a stand-in for the
hardware (`sim_hal.h`), on the firmware's hosted board
(`firmware/src/board/hosted/`), a board with no hardware of its own,
which the Mac's mirror of the board runs too
([characters/CHARACTER.md](../characters/CHARACTER.md) §9). It takes USB's messages as the firmware's loop
does: in order, with a `dbg.*` message ending the batch, so the messages
after it wait for the next pass. Both builds run the same `Board` (`board.h`), so
they show the same board: the hosted board itself (`hosted()`: its USB,
its loop and its frames), with the simulator's card, sound and inputs
on top. A scenario or the Studio can play a move no Moment names yet with
`{"t":"dbg.clip","name":"flop"}`, one of the pack's rig clips by its id
(firmware/README.md, Hands, the glass, turning round and the knock), and turn a rule of
the gel's motion layer off with `{"t":"dbg.motion","rule":"face","on":false}`.

| Build | By | Runs | For |
| --- | --- | --- | --- |
| `boop-sim.wasm` | `web/build.sh` (Emscripten), on `firmware/tools/wasm.sh`, which builds the mirror's too from the sources `firmware/platformio.ini`'s `[hosted]` lists for the native env | In the page, which calls it for each pass of the board's loop and each chunk of sound | The page, here and embedded in a site |
| `firmware/.pio/build/native/program --live` | PlatformIO's `native` env (`firmware/tools/pio.sh run -e native`) | A process in real time, its USB a serial port, with nobody looking at it | Tests, `boopctl` and CI, with no browser |
| `firmware/.pio/build/native/program` | The same | Frozen at 0, moved only by `dbg.*` messages | `boopctl sim` and the golden pictures ([internal/VERIFICATION.md](../internal/VERIFICATION.md) L1) |

Power off ends the board and power on makes a new one, so nothing the
firmware knew survives and each power-on has a new boot ID, as on a real
board.

## The board it simulates

The AMOLED board, the one board Boop runs on. Every message, every
gesture and every pixel is the firmware's own code on both, so the two
can differ only where the firmware asks the hardware for something: the
board's `Hal` (`firmware/src/app/device.h`) and LinkKit's `Platform`.
Each of their members is in this table, with what stands in for it here,
and `tests/test_parity.py` fails when one is added and not listed:

| Part | The board's | In the simulator |
| --- | --- | --- |
| Screen | `nativeSize`, `allocateSurface`, `releaseSurface`, `quickerCopy`: the panel, its frames in PSRAM, and a quicker copy of the gel's material there | The face's panel: 502×410, the AMOLED's, its corners rounded as the AMOLED's are and transparent, since the panel shows nothing there. Every pixel is the firmware's; the page draws nothing on it |
| Touch | `touch`, `touchLifted`, `touchLifts`: the touch chip, through its calibration (`touchRaw`, `setTouchCal`, `touchCal`), which nothing here needs | The pointer on the screen: a touch on Boop's body is a poke, as on the boards, and letting go is a lift, which ends the touch at once, as the AMOLED's touch chip reports one, and a drag or a wiggle another touch (a stroke however quick, a tickle, a boop on the nose). One off the body is the screen's: a drag there is a swipe between agents, and a click nothing. Held still a second on the needs-you screen, it dismisses it; held on the gel's face, it leans in, and dozes past 5 s. A click or a drag answers an invite as a tap or a stroke does on the board (firmware/README.md, The invite). On the gel, dragged up from the strip, it pulls out the agents' drawer, a drag on its rows scrolls them, and a click on a row picks it. The board sees a press however soon it's let go, since a click is over sooner than it looks |
| BOOT | `bootDown`: the pin | The button under the screen, or Space, and on your screen the button on the case's side; hold it to talk |
| Motion | `motion`: the QMI8658 | The same readings, lying flat on the desk from power-on, played by the page's `Hand` for each move: with `motion`, buttons that move the board as it feels it (Shake, Pick up and Put down, Thump, Face down and Face up), and on your screen your hand on its case. No move leans it: it always lies level, so the gel never sloshes to a side as it does on a board held at an angle |
| Sound | `say`, `hush`, `effect`, `stopEffects`, `audioOut`, `ampOn`: the DAC and its amp | The firmware's own samples (`app/sound.h`, the code the boards' sound task runs), at the pace a DAC plays them. A browser plays nothing until a click, so the first touch of the board, its screen or BOOT, turns it on, as Sound on does; once Sound on or off is clicked, that's the choice |
| Backlight | `setBacklight` | The screen dims as the firmware dims it |
| Card | `cardState`, `copyBegin`, `copyAppend`, `copyEnd`: the microSD | A voice file: the page fetches one (`voice="…"`), and it can be ejected and put back. On the Mac, the chosen character pack's voice file (its `voice/voice.bin`), or with `BOOP_SIM_CARD=DIR` a folder that is the card, where `dbg.card` copies a voice file as on a board |
| Power, reset | `bootId`, `resetReason` | Power off and Reset, each power-on a new boot, its reason always `power`. The card stays in its slot through both |
| Clock | `realMs` | The Mac's clock. The page runs the board's loop every 4 ms, or at the `pace` it's given (33 ms on your screen, a board's 30 frames a second), on a timer of a worker's when it must keep time hidden (`awake`) |
| Who it is | `deviceId`, `fwVersion`, `gitSha`, `boardName`: its Bluetooth address, its build's version and commit, and which board it is | `b00p-0000` (or `board-id`), `sim` for both versions, and no board's name: it's built with the app that carries it, which offers it no firmware and shows its own version alone |
| Bluetooth | `bleState`, `bleName` | None: `off`. The app's link is its USB |
| Memory | `heapFree`, `heapMin` | None to report: 0 |

## The page

One script, `web/boop-simulator.js`, with the core beside it
(`boop-sim.js`, `boop-sim.wasm`). `web/build.sh` puts all three, and the
local page, in `web/dist/`:

```html
<script type="module" src="boop-simulator.js"></script>
<boop-simulator voice="voice.bin" controls></boop-simulator>
```

The board is drawn as a thing on a desk: the AMOLED's panel under black glass with round corners, BOOT with "hold
to talk · Space" beside it, and Sound on, which stands out until the
sound is on. The Power, Reset and card buttons (`controls`) and the
motion sensor's (`motion`) sit in a row under them, wrapping at the
screen's width, and the case moves as they move the board: shaken, held
up off the desk, bumped by a thump (not with reduced motion). The status
line under it is a part, `boop-simulator::part(status)`, that a page may
hide, and `--fit: none` keeps the board its own size rather than
shrinking to the page.

| Attribute | What |
| --- | --- |
| `zoom` | How many times as big the screen is drawn (1 without it), shrunk to fit a narrower page |
| `voice` | A voice file to fetch for the card |
| `usb` | A WebSocket that is the board's USB cable, one WebSocket message per LinkKit message each way |
| `controls` | Adds the Power, Reset and card buttons. Sound on is always there |
| `motion` | Adds the motion sensor's buttons. The page's own `index.html` has them |
| `demo` | A recording to play (below) |
| `board-id` | The board's id, its `hello`'s, so boards on one page differ (`b00p-0000` without it) |

`web/build.sh` builds the staged pack, `boop-sim.js` and `.wasm`, which
every board on the page runs. The demos play on it.

The element's `board` (once it has fired `ready`) is the board itself:
`send(line)` is a host's message on USB, and it fires `line` for each the
board says, `frame`, `parts` (`{"backlight":255,"amp":false,"card":"ok"}`,
whenever one changes) and `power`. The script knows nothing of what the
board's messages mean: they pass through it. The script exports the
rest of a page's hand: `SHAKE`, a shake as the motion sensor reads it,
for `board.motion`; `TAP`, where a poke lands, on the dome above the nose
(on it is a nose boop), for `board.touch`; `STROKE`, a finger's path across the
face, and `TICKLE`, a finger wiggling in one spot, each point for
`board.touch` 60 ms apart; and `HEARTBEAT_MS`, how often a page that
keeps a board company says its `state` again, as the demo player does.
`Board.make` compiles a build's WebAssembly once for every board a page
makes from it.

Crew can move just the gel with `board.drag(x, y)` and `board.endDrag()`
in the same 320 × 240 coordinates. These drive the face springs directly
and produce no panel presses, releases or USB input.

`Hand` is a hand on the whole board, for a page that moves one: `pickUp`,
`putDown`, `shake`, `thump` and `face(down)` each play the motion sensor
the readings such a move gives it, held up a hand never quite still, and
the firmware says what it felt. The element's motion buttons and the
window of Boop's body on your screen both use it. A reading is held for
its time by the board's own passes (`board.after`), so a thump's 40 ms
jolt is one whatever the `pace`.

## Demos

`make demo` shows a character pack's demo here
([characters/DEMOS.md](../characters/DEMOS.md)). A demo is a script the
Mac app plays, and the app can't run in a browser, so the page plays a
**recording** of it: every message the app sent the board, with when,
so the firmware in the page does what it did, with no app behind it.
The screen is still the firmware's own drawing, and you can still poke
it. The page opens at `http://127.0.0.1:8206/?demo=boop/finishes` (the
pack, then the name), and `?demos=all` plays every one, one after
another, with a list to jump to one.

`tools/demos.py` (`make demo`) does it all: it asks which demo and where,
lists them, plays them and records them. A recording is checked in beside
its script, `characters/PACK/demo/recordings/NAME.json`. It's made by
playing the script through the real headless app
(`Boop --headless --demo SCRIPT --record FILE`) with the Mac build's board
as its device, and takes as
long as the demo runs; `make -C internal demos` records several at once.
To play, `demos.py` lays the recording out in `web/dist/demo/PACK/`, with
`NAME-voice.bin`, a voice file with only the takes it says, cut from the
pack's voice then (`tools/voice_subset.py`: about 70 KB for a minute's
demo, where the whole voice is 5 MB).

A recording (`DemoRecording`, `app/BoopKit/Demo/`), the start of Boop's
`demo/recordings/demo.json`:

```json
{
  "version": 1, "character": "boop", "name": "Boop", "face": "gel", "length": 87,
  "script": "13976110452d4fbd9d19db4370195479f2b24bfbda9b82dd1d26683345774dad",
  "takes": ["borrowed.salut__calm", "…"],
  "events": [
    {"at": 0, "line": "{\"t\":\"state\",\"base\":\"asleep\",\"mood\":\"calm\",\"busy\":0,\"vol\":6,\"when\":[\"day\"]}"},
    {"at": 0.002, "line": "{\"t\":\"state\",\"base\":\"idle\",\"mood\":\"calm\",\"busy\":0,\"idle\":1,\"vol\":6,\"when\":[\"day\"]}"},
    {"at": 2.004, "cause": {"kind": "prompt", "text": "You ask Claude: “Add keyboard shortcuts”"}}
  ]
}
```

`script` is the SHA-256 of the script it was recorded from, which
`demos.py` adds, so it knows when the script has changed since. `takes` lists the takes it says, for its voice file. An event is one or
more of:

- **`line`:** a message, sent to the board as it was.
- **`effect`:** what the creature does at that message, in words, when it's
  something to see: `Boop makes a curious face and says “…”`,
  `Boop shows that it needs you`. The recorder writes them, since it knows
  what the messages mean and the page doesn't.
- **`cause`:** what happened, in words, with a `kind` for its icon:
  `prompt`, `tool`, `tool_failed`, `compact`, `needs_you`, `tap`, `gesture`,
  `press`, `hold`, `talk`, `back`, `wait`, `done`, `failed`, `stopped` or `note`.
- **`input`:** what to do to the board itself: `tap`, a finger on its
  screen, which the board reacts to by itself, as it does to a real one;
  `hold`, one kept there for the event's `hold` seconds (the demo's
  `DemoScript.holdSeconds`, past the board's hold on the needs-you screen;
  1.2 for a recording that doesn't say); `press`, BOOT; or a touch the
  board knows by itself (a demo's `gesture` step): `stroke`, a finger
  dragged slowly across the face; `nose`, a boop on its nose; `tickle`, a
  finger wiggling in one spot; or `dizzy`, a shake on the motion sensor.

The page tells it as a story under the board (`DemoPlayer`): each cause,
and under it each effect. Nothing of it is on the board's screen. Play, Pause and Restart are there; paused or over, the page
keeps the board company as an app does, so it doesn't take its app for
gone.

## USB

The board's USB carries LinkKit's messages
([linkkit/SPEC.md](../linkkit/SPEC.md)) and `dbg.*`, and nothing about
them differs from a board's.

**The page's**, served by `web/serve.py` (`make dev` starts it beside the app, `make -C internal simulator` alone), is a Unix
socket, `/tmp/boop-sim-usb.sock`, that keeps a bridge's rules
([linkkit/SPEC.md](../linkkit/SPEC.md) §8). A client's message longer
than a message may be is dropped whole, as a board drops it. So the
tools and the Mac app reach the board in the browser as they reach one
on a bridge ([internal/VERIFICATION.md](../internal/VERIFICATION.md) L4):

```sh
BOOP_BRIDGE=/tmp/boop-sim-usb.sock internal/tools/boopctl ping
BOOP_BRIDGE=/tmp/boop-sim-usb.sock internal/tools/boopctl run     # every scenario, as on a board
.build/debug/Boop --headless --state-dir /tmp/boop-sim-state --link usb:/tmp/boop-sim-usb.sock --brain scripted
```

Only this Mac can reach it: the page is served on 127.0.0.1 and the
socket is its user's alone. The newest page to open is the board.

**A board that comes or goes hangs up.** The page plugs its cable in
afresh at every power-on and reset, and the server hangs up on its
clients whenever a board plugs in or leaves, as a board that restarts
drops its Bluetooth link. So the app connects again within a second and
greets the board that's there now, rather than wait up to 10 s for its
next keepalive with a board that's forgotten it.

**What the board shows.** `GET /board` (`/board/NAME` for a cable) sends
the board `{"t":"dbg.state"}` as a tool on the cable would, so the
clients hear the reply too, and answers with the board's reply, or
`null` when no page is open or it says nothing within a second. Beside it,
`/characters/` is the repository's `characters/` folder, tidied first,
so nothing outside it is served.

**Several boards.** One server can give each of several boards its own
cable: `--cable NAME=SOCKET`, once for each, in place of `--socket`. Each
cable is a WebSocket at `/usb/NAME` and its own socket, and there's no
`/usb`. The page shows them side by side with `?boards=NAME,NAME`, each
with the id `b00p-NAME`:

```sh
python3 characters/charactergen.py --stage
simulator/web/build.sh
python3 simulator/web/serve.py --cable left=/tmp/boop-sim-left.sock --cable right=/tmp/boop-sim-right.sock
open 'http://127.0.0.1:8206/?boards=left,right'
BOOP_BRIDGE=/tmp/boop-sim-right.sock internal/tools/boopctl ping
```

One simulator runs at a time. A second fails at once ("port 8206 is in
use: is a simulator already running?") and leaves the first's socket
alone, and so does one given another `--port` while something still
answers on the socket. A socket nothing answers on is a stale one's, and
the next simulator replaces it. Stopped by Ctrl-C, SIGTERM or SIGHUP (a
closed terminal), the server removes its sockets, unless a newer one has
taken the path since; only a kill leaves it behind, for the next to
replace (`tests/test_serve.py`).

**The Mac build's** is a pseudo serial port, which bridges and tools open
as they open a board's `/dev/cu.usbserial-*` (`core/port.h`). It prints
where it is (`port /dev/ttys004`), and `BOOP_SIM_PORT` names a path that
will lead there:

```sh
BOOP_SIM_PORT=/tmp/boop-sim.port firmware/.pio/build/native/program --live
BOOP_PORT=/tmp/boop-sim.port internal/tools/boopctl e2e     # hooks → headless app → bridge → the simulator
```

Three things a cable does that the port does too:

- **It has no rate.** A pseudo-terminal refuses the board's 460800 baud:
  `linkkit-bridge` goes on without one, and `boopctl` opens it at a
  standard rate.
- **Nobody listening hears nothing later.** With nothing reading, what
  the board said 500 ms ago is thrown away, so a tool that opens the port
  later hears only what's said from then on. A tool that pauses with the
  port open keeps reading as it waits (`boopctl`'s soak and perf do), or
  what comes unasked, such as an `ended`, is lost.
- **A long reply arrives whole.** A screenshot is far more than the port
  holds at once: the board waits for its reader, and gives up on one that
  takes nothing for 250 ms.

## The core's settings

In its environment, or from the page's attributes:
`BOOP_SIM_ID` (the device's ID, `b00p-0000`
without it; the page's `board-id`), `BOOP_SIM_FROZEN` for the page's core
(its clock frozen at 0 and no boot ID, as the Mac build's is without
`--live`, which `boopctl mirror` plays scenarios on), and on the Mac
`BOOP_SIM_CARD` (the card's folder) and `BOOP_SIM_PORT`.

## Tests

```sh
make -C internal sim-test
```

- **`tests/test_core.py`**, the Mac build in real time, driven over its
  serial port as a board is: it says hello and draws by itself, the
  face fills the panel it's given, every power-on is a new boot, and a
  `say` plays at the pace a DAC would (the output's time within 10% of
  the `say`'s length, as the boards' takes check holds them). Of the port:
  it's a serial port at the path asked for, what nobody heard is
  forgotten, a long reply arrives whole, and a debug message ends a batch
  of messages that arrive together.
- **`tests/test_serve.py`**, the page's server and its socket, on a free
  port and a socket of its own: a second server leaves a live socket
  alone, whichever port it's given; a stale socket is replaced, and a
  file that isn't a socket is left; SIGTERM and SIGHUP remove the
  socket, but not a newer server's at the same path. With `--cable`, each
  board has its own socket and no default one, all removed at the end; a
  cable whose socket is live stops the server and takes back the sockets
  it made; and a cable needs a name and a socket of its own.
- **Thread row and gestures.** After the web build, run
  `node --test simulator/tests/crew*.test.mjs` from the repository root.
  `crew.test.mjs` checks desk selection, gestures, activities and timing.
  `crew-board.test.mjs` checks firmware captures, all faces and knock timing.
- **`tests/web.test.mjs`**, the WebAssembly build under Node, driven as
  the page drives it: hello and drawing, the face's panel, a touch
  that's a poke however soon it lifts, BOOT held as talking, a new boot, a
  shake and face down and up through the motion sensor, a hand's moves
  (`Hand`) each felt as the board's own gesture, a thump, a pick-up, a
  shake held, a put-down, face down and up, at a pass every 4 ms and
  every 33, a
  `say`'s sound asked for a chunk at a time, and the card staying in its
  slot through a reset. The board is the AMOLED's: its motion sensor flat
  from power-on, and a finger's lift ending its touch on the next look.
  Boards side by side each say their own id.
  Then the page's cable carrying whole messages both
  ways, a board plugged in or out hanging up on the clients, a 900 KB one among them, and keeping a bridge's rules: a client
  that stops reading dropped while another hears every message, and a
  client's message over 512 bytes dropped whole; two cables, each page's
  messages reaching its own socket and no other's; `/board` answering with
  the board's `dbg.state` and not a line before it, a tool hearing it too,
  and `null` with no page; the studio served beside the page, a `..`
  kept inside `characters/`, and the page again at `/simulator/`; a
  recording played into a board in
  order; and a voice file cut down to a demo's takes that the board plays
  from.

- **`tests/test_parity.py`**, the table above against the firmware's
  headers: every member of the board's `Hal` and LinkKit's `Platform` is
  in it, and nothing else; and every move the board's motion sensor can
  feel (`motion_gesture.h`) has a move of `Hand` for it. `make -C internal
  mirror` runs it too.

The sound and card tests need the chosen pack to have a voice file, and skip without one.

The page's core is held to the Mac build's pixels by `make -C internal
mirror` ([internal/VERIFICATION.md](../internal/VERIFICATION.md) L1), and
Boop's body on your screen is checked end to end, in its real window, by
`make -C internal body` (L0).

## Not yet

Simulated Bluetooth, an inspector for the messages and the queue, and
the device-level checks (L2) run against the simulator as a matter of
course.
