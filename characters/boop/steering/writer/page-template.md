<!-- The page the writer (the LLM) reads before it writes Boop's line: the decision's page, with Boop's own lines in full, what you asked an agent and how it answered. The format is explained in ../decision/page-template.md. The app doesn't read this one yet: today's writer reads mind.md and its wakes (MindPage). Read-only at runtime; the app bundles a copy. -->
PERSONALITY
{personality.text}

MOOD
Mood: {mood.text}
Feels: {mood.feelings}
[mood.misses_you] Boop misses the person: they have had little time together lately.

TRUE NOW
{true_now.clock}.
[true_now.on_call] The person is on a call.
[true_now.hushed] The person asked for quiet.
[true_now.raining] It is raining.
{true_now.waiting} waits for the person.

RECENTLY
{recent.rows_with_boops_words}

AGENT TALK
The person asked: {agent_talk.you_asked}
The agent's last words: {agent_talk.agent_answered}

JUST HAPPENED
{just_happened.text}
