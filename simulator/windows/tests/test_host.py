"""Synthetic provider-to-window tests. No browser, live profile or desktop required."""
from datetime import datetime, timedelta, timezone
import json
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import threading
import unittest
from unittest.mock import Mock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import boop
from voices import _KIND, _EXPLICIT


INDEX = [dict(id=key, kind=k, explicit=key == _EXPLICIT, offset=i*100, length=100)
         for i, (key, k) in enumerate(_KIND.items())]
OPTIONS = dict(speak=True, title="always", swearing=True)


class HostTests(unittest.TestCase):
    def setUp(self):
        root = TemporaryDirectory()
        self.addCleanup(root.cleanup)
        self.folder = Path(root.name)
        self.now = datetime(2026, 1, 23, 14, tzinfo=timezone.utc)
        self.awake = True
        self.opened = Mock(return_value=True)
        self.host = boop.Host(self.folder, INDEX, lambda: self.awake, lambda: self.now, self.opened)
        self.addCleanup(self.host.disconnect)
        self.host.mode = "classic"
        self.host.delivery = boop.Delivery({}, INDEX, OPTIONS)
        self.plan = self.host.delivery.plan
        self.event = dict(kind="meeting", title="Private 日本語", id="temporary-id",
                          time=self.now.timestamp() + 180)

    def test_disconnected_desktop_veto_and_standalone_fallback(self):
        ts = Mock(WTSActive=0)
        with patch.dict(sys.modules, {"win32ts": ts, "pywintypes": Mock(error=OSError)}):
            ts.WTSQuerySessionInformation.return_value = 4  # WTSDisconnected
            self.assertFalse(boop.foreground())
            ts.WTSQuerySessionInformation.return_value = 0
            self.assertTrue(boop.session_active())
            ts.WTSQuerySessionInformation.side_effect = OSError
            self.assertTrue(boop.session_active())

    def test_web_types(self):
        import mimetypes
        boop.configure_web_types()
        self.assertEqual(mimetypes.guess_type("outlook.js")[0], "text/javascript")
        self.assertEqual(mimetypes.guess_type("boop-sim.wasm")[0], "application/wasm")

    def test_real_receipt_only_opens_matching_target(self):
        self.plan.replace({"calendar": [self.event]}, self.now)
        first = self.host.tick(True)["card"]
        self.assertEqual(set(first), {"kind", "token", "heading", "detail", "voice", "explicit"})
        self.assertFalse(first["explicit"])
        self.assertEqual(first["detail"], self.event["title"])
        self.assertFalse(self.plan.saved()["seen"])
        self.host.acknowledge(first["token"] + 1, True)
        self.host.acknowledge(True, True)
        self.opened.assert_not_called()
        self.host.acknowledge(first["token"], False)
        self.assertTrue(self.plan.saved()["seen"])
        self.assertEqual(first, self.host.tick(True)["card"])
        self.host.acknowledge(first["token"], True)
        self.host.acknowledge(first["token"], True)
        self.opened.assert_called_once_with("classic", "calendar")
        receipt = (self.folder / "classic.json").read_text()
        self.assertNotIn("Private", receipt)
        self.assertNotIn("temporary-id", receipt)
        self.now += timedelta(seconds=12)
        self.assertIsNone(self.host.tick(True)["card"])

    def test_briefing_opens_the_first_item_source_after_clock_change(self):
        self.now -= timedelta(hours=6)
        reminder = dict(kind="reminder", time=self.now.timestamp() + 300, id="r", title="First up")
        for sources in ({"reminders": [reminder]}, {"reminders": [reminder], "calendar": [self.event]}):
            self.host.delivery = boop.Delivery({}, INDEX, OPTIONS)
            self.host.delivery.after = self.now.timestamp() + 6 * 3600
            self.host.delivery.plan.replace(sources, self.now)
            card = self.host.tick(True)["card"]
            self.assertEqual(card["kind"], "briefing")
            self.assertNotIn("_first", card)
            self.host.acknowledge(card["token"], True)
            self.opened.assert_called_once_with("classic", "reminders")
            self.opened.reset_mock()

    def test_urgent_reminder_interrupts_unseen_meeting(self):
        reminder = dict(kind="reminder", time=self.now.timestamp() + 1, id="r", title="Turn oven off")
        self.plan.replace({"reminders":[reminder], "calendar":[self.event]}, self.now)
        token = self.host.tick(True)["card"]["token"]
        self.now += timedelta(seconds=2)
        self.host.acknowledge(token, True)
        self.opened.assert_not_called()
        card = self.host.tick(True)["card"]
        self.assertEqual(card["kind"], "reminder")
        self.assertNotEqual(card["token"], token)
        self.host.acknowledge(card["token"], True)
        self.opened.assert_called_once_with("classic", "reminders")

    def test_receipts_expire_and_disconnected_offers_are_withdrawn(self):
        self.plan.replace({"calendar": [self.event]}, self.now)
        card = self.host.tick(True)["card"]
        self.host.acknowledge(card["token"], False)
        self.now += timedelta(seconds=9)
        self.assertIsNone(self.host.tick(True)["card"])
        self.host.disconnect()
        self.assertFalse(self.host.acknowledge(card["token"], True))
        self.opened.assert_not_called()

    def test_mail_cuss_and_rebaseline_after_lock(self):
        self.plan.replace({"mail": ["old"]}, self.now)
        self.assertIsNone(self.host.tick(True)["card"])
        self.now += timedelta(seconds=30)
        self.plan.replace({"mail":["old","fresh"]},self.now)
        mail = self.host.tick(True)["card"]
        self.assertTrue(mail["explicit"])
        self.assertNotIn("fresh", json.dumps(mail))
        self.awake = False
        self.assertIsNone(self.host.tick(True)["card"])
        self.assertFalse(self.host.acknowledge(mail["token"],True))
        self.awake = True
        self.plan.replace({"mail":["old","fresh","during-lock"]},self.now)
        self.assertIsNone(self.host.tick(True)["card"])
        self.opened.assert_not_called()

    def test_mail_cuss_never_overrides_ding_only_or_relies_on_a_second_option(self):
        for speak in (True, False):
            for cuss in (True, False):
                options = dict(OPTIONS, speak=speak, swearing=cuss, explicit=not cuss)
                delivery = boop.Delivery({}, INDEX, options)
                delivery.plan.replace({"mail": ["old"]}, self.now)
                now = self.now + timedelta(seconds=30)
                delivery.plan.replace({"mail": ["old", "fresh"]}, now)
                card = delivery.current(now)
                self.assertEqual(card["kind"], "mail")
                if speak:
                    self.assertIs(card["explicit"], cuss)
                    self.assertEqual(card["voice"] == _EXPLICIT, cuss)
                else:
                    self.assertNotIn("voice", card)
                    self.assertNotIn("explicit", card)

    def test_no_fake_arrivals_or_missing_permissions(self):
        for mode, sources in [("graph", ["mail"]), ("classic", []), ("classic", ["body"]), ("demo", ["mail"])]:
            self.assertFalse(self.host.connect(mode, sources, "", OPTIONS))
        self.assertFalse(self.host.connect("classic", ["mail"], "", dict(OPTIONS,speak=1)))
        self.assertFalse(self.host.connect("classic", ["mail"], "", dict(OPTIONS, swearing=1)))

    def test_in_flight_disconnect_drops_late_results(self):
        entered, release, done = threading.Event(), threading.Event(), threading.Event()
        def poll(*args):
            entered.set()
            release.wait(2)
            done.set()
            return {"calendar":[self.event]}
        with patch("boop.classic_call",side_effect=poll):
            self.assertTrue(self.host.connect("classic", ["calendar"], "", OPTIONS))
            self.assertTrue(entered.wait(2))
            self.host.disconnect()
            release.set()
            self.assertTrue(done.wait(2))
            self.assertIsNone(self.host.tick(True)["card"])
            self.assertFalse(self.folder.joinpath("classic.json").exists())

    def test_graph_disconnect_prevents_late_signin_from_polling(self):
        entered, release, done = threading.Event(), threading.Event(), threading.Event()
        def consent():
            entered.set()
            release.wait(2)
            done.set()
            return True
        with patch("outlook_graph.Graph") as graph:
            graph.return_value.connect.side_effect = consent
            self.host.connect("graph", ["mail"], "11111111-2222-3333-4444-555555555555", OPTIONS)
            self.assertTrue(entered.wait(2))
            self.host.disconnect()
            release.set()
            self.assertTrue(done.wait(2))
            graph.return_value.poll.assert_not_called()
            self.assertEqual(self.host.tick(True), {"card":None,"status":"Disconnected"})

    def test_opening_mail_has_no_dynamic_url_components(self):
        with patch("boop.webbrowser.open", return_value=True) as op:
            self.assertTrue(boop.open_target("graph","mail"))
            op.assert_called_once_with("https://outlook.office.com/mail/")

    @unittest.skipUnless(sys.platform == "win32", "Windows desktop only")
    def test_windows_host_dependencies(self):
        import msal
        import webview
        self.assertTrue(callable(msal.PublicClientApplication))
        self.assertTrue(callable(webview.create_window))
        self.assertIsNotNone(boop.local_time().utcoffset())
        self.assertIsInstance(boop.foreground(),bool)
