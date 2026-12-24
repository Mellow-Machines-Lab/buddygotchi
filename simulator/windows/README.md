# Boop Outlook alerts for Windows

A standalone desktop companion for Outlook. It runs the same Boop firmware in WebView2 and uses the Mac trial’s animated signs, chimes and recordings. It has no agent hooks, approval controls, Jev, voice input or hardware link.

## Run the Windows kit

1. Use Windows 10 or 11 x64 with [Python 3.12 and its py launcher](https://www.python.org/downloads/windows/) and the [Evergreen WebView2 runtime](https://developer.microsoft.com/en-us/microsoft-edge/webview2/). Extract the whole kit into a writable folder.
2. Double-click **Start Boop.cmd**. The first run needs internet access to install Python packages in a local .venv. The script does not install Python or Outlook. Keep the companion window open.
3. Select one or more sources and choose **Connect**. The window starts disconnected on each launch. Opening Settings alone requests no access. Closing Settings without saving keeps your previous choices. **Disconnect** stops the feed. The window never sends, edits, accepts or dismisses an Outlook item.

### Classic Outlook

Open classic Outlook and wait for it to sync. Choose **Classic Outlook**. Boop attaches to that running copy and follows selected default folders in its default store. It uses the [Outlook Object Model](https://support.microsoft.com/en-us/outlook/getstarted/feature-comparison-between-new-outlook-and-classic-outlook). Some organizational policies restrict automation. A folder that cannot be read is unavailable. Tap a sign to open the relevant Outlook folder. A morning briefing follows its first timed item.

### New Outlook or Microsoft 365

Choose **Microsoft Graph** for an Outlook.com or Exchange Online account in the Microsoft global cloud. This uses Microsoft services directly and does not require Outlook to be running. It cannot follow a Gmail account just because that account is visible in Outlook.

This experimental kit has no shared application registration. An administrator or developer can [register a public desktop client](https://learn.microsoft.com/en-us/entra/identity-platform/scenario-desktop-app-registration) for the relevant account types. Configure **Mobile and desktop applications** with the redirect URI `http://localhost`. Supply only its Application (client) ID, never a secret. Use the browser opened by [Microsoft’s authentication library](https://learn.microsoft.com/en-us/entra/msal/python/getting-started/acquiring-tokens) to sign in. Tenant policy can require administrator consent. The permissions are delegated and read-only, requested by source.

| Source | Microsoft Graph permission | What is checked |
| --- | --- | --- |
| Mail | Mail.ReadBasic | Recent unread Inbox IDs and timestamps |
| Calendar | Calendars.ReadBasic | Primary calendar, next 14 days, timing, subject and response status |
| Reminders | Tasks.Read | Timed Microsoft To Do reminders on the default tasks list |

The permissions allow broader reads than the fields Boop requests. The app keeps tokens in memory. Signing in again may use the browser’s own Microsoft session. Tapping a Graph sign opens the relevant Microsoft web app in the default browser. Its signed-in account can differ.

## Test with real arrivals

Wait until the status shows the selected sources. Send a message to yourself and leave it unread in the Inbox for at least one poll. The first scan and reconnect are silent. Mail received during interruptions or read or moved before polling can be missed. The poll interval is about 30 seconds. One mail announcement covers a burst for 90 seconds. No sender, subject or message body goes to Boop’s display or voice.

Create a future busy appointment, e.g. ten minutes away with a five-minute reminder. A nearby alert takes precedence over the five-minute default. Invitations and neutral cancellations depend on the calendar returning the corresponding status. A disappearing event alone never triggers a cancellation. Date-only tasks, all-day items, completed tasks and old overdue reminders stay quiet. Set an explicit task reminder a few minutes ahead so it can be seen before it is due. Boop shows a morning briefing once between 05:00 and noon if timed items remain. Meetings and task titles may be visible. Avoid using this on a shared screen.

Each new alert plays one ding before its optional spoken line. Turn off **Speak short alerts** to hear just the ding. **Mute** silences both. If sound is blocked, unmute and tap Boop outside the sign before the next alert. The chime is generated locally and the spoken lines come from the included recordings.

For a royal greeting, select **Sometimes** or **Always**. **Cuss** starts off. With Mail and **Speak short alerts** selected, turning on **Cuss** uses the explicit recording for new mail in place of the usual greeting. All other alerts stay gentle. Choose **Reconnect** to apply changes to an existing connection.

Receipts under `%LOCALAPPDATA%\Mellow Machines\Boop Outlook` contain expiring hashes and timestamps. Close the app and remove this folder to clear them. Alerts pause on a locked desktop. Keep the window visible for reliable timing and audio. Reconnect after changing accounts. Slow, unavailable or oversized collections can skip a scan.

## Build from the repository

From the repository root, stage the character and run the existing browser simulator build per simulator/README.md. With Python 3.11+ run the following commands.

```sh
python3 -m unittest discover -s simulator/windows/tests
python3 simulator/windows/package.py --dist simulator/web/dist --out /tmp/boop-outlook
```

Copy the output directory to Windows. No personal data, user profiles or credentials belong in this kit. The included tests use mock Outlook data. The Windows job also runs `python simulator/windows/tests/webview_smoke.py` with the real WebView2 bridge and a synthetic board. Live Windows, Microsoft sign-in, Outlook, desktop lock and speaker checks are still required before release.
