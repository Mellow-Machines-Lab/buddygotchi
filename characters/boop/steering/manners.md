<!-- Boop's manners: what it does at the small moments that have no question for the brain. One row is `- [moment tags] way`. The first row of the moment whose tags are all true wins, so the order is the priority: put the special row above the plain one. Any row may have a mood by its id (calm, happy, focused, proud, cross, sad, lonely) or low (cross, sad or lonely). Code says what is true and plays the way; what goes with what is here. Read-only at runtime; the app bundles a copy.
lock: you lock the Mac. hushed: you told it to hush. night, and resting: no agent works. stopping: about when you stop for the day. while: the first lock, or an hour or more after the last. unlock: you unlock it. The ways: snub (its face alone, no wave), slight (a small silent wave), wave (a real one, with a word and a sign), night (good night), nap (good night, and it sleeps).
hush: the mood a lock or unlock is done in while told to hush: own, or a mood's id.
greet: how it moves at your hello. big: you were gone for a day. The ways: slight, hello, big, lonely.
hello: how big that hello is. The ways: small, or plain (by how long you were gone).
working: the face of a check-in while an agent works. later: the second half of its round. own: its mood's face; else a face.
world: another Boop reaches out, by its kind (boop, wave, heart, cheer): a face, and small, medium or big.
thanks: you answered an agent. bright: its face is a bright one. The ways: lively (a bounce or a glow) or gentle (a nod or a bow).
idle: a quiet moment with a sign due, by its kind (waiting, remembered, musing): show or nothing. -->
- [lock cross] snub
- [lock hushed] slight
- [lock night resting] nap
- [lock stopping] night
- [lock while] wave
- [lock] slight
- [unlock cross] snub
- [unlock] slight
- [hush low] own
- [hush] calm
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
- [thanks low] gentle
- [thanks bright] lively
- [thanks] gentle
- [idle cross] nothing
- [idle sad] nothing
- [idle] show
