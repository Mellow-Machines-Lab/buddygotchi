"""Links to the board (USB serial at 460800 baud) and to the native simulator: one JSON
message per line in each direction.

Only one process may hold the port. A serial link takes the board's lock
first (board.py), so concurrent tools, and other sessions' flashes, wait for
each other instead of corrupting each other's messages. A link through a
bridge doesn't: whoever started the bridge holds the board for it.
"""
from __future__ import annotations

import base64
import glob
import json
import os
import socket
import stat
import struct
import subprocess
import sys
import time
import zlib
from typing import Any, Callable

import serial

from boopctl_lib.board import Busy, Hold, simulated

BAUD = 460800  # the CH340 on macOS can't do 921600 (firmware/README.md)
PORT_PATTERNS = ("/dev/cu.usbserial-*", "/dev/cu.wchusbserial*", "/dev/cu.usbmodem*")  # the last: the AMOLED-2.06 board (firmware/README.md)


class DeviceError(Exception):
    pass


def bridge_path() -> str:
    """Where a USB bridge shares the board: `$BOOP_BRIDGE`, else where
    `linkkit-bridge` shares it by default, in this user's own temporary
    folder (linkkit/SPEC.md §8)."""
    tmp = os.environ.get("TMPDIR") or "/tmp"
    return os.environ.get("BOOP_BRIDGE") or os.path.join(tmp, "linkkit-bridge.sock")


def bridge_running(path: str | None = None) -> bool:
    """Whether a bridge answers on `path` (bridge_path() by default)."""
    path = path or bridge_path()
    try:
        if not stat.S_ISSOCK(os.stat(path).st_mode):
            return False
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
            s.settimeout(0.3)
            s.connect(path)
        return True
    except OSError:
        return False


def list_ports() -> list[str]:
    ports: list[str] = []
    for pattern in PORT_PATTERNS:
        ports.extend(sorted(glob.glob(pattern)))
    return ports


def find_port() -> str:
    env = os.environ.get("BOOP_PORT")
    if env:
        return env
    ports = list_ports()
    if not ports:
        others = sorted(glob.glob("/dev/cu.*"))
        raise DeviceError(f"no Boop board found on USB: nothing matches {', '.join(PORT_PATTERNS)}"
                          + (f" (serial ports here: {', '.join(others)})" if others else ""))
    return ports[0]


def port_holder(port: str) -> str:
    try:
        out = subprocess.run(["lsof", "-Fpc", port], text=True, capture_output=True, timeout=2).stdout
    except Exception:
        return ""
    return out.strip().replace("\n", " ")


