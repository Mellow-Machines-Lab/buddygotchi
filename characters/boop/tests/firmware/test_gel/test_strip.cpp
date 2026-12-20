// The one screen for any number of agents (render/gel/row.h): the top line's
// phrase for each state, and its fit; the row's order, capacity and boxes,
// inside the panel's corners and big enough for a finger; the title; what
// the finger hits; the lane's key; and the top line following a swipe.
#include <unity.h>

#include <cstring>
#include <string>
#include <vector>

#include "render/gel/face.h"
#include "render/gel/lane.h"
#include "render/gel/row.h"
#include "render/palette.h"

using namespace render;
using namespace render::gel;

namespace {

// The AMOLED's panel, its corners 110 px in radius.
constexpr int kW = 502, kH = 410, kCorner = 110;

// `kinds` as the strip's pips (one letter each), the first watched unless
// `watch` says, named a, b, c … but the watched one, named by `who`.
struct Several {
  Strip s;
  std::string names[Strip::kPips];
  Several(const char* kinds, int watch = 0, const char* who = "web", int total = 0) {
    const int n = int(std::strlen(kinds));
    s.pipCount = n, s.watch = watch, s.who = who, s.total = total ? total : n;
    for (int i = 0; i < n; ++i) {
      s.pipKind[i] = kinds[i], s.pipSlot[i] = int8_t(i % 4), s.pipId[i] = uint32_t(10 + i);
      names[i] = i == watch ? "" : std::string(1, char('a' + i)) + "-agent";
      s.pipName[i] = names[i].c_str();
      s.busy += kinds[i] == 'w';
    }
  }
};

bool inside(const Box& b, int y0, int y1, int radius = 0) {
  const int in = Surface::insetOf(kW, kH, kCorner, y0, y1, radius);
  return b.x0 >= in && b.x1 <= kW - in;
}

HeadLine head(const Strip& s, HeadFacts facts = {}) { return headLine(s, facts, kW, kH, kCorner); }

}  // namespace

// Each state the front agent can be in has its phrase, in its ink: needs
// you's three asks and an ask of no kind in amber, a finish's done (with its
// XP while it shows) in green, failed in clay, a reply, the work's term or
// "working", and resting.
void test_the_top_line_says_each_state() {
  struct Case {
    const char* kinds;
    const char* phrase;
    uint16_t ink;
  };
  const uint16_t amber = rgb565(kAmberRgb), grey = rgb565(kNarrationRgb);
  const Case cases[] = {{"nw", "needs your OK", amber},
                        {"qw", "has a question", amber},
                        {"pw", "has a plan", amber},
                        {"dw", "done", rgb565(kSageRgb)},
                        {"fw", "failed", rgb565(kClayRgb)},
                        {"aw", "replied", grey},
                        {"iw", "resting", grey},
                        {"ww", "working", grey}};
  for (const Case& c : cases) {
    const HeadLine l = head(Several(c.kinds).s);
    TEST_ASSERT_TRUE(l.shows);
    TEST_ASSERT_EQUAL_STRING_MESSAGE(c.phrase, l.phrase, c.kinds);
    TEST_ASSERT_EQUAL_HEX16_MESSAGE(c.ink, l.phraseInk, c.kinds);
    TEST_ASSERT_EQUAL_STRING("web", l.name);
    TEST_ASSERT_EQUAL(asksYou(c.kinds[0]), l.asks);
  }
  // The work's term, in its ink; a finish showing, with its XP.
  HeadFacts work;
  work.term = "running the tests", work.termInk = rgb565(kEyeRgb);
  TEST_ASSERT_EQUAL_STRING("running the tests", head(Several("ww").s, work).phrase);
  TEST_ASSERT_EQUAL_HEX16(rgb565(kEyeRgb), head(Several("ww").s, work).phraseInk);
  HeadFacts finish;
  finish.finish = true, finish.outcome = Outcome::kSuccess, finish.xp = 5;
  TEST_ASSERT_EQUAL_STRING("done \xC2\xB7 +5 XP", head(Several("iw").s, finish).phrase);
  // A request whose kind the Mac didn't say: "needs you".
  Strip asking = Several("nw").s;
  asking.agent = "claude", asking.attnKind = 'n';
  HeadFacts unknown;
  unknown.unknownAsk = true;
  TEST_ASSERT_EQUAL_STRING("needs you", head(asking, unknown).phrase);
  // One agent on its own has the top line too; none, or no Mac, has none.
  TEST_ASSERT_TRUE(head(Several("w").s).shows);
  TEST_ASSERT_FALSE(head(Strip{}).shows);
  Strip gone = Several("ww").s;
  gone.noApp = true;
  TEST_ASSERT_FALSE(head(gone).shows);
}

