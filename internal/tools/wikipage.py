#!/usr/bin/env python3
"""Makes the wiki, one designed page, from documentation/'s Markdown pages.

    make -C internal wiki
        writes documentation/wiki.html. The Markdown is the source, so never
        edit the page. internal/tools/tests/test_docs.py fails on a stale one.
    internal/tools/.venv/bin/python internal/tools/wikipage.py OUT [--branch NAME]
        writes a page to read away from the repository: the wiki, with the
        screen guide and the prompts as its appendices.

OUT gets index.html and img/. The wiki's links to the screen guide and to
the steering files go to the appendices; its other links to files go to
GitHub, on NAME (main unless given).
"""
import hashlib
import html
import os
import re
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DOCS = ROOT / "documentation"
CSS = Path(__file__).resolve().with_name("wiki.css")
STEERING = ROOT / "characters" / "boop" / "steering"
# The wiki's parts, in order: documentation/README.md's table has the same.
PAGES = ["overview.md", "behaviour.md", "design/guidelines.md", "architecture.md", "words.md", "status.md", "README.md"]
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


def stamp() -> str:
    """The wiki's sources and what draws it, as one number, which the page
    carries. The standard library is enough to check it."""
    sum = hashlib.sha256()
    for file in [DOCS / p for p in PAGES] + [Path(__file__).resolve(), CSS]:
        sum.update(file.read_bytes())
    return sum.hexdigest()[:16]


