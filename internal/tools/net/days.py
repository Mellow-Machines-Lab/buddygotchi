"""Made-up days for Boop, and the moments in them it decides something at.

A day is a list of things that happen (`Feelings.Happening`), each with its
minute. The mood follows the pack's own mood map, read from the Swift. A scene
is one moment of a day: all the net may know there, and what it may pick.
No words, names or real people are in one.

    days.py --days 400 --seed 1 --out scenes.jsonl
    days.py --real FOLDER_OF_TIMELINES --out real.jsonl
"""
import copy, json, random, re
from pathlib import Path
import tables as T

TEMPERAMENTS = ["none", "cheeky", "gentle", "grumpy", "provocative"]
GROUPS = [("ordinary", 40), ("hard", 25), ("still", 15), ("rare", 10), ("pair", 10)]
BRIGHT = {"happy", "excited", "amused", "mischievous", "smug", "affectionate", "pleased", "proud"}
NEW_WHIMS = ["spin", "sway", "glow", "ceiling", "weigh", "giggle", "settle", "search"]
ALL_WHIMS = [w for w in T.WHIMS if w != "none"] + NEW_WHIMS

# What a happening is to the mood map, and the slot its face comes from.
CUES = dict(shortDone=["turnDone"], longDone=["turnDone", "longDone"], veryLongDone=["turnDone", "longDone", "veryLongDone"],
            checkFixed=["checkFixed"], checkFailed=["checkFailed"], checkFailedAgain=["checkFailed", "checkFailedAgain"],
            turnFailed=["turnFailed"], veryLongFailed=["veryLongFailed"], gaveUp=["gaveUp"], frustrated=["frustrated"], thanks=["thanks"],
            kindWords=["kindWords"], sorry=["sorry"], rudeWords=["rudeWords"], sadNews=["sadNews"], stroke=["stroke"],
            twoPokes=["twoPokes"], threePokes=["twoPokes", "threePokes"], back=["back"], backDays=["back"], longWorking=["longWorking"])
SLOTS = dict(shortDone=["doneShort", "doneVeryShort"], longDone=["doneLong"], veryLongDone=["doneVeryLong"], checkFixed=["checkFixed"],
             checkFailed=["checkFailed"], checkFailedAgain=["checkFailing"], turnFailed=["failed"], veryLongFailed=["failedVeryLong"],
             gaveUp=["gaveUp"], frustrated=["promptFrustrated"], thanks=["promptPolite"], kindWords=["wordsKind", "wordsThanks"],
             sorry=["wordsSorry"], rudeWords=["wordsRude"], sadNews=["wordsSad"], hush=["wordsHush"], stroke=["stroke", "hold"], poke=["poke"],
             twoPokes=["pokes"], threePokes=["pokesMany"], shake=["shake"], back=["back"], backDays=["backDays"])
WINS = {"doneVeryShort", "doneShort", "doneLong", "doneVeryLong", "checkFixed", "echo"}
YOURS = {"poke", "pokes", "pokesMany", "stroke", "hold", "shake", "pickup", "otherTouch", "words", "wordsKind", "wordsRude", "wordsSad",
         "wordsSorry", "wordsThanks", "wordsHello", "wordsBye", "wordsQuestion", "wordsHush"}
# `Actions.offered`, by the pack's pose for the slot.
POSE = dict(doneLong="palm", doneVeryLong="palm", checkFixed="palm", failed="back", failedVeryLong="back", gaveUp="back",
            checkFailing="back", back="lean", backDays="lean", backMissingYou="lean", idle="lean")
POSES = ["Palm", "Lean", "Back", "Nose", "Up"]


def offered(pose, mood):
    bright = mood in ("happy", "proud")
    if pose == "palm":
        return ["pet", "high five", "grumpy"] if mood == "cross" else ["pet", "high five"] if mood in ("sad", "lonely") \
            else ["high five", "nose", "pet"] if bright else ["high five", "pet", "nose"]
    if mood == "cross":
        return ["grumpy", "pet"]
    if pose == "back":
        return ["back turned", "pet"]
    return ["pet", "pick me up"] if mood == "sad" else ["pick me up", "pet"] if mood == "lonely" \
        else ["nose", "pet", "pick me up"] if bright else ["pet", "nose", "pick me up"]


