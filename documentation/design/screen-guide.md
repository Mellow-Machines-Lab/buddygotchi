# The screen guide

Where everything goes on the board's 502 by 410 screen, how large it is, and
what wins when two things want the same place. The reasons are in
[the product guide](../product.md#ui-ideas), and the words are the repo's
([words.md](../words.md)).

Positions are in pixels from the top left. The firmware is the source of
truth for the top line, the row and the list (`render/gel/row.h`,
`render/gel/drawer.h`). If a number here differs, correct it here.

| To | Read |
| --- | --- |
| See the whole screen in a minute | Read the screen, The map |
| Place or size something new | What the rules rest on, Each element, Before you add something |
| Know what shows when two things compete | Who wins the space, Who has what |
| Write the words for an agent's work | The strip's words |
| Change a pose | Boop's shape, Hands, Motion |

## Read the screen

Three agents are open: `api` runs the tests, `docs` is idle, and `web` works.
You read the screen from the top down.

| Moment | Top line | Boop | Row |
| --- | --- | --- | --- |
| 1. `api` works, and is the front agent | `● Api  running the tests · 3/7` | Types at its desk, a run icon on the monitor | `Api` bright, `Docs` dim, `Web` typing |
| 2. The tests fail | `Tests failed`, in clay | Flinches. The monitor goes red | The same |
| 3. `web` asks for approval | `Web  needs your OK`, in an amber capsule | Knocks on the glass | `Web` keeps its place, in amber with a dot |
| 4. You approve it on the Mac | Back to `Api` | Back at its desk | `Web` typing again |
| 5. `api` fixes the tests and finishes | Hidden while the finish plays, then `done` in green | Hops, with a trophy, and holds up the low sign: `✓ Api +10 XP` | The same |

Each question has one place. *Who, and what now?* is the top line. *What kind
of work?* is the monitor. *What about the others?* is the row. *How does it
feel?* is Boop.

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

Three layouts cover every case, for no agent, one or many. The top line and
the row never move. Only the middle changes.

| Base: idle and plain work | Held picture | Show, then low sign |
| --- | --- | --- |
| ![Base layout](media/map-base.svg) | ![Held picture layout](media/map-picture.svg) | ![Show layout](media/map-show.svg) |

## Each element

| # | Element | Place and size | Its one job | Whose | How it changes |
| --- | --- | --- | --- | --- | --- |
| 1 | Top line | 0,0 · 502×58, its text's middle at y 35 | The front agent: a dot in its lane colour, its name, and what it does, asks or how its turn ended | Agent; amber for you | In place. A request puts it in a dark amber capsule. It slides with a swipe. A held card has this place while it is up |
| 2 | Boop | 106,36 · 290×250 | Pose: who it works for. Rhythm and gaze: you. Face: Boop | Boop | Moves all the time. Smaller under a card's title, and smaller still at the right of the floor beside a picture |
| 3 | Monitor | 41,239 · 106×55, on a desk from x 31 to x 471 | The kind of work: search, edit, run, helpers. Red for a failure | Agent | In place. Frame in the front agent's lane colour with several agents. Dark when idle |
| 4 | Keys | 178,291 · 146×14, in the desk's middle | Where the hands go when typing, yours or the agent's | Boop | In place |
| 5 | Row | y 328 to the foot, centred | Every agent, with 2 or more, like tabs: a small Boop and a name each, four places at most. The front one is bright. One that needs you is amber, with a dot. "+N" stands for the rest | Agents | In place. The small Boops move a few times a second |
| 6 | List | A sheet from y 336 up to y 108 | Every agent: a header with the count, a close button, two columns of cells | Agents | Rides up from the bar, and down again |
| 7 | Card or held picture | Whose it is at y 27, the title at y 62, a picture from y 78 to the floor at y 311 | The work as the agent tells it, or as a live picture | Agent | Fades in. Put down when its data stops |
| 8 | Show | The same frame. The agent's picture is 420×190 inside it | A result, acted out or as a picture | For you | Comes up after the finish, stays 15 s |
| 9 | Sign | A cream board in Boop's hands, 46 tall, just under its mouth, over the row. At least 200 wide. Taller with a second line | A finished turn, named: a green tick for done, a clay cross for failed. A tap opens it. A remark is a small grey line under the name. What it earned comes after the words in teal, `+5 XP`. Also a ship or a fix, the ring full (`100 XP today, day 12`, with a gold ring mark), last week's league place, and the few words Boop says or shows | For you | Comes up from behind the row's top edge, and goes back down behind it. The row stays |

What Boop says is on the same sign, and comes before a sign that has more to say.
Boop has one pair of hands: they leave the keys for the sign, and a card is put
down for it. When both are out on a move, such as the flop on the glass, Boop
lets go of the sign and its words go in the row's place, in grey. What Boop says
with a card in its hands goes there too. The caption (its middle at y 379) takes the row's place while it shows.
While you talk to Boop, nine blue bars move there, and the top line hides.

A name is written as a person writes it: `landing-page-copy` shows as "Landing
page copy" (`render::foldName`).

## The top line

One line, centred as a group, in the large font (22 px): an 11 px dot in the
front agent's lane colour, a 14 px gap, the name in warm white, a 13 px
gap, then a phrase in grey. With no name there is no dot, and the phrase
starts with a capital.

The phrase is the first of these that applies:

| Case | Says | Looks |
| --- | --- | --- |
| Needs you | "needs your OK", "has a question", "has a plan", or "needs you" when the kind is not known | Amber, in a dark amber capsule from y 13 to 57, 18 px wider than the group at each end |
| A turn finished | "done", "failed", "replied" for a chat, or "stopped short" for one cut off or only partly done | Green, clay, grey |
| Work | The work's term (The strip's words), then " · 3/7" when the agent has a to-do. "working" with no term yet | Grey. Clay for a failed call |
| Put off | "still waiting": you held a finger on its request, which answered nothing. It is the front agent once nothing works | A dim amber (`kPutOffInk`), its small Boop awake in the row with a dim amber dot |
| Rest | "resting" | Grey |

