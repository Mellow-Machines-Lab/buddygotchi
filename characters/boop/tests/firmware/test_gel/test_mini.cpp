// Small Boops (render/gel/mini.h): each the real body and face drawn small,
// kept as a sprite. Drawing one leaves the panel's body as it was (its
// sizes, its mesh for the finger, its two cores' share); each pose is
// whole in its box, an oval, and unlike the others; each pose's pictures
// are drawn once, one a frame at most, and a sprite steps through them at
// its pose's pace; a sprite's version changes with its pixels; and painting
// one records just what it writes.
#include <unity.h>

#include <algorithm>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <string>
#include <vector>

#include "render/gel/engine.h"
#include "render/gel/light.h"
#include "render/gel/mini.h"
#include "render/gel/painter.h"
#include "render/helper.h"
#include "render/stream.h"

using namespace render;
using namespace render::gel;

extern bool allocCounting;
extern long allocCount;

namespace {

constexpr MiniPose kAll[] = {MiniPose::kWorking, MiniPose::kAsking, MiniPose::kDone,
                             MiniPose::kFailed,  MiniPose::kIdle,   MiniPose::kWaiting};
constexpr const char* kNames[] = {"working", "asking", "done", "failed", "idle", "waiting"};

struct Panel {
  static constexpr int kW = 502, kH = 410;
  std::vector<uint16_t> px = std::vector<uint16_t>(kW * kH);
  Surface s{kW, kH, px.data()};
  Panel() { s.corner = 110; }
};

// A clean surface, its books empty, as a frame's after its clear.
struct Blank {
  int w, h;
  std::vector<uint16_t> px;
  Surface s;
  Blank(int width, int height) : w(width), h(height), px(size_t(width) * height), s{width, height, px.data()} {
    s.invalid = false;
  }
};

// Slot 0 shows `pose` alone, drawn at `now`.
void showOne(const Surface& panel, MiniPose pose, uint32_t now) {
  // A pose change is drawn first, whatever the time: so from another.
  const MiniPose other = pose == MiniPose::kIdle ? MiniPose::kWorking : MiniPose::kIdle;
  tendMinis(panel, &other, 1, now);
  TEST_ASSERT_EQUAL_INT(1, tendMinis(panel, &pose, 1, now));
}

// Slot 0's sprite as painted on a blank box its size.
std::vector<uint16_t> spriteOf(const Surface& panel) {
  int w = 0, h = 0;
  miniSize(panel, w, h);
  Blank b(w, h);
  paintMini(b.s, 0, 0, 0);
  return b.px;
}

// A panel of another size first, so the sprites are made afresh, with no
// pictures kept.
void freshMinis(const Surface& panel) {
  std::vector<uint16_t> px(320 * 240);
  Surface other{320, 240, px.data()};
  const MiniPose pose = MiniPose::kIdle;
  tendMinis(other, &pose, 1, 0);
  tendMinis(panel, &pose, 0, 0);
}

struct Bounds {
  int x0 = 1 << 30, y0 = 1 << 30, x1 = -1, y1 = -1;
  bool empty() const { return x1 < 0; }
};
Bounds inked(const uint16_t* px, int w, int h, Box within = {0, 0, 1 << 30, 1 << 30}) {
  Bounds b;
  for (int y = std::max(0, within.y0); y < std::min(h, within.y1); ++y)
    for (int x = std::max(0, within.x0); x < std::min(w, within.x1); ++x)
      if (px[y * w + x])
        b.x0 = std::min(b.x0, x), b.y0 = std::min(b.y0, y), b.x1 = std::max(b.x1, x), b.y1 = std::max(b.y1, y);
  return b;
}

std::vector<uint8_t> bodyMap(int step) {
  std::vector<uint8_t> at;
  for (int y = 0; y < Panel::kH * 16; y += step * 16)
    for (int x = 0; x < Panel::kW * 16; x += step * 16) at.push_back(bodyAt(x, y, 0));
  return at;
}

int starts = 0;
uint32_t helperClock = 0;

}  // namespace

