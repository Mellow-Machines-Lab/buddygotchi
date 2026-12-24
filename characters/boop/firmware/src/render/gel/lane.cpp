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

constexpr int kMargin = 18;  // from the panel's edges, as the canvas's 12 px
// How far what's laid out by the panel's rounded corners keeps from them
// (Surface::inset), as their very edge may show dim.
constexpr int kCornerGap = 4;
constexpr int kBubblePad = 12;  // from the outline to the text, left and right
constexpr int kBubbleLine = 2;
constexpr int kBubbleRadius = 14;
// The bubble's box: from 16 px under the old rule's row, as tall as the
// sign's font and its outline, a pixel either side.
constexpr int kBubbleUnder = 16, kBubbleTall = 44;
// The inks: a needs-you capsule's dark amber and its rim's, the dark one
// that keeps the top line readable over a picture, "+N"'s disk and words.
constexpr uint16_t kAskBack = rgb565(42, 35, 8), kHeadDark = rgb565(8, 10, 12), kMoreBack = rgb565(20, 28, 36),
                   kMoreInk = rgb565(198, 212, 226);

// The middle of the row's one line: the caption's, "no Mac"'s.
int rowMiddle(int height) { return height * ((kStripTop + kHeight) / 2) / kHeight; }

// The bubble's rows, and how far in from either side it stands: clear of
// the panel's rounded corners, its own corners cut away like theirs.
struct BubbleBox {
  int top, bottom, margin;
  explicit BubbleBox(const Surface& s)
      : top(lineRow(s.height) + kBubbleUnder),
        bottom(top + kBubbleTall),
        margin(std::max(kMargin, s.inset(top, bottom, kBubbleRadius) + kCornerGap)) {}
  int room(int width) const { return width - 2 * (margin + kBubblePad + kBubbleLine); }
};