// The top line is centred and stays clear of the corners: a long name is
// cut before the phrase, never under kNameLeast columns; its capsule, while
// it asks, inside the panel too.
void test_the_top_line_fits_inside_the_corners() {
  HeadFacts work;
  work.term = "editing OnboardingTour +120";
  for (const char* who : {"web", "Rework the onboarding tour", "配送方案配送方案配送方案"})
    for (const char* kinds : {"ww", "nw"}) {
      const HeadLine l = head(Several(kinds, 0, who).s, work);
      const int y0 = l.textY, y1 = l.textY + kLarge.h;
      TEST_ASSERT_TRUE_MESSAGE(inside({l.dotX - 5, y0, l.phraseX + l.phraseRoom, y1}, y0 + 6, y1 - 4), who);
      TEST_ASSERT_TRUE(std::abs(2 * (l.dotX - 5) + l.width - kW) <= 1);  // centred
      if (l.asks) TEST_ASSERT_TRUE(inside(l.capsule, l.capsule.y0, l.capsule.y1, (l.capsule.y1 - l.capsule.y0) / 2));
      TEST_ASSERT_TRUE(l.nameRoom >= kNameLeast * kLarge.w || l.nameRoom >= glyphCount(who) * kLarge.w);
    }
  // Short, both whole.
  const HeadLine l = head(Several("ww").s, work);
  TEST_ASSERT_EQUAL_INT(3 * kLarge.w, l.nameRoom);
}

// The row: the needs-you ones first, in capsules, then the others in the
// Mac's order, never the watched one; as many as fit, then "+N" for the rest.
void test_the_row_orders_and_counts() {
  const RowLayout calm(Several("wwwd").s, kW, kH, kCorner);
  TEST_ASSERT_EQUAL_INT(3, calm.count);
  TEST_ASSERT_EQUAL_INT(0, calm.more);
  for (int i = 0; i < 3; ++i) TEST_ASSERT_EQUAL_INT(i + 1, calm.items[i].pip);

  const RowLayout other(Several("wwqd", 1).s, kW, kH, kCorner);
  TEST_ASSERT_EQUAL_INT(2, other.items[0].pip);
  TEST_ASSERT_TRUE(other.items[0].asks);
  for (int i = 0; i < other.count; ++i) TEST_ASSERT_NOT_EQUAL(1, other.items[i].pip);
  TEST_ASSERT_EQUAL_INT(3, other.count + other.more);

  // Twenty agents, six pips sent: the rest are "+N".
  const RowLayout many(Several("nwwwww", 1, "web", 20).s, kW, kH, kCorner);
  TEST_ASSERT_EQUAL_INT(0, many.items[0].pip);
  TEST_ASSERT_TRUE(many.items[0].asks);
  TEST_ASSERT_TRUE(many.more > 0);
  TEST_ASSERT_EQUAL_INT(19, many.count + many.more);

  // One agent alone: an empty row.
  const RowLayout one(Several("w").s, kW, kH, kCorner);
  TEST_ASSERT_EQUAL_INT(0, one.count + one.more);
}