// Run first in the suite: a small Boop drawn before the panel's body has
// been chooses none of its sizes, which the panel's surface must.
void test_a_mini_drawn_first_chooses_no_sizes() {
  Panel p;
  const int before = sizedFor();
  showOne(p.s, MiniPose::kWorking, 0);
  TEST_ASSERT_EQUAL_INT(before, sizedFor());
  PaintControls c;
  paint(p.s, c);
  TEST_ASSERT_EQUAL_INT(before ? before : Panel::kH, sizedFor());
}

void test_a_mini_leaves_the_panels_body_as_it_was() {
  Panel a, b;
  PaintControls c;
  c.lean = 700, c.squash = 300;
  paint(a.s, c);
  const auto map = bodyMap(6);
  for (int i = 0; i < 5; ++i) showOne(a.s, kAll[i], 1000u * i);
  // The finger still finds the panel's body, not a small one.
  TEST_ASSERT_TRUE(map == bodyMap(6));
  // And it draws the same pixels after as before.
  paint(b.s, c);
  TEST_ASSERT_EQUAL_MEMORY(a.px.data(), b.px.data(), a.s.bytes());
}

void test_a_mini_draws_on_one_core() {
  Panel p;
  PaintControls c;
  render::helper = {[](void (*job)(void*), void* arg) { ++starts, job(arg); }, [] {},
                    [] { return helperClock += helperClock % 3 ? 7 : 1; }};
  paint(p.s, c);
  TEST_ASSERT_TRUE(starts > 0);
  starts = 0;
  for (int i = 0; i < 5; ++i) showOne(p.s, kAll[i], 500u * i);
  render::helper = {};
  TEST_ASSERT_EQUAL_INT(0, starts);
}

// Every pose, at every step of its loop and its fidgets: the body and face whole inside the
// box, well above where the body's drawing stops, an oval in proportion,
// and a black frame round it on the row.
void test_each_pose_is_whole_in_its_box() {
  Panel p;
  int w = 0, h = 0;
  miniSize(p.s, w, h);
  TEST_ASSERT_INT_WITHIN(1, 58, w);
  TEST_ASSERT_INT_WITHIN(1, 44, h);
  freshMinis(p.s);
  for (int i = 0; i < 5; ++i) {
    MiniPose pose = kAll[i];
    showOne(p.s, pose, 0);
    // Rounds enough for every fidget: four rounds hold one, of four at most.
    const uint32_t stepMs = pose == MiniPose::kIdle ? 400 : pose == MiniPose::kWorking ? 140 : 100;
    for (uint32_t now = 0; now < 1500 * stepMs; now += stepMs) {
      tendMinis(p.s, &pose, 1, now);
      Box cut;
      const Surface* scratch = miniScratch(cut);
      TEST_ASSERT_NOT_NULL(scratch);
      const Bounds all = inked(scratch->pixels, scratch->width, scratch->height);
      const Bounds in = inked(scratch->pixels, scratch->width, scratch->height, cut);
      char msg[96];
      snprintf(msg, sizeof msg, "%s at %u ms: ink (%d,%d)-(%d,%d), cut (%d,%d)-(%d,%d)", kNames[i], unsigned(now),
               all.x0, all.y0, all.x1, all.y1, cut.x0, cut.y0, cut.x1, cut.y1);
      TEST_ASSERT_FALSE_MESSAGE(all.empty(), msg);
      TEST_ASSERT_TRUE_MESSAGE(all.x0 == in.x0 && all.y0 == in.y0 && all.x1 == in.x1 && all.y1 == in.y1, msg);
      TEST_ASSERT_TRUE_MESSAGE(all.y1 < scratch->height * 4 / 5 - 1, msg);
      TEST_ASSERT_TRUE_MESSAGE(in.x0 > cut.x0 && in.x1 < cut.x1 - 1 && in.y0 > cut.y0, msg);
      const int across = all.x1 - all.x0 + 1, tall = all.y1 - all.y0 + 1;
      snprintf(msg + strlen(msg), sizeof msg - strlen(msg), " %dx%d", across, tall);
      TEST_ASSERT_TRUE_MESSAGE(across * 100 >= tall * 105 && across * 100 <= tall * 150, msg);
    }
  }
}

