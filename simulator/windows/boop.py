"""Boop's Windows alert window. Outlook stays outside the firmware and renderer."""
from __future__ import annotations

import ctypes
import json
import mimetypes
import os
import subprocess
import sys
import threading
import time
import uuid
import webbrowser
from datetime import datetime
from pathlib import Path

from agenda import Agenda
from voices import Voices

ROOT = Path(__file__).resolve().parent
WEB = ROOT / "web"
SOURCES = {"mail", "calendar", "reminders"}
LINKS = {"mail": "https://outlook.office.com/mail/", "calendar": "https://outlook.office.com/calendar/",
         "reminders": "https://to-do.office.com/tasks/"}


def session_active():
    """A disconnected Remote Desktop can still have a Default input desktop."""
    try:
        import win32ts as ts
        import pywintypes
    except ImportError:
        return True
    try:
        return ts.WTSQuerySessionInformation(ts.WTS_CURRENT_SERVER_HANDLE,
                                             ts.WTS_CURRENT_SESSION, ts.WTSConnectState) == ts.WTSActive
    except pywintypes.error:
        # Standalone PCs can run without Remote Desktop Services. Still check the desktop.
        return True


def foreground():
    """Only present on the default input desktop of a session that appears active."""
    if not session_active():
        return False
    from ctypes import wintypes as w
    try:
        user = ctypes.WinDLL("user32")
        user.OpenInputDesktop.restype = w.HANDLE
        handle = user.OpenInputDesktop(0, False, 1)  # DESKTOP_READOBJECTS
        if not handle:
            return False
        try:
            name = ctypes.create_unicode_buffer(256)
            needed = w.DWORD()
            return bool(user.GetUserObjectInformationW(w.HANDLE(handle), 2, name, ctypes.sizeof(name),
                                                       ctypes.byref(needed))) and name.value.lower() == "default"
        finally:
            user.CloseDesktop(w.HANDLE(handle))
    except (AttributeError, OSError):
        return False


def local_time():
    from dateutil.tz import tzlocal
    return datetime.now(tzlocal())


def classic_call(operation, *sources):
    # A blocked COM call must not freeze the window or delay a disconnect.
    result = subprocess.run([sys.executable, str(ROOT / "boop.py"), operation, *sorted(sources)],
                            stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                            creationflags=subprocess.CREATE_NO_WINDOW, timeout=12, check=True)
    return json.loads(result.stdout)


def classic_worker(operation, sources):
    import classic
    if not sources or not set(sources) <= SOURCES:
        raise ValueError("Unknown source")
    result = (classic.open_folder(sources[0]) if operation == "--open"
              else classic.poll(set(sources), local_time()))
    print(json.dumps(result, ensure_ascii=True))


def open_target(mode, source):
    if mode == "classic":
        return classic_call("--open", source)
    return webbrowser.open(LINKS[source])


class Delivery:
    """Only a visible sign consumes a receipt. Never expose the source snapshot to JS."""
    def __init__(self, saved, index, options):
        self.plan = Agenda(saved)
        self.voices = Voices(index)
        self.options = options
        self.sign = self.card = self.seen = None
        self.after = 0
        self.token = 0

    def reset(self):
        self.sign = self.card = self.seen = None

    def current(self, now):
        t = now.timestamp()
        if self.after > t + 5:  # A backwards clock adjustment invalidates the short cooldown.
            self.after = 0
        next_sign = self.plan.next(now)
        if self.sign:
            if not self.plan.still_current(self.sign, now) or (self.seen is None and self.sign != next_sign):
                self.reset()
            elif self.seen is not None and t >= self.seen + 9:
                self.reset()
                self.after = t + 2
        if self.sign is None and next_sign and t >= self.after:
            self.sign = next_sign
            self.token += 1
            self.card = {k: next_sign[k] for k in ("kind", "heading", "detail")}
            self.card["token"] = self.token
            o = self.options
            if o["speak"]:
                self.card.update(self.voices.pick(self.sign["kind"], o["title"], o["swearing"], o["explicit"]))
        return self.card

    def receipt(self, token, opened, now):
        if (not self.sign or type(token) is not int or token != self.token
                or not self.plan.still_current(self.sign, now)
                or (self.seen is None and self.sign != self.plan.next(now))):
            return None
        if self.seen is None:
            self.seen = now.timestamp()
            self.plan.delivered(self.sign, now)
        if not opened:
            return None
        kind = self.sign.get("_first", self.sign["kind"])
        self.reset()
        self.after = now.timestamp() + 5
        return {"mail": "mail", "reminder": "reminders"}.get(kind, "calendar")


