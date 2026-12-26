"""What the app says: its happenings, feelings and facts, the faces and the mood
map, read out of the Swift that defines them, and the numbers that ship
(`feelings.json`). The trainer reads them here, so it never works from a copy.
"""
import json, re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
FEELINGS = (ROOT / "app/BoopKit/Page/Feelings.swift").read_text()
RULES = (ROOT / "app/BoopKit/Decision/RulesDecision.swift").read_text()
MOODS = (ROOT / "app/BoopKit/Decision/MoodRules.swift").read_text()
PACK = json.loads((ROOT / "characters/boop/character.json").read_text())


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


NUMBERS = json.loads((ROOT / "characters/boop/steering/feelings.json").read_text())


def _cases(text, enum):
    body = _block("=" + _code(text)[_code(text).index(f"enum {enum}:"):], "=", "{", "}")
    out = []
    for line in re.findall(r"^\s*case ([\w, ]+)$", body, re.M):
        out += [x.strip() for x in line.split(",")]
    return out


HAPPENINGS = _cases(FEELINGS, "Happening")
FEELS = _cases(FEELINGS, "Feeling")
MOMENTS = _cases(FEELINGS, "Moment")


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
    print(len(HAPPENINGS), "happenings", len(FEELS), "feelings", len(MOMENTS), "moment inputs")
    print(len(MOVES), "mood moves", FADES, LEVELLED)