void test_the_poses_differ() {
  Panel p;
  std::vector<std::vector<uint16_t>> sprites;
  for (MiniPose pose : kAll) {
    showOne(p.s, pose, 0);
    sprites.push_back(spriteOf(p.s));
  }
  for (size_t i = 0; i < sprites.size(); ++i)
    for (size_t j = i + 1; j < sprites.size(); ++j) {
      int diffs = 0;
      for (size_t k = 0; k < sprites[i].size(); ++k) diffs += sprites[i][k] != sprites[j][k];
      char msg[64];
      snprintf(msg, sizeof msg, "%s against %s: %d pixels differ", kNames[i], kNames[j], diffs);
      TEST_ASSERT_TRUE_MESSAGE(diffs > int(sprites[i].size()) / 20, msg);
    }
}

// Eight slots of five poses, a frame every 16 ms, from no pictures kept:
// one picture drawn a frame at most, never a burst; each slot shows its
// pose once that pose has a picture, so all eight by the fifth frame; every
// step of the five loops and the five fidgets drawn once, 144 pictures, and
// never again; then
// each slot steps at its pose's pace, for nothing.
void test_one_picture_a_frame_then_steps_cost_nothing() {
  Panel p;
  freshMinis(p.s);
  const MiniPose poses[kMinis] = {MiniPose::kWorking, MiniPose::kWorking, MiniPose::kAsking,  MiniPose::kDone,
                                  MiniPose::kFailed,  MiniPose::kIdle,    MiniPose::kWorking, MiniPose::kAsking};
  const int ms[5] = {140, 100, 300, 300, 400};
  const uint32_t first = miniPicturesDrawn();
  uint32_t now = 100000;
  for (int frame = 0; frame < 180; ++frame, now += 16) {
    const uint32_t before = miniPicturesDrawn();
    tendMinis(p.s, poses, kMinis, now);
    TEST_ASSERT_TRUE(miniPicturesDrawn() - before <= 1);
    if (frame == 4)
      for (int i = 0; i < kMinis; ++i) TEST_ASSERT_NOT_EQUAL_UINT32(0, miniVersion(i));
  }
  TEST_ASSERT_EQUAL_UINT32(144, miniPicturesDrawn() - first);
  int changed[kMinis] = {};
  uint32_t versions[kMinis];
  for (int i = 0; i < kMinis; ++i) versions[i] = miniVersion(i);
  for (const uint32_t end = now + 4000; now < end; now += 16) {
    const int n = tendMinis(p.s, poses, kMinis, now);
    int moved = 0;
    for (int i = 0; i < kMinis; ++i)
      if (versions[i] != miniVersion(i)) ++moved, ++changed[i], versions[i] = miniVersion(i);
    TEST_ASSERT_EQUAL_INT(moved, n);
  }
  TEST_ASSERT_EQUAL_UINT32(144, miniPicturesDrawn() - first);
  for (int i = 0; i < kMinis; ++i) {
    char msg[64];
    snprintf(msg, sizeof msg, "slot %d changed %d times in 4 s", i, changed[i]);
    TEST_ASSERT_TRUE_MESSAGE(changed[i] <= 4000 / ms[int(poses[i])] + 2, msg);
    TEST_ASSERT_TRUE_MESSAGE(changed[i] >= 4000 / ms[int(poses[i])] / 2, msg);
  }
  // One pose changed: shown at once, its picture kept.
  MiniPose other[kMinis];
  std::copy(poses, poses + kMinis, other);
  other[5] = MiniPose::kDone;
  const uint32_t was = miniVersion(5);
  TEST_ASSERT_TRUE(tendMinis(p.s, other, kMinis, now) >= 1);
  TEST_ASSERT_NOT_EQUAL_UINT32(was, miniVersion(5));
  TEST_ASSERT_EQUAL_UINT32(144, miniPicturesDrawn() - first);
}

