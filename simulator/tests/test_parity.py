"""The simulator's README says what stands in for each part of the board's
hardware ("The board it simulates"). This holds its table to the firmware:
every member of the board's `Hal` and LinkKit's `Platform` is in it, so a
new sensor or output can't land on the board with nothing said of the
simulator, which is Boop's body on the screen for anyone without a board.
And each move the board's motion sensor can feel has a hand for it here."""

import re
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]


def members(path: str, struct: str) -> set[str]:
    """The virtual members of `struct` in a header, but its destructor."""
    src = (REPO / path).read_text()
    body = src[src.index(f"struct {struct} "):]
    return set(re.findall(r"virtual [^;~(]*?\b(\w+)\(", body[:body.index("\n};")]))


def listed() -> set[str]:
    """The members the README's table names, in its second column."""
    doc = (REPO / "simulator" / "README.md").read_text()
    table = doc[doc.index("## The board it simulates"):]
    table = table[:table.index("\n## ", 1)]
    rows = [line.split("|") for line in table.splitlines() if line.startswith("| ") and not line.startswith("| ---")]
    return {name for row in rows[1:] for name in re.findall(r"`(\w+)`", row[2])}


# Each move the board feels (firmware/src/app/motion_gesture.h), and the
# move of the page's `Hand` that makes it (web/boop-simulator.js), which
# the window of Boop's body on the screen plays (app/Boop/BoardWindow.swift).
MOVES = {"Pickup": "pickUp", "Putdown": "putDown", "Shake": "shake", "Thump": "thump", "FaceDown": "face", "FaceUp": "face"}


class ParityTests(unittest.TestCase):
    def test_every_part_of_the_boards_hardware_is_in_the_table(self):
        hal = members("firmware/src/app/device.h", "Hal") | members("linkkit/device/src/linkkit/kit.h", "Platform")
        self.assertGreater(len(hal), 30, "the headers still read as they did")
        self.assertEqual(hal - listed(), set(), "simulator/README.md, The board it simulates, doesn't say what stands in for these")
        self.assertEqual(listed() - hal, set(), "the table names what the board's Hal no longer has")

    def test_every_move_the_board_feels_has_a_hand_for_it(self):
        src = (REPO / "firmware/src/app/motion_gesture.h").read_text()
        events = set(re.search(r"enum Event[^{]*\{([^}]*)\}", src).group(1).replace(" ", "").split(",")) - {"kNone"}
        self.assertEqual({event[1:] for event in events}, set(MOVES),
                         "the board feels a move with no hand for it on the screen: give `Hand` one, and the window, and name it in MOVES")
        hand = (REPO / "simulator" / "web" / "boop-simulator.js").read_text()
        hand = hand[hand.index("export class Hand "):]
        hand = hand[:hand.index("\n}\n")]
        for move in sorted(set(MOVES.values())):
            self.assertRegex(hand, rf"\n  {move}\(", f"`Hand` has no {move}")


if __name__ == "__main__":
    unittest.main()
