"""No browser, mailbox, token service or optional packages required."""
import sys
import unittest
from datetime import UTC, datetime, timedelta
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import Mock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
try:
    from agenda import Agenda
    from outlook_graph import Graph, _instant, _windows_zones
finally:
    sys.path.pop(0)

NOW = datetime(2027, 3, 3, 8, 45, tzinfo=UTC)
BASE = int(NOW.timestamp())


def timed(seconds):
    return {"dateTime": (NOW + timedelta(seconds=seconds)).strftime("%Y-%m-%dT%H:%M:%S.0000000"),
            "timeZone": "UTC"}


def page(*rows, status=200, headers=None, **extra):
    return SimpleNamespace(status_code=status, headers=headers or {},
                           json=lambda: {"value": list(rows), **extra})


def mail(uid="a", age=5, **extra):
    return {"id": uid, "isRead": False, "receivedDateTime": timed(-age)["dateTime"] + "Z", **extra}


def event(uid="e", seconds=1200, **extra):
    return {"id": uid, "subject": "测试", "sensitivity": "normal", "start": timed(seconds),
            "isAllDay": False, "isCancelled": False, "isOrganizer": False,
            "responseStatus": {"response": "accepted"}, **extra}


def reminder(uid="t", seconds=60, **extra):
    return {"id": uid, "title": "Book", "isReminderOn": True, "status": "notStarted",
            "reminderDateTime": timed(seconds), **extra}


