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
    args = p.parse_args()
    if args.record and (args.only or args.steering):
        p.error("--record keeps every scenario, with the repo's own steering")
    if not BOOPDEV.exists():
        raise SystemExit("behaviour: no boopdev. Run make -C internal build first")
    files = [f for f in sorted(EVALS.glob("*.json")) if args.only in f.name]
    if not files:
        raise SystemExit(f"behaviour: no scenario has {args.only!r} in its file's name")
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
