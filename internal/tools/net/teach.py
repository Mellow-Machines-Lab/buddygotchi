"""Teaches Boop's feelings from the words: `make -C internal feelings`.

    the soul, the moods, feelings.md     the words you change
      -> judge.py scores every choice at each made-up moment by them
      -> race.py trains the tables on the scores
      -> characters/boop/steering/feelings.json, which the app reads

Scores are kept in data/ under the words they came from, so only a change of
words is scored again: about 10 minutes, on your own Claude plan. Training
takes one. It ends with what the change did to what Boop does. With --bigger, it
trains a net seven times the size beside it, to see whether one would earn more.
"""
import hashlib, json, random, subprocess, sys
from pathlib import Path
import torch
import days, judge, nets as N, race

HERE = Path(__file__).parent
ROOT = HERE.parents[2]
DATA = HERE / "data"
TABLE = ROOT / "characters/boop/steering/feelings.json"
EXAMPLES = ROOT / "internal/app/Tests/feelings-net-examples.jsonl"
# What it learns from, picks a seed by, and is measured on: days, their seed,
# small talk, its seed, and the judge's calls at once.
PARTS = dict(train=(430, 1, 450, 7, 9), dev=(60, 2, 80, 8, 2), hidden=(60, 3, 110, 9, 2))


def shares(net, b):
    out = net(b)
    return {q: N.choices(out, b, q)[b[q + "_mask"].sum(1) > 1].mean(0) for q in N.HEADS}


def main():
    words = hashlib.sha256((judge.brief() + judge.HOW).encode()).hexdigest()[:8]
    DATA.mkdir(exist_ok=True)
    before = {f: f.stat().st_mtime for f in DATA.glob("net-*.pt")}
    jobs = []
    for part, (count, seed, small, small_seed, at_once) in PARTS.items():
        made = days.made(count, seed) + days.small_talk(small_seed, small)
        scenes = DATA / f"{part}.jsonl"
        scenes.write_text("".join(json.dumps(s) + "\n" for s in made))
        # Every scene's scores by these words, and a second go at what was missed.
        call = [sys.executable, str(HERE / "judge.py"), str(scenes), str(DATA / f"{part}.{words}.jsonl")]
        jobs.append((part, len(made), call, subprocess.Popen(call + ["--jobs", str(at_once)], stdout=subprocess.PIPE, text=True)))
    for part, count, call, job in jobs:
        job.communicate()
        for _ in range(3):
            said = subprocess.run(call + ["--jobs", "3"], capture_output=True, text=True).stdout.strip().split("\n")[-1]
            if said.endswith(" 0 left"):
                break
        scored = sum(1 for _ in open(DATA / f"{part}.{words}.jsonl"))
        print(f"{part}: {scored} of {count} moments scored", flush=True)
        if scored < count * 0.97:
            sys.exit("too many moments have no score: run it again, it goes on from here")
    data, dev, hidden = (N.batch(*race.load(DATA / f"{p}.jsonl", DATA / f"{p}.{words}.jsonl")) for p in PARTS)
    best, net = -9, None
    for seed in range(3):
        one = race.run("rows", data, dev, seed)
        if (t := race.total(race.score(one, dev))) > best:
            best, net = t, one
    race.write(net, TABLE)
    race.examples(net, race.load(DATA / "dev.jsonl", DATA / f"dev.{words}.jsonl")[0], EXAMPLES)
    print(f"\n{net.size()} numbers in {TABLE.relative_to(ROOT)}. On moments it never saw, of 100:")
    race.show("by hand", race.score(N.Hand(), hidden, old=True))
    race.show("taught", race.score(net, hidden))
    if "--bigger" in sys.argv:
        race.show("a bigger net", race.score(race.run("gru", data, dev, 0), hidden))
    if before:
        was = N.Rows()
        was.load_state_dict(torch.load(max(before, key=before.get)))
        a, b = shares(was, hidden), shares(net, hidden)
        moved = sorted(((b[q][i] - a[q][i]).item(), q, o) for q, names in N.HEADS.items() for i, o in enumerate(names))
        print("What moved since the last time: " + (", ".join(f"{q} {o} {d * 100:+.0f}%" for d, q, o in moved if abs(d) >= 0.01) or "nothing much"))
    torch.save(net.state_dict(), DATA / f"net-{words}.pt")


if __name__ == "__main__":
    main()