def resting(mood, level):
    return dict(cross=["annoyed", "grumpy", "angry"], sad=["sad", "sad", "wounded"], lonely=["lonely", "lonely", "forlorn"]).get(
        mood, [None] * 3)[level - 1]


def colour(faces, mood, level, slot):
    """`RulesDecision.colour`: what a low mood leaves of a slot's faces."""
    kind = "win" if slot in WINS else "yours" if slot in YOURS else "other"
    tint = dict(cross=dict(win=({"proud", "smug"}, "pleased", {"curious", "sad", "wounded"}), yours=(set(), None, {"curious"}),
                           other=(set(), None, {"curious", "sad", "wounded"})),
                sad=dict(win=({"proud"}, "pleased", {"annoyed", "grumpy", "angry"}), yours=(set(), None, set()),
                         other=(set(), None, {"annoyed", "grumpy", "angry"})),
                lonely=dict(win=({"proud"}, "pleased", set()), yours=(set(), "affectionate", set()), other=(set(), None, set()))).get(mood)
    if not tint:
        return list(dict.fromkeys(faces))
    keeps, bright, never = tint[kind]
    own, scale = resting(mood, level), ["annoyed", "grumpy", "angry"]
    out = []
    for f in faces:
        milder = f in scale and own in scale and scale.index(f) < scale.index(own)
        out.append(own if f in never or milder else (bright or own) if f in BRIGHT and f not in keeps else f)
    return list(dict.fromkeys(out))


