# Boop's voice bank

The beta plan has 4,592 source takes. The active pack uses 4,064 of them.
Count a recording once even when several replies use it. A generated file
doesn't establish how a line sounds or whether a physical speaker plays it.

| Source | In the manifest | In the active pack |
| --- | ---: | ---: |
| Original sentences, words and sounds | 557 | 557 |
| New shared reactions | 2,979 | 2,979 |
| Call me | 1,056 | 528 |
| Total | 4,592 | 4,064 |

**Original 557 takes.** The 86 sentences in `plans/sentences.json`
have 133 recordings. The 212 words for replies and skits have 424,
two deliveries each. The original recordings use ElevenLabs' stock
voice Callum (`N2lVS1w4EtoT3dr4eOWO`), model `eleven_v4`, seed 42.
Each master plays 1.55 times higher and 1.15 times faster with ffmpeg
before conversion to 8-bit. The bright, flat and glum deliveries
use the bank moods `happy`, `calm` and `sad`. The plan’s `deliveries`
map B, F and G to a mood, audio tag, direction and faces. IDs follow
`<entry id>__<mood>`, such as `word.success.done__calm`.

**Call me (tier 4).** Each title has a welcome, a thank-you and a
successful finish in each of 22 speaking faces, for 66 takes. The beta
includes Your Majesty, Boss, Bro, Bruh, My Man, Master, Captain and Bestie.
Chief, Coach, Legend, Champ, Fam, Big Dawg, Darling and Sweetheart stay in
the source bank. Only `activeTitles` in `plans/collection.json` selects
which titles go into the two built files. Changing it requires a rebuild.

**Shared reactions (tier 5).** The 1,131 entries in `plans/collection.json`
cover 119 words, 409 phrases, 130 vocal sounds and 473 sentences. Each
entry names its own `faces`. Each face gets a separate take using the
acting tag from `plans/addresses.json`. Together with the original bank,
that gives 3,536 takes shared by everyone, including people with Call me off.

Of these, 100 are reserved for the front request. Each of the 12 permission,
12 feedback, 12 plan review and 14 shared pointing lines has two readings.
Every line has a calm reading. Its second reading is curious for questions
and plans, happy for permission and pointing. The generated table assigns
each speaking face exactly one reading. These fixed scripts include no
thread content. Playback uses the local card.

Boop speaks English. Reserve other languages for brief exclamations
and familiar greetings, such as “Aiya!” or “Hola, hola!” Keep full
welcome messages, requests and updates in English. Review the actual
`spoken` script alongside the bubble when adding a recording.

The entry's `part` and `meaning` route a reply or skit. For a sentence,
`meaning` names the aside and the optional `tag` narrows when it fits.
The board shows the short ASCII `text`. If present, `spoken` supplies the
words to record in their own script. `language` identifies the language
for review. An entry marked `pixel` points to an older dictionary entry
for its wording. These takes use Boop's current voice throughout.

| File | What it is |
| --- | --- |
| `manifest.json` | Every take: its entry, delivery, script, length, review status, generation settings, the master's hash and its two files |
| `dictionary.json` | The original words, phrases, sounds and their intents |
| `plans/sentences.json` | The original sentences, their deliveries and the voice settings |
| `plans/addresses.json` | The English titles, lines and acting tags for each face |
| `plans/collection.json` | Shared reactions, their faces and the active title list |
| `provenance.json` | Where the audio came from and how it was treated |
| `audio-pcm8/robot-soft/` | What voicegen builds the board's voice from: mono 8-bit unsigned, 11.025 kHz WAVs |
| `audio-pcm8/original/` | The same takes before the robot-soft chain |

The masters stay outside the repo. The manifest keeps their hashes.

`characters/boop/tools/voicegen/record.py` records takes. From the repo
root, `python3 characters/boop/tools/voicegen/record.py --tier 5 --dry-run`
lists missing takes across all five tiers without spending credits.
An empty list says the manifest has all the IDs. Check the scripts,
audio hashes and active pack with
`python3 -m unittest internal.characters.test_voice_sentences`.
The build tool `voicegen.py` produces `voice/voice.bin`
and `mac/takes.tsv` from this folder (characters/CHARACTER.md §8). Rerun
voicegen after any change here. Update the board card with the matching
`voice.bin` before testing a new version.