// One glyph's 4-bit coverage, its cell's top left at (x, y): only the part
// of its cell inside the raster's bounds, the surface and above its bottom
// (a kept card draws its corners again through bounds a few pixels wide).
void glyph(Raster& r, const Font& f, int x, int y, int g, uint16_t ink) {
  const int opacity = r.alpha;
  GlyphRow scratch;
  const int bottom = r.limit ? r.limit : r.s.height * 4 / 5;
  const int x0 = std::max({x, r.bounds.x0, 0}), x1 = std::min({x + columns(g) * f.w, r.bounds.x1, r.s.width});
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
// What the last frame showed: whether it drew the top line and the row,
// for the finger (GelFace::rowAt).
bool gHeadShown = false, gRowShown = false;
// What the last frame showed, and when the watched one last changed; a
// finger's swipe under way (`dragged`, px across) and where it has the row
// (`held`); and where it was as it let go (`sprung`, at letGoAt), until
// it's back or the switch comes.
struct Switching {
  int watch = -1, pips = 0, dir = 1;
  uint32_t slidAt = 0, letGoAt = 0;
  bool slid = false;
  int dragged = 0, held = 0, sprung = 0;
} gSwitch;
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

Fit fitText(const char* s, int cols) {
  if (cols < 1) return {};
  const int n = glyphCount(s);
  return n <= cols ? Fit{n, false} : Fit{cutAt(s, cols - 1), true};
}

Fit fitName(const char* s, int cols) {
  if (cols < 1) return {};
  const int n = glyphCount(s);
  const size_t bytes = std::strlen(s);
  // The board cuts a name too long for its room with "..", and the Mac a
  // thread's (render::foldText): those columns are the cut's, not the name's.
  const bool folded = n > 2 && bytes > 2 && s[bytes - 1] == '.' && s[bytes - 2] == '.' && s[bytes - 3] != '.';
  if (!folded && n <= cols) return {n, false};
  const int most = std::min(folded ? n - 2 : n, cols - 1);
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

Fit fitMiddle(const char* s, int cols) {
  if (glyphCount(s) <= cols || cols < 3) return fitName(s, cols);
  // The end whole glyphs, so a double-width one that doesn't fit is out.
  const int tail = glyphCount(tailOf(s, cols / 2));
  return {cutAt(s, cols - 1 - tail), true, tail};
}

int text(Raster& r, const Font& f, int x, int y, const char* s, uint16_t ink, int room) {
  return text(r, f, x, y, s, ink, fitText(s, room / f.w));
}

int text(Raster& r, const Font& f, int x, int y, const char* s, uint16_t ink, Fit fit) {
  const char* end = fit.tail ? tailOf(s, fit.tail) : nullptr;
  for (int left = fit.keep, g; left > 0 && (g = nextGlyph(s)) >= 0;) {
    glyph(r, f, x, y, g, ink);
    left -= columns(g);
    x += columns(g) * f.w;
  }
  // Cut, it ends in one cell's "…", where the canvas's ".." takes two.
  if (fit.cut && f.count > kEllipsis) glyph(r, f, x, y, kEllipsis, ink), x += f.w;
  return end ? text(r, f, x, y, end, ink, Fit{fit.tail}) : x;
}

void text16(Raster& r, const Font& f, int x16, int y16, const char* s, uint16_t ink) {
  // On the stack, not the board's scarce internal heap: a word forward, in
  // the widest font (the bubble's, 20 px).
  constexpr int kMostGlyphs = 20, kMostCells = kMostGlyphs * 20 + 1;
  if (!r.s.pixels || r.alpha <= 2 || f.w * kMostGlyphs >= kMostCells) return;
  int glyphs[kMostGlyphs], n = 0, advance = 0;
  for (int g; n < kMostGlyphs && (g = nextGlyph(s)) >= 0;) {
    if (advance + columns(g) > kMostGlyphs) break;
    glyphs[n++] = g;
    advance += columns(g);
  }
  const int x0 = x16 >> 4, y0 = y16 >> 4, fx = x16 & 15, fy = y16 & 15;
  const int cells = advance * f.w, rows = f.h + (fy ? 1 : 0);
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
      const int width = columns(glyphs[i]) * f.w;
      for (int xx = 0; xx < width; xx += 2) {
        const uint8_t b = src[xx >> 1];
        any |= b != 0;
        o[xx] = b >> 4;
        if (xx + 1 < width) o[xx + 1] = b & 15;
      }
      o += width;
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

// The line in its bubble, on the lane's one row under the rule: a box with
// round corners, the text centred in the sign's font, or the large one
// when it doesn't fit its width (on the AMOLED, the longest take, 22, fits
// the sign's), cut to fit, in warm white: amber is needs you's alone.
void bubble(Lane& l, const char* line) {
  const BubbleBox box(l.r.s);
  const int room = box.room(l.w);
  const Font& f = glyphCount(line) * kSign.w <= room ? kSign : kLarge;
  const int tw = std::min(glyphCount(line) * f.w, room);
  const int bw = tw + 2 * (kBubblePad + kBubbleLine), left = (l.w - bw) / 2;
  l.r.ring(left, box.top, bw, box.bottom - box.top, kBubbleRadius, kBubbleLine, rgb565(kGrabberRgb));
  text(l.r, f, (l.w - tw) / 2, (box.top + box.bottom) / 2 - f.h / 2, line, rgb565(kEyeRgb), room);
}

// The caption: the reaction's reason, the app's narration of why, in the
// large font and a light grey with no box, on the lane's row, so it reads
// as a note, not as something said.
void caption(Lane& l, const char* line) {
  const BubbleBox box(l.r.s);
  const int room = box.room(l.w), tw = std::min(glyphCount(line) * kLarge.w, room);
  text(l.r, kLarge, (l.w - tw) / 2, rowMiddle(l.h) - kLarge.h / 2, line, rgb565(kNarrationRgb), room);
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

// The front item's mark, the tab picked: a short round bar under it, in its
// lane's colour, as quiet as its lane dot in the top line.
void frontMark(Lane& l, const RowLayout& layout, const RowLayout::Item& it, const Strip& s) {
  const int cx = (it.box.x0 + it.box.x1) / 2, y = it.asks ? it.box.y1 + 4 : layout.markY();
  l.r.round(cx - 12, y, 24, 4, 2, laneInkOr(s.pipSlot[it.pip], rgb565(kGrabberRgb)));
}

// One of the row's items, sprite `slot`: a needs-you capsule with its small
// Boop, its name and what it asks; else a small Boop and its name, dimmer
// for an idle one, in green for one finished, clay for one failed and warm
// white for a reply waiting. Its parts in the order drawn: what's under the
// small Boop (the capsule), the small Boop, what's over it (the words).
enum ItemParts { kUnder = 1, kMini = 2, kOver = 4, kWhole = 7 };
void paintItem(Lane& l, const RowLayout& layout, int slot, const Strip& s, int parts = kWhole) {
  const RowLayout::Item& it = layout.items[slot];
  const char kind = s.pipKind[it.pip];
  const char* name = rowName(s, it.pip);
  const Font& f = nameFont();
  Raster& r = l.r;
  if (it.front && (parts & kOver)) frontMark(l, layout, it, s);
  if (it.asks) {
    if (parts & kUnder) {
      const int tall = it.box.y1 - it.box.y0;
      r.round(it.box.x0, it.box.y0, it.box.x1 - it.box.x0, tall, tall / 2, kAskBack);
      r.alpha = 150;
      r.ring(it.box.x0, it.box.y0, it.box.x1 - it.box.x0, tall, tall / 2, 2, rgb565(kAmberRgb));
      r.alpha = 255;
    }
    if (parts & kMini) paintMini(r.s, slot, it.miniX, it.miniY, 255, s.pipSlot[it.pip], kAskBack, r.bounds);
    if (parts & kOver) {
      text(r, f, it.nameX, it.nameY, name, rgb565(kEyeRgb), it.name);
      if (!layout.terse) text(r, f, it.nameX, it.askY, askWords(kind), rgb565(kAmberRgb));
    }
    return;
  }
  const int alpha = it.front ? 255 : miniAlpha(kind);
  if (parts & kMini) paintMini(r.s, slot, it.miniX, it.miniY, alpha, s.pipSlot[it.pip], 0, r.bounds);
  if (!(parts & kOver)) return;
  if (it.pip == s.wonPip && s.wonXp > 0) {
    // Its turn just finished: what it earned, on its card's green chip, in
    // the name's place.
    char won[12];
    std::snprintf(won, sizeof won, "+%d XP", std::min(s.wonXp, 999));
    const int wide = glyphCount(won) * f.w + 12, x = it.miniX + (layout.miniW - wide) / 2;
    r.round(x, it.nameY + 1, wide, f.h - 2, (f.h - 2) / 2, rgb565(kSageRgb));
    text(r, f, x + 6, it.nameY, won, rgb565(22, 20, 18));
    return;
  }
  const uint16_t ink = it.front      ? rgb565(kEyeRgb)
                       : kind == 'd' ? rgb565(kSageRgb)
                       : kind == 'f' ? rgb565(kClayRgb)
                       : kind == 'a' ? rgb565(kEyeRgb)
                                     : rgb565(kNarrationRgb);
  r.alpha = alpha;
  text(r, f, it.nameX, it.nameY, name, ink, it.name);
  r.alpha = 255;
}

// What's under each item's small Boop in a kept row (paintItem's kUnder),
// kept as drawn in its box while the lane's key holds: a small Boop moving
// lays it on again and draws only itself and the words over it. Made the
// first time; with no room, drawn each time.
struct KeptUnder {
  static constexpr int kMostPixels = 64 * 56;
  uint32_t key[Surface::kLaneParts] = {};
  Box box[Surface::kLaneParts];
  uint16_t* px = nullptr;  // kLaneParts × kMostPixels
  bool made = false;
  // Rows of box `b` in surface `s` as kept for part `i` under `k`, laid on;
  // whether they were.
  bool paste(Surface& s, int i, uint32_t k, const Box& b) {
    const Box& o = box[i];
    if (!px || key[i] != k || o.x0 != b.x0 || o.y0 != b.y0 || o.x1 != b.x1 || o.y1 != b.y1) return false;
    ++gPastes;
    const int w = b.x1 - b.x0;
    for (int y = b.y0; y < b.y1; ++y)
      std::memcpy(s.pixels + y * s.width + b.x0, px + i * kMostPixels + (y - b.y0) * w, size_t(w) * 2);
    return true;
  }
  void keep(const Surface& s, int i, uint32_t k, const Box& b) {
    key[i] = 0;
    const int w = b.x1 - b.x0;
    if (w * (b.y1 - b.y0) > kMostPixels) return;
    if (!made) {
      made = true;
      const size_t bytes = size_t(Surface::kLaneParts) * kMostPixels * 2;
#ifdef ARDUINO_ARCH_ESP32
      px = static_cast<uint16_t*>(heap_caps_malloc(bytes, MALLOC_CAP_SPIRAM | MALLOC_CAP_8BIT));
#else
      px = static_cast<uint16_t*>(std::malloc(bytes));
#endif
    }
    if (!px) return;
    for (int y = b.y0; y < b.y1; ++y)
      std::memcpy(px + i * kMostPixels + (y - b.y0) * w, s.pixels + y * s.width + b.x0, size_t(w) * 2);
    key[i] = k, box[i] = b;
  }
};
KeptUnder keptUnder;

// The part of item `slot` its small Boop's moves change: the sprite's box
// and the light round its foot, inside the surface. Two parts never meet:
// items stand at least kRowGapLeast apart.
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

// "+N": a disk with the count in it; in needs you's dark amber, its rim
// and the count amber, when one it stands for needs you.
void paintMore(Lane& l, const RowLayout& layout) {
  const Box& b = layout.moreBox;
  const int d = b.x1 - b.x0;
  Raster& r = l.r;
  r.disk((b.x0 + b.x1) / 2, (b.y0 + b.y1) / 2, d / 2, layout.moreAsks ? kAskBack : kMoreBack);
  if (layout.moreAsks) {
    r.alpha = 150;
    r.ring(b.x0, b.y0, d, d, d / 2, 2, rgb565(kAmberRgb));
    r.alpha = 255;
  }
  char n[8];
  std::snprintf(n, sizeof n, "+%d", std::min(layout.more, 999));
  int left, right;
  inkSides(kLarge, n, left, right);
  const int tw = glyphCount(n) * kLarge.w;
  text(r, kLarge, (b.x0 + b.x1 - tw - left + right) / 2, (b.y0 + b.y1) / 2 - kLarge.h / 2, n,
       layout.moreAsks ? rgb565(kAmberRgb) : kMoreInk);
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
    const int w = kPlug + kGap + glyphCount(words) * kSign.w, x = (l.w - w) / 2;
    plug(r, x, cy, grey);
    text(r, kSign, x + kPlug + kGap, cy - kSign.h / 2, words, grey);
    return;
  }
  if (!rowHasAgents(s)) {
    char words[48];
    if (!todayWords(s, words, sizeof words)) return;
    const Font& f = nameFont();
    const int tw = glyphCount(words) * f.w;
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
}  // namespace

// The work's term, fitted to `room` px: too long, a file's name loses its
// extension first ("editing Core +12"), and only then is the phrase cut,
// here, ending in "…". A cut at a word never ends on a little word
// ("running the…" is "running…"). A cut at a word that would leave the verb
// alone ("reading…") keeps the start of what it's done to instead
// ("reading CHANGEL…"), but not of a little word. `fitted` holds it when it
// changed.
const char* fitTerm(const char* term, const Font& f, int room, char (&fitted)[Stream::kDoingBytes]) {
  if (glyphCount(term) * f.w <= room) return term;
  std::snprintf(fitted, sizeof fitted, "%s", term);
  char* dot = std::strchr(fitted, '.');
  if (dot && dot != fitted && dot[-1] != ' ') {
    char* end = dot;
    while (*end && *end != ' ') ++end;
    std::memmove(dot, end, std::strlen(end) + 1);
  }
  const int cells = room / f.w;
  const char* space = std::strchr(fitted, ' ');
  if (glyphCount(fitted) <= cells || !space || cells < 4) return std::strcmp(fitted, term) ? fitted : term;
  const char* p = fitted;
  int verb = 0;
  while (p < space) verb += columns(nextGlyph(p));
  const size_t verbBytes = size_t(space - fitted);
  const int at = cutAt(fitted, cells - 1);
  // The first cells - 1 glyphs, then "…", which the font draws in one cell.
  size_t keep = size_t(bytesOf(fitted, cells - 1));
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
// centred, on its capsule (needs you's, or the dark one over a picture or a
// lifted body); the band of the push its rows are, when nothing else drew
// in them.
void paintHead(Surface& surface, const HeadLine& head, bool dark, int alpha) {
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
  const bool capsule = head.asks || dark;
  const uint16_t back = head.asks ? kAskBack : kHeadDark;
  auto draw = [&](const Box& within) {
    r.bounds = within;
    if (capsule) r.round(c.x0, c.y0, c.x1 - c.x0, c.y1 - c.y0, (c.y1 - c.y0) / 2, back);
    const int cy = head.textY + kLarge.h / 2 + 1;
    r.disk(head.dotX, cy, 5, head.dot);
    if (head.name && *head.name) text(r, kLarge, head.nameX, head.textY, head.name, rgb565(kEyeRgb), head.nameFit);
    text(r, kLarge, head.phraseX, head.textY, head.phrase, head.phraseInk, head.phraseFit);
  };
  // Over something else (a body lifted into it), an opaque capsule's
  // middle, between its round ends, is the same whatever is under it: kept
  // and laid on again, the rest drawn round it.
  const int radius = (c.y1 - c.y0) / 2;
  const Box middle{c.x0 + radius, std::max(0, c.y0), c.x1 - radius, std::min(surface.height, c.y1)};
  const bool keepsMiddle = !alone && capsule && alpha >= 253 && back && middle.x0 < middle.x1 && middle.y0 < middle.y1;
  if (keepsMiddle && keptCapsule.paste(surface, key, middle.y0, middle.y1, middle.x0, middle.x1, back)) {
    draw({0, 0, middle.x0, surface.height});
    draw({middle.x1, 0, surface.width, surface.height});
    draw({middle.x0, 0, middle.x1, middle.y0});
    draw({middle.x0, middle.y1, middle.x1, surface.height});
    return;
  }
  draw(Raster::kEverywhere);
  if (keepsMiddle) keptCapsule.keep(surface, key, middle.y0, middle.y1, middle.x0, middle.x1, back);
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
  if (!line && !caption) {
    // The row: the agents by what of their kind it draws, their colours and
    // their names, and which one is in front; how many
    // there are; today's; no Mac. The small Boops are its parts.
    add(&s.pipCount, sizeof s.pipCount), add(&s.watch, sizeof s.watch);
    for (int i = 0; i < s.pipCount && i < Strip::kPips; ++i) {
      const char kind = drawnKind(s.pipKind[i]);
      add(&kind, 1), add(&s.pipSlot[i], 1), str(rowName(s, i));
    }
    const int numbers[] = {s.total, s.todayTurns, s.todayXp, s.noApp, s.opacity, rowAlpha, s.wonPip, s.wonXp};
    add(numbers, sizeof(numbers));
  }
  return h ? h : 1;
}

int bubbleRoom(const Surface& surface) { return BubbleBox(surface).room(surface.width); }

void paintLane(Surface& surface, const char* line, const Strip& s, const char* note, int rowAlpha) {
  if (!surface.pixels) return;
  Lane l{Raster{surface}, surface.width, surface.height};
  l.r.limit = surface.height;
  const int from = l.y(kLaneTop);
  // One row under the desk: the bubble while Boop speaks, else the
  // caption, else the row, which a low sign rising fades (rowAlpha).
  surface.lanePartCount = 0;
  if (line) {
    bubble(l, line);
  } else if (note) {
    caption(l, note);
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
                const char* note, const CardShow* card) {
  rig::Anchors at;
  // One pair of hands (render/gel/hands.h): the rig's that it has out, a
  // move's or speaking's at its ear, else a sign's or a card held up, the
  // low sign's, else the desk's.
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
    const int count = drawer && drawer->shows() ? drawerPoses(surface, *drawer, poses)
                      : rowHasAgents(s)         ? rowPoses(layout, s, poses)
                                                : 0;
    uint32_t key = uint32_t(count) * 2 + (seen ? 1 : 0) + 1;
    for (int i = 0; i < count; ++i) key = key * 31 + uint32_t(poses[i]) + 1;
    if (!now || now != tendedAt || key != tendedPoses) tendMinis(surface, poses, count, now, seen);
    tendedAt = now, tendedPoses = key;
  };
  gHeadShown = gRowShown = false;
  if (drawer && drawer->shows()) {
    // The lane's rows are the sheet's: erased, and drawn again after. A paw
    // over its edge once it's open; under the sheet, the desk's.
    hands.at[0] = HandsAt::kDesk, hands.at[1] = drawer->paw > 0 ? HandsAt::kDrawer : HandsAt::kDesk;
    tend(true);
    const DrawerPose pose = drawerPose(surface, *drawer);
    paint(surface, e, mouthOpen, dy, 0, &at, rig, layers, t, nullptr, &pose);
    if (pose.squint)
      paintSquint(surface, at, pose, DrawerLayout(surface.width, surface.height, surface.corner).top(drawer->open));
    Measure measure(profile.lane);
    paintDrawer(surface, *drawer, s, at);
    return false;
  }
  // A finished turn's name takes the lane from the row; a newer
  // reaction's words take it back, as they take the sign down. A work act
  // is the work's, never a card: the monitor and the top line say it.
  LowSign low = won >= 0 ? LowSign{} : finishSign(done);
  if (low.shows() && low.leftMs >= 0 && (line || note)) low = LowSign{};
  // Something it remembers takes the lane, as words do; its own words have
  // ended by then, their bubble going with them. A finished turn's name
  // outranks it.
  if (sign.low && sign.text && !low.shows()) {
    low = LowSign{};
    low.text = sign.text, low.ink = rgb565(kEyeRgb), low.ms = sign.ms, low.leftMs = sign.leftMs, low.xp = sign.xp;
  }
  // A celebration's gold, a little after the sign it may come with: it
  // takes the lane from all of these, its rim glowing gold.
  const GoldShow gold = goldShow(sign);
  if (gold.sign.shows()) low = gold.sign;
  // An invite's payoff that earns says so, "+3 XP", over all of them.
  const LowSign earned = inviteSign(e.invite);
  if (earned.shows()) low = earned;
  if (s.bare) low = LowSign{}, line = note = nullptr;
  const int watched = s.watch >= 0 && s.watch < s.pipCount ? s.watch : -1;
  const Term term = stream ? termFor(*stream, now, watched >= 0 ? s.pipSlot[watched] : -1) : Term{};
  noteSwitch(s, now);
  gSwitchDx = switchDx(now);
  gWatchSlot = s.pipCount > 1 && watched >= 0 ? s.pipSlot[watched] : -1;
  noteLight(gWatchSlot, now);
  if (low.shows()) line = note = nullptr;
  // A show's scene has the whole screen, its next step in the lane.
  const bool acts = card && card->on && card->scene && !sign.text && !low.shows();
  if (acts && !line && card->next[0]) note = card->next;
  // At rest it covers what's under it, so the row's changes change nothing;
  // rising, the row fades out as it comes.
  const bool laneAtRest = low.shows() && lowSignDrop(low, surface.height) == 0;
  const int rowAlpha = low.shows() ? lowSignStripAlpha(low, surface.height) : 255;
  const bool rowUp = !line && !note && !laneAtRest && rowAlpha > 0;
  tend(rowUp);
  // A lane that shows what this surface's already shows is kept, not
  // erased and drawn again (Surface::clear): the glow over it too.
  const int glow = s.bare ? 0 : gold.glow;
  uint32_t key = laneAtRest ? 1 : laneKey(line, s, note, rowAlpha);
  if (low.shows()) key = ((key ^ lowSignKey(low)) * 16777619u) | 1;
  if (glow) key = ((key ^ uint32_t(glow << 8 | 0x80)) * 16777619u) | 1;
  // The card is Doing's: it gives way to a sign and to the low sign (a
  // finished turn's, a remembered line, a celebration's gold), and comes back.
  const bool held = card && card->on && !sign.text && !low.shows();
  const int hop = held ? cardHop(*card) : signHop(sign);
  for (int side = 0; side < 2; ++side) {
    HandsAt& who = hands.at[side];
    const bool ear = e.ear && (e.ear > 0) == (side > 0);
    if (rig[rig::hand(side, rig::HandPart::kSize)] > 0)
      who = ear ? HandsAt::kEar : HandsAt::kMove;
    else if (sign.text && !sign.low)
      who = HandsAt::kSign;
    else if (held && !acts)
      who = HandsAt::kCard;
    else if (low.shows())
      who = HandsAt::kLowSign;
    else
      who = HandsAt::kDesk;
  }
  // The low sign drawn without a hand its move has: its lane is drawn again.
  if (low.shows() && (hands.at[0] != HandsAt::kLowSign || hands.at[1] != HandsAt::kLowSign))
    key = ((key ^ uint32_t(int(hands.at[0]) << 4 | int(hands.at[1]))) * 16777619u) | 1;
  paint(surface, e, mouthOpen, dy - hop, key, &at, rig, layers, t, pastimes, nullptr, stream, now,
        held ? card : nullptr);
  if (pastimes) {
    Measure measure(profile.props);
    paintPastimes(surface, *pastimes, at);
  }
  if (stream && !acts) {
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
      if (hands.at[side] == HandsAt::kMove)
        paintHand(r, hands.moved[side]);
      else if (hands.at[side] == HandsAt::kEar)
        paintHand(r, cupped(hands.moved[side], e.ear));
    paintHits(surface, currentMove(e), hands.moved);
  }
  paintInvite(surface, e.invite, at, spot, glowRadius);
  if (sign.text && !sign.low) paintSign(surface, sign, at, hop);
  if (held && !acts) paintCard(surface, *card, s.pipCount > 1 ? gSwitchDx : 0);
  Measure measure(profile.lane);
  const bool lane = surface.laneKey != key;
  if (lane) {
    if (laneAtRest) {
      surface.laneKeyFrom = surface.height * kLaneTop / kHeight;
    } else {
      paintLane(surface, line, s, note, rowAlpha);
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
    const int strength = rowStrength(s, rowAlpha);
    for (int i = 0; i < surface.lanePartCount && i < layout.count; ++i) {
      Surface::LanePart& part = surface.laneParts[i];
      const uint32_t now_key = partKey(layout, i, s);
      if (part.key == now_key) continue;
      const Box& b = part.box;
      l.r.bounds = b;
      // What's under it is the same while the lane's key holds.
      const uint32_t under = ((key * 16777619u) ^ uint32_t(i)) | 1;
      if (b.x0 < b.x1 && b.y0 < b.y1 && !keptUnder.paste(surface, i, under, b)) {
        for (int y = b.y0; y < b.y1; ++y)
          std::fill(surface.pixels + y * surface.width + b.x0, surface.pixels + y * surface.width + b.x1, uint16_t(0));
        paintItem(l, layout, i, s, kUnder);
        keptUnder.keep(surface, i, under, b);
      }
      paintItem(l, layout, i, s, kMini | kOver);
      l.r.bounds = Raster::kEverywhere;
      fadeBox(surface, b, strength);
      part.key = now_key;
    }
  }
  // A kept lane keeps its glow.
  const int glowTo = lane ? surface.height : surface.laneKeyFrom;
  if (glow) paintGlow(surface, glow, rgb565(kGoldRgb), 0, glowTo);
  if (rowUp && rowHasAgents(s)) gRowShown = true;
  // Over all of it: the top line, but while Boop listens (it takes the
  // top), with nobody to name, while the front agent's finish plays (its
  // words, then its sign, carry it: the mark, the name, the XP; the top line
  // says "done" or "failed" once the sign has gone), while another agent's
  // plays whole, so its cheer is never under the front agent's name, or
  // while a finish's trophy has the top of the screen.
  const bool listening = e.scenes.visible(Scenes::kListeningProp, e.timeMs()) > F(0);
  HeadFacts facts;
  facts.term = term.text, facts.termInk = term.ink, facts.termSlot = term.slot;
  // A finish words the top line only when it is the front agent's.
  facts.finish = finishIsFront(s, done), facts.outcome = done.outcome;
  facts.unknownAsk = s.agent && e.scenes.route.attentionKind() == AttnKind::kNone;
  const HeadLine head =
      headLine(s, facts, surface.width, surface.height, surface.corner, s.pipCount > 1 ? gSwitchDx : 0);
  const bool finishing = facts.finish || (done.shows() && done.whole);
  // A card that comes up this high has whose it is on its own title bar.
  const bool covered = held && !acts && cardBox(surface, *card).y0 < head.capsule.y1;
  if (head.shows && !s.bare && !acts && !covered && !listening && !finishing && !trophyShows(e.scenes.finishShow())) {
    // Over a picture held up or a show, or the body lifted into it, on a
    // dark capsule; sliding, faded by how far off it is.
    const bool dark = held || at.crown.y / 16 < head.capsule.y1;
    const int slide = 255 - 255 * std::min(std::abs(gSwitchDx), kSwitchPx) / (2 * kSwitchPx);
    paintHead(surface, head, dark, (s.opacity * 255 + 500) / 1000 * slide / 255);
    gHeadShown = head.opens;
  }
  return held;
}

void dragSwitch(int dx) { gSwitch.dragged = dx; }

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
    w.slidAt = now, w.slid = true, w.sprung = 0;
  }
  w.watch = s.watch, w.pips = s.pipCount;
}

int switchDx(uint32_t now) {
  const Switching& w = gSwitch;
  if (w.held) return w.held;
  if (w.slid && now - w.slidAt < kSwitchMs) {
    const int left = 1000 - ease1000(int((now - w.slidAt) * 1000 / kSwitchMs), 1000);
    return w.dir * kSwitchPx * left / 1000;
  }
  const uint32_t back = now - w.letGoAt;
  if (!w.sprung || back >= kAnswerMs + kSwitchMs) return 0;
  if (back < kAnswerMs) return w.sprung;
  return w.sprung * (1000 - ease1000(int((back - kAnswerMs) * 1000 / kSwitchMs), 1000)) / 1000;
}

int watchedSlot() { return gWatchSlot; }
bool headShown() { return gHeadShown; }
uint32_t lanePastes() { return gPastes; }
bool rowShown() { return gRowShown; }

}  // namespace render::gel
