"""Rebuild Boop's fixed-stride bitmap from GNU Unifont (see firmware/assets/CJK-OFL.txt).

python3 internal/tools/fontgen/cjk.py /path/to/unifont-16.0.04.hex.gz
"""
import gzip
import hashlib
import sys
from pathlib import Path

SOURCE = "https://unifoundry.com/pub/unifont/unifont-16.0.04/font-builds/unifont-16.0.04.hex.gz"
DIGEST = "f9c8c7802453f47be02677176aeac2342ee96d354fad7a26cedcce48e68e1d9f"
# Keep in sync with render::nextGlyph and StateSnapshot.isCJK.
RANGES = [(0x1100, 0x11FF), (0x2E80, 0x9FFF), (0xAC00, 0xD7A3), (0xF900, 0xFAFF), (0xFF01, 0xFFEF)]


def build(source: Path) -> bytes:
    if hashlib.sha256(source.read_bytes()).hexdigest() != DIGEST:
        raise ValueError("Expected " + SOURCE)
    with gzip.open(source, "rt", encoding="ascii") as f:
        cells = {int(code, 16): bytes.fromhex(bits) for code, bits in (line.split(":") for line in f)}
    out = bytearray()
    for start, end in RANGES:
        for code in range(start, end + 1):
            bitmap = cells[code]
            if len(bitmap) == 16:
                # Store narrow forms in the high byte, centre them in a wide cell otherwise.
                shift = 8 if 0xFF61 <= code <= 0xFF9F else 4
                bitmap = b"".join((v << shift).to_bytes(2, "big") for v in bitmap)
            if len(bitmap) != 32:
                raise ValueError(hex(code))
            out.extend(bitmap)
    return bytes(out)


if __name__ == "__main__":
    target = Path(__file__).resolve().parents[3] / "firmware/assets/cjk16.bin"
    target.write_bytes(build(Path(sys.argv[1])))
    print(target, target.stat().st_size // 32, "cells")
