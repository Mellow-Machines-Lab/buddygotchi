#!/usr/bin/env python3
"""Makes the wiki, one designed page, from documentation/'s Markdown pages.

    make -C internal wiki
        writes documentation/wiki.html. The Markdown is the source, so never
        edit the page. internal/tools/tests/test_docs.py fails on a stale one.
    internal/tools/.venv/bin/python internal/tools/wikipage.py OUT
        writes the guide, to share with someone who has no repository:
        index.html and img/, with the parts that explain Boop (GUIDE).

In the guide a link to a file of the repository is plain text, as its reader
can't open it.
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
# The wiki's parts, in order: documentation/README.md's table has the same.
GUIDE = ["overview.md", "behaviour.md", "design/guidelines.md", "architecture.md", "signals.md"]
PAGES = GUIDE + ["words.md", "status.md", "README.md"]
DIAGRAMS = DOCS / "media" / "diagrams"
HERO = "../characters/boop/tests/golden-gel/agents/three-agents.png"
SEARCH = ("A guide to Boop, a small desk creature that watches your Claude Code and Codex agents: what it is, "
          "how it behaves, what you see, how it works, and everything it can sense. "
          "Prose with pictures and diagrams, and the full lists in sections that open.")


def stamp() -> str:
    """The wiki's sources and what draws it, as one number, which the page
    carries. The standard library is enough to check it."""
    sum = hashlib.sha256()
    for file in [DOCS / p for p in PAGES] + [Path(__file__).resolve(), CSS] + sorted(DIAGRAMS.glob("*.svg")):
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


def diagram(src: str, alt: str) -> str:
    """A diagram drawn into the page, so its colours are the page's (wiki.css)."""
    svg = re.sub(r"<style>.*?</style>\n?", "", (DIAGRAMS / src).read_text(), flags=re.S)
    svg = re.sub(r'aria-label="[^"]*"', lambda _: f'aria-label="{alt}"', svg, count=1)
    return f'<div class="drawing">{svg.strip()}</div>'


def designed(page: str) -> str:
    """Plain rendered Markdown in the wiki's shapes: a table of pictures as
    a grid, an example in a box, a worked flow as numbered steps, and a
    state as a tag."""
    def grid(m: re.Match) -> str:
        cells = re.findall(r"<tr>\s*<td>(.*?)</td>\s*<td>(.*?)</td>\s*</tr>", m[1], re.S)
        wide = " wide" if 'width="260"' in m[1] else ""
        return f'<div class="shots{wide}">\n' + "\n".join(
            f"<figure>{picture}<figcaption>{caption}</figcaption></figure>" for picture, caption in cells) + "\n</div>"

    def table(m: re.Match) -> str:
        first = [len(re.sub(r"<[^>]+>", "", c)) for c in re.findall(r"<tr>\s*<td>(.*?)</td>", m[0], re.S)]
        # A first column of names stays on one line, one of sentences wraps.
        body = m[0] if max(first, default=0) <= 32 else re.sub(r"(<tr>\s*)<td>", r'\1<td class="wrap">', m[0])
        if "<th>State</th>" in body:
            body = re.sub(r"(<tr>\s*<td[^>]*>.*?</td>\s*<td>)(.*?)</td>",
                          lambda c: f'{c[1]}<span class="tag{" ok" if c[2] == "built" or c[2].endswith("out") else ""}">{c[2]}</span></td>',
                          body, flags=re.S)
        return f'<div class="table">{body}</div>'

    page = re.sub(r'<p><img src="[^"]*media/diagrams/([\w-]+\.svg)" alt="([^"]*)"\s*/?></p>', lambda m: diagram(m[1], m[2]), page)
    page = re.sub(r"<table>\s*<thead>\s*<tr>\s*<th>Picture</th>.*?</thead>(.*?)</table>", grid, page, flags=re.S)
    page = re.sub(r"<table>.*?</table>", table, page, flags=re.S)
    page = re.sub(r"<blockquote>(\s*<p><strong>Example)", r'<blockquote class="eg">\1', page)
    return re.sub(r"<ol>(\s*<li>\s*<p><strong>)", r'<ol class="steps">\1', page)


