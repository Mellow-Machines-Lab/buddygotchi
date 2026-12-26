"""Command line for boopctl (internal/VERIFICATION.md §2); `boopctl --help` lists
the subcommands and `boopctl <command> --help` their options."""
from __future__ import annotations

import argparse
import json
import os
import random
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

from boopctl_lib import board, scenario
from boopctl_lib.common import (ANIMS, MOODS, OLD_ANIMS, OUTCOMES, VOICE_FILE, REPO, TTL_MS, Take, checkout_tmp,
                                do, ended, restarted, take, takes)
from boopctl_lib.device import Device, DeviceError, Sim
from boopctl_lib.image import diff, save_shot

PIO = REPO / "firmware" / "tools" / "pio.sh"
SIM_PROGRAM = REPO / "firmware" / ".pio" / "build" / "native" / "program"
SIM_OUT = checkout_tmp("boop-sim")
RUN_OUT = checkout_tmp("boop-run")
E2E_OUT = checkout_tmp("boop-e2e-out")
# The everyday app's state directory (AppSettings.defaultStateDir), and
# `make dev`'s (internal/tools/dev.sh).
EVERYDAY_STATE = Path.home() / "Library" / "Application Support" / "Boop"
DEV_STATE = Path.home() / "Library" / "Application Support" / "Boop-dev"


def emit(obj: object) -> None:
    print(json.dumps(obj, indent=2, sort_keys=True))


def cmd_ping(args: argparse.Namespace) -> int:
    with Device(args.port) as dev:
        emit(dev.request({"t": "dbg.ping"}))
    return 0


def cmd_board(args: argparse.Namespace) -> int:
    """Who has the board and what was flashed on it, or CMD run holding it (board.py)."""
    if args.action == "hold":
        cmd = args.cmd[1:] if args.cmd[:1] == ["--"] else args.cmd
        if not cmd:
            raise DeviceError("board hold: no command to run (boopctl board hold -- CMD…)")
        try:
            return board.hold(" ".join(cmd), cmd)
        except board.Busy as exc:
            raise DeviceError(str(exc)) from None
    print(board.status(args.last))
    return 0


def cmd_card(args: argparse.Namespace) -> int:
    """Copies the voice file onto the board's card over USB."""
    from boopctl_lib import card
    with Device(args.port) as dev:
        return card.copy(dev, Path(args.voice), force=args.force, fresh=args.fresh)


def cmd_factory(args: argparse.Namespace) -> int:
    """A board's factory test: pass or fail (factory.py)."""
    from boopctl_lib import factory

    def ask(question: str) -> bool:
        return input(question + " [y/n] ").strip().lower().startswith("y")

    with Device(args.port) as dev:
        return factory.run(dev, auto=args.auto, ask=ask)


def cmd_state(args: argparse.Namespace) -> int:
    with Device(args.port) as dev:
        emit(dev.request({"t": "dbg.state"}))
    return 0


def cmd_send(args: argparse.Namespace) -> int:
    """One message as the Mac would send it; a `dbg.` request (§3: press,
    touch, clock, pattern, light…) prints the board's reply."""
    message = json.loads(args.message)  # refuse to send malformed JSON
    with Device(args.port) as dev:
        if str(message.get("t", "")).startswith("dbg."):
            emit(dev.request(message))
        else:
            dev.send(args.message)
    return 0


def cmd_shot(args: argparse.Namespace) -> int:
    with Device(args.port) as dev:
        shot = dev.shot()
    print(save_shot(shot, Path(args.out)))
    return 0


def cmd_dash(args: argparse.Namespace) -> int:
    """The live dashboard, on the app's debug.jsonl and
    hook socket; its face is the native simulator, built from this checkout."""
    from boopctl_lib.dash.app import run

    state = Path(args.state_dir).expanduser() if args.state_dir else EVERYDAY_STATE
    build_sim()
    run(state, args.socket or str(state / "boop.sock"), str(SIM_PROGRAM))
    return 0


def audio_line(log: Path, start: int) -> str | None:
    """The first `audio:` line boop.log has after byte `start`, if any."""
    try:
        with log.open("rb") as f:
            f.seek(start)
            for raw in f.read().decode("utf-8", "replace").splitlines():
                if "audio:" in raw:
                    return raw.strip()
    except OSError:
        return None
    return None


def cmd_audio_test(args: argparse.Namespace) -> int:
    """The link's speed for speech, with no speech service: the running
    debug app (`make dev`) sends a few seconds of test sound to the board
    as fast as the link takes it, and the board's report comes back as
    boop.log's `audio:` line, printed here."""
    from boopctl_lib.common import send_line

    state = Path(args.state_dir).expanduser() if args.state_dir else DEV_STATE
    log = state / "boop.log"
    start = log.stat().st_size if log.exists() else 0
    if why := send_line(args.socket or str(state / "boop.sock"), {"dev": "audio_test", "seconds": args.seconds}):
        print(why, file=sys.stderr)
        return 1
    deadline = time.time() + args.seconds + 20
    while time.time() < deadline:
        time.sleep(0.5)
        line = audio_line(log, start)
        if line:
            print(line)
            return 0
    print(f"no audio: line in {log} yet: is the app running with --debug, with a board on its link? "
          "Look for `audio test:` there", file=sys.stderr)
    return 1


def cmd_day(args: argparse.Namespace) -> int:
    """What Boop did in a day, and why, from debug mode's logs."""
    from boopctl_lib import day

    if args.file:
        paths = [Path(f).expanduser() for f in args.file]
    else:
        state = Path(args.state_dir).expanduser() if args.state_dir else EVERYDAY_STATE
        paths = day.launch_files(state)
        if not paths:
            print(f"boopctl day: no debug.jsonl in {state}. Boop writes it with --debug (make dev).", file=sys.stderr)
            return 1
    status, text = day.run(paths, args.date)
    print(text)
    return status


def a_date(text: str) -> str:
    try:
        return time.strftime("%Y-%m-%d", time.strptime(text, "%Y-%m-%d"))
    except ValueError:
        raise argparse.ArgumentTypeError(f"{text!r} isn't a date like 2026-09-28")


def build_sim() -> None:
    result = subprocess.run([str(PIO), "run", "-e", "native"], capture_output=True, text=True)
    if result.returncode != 0:
        sys.stderr.write(result.stdout[-4000:] + result.stderr[-2000:])
        raise DeviceError("building the native simulator failed")


def pick(names: list[str]) -> list[Path]:
    return [scenario.resolve(n) for n in names] if names else scenario.all_scenarios()


def sim_all(paths: list[Path]) -> tuple[int, dict[str, Path]]:
    """Plays scenarios in the native simulator. Returns (failures, scenario → shot dir)."""
    build_sim()
    failures, dirs = 0, {}
    for path in paths:
        out = SIM_OUT / "gel" / path.stem
        shutil.rmtree(out, ignore_errors=True)
        with Sim(str(SIM_PROGRAM)) as sim:
            failures += len(scenario.play(sim, path, out))
        dirs[path.stem] = out
    return failures, dirs


def cmd_sim(args: argparse.Namespace) -> int:
    paths = pick(args.scenario)
    failures, dirs = sim_all(paths)
    pins = {path.stem: scenario.pinned_shots(path) for path in paths}
    changed = pinned = 0
    for name, out in dirs.items():
        for png in sorted(out.glob("*.png")):
            if png.name.endswith(".diff.png"):
                continue
            golden = scenario.GOLDEN / name / png.name
            if png.stem not in pins[name]:
                print(f"taken {png} (not pinned)")
                continue
            pinned += 1
            if args.accept:
                golden.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(png, golden)
                print(f"accepted {golden.relative_to(REPO)}")
            elif not golden.exists():
                changed += 1
                print(f"NEW   {png} (no golden yet)")
            elif (n := diff(golden, png, png.with_suffix(".diff.png"))):
                changed += 1
                print(f"DIFF  {png}: {n} pixels differ from {golden.relative_to(REPO)}")
            else:
                print(f"same  {png}")
        # A golden whose shot isn't pinned would be kept but never compared.
        for golden in sorted((scenario.GOLDEN / name).glob("*.png")):
            if golden.stem in pins[name]:
                continue
            if args.accept:
                golden.unlink()
                print(f"removed {golden.relative_to(REPO)} (its shot isn't pinned)")
            else:
                changed += 1
                print(f"STALE {golden.relative_to(REPO)}: its shot isn't pinned")
    print(f"{len(dirs)} scenarios, {failures} expect failures, {pinned} pinned pictures, "
          f"{changed} new, changed or stale")
    return 1 if failures or changed else 0


MIRROR_SMOKE = ["states", "moods", "stream", "finish", "gestures"]


