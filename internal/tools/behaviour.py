#!/usr/bin/env python3
"""Has anything Boop does changed? (internal/EVALS.md §6)

Plays every eval scenario once (`boopdev eval`, several at a time) and
compares all Boop did, each face, size, sign, word and lasting mood, with the
recording in characters/boop/tests/behaviour.txt. A scenario's own checks say
what must hold; this says what is different, wanted or not.

  behaviour.py                    compare; exits 1 on a difference or a failed check
  behaviour.py --record           keep what Boop does now as the recording
  behaviour.py --steering DIR     compare with other steering files
  behaviour.py --only TEXT        only the scenarios whose file has TEXT in it
  behaviour.py --new TITLE --area AREA    start a scenario, to fill in
  behaviour.py --page FILE        every scenario as a page to read through: what
                                  happens, what Boop must do, what it does

Needs .build/debug/boopdev. The rules brain, with no key and no network; the
writer's words (Lively) are a model's and are not in it."""
from __future__ import annotations

import argparse
import difflib
import json
import os
import re
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BOOPDEV = ROOT / ".build/debug/boopdev"
EVALS = ROOT / "characters/boop/evals"
RECORDING = ROOT / "characters/boop/tests/behaviour.txt"
# Every scenario's `area`: what part of Boop's life it is about.
AREAS = {
    "finishes": "How an agent's turn ends",
    "checks": "Tests, builds and pushes",
    "agents": "Working with your agents",
    "talk": "What you say to Boop",
    "touch": "Pokes, strokes and tickles",
    "asks": "When Boop asks you for something",
    "comings": "Hellos, breaks and goodbyes",
    "quiet": "Being told to keep quiet",
    "days": "Idle hours, news and holidays",
    "moods": "Moods it must not get wrong",
}
NEW = """{
  "name": %s,
  "area": "%s",
  "case": "TODO: what happens, and what Boop should do, in plain words",
  "why": "TODO: who says so: a steering file, a rule, or a real day it went wrong",
  "steps": [
    {"event": "turn started", "at": "0s"},
    {"event": "turn finished", "at": "3m", "message": "Done. The tests pass.", "expect": {"mood": "!sad|cross"}}
  ]
}
"""
PAGE = Path(__file__).with_name("behaviour.html")
HEAD = """# What Boop does in every eval scenario, with the rules brain (internal/EVALS.md §6).
# Made by `make -C internal behaviour RECORD=1`: never edit it. Read its diff as
# the list of what a change does to Boop. Under each scenario, each moment and
# what Boop did, then each Moment as the board gets it.
"""
# A scenario's verdict, its name after it.
VERDICT = re.compile(r"(?:pass|FAIL|GAP|judge)\s+(\S+\.json)\b")


def clock(ms: int) -> str:
    return f"{ms // 60000}:{ms % 60000 // 1000:02d}"


def parse(out: str, moments: str) -> dict:
    """{scenario file: its lines}, from `eval --timeline` and its --moments file."""
    did, name, inside = {}, None, False
    for line in out.splitlines():
        if found := VERDICT.match(line):
            name, inside = found[1], False
            did[name] = []
        elif name and re.match(r"  run \d+", line):
            inside = True
        elif inside and line.startswith("    "):
            did[name].append(line.strip())
        else:
            inside = False
    for line in moments.splitlines():
        file, at, kind, args = line.split(" ", 3)
        did.setdefault(file, []).append(f"@{clock(int(at))} {kind} {args}")
    return did


