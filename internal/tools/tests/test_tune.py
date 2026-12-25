"""The tune skill's tool (internal/skills/tune/tune.py) on a made-up day: what
it reads, what the page is made of, and which bug reports it may delete."""
import contextlib
import io
import json
import sys
import tempfile
import time
import unittest
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "skills" / "tune"))
import tune  # noqa: E402

NOW = int(time.time() * 1000)
CARD = {"id": "echo", "title": "It echoes", "story": ["It did."], "kind": "Text only", "tried": "Yes.", "moves": "Nothing.",
        "stays": "The rest.", "change": "- a\n+ b", "reports": ["2026-01-01-1"]}


def did(seq, cause, sign=None, by="brain", message="Boop had a happy moment (small)."):
    return {"seq": seq, "at": NOW - 60_000 + seq, "kind": "did",
            "data": {"action": "react", "by": by, "for": cause, "message": message, "sign": sign, "takes": []}}


class TuneTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.home, self.state = Path(folder.name) / "tune", Path(folder.name) / "state"
        (self.state / "transcript").mkdir(parents=True)
        self.report = self.state / "bug-reports" / "2026-01-01-1"
        self.report.mkdir(parents=True)
        (self.report / "note.txt").write_text("it echoes me")
        (self.report / "settings.json").write_text('{"soul": "PRIVATE_SOUL"}')
        prompt = {"seq": 1, "at": NOW - 60_000, "kind": "prompt", "data": {}}
        ended = {"seq": 3, "at": NOW - 59_000, "kind": "ended", "data": {"for": 2, "outcome": "failed", "why": "no device connected"}}
        rows = [prompt, did(2, 1, "please"), ended, did(4, 1, "please"), did(5, 1, "Please")]
        (self.state / "transcript" / "day.jsonl").write_text("\n".join(map(json.dumps, rows)) + '\n{"cut sho')
        view = {"view": {"from": [1], "line": "You asked claude.", "notes": [], "type": "prompt"}}
        (self.state / "debug.jsonl").write_text(json.dumps(view))

    def tune(self, *words):
        args = ["tune.py", "--home", str(self.home), "--state-dir", str(self.state), *map(str, words)]
        old, sys.argv = sys.argv, args
        out = io.StringIO()
        try:
            with contextlib.redirect_stdout(out), contextlib.redirect_stderr(out):
                return tune.main(), out.getvalue()
        finally:
            sys.argv = old

    def collected(self):
        code, out = self.tune("collect")
        self.assertEqual(code, 0, out)
        return Path(out.splitlines()[0])

    def findings(self, run, **more):
        found = {"title": "A </script> day", "intro": ["Hello."], "cards": [CARD], "reports": {"2026-01-01-1": "a sign changed"}, **more}
        (run / "findings.json").write_text(json.dumps(found))

    def test_a_day_says_what_happened_what_boop_did_and_what_nobody_saw(self):
        run = self.collected()
        day = (run / "day.txt").read_text()
        self.assertIn("* You asked claude.", day)
        self.assertIn("sign: please | NOT SEEN: no device connected", day)
        self.assertIn("“please” 3", (run / "counts.txt").read_text())

    def test_a_report_is_its_note_and_never_its_other_files(self):
        text = (self.collected() / "reports" / "2026-01-01-1.txt").read_text()
        self.assertIn("it echoes me", text)
        self.assertNotIn("PRIVATE_SOUL", text)

    def test_a_zip_is_read_by_name_and_never_unpacked(self):
        drop = self.home / "reports"
        drop.mkdir(parents=True)
        with zipfile.ZipFile(drop / "theirs.zip", "w") as z:
            z.writestr("../../note.txt", "from a friend")
        (drop / "broken.zip").write_text("no zip")
        run = self.collected()
        self.assertIn("from a friend", (run / "reports" / "theirs.txt").read_text())
        self.assertIn("can't be read", (run / "reports" / "broken.txt").read_text())
        self.assertEqual({p.name for p in drop.iterdir()}, {"theirs.zip", "broken.zip"})

    def test_the_page_holds_the_findings_as_data_alone(self):
        run = self.collected()
        self.findings(run)
        self.assertEqual(self.tune("page", run)[0], 0)
        page = (run / "index.html").read_text()
        self.assertEqual(page.count("</script>"), 2)
        self.assertNotIn("a sign changed", page)

    def test_a_page_needs_every_part_and_five_cards_at_most(self):
        run = self.collected()
        self.findings(run, cards=[{**CARD, "id": f"c{i}", "tried": ""} for i in range(6)])
        code, out = self.tune("page", run)
        self.assertEqual(code, 1)
        self.assertIn("more than five", out)
        self.assertIn("c0: no tried", out)

    def test_a_report_goes_only_once_its_cards_are_answered(self):
        run = self.collected()
        self.findings(run)
        choices = run / "choices.json"
        choices.write_text("{}")
        self.tune("close", run, choices)
        self.assertTrue(self.report.exists())
        choices.write_text('{"echo": {"pick": "reject", "note": "I like it"}}')
        self.tune("close", run, choices)
        self.assertFalse(self.report.exists())
        answers = [json.loads(line) for line in (self.home / "answers.jsonl").read_text().splitlines()]
        self.assertEqual(answers[0]["note"], "I like it")
        self.assertEqual(answers[1]["outcome"], "a sign changed")

    def test_only_a_report_in_a_reports_folder_is_ever_deleted(self):
        run = self.collected()
        self.findings(run)
        (run / "reports.json").write_text(json.dumps({"2026-01-01-1": str(self.state / "transcript")}))
        (run / "choices.json").write_text('{"echo": {"pick": "accept"}}')
        self.tune("close", run, run / "choices.json")
        self.assertTrue((self.state / "transcript").exists())


if __name__ == "__main__":
    unittest.main()
