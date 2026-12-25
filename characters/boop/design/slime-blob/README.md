# The gel slime: what it is

Updated 2026-12-24. The design of Boop's gel slime as data: its moods,
faces, acting, scenes and sounds. This page is the overview.
[CONTINUITY.md](CONTINUITY.md) has the rules of how it moves and what checks
each one.

The slime has one engine, the C++ in
`characters/boop/firmware/src/render/gel/`. The board runs it, and so does
the simulator, which is also the Boop the Mac app shows
([CHARACTER.md](../../../CHARACTER.md) §9).
[slimegen](../../tools/slimegen/README.md) bakes this design into the
engine's tables. Nothing in this folder ships but
[sound/sfx.js](sound/sfx.js), which the simulator's page plays.

## The idea

**One living slime**, not a set of pictures. It keeps the same blue, softly
glowing, translucent body, rest shape, face placement and material. A mood
changes its face and acting, and a state changes what it does. Its springs
and clock go on through both. It may squash, stretch, tilt, dent and rebound.
It never gets a new silhouette, another body colour or a flash to another
picture.

It is overconfident, theatrical, easily wounded and secretly needy: a tiny
dramatic coworker who keeps doing the job while it shows how it feels. A
negative mood is still cute, never rage, accusation or guilt.

**Mood** is the feeling it has settled into. **State** is what the Mac knows
is happening. **Variation** is another take of the same state, with its own
rhythm, never another mood. A grumpy slime that goes from a command to a
search keeps its desk, its eyes and its springs, and only the work pose
changes.

## Where things are

| To change | Edit |
| --- | --- |
| A face's art, a gesture, a gag, a notice's take, a pastime's body | [expressions.json](expressions.json) |
| A state's takes | slimegen's `scenes.mjs` |
| A face's controls or drawing, the dome | slimegen's `face.mjs`, `painter.mjs`, `mesh.mjs` |
| An idle move, or any other clip | the pack's `rig/clips/` |
| A sound | [sound/](sound/README.md): `sound-plan.json` and `sfx.js` |
| How it moves | the engine, `gel/`, with the rule in [CONTINUITY.md](CONTINUITY.md) and its test |
| The list of moods and faces | the pack's [character.json](../../character.json) |

After an edit, bake it, check it and look at it:

```sh
node characters/boop/tools/slimegen/slimegen.mjs
make -C internal fw-test
internal/tools/boopctl sim
```

To look at it live, run `make -C internal simulator` and open the
[Character Studio](../../../studio/README.md): it plays every clip, face and
skit on the board's own firmware, and its **Tools** record the review sets
([review-sets.json](../../studio/review-sets.json)) and play the sound
sketches.

## Moods and faces

The table is the pack's [character.json](../../character.json). Its parts:

- **`lasting`** has the 7 moods Boop settles into: calm, happy, focused,
  proud, cross, sad and lonely. Each has its meaning, which
  the brain reads as the `mood` question's option, and its `fade`: the minutes after which
  the app settles it by itself, and where to. Calm is the resting mood and
  never fades.
- **`moods`** has the 19 faces the Mac picks from. A face is the emotion
  of one Moment; six of them are also the face a mood of the same name
  rests in. Every other names the mood it `settles` into.
- **`board_faces`** has six more the board draws, the meme faces:
  deadpan, side_eye, squint, smug, silent_scream and faint, each with a
  move of its own ([CONTINUITY.md](CONTINUITY.md), Meme faces). Each is a Moment's
  emotion at the one rare moment a rule names it for (`RulesDecision.meme`),
  never a mood's; squint has none yet.
- **Cross** rests in three faces, its `levels`: annoyed, grumpy, angry.
  The app counts the level; the brain picks cross and never the level.
- **Lonely** rests in two faces, its `levels` by closeness's stage: lonely
  while Boop misses you or is lonely, forlorn at its loneliest. Closeness
  sets the level; no brain picks it.
- **Curious, determined, excited, wounded and surprised** are faces only.
  Excited is happy at a bigger moment; wounded is sad caused by your
  words; curious and determined are how focused looks at something new or
  something hard.

There is no mood graph. The brain may move to any mood when what happened
gives a reason. The rules for the fade and the level are in
[CHARACTER.md](../../../CHARACTER.md) §5.

## States

The board's 21 states (`kStateNames`, `firmware/src/render/types.cpp`) share
eight scene families. When each one shows, and who sends it, is in
[CHARACTER.md](../../../CHARACTER.md) §9.

| Shared scene | States | Distinction to preserve |
| --- | --- | --- |
| Quiet rest | no_app, asleep | Lost app vs no sessions; both quiet, retained mood suppressed visually; only asleep snores now and then |
| Idle | idle | Available but not working; face/microgesture carries mood, then now and then a yawn or a sneeze (excited has zoomies) |
| Listen | listening | Actual mic-on, not every input event |
| Start | wake_up, notice | wake_up (you back after a long break) sinks, stretches up tall with a big yawn, trembles and shakes itself awake, with no card (the rig's clip `wake_up`); notice (you named it) looks up at you, a gag under a borrowed face, with no card |
| Desk | working, analyzing, terminal, waiting; tool_use, which the desk shows as working; and planning, searching, testing and delegating, which the Mac no longer sends | One computer, four activities, each a pose of the whole body: typing (working, tool_use, planning), looking (analyzing, searching), running (terminal, testing, delegating), waiting (CONTINUITY.md, The four activities). A helper lands in the work stream |
| Alert | needs_you | Permission/input pending, stable recognizable ding and card |
| Result | reply_ready, task_complete | Reply vs whole-task success/failure; no card: a failed call hits it in the work stream, and a stop drops its words there |
| Touch | poked, tap_spam, gesture | Ordinary local response vs repeated-tap response vs the board's own gesture (a stroke, a shake, BOOT's hand-off: a gag each, under a borrowed face, or the mood's own in a low or cross mood) |

What a scene must say truly:

- `task_complete` picks its success or failure from the facts, never at
  random. A sad success is still a success, and a happy failure never shows a
  trophy. No outcome, or an unknown one, shows none.
- A tool that failed is not a failed task, and a turn that ended is not a
  success.
- `needs_you` always means a real request. A changed face never replays its
  alert. A denied permission is a normal outcome: no fear, no guilt.
- A scene never shows a real command, file or query.
- The bottom 20% of the screen is the host's: the row and the caption. Props
  stay above it, and there is no frame round the screen.