// Unseen (the row covered), the small Boops hold still: no step is shown,
// however long, and none drawn ahead; a pose that changes is shown still,
// so the row is right when it shows again, and seen once more they step.
void test_unseen_sprites_hold_still() {
  Panel p;
  freshMinis(p.s);
  MiniPose poses[kMinis] = {MiniPose::kWorking, MiniPose::kAsking, MiniPose::kDone, MiniPose::kIdle};
  for (int k = 0; k < 4; ++k) tendMinis(p.s, poses, 4, 1000 + k);
  uint32_t versions[4];
  for (int i = 0; i < 4; ++i) versions[i] = miniVersion(i);
  const uint32_t drawn = miniPicturesDrawn();
  for (uint32_t now = 2000; now < 6000; now += 16) TEST_ASSERT_EQUAL_INT(0, tendMinis(p.s, poses, 4, now, false));
  for (int i = 0; i < 4; ++i) TEST_ASSERT_EQUAL_UINT32(versions[i], miniVersion(i));
  TEST_ASSERT_EQUAL_UINT32(drawn, miniPicturesDrawn());
  poses[1] = MiniPose::kFailed;
  TEST_ASSERT_EQUAL_INT(1, tendMinis(p.s, poses, 4, 6000, false));
  TEST_ASSERT_NOT_EQUAL_UINT32(versions[1], miniVersion(1));
  int stepped = 0;
  for (uint32_t now = 6016; now < 7000; now += 16) stepped += tendMinis(p.s, poses, 4, now);
  TEST_ASSERT_TRUE(stepped > 0);
}

// A version changes when a sprite's pixels change, and only then; a new
// pose always changes it.
void test_a_version_follows_the_pixels() {
  Panel p;
  MiniPose pose = MiniPose::kIdle;
  showOne(p.s, MiniPose::kWorking, 0);
  uint32_t version = miniVersion(0);
  TEST_ASSERT_NOT_EQUAL_UINT32(0, version);
  showOne(p.s, pose, 0);
  TEST_ASSERT_NOT_EQUAL_UINT32(version, miniVersion(0));
  version = miniVersion(0);
  auto pixels = spriteOf(p.s);
  int changes = 0;
  for (uint32_t now = 0; now < 8000; now += 16) {
    if (tendMinis(p.s, &pose, 1, now) == 0) {
      TEST_ASSERT_EQUAL_UINT32(version, miniVersion(0));
      continue;
    }
    auto next = spriteOf(p.s);
    TEST_ASSERT_EQUAL_INT(next != pixels, miniVersion(0) != version);
    changes += next != pixels;
    pixels = std::move(next);
    version = miniVersion(0);
  }
  TEST_ASSERT_TRUE(changes > 4);  // it breathes
}

// Working ones fidget, each at its own times: watched side by side over two
// minutes, every one leaves its typing now and then, most of the time it
// types, and no two do the same things at the same time throughout.
void test_working_ones_fidget_each_at_its_own_time() {
  Panel p;
  freshMinis(p.s);
  constexpr int kSlots = 4, kStep = 140, kRound = 28;
  const MiniPose poses[kSlots] = {MiniPose::kWorking, MiniPose::kWorking, MiniPose::kWorking, MiniPose::kWorking};
  uint32_t now = 0;
  for (; now < 180 * 16; now += 16) tendMinis(p.s, poses, kSlots, now);
  // Which rounds each fidgets in: its picture a quarter round in isn't the
  // one it shows there most.
  constexpr int kRounds = 32;
  std::vector<uint32_t> at[kSlots];
  for (int round = 1; round <= kRounds; ++round)
    for (int i = 0; i < kSlots; ++i) {
      const uint32_t when = uint32_t(round * kRound + 5) * kStep + 20 - uint32_t(i) * 370;
      for (int k = 0; k < 4; ++k) tendMinis(p.s, poses, kSlots, when);
      at[i].push_back(miniVersion(i));
    }
  std::vector<std::vector<bool>> fidgets;
  for (int i = 0; i < kSlots; ++i) {
    std::vector<uint32_t> sorted = at[i];
    std::sort(sorted.begin(), sorted.end());
    uint32_t usual = 0;
    long most = 0;
    for (uint32_t v : sorted) {
      const long n = std::count(sorted.begin(), sorted.end(), v);
      if (n > most) most = n, usual = v;
    }
    std::vector<bool> f;
    for (uint32_t v : at[i]) f.push_back(v != usual);
    const long n = std::count(f.begin(), f.end(), true);
    TEST_ASSERT_TRUE(n >= kRounds / 8 && n <= kRounds * 3 / 8);
    for (int r = 1; r < kRounds; ++r) TEST_ASSERT_FALSE(f[r] && f[r - 1]);
    for (const auto& other : fidgets) TEST_ASSERT_TRUE(other != f);
    fidgets.push_back(f);
  }
}

