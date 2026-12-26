"""A strong model scores every choice Boop has at a scene.

What it judges by is the pack's own words: the soul, the mood files, and what
the owner has decided (`DECIDED`). Change those, judge again, and the net
learns the change. A scene goes out as kinds of things and minutes: no words
of anyone's, no names.

    judge.py scenes.jsonl labels.jsonl --model opus --jobs 8
"""
import argparse, json, re, subprocess, tempfile, time
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path
import tables as T

STEER = T.ROOT / "characters/boop/steering"
FEELS = ["happy", "proud", "focused", "cross", "sad", "lonely", "company", "playful", "tired", "tense"]

SAYS = dict(
    shortDone="an agent's short turn finished well", longDone="an agent's long turn (2 to 10 min) finished well",
    veryLongDone="an agent's very long turn (over 10 min) finished well", checkFixed="tests or a build passed after failing",
    longWorking="an agent was still working on a long turn", checkFailed="tests or a build failed", checkFailedAgain="tests or a build failed again",
    turnFailed="an agent's turn failed", veryLongFailed="an agent's very long turn failed", gaveUp="an agent gave up, stuck",
    frustrated="you sounded frustrated in a prompt to an agent", thanks="you thanked an agent", kindWords="you said something kind to Boop",
    praise="you praised the work to Boop (\"great work today\")", sorry="you said sorry to Boop", rudeWords="you said something rude to Boop", sadNews="you told Boop sad news, or that you feel bad",
    hush="you told Boop to hush", stroke="you stroked Boop", poke="you poked Boop once", twoPokes="you poked Boop again, 2 or 3 in a row",
    threePokes="you kept poking Boop, 4 or more in a row", shake="you shook Boop", back="you came back to the Mac after a break",
    backDays="you came back after days away", answered="you answered Boop's ask with a touch", missed="Boop asked for a touch and you let it go by",
    arrival="something small arrived (mail, a download)", wentWell="something small in your day went well", wentBadly="something small in your day went badly",
    distraction="you turned to a distraction (a game, a video)", workStarted="you sat down to your own work", longEnded="a long thing of yours ended (a meeting)")

SLOT = dict(pickup="you picked Boop up off the desk", hold="you rested a finger on Boop", wordsHello="you said hello to Boop", wordsBye="you said goodbye to Boop",
            promptPlayful="you sounded playful in a prompt to an agent", quick="you answered an agent's request very quickly", wordsThanks="you thanked Boop",
            doneVeryShort="an agent's very short turn finished well: back-and-forth")

ASKS = {"high five": "holds a palm to the glass for your tap, to share a win", "pet": "leans its cheek on the glass for a stroke: wants closeness or comfort",
        "nose": "presses its nose to the glass for a tap, then giggles: playful", "pick me up": "both arms up to be lifted: it missed you. The biggest ask",
        "back turned": "turns its back, sulking, and peeks: one stroke brings it round", "grumpy": "turns its back, crosser: takes two strokes",
        "none": "asks nothing: its face alone reacts"}
WHIMS = dict(hop="a little victory hop", hopeful="looks up at you, hoping", peek="peeks over at you, curious", chin="a fist under its chin, thinking the work over",
             twiddle="twiddles its thumbs, fidgety", drum="drums its fingers, put out", sink="sighs and slumps", yawn="a big yawn", stretch="a stretch at the desk",
             look="looks round the room, curious", rock="a slow rock from side to side, passing the time", melt="lets go and melts into a puddle",
             spin="twirls on the spot with a wide grin", sway="sways side to side into a small smile, content", glow="tilts its face up and beams quietly at you, fond",
             ceiling="stretches up and daydreams along the ceiling", weigh="palms up like scales, weighing something, unsure", giggle="giggles to itself",
             settle="eyes shut, a long breath out, settling down", search="looks around for someone, finds nobody, sinks a little", none="does nothing: it just sits and breathes")

