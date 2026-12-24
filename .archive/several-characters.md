# Several characters: swapping who Boop is

Removed on 2026-12-24, at Michael's word. The code is gone from the tree; git
keeps it (the last commit that has it is the parent of the commit that added
this file). The pack itself stays: `characters/boop/` is still one folder,
apart from the engine ([CHARACTER.md](../characters/CHARACTER.md)). What went is
the choice between packs.

## What it was

One engine, many characters. You named a folder, and the Mac app, the board's
firmware, the simulator, the tools and the tests all ran that character.

## How it worked

| Part | What it did |
| --- | --- |
| `BOOP_CHARACTER=<path>` | Named the pack for the app, `boopdev` and the tools. Without it, `characters/boop/` |
| `charactergen.py --which` | Printed the pack in use, for scripts and tests |
| `charactergen.py --check [PACK]`, `boopdev check [PACK…]` | Checked any pack, or every pack in `characters/` |
| `.character-build/packs/<id>/` and `packs/chosen` | What the app bundled, with a file that named the pack |
| `requirePack("boop")`, `requireVoice()` | Skipped a test of Boop's own words or takes when another pack was chosen |
| Demo names as `PACK/NAME`, and `packs.js` | The demos and the Character Studio kept each pack's apart |

## An example

```sh
BOOP_CHARACTER=characters/pixel make flash   # the board's face
BOOP_CHARACTER=characters/pixel make dev     # the Mac's
```

A second pack, Pixel, was once here to prove that the split held.

## Why it went

There is one character, on one board, and no second one is planned. Every
tool and about 130 tests still paid for the choice.

## What stayed

- The board's `hello` names its pack, and the Mac offers its own firmware to a
  board with another one: an old board may still have Pixel's.
- Tests load small made-up packs with `CharacterPack(directory:)` or
  `charactergen.py`'s functions, to check the rules for a pack's files.

## To build it again

Read the pack's folder in three places: `CharacterPack.active`,
`bundledCharacter()` and `charactergen.py`'s `PACK`. Then give the tools' own
paths (`PACK`, `VOICE`, `VOICE_FILE`) the same rule.