The list's cells say the same, but a turn that ended is "done" there for an hour
(`StatusReply.checkMs`), as long as Boop counts it when you ask which ones finished.
On the top line it is two minutes (`Core.unseenMs`).

**When it hides:**

- with no agent, or with no Mac
- while Boop listens, or the list is open
- while the front agent's finish plays, so the finish is said once: on its
  sign, with the XP. After the sign, the line says "done" or "failed"
- while any finish's trophy is over Boop's head
- while a card, a held picture or a show is up: it has the name at its top

Another agent's finish never changes its words.

**How it fits:**

- It stays inside the panel's rounded corners.
- A state's words ("needs your OK", "done") are never cut. The name is cut
  instead, with "…".
- A work's term leaves the name 182 px, about 15 letters. It loses a file's
  extension first, then its "the" and "a", then is cut with "…". " · 3/7" is
  never cut. What the cut phrase leaves goes back to the name.
- Over a lifted body, each letter has a thin dark edge, so it stays readable.

From an older Mac that sends no agents, work still shows its term with no
name, and a tap opens nothing.

## The bar and the row

The bar is the bottom of the screen, from y 304 down: the row and the room
over it. A finger there is the bar's, never Boop's body.

### What an item looks like

| Item | Looks |
| --- | --- |
| A plain agent | A small Boop, 58×44, its top at y 328, and its name under it, at most 100 px wide, or 84 with four in the row. Brightness 85% when it works, 55% when idle |
| Its name's colour | Grey. Until you look at it: green for a finished turn, clay for a failed one, warm white for a chat's reply |
| The front agent | Full brightness, the name in warm white |
| One that needs you | Full brightness, the name in amber, and a 14 px amber dot at its top right. The top line says what the front one asks |
| "+N" | A pill, 56×36, at the row's end. N is the agents not shown. It turns amber when one of them needs you |

With one agent there is no row: the top line says it all. With no agent, the
row's place says what today came to: "3 turns today · 45 XP". With no Mac, it
shows the plug and "no Mac", but only while Boop is awake.

### The order

- The Mac sends the agents the row shows (`Core.pipOrder`), in the order Boop
  first saw them. What one does moves none of them.
- The row keeps that order. A pick or a request moves nothing, so a finger on
  its way to an agent never lands on another.

### When it does not fit

Four places fit between the panel's corners, "+N" among them. With more
agents than four, the Mac picks the three that show, by the same rule as its
stack (`StackPlaces.row`): who needs you, who works, who just finished, then who
rests, and the front agent always. One under "+N" that starts to work takes the
place of the one longest at rest, and no other moves. An agent keeps its place
for a minute after its turn ends.

