#!/usr/bin/env python3
"""Makes one page to read away from the repository: the wiki, with the
screen guide and the prompts as its appendices, and every picture beside it.

    internal/tools/.venv/bin/python internal/tools/wikipage.py OUT [--branch NAME]

OUT gets index.html and img/. The wiki's links to the screen guide and to
the steering files go to the appendices; its other links to files go to
GitHub, on NAME (main unless given). Nothing here is a source: the page is
made again from documentation/ and the pack each time.
"""
import html
import re
import shutil
import sys
from pathlib import Path

from markdown_it import MarkdownIt

ROOT = Path(__file__).resolve().parents[2]
DOCS = ROOT / "documentation"
STEERING = ROOT / "characters" / "boop" / "steering"
REPO = "https://github.com/Mellow-Machines-Lab/buddygotchi"
# The prompts shown whole, in this order: (file, what it is).
PROMPTS = [
    ("writer/instructions.md", "How the writer answers, whoever Boop is"),
    ("souls/classic.md", "Classic: the pack's own soul, and the rules' PERSONALITY"),
    ("souls/feral.md", "Menace"),
    ("souls/hype.md", "Hype Man"),
    ("souls/sergeant.md", "Drill Sergeant"),
    ("souls/gentle.md", "Softie"),
    ("souls/grumpy.md", "Grump"),
    ("souls/provocative.md", "Smart Mouth"),
    ("memory/nightly-instructions.md", "The dream: how the memory is written again"),
    ("moods/calm.md", "The calm mood, for the writer"),
    ("moods/happy.md", "The happy mood, for the writer"),
    ("moods/focused.md", "The focused mood, for the writer"),
    ("moods/proud.md", "The proud mood, for the writer"),
    ("moods/cross.md", "The cross mood, for the writer"),
    ("moods/sad.md", "The sad mood, for the writer"),
    ("moods/lonely.md", "The lonely mood, for the writer"),
]
SEARCH = ("Boop's wiki on one page: what the desk buddy is, how it behaves, its UI guidelines, "
          "its architecture with diagrams and worked flows, and where it stands. "
          "The screen guide and the prompts for its writer and personalities follow as appendices.")


def anchor(path: str) -> str:
    return "prompt-" + re.sub(r"[^a-z0-9]+", "-", path.lower()).strip("-")


def main() -> None:
    args = sys.argv[1:]
    branch = "main"
    if "--branch" in args:
        at = args.index("--branch")
        branch = args[at + 1]
        del args[at:at + 2]
    out = Path(args[0])
    (out / "img").mkdir(parents=True, exist_ok=True)
    pictures: dict[Path, str] = {}

    def picture(src: str, base: Path) -> str:
        """Copies the picture `src` (relative to `base`) beside the page."""
        file = (base / src).resolve()
        if file not in pictures:
            name = "-".join(file.relative_to(ROOT).parts[-3:])
            pictures[file] = "img/" + name
            shutil.copyfile(file, out / "img" / name)
        return pictures[file]

    def link(href: str, base: Path) -> str:
        """Where a link to a file of the repository goes on this page."""
        path, _, frag = href.partition("#")
        if not path or "://" in path:
            return href
        file = (base / path).resolve()
        if file == DOCS / "design" / "screen-guide.md":
            return "#screen-guide"
        if file == DOCS / "wiki.html":
            return "#" + frag if frag else "#what"
        if STEERING in file.parents and any(file == STEERING / p for p, _ in PROMPTS):
            return "#" + anchor(str(file.relative_to(STEERING)))
        kind = "tree" if file.is_dir() else "blob"
        return f"{REPO}/{kind}/{branch}/{file.relative_to(ROOT)}" + ("#" + frag if frag else "")

    def rewrite(page: str, base: Path) -> str:
        page = re.sub(r'\bsrc="([^"]+)"', lambda m: f'src="{picture(m[1], base)}"', page)
        return re.sub(r'\bhref="([^"]+)"', lambda m: f'href="{html.escape(link(html.unescape(m[1]), base), quote=True)}"', page)

    wiki = rewrite((DOCS / "wiki.html").read_text(), DOCS)

    guide = MarkdownIt("commonmark").enable("table").render((DOCS / "design" / "screen-guide.md").read_text())
    guide = guide.replace("<h1>The screen guide</h1>", "")
    # Its headings sit one level down, under the appendix's own.
    guide = re.sub(r"<(/?)h([2-4])>", lambda m: f"<{m[1]}h{int(m[2]) + 1}>", guide)
    guide = guide.replace("<td>", '<td class="wrap">')
    guide = rewrite(guide, DOCS / "design")

    prompts = []
    for path, what in PROMPTS:
        text = html.escape((STEERING / path).read_text())
        prompts.append(f'<details id="{anchor(path)}"><summary><b>{html.escape(what)}</b> · <code>steering/{path}</code></summary>'
                       f"<pre><code>{text}</code></pre></details>")

    appendix = f"""
<h2 id="screen-guide"><span class="part-no">A.</span> The screen guide</h2>
<p class="lede">The exact layout of the board's screen: positions, sizes, type, colour and what wins the space. From <code>documentation/design/screen-guide.md</code>.</p>
<div class="guide">
{guide}
</div>
<h2 id="prompts"><span class="part-no">B.</span> The prompts</h2>
<p class="lede">The files that steer Boop's words, whole. Open one to read it. <code>{{name}}</code>, <code>{{soul}}</code> and <code>{{examples}}</code> are filled in by the app.</p>
{chr(10).join(prompts)}
"""
    style = """
.guide img { max-width: 100%; height: auto; }
.guide table img { width: 250px; }
details { border: 1px solid var(--line); border-radius: 10px; padding: 10px 14px; margin: 10px 0; max-width: 920px; }
details summary { cursor: pointer; }
details pre { white-space: pre-wrap; max-width: none; margin-bottom: 4px; }
details:target { border-color: var(--accent); }
"""
    nav = ('  <a class="part" href="#screen-guide">A. The screen guide</a>\n'
           '  <a class="part" href="#prompts">B. The prompts</a>\n')
    wiki = wiki.replace("</style>", style + "</style>", 1)
    wiki = wiki.replace("</title>", f'</title>\n<meta name="claude:search" content="{html.escape(SEARCH, quote=True)}">', 1)
    wiki = wiki.replace("</nav>", nav + "</nav>", 1)
    wiki = wiki.replace("</main>", appendix + "</main>", 1)
    # A link to a prompt opens it.
    wiki = wiki.replace("</body>", """<script>
function openTarget() { const d = document.getElementById(location.hash.slice(1)); if (d && d.tagName === 'DETAILS') d.open = true; }
addEventListener('hashchange', openTarget); openTarget();
</script>
</body>""", 1)
    (out / "index.html").write_text(wiki)
    print(f"{out / 'index.html'}: {len(wiki) // 1024} kB, {len(pictures)} pictures")


if __name__ == "__main__":
    main()
