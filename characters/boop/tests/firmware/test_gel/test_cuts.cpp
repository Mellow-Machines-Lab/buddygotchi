// Never a cut: whatever leaves the screen or comes onto it fades, moves or
// springs there over several frames, and only what needs you shows at once.
// Each is drawn as the board draws it, 16 ms and 33 ms a frame, and no frame
// may change more of it than its share.
#include <unity.h>

#include <algorithm>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <vector>

#include "app/behaviour.h"
#include "render/gel/face.h"
#include "render/gel/finish.h"
#include "render/gel/lane.h"
#include "render/tags.h"

using namespace render;
using namespace render::gel;

namespace {

constexpr int kW = 502, kH = 410;

struct Stage {
  linkkit::Rng rng;
  app::Behaviour b{std::make_unique<GelFace>()};
  app::Model m;
  std::vector<uint16_t> px = std::vector<uint16_t>(size_t(kW) * kH);
  Surface s{kW, kH, px.data(), 110};
  Strip strip;
  CardShow card;
  Drawer drawer;
  DoneShow done;
  const char* note = nullptr;
  int dy = 0;
  uint32_t t = 0;
  const uint32_t step;
  explicit Stage(uint32_t frame, const char* kinds = "ww") : step(frame) {
    b.reset(0, rng);
    m.mood = Mood::kCalm, m.base = kinds[0] ? SceneState::kWorking : SceneState::kIdle;
    m.act = SceneState::kToolUse, m.when = reached(tagBit("day") | tierBit(1));
    b.onState(m, 0);
    static const char* const kNames[] = {"", "bbb", "ccc"};
    strip.pipCount = strip.total = int(std::strlen(kinds)), strip.watch = strip.pipCount ? 0 : -1, strip.who = "aaa";
    for (int i = 0; i < strip.pipCount; ++i)
      strip.pipKind[i] = kinds[i], strip.pipSlot[i] = int8_t(i), strip.pipId[i] = uint32_t(10 + i),
      strip.pipName[i] = kNames[i];
    face().drawer(&drawer);
  }
  GelFace& face() { return static_cast<GelFace&>(b.face()); }
  void frame() {
    t += step;
    if (t % 10000 < step) b.onState(m, t);
    b.advance(t, rng);
    face().card(card);
    SceneShow show = b.show(t);
    show.dy = dy;
    Canvas canvas{nullptr};
    face().draw(canvas, &s, show, t, nullptr, note, SignShow{}, done, strip, false);
  }
  void run(uint32_t ms) {
    for (const uint32_t until = t + ms; t < until;) frame();
  }
  // How much light there is in a box, and across where its middle is.
  long light(int x0, int y0, int x1, int y1, int* middle = nullptr) const {
    long sum = 0, at = 0;
    for (int y = y0; y < y1; ++y)
      for (int x = x0; x < x1; ++x) {
        const uint16_t p = px[size_t(y) * kW + x];
        const int l = (p >> 11) + (p >> 6 & 31) + (p & 31);
        sum += l, at += long(l) * x;
      }
    if (middle && sum) *middle = int(at / sum);
    return sum;
  }
  // The body's top, canvas px, in the column `x`.
  int crown(int x) {
    int y = 0;
    while (y < kHeight && !face().bodyAt(x, y)) ++y;
    return y;
  }
};

// The largest change of `value` from one frame to the next over `ms`.
template <typename Value>
long largest(Stage& s, uint32_t ms, Value value) {
  long most = 0, last = value();
  for (const uint32_t until = s.t + ms; s.t < until;) {
    s.frame();
    const long now = value();
    most = std::max(most, std::labs(now - last)), last = now;
  }
  return most;
}

const uint32_t kFrames[] = {16, 33};

}  // namespace

// comes down from where the finish had it.
void test_a_finish_cut_short_goes_by_steps() {
  for (const uint32_t ms : kFrames) {
    Stage s(ms, "");
    s.run(500);
    app::ReactionIn in;
    in.anim = SceneState::kTaskComplete, in.outcome = Outcome::kSuccess, in.loops = 3, in.key = 7;
    in.variant = uint8_t(finishVariant(Finish::kGoldRush));
    TEST_ASSERT_NULL(s.b.admit(in, s.t));
    s.b.play(in, s.t);
    s.run(1200);
    TEST_ASSERT_TRUE(s.face().engine().scenes.finishShow().on);
    const auto gold = [&] { return s.light(0, 60, kW, 330); };
    const long full = gold();
    s.m.attn = true, s.m.attnId = 5, s.m.attnKind = AttnKind::kApprove;
    std::strcpy(s.m.agent, "claude");
    s.b.onState(s.m, s.t);
    const long crown = largest(s, 48, [&] { return long(s.crown(160)); });
    TEST_ASSERT_LESS_THAN(10, crown);
    TEST_ASSERT_GREATER_THAN(full / 3, gold());
    TEST_ASSERT_LESS_THAN(full * 3 / 5, largest(s, 800, gold));
    TEST_ASSERT_LESS_THAN(full * 3 / 5, gold());
  }
}

// A press's dip lands over a few frames, finer than a canvas px.
void test_a_press_dips_by_steps() {
  for (const uint32_t ms : kFrames) {
    Stage s(ms);
    s.run(500);
    const auto dip = [&] { return long(s.dy * 16 + s.face().engine().dipMore16); };
    long last = dip();
    for (const int to : {3, 0}) {
      s.dy = to;
      for (int i = 0; i < 20; ++i) {
        s.frame();
        TEST_ASSERT_LESS_THAN(3 * 16 * 2 / 3, std::labs(dip() - last));
        last = dip();
      }
      TEST_ASSERT_EQUAL(to * 16, last);
    }
  }
}

// the floor and into its squash as it lands, both as far as ever.
void test_a_finishs_hop_snaps_over_two_frames() {
  const Surface s{kW, kH, nullptr, 110};
  int least = 1 << 20, most = -(1 << 20), step = 0, last = 0;
  for (int age = 0; age < 1200; age += 8) {
    const int now = finishPose(s, Finish::kConfetti, age, 300).squash;
    if (age) step = std::max(step, std::abs(now - last));
    least = std::min(least, now), most = std::max(most, now), last = now;
  }
  TEST_ASSERT_LESS_THAN((most - least) * 2 / 5, step);
  TEST_ASSERT_GREATER_THAN(2800, most - least);
}
