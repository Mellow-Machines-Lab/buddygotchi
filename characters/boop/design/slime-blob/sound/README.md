# Nonverbal slime sound handover

The executable
[sfx.js](sfx.js) provides procedural material, emotion and attention sketches. Slimegen cuts the
board's effects from them, and the gel engine's cues sound them at
visible contacts (The board's cues, below). No new speech is synthesized.

## Sound identity

Aim for small, soft, elastic, clean wet-gel contacts with quiet
mechanical keys. Avoid viscous horror, bodily grossness, drum-like pounding,
constant electronic bleeps or a musical layer competing with future voice.
Most mood expression should be visual. Stronger feeling can have faster
or heavier **visible** action without making its whole loop noisy.

[sound-plan.json](sound-plan.json) has a profile for every mood, family
direction, recipe catalogue, three-take sketch variation and quiet mix
parameters. Profiles are tuning plans, not all individually reviewed audio.
The original nine sketch recipes are squish, bounce, wobble, poke, keyboard, tear,
knock_ding, complete and failed. They generate PCM in memory at playback;
two isolated stems, knock and ding, now support contact timing, and two
comedy sketches, a little sneeze and a snore's soft breath. Listen to each
with the sound sketches in the [Character Studio](https://github.com/Mellow-Machines-Lab/buddygotchi/blob/main/characters/studio/README.md)
**Gel on the board** card's **Tools**, or in context with its sound on.

Three variant indices are supported; short material effects vary pitch,
texture seed and resonance slightly. The alert changes knock count but
keeps its ding notes fixed. Success/failure vary texture seeds, not their
meaning. These are starting timbres for review—not a claim that all moods
already have three independently art-directed finished sounds.

## Greetings and acknowledgements

Each of these rig clips carries one cue at the motion's contact. The
engine picks one sound with its separate audio seed. The mixer applies
the mood's pitch and gain, ducks the clip under speech and respects mute.

| Rig clip | Cue | Sound |
| --- | --- | --- |
| `greet-peek` | `peek_contact` | A rising peek or an airy hush |
| `greet-bob` | `bob_contact` | A quick low bob |
| `greet-sway` | `sway_contact` | A rounded rise and fall |
| `greet-reach` | `reach_contact` | A quiet upward stretch |
| `ack-nod` | `nod_contact` | A low nod or a brighter pip |
| `ack-bow` | `bow_contact` | A sinking bow |
| `greet-bound`, `greet-spin` | `return_reveal` | One of three rising return signatures |
| `ack-glow`, `ack-bounce` | `thanks_reveal` | One of three settling thanks signatures |

These contacts sound during idle or active work. A grab, sleep, lost link,
waiting, listening or another scene suppresses the accent. A wake or alert
keeps its own audio. No timer, work loop or mood change triggers these clips.
In Studio, open **Gel on the board → Tools → Sound sketches**. Click
**Welcome back** three times and **Thanks** three times to compare all six
signature contours. The eight briefer accents have separate buttons.

## Where each sound belongs

| Physical cue | Sound and timing |
| --- | --- |
| Body reaches meaningful compression | Short squish at compression; skip minor breathing |
| Body lands after a real hop | One soft plop at contact, not at takeoff |
| Large elastic rebound | Optional wobble on first rebound, not every oscillation |
| Finger indents gel | Tiny poke; drag remains mostly silent until release/landing |
| Key contacts keyboard | Soft Mechanical thump and quiet key return on selected paw beats |
| Tear lands on desk/body | Occasional subtle plip; do not sonify every flowing tear |
| Alert appears | Two knocks for permission, one soft tap for feedback, none for plan review. All use the same ding. |
| Confirmed successful result is revealed | Thicker short celebration swell, no full BGM |
| Confirmed failed result/tool warning | Distinct descending/soft sputter cue, never trophy notes |

Use **semantic cue IDs** from the same animation clock: body_contact,
key_contact, screen_knock, alert_reveal, success_reveal, failure_reveal.
Give every cue instance a unique identity (request/action, iteration,
contact index). Schedule once, drop stale cues after interruptions, never
replay an elapsed cue on mood retarget or variation switch. Audio latency
compensation belongs to the output backend and must be measured.

Do not run a second timer playing evenly spaced clicks. Randomness first
chooses contact choreography; SFX can select or omit those real contacts.
Pitch/gain jitter is small and bounded. Moving a click off its actual
frame to make it sound random breaks synchronization.

## Mood changes the performance, not the notification identity

- Calm: routine resting/idle silent. A notable gesture
  may use a tiny gel accent where permitted; no periodic idle soundtrack.
- Happy/excited/amused/pleased: buoyant rounded contacts, modestly brighter
  resonance; excited gestures can be busier but the sound gate stays sparse.
- Curious/focused/determined: precise contacts,
  thoughtful pauses; determined is steady, not angry percussion.
- Proud/mischievous: firm clean accent and small settling wobble, no
  prerecorded laugh or spoken expression in this phase.
- Annoyed/grumpy/angry: compact lower/stronger contacts with
  bounded clustering; don't make every aggressive movement audible.
- Sad/wounded: softer, lower, slower contacts;
  liquid tear accents, not sobbing recordings or guilt sounds.
- Surprised: one brief pop/freeze then silence.
- Affectionate/lonely: timid soft touches, long spaces.

For `needs_you`, the request determines the rhythm. Permission and older
untyped requests knock at 900 and 1200 ms. Feedback uses the first tap at
55% strength. Plan review goes directly to the reveal. Each opening ends
in the same two-note ding at 1440 ms. The opening plays once per request.
Only a permission or untyped request gets audible climb contacts at 20 s.
The Mac can send a kind-specific recorded call, an optional shared pointer
and up to two reminder rounds while the same request is in front. Changes
of mood or title never restart the opening. The combined sketch remains
available in the studio.

## Quiet policy and future voice space

Keep the shipping voice-first policy as reference.
The plan file records the local target constants. Routine desk and idle
loops are silent. Attention/result cues remain whole recognizable
one-shots, once per event, then silence. Mute must silence everything.

The first waiting request owns the speaker. Keep the opening ding
clear for 2.2 s from arrival. A later round reuses the same protected
ding, followed at least 1.1 s later by a call. A second line can point
to the desk after another 4–5.3 s. The host picks the words and leaves
the stronger knock clear. A matching request number keeps the original
knock clock. Clearing the request cuts any remaining voice or ring.

## Script storage is not the shipping audio format

The studio's audition synthesizes the sketches live. Slimegen renders the
board's effects at 11,025 Hz, 8-bit, into `slime.h` (`kClip`, `kSamples`).
The shared effects mixer plays 41 samples totalling 287,217 bytes. The
eight short accents and six signature takes account for 27,237 bytes.

## Definition of done

Approve a few material timbres on the intended speaker, then tune mood
families and state-specific contacts. Implement clock/cue deduplication,
interrupt/mute/ducking, measure audio latency, and audition representative
work/alert/success/failure scenes in context. Mark sound-plan/coverage
status only after hearing the integrated result. No paid generation or
voice-bank additions belong to this milestone.

## The board's cues

The gel engine (`render/gel/engine.cpp`) takes the scene's actual contacts
each frame, a gag's after the scene's, and makes a cue of those that may
sound; a frame stepped again makes none, and it emits no separate timed
events. Sound uses its own seeded random source (the engine's seed XOR
0xa511e9b3), leaving motion unchanged. A cue keeps its contact's request,
generation, iteration and index.
Ordinary rig clips at the desk have a 0.25 contact probability. Desk loops,
idle loops and comedy contacts stay silent. The greeting and acknowledgement
clips follow the rules above. Other active states sound on their first
iteration. Reveal guards keep request identity
across mood retargets and repeated result loops, in a bounded history of
the last 64 requests.

`key_contact` maps to nothing on the physical board,
`body_contact` to squish, `screen_knock` to
knock, and `alert_reveal` to ding. Only explicit success maps to complete;
a successful finish a size above small maps its reveal to cheer and its
landings to bounce instead ([CONTINUITY.md](../CONTINUITY.md), Finishes);
explicit failure and tool error map to failed. Neutral starting/helper/reply/
stopped reveals receive a small squish. Neutral completion is silent.
`sneeze_contact` maps to sneeze, `zoom_contact` to bounce and
`breath_contact` to breath, two sketches added for the comedy. There
is no tear/landing/rebound sound without an authored visible contact.
The ding uses fixed variant 0, seed 53, pitch 1 and gain 0.45, with its existing
880 and 1318.51 Hz notes; mood never retunes it.

The board's face hands its cues to the device (`render/gel/face.cpp`):
one more than 150 ms late for the device is dropped, and a new request, a
state change or a fresh needs-you silences what the last left. The
device's effects mixer (`firmware/src/voice/effects.h`) plays at most four
at once, a fifth replacing the oldest, fades each out over 4 ms, ducks
routine ones to a quarter under a line and leaves needs you's, a finish's
and an error's whole. Volume zero is silence. The plan's future voice
windows (0.45 s routine and 0.12 s after protected audio) stay metadata.

### Mac work expressions

The Mac’s local work bank sometimes mixes in `vroom`, a soft two-part
imitation with three pitch variations. Render it at 11025 Hz on load.
All variants share one repeat exclusion and use the same volume, quiet
rules and speaker as the other work sounds. The keyboard has its own beat.

### Mac trial keyboard

The Mac window and Studio share the Soft Mechanical recipe. Each strike
blends a matte thump with a short switch closure and quiet release. The
two layers use 80% and 20% power weights. Each of the 27 strikes measures
9.5 dB lower in RMS than its original at the same gain. The Mac uses
the 80 ms `keyboard` sound as a work indicator. The desk mixer
(`simulator/web/crew-keys.js`) selects beats on the same work
clock and per-session offset as the captured poses. It uses the gel’s
340 ms alternating paw rhythm. The window approximates that timing for
the live desk and plays lighter taps during reading, commands and active
chat. These taps indicate agent activity, not physical keystrokes.

Up to nine visible workers have different pitches. The mix selects one
strike at a time, spaces them by at least 84 ms and lowers the gain as
more workers join. Only idle buffers on the simulator’s existing audio
output carry them. A foreground cue, speech or silence gate discards
unfinished taps. There is no second audio clock or new board message.

A poke on a working desk can add a short `poke` over the keys under the
same volume and silence rules. A stroke has no added cue. The desk keeps
its rhythm during either touch.

`test_gel` (`test_main.cpp`) checks all ten greeting and acknowledgement
clips and all fourteen samples. `test_requests.cpp` checks that routine
loops stay silent over ten minutes of work, twenty minutes of idle and
five of sleep, that a request dings once
whatever changes (a mood, a name, a lost link), each ding variant 0, seed
53, pitch 1 and gain 0.45, that a finish loops six times with one fanfare,
and that sound's randomness changes nothing drawn. The device mixer's
limits are `internal/firmware/test/test_effects`'s. Timbres remain
sketches; mathematical checks do not establish listening quality on a
speaker.

Choosing a sound sketch in the studio, or **Stop sound**, turns the board's
sound off, so an isolated timbre audition cannot layer over the scene.
