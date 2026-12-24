# <a id="ui"></a>How Boop looks: the UI guidelines

The board is 502 by 410 pixels, read from a chair. These rules keep it readable. Exact
positions, sizes and timings are in [the screen guide](screen-guide.md), which is the
reference the firmware is built against.

## <a id="ui-ideas"></a>The ideas

| Idea | Rule | Example |
| --- | --- | --- |
| The state picks the star | Every channel is on in every state. The state only decides which one is large. | At work the star is the work. Your typing is one small sway on top. |
| The work is said once at each zoom | The kind of work: the pose and the monitor's icon. This call: the top line. Progress: a held picture. No two places say the same thing. | Monitor: a pencil. Top line: "editing Nav.tsx +12". Picture: step 3 of 5. |
| Size follows who it is for | If you can ignore it, it changes in place. If it is for you, it may take space, as much as it deserves. | Needs you takes the top line in an amber capsule. News from another agent is the colour of its name in the row. |
| Shape says whose it is | Round is Boop's voice. Square, in a lane colour, is an agent's. | The low sign is round. A held picture is square. |
| Light says it is for you | Only things meant for you glow. The one exception is the still light on the ground under each Boop, which only says whose it is. | A show glows. The monitor does not. |
| Energy, not costumes | A prop tells you a fact you already know. A sleepy Boop tells you how it is. | No nightcap. Heavy lids. |
| Never a cut | Every change is a fade, a spring or a short clip. | Idle to work is one turn of attention, not a switch. |

**A small detail earns its place** only if it passes three tests: it tells you something you
would not know otherwise, it lives on the channel that owns it, and you can see it from your
chair.

## <a id="ui-screen"></a>The screen

<img src="media/map-base.svg" width="560" alt="The base layout: top line, Boop, monitor, keys, title, row">

The base layout, the same for no agent, one or many. The top line and the row never move.

| Element | Its one job |
| --- | --- |
| Top line | The front agent: its name and what it does, asks or how it ended. A request sits in an amber capsule. |
| Boop | Pose: who it works for. Rhythm and gaze: you. Face: its feeling. |
| Monitor | The kind of work. Red for a failure. |
| Row | Every agent, small, with their names, like tabs; the front one marked; one that needs you first, in its own capsule; "+N" for the rest. |
| List | Every agent and what it does, from "+N" or a pull up. |
| Held picture | The work as a live picture. |
| Show | A result as a picture. |
| Low sign | A finished turn, in the row's place. Also a ship, a fix, a full ring. |

**Who wins the space**, top first: needs you; listening; a show; a low sign; news from another
agent; your pick; a held picture; plain work. One picture-size thing shows at a time.

| Colour | Means |
| --- | --- |
| Amber | Needs you, and nothing else. |
| A lane colour | One agent, everywhere it appears. Kept away from amber. |
| Green, clay, orange | Good, bad, not checked: outcomes only, never an agent. |
| Gold | A celebration: a level, a full ring, a big finish. |

**The Mac app's look** (`Theme.swift`):

- **Boop on black glass, words on paper.** The scene at the top is Boop's, and the sheet under it
  is yours to read.
- **Light says whose.** Each agent's Boop stands on its lane colour. Amber is only for one that
  needs you.
- **No boxes.** Rows sit on the paper with a hairline between. Only a trouble gets a box.
- **Each fact once,** and nothing at all when there is nothing to say.
- **One strong button** on a page, for the thing to do now. Labels are in sentence case.

**Type:** one mono face. Nothing a person must read is under 14 px; what you read at a glance,
the top line, is 22 px, and the names in the row and the list are 17 px. Capitals are for the
board's own words (LISTENING), and everything Boop holds is lower case.

## <a id="ui-words"></a>Words

**Chinese, Japanese and Korean text.** Boop can show names like 登录测试, 日本語のバグ and 배송 확인 in the
top line, the row, the list and on a finish. Cards, work labels and signs use the same
[fonts](../../firmware/README.md#display-text). The Mac shortens the copy it sends to the screen to
fit both the space and the UTF-8 byte limit. A full-width character takes two Latin columns and
a halfwidth kana takes one. The pack still supplies Boop’s own words and recorded voice.

### The work's words

What the top line says of the work must make sense to someone who is not watching the terminal.
It is always a verb and what it is done to, at most 24 UTF-8 bytes, and it never flickers (a
phrase stays at least 1 s).

| The call | Say | Never |
| --- | --- | --- |
| A search | "searching TODO" | "grep" |
| An edit | "editing Core.swift +12" | a bare file name |
| Tests | "running the tests" | the command line |
| Git | "pushing to main" | "git" |
| A helper | "helper at work" | "Task", "subagent" |
| No call for a while | "thinking" | an empty top line |
| A failure | "failed: 2 tests", in clay | an exit code |

### Every other string

Short and warm, with no numbers that are not needed. Talk like a friend, not a manual. No game
jargon except "XP". No exclamation spam.

> **Example.** Yes: "82 today. Fill the ring and you're done for the day."<br>
> No: "A full ring is 100. More doesn't count."

In code, comments and docs, one concept has one word: [words.md](../words.md).

**Before you add something** to the screen, go through the checklist that closes the
[screen guide](screen-guide.md).