def cmd_mirror(args: argparse.Namespace) -> int:
    """The gel face's scenarios on the firmware's WebAssembly build, the Boop
    the Mac app shows on the screen and in its own windows
    (simulator/web/dist/boop-sim.js), under Node, and on the native
    simulator, each shot the same on both, pixel for pixel: MIRROR_SMOKE's
    five unless some are named or --all asks for every one. They are one
    source built twice, so five scenarios across the states, the faces, the
    work stream, a finish and the touches are enough to catch a build that
    differs; `boopctl run` checks the simulator's shots against the real
    board's. The page's build has no card here, so the simulator's is an
    empty one."""
    page = REPO / "simulator" / "web" / "dist" / "boop-sim.js"
    if not page.is_file():
        raise DeviceError(f"no {page.relative_to(REPO)}: build it with simulator/web/build.sh")
    programs: dict[str, str | list[str]] = {
        "native": str(SIM_PROGRAM), "mac": ["node", str(Path(__file__).with_name("wasm_board.mjs")), str(page)]}
    build_sim()
    failures = differ = shots = 0
    with tempfile.TemporaryDirectory() as card:
        os.environ["BOOP_SIM_CARD"] = card
        for path in pick(args.scenario or ([] if args.all else MIRROR_SMOKE)):
            out = {side: SIM_OUT / "mirror" / side / path.stem for side in programs}
            for side, program in programs.items():
                shutil.rmtree(out[side], ignore_errors=True)
                with Sim(program, name=f"the {side} board") as sim:
                    failures += len(scenario.play(sim, path, out[side]))
            for png in sorted(out["native"].glob("*.png")):
                theirs = out["mac"] / png.name
                n = diff(png, theirs, theirs.with_suffix(".diff.png")) if theirs.exists() else 1
                shots, differ = shots + 1, differ + bool(n)
                print(("same  " if not n else f"DIFF  ({n} px) ") + f"{theirs} vs {png}")
    print(f"{shots} shots, {failures} expect failures, {differ} differ between the simulator and the Boop the Mac app shows")
    return 1 if failures or differ or not shots else 0


# hello's fields that say which body it is and how it started, not what it
# can do: a board names itself, its firmware, its boot and its card's voice.
# Live speech too (`streams`): the frozen simulator has no speaker, so it names none.
HELLO_ITS_OWN = {"board", "boot", "fw", "id", "reset", "streams", "voice"}


def hello_differs(board: dict, sim: dict) -> list[str]:
    """Where a board's hello and the simulator's say different things about
    what the body can do (`kit`, `does`, `face`, `invites`, `pack`, and any
    field new to either): the Mac would treat the two differently."""
    return [f"hello's {key}: the board says {json.dumps(board.get(key))}, the simulator {json.dumps(sim.get(key))}"
            for key in sorted((board.keys() | sim.keys()) - HELLO_ITS_OWN) if board.get(key) != sim.get(key)]


def cmd_run(args: argparse.Namespace) -> int:
    failures = differ = 0
    with Device(args.port) as dev:
        dev.stand_up()
        paths = pick(args.scenario)
        _, sim_dirs = sim_all(paths)
        # What it can do, as it tells the Mac: the simulator's says the same.
        with Sim(str(SIM_PROGRAM)) as sim:
            said = hello_differs(dev.request({"t": "hello"}), sim.request({"t": "hello"}))
        for line in said:
            print(f"DIFF  {line}")
        try:
            for path in paths:
                out = RUN_OUT / "gel" / path.stem
                shutil.rmtree(out, ignore_errors=True)
                failures += len(scenario.play(dev, path, out))
                for png in sorted(out.glob("*.png")):
                    ref = sim_dirs[path.stem] / png.name
                    n = diff(ref, png, png.with_suffix(".diff.png"))
                    differ += bool(n)
                    print(("same  " if not n else f"DIFF  ({n} px) ") + f"{png} vs {ref}")
        finally:
            # Scenarios freeze the clock; the face moves again even after a
            # failure or Ctrl-C.
            dev.request({"t": "dbg.clock", "run": True})
    print(f"{len(paths)} scenarios, {failures} expect failures, {differ} pictures differ from the simulator, "
          f"{len(said)} of hello's fields")
    return 1 if failures or differ or said else 0


def frame_us(sample: dict) -> int:
    """How long a frame took: the push runs while the next frame draws (the
    gel's double buffer), so the longer of the two."""
    return max(sample["draw_us"], sample["push_us"])


# perf --scenes (internal/VERIFICATION.md §8): each scene's state, the
# message it repeats every 2 s (None for none: a `do`, or a BOOT tap for
# a poke; a list, each in turn), and the frames a second its slowest
# second must reach (None: reported only). A detailed expression and needs
# you may draw a little slower than working. A state's `calls` count two
# more each time it's sent, so the work stream's words keep falling.
WORKING = {"t": "state", "base": "working", "act": "terminal", "mood": "happy", "busy": 1}
STREAM = {**WORKING, "busy": 2, "todo": {"done": 3, "total": 7}, "calls": [[0, 0, "grep"], [1, 0, "edit +18"]]}
STREAM_CALLS = [do("call", a=i % 2, w=word, **{"as": gag})
                for i, (word, gag) in enumerate([("make", "bonk"), ("task", "helper"), ("done", "gather")])]
# Six of twenty agents: the top line, the title and the row, a request in
# the row's capsule, small Boops in every pose, and "+N".
AGENTS = {**WORKING, "busy": 4, "idle": 1, "calls": [[0, 0, "running the tests"], [1, 0, "reading the docs"]],
          "pips": "w0n1w2w3d-w1", "watch": 0, "who": "Typing anim",
          "pipn": ["", "Shipping", "Docs site", "Search", "Checkout", "Pricing"], "pipi": [11, 12, 13, 14, 15, 16],
          "crewn": 20}
PERF_SCENES = [
    ("working", WORKING, None, 30),
    ("agents", AGENTS, None, 30),
    ("stream", STREAM, STREAM_CALLS, None),
    ("attention", {**WORKING, "attn": {"id": 5000, "agent": "codex", "project": "perf"}}, None, 28),
    ("pokes", WORKING, {"t": "dbg.press", "ms": 100}, None),
    ("wounded", {**WORKING, "mood": "wounded"}, None, 28),
    ("asleep", {"t": "state", "base": "asleep", "mood": "happy"}, None, None),
    # At night: asleep with the night on its lids, and nothing worn.
    ("night", {"t": "state", "base": "asleep", "mood": "happy", "when": ["night"]}, None, None),
]
# Its other budgets: no frame over this long in working, and this much
# internal heap left at the least.
PERF_FRAME_MS = 50
PERF_HEAP_MIN = 50000


def profile_fields(line: bytes) -> dict[str, float] | None:
    """A `gel_profile` or `gel_parts` line's key=value fields as numbers,
    a latency's `P/M` as its worst; None for any other line."""
    text = line.decode(errors="replace").strip()
    if not text.startswith(("gel_profile ", "gel_parts ")):
        return None
    fields: dict[str, float] = {}
    for part in text.split()[1:]:
        key, _, value = part.partition("=")
        try:
            fields[key] = float(value.split("/")[-1])
        except ValueError:
            continue
    return fields


def frame_times(line: bytes) -> list[tuple[int, int]]:
    """A `gel_frames` line's frames, each its time from the one before and
    its drawing, in tenths of a ms; none for any other line."""
    text = line.decode(errors="replace").strip()
    if not text.startswith("gel_frames "):
        return []
    pairs = [part.partition("/")[::2] for part in text.split()[1:]]
    return [(int(gap), int(draw)) for gap, draw in pairs if gap.isdigit() and draw.isdigit()]


def frame_summary(frames: list[tuple[int, int]]) -> dict:
    """How long frames were, p50, p95 and the worst, in ms: from one to the
    next (`frame_ms`), and drawing (`draw_ms`)."""
    return {key: [nearest_rank([f[i] / 10 for f in frames], pct) for pct in (50, 95, 100)]
            for i, key in enumerate(("frame_ms", "draw_ms"))}


def perf_scenes(args: argparse.Namespace) -> int:
    """Plays each of PERF_SCENES for --seconds and averages the one-second
    samples a profiling build prints (amoled206_profile),
    the first of each scene left out as its change: frames a second, draw,
    push and the loop's wait, pixels sent, the face's stages, the least
    internal heap and PSRAM, DAC errors and the worst frame-to-frame time.
    Muted; with --sound, a `say` plays every 3 s wherever nothing needs you,
    for the DAC under load."""
    vol = 6 if args.sound else 0
    report: dict = {"seconds": args.seconds, "sound": args.sound, "scenes": {}}
    ok = True
    with Device(args.port) as dev:
        dev.request({"t": "dbg.reset"})
        dev.request({"t": "dbg.clock", "run": True})
        say = takes()[0].id if args.sound else None
        for name, state, repeat, fps_budget in PERF_SCENES:
            if args.only and name not in args.only:
                continue
            samples: list[dict[str, float]] = []
            frames: list[tuple[int, int]] = []
            start = time.monotonic()
            next_state = next_do = next_line = 0.0
            sends = repeats = 0
            while (elapsed := time.monotonic() - start) < args.seconds:
                if elapsed >= next_state:
                    sent = {**state, "vol": vol}
                    if "calls" in state:
                        sent["calls"] = [[slot, count + 2 * sends, word] for slot, count, word in state["calls"]]
                    dev.send(sent)
                    sends += 1
                    next_state += 2  # as the Mac repeats it
                if repeat and elapsed >= next_do:
                    message = repeat[repeats % len(repeat)] if isinstance(repeat, list) else repeat
                    if message["t"] == "do":
                        dev.send(message)
                    else:
                        dev.request(message)
                    repeats += 1
                    next_do += 2
                if say and "attn" not in state and elapsed >= next_line:
                    dev.send(do("react", say={"take": say}))
                    next_line += 3
                line = dev.read_line(time.monotonic() + 0.1)
                fields = profile_fields(line) if line else None
                if fields is None:
                    if line and len(samples) > 1:  # not the first second's, as below
                        frames += frame_times(line)
                    continue
                if line.startswith(b"gel_profile"):
                    samples.append(fields)
                elif samples:
                    samples[-1].update(fields)
            # The first second has the change in it, and the last may have
            # ended before its gel_parts line came.
            samples = [x for x in samples[1:] if "engine_us" in x]
            if not samples:
                raise DeviceError("no gel_profile lines: flash the amoled206_profile build")

            def mean(key: str) -> int:
                return round(sum(x.get(key, 0) for x in samples) / len(samples))

            scene = {"samples": len(samples), **frame_summary(frames),
                     "fps_mean": round(sum(x["fps_milli"] for x in samples) / len(samples) / 1000, 1),
                     "fps_min": round(min(x["fps_milli"] for x in samples) / 1000, 1),
                     **{k: mean(k) for k in ("draw_us", "push_us", "wait_us", "push_px", "engine_us", "sync_us",
                                             "body_us", "art_us", "layers_us", "props_us", "clear_us", "lane_us", "stream_us",
                                             "hands_us", "steps_x100")},
                     "frame_ms_max": max(x.get("frame_ms", 0) for x in samples),
                     "internal_min": min(x["internal_min"] for x in samples),
                     "psram_free_min": min(x["psram_free"] for x in samples),
                     "audio_write_errors": max(x["audio_write_errors"] for x in samples),
                     "fps_budget": fps_budget}
            scene["ok"] = ((fps_budget is None or scene["fps_min"] >= fps_budget)
                           and (name != "working" or scene["frame_ms_max"] <= PERF_FRAME_MS)
                           and scene["internal_min"] >= PERF_HEAP_MIN and scene["audio_write_errors"] == 0)
            ok = ok and scene["ok"]
            report["scenes"][name] = scene
        dev.send({**WORKING, "base": "idle", "vol": vol})
    report["ok"] = ok
    emit(report)
    return 0 if ok else 1


