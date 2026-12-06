"""A demo's script and its recording, read for filming: what the terminal
shows, when each film step comes, and what's cut."""
from __future__ import annotations

import importlib.util
import json
import subprocess
import sys
from pathlib import Path

from boopctl_lib.common import REPO

FPS = 30


def demos_tool():
    """simulator/tools/demos.py, which knows every pack's demos and records them."""
    spec = importlib.util.spec_from_file_location("demos", REPO / "simulator" / "tools" / "demos.py")
    module = importlib.util.module_from_spec(spec)
    sys.modules["demos"] = module
    spec.loader.exec_module(module)
    return module


def recorded(name: str):
    """The demo and its recording, recorded again first if its script has
    changed since."""
    tool = demos_tool()
    demo = tool.find(name)
    if not demo.fresh():
        status = subprocess.call([str(REPO / "simulator" / "tools" / "demos.py"), "record", demo.name], cwd=REPO)
        if status or not demo.fresh():
            sys.exit(f"boopfilm: {demo.id} didn't record")
    return demo, json.loads(demo.recording.read_text())


# How long a step of the agent's takes when its script doesn't say
# (DemoScript's own defaults).
def takes(step: dict) -> float:
    if "takes" in step:
        return float(step["takes"])
    return {"prompt": 0.0, "run": 2.0, "compact": 2.0}.get(step.get("agent", ""), 0.6)


BLUE, GREY, WHITE, GREEN, RED = (150, 200, 255), (140, 148, 162), (235, 238, 245), (120, 220, 140), (240, 130, 120)


def wrap(text: str, width: int) -> list[str]:
    lines, line = [], ""
    for word in text.split():
        if len(line) + len(word) + 1 > width and line:
            lines.append(line)
            line = word
        else:
            line = (line + " " + word).strip()
    return lines + [line]


def lines_of(step: dict) -> tuple[list, list]:
    """What an agent's step prints as it starts and as it ends: each a
    list of (text, colour), in the manner of Claude Code's own terminal."""
    does = step.get("agent")
    if does == "prompt":
        return [("> " + step["text"], WHITE), ("", None)], []
    if does == "read":
        return [(f"● Read({step['file']})", BLUE)], []
    if does == "edit":
        old, new = step.get("old", "").splitlines(), step.get("new", "").splitlines()
        added, removed = len([l for l in new if l not in old]), len([l for l in old if l not in new])
        count = " ".join(p for p in [f"+{added}" if added else "", f"-{removed}" if removed else ""] if p) or "+0"
        return [(f"● Update({step['file']})", BLUE)], [(f"  └ {count}", GREY)]
    if does == "run":
        out = step.get("out") or ("failed" if step.get("fails") else "passed")
        mark, colour = ("✗", RED) if step.get("fails") else ("✓", GREEN)
        return [(f"● Bash({step['cmd']})", BLUE)], [(f"  └ {mark} {out}", colour)]
    if does == "todo":
        return [("● Update Todos", BLUE)], [(f"  └ {step['todos']} done", GREY)]
    if does == "review":
        return [(f"● Task({step['task']})", BLUE)], []
    if does == "compact":
        return [("● Compacting the conversation…", GREY)], []
    if does == "reply":
        if step.get("by") == "reviewer":
            return [], [("  └ Done", GREY)]
        text = wrap(step["text"], 30)
        return [], [("", None)] + [(("● " if i == 0 else "  ") + l, RED if step.get("fails") else WHITE) for i, l in enumerate(text)]
    return [], []


class Film:
    """A recording laid out for filming: its events in film time, with
    what a cut hides taken out."""

    def __init__(self, demo, recording: dict) -> None:
        self.demo, self.recording = demo, recording
        events = recording["events"]
        steps = [e for e in events if e.get("cause") or e.get("film")]
        # A cut hides everything from where it stands to the next step.
        self.cuts: list[tuple[float, float, str]] = []
        for i, e in enumerate(steps):
            if (e.get("film") or {}).get("film") == "cut":
                until = next((s["at"] for s in steps[i + 1:] if s["at"] > e["at"]), e["at"])
                self.cuts.append((e["at"], until, e["film"].get("text", "")))
        self.film = [(e["at"], e["film"]) for e in events if e.get("film")]
        self.touches = [(e["at"], json.loads(e["line"])) for e in events
                        if e.get("line", "").startswith('{"t":"dbg.touch"')]
        last = max([e["at"] for e in steps] + [0])
        tail = max([at + float(f.get("seconds", 2)) for at, f in self.film if f["film"] == "caption"] + [0])
        self.end = min(recording["length"], max(last + 1.5, tail + 0.3))
        self.terminal = self._terminal(events)

    def _terminal(self, events: list) -> list[tuple[float, str, tuple | None]]:
        """Each line the terminal prints, with when: an agent's step ends
        at its cause in the recording, and began `takes` before."""
        causes = [e for e in events if e.get("cause") and e["cause"]["kind"] in
                  ("prompt", "tool", "tool_failed", "needs_you", "done", "compact")]
        agent = [s for s in self.demo.steps if "agent" in s]
        out = []
        for step, cause in zip(agent, causes):
            starts, ends = lines_of(step)
            began = cause["at"] - takes(step)
            out += [(began, text, colour) for text, colour in starts]
            out += [(cause["at"], text, colour) for text, colour in ends]
        return sorted(out, key=lambda l: l[0])

    def times(self) -> list[float]:
        """The recording's time at each frame of the film, cuts taken out."""
        out, t = [], 0.0
        while t < self.end:
            cut = next((c for c in self.cuts if c[0] <= t < c[1]), None)
            if cut:
                t = cut[1]
                continue
            out.append(t)
            t += 1 / FPS
        return out
