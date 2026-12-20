#include "render/gel/painter.h"
#include "render/gel/engine.h"
#include "render/gel/hands.h"
#include "render/gel/pastimes.h"
#include "render/gel/raster.h"
#include "render/gel/subpixel.h"
#include "render/gel/lane.h"
#include "render/gel/router.h"
#include "render/palette.h"
#include "render/tags.h"
namespace render::gel {
namespace {
// A hand's radius on the keys, px: a pad about as wide as two keys.
constexpr int kDeskHandPx = 13;
// What the desk's monitor shows (paintProps).
enum class MonitorIcon : uint8_t { kPencil, kGlass, kPrompt, kFlask, kHourglass, kCross, kClock, kTick };
// A word forward that hit: a failure or a timeout, not your no.
bool fails(const Stream::Call& c) {
  return c.live && callMove(c.style) == CallMove::kHit && c.style != CallStyle::kNo;
}
MonitorIcon monitorIcon(const Stream* stream, uint32_t now, Activity activity) {
  if (stream && fails(stream->call) && now - stream->call.at < Stream::kCallMs)
    return stream->call.style == CallStyle::kTimeout ? MonitorIcon::kClock : MonitorIcon::kCross;
  const Stream::ActNow act = stream ? stream->actNow(now) : Stream::ActNow{};
  if (act.shows() && act.result != ActResult::kRunning)
    return act.result == ActResult::kPass ? MonitorIcon::kTick : MonitorIcon::kCross;
  if (act.shows() && act.kind == ActKind::kTests) return MonitorIcon::kFlask;
  switch (activity) {
    case Activity::kLooking: return MonitorIcon::kGlass;
    case Activity::kRunning: return MonitorIcon::kPrompt;
    case Activity::kWaiting: return MonitorIcon::kHourglass;
    default: return MonitorIcon::kPencil;
  }
}
// How far up a paw flails for a failure that landed: for kFlailMs after
// the knock, the paws by turns every 90 ms.
constexpr uint32_t kFlailMs = 1100;
int flailLift(const Stream* stream, uint32_t now, int side) {
  if (!stream || !fails(stream->call)) return 0;
  const uint32_t landed = stream->call.at + callFlightMs(stream->call.style);
  if (int32_t(now - landed) < 0 || now - landed >= kFlailMs) return 0;
  return ((now - landed) / 90 + (side > 0 ? 1 : 0)) % 2 ? 34 : 4;
}
}  // namespace
int tapLift(const Scenes& s, int side) {
  const int age = F(s.ageMs).integer();
  for (int i = 0; i < s.recipe.count; ++i) {
    const auto& k = s.recipe.contacts[i];
    if (k.kind != kKey || k.side != side) continue;
    const int d = F(k.at).integer() - age;
    if (d >= 0 && d < kTapMs) return kTapLift * 4 * d * (kTapMs - d) / (kTapMs * kTapMs);
  }
  return 0;
}

int briskLift(int phase, int side) {
  const int p = (phase + (side > 0 ? kBeat : 0)) % (2 * kBeat), d = (2 * kBeat - p) % (2 * kBeat);
  const int tap = kTapBeat;
  return d < tap ? kBriskLift * 4 * d * (tap - d) / (tap * tap) : 0;
}

int typeLift(uint32_t ms, int side, bool brisk) {
  // Each paw taps every other kTypeMs (kBriskMs, brisk), the right's between the left's.
  const int every = brisk ? kBriskMs : kTypeMs, most = brisk ? kBriskLift : kTypeLift, tap = brisk ? kBriskTapMs : kTapMs;
  const int period = 2 * every, p = int((ms + (side > 0 ? every : 0)) % period), d = (period - p) % period;
  return d < tap ? most * 4 * d * (tap - d) / (tap * tap) : 0;
}

// No card stands over the body any more: the top line says needs you
// (render/gel/lane.h). Nothing for a clear to keep.
int opaqueCards(const Surface&, const Engine&, Box*) { return 0; }

void paintProps(Surface& surface, const Engine& e, const Paws* paws, const Stream* stream, uint32_t streamNow,
                const CardShow* held) {
  if (!surface.pixels) return;
  Raster r{surface};
  auto& s = e.scenes;
  auto state = s.route.state;
  int w = surface.width, h = surface.height;
  auto x = [&](int p) { return w * p / 1000; };
  auto y = [&](int p) { return h * p / 1000; };
  auto round = [&](int a, int b, int c, int d, int radius, uint16_t ink) {
    r.round(x(a), y(b), x(c), y(d), x(radius), ink);
  };
  // The desk and what's on it, a row of the scene's: kSceneLift up from
  // where it was laid out, as the body stands.
  const int scene = sceneLift(h);
  auto desk = [&](int a, int b, int c, int d, int radius, uint16_t ink) {
    r.round(x(a), y(b) - scene, x(c), y(d), x(radius), ink);
  };
  const uint16_t dark = rgb565(20, 55, 72), green = rgb565(140, 223, 203), light = rgb565(184, 233, 245),
                 blue = rgb565(100, 184, 207);
  F contact = s.envelope(e.timeMs(), kKey);
  if (s.desk.x > q(.001)) {
    r.alpha = (s.desk.x * 255).integer();
    desk(150, 749, 700, 21, 10, rgb565(25, 59, 77));
    // The frame lights in the agent's colour while Boop holds its card, and
    // in the watched one's with several agents, so you know whose it is.
    const int slot = held && held->slot >= 0 ? held->slot : watchedSlot();
    const bool lit = slot >= 0 && slot < Stream::kLanes;
    desk(100, 600, 184, 116, 12, lit ? kLaneInk[slot] : blue);
    desk(104, 604, 176, 108, 10, dark);
    desk(114, 611, 156, 89, 8, rgb565(7, 24, 32));
    desk(178, 715, 26, 32, 8, dark);
    desk(140, 739, 98, 10, 5, blue);
    // The monitor says what the work is, in one icon that fills it: a
    // pencil writing as it types, a magnifying glass drifting as it looks,
    // a prompt as something runs, a flask filling as the tests run, an
    // hourglass as it waits. A failure landing turns it to a red cross, a
    // timeout to an amber clock, and a work act's result to a tick or a
    // cross, for as long as each shows.
    const auto deskState = isDesk(state) ? state : s.route.baseState;
    const uint32_t ms = uint32_t(F(e.timeMs()).integer());
    const MonitorIcon icon = monitorIcon(stream, streamNow, activityOf(deskState));
    if (icon == MonitorIcon::kCross || icon == MonitorIcon::kClock)
      desk(114, 611, 156, 89, 8, icon == MonitorIcon::kCross ? rgb565(70, 18, 20) : rgb565(62, 42, 6));
    else if (icon == MonitorIcon::kTick)
      desk(114, 611, 156, 89, 8, rgb565(16, 52, 28));
    const int cx = x(192), cy = y(656) - scene;
    const uint16_t clay = rgb565(kClayRgb), sage = rgb565(kSageRgb), amber = rgb565(kAmberRgb);
    auto seg = [&](int ax, int ay, int bx, int by, int width, uint16_t ink) {
      r.line({cx + ax, cy + ay}, {cx + bx, cy + by}, width, ink);
    };
    // A row of px, `from` across `n`.
    auto row = [&](int yy, int from, int n, uint16_t ink) { r.round(cx + from, cy + yy, n, 1, 0, ink); };
    // A triangle wave over `period` ms, 0 … `span` and back.
    auto swing = [&](int period, int span) {
      const int at = int(ms % uint32_t(period)), half = period / 2;
      return (at < half ? at : period - at) * span / half;
    };
    switch (icon) {
      case MonitorIcon::kPencil: {
        // It writes a line left to right, then lifts and starts again.
        const int go = std::min(int(ms % 2400), 2000) * 40 / 2000, px = -20 + go;
        if (go > 1) seg(-22, 13, -22 + go, 13, 2, green);
        seg(px, 9, px + 18, -9, 6, light);
        seg(px - 3, 12, px, 9, 3, green);
        break;
      }
      case MonitorIcon::kGlass: {
        const int dx = swing(2800, 18) - 9, dy = swing(1900, 6) - 3;
        r.ring(cx + dx - 16, cy + dy - 14, 20, 20, 10, 3, light);
        seg(dx + 1, dy + 3, dx + 11, dy + 13, 4, light);
        break;
      }
      case MonitorIcon::kPrompt:
        seg(-24, -9, -14, 0, 3, green);
        seg(-14, 0, -24, 9, 3, green);
        if (ms % 1000 < 600) r.round(cx - 8, cy + 5, 16, 5, 2, green);
        break;
      case MonitorIcon::kFlask: {
        // The liquid rises over 2.4 s, and again.
        const int level = 13 - std::min(int(ms % 3000), 2400) * 11 / 2400;
        for (int yy = level; yy <= 13; ++yy) {
          const int half = 4 + (yy + 5) * 10 / 19;
          if (yy >= -5) row(yy, -half + 2, 2 * half - 4, green);
        }
        seg(-4, -15, -4, -5, 2, light);
        seg(4, -15, 4, -5, 2, light);
        seg(-7, -15, 7, -15, 2, light);
        seg(-4, -5, -14, 14, 2, light);
        seg(4, -5, 14, 14, 2, light);
        seg(-14, 14, 14, 14, 2, light);
        break;
      }
      case MonitorIcon::kHourglass: {
        // The sand runs down over 4 s, and again.
        const int run = int(ms % 4000) * 11 / 4000;
        for (int yy = -11 + run; yy < 0; ++yy) row(yy, yy * 9 / 12, -yy * 9 / 6, blue);
        for (int yy = 12 - run; yy <= 12; ++yy) row(yy, -yy * 9 / 12, yy * 9 / 6, blue);
        seg(-11, -14, 11, -14, 3, light);
        seg(-11, 14, 11, 14, 3, light);
        seg(-9, -12, 9, 12, 2, light);
        seg(9, -12, -9, 12, 2, light);
        break;
      }
      case MonitorIcon::kCross:
        seg(-11, -11, 11, 11, 5, clay);
        seg(11, -11, -11, 11, 5, clay);
        break;
      case MonitorIcon::kClock:
        r.ring(cx - 14, cy - 14, 28, 28, 14, 3, amber);
        seg(0, 0, 0, -9, 3, amber);
        seg(0, 0, 7, 3, 3, amber);
        break;
      case MonitorIcon::kTick:
        seg(-12, 0, -3, 9, 5, sage);
        seg(-3, 9, 13, -9, 5, sage);
        break;
    }
  }
  // The keyboard and the paws: out with the desk, or alone while it types
  // along with you (Paws::keys).
  const int deskAlpha = (s.desk.x * 255).integer(), alongAlpha = paws ? paws->keys : 0;
  if (std::max(deskAlpha, alongAlpha) > 0) {
    const uint32_t ms = uint32_t(F(e.timeMs()).integer());
    // They go as it melts, which would leave them lying across its face.
    r.alpha = std::max(deskAlpha, alongAlpha) * (4096 - (paws ? paws->melted : 0)) / 4096;
    // The desk keeps the engine clock even while a touch borrows the face
    // and the recipe. Turn-taking, gaze and the monitor still follow the act.
    // Reading and running use a lighter stroke. A real wait rests both paws.
    const F looking = s.posed(Activity::kLooking), running = s.posed(Activity::kRunning),
            waiting = s.posed(Activity::kWaiting), working = clamp(F(1) - waiting, 0, 1);
    const F depth = clamp(F(1) - (looking + running) * q(.25), 0, 1);
    const int brisk = paws ? paws->brisk : 0;
    auto lift = [&](int side) {
      const int reach = deskAlpha >= alongAlpha ? typeLift(ms, side) * kTapLift / kTypeLift : 0;
      const int stroke = (depth * reach).integer();
      return (briskLift(paws ? paws->phase : 0, side) * brisk + stroke * (1000 - brisk)) / 1000;
    };
    desk(387, 713, 258, 30, 8, rgb565(49, 88, 107));
    for (int row = 0; row < 2; ++row)
      for (int key = 0; key < 9; ++key) {
        bool pressed = contact > q(.35) && key == (s.hasLast && s.last.side < 0 ? 2 : 6);
        // Give each landing a short glint even without a sound cue.
        if (deskAlpha > 192 && working > q(.75) && brisk < 500 && (key == 1 || key == 7)) {
          const int side = key == 1 ? -1 : 1;
          const uint32_t beat = (ms + (side > 0 ? kTypeMs : 0)) % (2 * kTypeMs);
          pressed = pressed || (beat < 75 && handsPlan().has(side, HandsAt::kDesk));
        }
        // Typing with you: the keys under a paw light as it comes down.
        if (brisk > 500 && (key == 1 || key == 2 || key == 6 || key == 7))
          pressed = pressed || lift(key < 4 ? -1 : 1) < kBriskLift / 3;
        desk(397 + key * 26, 718 + row * 10, 19, 6, 2, pressed ? light : rgb565(144, 170, 176));
      }
    for (int side : {-1, 1}) {
      const int i = side > 0;
      const int taps = (working * std::max(tapLift(s, side), lift(side))).integer();
      const int lift =
          taps + (paws ? paws->lift[i] : 0) +
          (looking * kLookingPaws.lift[i] + running * kRunningPaws.lift[i] + waiting * kWaitingPaws.lift[i]).integer();
      const int dx =
          (paws ? paws->dx[i] : 0) +
          (looking * kLookingPaws.dx[i] + running * kRunningPaws.dx[i] + waiting * kWaitingPaws.dx[i]).integer();
      // A failure landing: the paws flail up and down, by turns, a beat
      // after the knock.
      const int flail = flailLift(stream, streamNow, side);
      int yy = 711 + (s.hasLast && s.last.side == side ? (contact * 9).integer() : 0) - lift - flail;
      // Its hand, a pad flat on the keys, unless the hand's elsewhere.
      if (handsPlan().has(side, HandsAt::kDesk))
        paintHand(r, onKeys(x(500 + side * (78 + flail / 3) + dx), y(yy) - scene, kDeskHandPx));
    }
  }
  // Each prop's alpha is its ramped visibility; one fading out still draws
  // the content it last showed.
  const T now = e.timeMs();
  r.alpha = 255;
  if (F listening = s.visible(Scenes::kListeningProp, now); listening > F(0)) {
    r.alpha = (listening * 255).integer();
    // The mic and its label in a row over the head, centred together, the
    // label in the large font to read at arm's length, as the cards' do,
    // and clear of the dome's top. The ring breathes in sixteenths of a
    // pixel, two pixels wide, its outer edge 15.5 to 21.5 px out. Half the
    // scene's lift up, so the crown, lifted, stays clear of it.
    constexpr int kMic = 372, kLabel = 555;
    const int up = scene / 2;
    circle16(r, x(kMic) * 16 + 8, (y(144) - up) * 16 + 8, 15 * 16 - 8 + (s.listeningPulse * 96).integer(), 2 * 16,
             blue);
    r.round(x(kMic - 8), y(119) - up, x(16), y(31), x(8), light);
    r.line({x(kMic), y(153) - up}, {x(kMic), y(164) - up}, 2, blue);
    r.text("LISTENING", x(kLabel), y(144) - up, light, kLarge);
  }
  r.alpha = 255;
}
}  // namespace render::gel