class Day:
    """One day as it goes: the clock, the mood, and what happened."""

    def __init__(self, rng, temperament="none", closeness=60.0, start=None):
        self.r, self.temperament, self.closeness = rng, temperament, closeness
        self.t = float(start if start is not None else rng.choice([8, 9, 9, 10, 11, 13, 19]) * 60 + rng.randrange(60))
        self.here = self.t
        self.mood, self.level, self.since = "calm", 1, self.t
        self.was = "calm"  # the mood the last thing found it in
        self.tokens, self.touched, self.last_touch_before = [], None, rng.choice([600, 900, 1500, 2900])
        self.busy = False
        self.away_for = None  # minutes, as you come back
        self.failed = self.asked = 0
        self.asked_at = self.offered_at = None
        self.missed, self.answered = dict.fromkeys(POSES, 0), dict.fromkeys(POSES, 0)
        self.work_since = None
        self.said = self.alerts = 0
        self.said_at = None
        self.scenes, self.pokes, self.failing = [], 0, 0

    def fade(self):
        if self.mood == "lonely" and self.closeness >= 40:
            self.set("calm")
        while self.mood in T.FADES:
            minutes, to = T.FADES[self.mood]
            if self.mood == "focused" and self.busy:
                self.since = self.t
            if self.t - self.since < minutes:
                return
            self.since += minutes
            if self.mood in T.LEVELLED and self.level > 1:
                self.level -= 1
            else:
                self.mood, self.level = to, 1

    def set(self, mood, level=1):
        self.mood, self.level, self.since = mood, max(1, min(3, level)), self.t

    def go(self, minutes):
        self.t += minutes
        self.fade()
        self.was = self.mood

    def feel(self, what, weight=1.0):
        """`what` happens now: the mood moves by the map, and it's remembered."""
        self.fade()
        cues = set(CUES.get(what, []))
        if self.closeness < 40 and what in ("back", "backDays", "idle"):
            cues.add("missesYou")
        before = (self.mood, self.level)
        self.was = self.mood
        self.failing = self.failing + 1 if what in ("checkFailed", "checkFailedAgain") else 0 if what == "checkFixed" else self.failing
        count = {"twoPokes": 1, "threePokes": 3, "checkFailed": 1, "checkFailedAgain": max(2, self.failing), "turnFailed": 1, "shake": 1}.get(what)
        for frm, cue, to, eases, upto in T.MOVES:
            if frm == self.mood and cue in cues and (not eases or self.level <= eases) and self.level <= upto:
                hurt = 2 if what in ("rudeWords", "gaveUp", "veryLongFailed") else 1
                self.set(to, (count or 1) if to == "cross" else hurt if to == "sad" else 1)
                break
        else:
            worth = [e for f, c, _, e, _ in T.MOVES if f == self.mood and c in cues and e]
            if worth and self.level > max(worth):
                self.set(self.mood, self.level - max(worth))
            elif self.mood == "cross" and count:
                self.set("cross", max(self.level + 1, count))
        if what != "idle":
            self.tokens.append([what, round(self.t, 3), weight])
        if what in ("stroke", "poke", "twoPokes", "threePokes", "shake", "kindWords", "sorry", "rudeWords", "sadNews", "hush"):
            self.touched = self.t
        if what in ("turnFailed", "veryLongFailed", "gaveUp"):
            self.failed += 1
        return before

    def scene(self, kind, slot=None, working=False, small=None, asked=False):
        """This moment as one to decide at."""
        ago = lambda at: None if at is None else round(self.t - at, 2)
        opts, low = {}, self.mood
        if kind == "event":
            table = T.FACES.get("backMissingYou" if slot == "back" and self.closeness < 40 else slot, []) + T.VARIATIONS.get(slot, [])
            faces = colour(table, self.mood, self.level, slot)
            if len(faces) > 1:
                opts["face"] = faces
        if (slot in POSE or asked) and not self.busy and self.asked < 10:
            asks = offered(POSE.get(slot, "lean"), self.mood)
            if self.mood == "sad" or (self.mood == "cross" and self.level > 1):
                asks = [a for a in asks if a in ("pet", "back turned", "grumpy")]
            opts["ask"] = asks + ["none"]
        if kind == "checkin" and not asked:
            opts["whim"] = ALL_WHIMS + ["none"]
        if kind == "small":
            opts["say"] = ["say", "keep"]
        if not opts:
            return
        self.scenes.append(dict(
            kind=kind, slot=slot, working=working, minute=int(self.t) % 1440, now=round(self.t, 3), mood=self.mood, level=self.level,
            was=self.was, away=self.away_for, temperament=self.temperament, tokens=[list(x) for x in self.tokens if self.t - x[1] <= 360][-64:],
            busy=self.busy, untouched=round(self.t - max(self.touched or 0, self.here), 2),
            since_touched=round(self.t - self.touched, 2) if self.touched else round(self.last_touch_before + self.t - self.here, 2),
            here=round(self.t - self.here, 2), closeness=self.closeness, asked_today=self.asked, asked_ago=ago(self.asked_at),
            offered_ago=ago(self.offered_at), missed=dict(self.missed), answered=dict(self.answered),
            work=ago(self.work_since), small=small, options=opts))

    def event(self, what, weight=1.0, scene=1.0):
        self.feel(what, weight)
        slots = SLOTS.get(what)
        if slots and self.r.random() < scene:
            self.scene("event", self.r.choice(slots))

    # What days are made of.

    def turn(self, outcome=None, checks=True):
        r = self.r
        self.work_since = self.t if self.work_since is None else self.work_since
        p = r.random()
        if p < 0.05:
            self.event("frustrated")
        elif p < 0.10:
            self.event("thanks")
        self.busy = True
        length = r.choices(["short", "long", "veryLong"], [45, 40, 15])[0]
        minutes = dict(short=r.uniform(0.3, 1.8), long=r.uniform(2.2, 9), veryLong=r.uniform(10.5, 35))[length]
        end = self.t + minutes
        nxt = self.t + r.uniform(4, 6)
        broken = False
        while nxt < end:
            self.go(nxt - self.t)
            self.feel("longWorking")
            if r.random() < 0.35:
                self.scene("checkin", working=True)
            nxt += r.uniform(4, 6)
        if checks and length != "short" and r.random() < 0.4:
            n = r.choices([0, 1, 2, 3], [45, 30, 15, 10])[0]
            for i in range(n):
                self.event("checkFailedAgain" if i else "checkFailed")
                self.go(r.uniform(0.4, 2))
                broken = True
            if broken and r.random() < 0.7:
                self.event("checkFixed")
                self.go(r.uniform(0.2, 1))
        self.go(max(0.1, end - self.t))
        self.busy = r.random() < 0.25  # another agent still works
        o = outcome or r.choices(["done", "failed", "gaveUp"], [88, 9, 3])[0]
        if o == "done":
            self.event(length + "Done")
        elif o == "gaveUp":
            self.event("gaveUp")
        else:
            self.event("veryLongFailed" if length == "veryLong" else "turnFailed")
        self.busy = False
        self.asks_after()

    def asks_after(self):
        """Now and then an ask came of it, and you answered or not."""
        if self.r.random() < 0.08 and self.asked < 4:
            pose = self.r.choice(POSES)
            self.asked += 1
            self.asked_at = self.offered_at = self.t
            self.go(0.3)
            if self.r.random() < 0.5:
                self.answered[pose] = min(3, self.answered[pose] + 1)
                self.missed[pose] = 0
                self.feel("answered")
                self.touched = self.t
            else:
                self.missed[pose] = min(3, self.missed[pose] + 1)
                self.feel("missed")

    def pokes_(self, n):
        for i in range(n):
            self.event("poke" if i == 0 else "twoPokes" if i < 3 else "threePokes", scene=0.5)
            self.go(self.r.uniform(0.02, 0.1))

    def touch(self):
        r = self.r
        w = r.choices(["stroke", "poke", "shake", "kindWords", "pickup"], [40, 35, 6, 14, 5])[0]
        if w == "poke":
            self.pokes_(r.choices([1, 2, 3, 5], [60, 20, 10, 10])[0])
        elif w == "pickup":
            self.scene("event", "pickup")
        else:
            self.event(w)

    def away(self, days=False):
        self.work_since = None
        left = self.t
        self.go(self.r.uniform(20, 170) if not days else 0)
        self.here = self.t
        self.away_for = 2880 if days else round(self.t - left, 1)
        self.event("backDays" if days else "back")
        self.away_for = None
        if self.r.random() < 0.3:
            self.go(0.5)
            self.scene("event", "wordsHello")

    def signal(self):
        r = self.r
        what, name = r.choices([("arrival", "mail arrived"), ("arrival", "a file finished downloading"), ("distraction", "you opened a game or a video"),
                                ("workStarted", "you opened your editor"), ("longEnded", "a long meeting ended"),
                                ("wentWell", "the rain stopped"), ("wentBadly", "the battery is low")], [30, 8, 14, 16, 12, 10, 10])[0]
        self.feel(what, r.choice([0.5, 0.5, 1.0, 1.5]))
        same = r.choices([1, 2, 5, 9], [50, 25, 15, 10])[0]
        if r.random() < 0.5:
            self.scene("small", small=dict(what=name, same=same, said=self.said, said_ago=None if self.said_at is None else round(self.t - self.said_at, 1),
                                           alerts=self.alerts))
            if r.random() < 0.4:
                self.said, self.said_at = min(3, self.said + 1), self.t
        self.alerts = min(8, self.alerts + (r.random() < 0.3))

    def quiet(self, minutes=None):
        """Nothing happens for a while, but check-ins."""
        end = self.t + (minutes or self.r.uniform(15, 90))
        while self.t < end:
            self.go(self.r.uniform(15, 30))
            before = self.mood
            self.feel("idle")
            self.scene("checkin", slot="idle", asked=self.r.random() < 0.3)