// Every box inside the corners, apart from each other, and its hit box a
// finger's 87 × 60 at least, reaching down to the panel's bottom.
void test_the_row_fits_the_panel_and_the_finger() {
  for (const char* kinds : {"ww", "www", "wwwd", "wwqd", "nwqwww", "nnnnnn", "iiiiii"})
    for (int total : {0, 20}) {
      const RowLayout l(Several(kinds, 0, "web", total).s, kW, kH, kCorner);
      int lastX = -1;
      for (int i = 0; i < l.count; ++i) {
        const RowLayout::Item& it = l.items[i];
        const int radius = it.asks ? (it.box.y1 - it.box.y0) / 2 : 0;
        TEST_ASSERT_TRUE_MESSAGE(inside(it.box, it.box.y0, std::min(it.box.y1, kH - 12), radius), kinds);
        TEST_ASSERT_TRUE(it.box.x0 >= lastX);
        lastX = it.box.x1;
        TEST_ASSERT_TRUE(it.hit.x1 - it.hit.x0 >= 87);
        TEST_ASSERT_TRUE(it.hit.y1 - it.hit.y0 >= 60);
        TEST_ASSERT_EQUAL_INT(kH, it.hit.y1);
        TEST_ASSERT_EQUAL_INT(l.titleTop(), it.hit.y0);
        TEST_ASSERT_TRUE(it.nameRoom >= std::min(kNameCols, 6) * nameFont().w || it.asks);
      }
      if (l.more) {
        TEST_ASSERT_TRUE(l.moreBox.x0 >= lastX);
        TEST_ASSERT_TRUE(inside(l.moreBox, l.moreBox.y0, l.moreBox.y1, kMoreDisk / 2));
        TEST_ASSERT_EQUAL_INT(kH, l.moreHit.y1);
      }
    }
}

// The finger: an item's pip anywhere in its hit box, "+N" in its own, nothing
// above the title.
void test_the_row_says_what_a_finger_is_on() {
  const RowLayout l(Several("wnwwww", 0, "web", 20).s, kW, kH, kCorner);
  for (int i = 0; i < l.count; ++i) {
    const Box& b = l.items[i].box;
    TEST_ASSERT_EQUAL_INT(l.items[i].pip, l.at((b.x0 + b.x1) / 2, (b.y0 + b.y1) / 2));
    TEST_ASSERT_EQUAL_INT(l.items[i].pip, l.at((b.x0 + b.x1) / 2, kH - 1));
  }
  TEST_ASSERT_EQUAL_INT(RowLayout::kMore, l.at((l.moreBox.x0 + l.moreBox.x1) / 2, (l.moreBox.y0 + l.moreBox.y1) / 2));
  TEST_ASSERT_EQUAL_INT(-1, l.at(kW / 2, l.titleTop() - 1));
  TEST_ASSERT_EQUAL_INT(-1, l.at(kW / 2, 100));
}

// The title: how many, and how many work when two or more do.
void test_the_title_counts_the_agents() {
  char words[32];
  titleWords(Several("www").s, words, sizeof words);
  TEST_ASSERT_EQUAL_STRING("3 Boops working", words);
  titleWords(Several("wii").s, words, sizeof words);
  TEST_ASSERT_EQUAL_STRING("3 Boops", words);
  titleWords(Several("wwwwww", 0, "web", 20).s, words, sizeof words);
  TEST_ASSERT_EQUAL_STRING("6 Boops working", words);
  titleWords(Several("w").s, words, sizeof words);
  TEST_ASSERT_EQUAL_STRING("", words);
}