# perf --plays: what plays once rather than holds:
# the name, the state (sent again every second), what comes when, in seconds
# from its start (a `state` takes the place of the one sent again), and how
# long it runs. Nothing but the heap has a budget here: internal/VERIFICATION.md
# L2 gives frames a second only to working, needs you and a wounded face.
def _at(when: list[str], base: str = "idle", mood: str = "calm", **more) -> dict:
    fields = {"idle": 1} if base == "idle" else {"act": "terminal", "busy": 1}
    return {"t": "state", "base": base, "mood": mood, "when": when, **fields, **more}


DAY = ["day"]
ON_THE_DESK = _at(DAY, "working", "focused", calls=[[0, 1, "edit"]])


def _finish(state_mood: str = "happy", **args) -> tuple[dict, list]:
    return (_at(DAY, "working", state_mood),
            [(1, do("task_complete", outcome="success", mood=state_mood, **args))])


CARD = {"a": 0, "g": "claude", "k": "s", "t": "fixing the overflow", "d": "2 of 5, about 4 min left", "n": [2, 5],
        "at": [1, 1]}
LIST = [[12, "w", 0, "claude", "Fix the lane colours", "buddygotchi"], [13, "n", 1, "claude", "Shipping", "agenthooks"],
        [17, "w", 2, "claude", "Docs site", "buddygotchi"], [15, "w", 3, "codex", "dotfiles", ""],
        [16, "i", -1, "claude", "Prompt cache", "mellowharness"], [18, "w", 1, "codex", "Hero copy", "landing"]]

