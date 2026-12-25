#include "render/gel/lane.h"
#include "render/gel/card.h"
#include "render/gel/done.h"
#include "render/gel/hands.h"
#include "render/gel/light.h"
#include "render/gel/moves.h"

#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#ifdef ARDUINO_ARCH_ESP32
#include <esp_heap_caps.h>
#endif

#include "fonts_gel.h"
#include "render/font.h"
#include "render/gel/drawer.h"
#include "render/gel/engine.h"
#include "render/gel/invite.h"
#include "render/gel/layers.h"
#include "render/gel/mini.h"
#include "render/gel/painter.h"
#include "render/gel/pastimes.h"
#include "render/gel/profile.h"
#include "render/gel/raster.h"
#include "render/gel/row.h"
#include "render/gel/stream.h"
#include "render/maths.h"
#include "render/palette.h"

namespace render::gel {

namespace {
// Kept pictures laid on again instead of drawn (lanePastes).
uint32_t gPastes = 0;

// The lane at the surface's size: the rows under the desk, the row's and
// the bubble's, drawn by coverage at full strength.
struct Lane {
  Raster r;
  int w, h;
  int y(int canvasRow) const { return h * canvasRow / kHeight; }
};

// How far the caption keeps from the panel's sides and its rounded corners
// (Surface::inset), as their very edge may show dim.
constexpr int kMargin = 18, kCornerGap = 4;
// The inks: needs you's dark amber, and the dark one that keeps the top line
// readable over a picture; and how bright the small Boops of the agents that
// are neither in front nor asking are, of 255.
constexpr uint16_t kAskBack = rgb565(42, 35, 8), kHeadDark = rgb565(8, 10, 12);
constexpr int kMiniDim = 140;

// The middle of the row's one line: the caption's, "no Mac"'s.
int rowMiddle(int height) { return height * ((kStripTop + kHeight) / 2) / kHeight; }

// One glyph's 4-bit coverage, its advance's top left at (x, y): only the part
// of its cell inside the raster's bounds, the surface and above its bottom
// (a kept card draws its corners again through bounds a few pixels wide).
void glyph(Raster& r, const Font& f, int x, int y, int g, uint16_t ink) {
  const int opacity = r.alpha;
  GlyphRow scratch;
  x -= padOf(f, g);
  const int bottom = r.limit ? r.limit : r.s.height * 4 / 5;
  const int x0 = std::max({x, r.bounds.x0, 0}), x1 = std::min({x + cellOf(f, g), r.bounds.x1, r.s.width});
  const int y0 = std::max({y, r.bounds.y0, 0}), y1 = std::min({y + int(f.h), r.bounds.y1, bottom});
  if (x0 >= x1 || y0 >= y1) return;
  r.touch(x0, y0, x1, y1);
  // Each coverage's opacity on the surface, once, then straight into the
  // rows already cut to the raster: as Raster::pixel would, pixel for pixel.
  int shown[16];
  for (int c = 0; c < 16; ++c) shown[c] = r.fade >= 255 ? opacity * c / 15 : opacity * c / 15 * r.fade / 255;
  for (int yy = y0 - y; yy < y1 - y; ++yy) {
    const auto* src = glyphRow(f, g, yy, scratch);
    uint16_t* row = r.s.pixels + (y + yy) * r.s.width + x;
    for (int xx = x0 - x; xx < x1 - x; ++xx) {
      const int b = src[xx / 2], a = shown[xx & 1 ? b & 15 : b >> 4];
      if (a >= 253)
        row[xx] = ink;
      else if (a > 2)
        row[xx] = mix565(row[xx], ink, a);
    }
  }
}

// The work's term: what the front agent is doing, the top line's phrase
// while it works, never a card, which is for what's for you. The newest
// call's doing ("searching TODO", "editing Core +12") in the narration's
// grey; a work act's words while it runs, then its result in sage or clay;
// and as a failure or a timeout lands, its word and what happened, in clay
// or amber. paintFrame works it out for the frame it draws.
struct Term {
  const char* text = nullptr;
  uint16_t ink = 0;
  int slot = -1;  // the lane it's from, -1 for none
};

// This frame's swipe: how far off the watched agent's things are (the top
// line, the card), which paintFrame sets; and the slot whose colour lights
// the desk's monitor.
int gSwitchDx = 0, gWatchSlot = -1;
// What a finger is pressing, which is dimmer (pressItem).
int gPressed = Face::kRowNone;
int pressDim(int what) { return what == gPressed ? kPressedDim : 255; }
// What the last frame showed: whether it drew the top line and the row,
// for the finger (GelFace::rowAt).
bool gHeadShown = false, gRowShown = false;
// What Boop holds up in the lane now (laneWords): the longest sign, and its XP.
char gWords[LowSignLayout::kLineBytes + 16] = "";
// What the last frame showed, and when the watched one last changed; a
// finger's swipe under way (`dragged`, px across) and where it has the row
// (`held`); and where it was as it let go (`sprung`, at letGoAt), until
// it's back or the switch comes.
struct Switching {
  int watch = -1, pips = 0, dir = 1;
  uint32_t slidAt = 0, letGoAt = 0;
  bool slid = false;
  int dragged = 0, held = 0, sprung = 0, from = 0;  // from: where it was as the switch came
} gSwitch;
// The top line as last drawn, its name its own, so it can go once the strip
// names another: how much of it shows (0 to 255), and of the dark edge
// behind it.
struct HeadNow {
  HeadLine line;
  char name[48] = "";
  int shows = 0, dark = 0;
  uint32_t asked = 0;  // what the last frame wanted of it
  bool darkAsked = false;
  void keep(const HeadLine& l) {
    line = l;
    std::snprintf(name, sizeof name, "%s", l.name ? l.name : "");
    line.name = name;
  }
} gHead;
// What the lane last showed under any sign or bubble, and how much of it.
enum class LaneHas : uint8_t { kAgents, kToday, kNoMac, kNote, kFoot, kBars, kOver };
struct LaneNow {
  LaneHas has = LaneHas::kToday;
  char note[96] = "";
  int shows = 255;
  uint32_t asked = 0;
} gLane;
// The low sign as last drawn: where it was, and how far ahead of its own
// clock it is, taking over from the one before in its place.
struct SignNow {
  char text[LowSignLayout::kLineBytes] = "";
  int drop = 0, ahead = 0;
  bool up = false;
} gSign;
// The frame before, which all of these go on from: after a gap, or when the
// same moment is drawn again and asks for something else, they're as asked at
// once.
uint32_t gFrameAt = 0;
constexpr uint32_t kGapMs = 250;
template <typename T>
bool changed(T& kept, T now) {
  const bool other = kept != now;
  kept = now;
  return other;
}
int toward(int now, int to, uint32_t dt, int comesMs, int goesMs) {
  return to > now ? std::min(to, now + int(dt) * 255 / comesMs) : std::max(to, now - int(dt) * 255 / goesMs);
}
Term termFor(const Stream& st, uint32_t now, int watchSlot) {
  static char text[Stream::kWordBytes + 16];
  Term term;
  if (!st.on) return term;
  const Stream::Call& c = st.call;
  if (c.live && callMove(c.style) == CallMove::kHit && c.style != CallStyle::kNo && now - c.at < Stream::kCallMs) {
    const bool timeout = c.style == CallStyle::kTimeout;
    std::snprintf(text, sizeof text, "%s %s", c.text, timeout ? "timed out" : "failed");
    // A timeout is a failure: clay, as amber is only for needs you.
    return {text, rgb565(kClayRgb), c.slot};
  }
  const Stream::ActNow act = st.actNow(now);
  if (act.shows()) {
    static const char* const kNames[] = {"", "tests", "push", "build"};
    // A deploy plays a push's act, by its own name.
    const char* name = std::strcmp(act.text, "deploy") ? kNames[int(act.kind)] : act.text;
    if (act.result == ActResult::kRunning) return {act.text, rgb565(kNarrationRgb)};
    const bool pass = act.result == ActResult::kPass;
    std::snprintf(text, sizeof text, "%s %s", name, pass ? "passed" : "failed");
    return {text, pass ? rgb565(kSageRgb) : rgb565(kClayRgb)};
  }
  // Several agents: the one the screen follows (Strip::watch), else the
  // newest word of any.
  for (int i = 0; i < st.laneCount && watchSlot >= 0; ++i)
    if (st.lanes[i].slot == watchSlot && st.lanes[i].word[0])
      return {st.lanes[i].word, rgb565(kNarrationRgb), watchSlot};
  if (st.newest[0]) term = {st.newest, rgb565(kNarrationRgb), st.newestSlot};
  return term;
}
}  // namespace

const Font& bubbleFont() { return kFontBubble; }
const Font& nameFont() { return kFontName; }

int fitWidth(const Font& f, const char* s, Fit fit) {
  int w = 0;
  if (fit.tail) w += stringWidth(f, tailOf(s, fit.tail));
  if (fit.cut) w += advanceOf(f, kEllipsis);
  for (int left = fit.keep, g; left > 0 && (g = nextGlyph(s)) >= 0; left -= columns(g)) w += advanceOf(f, g);
  return w;
}

Fit fitText(const Font& f, const char* s, int room) {
  if (room < 1) return {};
  if (stringWidth(f, s) <= room) return {glyphCount(s), false};
  room -= advanceOf(f, kEllipsis);
  return room < 0 ? Fit{} : Fit{cutAt(s, columnsIn(f, s, room)), true};
}

Fit fitName(const Font& f, const char* s, int room) {
  if (room < 1) return {};
  const int n = glyphCount(s);
  const size_t bytes = std::strlen(s);
  // The board cuts a name too long for its room with "..", and the Mac a
  // thread's (render::foldText): those columns are the cut's, not the name's.
  const bool folded = n > 2 && bytes > 2 && s[bytes - 1] == '.' && s[bytes - 2] == '.' && s[bytes - 3] != '.';
  if (!folded && stringWidth(f, s) <= room) return {n, false};
  room -= advanceOf(f, kEllipsis);
  if (room < 0) return {};
  const int most = std::min(folded ? n - 2 : n, columnsIn(f, s, room));
  // The columns up to the last word's end within `most`, and up to the last
  // glyph that isn't a space; whether the glyph after them ends a word too.
  int i = 0, word = 0, solid = 0, prev = -1, g = -1;
  for (const char* p = s; (g = nextGlyph(p)) >= 0 && i + columns(g) <= most;) {
    if (g == 0 && prev > 0) word = i;
    i += columns(g);
    if (g > 0) solid = i;
    prev = g;
  }
  const bool ends = solid == i && (g <= 0 || (folded && i == n - 2));
  return {ends || 3 * word < 2 * most ? solid : word, true};
}

const char* tailOf(const char* s, int cols) {
  for (int left = glyphCount(s), g; left > cols && (g = nextGlyph(s)) >= 0;) left -= columns(g);
  return s;
}

Fit fitMiddle(const Font& f, const char* s, int room) {
  const int dots = advanceOf(f, kEllipsis);
  if (stringWidth(f, s) <= room || room < 3 * dots) return fitName(f, s, room);
  // The end whole glyphs, in half the room.
  int tail = glyphCount(s);
  const char* end = s;
  while (*end && stringWidth(f, end) > room / 2) tail -= columns(nextGlyph(end));
  return {cutAt(s, columnsIn(f, s, room - dots - stringWidth(f, end))), true, tail};
}

int text(Raster& r, const Font& f, int x, int y, const char* s, uint16_t ink, int room) {
  return text(r, f, x, y, s, ink, fitText(f, s, room));
}

int text(Raster& r, const Font& f, int x, int y, const char* s, uint16_t ink, Fit fit) {
  const char* end = fit.tail ? tailOf(s, fit.tail) : nullptr;
  for (int left = fit.keep, g; left > 0 && (g = nextGlyph(s)) >= 0;) {
    glyph(r, f, x, y, g, ink);
    left -= columns(g);
    x += advanceOf(f, g);
  }
  if (fit.cut) glyph(r, f, x, y, kEllipsis, ink), x += advanceOf(f, kEllipsis);
  return end ? text(r, f, x, y, end, ink, Fit{fit.tail}) : x;
}

void text16(Raster& r, const Font& f, int x16, int y16, const char* s, uint16_t ink) {
  // On the stack, not the board's scarce internal heap: a word forward, in
  // the largest font (the bubble's), cut at its room.
  constexpr int kMostGlyphs = 24, kMostCells = 421;
  if (!r.s.pixels || r.alpha <= 2) return;
  int glyphs[kMostGlyphs], n = 0, cells = 2 * f.pad;
  for (int g; n < kMostGlyphs && (g = nextGlyph(s)) >= 0;) {
    if (cells + advanceOf(f, g) >= kMostCells) break;
    glyphs[n++] = g;
    cells += advanceOf(f, g);
  }
  x16 -= f.pad * 16;
  const int x0 = x16 >> 4, y0 = y16 >> 4, fx = x16 & 15, fy = y16 & 15;
  const int rows = f.h + (fy ? 1 : 0);
  // What it may draw on: the surface, the raster's bounds, and above its
  // bottom (as Raster::pixel: the lane's top unless a limit is set).
  const int bottom = r.limit ? r.limit : r.s.height * 4 / 5;
  const int top = std::max(0, r.bounds.y0), under = std::min(bottom, r.bounds.y1);
  const int left = std::max(0, r.bounds.x0), right = std::min(r.s.width, r.bounds.x1);
  // Columns u of the string's cells drawn, and the cell before each.
  const int uFrom = std::max(0, left - x0), uTo = std::min(cells + (fx ? 1 : 0), right - x0);
  if (uFrom >= uTo) return;
  // A row of the string's cells (0–15) at index u + 1, a zero before them;
  // whether it has any.
  uint8_t rowA[kMostCells + 2] = {}, rowB[kMostCells + 2] = {};
  uint8_t *here = rowA, *above = rowB;
  bool hereInk = false, aboveInk = false;
  auto decode = [&](int v, uint8_t* out) {
    if (v < 0 || v >= f.h) return false;
    bool any = false;
    GlyphRow scratch;
    uint8_t* o = out + 1;
    for (int i = 0; i < n; ++i) {
      const uint8_t* src = glyphRow(f, glyphs[i], v, scratch);
      const int width = cellOf(f, glyphs[i]), in = f.pad - padOf(f, glyphs[i]);
      // Two letters' cells share the px their ink may hang over.
      for (int xx = 0; xx < width; ++xx) {
        const uint8_t b = xx & 1 ? src[xx >> 1] & 15 : src[xx >> 1] >> 4;
        if (!b) continue;
        any = true;
        o[xx + in] = std::max(o[xx + in], b);
      }
      o += advanceOf(f, glyphs[i]);
    }
    return any;
  };
  // An opacity from a sample's sum (at most 15 × 256), as Raster::text's
  // and Raster::pixel's: the shape's opacity, then the layer's fade.
  const int opacity = r.fade >= 255 ? r.alpha : r.alpha * r.fade / 255;
  const int wx = 16 - fx, wy = 16 - fy;
  int bx0 = 1 << 30, by0 = 1 << 30, bx1 = -1, by1 = -1;
  for (int v = 0; v < rows; ++v) {
    const bool stale = aboveInk;  // the row about to be written over had ink
    std::swap(here, above);
    aboveInk = hereInk;
    if (stale) std::fill(here, here + cells + 2, 0);
    hereInk = decode(v, here);
    const int y = y0 + v;
    if (y < top || y >= under || !(hereInk || (fy && aboveInk))) continue;
    uint16_t* row = r.s.pixels + y * r.s.width + x0;
    int lo = 1 << 30, hi = -1;
    for (int u = uFrom; u < uTo; ++u) {
      // The cells at u and u − 1 (index u + 1 and u), this row and the one
      // above, weighted by how near.
      const int sum = fx ? (wx * here[u + 1] + fx * here[u]) * wy + (wx * above[u + 1] + fx * above[u]) * fy
                         : (wy * here[u + 1] + fy * above[u + 1]) * 16;
      if (!sum) continue;
      uint16_t& out = row[u];
      const int a = opacity * sum / (15 * 256);
      if (a >= 253)
        out = ink;
      else if (a > 2)
        out = mix565(out, ink, a);
      else
        continue;
      lo = std::min(lo, u), hi = u;
    }
    if (hi < 0) continue;
    bx0 = std::min(bx0, x0 + lo), bx1 = std::max(bx1, x0 + hi), by0 = std::min(by0, y), by1 = y;
  }
  if (bx1 >= 0) r.touch(bx0, by0, bx1 + 1, by1 + 1);
}

namespace {

// What a row's layout reads, kept to compare: the surface's size, the pips'
// kinds and names, the front one, how many in all. A name too long to keep
// is never the same.
struct RowInputs {
  static constexpr int kNameBytes = 48;
  int facts[6] = {-1};
  char kinds[Strip::kPips] = {};
  char names[Strip::kPips][kNameBytes] = {};
  bool kept = true;
  RowInputs() = default;
  RowInputs(const Strip& s, const Surface& surface)
      : facts{surface.width, surface.height, surface.corner, s.pipCount, s.watch, s.total} {
    for (int i = 0; i < s.pipCount && i < Strip::kPips; ++i) {
      const char* name = rowName(s, i);
      kinds[i] = s.pipKind[i];
      kept &= std::strlen(name) < kNameBytes;
      std::snprintf(names[i], kNameBytes, "%s", name);
    }
  }
  bool same(const RowInputs& o) const {
    if (!kept || !o.kept || std::memcmp(facts, o.facts, sizeof facts) || std::memcmp(kinds, o.kinds, sizeof kinds))
      return false;
    for (int i = 0; i < Strip::kPips; ++i)
      if (std::strcmp(names[i], o.names[i])) return false;
    return true;
  }
};

}  // namespace

bool todayWords(const Strip& s, char* out, size_t n) {
  if (!s.showsToday()) return false;
  const char* turns = s.todayTurns == 1 ? "turn" : "turns";
  if (s.todayTurns <= 0)
    std::snprintf(out, n, "%d XP today", s.todayXp);
  else if (s.todayXp > 0)
    std::snprintf(out, n, "%d %s today \xC2\xB7 %d XP", s.todayTurns, turns, s.todayXp);
  else
    std::snprintf(out, n, "%d %s today", s.todayTurns, turns);
  return true;
}

// The row's layout for this strip on this surface, worked out again only
// when what it reads changes.
const RowLayout& rowLayout(const Strip& s, const Surface& surface) {
  static RowLayout cached{Strip{}, 0, 0, 0};
  static RowInputs cachedFor;
  const RowInputs now(s, surface);
  if (!now.same(cachedFor)) cached = RowLayout(s, surface.width, surface.height, surface.corner), cachedFor = now;
  return cached;
}

namespace {

// What Boop says, on the sign's pill, at rest while it's said.
LowSign spoken(const char* line) {
  LowSign sign;
  sign.text = line, sign.ms = kLowSignRiseMs;
  return sign;
}

// While Boop listens: bars in the row's place, rising and falling as a voice
// does, the middle ones most; it has the ear, and no word for it.
void paintListening(Surface& s, int shown, uint32_t ms) {
  constexpr int kBars = 9, kPitch = 11, kBar = 5, kLeast = 8, kMost = 40;
  Raster r{s};
  r.limit = s.height, r.alpha = shown;
  const int mid = rowMiddle(s.height);
  for (int i = 0; i < kBars; ++i) {
    const int off = i - kBars / 2, reach = 4096 - off * off * 170;
    const int wave =
        (sinTurn(int(ms % 620) * 4096 / 620 + i * 1500) + sinTurn(int(ms % 1010) * 4096 / 1010 - i * 900) + 8192) / 4;
    const int tall = (kLeast + (kMost - kLeast) * wave / 4096 * reach / 4096) * s.height / 410;
    r.round(s.width / 2 + off * kPitch - kBar / 2, mid - tall / 2, kBar, tall, kBar / 2, rgb565(74, 163, 242));
  }
}

// The caption: the reaction's reason, the app's narration of why, in the
// large font and a light grey with no box, on the lane's row, so it reads
// as a note, not as something said.
void caption(Lane& l, const char* line) {
  const int y = rowMiddle(l.h) - kLarge.h / 2;
  const int room = l.w - 2 * std::max(kMargin, l.r.s.inset(y, y + kLarge.h) + kCornerGap);
  const int tw = std::min(stringWidth(kLarge, line), room);
  text(l.r, kLarge, (l.w - tw) / 2, y, line, rgb565(kNarrationRgb), room);
}

// A plug on its cord, pointing at nothing, 48 × 36 px, its left at x.
void plug(Raster& r, int x, int cy, uint16_t ink) {
  r.round(x, cy - 4, 16, 8, 4, ink);         // cord
  r.round(x + 14, cy - 18, 20, 36, 6, ink);  // body
  r.round(x + 34, cy - 12, 14, 6, 2, ink);   // prongs
  r.round(x + 34, cy + 6, 14, 6, 2, ink);
}

// A small Boop's pose for each of the row's items, which the row's sprites
// show (render/gel/mini.h); their number.
int rowPoses(const RowLayout& l, const Strip& s, MiniPose* poses) {
  for (int i = 0; i < l.count; ++i) poses[i] = miniPose(s.pipKind[l.items[i].pip]);
  return l.count;
}

// What the row shows: the agents other than the front one, or with none,
// today's turns, or with no Mac its plug.
bool rowHasAgents(const Strip& s) { return !s.noApp && s.pipCount >= 1; }

// Whether it has something in it: one agent alone has no row, so a card has
// the lane.
bool rowTaken(const Strip& s) { return rowHasAgents(s) && std::max(s.total, s.pipCount) > 1; }

// One of the row's items, sprite `slot`: a small Boop and its name under it.
// The front one is whole and its name warm white; one that needs you is
// whole too, its name amber, an amber dot at its shoulder; the others are
// dim, their names grey, or green or clay for a turn that finished or failed,
// lighter for one that replied or stopped short, or with the dot, both a dim
// amber, for one you put off.
void paintItem(Lane& l, const RowLayout& layout, int slot, const Strip& s) {
  const RowLayout::Item& it = layout.items[slot];
  const char kind = s.pipKind[it.pip];
  const Font& f = nameFont();
  Raster& r = l.r;
  r.fade = pressDim(it.pip);
  paintMini(r.s, slot, it.miniX, it.miniY, (it.front || it.asks ? 255 : kMiniDim) * r.fade / 255, s.pipSlot[it.pip], 0,
            r.bounds);
  const bool putOff = kind == 'l';
  const uint16_t amber = putOff ? kPutOffInk : rgb565(kAmberRgb);
  if (it.asks || putOff) {
    const int x = it.miniX + layout.miniW - kMiniSide - 2, y = it.miniY + kAskDot / 2 + kAskDotRim;
    r.disk16(x * 16, y * 16, (kAskDot / 2 + kAskDotRim) * 16, rgb565(kGlass));
    r.disk16(x * 16, y * 16, kAskDot * 8, amber);
  }
  if (it.pip == s.wonPip && s.wonXp > 0) {
    // Its turn just finished: what it earned, in the name's place.
    char won[12];
    xpWords(s.wonXp, won, sizeof won);
    text(r, f, it.miniX + (layout.miniW - stringWidth(f, won)) / 2, it.nameY, won, rgb565(kXpRgb));
    return;
  }
  const uint16_t ink = it.asks || putOff ? amber
                       : it.front        ? rgb565(kEyeRgb)
                       : kind == 'd'     ? rgb565(kSageRgb)
                       : kind == 'f'     ? rgb565(kClayRgb)
                       // A reply, or a turn that stopped short: news too.
                       : kind == 'a' || kind == 's' ? rgb565(kNarrationRgb)
                                                    : rgb565(kGreyRgb);
  text(r, f, it.nameX, it.nameY, rowName(s, it.pip), ink, it.name);
}

// The part of item `slot` its small Boop's moves change: the sprite's box
// and the light round its foot, inside the surface. Two parts never meet:
// items stand at least kTightPitch apart.
Box miniBox(const RowLayout& layout, int slot, const Surface& surface) {
  int w = 0, h = 0;
  miniSize(surface, w, h);
  const RowLayout::Item& it = layout.items[slot];
  const int side = std::max(1, h * kMiniLightSide / 44), low = std::max(1, h * kMiniLightLow / 44);
  return {std::max(0, it.miniX - side), std::max(0, it.miniY), std::min(surface.width, it.miniX + w + side),
          std::min(surface.height, it.miniY + h + low)};
}

// What sprite `slot`'s item shows, as a key that's the same exactly when its
// pixels are (never 0).
uint32_t partKey(const RowLayout& layout, int slot, const Strip& s) {
  return ((miniVersion(slot) * 16777619u) ^ uint32_t(uint8_t(drawnKind(s.pipKind[layout.items[slot].pip]))) ^
          uint32_t(layout.items[slot].pip == s.wonPip ? s.wonXp << 8 : 0)) |
         1;
}

// "+N": a pill with the count in it, in needs you's amber when one it stands
// for needs you.
void paintMore(Lane& l, const RowLayout& layout) {
  const Box& b = layout.moreBox;
  Raster& r = l.r;
  r.fade = pressDim(Face::kRowMore);
  r.round(b.x0, b.y0, b.x1 - b.x0, b.y1 - b.y0, (b.y1 - b.y0) / 2, layout.moreAsks ? kAskBack : rgb565(kPillRgb));
  char n[8];
  std::snprintf(n, sizeof n, "+%d", std::min(layout.more, 999));
  const Font& f = nameFont();
  int left, right;
  inkSides(f, n, left, right);
  const int tw = stringWidth(f, n);
  text(r, f, (b.x0 + b.x1 - tw - left + right) / 2, (b.y0 + b.y1) / 2 - f.h / 2, n,
       layout.moreAsks ? rgb565(kAmberRgb) : rgb565(kEyeRgb));
}

// The row: the agents, each a part of the lane that the frame keeps and
// draws again alone as its small Boop moves (Surface::laneParts); with
// none, today's turns; with no Mac, the plug and "no Mac".
void paintRow(Lane& l, const Strip& s) {
  Raster& r = l.r;
  const uint16_t grey = rgb565(kNarrationRgb);
  const int cy = rowMiddleOf(l.h);
  if (s.noApp) {
    // No Mac: the plug, and the words beside it.
    constexpr int kPlug = 48, kGap = 16;
    const char* words = "no Mac";
    const int w = kPlug + kGap + stringWidth(kSign, words), x = (l.w - w) / 2;
    plug(r, x, cy, grey);
    text(r, kSign, x + kPlug + kGap, cy - kSign.h / 2, words, grey);
    return;
  }
  if (!rowHasAgents(s)) {
    char words[48];
    if (!todayWords(s, words, sizeof words)) return;
    const Font& f = nameFont();
    const int tw = stringWidth(f, words);
    text(r, f, (l.w - tw) / 2, cy - f.h / 2, words, rgb565(kGreyRgb));
    return;
  }
  const RowLayout& layout = rowLayout(s, r.s);
  Surface& surface = r.s;
  surface.lanePartCount = 0;
  for (int i = 0; i < layout.count; ++i) {
    paintItem(l, layout, i, s);
    if (i < Surface::kLaneParts)
      surface.laneParts[surface.lanePartCount++] = {miniBox(layout, i, surface), partKey(layout, i, s)};
  }
  if (layout.more) paintMore(l, layout);
}

}  // namespace

namespace {
// A little word a cut never ends on: "running the…" says nothing more
// than "running…".
bool little(const char* word, size_t n) {
  static const char* const kLittle[] = {"the", "a", "an", "of", "to", "on", "in", "for", "and"};
  for (const char* w : kLittle)
    if (std::strlen(w) == n && !std::strncmp(word, w, n)) return true;
  return false;
}
bool article(const char* word, size_t n) {
  return (n == 3 && !std::strncmp(word, "the", 3)) || (n == 1 && *word == 'a') ||
         (n == 2 && !std::strncmp(word, "an", 2));
}
}  // namespace

// The work's term, fitted to `room` px: too long, a file's name loses its
// extension first ("editing Core +12"), then the phrase its articles
// ("running tests"), and only then is it cut, here, ending in "…". A cut at a word never ends on a little word
// ("running the…" is "running…"). A cut at a word that would leave the verb
// alone ("reading…") keeps the start of what it's done to instead
// ("reading CHANGEL…"), but not of a little word. `fitted` holds it when it
// changed.
const char* fitTerm(const char* term, const Font& f, int room, char (&fitted)[Stream::kDoingBytes]) {
  if (stringWidth(f, term) <= room) return term;
  std::snprintf(fitted, sizeof fitted, "%s", term);
  char* dot = std::strchr(fitted, '.');
  if (dot && dot != fitted && dot[-1] != ' ') {
    char* end = dot;
    while (*end && *end != ' ') ++end;
    std::memmove(dot, end, std::strlen(end) + 1);
  }
  // Then its articles: "running the tests" is "running tests".
  if (stringWidth(f, fitted) > room)
    for (char* p = std::strchr(fitted, ' '); p;) {
      const char* word = p + 1;
      size_t n = 0;
      while (word[n] && word[n] != ' ') ++n;
      if (word[n] && article(word, n))
        std::memmove(p, p + 1 + n, std::strlen(p + 1 + n) + 1);
      else
        p = std::strchr(p + 1, ' ');
    }
  const int most = columnsIn(f, fitted, room - advanceOf(f, kEllipsis));
  const char* space = std::strchr(fitted, ' ');
  if (stringWidth(f, fitted) <= room || !space || most < 3) return std::strcmp(fitted, term) ? fitted : term;
  const char* p = fitted;
  int verb = 0;
  while (p < space) verb += columns(nextGlyph(p));
  const size_t verbBytes = size_t(space - fitted);
  const int at = cutAt(fitted, most);
  // The glyphs with room for "…" after them.
  size_t keep = size_t(bytesOf(fitted, most));
  if (at > verb) {
    keep = size_t(bytesOf(fitted, at));
    // At a word's end, the little words before the cut go, back to the verb.
    while (keep > verbBytes && fitted[keep] == ' ') {
      size_t start = keep;
      while (start > 0 && fitted[start - 1] != ' ') --start;
      if (start <= verbBytes || !little(fitted + start, keep - start)) break;
      keep = start - 1;
    }
  } else {
    // The word after the verb, little: the verb alone, never "running t…".
    const char* next = space + 1;
    size_t n = 0;
    while (next[n] && next[n] != ' ') ++n;
    if (little(next, n)) keep = verbBytes;
  }
  while (keep && fitted[keep - 1] == ' ') --keep;
  if (keep + 4 > sizeof fitted) return fitted;
  std::memcpy(fitted + keep, "\xE2\x80\xA6", 4);
  return fitted;
}

namespace {
// The strip, drawn at full strength, blended once at its opacity (0–255):
// its rows hold nothing else, over black, so that is scaling each pixel it
// wrote, in place, with no buffer of its own; a hole (the working mark's
// inside, a mini's eyes) stays one, and where its shapes meet it blends
// once.
void fade(Surface& s, int from, int alpha) {
  if (alpha >= 253) return;
  const bool tracked = s.height <= Surface::kTrackedRows;
  for (int y = from; y < s.height; ++y) {
    uint16_t* row = s.pixels + y * s.width;
    const int x1 = tracked ? s.written[y].last : s.width;
    for (int x = tracked ? s.written[y].first : 0; x < x1; ++x)
      if (row[x]) row[x] = mix565(0, row[x], alpha);
  }
}

// The same in a box alone: a part of the lane drawn again.
void fadeBox(Surface& s, const Box& b, int alpha) {
  if (alpha >= 253) return;
  for (int y = std::max(0, b.y0); y < std::min(s.height, b.y1); ++y) {
    uint16_t* row = s.pixels + y * s.width;
    for (int x = std::max(0, b.x0); x < std::min(s.width, b.x1); ++x)
      if (row[x]) row[x] = mix565(0, row[x], alpha);
  }
}

// The row's strength: the strip's opacity, as it comes and goes, and a low
// sign rising over it (rowAlpha).
int rowStrength(const Strip& s, int rowAlpha) { return ((s.opacity * 255 + 500) / 1000) * rowAlpha / 255; }

// Rows a face draws again every frame, kept as drawn under a key (its
// band's), so the next frame with the same key lays them on again instead:
// the same pixels and the same written spans, without the shapes' and the
// glyphs' work. Either a band alone in its rows, drawn on black, or a box
// on a background of one ink (the top line's capsule's middle). Only the
// runs of pixels that aren't the background are kept and copied, since the
// surface is slow to read and write. With no room for them, each is drawn.
struct KeptRows {
  static constexpr int kRows = 64, kPixels = Raster::kMaxWidth * kRows, kRuns = kPixels / 2 + kRows;
  struct Run {
    uint16_t x, n;
  };
  uint32_t key = 0;
  int width = 0, from = 0, to = 0, x0 = 0, x1 = 0;
  uint16_t back = 0;
  uint16_t* px = nullptr;  // kPixels, then kRuns runs, made the first time
  Run* runs = nullptr;
  uint16_t first[kRows] = {}, last[kRows] = {};  // each row's written span
  uint16_t runsTo[kRows] = {};                   // each row's runs end here
  bool made = false;
  // Lays them on `s` and records their spans, when they're what `key` names
  // there, in rows [from, to) and columns [x0, x1) on `back`; whether it did.
  bool paste(Surface& s, uint32_t key, int from, int to, int x0, int x1, uint16_t back) {
    if (!px || key != this->key || s.width != width || from != this->from || to != this->to || x0 != this->x0 ||
        x1 != this->x1 || back != this->back)
      return false;
    ++gPastes;
    const uint16_t* in = px;
    for (int y = from, run = 0; y < to; ++y) {
      const int i = y - from;
      uint16_t* row = s.pixels + y * s.width;
      if (back) std::fill(row + first[i], row + last[i], back);
      for (; run < runsTo[i]; ++run) std::memcpy(row + runs[run].x, in, size_t(runs[run].n) * 2), in += runs[run].n;
      if (last[i] > first[i]) s.touch(first[i], y, last[i], y + 1);
    }
    return true;
  }
  // Keeps rows [from, to) of `s` as just drawn under `key`: with no `back`,
  // alone in them on black, as far as they were written; else columns
  // [x0, x1), all written, on `back`.
  void keep(const Surface& s, uint32_t key, int from, int to, int x0, int x1, uint16_t back) {
    this->key = 0;
    if (to - from > kRows || s.width > Raster::kMaxWidth || to > Surface::kTrackedRows || from < 0 || x0 < 0 ||
        x1 > s.width)
      return;
    if (!made) {
      made = true;
      const size_t bytes = size_t(kPixels) * 2 + size_t(kRuns) * sizeof(Run);
#ifdef ARDUINO_ARCH_ESP32
      px = static_cast<uint16_t*>(heap_caps_malloc(bytes, MALLOC_CAP_SPIRAM | MALLOC_CAP_8BIT));
#else
      px = static_cast<uint16_t*>(std::malloc(bytes));
#endif
      runs = px ? reinterpret_cast<Run*>(px + kPixels) : nullptr;
    }
    if (!px) return;
    uint16_t* out = px;
    int run = 0;
    for (int y = from; y < to; ++y) {
      const int i = y - from;
      const auto& written = s.written[y];
      first[i] = back ? x0 : written.first, last[i] = back ? x1 : written.last;
      const uint16_t* row = s.pixels + y * s.width;
      for (int x = first[i]; x < last[i];) {
        if (row[x] == back) {
          ++x;
          continue;
        }
        const int start = x;
        while (x < last[i] && row[x] != back) *out++ = row[x++];
        runs[run++] = {uint16_t(start), uint16_t(x - start)};
      }
      runsTo[i] = uint16_t(run);
    }
    this->key = key, width = s.width, this->from = from, this->to = to, this->x0 = x0, this->x1 = x1;
    this->back = back;
  }
};
KeptRows keptHead, keptCapsule;

// The top line: the front agent's lane dot, name and what it does now,
// centred, on its amber capsule when it needs you, or with a dark edge round
// the words over a lifted body; the band of the push its rows are, when nothing else drew
// in them.
// `dark` of that edge shows, 0 to 255.
void paintHead(Surface& surface, const HeadLine& head, int dark, int alpha) {
  const int bottom = surface.height * kHeadBottom / 410;
  const bool alone = !surface.rowsWritten(0, bottom);
  uint32_t key = 2166136261u;
  auto add = [&](const void* data, size_t n) {
    for (size_t i = 0; i < n; ++i) key = (key ^ static_cast<const uint8_t*>(data)[i]) * 16777619u;
  };
  add(head.name, std::strlen(head.name)), add(head.phrase, std::strlen(head.phrase));
  const int facts[] = {
      head.asks,         dark,     alpha,          head.dotX,         head.nameX,       head.phraseX,
      head.textY,        head.dot, head.phraseInk, head.nameFit.keep, head.nameFit.cut, head.phraseFit.keep,
      head.phraseFit.cut};
  add(facts, sizeof facts);
  key |= 1;
  if (alone && keptHead.paste(surface, key, 0, bottom, 0, surface.width, 0)) {
    surface.bands[0] = {key, 0, bottom};
    return;
  }
  Raster r{surface};
  r.limit = surface.height;
  r.alpha = alpha;
  const Box& c = head.capsule;
  // The dark edge goes only where something is under the words: on the black
  // round it nobody sees one, and its four passes took 2 to 3 ms a frame.
  Box under{surface.width, bottom, 0, 0};
  if (dark && !head.asks)
    for (int y = std::max(0, head.textY - 2); y < std::min(bottom, head.textY + int(kLarge.h) + 2); ++y) {
      const auto& row = surface.written[size_t(y)];
      if (row.last <= row.first) continue;
      under.x0 = std::min<int>(under.x0, row.first), under.x1 = std::max<int>(under.x1, row.last);
      under.y0 = std::min(under.y0, y), under.y1 = y + 1;
    }
  auto draw = [&](const Box& within) {
    r.bounds = within;
    const int cy = head.textY + kLarge.h / 2 + 1;
    const bool named = head.name && *head.name;
    if (head.asks) {
      r.round(c.x0, c.y0, c.x1 - c.x0, c.y1 - c.y0, (c.y1 - c.y0) / 2, kAskBack);
    } else if (dark) {
      // A dark edge round the words, so they read over the body.
      r.alpha = alpha * dark / 255, r.bounds = under;
      if (named) r.disk(head.dotX, cy, 8, kHeadDark);
      for (const Point d : {Point{-2, 0}, Point{2, 0}, Point{0, -2}, Point{0, 2}}) {
        if (named) text(r, kLarge, head.nameX + d.x, head.textY + d.y, head.name, kHeadDark, head.nameFit);
        text(r, kLarge, head.phraseX + d.x, head.textY + d.y, head.phrase, kHeadDark, head.phraseFit);
      }
      r.alpha = alpha, r.bounds = within;
    }
    if (named)
      r.disk(head.dotX, cy, 5, head.dot),
          text(r, kLarge, head.nameX, head.textY, head.name, rgb565(kEyeRgb), head.nameFit);
    text(r, kLarge, head.phraseX, head.textY, head.phrase, head.phraseInk, head.phraseFit);
  };
  // Over something else (a body lifted into it), an opaque capsule's
  // middle, between its round ends, is the same whatever is under it: kept
  // and laid on again, the rest drawn round it.
  const int radius = (c.y1 - c.y0) / 2;
  const Box middle{c.x0 + radius, std::max(0, c.y0), c.x1 - radius, std::min(surface.height, c.y1)};
  const bool keepsMiddle = !alone && head.asks && alpha >= 253 && middle.x0 < middle.x1 && middle.y0 < middle.y1;
  if (keepsMiddle && keptCapsule.paste(surface, key, middle.y0, middle.y1, middle.x0, middle.x1, kAskBack)) {
    draw({0, 0, middle.x0, surface.height});
    draw({middle.x1, 0, surface.width, surface.height});
    draw({middle.x0, 0, middle.x1, middle.y0});
    draw({middle.x0, middle.y1, middle.x1, surface.height});
    return;
  }
  draw(Raster::kEverywhere);
  if (keepsMiddle) keptCapsule.keep(surface, key, middle.y0, middle.y1, middle.x0, middle.x1, kAskBack);
  if (!alone) return;
  keptHead.keep(surface, key, 0, bottom, 0, surface.width, 0);
  surface.bands[0] = {key, 0, bottom};
}

}  // namespace

uint32_t laneKey(const char* line, const Strip& s, const char* caption, int rowAlpha) {
  uint32_t h = 2166136261u;
  auto add = [&](const void* data, size_t n) {
    for (size_t i = 0; i < n; ++i) h = (h ^ static_cast<const uint8_t*>(data)[i]) * 16777619u;
  };
  auto str = [&](const char* v) { add(v ? v : "\x01", v ? std::strlen(v) + 1 : 1); };
  str(line);
  str(line ? nullptr : caption);
  if (!line) add(&rowAlpha, sizeof rowAlpha);
  if (!line && !caption) {
    // The row: the agents by what of their kind it draws, their colours and
    // their names, and which one is in front; how many
    // there are; today's; no Mac. The small Boops are its parts.
    add(&s.pipCount, sizeof s.pipCount), add(&s.watch, sizeof s.watch);
    for (int i = 0; i < s.pipCount && i < Strip::kPips; ++i) {
      const char kind = drawnKind(s.pipKind[i]);
      add(&kind, 1), add(&s.pipSlot[i], 1), str(rowName(s, i));
    }
    const int numbers[] = {s.total, s.todayTurns, s.todayXp, s.noApp, s.opacity, s.wonPip, s.wonXp, gPressed};
    add(numbers, sizeof(numbers));
  }
  return h ? h : 1;
}

void paintLane(Surface& surface, const char* line, const Strip& s, const char* note, int rowAlpha) {
  if (!surface.pixels) return;
  Lane l{Raster{surface}, surface.width, surface.height};
  l.r.limit = surface.height;
  const int from = l.y(kLaneTop);
  // One row under the desk: the bubble while Boop speaks, else the
  // caption, else the row, which a low sign rising fades (rowAlpha).
  surface.lanePartCount = 0;
  if (line) {
    paintLowSign(surface, spoken(line));
  } else if (note) {
    caption(l, note);
    fade(surface, from, rowAlpha);
  } else {
    paintRow(l, s);
    fade(surface, from, rowStrength(s, rowAlpha));
  }
  surface.laneKey = laneKey(line, s, note, rowAlpha);
  surface.laneKeyFrom = from;
}

bool paintFrame(Surface& surface, const Engine& e, bool mouthOpen, int dy, const char* line, const SignShow& sign,
                const Strip& strip, const DoneShow& done, const rig::Channels& rig, const rig::Layers* layers,
                uint32_t t, const Stream* stream, uint32_t now, const PastimeShow* pastimes, const Drawer* drawer,
                const char* note, const CardShow* card, const CardShow* going) {
  rig::Anchors at;
  const uint32_t dt = now - gFrameAt;
  const bool gap = !now || dt > kGapMs;  // nothing to go on from
  gFrameAt = now;
  // One pair of hands (render/gel/hands.h): the rig's that it has out, a
  // move's or speaking's at its ear, else the desk's.
  HandsPlan& hands = handsPlan();
  hands = HandsPlan{};
  // Drawn, each part draws its own again, as it would alone.
  struct Ends {
    ~Ends() { handsPlan().at[0] = handsPlan().at[1] = HandsAt::kAny; }
  } ends;
  // The row's small Boops, kept up to date while there are others to show,
  // the row there or not, so they're ready when it comes back; stepping
  // only while they're seen (the list's, or the row's while it shows).
  // Before the body is painted.
  Strip s = strip;
  const RowLayout& layout = rowLayout(s, surface);
  const int won = finishInRow(s, layout, done);
  if (won >= 0 && done.signMs >= 0) s.wonPip = won, s.wonXp = done.xp;
  auto tend = [&](bool seen) {
    // Once for each moment: a second surface drawn at the same `now` shows
    // the same sprites, not the next one due.
    static uint32_t tendedAt = 0, tendedPoses = 0;
    // The list's cells while it's open, which share the sprites, else the
    // row's.
    MiniPose poses[kMinis];
    const int count = drawer && drawer->open >= kDrawerCovers ? drawerPoses(surface, *drawer, poses)
                      : rowHasAgents(s)                       ? rowPoses(layout, s, poses)
                                                              : 0;
    uint32_t key = uint32_t(count) * 2 + (seen ? 1 : 0) + 1;
    for (int i = 0; i < count; ++i) key = key * 31 + uint32_t(poses[i]) + 1;
    if (!now || now != tendedAt || key != tendedPoses) tendMinis(surface, poses, count, now, seen);
    tendedAt = now, tendedPoses = key;
  };
  gHeadShown = gRowShown = false;
  gWords[0] = 0;
  if (drawer && drawer->shows()) {
    // The lane's rows are the sheet's: kept, or erased and drawn again after.
    hands.at[0] = hands.at[1] = HandsAt::kDesk;
    tend(true);
    const DrawerPose pose = drawerPose(surface, *drawer, e.scene.on ? e.scene.move : FinishPose{});
    // What it comes up over goes as it does, the card it holds with it.
    CardShow under;
    if (card && card->on)
      under = *card;
    else if (going)
      under = *going;
    under.shows = under.shows * pose.shows / 255;
    const bool carded = under.on && under.shows > 0;
    if (pose.shows > 0) {
      noteSwitch(s, now), gSwitchDx = 0;
      gWatchSlot = s.pipCount > 1 && s.watch >= 0 && s.watch < s.pipCount ? s.pipSlot[s.watch] : -1;
    }
    noteLight(pose.shows > 0 && e.deskShows ? gWatchSlot : -1, now);
    // Over all of it and still, the sheet is kept (drawerKey).
    const uint32_t key = pose.shows == 0 ? drawerKey(*drawer, s) : 0;
    paint(surface, e, mouthOpen, dy, key, &at, rig, layers, t, nullptr, &pose, stream, now, nullptr,
          carded ? &under : nullptr);
    if (carded && !under.scene) paintCard(surface, under, rowTaken(s));
    Measure measure(profile.lane);
    if (pose.shows > 0 && !s.bare) {
      if (carded && cardHasFoot(under) && !rowTaken(s))
        paintCardFoot(surface, under);
      else
        paintLane(surface, nullptr, s, note, pose.shows);
    }
    paintDrawer(surface, *drawer, s, key);
    if (!key) surface.laneKey = 0, surface.lanePartCount = 0;
    if (pose.shows > 0 && !s.bare && !carded) {
      const int watched = s.watch >= 0 && s.watch < s.pipCount ? s.pipSlot[s.watch] : -1;
      const Term term = stream ? termFor(*stream, now, watched) : Term{};
      HeadFacts facts;
      facts.term = term.text, facts.termInk = term.ink, facts.termSlot = term.slot;
      const HeadLine head = headLine(s, facts, surface.width, surface.height, surface.corner);
      if (head.shows) paintHead(surface, head, 0, pose.shows);
      if (head.shows) gHead.keep(head), gSwitch.slid = false;
    }
    gHead.shows = carded ? 0 : pose.shows, gLane.shows = 255, gSign.up = false;
    return false;
  }
  // A finished turn's name takes the lane from the row; a newer
  // reaction's words take it back, as they take the sign down. A work act
  // is the work's, never a card: the monitor and the top line say it.
  LowSign low = won >= 0 ? LowSign{} : finishSign(done);
  if (low.shows() && low.leftMs >= 0 && (line || note)) low = LowSign{};
  // A reaction's sign goes once its words have ended, their pill going with
  // them; one held up falls as it fades. With a finish it's read first, the
  // name after it; with a celebration's gold, the gold says it.
  if (sign.text && !sign.gold && !line && (!sign.low || !low.shows())) {
    low = LowSign{};
    low.text = sign.text, low.ms = sign.ms, low.leftMs = sign.leftMs, low.xp = sign.xp;
    if (sign.opacity < 1000) low.leftMs = kLowSignFallMs * sign.opacity / 1000;
  }
  // A celebration's gold, a little after the sign it may come with: it
  // takes the lane from all of these, its rim glowing gold.
  const GoldShow gold = goldShow(sign);
  if (gold.sign.shows()) low = gold.sign;
  // An invite's payoff that earns says so, "+3 XP", over all of them.
  const LowSign earned = inviteSign(e.invite);
  if (earned.shows()) low = earned;
  if (low.shows() && (low.leftMs < 0 || low.leftMs > kLowSignFallMs) &&
      (earned.shows() || gold.sign.shows() || low.text == sign.text)) {
    char xp[12] = "";
    if (low.xp > 0) xpWords(low.xp, xp, sizeof(xp));
    std::snprintf(gWords, sizeof(gWords), "%s%s%s", low.text, xp[0] ? " " : "", xp);
  }
  if (s.bare) low = LowSign{}, line = note = nullptr;
  const int watched = s.watch >= 0 && s.watch < s.pipCount ? s.watch : -1;
  const Term term = stream ? termFor(*stream, now, watched >= 0 ? s.pipSlot[watched] : -1) : Term{};
  noteSwitch(s, now);
  gSwitchDx = switchDx(now);
  gWatchSlot = s.pipCount > 1 && watched >= 0 ? s.pipSlot[watched] : -1;
  // A sign that comes while another is up, or still falling, comes from
  // where that one is, not from under the screen again.
  if (low.shows()) {
    if (gap || std::strcmp(gSign.text, low.text)) {
      gSign.ahead = 0;
      if (!gap && dt && gSign.up)
        while (int(low.ms) + gSign.ahead < kLowSignRiseMs) {
          LowSign then = low;
          then.ms += uint32_t(gSign.ahead), then.leftMs = -1;
          if (lowSignDrop(then, surface.height) <= gSign.drop) break;
          gSign.ahead += 8;
        }
      std::snprintf(gSign.text, sizeof gSign.text, "%s", low.text);
    }
    low.ms += uint32_t(gSign.ahead);
    gSign.drop = lowSignDrop(low, surface.height);
  }
  gSign.up = low.shows();
  if (low.shows()) line = note = nullptr;
  // A show's scene has the whole screen, its next step in the lane.
  const bool acts = card && card->on && card->scene && !low.shows();
  // At rest it covers what's under it, so the row's changes change nothing;
  // rising, the row fades out as it comes.
  const bool laneAtRest = low.shows() && lowSignDrop(low, surface.height) == 0;
  const int rowAlpha = low.shows() ? lowSignStripAlpha(low, surface.height) : 255;
  // While Boop listens its bars have the lane, but not from a sign.
  const F ear = e.scenes.visible(Scenes::kListeningProp, e.timeMs());
  const bool listening = ear > F(0), bars = listening && !low.shows() && !line;
  if (bars) note = nullptr;
  // The card is Doing's: it gives way to a sign, and comes back. Its line is
  // in the lane, over its steps, unless the row's there; a show's next step
  // takes the lane from the row.
  const bool held = card && card->on && !low.shows();
  if (held && going && sameCard(*card, *going)) going = nullptr;
  CardShow leaving;
  if (going && s.agent) leaving = *going, leaving.headless = true, going = &leaving;
  // The light under Boop is the desk's: it goes as Boop leaves it.
  noteLight(held && (card->scene || cardPictured(*card)) ? -1 : gWatchSlot, now);
  if (held && !line && !note && card->pic == 's' && card->next[0]) note = card->next;
  if (held && !line && !note && !card->pic && !card->b && card->small[0] && !rowTaken(s)) note = card->small;
  const bool foot = held && !line && !note && cardHasFoot(*card) && !rowTaken(s);
  // What's in the lane under all that goes, and what's next comes, one after
  // the other; a request's row is there at once.
  const bool asks = s.agent || (watched >= 0 && pipAsks(s.pipKind[watched]));
  const LaneHas row = s.noApp ? LaneHas::kNoMac : rowHasAgents(s) ? LaneHas::kAgents : LaneHas::kToday;
  const LaneHas next = line || low.shows() ? LaneHas::kOver
                       : bars              ? LaneHas::kBars
                       : note              ? LaneHas::kNote
                       : foot              ? LaneHas::kFoot
                                           : row;
  const bool sameNote = next != LaneHas::kNote || !std::strcmp(note, gLane.note);
  uint32_t wants = 2166136261u ^ (uint32_t(next) << 1 | asks);
  for (const char* c = next == LaneHas::kNote ? note : ""; *c; ++c) wants = (wants ^ uint8_t(*c)) * 16777619u;
  const bool cutLane = changed(gLane.asked, wants) && !dt;
  // The row fades with the strip's own opacity as the strip comes.
  const bool ramps = next == row && gLane.has != row && s.opacity < 1000;
  bool leaves = false;  // the last note, the row or the steps still go
  if (gap || cutLane || next == LaneHas::kOver || asks || ramps) {
    gLane.shows = 255;
  } else if (gLane.has == next && sameNote) {
    gLane.shows = toward(gLane.shows, 255, dt, kComesMs, kGoesMs);
  } else {
    const bool gone = gLane.has == LaneHas::kOver || gLane.has == LaneHas::kBars ||
                      (gLane.has == LaneHas::kFoot && !(going && cardHasFoot(*going))) ||
                      (gLane.has <= LaneHas::kNoMac && (next <= LaneHas::kNoMac || !s.shows()));
    leaves = !gone && (gLane.shows = toward(gLane.shows, 0, dt, kComesMs, kGoesMs)) > 0;
    if (gone) gLane.shows = toward(0, 255, dt, kComesMs, kGoesMs);
  }
  if (!leaves) {
    // A sign has the row under it, which rises as it falls (rowAlpha).
    gLane.has = low.shows() ? row : next;
    if (note) std::snprintf(gLane.note, sizeof gLane.note, "%s", note);
  }
  const bool bubble = next == LaneHas::kOver, listens = !bubble && gLane.has == LaneHas::kBars,
             steps = !bubble && gLane.has == LaneHas::kFoot;
  if (!bubble) note = gLane.has == LaneHas::kNote ? gLane.note : nullptr;
  const int laneAlpha = rowAlpha * gLane.shows / 255;
  const CardShow* stepsOf = steps ? (foot ? card : going) : nullptr;
  const bool rowUp = !line && !note && !steps && !listens && !laneAtRest && laneAlpha > 0;
  tend(rowUp);
  // A lane that shows what this surface's already shows is kept, not
  // erased and drawn again (Surface::clear): the glow over it too.
  const int glow = s.bare ? 0 : gold.glow;
  uint32_t key = laneAtRest ? 1 : laneKey(line, s, note, laneAlpha);
  if (low.shows()) key = ((key ^ lowSignKey(low)) * 16777619u) | 1;
  if (steps) key = ((cardFootKey(*stepsOf) ^ uint32_t(gLane.shows)) * 16777619u) | 1;
  if (listens) key = (uint32_t(F(e.timeMs()).integer()) * 16777619u) | 1;
  if (glow) key = ((key ^ uint32_t(glow << 8 | 0x80)) * 16777619u) | 1;
  for (int side = 0; side < 2; ++side) {
    HandsAt& who = hands.at[side];
    const bool ear = e.ear && (e.ear > 0) == (side > 0);
    if (rig[rig::hand(side, rig::HandPart::kSize)] > 0)
      who = ear ? HandsAt::kEar : HandsAt::kMove;
    else
      who = HandsAt::kDesk;
  }
  paint(surface, e, mouthOpen, dy, key, &at, rig, layers, t, pastimes, nullptr, stream, now, held ? card : nullptr,
        going);
  if (pastimes) {
    Measure measure(profile.props);
    paintPastimes(surface, *pastimes, at);
  }
  if (stream && !acts && !(held && cardPictured(*card))) {
    Measure measure(profile.stream);
    paintStreamFront(surface, *stream, at, now);
  }
  // An invite's glow, behind the palm; a move's hands and a hit's ring;
  // then the invite's word and its payoff over them.
  int glowRadius = 0;
  const Point spot = inviteSpot(e.invite, at, hands.moved, glowRadius);
  paintInviteGlow(surface, e.invite, at, spot, glowRadius);
  {
    Measure measure(profile.hands);
    Raster r{surface};
    for (int side = 0; side < 2; ++side)
      if (hands.at[side] == HandsAt::kMove || hands.at[side] == HandsAt::kEar) paintHand(r, hands.moved[side]);
    paintHits(surface, currentMove(e), hands.moved);
  }
  paintInvite(surface, e.invite, at, spot, glowRadius);
  const int cardDx = s.pipCount > 1 ? gSwitchDx : 0;
  if (going && !going->scene) {
    paintCard(surface, *going, rowUp && rowTaken(s), cardDx);
  }
  if (held && !acts) paintCard(surface, *card, rowUp && rowTaken(s), cardDx);
  Measure measure(profile.lane);
  const bool lane = surface.laneKey != key;
  if (lane) {
    if (laneAtRest) {
      surface.laneKeyFrom = surface.height * kLaneTop / kHeight;
    } else if (listens) {
      surface.lanePartCount = 0, surface.laneKeyFrom = surface.height * kLaneTop / kHeight;
      paintListening(surface, (ear * 255).integer(), uint32_t(F(e.timeMs()).integer()));
    } else if (steps) {
      surface.lanePartCount = 0, surface.laneKeyFrom = surface.height * kLaneTop / kHeight;
      CardShow of = *stepsOf;
      of.shows = of.shows * gLane.shows / 255;
      paintCardFoot(surface, of);
    } else {
      paintLane(surface, line, s, note, laneAlpha);
    }
    paintLowSign(surface, low);
    surface.laneKey = key;
  } else if (rowUp && rowHasAgents(s)) {
    // A kept row: only the items whose small Boop moved, each in its
    // part, its sprite's box (the lane's key holds their kinds, names and
    // places, so nothing else in them changed), the item drawn again
    // clipped to it.
    Lane l{Raster{surface}, surface.width, surface.height};
    l.r.limit = surface.height;
    const int strength = rowStrength(s, laneAlpha);
    for (int i = 0; i < surface.lanePartCount && i < layout.count; ++i) {
      Surface::LanePart& part = surface.laneParts[i];
      const uint32_t now_key = partKey(layout, i, s);
      if (part.key == now_key) continue;
      const Box& b = part.box;
      l.r.bounds = b;
      for (int y = b.y0; y < b.y1 && b.x0 < b.x1; ++y)
        std::fill(surface.pixels + y * surface.width + b.x0, surface.pixels + y * surface.width + b.x1, uint16_t(0));
      paintItem(l, layout, i, s);
      l.r.bounds = Raster::kEverywhere;
      fadeBox(surface, b, strength);
      part.key = now_key;
    }
  }
  // A kept lane keeps its glow.
  const int glowTo = lane ? surface.height : surface.laneKeyFrom;
  if (glow) paintGlow(surface, glow, rgb565(kGoldRgb), 0, glowTo);
  if (rowUp && rowHasAgents(s)) gRowShown = true;
  // Over all of it: the top line, but while Boop listens, with nobody to
  // name, while the front agent's finish plays (its words, then its sign,
  // carry it: the mark, the name, the XP; the top line
  // says "done" or "failed" once the sign has gone), while another agent's
  // plays whole, so its cheer is never under the front agent's name, or
  // while a finish's trophy has the top of the screen.
  HeadFacts facts;
  facts.term = term.text, facts.termInk = term.ink, facts.termSlot = term.slot;
  // A finish words the top line only when it is the front agent's.
  facts.finish = finishIsFront(s, done), facts.outcome = done.outcome;
  facts.unknownAsk = s.agent && e.scenes.route.attentionKind() == AttnKind::kNone;
  const HeadLine head =
      headLine(s, facts, surface.width, surface.height, surface.corner, s.pipCount > 1 ? gSwitchDx : 0);
  const bool finishing = facts.finish || (done.shows() && done.whole);
  const bool named = head.shows && !s.bare && !held && !listening && !finishing && !trophyShows(e.scenes.finishShow());
  // One that has the screen no more goes, and it comes back once a card has;
  // on a switch the one before goes first. A request's is there at once.
  const uint32_t agent = s.watch >= 0 && s.watch < s.pipCount ? s.pipId[s.watch] : 0;
  const bool cut = (changed(gHead.asked, agent << 2 | uint32_t(named) << 1 | uint32_t(head.asks)) && !dt) || gap;
  const bool before = named && !cut && gHead.shows > 0 && switchLeaves(now);
  if (named && !before) {
    if (gHead.shows <= 0 || gHead.line.asks != head.asks) gHead.dark = -1;
    gHead.keep(head);
  }
  // As the strip comes it fades with the strip's own opacity.
  if (cut || (named && (head.asks || (!gHead.shows && !going && s.opacity < 1000))))
    gHead.shows = named ? 255 : 0;
  else if (before)
    gHead.shows = std::min(gHead.shows, toward(gHead.shows, 0, dt, kComesMs, int(kSwitchOutMs)));
  else
    gHead.shows = toward(gHead.shows, named && !going ? 255 : 0, dt, kComesMs, kGoesMs);
  if (gHead.shows > 0) {
    HeadLine shown = gHead.line;
    if (before) {
      const int by = gSwitchDx - gSwitch.from;
      shown.dotX += by, shown.nameX += by, shown.phraseX += by, shown.capsule.x0 += by, shown.capsule.x1 += by;
    }
    // Over the body lifted into it, the words get a dark edge, which comes and goes in
    // its turn; sliding, faded by how far off it is.
    const int dark = at.crown.y / 16 < shown.capsule.y1 ? 255 : 0;
    const bool over = changed(gHead.darkAsked, dark > 0) && !dt;
    gHead.dark = cut || over || gHead.dark < 0 ? dark : toward(gHead.dark, dark, dt, kComesMs, kComesMs);
    const int slide = 255 - 255 * std::min(std::abs(gSwitchDx), kSwitchPx) / (2 * kSwitchPx);
    paintHead(surface, shown, gHead.dark,
              (s.opacity * 255 + 500) / 1000 * slide / 255 * pressDim(Face::kRowHead) / 255 * gHead.shows / 255);
    gHeadShown = named && head.opens;
  }
  return held;
}

void dragSwitch(int dx) { gSwitch.dragged = dx; }
void pressItem(int what) { gPressed = what; }
int pressedItem() { return gPressed; }

void noteSwitch(const Strip& s, uint32_t now) {
  Switching& w = gSwitch;
  if (s.pipCount < 2) {
    w = Switching{};
    return;
  }
  // A swipe under way has the top line a third of the finger's way, damped;
  // let go, it waits there for the Mac's answer, then springs back.
  if (w.dragged)
    w.held = std::clamp(w.dragged / 3, -kSwitchPx, kSwitchPx);
  else if (w.held)
    w.sprung = w.held, w.held = 0, w.letGoAt = now;
  // The first frame with several: no slide.
  if (w.pips >= 2 && s.watch != w.watch && w.watch >= 0 && s.watch >= 0) {
    // To the next (rightward in the pips): it comes in from the right.
    const bool wrapped = std::abs(s.watch - w.watch) > 1 && s.pipCount > 2;
    w.dir = (s.watch > w.watch) != wrapped ? 1 : -1;
    w.from = w.held ? w.held : w.sprung;
    // One that needs you has nobody go before it.
    const bool asks = s.agent || (s.watch < s.pipCount && pipAsks(s.pipKind[s.watch]));
    w.slidAt = asks ? now - kSwitchOutMs : now, w.slid = true, w.sprung = 0;
  }
  w.watch = s.watch, w.pips = s.pipCount;
}

bool switchLeaves(uint32_t now) { return gSwitch.slid && now - gSwitch.slidAt < kSwitchOutMs; }

int switchDx(uint32_t now) {
  const Switching& w = gSwitch;
  if (w.held) return w.held;
  if (switchLeaves(now)) {
    // On out the way it goes, faster and faster.
    const int part = int((now - w.slidAt) * 1000 / kSwitchOutMs);
    return w.from + (-w.dir * kSwitchPx - w.from) * part / 1000 * part / 1000;
  }
  if (w.slid && now - w.slidAt < kSwitchMs) {
    const int left = 1000 - ease1000(int((now - w.slidAt - kSwitchOutMs) * 1000 / (kSwitchMs - kSwitchOutMs)), 1000);
    return w.dir * kSwitchPx * left / 1000;
  }
  const uint32_t back = now - w.letGoAt;
  if (!w.sprung || back >= kAnswerMs + kSwitchMs) return 0;
  if (back < kAnswerMs) return w.sprung;
  return w.sprung * (1000 - ease1000(int((back - kAnswerMs) * 1000 / kSwitchMs), 1000)) / 1000;
}

int watchedSlot() { return gWatchSlot; }
bool headShown() { return gHeadShown; }
const char* laneWords() { return gWords[0] ? gWords : nullptr; }
uint32_t lanePastes() { return gPastes; }
bool rowShown() { return gRowShown; }

}  // namespace render::gel