class OutlookGraphTests(unittest.TestCase):
    def setUp(self):
        self.app, self.get = Mock(), Mock()
        self.app.acquire_token_interactive.return_value = {"access_token": "interactive-fixture"}
        self.app.acquire_token_silent.return_value = {"access_token": "silent-fixture"}
        self.app.get_accounts.return_value = [{"home_account_id": "test-account"}]
        self.factory = Mock(return_value=self.app)
        self.enterContext(patch.dict(sys.modules, {
            "msal": SimpleNamespace(PublicClientApplication=self.factory),
            "requests": SimpleNamespace(get=self.get, RequestException=ConnectionError),
        }))

    def client(self, *sources):
        graph = Graph("fixture-client", set(sources))
        self.factory.assert_not_called()
        with self.assertRaises(PermissionError):
            graph.poll(NOW)
        self.assertTrue(graph.connect())
        return graph

    def test_interactive_only_on_connect_and_selected_read_scopes(self):
        client = self.client("mail", "calendar", "reminders")
        self.factory.assert_called_once_with("fixture-client", authority="https://login.microsoftonline.com/common",
                                             timeout=6)
        self.app.acquire_token_interactive.assert_called_once_with(
            scopes=["Mail.ReadBasic", "Calendars.ReadBasic", "Tasks.Read"], prompt="select_account", timeout=120)
        self.app.acquire_token_silent.return_value = None
        with self.assertRaises(PermissionError):
            client.poll(NOW)
        self.app.acquire_token_interactive.assert_called_once()
        self.get.assert_not_called()
        self.app.acquire_token_silent.side_effect = ConnectionError("offline")
        self.assertEqual(client.poll(NOW), {})

    def test_no_automatic_account_selection_after_cancel(self):
        client = self.client("mail")
        self.app.acquire_token_interactive.return_value = {"error": "access_denied"}
        self.assertFalse(client.connect())
        with self.assertRaises(PermissionError):
            client.poll(NOW)
        self.get.assert_not_called()

    def test_only_unread_recent_inbox_and_no_meeting_messages(self):
        client = self.client("mail")
        self.get.return_value = page(mail(), mail(), mail("b", 90), mail("c", 91), mail("d", -1),
                                     mail("e", isRead=True), mail("f", **{"@odata.type": "#microsoft.graph.eventMessageRequest"}))
        result = client.poll(NOW)
        self.assertEqual(set(result), {"mail"})
        self.assertEqual(len(result["mail"]), 2)
        self.assertTrue(all(len(x) == 64 for x in result["mail"]))
        self.app.acquire_token_silent.assert_called_once_with(scopes=["Mail.ReadBasic"],
                                                             account={"home_account_id": "test-account"})
        url, = self.get.call_args.args
        args = self.get.call_args.kwargs
        self.assertEqual(url, "https://graph.microsoft.com/v1.0/me/mailFolders/inbox/messages")
        self.assertEqual(args["params"]["$select"], "id,isRead,receivedDateTime")
        self.assertIn("isRead eq false", args["params"]["$filter"])
        self.assertEqual(args["headers"]["Authorization"], "Bearer silent-fixture")
        self.assertFalse(args["allow_redirects"])
        self.assertLessEqual(args["timeout"], 4)

    def test_calendar_occurrences_pending_responses_and_privacy(self):
        client = self.client("calendar")
        invite = {"responseStatus": {"response": "notResponded"}, "seriesMasterId": "series"}
        self.get.return_value = page(
            event("1", isReminderOn=True, reminderMinutesBeforeStart=15),
            event("2", isAllDay=True), event("3", showAs="free"), event("4", 0), event("5", 14 * 86400),
            event("6", responseStatus={"response": "declined"}),
            event("7", isCancelled=True, showAs="free"),
            event("8", 2400, **invite), event("9", 2200, **invite),
            event("10", responseRequested=False, **invite), event("11", isOrganizer=True, **invite),
            event("12", sensitivity="private", isReminderOn=True, reminderMinutesBeforeStart=180))
        result = client.poll(NOW.astimezone())["calendar"]
        self.assertEqual([e["kind"] for e in result],
                         ["meeting", "cancelled", "meeting", "meeting", "meeting", "invitation"])
        self.assertEqual(result[0]["title"], "测试")
        self.assertEqual(result[0]["alert"], BASE + 300)
        self.assertEqual(result[-1]["time"], BASE + 2200)
        self.assertEqual(result[-2]["title"], "Calendar event")
        self.assertNotIn("alert", result[-2])
        params = self.get.call_args.kwargs["params"]
        self.assertEqual(params["startDateTime"], "2027-03-03T08:45:00Z")
        self.assertEqual(params["endDateTime"], "2027-03-17T08:45:00Z")
        self.assertNotIn("body", params["$select"])

    def test_default_list_timed_reminders_only_and_unsupported_filter(self):
        client = self.client("reminders")
        self.get.side_effect = [
            page({"id": "shared", "wellknownListName": "none"}, {"id": "default=", "wellknownListName": "defaultList"}),
            page(status=400),
            page(reminder("one", -59), reminder("two", -60), reminder("three", status="completed"),
                 reminder("four", isReminderOn=False), reminder("five", 14 * 86400),
                 reminder("six", reminderDateTime={"dateTime": "2027-03-04", "timeZone": "UTC"}),
                 reminder("seven", 101)),
            page()]
        rows = client.poll(NOW)["reminders"]
        self.assertEqual([e["time"] for e in rows], [BASE - 59, BASE + 101])
        self.assertTrue(all(e["kind"] == "reminder" for e in rows))
        self.assertIn("default%3D/tasks", self.get.call_args.args[0])
        self.assertNotIn("$filter", self.get.call_args.kwargs["params"])
        self.assertEqual(client.poll(NOW), {"reminders": []})
        self.assertEqual(self.get.call_count, 4)
        self.assertNotIn("$filter", self.get.call_args.kwargs["params"])

    def test_no_guessing_time_zones(self):
        self.assertEqual(_instant({"dateTime": "2027-03-03T16:45:00+08:00"}), NOW)
        self.assertIsNone(_instant({"dateTime": "2027-03-03T08:45:00"}))
        self.assertIsNone(_instant({"dateTime": "n/a", "timeZone": "UTC"}))
        convert = Mock(return_value=NOW)
        with patch.object(sys, "platform", "win32"), \
             patch("outlook_graph._windows_zones", return_value=convert):
            self.assertEqual(_instant({"dateTime": "2027-03-03T16:45:00", "timeZone": "China Standard Time"}), NOW)
        convert.assert_called_once_with(datetime(2027, 3, 3, 16, 45), "China Standard Time")

    def test_pagination_bounded_and_fail_closed(self):
        client = self.client("mail")
        url = "https://graph.microsoft.com/v1.0/me/mailFolders/inbox/messages?$skiptoken=opaque"
        first = page(mail(), **{"@odata.nextLink": url})
        self.get.side_effect = [first, page(mail("b"))]
        self.assertEqual(len(client.poll(NOW)["mail"]), 2)
        self.assertEqual(self.get.call_args.args[0], url)
        self.assertIsNone(self.get.call_args.kwargs["params"])
        self.get.side_effect = None
        self.get.return_value = page(mail(), **{"@odata.nextLink": "https://graph.microsoft.com.evil.invalid"})
        self.assertEqual(client.poll(NOW), {})
        self.assertEqual(self.get.call_count, 3)
        self.get.return_value = first
        self.assertEqual(client.poll(NOW), {})
        self.assertEqual(self.get.call_count, 11)

    def test_retry_after_is_source_local(self):
        client = self.client("mail", "calendar")
        self.get.side_effect = [page(status=429, headers={"Retry-After": "90"}), page(), page(), page(), page()]
        with patch("outlook_graph.monotonic", return_value=10) as clock:
            self.assertEqual(client.poll(NOW), {"calendar": []})
            clock.return_value = 99
            self.assertEqual(client.poll(NOW), {"calendar": []})
            clock.return_value = 100
            self.assertEqual(client.poll(NOW), {"mail": [], "calendar": []})

    def test_partial_failure_distinct_from_empty_and_reauth(self):
        client = self.client("mail", "calendar")
        self.get.side_effect = [ConnectionError("offline"), page(), page(status=403), page({"id": ""}), page(status=401)]
        self.assertEqual(client.poll(NOW), {"calendar": []})
        self.assertEqual(client.poll(NOW), {})
        with self.assertRaises(PermissionError):
            client.poll(NOW)
        self.app.acquire_token_interactive.assert_called_once()

    def test_windows_conversion_for_a_named_zone_uses_date_fields(self):
        class Kernel:
            def EnumDynamicTimeZoneInformation(self, index, zone):
                if index:
                    return 259
                zone._obj.key = "China Standard Time"
                return 0

            def TzSpecificLocalTimeToSystemTimeEx(self, zone, local, utc):
                if zone._obj.key != "China Standard Time":
                    return 0
                utc._obj[:] = local._obj[:]
                utc._obj[4] -= 8
                return 1

        _windows_zones.cache_clear()
        self.addCleanup(_windows_zones.cache_clear)
        with patch("ctypes.WinDLL", return_value=Kernel(), create=True):
            convert = _windows_zones()
            self.assertIsNone(convert(NOW, "Unknown"))
            self.assertEqual(convert(datetime(2027, 3, 3, 16, 45), "China Standard Time"), NOW)

    def test_bad_mail_read_never_publishes_incomplete_ids(self):
        client = self.client("mail")
        self.get.side_effect = [page(mail(), {"id": "missing"}), page(mail("x", receivedDateTime="invalid"))]
        self.assertEqual(client.poll(NOW), {})
        self.assertEqual(client.poll(NOW), {})

    def test_regain_default_list_after_an_id_change(self):
        client = self.client("reminders")
        self.get.side_effect = [page({"id": "old", "wellknownListName": "defaultList"}), page(status=404),
                                page({"id": "new", "wellknownListName": "defaultList"}), page(reminder())]
        self.assertEqual(client.poll(NOW), {})
        self.assertEqual(len(client.poll(NOW)["reminders"]), 1)
        self.assertTrue(self.get.call_args.args[0].endswith("/new/tasks"))

    def test_deadline_and_backoff_without_hint(self):
        client = self.client("mail")
        self.get.side_effect = [page(status=429), page(status=429), page()]
        with patch("outlook_graph.monotonic", return_value=10) as clock:
            self.assertEqual(client.poll(NOW), {})
            clock.return_value = 39
            self.assertEqual(client.poll(NOW), {})
            clock.return_value = 40
            self.assertEqual(client.poll(NOW), {})
            clock.return_value = 99
            self.assertEqual(client.poll(NOW), {})
            clock.return_value = 100
            self.assertEqual(client.poll(NOW), {"mail": []})
        with patch("outlook_graph.monotonic", side_effect=[110, 110, 130]):
            self.assertEqual(client.poll(NOW), {})
        self.assertEqual(self.get.call_count, 3)

    def test_provider_to_agenda_order_and_disconnect(self):
        client = self.client("mail", "calendar", "reminders")
        self.get.side_effect = [
            page(mail()), page(event("work", seconds=310)),
            page({"id": "list", "wellknownListName": "defaultList"}), page(reminder("coffee", seconds=20)),
            page(mail(), mail("new")), page(event("work", seconds=310)), page(reminder("coffee", seconds=20)),
            page(status=503), page(event("work", seconds=310, isCancelled=True)), page(),
        ]
        plan = Agenda()
        plan.replace(client.poll(NOW), NOW)
        self.assertEqual(plan.next(NOW)["kind"], "briefing")
        plan.delivered(plan.next(NOW), NOW)
        t = NOW + timedelta(seconds=30)
        plan.replace(client.poll(t), t)
        for kind in ("reminder", "meeting", "mail"):
            sign = plan.next(t)
            self.assertEqual(sign["kind"], kind)
            plan.delivered(sign, t)
        t += timedelta(seconds=30)
        plan.replace(client.poll(t), t)
        self.assertEqual(plan.next(t)["kind"], "cancelled")
        self.assertNotIn("测试", str(plan.saved()))