def play(files: list, scripted: bool, steering: Path | None) -> tuple:
    """Some scenarios in one boopdev: (what Boop did, what failed)."""
    with tempfile.TemporaryDirectory(prefix="behaviour.") as folder:
        work = Path(folder)
        (work / "evals").mkdir()
        for file in files:
            (work / "evals" / file.name).symlink_to(file)
        command = [BOOPDEV, "eval", "--timeline", "--scenarios", work / "evals", "--moments", work / "moments"]
        command += ["--scripted"] if scripted else []
        command += ["--steering", steering] if steering else []
        run = subprocess.run([str(c) for c in command], cwd=ROOT, capture_output=True, text=True)
        moments = (work / "moments").read_text() if (work / "moments").exists() else ""
        did = parse(run.stdout, moments)
        if missing := [f.name for f in files if f.name not in did]:
            raise SystemExit(f"behaviour: {', '.join(missing)} didn't play:\n{(run.stdout + run.stderr)[-2000:]}")
        # The report's own words on what failed, without the timeline.
        failed = [line for line in run.stdout.splitlines() if line.startswith("FAIL")] if run.returncode else []
        return did, failed or ([run.stderr[-500:]] if run.returncode else [])


def play_all(files: list, steering: Path | None) -> tuple:
    rules, scripted = [], []
    for file in files:
        (scripted if json.loads(file.read_text()).get("scripted") else rules).append(file)
    # Half the Mac's cores: it is shared. Small batches, so none is left waiting for a long one.
    batches = [(group[i::n], group is scripted) for group, n in ((rules, 16), (scripted, 2)) for i in range(n) if group[i::n]]
    did, failed = {}, []
    with ThreadPoolExecutor(max(2, (os.cpu_count() or 4) // 2)) as pool:
        for some, wrong in pool.map(lambda b: play(b[0], b[1], steering), batches):
            did.update(some)
            failed += wrong
    return did, failed


def write(did: dict) -> str:
    return HEAD + "".join(f"\n== {name}\n" + "".join(f"{line}\n" for line in did[name]) for name in sorted(did))


def read(text: str) -> dict:
    did, name = {}, None
    for line in text.splitlines():
        if line.startswith("== "):
            name = line[3:]
            did[name] = []
        elif name and line:
            did[name].append(line)
    return did


def problems(files: list) -> list:
    """What keeps a file from being read by anyone: no area, or a part still to write."""
    wrong = []
    for file in files:
        text = file.read_text()
        if (area := json.loads(text).get("area")) not in AREAS:
            wrong.append(f"{file.name}: area is {area!r}, not one of {', '.join(AREAS)}")
        if "TODO" in text:
            wrong.append(f"{file.name}: still has a TODO to write")
    return wrong


def start(title: str, area: str) -> Path:
    """A new scenario's file, numbered after the last."""
    number = max(int(f.name.split("-")[0]) for f in EVALS.glob("*.json")) + 1
    slug = "-".join(re.findall(r"[a-z0-9]+", title.lower().replace("'", "")))
    file = EVALS / f"{number}-{slug}.json"
    file.write_text(NEW % (json.dumps(title, ensure_ascii=False), area))
    return file


def seconds(text: str) -> int:
    """`1h5m` or, in the recording, `65:00`."""
    if ":" in text:
        minutes, rest = text.split(":")
        return int(minutes) * 60 + int(rest)
    return sum(int(n) * {"h": 3600, "m": 60, "s": 1}[unit] for n, unit in re.findall(r"(\d+)([hms])", text))


def rows(steps: list, lines: list) -> list:
    """Each moment of a run: when, what happened, what Boop must do, what it did.
    A step's expectation goes on the last moment up to its time, as the eval checks it."""
    signs = {}
    for line in lines:
        if line.startswith("@"):
            at, _, args = line[1:].split(" ", 2)
            signs.setdefault(at, []).append(json.loads(args).get("sign", ""))
    out, at_step = [], 0
    moments = []
    for line in lines:
        if line.startswith("@") or "  → " not in line:
            continue
        head, did = line.split("  → ", 1)
        at, what = head.split("  ", 1)
        did = re.sub(r"\s*\((?:expect|rules)[^)]*\)$", "", did)
        mood = re.search(r"\s*\[([^\]]+)\]$", did)
        did = did[:mood.start()] if mood else did
        sign = signs[at].pop(0) if did != "none" and signs.get(at) else ""
        moments.append({"at": at, "what": what, "did": did, "sign": sign, "mood": mood[1] if mood else "", "must": {}})
    while at_step < len(steps):
        time = seconds(steps[at_step]["at"])
        same = [s for s in steps[at_step:] if seconds(s["at"]) == time]
        at_step += len(same)
        here = []
        while moments and seconds(moments[0]["at"]) <= time:
            here.append(moments.pop(0))
        # The last step's expectation is of the last moment, and so on back.
        for back, step in enumerate(reversed([s for s in same if s.get("expect")])):
            if back < len(here):
                here[-1 - back]["must"] = step["expect"]
            else:
                here.insert(0, {"at": clock(time * 1000), "what": step["event"], "did": "", "sign": "", "mood": "", "must": step["expect"]})
        out += here
    return out + moments


def page(files: list) -> str:
    did, areas = read(RECORDING.read_text()), {key: [] for key in AREAS}
    for file in files:
        s = json.loads(file.read_text())
        kind = "taste" if "judge" in s else "rule" if s.get("scripted") else "must"
        areas[s["area"]].append({
            "file": file.name, "name": s["name"], "kind": kind, "case": s.get("case") or s["judge"], "why": s.get("why", ""),
            "fine": s.get("reasonable", ""), "wrong": s.get("unreasonable", ""), "checks": s.get("checks", {}),
            "rows": rows(s["steps"], did.get(file.name, []))})
    data = [{"title": title, "evals": areas[key]} for key, title in AREAS.items()]
    return PAGE.read_text().replace("/*DATA*/[]", json.dumps(data, ensure_ascii=False).replace("</", "<\\/"))


def compare(before: dict, after: dict) -> list:
    """What differs, a block of lines a scenario."""
    blocks = []
    for name in sorted(set(before) | set(after)):
        old, new = before.get(name), after.get(name)
        if old == new:
            continue
        if old is None or new is None:
            blocks.append([f"{name}: {'new, not recorded yet' if old is None else 'gone'}"])
            continue
        lines = [x for x in difflib.unified_diff(old, new, lineterm="", n=0) if not x.startswith(("---", "+++", "@@"))]
        blocks.append([f"{name}: {json.loads((EVALS / name).read_text())['name']}"] + ["  " + x for x in lines])
    return blocks


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--record", action="store_true")
    p.add_argument("--steering", type=Path)
    p.add_argument("--only", default="")
    p.add_argument("--new", metavar="TITLE")
    p.add_argument("--area", choices=AREAS)
    p.add_argument("--page", type=Path)
    args = p.parse_args()
    if args.new:
        if not args.area:
            p.error(f"--new needs --area, one of {', '.join(AREAS)}")
        print(start(args.new, args.area).relative_to(ROOT))
        return 0
    if args.record and (args.only or args.steering):
        p.error("--record keeps every scenario, with the repo's own steering")
    files = [f for f in sorted(EVALS.glob("*.json")) if args.only in f.name]
    if wrong := problems(files):
        raise SystemExit("behaviour: " + "\n".join(wrong))
    if args.page:
        args.page.write_text(page(files))
        print(args.page)
        return 0
    if not files:
        raise SystemExit(f"behaviour: no scenario has {args.only!r} in its file's name")
    if not BOOPDEV.exists():
        raise SystemExit("behaviour: no boopdev. Run make -C internal build first")
    did, failed = play_all(files, args.steering and args.steering.resolve())
    before = read(RECORDING.read_text()) if RECORDING.exists() else {}
    if args.only:
        before = {name: lines for name, lines in before.items() if args.only in name}
    blocks = compare(before, did)
    print("\n\n".join("\n".join(block) for block in blocks[:200]))
    print(f"\n{len(did)} scenarios played: {len(blocks)} differ from the recording, {len(failed)} fail a check of their own")
    print("\n".join(failed))
    if args.record:
        if failed:
            print("behaviour: nothing recorded while a check fails", file=sys.stderr)
            return 1
        RECORDING.write_text(write(did))
        print(f"recorded in {RECORDING.relative_to(ROOT)}")
        return 0
    if blocks:
        print("Each line above is a change a person could see. All of them wanted? make -C internal behaviour RECORD=1, "
              "and commit the recording with the change.")
    return 1 if blocks or failed else 0


if __name__ == "__main__":
    sys.exit(main())