def make(pages: list = PAGES, title: str = "Boop: the wiki") -> str:
    """The page: every one of `pages` a numbered part, with its links between
    them kept on it."""
    texts = {(DOCS / p).resolve(): (DOCS / p).read_text() for p in pages}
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
                inner = f'<span class="part-no">{number}</span> {inner}'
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
        page = designed(re.sub(r'\b(src|href)="([^"]+)"', link, page))
        parts.append(f"<section>\n{page}</section>")
    return f"""<!DOCTYPE html>
<!-- Made from the Markdown pages beside it by `make -C internal wiki`: edit those. sources: {stamp()} -->
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{title}</title>
<meta name="claude:search" content="{html.escape(SEARCH, quote=True)}">
<style>
{CSS.read_text()}</style>
</head>
<body>

<header>
  <div>
    <h1>{title}</h1>
    <p>Boop is a small creature for your desk. It watches your coding agents, tells you when one needs you, and has feelings about how it goes.</p>
    <p class="how">Read it from the top like a story. The full lists are folded away: open one when you need it. <button type="button" id="all" hidden>Open them all</button></p>
  </div>
  <img src="{HERO}" alt="Boop types at its desk, with a small Boop below for each agent">
</header>

<div class="page">
<nav aria-label="Contents">
{chr(10).join(nav)}
</nav>

<main>
{chr(10).join(parts)}
</main>
</div>
<script>
{{
  const lists = [...document.querySelectorAll('details')], all = document.getElementById('all');
  all.hidden = false;
  all.onclick = () => {{
    const open = lists.some(d => !d.open);
    lists.forEach(d => d.open = open);
    all.textContent = open ? 'Close them all' : 'Open them all';
  }};
  // A link to something inside a closed list opens the list.
  const reveal = () => {{
    const to = document.getElementById(decodeURIComponent(location.hash.slice(1))), list = to && to.closest('details');
    if (list && !list.open) {{ list.open = true; to.scrollIntoView(); }}
  }};
  addEventListener('hashchange', reveal); reveal();
  // The menu marks where you are.
  const links = [...document.querySelectorAll('nav a')], at = links.map(a => document.getElementById(a.hash.slice(1)));
  const mark = () => {{
    let i = at.findIndex(h => h.getBoundingClientRect().top > 120);
    i = (i < 0 ? at.length : i) - 1;
    links.forEach((a, n) => n === i ? a.setAttribute('aria-current', 'true') : a.removeAttribute('aria-current'));
  }};
  addEventListener('scroll', () => requestAnimationFrame(mark), {{ passive: true }}); mark();
}}
</script>
</body>
</html>
"""


def share(out: Path) -> str:
    """The guide on its own, in `out`, with its pictures beside it."""
    (out / "img").mkdir(parents=True, exist_ok=True)
    pictures = set()

    def picture(m: re.Match) -> str:
        file = (DOCS / m[1]).resolve()
        name = "-".join(file.relative_to(ROOT).parts[-3:])
        shutil.copyfile(file, out / "img" / name)
        pictures.add(name)
        return f'src="img/{name}"'

    page = re.sub(r'\bsrc="([^"]+)"', picture, make(GUIDE, "How Boop works"))
    page = re.sub(r'<a href="(?!#|https?:)[^"]*">(.*?)</a>', r"\1", page, flags=re.S)
    page = re.sub(r"<!-- Made from.*?-->\n", "", page)
    (out / "index.html").write_text(page)
    return f"{out / 'index.html'}: {len(page) // 1024} kB, {len(pictures)} pictures"


def main() -> None:
    if len(sys.argv) > 1:
        return print(share(Path(sys.argv[1])))
    (DOCS / "wiki.html").write_text(make())
    print("documentation/wiki.html is made from its Markdown")


if __name__ == "__main__":
    main()
