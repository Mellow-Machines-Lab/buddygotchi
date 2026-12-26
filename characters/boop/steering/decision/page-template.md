<!-- The page a decision model reads before it answers a question: what Boop is like, how it feels, and what just happened. {field} is filled in, a list as one line for each item. [field] at the start of a line shows the line only when that field is yes. A line with an empty field is left out, and so is a heading with nothing under it. The fields are PageFields.example (app/BoopKit/Page/PageFields.swift). RECENTLY names after a colon the groups of events it is made of (EventGroup, app/BoopKit/Page/EventGroup.swift); the ones left out are apps, checks, starts and checkins. What you ask an agent, what it answers and Boop's own lines are the writer's only: this page can't name them. The rules read the same page in numbers, not this text. Read-only at runtime; the app bundles a copy. -->
PERSONALITY
{personality.text}

MOOD
Mood: {mood.text}
Feels: {mood.feelings}
[mood.misses_you] {personality.name} misses the person: they have had little time together lately.
Minutes since {personality.name} last spoke: {mood.minutes_since_boop_spoke}

TRUE NOW
{true_now.clock}.
[true_now.on_call] The person is on a call.
[true_now.person_speaks] The person is speaking.
[true_now.hushed] The person asked for quiet.
[true_now.raining] It is raining.
[true_now.agents_work] An agent is at work.
Waiting for the person: {true_now.waiting}.
{true_now.limits}

RECENTLY
{recent.rows: prompts, finishes, failures, waits, touch, talk, boop, day}

JUST HAPPENED
{just_happened.text}
