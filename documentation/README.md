# <a id="detail"></a>Where everything is

Two guides explain Boop. Start with the one that has your question.

| Guide | Read it to know | As a designed page |
| --- | --- | --- |
| **[What to expect from Boop](product.md)** | What it does, seen from the outside: how it behaves and how fast, what you see, what it notices, what leaves your Mac | [product.html](product.html) |
| **[How Boop is built](architecture.md)** | What happens inside: an event followed to the screen, the decisions and why, the rules for a change | [architecture.html](architecture.html) |

Each fact is in one of the two, and each guide links to the other. A long list is folded in a
`<details>`, so a guide reads as a story and still holds everything. The pages are made from the
Markdown: edit that, then run `make -C internal guides`. `guides.py OUT_DIR` writes each as one file
you can send to someone.

The **references** hold the exact detail, and most sit beside the code they describe. The code is the
source of truth for all of it.

| For | The reference |
| --- | --- |
| The words we use: one concept, one word | [words.md](words.md) |
| Where it stands, and what is next | [status.md](status.md), and [internal/TESTPASS.md](../internal/TESTPASS.md): every feature, as a case to test |
| Installing and running it | [README.md](../README.md) |
| The board's screen: positions, sizes, timings | [design/screen-guide.md](design/screen-guide.md). [slime-blob/](../characters/boop/design/slime-blob/README.md): how the gel moves |
| Its moods, faces, words and voice, and what the pack must hold | [characters/CHARACTER.md](../characters/CHARACTER.md), and the pack's [everyday.md](../characters/boop/steering/sign-lines/everyday.md) |
| Each part's code | [app/README.md](../app/README.md), [firmware/README.md](../firmware/README.md), [linkkit/SPEC.md](../linkkit/SPEC.md), [simulator/README.md](../simulator/README.md), [internal/world/README.md](../internal/world/README.md) |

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
