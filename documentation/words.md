# Boop's words

One concept, one word, in code, comments, the prompt and docs. Look here
before you name something new, and add a row only for a new concept. Each row
says what the word means, not how the thing works: for that, read
[product.md](product.md) and [architecture.md](architecture.md), or the
type named in the row.

- **Not** lists words to avoid for this concept.
- **On the wire** is the key in messages and files. Those keys keep their
  names, even where the word has changed.

## One turn, in these words

You ask Claude to fix a test. This is what happens, with each word in bold.

1. Your prompt starts a **turn** in a **session**. Boop reads the prompt and
   keeps only its **reading** (a fix, frustrated, one sentence).
2. The turn starts in **chat mode**. Boop leans in: that is its **Doing**.
3. Claude edits a file, its first **call** that makes something. The turn is
   now in **work mode**, and Boop's **activity** is typing.
4. Claude asks to run a command. The session **needs you**: the **top line**
   goes amber and Boop **nudges** you.
5. The tests, a **check**, fail and then pass. Boop plays a **Moment** for
   each. The second is the `fix` **skit**, with an **invite** for a high five.
6. The turn ends. Its **finish** plays, a **low sign** names the thread with
   its **XP**, and Boop's **mood** moves to happy.

## The three layers and the three channels

Boop shows three layers, and says things on three channels. Most other words
belong to one of them.

| Word | Means | Not | On the wire |
| --- | --- | --- | --- |
| Doing | What Boop is busy with: resting, working, asleep, listening, no app | base, look (for the state) | `base` |
| Mood | How Boop feels, for minutes. One of 7 lasting moods | a Moment's emotion | `mood` |
| Moment | One beat on top of Doing: an emotion, a size, and maybe a move, a voice take and a sign | reaction, one-shot | `do` |
| voice | What Boop says aloud | say | `say` |
| sign | A few words on the board Boop holds up, at most 18 columns | banner, label | `sign` |
| narration | The plain words for why Boop did something. The Mac's or the board's, never Boop's own voice (`Narration`) | explanation | `reason` |

## The agents

| Word | Means | Not | On the wire |
| --- | --- | --- | --- |
| agent | Claude Code or Codex | | |
| session | One conversation, with its thread's name and its project | thread (for the conversation) | `session` |
| turn | From your prompt to its finish: done, failed, stopped or answering | | `turn` |
| chat mode | A turn that has made or run nothing. Every turn starts here (`TurnMode`) | chat turn (fine in prose), reply | `mode`: `chat` |
| work mode | A turn from its first edit, helper or command that does more than look, or from one minute in once it has made a call | | `mode`: `work` |
| call | One tool use | tool call | `call` |
| check | A test or build run, which passes or fails | | |
| helper | A subagent, in what Boop says and shows. In docs, "subagent" | | `subagent` |
| to-do | An agent's plan, "3/7" | todo list | `todo` |
| needs you | An agent waiting for your answer, approval or plan review | attn, alert | `attn` |
| nudge | A ring or a recorded call for the front request. A ring and the lines that follow it are one round | | `attn` in a `do`'s args, `did.nudge` |
| the line | The agents waiting for you, in order | | |
| in a row | The same thing again with no break: pokes, quick wins, a failing check (`InARow`) | streak, run, again | `in_a_row`, `wins_in_a_row`, `failed_before`, `failing` |
| reading | What Boop keeps of a text in its place: kind, tone, length, a few phrases (`PromptReading`, `MessageReading`) | summary, label | `reading` |

## You

| Word | Means | Not | On the wire |
| --- | --- | --- | --- |
| play-act | A run of pokes or shakes Boop only pretends to mind: a mock huff or a flop, and no mood moves (`MomentRule.playActs`, `[poked …]` in `manners.md`) | fake, joke | `played`, `poked_play` |
| touch | What you do to Boop by hand, one of eight: poke, stroke, hold, shake, thump, pick-up, swipe, face down. The board finds finer kinds, and the Mac reads each as one of these (`Touch`) and keeps its way: nose, tickle or ruffle (`Touch.Way`) | gesture (as a second kind), lean, tickle | `tap`, `gesture` |
| poke | One tap on Boop's body. A tap on the empty screen is no poke | tap | `tap` |
| care | Touches and words that count as caring: a stroke, an answered invite, kind words | | |
| words | What you say to Boop on push-to-talk, or type to it on the Talk page | talk (for the event), said | `talk` |
| listening | Boop hearing you, while you hold BOOT or the mic button | push-to-talk (the state) | `listening` |
| button | BOOT. It hands you the next agent in the line | press, hand-off | `press` |
| dismiss | Hold a finger on the needs-you screen, to put the request off | | `dismiss` |
| face down | Do not disturb: Moments are refused, Doing goes on | | `facedown` |
| presence | You at the Mac, away, or back | | `presence_start`, `presence_end` |
| lock, unlock | The Mac's screen locking and unlocking. An away starts after 10 minutes locked or asleep, or 30 with nobody touching the Mac | | `lock_start`, `lock_end` |

