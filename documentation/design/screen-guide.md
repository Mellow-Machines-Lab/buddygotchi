# The screen guide

Updated 2026-12-20. What takes which space on the gel's 502 by 410 screen,
how large it is, what shape it has, and what wins when two things want the
same place. The why is in [the wiki](../wiki.html#ui-ideas).

Positions are in pixels from the top left. The top line, the row and the
list come from the firmware (`render/gel/row.h`,
`render/gel/drawer.h`); the rest come from an early sketch. When the
firmware settles one, correct it here.

## Words

This guide uses the repo's words (documentation/words.md).

## What the rules rest on

The board is a 2.06 inch touch screen, 502 by 410 px, with rounded
corners. One millimetre is about 12.4 px. It sits on a desk at arm's
length, so it is read like a watch and touched like a phone. The rules
below follow what the watch and phone guides agree on.

| Rule | Number on this board | From |
| --- | --- | --- |
| A glance answers one question. One picture-size thing at a time, and the same thing is always in the same place | The three layouts of the map, the same for no agent, one or many | Wear OS and watchOS: a glance of a few seconds, one or two tasks |
| A finger needs 7 to 10 mm | A touch target is at least 87 px (7 mm) one way and 60 px (5 mm) the other. 112 px (9 mm) for one you must not miss | Material: 48 dp is about 9 mm, 7 to 10 mm in general. Apple: 44 pt. WCAG 2.5.8's 24 px is a floor, not a goal |
| Two targets never share a finger | Two rows that do different things stand at least 12 px apart, and a small target that a miss can hit by mistake does nothing harmful | WCAG 2.5.8 spacing |
| Text reads from a chair | Nothing under 14 px (1.1 mm). What you must read at a glance is 22 px or more | watchOS and Wear OS: large, high-contrast text on black |
| The edge is not safe | Nothing that must be seen whole comes within 12 px of an edge, and nothing but a rim within 30 px of a corner | Wear OS: margins in proportion; round corners clip |
| Shape before decoration | Boop keeps its oval (Boop's shape). An icon is used only where a word does not fit, and it has one meaning | Both guides: recognise, do not decode |

## The map

Three layouts cover every case, for no agent, one or many. The top and the
bottom of the screen never move: the top line names the front agent and
says what it does now, and the row under the desk shows every agent, like
tabs, the front one marked.

| Base: idle and plain work | Held picture | Show, then low sign |
| --- | --- | --- |
| ![Base layout](media/map-base.svg) | ![Held picture layout](media/map-picture.svg) | ![Show layout](media/map-show.svg) |

## Each element

| # | Element | Place and size | Its one job | Whose | How it changes |
| --- | --- | --- | --- | --- | --- |
| 1 | Top line | 0,0 · 502×58, its text's middle at y 35 | The front agent: a dot in its lane colour, its name, and what it does, asks or how its turn ended | Agent; amber for you | In place. A request puts it in a dark amber capsule. It slides with a swipe |
| 2 | Boop | 106,36 · 290×250 | Pose: who it works for. Rhythm and gaze: you. Face: Boop | Boop | Moves all the time. Rises 88 for a held picture, 196 for a show |
| 3 | Monitor | 24,224 · 70×50 | The kind of work: search, edit, run, helpers. Red for a failure | Agent | In place. Frame in the front agent's lane colour with several agents. Dark when idle |
| 4 | Keys | 150,274 · 210×20 | Where the hands go when typing, yours or the agent's | Boop | In place |
| 5 | Row | y 328 to the foot, centred | Every agent, with 2 or more, like tabs: a small Boop and a name each, the front one marked by a short bar in its lane's colour, one that needs you first in its own capsule, "+N" for the rest, in the needs-you colours when one it hides needs you | Agents | In place. The small Boops move a few times a second |
| 6 | List | A sheet from y 336 up to y 108 | Every agent: a header with the count, a close button, two columns of cells | Agents | Rides up from the bar, and down again |
| 7 | Held picture | 24,142 · 454×188 | The work as a live picture | Agent | Rises from below. Put down when its data stops |
| 8 | Show | 30,44 · 442×288. The agent's picture is 420×190 inside it | A result as a picture | For you | Rises, stays 30 s, folds into the low sign |
| 9 | Low sign | 70,352 · 362×46 | A finished turn: green for done, clay for failed. A tap opens it. What it earned rides at its right end as a chip, `+5 XP`. Also a ship or a fix with its chip, the ring full (`100 XP today, day 12`, gold, a ring mark) and last week's league place (gold, a medal) | For you | Takes the row's place |

Boop's speech bubble (y 352 to 396) and the caption (its middle at y 379)
also take the row's place while they show. LISTENING
and a mic show over Boop's head while you talk to it, and the top line
hides then.

## The top line

One line, centred as a group: an 11 px dot in the front agent's lane
colour, a 14 px gap, the name in warm white, one cell's gap, then the
phrase in the narration grey. Both are in the large font (22 px).

The phrase is the first of these that applies:

1. **Needs you.** "needs your OK", "has a question" or "has a plan", in
   amber; "needs you" when the Mac did not say the kind. The group then
   sits in a dark amber capsule, y 13 to 57, 18 px wider than the group at
   each end. This is the request's only sign at the top.
2. **A turn finished.** "done" in green; "failed" in clay; "replied", grey,
   for a chat's reply. While the front agent's finish plays (its words,
   then its low sign with the mark, the name and the XP, or the aside that
   stands in for that sign, with the XP, when the bubble did not say it, then an invite it asks), the top
   line hides, so the finish is said once, and the turn's falling "done"
   or "failed" word goes as the finish starts; it says "done" or "failed" once the
   sign has gone. What the turn earned is on its sign, never here.
3. **Work.** The work's term, as "The strip's words" says it: the newest
   call, a work act and its result, or a failed call in clay. Then " · 3/7"
   when the agent has a to-do list. "working" with no
   term yet.
4. **Rest.** "resting".

Fit: the line stays inside the panel's rounded corners. A state's words
("needs your OK", "done", "resting") are never cut: the name gives way to
them, cut with "…". A work's term leaves the name about 14 columns (all of
it when shorter) and is cut with "…" in the rest; it first loses a file's
extension. " · 3/7" is never cut: it follows the term's "…". Over a held
picture, a show or a lifted body, the group sits on a near-black capsule so
it stays readable.

It hides with no agent, with no Mac, while LISTENING shows, while the
front agent's finish plays, while a finish's trophy is over Boop's head
(whoever's finish it is) and while the list is open. Another agent's
finish never changes its words: it keeps the front agent's. From a Mac that sends no agents (an older one), work still
shows its term here, with its lane's dot and no name, and a tap on it
opens nothing. A frame where it is the only thing in its rows and it has not
changed does not push its rows to the panel.

## The bar and the row

The bar is the bottom of the screen, from y 304 down: the row and the
room over it. A finger there is the bar's, never Boop's body. There is no
title over the row: how many agents there are is the list's header.

- **A plain item** is a small Boop, 58×44, its top at y 328, and under it
  the name, at most 9 columns. A name too long uses every column and ends
  in "…"; it is cut at a word's end only when that keeps two thirds of
  the room. A name the Mac already cut ("..") ends in "…" too. A working agent draws at 85% brightness,
  an idle one at 55%. Its name is grey; green for a turn that finished and
  you have not looked at, clay for one that failed, warm white for a chat's
  reply waiting. No box and no status word.
- **The front agent's item** is in the row too, at full brightness, its
  name (the top line's `who`) in warm white, and under it a 24×4 px round
  bar in its lane's colour: the tab picked. On a capsule the bar sits 4 px
  under it. The list marks the front agent's cell the same way.
- **A needs-you item** is a capsule 60 px high, its middle at y 361 (the
  row's middle), dark amber with an amber rim. The small Boop at full
  brightness sits inside it, its body 10 px in from the round end, the top
  and the bottom, so the rim never crosses it. Then, 8 px on, two lines, the name in warm white and what it asks in amber. The name has
  as many columns as the ask's words, at least 9, cut as above. 18 px of
  room follow the words.
- **"+N"** is a 60 px disk at the row's end, on the row's middle, N the
  agents not shown, its number centred by its ink. When
  one of them needs you, it wears the needs-you colours: dark amber, an
  amber rim and amber text.
- **The order.** The Mac sends up to 6 agents in the order Boop first saw
  them (`Core.pipOrder`), not by what they do. With more agents than that,
  the ones the row showed last stay, and one that needs you, or the front
  one, takes the place of the last that doesn't. The row shows every agent
  sent, the front one included: the ones that need you first, as capsules,
  in the order sent, then the rest in the order sent. So a pick moves only
  the mark, and only a request starting or ending moves an agent.
- **When it does not fit** inside the panel's corners (4 px clear of them),
  plain items go from the end, never the front one or one that needs
  you, and "+N" counts every agent not shown. Still too wide, every
  capsule goes short: the small Boop and the name, without the ask's
  words. Then the front one goes if it is plain, as the top line names it,
  so one that needs you never hides behind "+N" while a plain agent shows.
  Still too wide, the short capsules' names are cut to 6 columns (with
  what was dropped tried again); only then the last that need you. Two
  capsules' names that would be cut to the same words are cut in the
  middle instead and keep their ends ("tw…ocs" beside "tw…ers"); one the
  Mac cut already has no end to show, and keeps its start.
- **The spacing.** The parts stand an equal gap apart: the widest of 40,
  36, 32 … down to 12 px that keeps the row centred and clear of the
  corners, so a short row spreads out and a full one packs in. Each part
  takes a slot at least 90 px wide with its gap. A finger's box reaches
  from y 304 to the foot and across to the middle of each gap (the ends to
  the screen's sides): at least 87 px wide.
- **One agent:** no row: the top line says it all. **No agent:** no top line, and the
  row's place says what today came to, 17 px, grey, centred on the row's
  middle, y 361: "3 turns today · 45 XP", "1 turn today · 10 XP", "15 XP
  today" with no turn, "2 turns today" with no XP, and nothing when both
  are 0. **No Mac:**
  the plug and "no Mac", centred on the row's middle.

The small Boops are Boop's real body and face drawn small (`render/gel/mini.h`),
all in Boop's own colour, never the lane's. Each loops a pose: working, a
typing bob, looking down, a blink now and then; needs you, taller, eyes
wide, a small bounce; done, content, eyes shut in a smile; failed, a
droop; idle, asleep, a slow breath. Each pose's pictures are kept once
drawn (78 in all), so a step costs nothing: a frame draws one new
picture at most, and a small Boop shows the nearest kept one meanwhile.
A row that has not changed draws again only each small Boop's box. They
hold still while the bubble, a caption or the low sign covers the row.

## The list

The list is every agent. A tap on "+N", or a pull up from the bar, opens
it: a black sheet rides up from y 336 to y 108, and Boop is pressed flat
against the glass above it, eyes squeezed shut, one paw over the sheet's
edge.

- **The header**, its middle at y 139: "20 Boops" in warm white in the
  large font, then "3 need you" in amber in the names font when any do. A
  close button at its right: a 44 px disk with an "x".
- **The cells** start at y 170: two columns 12 px apart, 68 px high on
  an 80 px pitch, 12 px or more from the panel's sides (the round corners
  make it 22 px at the foot), in the Mac's order, needs-you first. A cell
  is laid out as the capsule is: a small Boop 10 px in, the words 8 px
  after it, 12 px of room at the end. It holds the name (grey for an idle
  agent; a name over about 13 columns is cut with "…"), and under it what that agent does now: what it asks in amber on
  a dark amber cell, "done" green, "failed" clay, "replied" grey, the
  work's term, or "resting" dim. Three rows show at once; more scroll by
  whole rows, with a 3×40 px thumb at the right. The cells fade into the
  sheet over the last 24 rows.
- **It shuts** on its close button, a tap on it off the cells, a pull
  down, a BOOT tap, a tap on a cell, and by itself a while after the last
  touch. A tapped cell lights as the list shuts.

## Touch

Every place a finger does something, at its size on the board. A new one
goes in this table, at the sizes of What the rules rest on.

| Target | What a touch does | Size | Passes |
| --- | --- | --- | --- |
| Boop's body | A poke, a stroke, a tickle, a lean | The dome and 19 px round it, about 320×250 px | Yes |
| Another agent in the row | It becomes the front agent | From y 304 to the foot, and across to the middle of each gap (the ends to the screen's sides): at least 87×106 px | Yes |
| The front agent's own item | Opens its thread on the Mac, as the top line does | The same | Yes |
| "+N" | Opens the list | The same, at its place in the row | Yes |
| The top line | Opens the front agent's thread on the Mac | 502×58 px, not on the body | Yes |
| The bar, any place | A swipe across goes to the next or the previous agent; a pull up opens the list after 22 px | 502×106 px | Yes |
| A card, a show | A tap opens it; a swipe across goes to the next card | The whole card, 200 px wide at least | Yes |
| A finished turn, needs you | A tap anywhere above the bar | The screen above y 304 | Yes |
| An invite's palm | A tap | 85 px across, with a 30 px glow | Yes, just |
| A cell in the list | Its agent becomes the front one, and the list shuts | Half the screen wide by 80 px: every pixel of the list is a cell's | Yes |
| The list's close button | The list shuts | 72×64 px round its 44 px disk | Yes |
| The nose | A boop | 44×48 px (3.5 mm) | No, and meant so: it is a secret, and a miss is a poke |

A touch that begins on the body is the body's. One that begins in the bar
is the bar's: an agent, "+N", a swipe or the pull. Needs you's tap anywhere
stops at the bar, so you can pick another agent while one asks. While a
tap anywhere answers (needs you, a held face, a finished turn), the top
line is that tap's. Nothing else on the screen takes a tap, so a miss does
nothing.

## Edges

- A thing that pops, grows or rides on Boop is kept whole on the screen at
  its largest size, not at its size at rest. The trophy's cup stays 12 px
  under the top through its pop; when Boop stands high, the trophy comes
  down toward its head, and gets smaller only if that is not enough. A
  hand on the glass (a tap, a palm) stays whole too: with Boop off to a
  side, it comes in from the edge, 4 px in.
- The work stream's words that come forward (a drop, a burst of glyphs, a
  word landing on the crown) stay under the top line's 58 px, however high
  the crown; while a finish's trophy is up, the top line gives way to it.
- What goes off the screen does so on purpose and all the way: the drop of
  the gold trophy, a slide out, the list.
- A held picture lifts Boop until its crown is off the top. Its eyes stay
  on the screen. That is the one cut the layout plans.
- The top line and the row stay clear of the panel's rounded corners; the
  row drops agents into "+N" before it crowds a corner.

## Known gaps

Found in the reviews of 2026-12-05 and 2026-12-20, not fixed yet.

- Marks with no word: the three dots at a card's right, and the paw on the
  list's edge. Each needs a word the first time, or to go.
- The monitor's icon is about 30 px (2.4 mm). It reads up close, not from
  a chair.
- The row's names and the list's second lines are 17 px: they
  pass the 14 px floor but are under the 22 px of what you must read at a
  glance. A name in the row is cut at 9 columns.

## What shows in each state

One picture-size thing at a time: a held picture, or a show, or neither.

| State | Top line | Boop | Monitor | Held picture | Row | Going with you |
| --- | --- | --- | --- | --- | --- | --- |
| No agent | No | Its own look; full size with you | Dark | No | What today came to, or nothing | Full |
| Idle | "resting" | Its own look; full size with you | Dark | No | Every agent, the front one marked | Full |
| Working, plain | What it does now | Work pose | Icon | No | Every agent, the front one marked | Light |
| Working, with a picture | What it does now, on a dark capsule | Up, holding | Hidden | Yes | Every agent, the front one marked | Light; the picture bobs |
| A failure lands | The failure, in clay | Flinch | Red, 2.5 s | Stays | Every agent, the front one marked | Light |
| A turn finished | Hidden while its finish plays; then "done", "failed" or "replied" | Hop or flinch, then to you | Dark | Replaced by a show | Low sign in its place | Light |
| Needs you | What it asks, in the amber capsule | Knocks on the glass; climbs if nobody comes | Stays | Put down | Every agent, the front one marked | Off |
| Listening | Hidden; LISTENING over Boop | To you | Stays | Stays | Stays | Off |
| On a call | Goes on | Still and silent | Goes on | Stays, no bob | Goes on | Off |
| Face down | Dimmed | Dimmed | Dimmed | Dimmed | Dimmed | Off |
| Asleep | As idle; none with no agent | Dim, eyes closed | Dark | No | As idle | Off |
| No Mac | No | Resting, then asleep | Dark | No | "no Mac" | Off |

## Boop's shape

Boop is an oval, a little wider than tall. At rest its body is about 281
by 215 px on the board, 1.31 wide for each 1 high. That oval is the
character, so a pose says itself with where the body is, how it tips,
its lids, its gaze and its hands first, and with a new shape last.

| How long the shape lasts | Wide for 1 high | Used by |
| --- | --- | --- |
| Held: over 1 s, or a loop | 1.15 to 1.5 | A mood's posture, a work pose, a pastime's hold, an invite's wait |
| Passing: under 1 s | 1.05 to 1.75 | A hop and its landing, a nod, a flinch, the jam's bounce |
| A melt, by name | Past 1.75 | `melt`, `flop`, `face-faint`, your finger's pull. Played once, never looped, and the face stays on screen |

- A held shape outside its row reads as a different creature: a puddle
  when it is too wide, an egg when it is too tall. The face also sinks to
  the desk in a wide one, and its eyes go behind the keys.
- Shapes add up. A mood's posture rides under a work pose, so each must
  leave room for the other: a posture changes the height by at most 5%,
  and a held pose's squash stays between −200 (tall) and 190 (flat) with
  a melt of at most 40.
- A work pose keeps the rest oval, or stays within 10% of it. It changes
  the outline by moving: across to the monitor, back
  from the desk, down toward the keys. The oval moves with it.
- Measure on the simulator, not by eye: a shot of the pose at its peak,
  then the body's width over its height.

## Hands, the glass and turning round

Boop has one pair of hands, gel stubs that are part of its body. They bud
out of the dome when they act and sink back in; at rest none shows. Each
is a ball, an open palm (at most three small fingertips) or a fist, and
never grows fingers. The same two hands type on the keys, grip a card or
a sign by its sides, hold the low sign by its top corners, cup an ear
while you speak, hang over the list's edge, and act in a move: a palm on
the glass, a fist knocking. Who has each hand is in "Who has what".

The glass is the screen, a pane Boop lives behind. Up at the glass the
whole body is bigger, 1.15 at most. What touches it, a hand, a cheek, the
forehead or the whole front, goes flat and shows a pale patch, like a hand
on a window. A hit on it adds a ring and a small shake.

| Move | When | What you see |
| --- | --- | --- |
| Palm up | The `win` skit's invite | A hop, then one palm flat on the glass beside its right eye, about 85 px across, the glow round it and "tap" under it. A tap: a ring, a hop and a wobble. No tap: it looks at its palm and lowers it off the glass, then goes back to what it was doing with the palm still up at its side, small, a soft glow round it, until a tap, the next finished turn or 30 minutes |
| The lean | The `back` skit's invite | It perks up and rests its cheek on the glass, a streak of light passing across its brow, above its eyes, again and again, as a finger stroking, "pet" over it. A stroke: a fast small purr, eyes shut |
| The knock | Needs you | A fist knocks twice on the glass at the body's upper right. If nobody comes it climbs: a bigger fist, three knocks; both fists by turns; then its forehead on the glass, palms sliding down |
| The flop | A check passes after failing: the `fix` skit's Moment names it (`clip`) | Flat against the glass, both palms on it, sliding down, then peels off |
| The back | The `upset` skit's invite | A stomp, then it turns its back, a streak of light passing across most of its back again and again, as a finger stroking, "pet" under it. Now and then it looks over its shoulder, one eye at the rim in side-eye, and turns away again. A stroke: a sigh as it comes round. No stroke: a huff, and it comes round by itself |
| The spin | The high five | All the way round during its hop |

Turning round: the dome is round, so turning moves only the face across it, and
the eye nearer the rim narrows on its own as it goes round. Turned half
way, one eye shows at the rim; all the way, the face is gone: the back.
The outline and the dome's light never move.

The palm and the knock stay above the bar. Only an invite's light asks
for your touch, and only while nothing else does: a still glow asks for a
tap, a light passing across asks for a stroke.

## Who wins the space

The screen follows one agent at a time, the front agent: it is on the stage
and in the top line, and marked in the row. The Mac decides which one
(`Core.watched`); the board only draws it.

1. **Needs you.** The oldest agent that needs you is the front agent, its
   request in the top line's amber capsule, unless you picked another agent
   by hand after that request came and less than 8 s ago. Then the request
   waits in the row, in its own capsule, first among them, and comes back to the front
   by itself when the 8 s end. Needs you puts a held picture down.
2. **Listening.** LISTENING and the mic over Boop; the top line hides.
   Nothing below it moves.
3. **A show.** It takes the screen above the row once, for the agent that
   finished, then Boop returns to the front agent. It waits while 1 or 2 is
   up.
4. **A low sign.** It takes the row's place, for the front agent. One
   that came as a check failed ("Uh oh. The tests failed.") goes, with its
   face, as that check passes, and the fix's sign follows at once.
5. **News from another agent.** Its name in the row turns green for done,
   clay for failed, or warm white for a chat's reply, until you look at it,
   2 minutes at most. A show still takes the screen once. Its routine
   finish plays small: a nod or a wince with no words, trophy or invite,
   and the top line stays the front agent's. One that matters (long,
   hard-won, the third failure in a row, a give-up, or held back while an
   agent needed you) plays whole, and the top line hides until it is over.
   Either way the low sign names it ("✓ docs +7 XP", "✗ docs"). Nothing
   else of its work comes on the stage: no word forward, no "+/-" count, no
   check's sign.
6. **Your pick.** A tap on an agent in the row or on a cell in the list, or
   a swipe across. A finger that starts off Boop's body (in the bar under
   the desk, or the empty screen) and travels is a swipe; one that starts
   on the body is always a stroke, and the body's margin stops at the bar.
   In the bar the first 22 px decide: more across than up is a swipe, and
   the list stays shut; more up is the list's pull. Boop keeps your agent
   while it works or holds a card, or for a minute. While you swipe, the
   top line and the card follow a third of your finger's way, 90 px at
   most; on a switch they slide in from the side you switched toward
   (0.32 s) while Boop stays, and the monitor's frame takes the new agent's
   colour. With no switch they wait 0.25 s for the Mac and spring back.
7. **A held picture.** An agent with a picture beats an agent with plain
   work.
8. **Plain work.** The monitor and the top line only.

Every agent has its own colour from when Boop first sees it, a resting one
too, and keeps it across turns: its dot in the top line, the monitor's
frame, its card and the popover wear it. The row and the list show no lane
colour.

With several results at once, each show takes the screen in the order the
turns finished, at least 8 s each.

## How a turn ends

| Ending | Boop | Then |
| --- | --- | --- |
| Done, with a show | Hops | The show for 30 s, then a green low sign |
| Done, no show | Hops | A green low sign |
| Failed | Flinches; the monitor is red | A show if the agent sent one, then a clay low sign. The low sign is the only card for a failure |
| A chat turn | A nod, sized by the turn; a small wince if it fails; a head tilt at a question, in either mode, and one soft tap on the glass a minute on. No hop | Nothing: no sign, no glow, no XP |
| Any of these in an agent that is not the front one | Stays with the front agent | A show still takes the screen once. Its name in the row says how it ended until you look at it |

## Held pictures

A held picture is fed by what the Mac already hears through the hooks, so it
is live and costs the agent nothing. It shows only while its data changes.

| Picture | Shows | Fed by | Shown while |
| --- | --- | --- | --- |
| Plan | Step blocks, the current step's name, a ring for the agent's own time guess | The agent's to-do | The agent has a to-do and nothing below fits |
| Changes | A row for each file: a green and a red bar, "+48 −15" | Edit and write calls on the project's files (not /tmp) | The agent edits, once the turn has changed 10 lines or 2 files |
| Helpers | A lane for each helper, working or done | Helper start and stop | Helpers run |

Two more need numbers from the agent, so they come later: a meter (n of m,
with a count of bad ones) and one number with its trend.

## The show

Boop draws the frame, and the agent draws the inside. The title bar and the
headline are Boop's, in Boop's font. The agent gets the 420 by 190 picture.

An agent sends one of:

- `svg`: a small SVG on `viewBox="0 0 420 190"`.
- `image`: an absolute path to a PNG it made, such as a screenshot.

Rules the Mac checks before a show goes to the board:

- One idea. At most 16 words. Text at least 14 px, lines at least 3 px.
- Only these colours: ink `#e8e6e0`, dim `#9aa0a8`, good `#5fae5a`, bad
  `#f08a6c`, not checked `#f0b56c`, and `currentColor`, which is the agent's
  lane colour.
- Shapes, lines and text. No gradients, filters, images, scripts or outside
  links. At most 4 kB. The background is already dark.
- A headline of at most 28 characters that states the conclusion.

A picture that fails a rule goes back to the agent with what is wrong. If no
good picture comes, the turn ends with the low sign alone.

Built so far: the tool, its check (`Show.problems`) and the popover's card
(`ShowCard`), and the board (`Core.boardShow`, the gel's `paintShow`): the
Mac draws the picture at the board's pixels in 16 colours (`ShowPicture`)
and sends it as a blob (linkkit's SPEC.md §3), the headline showing
alone until it arrives. As built, the finish's hop and low sign play
first and the show comes up after them, held 30 s from the turn's end.

The tool's own words are `Card.showTool`'s.

## Shape and light

Shape says whose a thing is. Light says whether it is for you.

| Look | Means | Used by |
| --- | --- | --- |
| Square, 3 px corners, lane colour, flat | The agent's. You can ignore it | Held picture, monitor |
| Square, lane colour, glowing | The agent's, and for you | Show |
| Round, 16 px corners, glowing | Boop's voice to you | Low sign |
| A round capsule, dark amber | An agent needs you | The top line, the row, a list cell |
| Amber | Needs you, and nothing else | What a request asks, "3 need you" |

## Type

One mono face. Nothing under 14 px.

| Where | Size | Weight | Limit |
| --- | --- | --- | --- |
| Held picture, main line | 26 px | Bold | About 18 characters |
| Show headline | 23 px | Bold | 28 characters |
| Top line: the name and the phrase; "+N"; the list's header | 22 px (the large font, 13 px a column) | SemiBold | State words whole; beside a work's term, the name about 14 columns |
| Picture rows, low sign | 18–19 px | Bold | Low sign: 26 characters |
| Picture small line | 16–17 px | Regular | |
| Names in the row and the list, a cell's second line, "3 need you", today's line | 17 px (the names font, `kFontName`, 10×24 cells) | SemiBold | A name in the row: 9 columns |
| Title bars, text in a show's picture | 14–15 px | Bold | A show's picture: 16 words |

## Colour

- A lane colour belongs to one agent everywhere: its dot in the top line,
  its monitor frame, its picture. The small Boops are all in Boop's own
  colour.
- Good, bad and not checked are for outcomes. They never mark an agent.
- Amber means needs you. Keep lane colours away from it.

## Motion

| Motion | Means | Used by | Time |
| --- | --- | --- | --- |
| Change in place | The work goes on | Monitor, top line, row, bars in a picture | At once, to 0.5 s |
| A loop, a few steps a second | What each other agent does | The small Boops in the row and the list | A few times a second at most |
| Rise from below | Something arrives | Held picture, show, low sign, the list | 0.3–0.4 s |
| Slide sideways | You changed agent | The top line, a held card or picture. Boop stays | 0.32 s |
| Sway, lean, bob | You, at the Mac | Boop's body, a held picture | Your speed, or a 1.6 s beat |
| Hop, flinch | Boop's feeling about an outcome | Boop's body | 0.5–1.2 s, once |

Under all of Boop's own moves the gel runs one motion layer (motion V2,
the slime's `CONTINUITY.md`, The motion layer): the body stretches tall
as it moves fast and goes flat as it lands, overshoots a stop and
settles, its crown drags behind a slide, the hands arrive and leave late,
and the face trails the body by a few px, only while the body moves. Each rule has a switch
(`dbg.motion`) to judge it on the board.

## Meme faces

Six faces past the 18, each with one body move that sells it, in the
gel's face language: solid dark eyes, no whites, one small mouth, the
lids and the gaze doing the acting. A Moment shows one only at its rare
moment (`RulesBrain.meme`): deadpan at a second failed check, side-eye at
calls failing in a row, smug at a fix or a hard-won win, the silent scream
as failures pile up, a faint when a very long turn fails or the agent
gives up. Squint has none yet. The back wears side-eye too.

| Face | Looks | Its move |
| --- | --- | --- |
| Deadpan | Flat lids half down, a flat mouth | One slow blink, nothing else |
| Side-eye | A flat lid across each eye, the eye pressed to one end | The body stays; only the eyes go |
| Squint | One eye a slit, the other under a flat lid, a wobbly mouth | It comes to the glass to doubt you |
| Smug | Half lids, a glance aside, a cat's w, pink cheeks | A tilt of the whole body, chin up |
| Silent scream | Tall eyes, a tall open oval mouth | Tall and shaking, palms on its cheeks, no sound |
| Faint | Crosses for eyes, a wobbly mouth | It tips over and melts, once |

## Going with you

Each is a beat, a look or a mark, at full size when idle. At work in a pose
of its own, or with a card held, it is light (rule 3 below).

| You | Signal, never content | What Boop does |
| --- | --- | --- |
| Type | `typing`, `typingfast` | Keyboard out, it types with you, swaying, a key's tick bursting beside the hand that taps |
| Speak | Another app records and no camera runs | It leans and looks to the Mac's side and nods, a hand cupped at its ear there, short arcs of sound coming in to it |
| Scroll | `scrolling`, and `scrolldown` or `scrollup` | It looks straight the way you scroll, face nodded, easing back as you stop. Nothing with no way known |
| Move the pointer | `ptr` | Eyes follow, and the body leans and slides a little its way |
| Play music | `music`, any sound after 45 s of it with no scrolling, a video's too | It jams: a bounce on the beat, eyes shut in a content face, a note rising behind it |
| Take a call | A camera runs | Still and silent, eyes half shut, a muted mic by its ear |

## Who has what

Boop has six parts. Each has one owner a frame: the first in its list that
is true now (`whoHasWhat`, `render/gel/owners.h`).

| Part | It says | Owners, first wins |
| --- | --- | --- |
| Body | What it does | A Moment or an invite, your finger, needs you, listening, a pastime or a transition, the work pose or idle |
| Beat | You | A call (still), speaking (a nod), music (the bounce), typing (a sway), its own breath |
| Eyes | Its attention | Your finger, whatever has the body, at light size the pose's, a call (half shut), the scroll's look, speaking (the Mac's side), your pointer, the jam (shut), its own gaze |
| Face | How it feels | A Moment's emotion, the jam's content face while the jam has the eyes (unless the mood keeps its own), the mood |
| Hands | One job each | A move, a sign, a card, the low sign, the ear (speaking), the keys (typing, but on a call) |
| Mark | One thing beside it | The muted mic, the sound coming in to the ear, the note, the key's ticks |

Going with you rides only on its own look, with the Mac here; the mark
stays through a pastime. No pastime is dealt on a call, while you speak or
in the scroll's look; music holds none off.

1. **Covered, not stopped.** A lower owner still true runs on under the
   upper one, in step, and is there again when it leaves: the jam
   keeps its beat under speaking and through a pastime.
2. **Never a cut.** Every change of owner is a fade or a spring: a beat
   over 0.3 to 0.6 s, a mark over 0.2 s, the eyes and the face eased.
3. **Light at work.** At work in a pose of its own, or with a card held,
   the body is the work's: the beat rides on it small, the eyes and the
   hands stay the pose's but the ear, and the mark shows. Going with you
   never changes the Doing.

## The strip's words

The work's words, in the top line and the list's cells, must always make
sense to someone who is not watching the terminal. They are a verb and
what it is done to.

| The call | Say | Never |
| --- | --- | --- |
| A search | "searching TODO": the pattern | "grep", "rg" |
| A read | "reading Core.swift": the file's name, no path | "Core.swift", "read" |
| An edit | "editing Core.swift +12": the name and the lines added | A bare file name |
| A build or compile | "building Boop", "compiling Core.swift" | The command line |
| Tests | "running the tests" | "make -C internal test" |
| Git | "committing 3 files", "pushing to main" | "git" |
| An install | "installing 4 packages" | "npm" |
| Another command | "running" and the program's name: "running ffmpeg" | Flags and paths |
| The web | "searching" or "reading" and the subject or site | "web", a URL |
| A helper | "sending a helper" | "Task", "subagent" |
| A tool Boop does not know | "using" and the tool's name, spaced as words | An inside name such as `mcp__x__y` |
| No call for a while | "thinking": 4 s after the last call, or as a check's result ("tests passed") goes | An empty top line, the check's call ("running the tests") again after its result |
| A long call | The same phrase, then the time: "building Boop · 2 min"; too long for both, "tests · 4 min", else cut at a word with "…" | A frozen phrase, a call that ended still named, "running the · 4 min" |
| A failure | "failed:" and what, in clay: "failed: 2 tests" | A code |

Rules:

- At most 24 characters. Cut at a word, and cut the object before the verb.
  A cut never ends on a little word: "running…", never "running the…"
  (the board's `fitTerm`).
- A phrase stays at least 1 s. When calls come faster, show the newest and
  skip the rest. The words must never flicker.
- When only a number changes, change the number in place.
- Every place that shows the work uses these same phrases: the top line, a
  word that comes forward, the list's cells. A bare word such as "grep" or
  "read" appears nowhere.

Built in `WorkStream`: `doing` and `phrase` for the words, `Lane.shown` for
the hold, the time and "thinking", and `word` for what comes forward. A
command Boop knows by name is in `WorkStream.commandVerbs`; add one there.

## Energy

One dial with three levels. It shows on the eyelids and the tempo, in idle
and at work.

| Level | When | Eyelids | Tempo | Also |
| --- | --- | --- | --- | --- |
| Bright | The first hour after the day's first hello | Wide | Quick sway | The first hello is a stretch and a yawn |
| Normal | The day | Normal | Normal | |
| Tired | Night (the `night` tag), or `tier3`: 15 min and more of work without a rest | Heavy: about half height, flat on top | Slow: about half speed | A yawn now and then. At work, a droop between calls. A little dimmer |

Energy never changes the monitor, the top line, the row or a held picture, and it never
slows a reaction to you.

The Mac decides the level and sends it as `state.energy`, so the board and
the Mac app always agree (`Core.energy`; the board's `render::Energy`).
Built: the lids, bright's wider eyes, the idle tempo (70% tired, 115%
bright), a stretch at the day's first hello, and a yawn dealt when tired.
Not built yet: the droop between calls at work. The popover says it in a few warm words under Boop's face when the
level is not normal, such as "Boop's getting sleepy."

## Small details: keep, fold or cut

| Detail | Do | Why |
| --- | --- | --- |
| Nightcap | Cut | Energy says the time of day |
| Tiers: looks by time worked or idle | Fold into energy | One dial, not two systems |
| Busy and frantic typing | Cut | The tempo is yours |
| The "copied" pose | Cut | Tiny, and it says nothing |
| Music | Keep | It is you, on your channel |
| A video | Cut: its sound is music | A screen beside it needed decoding |
| A special day | Keep as one sign at the hello | No costume |
| Zs, the hello, the bye | Keep | Clear and rare |

A new detail must pass the three tests in [the wiki](../wiki.html#ui-ideas).

## Before you add something

- Name its element in the table above. If none fits, it probably should not
  ship.
- If you can ignore it and lose nothing, it gets no rise, no rim and no
  glow.
- It must not say what another element already says. The monitor says the
  kind, the top line says the call, a held picture shows progress.
- It must read from a chair on the real board.
- If it holds a shape, the shape is inside Boop's shape, above.
- It must still let you type, speak and touch. Only needs you, listening
  and sleep turn those off.
