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

// in, each a little a frame, and never one in the other's place.
void test_the_names_pass_as_the_agent_changes() {
  for (const uint32_t ms : kFrames) {
    Stage s(ms);
    s.run(1500);
    const auto line = [&](int* at) { return s.light(60, 8, 442, 44, at); };
    int at = 0;
    const long whole = line(&at);
    for (int dx = 0; dx >= -90; dx -= 15) s.face().swipe(dx), s.frame();
    s.face().swipe(0);
    s.strip.watch = 1, s.strip.who = "bbb", s.strip.pipName[0] = "aaa", s.strip.pipName[1] = "";
    int last = 0;
    long before = line(&last);
    bool gone = false;
    for (uint32_t k = 0; k < 600; k += ms) {
      s.frame();
      int now = last;
      const long lit = line(&now);
      gone |= lit < whole / 4;
      // Only while there's enough of it to see.
      if (lit > whole / 4 && before > whole / 4) TEST_ASSERT_INT_WITHIN(24, last, now);
      last = now, before = lit;
    }
    TEST_ASSERT_TRUE(gone);
    TEST_ASSERT_INT_WITHIN(8, at, last);
    TEST_ASSERT_GREATER_THAN(whole * 3 / 4, line(nullptr));
  }
}

// fades in and out, with the words at their full strength.
void test_the_capsule_fades() {
  for (const uint32_t ms : kFrames) {
    Stage s(ms);
    s.run(1500);
    // The body all at once under the line, so only the capsule still moves.
    const auto shows = [&](int dy) {
      s.t += s.step;
      paintFrame(s.s, const_cast<Engine&>(s.face().engine()), false, dy, nullptr, {}, s.strip, {}, rig::kRest, nullptr,
                 0, nullptr, s.t);
      return s.light(150, 16, 352, 20);
    };
    shows(0);
    const long bare = shows(-150);
    long last = bare, most = 0;
    for (uint32_t k = 0; k < 400; k += ms) {
      const long now = shows(-150);
      most = std::max(most, last - now), last = now;
    }
    TEST_ASSERT_LESS_THAN(bare / 2, last);
    TEST_ASSERT_LESS_THAN((bare - last) / 2, most);
  }
}

// The words in the lane come and go by fades, the row after them.
void test_the_lanes_words_fade() {
  for (const uint32_t ms : kFrames) {
    Stage s(ms, "");
    s.run(1500);
    const auto lane = [&] { return s.light(60, 330, 442, 405); };
    const long quiet = lane();
    s.note = "Someone hid under the desk";
    s.run(500);
    const long whole = lane();
    TEST_ASSERT_GREATER_THAN(quiet + 1000, whole);
    s.note = nullptr;
    TEST_ASSERT_LESS_THAN((whole - quiet) * 3 / 5, largest(s, 600, lane));
    s.note = "Someone hid under the desk";
    TEST_ASSERT_LESS_THAN((whole - quiet) * 3 / 5, largest(s, 600, lane));
  }
}

// pill never drops out of sight between them.
void test_a_sign_takes_over_where_the_last_one_is() {
  for (const uint32_t ms : kFrames) {
    Stage s(ms);
    s.done.agent = "claude", s.done.thread = "first thing", s.done.outcome = Outcome::kSuccess;
    s.run(500);
    const auto pill = [&] { return s.light(100, 330, 402, 405); };
    for (s.done.signMs = 0; s.done.signMs < 1500; s.done.signMs += int(ms)) s.frame();
    const long up = pill();
    TEST_ASSERT_GREATER_THAN(1000, up);
    s.done.thread = "other thing";
    for (s.done.signMs = 0; s.done.signMs < 1000; s.done.signMs += int(ms)) {
      s.frame();
      TEST_ASSERT_GREATER_THAN(up / 2, pill());
    }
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
