# <a id="signals"></a>Everything Boop can sense

This is the complete list of what goes into Boop and what it connects to. Read the short
paragraphs to understand each kind of input. Open a section when you need to know exactly what is
in it.

There are five ways in. Your **agents** report what they do. Your **hand and voice** reach Boop
directly. Your **rhythm** at the Mac moves its body. Your **day** gives it something to remark on.
And your own **alerts** tell you of a meeting or mail.

A source only *reports*. It never decides what Boop does. What Boop senses of your day is kinds
and counts, never content. Your agents' reports carry more: your prompt, the agent's last message,
and glimpses such as a file name. [How it works](architecture.md#privacy) says what becomes of
them.

## <a id="agents-in"></a>Your coding agents

Boop works with **Claude Code** and **Codex**, in the terminal and in their desktop apps. When you
connect one, Boop adds a tiny program to that agent's hooks. The agent runs it at set moments, it
writes one line to Boop, and it exits. When a session starts, the agent also gets a short brief:
who Boop is, how it feels, and what it remembers about you. If Boop is closed, your agent works as
usual.

Boop sees only agents on this Mac. A session in the cloud runs no hooks here, so it is invisible.

<details>
<summary>Claude Code: all 15 hooks</summary>

| Hook | What it tells Boop |
| --- | --- |
| `SessionStart` | An agent is here |
| `UserPromptSubmit` | You asked for something. A turn starts |
| `PreToolUse` | A tool call starts |
| `PostToolUse` | It ended |
| `PostToolUseFailure` | It failed |
| `PermissionRequest` | It needs your approval |
| `Notification` | It needs you, or it is idle |
| `Elicitation` | One of its tools asks you something |
| `ElicitationResult` | You answered that |
| `Stop` | The turn is done |
| `StopFailure` | The turn failed, and why: a usage limit, an overload, a full context |
| `Interrupt` | You stopped it |
| `SubagentStart` | It sent out a helper |
| `SubagentStop` | The helper is back |
| `SessionEnd` | The session closed |

</details>

<details>
<summary>Codex: all 9 hooks, and two extra sources</summary>

| Hook | What it tells Boop |
| --- | --- |
| `SessionStart` | An agent is here |
| `UserPromptSubmit` | A turn starts, or you answered its question |
| `PreToolUse` | A tool call starts |
| `PostToolUse` | It ended. For its "ask the user" tool, it has a question for you |
| `PermissionRequest` | Kept as information only. Codex has not yet decided whether it needs you |
| `Stop` | The turn is done |
| `Interrupt` | You stopped it |
| `PostCompact` | It shortened its context |
| `SessionEnd` | The session closed |

Codex has no hook for a turn that failed or for helpers, so Boop can't show those.

| Extra source | What it adds | At first |
| --- | --- | --- |
| Codex's own local files | Desktop chats that send no hooks, as "Chat" and four characters. Only ids, times, status and tool types are read. No alerts, finishes or XP. From its session logs, only the lines that count its limit: percent and times | On, once Codex is connected |
| Codex's sidebar | "Needs approval" beside a chat's name. It needs Accessibility, one Codex window and a visible sidebar. Not yet seen with a real approval | Off |

</details>

<details>
<summary>How Boop knows that an agent needs you</summary>

| Sign | Agent |
| --- | --- |
| A permission request | Claude Code |
| A notification that it waits for a permission or an answer | Claude Code |
| A tool of the agent's asks a question | Claude Code |
| A call to its "ask the user" tool | Codex |
| "Needs approval" in the sidebar | Codex app, when switched on |

A turn that simply ends with a question is not "needs you". Boop tilts its head, and taps the
glass once if you have not answered a minute later.

</details>

<details>
<summary>Where Boop can take you</summary>

| It opens | How exactly |
| --- | --- |
| The Claude app: a project thread, a session, a Remote Control session | That very one |
| The Codex app | That very thread |
| tmux | The pane |
| iTerm2 and Terminal | The tab. macOS asks for permission once |
| Any other terminal or editor | The app comes to the front |
| A card's link | A page opens in the browser. A file is shown in Finder, and never run |

</details>

## <a id="cards-in"></a>What agents hand over

Hooks say what an agent does. The `boop-cards` tools let it say what that means. They come with
the hooks when you connect an agent. Every call only reports, and returns at once.

<details>
<summary>The four tools</summary>

| Tool | Carries | Where it goes |
| --- | --- | --- |
| `status` | What it does now, in 24 characters. The step, and its guess of the minutes left | The live plan picture, if the agent keeps a to-do list, and the agent's line on the Mac |
| `result` | How it went: a headline, a detail, a link | A card for 15 seconds after the finish |
| `show` | One of the six scenes, a small drawing, or a picture | The whole stage for 15 seconds after the finish |
| `note` | One lasting fact about you | The next dream |

A `result` may also carry a short recap for the writer, two lines that Boop might say, how you
seemed, and something to remember. Boop decides what to use.

</details>

<details>
<summary>The six scenes, and the pictures Boop makes itself</summary>

| Scene | For | Example |
| --- | --- | --- |
| Stuck | Only you can clear it | "The site signed me out" |
| Your pick | A choice | "Two ways to fix the menu": quick, or tidy |
| One gap | Done, but for one thing | "Phone view not checked" |
| It moved | A number changed | "The cloud bill is halved", $42 to $18 |
| Ready | Something to open | "Your sales page is ready" |
| Found it | The cause | "One old photo slows it" |

| Boop's own picture | When | Goes after |
| --- | --- | --- |
| The plan | The agent keeps a to-do list | 2 minutes with no change |
| The changes | 10 lines or 2 files changed | 30 seconds with no change |
| The helpers | Two or more are out | They are back |

</details>

## <a id="hand-in"></a>Your hand and voice

The board feels taps, strokes, a resting finger, a lift, a shake, a tilt, a thump on the desk and
being turned over. It has one button. The microphone is your Mac's, and it is on only while you
hold the button or use Talk. All gestures, and what Boop understands when you speak, are in [How
Boop behaves](behaviour.md#you).

## <a id="rhythm"></a>Your rhythm at the Mac

These move Boop's body as they happen. All are on from the start and need no permission.

<details>
<summary>All nine</summary>

| You | How it is read | Boop |
| --- | --- | --- |
| Type | The time since your last key | Types along |
| Type fast | Keys in most of the last 2 seconds | Types faster |
| Scroll | The time and the direction | Looks that way |
| Read | Still hands, for up to 20 seconds | Reads along |
| Move the pointer | Its position, once you have shown Boop where it sits | Follows it with its eyes |
| Sit where you sit | The same setting | Turns to the Mac when something needs you |
| Play music | Any app's sound for 45 seconds. macOS 14.2 or later | Jams, and stays awake |
| Dictate | Another app records, with no camera on. macOS 14.2 or later | Leans in, a hand at its ear |
| Take a call | A camera is on for 5 seconds | Still and silent |

A call with no camera looks like dictation to Boop. It is silent in both.

</details>

<details>
<summary>Coming and going</summary>

| Event | When | Boop |
| --- | --- | --- |
| Lock | The screen locks | A small wave. At night, good night |
| Unlock | Within 10 minutes | A small greeting |
| Away | 10 minutes locked or asleep, or 30 minutes untouched | Nothing, and it sleeps |
| Back | Your first key or move after that | A hello. The longer you were gone, the bigger |

</details>

## <a id="day-in"></a>Your day

Seven small **sources** watch one thing each, such as the weather. What a source reports is a
**signal**. When one is news, Boop looks in its character's file for a line that fits, and if
there is none it stays quiet. So that file,
[`everyday.md`](../characters/boop/steering/sign-lines/everyday.md), decides what Boop cares about.

![A source reports a bare fact. It becomes a signal with labels. Rules ask if it is news. If the character has a line for it, Boop remarks on it.](media/diagrams/noticing.svg)

<details>
<summary>All 22 signals, from 7 sources</summary>

| Source | Signal | Means | Reads |
| --- | --- | --- | --- |
| **Along** | `on_call` | A call, start and end | Whether a camera is on |
| | `music` | Sound plays, start and end | Whether an app plays sound |
| | `speaking` | You dictate, start and end | Whether another app records |
| **Front app** | `app` | A kind of app is in front | The front app's category, after 30 seconds |
| | `focus` | You keep at your work | The same. Short looks elsewhere are allowed |
| **Stretch** | `stretch` | From your first key to a real break | Idle time, lock and sleep |
| | `break` | A break after an hour or more | The same |
| **Badges** | `mail` | Messages arrived, and how many | The red numbers on the Dock icons of 18 mail and message apps, every 30 seconds |
| | `mail_alert` | Your new-mail alert was shown | |
| **Calendar** | `meeting` | A meeting, start and end | The times of today's events, in the calendars you picked |
| | `free` | Nothing left this afternoon | The same |
| | `calendar_alert` | A meeting or reminder alert was shown | |
| **Weather** | `rain` | Rain, start and end | [Open-Meteo](https://open-meteo.com), every 15 minutes, for your city |
| | `snow` | Snow, start and end | The same |
| | `hot` | 30 °C or more | The same |
| | `cold` | 0 °C or less | The same |
| **Limits** | `claude_low`, `codex_low` | 10% or less of its plan's limit is left | Codex's own logs, each minute it works. Claude Code itself, asked at most every 10 minutes while it works |
| | `claude_fast`, `codex_fast` | At this pace a weekly limit runs out well before it starts over, with half or less left | The same |
| | `claude_out`, `codex_out` | Nothing left, until it starts over | The same |

The kinds of app are code, terminal, writing, design, numbers, video, social, game, photos, music,
chat, meeting, mail, calendar and learning. A browser is always "other", so a feed or a film in a
browser is never noticed.

The calendar source reads the calendars you pick in **Settings → Mail and calendar**. The weather
needs a city, typed under **What Boop knows** or guessed when you join the world.

**An agent's limit.** Codex writes its count in its logs on this Mac. For Claude, Boop runs your
own Claude Code, which answers with its count. No turn is spent, and Boop never sees your sign-in.
Codex's is read from the start. Claude's is read once Claude Code is what Boop thinks with
(Lively), or once you switch it on. Each has its switch under **Settings → Agents**. A limit for
one model is not counted. The percents that count as low are the pack's, in
[`manners.md`](../characters/boop/steering/manners.md).

Something Boop did not see happen, such as rain that was already falling when it started, is
marked `unseen` and never remarked on.

</details>

<details>
<summary>Every situation Boop remarks on</summary>

| Situation | For example |
| --- | --- |
| 15 messages today | "busy day? so much mail!" |
| 3 in 10 minutes | "they're all writing at once" |
| No messages by the afternoon | "quiet inbox today. nice" |
| Back at a feed, a film or a game, the third time in an hour | "scrolling again, huh" |
| A film or a game after 22:00 | "one more game? it's late" |
| An hour of focus | "deep in the code today" |
| An hour at the Mac with no break | "an hour straight. break with me?" |
| Two hours | "still going? i'm worried" |
| A meeting of an hour or more is over | "long meeting. you made it" |
| The fourth meeting today | "4 meetings today. wow" |
| A free afternoon | "free afternoon. nice" |
| Rain starts, rain stops | "hear that? rain", "it cleared up out there" |
| Snow starts | "snow! look outside" |
| An agent is low on its limit, or going through it fast | "claude has 8% left. easy now", "codex runs out Saturday at this pace" |
| An agent's limit starts over after it ran out | "claude's back! where were we?" |
| It turns hot, or cold | "hot one today", "it's freezing out. brr" |
| The first time today in a kind of app (small talk) | "ooh, hacker mode", "movie? i'm in" |

**The limits.** Six a day, and three bits of small talk. Twenty minutes apart. Each line once a
day. How long you have been at it, an hour or two, is said once a day, in a line that then rests
five days, and no other remark waits for it. None on a call, while you speak, on a hush, face
down, away, or while an agent needs you. Most remarks wait for a quiet check-in. It comes every 15
to 30 minutes while you are at the Mac. Rain, snow and a limit are looked at sooner. In Lively the
writer makes up the line, the character's own shows when it has none, and Boop's sense of when to
talk sets the pace.

</details>

## <a id="alerts-in"></a>Your alerts

Boop can tell you of your own meetings, reminders and mail. Setup has them
all on and macOS asks you about each. You can change them in **Settings → Mail and calendar**.

On the board an alert is one small Moment: a hop, a sign ("meeting in 5 min. ready?") and a
caption ("a meeting in 5 min"). In Standard it is only shown. In Lively the writer may say a line,
from the same bare facts. A meeting's title, a sender or a subject never reaches the board.

<details>
<summary>The six alerts</summary>

| Alert | When | Reads |
| --- | --- | --- |
| Meeting soon | At its own alarm, or 5 minutes before | Calendar |
| Reminder due | When a timed reminder is due | Reminders |
| Invitation | One waits for your answer | Calendar |
| Cancelled | An event that Boop knew is cancelled | Calendar |
| Morning summary | Once, between 5:00 and noon | Calendar and Reminders |
| New mail | Unread mail in the Inbox, checked every 30 seconds | Apple Mail |

Boop only reads. A request from an agent, a call, your own voice or Boop lying face down holds an
alert back until it is over, if it is still news by then.

With no board, an alert is a small card under Boop's icon in the menu bar, with the title and time
and no sound. A click opens what it is about, and an invitation, a cancellation and the morning
summary show there too.

In debug builds Boop can also live in a window on the Mac. There an alert is a card with the title
and time, a ding and a short recorded line. The title is on these cards and nowhere else.

A separate **Windows trial** shows the same six from Outlook
([simulator/windows](../simulator/windows/README.md)). It is not yet checked on a live account.

</details>

## <a id="integrations"></a>Everything it connects to

<details>
<summary>Apps and services</summary>

| Works with | What for | At first |
| --- | --- | --- |
| Claude Code, Codex | Watching them | On after setup |
| Claude Code, Codex | Writing the memory at night | On, if you have one |
| Claude Code, Codex | Writing Boop's words (Lively) | On after setup, if you have one |
| iTerm2, Terminal, tmux | Opening the right tab | When you click |
| Dock badges | Counting messages | On |
| Open-Meteo | The weather | On once Boop has a city: joining the world gives it a guess |
| The world | Other people's Boops | Starts with "Let's go!", at the end of setup |
| ElevenLabs | A made voice, in Lively | Off until you add a key |
| Calendar, Reminders, Apple Mail | Alerts | On after setup, once macOS has asked you |
| Outlook | Alerts on Windows | A trial, on its own |

</details>

<details>
<summary>Every permission macOS may ask about</summary>

| Permission | Asked when | Without it |
| --- | --- | --- |
| Bluetooth | You press Connect for the board | Only USB works for the board |
| Microphone, Speech Recognition | In setup, or when you first talk to Boop | It can't hear you, but you can type to it |
| Automation: Terminal, iTerm2 | You first open a thread there | The app opens, but not the tab |
| Accessibility | You turn on Codex approvals | Boop can't see those approvals |
| Calendars, Reminders, Automation: Mail | In setup, or when you turn them on | No alerts from them |

Boop never asks for notifications, your location, screen recording, input monitoring or the
camera. It checks only *whether* a camera is on.

</details>
