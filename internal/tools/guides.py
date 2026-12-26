#!/usr/bin/env python3
"""Makes Boop's two guides, each one designed page, from their Markdown:
documentation/product.md, what to expect from Boop, and
documentation/architecture.md, how it is built.

    make -C internal guides
        writes documentation/product.html and architecture.html. The Markdown
        is the source, so never edit a page.
        internal/tools/tests/test_docs.py fails on a stale one.
    internal/tools/.venv/bin/python internal/tools/guides.py OUT_DIR [product=URL] [architecture=URL]
        writes both to share with someone who has no repository: each one
        file, pictures and all. The URLs are where each is, for the links
        between them.

In a shared guide a link to a file of the repository is plain text, as its
reader can't open it.
"""
import base64
import hashlib
import html
import os
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DOCS = ROOT / "documentation"
CSS = Path(__file__).resolve().with_name("guides.css")
GUIDES = ["product", "architecture"]
DIAGRAMS = DOCS / "media" / "diagrams"
HERO = "../characters/boop/tests/golden-gel/agents/three-agents.png"
SEARCH = {
    "product": "What Boop, a small desk creature that watches your Claude Code and Codex agents, does and how it "
               "behaves: its moods, reactions and speeds, the screens, everything it notices, and what leaves your Mac.",
    "architecture": "How Boop, a small desk creature that watches coding agents, is built: an event followed from hook "
                    "to screen, the decisions and what they cost, the rules, the writer, the memory and the link.",
}


def stamp() -> str:
    """The guides' sources and what draws them, as one number, which each
    page carries. The standard library is enough to check it."""
    sum = hashlib.sha256()
    for file in [DOCS / f"{g}.md" for g in GUIDES] + [Path(__file__).resolve(), CSS] + sorted(DIAGRAMS.glob("*.svg")):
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
    """A diagram drawn into the page, so its colours are the page's (guides.css)."""
    svg = re.sub(r"<style>.*?</style>\n?", "", (DIAGRAMS / src).read_text(), flags=re.S)
    svg = re.sub(r'aria-label="[^"]*"', lambda _: f'aria-label="{alt}"', svg, count=1)
    return f'<div class="drawing">{svg.strip()}</div>'


def designed(page: str) -> str:
    """Plain rendered Markdown in the guides' shapes: a table of pictures as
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


def make(guide: str) -> str:
    """The page of `guide`: its title and opening at the top, then each
    chapter (##) a numbered part."""
    file = DOCS / f"{guide}.md"
    text = file.read_text()
    nav, parts = [], []

    def heading(m: re.Match) -> str:
        level, inner = int(m[1]), m[2]
        own = re.search(r'<a id="([^"]+)"></a>', inner)
        inner = re.sub(r'<a id="[^"]+"></a>', "", inner)
        name, plain = own[1] if own else slug(html.unescape(inner)), re.sub(r"<[^>]+>", "", inner)
        if level == 2:
            number = sum('class="part"' in n for n in nav) + 1
            nav.append(f'  <a class="part" href="#{name}">{number}. {plain}</a>')
            inner = f'<span class="part-no">{number}</span> {inner}'
        elif level == 3 and own:
            nav.append(f'  <a class="sub" href="#{name}">{plain}</a>')
        return f'<h{level} id="{name}">{inner}</h{level}>'

    def link(m: re.Match) -> str:
        path, _, frag = html.unescape(m[2]).partition("#")
        if "://" in path or not path:
            return m[0]
        to = (file.parent / path).resolve()
        if to.parent == DOCS and to.stem in GUIDES and m[1] == "href":
            to = to.with_suffix(".html")
        out = os.path.relpath(to, DOCS) + ("#" + frag if frag else "")
        return f'{m[1]}="{html.escape(out, quote=True)}"'

    first, *chapters = re.split(r"(?=<h2>)", render(text))
    top = re.search(r"<h1>(.*?)</h1>(.*)", first, re.S)
    title = re.sub(r"<[^>]+>", "", top[1])
    anchor = re.search(r'<a id="([^"]+)"></a>', top[1])
    opening = re.sub(r'\b(src|href)="([^"]+)"', link, top[2]).strip()
    for chapter in chapters:
        page = re.sub(r"<h([2-4])>(.*?)</h\1>", heading, chapter, flags=re.S)
        page = designed(re.sub(r'\b(src|href)="([^"]+)"', link, page))
        parts.append(f"<section>\n{page}</section>")
    return f"""<!DOCTYPE html>
<!-- Made from {guide}.md by `make -C internal guides`: edit that. sources: {stamp()} -->
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{title}</title>
<meta name="claude:search" content="{html.escape(SEARCH[guide], quote=True)}">
<style>
{CSS.read_text()}</style>
</head>
<body>

<header>
  <div>
    <h1 id="{anchor[1] if anchor else "top"}">{title}</h1>
    {opening}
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


def share(guide: str, out: Path, urls: dict) -> str:
    """The guide on its own, as one file in `out`, its pictures in it."""
    def picture(m: re.Match) -> str:
        file = (DOCS / m[1]).resolve()
        kind = "svg+xml" if file.suffix == ".svg" else file.suffix[1:]
        return f'src="data:image/{kind};base64,{base64.b64encode(file.read_bytes()).decode()}"'

    page = make(guide)
    for other, url in urls.items():
        page = re.sub(rf'href="{other}\.html(#[\w-]+)?"', f'href="{url}"', page)
    page = re.sub(r'<a href="(?!#|https?:)[^"]*">(.*?)</a>', r"\1", page, flags=re.S)
    page = re.sub(r"<!-- Made from.*?-->\n", "", page)
    page = re.sub(r'\bsrc="([^"]+)"', picture, page)
    (out / f"{guide}.html").write_text(page)
    return f"{out / guide}.html: {len(page) // 1024} kB"


def main() -> None:
    if len(sys.argv) > 1:
        out = Path(sys.argv[1])
        out.mkdir(parents=True, exist_ok=True)
        urls = dict(a.split("=", 1) for a in sys.argv[2:])
        for guide in GUIDES:
            print(share(guide, out, urls))
        return
    for guide in GUIDES:
        (DOCS / f"{guide}.html").write_text(make(guide))
        print(f"documentation/{guide}.html is made from {guide}.md")


if __name__ == "__main__":
    main()