When four or more need you, the Mac sends the others too, and "+N" is amber.
A name is cut
with "…", at a word's end only when that keeps two thirds of the room. Two
names that start the same are cut in the middle, on the top line, in the row
and the list, and keep the end that tells them apart, at a word where it fits
("Refactor…tests" beside "Refactor…webhooks"). The Mac makes that cut, and only
where the name is too long for its place. The board measures the letters, and
what more it must cut comes off before the "…".

An agent goes by its thread's own title, everywhere, whatever else is open. With
no title, by its branch or worktree, else its project.

### The spacing

The places are even: 112 px from one middle to the next with up to three, 96
with four, and the group is centred. The small Boops stand on one line and the
names on another, whatever each agent does. A finger's box reaches from y 304
to the foot, and to the middle of each gap: at least 87 px wide.

### The small Boops

They are Boop's real body and face drawn small (`render/gel/mini.h`), in the
body colour you picked, as the big Boop is. Under each one lies a light in its
agent's lane colour, in the row and in the list. So you find a thread by its
light, and every body is still your Boop. Each loops one pose:

| The agent | Its small Boop |
| --- | --- |
| Works | Typing bob, looking down, a blink now and then. Every 16 s or so a 2 s fidget: it looks round, hops, yawns or wiggles |
| Needs you | Taller, eyes wide, a small bounce |
| Done | Eyes shut in a smile |
| Failed | A droop |
| Idle | Asleep, a slow breath. Now and then it turns over |

**The light** (`render/gel/light.h`) is a soft pool on the ground, which also
tints the body's foot. It stays still while the body moves. A small Boop's
reaches 5 px past its box; a dim one's keeps at least 63% of its strength.
The big Boop has a fainter one (65%) in the front agent's colour, with several
agents only, and it falls on the desk's edge too. On a switch it glides to the
next agent's colour in 0.32 s. It goes while the list is open, and in a scene.

A fidget means nothing about the work. Each small Boop has its own times for
them, so a row never moves in step.

They hold still while a sign or a caption covers the row.
Their 144 pictures are kept once drawn, and a frame draws one new picture at
most.

## The list

The list is every agent. A tap on "+N", or a pull up from the bar, opens it. A
black sheet rides up from y 336 to y 108, and Boop goes up with it, small, to
peek in over the top.

- **The header**, its middle at y 133: "20 Boops" in the large font, then "3
  need you" in amber when any do. At its right is a 36 px close button.
- **The cells** start at y 158: two columns 12 px apart, each cell 72 px high
  on an 84 px pitch, in the Mac's order, open on the black. Only one that
  needs you is filled, dark amber. A cell is a small Boop, the name, cut
  with "…" where its room ends, and under it what that agent does now, in the
  top line's words and colours.
- **Three rows show at once.** More scroll by whole rows, with a thumb at the
  right.
- **It shuts** on its close button, a tap off the cells, a pull down, a BOOT
  tap, a tap on a cell, a request, or by itself a while after the last touch.
- **It takes the screen by steps.** It follows the finger from where the pull began. The top line, the
  row and the desk are gone after the first fifth of its way, and Boop goes to it from wherever it stood.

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
| The bar, any place | A swipe across goes to the next or the previous agent; a pull up opens the list after about 38 px | 502×106 px | Yes |
| A card, a show | A tap opens it; a swipe across goes to the next card; a swipe down puts it away | The whole card, 200 px wide at least | Yes |
| The × on a card or a show | Puts it away. Nothing opens | 65×60 px at least, to the card's corner | Yes |
| A finished turn, needs you | A tap anywhere above the bar opens the thread. On needs you, a finger held for a second puts the request off | The screen above y 304 | Yes |
| An invite's palm | A tap | 85 px across, with a 30 px glow | Yes, just |
| A cell in the list | Its agent becomes the front one, and the list shuts | Half the screen wide by 84 px: every pixel of the list is a cell's | Yes |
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
- While the list is open Boop's crown is off the top. Its eyes stay on the
  screen. That is the one cut the layout plans.
- The top line and the row stay clear of the panel's rounded corners; the
  row drops agents into "+N" before it crowds a corner.

## Known gaps

- The monitor's icon is about 30 px (2.4 mm). It reads up close, not from a
  chair.
- The row's names and the list's second lines are 17 px. They pass the 14 px
  floor, but are under the 22 px of what you must read at a glance.

## What shows in each state

