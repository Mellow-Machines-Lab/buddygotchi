# The screen guide

Updated 2026-12-05. What takes which space on the gel's 502 by 410 screen,
how large it is, what shape it has, and what wins when two things want the
same place. The why is in [theory.md](theory.md); each case moves in
[animations.html](animations.html).

Positions are in pixels from the top left. They come from the sketch in
`animations.html`, not from the firmware. When the firmware settles one,
correct it here.

## Words

This guide uses the repo's words (documentation/words.md).

## What the rules rest on

The board is a 2.06 inch touch screen, 502 by 410 px, with rounded
corners. One millimetre is about 12.4 px. It sits on a desk at arm's
length, so it is read like a watch and touched like a phone. The rules
below follow what the watch and phone guides agree on.

| Rule | Number on this board | From |
| --- | --- | --- |
| A glance answers one question. One picture-size thing at a time, and the same thing is always in the same place | The three layouts of the map | Wear OS and watchOS: a glance of a few seconds, one or two tasks |
| A finger needs 7 to 10 mm | A touch target is at least 87 px (7 mm) one way and 60 px (5 mm) the other. 112 px (9 mm) for one you must not miss | Material: 48 dp is about 9 mm, 7 to 10 mm in general. Apple: 44 pt. WCAG 2.5.8's 24 px is a floor, not a goal |
| Two targets never share a finger | Two rows that do different things stand at least 12 px apart, and a small target that a miss can hit by mistake does nothing harmful | WCAG 2.5.8 spacing |
| Text reads from a chair | Nothing under 14 px (1.1 mm). What you must read at a glance is 22 px or more | watchOS and Wear OS: large, high-contrast text on black |
| The edge is not safe | Nothing that must be seen whole comes within 12 px of an edge, and nothing but a rim within 30 px of a corner | Wear OS: margins in proportion; round corners clip |
| Shape before decoration | Boop keeps its oval (Boop's shape). An icon is used only where a word does not fit, and it has one meaning | Both guides: recognise, do not decode |

## The map

Three layouts cover every case. The bottom of the screen never moves: the
line with the pips, and the strip under it. The bottom left always says what
the agent does now.

| Base: idle and plain work | Held picture | Show, then low sign |
| --- | --- | --- |
| ![Base layout](media/map-base.svg) | ![Held picture layout](media/map-picture.svg) | ![Show layout](media/map-show.svg) |

## Each element

| # | Element | Place and size | Its one job | Whose | How it changes |
| --- | --- | --- | --- | --- | --- |
| 1 | Band | 0,0 · 502×38 | Something you must act on: needs you, listening | For you | Drops in. Needs you also puts an amber rim on the whole screen |
| 2 | Boop | 106,36 · 290×250 | Pose: who it works for. Rhythm and gaze: you. Face: Boop | Boop | Moves all the time. Rises 88 for a held picture, 196 for a show |
| 3 | Monitor | 24,224 · 70×50 | The kind of work: search, edit, run, helpers. Red for a failure | Agent | In place. Frame in the lane colour. Dark when idle |
| 4 | Keys | 150,274 · 210×20 | Where the hands go when typing, yours or the agent's | Boop | In place |
| 5 | Line and pips | The line at y 336; a pip with a name is 32 px high, y 320–352, centred | Every agent, and which one you see. With the strip's row under it, the bar: swipe across it or tap an arrow's third to switch, pull up for the drawer. With several agents, an arrow at each end of the strip's row | Agents | A pip pulses when its agent wants you. The arrows stay dim, brighten as the set of agents changes, and the one switched toward flashes |
| 6 | Doing now | 24,360 · the whole row, 38 px high, its middle at y 379 | This call, as a verb and its object. Clay for a failure | Agent | In place, at every call |
| 7 | Agent name | In its pip on the line, 32 px high, its name in the sign's font, or the smaller large font when it would be cut | Which agent you see, in its lane colour. As much of the name as fits beside the other pips, cut with "…" | Agent | In place, on a switch |
| 8 | Held picture | 24,142 · 454×188 | The work as a live picture | Agent | Rises from below. Put down when its data stops |
| 9 | Pill | Centred in the strip's row, its middle at y 379 · 36 high | News from an agent you are not watching | For you | Takes the strip's row for about 4 s. It takes no tap of its own yet: a tap in the bar's left or right third goes to the agent before or the next |
| 10 | Show | 30,44 · 442×288. The agent's picture is 420×190 inside it | A result as a picture | For you | Rises, stays 30 s, folds into the low sign |
| 11 | Low sign | 70,352 · 362×46 | A finished turn: green for done, clay for failed. A tap opens it. What it earned rides at its right end as a chip, `+5 XP`. Also a ship or a fix with its chip, the ring full (`100 XP today, day 12`, gold, a ring mark) and last week's league place (gold, a medal) | For you | Takes the strip's place |

The drawer and an ask keep their places of today: the drawer comes up from
the strip to about y 150, and an ask sits over the strip with its two
answers.

## The bar

The bar is the bottom of the screen, from y 306 down: the line with the
pips, and the strip's row under it. The line says which agent. The row
says what that agent does.

- The two rows read as two. The name in its pip ends at y 352 and the
  row's words start at about y 366, so 14 px of black stand between them.
- The arrows stand at the row's two ends, 18 px high, dim until the set
  of agents changes. They are a sign, not a button: the whole left third
  and the whole right third of the bar take the tap.
- The row never moves down: the panel's corners take the space under it.
  When the line needs room, the line moves up.

## Touch

Every place a finger does something, at its size on the board. A new one
goes in this table, at the sizes of What the rules rest on.

| Target | What a touch does | Size | Passes |
| --- | --- | --- | --- |
| Boop's body | A poke, a stroke, a tickle, a lean | The dome and 19 px round it, about 320×250 px | Yes |
| The bar's left and right third, with several agents | The agent before, the next | 167×104 px (13.5×8.4 mm) each | Yes |
| The bar, any place | A swipe across switches agent; a pull up opens the drawer after 22 px | 502×104 px | Yes |
| An ask's two answers | The left half picks the first, the right half the second | 251×104 px each | Yes |
| A card, a show | A tap opens it; a swipe across goes to the next card | The whole card, 200 px wide at least | Yes |
| A finished turn, needs you | A tap anywhere | The whole screen | Yes |
| An invite's palm | A tap | 85 px across, with a 30 px glow | Yes, just |
| A row in the drawer | Goes to that agent | 466×66 px (5.3 mm high), 6 px apart | No: too low. See Known gaps |
| The nose | A boop | 44×48 px (3.5 mm) | No, and meant so: it is a secret, and a miss is a poke |

A touch that begins on the body is the body's. One that begins in the bar
is the bar's. Nothing else on the screen takes a tap, so a miss does
nothing.

## Edges

- A thing that pops, grows or rides on Boop is kept whole on the screen at
  its largest size, not at its size at rest. The trophy's cup stays 12 px
  under the top through its pop; when Boop stands high, the trophy comes
  down toward its head, and gets smaller only if that is not enough.
- What goes off the screen does so on purpose and all the way: the drop of
  the gold trophy, a slide out, the drawer.
- A held picture lifts Boop until its crown is off the top. Its eyes stay
  on the screen. That is the one cut the layout plans.

## Known gaps

Found in the review of 2026-12-05, not fixed yet.

- The drawer's rows are 66 px high. At 88 px, three show in place of four.
- The pill takes no tap, so news from another agent cannot be opened with
  one touch.
- The arrows stand in the strip's row, beside what the agent does, so they
  can read as "scroll this text". They belong at the ends of the line.
- Marks with no word: the three dots at a card's right, the spinner with a
  number at the line's right end, the small Boop on the drawer's edge, and
  a hollow pip against a full one. Each needs a word the first time, or to
  go.
- The monitor's icon is about 30 px (2.4 mm). It reads up close, not from
  a chair.

## What shows in each state

One picture-size thing at a time: a held picture, or a show, or neither.

| State | Band | Boop | Monitor | Held picture | Strip | Going with you |
| --- | --- | --- | --- | --- | --- | --- |
| Idle | No | Its own look; full size with you | Dark | No | The counts in words | Full |
| Working, plain | No | Work pose | Icon | No | Doing now | Light |
| Working, with a picture | No | Up, holding | Hidden | Yes | Doing now | Light; the picture bobs |
| A failure lands | No | Flinch | Red, 2.5 s | Stays | Clay word | Light |
| A turn finished | No | Hop or flinch, then to you | Dark | Replaced by a show | Low sign in its place | Light |
| Needs you | Amber | Knocks on the glass; climbs if nobody comes | Stays | Put down | What it asks | Off |
| Listening | White | To you | Stays | Stays | Stays | Off |
| On a call | No | Still and silent | Goes on | Stays, no bob | Goes on | Off |
| Face down | Only needs you | Dimmed | Dimmed | Dimmed | Dimmed | Off |
| Asleep | No | Dim, eyes closed | Dark | No | Empty | Off |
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
while you speak, hang over the drawer's edge, and act in a move: a palm on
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

The palm and the knock stay above the strip. Only an invite's light asks
for your touch, and only while nothing else does: a still glow asks for a
tap, a light passing across asks for a stroke.

## Who wins the space

1. **Needs you.** The band and the amber rim. It covers a show and puts a
   held picture down.
2. **Listening.** The band only. Nothing below it moves.
3. **A show.** It takes the screen above the strip once, for the agent that
   finished, then Boop returns to the agent you watched. It waits while 1 or
   2 is up.
4. **A low sign.** It takes the strip's place, for the agent you watch.
5. **A pill.** For any other agent. Never more than one; a second one waits.
6. **Your swipe.** A finger that starts off Boop's body (in the bar under
   the desk, or the empty screen) and travels is a swipe; one that starts on
   the body is always a stroke, and the body's margin stops at the bar. In
   the bar the first 22 px decide: more across than up is a swipe, and the
   drawer stays shut; more up is the drawer's pull. A tap in the bar's left
   or right third asks for the agent before or the next; one in the
   middle third does nothing. Boop keeps your
   agent until it goes idle or you switch again. While you swipe, the
   strip's row and the card follow a third of your finger's way; on a switch
   they slide in from the side you switched toward (0.32 s) while Boop
   stays, that side's arrow flashes, and the monitor's frame takes the new
   agent's colour. With no switch they spring back.

