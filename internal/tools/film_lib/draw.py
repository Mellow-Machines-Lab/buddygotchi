"""The animatic and the stills: the simulator's frames on a drawn desk, with
the terminal the agent's steps would print, the script's captions, its
camera and its cuts. Rough on purpose: it's for judging a video before
it's filmed, and the desk, laptop and finger are drawings."""
from __future__ import annotations

import math
import subprocess
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

from film_lib.script import FPS, Film

BOLD = "/System/Library/Fonts/Supplemental/Arial Rounded Bold.ttf"
MONO = "/System/Library/Fonts/SFNSMono.ttf"
MENLO = "/System/Library/Fonts/Menlo.ttc"

W, H = 1080, 1920
SCREEN = (502, 410)       # the board's screen, as the simulator draws it
TOUCH = (502 / 295, 410 / 253)  # a touch's coordinates to the screen's
HS = 2.8                  # the backdrop is drawn this much larger, so a close shot stays sharp
BOARD_W = 360             # the board's screen in the wide shot
BOARD_C = (740, 1330)     # its centre there
CLOSE = 800 / BOARD_W     # the zoom at which the screen is 800 px wide
LAPTOP = (70, 330, 1010, 940)
ROWS = 11                 # the terminal's lines


def font(size: float, path: str = BOLD) -> ImageFont.FreeTypeFont:
    return ImageFont.truetype(path, round(size))


def ease(t: float) -> float:
    t = min(1.0, max(0.0, t))
    return t * t * (3 - 2 * t)


def desk(w: int, h: int) -> Image.Image:
    """A plain desk at night: a dark wall above, warm wood below."""
    strip = Image.new("RGB", (1, h))
    for y in range(h):
        t = y / h
        if t < 0.58:
            c = (16 + 8 * t, 20 + 9 * t, 28 + 12 * t)
        else:
            u = (t - 0.58) / 0.42
            c = (30 + 62 * u, 26 + 38 * u, 30 + 16 * u)
        strip.putpixel((0, y), tuple(int(v) for v in c))
    return strip.resize((w, h)).filter(ImageFilter.GaussianBlur(2))


def board(frame: Image.Image, width: int) -> tuple[Image.Image, tuple[int, int]]:
    """The frame in a black board with a bezel and a shadow, and where the
    screen's top left corner is in the picture."""
    s = width / 800
    sw, sh = width, round(SCREEN[1] * width / SCREEN[0])
    pad, bez = round(60 * s), max(2, round(16 * s))
    out = Image.new("RGBA", (sw + 2 * (pad + bez), sh + 2 * (pad + bez)), (0, 0, 0, 0))
    shadow = Image.new("RGBA", out.size, (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle((pad, pad + 18 * s, pad + sw + 2 * bez, pad + sh + 2 * bez + 18 * s), 70 * s,
                                             fill=(0, 0, 0, 170))
    out.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(22 * s)))
    ImageDraw.Draw(out).rounded_rectangle((pad, pad, pad + sw + 2 * bez, pad + sh + 2 * bez), 70 * s, fill=(8, 9, 12, 255),
                                          outline=(46, 52, 66, 255), width=max(1, round(3 * s)))
    screen = frame.convert("RGB").resize((sw, sh), Image.LANCZOS)
    mask = Image.new("L", (sw, sh), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, sw, sh), 56 * s, fill=255)
    out.paste(screen, (pad + bez, pad + bez), mask)
    return out, (pad + bez, pad + bez)


