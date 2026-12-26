#!/usr/bin/env python3
"""play.py SCRIPT.jsonl [--lively] [--soul ID] [--mood M] [--talk LEVEL] [--shots S1,S2] [--keep DIR]

Plays a demo script (characters/DEMOS.md) through the real headless app on a
simulated board, with no sound, and prints what happened and what Boop did.
It runs this checkout's build and reads this checkout's steering files, so
edit those to try a change. A script's "wait" skips the time. Lively writes
real lines on the owner's Claude plan. Pictures need internal/tools/.venv.
Needs `make -C internal build` and `firmware/tools/pio.sh run -e native`."""
import argparse
import json
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
sys.path.insert(0, str(HERE))
import tune  # noqa: E402

BUILD = ROOT / ".build/debug"
SIM = ROOT / "firmware/.pio/build/native/program"


def wait_for(path: Path, process) -> None:
    for _ in range(150):
        if path.exists():
            return
        if process.poll() is not None:
            break
        time.sleep(0.1)
    raise SystemExit(f"play: {Path(process.args[0]).name} didn't start")


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("script", type=Path)
    p.add_argument("--lively", action="store_true")
    p.add_argument("--soul")
    p.add_argument("--mood")
    p.add_argument("--talk")
    p.add_argument("--shots", default="", help="wall seconds to take the board's picture at, with --keep")
    p.add_argument("--keep", type=Path)
    p.add_argument("--timeout", type=int, default=900)
    o = p.parse_args()
    for need in (BUILD / "Boop", BUILD / "linkkit-bridge", SIM, o.script):
        if not need.exists():
            raise SystemExit(f"play: no {need}")
    # Short, as a socket's path has room for 103 bytes.
    work = Path(tempfile.mkdtemp(prefix="tune.", dir="/tmp"))
    state, kids = work / "state", []
    state.mkdir()
    env = dict(os.environ, BOOP_SIM_PORT=str(work / "port"))

    def start(*command, out=subprocess.DEVNULL):
        kids.append(subprocess.Popen([str(c) for c in command], env=env, cwd=ROOT, stdout=out, stderr=subprocess.STDOUT))
        return kids[-1]

    try:
        wait_for(work / "port", start(SIM, "--live"))
        wait_for(work / "usb.sock", start(BUILD / "linkkit-bridge", "--port", work / "port", "--socket", work / "usb.sock"))
        if o.soul:
            (state / "settings.json").write_text(json.dumps({"soul": o.soul}))
        command = [BUILD / "Boop", "--headless", "--state-dir", state, "--link", f"usb:{work}/usb.sock",
                   "--socket", work / "boop.sock", "--no-open", "--brain", "rules", "--debug", "--demo", o.script.resolve()]
        command += ["--talk", o.talk] if o.talk else []
        command += ["--mind", "claude"] if o.lively else []
        log = (work / "boop.out").open("w")
        boop = start(*command, out=log)
        began = time.time()
        if o.mood:
            wait_for(work / "boop.sock", boop)
            time.sleep(1)
            with socket.socket(socket.AF_UNIX) as s:
                s.connect(str(work / "boop.sock"))
                s.sendall((json.dumps({"dev": "mood", "mood": o.mood}) + "\n").encode())
        if o.keep:
            o.keep.mkdir(parents=True, exist_ok=True)
        shots = sorted(float(x) for x in o.shots.split(",") if x) if o.keep else []
        while boop.poll() is None and time.time() - began < o.timeout:
            if shots and time.time() - began >= shots[0]:
                at = shots.pop(0)
                shot = subprocess.run([str(ROOT / "internal/tools/boopctl"), "shot", "--out", str(o.keep / f"{at:g}.png")],
                                      env=dict(env, BOOP_BRIDGE=str(work / "usb.sock")), capture_output=True, text=True)
                if shot.returncode:
                    print(f"no picture at {at:g}: {shot.stderr.strip()[-200:]}")
            time.sleep(0.1)
        late = boop.poll() is None
        debug = state / "debug.jsonl"
        events, lines = tune.split(debug.read_text(errors="replace"), 0, 1 << 62) if debug.exists() else ({}, {})
        print(tune.day_text([events[s] for s in sorted(events)], lines), end="")
        if o.keep and debug.exists():
            shutil.copy(debug, o.keep)
        if late or boop.returncode or not events:
            print("play: " + (f"stopped after {o.timeout} s" if late else "the app failed"), file=sys.stderr)
            print("\n".join((work / "boop.out").read_text().splitlines()[-15:]), file=sys.stderr)
            return 1
        return 0
    finally:
        for kid in reversed(kids):
            if kid.poll() is None:
                kid.terminate()
                try:
                    kid.wait(5)
                except subprocess.TimeoutExpired:
                    kid.kill()
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