One picture-size thing at a time: a held picture, or a show, or neither.

| State | Top line | Boop | Monitor | Held picture | Row | Going with you |
| --- | --- | --- | --- | --- | --- | --- |
| No agent | No | Its own look; full size with you | Dark | No | What today came to, or nothing | Full |
| Idle | "resting" | Its own look; full size with you | Dark | No | Every agent, the front one bright | Full |
| Working, plain | What it does now | Work pose | Icon | No | Every agent, the front one bright | Light |
| Working, with a picture | Hidden: the picture names its agent | Small, at the right of the floor. With a plan, at its desk under the title | Hidden, but with a plan | Yes | Every agent, the front one bright | Off |
| A failure lands | The failure, in clay | Flinch | Red, 2.5 s | Stays | Every agent, the front one bright | Light |
| A turn finished | Hidden while its finish plays; then "done", "failed" or "replied" | Hop or flinch, then to you | Dark | Replaced by a show | Every agent, under the low sign | Light |
| Needs you | What it asks, in the amber capsule | An approval: knocks on the glass, and climbs if nobody comes. A question: a tilt and one soft tap. A plan: a hand at its chin, then a look up. No knock | Stays | Put down | Every agent, the front one bright | Off |
| Listening | Hidden | To you | Stays | Put down, then back | Nine moving bars in its place | Off |
| On a call | Goes on | Still and silent | Goes on | Stays, no bob | Goes on | Off |
| Face down | Dimmed, but a request lights the screen in full | Dimmed | Dimmed | Put down | Dimmed | Off |
| Asleep | As idle; none with no agent | Dim, eyes closed | Dark | No | As idle | Off |
| No Mac | No | Resting, then asleep | Dark | No | "no Mac" while awake, nothing asleep | Off |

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
is a plain round nub, a palm or a fist alike, and never grows fingers. The
same two hands type on the keys, go to an ear while you speak, and act in a
move: a palm on the glass, a fist knocking. They hold no card and no sign. Who has each hand is in "Who has what".

The glass is the screen, a pane Boop lives behind. Up at the glass the
whole body is bigger, 1.15 at most. What touches it, a hand, a cheek, the
forehead or the whole front, goes flat and shows a pale patch, like a hand
on a window. A hit on it adds a ring and a small shake.

| Move | When | What you see |
| --- | --- | --- |
| Palm up | The `win` skit's invite | A hop, then one palm flat on the glass beside its right eye, about 85 px across, the glow round it and "Tap" under it. A tap: a ring, a hop and a wobble. No tap: it looks at its palm and lowers it off the glass, then goes back to what it was doing with the palm still up at its side, small, a soft glow round it, until a tap, your next prompt, the next finished turn or 2 minutes |
| The lean | The `back` skit's invite | It perks up and rests its cheek on the glass, a streak of light passing across its brow, above its eyes, again and again, as a finger stroking, "Pet" beside its head. A stroke: a fast small purr, eyes shut |
| The knock | Needs you, for an approval or a request of no known kind | A fist knocks twice on the glass at the body's upper right. If nobody comes it climbs: a bigger fist, three knocks; both fists by turns; then its forehead on the glass, palms sliding down |
| The flop | A check passes after failing: the `fix` skit's Moment names it (`clip`) | Flat against the glass, both palms on it, sliding down, then peels off |
| The back | The `upset` skit's invite | A stomp, then it turns its back, a streak of light passing across most of its back again and again, as a finger stroking, "Pet" beside its head. Now and then it looks over its shoulder, one eye at the rim in side-eye, and turns away again. A stroke: a sigh as it comes round. No stroke: a huff, and it comes round by itself |
| The spin | The high five | All the way round during its hop |

The skits named here are each invite's usual moment. Boop's mood and feelings
pick the invite, and may pick another one or none.

Turning round: the dome is round, so turning moves only the face across it, and
the eye nearer the rim narrows on its own as it goes round. Turned half
way, one eye shows at the rim; all the way, the face is gone: the back.
The outline and the dome's light never move.

The palm and the knock stay above the bar. Only an invite's light asks
for your touch, and only while nothing else does: a still glow asks for a
tap, a light passing across asks for a stroke.

## Who wins the space

The screen follows one agent at a time, the front agent. The Mac decides which
one (`Core.watched`), and the board only draws it. The first of these that is
true has the screen:

