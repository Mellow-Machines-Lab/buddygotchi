#include "render/gel/mini.h"
#include "render/gel/fixed.h"
#include "render/gel/motion.h"
#include "render/gel/painter.h"
#include "render/gel/raster.h"
#include <algorithm>
#include <cstdlib>
#include <cstring>
#include <new>
#ifdef ARDUINO_ARCH_ESP32
#include <esp_heap_caps.h>
#endif
namespace render::gel {
namespace {
// On the AMOLED's 410 rows: the sprite's box, and the rows of the surface the
// body is drawn small on, which sizes it: about 50 px across at rest, an
// oval about 1.3 times as wide as it is tall, with room in the box for a
// lean, a stretch up and a hop.
constexpr int kBoxW = 58, kBoxH = 44, kScratchRows = 71;
// Flatter than the panel's body at rest (Q12 squash), as wide as Boop's oval
// is for its height.
constexpr int kOval = -400;
// Each pose steps every `ms` and comes round again after `steps`, so it
// loops with no jump and a sprite is drawn again at most 1000 / ms times a
// second.
struct Look {
  uint16_t ms;
  uint8_t steps;
};
constexpr Look kLooks[] = {
    {140, 28},  // working: 7 a second, round in about 4 s
    {100, 12},  // asking: 10 a second, a hop every 1.2 s
    {300, 14},  // done: about 3 a second, a breath every 4.2 s
    {300, 14},  // failed
    {400, 10},  // idle: 2.5 a second, a slow breath every 4 s
};
constexpr int kPoses = sizeof kLooks / sizeof kLooks[0];
// Each pose's face: its mood, or asleep.
constexpr int kMoods[kPoses] = {slime::kFocused, slime::kSurprised, slime::kAffectionate, slime::kWounded,
                                slime::kCalm};
constexpr bool kAsleep[kPoses] = {false, false, false, false, true};
// Slots are this far apart in their poses' loops, so a row of them working
// doesn't bob in step.
constexpr uint32_t kSlotPhaseMs = 370;
// Sprites never drawn, or whose pose changed, drawn in one frame at most:
// a row's three come in together, the list's eight over three frames.
constexpr int kNewAtOnce = 3;

struct Slot {
  uint16_t* pixels = nullptr;  // w × h
  uint16_t* spans = nullptr;   // each row's first and last pixel that isn't
                               // black; first > last for none
  uint32_t step = 0, version = 0;
  MiniPose pose = MiniPose::kWorking;
  bool shown = false, drawn = false;
};
// Everything in one block, made the first time a frame shows a small Boop:
// on the AMOLED in PSRAM, as the surfaces and the material's copy are, so
// the internal memory keeps its room; and again only if the panel's size
// changes.
struct Minis {
  int panelW = 0, panelH = 0;
  int w = 0, h = 0;    // the sprite's box
  int x0 = 0, y0 = 0;  // where it is cut from the scratch surface
  Surface scratch;
  void* room = nullptr;  // the frame's mesh, kept while a sprite is drawn
  Slot slots[kMinis];
  SemanticFace faces[kPoses];
  bool faceMade[kPoses] = {};
  int next = 0;  // where the next frame starts looking for a sprite to draw
};
Minis* minis = nullptr;
// Sprites' versions, one count for every slot, never 0.
uint32_t versions = 0;

void* roomOf(size_t bytes) {
#ifdef ARDUINO_ARCH_ESP32
  return heap_caps_malloc(bytes, MALLOC_CAP_SPIRAM | MALLOC_CAP_8BIT);
#else
  return std::malloc(bytes);
#endif
}
size_t aligned(size_t bytes) { return (bytes + 15) & ~size_t(15); }

const SemanticFace& faceFor(Minis& m, MiniPose pose) {
  const int i = int(pose);
  SemanticFace& f = m.faces[i];
  if (!m.faceMade[i]) {
    // Settled: the mood's art alone, at its own size, or asleep.
    f.setMood(kMoods[i]);
    f.setSleeping(kAsleep[i]);
    for (int k = 0; k < 40; ++k) f.advance(T::literal(0.1));
    m.faceMade[i] = true;
  }
  return f;
}

// A pose's controls at `frame` of its loop: kept small and slow, so a sprite
// a few times a second still reads as moving.
PaintControls controlsFor(MiniPose pose, int frame) {
  const Look& look = kLooks[int(pose)];
  const auto wave = [&](int cycles) { return sinTurn(frame * 4096 * cycles / look.steps); };
  PaintControls c;
  c.squash = kOval;
  switch (pose) {
    case MiniPose::kWorking:
      // A typing bob, two taps a second; a slow sway; eyes on the keys and
      // a blink once a loop.
      c.squash += 240 * wave(7) / 4096;
      c.lean = 260 * wave(1) / 4096;
      c.gaze = c.lean / 3;
      c.gazeUp = -200;
      c.nod = 40;
      c.blink = frame == 19 ? 3600 : frame == 20 ? 1800 : 0;
      break;
    case MiniPose::kAsking: {
      // Taller, eyes wide, a little hop: up for half the loop, then down
      // on the desk, squashing as it lands.
      const int s = wave(1);
      c.squash += 360 + (s > 0 ? 80 * s / 4096 : 320 * s / 4096);
      c.lift = s > 0 ? 240 * s / 4096 : 0;
      c.eyeSize = 4700;
      c.gazeUp = 120;
      break;
    }
    case MiniPose::kDone:
      // Content: a slow breath, a gentle sway.
      c.squash += 140 * wave(1) / 4096;
      c.lean = 160 * wave(1) / 4096;
      break;
    case MiniPose::kFailed:
      // Drooped: flatter, leaning over, looking down.
      c.squash += -480 + 90 * wave(1) / 4096;
      c.lean = -280 + 60 * wave(1) / 4096;
      c.gazeUp = -160;
      break;
    case MiniPose::kIdle:
      // Asleep, sunk a little lower: a slow breath.
      c.squash += -300 + 200 * wave(1) / 4096;
      break;
  }
  return c;
}

// The pose at `frame` on the scratch surface: the body, then the face.
void drawPose(Minis& m, MiniPose pose, int frame) {
  const PaintControls c = controlsFor(pose, frame);
  paintSmall(m.scratch, c, m.room);
  paintArt(m.scratch, faceFor(m, pose), c, 0);
}

uint32_t stepOf(int slot, MiniPose pose, uint32_t now) {
  return (now + uint32_t(slot) * kSlotPhaseMs) / kLooks[int(pose)].ms;
}

void release() {
  if (!minis) return;
  minis->~Minis();
  std::free(minis);
  minis = nullptr;
}

Minis* setUp(const Surface& panel) {
  if (minis && minis->panelW == panel.width && minis->panelH == panel.height) return minis;
  release();
  int w = 0, h = 0;
  miniSize(panel, w, h);
  const int rows = std::max(8, (panel.height * kScratchRows + 205) / 410), pad = std::max(2, w / 8);
  const int sw = w + 2 * pad, sh = rows;
  const size_t head = aligned(sizeof(Minis)), scratch = aligned(size_t(sw) * sh * 2), room = aligned(smallRoomBytes()),
               sprite = aligned(size_t(w) * h * 2), spans = aligned(size_t(h) * 4);
  auto* block = static_cast<uint8_t*>(roomOf(head + scratch + room + kMinis * (sprite + spans)));
  if (!block) return nullptr;
  Minis& m = *new (block) Minis();
  minis = &m;
  m.panelW = panel.width, m.panelH = panel.height, m.w = w, m.h = h;
  uint8_t* at = block + head;
  m.scratch.width = sw, m.scratch.height = sh;
  m.scratch.pixels = reinterpret_cast<uint16_t*>(at), at += scratch;
  std::memset(m.scratch.pixels, 0, size_t(sw) * sh * 2);
  m.room = at, at += room;
  for (Slot& s : m.slots) {
    s.pixels = reinterpret_cast<uint16_t*>(at), at += sprite;
    s.spans = reinterpret_cast<uint16_t*>(at), at += spans;
  }
  // The box: across the middle, its bottom a row under the lowest the
  // body fills at rest, so it stands on the row's line with room for a
  // squash to spread its foot.
  drawPose(m, MiniPose::kWorking, 0);
  int foot = 0;
  for (int y = 0; y < sh; ++y)
    for (int x = 0; x < sw; ++x)
      if (m.scratch.pixels[y * sw + x]) foot = y;
  m.x0 = pad, m.y0 = std::max(0, foot + 2 - h);
  return minis;
}

// Draws slot `i` again at `now`: its pixels and spans from the scratch
// surface, and a new version when they changed (always, for a new pose).
void refresh(Minis& m, int i, uint32_t now) {
  Slot& s = m.slots[i];
  const Look& look = kLooks[int(s.pose)];
  s.step = stepOf(i, s.pose, now);
  drawPose(m, s.pose, int(s.step % look.steps));
  bool changed = !s.drawn;
  for (int y = 0; y < m.h; ++y) {
    const uint16_t* from = m.scratch.pixels + (m.y0 + y) * m.scratch.width + m.x0;
    uint16_t* to = s.pixels + y * m.w;
    if (!changed && std::memcmp(to, from, size_t(m.w) * 2)) changed = true;
    std::memcpy(to, from, size_t(m.w) * 2);
    int first = 0, last = m.w - 1;
    while (first < m.w && !to[first]) ++first;
    while (last >= first && !to[last]) --last;
    s.spans[y * 2] = uint16_t(first), s.spans[y * 2 + 1] = uint16_t(std::max(last, 0));
    if (first > last) s.spans[y * 2] = 1, s.spans[y * 2 + 1] = 0;
  }
  s.drawn = true;
  if (changed) s.version = ++versions ? versions : ++versions;
}
}  // namespace

void miniSize(const Surface& panel, int& w, int& h) {
  w = std::max(8, (panel.height * kBoxW + 205) / 410);
  h = std::max(6, (panel.height * kBoxH + 205) / 410);
}

int tendMinis(const Surface& panel, const MiniPose* poses, int count, uint32_t now, bool seen) {
  count = std::clamp(count, 0, kMinis);
  if (!count && !minis) return 0;
  Minis* m = setUp(panel);
  if (!m) return 0;
  for (int i = 0; i < kMinis; ++i) {
    Slot& s = m->slots[i];
    if (i >= count) {
      s.shown = false;
      continue;
    }
    const MiniPose pose = MiniPose(std::min<int>(uint8_t(poses[i]), kPoses - 1));
    if (!s.shown || s.pose != pose) s.pose = pose, s.drawn = false;
    s.shown = true;
  }
  if (!count) return 0;
  // New ones first, so a row comes in whole: up to kNewAtOnce, in slot
  // order. Else, while they're seen, one whose pose has moved on a step,
  // the first due from where the last frame's left off.
  int drawn = 0;
  for (int i = 0; i < count && drawn < kNewAtOnce; ++i)
    if (!m->slots[i].drawn) refresh(*m, i, now), ++drawn;
  if (drawn || !seen) return drawn;
  for (int k = 0; k < count; ++k) {
    const int i = (m->next + k) % count;
    if (stepOf(i, m->slots[i].pose, now) == m->slots[i].step) continue;
    refresh(*m, i, now);
    m->next = (i + 1) % count;
    return 1;
  }
  return 0;
}

void paintMini(Surface& s, int slot, int x, int y, int alpha) {
  if (!minis || slot < 0 || slot >= kMinis || !s.pixels || alpha <= 2) return;
  const Slot& sprite = minis->slots[slot];
  if (!sprite.drawn) return;
  const int w = minis->w, h = minis->h;
  for (int row = 0; row < h; ++row) {
    const int at = y + row, first = sprite.spans[row * 2], last = sprite.spans[row * 2 + 1];
    if (at < 0 || at >= s.height || first > last) continue;
    const int x0 = std::max(0, x + first), x1 = std::min(s.width, x + last + 1);
    if (x0 >= x1) continue;
    const uint16_t* from = sprite.pixels + row * w + (x0 - x);
    uint16_t* to = s.pixels + at * s.width + x0;
    if (alpha >= 255)
      std::memcpy(to, from, size_t(x1 - x0) * 2);
    else
      for (int i = 0; i < x1 - x0; ++i) to[i] = mix565(0, from[i], alpha);
    s.touch(x0, at, x1, at + 1);
  }
}

uint32_t miniVersion(int slot) {
  if (!minis || slot < 0 || slot >= kMinis) return 0;
  return minis->slots[slot].version;
}

const Surface* miniScratch(Box& cut) {
  if (!minis) return nullptr;
  cut = {minis->x0, minis->y0, minis->x0 + minis->w, minis->y0 + minis->h};
  return &minis->scratch;
}
}  // namespace render::gel
