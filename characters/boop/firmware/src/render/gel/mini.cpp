#include "render/gel/mini.h"
#include "render/gel/fixed.h"
#include "render/gel/motion.h"
#include "render/gel/painter.h"
#include "render/gel/raster.h"
#include "render/stream.h"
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
// Each clip steps every `ms` and comes round again after `steps`, so it
// loops with no jump and a sprite is drawn again at most 1000 / ms times a
// second.
struct Look {
  uint16_t ms;
  uint8_t steps;
};
// The clips: each pose's loop, by MiniPose, then the fidgets, which mean
// nothing and only keep a row of them from looking all the same. A fidget
// takes the first steps of its pose's loop, at that loop's pace, and starts
// and ends as the loop is there, so neither jumps.
enum Clip : uint8_t { kLookRound = 5, kHop, kYawn, kWiggle, kTurnOver };
constexpr Look kLooks[] = {
    {140, 28},  // working: 7 a second, round in about 4 s
    {100, 12},  // asking: 10 a second, a hop every 1.2 s
    {300, 14},  // done: about 3 a second, a breath every 4.2 s
    {300, 14},  // failed
    {400, 10},  // idle: 2.5 a second, a slow breath every 4 s
    {140, 14},  // looks round, while working
    {140, 14},  // two little hops, while working
    {140, 14},  // a yawn and a stretch, while working
    {140, 14},  // a wiggle, while working
    {400, 10},  // turns over in its sleep, while idle
};
constexpr int kPoses = 5, kClips = sizeof kLooks / sizeof kLooks[0];
// Every clip's pictures, one a step: firstOf(clip) is its first's place
// among kPictures.
constexpr int firstOf(int clip) { return clip ? firstOf(clip - 1) + kLooks[clip - 1].steps : 0; }
constexpr int kPictures = firstOf(kClips);
// A pose with fidgets plays one in about this many of its rounds, never two
// rounds running.
constexpr uint32_t kFidgetEvery = 4;
// Each clip's face: its mood, or asleep.
constexpr int kMoods[kClips] = {slime::kFocused, slime::kSurprised, slime::kAffectionate, slime::kWounded,
                                slime::kCalm,    slime::kCurious,   slime::kHappy,        slime::kSurprised,
                                slime::kPleased, slime::kCalm};
constexpr bool kAsleep[kClips] = {false, false, false, false, true, false, false, false, false, true};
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
  int clip = 0, frame = -1;  // the clip of showsPose's it shows, and its step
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
  SemanticFace faces[kClips];
  bool faceMade[kClips] = {};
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

