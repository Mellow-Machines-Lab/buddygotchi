"""Read the selected default folders of an already running classic Outlook.

The host calls this on the main thread of a short-lived Windows process.
Only plain values cross that boundary. A missing source means unavailable,
while an empty list means a successful check with nothing to show.
"""

from datetime import datetime, timezone
from hashlib import sha256


# OlDefaultFolders and OlObjectClass, independent of generated COM bindings.
_FOLDERS = {"mail": 6, "calendar": 9, "reminders": 13}
_MAIL, _APPOINTMENT, _TASK = 43, 26, 48
_HORIZON = 14 * 86400
_LIMIT = 512


def _store():
    from win32com.client import GetActiveObject

    # Store.GetDefaultFolder returns None for missing folders. The equivalent
    # NameSpace method can create them.
    return GetActiveObject("Outlook.Application").Session.DefaultStore


def open_folder(source: str) -> bool:
    """Open the folder only in response to a tap. Never display an item."""
    if source not in _FOLDERS:
        return False
    try:
        _store().GetDefaultFolder(_FOLDERS[source]).Display()
        return True
    except Exception:
        # Outlook may have quit. Keep COM errors, which can contain data, local.
        return False


def _jet_time(seconds):
    import win32api

    # Outlook Jet queries use the Windows user's short date and local time
    # without seconds. pywin32 extracts UTC fields from its datetime input,
    # so preserve local wall-clock fields while formatting.
    wall = datetime.fromtimestamp(seconds).replace(tzinfo=timezone.utc)
    date = win32api.GetDateFormat(0x0400, 1, wall)   # LOCALE_USER_DEFAULT, DATE_SHORTDATE
    time = win32api.GetTimeFormat(0x0400, 2, wall)   # TIME_NOSECONDS
    return (date + " " + time).replace("'", "''")


def _local_time(value):
    # pywin32 tags every COM DATE with UTC. ReceivedTime and ReminderTime
    # are local wall times, while an appointment has a dedicated StartUTC.
    return value.replace(tzinfo=None).timestamp()


def _window(items, field, start, end, condition=""):
    # Widen the filter to whole minutes and check exact instants in Python.
    date = f"[{field}] >= '{_jet_time(start)}' AND [{field}] < '{_jet_time(end + 60)}'"
    matches = items.Restrict(date + condition)
    # Outlook documents Count as undefined when expanding recurrences.
    item = matches.GetFirst()
    for _ in range(_LIMIT):
        if item is None:
            return
        yield item
        item = matches.GetNext()
    if item is not None:
        raise OverflowError("Incomplete Outlook query")


def _fingerprint(value):
    if not isinstance(value, str) or not value:
        raise ValueError("Missing Outlook ID")
    return sha256(value.encode()).hexdigest()


def _title(item, fallback):
    if item.Sensitivity != 0:  # Personal, private or confidential
        return fallback
    return " ".join((item.Subject or "")[:160].split()) or fallback


def _mail(items, now):
    recent = _window(items, "ReceivedTime", now - 90, now, " AND [UnRead] = True")
    return sorted({_fingerprint(item.EntryID) for item in recent
                   if item.Class == _MAIL and item.UnRead
                   and now - 90 <= _local_time(item.ReceivedTime) <= now})


def _calendar(items, now):
    # Outlook requires this order for recurring appointments.
    items.Sort("[Start]")
    items.IncludeRecurrences = True
    pending = {}
    rows = []
    for item in _window(items, "Start", now, now + _HORIZON):
        if item.Class != _APPOINTMENT or item.AllDayEvent:
            continue
        start = int(item.StartUTC.replace(tzinfo=timezone.utc).timestamp())
        if not now < start < now + _HORIZON:
            continue
        response = item.ResponseStatus
        if response == 4:  # Declined
            continue
        status = item.MeetingStatus
        if status in (5, 7):  # Explicit cancellation, even if now marked free
            kind = "cancelled"
        elif item.BusyStatus == 0:
            continue
        elif status == 3 and response == 5 and item.ResponseRequested:
            kind = "invitation"
        else:
            kind = "meeting"
        identity = _fingerprint(item.GlobalAppointmentID or item.EntryID)
        row = dict(id=identity, kind=kind, time=start, title=_title(item, "Calendar event"))
        if kind == "invitation":
            # One pending response per series. Accepted occurrences still
            # get distinct reminders because the host keys them by time.
            if identity not in pending or start < pending[identity]["time"]:
                pending[identity] = row
            continue
        if kind == "meeting" and item.ReminderSet:
            minutes = item.ReminderMinutesBeforeStart
            if 1 <= minutes <= 60:
                row["alert"] = start - 60 * minutes
        rows.append(row)
    return rows + list(pending.values())


def _reminders(items, now):
    rows = []
    tasks = _window(items, "ReminderTime", now - 60, now + _HORIZON,
                    " AND [Complete] = False AND [ReminderSet] = True")
    for task in tasks:
        if task.Class != _TASK or task.Complete or not task.ReminderSet:
            continue
        # DueDate may be a date alone. Only an actual timed reminder counts.
        time = int(_local_time(task.ReminderTime))
        if now - 60 < time < now + _HORIZON:
            rows.append(dict(id=_fingerprint(task.EntryID), kind="reminder", time=time,
                             title=_title(task, "Reminder")))
    return rows


def poll(sources: set[str], now: datetime) -> dict:
    if not sources.intersection(_FOLDERS):
        return {}
    if now.utcoffset() is None:
        raise ValueError("A timezone-aware clock is required")
    try:
        store = _store()
    except Exception:
        return {}
    result = {}
    for source, read in (("mail", _mail), ("calendar", _calendar), ("reminders", _reminders)):
        if source in sources:
            try:
                result[source] = read(store.GetDefaultFolder(_FOLDERS[source]).Items, now.timestamp())
            except Exception:
                # Omit an incomplete snapshot without losing the other sources.
                continue
    return result
