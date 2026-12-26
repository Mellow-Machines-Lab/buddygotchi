#include "render/gel/low_sign.h"

#include <algorithm>
#include <cstdio>
#include <cstring>

#include "render/font.h"
#include "render/gel/hands.h"
#include "render/gel/kept_rows.h"
#include "render/gel/lane.h"
#include "render/gel/raster.h"
#include "render/gel/row.h"
#include "render/maths.h"
#include "render/palette.h"
#include "render/screens.h"

namespace render::gel {
namespace {

// The board: its corners' radius, its sides' pad, which the hands stand in,
// its least width, and the gaps between its parts.
constexpr int kRadius = 16, kPad = 36, kLeastWide = 200, kMarkWide = 18, kMarkGap = 10, kXpGap = 12, kCornerGap = 4;
// One line's height, whatever its font, so it's always the same board; and
// what a second line, and a note, add.
constexpr int kTall = 46, kLineStep = 26, kNoteStep = 20;
// The dark edge round it, a px more below; how far it may ride up as Boop
// does; and a hand's radius on it, its middle this far in and down.
constexpr int kEdge = 2, kRides = 9, kSignHandPx = 17, kHandIn = 16, kHandDown = 5;
// Its colours: cream, its edge, the words, a note, and each mark's.
constexpr uint16_t kCream = rgb565(246, 241, 230), kRim = rgb565(34, 70, 122), kWords = rgb565(24, 42, 74),
                   kNote = rgb565(98, 104, 118), kXp = rgb565(14, 122, 116), kTick = rgb565(46, 125, 72),
                   kCross = rgb565(190, 70, 50), kDots = rgb565(98, 104, 118), kGold = rgb565(214, 150, 20);
// A medal's metal, and its rim a shade deeper.
constexpr uint16_t kMedal[3][2] = {{rgb565(242, 196, 86), rgb565(181, 122, 18)},
                                   {rgb565(207, 213, 220), rgb565(143, 152, 163)},
                                   {rgb565(211, 154, 106), rgb565(154, 98, 51)}};

// The row it stays above: the lane's top.
int floorOf(int height) { return height * kLaneTop / kHeight; }

// A tick, a cross or three dots, 18 px wide, its left at x, its middle on cy.
void paintMark(Raster& r, LowSign::Mark mark, int x, int cy) {
  auto at = [&](int dx, int dy) { return Point{(x + dx) * 16, (cy + dy) * 16}; };
  switch (mark) {
    case LowSign::Mark::kTick: {
      const Point v[] = {at(2, 0), at(7, 5), at(16, -6)};
      r.stroke16(v, 3, 3 * 16, kTick);
      break;
    }
    case LowSign::Mark::kCross: {
      const Point a[] = {at(3, -6), at(15, 6)}, b[] = {at(15, -6), at(3, 6)};
      r.stroke16(a, 2, 3 * 16, kCross);
      r.stroke16(b, 2, 3 * 16, kCross);
      break;
    }
    case LowSign::Mark::kDots:
      for (int i = 0; i < 3; ++i) r.disk16((x + 3 + 6 * i) * 16, cy * 16, 40, kDots);
      break;
    case LowSign::Mark::kStar: {
      // Five points, 18 px across, its middle on the line's.
      // Each tenth of a turn clockwise from twelve o'clock, as sine and
      // minus cosine (Q12): the points out, the notches between them in.
      static constexpr int16_t kWay[10][2] = {{0, -4096}, {2408, -3314}, {3896, -1266}, {3896, 1266},   {2408, 3314},
                                              {0, 4096},  {-2408, 3314}, {-3896, 1266}, {-3896, -1266}, {-2408, -3314}};
      Point v[10];
      for (int i = 0; i < 10; ++i) {
        const int reach = i % 2 ? 4 * 16 : 10 * 16;
        v[i] = {(x + 9) * 16 + 8 + reach * kWay[i][0] / 4096, (cy + 1) * 16 + 8 + reach * kWay[i][1] / 4096};
      }
      r.polygon16(v, 10, kGold);
      break;
    }
    case LowSign::Mark::kRing:
      // Today's ring, full: a circle 18 px across, 4 px thick.
      r.disk16((x + 9) * 16 + 8, cy * 16 + 8, 9 * 16, kGold);
      r.disk16((x + 9) * 16 + 8, cy * 16 + 8, 5 * 16, kCream);
      break;
    case LowSign::Mark::kGold:
    case LowSign::Mark::kSilver:
    case LowSign::Mark::kBronze: {
      // A medal: a disk of its metal with a deeper rim.
      const auto* metal = kMedal[int(mark) - int(LowSign::Mark::kGold)];
      r.disk16((x + 9) * 16 + 8, cy * 16 + 8, 10 * 16, metal[1]);
      r.disk16((x + 9) * 16 + 8, cy * 16 + 8, 8 * 16, metal[0]);
      break;
    }
    case LowSign::Mark::kNone: break;
  }
}

}  // namespace

void xpWords(int xp, char* out, size_t size) { std::snprintf(out, size, "+%d XP", std::min(xp, 999)); }

LowSignLayout lowSignLayout(int width, int height, int corner, const LowSign& sign) {
  LowSignLayout l;
  char folded[LowSignLayout::kLineBytes];
  foldText(sign.text, kLowSignMostGlyphs, folded, sizeof folded);
  if (sign.xp > 0) xpWords(sign.xp, l.xp, sizeof l.xp);
  const int mark = sign.mark == LowSign::Mark::kNone ? 0 : kMarkWide + kMarkGap;
  const Font& small = nameFont();
  const bool noted = sign.note && *sign.note;
  const int one = kTall + (noted ? kNoteStep : 0);
  // Its bottom row sets how wide it may be, past the panel's corners.
  const int floor = floorOf(height);
  const int inside =
      width - 2 * (Surface::insetOf(width, height, corner, floor - one, floor, kRadius) + kCornerGap + kPad);
  // What's beside the words, in a font.
  const auto beside = [&](const Font& f) { return mark + (l.xp[0] ? kXpGap + stringWidth(f, l.xp) : 0); };
  l.h = one, l.lines = 1, l.large = stringWidth(kSign, folded) <= inside - beside(kSign);
  const Font& f = l.large ? kSign : kLarge;
  const int room = inside - beside(kLarge), dots = advanceOf(kLarge, kEllipsis);
  if (l.large || stringWidth(kLarge, folded) <= room) {
    std::strcpy(l.line[0], folded);
  } else if (sign.oneLine || noted) {
    // One line, cut where render::cutAt cuts it, ending "…".
    const int at = bytesOf(folded, cutAt(folded, columnsIn(kLarge, folded, room - dots)));
    std::memcpy(l.line[0], folded, size_t(at));
    std::memcpy(l.line[0] + at, "\xE2\x80\xA6", 4);
  } else {
    l.h = kTall + kLineStep;
    const int whole = inside - beside(kLarge), glyphs = glyphCount(folded);
    auto wrapped = [&](int room) {
      l.lines = wrapText(kLarge, folded, room, 2, l.line[0], LowSignLayout::kLineBytes);
      const auto cut = [](const char* t) {
        const size_t n = std::strlen(t);
        return n >= 3 && !std::strcmp(t + n - 3, "\xE2\x80\xA6");
      };
      return l.lines == 2 && glyphCount(l.line[0]) + 1 + glyphCount(l.line[1]) >= glyphs &&
             cut(l.line[1]) == cut(folded);
    };
    // The narrowest that holds it all, so no word is left alone on the
    // second line; else all the room, cut.
    int at = stringWidth(kLarge, folded) / 2;
    while (at < whole && !wrapped(at)) at += 8;
    if (at >= whole) wrapped(whole);
  }
  for (int i = 0; i < l.lines; ++i) l.first = std::max(l.first, stringWidth(f, l.line[i]));
  l.first += beside(f);
  int widest = l.first;
  if (noted) {
    char all[LowSignLayout::kLineBytes];
    foldText(sign.note, kLowSignMostGlyphs, all, sizeof all);
    const bool whole = stringWidth(small, all) <= inside;
    const int most = columnsIn(small, all, inside - advanceOf(small, kEllipsis));
    const int at = whole ? int(std::strlen(all)) : bytesOf(all, cutAt(all, most));
    std::memcpy(l.note, all, size_t(at));
    std::strcpy(l.note + at, whole ? "" : "\xE2\x80\xA6");
    widest = std::max(widest, stringWidth(small, l.note));
  }
  l.w = std::max(widest + 2 * kPad, kLeastWide);
  return l;
}

int lowSignDrop(const LowSign& sign) {
  int drop = 0;
  if (sign.ms < uint32_t(kLowSignRiseMs)) drop = 1024 - ease(int(sign.ms), kLowSignRiseMs);
  if (sign.leftMs >= 0 && sign.leftMs < kLowSignFallMs) drop = std::max(drop, 1024 - ease(sign.leftMs, kLowSignFallMs));
  return drop;
}

Box lowSignBox(const Surface& s, const LowSignLayout& l, const LowSign& sign, SignHold hold) {
  const int floor = floorOf(s.height), low = floor - kEdge - 1 - l.h;
  const int side = Surface::insetOf(s.width, s.height, s.corner, floor - l.h, floor, kRadius) + kCornerGap;
  const int x = std::clamp(hold.cx - l.w / 2, side, std::max(side, s.width - side - l.w));
  const int rest = std::clamp(hold.under, low - kRides, low);
  // Down, its hands are out of sight too.
  const int y = rest + (floor + kSignHandPx - rest) * lowSignDrop(sign) / 1024;
  return {x, y, x + l.w, y + l.h};
}

void paintLowSign(Surface& s, const LowSign& sign, SignHold hold) {
  if (!s.pixels || !sign.shows()) return;
  // What it says, and where it's laid out for: its key.
  uint32_t key = 2166136261u;
  const auto add = [&](const void* data, size_t n) {
    for (size_t i = 0; i < n; ++i) key = (key ^ static_cast<const uint8_t*>(data)[i]) * 16777619u;
  };
  const int facts[] = {s.width, s.height, s.corner, int(sign.mark), sign.xp, sign.oneLine};
  add(facts, sizeof facts), add(sign.text, std::strlen(sign.text) + 1);
  if (sign.note) add(sign.note, std::strlen(sign.note));
  key |= 1;
  // Its layout and its board are kept from one frame to the next: drawn whole
  // each time they took the board 6 ms.
  static LowSignLayout l;
  static uint32_t laidOut = 0;
  static KeptRows kept;
  if (key != laidOut) l = lowSignLayout(s.width, s.height, s.corner, sign), laidOut = key;
  const Font& f = l.large ? kSign : kLarge;
  const Box b = lowSignBox(s, l, sign, hold);
  Raster r{s};
  r.limit = floorOf(s.height);
  const auto board = [&](const Box& within) {
    r.bounds = within;
    r.round(b.x0 - kEdge, b.y0 - 1, l.w + 2 * kEdge, l.h + kEdge + 2, kRadius + kEdge, kRim);
    r.round(b.x0, b.y0, l.w, l.h, kRadius, kCream);
    r.bounds = Raster::kEverywhere;
  };
  // The words, their mark before them and their XP after, in the middle as a
  // group. Only the mark and the XP have a colour.
  const auto words = [&] {
    const int linesTall = f.h + (l.lines - 1) * kLineStep;
    const int textTop = b.y0 + (l.h - (l.note[0] ? kNoteStep : 0) - linesTall) / 2;
    int x = b.x0 + (l.w - l.first) / 2;
    if (sign.mark != LowSign::Mark::kNone) {
      paintMark(r, sign.mark, x, textTop + linesTall / 2);
      x += kMarkWide + kMarkGap;
    }
    int right = x;
    for (int i = 0; i < l.lines; ++i) {
      // Two lines are centred, but beside a mark, which they start from.
      const int in = sign.mark == LowSign::Mark::kNone && !l.xp[0] ? (l.first - stringWidth(f, l.line[i])) / 2 : 0;
      right = std::max(right, text(r, f, x + in, textTop + i * kLineStep, l.line[i], kWords));
    }
    if (l.xp[0]) text(r, f, right + kXpGap, textTop + (linesTall - f.h) / 2, l.xp, kXp);
    if (l.note[0]) {
      const Font& small = nameFont();
      text(r, small, b.x0 + (l.w - stringWidth(small, l.note)) / 2, b.y1 - small.h - 6, l.note, kNote);
    }
  };
  // The middle, between its round corners, is the same whatever is under it.
  const Box middle{b.x0 + kRadius, b.y0, b.x1 - kRadius, b.y1};
  if (kept.paste(s, key, middle.y0, middle.y1, middle.x0, middle.x1, kCream, r.limit)) {
    board({0, 0, middle.x0, s.height});
    board({middle.x1, 0, s.width, s.height});
    board({middle.x0, 0, middle.x1, middle.y0});
    board({middle.x0, middle.y1, middle.x1, s.height});
  } else {
    board(Raster::kEverywhere);
    words();
    if (middle.y1 <= r.limit) kept.keep(s, key, middle.y0, middle.y1, middle.x0, middle.x1, kCream);
  }
  for (int side = 0; side < 2; ++side)
    if (handsPlan().has(side, HandsAt::kSign))
      paintHand(r, onKeys(side ? b.x1 - kHandIn : b.x0 + kHandIn, b.y0 + kHandDown, kSignHandPx));
}

}  // namespace render::gel
