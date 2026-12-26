<!-- The page the writer (the LLM) reads before it writes Boop's line: the decision's page, with Boop's own lines in full, what it remembers, what you asked an agent and how it answered, and the line asked for. The format is explained in ../decision/page-template.md. A writer that keeps one conversation gets PERSONALITY, KNOWS, LATELY, MOODS and MOOD once, and again when they change, and only the rows it hasn't read. The groups RECENTLY names are the only events in its rows, and in what came since. How it must answer is instructions.md. Read-only at runtime; the app bundles a copy. -->
PERSONALITY
{personality.text}
{personality.looks}

KNOWS
{memory.knows}

LATELY
{memory.lately}

MOODS, the last days
{memory.moods}

MOOD
{mood.text}

TRUE NOW
{true_now.clock}. Today is {true_now.today}.
{personality.name} is {mood.name}, level {mood.level} of 3.
Feels: {mood.feelings}
{true_now.doing}
{true_now.calls_them}
[mood.misses_you] {personality.name} misses the person: they have had little time together lately.
[true_now.on_call] The person is on a call.
[true_now.hushed] The person asked for quiet.
[true_now.raining] It is raining.
Waiting for the person: {true_now.waiting}.
{true_now.limits}

RECENTLY
{recent.rows_with_boops_words: prompts, finishes, failures, waits, touch, talk, boop, day}

AGENT TALK
The person asked: {agent_talk.you_asked}
The agent's steps: {agent_talk.steps}
The agent's result card: {agent_talk.result_card}
The agent's recap: {agent_talk.recap}
The agent's last words: {agent_talk.agent_answered}

JUST HAPPENED
{just_happened.text}
{just_happened.took}
{just_happened.since}

NOW: {wish.why}.
The line wanted: {wish.kind}
{wish.goes_out}
{personality.name}'s last lines: {recent.last_lines} This one opens another way, is built another way and jokes about something else.
{wish.answer}