HOW = """You score what Boop, a small desk pet, should do at given moments. The person is "you" in the events. An agent is an AI coding agent the person runs.
Judge as someone who knows this character well and has lived with it: what would make a person smile, and what would feel wrong, random or needy?
The order of events and the time gone by matter: weigh the last few minutes most, then the story of the last hour.

For each scene return:
- "feel": ten whole numbers 0 to 10, how strongly Boop feels each now, in this order: %s.
  "company" is wanting you near right now. "tense" is waiting to see how the work turns out. "tired" is a long day or a late hour.
  Say what it feels underneath, after everything that happened, faded by time: 0 to 2 nothing much, 3 to 5 some, 6 to 8 strong, 9 to 10 overwhelming.
  A plain moment has low numbers.
- one object for each question the scene lists ("face", "ask", "whim", "say"), scoring EVERY option listed 0 to 10:
  10 just right, 7 good, 5 fine but plain, 3 a bit off, 0 plainly wrong. Use the whole range. Score each on its own, not as a ranking:
  where several would be right, they all get the same high score. Variety is part of its charm.
- "how", only with "ask": how hard its best ask should be made: "show" (just the face, no ask), "offer" (the pose for a moment, no word), "ask" (really asks).

Answer with a JSON array only, one object per scene, each with its "id". No other text.""" % ", ".join(FEELS)


def _body(path):
    text = re.sub(r"<!--.*?-->", "", path.read_text(), flags=re.S)
    return re.sub(r"\A---.*?---\s*", "", text, flags=re.S).strip()


def brief():
    soul = _body(STEER / "souls/classic.md").split("\nVOICE")[0]
    parts = [HOW, "# WHO BOOP IS (the personality file)\n" + soul, "# ITS MOODS (the mood files)"]
    parts += [_body(STEER / f"moods/{m}.md") for m in ("calm", "happy", "proud", "focused", "cross", "sad", "lonely")]
    parts.append("# TEMPERAMENTS\nA scene may name one; it leans the same character. none: as above.\ncheeky: more playful still.")
    for name in ("gentle", "grumpy", "provocative"):
        text = _body(STEER / f"souls/{name}.md").split("\nVOICE")[0]
        parts.append(f"{name}: " + text[text.index("At heart"):])
    parts.append("# WHAT THE OWNER DECIDED (these win over the files above where they differ)\n" + _body(STEER / "feelings.md").split("\n\n", 2)[2])
    parts.append("# THE ASKS\n" + "\n".join(f"- {k}: {v}" for k, v in ASKS.items()))
    parts.append("# THE SMALL THINGS IT DOES ON ITS OWN (whims; the app allows at most one in 15 minutes)\n" + "\n".join(f"- {k}: {v}" for k, v in WHIMS.items()))
    return "\n\n".join(parts).replace("{name}", "Boop")


def _ago(m):
    return "just now" if m < 0.5 else f"{m:.0f} min ago" if m < 90 else f"{m / 60:.1f} h ago"


def render(s):
    """A scene as the judge reads it: only what the net can know."""
    lines, run = [], 0
    toks = s["tokens"]
    for i, (what, at, w) in enumerate(toks):
        if what == "longWorking" and i + 1 < len(toks) and toks[i + 1][0] == "longWorking":
            run += 1
            continue
        extra = f" ({run + 1} check-ins)" if what == "longWorking" and run else ""
        run = 0
        size = {0.5: ", a small one", 1.5: ", a big one"}.get(w, "")
        lines.append(f"  {_ago(s['now'] - at)}: {SAYS[what]}{extra}{size}")
    mood = s["mood"] + (f", level {s['level']} of 3" if s["mood"] in ("cross", "sad", "lonely") else "")
    was = s.get("was", s["mood"])
    if was != s["mood"] and was in LOW:
        mood += f" (just turned from {was}, by what happened now)"
    facts = [f"It is {s['minute'] // 60:02d}:{s['minute'] % 60:02d}. Mood on the screen: {mood}. Temperament: {s['temperament']}.",
             f"You have been at the Mac {s['here'] / 60:.1f} h. Your last touch or word to Boop: {_ago(s['since_touched'])}. Closeness over the weeks: {s['closeness']:.0f} of 100.",
             "An agent is working now." if s["busy"] else "No agent is working."]
    if s["work"] is not None:
        facts.append(f"You have been at your own work {s['work']:.0f} min.")
    if s["asked_today"]:
        hung = [f"{ {'Palm': 'high five', 'Lean': 'pet', 'Back': 'back turned', 'Nose': 'nose', 'Up': 'pick me up'}[p]} x{n}" for p, n in s["missed"].items() if n]
        facts.append(f"Asks today: {s['asked_today']}, the last {_ago(s['asked_ago'])}." + (f" Left hanging in a row: {', '.join(hung)}." if hung else ""))
    if "whim" in s["options"]:
        n = still(s)
        facts.append(f"Boop last moved {_ago(n)}." if n < 60 else "Boop has sat still for an hour or more.")
    if s.get("palms"):
        facts.append(f"High fives it held up today: {s['palms']}.")
    if s.get("away"):
        gone = "days" if s["away"] >= 1440 else f"{s['away']:.0f} min" if s["away"] < 90 else f"{s['away'] / 60:.1f} hours"
        facts.append(f"You were away from the Mac for {gone} and are back just now.")
    if s["kind"] == "event":
        now = f"NOW: {SLOT[s['slot']]}." if s["slot"] in SLOT else "NOW: the last event above just happened."
    elif s["kind"] == "small":
        x = s["small"]
        now = (f"NOW: Boop noticed {x['what']} (number {x['same']} like it today). say: it makes a short comment on it. keep: it keeps it to itself. "
               f"Such comments today: {x['said']}" + (f", the last {_ago(x['said_ago'])}." if x["said_ago"] is not None else "."))
    else:
        now = "NOW: nothing new; a check-in while the agent works." if s["working"] else "NOW: nothing new; a quiet check-in."
    qs = [f"  {q}: {', '.join(o)}" for q, o in s["options"].items()]
    return "\n".join([f"## {s['id']}", *facts, "What happened, oldest first:", *(lines or ["  nothing yet today"]), now, "Score:", *qs])