// Every agent's small Boop is the buddy's own colour; its light, under it, is
// its lane's, no two alike. No lane, no light. It stays in the box a kept
// row draws again (kMiniLightSide, kMiniLightLow), leaves the body's top half
// and the ground's other shapes alone, and never lifts the ground at its edge.
void test_each_agents_light_is_its_own() {
  Panel p;
  showOne(p.s, MiniPose::kWorking, 0);
  int w = 0, h = 0;
  miniSize(p.s, w, h);
  constexpr int kPad = 20;
  const uint16_t kGround = rgb565(42, 35, 8), kRim = rgb565(200, 140, 0);
  for (const uint16_t ground : {uint16_t(0), kGround}) {
    const auto lit = [&](int lane, int alpha) {
      Blank b(w + 2 * kPad, h + 2 * kPad);
      std::fill(b.px.begin(), b.px.end(), ground);
      // A rim close by, as a capsule's: never lit.
      if (ground) std::fill(b.px.begin() + (kPad + h + 1) * b.w, b.px.begin() + (kPad + h + 2) * b.w, kRim);
      paintMini(b.s, 0, kPad, kPad, alpha, lane, ground);
      return b.px;
    };
    const auto plain = lit(-1, 255);
    TEST_ASSERT_TRUE(plain == lit(Stream::kSlots, 255));
    const int across = w + 2 * kPad;
    std::vector<std::vector<uint16_t>> seen;
    for (int a = 0; a < Stream::kSlots; ++a) {
      const auto px = lit(a, 255);
      int changed = 0;
      for (int y = 0; y < h + 2 * kPad; ++y)
        for (int x = 0; x < across; ++x) {
          const uint16_t was = plain[y * across + x], now = px[y * across + x];
          if (was == now) continue;
          ++changed;
          TEST_ASSERT_TRUE(x >= kPad - kMiniLightSide && x < kPad + w + kMiniLightSide);
          TEST_ASSERT_TRUE(y >= kPad + h / 2 && y < kPad + h + kMiniLightLow);
          TEST_ASSERT_TRUE(was != kRim);
          // Light only adds.
          TEST_ASSERT_TRUE((now >> 11) >= (was >> 11) && (now >> 5 & 63) >= (was >> 5 & 63) &&
                           (now & 31) >= (was & 31));
        }
      TEST_ASSERT_TRUE(changed > w * 4);
      for (const auto& other : seen) TEST_ASSERT_TRUE(other != px);
      seen.push_back(px);
    }
    // The dim ones' is fainter, and still there.
    TEST_ASSERT_TRUE(lit(0, 140) != lit(-1, 140));
  }
}

