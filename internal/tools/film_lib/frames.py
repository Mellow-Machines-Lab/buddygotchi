"""A recording's frames: every message of it played into the native
simulator on a frozen clock, one screenshot each thirtieth of a second.
The simulator runs the board's own firmware, so these are the board's
pixels (internal/VERIFICATION.md §3)."""
from __future__ import annotations

import hashlib
import json
import shutil
from pathlib import Path

from boopctl_lib import cli
from boopctl_lib.common import checkout_tmp
from boopctl_lib.device import Sim
from boopctl_lib.image import save_shot

from film_lib.script import FPS

OUT = checkout_tmp("boop-film")
LEAD_MS = 500  # the clock at the recording's start


def frames(name: str, recording: dict, end: float, log=print) -> Path:
    """The folder of the recording's frames up to `end` seconds,
    f00000.png on, made again only when the recording has changed."""
    key = hashlib.sha256(json.dumps(recording, sort_keys=True).encode()).hexdigest()[:16]
    out = OUT / name / "frames"
    stamp = out / "recording"
    count = int(end * FPS) + 2
    if stamp.exists() and stamp.read_text() == f"{key} {count}":
        return out
    shutil.rmtree(out, ignore_errors=True)
    out.mkdir(parents=True)
    cli.build_sim()
    lines = [(e["at"], json.loads(e["line"])) for e in recording["events"] if e.get("line")]
    log(f"boopfilm: drawing {count} frames of {name} in the simulator…")
    with Sim(str(cli.SIM_PROGRAM)) as sim:
        sim.request({"t": "dbg.reset"})
        sim.request({"t": "dbg.clock", "freeze": 0})
        sent = False
        for n in range(count):
            t = n / FPS
            while lines and lines[0][0] <= t:
                _, message = lines.pop(0)
                if message["t"].startswith("dbg."):
                    sim.request(message)
                else:
                    sim.send(message)
                    sent = True
            # A message and the clock step after it never share a batch
            # (boopctl_lib/scenario.py says why).
            if sent:
                sim.request({"t": "dbg.ping"})
                sent = False
            sim.request({"t": "dbg.clock", "freeze": LEAD_MS + round(t * 1000)})
            save_shot(sim.shot(), out / f"f{n:05d}.png")
    stamp.write_text(f"{key} {count}")
    return out
