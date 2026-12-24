"""Whole days with Boop answering: how often it asks, moves and talks.

A moment's score can't see nagging: each ask may be fine, and ten of them too
many. Here Boop lives made-up days by its own choices, and each choice counts
for the rest of the day, as in the app.

    balance.py [--days 60] [--lively 0.5]
    balance.py --live COUNT SEED FILE     moments from days it lived, for the mix
"""
import json, random, sys
from collections import Counter, defaultdict
from pathlib import Path
import torch
import days as D, nets as N

A_DAY = 2          # `Feelings.asksADay`
OF_WHIMS, APART = 24, 15  # `Whims.perDay`, `everyMs`
POSE = {"high five": "Palm", "pet": "Lean", "back turned": "Back", "grumpy": "Back", "nose": "Nose", "pick me up": "Up"}
KINDS = dict(ordinary=D.ordinary, session=D.session, low=D.low, free=D.free, night=D.night)
UPSET = dict(KINDS, upset=D.upset, play=D.play)  # and what `live` lives through


class Lived(D.Day):
    """A day where the net decides, and what it did is part of the day."""
    whims_made_up = False
    lively = N.T.NUMBERS.get("liveliness", 0)

    def __init__(self, net, *a, **k):
        super().__init__(*a, **k)
        self.net, self.did, self.whims, self.stills, self.last = net, [], [], [], None
        self.dice = random.Random(self.r.random())  # its own, so two nets can live the same day

    def looks(self, share):
        return 1  # every one, as in the app

    def asks_after(self):
        pass  # the net's own, not made up

    def scene(self, *a, **k):
        count = len(self.scenes)
        super().scene(*a, **k)
        if len(self.scenes) == count:
            return
        s = self.scenes[-1]
        if self.last and "whim" in s["options"]:  # never the same twice running, as in the app
            s["options"]["whim"] = [w for w in s["options"]["whim"] if w != self.last]
        if "whim" in s["options"]:
            self.stills.append(N.still(s) >= 40)
        b = N.batch([s])
        with torch.no_grad():
            out = N.livelier(self.net(b), self.lively)
        roll = lambda q: N.HEADS[q][self.dice.choices(range(len(N.HEADS[q])), N.choices(out, b, q)[0].tolist())[0]]
        at_work = s["work"] is not None
        if "face" in s["options"]:
            self.did.append(("face", roll("face"), self.t, at_work))
        if "ask" in s["options"]:
            what = roll("ask")
            if what != "none":
                v = N.logits(out, b, "ask")[0]
                strong = v[N.ASKS.index(what)] - v[-1] >= out["over"][0, 1]
                rested = s["asked_ago"] is None or s["asked_ago"] >= 60
                hard = strong and rested and sum(1 for x in self.did if x[0] == "ask") < A_DAY
                self.did.append(("ask" if hard else "offer", what, self.t, at_work))
                self.palms += what == "high five"
                self.offered_at = self.t
                if hard:
                    self.asked, self.asked_at = self.asked + 1, self.t
                if self.dice.random() < 0.5:
                    self.answered[POSE[what]] = min(3, self.answered[POSE[what]] + 1)
                    self.missed[POSE[what]] = 0
                    self.feel("answered")
                    self.touched = self.t
                elif hard:
                    self.missed[POSE[what]] = min(3, self.missed[POSE[what]] + 1)
                    self.feel("missed")
        if "whim" in s["options"] and len(self.whims) < OF_WHIMS and (not self.whims or self.t - self.whims[-1] >= APART):
            what = roll("whim")
            if what != "none":
                self.did.append(("whim", what, self.t, at_work))
                self.whims.append(self.t)
                self.moved_at = self.t
                self.last = what
        if "say" in s["options"] and roll("say") == "say":
            self.did.append(("remark", s["small"]["what"], self.t, at_work))


def lived(net, count=60, seed=77):
    """What Boop did on `count` days of each kind."""
    out = defaultdict(list)
    for kind, make in KINDS.items():
        for n in range(count):
            rng = random.Random(f"{seed}-{kind}-{n}")
            d = Lived(net, rng, "none", rng.choice([30.0, 60.0, 90.0]))
            make(d)
            out[kind].append((d.did, d.stills, max(60, d.t - d.scenes[0]["now"]) / 60 if d.scenes else 1))
    return out


