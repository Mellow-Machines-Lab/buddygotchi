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

// A card with a picture: two files' changes.
CardShow changes() {
  CardShow c;
  c.on = true, c.pic = 'c', c.slot = 0, c.agent = "Claude", c.rows = 2, c.ms = 60000;
  c.file[0] = "nav.test.ts", c.file[1] = "Nav.css", c.added[0] = 35, c.added[1] = 48, c.removed[1] = 15;
  return c;
}

const uint32_t kFrames[] = {16, 33};

}  // namespace

// A card that comes, leaves or gives way to another, and the desk Boop leaves
// for it: its words fade, and so does the desk with its light.
void test_a_card_fades_as_it_comes_and_goes() {
  for (const uint32_t ms : kFrames) {
    Stage s(ms);
    s.run(1500);
    const auto files = [&] { return s.light(30, 100, 110, 170); };
    const auto desk = [&] { return long(s.face().engine().deskShows); };
    s.card = changes();
    long deskStep = 0, last = desk();
    const long came = largest(s, 1200, [&] {
      deskStep = std::max(deskStep, std::labs(desk() - last)), last = desk();
      return files();
    });
    const long whole = files();
    TEST_ASSERT_GREATER_THAN(1000, whole);
    TEST_ASSERT_LESS_THAN(whole * 2 / 5, came);
    TEST_ASSERT_EQUAL(0, desk());
    s.card = CardShow{};
    s.frame();
    TEST_ASSERT_GREATER_THAN(whole / 2, files());
    TEST_ASSERT_LESS_THAN(whole * 2 / 5, largest(s, 1200, [&] {
                            deskStep = std::max(deskStep, std::labs(desk() - last)), last = desk();
                            return files();
                          }));
    TEST_ASSERT_EQUAL(255, desk());
    TEST_ASSERT_LESS_OR_EQUAL(255 * 33 / 120 + 2, deskStep);
  }
}

// A request takes the screen from a card at once: its top line stands whole
// in its first frame, while the card's words still fade under it.
void test_a_request_shows_at_once_over_a_card_that_goes() {
  for (const uint32_t ms : kFrames) {
    Stage s(ms);
    s.run(500);
    s.card = changes();
    s.run(1200);
    const long card = s.light(30, 100, 110, 170);
    s.card = CardShow{};
    s.strip.pipKind[0] = 'n', s.strip.agent = "claude", s.strip.name = "aaa", s.strip.attnKind = 'n';
    s.frame();
    const long line = s.light(120, 10, 382, 50);
    TEST_ASSERT_GREATER_THAN(card / 2, s.light(30, 100, 110, 170));
    s.run(1500);
    TEST_ASSERT_INT_WITHIN(s.light(120, 10, 382, 50) / 5, s.light(120, 10, 382, 50), line);
    TEST_ASSERT_EQUAL(0, s.light(0, 100, 40, 170));
  }
}

// The list over a card with a picture: Boop goes to the list from where the
// card has it, and back, never across the screen in a frame.
void test_boop_goes_to_the_list_from_where_the_card_has_it() {
  for (const uint32_t ms : kFrames) {
    Stage s(ms);
    s.card = changes();
    s.run(1500);
    // Where the body's middle is, by the columns it covers.
    const auto across = [&] {
      long sum = 0, n = 0;
      for (int x = 0; x < kWidth; x += 2)
        for (int y = 0; y < kHeight; y += 4)
          if (s.face().bodyAt(x, y)) sum += x, ++n;
      return n ? sum / n : -1;
    };
    const long stood = across();
    TEST_ASSERT_GREATER_THAN(200, stood);
    for (const int way : {1, -1}) {
      long last = across(), most = 0;
      for (uint32_t open = 0; open < 320; open += ms) {
        const int part = int(std::min<uint32_t>(320, open + ms)) * 1000 / 320;
        s.drawer.open = way > 0 ? part : 1000 - part;
        s.frame();
        const long now = across();
        if (now >= 0 && last >= 0) most = std::max(most, std::labs(now - last));
        last = now;
      }
      TEST_ASSERT_LESS_THAN(stood * int(ms) / 100, most);
    }
    TEST_ASSERT_INT_WITHIN(4, stood, across());
  }
}

// The list's first pull: the agents' row and the top line go as it comes up
// over them, not as it starts.
void test_the_row_goes_as_the_list_comes_over_it() {
  Stage s(16);
  s.run(1500);
  const auto row = [&] { return s.light(100, 335, 402, 380); };
  const auto line = [&] { return s.light(120, 10, 382, 40); };
  const long rowWas = row(), lineWas = line();
  s.drawer.open = 10;
  s.frame();
  TEST_ASSERT_GREATER_THAN(rowWas * 4 / 5, row());
  TEST_ASSERT_GREATER_THAN(lineWas * 4 / 5, line());
  s.drawer.open = kDrawerCovers / 2;
  s.frame();
  TEST_ASSERT_LESS_THAN(lineWas * 4 / 5, line());
  TEST_ASSERT_GREATER_THAN(lineWas / 4, line());
  s.drawer.open = kDrawerCovers;
  s.frame();
  TEST_ASSERT_EQUAL(0, line());
}

// A finish cut short, by a request or the list: its gold drains and Boop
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

// A swipe to the next agent: the name before goes on out and the next comes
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

// The dark edge round the top line, as the body comes up into it: it
// fades in and out, with the words at their full strength.
void test_the_dark_edge_fades() {
  for (const uint32_t ms : kFrames) {
    Stage s(ms);
    s.run(1500);
    // The body all at once under the line, so only the edge still moves.
    const auto shows = [&](int dy) {
      s.t += s.step;
      paintFrame(s.s, const_cast<Engine&>(s.face().engine()), false, dy, nullptr, {}, s.strip, {}, rig::kRest, nullptr,
                 0, nullptr, s.t);
      return s.light(150, 20, 352, 52);
    };
    shows(0);
    const long bare = shows(-150);
    long last = bare, most = 0;
    for (uint32_t k = 0; k < 400; k += ms) {
      const long now = shows(-150);
      most = std::max(most, last - now), last = now;
    }
    TEST_ASSERT_LESS_THAN(bare - bare / 40, last);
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

// A sign that comes while another is up takes its place from where it is: the
// board stays as it is, with no gap between them.
void test_a_sign_takes_over_where_the_last_one_is() {
  for (const uint32_t ms : kFrames) {
    Stage s(ms);
    s.done.agent = "claude", s.done.thread = "first thing", s.done.outcome = Outcome::kSuccess;
    s.run(500);
    const auto pill = [&] { return s.light(100, 270, 402, 327); };
    for (s.done.signMs = 0; s.done.signMs < 1500; s.done.signMs += int(ms)) s.frame();
    const long up = pill();
    TEST_ASSERT_GREATER_THAN(1000, up);
    s.done.thread = "other thing";
    for (s.done.signMs = 0; s.done.signMs < 1000; s.done.signMs += int(ms)) {
      s.frame();
      TEST_ASSERT_INT_WITHIN(up / 6, up, pill());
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

// A finish's hop snaps, but over two frames: into its stretch as it leaves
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
