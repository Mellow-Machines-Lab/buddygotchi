"""Local Outlook signs. The host polls, presents the sign and confirms delivery.

Only kind, heading and detail are for display. The private fields identify the
offer until the window confirms it. Only saved() may be written to disk.
"""

from dataclasses import dataclass
from datetime import datetime, time, timedelta
from hashlib import sha256


_LABEL = {"meeting": "Meeting soon", "reminder": "Due now",
          "invitation": "Invitation", "cancelled": "Canceled"}
_FRESH = 65  # Two 30-second polls plus jitter. Pause after sleep or a clock jump.


def _key(text):
    return sha256(text.encode("utf-8", "replace")).hexdigest()


def _seconds(value):
    # Leave a day of room at the upper end for conversion to a local time.
    return type(value) in (float, int) and 0 < value < 253_402_214_400


def _ledger(values):
    if not isinstance(values, dict):
        return {}
    return {k: v for k, v in values.items() if isinstance(k, str) and len(k) == 64
            and all(c in "0123456789abcdef" for c in k) and _seconds(v)}


def _stamp(at, now):
    local = datetime.fromtimestamp(at, now.tzinfo)
    return local.strftime("%H:%M" if local.date() == now.date() else "%b %d %H:%M")


def _count(n, noun):
    return str(n) + " " + noun + ("s" if n != 1 else "")


@dataclass(frozen=True)
class _Item:
    kind: str
    at: float
    title: str
    alert: float
    event: str
    receipt: str

    @staticmethod
    def read(row, kinds):
        if not isinstance(row, dict) or row.get("kind") not in kinds:
            return None
        kind, uid, at = row["kind"], row.get("id"), row.get("time")
        if type(uid) not in (str, int) or not uid or not _seconds(at):
            return None
        title = row.get("title")
        title = " ".join(title[:160].split()) if isinstance(title, str) else ""
        alert = row.get("alert")
        if not _seconds(alert) or not at - 3600 <= alert < at:
            alert = at - 300
        occurrence = f"{int(at)}/{uid}"
        return _Item(kind, at, title, alert, _key("event/" + occurrence), _key(kind + "/" + occurrence))


def _sign(items, now):
    first = items[0]
    kind = first.kind
    if len(items) == 1:
        heading = _stamp(first.at, now) + " · " + _LABEL[kind]
        detail = first.title or ("Reminder" if kind == "reminder" else "Calendar event")
    elif kind == "invitation":
        heading, detail = _count(len(items), "invitation"), "Respond in Outlook"
    else:
        heading, detail = _count(len(items), "cancellation"), "Schedule updated"
    return {"kind": kind, "heading": heading, "detail": detail,
            "_receipts": {item.receipt: item.at + 120 for item in items}}


def _matches(sign, current):
    # The host may also have added a token or a voice. Neither affects validity.
    return current is not None and all(sign.get(k) == v for k, v in current.items())


