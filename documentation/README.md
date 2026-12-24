# <a id="detail"></a>Where everything is

Boop's docs come in two layers, on the same topics. **The pages** in this folder explain each
topic whole, in plain words, with examples. **The references** hold the exact contracts, and
each sits beside the code it describes. The code is the source of truth for both.

To read the pages as one designed page, with a menu, open [wiki.html](wiki.html). It is made
from these files, so edit the Markdown, then run `make -C internal wiki`. The first five pages
are also the guide you can send to someone: `wikipage.py OUT` writes it with its pictures.

A long list in a page is folded in a `<details>`, so the page reads as a story and still holds
everything.

| Topic | Read to understand it | The exact detail, beside its code |
| --- | --- | --- |
| What Boop is, and a day with it | [overview.md](overview.md) | [README.md](../README.md): install, run, and the privacy promise |
| How Boop behaves | [behaviour.md](behaviour.md) | [characters/CHARACTER.md](../characters/CHARACTER.md): its moods, faces, words and voice, and what the pack must hold |
| What you see | [design/guidelines.md](design/guidelines.md) | [design/screen-guide.md](design/screen-guide.md): positions, sizes, timings. [slime-blob/](../characters/boop/design/slime-blob/README.md): how the gel moves |
| How it works | [architecture.md](architecture.md) | [app/README.md](../app/README.md), [firmware/README.md](../firmware/README.md), [linkkit/SPEC.md](../linkkit/SPEC.md), [simulator/README.md](../simulator/README.md), [internal/world/README.md](../internal/world/README.md) |
| Everything Boop can sense | [signals.md](signals.md) | [app/README.md](../app/README.md), and the pack's [everyday.md](../characters/boop/steering/sign-lines/everyday.md) |
| The words we use | [words.md](words.md) | The type each row names |
| Where it stands, and what is next | [status.md](status.md) | [internal/TESTPASS.md](../internal/TESTPASS.md): every feature, as a case to test |

## <a id="work"></a>To work on Boop

| To | Read |
| --- | --- |
| Set up a Mac, or work across the three repositories | [CONTRIBUTING.md](../CONTRIBUTING.md) |
| Know the rules, the commands and what each folder holds | [CLAUDE.md](../CLAUDE.md): written for agents, true for people too |
| Find the code for a thing in the Mac app | [app/README.md](../app/README.md) |
| Check a change: every level, tool and time budget | [internal/VERIFICATION.md](../internal/VERIFICATION.md) |
| Check how Boop decides | [internal/EVALS.md](../internal/EVALS.md) |
| Change what Boop says, or how it thinks | [characters/boop/steering/](../characters/boop/steering/): the souls, the moods' texts, the writer's instructions, the dream |
| Look at the character while you change it | [characters/studio/README.md](../characters/studio/README.md) |
| Write, play or film a demo | [characters/DEMOS.md](../characters/DEMOS.md) |
| Cut a release | [the release skill](../internal/skills/release/SKILL.md) |
| See an idea that went, and why | [.archive/](../.archive/) |
