"""Collect a Windows source kit from a compiled simulator and the checkout."""

import argparse
import json
import shutil
from pathlib import Path
from tempfile import TemporaryDirectory

from voices import _KIND, _available


_ROOT = Path(__file__).resolve().parents[2]
_HOST = ("boop.py", "classic.py", "agenda.py", "voices.py", "outlook_graph.py",
         "requirements.txt", "README.md", "Start Boop.cmd")
_WEB = ("boop-simulator.js", "crew-agenda.js", "crew.js", "crew-row.js",
        "crew-auto.js", "crew-motion.js")
_DIST = ("boop-sim.js", "boop-sim.wasm", "notifications.json", "notifications.bin", "CJK-OFL.txt")

_NOTICES = """

## Boop for Windows

This kit uses the simulator's hosted WebAssembly build and the device side
of LinkKit. The ESP32 platform and test libraries are not included. The
notification bank carries 19 fixed lines made with ElevenLabs and processed
for Boop. Python dependencies are installed separately.

The bitmap fonts use the SIL Open Font License 1.1. See [web/CJK-OFL.txt](web/CJK-OFL.txt)
for its full text and the credits for the GNU Unifont subset. Geist Mono
is copyright (c) 2023 Vercel, in collaboration with basement.studio.

The following components also use the [MIT license](LICENSE).

* LinkKit device library — Copyright (c) 2026 Mellow Machines Lab
* ArduinoJson — Copyright © 2014-2026, Benoit BLANCHON
* Emscripten runtime — Copyright (c) 2010-2014 Emscripten authors
* Node.js path functions — Copyright Joyent, Inc. and other Node contributors. All rights reserved.
* musl libc — Copyright © 2005-2020 Rich Felker, et al.
"""


def _check_web(web):
    with (web / "boop-sim.wasm").open("rb") as wasm:
        if wasm.read(8) != b"\0asm\x01\0\0\0":
            raise ValueError("Expected a compiled Boop WebAssembly module")
    index = json.loads((web / "notifications.json").read_text(encoding="utf-8"))
    size = (web / "notifications.bin").stat().st_size
    if (_available(index) != _KIND.keys()
            or any(set(row) != {"kind", "id", "explicit", "length", "offset"} for row in index)
            or sum(row["length"] for row in index) != size
            or max(row["offset"] + row["length"] for row in index) != size):
        raise ValueError("Build the complete notification bank and its matching index first")


def package(dist: Path, out: Path, root: Path = _ROOT):
    """Copy only shipped files, with no profiles, cached credentials or build metadata."""
    if out.is_symlink() or (out.exists() and (not out.is_dir() or any(out.iterdir()))):
        raise ValueError("Choose a new or empty output folder")
    root, dist = root.resolve(), dist.resolve()
    out.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=out.parent) as tmp:
        kit = Path(tmp) / "kit"
        (kit / "web").mkdir(parents=True)

        def include(base, source, target):
            path = base / source
            if path.resolve() != path or not path.is_file() or not path.stat().st_size:
                raise ValueError(f"Expected a regular, non-empty file at {path}")
            shutil.copyfile(path, kit / target)

        for name in _HOST + ("web/index.html", "web/outlook.js"):
            include(root, f"simulator/windows/{name}", name)
        for name in _WEB:
            include(root, f"simulator/web/{name}", f"web/{name}")
        include(root, "characters/boop/design/slime-blob/sound/sfx.js", "web/crew-sfx.js")
        for name in _DIST:
            include(dist, name, f"web/{name}")
        _check_web(kit / "web")
        for name in ("LICENSE", "THIRD_PARTY_NOTICES.md"):
            include(root, name, name)
        with (kit / "THIRD_PARTY_NOTICES.md").open("a", encoding="utf-8") as notices:
            notices.write(_NOTICES)
        if out.exists():
            for child in list(kit.iterdir()):
                child.rename(out / child.name)
        else:
            kit.rename(out)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dist", type=Path, required=True, help="Output of simulator/web/build.sh")
    parser.add_argument("--out", type=Path, required=True, help="New or empty kit directory")
    args = parser.parse_args()
    try:
        package(args.dist, args.out)
    except (OSError, ValueError) as error:
        parser.error(str(error))
