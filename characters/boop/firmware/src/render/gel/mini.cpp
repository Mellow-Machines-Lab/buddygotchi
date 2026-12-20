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
// Every pose's loop, one picture a step: kFirst[pose] is its first's
// place among kPictures.
constexpr int kFirst[kPoses + 1] = {0, 28, 40, 54, 68, 78};
constexpr int kPictures = kFirst[kPoses];
static_assert(kFirst[1] - kFirst[0] == 28 && kFirst[2] - kFirst[1] == 12 && kFirst[3] - kFirst[2] == 14 &&
                  kFirst[4] - kFirst[3] == 14 && kFirst[5] - kFirst[4] == 10,
              "a pose's pictures are its steps");
// Each pose's face: its mood, or asleep.
constexpr int kMoods[kPoses] = {slime::kFocused, slime::kSurprised, slime::kAffectionate, slime::kWounded,
                                slime::kCalm};
constexpr bool kAsleep[kPoses] = {false, false, false, false, true};
// Slots are this far apart in their poses' loops, so a row of them working
// doesn't bob in step.
constexpr uint32_t kSlotPhaseMs = 370;

// A sprite's pixels, w × h, and each row's first and last pixel that isn't
// black (first > last for none); a version, the same for two pictures of a
// pose exactly when their pixels are.
struct Picture {
  uint16_t* pixels = nullptr;
  uint16_t* spans = nullptr;
  uint32_t version = 0;  // 0 while not drawn
};
struct Slot {
  Picture own;                     // with no pictures kept, its own
  const Picture* shows = nullptr;  // what it shows, null for nothing yet
  MiniPose pose = MiniPose::kWorking, showsPose = MiniPose::kWorking;
  int frame = -1;  // the step of showsPose's loop it shows
  uint32_t version = 0;
  bool current() const { return shows && showsPose == pose; }
};
// Everything in one block, made the first time a frame shows a small Boop:
// on the AMOLED in PSRAM, as the surfaces and the material's copy are, so
// the internal memory keeps its room; and again only if the panel's size
// changes. Every pose's pictures, once drawn, are kept in a second block,
// so a step costs nothing but the first time round; with no room for it,
// each slot draws its own again at every step.
struct Minis {
  int panelW = 0, panelH = 0;
  int w = 0, h = 0;    // the sprite's box
  int x0 = 0, y0 = 0;  // where it is cut from the scratch surface
  Surface scratch;
  void* room = nullptr;  // the frame's mesh, kept while a sprite is drawn
  Slot slots[kMinis];
  Picture* pictures = nullptr;  // kPictures of them, or null
  SemanticFace faces[kPoses];
  bool faceMade[kPoses] = {};
  int next = 0;  // where the next frame starts looking for a sprite to draw
};
Minis* minis = nullptr;
// Sprites' versions, one count for every picture, never 0; and pictures
// drawn.
uint32_t versions = 0, drawnPictures = 0;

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
  ++drawnPictures;
  const PaintControls c = controlsFor(pose, frame);
  paintSmall(m.scratch, c, m.room);
  paintArt(m.scratch, faceFor(m, pose), c, 0);
}

uint32_t stepOf(int slot, MiniPose pose, uint32_t now) {
  return (now + uint32_t(slot) * kSlotPhaseMs) / kLooks[int(pose)].ms;
}