class Host:
    def __init__(self, folder, index, awake=foreground, clock=local_time, launch=open_target):
        self.folder, self.index = folder, index
        self.awake, self.clock, self.launch = awake, clock, launch
        self.lock = threading.Lock()
        self.stop = threading.Event()
        self.mode = self.delivery = None
        self.counter = 0
        self.status = "Choose your Outlook alerts in Settings."
        self.paused = False

    def _path(self):
        return self.folder / (self.mode + ".json")

    def _save(self):
        # Persist only hashed occurrence keys and expiry times, never account data.
        try:
            path = self._path()
            path.parent.mkdir(exist_ok=True, parents=True)
            tmp = path.with_suffix(".tmp")
            tmp.write_text(json.dumps(self.delivery.plan.saved()), encoding="ascii")
            tmp.replace(path)
        except OSError:
            self.status = "Using this session only. Delivery history unavailable."

    def disconnect(self):
        with self.lock:
            self.stop.set()
            self.mode = self.delivery = None
            self.status = "Disconnected"
            self.paused = False
        return True

    def connect(self, mode, sources, client, options):
        if (mode not in ("classic", "graph") or not isinstance(sources, list) or not sources
                or not all(isinstance(s, str) and s in SOURCES for s in sources)
                or not isinstance(options, dict) or options.get("title") not in ("plain", "sometimes", "always")
                or not all(type(options.get(k)) is bool for k in ("speak", "swearing", "explicit"))):
            return False
        if mode == "graph":
            try:
                client = str(uuid.UUID(str(client)))
            except ValueError:
                return False
        with self.lock:
            self.stop.set()
            self.stop = threading.Event()
            self.mode = mode
            self.paused = False
            try:
                saved = json.loads(self._path().read_bytes())
            except (OSError, ValueError):
                saved = {}
            self.delivery = Delivery(saved, self.index, options)
            self.delivery.token = self.counter
            self.status = "Checking Outlook…" if mode == "classic" else "Sign in with Microsoft in your browser."
            threading.Thread(target=self._watch, args=(self.stop, mode, set(sources), client),
                             daemon=True).start()
        return True

    def _watch(self, stop, mode, sources, client):
        graph = None
        try:
            if mode == "graph":
                from outlook_graph import Graph
                graph = Graph(client, sources)
                if stop.is_set() or not graph.connect():
                    raise PermissionError
            while not stop.is_set():
                start = time.monotonic()
                now = self.clock()
                active = self.awake()
                try:
                    snapshot = {} if not active else (graph.poll(now) if graph else classic_call("--poll", *sources))
                except PermissionError:
                    raise
                except (OSError, subprocess.SubprocessError, ValueError):
                    snapshot = {}
                with self.lock:
                    if stop.is_set():
                        return
                    if not active or not self.awake() or time.monotonic() - start > 28:
                        snapshot = {}
                    data = {s: snapshot[s] for s in sources if s in snapshot}
                    self.delivery.plan.replace(data, now)
                    self._save()
                    missing = sorted(sources - data.keys())
                    if not missing:
                        self.status = "Watching " + ", ".join(sorted(sources)) + " · updated " + now.strftime("%H:%M")
                    elif not data and mode == "classic":
                        self.status = "Open classic Outlook. I’ll check again shortly."
                    else:
                        self.status = "Unavailable · " + ", ".join(missing) + " · retrying"
                stop.wait(max(1, 30 - (time.monotonic() - start)))
        except Exception:
            with self.lock:
                if not stop.is_set():
                    self.delivery = None
                    self.status = "Connection ended. Open Settings to reconnect."

    def tick(self, visible):
        with self.lock:
            card = None
            if self.delivery:
                now = self.clock()
                if visible is not True or not self.awake():
                    self.paused = True
                    self.delivery.reset()
                    self.delivery.plan.replace({}, now)
                else:
                    self.paused = False
                    card = self.delivery.current(now)
                    self.counter = self.delivery.token
            return {"card": card, "status": "Paused" if self.paused else self.status}

    def acknowledge(self, token, opened):
        with self.lock:
            if not self.delivery or self.paused or not self.awake() or type(opened) is not bool:
                return False
            source = self.delivery.receipt(token, opened, self.clock())
            self._save()
            mode = self.mode
        if source:
            try:
                return bool(self.launch(mode, source))
            except (OSError, ValueError, subprocess.SubprocessError):
                return False
        return not opened


def configure_web_types():
    # Windows registry associations can override the built-in types for ES modules and WASM.
    mimetypes.add_type("application/wasm", ".wasm")
    mimetypes.add_type("text/javascript", ".js")


def main():
    if sys.platform != "win32":
        raise SystemExit("Run the Boop Outlook window on Windows.")
    if len(sys.argv) > 1 and sys.argv[1] in ("--poll", "--open"):
        classic_worker(sys.argv[1], sys.argv[2:])
        return
    import webview
    configure_web_types()
    folder = Path(os.environ["LOCALAPPDATA"]) / "Mellow Machines" / "Boop Outlook"
    host = Host(folder, json.loads((WEB / "notifications.json").read_bytes()))
    window = webview.create_window("Boop · Outlook alerts", str(WEB / "index.html"),
                                   width=536, height=610, min_size=(390, 470), on_top=True)
    window.expose(host.connect, host.tick, host.disconnect, host.acknowledge)
    window.events.closed += host.disconnect
    webview.start(gui="edgechromium", http_server=True, private_mode=True)


if __name__ == "__main__":
    main()
