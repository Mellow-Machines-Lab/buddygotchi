"""The nets that race: today's in the shape it ships, and trained ones.

Each takes a batch of scenes and gives the ten feelings and a score for every
choice. `choices` turns scores into what Boop would really do, by the same rule
as the app: close scores are rolled for, a weak ask only shows.
"""
import math
from collections import Counter
import torch
from torch import nn
import tables as T
import days as D

FEELS = T.FEELS
MOODS = ["calm", "happy", "proud", "focused", "cross", "sad", "lonely"]
SIX = ["happy", "proud", "focused", "cross", "sad", "lonely"]
FACES = sorted({f for v in list(T.FACES.values()) + list(T.VARIATIONS.values()) for f in v} | {"forlorn"})
ASKS = ["high five", "nose", "pet", "pick me up", "back turned", "grumpy", "none"]
WHIMS = D.ALL_WHIMS + ["none"]
SAYS = ["say", "keep"]
HEADS = dict(face=FACES, ask=ASKS, whim=WHIMS, say=SAYS)
AT = {h: i for i, h in enumerate(T.HAPPENINGS)}
FI = {f: i for i, f in enumerate(FEELS)}
MI = {m: i for i, m in enumerate(T.MOMENTS)}
STEPS = 64
STANDS = ["hourUntouched", "evening", "night", "longDay", "littleTime", "dayApart"]
TOSS = 0.25
ASKS_A_DAY = 10.0
PALMS_A_DAY = 2
NEVER = 12.0
MOST = 1.5


def still(s):
    """Minutes since Boop last did anything you could see: it answers what happens, and has whims."""
    seen = [s["now"] - at for what, at, _ in s["tokens"] if what != "longWorking"]
    return min([60, s["here"], *seen[-1:], *([s["moved"]] if s.get("moved") is not None else [])])


def moment(s):
    """`Feelings.moment`, from a scene."""
    x = {}
    slot = s["slot"]
    if s["mood"] in ("cross", "sad"):
        x["upset"] = dict(cross=[0, .8, 1], sad=[.8, .9, 1])[s["mood"]][s["level"] - 1]
    was = s.get("was", s["mood"])
    if was != s["mood"] and was in ("cross", "sad", "lonely"):
        x["was" + was.capitalize()] = 1
    if s["mood"] != "calm":
        x["shown" + s["mood"].capitalize()] = 1
    x["away"] = (s.get("away") or 0) / 180
    if slot in ("doneVeryShort", "doneShort", "doneLong", "checkFixed", "doneVeryLong"):
        x["win"] = 1
    if slot in ("failed", "checkFailed", "checkFailing", "failedVeryLong", "gaveUp"):
        x["fail"] = 1
    if slot in ("back", "backMissingYou", "backDays"):
        x["back"] = 1
    if slot in ("doneVeryLong", "failedVeryLong", "gaveUp", "backDays"):
        x["big"] = 1
    if s["kind"] == "checkin" and not s["working"]:
        x["quiet"] = 1
    last = s["tokens"][-1] if s["tokens"] else None
    if last and s["now"] - last[1] <= 5 and last[0] in ("arrival", "distraction"):
        x[last[0]] = 1
    if s["work"] is not None:
        x["atWork"] = 1
        x["long"] = float(s["work"] >= 60)
    x["busy"], x["working"] = float(s["busy"]), float(s["working"])
    x["late"] = float(s["minute"] >= 22 * 60 or s["minute"] < 5 * 60)
    x["asksToday"] = s["asked_today"] / ASKS_A_DAY
    event = s["kind"] == "event"
    x["palmsDone"] = float(s.get("palms", 0) >= PALMS_A_DAY)
    x["askedLately"] = float(event and s["asked_ago"] is not None and s["asked_ago"] < 60)
    x["offeredLately"] = float(event and s["offered_ago"] is not None and s["offered_ago"] < 20)
    for p in D.POSES:
        x["missed" + p] = s["missed"][p] / 3
        if "answered" + p in MI:
            x["answered" + p] = s["answered"][p] / 3
    if s["small"]:
        w = s["small"]
        x["saidToday"], x["common"], x["alertsToday"] = w["said"] / 3, (w["same"] - 1) / 10, w["alerts"] / 8
        if w["said_ago"] is not None:
            x["saidLately"] = 1 - w["said_ago"] / 60
    if "whim" in s["options"]:
        x["still"] = still(s) / 60
    v = torch.zeros(len(MI))
    for k, n in x.items():
        v[MI[k]] = min(1.0, max(0.0, n))
    return v


