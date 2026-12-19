"""Choose local alert recordings with the same title rotation as NotificationVoice.swift."""

import random


_LINES = {
    "mail": ("plain__happy", "letter__calm", "majesty__happy"),
    "meeting": ("soon__focused", "time__happy", "majesty__calm"),
    "reminder": ("time__happy", "little__calm", "majesty__happy"),
    "invitation": ("invite__happy", "reply__curious", "majesty__happy"),
    "cancelled": ("plain__calm", "update__calm", "majesty__calm"),
    "briefing": ("day__calm", "today__happy", "majesty__calm"),
}
_EXPLICIT = "notice.mail.explicit__excited"
_KIND = {f"notice.{kind}.{line}": kind for kind, lines in _LINES.items() for line in lines}
_KIND[_EXPLICIT] = "mail"


def _available(index):
    """Fail silent on ambiguous metadata. The renderer also checks binary bounds."""
    if not isinstance(index, list) or len(index) > len(_KIND):
        return set()
    ids, ranges = set(), []
    for entry in index:
        if not isinstance(entry, dict):
            return set()
        key, offset, length = entry.get("id"), entry.get("offset"), entry.get("length")
        if (not isinstance(key, str) or key not in _KIND or key in ids
                or entry.get("kind") != _KIND[key] or entry.get("explicit") is not (key == _EXPLICIT)
                or type(offset) is not int or offset < 0 or type(length) is not int
                or not 0 < length <= 6 * 11025 or offset + length >= 2**53):
            return set()
        ids.add(key)
        ranges.append((offset, offset + length))
    end = 0
    for start, stop in sorted(ranges):
        if start < end:
            return set()
        end = stop
    return ids


class Voices:
    def __init__(self, index: list[dict]):
        self._available = _available(index)
        self._last = {}
        self._addressed = False

    def pick(self, kind: str, title: str, swearing: bool, explicit: bool) -> dict:
        if not isinstance(kind, str) or kind not in _LINES:
            return {}
        if kind == "mail" and swearing is True and explicit is True and _EXPLICIT in self._available:
            return {"voice": _EXPLICIT, "explicit": True}
        first, second, named = [f"notice.{kind}.{line}" for line in _LINES[kind]]
        # One in three over time. A title blocks the next coin flip across all kinds.
        if named in self._available and (title == "always" or
                (title == "sometimes" and not self._addressed and random.random() < 0.5)):
            self._addressed = True
            return {"voice": named, "explicit": False}
        plain = [line for line in (first, second) if line in self._available]
        if not plain:
            return {}
        choices = [line for line in plain if line != self._last.get(kind)]
        self._last[kind] = random.choice(choices or plain)
        self._addressed = False
        return {"voice": self._last[kind], "explicit": False}