def live(net, count, seed, most=10):
    """Moments from days the net lived: what its own choices lead to, for the
    judge to score and the next net to learn from. Every temperament and kind."""
    scenes = []
    for n in range(count):
        rng = random.Random(f"{seed}-{n}")
        kind = rng.choice(list(UPSET))
        d = Lived(net, rng, rng.choice(D.TEMPERAMENTS), rng.choice([15.0, 30.0, 45.0, 60.0, 75.0, 90.0]))
        UPSET[kind](d)
        # The end of a day too, where its choices have added up; and twins.
        kept = rng.sample(d.scenes, min(most, len(d.scenes)))
        kept += [x for s in rng.sample(kept, min(2, len(kept))) for x in [D.twin(rng, s)] if x]
        for i, s in enumerate(kept):
            s.update(id=f"l{seed}-{n}-{i}", day=f"l{seed}-{n}", group="lived")
        scenes += kept
    return scenes


def report(net, count=60):
    """The owner's balance, a day of each kind: a couple of high fives at most, lively, and not going off at work."""
    ok = {}
    for kind, all_ in lived(net, count).items():
        n = lambda what, one=None: [sum(1 for x in did if x[0] in what and (one is None or x[1] == one)) for did, *_ in all_]
        hours = sum(h for *_, h in all_)
        palms = n(("ask", "offer"), "high five")
        moves = sum(n(("whim",)))
        stills = [x for _, s, _ in all_ for x in s]
        named = Counter(x[1] for did, *_ in all_ for x in did if x[0] == "whim")
        print(f"{kind:9} {hours / len(all_):4.1f} h | high fives {sum(palms) / len(palms):.1f} a day, most {max(palms)} | asks {sum(n(('ask',))) / count:.1f}, offers "
              f"{sum(n(('offer',))) / count:.1f} | small moves {moves / hours:.1f} an hour, {len(named)} kinds, too still {sum(stills) / max(1, len(stills)) * 100:.0f}% | remarks {sum(n(('remark',))) / count:.1f}", flush=True)
        ok[kind] = max(palms) <= N.PALMS_A_DAY
    return ok


def taste(net):
    """How likely the net is to do what the owner called right, a moment each."""
    got = []
    for i, m in enumerate(json.loads((Path(__file__).parent / "mix/taste.json").read_text())["moments"]):
        if m["q"] == "face":
            all_ = N.T.FACES.get(m["slot"], []) + N.T.VARIATIONS.get(m["slot"], [])
            options = D.colour(all_, m["mood"], 1, m["slot"])
        else:
            options = D.offered(D.POSE.get(m["slot"], "lean"), m["mood"]) + ["none"]
        b = N.batch([D.told(m, i, options)])
        with torch.no_grad():
            p = N.choices(N.livelier(net(b), Lived.lively), b, m["q"])[0].tolist()
        chance = {o: p[N.HEADS[m["q"]].index(o)] for o in options}
        right = sum(v for o, v in chance.items() if o in m["right"])
        got.append(right)
        print(f"  {right * 100:3.0f}%  {m['what']}: " + ", ".join(f"{o} {v * 100:.0f}" for o, v in chance.items() if v > 0.005))
    print(f"the owner's taste: {sum(x > 0.5 for x in got)} of {len(got)}, {sum(got) / len(got) * 100:.0f}% of the time")
    return sum(got) / len(got)


if __name__ == "__main__":
    if "--lively" in sys.argv:
        Lived.lively = float(sys.argv[sys.argv.index("--lively") + 1])
    if "--live" in sys.argv:  # COUNT SEED FILE
        n, seed, file = sys.argv[sys.argv.index("--live") + 1:][:3]
        made = live(N.Rows(), int(n), int(seed))
        Path(file).write_text("".join(json.dumps(s) + "\n" for s in made))
        sys.exit(print(f"{len(made)} moments from {n} days the net lived"))
    count = int(sys.argv[sys.argv.index("--days") + 1]) if "--days" in sys.argv else 60
    taste(N.Rows())
    if not all(report(N.Rows(), count).values()):
        sys.exit("more than a couple of high fives in a day")