void release() {
  if (!minis) return;
  std::free(minis->pictures);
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
    s.own.pixels = reinterpret_cast<uint16_t*>(at), at += sprite;
    s.own.spans = reinterpret_cast<uint16_t*>(at), at += spans;
  }
  // The pictures: about 410 KB on the AMOLED.
  const size_t list = aligned(sizeof(Picture) * kPictures);
  if (auto* kept = static_cast<uint8_t*>(roomOf(list + kPictures * (sprite + spans)))) {
    m.pictures = new (kept) Picture[kPictures];
    uint8_t* to = kept + list;
    for (int i = 0; i < kPictures; ++i) {
      m.pictures[i].pixels = reinterpret_cast<uint16_t*>(to), to += sprite;
      m.pictures[i].spans = reinterpret_cast<uint16_t*>(to), to += spans;
    }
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

// Draws `pose` at step `frame` on the scratch surface and copies it into
// `p`: its pixels and spans. Whether its pixels changed.
bool make(Minis& m, MiniPose pose, int frame, Picture& p) {
  drawPose(m, pose, frame);
  bool changed = false;
  for (int y = 0; y < m.h; ++y) {
    const uint16_t* from = m.scratch.pixels + (m.y0 + y) * m.scratch.width + m.x0;
    uint16_t* to = p.pixels + y * m.w;
    if (!changed && std::memcmp(to, from, size_t(m.w) * 2)) changed = true;
    std::memcpy(to, from, size_t(m.w) * 2);
    int first = 0, last = m.w - 1;
    while (first < m.w && !to[first]) ++first;
    while (last >= first && !to[last]) --last;
    p.spans[y * 2] = uint16_t(first), p.spans[y * 2 + 1] = uint16_t(std::max(last, 0));
    if (first > last) p.spans[y * 2] = 1, p.spans[y * 2 + 1] = 0;
  }
  return changed;
}

uint32_t newVersion() { return ++versions ? versions : ++versions; }

// Slot `s` shows `p`, its pose's picture at `frame`; whether its pixels
// changed.
bool show(Slot& s, const Picture* p, int frame) {
  const bool changed = s.version != p->version;
  s.shows = p, s.showsPose = s.pose, s.frame = frame, s.version = p->version;
  return changed;
}

Picture& kept(Minis& m, MiniPose pose, int frame) { return m.pictures[kFirst[int(pose)] + frame]; }

// The nearest step at or before `frame` whose picture is kept; -1 for none.
int nearestKept(Minis& m, MiniPose pose, int frame) {
  const int steps = kLooks[int(pose)].steps;
  for (int k = 0; k < steps; ++k) {
    const int f = (frame - k + steps) % steps;
    if (kept(m, pose, f).version) return f;
  }
  return -1;
}

// Draws `pose` at `frame` into its kept picture, its version another's of
// the pose with the same pixels, else a new one.
void makeKept(Minis& m, MiniPose pose, int frame) {
  Picture& p = kept(m, pose, frame);
  make(m, pose, frame, p);
  const size_t bytes = size_t(m.w) * m.h * 2;
  p.version = 0;
  for (int f = 0; f < kLooks[int(pose)].steps && !p.version; ++f) {
    const Picture& o = kept(m, pose, f);
    if (&o != &p && o.version && !std::memcmp(o.pixels, p.pixels, bytes)) p.version = o.version;
  }
  if (!p.version) p.version = newVersion();
}

// With pictures kept: each slot shows the step its pose is at (holding
// still while unseen), else the nearest before it that's drawn. One picture
// drawn a frame at most, never a burst: first for a slot with none of its
// pose's yet, in slot order; then the step a slot is at, from where the last
// frame's left off; then, while seen, the next not drawn of a pose shown.
int tendKept(Minis& m, int count, uint32_t now, bool seen) {
  int want[kMinis], changed = 0;
  bool drew = false;
  for (int i = 0; i < count; ++i) {
    const Slot& s = m.slots[i];
    want[i] = !s.current() || seen ? int(stepOf(i, s.pose, now) % kLooks[int(s.pose)].steps) : s.frame;
  }
  for (int i = 0; i < count && !drew; ++i)
    if (nearestKept(m, m.slots[i].pose, want[i]) < 0) makeKept(m, m.slots[i].pose, want[i]), drew = true;
  for (int k = 0; k < count; ++k) {
    const int i = (m.next + k) % count;
    Slot& s = m.slots[i];
    if (!drew && !kept(m, s.pose, want[i]).version) {
      makeKept(m, s.pose, want[i]), drew = true;
      m.next = (i + 1) % count;
    }
    const int f = nearestKept(m, s.pose, want[i]);
    if (f >= 0 && (!s.current() || s.frame != f)) changed += show(s, &kept(m, s.pose, f), f);
  }
  for (int i = 0; i < count && !drew && seen; ++i) {
    const MiniPose pose = m.slots[i].pose;
    const int steps = kLooks[int(pose)].steps;
    for (int k = 1; k < steps && !drew; ++k)
      if (!kept(m, pose, (want[i] + k) % steps).version) makeKept(m, pose, (want[i] + k) % steps), drew = true;
  }
  return changed;
}

// With none kept: one slot a frame drawn again into its own picture, first
// one not showing its pose yet, in slot order; else, while seen, one whose
// pose has moved on a step, the first due from where the last frame's left
// off.
int tendOwn(Minis& m, int count, uint32_t now, bool seen) {
  auto refresh = [&](int i, int frame) {
    Slot& s = m.slots[i];
    const bool was = s.current();
    if (make(m, s.pose, frame, s.own) || !was) s.own.version = newVersion();
    return int(show(s, &s.own, frame));
  };
  for (int i = 0; i < count; ++i)
    if (!m.slots[i].current())
      return refresh(i, int(stepOf(i, m.slots[i].pose, now) % kLooks[int(m.slots[i].pose)].steps));
  if (!seen) return 0;
  for (int k = 0; k < count; ++k) {
    const int i = (m.next + k) % count;
    const int frame = int(stepOf(i, m.slots[i].pose, now) % kLooks[int(m.slots[i].pose)].steps);
    if (frame == m.slots[i].frame) continue;
    m.next = (i + 1) % count;
    return refresh(i, frame);
  }
  return 0;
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
  if (!count) return 0;
  for (int i = 0; i < count; ++i) m->slots[i].pose = MiniPose(std::min<int>(uint8_t(poses[i]), kPoses - 1));
  return m->pictures ? tendKept(*m, count, now, seen) : tendOwn(*m, count, now, seen);
}

void paintMini(Surface& s, int slot, int x, int y, int alpha) {
  if (!minis || slot < 0 || slot >= kMinis || !s.pixels || alpha <= 2) return;
  const Picture* sprite = minis->slots[slot].shows;
  if (!sprite) return;
  const int w = minis->w, h = minis->h;
  for (int row = 0; row < h; ++row) {
    const int at = y + row, first = sprite->spans[row * 2], last = sprite->spans[row * 2 + 1];
    if (at < 0 || at >= s.height || first > last) continue;
    const int x0 = std::max(0, x + first), x1 = std::min(s.width, x + last + 1);
    if (x0 >= x1) continue;
    const uint16_t* from = sprite->pixels + row * w + (x0 - x);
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

uint32_t miniPicturesDrawn() { return drawnPictures; }

const Surface* miniScratch(Box& cut) {
  if (!minis) return nullptr;
  cut = {minis->x0, minis->y0, minis->x0 + minis->w, minis->y0 + minis->h};
  return &minis->scratch;
}
}  // namespace render::gel
