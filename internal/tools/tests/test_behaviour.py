"""The behaviour recording's tool (internal/tools/behaviour.py): it reads what
boopdev prints, and any difference shows, each one under its scenario."""
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import behaviour  # noqa: E402

FILE = "04-tests-fight-back.json"
OUT = f"""1 scenario with the rules brain
judge {FILE}  Failing tests put Boop out
  run 1:
    1:00  claude's tests failed.  → annoyed, small  [calm]
1/1 passed in every run with the rules brain
"""
MOMENTS = f'{FILE} 60000 react {{"sign":"Uh oh, the tests"}}\n'
DID = {FILE: ["1:00  claude's tests failed.  → annoyed, small  [calm]", '@1:00 react {"sign":"Uh oh, the tests"}']}


class BehaviourTests(unittest.TestCase):
    def test_it_reads_the_timeline_and_the_moments(self):
        self.assertEqual(behaviour.parse(OUT, MOMENTS), DID)

    def test_a_recording_reads_back_as_it_was_written(self):
        self.assertEqual(behaviour.read(behaviour.write(DID)), DID)

    def test_the_same_is_no_difference_and_another_sign_is_one(self):
        self.assertEqual(behaviour.compare(DID, DID), [])
        after = behaviour.parse(OUT, MOMENTS.replace("Uh oh", "Oh no"))
        [block] = behaviour.compare(DID, after)
        self.assertTrue(block[0].startswith(FILE))
        self.assertEqual(block[1:], ['  -@1:00 react {"sign":"Uh oh, the tests"}', '  +@1:00 react {"sign":"Oh no, the tests"}'])

    def test_a_scenario_added_or_gone_shows(self):
        self.assertIn("not recorded", behaviour.compare({}, DID)[0][0])
        self.assertIn("gone", behaviour.compare(DID, {})[0][0])

    def test_every_scenario_is_recorded(self):
        self.assertEqual(set(behaviour.read(behaviour.RECORDING.read_text())), {f.name for f in behaviour.EVALS.glob("*.json")})


if __name__ == "__main__":
    unittest.main()
