# Boop work lines

The 35 English lines in [the plan](plans/collection.json) each have two
deliveries. A task has three phrases and general work has five. Use short
present-tense lines. A task tag can establish what an agent is doing. It
cannot establish a percentage, elapsed effort, successful outcome or need
for help.

The scripts use the voice bank's tier 5 collection rules and its existing
calm and happy directions. The recordings use Boop's voice and pitch.
See [the manifest](manifest.json) for per-take settings, source hashes
and review flags. Both original PCM and the robot-soft render are here.
Human listening and hardware review are pending.

From the repository root, rebuild offline with
`python3 characters/boop/tools/voicegen/work.py .character-build/pack/work`.
Staging the pack also runs this step (`charactergen.py`). It checks the
script and render against the manifest and writes the matching index and
audio. The Mac streams them to whichever body is selected (`WorkLines`). The normal card and its version stay unchanged.

Run `BOOP_TEST_FILTER=WorkLines make -C internal test`. The work categories in `Core+WorkKind.swift` and the plan must
agree. The work player uses no synthesis service at runtime.