def still(s):
    import nets  # the net's own reading of it, so both see the same
    return nets.still(s)


LOW = ("cross", "sad", "lonely")


def valid(s, a):
    if not isinstance(a.get("feel"), list) or len(a["feel"]) != 10:
        return False
    good = lambda x: isinstance(x, (int, float)) and 0 <= x <= 10
    if not all(map(good, a["feel"])):
        return False
    for q, opts in s["options"].items():
        if not isinstance(a.get(q), dict) or not all(good(a[q].get(o)) for o in opts):
            return False
    return "ask" not in s["options"] or a.get("how") in ("show", "offer", "ask")


def ask(scenes, system, model, effort):
    cmd = ["claude", "-p", "--model", model, "--effort", effort, "--settings", '{"disableAllHooks":true}', "--setting-sources", "", "--strict-mcp-config",
           "--tools", "", "--no-session-persistence", "--system-prompt-file", system, "--output-format", "json"]
    text = "\n\n".join(render(s) for s in scenes)
    p = subprocess.run(cmd, input=text, capture_output=True, text=True, timeout=900, cwd=tempfile.gettempdir())
    reply = json.loads(p.stdout)
    if reply.get("is_error"):
        raise RuntimeError(str(reply.get("result"))[:200])
    out = reply["result"]
    got = {a.get("id"): a for a in json.loads(out[out.index("["):out.rindex("]") + 1])}
    return {s["id"]: got[s["id"]] for s in scenes if s["id"] in got and valid(s, got[s["id"]])}, reply["usage"], list(reply["modelUsage"])


if __name__ == "__main__":
    a = argparse.ArgumentParser()
    a.add_argument("scenes")
    a.add_argument("labels")
    a.add_argument("--model", default="opus")
    a.add_argument("--effort", default="low")
    a.add_argument("--jobs", type=int, default=6)
    a.add_argument("--batch", type=int, default=12)
    a.add_argument("--limit", type=int)
    a = a.parse_args()
    scenes = [json.loads(l) for l in open(a.scenes)][:a.limit]
    done = {json.loads(l)["id"] for l in open(a.labels)} if Path(a.labels).exists() else set()
    left = [s for s in scenes if s["id"] not in done]
    system = tempfile.NamedTemporaryFile("w", suffix=".md", delete=False)
    system.write(brief())
    system.close()
    # Neighbors of a day go to different calls, so no call sees a story whole.
    n = max(1, -(-len(left) // a.batch))
    batches = [b for b in (left[i::n] for i in range(n)) if b]
    began, kept, out_tokens = time.time(), 0, 0
    with ThreadPoolExecutor(a.jobs) as pool, open(a.labels, "a") as f:
        for job in as_completed([pool.submit(ask, b, system.name, a.model, a.effort) for b in batches]):
            try:
                got, usage, models = job.result()
            except Exception as e:
                print("missed a batch:", type(e).__name__, str(e)[:160], flush=True)
                continue
            for i, answer in got.items():
                answer["by"] = models[0] if models else a.model
                f.write(json.dumps(answer) + "\n")
            f.flush()
            kept, out_tokens = kept + len(got), out_tokens + usage["output_tokens"]
    print(f"{kept} of {len(left)} scored in {time.time() - began:.0f} s, {out_tokens} tokens out, {len(scenes) - len(done) - kept} left")
