"""The training mix: the made-up moments the net learns from, in versions.

    mix/versions.json     what each version learns from, and why it changed
    mix/moments/*.xz      sets of moments, a moment a line; a set never changes
    mix/scores/*.xz       the judge's scores for a set, by the words and the judge

A version names its sets, how much each counts, and any moments it drops, so
an old one can always be built again. `choose` picks between nets, and
`hidden` only measures them: both stay as they are, and nothing in them is
ever learned from. A real day never goes in here.

    mix.py                    the versions
    mix.py check              fails when a set changed, or a hidden moment is learned from
    mix.py add NAME FILE      a new set, from a file of moments
    mix.py keep               the scores in data/, for the newest version
"""
import hashlib, json, lzma, sys
from pathlib import Path

HERE = Path(__file__).parent
MIX, DATA = HERE / "mix", HERE / "data"
FIXED = ("choose", "hidden")
ITS_OWN = ("id", "day", "group", "twin")


def book():
    return json.loads((MIX / "versions.json").read_text())


def write(b):
    (MIX / "versions.json").write_text(json.dumps(b, indent=1, ensure_ascii=False) + "\n")


def lines(path):
    with lzma.open(path, "rt") as f:
        return [json.loads(x) for x in f]


def pack(path, rows):
    # The same rows give the same bytes.
    text = "".join(json.dumps(x, separators=(",", ":")) + "\n" for x in rows)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(lzma.compress(text.encode(), preset=9 | lzma.PRESET_EXTREME))


def version(number=None):
    all_ = book()["versions"]
    return next(v for v in all_ if v["version"] == number) if number else all_[-1]


def moments(name, v=None):
    drop = set((v or {}).get("drop", []))
    return [s for s in lines(MIX / "moments" / f"{name}.jsonl.xz") if s["id"] not in drop]


def scores(name, key):
    path = MIX / "scores" / f"{name}.{key}.jsonl.xz"
    return lines(path) if path.exists() else []


def digest(name):
    return hashlib.sha256((MIX / "moments" / f"{name}.jsonl.xz").read_bytes()).hexdigest()[:16]


def what(s):
    """A moment by what it holds, whatever it's called."""
    return json.dumps({k: v for k, v in s.items() if k not in ITS_OWN}, sort_keys=True)


def check():
    b, wrong = book(), []
    every = {name: moments(name) for name in b["sets"]}
    kept = {what(s) for name in FIXED for s in every[name]}
    seen = set()
    for name, was in b["sets"].items():
        if digest(name) != was["sha"]:
            wrong.append(f"{name} changed: a set never does, add a new one")
        ids = {s["id"] for s in every[name]}
        if len(ids) != len(every[name]) or ids & seen:
            wrong.append(f"{name} has a moment twice, or one of another set's")
        seen |= ids
        if any(i.startswith("real") for i in ids):
            wrong.append(f"{name} has a real day")
        if name not in FIXED and any(what(s) in kept for s in every[name]):
            wrong.append(f"{name} has a moment of choose or hidden")
    for v in b["versions"]:
        if not v.get("note"):
            wrong.append(f"version {v['version']} says no reason")
        for name in list(v["learn"]) + list(FIXED):
            if name not in b["sets"] or (name in FIXED and name in v["learn"]):
                wrong.append(f"version {v['version']} can't learn from {name}")
            elif not scores(name, v["scores"]):
                wrong.append(f"version {v['version']} has no scores for {name}")
    return wrong


def main():
    do = sys.argv[1] if len(sys.argv) > 1 else "list"
    b = book()
    if do == "check":
        wrong = check()
        if wrong:
            sys.exit("the training mix: " + "; ".join(wrong))
        print("the training mix is as it was kept")
    elif do == "add":
        name, rows = sys.argv[2], [json.loads(x) for x in open(sys.argv[3])]
        if name in b["sets"]:
            sys.exit(f"{name} is there already, and a set never changes")
        pack(MIX / "moments" / f"{name}.jsonl.xz", rows)
        b["sets"][name] = dict(moments=len(rows), sha=digest(name))
        write(b)
    elif do == "keep":
        v = version()
        for name in list(v["learn"]) + list(FIXED):
            path = DATA / f"{name}.{v['scores']}.jsonl"
            if path.exists():
                ids = {s["id"] for s in moments(name)}
                pack(MIX / "scores" / f"{name}.{v['scores']}.jsonl.xz",
                     [{k: x for k, x in json.loads(l).items() if k != "by"} for l in open(path) if json.loads(l)["id"] in ids])
    else:
        for v in b["versions"]:
            count = sum(b["sets"][n]["moments"] for n in v["learn"]) - len(v.get("drop", []))
            print(f"{v['version']}  {v['date']}  {count} moments, scores {v['scores']}, earns {v.get('earns')}\n   {v['note']}")


if __name__ == "__main__":
    main()