**What you do at the Mac.** Plain facts, never what you type or read.

| Word | Means | Not | On the wire |
| --- | --- | --- | --- |
| your hands | That you type, scroll, or are there with still hands. A tag, never an event (`Hands`) | pace, activity | `typing`, `scrolling`, `reading` |
| with you | The other things Boop notices you do at the Mac: music, a call, speaking, the pointer (`Along`) | watching you, tracking, telemetry | the tags below, `ptr` |
| typing fast | Keys in at least 6 of the last 8 quarter seconds | | `typingfast` |
| the way you scroll | Down or up, the way your fingers went | scroll direction | `scrolldown`, `scrollup` |
| pointer | The way from Boop to your pointer while it moves (`Pointer`) | cursor, mouse | `ptr` |
| anchor | Where Boop sits beside your screen, which you show it once in Settings (`Anchor`) | calibration, position | `macleft`, `macright`, `macup` |
| music | Any sound an app has played for 45 s | audio, song | `music` |
| on a call | A camera has been on for 5 s. Boop keeps still and silent | call (that is a tool use) | `oncall`, the signal `on_call` |
| speaking | Another app records sound with no camera on, such as dictation | listening, dictating | `speaking` |

**Your day.** How a fact about your day reaches Boop.
[Signals](architecture.md#signals-how) has the sources and an example.

| Word | Means | Not | On the wire |
| --- | --- | --- | --- |
| signal | Something of your day that a source reports: a call, mail, a meeting, the weather, an agent's limit. Facts only | noticing, event (fine in code) | `signal`, `signal_start`, `signal_end` |
| source | A small plug-in that reports signals of one thing on the Mac (`SignalSource`) | provider, sensor, feed | `by` |
| report | One signal as its source hands it over (`Signal.Report`) | reading, message | `specific_type` |
| label | Each of a report's three: its sort, what it is about, its weight (`Signal.Labels`) | tag, size | `sort`, `about`, `weight` |
| weight | How much a signal moves Boop's feelings: small, medium or big | size, priority | `weight` |
| news only right away | A report Boop looks at as it comes, not at the next check-in (`Signal.Part.prompt`) | urgent, big | `prompt` |
| derived fact | What the transcript adds when a signal is read: how many today, how long it lasted (`Derived`) | stat, metric | `count_today`, `count_hour`, `lasted_ms` and others |
| condition | A signal that is still true, from its start to its end: raining, on a call | state, status | `signals.open` |
| unseen | A start or an end Boop did not see happen, so it is no news. The value says why (`Signal.unseen`) | closed | `unseen` |
| limit | How much of a plan an agent may use in a stretch of time. Boop says what is left, never what is used (`LimitsSource`) | quota, usage, budget (that is the writer's) | the signals `claude_low`, `codex_out` and others |
| signed out | An agent's turn stopped because it can't use its account. You are signed out, or the account is on hold or not verified: Boop can't tell which, so it says "Claude can't get in" (`Finish.How.signedOut`) | failed, logged out | `error` `auth` |
| cut off | An agent's turn that stopped for something outside it: a usage limit, its servers, the connection, or its account (`MomentRule.cutOff`) | failed | `error` `rate_limit`, `overloaded`, `api_error`, `timeout`, `network`, `auth` |
| event group | The named group an event is in, by which a page template chooses its rows: prompts, finishes, checks and others (`EventGroup`) | filter, visibility | `{recent.rows: prompts, finishes}` |
| app category | The kind of app in front: code, writing, agents, browser, video, social and others. Never its name (`FrontAppSource`) | app, front app | the signal `app`, `category` |
| focus | Your work kept up as the main thing, short looks elsewhere included | deep work, flow | the signal `focus` |
| work stretch, break | Your time at the Mac with no real break, and the rest after an hour or more of it (`StretchSource`) | session, streak | the signals `stretch`, `break` |

**Your alerts.** Notices of your own, which Boop shows for you.

| Word | Means | Not | On the wire |
| --- | --- | --- | --- |
| your alert | A notice of your day, a card under the menu-bar icon (`AlertCard`), or a Moment on the board: a meeting soon, a reminder due, an invitation, a cancellation, the briefing, new mail | notification, noticing | `calendar_alert`, `mail_alert` |
| alert voice | The short line Boop may say with an alert. It never says a title or a sender | spoken message contents | |
| morning briefing | The alert, once a morning, of what is left of today, as counts and the first item. Any other alert goes first | an agent request | |

**Where Boop's body is.**

| Word | Means | Not | On the wire |
| --- | --- | --- | --- |
| on your screen | Boop's body in a small window of the Mac app that runs the board's firmware (`BoardWindow`). Hidden for now, but in debug mode (`offersSimulator`) | desktop body, virtual board, widget | `simulator` in `settings.json` |
| disconnect | Move Boop from a board to this Mac ("This Mac", picked in Settings) and leave the board paired (`seeksBoard`). Unpair forgets the board | unplug, forget | `seeksBoard` in `settings.json` |
| the window | The Mac app's own, from the menu bar: Now, Boop, World, Talk and Settings (`PopoverView`) | dashboard, panel | |
| the stack | Your agents down one side of the Mac's screen, a small Boop each (`StackWindow`). People read "the sidebar", in the app and in the product guide | dock, edge bar | `stack` in `settings.json` |
| This Mac, My gadget, On screen | Where Boop lives, as Settings and setup say it (`AppModel.Home`). The gadget is the board | body, device, simulator, to people | `simulator` and `seeksBoard` in `settings.json` |
| place | One Boop's spot on the stack, six at most (`StackPlaces`) | slot, tile | |
| short name | The word or two under a Boop on the stack that says which thread it is (`StackNames`) | label, tag, nickname | `short_name` on a status card |
| pill | The one thing the menu bar says beside Boop's face (`MenuBarPill`) | badge, banner | |
| light | The glow under a Boop on the Mac: its agent's lane colour, amber while it needs you (`AgentLights`) | accent, halo | |
| the simulator | The firmware with a stand-in for its hardware (`simulator/`). A developers' word, never in the app's texts | emulator, mock board | `fw`: `sim` |

## Doing

| Word | Means | Not | On the wire |
| --- | --- | --- | --- |
| look | The art that draws a Doing | | |
| nap | Boop asleep at once, after its good night at a lock at night (`Core.nap`) | | `base`: `asleep` |
| activity | How Boop works at the desk, one of four: typing, looking, running, waiting (`Act`) | act | `act`: `tool_use`, `analyzing`, `terminal`, `waiting` |
| chat's stage | How long a chat has been quiet: leaning in, wondering, waiting, bored (`TurnMode.Stage`) | activity | `act`: `chat_lean`, `chat_wondering`, `chat_waiting`, `chat_bored` |
| thinking move | What the body does in a stage of chat, such as a chin tap. The board picks it | pastime, gag | |
| pastime | What Boop does to pass the time, at rest or at work. The board picks it | gag, idle gag, occasion | |
| tier | How long it has worked or rested: 1, 5 or 15 minutes (`Tags.tiers`) | stage | `tier1` to `tier3` |
| pace | Working faster with several agents: 2 or 3 is busy, 4 or more frantic | | `busy`, `frantic` |
| gaze | Where Boop's eyes look by themselves | look, attention | |
| work act | A command worth naming while it runs: the tests, a push, a build | act | `wact` |
| the work stream | The agents' calls as words: in the top line, and those that come forward from the monitor (`WorkStream`) | gag, call forward | `call` |

**On the screen.** The [screen guide](design/screen-guide.md) has each one's
place and size.

| Word | Means | Not | On the wire |
| --- | --- | --- | --- |
| front agent | The agent the screen follows. The Mac decides which (`Core.watched`) | watched (the code's word), focused, selected desk | `watch`, `who` |
| top line | The line at the top: the front agent's name, and what it does, asks or how it ended | name pill, band | `who`, `attn` |
| row | Every agent like tabs, under the desk | strip, pips | `pips`, `pipn`, `pipi`, `crewn`, `today` |
| small Boop | An agent's Boop in the row or the list, drawn small | thumbnail, mini (the code's), pet | |
| pip | One agent as the `state` sends it to the board, at most 6 (`BoardState.Pip`) | | `pips`, `pipn`, `pipi` |
| the list | Every agent, from "+N" or a pull up from the bar | drawer (the code's word), roll call | `list`, `drawer` |
| the needs-you screen | The front agent's request, in the top line's amber capsule | needs-you card | `attn` |
| card | What an agent hands Boop to hold, in the agent's words (`Card`) | artifact, widget, sign | `card` |
| held picture | A live picture of the front agent's work, from the hooks: its plan, its changes or its helpers by their jobs | status card | `pic` |
| show | How a turn ended, as a scene Boop acts out or a picture an agent drew (`Show`) | infographic | `show` |
| scene | One of the six things a show can mean, picked by the agent (`SceneBook`) | template, skit | `scene` |
| variant | One way to act out a scene, a file of the pack (`SceneArt`) | version | |

**Its body.** These are the gel's.

| Word | Means | Not | On the wire |
| --- | --- | --- | --- |
| hands | Boop's one pair of gel stubs. They bud out to act and sink back in | paws, arms | the rig's `handLX` and others |
| the glass | The screen, as a pane Boop lives behind | window | the rig's `glass`, `patch` |
| turning round | The face goes round the dome. The outline stays | turn (that is the agent's) | the rig's `turn` |
| tilt | How far the board is tipped, which the body sloshes by. Not a touch | hold | |
| dressing | What a face wears for a tag. The gel wears nothing | outfit, layers | |
| typing along | Boop types while you do | mirroring | `typing`, `typingfast` |
| the jam | Boop jams along while music plays | groove | `music` |
| the scroll's look | Boop looks the way you scroll | reading along | `scrolldown`, `scrollup` |

## Mood

| Word | Means | Not | On the wire |
| --- | --- | --- | --- |
| resting mood | Calm, where moods settle | default mood | |
| level | How strong an upset is, 1 to 3. Code counts it | intensity, step | `level` |
| fade | A mood settling by itself after its minutes in `character.json` | drift | `fade` |
| mood file | The text for one mood that the writer gets when the mood changes (`steering/moods/`) | | |
| feelings | Ten strengths, 0 to 1, under the one mood. They weight Boop's choices and never show (`Feelings`) | mood | `feels` |
| energy | How awake Boop is: bright, normal or tired (`Energy`) | sleepiness | `energy` |
| closeness | How close Boop feels to you: one hidden number (`Closeness`) | hearts, affection bar, hunger | `closeness.state` |

## Moment

| Word | Means | Not | On the wire |
| --- | --- | --- | --- |
| event | What happened: a finish, a check, a touch, your words | | |
| reflex | A Moment's first part, the rules': the facts, the move, the caption (`Moment.Reflex`) | reaction | |
| thought | A Moment's second part, the decisions': the face, the words, the sign, the invite (`Moment.Thought`) | | |
| late thought | The writer's line, seconds after its Moment, once an event | follow-up | |
| emotion | The face one Moment shows, any of the pack's 19, or a rare meme face | face | `mood` in a `do` |
| size | How much a Moment matters: small, medium, big (`MomentRule.size`) | intensity | `loops` |
| variation | Which version of a design plays. The board picks | | `variant` |
| the queue | LinkKit's rule for what plays when (linkkit/SPEC.md §4) | the turn | |
| finish | What plays when a turn ends (`MomentRule.move`) | move, your turn | `task_complete`, `outcome` |
| hello, bye | You came, or you went (`MomentRule.hello`, `bye`) | wave, the day's greeting | `wake_up`, `reply` |
| greeting | The way a hello or a bye moves (`MomentRule.Greeting`) | | |
| reply | Boop's answer to your words, one of 11: yes, no, huh, hello, bye, thanks, ouch, comfort, hehe, status, hush | answer, response | `reply` |
| skit | A Moment with takes of its own: `win`, `upset`, `fix` or `back` (`Skits`) | babble | `skit` |

**What Boop asks of you.**

| Word | Means | Not | On the wire |
| --- | --- | --- | --- |
| invite | A pose that asks for one touch, never with a question (`InviteLedger`) | request, prompt | `invite`, `ev invite` |
| action | Which invite: high five, pet, back turned, nose, pick me up, grumpy, or none (`Actions`) | engagement | `react.action` |
| offer | An invite asked lightly: the pose for 3 seconds with no word, and no miss if it goes by | | `offer` |
| payoff | What your touch on an invite plays: a high five, a purr, a sigh | reward | `payoff` |
| decision point | A Moment where the rules allow an action at all | | |

**What Boop starts on its own.**

| Word | Means | Not | On the wire |
| --- | --- | --- | --- |
| check-in | Boop looks in by itself, during a turn or while idle | heartbeat | `check_in`, `working` |
| idle beat | The one thing Boop may hold up at an idle check-in (`IdleBeat`) | | `beat` |
| notice | An idle beat about a thread that finished a while ago (`Notices`). The animation called `notice` is a different thing: your prompt named Boop | nag, reminder | `notice_key` |
| musing | An idle beat with a sign and no question | thought, quip | |
| remembered line | A note of the memory in Boop's own words, once in 14 days | | `felt` |
| noticing | A small Moment about a signal, with a line or a caption that names the cause (`NoticingRules`) | notice, alert, notification | `noticing`, `noticing_line` |
| small talk | A noticing that is plain news. The feelings decide whether to say it | chatter | `noticing_small` |
| whim | A small silent Moment from how Boop feels: a hop, a yawn (`Whims`) | pastime | `whim` |

## Voice and words

| Word | Means | Not | On the wire |
| --- | --- | --- | --- |
| take | One recorded clip, a `Recording` in code: a sound, a word, a phrase or a whole sentence | line | `take` |
| the voice file | `voice/voice.bin`, on the board's card | voice pack | |
| low sign | A sign about a finish, a ship, a level or a remark, with a mark and its XP | ticket | `low`, `gold`, `mark`, `xp` |
| bubble | The voice's words as text, on the sign | | |
| remark | How now differs from your usual: "that was fast" (`Remarks`) | comment, quip | `remark` |
| aside | One sentence about what just happened: "The tests: done at last." (`Asides`) | line, quip, callout | `aside` |
| routine | A moment that happens all day, such as a normal turn done. It rarely gets words (`Asides.routine`) | | `routine_said` |
| title | What a soul calls you now and then: "Captain" (`AddressTitle`, the soul's `calls`) | Call me, nickname | `say.take` |
| talk | How much Boop says: normal, or quiet for 30 minutes after "shh" (`Talk`) | chattiness, mute, hush (as a state) | `talk` |

**Who writes the words, and what says them.**
[When Boop speaks](product.md#speaks) shows how these fit together.

| Word | Means | Not | On the wire |
| --- | --- | --- | --- |
| the writer | Your own Claude Code or Codex, which writes Boop's line and reads what your words meant (`LineWriter`) | live brain, second brain, heart | `mind`, `heard` |
| one voice | While the writer can speak, all of Boop's words are the writer's (`Runtime.oneVoice`) | single voice, mind mode | |
| wish | What a line should be: its purpose, length, subject and face. The search and the writer both start from it (`Wish`) | | `purpose`, `length` |
| purpose | What a line is for: cheer, relief, tease and 12 more (`Purpose`) | intent, tone | `react.purpose` |
| subject | What a line names, if it names something: the tests, a plan, mail (`Subject`). Code reads it from the event | topic | |
| recording label | What a recorded line is for, and what must be true to say it (`steering/recordings.jsonl`, `RecordingLabel`) | tag | |
| voice card | The made voice in one small file: the service, the model, the voice (`speech/voice-card.json`) | | |
| the player | What plays a Moment, then its sound (`MomentPlayer`) | | |
| the speaking head | The rule for whether a moment gets words (`Feelings.Speaking`) | | `react.speak` |
| turn digest | What only the writer is told about a turn: your prompt's start, the agent's last words, its recap (`TurnDigest`) | turn summary | |
| Standard, Lively | Who writes the words: the rules, with recorded takes, or the writer, in the soul you pick (`Tier`) | premium, plus, tier, thinks with (as a setting) | `mind` |
| the ladder | How a recorded take is found for the writer's line: one that means it, else a sound (`NearestRecording`); `plain` is the rules' own, when the writer has no line | fallback voice | `ladder`, `ladder_score` |
| full voice | Lively with a speech key: the writer's line said aloud in the made voice (`LiveSpeaker`). In the UI, "Live voice" | spoken mode | `speaksLive` |
| soul | Who Boop is in words, one of seven you choose from (`Soul`) | profile, persona, character | `soul` |
| temperament | The lean a soul may give the rules: gentle, grumpy or provocative (`Temperament`) | heart | `temperament` |

## The brain

| Word | Means | Not | On the wire |
| --- | --- | --- | --- |
| transcript | Every event, one file a day (`Transcript`) | the log, diary | |
| line | One event as a sentence | | |
| message | One line of JSON on the wire: `hello`, `state`, `do`, `ev` | line | |
| page | All that is true at one moment, for whoever decides or writes (`Page`, `PageFields`). In the guides, "context" | prompt, state | |
| page template | The text file that says how a page reads, one for each reader (`page-template.md`) | | |
| decision | One multiple-choice question about the page, its rule, and the field of the Moment's thought it sets (`Decision`) | head | `react.face` … |
| decision model | What answers the decisions: the rules, or another in their place (`DecisionModel`). In the guides, also "policy" | brain (in new text) | `by` |
| the rules | The decision model every Boop has: on the Mac, at once, free (`RulesDecision`, `MoodRules`) | rules engine | `rules` |
| row | One line of the transcript, with a strict shape for its kind (`TranscriptRow`) | | |
| board message | What the Mac sends the board for a Moment, with a strict shape (`BoardMoment`) | | `do` |
| pass | One request to the decision model, all multiple choice | | |
| wake | An event that gets a pass (`TranscriptView.wakes`). For the writer, one message that asks for a line | | |
| output | What the answers drive: `mood` and `react` | action | |
| speeds | Reflex (the board), reactive (the rules), deliberative (the writer and the dream) | loops | |
| personality | Who Boop is, temperament included ([CHARACTER.md](../characters/CHARACTER.md) §7) | nature | |
| steering | The pack's text files that shape Boop's words, and what it does at the small moments | | |
| manners | What Boop does at the small moments no brain is asked about, and how it takes a finish, one row for each case (`steering/manners.md`, `Manners`) | | |
| what you said | The pack's table of what you may say to Boop and the reply each phrase gets (`steering/words.md`, `SaidWords`) | keywords, intents | |
| learned feelings | The feelings' numbers, which a trainer learns from the pack's words (`steering/feelings.json`, `FeelingsNet`). In the guides, "a small trained model" | the AI | `FeelingsNet` |
| liveliness | How readily Boop asks, moves and talks, over what it learned: -1 to 1, 0 as learned, lower at work, late or lonely (`steering/feelings.json`) | energy, the Lively tier | `liveliness` |
| tag | A fact that is true now, sent to the board | flag, label | `when` |
| buddy | One board that runs one pack, with its own name and mood (`Buddy`) | body, creature | |
| step | One row of a demo script or an eval scenario | line | |

## Memory and growth

| Word | Means | Not | On the wire |
| --- | --- | --- | --- |
| Boop's day | From 5:00 to 5:00 | | |
| dream | Everything since the last dream, read while Boop sleeps. It updates the memory (`DreamReader`) | diary, journal | |
| the dream's write | The one question to your agent tool that writes the memory again (`DreamWrite`) | the night's write | |
| written memory | `MEMORY.md`: You, Your work, You and Boop, Recently (`WrittenMemory`) | diary, memory file | |
| note | One line left during the day for the next dream, by the writer or an agent | breadcrumb | `noted` |
| digest | One dream's span in numbers and a few words, in `memory-days.json` (`DayDigest`) | summary, turn digest | |
| your usual | Your own numbers, which a remark compares now with (`Normals`) | baseline, average | |
| daily counts | A row of numbers a day, no words, in `daily-counts.jsonl` (`DayCounts`) | stats, telemetry | |
| XP | What Boop earns for a work turn, a ship, a fix and your time with it (`Growth`) | points | `xp` |
| the ring | Today's XP against 100 | daily goal, progress bar | `growth`, `mark` |
| level | 1, and one more for every 500 XP. Never down | stage, size | `level` |
| days in a row | Days with a full ring, with two days of grace | streak | `xp.row` |
| colour | The buddy's colour, one of eight (`BuddyColor`) | skin, theme | `color` |
| special day | A holiday, a milestone day, Boop's birthday | occasion | |

## The world

| Word | Means | Not | On the wire |
| --- | --- | --- | --- |
| the world | Everyone's buddies on one server (`internal/world/`, `WorldLink`) | map, network | |
| boop (from the world) | Another buddy's gesture for yours: a boop, a wave, a heart, a cheer (`WorldGestures`) | ping, notification | `world` |
| the Today board | Each buddy's XP on its own day | daily league | `today`, `xp_today` |
| region | Where a buddy is, from its UTC offset only | country, location | `from_region` |