| | What | What it takes |
| --- | --- | --- |
| 1 | **Listening** | Nine bars in the row's place, over a request too. The top line hides, and a held picture or a show goes until it ends. The reply to your words also shows over a request |
| 2 | **Needs you** | The front agent is the oldest that needs you, in the amber capsule. It puts a held picture down |
| 3 | **A show** | The screen above the row, once, for the agent that finished |
| 4 | **A sign** | The row's place |
| 5 | **News from another agent** | Its name in the row turns green, clay or warm white, 2 minutes at most, counted while you are at the Mac |
| 6 | **Your pick** | The agent you chose is the front one |
| 7 | **A held picture** | An agent with a picture beats one with plain work |
| 8 | **Plain work** | The monitor and the top line only |

The details that matter:

- **A pick beats a request for 8 seconds.** Pick another agent after a request
  came, and the request waits in the row, in amber, then comes back to the front.
- **A pick holds** while that agent works or holds a card, or for a minute.
- **A low sign about a failed check** goes as that check passes, and the fix's
  sign follows at once.
- **Another agent's routine finish plays small:** a nod or a wince, with no
  words, trophy or invite. One that matters (long, hard-won, the third failure
  in a row, a give-up) plays whole, with a low sign that names it. A routine
  win holds nothing up: its small Boop in the row shows "+7 XP" in its name's
  place. A routine failure holds up "✗ docs". Nothing else of its work comes on the stage.
- **Several results at once** take the screen in the order the turns finished,
  at least 8 seconds each.

**A swipe or a stroke?** A finger that starts off Boop's body and travels is a
swipe. One that starts on the body is always a stroke. In the bar, the first
35 px across or 38 px up decide: more across than up is a swipe, more up is the list's pull.
While you swipe, the top line and the card follow a third of your finger's
way, 90 px at most, from where the swipe began. On a switch the name before goes on out for
0.09 s, then the next slides in from the other side, 0.32 s in all, while Boop stays.
One that needs you comes in at once. A swipe that comes back picks nobody.

**Lane colours.** Every agent has its own colour from when Boop first sees it,
and keeps it across turns. Its dot in the top line, the light under its small Boop (and under the big one while it is in
front), the monitor's frame, its card and the popover's list wear it. No body
does: a body is the colour you picked.
There are six, one for each agent the row can hold: teal, rose, lilac, lime,
pearl and Boop's own blue. A seventh agent shares one.

## How a turn ends

