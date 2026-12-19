"""Optional delegated Microsoft Graph reader. Only connect() can open a browser."""
import sys
from datetime import UTC, datetime, timedelta
from functools import lru_cache
from hashlib import sha256
from time import monotonic
from urllib.parse import quote, urlsplit
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

_ROOT = "https://graph.microsoft.com/v1.0/me/"
_SCOPES = {"mail": "Mail.ReadBasic", "calendar": "Calendars.ReadBasic", "reminders": "Tasks.Read"}
_WINDOW = timedelta(days=14)


def _id(value):
    return sha256(value.encode()).hexdigest()


def _utc(dt):
    return dt.astimezone(UTC).isoformat(timespec="seconds").replace("+00:00", "Z")


@lru_cache(maxsize=1)
def _windows_zones():
    # Some To Do responses use Windows time zone keys even with Prefer: UTC.
    # Let Windows apply that zone's own transition rules for the task date.
    import ctypes as c
    time = c.c_ushort * 8  # SYSTEMTIME

    class Zone(c.Structure):
        _fields_ = [("bias", c.c_long), ("standard", c.c_wchar * 32), ("winter", time),
                    ("standard_bias", c.c_long), ("daylight", c.c_wchar * 32), ("summer", time),
                    ("daylight_bias", c.c_long), ("key", c.c_wchar * 128), ("disabled", c.c_ubyte)]

    api = c.WinDLL("kernel32")
    zones = {}
    for i in range(512):
        zone = Zone()
        if api.EnumDynamicTimeZoneInformation(i, c.byref(zone)) != 0:
            break
        zones[zone.key] = zone

    def convert(when, key):
        if key not in zones:
            return None
        local = time(when.year, when.month, 0, when.day, when.hour, when.minute, when.second, 0)
        utc = time()
        if api.TzSpecificLocalTimeToSystemTimeEx(c.byref(zones[key]), c.byref(local), c.byref(utc)):
            return datetime(utc[0], utc[1], utc[3], utc[4], utc[5], utc[6], tzinfo=UTC)
        return None
    return convert


def _instant(value):
    """Never guess at a midnight due date or use the machine's current offset."""
    if not isinstance(value, dict):
        return None
    raw, zone = value.get("dateTime"), value.get("timeZone")
    if not isinstance(raw, str) or "T" not in raw:
        return None
    try:
        when = datetime.fromisoformat(raw)
        if when.tzinfo:
            return when.astimezone(UTC)
        if zone == "UTC":
            return when.replace(tzinfo=UTC)
        if not isinstance(zone, str) or not zone:
            return None
        try:
            return when.replace(tzinfo=ZoneInfo(zone)).astimezone(UTC)
        except ZoneInfoNotFoundError:
            if sys.platform == "win32":
                return _windows_zones()(when, zone)
    except (ValueError, OverflowError, OSError):
        pass
    return None


class _Unavailable(Exception):
    """An incomplete scan must not become an empty, authoritative snapshot."""


class _Unsupported(_Unavailable):
    pass