def standing(s):
    """`Feelings.standing`'s four inputs, each before its size."""
    m = s["minute"]
    evening, night = float(m >= 1200 or m < 300), float(m >= 1320 or m < 300)
    lonely = min(1.0, max(0.0, (40 - s["closeness"]) / 40 * 1.5))
    return torch.tensor([min(3.0, s["untouched"] / 60), evening, night, min(1.0, max(0.0, s["here"] / 60 - 4) / 4), lonely,
                         float(s["since_touched"] >= 1440)])


def batch(scenes, labels=None):
    n = len(scenes)
    kind = torch.full((n, STEPS), -1)
    at, weight = torch.zeros(n, STEPS), torch.zeros(n, STEPS)
    for i, s in enumerate(scenes):
        toks = s["tokens"][-STEPS:]
        for j, (what, when, w) in enumerate(toks, STEPS - len(toks)):
            kind[i, j], at[i, j], weight[i, j] = AT[what], s["now"] - when, w
    b = dict(kind=kind, ago=at, weight=weight, x=torch.stack([moment(s) for s in scenes]), stand=torch.stack([standing(s) for s in scenes]),
             mood=torch.tensor([MOODS.index(s["mood"]) for s in scenes]), level=torch.tensor([float(s["level"]) for s in scenes]),
             temperament=torch.tensor([D.TEMPERAMENTS.index(s["temperament"]) for s in scenes]),
             more=torch.tensor([[math.sin(s["minute"] / 1440 * 6.283), math.cos(s["minute"] / 1440 * 6.283), s["closeness"] / 100,
                                 min(3, s["since_touched"] / 1440) / 3, min(8, s["here"] / 60) / 8] for s in scenes]))
    # A rare moment counts for more, so a change of words shows there too.
    seen = Counter((s["kind"], s["slot"]) for s in scenes)
    rare = torch.tensor([seen[(s["kind"], s["slot"])] ** -0.5 for s in scenes])
    b["rare"] = rare / rare.mean()
    for q, names in HEADS.items():
        b[q + "_mask"] = torch.tensor([[o in s["options"].get(q, []) for o in names] for s in scenes])
    b["face_first"] = torch.tensor([[s["options"].get("face", [None])[0] == f for f in FACES] for s in scenes])
    if labels:
        ls = [labels[s["id"]] for s in scenes]
        b["feel"] = torch.tensor([l["feel"] for l in ls]).float() / 10
        b["how"] = torch.tensor([dict(show=0, offer=1, ask=2).get(l.get("how"), -1) for l in ls])
        for q, names in HEADS.items():
            b[q] = torch.tensor([[float(l[q].get(o, 0)) if q in s["options"] and o in s["options"][q] else 0.0 for o in names]
                                 for s, l in zip(scenes, ls)])
    return b


def take(b, i):
    return {k: v[i] for k, v in b.items()}


class Clamp(torch.autograd.Function):
    """0 to 1; the gradient still gets through where it would bring the value back."""

    @staticmethod
    def forward(ctx, v):
        ctx.save_for_backward(v)
        return v.clamp(0, 1)

    @staticmethod
    def backward(ctx, g):
        v, = ctx.saved_tensors
        stuck = ((v > 1) & (g < 0)) | ((v < 0) & (g > 0))
        return g.masked_fill(stuck, 0)


clamp = Clamp.apply


def _row(d, index):
    v = torch.zeros(len(index))
    for k, n in d.items():
        v[index[k]] = n
    return v


def anchored(s, b):
    """`FeelingsNet.anchored`: the shown mood's feeling leads."""
    shown = torch.stack([b["mood"] == MOODS.index(f) for f in SIX], 1)
    floor = 0.45 + 0.15 * b["level"][:, None]
    six = torch.where(shown, torch.maximum(s[:, :6], floor), s[:, :6])
    top = torch.where(shown.any(1), (six * shown).sum(1) - 0.1, torch.tensor(0.5))[:, None]
    six = torch.where(shown, six, torch.minimum(six, top))
    return torch.cat([six, s[:, 6:]], 1)