class Agenda:
    """Schedule against UTC seconds. Use the caller's local time for display and morning."""

    def __init__(self, saved: dict | None = None):
        state = saved if isinstance(saved, dict) else {}
        self._known = _ledger(state.get("known"))
        self._seen = _ledger(state.get("seen"))
        self._last = None
        self._items = {}
        self._armed = set()
        self._mail = None
        self._new = set()
        self._arrival = None
        self._quiet_until = 0

    def saved(self) -> dict:
        return {"known": self._known.copy(), "seen": self._seen.copy()}

    def _fresh(self, t):
        return self._last is not None and 0 <= t - self._last <= _FRESH

    def replace(self, snapshot: dict, now: datetime):
        """Replace all sources together. An omitted source is unavailable or off."""
        t = now.timestamp()
        if not self._fresh(t):
            self._armed.clear()
            self._mail = None
            self._quiet_until = 0
        self._last = t
        self._known = {k: v for k, v in self._known.items() if v > t}
        self._seen = {k: v for k, v in self._seen.items() if v > t}
        items = {}
        armed = set()
        for source, kinds in (("calendar", ("meeting", "invitation", "cancelled")),
                              ("reminders", ("reminder",))):
            rows = snapshot.get(source)
            if not isinstance(rows, list):
                continue
            for row in rows:
                item = _Item.read(row, kinds)
                if not item:
                    continue
                if item.kind == "reminder":
                    # A recent due time can survive a poll, never a missed deadline
                    # discovered on startup, restart or after a source disappeared.
                    if item.at <= t - 60 or (item.at < t and item.receipt not in self._armed):
                        continue
                    armed.add(item.receipt)
                elif item.at <= t:
                    continue
                elif item.kind == "cancelled":
                    if item.event not in self._known:
                        continue
                else:
                    self._known[item.event] = item.at
                items[item.receipt] = item
        self._armed = armed
        self._items = dict(sorted(items.items(), key=lambda pair: (pair[1].at, pair[0])))
        self._inbox(snapshot.get("mail"), t)

    def _inbox(self, ids, t):
        if not isinstance(ids, list):
            self._mail = None
            self._arrival = None
            self._new.clear()
            return
        current = {uid for uid in ids if type(uid) in (int, str) and uid}
        if self._mail is None:
            self._mail = dict.fromkeys(current, t)  # Silent first scan or reconnect.
            self._arrival = None
            self._new.clear()
            return
        self._mail = {k: v for k, v in self._mail.items() if t - v < 120}
        self._new.intersection_update(current)
        arrivals = current - self._mail.keys()
        if arrivals and t >= self._quiet_until:
            self._new.update(arrivals)
            self._arrival = t
        if not self._new:
            self._arrival = None
        self._mail.update(dict.fromkeys(current, t))

    def _briefing(self, now):
        if not 5 <= now.hour < 12:
            return None
        tomorrow = datetime.combine(now.date() + timedelta(days=1), time.min, now.tzinfo)
        start, end = now.timestamp(), tomorrow.timestamp()
        today = [i for i in self._items.values()
                 if i.kind in ("meeting", "reminder") and start <= i.at < end]
        if not today:
            return None
        counts = [_count(n, kind) for kind in ("meeting", "reminder")
                  if (n := sum(i.kind == kind for i in today))]
        first = today[0]
        return {"kind": "briefing", "_first": first.kind, "heading": " · ".join(counts),
                "detail": _stamp(first.at, now) + " · " + (first.title or "First up"),
                "_receipts": {_key("day/" + now.date().isoformat()): end}}

    def next(self, now: datetime) -> dict | None:
        """Return a repeatable offer. A blocked window consumes no receipts."""
        t = now.timestamp()
        if not self._fresh(t):
            return None
        meeting = None
        batches = {"cancelled": [], "invitation": []}
        for item in self._items.values():
            if item.receipt in self._seen:
                continue
            if item.kind == "reminder":
                if item.at <= t < item.at + 60:
                    return _sign([item], now)
            elif item.at > t:
                if item.kind == "meeting":
                    if meeting is None and t >= item.alert:
                        meeting = item
                else:
                    batches[item.kind].append(item)
        if meeting:
            return _sign([meeting], now)
        for items in batches.values():
            if items:
                return _sign(items, now)
        briefing = self._briefing(now)
        if briefing and self._seen.keys().isdisjoint(briefing["_receipts"]):
            return briefing
        if self._arrival is not None and t - self._arrival <= 45 and t >= self._quiet_until:
            return {"kind": "mail", "heading": "New mail", "detail": "Open Outlook",
                    "_arrival": self._arrival}
        return None

    def still_current(self, sign: dict, now: datetime) -> bool:
        """Recheck a displayed sign, even once delivery has suppressed further offers."""
        t = now.timestamp()
        if not self._fresh(t):
            return False
        if sign["kind"] == "mail":
            if self._arrival is None or self._arrival != sign.get("_arrival") or t - self._arrival > 45:
                return False
            ahead = self.next(now)
            return not ahead or ahead["kind"] in ("mail", "briefing")
        if sign["kind"] == "briefing":
            return _matches(sign, self._briefing(now))
        items = []
        for key in sign.get("_receipts", {}):
            item = self._items.get(key)
            if item is None or item.kind != sign["kind"]:
                return False
            if item.kind == "reminder":
                if not item.at <= t < item.at + 60:
                    return False
            elif t >= item.at:
                return False
            if item.kind == "meeting" and t < item.alert:
                return False
            items.append(item)
        return bool(items) and _matches(sign, _sign(items, now))

    def delivered(self, sign: dict, now: datetime):
        if not self.still_current(sign, now):
            return
        if sign["kind"] == "mail":
            if now.timestamp() >= self._quiet_until:
                self._quiet_until = now.timestamp() + 90
        else:
            self._seen.update(sign["_receipts"])