// Inside a clip only: there it's what a whole one is, and outside it the
// small Boop has none.
void test_a_clipped_light_keeps_to_its_clip() {
  Panel p;
  showOne(p.s, MiniPose::kIdle, 0);
  Blank whole(120, 100), cut(120, 100), none(120, 100);
  const Box clip{30, 50, 70, 70};
  paintMini(whole.s, 0, 20, 20, 255, 1);
  paintMini(cut.s, 0, 20, 20, 255, 1, 0, clip);
  paintMini(none.s, 0, 20, 20, 255, -1);
  int inside = 0;
  for (int y = 0; y < 100; ++y)
    for (int x = 0; x < 120; ++x) {
      const bool in = x >= clip.x0 && x < clip.x1 && y >= clip.y0 && y < clip.y1;
      TEST_ASSERT_EQUAL_UINT16((in ? whole : none).px[y * 120 + x], cut.px[y * 120 + x]);
      inside += cut.px[y * 120 + x] != none.px[y * 120 + x];
    }
  TEST_ASSERT_TRUE(inside > 0);
}

// The buddy's colour changed: every small Boop is drawn again in it, one a
// frame, each with a new version, and a slot is never bare meanwhile.
void test_a_new_body_colour_reaches_the_small_ones() {
  Panel p;
  freshMinis(p.s);
  const MiniPose poses[3] = {MiniPose::kWorking, MiniPose::kDone, MiniPose::kFailed};
  for (int k = 0; k < 6; ++k) tendMinis(p.s, poses, 3, 0);
  const auto blue = spriteOf(p.s);
  uint32_t versions[3];
  for (int i = 0; i < 3; ++i) versions[i] = miniVersion(i);
  bodyColor(1);
  for (int k = 0; k < 6; ++k) {
    const uint32_t before = miniPicturesDrawn();
    tendMinis(p.s, poses, 3, 0);
    TEST_ASSERT_TRUE(miniPicturesDrawn() - before <= 1);
    TEST_ASSERT_FALSE(inked(spriteOf(p.s).data(), 58, 44).empty());
  }
  const auto other = spriteOf(p.s);
  for (int i = 0; i < 3; ++i) TEST_ASSERT_NOT_EQUAL_UINT32(versions[i], miniVersion(i));
  bodyColor(0);
  for (int k = 0; k < 6; ++k) tendMinis(p.s, poses, 3, 0);
  TEST_ASSERT_TRUE(blue != other);
  TEST_ASSERT_TRUE(blue == spriteOf(p.s));
}

// The big Boop's light: none for no slot; in for one, over kLightMs; from one
// colour to the next with no jump and never dark between; all of it above the
// lane's rows; and each row it lights recorded, so the next clear takes it.
void test_the_big_light_comes_glides_and_goes() {
  uint32_t t = 100000;
  noteLight(-1, t), noteLight(-1, t += kLightMs);
  const auto lit = [&](int slot, uint32_t at) {
    noteLight(slot, at);
    auto b = std::make_unique<Blank>(502, 410);
    if (readyLight()) lightRows(b->s, 0, 410);
    return b;
  };
  const auto sum = [](const Blank& b) {
    long n = 0;
    for (uint16_t v : b.px) n += (v >> 11) * 2 + (v >> 5 & 63) + (v & 31) * 2;
    return n;
  };
  TEST_ASSERT_EQUAL_INT(0, sum(*lit(-1, t)));
  long last = 0;
  for (uint32_t k = 0; k <= kLightMs; k += 32) {
    const long now = sum(*lit(1, t + k));
    TEST_ASSERT_TRUE(now >= last);
    last = now;
  }
  t += kLightMs;
  const auto pink = lit(1, t);
  TEST_ASSERT_TRUE(last > 0);
  for (int y = 0; y < 410; ++y) {
    const auto& row = pink->s.written[y];
    for (int x = 0; x < 502; ++x)
      if (pink->px[y * 502 + x]) {
        TEST_ASSERT_TRUE(y < 328);
        TEST_ASSERT_TRUE(x >= row.first && x < row.last);
      }
  }
  TEST_ASSERT_TRUE(lit(0, t)->px == pink->px);  // the switch's first frame: no jump
  const long teal = sum(*lit(0, t + kLightMs));
  noteLight(1, t += 2 * kLightMs), noteLight(1, t += kLightMs), noteLight(0, t);
  for (uint32_t k = 0; k <= kLightMs; k += 32) TEST_ASSERT_TRUE(sum(*lit(0, t + k)) * 10 >= std::min(teal, last) * 9);
  TEST_ASSERT_EQUAL_INT(0, (noteLight(-1, t + 2 * kLightMs), sum(*lit(-1, t + 3 * kLightMs))));
}