class Rows(nn.Module):
    """Tables all the way: every number is a named one, and no special case is left.

    A happening pushes the feelings, a push leaks to the feelings near it,
    and each feeling fades by its half-life. A temperament is a table too: what it
    adds to a push, and how much longer a feeling lasts. Each choice, a face, an ask,
    a whim or small talk, is one row: a bias, the feelings, the facts of now, and
    the temperament. A feeling has less room to rise the stronger it is.
    It starts from the numbers that ship.
    """
    QS = ("face", "ask", "whim", "say")

    def __init__(self):
        super().__init__()
        p, n = {}, T.NUMBERS
        styles, si = n["temperaments"], {s: i for i, s in enumerate(D.TEMPERAMENTS)}
        p["push"] = torch.stack([_row(n["pushes"].get(h, {}), FI) for h in T.HAPPENINGS])
        p["near"] = torch.stack([_row(n["near"].get(f, {}), FI) for f in FEELS])
        p["fade"] = torch.tensor([n["minutes"][f] for f in FEELS]).log()
        p["stand"] = torch.stack([_row(n["standing"].get(s, {}), FI) for s in STANDS])
        p["push_lean"] = torch.stack([torch.stack([_row(styles.get(s, {}).get("pushes", {}).get(h, {}), FI) for h in T.HAPPENINGS]) for s in si])
        p["fade_lean"] = torch.tensor([[styles.get(s, {}).get("lasts", {}).get(f, 1.0) for f in FEELS] for s in si]).log()
        for q, table, names in [("face", n["faces"], FACES), ("ask", n["asks"], ASKS), ("whim", n["whims"], WHIMS), ("say", n["notices"], SAYS)]:
            rows = [table.get(o, {}) for o in names]
            p[q + "_bias"] = torch.tensor([float(r.get("bias", 0)) for r in rows])
            for part, index in [("feel", FI), ("at", MI), ("lean", si)]:
                p[q + "_" + part] = torch.stack([_row(r.get(part, {}), index) for r in rows])
        p["face_first"] = torch.tensor(float(n["firstFace"]))
        # The bar to be offered is in the "none" row already.
        p["over"] = torch.tensor([0.0, n["askOver"]["bias"]])
        p["over_at"] = torch.stack([torch.zeros(len(MI)), _row(n["askOver"].get("at", {}), MI)])
        self.prior = p
        self.w = nn.ParameterDict({k: nn.Parameter(v.clone()) for k, v in p.items()})
        self.keep = None

    def feelings(self, b):
        w, n, t = self.w, len(b["kind"]), b["temperament"]
        s = torch.zeros(n, 10)
        half = (w["fade"] + w["fade_lean"][t]).exp()
        near = w["near"].clamp(min=0)
        push = w["push"][None] + w["push_lean"]
        push = push + push.clamp(min=0) @ near
        prev = torch.zeros(n)
        for j in range(STEPS):
            k = b["kind"][:, j]
            on = k >= 0
            if not on.any():
                continue
            s = s * torch.pow(0.5, (prev - b["ago"][:, j]).clamp(min=0)[:, None] * on[:, None] / half)
            s = torch.where(on[:, None], self.add(s, push[t, k.clamp(min=0)] * b["weight"][:, j:j + 1]), s)
            prev = torch.where(on, b["ago"][:, j], prev)
        s = s * torch.pow(0.5, prev.clamp(min=0)[:, None] / half)
        push = b["stand"] @ w["stand"]
        return self.add(s, push + push.clamp(min=0) @ near)

    def add(self, s, push):
        # Up through the room left, down through what is there.
        return torch.where(push > 0, s + (1 - s) * (1 - torch.exp(-push.clamp(min=0))), s * torch.exp(push.clamp(max=0)))

    def forward(self, b):
        w, alone = self.w, self.feelings(b)
        s = anchored(alone, b)
        lead = torch.cat([s[:, :6] * torch.stack([b["mood"] == MOODS.index(f) for f in SIX], 1), torch.zeros(len(s), 4)], 1)
        s = torch.maximum(s, lead @ w["near"].clamp(min=0))
        t = nn.functional.one_hot(b["temperament"], 5).float()
        t = t * (torch.arange(5) > 0)
        out = dict(feel=alone)
        for q in self.QS:
            v = w[q + "_bias"] + s @ w[q + "_feel"].T + b["x"] @ w[q + "_at"].T + t @ w[q + "_lean"].T
            out[q] = (v + b["face_first"] * w["face_first"] if q == "face" else v) / TOSS
        out["over"] = (w["over"] + b["x"] @ w["over_at"].T) / TOSS
        return out

    def drift(self):
        # What moves costs, so a small change of words is a small change of
        # numbers. What is new under a temperament costs more.
        return sum((self.w[k] - v).abs().sum() * (3 if k == "push_lean" else 1) for k, v in self.prior.items())

    @torch.no_grad()
    def prune(self, under=0.05):
        """Small numbers go, for good: `held` keeps them at nothing as training goes on."""
        self.keep = {k: (p.abs() >= under).float() for k, p in self.w.items() if k != "fade"}
        self.held()

    @torch.no_grad()
    def held(self):
        # What is never learned. No ask in the middle of work, and an upset
        # never plays: more than the rest of a row can add up to. And the
        # owner's rules: a couple of high fives a day, and lonely comes of
        # little time together or a whole day with no touch, nothing else.
        # Past this a push says no more, and it would drown the others.
        for k in ("push", "push_lean", "stand", "near"):
            self.w[k].clamp_(-MOST, MOST)
        self.w["push_lean"][0] = 0  # no temperament leans on nothing
        self.w["fade_lean"][0] = 0
        self.w["stand"][:STANDS.index("littleTime"), FI["lonely"]] = self.w["stand"][:STANDS.index("littleTime"), FI["lonely"]].clamp(-0.15, 0)
        self.w["stand"][STANDS.index("dayApart"), FI["lonely"]] = 1.2
        for ask in ("high five", "nose", "pick me up"):
            self.w["ask_at"][ASKS.index(ask), MI["upset"]] = -NEVER
        self.w["ask_at"][ASKS.index("none"), MI["busy"]] = NEVER
        self.w["ask_at"][ASKS.index("high five"), MI["palmsDone"]] = -NEVER
        for k, m in (self.keep or {}).items():
            self.w[k].mul_(m)

    def size(self):
        return sum(int((p.abs() > 0).sum()) for p in self.w.values())

    @torch.no_grad()
    def rounded(self):
        """This net with its numbers as `table` writes them."""
        w = self.w
        for none, over in ((w["ask_bias"][-1:], w["over"][:1]), (w["ask_at"][-1], w["over_at"][0])):
            total = ((none + over) * 100).round() / 100
            none.copy_((none * 100).round() / 100)
            over.copy_(total - none)
        for k, p in self.w.items():
            if k == "fade":
                p.copy_((p.exp() * 10).round().div(10).log())
            elif k == "fade_lean":
                p.copy_((p.exp() * 100).round().div(100).log())
            else:
                p.copy_((p * 100).round() / 100)
        return self

    @torch.no_grad()
    def table(self):
        """The numbers by their names, as the app reads them (`FeelingsNet`): two decimals, and no nothings."""
        w = {k: p.detach().tolist() for k, p in self.w.items()}
        styles = D.TEMPERAMENTS

        def named(row, names):
            return {n: round(v, 2) for n, v in zip(names, row) if abs(v) >= 0.005}

        def full(d):
            return {k: v for k, v in d.items() if v}

        def rows(q, names):
            out = {}
            for i, o in enumerate(names):
                out[o] = dict(bias=round(w[q + "_bias"][i], 2), **full(dict(
                    feel=named(w[q + "_feel"][i], FEELS), at=named(w[q + "_at"][i], T.MOMENTS),
                    lean=named(w[q + "_lean"][i][1:], styles[1:]))))
            return out

        asks = rows("ask", ASKS)
        # To be offered at all, an ask beats asking nothing by this much too.
        none = asks["none"]
        none["bias"] = round(w["ask_bias"][-1] + w["over"][0], 2)
        none["at"] = named([a + b for a, b in zip(w["ask_at"][-1], w["over_at"][0])], T.MOMENTS)
        return dict(
            liveliness=T.NUMBERS["liveliness"],  # the owner's, never learned
            pushes=full({h: named(w["push"][i], FEELS) for i, h in enumerate(T.HAPPENINGS)}),
            near=full({f: named([max(0, v) for v in w["near"][i]], FEELS) for i, f in enumerate(FEELS)}),
            minutes={f: round(math.exp(v), 1) for f, v in zip(FEELS, w["fade"])},
            standing={n: named(w["stand"][i], FEELS) for i, n in enumerate(STANDS)},
            temperaments={s: full(dict(
                pushes=full({h: named(w["push_lean"][i][j], FEELS) for j, h in enumerate(T.HAPPENINGS)}),
                lasts={f: round(math.exp(v), 2) for f, v in zip(FEELS, w["fade_lean"][i]) if abs(math.exp(v) - 1) >= 0.005}))
                for i, s in enumerate(styles) if i},
            faces=rows("face", FACES), firstFace=round(w["face_first"], 2),
            asks=asks, askOver=dict(bias=round(w["over"][1], 2), at=named(w["over_at"][1], T.MOMENTS)),
            whims=rows("whim", WHIMS), notices=rows("say", SAYS))


