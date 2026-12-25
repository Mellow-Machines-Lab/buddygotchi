#include "render/gel/low_sign.h"

#include <algorithm>
#include <cstdio>
#include <cstring>

#include "render/font.h"
#include "render/gel/lane.h"
#include "render/gel/raster.h"
#include "render/gel/row.h"
#include "render/maths.h"
#include "render/palette.h"
#include "render/screens.h"

namespace render::gel {
namespace {

// The pill: its ends' radius, its sides' pad, and the gaps between its parts.
constexpr int kRadius = 25, kPad = 24, kTallPad = 14, kMarkWide = 18, kMarkGap = 10, kXpGap = 12, kCornerGap = 4;
// One line's height, whatever its font, so it's always the same pill; and
// what a second line, and a note, add.
constexpr int kTall = 50, kTwoTall = 71, kLineStep = 26, kNoteStep = 20;
// A medal's metal, and its rim a shade deeper.
constexpr uint16_t kMedal[3][2] = {{rgb565(242, 196, 86), rgb565(181, 122, 18)},
                                   {rgb565(207, 213, 220), rgb565(143, 152, 163)},
                                   {rgb565(211, 154, 106), rgb565(154, 98, 51)}};

// Where the pill's top rests: the lane's.
int topOf(int height) { return height * kLaneTop / kHeight; }

// A tick, a cross or three dots, 18 px wide, its left at x, its middle on cy.
void paintMark(Raster& r, LowSign::Mark mark, int x, int cy, uint16_t ink) {
  auto at = [&](int dx, int dy) { return Point{(x + dx) * 16, (cy + dy) * 16}; };
  switch (mark) {
    case LowSign::Mark::kTick: {
      const Point v[] = {at(2, 0), at(7, 5), at(16, -6)};
      r.stroke16(v, 3, 3 * 16, ink);
      break;
    }
    case LowSign::Mark::kCross: {
      const Point a[] = {at(3, -6), at(15, 6)}, b[] = {at(15, -6), at(3, 6)};
      r.stroke16(a, 2, 3 * 16, ink);
      r.stroke16(b, 2, 3 * 16, ink);
      break;
    }
    case LowSign::Mark::kDots:
      for (int i = 0; i < 3; ++i) r.disk16((x + 3 + 6 * i) * 16, cy * 16, 40, ink);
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
      r.polygon16(v, 10, ink);
      break;
    }
    case LowSign::Mark::kRing:
      // Today's ring, full: a circle 18 px across, 4 px thick.
      r.disk16((x + 9) * 16 + 8, cy * 16 + 8, 9 * 16, ink);
      r.disk16((x + 9) * 16 + 8, cy * 16 + 8, 5 * 16, rgb565(kPillRgb));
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
  const int top = topOf(height), mark = sign.mark == LowSign::Mark::kNone ? 0 : kMarkWide + kMarkGap;
  const Font& small = nameFont();
  const bool noted = sign.note && *sign.note;
  const int one = kTall + (noted ? kNoteStep : 0);
  // The pill's bottom row sets how wide it may be, past the panel's corners.
  const auto inside = [&](int tall) {
    return width - 2 * (Surface::insetOf(width, height, corner, top, top + tall, kRadius) + kCornerGap +
                        (tall > one ? kTallPad : kPad));
  };
  // What's beside the words, in a font.
  const auto beside = [&](const Font& f) { return mark + (l.xp[0] ? kXpGap + stringWidth(f, l.xp) : 0); };
  l.h = one, l.lines = 1, l.large = stringWidth(kSign, folded) <= inside(one) - beside(kSign);
  const Font& f = l.large ? kSign : kLarge;
  const int room = inside(one) - beside(kLarge), dots = advanceOf(kLarge, kEllipsis);
  if (l.large || stringWidth(kLarge, folded) <= room) {
    std::strcpy(l.line[0], folded);
  } else if (sign.oneLine || noted) {
    // One line, cut where render::cutAt cuts it, ending "…".
    const int at = bytesOf(folded, cutAt(folded, columnsIn(kLarge, folded, room - dots)));
    std::memcpy(l.line[0], folded, size_t(at));
    std::memcpy(l.line[0] + at, "\xE2\x80\xA6", 4);
  } else {
    l.h = kTwoTall;
    const int whole = inside(l.h) - beside(kLarge), glyphs = glyphCount(folded);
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
    const bool whole = stringWidth(small, all) <= inside(one);
    const int most = columnsIn(small, all, inside(one) - advanceOf(small, kEllipsis));
    const int at = whole ? int(std::strlen(all)) : bytesOf(all, cutAt(all, most));
    std::memcpy(l.note, all, size_t(at));
    std::strcpy(l.note + at, whole ? "" : "\xE2\x80\xA6");
    widest = std::max(widest, stringWidth(small, l.note));
  }
  l.w = widest + 2 * (l.lines > 1 ? kTallPad : kPad);
  l.x = (width - l.w) / 2, l.y = top;
  return l;
}

int lowSignDrop(const LowSign& sign, int height) {
  const int most = height - topOf(height);
  int drop = 0;
  if (sign.ms < uint32_t(kLowSignRiseMs)) drop = most - most * ease(int(sign.ms), kLowSignRiseMs) / 1024;
  if (sign.leftMs >= 0 && sign.leftMs < kLowSignFallMs)
    drop = std::max(drop, most - most * ease(sign.leftMs, kLowSignFallMs) / 1024);
  return drop;
}

int lowSignStripAlpha(const LowSign& sign, int height) {
  const int most = height - topOf(height);
  return most > 0 ? std::max(0, 255 - 2 * 255 * (most - lowSignDrop(sign, height)) / most) : 0;
}

uint32_t lowSignKey(const LowSign& sign) {
  uint32_t h = 2166136261u;
  auto add = [&](const void* data, size_t n) {
    for (size_t i = 0; i < n; ++i) h = (h ^ static_cast<const uint8_t*>(data)[i]) * 16777619u;
  };
  if (sign.text) add(sign.text, std::strlen(sign.text));
  if (sign.note) add(sign.note, std::strlen(sign.note));
  // The height doesn't matter here: any drop but 0 changes as it moves.
  const int numbers[] = {int(sign.mark), int(sign.ink), lowSignDrop(sign, kHeight * 16), int(sign.oneLine), sign.xp};
  add(numbers, sizeof numbers);
  return h ? h : 1;
}

void paintLowSign(Surface& s, const LowSign& sign) {
  if (!s.pixels || !sign.shows()) return;
  const LowSignLayout l = lowSignLayout(s.width, s.height, s.corner, sign);
  const Font& f = l.large ? kSign : kLarge;
  Raster r{s};
  r.limit = s.height;
  const int y = l.y + lowSignDrop(sign, s.height);
  r.round(l.x, y, l.w, l.h, kRadius, rgb565(kPillRgb));
  // The words, their mark before them and their XP after, in the middle as a
  // group. Only the mark and the XP have a colour.
  const int linesTall = f.h + (l.lines - 1) * kLineStep;
  const int textTop = y + (l.h - (l.note[0] ? kNoteStep : 0) - linesTall) / 2;
  int x = l.x + (l.w - l.first) / 2;
  if (sign.mark != LowSign::Mark::kNone) {
    paintMark(r, sign.mark, x, textTop + linesTall / 2, sign.ink);
    x += kMarkWide + kMarkGap;
  }
  int right = x;
  for (int i = 0; i < l.lines; ++i) {
    // Two lines are centred, but beside a mark, which they start from.
    const int in = sign.mark == LowSign::Mark::kNone && !l.xp[0] ? (l.first - stringWidth(f, l.line[i])) / 2 : 0;
    right = std::max(right, text(r, f, x + in, textTop + i * kLineStep, l.line[i], rgb565(kEyeRgb)));
  }
  if (l.xp[0]) text(r, f, right + kXpGap, textTop + (linesTall - f.h) / 2, l.xp, rgb565(kXpRgb));
  if (l.note[0]) {
    const Font& small = nameFont();
    text(r, small, l.x + (l.w - stringWidth(small, l.note)) / 2, y + l.h - small.h - 7, l.note, rgb565(kNarrationRgb));
  }
}

}  // namespace render::gel
