"""Teaches Boop's feelings from the words: `make -C internal feelings`.

    the soul, the moods, feelings.md     the words you change
      -> judge.py scores every choice at each made-up moment by them
      -> race.py trains the tables on the scores
      -> characters/boop/steering/feelings.json, which the app reads

The moments are the training mix's newest version (`mix.py`). Scores are kept
by the words they came from, so only a change of words is scored again: about
10 minutes, on your own Claude plan. Training takes one, and starts from the
numbers that ship. It ends with what the change did to what Boop does. With
--bigger, it trains a net seven times the size beside it, to see whether one
would earn more. `--model NAME` is the judge's model.
"""
import hashlib, json, subprocess, sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path
import torch
import judge, mix, nets as N, race

HERE = Path(__file__).parent
ROOT = HERE.parents[2]
DATA = HERE / "data"
TABLE = ROOT / "characters/boop/steering/feelings.json"
EXAMPLES = ROOT / "internal/app/Tests/feelings-net-examples.jsonl"
def shares(net, b):
    out = net(b)
    return {q: N.choices(out, b, q)[b[q + "_mask"].sum(1) > 1].mean(0) for q in N.HEADS}


def learn(v, key):
    """What version `v` learns from: its sets, each counting as much as it says."""
    scenes, labels, weigh = [], {}, []
    for name, weight in v["learn"].items():
        s, l = race.load(DATA / f"{name}.jsonl", DATA / f"{name}.{key}.jsonl")
        scenes, labels, weigh = scenes + s, {**labels, **l}, weigh + [float(weight)] * len(s)
    b, weigh = N.batch(scenes, labels), torch.tensor(weigh)
    b["rare"] = b["rare"] * weigh / (b["rare"] * weigh).mean()
    return b


def seeded(job):
    torch.set_num_threads(2)
    data, dev, seed = job
    return race.run("rows", data, dev, seed)


def main():
    words = hashlib.sha256((judge.brief() + judge.HOW).encode()).hexdigest()[:8]
    v = mix.version()
    key = f"{words}-{v['judge']}"
    model = ["--model", sys.argv[sys.argv.index("--model") + 1]] if "--model" in sys.argv else []
    DATA.mkdir(exist_ok=True)
    sets, jobs = {name: mix.moments(name, v) for name in list(v["learn"]) + list(mix.FIXED)}, []
    for name, made in sets.items():
        scenes, scored = DATA / f"{name}.jsonl", DATA / f"{name}.{key}.jsonl"
        scenes.write_text("".join(json.dumps(s) + "\n" for s in made))
        if not scored.exists():
            scored.write_text("".join(json.dumps(s) + "\n" for s in mix.scores(name, key)))
        # Every moment's scores by these words, and a second go at what was missed.
        call = [sys.executable, str(HERE / "judge.py"), str(scenes), str(scored)] + model
        jobs.append((name, len(made), call, subprocess.Popen(call + ["--jobs", "2" if name in mix.FIXED else "8"], stdout=subprocess.PIPE, text=True)))
    for name, count, call, job in jobs:
        job.communicate()
        for _ in range(3):
            said = subprocess.run(call + ["--jobs", "3"], capture_output=True, text=True).stdout.strip().split("\n")[-1]
            if said.endswith(" 0 left"):
                break
        ids = {s["id"] for s in sets[name]}
        scored = len(ids & {json.loads(x)["id"] for x in open(DATA / f"{name}.{key}.jsonl")})
        print(f"{name}: {scored} of {count} moments scored", flush=True)
        if scored < count * 0.97:
            sys.exit("too many moments have no score: run it again, it goes on from here")
    data, dev, hidden = learn(v, key), *(N.batch(*race.load(DATA / f"{p}.jsonl", DATA / f"{p}.{key}.jsonl")) for p in mix.FIXED)
    was = N.Rows()
    best, net = -9, None
    with ProcessPoolExecutor(3) as pool:  # a seed each, at once
        for one in pool.map(seeded, [(data, dev, seed) for seed in range(3)]):
            if (t := race.total(race.score(one, dev))) > best:
                best, net = t, one
    race.write(net, TABLE)
    race.examples(net, race.load(DATA / "choose.jsonl", DATA / f"choose.{key}.jsonl")[0], EXAMPLES)
    print(f"\n{net.size()} numbers in {TABLE.relative_to(ROOT)}. On moments it never saw, of 100:")
    race.show("before", race.score(was, hidden))
    race.show("now", race.score(net, hidden))
    real = DATA / "real.jsonl"
    if (known := DATA / f"real.{key}.jsonl").exists():  # logged days, on one Mac only
        b = N.batch(*race.load(real, known))
        race.show("before, real days", race.score(was, b))
        race.show("now, real days", race.score(net, b))
    if "--bigger" in sys.argv:
        race.show("a bigger net", race.score(race.run("gru", data, dev, 0), hidden))
    a, b = shares(was, hidden), shares(net, hidden)
    moved = sorted(((b[q][i] - a[q][i]).item(), q, o) for q, names in N.HEADS.items() for i, o in enumerate(names))
    print("What moved: " + (", ".join(f"{q} {o} {d * 100:+.0f}%" for d, q, o in moved if abs(d) >= 0.01) or "nothing much"))


if __name__ == "__main__":
    main()