class Trained(nn.Module):
    """Reads the events in order, says the ten feelings, and picks by them alone and the facts of now."""

    def __init__(self, width=32, head=32):
        super().__init__()
        size = len(AT) + 3 + 5
        self.read = nn.GRU(size, width, batch_first=True)
        self.feel = nn.Linear(width + 11, 10)
        self.mix = nn.Sequential(nn.Linear(10 + 8 + len(MI) + 5, head), nn.GELU())
        self.out = nn.ModuleDict({q: nn.Linear(head, len(names)) for q, names in HEADS.items()})
        self.how = nn.Linear(head, 2)

    def events(self, b):
        on = b["kind"] >= 0
        what = nn.functional.one_hot(b["kind"].clamp(min=0), len(AT)).float() * on[..., None]
        ago = b["ago"]
        gap = torch.cat([torch.zeros(len(ago), 1), (ago[:, :-1] - ago[:, 1:]).clamp(min=0) * on[:, :-1]], 1)
        t = nn.functional.one_hot(b["temperament"], 5).float()
        x = torch.cat([what, b["weight"][..., None], torch.log1p(gap)[..., None] / 3, torch.log1p(ago)[..., None] / 3,
                       t[:, None].expand(-1, STEPS, -1)], 2)
        return x, on, t

    def forward(self, b):
        x, on, t = self.events(b)
        h = self.read(x)[0][:, -1]
        feel = torch.sigmoid(self.feel(torch.cat([h, b["stand"], b["more"]], 1)))
        mood = nn.functional.one_hot(b["mood"], 7).float()
        m = self.mix(torch.cat([feel, mood, b["level"][:, None] / 3, b["x"], t], 1))
        out = dict(feel=feel, **{q: layer(m) for q, layer in self.out.items()})
        out["over"] = torch.cat([torch.zeros(len(m), 1), nn.functional.softplus(self.how(m)[:, :1])], 1)
        return out


