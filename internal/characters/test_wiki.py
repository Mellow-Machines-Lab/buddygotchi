"""The wiki's links (documentation/wiki.html): every picture and file it
points to exists, and every #anchor is on the page."""
import re
import unittest
from pathlib import Path

WIKI = Path(__file__).resolve().parents[2] / "documentation" / "wiki.html"


class WikiTests(unittest.TestCase):
    def test_every_link_leads_somewhere(self):
        page = WIKI.read_text()
        ids = set(re.findall(r'\bid="([^"]+)"', page))
        for target in re.findall(r'\b(?:src|href)="([^"]+)"', page):
            path, _, anchor = target.partition("#")
            if not path:
                self.assertIn(anchor, ids, f"no #{anchor} on the page")
            elif "://" not in path:
                self.assertTrue((WIKI.parent / path).exists(), f"{path} doesn't exist")


if __name__ == "__main__":
    unittest.main()