class Graph:
    def __init__(self, client_id: str, sources: set[str]):
        if not sources or not set(sources) <= _SCOPES.keys() or not client_id.strip():
            raise ValueError("Choose a source and a Microsoft application ID.")
        self._client_id = client_id.strip()
        self._sources = tuple(k for k in _SCOPES if k in sources)
        self._scopes = [_SCOPES[k] for k in self._sources]
        self._app = self._account = None
        self._pause = {}
        self._backoff = {}
        self._list = None
        self._filter_tasks = True

    def connect(self) -> bool:
        # A fresh app owns one in-memory account. No broker or persistent token cache.
        self._app = self._account = self._list = None
        self._filter_tasks = True
        try:
            from msal import PublicClientApplication
            app = PublicClientApplication(self._client_id, authority="https://login.microsoftonline.com/common",
                                          timeout=6)
            result = app.acquire_token_interactive(scopes=self._scopes, prompt="select_account", timeout=120)
            if not result or not result.get("access_token"):
                return False
            accounts = app.get_accounts()
            if len(accounts) != 1:
                return False
            self._app, self._account = app, accounts[0]
            return True
        except Exception:
            # MSAL and HTTP errors can contain personal details. Never forward them.
            return False

    def poll(self, now: datetime) -> dict:
        if now.utcoffset() is None:
            raise ValueError("A time zone is required.")
        if self._app is None:
            raise PermissionError("Connect Microsoft first.")
        try:
            result = self._app.acquire_token_silent(scopes=self._scopes, account=self._account)
        except Exception:
            return {}
        if not result or not result.get("access_token"):
            if result and result.get("error") in ("temporarily_unavailable", "server_error"):
                return {}
            raise PermissionError("Reconnect Microsoft.")
        snapshot = {}
        now = now.astimezone(UTC)
        deadline = monotonic() + 15
        for source in self._sources:
            if monotonic() < self._pause.get(source, 0):
                continue
            try:
                read = {"mail": self._mail, "calendar": self._calendar, "reminders": self._reminders}[source]

                def pages(path, **query):
                    return self._pages(source, result["access_token"], deadline, path, query)

                snapshot[source] = read(pages, now)
                self._backoff.pop(source, None)
            except (_Unavailable, ValueError, TypeError, KeyError, OverflowError, AttributeError):
                continue
        return snapshot

    def _pages(self, source, token, deadline, path, query):
        import requests
        url = _ROOT + path
        params = {"$top": 100, **{"$" + k if k in ("select", "filter") else k: v for k, v in query.items()}}
        headers = {"Authorization": "Bearer " + token, "Prefer": 'outlook.timezone="UTC"'}
        # Use each nextLink verbatim. Do not follow redirects or carry a token off Graph.
        for _ in range(8):
            remaining = deadline - monotonic()
            if (remaining <= 0 or not isinstance(url, str)
                    or urlsplit(url)[:2] != ("https", "graph.microsoft.com")):
                raise _Unavailable
            try:
                response = requests.get(url, params=params, headers=headers,
                                        timeout=min(4, remaining), allow_redirects=False)
            except requests.RequestException:
                raise _Unavailable from None
            if response.status_code == 401:
                raise PermissionError("Reconnect Microsoft.")
            if response.status_code == 429:
                delay = self._backoff.get(source, 30)
                self._backoff[source] = min(1800, delay * 2)
                hint = response.headers.get("Retry-After", "")
                if hint.isdigit() and len(hint) <= 10:
                    delay = max(1, int(hint))
                self._pause[source] = monotonic() + delay
                raise _Unavailable
            if response.status_code == 404 and source == "reminders":
                self._list = None
            if response.status_code == 400:
                raise _Unsupported
            if response.status_code != 200:
                raise _Unavailable
            payload = response.json()
            rows = payload.get("value") if isinstance(payload, dict) else None
            if not isinstance(rows, list) or len(rows) > 1000:
                raise _Unavailable
            for row in rows:
                if not isinstance(row, dict) or not isinstance(row.get("id"), str) or not row["id"]:
                    raise _Unavailable
                yield row
            if "@odata.nextLink" not in payload:
                return
            url, params = payload["@odata.nextLink"], None
        raise _Unavailable

    @staticmethod
    def _mail(pages, now):
        start = now - timedelta(seconds=90)
        rows = pages("mailFolders/inbox/messages", select="id,isRead,receivedDateTime",
                     filter=f"receivedDateTime ge {_utc(start)} and receivedDateTime le {_utc(now)} and isRead eq false")
        ids = []
        for row in rows:
            kind = row.get("@odata.type", "#microsoft.graph.message")
            if type(row.get("isRead")) is not bool:
                raise _Unavailable
            if row["isRead"] or kind not in ("#microsoft.graph.message", "microsoft.graph.message"):
                continue  # Meeting requests and cancellations belong to Calendar.
            received = _instant({"dateTime": row.get("receivedDateTime")})
            if received is None:
                raise _Unavailable
            if start <= received <= now:
                ids.append(_id(row["id"]))
        return list(dict.fromkeys(ids))

    @staticmethod
    def _calendar(pages, now):
        events = pages("calendarView", startDateTime=_utc(now), endDateTime=_utc(now + _WINDOW),
                       select="id,seriesMasterId,subject,sensitivity,start,isAllDay,isCancelled,isOrganizer,responseRequested,"
                              "responseStatus,showAs,isReminderOn,reminderMinutesBeforeStart")
        entries = []
        pending = {}
        for row in events:
            start = _instant(row.get("start"))
            status = row.get("responseStatus")
            answer = status.get("response") if isinstance(status, dict) else None
            if type(row.get("isAllDay")) is not bool or type(row.get("isCancelled")) is not bool:
                raise _Unavailable
            if not start or not now < start < now + _WINDOW or row["isAllDay"] or answer == "declined":
                continue
            if row["isCancelled"]:
                kind = "cancelled"
            elif row.get("showAs") == "free":
                continue
            elif (answer in ("none", "notResponded") and row.get("isOrganizer") is False
                  and row.get("responseRequested", True) is True):
                kind = "invitation"
            else:
                kind = "meeting"
            series = row.get("seriesMasterId") or row["id"]
            title = (row.get("subject") or "")[:160] if row.get("sensitivity") == "normal" else "Calendar event"
            entry = {"id": _id(series), "kind": kind, "time": int(start.timestamp()), "title": title}
            if kind == "invitation":
                if series not in pending or entry["time"] < pending[series]["time"]:
                    pending[series] = entry
                continue
            lead = row.get("reminderMinutesBeforeStart")
            if kind == "meeting" and row.get("isReminderOn") is True and type(lead) is int and 1 <= lead <= 60:
                entry["alert"] = entry["time"] - lead * 60
            entries.append(entry)
        return entries + list(pending.values())

    def _reminders(self, pages, now):
        if self._list is None:
            lists = pages("todo/lists", select="id,wellknownListName")
            self._list = next((row["id"] for row in lists if row.get("wellknownListName") == "defaultList"), None)
            if not self._list or self._list in (".", ".."):
                self._list = None
                raise _Unavailable
        path = "todo/lists/" + quote(self._list, safe="") + "/tasks"
        select = "id,status,title,isReminderOn,reminderDateTime"
        # Some To Do deployments support only a subset of OData filters.
        # Avoid repeating a rejected query on every poll.
        if self._filter_tasks:
            try:
                tasks = list(pages(path, select=select, filter="isReminderOn eq true"))
            except _Unsupported:
                self._filter_tasks = False
        if not self._filter_tasks:
            tasks = list(pages(path, select=select))
        entries = []
        for row in tasks:
            if row.get("isReminderOn") is not True or row.get("status") in (None, "completed"):
                continue
            when = _instant(row.get("reminderDateTime"))
            if when and now - timedelta(seconds=60) < when < now + _WINDOW:
                entries.append({"id": _id(row["id"]), "kind": "reminder", "time": int(when.timestamp()),
                                "title": (row.get("title") or "")[:160]})
        return entries