def ordinary(d):
    for _ in range(d.r.randrange(8, 16)):
        k = d.r.choices(["turn", "quiet", "touch", "away", "signal"], [55, 14, 12, 7, 12])[0]
        dict(turn=d.turn, quiet=d.quiet, touch=d.touch, away=d.away, signal=d.signal)[k]()
        d.go(d.r.expovariate(1 / 6))
        d.fade()


def hard(d):
    """Stories where the order matters."""
    r = d.r
    for _ in range(r.randrange(0, 3)):
        d.turn()
        d.go(r.uniform(1, 10))
    for _ in range(2):
        story = r.choice(["struggle", "fight", "makeup", "news", "streak", "missed", "comeback"])
        if story == "struggle":
            d.busy = True
            for i in range(r.randrange(2, 6)):
                d.event("checkFailedAgain" if i else "checkFailed", scene=0.5)
                d.go(r.uniform(0.5, 4))
            if r.random() < 0.3:
                d.event("frustrated")
            end = r.choice(["checkFixed", "checkFixed", "gaveUp", "turnFailed", "veryLongFailed"])
            d.busy = False
            d.event(end)
            if end == "checkFixed":
                d.go(r.uniform(0.3, 4))
                d.event(r.choice(["longDone", "veryLongDone"]))
        elif story == "fight":
            d.pokes_(r.randrange(4, 8))
            d.go(r.uniform(0.2, 3))
            d.event(r.choice(["shake", "longDone", "poke", "turnFailed", "stroke"]))
        elif story == "makeup":
            d.event(r.choice(["rudeWords", "threePokes", "turnFailed"]))
            for _ in range(r.randrange(1, 4)):
                d.go(r.uniform(0.2, 2))
                d.event(r.choice(["sorry", "stroke", "kindWords", "stroke", "thanks"]))
        elif story == "news":
            d.event(r.choice(["sadNews", "rudeWords"]))
            d.go(r.uniform(1, 15))
            d.event(r.choice(["longDone", "shortDone", "stroke", "kindWords"]))
        elif story == "streak":
            for _ in range(r.randrange(3, 6)):
                d.event(r.choice(["shortDone", "longDone"]), scene=0.4)
                d.go(r.uniform(1, 5))
            d.event(r.choice(["veryLongFailed", "veryLongDone", "turnFailed", "poke"]))
        elif story == "missed":
            pose = r.choice(POSES)
            for _ in range(r.randrange(2, 4)):
                d.asked += 1
                d.missed[pose] = min(3, d.missed[pose] + 1)
                d.asked_at = d.offered_at = d.t
                d.feel("missed")
                d.go(r.uniform(25, 60))
            d.event(r.choice(["longDone", "back", "veryLongDone"]))
        else:
            for _ in range(r.randrange(1, 4)):
                d.event("turnFailed", scene=0.4)
                d.go(r.uniform(1, 6))
            d.away()
            d.go(r.uniform(1, 10))
            d.event(r.choice(["longDone", "veryLongDone", "stroke"]))
        d.go(r.uniform(3, 25))
        d.scene("checkin", slot="idle", asked=r.random() < 0.4)
        d.go(r.uniform(1, 20))


