"""Synthetic notification index only. No audio or user settings needed."""

import sys
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from voices import Voices


def bank():
    lines = {
        "mail": ["plain__happy", "letter__calm", "majesty__happy", "explicit__excited"],
        "meeting": ["soon__focused", "time__happy", "majesty__calm"],
        "reminder": ["time__happy", "little__calm", "majesty__happy"],
        "invitation": ["invite__happy", "reply__curious", "majesty__happy"],
        "cancelled": ["plain__calm", "update__calm", "majesty__calm"],
        "briefing": ["day__calm", "today__happy", "majesty__calm"],
    }
    rows = []
    for kind, entries in lines.items():
        for line in entries:
            rows.append({"id": f"notice.{kind}.{line}", "kind": kind, "offset": 10 * len(rows),
                         "length": 10, "explicit": line == "explicit__excited"})
    return rows


class VoiceTests(unittest.TestCase):
    def test_all_six_routes_and_every_pair_of_switches(self):
        voices = Voices(bank()[::-1])
        for kind in {row["kind"] for row in bank()}:
            for swearing in (True, False, 1, "true"):
                for explicit in (True, False, 1, "true"):
                    strong = kind == "mail" and swearing is True and explicit is True
                    line = voices.pick(kind, "always", swearing, explicit)
                    self.assertEqual(set(line), {"voice", "explicit"})
                    self.assertIs(line["explicit"], strong)
                    if strong:
                        self.assertEqual(line["voice"], "notice.mail.explicit__excited")
                    else:
                        self.assertTrue(line["voice"].startswith(f"notice.{kind}.majesty__"))

    def test_plain_rotation_is_independent_per_kind(self):
        voices = Voices(bank())
        for kind in {row["kind"] for row in bank()}:
            first = voices.pick(kind, "plain", False, False)
            second = voices.pick(kind, "plain", False, False)
            self.assertNotEqual(first, second)
            self.assertNotIn("majesty", first["voice"] + second["voice"])
            self.assertEqual(first, voices.pick(kind, "plain", False, False))

    def test_sometimes_never_repeats_a_title_across_categories(self):
        voices = Voices(bank())
        with patch("voices.random.random", side_effect=[0.2, 0.9, 0.4]):
            flags = ["majesty" in voices.pick(kind, "sometimes", False, False)["voice"]
                     for kind in ("meeting", "mail", "reminder", "invitation")]
        self.assertEqual(flags, [True, False, False, True])

    def test_partial_bank_and_missing_routes(self):
        self.assertEqual(Voices([]).pick("mail", "always", True, True), {})
        self.assertEqual(Voices(bank()).pick("unknown", "plain", True, True), {})
        self.assertEqual(Voices([bank()[3]]).pick("mail", "always", False, True), {})
        self.assertEqual(Voices([bank()[0]]).pick("mail", "always", True, True),
                         {"voice": "notice.mail.plain__happy", "explicit": False})

    def test_invalid_metadata_fails_silent(self):
        rows = bank()[:4]
        for change in ({"explicit": False}, {"explicit": 1}, {"kind": "meeting"}, {"id": "other"},
                       {"offset": 29}, {"length": 0}, {"length": 66151}, {"offset": -1},
                       {"length": True}, {"offset": 2**53}, {"id": {}}):
            index = rows[:3] + [{**rows[3], **change}]
            self.assertEqual(Voices(index).pick("mail", "always", True, True), {})
        for index in (None, [None], rows + rows, rows + [{}]):
            self.assertEqual(Voices(index).pick("mail", "plain", False, False), {})


if __name__ == "__main__":
    unittest.main()
