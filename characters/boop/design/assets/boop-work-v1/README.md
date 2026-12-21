# Boop work expressions for the Mac simulator

[The expression list](plans/expressions.json) selects 50 short recordings
from the current voice card for focus, joy, play, sadness, irritation and
setbacks. The Mac also renders three playful `vroom` variants locally.
The [original plan](plans/collection.json) retains 35 English phrases in
two deliveries and defines 11 eligible work categories. Only “On it!” is
in the background mix. It has a 12% chance on an eligible first sound
within 40 seconds of starting work, with at least four minutes between
uses across the room. Keep task descriptions for direct questions.

The scripts use the voice bank's tier 5 collection rules and its existing
calm and happy directions. The recordings use Boop's voice and pitch.
See [the manifest](manifest.json) for per-take settings, source hashes
and review flags. Both original PCM and the robot-soft render are here.
Human listening and hardware review are pending.

From the repository root, rebuild offline with
`python3 characters/boop/tools/voicegen/work.py simulator/web/dist`.
The simulator build also runs this step. It checks the script and render
against the manifest and writes the matching index and audio into the
simulator. The normal card and its version stay unchanged.

Run `node --test simulator/tests/crew-voices.test.mjs` after building the
simulator. The work categories in `Core+WorkKind.swift` and the plan must
agree. The work player uses no synthesis service at runtime.
