"""demos.py check: a stale recording is a note, never a failure (the
recordings are made when a demo is wanted)."""
from __future__ import annotations

import contextlib
import importlib.util
import io
import sys
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]


def load():
    spec = importlib.util.spec_from_file_location("demos_under_test", REPO / "simulator" / "tools" / "demos.py")
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


class StaleDemo:
    def __init__(self):
        self.path = REPO / "characters" / "boop" / "demo" / "made-up.jsonl"
        self.recording = REPO / "characters" / "boop" / "demo" / "recordings" / "made-up.json"

    def fresh(self) -> bool:
        return False


class CheckTests(unittest.TestCase):
    def test_a_stale_recording_is_listed_and_passes(self):
        demos = load()
        demos.demos = lambda: [StaleDemo()]
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            status = demos.check()
        self.assertEqual(status, 0)
        self.assertIn("made-up.jsonl has no recording", out.getvalue())


if __name__ == "__main__":
    unittest.main()