def still(d):
    """Long quiet, or long work: mostly a time for nothing."""
    for _ in range(3):
        if d.r.random() < 0.5:
            d.quiet(d.r.uniform(60, 200))
        else:
            d.busy = True
            d.work_since = d.work_since or d.t
            for _ in range(d.r.randrange(3, 9)):
                d.go(d.r.uniform(4, 6))
                d.feel("longWorking")
                if d.r.random() < 0.4:
                    d.scene("checkin", working=True)
            d.event(d.r.choice(["longDone", "shortDone", "veryLongDone"]))
            d.busy = False
        if d.r.random() < 0.4:
            d.signal()


def rare(d):
    if d.r.random() < 0.4:
        d.away(days=True)
    for _ in range(5):
        w = d.r.choice(["shake", "hush", "rudeWords", "sadNews", "sorry", "gaveUp", "veryLongFailed", "kindWords", "backDays", "wake", "words"])
        if w == "words":
            d.scene("event", d.r.choice(["wordsBye", "wordsHello", "promptPlayful", "quick", "pickup"]))
        elif w == "wake":
            d.quiet(40)
        else:
            d.event(w)
        d.go(d.r.uniform(1, 40))
        if d.r.random() < 0.5:
            d.scene("checkin", slot="idle", asked=d.r.random() < 0.4)


