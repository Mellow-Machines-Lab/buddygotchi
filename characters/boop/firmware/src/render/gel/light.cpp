#include "render/gel/light.h"
#include "render/gel/fixed.h"
#include "render/stream.h"
#include <algorithm>
#include <array>
namespace render::gel {
namespace {
// The big one's strength at its middle, in 1/256ths of the lane's ink.
constexpr int kStrength = 166;
// The big pool, px of the AMOLED's 502 × 410: its middle's row, how far it
// reaches to a side, up and down; it ends above the lane's rows. And the
// rows its foot is lit in.
// The longest desk lit, px.
constexpr int kMostDesk = 502;
constexpr int kMiddleRow = 299, kAcross = 222, kUp = 34, kDown = 27, kFootTop = 268, kFootRows = 38;

// An ink's channels at the panel's own steps, in 1/256ths.
struct Ink {
  int r = 0, g = 0, b = 0;
  bool operator==(const Ink& o) const { return r == o.r && g == o.g && b == o.b; }
  bool dark() const { return !r && !g && !b; }
};
Ink inkOf(int slot, int strength) {
  const uint16_t c = laneInkOr(slot, 0);
  return {(c >> 11) * strength, (c >> 5 & 63) * strength, (c & 31) * strength};
}

// Where between two steps of a channel each pixel of a 4 × 4 tile turns to
// the upper one, in 1/256ths.
constexpr uint8_t kTile[16] = {8, 136, 40, 168, 200, 72, 232, 104, 56, 184, 24, 152, 248, 120, 216, 88};
inline int tileAt(int x, int y) { return (y & 3) << 2 | (x & 3); }

// How bright a pool is, 0 to 64, by its squared distance from the middle in
// 64ths of the squared radius: smooth at both ends.
constexpr int kLevels = 64;
constexpr std::array<uint8_t, kLevels + 1> makePool() {
  std::array<uint8_t, kLevels + 1> pool{};
  for (int i = 0; i <= kLevels; ++i) {
    const int in = kLevels - i;  // (1 - d²), and its square and cube
    pool[size_t(i)] = uint8_t((in * in * in * 55 / kLevels + in * in * 45) / (100 * kLevels));
  }
  return pool;
}
constexpr auto kPool = makePool();

// `ink` at `level` on a tile's pixel.
inline uint16_t lit(const Ink& ink, int level, int tile) {
  const int up = kTile[tile];
  return uint16_t((ink.r * level / kLevels + up) >> 8 << 11 | (ink.g * level / kLevels + up) >> 8 << 5 |
                  (ink.b * level / kLevels + up) >> 8);
}
// Two inks a channel at a time: the brighter, and the sum.
inline uint16_t brighter(uint16_t a, uint16_t b) {
  return uint16_t(std::max(a & 0xF800, b & 0xF800) | std::max(a & 0x07E0, b & 0x07E0) | std::max(a & 31, b & 31));
}
// The sum with its channels spread over 32 bits, room above each for its
// carry, which fills the channel.
inline uint16_t sum(uint16_t a, uint16_t b) {
  constexpr uint32_t kSpread = 0x07E0F81F, kCarry = 0x08010020;
  const uint32_t v = ((a | uint32_t(a) << 16) & kSpread) + ((b | uint32_t(b) << 16) & kSpread), over = v & kCarry;
  const uint32_t full = (v | (over - (over >> 5)) | (over >> 6 & 0x00200000)) & kSpread;
  return uint16_t(full | full >> 16);
}

// The big one's now, on its way from one ink to another, black for none;
// and that ink at every level on every pixel of a tile.
struct Light {
  Ink from, to, now;
  int slot = -1;
  uint32_t at = 0;
  Ink made;
  uint16_t inks[kLevels + 1][16] = {};
};
Light big;

const uint16_t (&inks()) [kLevels + 1][16] {
  if (!(big.made == big.now)) {
    for (int level = 0; level <= kLevels; ++level)
      for (int tile = 0; tile < 16; ++tile) big.inks[level][tile] = level ? lit(big.now, level, tile) : 0;
    big.made = big.now;
  }
  return big.inks;
}
}  // namespace

void noteLight(int slot, uint32_t now) {
  if (slot < 0 || slot >= Stream::kSlots) slot = -1;
  if (slot != big.slot) big.from = big.now, big.to = inkOf(slot, kStrength), big.slot = slot, big.at = now;
  const uint32_t age = now - big.at;
  if (age >= kLightMs) {
    big.now = big.to;
    return;
  }
  const int u = int(age * 1024 / kLightMs), k = int(int64_t(u) * u * (3 * 1024 - 2 * u) >> 20);
  const auto mix = [&](int a, int b) { return a + (b - a) * k / 1024; };
  big.now = {mix(big.from.r, big.to.r), mix(big.from.g, big.to.g), mix(big.from.b, big.to.b)};
}

void resetLight() { big = {}; }

// Where the body is in a row of its written span: its first pixel that
// isn't black and past its last, or nothing.
struct Extent {
  int from = 0, to = 0;
};
GEL_HOT static Extent bodyIn(const Surface& s, int y) {
  if (y < 0 || y >= s.height || y >= Surface::kTrackedRows) return {};
  const uint16_t* row = s.pixels + y * s.width;
  int from = s.written[size_t(y)].first, to = s.written[size_t(y)].last;
  while (from < to && !row[from]) ++from;
  while (to > from && !row[to - 1]) --to;
  return {from, to};
}

// Its pixels are many and each frame's, so a row's distances are stepped,
// not worked out, and the body is only read where the light meets it.
bool readyLight() { return !big.now.dark() && (inks(), true); }

GEL_HOT void lightRows(Surface& s, int from, int to) {
  const auto& ink = big.inks;
  const int w = s.width, h = s.height, middle = h * kMiddleRow / 410, across = std::max(1, w * kAcross / 502),
            up = std::max(1, h * kUp / 410), down = std::max(1, h * kDown / 410), footTop = h * kFootTop / 410,
            footRows = std::max(1, h * kFootRows / 410), footAcross = std::max(1, w * 190 / 502);
  // Distances squared, the pool's radius squared being kOne, x in half
  // pixels from the middle.
  constexpr int kOne = 1 << 26;
  const int perX = kOne / (4 * across * across), perFoot = kOne / (4 * footAcross * footAcross);
  from = std::max(from, middle - up), to = std::min({to, middle + down, h * 4 / 5});
  if (from >= to) return;
  Extent body = bodyIn(s, from);
  for (int y = from; y < to; ++y) {
    const Extent here = body;
    body = bodyIn(s, y + 1);
    const int dy = y - middle, r = dy < 0 ? up : down, dy2 = dy * dy * 4096 / (r * r) << 14;
    if (dy2 >= kOne) continue;
    uint16_t* row = s.pixels + y * w;
    const int tiles = tileAt(0, y);
    int first = w, last = 0;
    // On the ground and on the body's edge, the brighter of the two.
    const auto ground = [&](int from, int to, bool black) __attribute__((always_inline)) {
      const int dx = 2 * from + 1 - w;
      int d2 = dx * dx * perX + dy2, step = (4 * dx + 4) * perX;
      for (int x = from; x < to; ++x, d2 += step, step += 8 * perX) {
        if (d2 >= kOne) continue;
        const uint16_t light = ink[kPool[size_t(d2 >> 20)]][tiles | (x & 3)];
        if (!light) continue;
        row[x] = black ? light : brighter(row[x], light);
        if (x < first) first = x;
        last = x + 1;
      }
    };
    const int x0 = std::max(0, w / 2 - across), x1 = std::min(w, w / 2 + across + 1);
    if (here.from >= here.to) {
      ground(x0, x1, true);
    } else {
      // The body's inside: past its edge pixel at either side, and with the
      // body under it too.
      const int from = std::max(here.from + 1, body.from),
                to = std::max(from, body.from < body.to ? std::min(here.to - 1, body.to) : from);
      ground(x0, here.from, true);
      ground(std::max(x0, here.from), std::min(x1, from), false);
      ground(std::max(x0, to), std::min(x1, here.to), false);
      ground(here.to, x1, true);
      // On the foot, brighter to its bottom.
      const int in = std::clamp(y - footTop, 0, footRows), foot = kLevels * in * in / (footRows * footRows) / 2;
      if (foot) {
        const int a = std::max(from, w / 2 - footAcross), b = std::min(to, w / 2 + footAcross), dx = 2 * a + 1 - w;
        int side = kOne - dx * dx * perFoot, step = (4 * dx + 4) * perFoot;
        for (int x = a; x < b; ++x, side -= step, step += 8 * perFoot)
          if (side > 0) row[x] = sum(row[x], ink[foot * (side >> 14) >> 12][tiles | (x & 3)]);
      }
    }
    if (first < last) s.touch(first, y, last, y + 1);
  }
}

GEL_HOT void lightDesk(Surface& s, int x0, int y0, int x1, int y1, int alpha) {
  if (!s.pixels || big.now.dark() || alpha <= 0) return;
  const auto& ink = inks();
  x0 = std::max(0, x0), x1 = std::min({s.width, x1, x0 + kMostDesk}), y0 = std::max(0, y0), y1 = std::min(s.height, y1);
  const int middle = (x0 + x1) / 2, half = std::max(1, (x1 - x0) / 2), top = y0 + std::max(1, (y1 - y0) / 4);
  // Its levels along the desk, worked out once for all its rows.
  uint8_t levels[kMostDesk];
  const int per = (kLevels << 16) / (half * half), strength = std::min(alpha, 255) * 257 + 1;
  for (int x = x0; x < x1; ++x) {
    const int dx = x - middle;
    levels[x - x0] = uint8_t(std::max(0, (kLevels - (dx * dx * per >> 16)) * strength >> 16));
  }
  // Its top edge catches the most.
  for (int y = y0; y < y1; ++y) {
    uint16_t* row = s.pixels + y * s.width;
    const int tiles = tileAt(0, y);
    for (int x = x0; x < x1; ++x) {
      const int level = y < top ? levels[x - x0] : levels[x - x0] * 5 >> 3;
      if (level && row[x]) row[x] = sum(row[x], ink[level][tiles | (x & 3)]);
    }
  }
}

void lightMini(Surface& s, int x, int y, int w, int h, const uint16_t* sprite, int slot, int alpha, uint16_t ground,
               const Box& clip) {
  if (!s.pixels || !sprite || slot < 0 || slot >= Stream::kSlots || alpha <= 2) return;
  const Ink ink = inkOf(slot, alpha);
  const auto u = [&](int px) { return std::max(1, h * px / 44); };
  const int side = u(kMiniLightSide), top = y + h - u(20), middle = y + h - u(5), across = w / 2 + side, up = u(17),
            down = u(10);
  const auto body = [&](int sx, int sy) { return sx >= 0 && sy >= 0 && sx < w && sy < h && sprite[sy * w + sx]; };
  const int x0 = std::max({0, clip.x0, x - side}), x1 = std::min({s.width, clip.x1, x + w + side});
  const int y0 = std::max({0, clip.y0, top}), y1 = std::min({s.height, clip.y1, y + h + u(kMiniLightLow)});
  const int perX = (1024 << 12) / (across * across);
  for (int py = y0; py < y1; ++py) {
    const int dy = py - middle, r = dy < 0 ? up : down, dy2 = dy * dy * 4096 / (r * r);
    const int rise = py - top, foot = std::min(kLevels, kLevels * 4 / 5 * rise * rise / (u(18) * u(18)));
    int first = x1, last = x0;
    for (int px = x0; px < x1; ++px) {
      const int sx = px - x, sy = py - y, dx = 2 * sx + 1 - w, dx2 = dx * dx * perX >> 12;
      uint16_t& p = s.pixels[py * s.width + px];
      const uint16_t was = p;
      const bool on = body(sx, sy);
      if (on && body(sx - 1, sy) && body(sx + 1, sy) && body(sx, sy + 1)) {
        if (dx2 < 4096) p = sum(p, lit(ink, foot * (4096 - dx2) / 4096, tileAt(px, py)));
      } else {
        // Its ground or its edge, never a capsule's rim beside it.
        if ((!on && p && p != ground) || dx2 + dy2 >= 4096) continue;
        p = brighter(p, lit(ink, std::min(kLevels, kPool[size_t((dx2 + dy2) >> 6)] * 3 / 2), tileAt(px, py)));
      }
      if (p != was) first = std::min(first, px), last = px + 1;
    }
    if (first < last) s.touch(first, py, last, py + 1);
  }
}
}  // namespace render::gel