Every agent has its own colour from when Boop first sees it, a resting one
too, and keeps it across turns: its pip, which holds its name while you watch it, the monitor's frame, its
card and its row in the drawer and the popover all wear it.
7. **A held picture.** An agent with a picture beats an agent with plain
   work.
8. **Plain work.** The monitor and the strip only.

With several results at once, each show takes the screen in the order the
turns finished, at least 8 s each.

## How a turn ends

| Ending | Boop | Then |
| --- | --- | --- |
| Done, with a show | Hops | The show for 30 s, then a green low sign |
| Done, no show | Hops | A green low sign |
| Failed | Flinches; the monitor is red | A show if the agent sent one, then a clay low sign. The low sign is the only card for a failure |
| A chat turn | A nod, sized by the turn; a small wince if it fails; a head tilt at a question, in either mode, and one soft tap on the glass a minute on. No hop | Nothing: no sign, no glow, no XP |
| Any of these in an agent you do not watch | Looks at its pip | A show still takes the screen once. Everything else is a pill, and its pip pulses |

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
| Round, 16 px corners, glowing | Boop's voice to you | Low sign, pill, ask |
| Amber | Needs you, and nothing else | Band, rim |

## Type

One mono face. Nothing under 14 px.

| Where | Size | Weight | Limit |
| --- | --- | --- | --- |
| Held picture, main line | 26 px | Bold | About 18 characters |
| Show headline | 23 px | Bold | 28 characters |
| Strip, doing now | 22 px | Medium | 24 characters |
| Picture rows, low sign, band | 18–19 px | Bold | Low sign: 26 characters |
| Picture small line, pill | 16–17 px | Regular; the pill bold | |
| Title bars, the name in its pip, text in a show's picture | 14–15 px | Bold | A show's picture: 16 words |