def day(rng, group):
    t = rng.choices(TEMPERAMENTS, [52, 12, 12, 12, 12])[0]
    c = rng.choices([10.0, 28.0, 45.0, 60.0, 90.0], [10 if group != "rare" else 25, 8, 25, 35, 22])[0]
    d = Day(rng, t, c)
    {"ordinary": ordinary, "hard": hard, "still": still, "rare": rare, "pair": hard}[group](d)
    return d.scenes


def twin(rng, s):
    """`s` with one fact changed, or None where none can be."""
    s = copy.deepcopy(s)
    s.pop("id", None)
    how = rng.choice(["temperament", "late", "missed", "untouched", "drop", "swap", "older"])
    if how == "temperament":
        s["temperament"] = rng.choice([t for t in TEMPERAMENTS if t != s["temperament"]])
    elif how == "late":
        s["minute"] = 23 * 60 + 20 if s["minute"] < 20 * 60 else 14 * 60
    elif how == "missed" and "ask" in s["options"]:
        s["missed"] = dict.fromkeys(POSES, 0 if any(s["missed"].values()) else 3)
    elif how == "untouched":
        s["untouched"] = 4.0 if s["untouched"] > 90 else 240.0
        s["here"] = max(s["here"], s["untouched"])
    elif len(s["tokens"]) > 2 and how in ("drop", "swap", "older"):
        i = rng.randrange(max(0, len(s["tokens"]) - 5), len(s["tokens"]) - 1)
        if how == "drop":
            del s["tokens"][i]
        elif how == "swap":
            s["tokens"][i][0] = rng.choice(["checkFailed", "longDone", "stroke", "threePokes", "turnFailed", "kindWords"])
        else:
            for x in s["tokens"][:i + 1]:
                x[1] = round(x[1] - 90, 3)
    else:
        return None
    s["twin"] = how
    return s


def made(days, seed, most=9):
    rng, out = random.Random(seed), []
    for n in range(days):
        group = rng.choices([g for g, _ in GROUPS], [w for _, w in GROUPS])[0]
        scenes = day(rng, group)
        rng.shuffle(scenes)
        keep = scenes[:most if group != "pair" else 4]
        if group == "pair":
            keep = [x for s in keep for x in (s, twin(rng, s)) if x]
        for i, s in enumerate(keep):
            s.update(id=f"d{seed}-{n}-{i}", day=f"d{seed}-{n}", group=group)
        out += keep
    return out


def small_talk(seed, count):
    """Only the small talk of ordinary days, which other days have little of."""
    rng, out, n = random.Random(seed), [], 0
    while len(out) < count:
        for i, s in enumerate([s for s in day(rng, "ordinary") if s["kind"] == "small"][:3]):
            s.update(id=f"d{seed}-{n}-{i}", day=f"d{seed}-{n}", group="small")
            out.append(s)
        n += 1
    return out


def real(folder, seed=5, most=40):
    """Scenes of logged days, from `boopdev feel --timeline`: kinds and minutes only."""
    out = []
    for f in sorted(Path(folder).glob("*.txt")):
        d, base, last = Day(random.Random(seed), start=0), 0, None
        for line in f.read_text().splitlines():
            m = re.match(r"\s+(\d\d):(\d\d)\s+(\S+)\s+map:", line)
            if not m:
                continue
            at = int(m[1]) * 60 + int(m[2])
            if last is not None and at + base < last - 300:
                base += 1440
            at += base
            if last is None:
                d.t = d.here = d.since = float(at)
            elif at - last > 25:
                d.go((at - last) * 0.6)
                d.scene("checkin", slot="idle", asked=d.r.random() < 0.3)
            d.go(max(0.02, at - d.t))
            last = at
            for what in m[3].split("+"):
                if what in T.HAPPENINGS:
                    d.event(what)
                elif what == "heartbeat" and d.r.random() < 0.4:
                    d.scene("checkin", working=True)
        scenes = d.scenes
        d.r.shuffle(scenes)
        for i, s in enumerate(scenes[:most]):
            s.update(id=f"real-{f.stem}-{i}", day=f"real-{f.stem}", group="real")
        out += scenes[:most]
    return out
