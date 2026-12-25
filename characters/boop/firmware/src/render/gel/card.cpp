#include "render/gel/card.h"

#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <cstring>

#include "render/font.h"
#include "render/gel/frame.h"
#include "render/gel/lane.h"
#include "render/maths.h"
#include "render/palette.h"
#include "render/show.h"
#include "render/stream.h"

namespace render::gel {

namespace {
constexpr uint16_t kNoLane = rgb565(0x78, 0xa4, 0xc8), kWords = rgb565(232, 242, 250), kQuiet = rgb565(kNarrationRgb),
                   kCloseInk = rgb565(143, 166, 184), kFloor = rgb565(25, 59, 77), kTrack = rgb565(38, 48, 59);
constexpr uint16_t kGood = rgb565(0x5f, 0xae, 0x5a), kBad = rgb565(0xf0, 0x8a, 0x6c);
// The pictures' sides, as the floor's.
constexpr int kSide = 31;

int rows(const Surface& s, int y) { return s.height * y / 410; }

// How far up it is, 0 … 1000.
int upBy(const CardShow& c) {
  return ease1000(int(std::min<uint32_t>(c.ms, CardLayout::kRiseMs)) * 1000 / int(CardLayout::kRiseMs), 1000);
}

// Its title, and its grey line. The plan's are the step it's on and how far
// along that is, in the Mac's words for a status (Cards.shown).
const char* titleOf(const CardShow& c, char* room, size_t size) {
  switch (c.pic) {
    case 's': return c.headline;
    case 'c': return "Changes";
    case 'h': return "Helpers";
    case 'p':
      if (c.step && *c.step) return c.step;
      std::snprintf(room, size, "Step %d of %d", std::min(c.a + 1, c.b), c.b);
      return room;
    default: return c.text;
  }
}
const char* lineOf(const CardShow& c, char* room, size_t size) {
  if (c.pic != 'p') return c.pic ? "" : c.small;
  const int step = std::min(c.a + 1, c.b);
  if (c.left == CardShow::kNoLeft)
    std::snprintf(room, size, "%d of %d", step, c.b);
  else if (c.left == 0)
    std::snprintf(room, size, "%d of %d, any minute now", step, c.b);
  else
    std::snprintf(room, size, c.left < 0 ? "%d of %d, %d min over" : "%d of %d, about %d min left", step, c.b,
                  std::abs(c.left));
  return room;
}
// Beside the name, with the row at the foot: the step alone.
const char* besideOf(const CardShow& c, char* room, size_t size) {
  if (c.b < 1) return lineOf(c, room, size);
  std::snprintf(room, size, "%d of %d", c.pic ? std::min(c.a + 1, c.b) : c.a, c.b);
  return room;
}
}  // namespace

ScenePose cardPose(const Surface& s, const CardShow& c) {
  ScenePose p;
  p.on = c.on;
  if (!c.on) return p;
  if (!cardPictured(c)) {
    p.move.scale = 3440;  // its crown under the title
    return p;
  }
  // Small, on the floor at the right, looking at the picture.
  p.move.scale = 1130;
  p.move.dx16 = (s.width * 421 / 502 - s.width / 2) * 16;
  p.move.dy16 = (rows(s, CardLayout::kFloorY) - floorY(s)) * 16;
  p.gazeX = -500, p.gazeY = 300;
  return p;
}

Box cardBox(const Surface& s, const CardShow& c) {
  return {0, 0, s.width, c.scene || cardPictured(c) ? s.height * 4 / 5 : rows(s, 84)};
}

CardClose cardClose(const Surface& s) { return {s.width - rows(s, 58), rows(s, CardLayout::kNameY)}; }

bool cardCloseAt(const Surface& s, int x, int y) {
  const CardClose at = cardClose(s);
  // To the panel's corner.
  return x >= at.x - CardClose::kReach * 3 / 4 && y <= at.y + CardClose::kReach * 3 / 4;
}

void paintCardHead(Raster& r, const char* agent, const char* beside, const char* title, uint16_t lane, int dx) {
  const Surface& s = r.s;
  const CardClose x = cardClose(s);
  constexpr int kArm = CardClose::kArm, kGap = 12;
  if (agent) {
    r.line({x.x - kArm, x.y - kArm}, {x.x + kArm, x.y + kArm}, 3, kCloseInk);
    r.line({x.x - kArm, x.y + kArm}, {x.x + kArm, x.y - kArm}, 3, kCloseInk);
  }
  // Whose it is, clear of the x on both sides, so it stays in the middle.
  const Font& f = kLarge;
  const int top = x.y - f.h / 2, room = s.width - 2 * std::max(s.inset(top, top + f.h) + 6, s.width - x.x + 3 * kArm);
  // What's beside it only where both are whole.
  const bool more = agent && beside && *beside && stringWidth(f, agent) + kGap + stringWidth(f, beside) <= room;
  const int bw = more ? stringWidth(f, beside) + kGap : 0,
            name = agent ? std::min(stringWidth(f, agent), room - bw) : 0;
  const int left = (s.width - name - bw) / 2 + dx;
  if (agent) text(r, f, left, top, agent, lane, room - bw);
  if (more) text(r, f, left + name + kGap, top, beside, kQuiet);
  // The title: one too long for the sign's font is whole in the smaller one.
  const auto wide = [&](const Font& g) {
    const int y = rows(s, CardLayout::kTitleY) - g.h / 2;
    return s.width - 2 * (s.inset(y, y + g.h) + 6);
  };
  const Font& g = stringWidth(kSign, title) > wide(kSign) ? kLarge : kSign;
  const int tw = std::min(stringWidth(g, title), wide(g));
  text(r, g, (s.width - tw) / 2 + dx, rows(s, CardLayout::kTitleY) - g.h / 2, title, kWords, wide(g));
}

namespace {
// A show: the agent's picture, each run of a colour a row's span of pixels,
// the lane's colour its own; the title alone until the picture has come.
void paintShow(Raster& r, const CardShow& c, uint16_t lane, int dx) {
  if (!c.picture || !c.pictureBytes) return;
  const int px = (r.s.width - CardShow::kShowW) / 2 + dx, py = rows(r.s, CardLayout::kPictureTop);
  forEachShowRun(c.picture, c.pictureBytes, CardShow::kShowW, CardShow::kShowH, [&](int rx, int ry, int n, int colour) {
    const uint16_t ink = colour == kShowLane ? lane : kShowInk[colour];
    for (int i = 0; i < n; ++i) r.pixel(px + rx + i, py + ry, ink);
  });
  r.touch(px, py, px + CardShow::kShowW, py + CardShow::kShowH);
}

// The rows of a live picture, each this tall, from here down.
constexpr int kRowH = 40;
int rowsTop(const Surface& s) { return rows(s, 94); }

// The changes: a row a file, its name, a green bar for lines added and a
// red one for lines removed, to one scale, and the numbers.
void paintChanges(Raster& r, const CardShow& c, int dx) {
  // Only what there is: "-0" says nothing.
  char n[CardShow::kRows][24];
  int most = 1, nums = 0;
  for (int i = 0; i < c.rows; ++i) {
    most = std::max(most, c.added[i] + c.removed[i]);
    if (c.added[i] && c.removed[i])
      std::snprintf(n[i], sizeof n[i], "+%d -%d", c.added[i], c.removed[i]);
    else
      std::snprintf(n[i], sizeof n[i], "%c%d", c.removed[i] ? '-' : '+', c.removed[i] ? c.removed[i] : c.added[i]);
    nums = std::max(nums, stringWidth(kLarge, n[i]));
  }
  // The bars have what the names and the widest numbers leave, and a line or
  // two still shows as one.
  constexpr int kName = 160, kGap = 14, kLeast = 6;
  const int x = kSide + dx, barRoom = r.s.width - 2 * kSide - kName - nums - kGap - 3;
  const auto bar = [&](int lines) { return lines ? std::max(kLeast, lines * barRoom / most) : 0; };
  for (int i = 0; i < c.rows; ++i) {
    const int cy = rowsTop(r.s) + i * kRowH + kRowH / 2, ry = cy - kLarge.h / 2;
    text(r, kLarge, x, ry, c.file[i], kWords, kName - 12);
    int end = x + kName;
    if (const int add = std::min(bar(c.added[i]), barRoom - (c.removed[i] ? kLeast : 0))) {
      r.round(end, cy - 9, add, 18, std::min(5, add / 2), kGood);
      end += add + (c.removed[i] ? 3 : 0);
    }
    if (const int cut = std::min(bar(c.removed[i]), x + kName + barRoom + 3 - end)) {
      r.round(end, cy - 9, cut, 18, std::min(5, cut / 2), kBad);
      end += cut;
    }
    text(r, kLarge, end + kGap, ry, n[i], kQuiet);
  }
}

// The helpers: a row each, its job in the agent's words, and at its left
// three dots that hop in turn while it works, or a tick once it's done.
void paintHelpers(Raster& r, const CardShow& c, uint16_t ink, int dx) {
  constexpr int kMark = 52;
  const int x = kSide + 24 + dx, count = std::min(c.rows, CardShow::kRows);
  for (int i = 0; i < count; ++i) {
    const int cy = rowsTop(r.s) + i * kRowH + kRowH / 2;
    const bool done = c.added[i];
    if (done) {
      // Two strokes of disks: down to the foot, then up.
      for (int k = 0; k <= 7; ++k) r.disk(x + 6 + k, cy + k, 2, kGood);
      for (int k = 0; k <= 15; ++k) r.disk(x + 13 + k, cy + 7 - k, 2, kGood);
    } else {
      for (int k = 0; k < 3; ++k) {
        // Each hops for a quarter of the round, a row's a little later.
        const int at = int((c.ms + uint32_t(1200 - k * 160 - i * 90)) % 1200);
        const int up = at < 300 ? 8 * (150 * 150 - (at - 150) * (at - 150)) / (150 * 150) : 0;
        r.disk(x + 5 + k * 13, cy + 3 - up, 4, ink);
      }
    }
    text(r, kLarge, x + kMark, cy - kLarge.h / 2, c.file[i], done ? kQuiet : kWords,
         r.s.width - 2 * kSide - 24 - kMark);
  }
}
}  // namespace

bool sameCard(const CardShow& a, const CardShow& b) {
  return a.slot == b.slot && a.index == b.index && a.pic == b.pic && a.sceneId == b.sceneId && !a.scene == !b.scene &&
         a.result == b.result && !std::strcmp(a.headline, b.headline);
}

void CardKept::keep(const CardShow& c) {
  card = c;
  const auto own = [](char* to, size_t size, const char*& from) {
    std::snprintf(to, size, "%s", from ? from : "");
    from = to;
  };
  own(text, sizeof text, card.text), own(small, sizeof small, card.small), own(agent, sizeof agent, card.agent);
  own(headline, sizeof headline, card.headline), own(step, sizeof step, card.step);
  own(next, sizeof next, card.next);
  for (int i = 0; i < CardShow::kRows; ++i) own(file[i], sizeof file[i], card.file[i]);
}

void paintCard(Surface& s, const CardShow& c, bool row, int dx) {
  if (!s.pixels || !c.on) return;
  Raster r{s};
  // Sliding in as you switch agents (switchDx): faded by how far off it is.
  r.fade = upBy(c) * c.shows / 1000 * (2 * kSwitchPx - std::min(std::abs(dx), kSwitchPx)) / (2 * kSwitchPx);
  const uint16_t lane = laneInkOr(c.slot, kNoLane);
  char title[32], line[48];
  const int whole = r.fade;
  if (pressedItem() == Face::kPressCard) r.fade = whole * kPressedDim / 255;
  // Leaving with no name of its own (paintFrame): the top line is back there.
  paintCardHead(r,
                !c.agent && c.shows < 255 ? nullptr
                : c.agent && *c.agent     ? c.agent
                                          : "agent",
                row ? besideOf(c, line, sizeof line) : nullptr, titleOf(c, title, sizeof title), lane, dx);
  r.fade = whole;
  if (!cardPictured(c)) return;
  if (c.pic == 's')
    paintShow(r, c, lane, dx);
  else if (c.pic == 'c')
    paintChanges(r, c, dx);
  else
    paintHelpers(r, c, lane, dx);
}

void paintCardFloor(Surface& s, const CardShow& c) {
  Raster r{s};
  r.fade = upBy(c) * c.shows / 1000;
  r.round(kSide, rows(s, CardLayout::kFloorY) - 3, s.width - 2 * kSide, 6, 3, kFloor);
}

bool cardHasFoot(const CardShow& c) { return c.on && !c.scene && !cardPictured(c) && c.b > 0; }

void paintCardFoot(Surface& s, const CardShow& c) {
  Raster r{s};
  r.limit = s.height;
  r.fade = upBy(c) * c.shows / 1000;
  // Its step's bar and those before it in the agent's colour.
  constexpr int kWide = 42, kTall = 7, kGap = 10, kRoom = 370;
  const int steps = std::max(1, c.b), n = std::min(steps, 12);
  // Past twelve steps a bar stands for more than one, and the last only
  // lights at the end.
  const int on = std::clamp(c.pic ? c.a + 1 : c.a, 0, steps) * n / steps;
  const int w = std::min(kWide, (kRoom - kGap * (n - 1)) / n), x = (s.width - n * w - (n - 1) * kGap) / 2;
  const uint16_t ink = laneInkOr(c.slot, kNoLane);
  for (int i = 0; i < n; ++i)
    r.round(x + i * (w + kGap), rows(s, CardLayout::kBarsY) - kTall / 2, w, kTall, 3, i < on ? ink : kTrack);
  char room[48];
  const char* line = lineOf(c, room, sizeof room);
  const int y = rows(s, CardLayout::kFootY) - kLarge.h / 2, tw = stringWidth(kLarge, line);
  text(r, kLarge, (s.width - tw) / 2, y, line, kQuiet);
}

uint32_t cardFootKey(const CardShow& c) {
  uint32_t key = 2166136261u;
  char room[48];
  for (const char* p = lineOf(c, room, sizeof room); *p; ++p) key = (key ^ uint8_t(*p)) * 16777619u;
  for (const int v : {upBy(c), c.shows, c.a, c.b, c.slot}) key = (key ^ uint32_t(v)) * 16777619u;
  return key | 1;
}

}  // namespace render::gel
