"""Only synthetic Outlook projections and clocks. No platform dependencies."""

import json
import sys
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from agenda import Agenda


AFTERNOON = datetime(2026, 10, 12, 15, 30, tzinfo=timezone.utc)
MORNING = AFTERNOON.replace(hour=9)


def later(seconds, base=AFTERNOON):
    return datetime.fromtimestamp(base.timestamp() + seconds, base.tzinfo)


def item(kind, seconds, uid="private-source", *, base=AFTERNOON, **values):
    return {"kind": kind, "time": base.timestamp() + seconds, "id": uid,
            "title": "Private\n\t日本报价", **values}


class AgendaTests(unittest.TestCase):
    def setUp(self):
        self.plan = Agenda()

    def test_deadlines_take_priority_then_batches_briefing_then_mail(self):
        start = later(-30, MORNING)
        events = [item("meeting", 600, "old", base=MORNING)]
        self.plan.replace({"calendar": events, "mail": []}, start)
        events = [item("cancelled", 600, "old", base=MORNING),
                  item("invitation", 1800, base=MORNING), item("meeting", 120, base=MORNING)]
        task = item("reminder", 0, base=MORNING)
        self.plan.replace({"calendar": events, "reminders": [task], "mail": ["arrival"]}, MORNING)
        for kind in ("reminder", "meeting", "cancelled", "invitation", "briefing", "mail"):
            sign = self.plan.next(MORNING)
            self.assertEqual(sign["kind"], kind)
            self.assertEqual(self.plan.next(MORNING), sign)
            self.plan.delivered(sign, MORNING)
            self.assertTrue(self.plan.still_current(sign, MORNING))
        self.assertIsNone(self.plan.next(MORNING))

    def test_first_morning_with_work_once_even_across_launch(self):
        start = MORNING.replace(hour=4, minute=59, second=59)
        today = [item("meeting", 3600, base=start), item("meeting", 86400, base=start)]
        self.plan.replace({"calendar": today, "reminders": [item("reminder", 60, base=start)]}, start)
        self.assertIsNone(self.plan.next(start))
        at_five = later(1, start)
        sign = self.plan.next(at_five)
        self.assertEqual(sign["heading"], "1 meeting · 1 reminder")
        self.assertEqual(sign["detail"], "05:00 · Private 日本报价")
        self.plan.delivered(sign, at_five)
        again = Agenda(json.loads(json.dumps(self.plan.saved())))
        again.replace({"calendar": today}, at_five)
        self.assertIsNone(again.next(at_five))
        tomorrow = later(86400, at_five)
        again.replace({"calendar": [item("meeting", 1500, base=tomorrow)]}, tomorrow)
        self.assertEqual(again.next(tomorrow)["kind"], "briefing")

    def test_empty_morning_does_not_spend_briefing_or_include_tomorrow(self):
        morning = MORNING.astimezone(timezone(timedelta(hours=2)))
        tomorrow = morning.replace(hour=0, minute=0) + timedelta(days=1)
        rows = [item("meeting", 0, base=tomorrow)]
        self.plan.replace({"calendar": rows}, morning)
        self.assertIsNone(self.plan.next(morning))
        rows.append(item("meeting", -60, base=tomorrow))
        self.plan.replace({"calendar": rows}, morning)
        summary = self.plan.next(morning)
        self.assertEqual(summary["heading"], "1 meeting")
        self.assertTrue(summary["detail"].startswith("23:59 · "))
        self.plan.replace({"calendar": rows[:1]}, morning)
        self.assertFalse(self.plan.still_current(summary, morning))
        noon = morning.replace(hour=12, minute=0)
        self.plan.replace({"calendar": rows}, noon)
        self.assertIsNone(self.plan.next(noon))

    def test_meeting_deadline_move_recurrence_and_expiry(self):
        event = item("meeting", 301)
        self.plan.replace({"calendar": [event]}, AFTERNOON)
        self.assertIsNone(self.plan.next(AFTERNOON))
        first = self.plan.next(later(1))
        self.plan.delivered(first, later(1))
        self.assertIsNone(self.plan.next(later(2)))
        moved = item("meeting", 1200, alert=later(60).timestamp())
        self.plan.replace({"calendar": [moved, moved]}, later(30))
        self.assertFalse(self.plan.still_current(first, later(30)))
        self.assertIsNone(self.plan.next(later(59)))
        sign = self.plan.next(later(60))
        self.assertEqual(sign["heading"], "15:50 · Meeting soon")
        self.plan.delivered(sign, later(61))
        self.plan.replace({"calendar": [moved, item("meeting", 1300)]}, later(1100))
        self.assertEqual(self.plan.next(later(1100))["heading"], "15:51 · Meeting soon")
        self.plan.replace({"calendar": [moved]}, later(1200))
        self.assertIsNone(self.plan.next(later(1200)))
        self.assertFalse(self.plan.still_current(sign, later(1200)))

    def test_pending_sign_is_withdrawn_for_a_changed_title_or_alarm(self):
        event = item("meeting", 120)
        self.plan.replace({"calendar": [event]}, AFTERNOON)
        sign = self.plan.next(AFTERNOON)
        self.plan.replace({"calendar": [{**event, "title": "Moved"}]}, later(1))
        self.assertFalse(self.plan.still_current(sign, later(1)))
        self.plan.delivered(sign, later(1))
        self.assertEqual(self.plan.next(later(1))["detail"], "Moved")
        self.plan.replace({"calendar": [{**event, "alert": later(10).timestamp()}]}, later(2))
        self.assertFalse(self.plan.still_current(sign, later(2)))
        self.assertIsNone(self.plan.next(later(2)))
        self.plan.delivered({**sign, "token": 30, "voice": "meeting"}, later(10))
        self.assertIsNone(self.plan.next(later(11)))

    def test_early_or_late_alarms_fall_back_to_five_minutes(self):
        for alert in (-3301, 301, 302, None):
            alarm = later(alert).timestamp() if alert is not None else None
            self.plan.replace({"calendar": [item("meeting", 301, alert=alarm)]}, AFTERNOON)
            self.assertIsNone(self.plan.next(AFTERNOON))
            self.assertEqual(self.plan.next(later(1))["kind"], "meeting")

    def test_only_previously_armed_reminders_and_grace_after_poll(self):
        rows = [item("reminder", -1), item("reminder", 2)]
        self.plan.replace({"reminders": rows}, AFTERNOON)
        self.assertIsNone(self.plan.next(AFTERNOON))
        self.plan.replace({"reminders": rows}, later(3))
        due = self.plan.next(later(3))
        self.assertTrue(due["heading"].endswith("Due now"))
        self.assertEqual(self.plan.next(later(61)), due)
        self.assertIsNone(self.plan.next(later(62)))
        self.assertFalse(self.plan.still_current(due, later(62)))

    def test_reminder_move_loss_of_access_or_completion(self):
        entry = item("reminder", 5)
        for replacement in ({}, {"reminders": []}, {"reminders": [item("reminder", 360)]}):
            self.plan.replace({"reminders": [entry]}, AFTERNOON)
            due = self.plan.next(later(5))
            self.plan.replace(replacement, later(5))
            self.assertFalse(self.plan.still_current(due, later(5)))
            self.plan.replace({"reminders": [entry]}, later(6))
            self.assertIsNone(self.plan.next(later(6)))

    def test_clock_rollback_invalidates_a_pending_reminder(self):
        rows = [item("reminder", 20)]
        self.plan.replace({"reminders": rows}, AFTERNOON)
        due = self.plan.next(later(21))
        self.plan.replace({"reminders": rows}, later(19))
        self.assertFalse(self.plan.still_current(due, later(19)))
        self.plan.delivered(due, later(19))
        self.assertEqual(self.plan.next(later(20)), due)

    def test_invitations_coalesce_and_change_to_booked_meetings(self):
        invite = item("invitation", 240)
        other = item("invitation", 500, "other")
        self.plan.replace({"calendar": [invite, invite, other]}, AFTERNOON)
        sign = self.plan.next(AFTERNOON)
        self.assertEqual(sign["heading"], "2 invitations")
        self.plan.delivered(sign, AFTERNOON)
        self.plan.replace({"calendar": [item("meeting", 240), other]}, later(30))
        self.assertFalse(self.plan.still_current(sign, later(30)))
        booked = self.plan.next(later(30))
        self.assertEqual(booked["kind"], "meeting")
        self.plan.delivered(booked, later(30))
        self.assertIsNone(self.plan.next(later(31)))

    def test_only_known_explicit_cancellation_of_same_occurrence(self):
        cancelled = item("cancelled", 660)
        self.plan.replace({"calendar": [cancelled]}, AFTERNOON)
        self.assertIsNone(self.plan.next(AFTERNOON))
        self.plan.replace({"calendar": [item("meeting", 660), item("invitation", 800)]}, later(1))
        self.plan.replace({"calendar": []}, later(2))
        self.assertIsNone(self.plan.next(later(2)))
        later_plan = Agenda(self.plan.saved())
        later_plan.replace({"calendar": [item("cancelled", 661), cancelled]}, later(3))
        self.assertTrue(later_plan.next(later(3))["heading"].endswith("Canceled"))
        later_plan.replace({"calendar": [item("cancelled", 800), cancelled]}, later(4))
        sign = later_plan.next(later(4))
        self.assertEqual(sign["heading"], "2 cancellations")
        later_plan.delivered(sign, later(4))
        self.assertIsNone(later_plan.next(later(5)))

    def test_mail_reconnection_and_silent_baselines(self):
        for second, sample in [(0, ["a"]), (30, []), (60, ["a"]), (90, None),
                               (120, ["b"]), (190, ["c"]), (175, ["d"])]:
            self.plan.replace({} if sample is None else {"mail": sample}, later(second))
            self.assertIsNone(self.plan.next(later(second)))
        self.plan.replace({"mail": ["e", "d"]}, later(205))
        sign = self.plan.next(later(205))
        self.assertEqual(sign["kind"], "mail")
        self.plan.replace({}, later(206))
        self.assertFalse(self.plan.still_current(sign, later(206)))

    def test_mail_bursts_cooldown_and_no_replay(self):
        self.plan.replace({"mail": [1]}, AFTERNOON)
        self.plan.replace({"mail": [1, 2, 3]}, later(30))
        first = self.plan.next(later(30))
        self.plan.delivered(first, later(30))
        for second in (60, 90, 119):
            self.plan.replace({"mail": [1, 2, 3, 4]}, later(second))
            self.assertIsNone(self.plan.next(later(second)))
        self.assertIsNone(self.plan.next(later(120)))
        self.plan.replace({"mail": [4, 5]}, later(120))
        self.assertEqual(self.plan.next(later(120))["kind"], "mail")

    def test_mail_expires_and_can_be_superseded_or_read(self):
        self.plan.replace({"mail": []}, AFTERNOON)
        self.plan.replace({"mail": ["a"]}, later(5))
        first = self.plan.next(later(5))
        self.assertIsNone(self.plan.next(later(51)))
        self.plan.replace({"mail": ["b"]}, later(60))
        second = self.plan.next(later(60))
        self.assertFalse(self.plan.still_current(first, later(60)))
        self.plan.replace({"mail": ["b"], "calendar": [item("meeting", 240)]}, later(61))
        self.assertFalse(self.plan.still_current(second, later(61)))
        self.assertEqual(self.plan.next(later(61))["kind"], "meeting")
        self.plan.replace({"mail": []}, later(62))
        self.assertIsNone(self.plan.next(later(62)))

    def test_stale_poll_or_earlier_clock_never_delivers(self):
        self.plan.replace({"calendar": [item("meeting", 240)], "reminders": [item("reminder", 64)]},
                          AFTERNOON)
        for at in (later(-1), later(66)):
            self.assertIsNone(self.plan.next(at))
        self.plan.replace({"reminders": [item("reminder", 64)]}, later(66))
        self.assertIsNone(self.plan.next(later(66)))

    def test_dst_fall_back_two_identical_wall_times_are_distinct(self):
        # Different fixed offsets also work on Windows without an IANA database.
        first = datetime(2026, 11, 1, 1, 29, tzinfo=timezone(timedelta(hours=-4)))
        second = first.replace(tzinfo=timezone(timedelta(hours=-5)))
        for base in (first, second):
            self.plan.replace({"calendar": [item("meeting", 60, base=base)]}, base)
            sign = self.plan.next(base)
            self.assertEqual(sign["heading"], "01:30 · Meeting soon")
            self.plan.delivered(sign, base)

    def test_dst_spring_forward_real_seconds_and_local_start_label(self):
        try:
            eastern = ZoneInfo("America/New_York")
        except ZoneInfoNotFoundError:
            self.skipTest("IANA timezone data unavailable")
        start = datetime(2026, 3, 8, 1, 59, tzinfo=eastern)
        self.plan.replace({"calendar": [item("meeting", 90, base=start)],
                           "reminders": [item("reminder", 60, base=start)]}, start)
        self.assertEqual(self.plan.next(start)["heading"], "03:00 · Meeting soon")
        self.assertEqual(self.plan.next(later(60, start))["heading"], "03:00 · Due now")

    def test_saved_receipts_are_private_and_pruned(self):
        rows = [item("meeting", 60)]
        self.plan.replace({"calendar": rows, "mail": ["private-email-id"]}, AFTERNOON)
        self.plan.delivered(self.plan.next(AFTERNOON), AFTERNOON)
        saved = self.plan.saved()
        for data in saved.values():
            for key, expiry in data.items():
                self.assertRegex(key, r"^[a-f0-9]{64}$")
                self.assertIsInstance(expiry, (float, int))
        restored = Agenda(json.loads(json.dumps(saved)))
        restored.replace({"calendar": rows}, later(20))
        self.assertIsNone(restored.next(later(20)))
        restored.replace({}, later(181))
        self.assertEqual(restored.saved(), {"known": {}, "seen": {}})

    def test_invalid_records_do_not_create_offers_or_leak_into_storage(self):
        plan = Agenda({"known": {"title": 1}, "seen": ["bad"]})
        plan.replace({"calendar": [None, {}, item("unknown", 120), item("reminder", 0),
                                   item("meeting", 1, uid=None), item("invitation", float("nan"))],
                      "mail": [{}], "reminders": [item("meeting", 1)]}, AFTERNOON)
        self.assertIsNone(plan.next(AFTERNOON))
        self.assertEqual(plan.saved(), {"known": {}, "seen": {}})


if __name__ == "__main__":
    unittest.main()
