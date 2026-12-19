"""Exercise the Outlook boundary without starting Outlook or accessing a profile."""

import json
import sys
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path
from types import SimpleNamespace as Record
from unittest.mock import Mock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
try:
    import classic
finally:
    sys.path.pop(0)


NOW = datetime(2026, 12, 19, 10, 15, 32, tzinfo=timezone(timedelta(hours=8)))
T = int(NOW.timestamp())


def local(seconds):
    # A local OLE DATE tagged by pywin32 with UTC.
    return datetime.fromtimestamp(T + seconds).replace(tzinfo=timezone.utc)


def mail(uid="mail-id", age=30, **options):
    # No Subject, Body, Sender or Recipients attributes on purpose.
    return Record(**(dict(Class=43, EntryID=uid, ReceivedTime=local(-age), UnRead=True) | options))


def appointment(uid="meeting-id", seconds=300, **options):
    return Record(**(dict(
        Class=26, GlobalAppointmentID=uid, StartUTC=datetime.fromtimestamp(T + seconds, timezone.utc),
        AllDayEvent=False, ResponseStatus=3, MeetingStatus=3, ResponseRequested=True, BusyStatus=2,
        Sensitivity=0, Subject=" Test \n  予定 ", ReminderSet=True, ReminderMinutesBeforeStart=10,
    ) | options))


def task(seconds=30, **options):
    return Record(**(dict(Class=48, EntryID="task-id", Complete=False, ReminderSet=True,
                          ReminderTime=local(seconds), Subject="Reminder", Sensitivity=0) | options))


class Items:
    """Only a filtered collection may be read. No Count or bulk enumeration."""

    def __init__(self, *items):
        self.rows = items
        self.steps = []

    def Sort(self, field):
        self.steps.append(field)

    @property
    def IncludeRecurrences(self):
        raise AssertionError

    @IncludeRecurrences.setter
    def IncludeRecurrences(self, value):
        self.steps.append(value)

    def Restrict(self, query):
        self.steps.append(query)
        iterator = iter(self.rows)
        return Record(GetFirst=lambda: next(iterator, None), GetNext=lambda: next(iterator, None))


