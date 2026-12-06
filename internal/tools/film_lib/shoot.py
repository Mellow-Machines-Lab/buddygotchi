"""The shoot: the demo on a real board, for a camera. The board plays the
script as it plays any demo, this terminal prints what the agent's steps
would, in step with it, and a touch the script marks `real` waits for
your own finger. Then it asks for another take."""
from __future__ import annotations

import os
import subprocess
import sys
import tempfile
import time
from pathlib import Path

from boopctl_lib.common import REPO

from film_lib.script import demos_tool, lines_of


def paint(text: str, colour) -> str:
    return text if not colour else f"\x1b[38;2;{colour[0]};{colour[1]};{colour[2]}m{text}\x1b[0m"


def take(tool, demo, board: str) -> int:
    """One take: the app plays the script on the board, and the terminal
    follows the step the app says is due."""
    state = Path(tempfile.mkdtemp(prefix="boop-shoot.", dir="/tmp"))
    cursor = state / "demo-cursor"
    log = open(state / "app.log", "w")
    app = subprocess.Popen([str(tool.BOOP), "--headless", "--state-dir", str(state), "--link", board, "--no-open",
                            "--name", tool.creature(demo.pack), "--demo", str(demo.path), "--shoot"],
                           cwd=REPO, env=dict(os.environ, BOOP_CHARACTER=str(tool.CHARACTERS / demo.pack)),
                           stdout=log, stderr=subprocess.STDOUT)
    sys.stdout.write("\x1b[2J\x1b[H\x1b[38;2;110;118;132mclaude code  ~/app\x1b[0m\n\n")
    sys.stdout.flush()
    begun, ended = -1, -1  # the last step whose first lines, and whose last lines, are printed

    def show(lines) -> None:
        for text, colour in lines:
            print(paint(text, colour), flush=True)

    try:
        while True:
            try:
                due = int(cursor.read_text())
            except (OSError, ValueError):
                due = -1
            over = app.poll() is not None
            reached = len(demo.steps) if over else due
            while begun < min(reached, len(demo.steps) - 1) or ended < min(reached, len(demo.steps)) - 1:
                if ended < begun and ended < reached - 1:
                    ended += 1
                    show(lines_of(demo.steps[ended])[1])
                elif begun < min(reached, len(demo.steps) - 1):
                    begun += 1
                    show(lines_of(demo.steps[begun])[0])
                else:
                    break
            if over or due >= len(demo.steps):
                break
            time.sleep(0.03)
        app.wait(timeout=30)
        return app.returncode or 0
    except subprocess.TimeoutExpired:
        app.terminate()
        return 0
    except KeyboardInterrupt:
        app.terminate()
        return 130
    finally:
        log.close()


def shoot(name: str, board: str | None, once: bool) -> int:
    tool = demos_tool()
    demo = tool.find(name)
    tool.build_app()
    bridge = None
    if not board:
        socket = os.path.join(tempfile.gettempdir(), "linkkit-bridge.sock")
        if not os.path.exists(socket):
            print("boopfilm: starting the USB bridge (quit the Boop app first, so only one app talks to the board)")
            bridge = subprocess.Popen([str(tool.BRIDGE), "--socket", socket])
            if not tool.wait_for(Path(socket), 10):
                bridge.terminate()
                return 1
        board = f"usb:{socket}"
    if not board.startswith("usb:"):
        sys.exit("boopfilm: --board is usb:SOCKET")
    real = [s for s in demo.steps if s.get("real")]
    try:
        while True:
            print(f"\n{demo.title}. " + (f"Your own touch: {', '.join(s.get('pose', s['you']) for s in real)}. "
                                          "The script waits for it." if real else "No touch of yours in this one."))
            for n in (3, 2, 1):
                print(f"  {n}", flush=True)
                time.sleep(1)
            status = take(tool, demo, board)
            if status or once:
                return 0 if status == 130 else status
            try:
                if input("\nAgain? (return for another take, q to stop) ").strip().lower().startswith("q"):
                    return 0
            except (EOFError, KeyboardInterrupt):
                return 0
    finally:
        if bridge:
            bridge.terminate()