const SemanticFace& faceFor(Minis& m, int i) {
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

// A clip's controls at `frame`: kept small and slow, so a sprite
// a few times a second still reads as moving.
PaintControls controlsFor(int clip, int frame) {
  const Look& look = kLooks[clip];
  const auto wave = [&](int cycles) { return sinTurn(frame * 4096 * cycles / look.steps); };
  PaintControls c;
  c.squash = kOval;
  // A fidget's: from none at its first step up to whole and back to none
  // after its last, and working's eyes on the keys, which it leaves and
  // comes back to.
  const int in = sinTurn(frame * 2048 / look.steps), whole = std::min(4096, in * 2);
  const auto fromKeys = [&](int gazeUp) {
    c.gazeUp = -200 + (gazeUp + 200) * whole / 4096;
    c.nod = 40 - 40 * whole / 4096;
  };
  switch (clip) {
    case int(MiniPose::kWorking):
      // A typing bob, two taps a second; a slow sway; eyes on the keys and
      // a blink once a loop.
      c.squash += 240 * wave(7) / 4096;
      c.lean = 260 * wave(1) / 4096;
      c.gaze = c.lean / 3;
      c.gazeUp = -200;
      c.nod = 40;
      c.blink = frame == 19 ? 3600 : frame == 20 ? 1800 : 0;
      break;
    case int(MiniPose::kAsking): {
      // Taller, eyes wide, a little hop: up for half the loop, then down
      // on the desk, squashing as it lands.
      const int s = wave(1);
      c.squash += 360 + (s > 0 ? 80 * s / 4096 : 320 * s / 4096);
      c.lift = s > 0 ? 240 * s / 4096 : 0;
      c.eyeSize = 4700;
      c.gazeUp = 120;
      break;
    }
    case int(MiniPose::kDone):
      // Content: a slow breath, a gentle sway.
      c.squash += 140 * wave(1) / 4096;
      c.lean = 160 * wave(1) / 4096;
      break;
    case int(MiniPose::kFailed):
      // Drooped: flatter, leaning over, looking down.
      c.squash += -480 + 90 * wave(1) / 4096;
      c.lean = -280 + 60 * wave(1) / 4096;
      c.gazeUp = -160;
      break;
    case int(MiniPose::kIdle):
      // Asleep, sunk a little lower: a slow breath.
      c.squash += -300 + 200 * wave(1) / 4096;
      break;
    case kLookRound:
      // One side, then the other.
      c.gaze = 520 * wave(1) / 4096;
      c.lean = 200 * wave(1) / 4096;
      c.squash += 120 * in / 4096;
      fromKeys(100);
      break;
    case kHop: {
      const int s = wave(2);
      c.squash += s > 0 ? 160 * s / 4096 : 340 * s / 4096;
      c.lift = s > 0 ? 260 * s / 4096 : 0;
      fromKeys(60);
      break;
    }
    case kYawn:
      // Up tall, its eyes shut and its mouth open, then down.
      c.squash += 460 * in / 4096;
      c.blink = whole;
      fromKeys(160);
      break;
    case kWiggle:
      c.lean = 420 * wave(3) / 4096 * whole / 4096;
      c.squash += 60 * wave(6) / 4096;
      fromKeys(40);
      break;
    case kTurnOver:
      // Rolls to one side, then the other, and settles.
      c.squash += -300 + 160 * in / 4096;
      c.lean = 380 * wave(1) / 4096;
      break;
  }
  return c;
}

// The clip at `frame` on the scratch surface: the body, then the face.
void drawClip(Minis& m, int clip, int frame) {
  ++drawnPictures;
  const PaintControls c = controlsFor(clip, frame);
  paintSmall(m.scratch, c, m.room);
  paintArt(m.scratch, faceFor(m, clip), c, 0);
}

// Where a slot is: a clip, and a step of it.
struct Step {
  int clip, frame;
};
// Which of `n` fidgets slot `slot` plays in round `round` of its pose, or
// -1: the same each time it's asked, and each slot its own.
int fidgetIn(int slot, uint32_t round, int n) {
  // Rounds in fours, one fidget in each, somewhere in its first three.
  static_assert(kFidgetEvery == 4, "the draw below is of three rounds");
  uint32_t h = (round / kFidgetEvery * 8 + uint32_t(slot) + 1) * 2654435761u;
  h ^= h >> 15, h *= 2246822519u, h ^= h >> 13;
  return round % kFidgetEvery == h % 3 ? int((h >> 8) % uint32_t(n)) : -1;
}
Step stepOf(int slot, MiniPose pose, uint32_t now) {
  const Look& look = kLooks[int(pose)];
  const uint32_t step = (now + uint32_t(slot) * kSlotPhaseMs) / look.ms;
  const int frame = int(step % look.steps);
  int clip = int(pose);
  if (pose == MiniPose::kWorking) {
    const int f = fidgetIn(slot, step / look.steps, 4);
    if (f >= 0) clip = kLookRound + f;
  } else if (pose == MiniPose::kIdle && fidgetIn(slot, step / look.steps, 1) == 0) {
    clip = kTurnOver;
  }
  return frame < kLooks[clip].steps ? Step{clip, frame} : Step{int(pose), frame};
}
// The clips a pose plays: its loop, then its fidgets, [first, last].
void fidgetsOf(MiniPose pose, int& first, int& last) {
  first = 0, last = -1;
  if (pose == MiniPose::kWorking) first = kLookRound, last = kWiggle;
  if (pose == MiniPose::kIdle) first = last = kTurnOver;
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
  // The pictures: about 760 KB on the AMOLED.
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
  drawClip(m, int(MiniPose::kWorking), 0);
  int foot = 0;
  for (int y = 0; y < sh; ++y)
    for (int x = 0; x < sw; ++x)
      if (m.scratch.pixels[y * sw + x]) foot = y;
  m.x0 = pad, m.y0 = std::max(0, foot + 2 - h);
  return minis;
}

// Draws `clip` at step `frame` on the scratch surface and copies it into
// `p`: its pixels and spans. Whether its pixels changed.
bool make(Minis& m, int clip, int frame, Picture& p) {
  drawClip(m, clip, frame);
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

// Slot `s` shows `p`, the picture at `at` of its pose's; whether its pixels
// changed.
bool show(Slot& s, const Picture* p, Step at) {
  const bool changed = s.version != p->version;
  s.shows = p, s.showsPose = s.pose, s.clip = at.clip, s.frame = at.frame, s.version = p->version;
  return changed;
}

Picture& kept(Minis& m, int clip, int frame) { return m.pictures[firstOf(clip) + frame]; }

// The nearest step at or before `at` in its clip whose picture is kept; a
// frame of -1 for none.
Step nearestKept(Minis& m, Step at) {
  const int steps = kLooks[at.clip].steps;
  for (int k = 0; k < steps; ++k) {
    const int f = (at.frame - k + steps) % steps;
    if (kept(m, at.clip, f).version) return {at.clip, f};
  }
  return {at.clip, -1};
}

// Draws the picture at `at` into its place, its version another's of the
// clip with the same pixels, else a new one.
void makeKept(Minis& m, Step at) {
  Picture& p = kept(m, at.clip, at.frame);
  make(m, at.clip, at.frame, p);
  const size_t bytes = size_t(m.w) * m.h * 2;
  p.version = 0;
  for (int f = 0; f < kLooks[at.clip].steps && !p.version; ++f) {
    const Picture& o = kept(m, at.clip, f);
    if (&o != &p && o.version && !std::memcmp(o.pixels, p.pixels, bytes)) p.version = o.version;
  }
  if (!p.version) p.version = newVersion();
}

// The next of `clip`'s pictures not drawn yet, from `from` on, drawn;
// whether there was one.
bool makeNext(Minis& m, int clip, int from) {
  const int steps = kLooks[clip].steps;
  for (int k = 0; k < steps; ++k) {
    const Step at{clip, (from + k) % steps};
    if (!kept(m, at.clip, at.frame).version) return makeKept(m, at), true;
  }
  return false;
}

// With pictures kept: each slot shows the step its pose is at (holding
// still while unseen), else the nearest before it that's drawn. One picture
// drawn a frame at most, never a burst: first for a slot with none of its
// clip's yet, in slot order; then the step a slot is at, from where the last
// frame's left off; then, while seen, the next not drawn of a pose shown,
// and of its fidgets.
int tendKept(Minis& m, int count, uint32_t now, bool seen) {
  Step want[kMinis];
  int changed = 0;
  bool drew = false;
  for (int i = 0; i < count; ++i) {
    const Slot& s = m.slots[i];
    want[i] = !s.current() || seen ? stepOf(i, s.pose, now) : Step{s.clip, s.frame};
  }
  for (int i = 0; i < count && !drew; ++i)
    if (nearestKept(m, want[i]).frame < 0) makeKept(m, want[i]), drew = true;
  for (int k = 0; k < count; ++k) {
    const int i = (m.next + k) % count;
    Slot& s = m.slots[i];
    if (!drew && !kept(m, want[i].clip, want[i].frame).version) {
      makeKept(m, want[i]), drew = true;
      m.next = (i + 1) % count;
    }
    const Step at = nearestKept(m, want[i]);
    if (at.frame >= 0 && (!s.current() || s.clip != at.clip || s.frame != at.frame))
      changed += show(s, &kept(m, at.clip, at.frame), at);
  }
  for (int i = 0; i < count && !drew && seen; ++i) drew = makeNext(m, int(m.slots[i].pose), want[i].frame + 1);
  for (int i = 0; i < count && !drew && seen; ++i) {
    int first, last;
    fidgetsOf(m.slots[i].pose, first, last);
    for (int clip = first; clip <= last && !drew; ++clip) drew = makeNext(m, clip, 0);
  }
  return changed;
}

// With none kept: one slot a frame drawn again into its own picture, first
// one not showing its pose yet, in slot order; else, while seen, one whose
// pose has moved on a step, the first due from where the last frame's left
// off.
int tendOwn(Minis& m, int count, uint32_t now, bool seen) {
  auto refresh = [&](int i, Step at) {
    Slot& s = m.slots[i];
    const bool was = s.current();
    if (make(m, at.clip, at.frame, s.own) || !was) s.own.version = newVersion();
    return int(show(s, &s.own, at));
  };
  for (int i = 0; i < count; ++i)
    if (!m.slots[i].current()) return refresh(i, stepOf(i, m.slots[i].pose, now));
  if (!seen) return 0;
  for (int k = 0; k < count; ++k) {
    const int i = (m.next + k) % count;
    const Step at = stepOf(i, m.slots[i].pose, now);
    if (at.clip == m.slots[i].clip && at.frame == m.slots[i].frame) continue;
    m.next = (i + 1) % count;
    return refresh(i, at);
  }
  return 0;
}

// An agent's colour on Boop's own blue: every pixel keeps its light and its
// shade, so the gel's shine stays white and its eyes dark, and only what
// colour it has turns. `ink` is the lane's hue whole; `deep` how much of
// the gel's own depth of colour it takes, `light` its brightness, in 256ths.
struct Coat {
  uint8_t r, g, b;
  int16_t deep, light;
};
constexpr Coat kCoats[] = {
    {0, 255, 239, 205, 230},   // teal
    {255, 0, 178, 154, 266},   // rose
    {94, 0, 255, 169, 276},    // lilac
    {119, 255, 0, 174, 236},   // lime
    {255, 214, 150, 30, 262},  // pearl
};
constexpr int kCoated = sizeof kCoats / sizeof kCoats[0];  // the lane after them is Boop's own blue
static_assert(kCoated + 1 == Stream::kSlots, "a coat for every slot but the blue one");
struct Coater {
  int less[3], light;
  explicit Coater(const Coat& c)
      : less{(255 - c.r) * c.deep / 255, (255 - c.g) * c.deep / 255, (255 - c.b) * c.deep / 255}, light(c.light) {}
  uint16_t operator()(uint16_t px) const {
    const int r = (px >> 11) * 2, g = px >> 5 & 63, b = (px & 31) * 2;
    const int most = std::max({r, g, b}), depth = most - std::min({r, g, b});
    // Redder than green is only ever a cheek, over the gel's blue: its own
    // pink, as over any coat.
    if (r > g) return uint16_t((most >> 1) << 11 | (most * 9 / 16) << 5 | (most * 10 / 16) >> 1);
    const auto part = [&](int k) { return std::clamp((most * 256 - depth * less[k]) / 256 * light / 256, 0, 63); };
    return uint16_t((part(0) >> 1) << 11 | part(1) << 5 | part(2) >> 1);
  }
};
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

void paintMini(Surface& s, int slot, int x, int y, int alpha, int lane) {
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
    if (lane >= 0 && lane < kCoated) {
      const Coater coat(kCoats[lane]);
      for (int i = 0; i < x1 - x0; ++i) to[i] = mix565(0, coat(from[i]), alpha);
    } else if (alpha >= 255)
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