The table of endings is in [how Boop behaves](../product.md#moments). On the screen,
the finish's hop and low sign play first, and the sign drops away. The show comes up after them, never while the turn still works,
and stays 15 s; your next prompt to that agent takes it down. A failure has only the low sign, and a chat
turn shows no card.

## Held pictures

A held picture is fed by what the Mac already hears through the hooks, so it
is live and costs the agent nothing. It shows only while its data changes.
Put one away (its ×, or a swipe down) and no more come up that turn.

| Picture | Shows | Fed by | Shown while |
| --- | --- | --- | --- |
| Plan | The step's name over Boop at its desk, a bar for each step, and "3 of 5, about 4 min left" under them. With other agents in the row, only "3 of 5" beside the name | The agent's to-do | The agent has a to-do and nothing below fits |
| Changes | A row for each file: a green and a red bar, "+48 -15" | Edit and write calls on the project's files (not /tmp) | The agent edits, once the turn has changed 10 lines or 2 files |
| Helpers | A row for each helper: its job in the agent's words, three dots that hop while it works, a tick once it's done. Four at most | Helper start and stop, and the call that sent it | Two or more helpers run |

Two more need numbers from the agent, so they come later: a meter (n of m,
with a count of bad ones) and one number with its trend.

## The show

A show is what a turn came to. Boop acts it out on the whole screen. The
agent picks the scene and gives the words, and Boop does the rest.

```
agent: show(scene: "it_moved", headline: "The cloud bill is halved",
            from: "$42", to: "$18", change: "better", next: "Merge it to keep it")
Mac:   checks the words, picks a variant that fits, sends it as a blob
board: Boop rides a column down from $42 to $18, and looks proud
```

The agent asks these questions in order and takes the first yes. With no yes,
the turn was routine, and it sends no show.

| Scene | It fits when | Boop |
| --- | --- | --- |
| `stuck` | Something stopped the work, and only you can clear it | Its plug falls out |
| `your_pick` | The work waits for your answer | Looks at two signs, then at you |
| `one_gap` | The work is done, but an important part is not | Hops past the ticks and stops at the "?" |
| `it_moved` | The news is a number, before and after | Rides a column up or down |
| `ready` | There is something new to open | Pulls the cloth off it. A tap opens it |
| `found_it` | It found the cause or the answer | Its lamp lands on it |

- The headline is on top, at most 24 characters, under whose work it is. Your
  next step is in the lane, at most 28.
- A scene plays for about 4 s, rests 5 s, and plays again while the show is up.
- There is nothing to work in a scene. A tap anywhere on it opens its link,
  or the agent's thread. Its × at the top right, or a swipe down, puts it away.
- The Mac app's own window shows no cards and no shows. They are for the board,
  and for Boop's body on the screen.

[CHARACTER.md](../../characters/CHARACTER.md) §14 has how to add a variant or a
scene.

### A picture

When the picture itself is the news, such as a screenshot, an agent sends one in
place of a scene. Boop draws the frame, and the agent draws the inside. The
name and the headline are Boop's, in Boop's font. The name says whose work it
is, as the top line does, in its lane's colour. The agent gets the 420 by 190 picture.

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

The Mac checks a show (`Show.problems`), draws it at the board's pixels in 16
colours (`ShowPicture`) and sends it as a blob. The headline shows alone until
the picture arrives. The tool's own words are in `CardTool.showTool`.

## Shape and light

Shape says whose a thing is. Light says whether it is for you.

| Look | Means | Used by |
| --- | --- | --- |
| Open on the black, no box, a name in a lane colour | The agent's | Card, held picture, show |
| Square, 3 px corners, lane colour | The agent's tools | Monitor |
| A cream board in Boop's hands, navy words | Boop's voice to you | Sign |
| A round capsule, dark amber | An agent needs you | The top line, a list cell |
| Teal | What was earned | XP on a sign |
| Amber | Needs you, and nothing else | What a request asks, a dot in the row, "3 need you" |

## Type

One rounded face, Nunito, as the Mac's letters are rounded. Its letters keep
their own widths, so a limit is a room in px, not a count. Nothing under 14 px.

| Where | Size | Weight | Limit |
| --- | --- | --- | --- |
| A card's, a held picture's and a show's title | 26 px, smaller past what fits | Bold | 28 characters |
| Top line: the name and the phrase; "+N"; the list's header | 22 px (the large font) | Bold | State words whole; beside a work's term, the name 182 px |
| Picture rows, sign | 18–26 px | Bold | Sign: 50 characters, on two lines |
| Picture small line | 16–17 px | Regular | |
| Names in the row and the list, a cell's second line, "3 need you", today's line | 17 px (the names font, `kFontName`) | Bold | A name in the row: 100 px, 84 with four |
| Text in a show's picture | 14–15 px | Bold | 16 words |

## Colour

- A lane colour belongs to one agent everywhere: its dot in the top line,
  its monitor frame, its picture, the light under its Boop. Every body, big
  or small, is in the colour the person picked.
- Good, bad and not checked are for outcomes. They never mark an agent.
- Amber means needs you. Keep lane colours away from it.

## Motion

| Motion | Means | Used by | Time |
| --- | --- | --- | --- |
| Change in place | The work goes on | Monitor, top line, row, bars in a picture | At once, to 0.5 s |
| A loop, a few steps a second | What each other agent does | The small Boops in the row and the list | A few times a second at most |
| Rise from below | Something arrives | Sign, the list | 0.3–0.4 s |
| Slide sideways | You changed agent | The top line, a held card or picture. Boop stays | 0.32 s |
| Fade out, then in | One thing takes another's place | The top line, the lane's words, a card, the desk beside a picture | 0.08–0.16 s out, 0.12 s in |
| Drain | A finish is cut short | Its gold, trophy and confetti, as Boop comes down | 0.2 s |
| Dimmer | Your finger is on it | A small Boop in the row, "+N", the top line, a card's words | At once, until it lifts |
| Sway, lean, bob | You, at the Mac | Boop's body | Your speed, or a 1.6 s beat |
| Hop, flinch | Boop's feeling about an outcome | Boop's body | 0.5–1.2 s, once |

Only what leaves may fade. A request's top line is whole in its first frame, and
the card or the gold still goes under it. A sign that replaces a sign takes its
board where it is.

Under all of Boop's own moves the gel runs one motion layer (the slime's
`CONTINUITY.md`, The motion layer). The body stretches tall as it moves fast,
goes flat as it lands, and overshoots a stop. The crown, the hands and the
face trail it. Each rule has a switch (`dbg.motion`) to judge it on the board.