class Link:
    """One JSON message per line in each direction: the board or the native simulator."""

    timeout = 3.0
    # The CH340 at 460800 baud on macOS now and then drops a run of bytes
    # from the board: a lost reply, a short screenshot. With `retries`, a
    # debug request or screenshot that fails that way is asked for again,
    # up to that many times, and `on_retry` (if set) hears of each failure.
    retries = 0
    # A screenshot only reads the canvas, so asking again is always safe,
    # and it's the one reply big enough to lose bytes routinely: the
    # AMOLED's own USB drops the oldest queued bytes whenever its plugged
    # check flickers mid-shot. So a shot is asked for up to this many more
    # times even when `retries` is 0.
    shot_retries = 2
    # The last screenshot's CRC, for `shot(unless=…)`.
    shot_crc: int | None = None
    on_retry: Callable[[Exception], None] | None = None
    # Hears every message read while waiting for another, such as the
    # board's `hello` and `ev` (a tap, a request `ended`), which come
    # unasked, and each line that arrived torn, as {"t": "torn"}.
    heard: Callable[[dict[str, Any]], None] | None = None

    def __init__(self) -> None:
        self._buf = bytearray()

    def __enter__(self) -> "Link":
        return self

    def __exit__(self, *_: object) -> None:
        pass

    def _write(self, data: bytes) -> None:
        raise NotImplementedError

    def _read(self) -> bytes:
        """Whatever bytes are available now, possibly none."""
        raise NotImplementedError

    def send(self, message: dict[str, Any] | str) -> None:
        line = message if isinstance(message, str) else json.dumps(message, separators=(",", ":"))
        self._write(line.encode() + b"\n")

    def read_line(self, deadline: float) -> bytes | None:
        while time.monotonic() < deadline:
            nl = self._buf.find(b"\n")
            if nl >= 0:
                line = bytes(self._buf[:nl]).rstrip(b"\r")
                del self._buf[: nl + 1]
                return line
            chunk = self._read()
            if chunk:
                self._buf.extend(chunk)
            else:
                time.sleep(0.002)
        return None

    def _parse(self, line: bytes) -> dict[str, Any] | None:
        """A line as a message; None for noise, and a torn one is heard."""
        if not line.startswith(b"{"):
            return None  # boot log or other noise
        try:
            return json.loads(line)
        except ValueError:
            if self.heard:  # a line that lost bytes on the way
                self.heard({"t": "torn", "line": line[:120].decode(errors="replace")})
            return None

    def wait_for(self, match: Callable[[dict[str, Any]], bool], timeout: float | None = None) -> dict[str, Any]:
        deadline = time.monotonic() + (timeout or self.timeout)
        while True:
            line = self.read_line(deadline)
            if line is None:
                raise DeviceError(f"timed out waiting for {self.name}")
            msg = self._parse(line)
            if msg is None:
                continue
            if match(msg):
                return msg
            if self.heard:
                self.heard(msg)

    def listen(self, seconds: float) -> None:
        """Waits this long reading, as a host that stays connected does:
        what comes unasked (an `ended`, a tap) goes to `heard` as it comes.
        A simulator's port forgets what sits unread for long (its
        Port::kStaleMs), so a pause in a long run is this, not a sleep."""
        deadline = time.monotonic() + seconds
        while (line := self.read_line(deadline)) is not None:
            if (msg := self._parse(line)) is not None and self.heard:
                self.heard(msg)

    def _retrying(self, call: Callable[[], Any]) -> Any:
        for attempt in range(self.retries + 1):
            try:
                return call()
            except (DeviceError, ValueError) as exc:
                if attempt == self.retries:
                    raise
                if self.on_retry:
                    self.on_retry(exc)
                self._buf.clear()  # the rest of the broken line

    # The motion sensor's reading of a board stood screen up.
    UPRIGHT = {"t": "dbg.imu", "ax": 0, "ay": 0, "az": 1000}
    _upright = False

    def stand_up(self) -> None:
        """A board left lying on its screen refuses Moments and hides the bar
        (do not disturb). While this link is open it is told it stands screen
        up instead, again after each reset, which forgets it."""
        state = {} if self._upright else self.request({"t": "dbg.state"})
        # The reading too: a board just reset takes a moment to know it.
        if state.get("face_down") or (state.get("imu") or [0, 0, 0])[2] < -500:
            print("boopctl: the board lies face down, so it's told it stands screen up while this runs", file=sys.stderr)
            self._upright = True
            self.request(self.UPRIGHT)

    def request(self, message: dict[str, Any], timeout: float | None = None) -> dict[str, Any]:
        """Send a debug message and return the reply with the same type."""
        if self._upright and message.get("t") == "dbg.imu" and message.get("off"):
            message = self.UPRIGHT
        reply = self._request(message, timeout)
        if self._upright and message.get("t") == "dbg.reset":
            self._request(self.UPRIGHT)
        return reply

    def _request(self, message: dict[str, Any], timeout: float | None = None) -> dict[str, Any]:
        def once() -> dict[str, Any]:
            self.send(message)
            return self.wait_for(lambda m: m.get("t") == message["t"], timeout)

        return self._retrying(once)

    def vitals(self) -> dict[str, int]:
        """Uptime, free heap, its lowest, fps and the last frame's drawing
        and pushing time, from dbg.ping: what perf and the soaks sample."""
        ping = self.request({"t": "dbg.ping"})
        return {k: ping[k] for k in ("up", "heap", "heap_min", "fps", "draw_us", "push_us")}

    def shot(self, unless: int | None = None) -> tuple[list[int] | None, bytes, tuple[int, int]] | None:
        """The canvas: 256 RGB565 palette entries, one index per pixel, and
        the (width, height) from the header, so a PNG has the device's shape.
        None when its CRC is `unless` (a `shot_crc` from before): the same
        picture, its data read past and not decoded."""
        retries = self.retries
        self.retries = max(retries, self.shot_retries)
        try:
            return self._retrying(lambda: self._shot(unless))
        finally:
            self.retries = retries

    def _shot(self, unless: int | None = None) -> tuple[list[int] | None, bytes, tuple[int, int]] | None:
        self.send({"t": "dbg.shot"})
        head = self.wait_for(lambda m: m.get("t") == "dbg.shot", 5)
        line = self.read_line(time.monotonic() + 10)
        if line is None:
            raise DeviceError(f"screenshot data never arrived from {self.name}")
        if unless is not None and head["crc"] == unless:
            return None
        raw = base64.b64decode(line)
        if len(raw) != head["bytes"] or zlib.crc32(raw) != head["crc"]:
            raise DeviceError(f"screenshot from {self.name} is corrupt ({len(raw)} of {head['bytes']} bytes)")
        self.shot_crc = head["crc"]
        size = (int(head["w"]), int(head["h"]))
        area = size[0] * size[1]
        if area != 512 and len(raw) == area * 2:
            return None, raw, size  # native little-endian RGB565 (gel)
        if area != len(raw) - 512:
            raise DeviceError(f"screenshot from {self.name} is {size[0]}×{size[1]} but has {len(raw) - 512} pixels")
        palette = list(struct.unpack("<256H", raw[:512]))
        return palette, raw[512:], size

    name = "the board"