def logits(out, b, q):
    """The choices of `q` as logits; an ask must also beat the bar to be offered."""
    v = out[q].masked_fill(~b[q + "_mask"], -1e9)
    if q == "ask":
        v = torch.cat([v[:, :-1], v[:, -1:] + out["over"][:, :1]], 1)
    return v


LIVELY = 0.5  # `FeelingsNet.lively`


def livelier(out, b, row):
    """`out` with doing nothing worth less, as `liveliness` makes it in the app: its row, or one number for every moment."""
    row = row if isinstance(row, dict) else dict(bias=row)
    by = sum((w * b["x"][:, MI[m]] for m, w in row.get("at", {}).items()), torch.full((len(b["x"]),), float(row["bias"]))).clamp(-1, 1)
    out = {k: v.clone() for k, v in out.items()}
    for q in ("ask", "whim", "say"):
        out[q][:, -1] -= by * LIVELY / TOSS
    return out


def choices(out, b, q):
    """What Boop really does, as each choice's chance: only scores near the best are rolled for."""
    v = logits(out, b, q)
    if q != "face":
        v = v.masked_fill(v < v.max(1, keepdim=True)[0] - 1, -1e9)
    if q == "ask":
        # An ask or an offer in the last 20 minutes: it only shows.
        rest = b["x"][:, MI["offeredLately"]] > 0
        v = v.clone()
        v[rest, :-1] = -1e9
    return v.softmax(1)


def count(net):
    return sum(p.numel() for p in net.parameters())