def caption(img: Image.Image, text: str, y: float, size: int = 72, sub: str | None = None) -> None:
    """White rounded text with a dark edge, centred, wrapped to the width."""
    d = ImageDraw.Draw(img)
    f = font(size)
    lines, line = [], ""
    for word in text.split():
        trial = (line + " " + word).strip()
        if d.textlength(trial, font=f) > img.width * 0.84 and line:
            lines.append(line)
            line = word
        else:
            line = trial
    lines.append(line)
    for i, ln in enumerate(lines):
        d.text((img.width / 2, y + i * size * 1.15), ln, font=f, fill="white", anchor="ma",
               stroke_width=max(4, size // 11), stroke_fill=(0, 0, 0))
    if sub:
        d.text((img.width / 2, y + len(lines) * size * 1.15 + 6), sub, font=font(size * 0.62), fill=(235, 235, 235),
               anchor="ma", stroke_width=4, stroke_fill=(0, 0, 0))


def pop(img: Image.Image, text: str, y: float, age: float, size: int = 72) -> None:
    """A caption that pops in: it overshoots a little, then settles. `age` in frames."""
    t = min(1.0, age / 7)
    scale = 1 + 0.35 * math.sin(t * math.pi) * (1 - t)
    layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
    caption(layer, text, y, size)
    if abs(scale - 1) > 0.01:
        w, h = img.size
        big = layer.resize((round(w * scale), round(h * scale)), Image.BICUBIC)
        x0, y0 = round(w / 2 * (scale - 1)), round((y + size / 2) * (scale - 1))
        layer = big.crop((x0, y0, x0 + w, y0 + h))
    img.paste(layer, (0, 0), layer)


def chip(img: Image.Image, text: str) -> None:
    """A cut's clock, at the top right."""
    d = ImageDraw.Draw(img)
    f = font(46, MONO)
    tw = d.textlength(text, font=f)
    d.rounded_rectangle((W - tw - 110, 250, W - 60, 330), 14, fill=(242, 184, 75))
    d.text((W - tw - 85, 262), text, font=f, fill=(0, 0, 0))


def backdrop(lines: list[tuple[str, tuple | None]]) -> Image.Image:
    """The desk and the laptop with these terminal lines, drawn large."""
    img = desk(W, H).resize((round(W * HS), round(H * HS)), Image.BICUBIC)
    d = ImageDraw.Draw(img)
    x0, y0, x1, y1 = (v * HS for v in LAPTOP)
    d.rounded_rectangle((x0 - 14 * HS, y0 - 14 * HS, x1 + 14 * HS, y1 + 10 * HS), 22 * HS, fill=(30, 33, 40))
    d.rectangle((x0, y0, x1, y1), fill=(13, 15, 20))
    d.polygon([(x0 - 14 * HS, y1 + 10 * HS), (x1 + 14 * HS, y1 + 10 * HS), (x1 + 60 * HS, y1 + 70 * HS),
               (x0 - 60 * HS, y1 + 70 * HS)], fill=(44, 48, 58))
    d.text((x0 + 28 * HS, y0 + 20 * HS), "claude code  ~/app", font=font(22 * HS, MENLO), fill=(110, 118, 132))
    f = font(31 * HS, MENLO)
    for i, (text, colour) in enumerate(lines[-ROWS:]):
        if text:
            d.text((x0 + 28 * HS, y0 + (74 + i * 46) * HS), text, font=f, fill=colour)
    return img


def finger(shot: Image.Image, tip: tuple[float, float], dt: float, z: float) -> None:
    """A finger from the lower right, on the screen at `tip` for a moment. `dt` in frames from its touch."""
    away = 1 - ease((dt + 14) / 12) if dt < 0 else ease((dt - 3) / 10)
    u = z / CLOSE
    x, y = tip[0] + 190 * away * u, tip[1] + 330 * away * u
    layer = Image.new("RGBA", shot.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    d.rounded_rectangle((x - 46 * u, y - 10 * u, x + 46 * u, y + 2400), 46 * u, fill=(226, 178, 140, 255))
    d.ellipse((x - 30 * u, y, x + 30 * u, y + 46 * u), fill=(240, 205, 175, 255))
    layer = layer.rotate(-16, center=(x, y), resample=Image.BICUBIC)
    shade = Image.new("RGBA", shot.size, (0, 0, 0, 0))
    shade.paste((0, 0, 0, 120), (14, 18), layer.split()[3])
    shot.alpha_composite(shade.filter(ImageFilter.GaussianBlur(14)))
    shot.alpha_composite(layer)


class Camera:
    """Where the camera is at each moment: the script's shots, eased from
    one to the next, a tighter frame after each cut so the cut reads as
    one, a slow creep while it's close, and a punch at each touch."""

    def __init__(self, film: Film) -> None:
        self.shots = [(at, f.get("shot", "close"), float(f.get("seconds", 0))) for at, f in film.film if f["film"] == "camera"]
        self.cuts = [until for _, until, _ in film.cuts]
        self.touches = [at for at, _ in film.touches]

    def closeness(self, t: float) -> float:
        """0 for the wide shot, 1 for the close one."""
        c = 1.0
        for at, shot, seconds in self.shots:
            if at > t:
                break
            to = 0.0 if shot == "wide" else 1.0
            c = to if seconds <= 0 else c + (to - c) * ease((t - at) / seconds)
        return c

    def at(self, t: float) -> tuple[float, tuple[float, float]]:
        """The zoom, and the scene's point at the middle of the screen."""
        c = self.closeness(t)
        tight = sum(1 for cut in self.cuts if cut <= t) % 2 == 1
        since = [at for at, shot, _ in self.shots if at <= t and shot == "close"]
        creep = 0.08 * ease((t - since[-1]) / 12) if since else 0
        z = 1 + (CLOSE * (1 + creep) * (1.2 if tight else 1) - 1) * c
        for touch in self.touches:
            if touch <= t:
                z *= 1 + 0.07 * math.exp(-(t - touch) * 6)
        bx, by = BOARD_C
        aim = (bx + (26 if tight else 0), by - 18)
        return z, (540 + (aim[0] - 540) * c, 960 + (aim[1] - 960) * c)


def animatic(film: Film, frames: Path, out: Path, log=print) -> None:
    times = film.times()
    camera = Camera(film)
    out.parent.mkdir(parents=True, exist_ok=True)
    ff = subprocess.Popen(["ffmpeg", "-loglevel", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}",
                           "-r", str(FPS), "-i", "-", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "20",
                           "-movflags", "+faststart", str(out)], stdin=subprocess.PIPE)
    captions = [(at, f) for at, f in film.film if f["film"] == "caption"]
    drops: dict[int, Image.Image] = {}
    cut_shown = {until: None for _, until, _ in film.cuts}  # the film frame each cut lands on
    for n, t in enumerate(times):
        lines = [(text, colour) for at, text, colour in film.terminal if at <= t]
        if len(lines) not in drops:
            drops = {len(lines): backdrop(lines)}
        z, (cx, cy) = camera.at(t)
        x0, y0 = (cx - W / 2 / z) * HS, (cy - H / 2 / z) * HS
        shot = drops[len(lines)].resize((W, H), Image.BICUBIC, box=(x0, y0, x0 + W / z * HS, y0 + H / z * HS)).convert("RGBA")
        b, (ox, oy) = board(Image.open(frames / f"f{round(t * FPS):05d}.png"), round(BOARD_W * z))
        sx, sy = (BOARD_C[0] - cx) * z + W / 2, (BOARD_C[1] - cy) * z + H / 2
        bx, by = round(sx - BOARD_W * z / 2 - ox), round(sy - BOARD_W * z * SCREEN[1] / SCREEN[0] / 2 - oy)
        ImageDraw.Draw(shot).line((bx + 0.7 * b.width, by + b.height - 70 * z / CLOSE, bx + 0.7 * b.width + 150 * z / CLOSE, H + 20),
                                  fill=(8, 9, 12), width=max(3, round(12 * z / CLOSE)))
        shot.alpha_composite(b, (bx, by))
        s = BOARD_W * z / SCREEN[0]
        for at, touch in film.touches:
            dt = (t - at) * FPS
            if -14 <= dt <= 14 + touch.get("ms", 0) * FPS / 1000:
                # A stroke's finger goes along it.
                along = min(1.0, max(0.0, (t - at) * 1000 / touch["ms"])) if touch.get("ms") and "to_x" in touch else 0
                x = touch["x"] + (touch.get("to_x", touch["x"]) - touch["x"]) * along
                y = touch["y"] + (touch.get("to_y", touch["y"]) - touch["y"]) * along
                finger(shot, (bx + ox + x * TOUCH[0] * s, by + oy + y * TOUCH[1] * s), min(dt, 3) if along < 1 and dt > 0 else dt, z)
        wide = camera.closeness(t) < 0.5
        for at, f in captions:
            if at <= t < at + float(f.get("seconds", 2)):
                top = f.get("where", "low") == "top"
                y = (200 if top else 1040) if wide else (300 if top else 1500)
                pop(shot, f["text"], y, (t - at) * FPS)
        for _, until, text in film.cuts:
            if until <= t:
                cut_shown[until] = cut_shown[until] if cut_shown[until] is not None else n
                if n - cut_shown[until] < 1.1 * FPS and text:
                    chip(shot, text)
        ImageDraw.Draw(shot).text((40, H - 70), "animatic: simulator frames, drawn desk", font=font(28, MONO), fill=(150, 158, 172))
        ff.stdin.write(shot.convert("RGB").tobytes())
    ff.stdin.close()
    ff.wait()
    log(f"boopfilm: {out} ({len(times) / FPS:.1f} s)")


def stills(film: Film, frames: Path, out: Path, log=print) -> None:
    """A 3:4 slide for each of the script's stills: the frame as it stands
    there, on the desk, with the still's words."""
    out.mkdir(parents=True, exist_ok=True)
    w, h = 1080, 1440
    bg = desk(w, h).convert("RGBA")
    marks = [(at, f) for at, f in film.film if f["film"] == "still"]
    for i, (at, f) in enumerate(marks, 1):
        img = bg.copy()
        b, _ = board(Image.open(frames / f"f{round(max(0, at - float(f.get('back', 0))) * FPS):05d}.png"), 820)
        bx, by = (w - b.width) // 2, 300
        ImageDraw.Draw(img).line((bx + b.width - 230, by + b.height - 70, bx + b.width - 80, h + 20), fill=(8, 9, 12), width=12)
        img.alpha_composite(b, (bx, by))
        if f.get("where") == "top":
            caption(img, f["text"], 130, 76, f.get("sub"))
        else:
            caption(img, f["text"], by + b.height + 10, 72, f.get("sub"))
        path = out / f"{film.demo.name}-{i}.png"
        img.convert("RGB").save(path)
        log(f"boopfilm: {path}")
    if not marks:
        log(f"boopfilm: {film.demo.name} has no still steps")
