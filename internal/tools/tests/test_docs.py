"""The docs hold together: every link leads somewhere, every code name they
use is still in the code, and the guides' pages are made from today's Markdown.

It runs on the standard library alone, on the Mac's own Python 3.9."""
import re
import subprocess
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
DOCS = ROOT / "documentation"
sys.path.insert(0, str(ROOT / "internal" / "tools"))
import guides  # noqa: E402

CODE = {".swift", ".h", ".c", ".cpp", ".hpp", ".py", ".mjs", ".cjs", ".js", ".ts", ".tsx", ".sh", ".cs", ".html",
        ".json", ".jsonl", ".toml", ".ini", ".plist", ".sql", ".yml"}
# Names of other people's things, which no file of ours has to hold.
OTHERS = {"PlatformIO"}


def tracked(folder: Path = ROOT) -> list:
    """The files git keeps, the packages' too."""
    names = subprocess.run(["git", "-C", str(folder), "ls-files", "-z"], capture_output=True, text=True, check=True).stdout
    return [folder / n for n in names.split("\0") if n]


def read(file: Path) -> str:
    try:
        return file.read_text()
    except (UnicodeDecodeError, FileNotFoundError, IsADirectoryError):
        return ""


OURS = [f for f in tracked() if ".archive" not in f.parts]
MARKDOWN = [f for f in OURS if f.suffix == ".md" and f.is_file()]


def prose(text: str) -> str:
    """Markdown without its blocks of code."""
    return re.sub(r"^( *)```.*?^ *```", "", text, flags=re.S | re.M)


def anchors(file: Path) -> set:
    text = read(file)
    found = set(re.findall(r'\bid="([^"]+)"', text))
    if file.suffix == ".md":
        found |= {guides.slug(h) for h in re.findall(r"^#+ +(.*?)\s*$", prose(text), re.M)}
    return found


class DocsTests(unittest.TestCase):
    def leads(self, source: Path, base: Path, target: str):
        path, _, anchor = target.partition("#")
        file = (base / path) if path else source
        where = f"{source.relative_to(ROOT)}: {target}"
        self.assertTrue(file.exists(), f"{where} doesn't exist")
        if anchor and file.suffix in (".md", ".html"):
            self.assertIn(anchor, anchors(file), f"{where} has no such heading")

    def test_every_link_leads_somewhere(self):
        for file in MARKDOWN:
            text = re.sub(r"`[^`\n]*`", "", prose(read(file)))
            for target in re.findall(r"\]\(([^)\s]+)\)", text) + re.findall(r'\bsrc="([^"]+)"', text):
                if not re.match(r"[a-z]+:", target):
                    with self.subTest(f"{file.name}: {target}"):
                        self.leads(file, file.parent, target)

    def test_the_guides_pages_lead_somewhere_too(self):
        for guide in guides.GUIDES:
            page = DOCS / f"{guide}.html"
            for target in re.findall(r'\b(?:src|href)="([^"]+)"', read(page)):
                if not re.match(r"[a-z]+:", target):
                    with self.subTest(f"{page.name}: {target}"):
                        self.leads(page, DOCS, target)

    def test_a_comment_that_cites_a_page_finds_it(self):
        cite = re.compile(r"\b(documentation/[\w/.-]+\.(?:md|html)(?:#[\w-]+)?)")
        for file in OURS:
            if file.suffix in CODE and file.is_file():
                for target in cite.findall(read(file)):
                    with self.subTest(f"{file.name}: {target}"):
                        self.leads(file, ROOT, target)

    def test_every_code_name_is_still_in_the_code(self):
        """`BoardState.isCJK` in a doc: both words are somewhere in the code.
        Only names with an inner capital, which are no plain words."""
        files = OURS + tracked(ROOT / "agent-hooks") + tracked(ROOT / "mellowharness")
        words = set()
        for file in files:
            words.add(file.name)
            words.add(file.stem)
            if file.suffix in CODE and file != Path(__file__).resolve() and file.parent != DOCS:
                words.update(re.findall(r"\w+", read(file)))
        # A test's filter is the start of its class.
        words |= {w[:-len("Tests")] for w in words if w.endswith("Tests")}
        gone = []
        for file in MARKDOWN:
            for quoted in re.findall(r"`([^`\n]+)`", prose(read(file))):
                # A whole name, with its members and its call: not a command or a sentence.
                name = re.fullmatch(r"((?:[A-Z]|test[A-Z])\w*(?:\.\w+)*)(?:\([\w:, ]*\))?", quoted)
                if not name or name[1] in words:
                    continue
                for part in name[1].split("."):
                    if re.search(r"[a-z][A-Z]", part) and part not in words | OTHERS:
                        gone.append(f"{file.relative_to(ROOT)}: `{quoted}`")
        self.assertEqual(sorted(set(gone)), [], "the docs name what the code no longer has")

    def test_every_page_is_listed_for_agents_and_for_people(self):
        for index in (ROOT / "CLAUDE.md", DOCS / "README.md"):
            linked = {(index.parent / t.partition("#")[0]).resolve() for t in re.findall(r"\]\(([^)\s]+)\)", read(index))}
            for page in DOCS.rglob("*.md"):
                with self.subTest(f"{page.name} in {index.name}"):
                    self.assertIn(page.resolve(), linked | {DOCS / "README.md"})

    def test_the_guides_pages_are_fresh(self):
        for guide in guides.GUIDES:
            self.assertIn(f"sources: {guides.stamp()}", read(DOCS / f"{guide}.html"), "run make -C internal guides")


if __name__ == "__main__":
    unittest.main()
