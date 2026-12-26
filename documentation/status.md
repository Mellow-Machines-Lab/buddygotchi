# <a id="status"></a>Status and what is next

As of 2026-12-24, on the local branch `feature/tonight-2026-12-23`, which is not on main yet. This part goes stale first: update it when a feature lands.

## Where things stand

| Area | State | Notes |
| --- | --- | --- |
| Needs you reminders | Mac trial | Boop revisits the front agent for a check-in and follows its approval climb. Reminders pause while the request waits in the row, and never because you are away. Repeated rings require the updated simulator or firmware. Physical speaker check pending. |
| Calendar and Reminders | Mac trial | Connect all current lists or choose individually. Read-only alerts, morning briefing and Apple Mail share a ding and optional speech. All sources start off. |
| Outlook alerts | Windows trial | Standalone WebView2 window with read-only classic Outlook and Microsoft Graph sources. Live Windows verification pending. |
| One UI for any number of agents | built, check on the board | The top line, the row of small Boops and the list, on the board and in the Mac window. Flashed and measured on 2026-12-20: the `agents` scene draws 30.6 frames a second. Open: a slow first second after boot, and the taps' sizes, CJK names and the list's scroll by hand on the board. |
| Release | v1.0.0 out | Released 2026-12-05 as an ad hoc signed app and a board kit. Not yet tried on a factory-fresh board or a clean Mac. Developer ID signing and notarization come later. |
| Watching agents | built | Claude Code and Codex on this Mac. Cloud sessions are not seen, because they run no local hooks. |
| Codex approvals from its sidebar | built, check with a real one | Off until you turn it on. Not yet seen with a real approval. |
| Chat mode and work mode | built, check on the board | Not yet measured on the real board. |
| The rules | built | Boop is whole with no key. |
| Feelings and whims | built | The rules weight faces, asks and whims by Boop's feelings, and they bend when it speaks. Whims ran on the board on 2026-12-13. No new clips yet: a whim plays one the rig has. |
| Skits, invites, remarks, asides | built | Held invites and two more occasions are built, to be checked on the board. |
| The voice | beta | The 4,218 active takes include 3,690 shared recordings, 94 of them the noticings' lines. The [source bank](../characters/boop/design/assets/boop-voice-v1/README.md) keeps 4,722 takes. Full listening review and physical speaker checks remain open. |
| Titles | beta | Three souls call you something now and then (`calls`). Eight active titles have 528 takes in all: a welcome, an acknowledgement and a successful finish per speaking face. Eight more titles stay in the archive. |
| Cards, held pictures, the show | built | Tried with Claude Code only. Codex is untested. |
| Chinese, Japanese and Korean text | check on the board | The app and [shared renderer](product.md#ui-words) support mixed scripts. Check the smallest labels, cuts and wrapping on the AMOLED. |
| XP, ring, league | built | A hidden closeness between you and Boop scales work XP by 1 to 2 (`Closeness`). The Boop tab says it in words, with what it does to XP; no page shows the number itself. |
| Memory and the dream | built | The dream writes `MEMORY.md` again in one question to your own agent tool (`DreamWrite`), in either tier. |
| Standard and Lively | built, check in the app | Lively is a tool to think with, with a soul. With no speech key the writer picks a recorded take for its line, or a sound goes with it (the ladder). Not yet heard on a board. |
| Full voice | prototype, Lively with a key | Boop says the line the writer wrote out loud, made by ElevenLabs as it speaks (about 1 s a line), on a developer's key. A board whose firmware takes speech plays it on its own speaker, streamed over Bluetooth or USB (`BoardSound`). Open: the board's speech by ear, its speed over Bluetooth, and who pays for speech. |
| Jev as the decision model | built, not wired in | It answers from the page in about 0.1 s, with the rules behind it. In the evals on 2026-12-23 it passed 30 of 35 scenes, where the rules pass all. Before it's wired in: tune its moods and faces, a key row in Settings, and say in the README what it's sent. |
| The writer | prototype, Lively's | Built and run on real models (80 wakes, `.archive/mind-live-run.md`); each of the six other souls ran once on 2026-12-21. It replaced Jev and the night's written lines. Open: not heard by ear or tried on the board, and what a day costs a plan is not measured or capped. |
| The Mac app: window, stack, menu bar | built, try by hand | New on 2026-12-24, and in Boop's own colour since 2026-12-25. Every page is drawn and checked by `Boop --snapshots`, and the stack is worked in its real window by `make -C internal body`. Not yet lived with for a day. Other people's Boops come onto the globe once the world's server that sends their `utc_offset` is deployed. |
| The board's UI review | built, check on the board | Merged 2026-12-05: Boop keeps its oval, a trophy stays whole on the screen. |
| The board's new look | built, check on the board | New on 2026-12-24: cards with no box and Boop beside them, one sign for everything Boop says, held up in its hands and the same on the board and the Mac, a row that never moves, plain hands. On 2026-12-25 the letters became rounded (Nunito), what leaves the screen fades, and the drawing got about 10% faster, measured on the board: 38 fps at work, 29 with six agents, a tap answered in 67 ms. With the new desk and the held sign it is the same, but 28 while a sign is up over six agents, whose row now stays under it. Open: a look at the real panel, a real finger, and sound under load. |
| Boop's voice on each body | built, not yet listened to | The selected body speaks: the board, the simulator, or the Mac when no board is selected. A selected board that drops off leaves Boop quiet, with a notice. The recorded lines said while an agent works now play on every body. Checked in a real window at volume 0. Waiting with the window closed takes about 1% of one processor core and 100 MB. Open: a listen on the Mac, the simulator and a real board. |
| Boop on your screen | built, hidden | In every build of the app. One setting shows it, `offersSimulator`; debug mode does too, and `simulatorForEveryone` would show it to all. Its own end-to-end check passes, and its page draws every scenario as the simulator does. Not yet used by a person for a day. At work it takes about a fifth of one processor core, most of it WebKit showing 30 frames a second. |
| Film demos | built, shoot untested | Animatic and stills work. The shoot mode has not run on a board. |
| Boop notices you (signals) | built, check in the app | Seven sources and their noticings, with recorded lines; the alerts report as signals, and with a board Boop tells of them itself. Run headless with dev lines; the badges' parse and Open-Meteo checked live. Open: the readers and the alerts in the running app and on the board, and a day of noticings beside real work. |
| Limits, signed out, the reply's first line | built, check in the app | New on 2026-12-24. Claude's count was read live from Claude Code. Codex's was read live too, but its last count was weeks old. Open: neither compared with the agent's own usage page; no real signed-out turn seen yet, and Boop can't tell it from an account on hold, so its words fit both. |
| Face and shape passes | built, check on the board | The lean keeps the oval; clearer determined, cheeky and miffed faces. |

## Not built yet

- The writer's lines for noticings and alerts, by ear and on the board.
- Full voice past the prototype: the board playing it, a key that isn't a developer's, the
  writer's lines heard by ear.
- On the board: the lean under a finger while a card is held; the tired droop between calls.
- Two more held pictures that need numbers from the agent: a meter and a number with its trend.
- Seeing cloud agent sessions (a relay is one option).
- A Developer ID, notarization, and updates inside the app.
- The gel's lane scaling with its panel, so a small Boop can be drawn small.
- Remove Boop's body on your screen, now a debug setting.

## Checks only the owner can do

- Boop's signals in the app: allowing the calendar at its prompt (once), typing a city in
  Settings, and a day of noticings beside real work.
- A tap on the board brings forward the exact terminal tab, in iTerm2 and Terminal.
- Setup on a real launch: macOS's own questions one after the other, Connect with a real board, and
  the alert card under the menu-bar icon.
- An update of a board that runs older firmware than the app carries.
- From a chair: the light sway, the nod with the cupped ear, every text size.

## Ideas

### <a id="grouped-alerts"></a>Group related alerts by volume (backlog)

Give one cue for a group of new arrivals. Vary the line and gesture so a person can tell a quiet
morning from a busy one without hearing an exact count. Count distinct new items locally. Keep
the first mail scan after waking silent. Never replay the overnight inbox or read message
content aloud.

| New items | Mail | Upcoming meetings | Reminders due together |
| --- | --- | --- | --- |
| One | “You’ve got mail!” | “Meeting coming up.” | “A reminder for you.” |
| 2–10 | “A bunch of mail came in.” | “A few meetings coming up. Check your calendar.” | “A few things are due.” |
| 11 or more | “Your inbox is filling up fast!” | “Packed schedule today. Check your calendar.” | “Lots due together. Check your reminders.” |

Try several takes per group. With both explicit mail switches on, try “Hella emails,
motherfucker!” for a batch and “A shitload of email!” or “A shitload of email, motherfucker!”
for a flood. Keep calendar and reminder lines gentle. Tune the time windows separately for each
service and keep urgent individual alerts actionable. These are proposed lines only.

Personal alerts to revisit later include overdue and completed tasks, all-day and date-only
items, birthdays, holidays and regional costumes for Boop, shared-list changes, location alarms,
reschedule notices and snoozing. Other mail clients, notifications from other apps, account
actions and other platforms remain ideas.

| Liked | Later | No, for now |
| --- | --- | --- |
| Regional holidays · "Out of juice" when an agent hits its limit · a hatching egg on first run · rare shiny moments · reactions to agents' stock phrases · a bug jar that fills over the week · a hidden quirk for each Boop | It remembers its biggest win and worst run · "ask it things" · parcels: each idle agent as a parcel at Boop's feet · a desk clock when nothing runs | Pushes to your phone · ears that always listen · routing or touching approvals · a usage meter · dictating a prompt through Boop |
