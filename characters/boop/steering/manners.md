<!-- Boop's manners: what it does at the small moments that have no question for the brain, and how it takes a finish. One row is `- [moment tags] way`. The first row of the moment whose tags are all true wins, so the order is the priority: put the special row above the plain one. Any row may have a mood by its id (calm, happy, focused, proud, cross, sad, lonely) or low (cross, sad or lonely). Code says what is true and plays the way; what goes with what is here. Read-only at runtime; the app bundles a copy.
lock: you lock the Mac. hushed: you told it to hush. night, and resting: no agent works. stopping: about when you stop for the day. said: it said good night at a lock in the last 3 hours. waved: it waved a real goodbye in the last hour, at a lock or as you said bye. long: you were at the Mac 3 hours or more. And the part of the day (morning, day, evening from 17:00, night from 22:00): a real goodbye is for the end of the day or of a long stay, a coffee gets a small wave. unlock: you unlock it. The ways: snub (its face alone, no wave), slight (a small silent wave), wave (a real one, with a word and a sign), night (good night), nap (good night, and it sleeps).
hush: the mood a lock or unlock is done in while told to hush: own, or a mood's id.
poked: the 3rd poke or shake in a row: does it mean it? more: a 4th or later in the same run. acted: it play-acted at a run in the last 2 hours. rested: no such run in the last hour, so at work it plays, then means it, then plays. often: three such runs or more in the last 4. working: an agent works. And what it felt before the run, each one strong enough to show: happy, proud, focused, lonely, company (wants you near), playful, tired, tense. The ways: play (a big mock huff or a flop, and it is fine again) or cross (it is really cross, until you make up).
greet: how it moves at your hello. big: you were gone for a day. The ways: slight, hello, big, lonely.
hello: how big that hello is. The ways: small, or plain (by how long you were gone).
working: the face of a check-in while an agent works. later: the second half of its round. own: its mood's face; else a face.
world: another Boop reaches out, by its kind (boop, wave, heart, cheer): a face, and small, medium or big.
thanks: you answered an agent. bright: its face is a bright one. again: Boop said thank you in the last ten minutes. instant: the answer came faster than a hand, so a rule on the Mac gave it. The ways: lively (a bounce or a glow, and a word), gentle (a nod or a bow, and a word), nod (that with no word) or nothing.
idle: a quiet moment with a sign due, by its kind (waiting, remembered, musing): show or nothing.
finish: an agent's turn ended: small (a little win), medium (confetti) or big (the gold rush). win, loss, stopped, chat (a chat turn, or one that only looked and answered), question (it ended by asking you); minute (it ran 1 minute or more), long (5 or more), huge (15 or more); often (the day had 3 gold rushes already); hard (checks failed twice or more on the way), fixed and pushed (Boop just cheered its fix, or its push); partly (it says part of it isn't working, or it can't tell, or a check is still red, or its push failed: with checks that passed it is still a little win), fedup (your prompt for it sounded fed up).
card: where another agent's routine finish says whose it was, with a finish's tags and other: row (its little Boop in the row shows its XP, and nothing is held up), sign (Boop holds its name up) or nothing (the row alone shows it, and Boop doesn't move).
line: which of the lines an agent offered may be said at its finish, with a finish's tags: plain (none that cheers), doubtful (one that doesn't cheer first) or any (the one in Boop's face first).
ask: whether Boop may ask for a touch, such as a high five: no or yes. result: the agent has a result to show, which comes up next. A finish has its own tags too: partly wants no high five. win, fix, upset, back (you came back) and quiet: what it would ask at; with back, first: the day's first hello, and hours: you were gone for 2 hours or more. look: a whim that looks for you. reached: left alone, it already tried for you in the last 2 hours (a look, a sign that calls you, an ask for a pet), so it keeps itself busy.
limit: how much of an agent's limit is left, in percent, when Boop first says so. fast: at this pace it runs out well before it starts over. -->
- [lock cross] snub
- [lock hushed] slight
- [lock said] slight
- [lock night resting] nap
- [lock stopping] night
- [lock waved] slight
- [lock evening] wave
- [lock night] wave
- [lock long] wave
- [lock] slight
- [unlock cross] snub
- [unlock] slight
- [hush low] own
- [hush] calm
- [poked more] cross
- [poked acted working] cross
- [poked lonely] play
- [poked low] cross
- [poked tired] cross
- [poked tense] cross
- [poked often] cross
- [poked rested] play
- [poked acted] cross
- [poked playful] play
- [poked happy] play
- [poked proud] play
- [poked working] cross
- [poked company] play
- [poked] cross
- [greet lonely] lonely
- [greet low] slight
- [greet big] big
- [greet] hello
- [hello lonely] small
- [hello] plain
- [working low] own
- [working later] determined
- [working] focused
- [world cross] curious small
- [world cheer] proud medium
- [world heart] affectionate small
- [world lonely] affectionate small
- [world sad] pleased small
- [world] happy small
- [thanks instant] nothing
- [thanks again] nod
- [thanks low] gentle
- [thanks bright] lively
- [thanks] gentle
- [idle cross] nothing
- [idle sad] nothing
- [idle] show
- [finish chat] small
- [finish stopped] small
- [finish partly] small
- [finish win sad] small
- [finish win cross] small
- [finish win long hard fedup] medium
- [finish win fedup] small
- [finish win question long] medium
- [finish question] small
- [finish win huge often] medium
- [finish win long hard often] medium
- [finish win huge] big
- [finish win long hard] big
- [finish fixed] small
- [finish pushed] small
- [finish minute loss] big
- [finish win minute hard] medium
- [finish long] medium
- [finish loss] medium
- [finish] small
- [card question other] sign
- [card loss other] sign
- [card chat other] nothing
- [card win other] row
- [card] sign
- [line loss] plain
- [line partly] plain
- [line cross] plain
- [line sad] plain
- [line hard] doubtful
- [line] any
- [ask result] no
- [ask win partly] no
- [ask quiet reached] no
- [ask look reached] no
- [ask back first] yes
- [ask back hours] yes
- [ask back lonely] yes
- [ask back] no
- [ask] yes
- [limit fast] 50
- [limit] 10
