"""Build an isolated kit from synthetic checkout and simulator files."""

import json
import sys
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from package import package
from voices import _KIND


class PackageTests(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve()
        self.host = self.root / "simulator/windows"
        self.dist = self.root / "simulator/web/dist"
        self.out = self.root / "build/Boop Crew"
        self.expected = {}

        def add(base, path, content, dest=None):
            source = base / path
            source.parent.mkdir(parents=True, exist_ok=True)
            source.write_bytes(content)
            self.expected[dest or path] = content

        for name in ("LICENSE", "THIRD_PARTY_NOTICES.md"):
            add(self.root, name, b"repository notices")
        for name in ("boop.py", "agenda.py", "voices.py", "classic.py", "outlook_graph.py",
                     "Start Boop.cmd", "README.md", "requirements.txt", "web/index.html", "web/outlook.js"):
            add(self.host, name, f"host/{name}".encode())
        for name in ("crew-agenda.js", "crew.js", "crew-motion.js", "crew-row.js", "crew-auto.js",
                     "boop-simulator.js"):
            add(self.root / "simulator/web", name, f"shared/{name}".encode(), f"web/{name}")
        add(self.root, "characters/boop/design/slime-blob/sound/sfx.js", b"effects", "web/crew-sfx.js")
        rows = [{"id": key, "kind": kind, "offset": n, "length": 1, "explicit": ".explicit__" in key}
                for n, (key, kind) in enumerate(_KIND.items())]
        add(self.dist, "boop-sim.wasm", b"\0asm\x01\0\0\0", "web/boop-sim.wasm")
        add(self.dist, "boop-sim.js", b"loader", "web/boop-sim.js")
        add(self.dist, "CJK-OFL.txt", b"font notices", "web/CJK-OFL.txt")
        add(self.dist, "notifications.bin", bytes(range(len(rows))), "web/notifications.bin")
        add(self.dist, "notifications.json", json.dumps(rows).encode(), "web/notifications.json")

    def test_allowlist_and_licences(self):
        for directory in (self.host, self.dist, self.host / "web"):
            (directory / "preferences.json").write_text("private data")
            (directory / ".env").write_text("not for export")
        (self.dist / "index.html").write_text("other page")
        (self.dist / "crew.js").write_text("old build")
        package(self.dist, self.out, self.root)
        files = {p.relative_to(self.out).as_posix() for p in self.out.rglob("*") if p.is_file()}
        self.assertEqual(files, set(self.expected))
        for relative, expected in self.expected.items():
            contents = (self.out / relative).read_bytes()
            if relative == "THIRD_PARTY_NOTICES.md":
                self.assertTrue(contents.startswith(expected))
                self.assertIn(b"web/CJK-OFL.txt", contents)
                self.assertIn(b"Emscripten", contents)
            else:
                self.assertEqual(contents, expected)

    def test_refuses_populated_destination(self):
        self.out.mkdir(parents=True)
        (self.out / "boop.py").write_bytes(b"keep")
        with self.assertRaises(ValueError):
            package(self.dist, self.out, self.root)
        self.assertEqual((self.out / "boop.py").read_bytes(), b"keep")

    def test_missing_font_notice_leaves_empty_destination_empty(self):
        self.out.mkdir(parents=True)
        (self.dist / "CJK-OFL.txt").rename(self.dist / "missing")
        with self.assertRaises(ValueError):
            package(self.dist, self.out, self.root)
        self.assertEqual(list(self.out.iterdir()), [])

    def test_rejects_corrupted_module_and_audio(self):
        for name, data in (("boop-sim.wasm", b"error"), ("notifications.bin", b"short"),
                           ("notifications.json", b"[]")):
            with self.subTest(name=name):
                (self.dist / name).write_bytes(data)
                with self.assertRaises(ValueError):
                    package(self.dist, self.out, self.root)
                self.assertFalse(self.out.exists())
                (self.dist / name).write_bytes(self.expected[f"web/{name}"])

    def test_source_link_cannot_pull_in_a_profile(self):
        original = self.host / "README.md"
        original.rename(self.host / "other.md")
        try:
            original.symlink_to(self.host / "other.md")
        except OSError:
            self.skipTest("Symbolic links are unavailable")
        with self.assertRaises(ValueError):
            package(self.dist, self.out, self.root)
        self.assertFalse(self.out.exists())


if __name__ == "__main__":
    unittest.main()