PERF_PLAYS: list[tuple[str, dict, list[tuple[float, dict]], int]] = [
    ("idle", _at(DAY), [], 15),
    # PERF_SCENES's, here too for a board a Mac is talking to.
    *[(name, state, [], 15) for name, state, repeat, _ in PERF_SCENES if repeat is None],
    ("stream", {k: v for k, v in STREAM.items() if k != "calls"}, [(2 * i, STREAM_CALLS[i % 3]) for i in range(8)], 16),
    # A work act: its low sign rising, then its result.
    ("act", {**ON_THE_DESK, "wact": ["tests", "running tests"]},
     [(8, {**ON_THE_DESK, "wact": ["tests", "pass", "p"]})], 12),
    # What Boop says, on the sign in its hands, over its desk and the row.
    ("sign", AGENTS, [(t, do("react", mood="happy", sign="almost there now")) for t in (2, 7)], 12),
    ("night-working", _at(["night", "tier3"], "working", "happy"), [], 15),
    ("bar", _at(DAY, xp=40), [(2, _at(DAY, xp=50))], 8),
    # Driven by dbg.imu and dbg.touch: this board can't be tilted by a tool.
    ("tilt", _at(DAY),
     [(1, {"t": "dbg.imu", "ax": -300, "ay": 0, "az": 954}), (5, {"t": "dbg.imu", "ax": 300, "ay": 0, "az": 954}),
      (9, {"t": "dbg.imu", "ax": 0, "ay": 0, "az": 1000}), (11, {"t": "dbg.imu", "off": True})], 12),
    ("lean", _at(DAY), [(1, {"t": "dbg.touch", "x": 160, "y": 120, "ms": 12000})], 14),
    # What comes and goes over the work: a tap on the body, an agent joining,
    # a card, a face's change, and the agents' list pulled up.
    ("touch", WORKING, [(t, {"t": "dbg.touch", "x": 160, "y": 120, "ms": 100}) for t in (2, 4, 6, 8)], 10),
    ("join", {**AGENTS, "pips": AGENTS["pips"][:10], "crewn": 5},
     [(t, AGENTS if t % 4 else {**AGENTS, "pips": AGENTS["pips"][:10], "crewn": 5}) for t in (2, 4, 6, 8)], 10),
    ("card", {**WORKING, "calls": [[0, 1, "grep"]]},
     [(t, {**WORKING, "calls": [[0, 1, "grep"]], **({"card": CARD} if t % 4 else {})}) for t in (2, 4, 6, 8)], 10),
    ("mood", WORKING, [(t, {**WORKING, "mood": MOODS[t // 2 % 2]}) for t in (2, 4, 6, 8)], 10),
    # Not AGENTS: with their pips it's past a message's 512 bytes, and dropped.
    ("list", {**WORKING, "busy": 5, "idle": 1, "list": LIST, "unlisted": 14},
     [(t, {"t": "dbg.touch", "x": 160, "y": 232, "to_x": 160, "to_y": 40, "ms": 320}) for t in (2,)], 10),
    # What goes by a fade: a finish a request cuts short, what's under the
    # list in the first of its way, the top line as another agent comes to the
    # front, and the lane's words as the row gives way to today's. And six
    # agents with a request put off, which has a small Boop of its own.
    ("cut", WORKING, [step for t in (1, 6) for step in (
        (t, do("task_complete", outcome="success", mood="happy", loops=3)),
        (t + 1.5, {**WORKING, "attn": {"id": 5100 + t, "agent": "codex", "project": "perf"}}),
        (t + 3.5, WORKING))], 11),
    ("nudge", AGENTS, [(t, {"t": "dbg.touch", "x": 160, "y": 232, "to_x": 160, "to_y": 200, "ms": 1500})
                       for t in (2, 5, 8)], 11),
    ("swipe", AGENTS, [step for t in (2, 4, 6, 8) for step in (
        (t, {"t": "dbg.touch", "x": 250, "y": 228, "to_x": 90, "to_y": 212, "ms": 400}),
        (t + 0.5, {**AGENTS, "watch": t // 2 % 2 * 2}))], 10),
    ("put-off", {**AGENTS, "pips": "w0l1w2w3d-w1"}, [], 14),
    ("words", AGENTS, [(t, AGENTS if t % 4 else {**WORKING, "today": [3, 45]}) for t in (2, 4, 6, 8)], 10),
    ("finish-little", *_finish(loops=1), 8),
    ("finish-confetti", *_finish(loops=2), 8),
    ("finish-gold", *_finish(loops=3), 10),
]


def clean_seconds(samples: list[dict]) -> list[dict]:
    """The samples a Mac's own message didn't touch: its state takes the
    face for the moment until the tool's next, and a change of mood
    and Doing together costs the next seconds too, so a sample that heard
    one goes, and the three after it, and the first, a reset's."""
    return [x for i, x in enumerate(samples)
            if i and not any(y.get("mac") for y in samples[max(0, i - 3):i + 1])]


def await_mac_state(dev: "Device", patience: float = 12.0) -> None:
    """Waits for a Mac on Bluetooth to send its keepalive, if one is there,
    so what starts next has about 10 s clear of it."""
    if dev.request({"t": "dbg.ping"}).get("ble") != "conn":
        return
    seen = dev.request({"t": "dbg.state"})["rx"]["state"]
    end = time.monotonic() + patience
    while time.monotonic() < end and dev.request({"t": "dbg.state"})["rx"]["state"] == seen:
        dev.listen(0.25)


def perf_plays(args: argparse.Namespace) -> int:
    """Plays each of PERF_PLAYS as it comes on a board, on the profiling
    build (amoled206_profile), muted, and reports every second: frames a
    second, the longest stages and the least internal heap, with no second
    left out, as the second a thing starts is what's asked. A Mac on
    Bluetooth can't be told to wait, so each play starts just after its
    keepalive, and `fps_min_clean` leaves out the seconds it spoke in
    (clean_seconds); `mac_states` counts them."""
    report: dict = {"plays": {}}
    ok = True
    plays = [play for play in PERF_PLAYS if not args.only or play[0] in args.only]
    with Device(args.port) as dev:
        dev.stand_up()
        mac = dev.request({"t": "dbg.ping"}).get("ble") == "conn"
        for name, state, steps, seconds in plays:
            await_mac_state(dev)
            dev.request({"t": "dbg.reset"})
            dev.request({"t": "dbg.clock", "run": True})
            before = dev.request({"t": "dbg.state"})["rx"]
            samples: list[dict[str, float]] = []
            frames: list[tuple[int, int]] = []
            sent_states = sent_dos = last_heard = 0
            start = time.monotonic()
            next_state, todo, holding = 0.0, list(steps), {**state, "vol": 0}
            while (elapsed := time.monotonic() - start) < seconds:
                while todo and elapsed >= todo[0][0]:
                    _, message = todo.pop(0)
                    if message["t"] == "state":
                        holding, next_state = {**message, "vol": 0}, elapsed
                    elif message["t"] == "do":
                        dev.send(message)
                        sent_dos += 1
                    else:
                        dev.request(message)
                if elapsed >= next_state:
                    dev.send(holding)
                    sent_states += 1
                    next_state += 1
                line = dev.read_line(time.monotonic() + 0.05)
                fields = profile_fields(line) if line else None
                if fields is None:
                    if line and len(samples) > 1:  # the first second has the reset in it
                        frames += frame_times(line)
                    continue
                if line.startswith(b"gel_profile"):
                    samples.append(fields)
                elif samples:
                    samples[-1].update(fields)
                    if not mac:  # asking costs the board a late frame
                        continue
                    rx = dev.request({"t": "dbg.state"})["rx"]
                    heard = rx["state"] - before["state"] - sent_states
                    samples[-1]["mac"] = heard > last_heard
                    last_heard = heard
            after = dev.request({"t": "dbg.state"})["rx"]
            if not samples:
                raise DeviceError("no gel_profile lines: flash the amoled206_profile build")

            clean = clean_seconds(samples)

            def most(key: str) -> int:
                # Over the worst second that's its own: a mean of a second's frames.
                return round(max(x.get(key, 0) for x in clean or samples))

            scene = {"fps_by_second": [round(x["fps_milli"] / 1000, 1) for x in samples],
                     "fps_min": round(min(x["fps_milli"] for x in samples) / 1000, 1),
                     "fps_min_clean": min((round(x["fps_milli"] / 1000, 1) for x in clean), default=None),
                     "seconds_clean": len(clean),
                     **frame_summary(frames),
                     "fps_mean": round(sum(x["fps_milli"] for x in samples) / len(samples) / 1000, 1),
                     **{k: most(k) for k in ("draw_us", "push_us", "wait_us", "push_px", "engine_us", "body_us", "art_us", "layers_us",
                                             "props_us", "clear_us", "lane_us", "stream_us", "behind_us", "front_us",
                                             "hands_us")},
                     "internal_min": min(x["internal_min"] for x in samples),
                     "psram_free": min(x["psram_free"] for x in samples),
                     "audio_write_errors": most("audio_write_errors"),
                     "mac_states": after["state"] - before["state"] - sent_states,
                     "mac_dos": after["do"] - before["do"] - sent_dos}
            budget = next((row[3] for row in PERF_SCENES if row[0] == name), None)
            scene["ok"] = (scene["internal_min"] >= PERF_HEAP_MIN and scene["audio_write_errors"] == 0
                           and (not budget or scene["fps_min_clean"] is None or scene["fps_min_clean"] >= budget))
            ok = ok and scene["ok"]
            report["plays"][name] = scene
        dev.request({"t": "dbg.imu", "off": True})
        dev.send({**WORKING, "base": "idle", "vol": 0})
    report["ok"] = ok
    emit(report)
    return 0 if ok else 1


def cmd_perf(args: argparse.Namespace) -> int:
    """Samples fps, frame time and heap once a second with the clock
    running. With --motion, it plays every animation in turn, one a second
    and each replacing the last, over the working face, so every sample is
    mid-motion. The board draws only when the picture changes, and the
    designs step a few times a second, so fps follows the design, and a
    second of a slow one draws only a few frames. So in motion it asks that
    the board drew in every second, and its frame time says how fast it
    draws: the larger of draw_us and push_us, since it sends a frame while
    it draws the next. Each animation is a `do` played `now`, so it replaces the last at
    once. With --scenes, perf_scenes instead."""
    if args.scenes:
        return perf_scenes(args)
    if args.plays:
        return perf_plays(args)
    samples = []
    working = {"t": "state", "base": "working", "busy": 1, "vol": 0}  # muted: a missing vol is 6
    with Device(args.port) as dev:
        dev.stand_up()
        simulated = dev.request({"t": "dbg.ping"}).get("sha") == "sim"
        dev.request({"t": "dbg.clock", "run": True})
        dev.send(working)
        start = time.monotonic()
        last_anim = -10.0
        i = 0
        while (elapsed := time.monotonic() - start) < args.seconds:
            if args.motion and elapsed - last_anim >= 1.0:
                dev.send(do(ANIMS[i % len(ANIMS)]))
                dev.send(working)
                last_anim, i = elapsed, i + 1
            dev.listen(1.0)
            samples.append(dev.vitals())
    fps = [s["fps"] for s in samples[1:]] or [0]  # the first second includes the start
    result = {
        "samples": len(samples),
        "fps_min": min(fps),
        "fps_mean": round(sum(fps) / len(fps), 1),
        "frame_ms_max": round(max(frame_us(s) for s in samples) / 1000, 1),
        # A simulator has no heap to report (its sha is "sim").
        "heap_min": None if simulated else min(s["heap_min"] for s in samples),
        "reset": restarted([s["up"] for s in samples]),
        "motion": args.motion,
    }
    moving = result["fps_min"] >= 1 and result["frame_ms_max"] <= 40  # VERIFICATION.md L2
    result["ok"] = ((not args.motion or moving) and (simulated or result["heap_min"] >= 60000)
                    and not result["reset"])
    emit(result)
    return 0 if result["ok"] else 1


# The latency budgets in ms, each kind's p95 and worst (internal/VERIFICATION.md
# §8): a press to the frame showing it, a tap's release to its poke, a
# `state` that changes the picture and a `do` as it plays, each to the first
# frame sent after it.
LATENCY_BUDGETS = {"press": (80, 100), "tap": (80, 80), "state": (100, 100), "do": (100, 100)}


def nearest_rank(values: list[float], pct: int) -> float:
    """The smallest value with at least pct% of them at or below it, as the
    device computes its p95 (app/latency.cpp)."""
    ordered = sorted(values)
    return ordered[max(0, (len(ordered) * pct + 99) // 100 - 1)] if ordered else 0


def clock_offset(dev: "Device", rng: random.Random, pings: int) -> tuple[float, float]:
    """The board's real ms (dbg.ping's `up`) less the host's, from the ping
    whose reply came back soonest: it waited least for the board's loop to
    read it, so the middle of its round trip is nearest the moment the
    board did. Returns the offset and its error bound, half that round
    trip, both in ms."""
    best: tuple[float, float] | None = None
    for _ in range(pings):
        sent = time.monotonic() * 1000
        up = dev.request({"t": "dbg.ping"})["up"]
        back = time.monotonic() * 1000
        if best is None or back - sent < best[0]:
            best = (back - sent, up - (sent + back) / 2)
        time.sleep(rng.uniform(0, 0.04))
    assert best is not None
    return best[1], best[0] / 2


def latency_stimulus(kind: str, i: int, rng: random.Random) -> dict:
    """One input or message whose way to the panel the board times: a BOOT
    tap or a touch on the body (each a press and then its tap, 100 ms later;
    one off the body neither dips nor pokes), the i-th
    `state`, each changing the mood from the last, or a reaction played `now`."""
    if kind == "boot":
        return {"t": "dbg.press", "ms": 100}
    if kind == "touch":
        return {"t": "dbg.touch", "x": rng.randint(100, 220), "y": rng.randint(70, 170), "ms": 100}
    if kind == "state":
        return {"t": "state", "base": "working", "busy": 1, "mood": MOODS[i % 2], "vol": 0}
    return do("notice")


def cmd_latency(args: argparse.Namespace) -> int:
    """Times how long the board takes from an input or a Mac message to
    the frame that shows it (dbg.latency; internal/VERIFICATION.md §8):
    BOOT taps, touches, mood changes and `do`s, each sent at a random moment
    of the board's frame, one at a time. The board stamps each when it reads
    it and when the frame that shows it has been sent. Pinging first gives
    the board's clock against this one, so a press, a state and a do count
    from when they were sent, their wait for the loop included; a tap counts
    from its release, which the board times itself. Every kind must meet its
    budget (LATENCY_BUDGETS) at the p95 and at worst."""
    rng = random.Random(args.seed)
    sends: dict[str, list[float]] = {k: [] for k in LATENCY_BUDGETS}
    device: dict[str, list[float]] = {k: [] for k in LATENCY_BUDGETS}
    lost = 0
    with Device(args.port) as dev:
        dev.stand_up()
        face = dev.request({"t": "hello"}).get("face", "gel")
        dev.request({"t": "dbg.reset"})
        dev.request({"t": "dbg.clock", "run": True})
        dev.send({"t": "state", "base": "working", "busy": 1, "mood": MOODS[1], "vol": 0})  # muted: taps poke
        time.sleep(1.0)  # the face settles into working
        offset, error = clock_offset(dev, rng, args.pings)
        dev.request({"t": "dbg.latency", "clear": True})
        seen = {k: 0 for k in LATENCY_BUDGETS}
        order = [k for _ in range(args.rounds) for k in ("boot", "touch", "state", "do")]
        rng.shuffle(order)
        states, touched = 0, 0.0
        for stimulus in order:
            kinds = ["press", "tap"] if stimulus in ("boot", "touch") else [stimulus]
            message = latency_stimulus(stimulus, states, rng)
            states += stimulus == "state"
            time.sleep(rng.uniform(0, 0.1))  # anywhere in the board's frame
            if stimulus == "touch":  # too soon after the last, it's that one's bounce (TouchGesture::kBounceMs)
                time.sleep(max(0.0, touched + 0.5 - time.monotonic()))
                touched = time.monotonic()
            sent = time.monotonic() * 1000
            if message["t"].startswith("dbg."):
                dev.request(message)
            else:
                dev.send(message)
            deadline = time.monotonic() + 2.0
            while True:
                time.sleep(0.05)
                reply = dev.request({"t": "dbg.latency"})
                if all(reply[k]["n"] > seen[k] for k in kinds) or time.monotonic() > deadline:
                    break
            for k in kinds:
                if reply[k]["n"] <= seen[k]:
                    lost += 1
                    continue
                seen[k] = reply[k]["n"]
                device[k].append(reply[k]["shown"] - reply[k]["at"])
                if k != "tap":  # a tap counts from its release, which the board times itself
                    sends[k].append(reply[k]["shown"] - (sent + offset))
        frame = dev.request({"t": "dbg.latency"})["frame"]
    result: dict = {"face": face, "rounds": args.rounds, "clock_offset_ms": round(offset, 1),
                    "clock_error_ms": round(error, 1), "lost": lost,
                    "frame": {"p95": frame["p95"], "max": frame["max"]}}
    ok = lost == 0
    for k, (p95_budget, max_budget) in LATENCY_BUDGETS.items():
        timed = sends[k] if k != "tap" else device[k]
        entry = {"n": len(timed), "p95": round(nearest_rank(timed, 95), 1), "max": round(max(timed, default=0), 1),
                 "device_p95": nearest_rank(device[k], 95), "device_max": max(device[k], default=0),
                 "budget": [p95_budget, max_budget]}
        entry["ok"] = bool(timed) and entry["p95"] <= p95_budget and entry["max"] <= max_budget
        ok = ok and entry["ok"]
        result[k] = entry
    result["ok"] = ok
    emit(result)
    return 0 if ok else 1


SOAK_PROJECTS = ["landing", "jetpack", "buddygotchi", "a-very-long-project-name", "notes"]


def soak_state(rng: random.Random, vol: int = 6) -> dict:
    """A realistic snapshot: sessions, sometimes something that needs you
    (a session waits one time in seven, so reactions mostly get to play)."""
    status = ["work"] * 3 + ["idle"] * 3 + ["wait"]
    sessions = [[rng.choice(["claude", "codex"]), rng.choice(SOAK_PROJECTS), rng.choice(status)]
                for _ in range(rng.randint(0, 8))]
    busy = sum(t[2] == "work" for t in sessions)
    wait = sum(t[2] == "wait" for t in sessions)
    msg = {"t": "state",
           "base": "working" if busy else rng.choice(["idle", "idle", "asleep"]),
           "mood": rng.choice(MOODS),
           "busy": busy, "vol": vol}
    if wait:
        waiting = next(t for t in sessions if t[2] == "wait")
        msg["attn"] = {"agent": waiting[0], "project": waiting[1], "more": wait - 1}
    return msg


def soak_say(rng: random.Random) -> dict:
    """A take by its id, now and then none (`{}`, which plays nothing)."""
    return {} if rng.random() < 0.1 else {"take": rng.choice(takes()).id}


def soak_do(rng: random.Random) -> dict:
    """An animation, a `say`, or both, which the soak doesn't wait on, each
    waiting in the queue for up to 5 s, as the Mac sends the brain's: a
    finish with its outcome and loops (1–3), another animation, a `say`."""
    name = rng.choice(ANIMS) if rng.random() < 0.7 else "react"
    args: dict = {}
    if name == "task_complete":
        args["outcome"] = rng.choice(OUTCOMES)
        args["loops"] = rng.randint(1, 3)
    if name == "react" or rng.random() < 0.4:
        args["say"] = soak_say(rng)
    return do(name, play="next", ttl=TTL_MS, **args)


def soak_reaction(rng: random.Random, call_id: int) -> dict:
    """A brain reaction, which the Mac waits on: a `say` in a mood's face,
    held for its loops (1–6, as the device takes them), waiting in the queue for
    up to 5 s, with an `id` the board answers with one `ended`
    (linkkit/SPEC.md §3–4)."""
    return do("react", id=call_id, play="next", ttl=TTL_MS,
              say=soak_say(rng), mood=rng.choice(MOODS), loops=rng.randint(1, 6))


def soak_input(rng: random.Random) -> dict:
    """BOOT presses and touches anywhere, short and long, the status strip
    included: each a tap on release, except a BOOT press held 400 ms or
    more, which is push-to-talk."""
    kind = rng.choice(["tap", "long_press", "touch", "long_touch"])
    if kind == "tap":
        return {"t": "dbg.press", "ms": 100}
    if kind == "long_press":
        return {"t": "dbg.press", "ms": rng.randint(500, 3000)}
    return {"t": "dbg.touch", "x": rng.randint(10, 310), "y": rng.randint(10, 235),
            "ms": 800 if kind == "long_touch" else 100}


def ended_report(ids: list[int], heard: list[dict], excused: int) -> dict:
    """How the board said the reactions it was sent ended, from each
    `ended`'s data (`common.ended`): each id exactly once (linkkit/SPEC.md
    §4). Done, cut or skipped are all answers: a reaction that waited too
    long behind another (`skipped (late)`) is one the Mac would have dropped
    too. A `do` the board never got has none, and an `ended` that lost
    bytes on the way back can't be read, so up to `excused` (messages lost
    either way) may be missing. A name the board doesn't play (`skipped
    (unknown)`) is a mismatch with its `hello.does`, and fails."""
    counts: dict[int, int] = {}
    hows: dict[str, int] = {}
    for m in heard:
        counts[m.get("id")] = counts.get(m.get("id"), 0) + 1
        how = str(m.get("how")) + (f" ({m['why']})" if m.get("why") else "")
        hows[how] = hows.get(how, 0) + 1
    sent = set(ids)
    missing = [i for i in ids if i not in counts]
    report = {"reactions": len(ids), "ended": len(heard), "ended_how": hows, "ended_missing": missing,
              "ended_twice": sorted(i for i, n in counts.items() if n > 1),
              "ended_unknown": sorted(i for i in counts if i not in sent),
              "names_unknown": hows.get("skipped (unknown)", 0)}
    report["ended_ok"] = (not report["ended_twice"] and not report["ended_unknown"] and not report["names_unknown"]
                          and len(missing) <= excused)
    return report


def heap_report(samples: list[dict]) -> dict:
    """The soak's heap and reset figures from its 5-second samples: the
    least heap after the first minute, at the end, and the drift between."""
    early = [s["heap_min"] for s in samples if s["t"] >= 60] or [samples[0]["heap_min"]]
    return {"samples": len(samples), "reset": restarted([s["up"] for s in samples]), "heap_min_start": early[0],
            "heap_min_end": samples[-1]["heap_min"], "heap_min_drift": early[0] - samples[-1]["heap_min"]}


def cmd_soak(args: argparse.Namespace) -> int:
    """Random, realistic traffic and inputs with the clock running, brain
    reactions with ids and loops among them, then checks for resets, a
    drifting heap minimum, stuck states, lost lines, audio errors and an
    `ended` for every reaction. --out is rewritten after every sample, and
    a soak cut short (the port lost, Ctrl-C) reports what it saw and fails.
    With --pipeline, the e2e fixtures on a loop through the headless app
    instead (J2's soak)."""
    if args.pipeline:
        from boopctl_lib import e2e

        return e2e.soak(Path(args.out or E2E_OUT), args.brain, args.port, args.minutes)
    rng = random.Random(args.seed)
    samples, glitches, ends, ids = [], [], [], []
    torn = [0]
    # Keyed by `t`, as dbg.state's `rx` counts them.
    sent = {"state": 0, "do": 0}

    def keep(extra: dict) -> None:
        """--out as it stands, so a soak cut short keeps what it saw."""
        if args.out and samples:
            Path(args.out).write_text(json.dumps({**heap_report(samples), **extra, "series": samples}, indent=1))

    with Device(args.port) as dev:
        dev.stand_up()
        start = time.monotonic()

        # The CH340 now and then drops bytes over a long run: a debug
        # request whose reply is lost is asked again once, and counted.
        def glitch(exc: Exception) -> None:
            glitches.append(f"{time.monotonic() - start:.0f} s: {exc}"[:160])

        dev.retries, dev.on_retry = 1, glitch

        def hear(msg: dict) -> None:
            """What comes unasked: each `ended`, and lines that came back torn."""
            if (end := ended(msg)) is not None:
                ends.append(end)
            elif msg.get("t") == "torn":
                torn[0] += 1

        dev.heard = hear

        def send(msg: dict) -> None:
            dev.send(msg)
            sent[msg["t"]] += 1

        dev.request({"t": "dbg.reset"})
        rx0 = dev.request({"t": "dbg.state"})["rx"]
        dev.request({"t": "dbg.clock", "run": True})
        next_ping = 0.0
        silent_until = 0.0
        state = soak_state(rng, args.vol)
        last_state = -100.0
        silence_done = False
        try:
            while (elapsed := time.monotonic() - start) < args.minutes * 60:
                r = rng.random()
                if not silence_done and elapsed > args.minutes * 30:
                    silent_until, silence_done = elapsed + 35, True  # once: the Mac goes away, "no app"
                if elapsed >= silent_until:
                    if r < 0.25:
                        state = soak_state(rng, args.vol)
                        send(state)
                        last_state = elapsed
                    elif r < 0.4:
                        send(soak_do(rng))
                    elif r < 0.5:
                        ids.append(len(ids) + 1)
                        send(soak_reaction(rng, ids[-1]))
                    elif r < 0.7:
                        dev.request(soak_input(rng))
                    if elapsed - last_state >= 10:
                        send(state)  # the Mac's 10 s snapshot
                        last_state = elapsed
                if elapsed >= next_ping:
                    samples.append({"t": round(elapsed, 1), **dev.vitals()})
                    keep({"partial": True})
                    next_ping = elapsed + 5
                dev.listen(rng.uniform(0.2, 1.5))
        except (DeviceError, OSError, KeyboardInterrupt) as exc:
            # The port went (unplugged, or the board reset) or Ctrl-C: what
            # it saw so far, never a pass.
            result = {**(heap_report(samples) if samples else {"samples": 0}),
                      "minutes_run": round((time.monotonic() - start) / 60, 1),
                      "interrupted": f"{type(exc).__name__}: {exc}"[:200], "ok": False}
            keep({"minutes_run": result["minutes_run"], "interrupted": result["interrupted"]})
            emit(result)
            return 1
        # Stuck? Calm snapshots must bring back the plain face once the
        # last press (held ≤ 3 s, then listening waits ≤ 8 s for a reply)
        # and the last `do` are over: one may wait 5 s in the queue, and a
        # reaction's face can hold 6 loops of a 9 s design.
        calm = {"t": "state", "base": "idle", "busy": 0, "vol": args.vol}
        settle_by = time.monotonic() + 75
        while True:
            send(calm)
            dev.listen(5)
            final = dev.request({"t": "dbg.state"})
            plain = final.get("screen") == "face" and final.get("moment") is None and final.get("expr") is None
            if plain or time.monotonic() > settle_by:
                break
        samples.append({"t": round(time.monotonic() - start, 1), **dev.vitals()})
        # Whatever reaction still plays is cut by the reset; its `ended`
        # comes with the reply.
        dev.request({"t": "dbg.reset"})
        dev.request({"t": "dbg.ping"})
    rx1 = final.get("rx", {})
    lost = {k: sent[k] - (rx1.get(k, 0) - rx0.get(k, 0)) for k in sent}
    result = {
        "minutes": args.minutes,
        **heap_report(samples),
        "final_screen": final.get("screen"),
        "final_moment": final.get("moment"),
        "final_expr": final.get("expr"),
        "answering": final.get("t") == "dbg.state",
        "sent": sent,
        "lost": lost,
        "audio_errors": final.get("audio", {}).get("out", {}).get("errors"),
        "link_glitches": glitches,
        "torn_lines": torn[0],
    }
    excused = lost["do"] + result["torn_lines"] + len(glitches)
    result.update(ended_report(ids, ends, excused))
    result["ok"] = (not result["reset"] and result["heap_min_drift"] <= 2048 and result["answering"]
                    and result["final_screen"] == "face" and result["final_moment"] is None
                    and result["final_expr"] is None and not result["audio_errors"] and result["ended_ok"])
    if args.out:
        Path(args.out).write_text(json.dumps({**result, "series": samples}, indent=1))
    emit(result)
    return 0 if result["ok"] else 1


def cmd_cam(args: argparse.Namespace) -> int:
    from boopctl_lib import cam

    camera = args.camera or cam.CAMERA
    with Device(args.port) as dev:
        if args.action == "frame":
            result = cam.frame(dev, args.usb, camera)
        elif args.action == "clip":
            if not args.name:
                raise DeviceError(f"cam clip needs a name: {', '.join(cam.CLIPS)}")
            result = cam.clip(dev, args.name, camera, args.seconds)
        else:
            result = cam.pattern(dev, camera)
    emit(result)
    return 0 if result["ok"] else 1


def cmd_e2e(args: argparse.Namespace) -> int:
    from boopctl_lib import e2e

    return e2e.main(Path(args.out), args.brain, args.port, args.fixture or None, args.clip, args.camera)


# Hearing and watching Boop by hand: takes and play drive the board over
# USB the way the Mac would, and read dbg.state to say whether it happened.
# The Mac app, if it's connected over Bluetooth, keeps sending its own
# `state` and can override these.


def show_begin(dev: Device, warn: bool = True) -> dict:
    """Lets the clock run (a scenario may have frozen it) and, with `warn`,
    warns when the Mac app is connected, since its next `state` wins. These
    commands poll dbg.state often, and the CH340 now and then drops a reply,
    so a debug request is retried once (Link.retries). Returns dbg.ping."""
    dev.retries = 1
    ping = dev.request({"t": "dbg.ping"})
    if warn and ping.get("ble") == "conn":
        print("boopctl: the Mac app is connected over Bluetooth and may override this; "
              "quit it for a clean run", file=sys.stderr)
    dev.request({"t": "dbg.clock", "run": True})
    return ping


def show_state(dev: Device, vol: int, base: str = "idle", attn: dict | None = None, mood: str = "happy") -> None:
    """A minimal `state`. Resent at least every 10 s, since the board shows
    "no app" after 30 s without one."""
    msg = {"t": "state", "base": base, "mood": mood, "vol": vol}
    if attn:
        msg["attn"] = attn
    dev.send(msg)


def play_say(dev: Device, say: dict) -> tuple[int, dict, bool]:
    """Plays one `say` on its own and waits up to 6 s for the board to
    finish it. Returns how many finished meanwhile (1 when it played),
    the last dbg.state, and whether the amp was on at any point."""
    before = dev.request({"t": "dbg.state"})["audio"]["out"]["lines"]
    dev.send(do("react", say=say))
    deadline = time.monotonic() + 6
    amp = False
    while True:
        st = dev.request({"t": "dbg.state"})
        amp |= st["amp"]
        if st["audio"]["out"]["lines"] > before or time.monotonic() > deadline:
            return st["audio"]["out"]["lines"] - before, st, amp
        time.sleep(0.05)


def check_take(dev: Device, t: Take) -> dict:
    """Plays one take and checks `audio.out` in dbg.state against it: the
    take, and the time the DAC took within 10% of the take's length (L2).
    Waits up to 6 s for it to finish."""
    finished, st, amp_seen = play_say(dev, {"take": t.id})
    out = st["audio"]["out"]
    played = finished > 0
    r = {"take": t.id, "text": t.text, "plan_ms": t.ms, "played": played,
         "got": {k: out[k] for k in ("take", "plan_ms", "out_ms", "wall_ms", "cut")} if played else None,
         "amp_on": amp_seen, "vol": st.get("vol")}
    r["ok"] = (finished == 1 and out["take"] == t.id
               and abs(out["plan_ms"] - t.ms) <= 1 and abs(out["out_ms"] - t.ms) <= 1
               and abs(out["wall_ms"] - t.ms) <= t.ms // 10 and not out["cut"] and amp_seen)
    return r


def line_row(r: dict) -> str:
    head = f"{'ok ' if r['ok'] else 'BAD'} {r['take']:16} {r['text']!r:22}"
    if not r["played"]:
        return f"{head} didn't play"
    wall = r["got"]["wall_ms"]
    return (f"{head} plan {r['plan_ms']:5} ms  dac {wall:5} ms  ({(wall - r['plan_ms']) * 100 / r['plan_ms']:+.1f}%)"
            f"  amp {'on' if r['amp_on'] else 'OFF'}" + (", cut short" if r["got"]["cut"] else ""))


def chosen_takes(only: str | None) -> list[Take]:
    """Every take, or with `only` those whose id starts with it, or whose
    text is it or has it as a word, in any case and without its dots and
    marks ("again", "nailed it", "sentence.", "borrowed.basta__sad")."""
    if not only:
        return list(takes())
    want = only.lower().strip(".?! ")
    picked = [t for t in takes() if t.id.startswith(only) or want == t.text.lower().strip(".?! ")
              or want in t.text.lower().replace(".", " ").replace("?", " ").replace("!", " ").split()]
    if not picked:
        raise DeviceError(f"no take's id or text matches {only!r}")
    return picked


def cmd_takes(args: argparse.Namespace) -> int:
    """For hearing Boop by hand, and L2's voice check: every take (or those
    --only picks) in turn on its own, each checked with check_take. Then
    checks that a muted take moves the mouth and plays nothing.
    --board-volume and --levels play one take instead (take_at_board_volume,
    take_levels)."""
    chosen = chosen_takes(args.only)
    if args.levels:
        return take_levels(args, chosen[0])
    if args.board_volume:
        return take_at_board_volume(args, chosen[0])
    results = []
    with Device(args.port) as dev:
        show_begin(dev)
        for t in chosen:
            show_state(dev, args.vol)
            r = check_take(dev, t)
            results.append(r)
            if not args.json:
                print(line_row(r), flush=True)
            time.sleep(args.gap)
        # Muted: the mouth still moves, the DAC stays off.
        show_state(dev, 0)
        before = dev.request({"t": "dbg.state"})["audio"]["out"]["lines"]
        dev.send(do("react", say={"take": chosen[0].id}))
        mouth = dev.request({"t": "dbg.state"})["audio"]["playing"]
        time.sleep(chosen[0].ms / 1000 + 1.5)
        st = dev.request({"t": "dbg.state"})
        muted = {"mouth_moved": mouth, "lines_played": st["audio"]["out"]["lines"] - before, "amp": st["amp"]}
        show_state(dev, args.vol)
    walls = [abs(r["got"]["wall_ms"] - r["plan_ms"]) * 100 / r["plan_ms"] for r in results if r["played"]]
    summary = {"takes": len(results), "passed": sum(r["ok"] for r in results),
               "worst_wall_error_pct": round(max(walls), 1) if walls else None, "muted": muted,
               "ok": all(r["ok"] for r in results) and muted["mouth_moved"] and not muted["lines_played"]}
    emit({"results": results, **summary} if args.json else summary)
    return 0 if summary["ok"] else 1


def take_at_board_volume(args: argparse.Namespace, t: Take) -> int:
    """One take. It sends no `state`, so it plays at whatever volume the
    board already has: the Mac app's, when it's connected, for trying the
    app's volume setting."""
    with Device(args.port) as dev:
        mac = show_begin(dev, warn=False).get("ble") == "conn"
        st = dev.request({"t": "dbg.state"})
        vol = st.get("vol")
        print(f"volume {vol} ({'the Mac app' if mac else 'the last `state` the board got; the Mac app is not connected'})")
        why = "muted (volume 0)" if vol == 0 else "something needs you" if st["attn"] else None
        if why:
            print(f"not playing: the board is {why}, so it won't speak")
            return 1
        r = check_take(dev, t)
    print(line_row(r))
    return 0 if r["ok"] else 1


def take_levels(args: argparse.Namespace, t: Take) -> int:
    """The same take at each level in turn, round after round, for
    comparing by ear, and whether the board played each one in full."""
    missed = 0
    with Device(args.port) as dev:
        show_begin(dev)
        for i in range(args.rounds):
            for vol in args.levels:
                show_state(dev, vol)
                finished, st, _ = play_say(dev, {"take": t.id})
                out = st["audio"]["out"] if finished else None
                missed += out is None or out["cut"]
                print(f"round {i + 1} vol {vol:2} {t.text!r}: "
                      + (f"played {out['out_ms']} ms" + (", cut short" if out["cut"] else "") if out else "didn't play"),
                      flush=True)
                time.sleep(args.gap)
    return 1 if missed else 0


def cmd_play(args: argparse.Namespace) -> int:
    """One thing the Mac can make the board do, checked through dbg.state:
    an animation from the set, --loops times, with --take
    a take over it (from the design's voice window), as a `do` played `now`
    so it replaces whatever plays; `needs`, a fake "needs you"
    (play_needs); or the bring-up `pattern`. `cheer` is the older name of
    task_complete's success, which the device no longer knows: it's sent
    by today's."""
    if (args.take or args.loops or args.outcome or args.variant) and args.what in ("needs", "pattern"):
        raise DeviceError(f"play {args.what} takes no --take, --loops, --outcome or --variant")
    if args.what == "cheer" and args.outcome == "failure":
        raise DeviceError("cheer is task_complete's success: play task_complete --outcome failure")
    # Checked here, not by argparse: reading the voice file to list the
    # choices would stop every command, --help included, without one.
    if args.take and take(args.take) is None:
        raise DeviceError(f"no take {args.take!r} in the voice file (`boopctl takes` lists them)")
    if args.what == "pattern":
        with Device(args.port) as dev:
            dev.request({"t": "dbg.pattern"})
        print("pattern: showing until the next state")
        return 0
    if args.what == "needs":
        return play_needs(args)
    with Device(args.port) as dev:
        show_begin(dev)
        show_state(dev, args.vol, base=args.base, mood=args.mood)
        name = OLD_ANIMS.get(args.what, args.what)
        facts = {key: getattr(args, key) for key in ("loops", "variant", "outcome") if getattr(args, key)}
        if args.what == "cheer":
            facts["outcome"] = "success"
        if args.take:
            facts["say"] = {"take": args.take}
        dev.send(do(name, **facts))
        moment = dev.request({"t": "dbg.state"}).get("moment")
    ok = bool(moment) and moment.get("anim") == name
    print(f"{args.what}: " + (f"playing variation {moment.get('variant')}, {moment['left_ms']} ms" if ok
                              else f"not playing ({moment})")
          + (f", saying {take(args.take).text!r}" if args.take else ""))
    return 0 if ok else 1


def play_needs(args: argparse.Namespace) -> int:
    """Holds a "needs you" for a while: its performance
    with knocks and the ding, amber at half, the face turned to you. Prints
    what the board shows and whether the ding was sent, then
    clears it, and the face blends back. Ctrl-C clears it early."""
    attn = {"agent": args.agent, "project": args.project, "more": args.more}
    alert = ding = None
    with Device(args.port) as dev:
        show_begin(dev)
        start = time.monotonic()
        resend = None
        shown = False
        try:
            while (now := time.monotonic()) - start < args.seconds:
                if resend is None or now >= resend:
                    show_state(dev, args.vol, attn=attn, mood=args.mood)
                    resend = now + 10
                if ding is None and now - start < 8:
                    st = dev.request({"t": "dbg.state"})
                    alert = st.get("alert")
                    if ((st.get("audio") or {}).get("fx") or {}).get("last") == "alertDing":
                        ding = now - start
                    if not shown and now - start >= 0.3:
                        print(f"{now - start:6.1f} s  screen {st['screen']}  led {st['led']}  bl {st['bl']}", flush=True)
                        shown = True
                time.sleep(0.25)
        except KeyboardInterrupt:
            pass
        finally:
            show_state(dev, args.vol, mood=args.mood)
    print("alert: " + ("started" if alert is not None else "not started"))
    print("ding: " + (f"sent at {ding:.1f} s" if ding is not None else "not sent"))
    print("cleared: Boop goes back to idle")
    return 0 if alert is not None and ding is not None else 1


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog="boopctl", description="Talk to the Boop board over USB (internal/VERIFICATION.md §2).")
    parser.add_argument("--port", help="serial port (default: $BOOP_PORT or the first /dev/cu.usbserial-*, /dev/cu.wchusbserial* or /dev/cu.usbmodem*)")
    sub = parser.add_subparsers(dest="command", required=True, metavar="command")
    sub.add_parser("ping", help="firmware version, uptime, heap, fps, link").set_defaults(func=cmd_ping)
    p = sub.add_parser("board", help="who has the board now and what was last flashed on it; "
                                     "`board hold -- CMD` keeps it through CMD (a flash, a test, a flash back)")
    p.add_argument("action", nargs="?", choices=["hold"], help="hold: run CMD holding the board's lock")
    p.add_argument("cmd", nargs=argparse.REMAINDER, help="with hold: the command, after --")
    p.add_argument("--last", type=int, default=8, metavar="N", help="how many uploads to list (default 8)")
    p.set_defaults(func=cmd_board)
    sub.add_parser("state", help="the device's own view of itself").set_defaults(func=cmd_state)
    p = sub.add_parser("factory", help="a board's factory test, pass or fail: firmware, restart, card, voice, Bluetooth "
                                       "and memory, then the screen, speaker and touch, asked of a person")
    p.add_argument("--auto", action="store_true", help="only what a machine can check; ask nothing")
    p.set_defaults(func=cmd_factory)
    p = sub.add_parser("shot", help="screenshot the device's canvas")
    p.add_argument("--out", default=str(checkout_tmp("boop-shot") / "shot.png"),
                   help="where the PNG goes (default: this checkout's /tmp/boop-shot/<checkout>/shot.png)")
    p.set_defaults(func=cmd_shot)
    p = sub.add_parser("send", help="send one protocol message; a dbg.* request prints the reply")
    p.add_argument("message", help="""JSON, e.g. '{"t":"dbg.press","ms":100}' or '{"t":"dbg.clock","run":true}'""")
    p.set_defaults(func=cmd_send)
    vol = {"type": int, "choices": range(1, 11), "default": 6, "metavar": "1-10", "help": "volume (default 6)"}
    p = sub.add_parser("play", help="play an animation (with --take, a take over it), a fake needs-you "
                                    "with its ding, or the bring-up pattern")
    p.add_argument("what", choices=ANIMS + list(OLD_ANIMS) + ["needs", "pattern"],
                   help=", ".join(ANIMS) + " (or the older cheer, task_complete's success); "
                        "needs; pattern")
    p.add_argument("--take", metavar="ID",
                   help="a take over it, by id (`boopctl takes` lists them)")
    p.add_argument("--loops", type=int, choices=range(1, 7), metavar="1-6",
                   help="how many times the animation's design plays (the device reads none as 1)")
    p.add_argument("--variant", type=int, choices=range(1, 10), metavar="1-9",
                   help="which variation; the device picks one that fits when it's none or doesn't fit")
    p.add_argument("--outcome", choices=OUTCOMES, help="task_complete: the turn's result")
    p.add_argument("--base", choices=["idle", "working", "asleep"], default="idle")
    p.add_argument("--mood", choices=MOODS, default="happy", help="the mood the state carries (default happy)")
    p.add_argument("--vol", **vol)
    p.add_argument("--seconds", type=float, default=10, help="needs: how long to hold it (default 10)")
    p.add_argument("--agent", choices=["claude", "codex"], default="claude", help="needs: who asks")
    p.add_argument("--project", default="boopctl", help="needs: the project shown")
    p.add_argument("--more", type=int, default=0, help="needs: how many more are waiting")
    p.set_defaults(func=cmd_play)
    p = sub.add_parser("takes", help="play and check every take, or those --only picks, one after another; "
                                     "then check mute (L2)")
    p.add_argument("--only", metavar="TEXT", help="takes whose id starts with this, or whose text has it (any case)")
    p.add_argument("--vol", **vol)
    p.add_argument("--gap", type=float, default=0.8, help="seconds between takes (default 0.8)")
    p.add_argument("--json", action="store_true", help="every take's result as JSON")
    how = p.add_mutually_exclusive_group()
    how.add_argument("--board-volume", action="store_true",
                     help="the first take at the volume the board has (the Mac app's), sending no state")
    how.add_argument("--levels", nargs="+", type=int, choices=range(1, 11), metavar="LEVEL",
                     help="compare volumes by ear: the first take at each level in turn, --rounds times")
    p.add_argument("--rounds", type=int, default=6, help="with --levels (default 6)")
    p.set_defaults(func=cmd_takes)
    p = sub.add_parser("card", help="copy the voice file onto the board's microSD card over USB, unless it has it; "
                                    "goes on where a cut-off copy stopped; about 11 KB/s, so minutes, where a card "
                                    "reader takes seconds (copy the file to the card's boop/voice.bin)")
    p.add_argument("--voice", default=str(VOICE_FILE), metavar="FILE",
                   help="the voice file (default: the character pack's voice/voice.bin)")
    p.add_argument("--force", action="store_true", help="copy even when the card has this version")
    p.add_argument("--fresh", action="store_true", help="start again rather than go on from an earlier copy")
    p.set_defaults(func=cmd_card)
    p = sub.add_parser("sim", help="play scenarios in the simulator and compare with the goldens (L1)")
    p.add_argument("scenario", nargs="*", help="names or paths (default: all)")
    p.add_argument("--accept", action="store_true", help="copy the pinned pictures into the goldens, and remove any golden whose "
                                                          "shot isn't pinned (after looking!)")
    p.set_defaults(func=cmd_sim)
    p = sub.add_parser("mirror", help="play the gel scenarios on the Boop the Mac app shows and on the simulator, "
                                      "and check every shot is the same, pixel for pixel")
    p.add_argument("scenario", nargs="*", help="names or paths (default: five, MIRROR_SMOKE)")
    p.add_argument("--all", action="store_true", help="every gel scenario, not the five")
    p.set_defaults(func=cmd_mirror)
    p = sub.add_parser("run", help="play scenarios on the device and compare with the simulator (L2)")
    p.add_argument("scenario", nargs="*", help="names or paths (default: all)")
    p.set_defaults(func=cmd_run)
    p = sub.add_parser("perf", help="sample fps, frame time and heap; --motion keeps the face moving; --scenes "
                                    "profiles each scene on a profiling build")
    p.add_argument("--seconds", type=int, default=30, help="in all, or with --scenes each scene's (default 30)")
    how = p.add_mutually_exclusive_group()
    how.add_argument("--motion", action="store_true")
    how.add_argument("--scenes", action="store_true",
                     help="the amoled206_profile build's timings, scene by scene, against their budgets")
    how.add_argument("--plays", action="store_true",
                     help="the amoled206_profile build's timings, second by second, through what plays once")
    p.add_argument("--only", nargs="*", help="with --plays or --scenes: these, not all")
    p.add_argument("--sound", action="store_true", help="with --scenes: a `say` every 3 s, for the DAC under load")
    p.set_defaults(func=cmd_perf)
    p = sub.add_parser("latency", help="time inputs and Mac messages to the frame that shows them, against "
                                       "their budgets")
    p.add_argument("--rounds", type=int, default=20, help="BOOT taps, touches, states and pokes, each (default 20)")
    p.add_argument("--pings", type=int, default=40, help="pings to find the board's clock (default 40)")
    p.add_argument("--seed", type=int, default=1)
    p.set_defaults(func=cmd_latency)
    p = sub.add_parser("soak", help="random realistic traffic and inputs; checks resets, leaks, stuck states "
                                    "(--pipeline: the e2e fixtures on a loop)")
    p.add_argument("--minutes", type=float, default=20)
    p.add_argument("--seed", type=int, default=1)
    p.add_argument("--out", help="write the result as JSON here (--pipeline: a directory, default this checkout's "
                                 "/tmp/boop-e2e-out/<checkout>)")
    p.add_argument("--pipeline", action="store_true",
                   help="through the headless app: hooks, a tap between rounds, then a quiet minute (J2)")
    p.add_argument("--brain", default="scripted", choices=["scripted", "rules"],
                   help="with --pipeline: the headless app's brain (default: scripted)")
    p.add_argument("--vol", type=int, default=6, choices=range(0, 11), metavar="0-10",
                   help="the volume every state carries (default 6); 1 keeps a night run quiet")
    p.set_defaults(func=cmd_soak)
    p = sub.add_parser("e2e", help="the pipeline check: hooks → headless app → bridge → board (L4)")
    p.add_argument("--brain", default="scripted", choices=["scripted", "rules"],
                   help="the headless app's brain: scripted answers every pass the same way; rules is the real one "
                        "(default: scripted)")
    p.add_argument("--out", default=str(E2E_OUT),
                   help="results, logs and screenshots (default: this checkout's /tmp/boop-e2e-out/<checkout>)")
    p.add_argument("fixture", nargs="*", help="paths under internal/app/Tests/Fixtures/hooks/e2e (default: all three)")
    p.add_argument("--clip", action="store_true",
                   help="first film a 10 s Claude session on the webcam (authorised runs only; §6)")
    p.add_argument("--camera", help="with --clip: the camera id (default: $BOOP_CAMERA or the built-in one)")
    p.set_defaults(func=cmd_e2e)
    p = sub.add_parser("cam", help="webcam helpers (opt-in; internal/VERIFICATION.md §6)")
    p.add_argument("action", choices=["frame", "pattern", "clip"])
    p.add_argument("name", nargs="?", help="clip: idle, needs_you, cheer or tap")
    p.add_argument("--seconds", type=int, default=8, help="clip length, at most 10")
    p.add_argument("--usb", default="left", choices=["bottom", "right", "top", "left"],
                   help="where USB-C is in the camera's view (frame only); left means upright")
    p.add_argument("--camera", help="the camera id, from internal/tools/webcam/webcam.sh list "
                                    "(default: $BOOP_CAMERA or the built-in one)")
    p.set_defaults(func=cmd_cam)
    p = sub.add_parser("dash", help="the live dashboard: Boop now with its face, talk and growth, and its "
                                    "mood and memory, the rules' Moments and the brain's side by side, from "
                                    "debug.jsonl; keys force a mood or a Moment, dream now or preview a dream, or preview a look")
    p.add_argument("--state-dir", help="the app's state directory, where Boop --debug writes debug.jsonl "
                                       "(default: the everyday app's, ~/Library/Application Support/Boop)")
    p.add_argument("--socket", help="the app's hook socket (default: STATE-DIR/boop.sock)")
    p.set_defaults(func=cmd_dash)
    p = sub.add_parser("audio-test", help="the link's speed for speech: the running debug app (make dev) sends "
                                          "test sound to the board, and the board's report is printed "
                                          "(audio: KB in S, KB/s, underruns)")
    p.add_argument("--seconds", type=float, default=5, help="how much test sound (0.5-8 s, default 5)")
    p.add_argument("--state-dir", help="the app's state directory (default: make dev's, "
                                       "~/Library/Application Support/Boop-dev)")
    p.add_argument("--socket", help="the app's hook socket (default: STATE-DIR/boop.sock)")
    p.set_defaults(func=cmd_audio_test)
    p = sub.add_parser("day", help="what Boop did in a day, and why, by the hour: from debug.jsonl and the "
                                   "earlier launches' debug.<n>.jsonl")
    p.add_argument("--state-dir", help="the app's state directory (default: the everyday app's, "
                                       "~/Library/Application Support/Boop)")
    p.add_argument("--date", type=a_date, help="the local day, YYYY-MM-DD (default: the newest line's)")
    p.add_argument("file", nargs="*", help="read these debug logs instead, oldest launch first")
    p.set_defaults(func=cmd_day)
    return parser


def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    try:
        return args.func(args)
    except (DeviceError, FileNotFoundError) as exc:
        print(f"boopctl: {exc}", file=sys.stderr)
        return 2