class ClassicTests(unittest.TestCase):
    def setUp(self):
        self.folders = {n: Record(Items=Items(), Display=Mock()) for n in (6, 9, 13)}
        self.folder = Mock(side_effect=self.folders.get)
        session = Record(DefaultStore=Record(GetDefaultFolder=self.folder))
        self.active = Mock(return_value=Record(Session=session))
        formats = Record(GetDateFormat=lambda locale, flags, dt: dt.strftime("%d.%m.%Y"),
                         GetTimeFormat=lambda locale, flags, dt: dt.strftime("%H:%M"))
        self.enterContext(patch.dict(sys.modules, {
            "win32api": formats,
            "win32com": Record(),
            "win32com.client": Record(GetActiveObject=self.active),
        }))

    def test_unsupported_sources_never_open_outlook(self):
        self.assertEqual(classic.poll(set(), NOW), {})
        self.assertEqual(classic.poll({"contacts"}, NOW), {})
        self.assertFalse(classic.open_folder("contacts"))
        self.active.assert_not_called()

    def test_no_instance_never_starts_one(self):
        self.active.side_effect = OSError("Outlook is closed")
        self.assertEqual(classic.poll({"calendar", "mail"}, NOW), {})
        self.assertFalse(classic.open_folder("calendar"))
        self.folder.assert_not_called()

    def test_per_source_failure_is_distinct_from_successful_empty(self):
        del self.folders[13]
        self.folders[6].Items = Items(mail(), mail(uid=""))
        self.assertEqual(classic.poll({"mail", "reminders", "calendar"}, NOW), {"calendar": []})
        self.assertFalse(classic.open_folder("reminders"))

    def test_tap_displays_only_the_requested_folder(self):
        self.assertEqual(classic.poll({"mail", "calendar", "reminders"}, NOW),
                         {"mail": [], "calendar": [], "reminders": []})
        for source, folder in (("mail", 6), ("calendar", 9), ("reminders", 13)):
            self.folders[folder].Display.assert_not_called()
            self.assertTrue(classic.open_folder(source))
            self.folders[folder].Display.assert_called_once_with()

    def test_mail_only_returns_recent_unread_ids_once(self):
        items = self.folders[6].Items = Items(
            mail(age=90), mail(), mail("old", 91), mail("future", -1),
            mail("read", UnRead=False), Record(Class=53), Record(Class=54))
        snapshot = classic.poll({"mail"}, NOW)
        self.active.assert_called_once_with("Outlook.Application")
        self.folder.assert_called_once_with(6)
        self.assertEqual(set(snapshot), {"mail"})
        self.assertEqual(len(snapshot["mail"]), 1)
        self.assertRegex(snapshot["mail"][0], "^[0-9a-f]{64}$")
        self.assertEqual(snapshot, classic.poll({"mail"}, NOW))
        self.assertNotIn("mail-id", json.dumps(snapshot))
        self.assertIn("[UnRead] = True", items.steps[0])
        self.assertIn(local(-90).strftime("%d.%m.%Y %H:%M"), items.steps[0])
        self.assertNotRegex(items.steps[0], r"\d+:\d+:\d+")

    def test_calendar_recurs_in_order_and_excludes_unactionable_items(self):
        items = self.folders[9].Items = Items(
            Record(Class=43), appointment(AllDayEvent=True), appointment(BusyStatus=0),
            appointment(ResponseStatus=4), appointment(seconds=-5), appointment(seconds=15 * 86400),
            appointment(), appointment(seconds=86400, ReminderSet=False),
            appointment("local", MeetingStatus=0, ResponseStatus=0, ReminderMinutesBeforeStart=65))
        rows = classic.poll({"calendar"}, NOW)["calendar"]
        self.folder.assert_called_once_with(9)
        self.assertEqual(items.steps[:2], ["[Start]", True])
        self.assertIn("[Start] >=", items.steps[2])
        self.assertEqual([r["kind"] for r in rows], ["meeting"] * 3)
        self.assertEqual([r["time"] for r in rows], [T + 300, T + 86400, T + 300])
        self.assertEqual(rows[0]["title"], "Test 予定")
        self.assertEqual(rows[0]["id"], rows[1]["id"])
        self.assertEqual(rows[0]["alert"], T - 300)
        self.assertNotIn("alert", rows[1])
        self.assertNotIn("alert", rows[2])

    def test_only_actionable_pending_invites_and_explicit_cancellations(self):
        self.folders[9].Items = Items(
            appointment(seconds=86400, ResponseStatus=5), appointment(ResponseStatus=5),
            appointment("silent", ResponseStatus=5, ResponseRequested=False),
            appointment("organizer", ResponseStatus=1, MeetingStatus=1))
        rows = classic.poll({"calendar"}, NOW)["calendar"]
        self.assertCountEqual([r["kind"] for r in rows], ["invitation", "meeting", "meeting"])
        pending = next(r for r in rows if r["kind"] == "invitation")
        self.folders[9].Items = Items(appointment())
        accepted = classic.poll({"calendar"}, NOW)["calendar"][0]
        for status in (5, 7):
            self.folders[9].Items = Items(appointment(MeetingStatus=status, BusyStatus=0))
            cancelled = classic.poll({"calendar"}, NOW)["calendar"][0]
            self.assertEqual(cancelled["kind"], "cancelled")
            for key in ("id", "time"):
                self.assertEqual(pending[key], accepted[key])
                self.assertEqual(cancelled[key], accepted[key])

    def test_tasks_require_an_incomplete_timed_reminder(self):
        items = self.folders[13].Items = Items(
            task(-60), task(-59), task(0), task(900), task(16 * 86400),
            task(ReminderSet=False), task(Complete=True), Record(Class=43))
        rows = classic.poll({"reminders"}, NOW)["reminders"]
        self.folder.assert_called_once_with(13)
        self.assertIn("[ReminderTime]", items.steps[0])
        self.assertIn("[Complete] = False", items.steps[0])
        self.assertEqual([r["time"] for r in rows], [T - 59, T, T + 900])
        self.assertTrue(all(r["kind"] == "reminder" for r in rows))

    def test_hide_sensitive_titles(self):
        self.folders[9].Items = Items(appointment(Sensitivity=1, Subject="secret"))
        self.folders[13].Items = Items(task(Sensitivity=2, Subject="secret"))
        data = classic.poll({"calendar", "reminders"}, NOW)
        self.assertEqual(data["calendar"][0]["title"], "Calendar event")
        self.assertEqual(data["reminders"][0]["title"], "Reminder")
        self.assertNotIn("secret", json.dumps(data))

    def test_endless_recurrences_fail_closed(self):
        matches = Record(GetFirst=appointment, GetNext=Mock(side_effect=appointment))
        self.folders[9].Items.Restrict = lambda _: matches
        with patch.object(classic, "_LIMIT", 4):
            self.assertEqual(classic.poll({"calendar", "mail"}, NOW), {"mail": []})
        self.assertEqual(matches.GetNext.call_count, 4)


@unittest.skipUnless(sys.platform == "win32", "Requires Windows with pywin32")
class WindowsAPITests(unittest.TestCase):
    def test_outlook_bindings_and_real_regional_dates_without_opening_outlook(self):
        from win32com.client import GetActiveObject

        self.assertTrue(callable(GetActiveObject))
        minute = classic._jet_time(T)
        self.assertTrue(minute.strip())
        self.assertEqual(minute, classic._jet_time(T + 1))
        self.assertNotEqual(minute, classic._jet_time(T + 60))
        self.assertNotEqual(minute, classic._jet_time(T + 86400))