## Colour

- A lane colour belongs to one agent everywhere: its pip, its monitor frame,
  its picture, the pip that holds its name, its pill.
- Good, bad and not checked are for outcomes. They never mark an agent.
- Amber means needs you. Keep lane colours away from it.

## Motion

| Motion | Means | Used by | Time |
| --- | --- | --- | --- |
| Change in place | The work goes on | Monitor, strip, pips, bars in a picture | At once, to 0.5 s |
| Rise from below | Something arrives | Held picture, show, pill, low sign | 0.3–0.4 s |
| Slide sideways | You changed agent | Monitor, picture, strip. Boop stays | 0.22 s out, 0.22 s in |
| Drop from the top | You must act, or you talk to Boop | Band | 0.3 s |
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
| Play music | `music`, any sound after 10 s of it, a video's too | It jams: a bounce on the beat, eyes shut in a content face, a note rising behind it |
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

The strip must always make sense to someone who is not watching the
terminal. It is a verb and what it is done to.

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
| No call for a while | "thinking" | An empty strip |
| A long call | The same phrase, then the time: "building Boop · 2 min" | A frozen phrase |
| A failure | "failed:" and what, in clay: "failed: 2 tests" | A code |

Rules:

- At most 24 characters. Cut at a word, and cut the object before the verb.
- A phrase stays at least 1 s. When calls come faster, show the newest and
  skip the rest. The words must never flicker.
- When only a number changes, change the number in place.
- Every place that shows the work uses these same phrases: the strip, a
  word that comes forward, the drawer's rows. A bare word such as "grep" or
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

Energy never changes the monitor, the strip or a held picture, and it never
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

A new detail must pass the three tests in [theory.md](theory.md).

## Before you add something

- Name its element in the table above. If none fits, it probably should not
  ship.
- If you can ignore it and lose nothing, it gets no rise, no rim and no
  glow.
- It must not say what another element already says. The monitor says the
  kind, the strip says the call, a held picture shows progress.
- It must read from a chair on the real board.
- If it holds a shape, the shape is inside Boop's shape, above.
- It must still let you type, speak and touch. Only needs you, listening
  and sleep turn those off.
