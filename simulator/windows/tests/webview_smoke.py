"""Windows CI only. Exercise the real WebView2 bridge without Outlook or a board build."""

import shutil
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path


WINDOWS = Path(__file__).resolve().parents[1]
ROOT = WINDOWS.parents[1]


def stage(web):
    for name in ("index.html", "outlook.js"):
        shutil.copyfile(WINDOWS / "web" / name, web / name)
    for name in ("crew-agenda.js", "crew.js", "crew-motion.js", "crew-auto.js", "crew-row.js"):
        shutil.copyfile(ROOT / "simulator/web" / name, web / name)
    shutil.copyfile(ROOT / "characters/boop/design/slime-blob/sound/sfx.js", web / "crew-sfx.js")
    (web / "notifications.json").write_text("[]", encoding="utf-8")
    (web / "notifications.bin").write_bytes(b"\x80")
    (web / "boop-simulator.js").write_text("""
        export const CANVAS = [502,410], HEARTBEAT_MS = 1000;
        export class Board extends EventTarget {
          static make() { return new Board(); }
          power() {
            const detail = new ImageData(...CANVAS);
            setInterval(() => this.dispatchEvent(new CustomEvent('frame', {detail})), 40);
          }
          send() {}
        }
    """, encoding="utf-8")


def run(web):
    import webview
    sys.path.insert(0, str(WINDOWS))
    from boop import configure_web_types
    configure_web_types()

    received, passed = threading.Event(), threading.Event()

    def connect(mode, sources, client, options):
        return (mode == "classic" and sources == ["mail"] and client == ""
                and options["swearing"] is False and "explicit" not in options)

    def tick(visible):
        card = dict(token=41, kind="mail", heading="New mail", detail="Open Outlook")
        return dict(status="Watching mail", card=card if visible else None)

    def acknowledge(token, opened):
        if token == 41 and opened is False:
            received.set()
        return True

    window = webview.create_window("Boop smoke test", str(web / "index.html"), width=536, height=610)
    window.expose(connect, tick, acknowledge)

    def exercise():
        try:
            assert window.events.loaded.wait(12), "WebView2 did not load"
            assert window.evaluate_js("!!window.chrome?.webview"), "Expected Edge WebView2"
            deadline = time.monotonic() + 8
            while not window.evaluate_js("document.querySelector('#options').open"):
                if time.monotonic() > deadline:
                    raise TimeoutError("Settings never opened")
                time.sleep(.1)
            assert window.evaluate_js("""
                !document.querySelector('#explicit') && !document.querySelector('#swearing').checked
            """), "Expected a single Cuss switch, initially off"
            window.evaluate_js("""
                document.querySelector('#mute').checked = true;
                document.querySelector('input[value=mail]').click();
                document.querySelector('#connect').click();
            """)
            assert received.wait(8), "Missing visible mail receipt"
            assert window.evaluate_js("""
                !document.hidden && !document.querySelector('#options').open &&
                document.querySelector('#board').getContext('2d').getImageData(250,45,1,1).data[2] > 0
            """), "Mail sign missing on screen"
            passed.set()
        finally:
            window.destroy()

    webview.start(exercise, gui="edgechromium", http_server=True, private_mode=True)
    if not passed.is_set():
        raise RuntimeError("WebView2 smoke test failed")


if __name__ == "__main__":
    if sys.platform != "win32":
        raise SystemExit("Run this smoke test on Windows.")
    if len(sys.argv) == 2:
        run(Path(sys.argv[1]))
    else:
        # Bound even a failure during native startup, before the worker starts.
        with tempfile.TemporaryDirectory() as folder:
            web = Path(folder)
            stage(web)
            subprocess.run([sys.executable, __file__, str(web)], check=True, timeout=45)
        print("PASS. WebView2 rendered the mail sign and returned its receipt.")
