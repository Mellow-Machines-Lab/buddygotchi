"""Exercise the Mac mirror's packaging order with real staging and a tiny compiler stub."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[2]
BOARD = Path("boop/mac/mirror/board.js")


class MirrorStagingTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.packs = self.root / ".character-build/packs"
        self.board = self.root / "characters" / BOARD
        self.script = self.root / "firmware/tools/mirror.sh"
        for path in ("firmware/tools/mirror.sh", "characters/charactergen.py", "characters/CHARACTER.md",
                     "characters/studio/states.json", "firmware/src/render/types.cpp", "firmware/src/render/tags.h",
                     "firmware/src/render/rig/rig.h", "firmware/src/app/behaviour.cpp"):
            (self.root / path).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy(ROOT / path, self.root / path)
        (self.root / "firmware/assets").mkdir()
        (self.root / "firmware/assets/cjk16.bin").write_bytes(b"123")
        for name in ("boop", "other"):
            pack = self.root / "characters" / name
            face = pack / "firmware/src/render/gel/face.cpp"
            face.parent.mkdir(parents=True)
            face.touch()
            (pack / "mac/mirror").mkdir(parents=True)
            (pack / "mac/mirror/index.html").write_text(name)
            (pack / "character.json").write_text(json.dumps({
                "id": name, "name": name.title(), "version": "1", "default_mood": "calm",
                "moods": [{"id": "calm", "meaning": "Calm", "face": "A face."}],
                "lasting": [{"id": "calm", "meaning": "Settled."}],
            }))

        # Keep a developer's installed Emscripten out of the no-compiler cases.
        commands = self.root / "bin"
        commands.mkdir()
        for command in ("dirname", "find", "head", "ls", "mktemp", "mv", "rm", "cat"):
            (commands / command).symlink_to(shutil.which(command))
        (commands / "python3").symlink_to(sys.executable)
        self.env = {"PATH": str(commands)}
        self.compiler = commands / "em++"
        wasm = self.script.with_name("wasm.sh")
        self.compiler.symlink_to(wasm)
        # Dependency installation during compilation can restage using BOOP_CHARACTER.
        wasm.write_text('''#!/bin/sh
set -eu
test "$(cat .character-build/packs/chosen)" = boop
python3 characters/charactergen.py --stage
test "$(cat .character-build/packs/chosen)" = boop
echo partial > "$1"
if [ "${FAIL:-}" = yes ]; then exit 29; fi
echo ready > "$1"
''')
        wasm.chmod(0o755)

    def mirror(self, mode="--need", status=0, **env):
        run = subprocess.run([self.script, mode], cwd=self.root, env={**self.env, **env},
                             text=True, capture_output=True)
        self.assertEqual(run.returncode, status, run.stderr)
        return run.stderr

    def test_first_build_and_stale_rebuild_bundle_the_new_file(self):
        self.mirror()
        self.assertEqual((self.packs / BOARD).read_text(), "ready\n")
        self.board.write_text("old")
        os.utime(self.board, (1, 1))
        self.mirror("--if-stale")
        self.assertEqual((self.packs / BOARD).read_text(), "ready\n")

    def test_fresh_cache_repopulates_missing_stage_without_compiler(self):
        self.board.write_text("cached")
        self.compiler.unlink()
        self.mirror()
        self.assertEqual((self.packs / BOARD).read_text(), "cached")

    def test_missing_compiler_is_optional_only_for_if_stale(self):
        self.compiler.unlink()
        self.assertIn("no em++", self.mirror("--if-stale"))
        self.assertTrue((self.packs / BOARD.parent / "index.html").is_file())
        self.assertIn("no em++", self.mirror(status=1))

    def test_cache_hit_cannot_hide_a_missing_selected_pack(self):
        self.board.write_text("cached")
        self.assertIn("no character.json", self.mirror(status=1, BOOP_CHARACTER="characters/missing"))

    def test_custom_choice_survives_success_and_failure(self):
        self.mirror(BOOP_CHARACTER="characters/other")
        self.assertEqual((self.packs / "chosen").read_text().strip(), "other")
        self.assertFalse((self.packs / "boop").exists())
        self.mirror("", status=29, BOOP_CHARACTER="characters/other", FAIL="yes")
        self.assertEqual(self.board.read_text(), "ready\n")
        self.assertEqual((self.packs / "chosen").read_text().strip(), "other")
        self.assertFalse((self.packs / "boop").exists())