// What it records is each row's span from its first inked pixel to its
// last, and nothing else; what it writes stays inside that.
void test_a_sprite_records_what_it_writes() {
  Panel p;
  showOne(p.s, MiniPose::kAsking, 0);
  int w = 0, h = 0;
  miniSize(p.s, w, h);
  Blank b(200, 120);
  b.s.height = 100;  // a row past its bottom, and its left edge, are cut
  paintMini(b.s, 0, -5, 70);
  paintMini(b.s, 0, 100, 10);
  int rows = 0;
  for (int y = 0; y < 120; ++y) {
    int first = -1, last = -1;
    for (int x = 0; x < 200; ++x)
      if (b.px[y * 200 + x]) first = first < 0 ? x : first, last = x;
    const auto& span = b.s.written[y];
    if (first < 0) {
      TEST_ASSERT_EQUAL_INT(0, span.last);
      continue;
    }
    ++rows;
    TEST_ASSERT_TRUE(y < 100);
    // Both sprites on a row: each span from its first to last inked pixel,
    // so the union's ends are the row's.
    TEST_ASSERT_EQUAL_INT(first, span.first);
    TEST_ASSERT_EQUAL_INT(last + 1, span.last);
  }
  TEST_ASSERT_TRUE(rows > h);
}

void test_alpha_dims_a_sprite() {
  Panel p;
  showOne(p.s, MiniPose::kDone, 0);
  int w = 0, h = 0;
  miniSize(p.s, w, h);
  Blank full(w, h), half(w, h);
  paintMini(full.s, 0, 0, 0, 255);
  paintMini(half.s, 0, 0, 0, 128);
  long sumFull = 0, sumHalf = 0;
  for (size_t i = 0; i < full.px.size(); ++i) {
    const uint16_t a = full.px[i], d = half.px[i];
    TEST_ASSERT_TRUE((d >> 11) <= (a >> 11) && ((d >> 5) & 63) <= ((a >> 5) & 63) && (d & 31) <= (a & 31));
    sumFull += (a >> 5) & 63, sumHalf += (d >> 5) & 63;
  }
  TEST_ASSERT_TRUE(sumFull > 0);
  TEST_ASSERT_INT_WITHIN(sumFull / 10, sumFull / 2, sumHalf);
  Blank none(w, h);
  paintMini(none.s, 0, 0, 0, 0);
  for (uint16_t v : none.px) TEST_ASSERT_EQUAL_UINT16(0, v);
}

// Once made, a frame's tending and painting take nothing from the heap.
void test_minis_allocate_nothing() {
  Panel p;
  const MiniPose poses[kMinis] = {MiniPose::kWorking, MiniPose::kAsking,  MiniPose::kDone,    MiniPose::kFailed,
                                  MiniPose::kIdle,    MiniPose::kWorking, MiniPose::kWorking, MiniPose::kAsking};
  tendMinis(p.s, poses, kMinis, 0);
  allocCount = 0;
  allocCounting = true;
  for (int frame = 0; frame < 120; ++frame) {
    tendMinis(p.s, poses, kMinis, frame * 16);
    for (int i = 0; i < kMinis; ++i) paintMini(p.s, i, 60 * i, 330, 200);
  }
  allocCounting = false;
  TEST_ASSERT_EQUAL_INT(0, allocCount);
}

