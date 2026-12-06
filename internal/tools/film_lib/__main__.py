"""boopfilm: films a demo (characters/DEMOS.md, Film it).

    boopfilm animatic NAME [-o FILE.mp4]   the demo as a rough video, from the simulator's frames
    boopfilm stills NAME [-o DIR]          a slide for each of its still steps
    boopfilm shoot NAME [--board usb:SOCKET] [--once]
                                           the demo on a board, for a camera, with its terminal
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

from boopctl_lib.common import REPO

from film_lib.script import Film, recorded


def main() -> int:
    parser = argparse.ArgumentParser(prog="boopfilm", description=__doc__.split("\n\n")[0])
    sub = parser.add_subparsers(dest="command", required=True)
    for name in ("animatic", "stills"):
        p = sub.add_parser(name)
        p.add_argument("name", help="the demo: NAME, or PACK/NAME")
        p.add_argument("-o", "--out", help="where it goes (.build/film/)")
    p = sub.add_parser("shoot")
    p.add_argument("name", help="the demo: NAME, or PACK/NAME")
    p.add_argument("--board", help="usb:SOCKET, a bridge's socket (starts a bridge if there's none)")
    p.add_argument("--once", action="store_true", help="one take, then stop")
    args = parser.parse_args()

    if args.command == "shoot":
        from film_lib.shoot import shoot
        return shoot(args.name, args.board, args.once)

    from film_lib import draw
    from film_lib.frames import frames
    demo, recording = recorded(args.name)
    film = Film(demo, recording)
    pictures = frames(demo.name, recording, film.end)
    if args.command == "animatic":
        draw.animatic(film, pictures, Path(args.out) if args.out else REPO / ".build" / "film" / f"{demo.name}.mp4")
    else:
        draw.stills(film, pictures, Path(args.out) if args.out else REPO / ".build" / "film" / demo.name)
    return 0


if __name__ == "__main__":
    sys.exit(main())