// Drawn, the row stays in the lane, a part for each small Boop, and nothing
// of it above the lane's top; with none, today's turns.
void test_the_row_draws_in_the_lane() {
  std::vector<uint16_t> px(kW * kH);
  Surface s{kW, kH, px.data()};
  s.corner = kCorner;
  const Several several("wwwd");
  paintLane(s, nullptr, several.s);
  const int top = kH * kLaneTop / kHeight;
  for (int y = 0; y < top; ++y)
    for (int x = 0; x < kW; ++x) TEST_ASSERT_EQUAL_HEX16(0, px[size_t(y) * kW + x]);
  TEST_ASSERT_EQUAL_INT(3, s.lanePartCount);
  TEST_ASSERT_EQUAL_INT(top, s.laneKeyFrom);
  int inked = 0;
  for (int y = top; y < kH; ++y)
    for (int x = 0; x < kW; ++x) inked += px[size_t(y) * kW + x] != 0;
  TEST_ASSERT_TRUE(inked > 1000);

  std::fill(px.begin(), px.end(), 0);
  Strip today;
  today.todayTurns = 3, today.todayXp = 45;
  paintLane(s, nullptr, today);
  TEST_ASSERT_EQUAL_INT(0, s.lanePartCount);
  inked = 0;
  for (int y = top; y < kH; ++y)
    for (int x = 0; x < kW; ++x) inked += px[size_t(y) * kW + x] != 0;
  TEST_ASSERT_TRUE(inked > 100);
}

// The lane's key changes with what the row shows (a kind, a name, how many,
// the watched one) and not with the small Boops, which are its parts.
void test_the_lane_key_follows_the_row() {
  const Several base("wwwd");
  const uint32_t key = laneKey(nullptr, base.s);
  TEST_ASSERT_EQUAL_UINT32(key, laneKey(nullptr, Several("wwwd").s));
  Several kind("wwwi");
  TEST_ASSERT_NOT_EQUAL(key, laneKey(nullptr, kind.s));
  Several named("wwwd");
  named.names[2] = "renamed", named.s.pipName[2] = named.names[2].c_str();
  TEST_ASSERT_NOT_EQUAL(key, laneKey(nullptr, named.s));
  TEST_ASSERT_NOT_EQUAL(key, laneKey(nullptr, Several("wwwd", 1).s));
  TEST_ASSERT_NOT_EQUAL(key, laneKey(nullptr, Several("wwwd", 0, "web", 9).s));
  // The watched one's name is the top line's, not the row's.
  TEST_ASSERT_EQUAL_UINT32(key, laneKey(nullptr, Several("wwwd", 0, "api").s));
  // A bubble or a caption is its own.
  TEST_ASSERT_NOT_EQUAL(key, laneKey("Yay", base.s));
  TEST_ASSERT_NOT_EQUAL(key, laneKey(nullptr, base.s, "poked 3 times"));
  TEST_ASSERT_NOT_EQUAL(key, laneKey(nullptr, base.s, nullptr, 128));
}

// Switching agents (noteSwitch): a swipe under way drags the top line a
// third of the finger's way, at most kSwitchPx; let go, it waits kAnswerMs
// for the Mac, then springs back; the switch slides the next in from the
// right and ends the spring.
void test_the_top_line_follows_a_swipe_and_springs_back() {
  Strip s = Several("www").s;
  noteSwitch(s, 0);
  dragSwitch(-60);
  noteSwitch(s, 2000);
  TEST_ASSERT_EQUAL_INT(-20, switchDx(2000));
  dragSwitch(-600);
  noteSwitch(s, 2100);
  TEST_ASSERT_EQUAL_INT(-kSwitchPx, switchDx(2100));
  dragSwitch(0);
  noteSwitch(s, 2200);
  TEST_ASSERT_EQUAL_INT(-kSwitchPx, switchDx(2200 + kAnswerMs - 1));
  TEST_ASSERT_EQUAL_INT(0, switchDx(2200 + kAnswerMs + kSwitchMs));
  dragSwitch(-300);
  noteSwitch(s, 3000);
  dragSwitch(0);
  noteSwitch(s, 3100);
  s.watch = 1;
  noteSwitch(s, 3200);
  TEST_ASSERT_EQUAL_INT(kSwitchPx, switchDx(3200));
  TEST_ASSERT_EQUAL_INT(0, switchDx(3200 + kSwitchMs));
  noteSwitch(Strip{}, 4000);  // one agent: nothing to switch to
}