// A different panel makes sprites its size, in the same proportion.
void test_a_smaller_panel_has_smaller_minis() {
  std::vector<uint16_t> px(320 * 240);
  Surface s{320, 240, px.data()};
  int w = 0, h = 0;
  miniSize(s, w, h);
  TEST_ASSERT_EQUAL_INT(34, w);
  TEST_ASSERT_EQUAL_INT(26, h);
  MiniPose pose = MiniPose::kWorking;
  TEST_ASSERT_EQUAL_INT(1, tendMinis(s, &pose, 1, 0));
  Blank b(w, h);
  paintMini(b.s, 0, 0, 0);
  const Bounds in = inked(b.px.data(), w, h);
  TEST_ASSERT_FALSE(in.empty());
  // Back to the AMOLED's for the tests after.
  Panel p;
  showOne(p.s, MiniPose::kIdle, 0);
}

// The time of one sprite drawn again against the panel's body, on this Mac
// (one core; the board is measured on the board). Printed, not checked.
void test_a_mini_costs_little_next_to_the_body() {
  using clock = std::chrono::steady_clock;
  Panel p;
  auto e = std::make_unique<Engine>();
  e->step(16);
  const auto time = [](auto&& fn, int n) {
    const auto start = clock::now();
    for (int i = 0; i < n; ++i) fn(i);
    return std::chrono::duration<double, std::micro>(clock::now() - start).count() / n;
  };
  PaintControls c;
  const double body = time([&](int) { paint(p.s, c); }, 60);
  const double whole = time([&](int i) { paint(p.s, *e, false, 0, 0, nullptr, rig::kRest, nullptr, uint32_t(i)); }, 60);
  const MiniPose pose[kMinis] = {MiniPose::kWorking, MiniPose::kAsking,  MiniPose::kDone,    MiniPose::kFailed,
                                 MiniPose::kIdle,    MiniPose::kWorking, MiniPose::kWorking, MiniPose::kAsking};
  tendMinis(p.s, pose, kMinis, 0);
  uint32_t now = 0;
  int refreshed = 0;
  const auto start = clock::now();
  while (refreshed < 400) refreshed += tendMinis(p.s, pose, kMinis, now += 16);
  const double mini = std::chrono::duration<double, std::micro>(clock::now() - start).count() / refreshed;
  const double blit = time([&](int i) { paintMini(p.s, i % kMinis, 20 + 60 * (i % kMinis), 330, 220); }, 4000);
  char msg[160];
  snprintf(msg, sizeof msg,
           "mini refresh %.1f us, mini paint %.2f us; panel body %.1f us, "
           "body+face+props %.1f us",
           mini, blit, body, whole);
  TEST_MESSAGE(msg);
}

// With BOOP_MINI_SHOTS set to a folder: every pose's loop, a sprite a
// step, as binary PPMs there, for a person to look at.
void test_dump_minis_when_asked() {
  const char* dir = std::getenv("BOOP_MINI_SHOTS");
  if (!dir) return;
  Panel p;
  int w = 0, h = 0;
  miniSize(p.s, w, h);
  constexpr int kSteps[5] = {28, 12, 14, 14, 10}, kMs[5] = {140, 100, 300, 300, 400};
  for (int i = 0; i < 5; ++i) {
    MiniPose pose = kAll[i];
    showOne(p.s, pose, 0);
    for (int step = 0; step < kSteps[i]; ++step) {
      tendMinis(p.s, &pose, 1, uint32_t(step * kMs[i]));
      const auto px = spriteOf(p.s);
      const std::string path =
          std::string(dir) + "/" + kNames[i] + "-" + (step < 10 ? "0" : "") + std::to_string(step) + ".ppm";
      FILE* f = std::fopen(path.c_str(), "wb");
      TEST_ASSERT_NOT_NULL(f);
      std::fprintf(f, "P6\n%d %d\n255\n", w, h);
      for (uint16_t v : px) {
        const unsigned char rgb[3] = {uint8_t((v >> 11) * 255 / 31), uint8_t(((v >> 5) & 63) * 255 / 63),
                                      uint8_t((v & 31) * 255 / 31)};
        std::fwrite(rgb, 1, 3, f);
      }
      std::fclose(f);
    }
  }
}