## Meme faces

Six faces past the 19, each with one body move that sells it, in the
gel's face language: solid dark eyes, no whites, one small mouth, the
lids and the gaze doing the acting. A Moment shows one only at its rare
moment (`RulesDecision.meme`): deadpan at a second failed check, side-eye at
calls failing in a row, smug at a fix, a hard-won win or praise for the work, the
silent scream as failures pile up, a faint when a very long turn fails or the agent
gives up on a red check. Squint has none yet. The back wears side-eye too.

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
| Speak | Another app records and no camera runs | It leans and looks to the Mac's side and nods, a hand at its ear there, short arcs of sound coming in to it |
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
| Hands | One job each | A move, the ear (speaking), the keys (typing, but on a call) |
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
| Git | "committing 3 files", "pushing" | "git" |
| An install | "installing 4 packages" | "npm" |
| Another command | "running" and the program's name: "running ffmpeg" | Flags and paths |
| The web | "searching" or "reading" and the subject or site | "web", a URL |
| A helper | "helper at work", which a line too short cuts to "helper…"; "helper back" as it returns | "Task", "subagent", "back" alone |
| A tool Boop does not know | "using" and the tool's name, spaced as words | An inside name such as `mcp__x__y` |
| No call for a while | "thinking": 4 s after the last call, or as a check's result ("tests passed") goes | An empty top line, the check's call ("running the tests") again after its result |
| A long call | The same phrase, then the time: "building Boop · 2 min"; too long for both, "tests · 4 min", else cut at a word with "…" | A frozen phrase, a call that ended still named, "running the · 4 min" |
| A failure | What failed, in clay: "tests failed" | A code |

Rules:

- At most 24 characters. Cut at a word, and cut the object before the verb.
  A cut drops "the" and "a" first, "running tests", and never ends on a
  little word (the board's `fitTerm`).
- A phrase stays at least 1 s. When calls come faster, show the newest and
  skip the rest. The words must never flicker.
- When only a number changes, change the number in place.
- Every place that shows the work uses these same phrases: the top line, a
  word that comes forward, the list's cells. A bare word such as "grep" or
  "read" appears nowhere.

In code, this is `WorkStream`: `doing` and `phrase` for the words, `Lane.shown` for
the hold, the time and "thinking", and `word` for what comes forward. A
command Boop knows by name is in `WorkStream.commandVerbs`; add one there.

## Energy

One dial with three levels. It shows on the eyelids and the tempo, in idle
and at work.

| Level | When | Eyelids | Tempo | Also |
| --- | --- | --- | --- | --- |
| Bright | The first hour after the day's first hello | Wide | Quick sway | The first hello is a stretch and a yawn |
| Normal | The day | Normal | Normal | |
| Tired | Night (the `night` tag), or `tier3`: 15 min and more of work without a rest | Heavy: about half height, flat on top | Slow at rest: 70% | A yawn now and then. A little dimmer |

Energy never changes the monitor, the top line, the row or a held picture, and it never
slows a reaction to you.

The Mac decides the level and sends it as `state.energy`, so the board and
the Mac app always agree (`Core.energy`, the board's `render::Energy`). The
idle tempo is 70% when tired and 115% when bright. When the level is not
normal, the Mac's window says it on the Boop tab, such as "Getting
sleepy." The droop between calls is not built yet.

## Small details: keep, fold or cut

| Detail | Do | Why |
| --- | --- | --- |
| Nightcap | Cut | Energy says the time of day |
| Tiers: looks by time worked or idle | Fold into energy | One dial, not two systems |
| Busy and frantic typing | Cut, but not yet: work still plays at 125% with 2 or 3 agents at work and 160% with 4 or more | The tempo is yours |
| The "copied" pose | Cut | Tiny, and it says nothing |
| Music | Keep | It is you, on your channel |
| A video | Cut: its sound is music | A screen beside it needed decoding |
| A special day | Keep as one sign at the hello | No costume |
| Zs, the hello, the bye | Keep | Clear and rare |

A new detail must pass the three tests in [the product guide](../product.md#ui-ideas).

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
- It lands with a demo and with evals that cover what is expected.
