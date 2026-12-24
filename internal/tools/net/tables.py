"""Today's hand-written net, read out of the Swift that defines it.

`Feelings.swift` is the one place its numbers are written. This reads them
into plain dicts, so the trainer starts from what ships and never from a copy.
"""
import json, re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
FEELINGS = (ROOT / "app/BoopKit/Page/Feelings.swift").read_text()
RULES = (ROOT / "app/BoopKit/Decision/RulesDecision.swift").read_text()
MOODS = (ROOT / "app/BoopKit/Decision/MoodRules.swift").read_text()
PACK = json.loads((ROOT / "characters/boop/character.json").read_text())

SIZES = {"little": 0.25, "some": 0.5, "lot": 0.75, "floor": 0.0, "noPlay": -5.0}
ASK_IDS = {"highFive": "high five", "nose": "nose", "pet": "pet", "pickUp": "pick me up", "back": "back turned", "grumpy": "grumpy"}


def _code(text):
    return re.sub(r"//[^\n]*", "", text)


def _block(text, start, open_="[", close="]"):
    """The bracketed literal after `start` and its `=`."""
    i = text.index(open_, text.index("=", text.index(start)))
    depth, quoted = 0, False
    for j in range(i, len(text)):
        c = text[j]
        if c == '"':
            quoted = not quoted
        if quoted:
            continue
        depth += (c == open_) - (c == close)
        if depth == 0:
            return text[i:j + 1]
    raise ValueError(start)


def _num(s):
    s = s.strip()
    for k, v in SIZES.items():
        s = re.sub(rf"\b{k}\b", str(v), s)
    if not re.fullmatch(r"[-+*/.\d\s()]+", s):
        raise ValueError(s)
    return float(eval(s))


def _pairs(s):
    """`.happy: 0.5, .sad: -lot` as a dict."""
    return {k: _num(v) for k, v in re.findall(r"\.(\w+):\s*([^,\]]+)", s)}


def _cases(text, enum):
    body = _block("=" + _code(text)[_code(text).index(f"enum {enum}:"):], "=", "{", "}")
    out = []
    for line in re.findall(r"^\s*case ([\w, ]+)$", body, re.M):
        out += [x.strip() for x in line.split(",")]
    return out


CODE = _code(FEELINGS)
HAPPENINGS = _cases(FEELINGS, "Happening")
FEELS = _cases(FEELINGS, "Feeling")
MOMENTS = _cases(FEELINGS, "Moment")


def _nested(name):
    return {k: _pairs(v) for k, v in re.findall(r"\.(\w+):\s*\[([^\[\]]*)\]", _block(CODE, f"static let {name}:"))}


PUSHES = {h: _nested("pushes").get(h, {}) for h in HAPPENINGS}
NEAR = _nested("near")
HALF_LIFE = _pairs(_block(CODE, "static let halfLife:"))
UNITS = []
for name, on, src, bias, to in re.findall(
        r'Unit\(name: "([^"]+)",\s*on: \[([^\]]*)\],\s*from: \[([^\]]*)\],\s*(?:bias: ([-\d.]+),\s*)?to: \[([^\]]*)\]\)', CODE):
    UNITS.append(dict(name=name, on=re.findall(r"\.(\w+)", on), src=_pairs(src), bias=float(bias or 0), to=_pairs(to)))


def _rows(name):
    text = _block(CODE, f"static let {name}:")
    out = {}
    for key, body in re.findall(r'([\w."]+(?:\.id)?):\s*Row\(((?:[^()]|\([^()]*\))*)\)', text):
        key = key.strip('"').replace("NoticingRules.", "")
        key = "none" if key == "Actions.none" else ASK_IDS[key.split(".")[1]] if key.startswith("Actions.") else key
        bias = re.search(r"bias: ([^,\]]+)", body)
        feel, at = re.search(r"feel: \[([^\]]*)\]", body), re.search(r"at: \[([^\]]*)\]", body)
        out[key] = dict(bias=_num(bias[1]) if bias else 0.0, feel=_pairs(feel[1]) if feel else {}, at=_pairs(at[1]) if at else {})
    return out


ASKS, WHIMS, NOTICES = _rows("asks"), _rows("whims"), _rows("notices")

RC = _code(RULES)


def _faces(name):
    return {k: re.findall(r'"(\w+)"', v) for k, v in re.findall(r"\.(\w+): \[([^\]]*)\]", _block(RC, f"static let {name}:"))}


FACES, VARIATIONS = _faces("faces"), _faces("variations")

MC = _code(MOODS)


def _moves():
    """The mood map's moves in order: (from, cue, to, eases, up to)."""
    out, text = [], MC[MC.index("public static let moves"):MC.index("public static func moves")]
    text = text[text.index("return row"):]
    for m in re.finditer(r'(row|makeUp)\("(\w+)", \[(.*?)\]\)|Move\(from: "(\w+)", cue: \.(\w+), to: "(\w+)", upTo: (\d)\)', text, re.S):
        if m[4]:
            out.append((m[4], m[5], m[6], 0, int(m[7])))
        elif m[1] == "row":
            out += [(m[2], c, to, 0, 9) for c, to in re.findall(r'\(\.(\w+), "(\w+)"\)', m[3])]
        else:
            out += [(m[2], c, "calm", int(n), 9) for c, n in re.findall(r"\(\.(\w+), (\d)\)", m[3])]
    return out


MOVES = _moves()
FADES = {l["id"]: (l["fade"]["minutes"], l["fade"].get("to", "calm")) for l in PACK["lasting"] if "fade" in l}
LEVELLED = {l["id"] for l in PACK["lasting"] if "levels" in l}

if __name__ == "__main__":
    n = lambda d: sum(len(v) for v in d.values())
    rows = lambda r: sum(1 + len(x["feel"]) + len(x["at"]) for x in r.values())
    units = sum(len(u["src"]) + 1 + len(u["to"]) for u in UNITS)
    print(len(HAPPENINGS), "happenings", len(FEELS), "feelings", len(MOMENTS), "moment inputs", len(UNITS), "units")
    parts = dict(pushes=n(PUSHES), near=n(NEAR), fades=len(HALF_LIFE), units=units, asks=rows(ASKS), whims=rows(WHIMS), notices=rows(NOTICES))
    print(parts, sum(parts.values()), "numbers")
    print(list(ASKS), list(WHIMS), list(NOTICES), sorted({f for v in list(FACES.values()) + list(VARIATIONS.values()) for f in v}))
    print(len(MOVES), "mood moves", FADES, LEVELLED)