def slug(heading: str) -> str:
    """A heading's anchor as GitHub makes it, from its Markdown."""
    text = re.sub(r"<[^>]+>", "", heading)
    text = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", text).replace("`", "").replace("*", "")
    return re.sub(r"[^\w\- ]", "", text.strip().lower()).replace(" ", "-")


def render(text: str) -> str:
    from markdown_it import MarkdownIt  # the venv's: what checks the stamp has none

    return MarkdownIt("commonmark").enable("table").render(text)


def designed(page: str) -> str:
    """Plain rendered Markdown in the wiki's shapes: a table of pictures as
    a grid, an example in a box, a worked flow as numbered steps, and a
    state as a tag."""
    def grid(m: re.Match) -> str:
        cells = re.findall(r"<tr>\s*<td>(.*?)</td>\s*<td>(.*?)</td>\s*</tr>", m[1], re.S)
        return '<div class="shots">\n' + "\n".join(
            f"<figure>{picture}<figcaption>{caption}</figcaption></figure>" for picture, caption in cells) + "\n</div>"

    def table(m: re.Match) -> str:
        first = [len(re.sub(r"<[^>]+>", "", c)) for c in re.findall(r"<tr>\s*<td>(.*?)</td>", m[0], re.S)]
        # A first column of names stays on one line, one of sentences wraps.
        body = m[0] if max(first, default=0) <= 32 else re.sub(r"(<tr>\s*)<td>", r'\1<td class="wrap">', m[0])
        if "<th>State</th>" in body:
            body = re.sub(r"(<tr>\s*<td[^>]*>.*?</td>\s*<td>)(.*?)</td>",
                          lambda c: f'{c[1]}<span class="tag{" ok" if c[2] == "built" or c[2].endswith("out") else ""}">{c[2]}</span></td>',
                          body, flags=re.S)
        return body

    page = re.sub(r"<table>\s*<thead>\s*<tr>\s*<th>Picture</th>.*?</thead>(.*?)</table>", grid, page, flags=re.S)
    page = re.sub(r"<table>.*?</table>", table, page, flags=re.S)
    page = re.sub(r"<blockquote>(\s*<p><strong>Example)", r'<blockquote class="eg">\1', page)
    return re.sub(r"<ol>(\s*<li>\s*<p><strong>)", r'<ol class="steps">\1', page)


def make() -> str:
    """The wiki: every page a numbered part, with its links between pages
    kept on the page."""
    texts = {(DOCS / p).resolve(): (DOCS / p).read_text() for p in PAGES}
    given = {i for t in texts.values() for i in re.findall(r'<a id="([^"]+)"></a>', t)}
    nav, parts = [], []

    def anchor_in(file: Path, frag: str) -> str:
        if frag in given:
            return frag
        return f"{file.stem.lower()}-{frag}" if frag else tops[file]

    def top(file: Path) -> str:
        first = re.search(r"^# (.*)$", texts[file], re.M)[1]
        own = re.search(r'<a id="([^"]+)"></a>', first)
        return own[1] if own else file.stem.lower()

    tops = {f: top(f) for f in texts}
    for number, (file, text) in enumerate(texts.items(), 1):
        def heading(m: re.Match) -> str:
            level, inner = int(m[1]), m[2]
            own = re.search(r'<a id="([^"]+)"></a>', inner)
            inner = re.sub(r'<a id="[^"]+"></a>', "", inner)
            name = tops[file] if level == 1 else own[1] if own else f"{file.stem.lower()}-{slug(html.unescape(inner))}"
            plain = re.sub(r"<[^>]+>", "", inner)
            if level == 1:
                nav.append(f'  <a class="part" href="#{name}">{number}. {plain}</a>')
                inner = f'<span class="part-no">{number}.</span> {inner}'
            elif level == 2 and own:
                nav.append(f'  <a class="sub" href="#{name}">{plain}</a>')
            return f'<h{level + 1} id="{name}">{inner}</h{level + 1}>'

        def link(m: re.Match) -> str:
            path, _, frag = html.unescape(m[2]).partition("#")
            if "://" in path:
                return m[0]
            to = (file.parent / path).resolve() if path else file
            if to in texts and m[1] == "href":
                return f'href="#{anchor_in(to, frag)}"'
            if to == DOCS / "wiki.html":
                return f'href="#{tops[next(iter(texts))]}"'
            out = os.path.relpath(to, DOCS) + ("#" + frag if frag else "")
            return f'{m[1]}="{html.escape(out, quote=True)}"'

        page = re.sub(r"<h([1-3])>(.*?)</h\1>", heading, render(text), flags=re.S)
        parts.append(designed(re.sub(r'\b(src|href)="([^"]+)"', link, page)))
    return f"""<!DOCTYPE html>
<!-- Made from the Markdown pages beside it by `make -C internal wiki`: edit those. sources: {stamp()} -->
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Boop: the wiki</title>
<style>
{CSS.read_text()}</style>
</head>
<body>

<nav>
  <div class="title">Boop: the wiki</div>
{chr(10).join(nav)}
</nav>

<main>
<h1>Boop</h1>
<p class="lede">A little creature for your desk that keeps an eye on your AI coding agents. This page is the whole project: what Boop is for, how it behaves, how it looks, how it is built, and where it stands. The first two parts need no code.</p>

{chr(10).join(parts)}</main>
</body>
</html>
"""


def main() -> None:
    args = sys.argv[1:]
    if not args:
        (DOCS / "wiki.html").write_text(make())
        return print("documentation/wiki.html is made from its Markdown")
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
        if file.is_relative_to(DOCS) and str(file.relative_to(DOCS)) in PAGES and frag:
            return "#" + frag
        if STEERING in file.parents and any(file == STEERING / p for p, _ in PROMPTS):
            return "#" + anchor(str(file.relative_to(STEERING)))
        kind = "tree" if file.is_dir() else "blob"
        return f"{REPO}/{kind}/{branch}/{file.relative_to(ROOT)}" + ("#" + frag if frag else "")

    def rewrite(page: str, base: Path) -> str:
        page = re.sub(r'\bsrc="([^"]+)"', lambda m: f'src="{picture(m[1], base)}"', page)
        return re.sub(r'\bhref="([^"]+)"', lambda m: f'href="{html.escape(link(html.unescape(m[1]), base), quote=True)}"', page)

    wiki = rewrite(make(), DOCS)

    guide = render((DOCS / "design" / "screen-guide.md").read_text())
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
