# The Mac app: a map of the code

What ships on the Mac. The app does all of Boop's thinking; the board draws, plays and feels
touch. How it fits together, and why, is in
[documentation/architecture.md](../documentation/architecture.md). This page says where to look.

| Folder | What it is |
| --- | --- |
| `Boop/` | The menu-bar app: its windows, and the readers of the Mac that need AppKit. `main.swift` starts it, or `--headless`, or `--snapshots` |
| `BoopKit/` | Everything else, with no window: a library that the app, `boopdev` and the tests all run |
| `BoopCards/` | `boop-cards`, the small tool server agents hand Boop cards through |
| `tools/` | The scripts that build `Boop.app` and the page that draws Boop on the Mac |
| `CBoopVersion/` | The version, from the root's `VERSION` |

## BoopKit, in the order an event meets it

| Folder | Its one job | Start with | Its tests (`BOOP_TEST_FILTER`) |
| --- | --- | --- | --- |
| `App/` | The runtime: starts every part, joins them, and carries out what they decide | `Runtime.swift`, `Runtime+Launch.swift`, `Pipeline.swift` | `Runtime`, `Replay` |
| `Adapters/` | An agent's hook line becomes an event | `Adapter.swift` | `Adapter`, `ClientCompatibility` |
| `Prompt/` | Your words and the agent's, scrubbed and cut to a reading | `PromptIntake.swift` | `Prompt` |
| `Signals/`, `Presence/` | What Boop notices of your day, your hands, and whether you are there | `Signal.swift`, `PresenceDetector.swift` | `Signal`, `Presence`, `Along` |
| `Transcript/` | The strict shape of each kind of row | `TranscriptRow.swift` | `TranscriptRows` |
| `Core/` | The plain rules: sessions, Doing, needs you, the front agent. Makes the `state` | `Core.swift`, then `Core+….swift` by subject | `Core`, `Watch`, `GoldenState` |
| `Page/` | All that is true at one moment, for whoever decides or writes; the feelings | `PageBuilder.swift`, `PageFields.swift` | `PageTemplate`, `Feelings` |
| `Decision/` | The questions about a moment, one file each in `Decisions/`, and the rules that answer | `AllDecisions.swift`, `RulesDecision.swift` | `Decision`, `RulesDecision`, `MoodRules`, `Noticings` |
| `Outputs/` | The answers become one Moment, within the limits | `MomentOutput.swift`, `MomentRule.swift`, `Limits.swift` | `MomentRule`, `OneMoment`, `Skit` |
| `Voice/` | What Boop can say aloud: the takes, their labels, live speech | `Voice.swift`, `NearestRecording.swift` | `Voice`, `RecordingSearch` |
| `Writer/` | Your own Claude Code or Codex, writing Boop's line | `LineWriter.swift`, `WriterAnswer.swift` | `LineWriter`, `OneVoice` |
| `DeviceLink/` | Boop's messages to the board, on LinkKit | `BoardState.swift`, `BoardMoment.swift` | `BoardMessage`, `DeviceLink` |

And beside that path:

| Folder | Its one job | Start with | Its tests |
| --- | --- | --- | --- |
| `Cards/` | What an agent hands Boop: a card, a show, a line | `Card.swift`, `Show.swift` | `Cards`, `Show`, `Scene` |
| `Memory/` | The readers that fold the transcript, the written memory, the dream | `Memory.swift`, `MemoryStore.swift` | `Memory`, `Growth`, `Closeness` |
| `World/` | The client of the world's server | `WorldLink.swift` | `World` |
| `Harness/` | The general parts that know nothing of Boop: page templates, steering files, the model slots | `DecisionModel.swift`, `WriterModel.swift` | `Harness`, `PageTemplate` |
| `Character/`, `Buddies/` | The pack, read; and the buddy that runs it | `CharacterPack.swift` | `CharacterPack` |
| `Demo/` | A demo's script, played on the runtime | `DemoScript.swift` | `Demo` |

The app's windows are in `Boop/Views/`: `PopoverView.swift` (the window and its tabs),
`StackView.swift`, `SettingsPane.swift` and `Onboarding/`. Their look is `Theme.swift`,
their colours, turned from Boop's own, are `Tint.swift`, and every page's frame, Boop in front of its colour over a page, is `Desk.swift`.

## One event, from the hook to the screen

Claude finishes a turn on "search". Each step names the code that runs.

1. **The hook.** `agent-hook` writes one line to Boop's socket. `Runtime.hook` gets it.
2. **An event.** `Adapter.event` makes it one, and `PromptIntake.split` takes the agent's words
   out of it.
3. **The rules, at once.** `Pipeline.agent` logs the event and calls `Core.handle`, which answers
   with effects. `Runtime.run` carries them out. One of them is the new `state`, so the screen is
   right before anything is decided.
4. **Its reading.** `Pipeline.read` logs what the agent's last words said, never the words.
   `TranscriptView` writes the event's line and its facts.
5. **The page and the answers.** `PageBuilder.page` gathers what is true, and `RulesDecision`
   answers every question in `Decisions.all`.
6. **The Moment.** `MoodOutput` moves the mood. `MomentOutput.run` makes the one Moment, with
   `MomentRule` for its size and move.
7. **The board.** `MomentPlayer.play` sends it, as `BoardMoment` shapes it, and its sound. The
   board says when it `ended`, and `Runtime.device` logs that.
8. **In Lively, the words.** `Runtime+Writer.swift` wakes `LineWriter` with its own page, and the
   line plays as the same Moment's late half.

The same flow with real data is in
[architecture.md](../documentation/architecture.md#turn).

## Where to make a change

| To change | Go to |
| --- | --- |
| What Boop says, its moods' texts, when it holds up a sign, a small habit | `characters/boop/steering/`, with no code ([CHARACTER.md](../characters/CHARACTER.md)) |
| A question Boop decides, or its choices | One file in `BoopKit/Decision/Decisions/` |
| What Boop understands of what you say to it | The pack's `words.md`, read by `Decision/SaidWords.swift` |
| When a mood starts, and how it fades | `Decision/MoodRules.swift` |
| How big a finish is, or its move | The pack's `manners.md`, then `Outputs/MomentRule.swift` |
| Which agent is in front | `Core/Core+Watch.swift` |
| The reminders of a request | `Core/Core+Nudges.swift` |
| Something new to notice of your day | A source in `Signals/`, its reader in `Boop/` |
| What the page tells a model | `Page/PageFields.swift`, and the template in the pack |
| A message to the board | `DeviceLink/`, and [linkkit/SPEC.md](../linkkit/SPEC.md) for its limits |
| A setting | `App/AppSettings.swift`, then `Boop/Views/SettingsPane.swift` |

## Check it

```sh
make -C internal build                                 # everything Swift
BOOP_TEST_FILTER=MomentRule make -C internal test      # one part's tests; leave the filter out for all
.build/debug/boopdev eval                              # the brain, over whole scenes
.build/debug/Boop --snapshots DIR                      # every window as a picture
.build/debug/Boop --headless --state-dir /tmp/b --debug  # the whole app, with no window or Bluetooth
```

The rest is in [internal/VERIFICATION.md](../internal/VERIFICATION.md).