class Sim(Link):
    """The native simulator as a subprocess: the device core on the Mac.
    `program` is its path, or a command that behaves as it does on its
    stdin and stdout (a WebAssembly build of the board, wasm_board.mjs)."""

    name = "the native simulator"

    def __init__(self, program: str | list[str], name: str | None = None) -> None:
        super().__init__()
        self._program = [program] if isinstance(program, str) else program
        self._proc: subprocess.Popen[bytes] | None = None
        if name:
            self.name = name

    def __enter__(self) -> "Sim":
        self._proc = subprocess.Popen(self._program, stdin=subprocess.PIPE, stdout=subprocess.PIPE)
        os.set_blocking(self._proc.stdout.fileno(), False)  # type: ignore[union-attr]
        return self

    def __exit__(self, *_: object) -> None:
        if self._proc:
            self._proc.stdin.close()  # type: ignore[union-attr]
            self._proc.wait(timeout=5)
            self._proc.stdout.close()  # type: ignore[union-attr]

    def _write(self, data: bytes) -> None:
        assert self._proc and self._proc.stdin
        self._proc.stdin.write(data)
        self._proc.stdin.flush()

    def _read(self) -> bytes:
        assert self._proc and self._proc.stdout
        try:
            return os.read(self._proc.stdout.fileno(), 65536)
        except BlockingIOError:
            return b""


class Device(Link):
    """A locked, open serial connection to the board, or, while a bridge
    (`linkkit-bridge`) shares it, a connection to the bridge's socket."""

    def __init__(self, port: str | None = None, bridge: str | None = None) -> None:
        """`bridge` is a bridge's socket to use, such as the one the app's
        link names; without it, `bridge_path()`'s while a bridge answers there."""
        super().__init__()
        self._ser: serial.Serial | None = None
        self._sock: socket.socket | None = None
        self._hold: Hold | None = None
        self._bridged = bool(bridge) or not port and bridge_running()
        if self._bridged:
            self.port = bridge or bridge_path()
            self.name = f"the board through the bridge on {self.port}"
        else:
            self.port = port or find_port()
            self.name = f"the board on {self.port}"

    def __enter__(self) -> "Device":
        if self._bridged:
            self._sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            self._sock.connect(self.port)
            self._sock.setblocking(False)
            return self
        hold = Hold("boopctl " + " ".join(sys.argv[1:]), port=self.port)
        try:
            hold.__enter__()
        except Busy as exc:
            raise DeviceError(str(exc)) from None
        self._hold = hold
        try:
            # Leave DTR and RTS as macOS sets them on open (both asserted).
            # Changing one before the other pulses EN through the board's
            # auto-reset circuit and reboots it.
            ser = serial.Serial()
            ser.port, ser.baudrate, ser.timeout = self.port, BAUD, 0
            # The simulator's port (simulator/README.md) is a pseudo-terminal,
            # which has no rate and refuses the board's: any standard one opens it.
            if simulated(self.port):
                ser.baudrate = 115200
            ser.open()
            self._ser = ser
        except serial.SerialException as exc:
            holder = port_holder(self.port)
            self._hold.__exit__()
            self._hold = None
            raise DeviceError(f"can't open {self.port}: {exc}" + (f" (held by {holder})" if holder else ""))
        self._ser.reset_input_buffer()
        return self

    def __exit__(self, *_: object) -> None:
        if self._upright:
            self._upright = False
            try:
                self.request({"t": "dbg.imu", "off": True})
            except (DeviceError, OSError):
                pass  # unplugged or gone: a restart forgets it too
        if self._sock is not None:
            self._sock.close()
        if self._ser is not None:
            self._ser.close()
        if self._hold is not None:
            self._hold.__exit__()
            self._hold = None

    def _write(self, data: bytes) -> None:
        if self._sock is not None:
            self._sock.setblocking(True)
            self._sock.sendall(data)
            self._sock.setblocking(False)
            return
        assert self._ser is not None
        self._ser.write(data)
        self._ser.flush()

    def _read(self) -> bytes:
        if self._sock is not None:
            try:
                data = self._sock.recv(65536)
            except BlockingIOError:
                return b""
            if not data:
                raise DeviceError("the bridge closed the connection")
            return data
        assert self._ser is not None
        return self._ser.read(65536)
