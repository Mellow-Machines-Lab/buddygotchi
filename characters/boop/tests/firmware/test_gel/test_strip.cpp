// The one screen for any number of agents (render/gel/row.h): the top line's
// phrase for each state, and its fit; the row's order, capacity and boxes,
// inside the panel's corners, spread evenly and big enough for a finger;
// what the finger hits; the lane's key; and the top line following a swipe.
#include <unity.h>

#include <cstdio>
#include <cstring>
#include <memory>
#include <string>
#include <vector>

#include "render/gel/card.h"
#include "render/gel/drawer.h"
#include "render/gel/engine.h"
#include "render/gel/face.h"
#include "render/gel/finish.h"
#include "render/gel/hands.h"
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
// you's three asks and an ask of no kind in amber, a finish's done in green
// (its XP is the sign's, never the top line's), failed in clay, a reply, a
// request put off, the work's term or "working", and resting.
void test_the_top_line_says_each_state() {
  struct Case {
    const char* kinds;
    const char* phrase;
    uint16_t ink;
  };
  const uint16_t amber = rgb565(kAmberRgb), grey = rgb565(kNarrationRgb);
  const Case cases[] = {
      {"nw", "needs your OK", amber},   {"qw", "has a question", amber},     {"pw", "has a plan", amber},
      {"dw", "done", rgb565(kSageRgb)}, {"fw", "failed", rgb565(kClayRgb)},  {"aw", "replied", grey},
      {"sw", kStoppedShort, grey},      {"lw", "still waiting", kPutOffInk}, {"iw", "resting", grey},
      {"ww", "working", grey}};
  for (const Case& c : cases) {
    const HeadLine l = head(Several(c.kinds).s);
    TEST_ASSERT_TRUE(l.shows);
    TEST_ASSERT_EQUAL_STRING_MESSAGE(c.phrase, l.phrase, c.kinds);
    TEST_ASSERT_EQUAL_HEX16_MESSAGE(c.ink, l.phraseInk, c.kinds);
    TEST_ASSERT_EQUAL_STRING("web", l.name);
    TEST_ASSERT_EQUAL(pipAsks(c.kinds[0]), l.asks);
  }
  // The work's term, in its ink; a finish showing, done alone.
  HeadFacts work;
  work.term = "running the tests", work.termInk = rgb565(kEyeRgb);
  TEST_ASSERT_EQUAL_STRING("running the tests", head(Several("ww").s, work).phrase);
  TEST_ASSERT_EQUAL_HEX16(rgb565(kEyeRgb), head(Several("ww").s, work).phraseInk);
  HeadFacts finish;
  finish.finish = true, finish.outcome = Outcome::kSuccess;
  TEST_ASSERT_EQUAL_STRING("done", head(Several("iw").s, finish).phrase);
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

// With work and no agents sent (an older Mac, or a state with `busy` or a
// term alone), the top line says the work alone: its term, or
// "Working", with no dot and no name, and no agent for a tap to open. With
// nothing working, or no Mac, it hides; a request with no pips keeps its
// thread's name.
void test_the_top_line_says_work_with_no_agents() {
  Strip busy;
  busy.busy = 2;
  HeadLine l = head(busy);
  TEST_ASSERT_TRUE(l.shows);
  TEST_ASSERT_FALSE(l.opens);
  TEST_ASSERT_EQUAL_STRING("Working", l.phrase);
  TEST_ASSERT_TRUE(!l.name || !*l.name);
  HeadFacts work;
  work.term = "running tests", work.termInk = rgb565(kEyeRgb), work.termSlot = 2;
  l = head(Strip{}, work);
  TEST_ASSERT_TRUE(l.shows);
  TEST_ASSERT_FALSE(l.opens);
  TEST_ASSERT_EQUAL_STRING("Running tests", l.phrase);
  TEST_ASSERT_EQUAL_HEX16(rgb565(kEyeRgb), l.phraseInk);
  TEST_ASSERT_EQUAL_HEX16(laneInkOr(2, 0), l.dot);
  TEST_ASSERT_TRUE(!l.name || !*l.name);
  TEST_ASSERT_TRUE(std::abs(2 * l.phraseX + l.width - kW) <= 1);  // centred, with no dot
  busy.noApp = true;
  TEST_ASSERT_FALSE(head(busy).shows);
  TEST_ASSERT_FALSE(head(Strip{}).shows);
  Strip asking;
  asking.agent = "codex", asking.project = "api", asking.attnKind = 'q';
  l = head(asking);
  TEST_ASSERT_TRUE(l.shows);
  TEST_ASSERT_EQUAL_STRING("api", l.name);
  TEST_ASSERT_EQUAL_STRING("has a question", l.phrase);
  TEST_ASSERT_FALSE(l.opens);
  TEST_ASSERT_TRUE(head(Several("ww").s).opens);
}

// How wide what shows of the top line's name is.
int nameWidth(const HeadLine& l) { return fitWidth(kLarge, l.name, l.nameFit); }

// The top line is centred and stays clear of the corners, on one line. A
// work's term leaves a long name kNameKeeps px and is cut with "…"; a
// state's words are never cut, the name gives way to them.
void test_the_top_line_fits_inside_the_corners() {
  HeadFacts work;
  work.term = "editing OnboardingTour +120";
  for (const char* who :
       {"web", "Rework the onboarding tour", "配送方案配送方案配送方案", "Rework the onboarding tour flow"})
    for (const char* kinds : {"ww", "nw", "qw", "dw", "fw", "aw", "iw"}) {
      const HeadLine l = head(Several(kinds, 0, who).s, kinds[0] == 'w' ? work : HeadFacts{});
      const int y0 = l.textY, y1 = l.textY + kLarge.h;
      const int right = l.phraseX + stringWidth(kLarge, l.phrase);
      TEST_ASSERT_TRUE_MESSAGE(inside({l.dotX - 5, y0, right, y1}, y0 + 6, y1 - 4), who);
      TEST_ASSERT_TRUE(std::abs(2 * (l.dotX - 5) + l.width - kW) <= 1);  // centred
      if (l.asks) TEST_ASSERT_TRUE(inside(l.capsule, l.capsule.y0, l.capsule.y1, (l.capsule.y1 - l.capsule.y0) / 2));
      if (kinds[0] != 'w') {
        TEST_ASSERT_FALSE_MESSAGE(l.phraseFit.cut, kinds);
        TEST_ASSERT_EQUAL_INT(glyphCount(l.phrase), l.phraseFit.keep);
      }
    }
  // A long name and a long term: the name keeps kNameKeeps px, the
  // term has the rest and ends in "…".
  const HeadLine both = head(Several("ww", 0, "Rework the onboarding tour").s, work);
  TEST_ASSERT_TRUE(both.nameFit.cut);
  TEST_ASSERT_TRUE(nameWidth(both) <= kNameKeeps && nameWidth(both) >= kNameKeeps * 6 / 10);
  const size_t bytes = std::strlen(both.phrase);
  TEST_ASSERT_TRUE(both.phraseFit.cut || (bytes > 3 && !std::strcmp(both.phrase + bytes - 3, "\xE2\x80\xA6")));
  // A short term leaves the name more.
  HeadFacts tests;
  tests.term = "running tests";
  const HeadLine more = head(Several("ww", 0, "Onboarding-tour-rework-flow").s, tests);
  TEST_ASSERT_FALSE(more.phraseFit.cut);
  TEST_ASSERT_TRUE(nameWidth(more) > kNameKeeps);
  // Short, both whole.
  const HeadLine l = head(Several("ww").s, work);
  TEST_ASSERT_EQUAL_INT(3, l.nameFit.keep);
  TEST_ASSERT_FALSE(l.nameFit.cut || l.phraseFit.cut);
}

// The to-do list always shows beside the work's term: with a long name and
// a long term, the name keeps its kNameKeeps px, the term is cut with
// "…" as fitTerm cuts it, and " · 3/7" follows it, all inside the corners.
void test_the_top_line_keeps_the_todo() {
  const char* todo = " \xC2\xB7 3/7";
  const size_t todoBytes = std::strlen(todo);
  for (const char* term : {"running the tests", "editing OnboardingTour +120"})
    for (const char* who : {"web", "checkout-service", "配送方案配送方案配送方案", "Rework the onboarding tour flow"}) {
      Several several("ww", 0, who);
      several.s.todoDone = 3, several.s.todoTotal = 7;
      HeadFacts work;
      work.term = term;
      const HeadLine l = head(several.s, work);
      char msg[96];
      snprintf(msg, sizeof msg, "%s / %s: %s", who, term, l.phrase);
      const size_t bytes = std::strlen(l.phrase);
      TEST_ASSERT_TRUE_MESSAGE(bytes > todoBytes && !std::strcmp(l.phrase + bytes - todoBytes, todo), msg);
      TEST_ASSERT_FALSE_MESSAGE(l.phraseFit.cut, msg);
      TEST_ASSERT_EQUAL_INT_MESSAGE(glyphCount(l.phrase), l.phraseFit.keep, msg);
      TEST_ASSERT_TRUE_MESSAGE(nameWidth(l) >= std::min(stringWidth(kLarge, who), kNameKeeps * 6 / 10), msg);
      const int y0 = l.textY, y1 = l.textY + kLarge.h;
      const int right = l.phraseX + stringWidth(kLarge, l.phrase);
      TEST_ASSERT_TRUE_MESSAGE(inside({l.dotX - 5, y0, right, y1}, y0 + 6, y1 - 4), msg);
    }
  // The case the test pass met: both whole, the phrase less its article.
  Several service("ww", 0, "checkout-service");
  service.s.todoDone = 3, service.s.todoTotal = 7;
  HeadFacts tests;
  tests.term = "running the tests";
  const HeadLine l = head(service.s, tests);
  TEST_ASSERT_FALSE(l.nameFit.cut);
  TEST_ASSERT_EQUAL_STRING("running tests \xC2\xB7 3/7", l.phrase);
}

// A work's term cut at a word never ends on a little word ("running the…"
// is "running…"), in the top line and the list alike; past the verb a cut
// keeps the start of what it's done to, but never of a little word.
void test_a_cut_term_never_ends_on_a_little_word() {
  struct Case {
    const char *term, *room;  // `room`: a text just as wide as the room
    const char* fitted;
  };
  const Case cases[] = {{"running the tests", "running the tests", "running the tests"},
                        // Its article goes first.
                        {"running the tests", "running the t…", "running tests"},
                        {"searching for a needle", "searching for needle", "searching for needle"},
                        {"running the tests", "running t…", "running t…"},
                        {"reading CHANGELOG.md", "reading CHA…", "reading CHA…"},
                        {"pushing to main now", "pushing to main…", "pushing to main…"},
                        {"pushing to main now", "pushing to mai…", "pushing…"},
                        {"searching for a needle", "searching for nee…", "searching…"}};
  for (const Case& c : cases) {
    char fitted[Stream::kDoingBytes];
    const int room = stringWidth(kLarge, c.room);
    const char* got = fitTerm(c.term, kLarge, room, fitted);
    TEST_ASSERT_EQUAL_STRING_MESSAGE(c.fitted, got, c.room);
    TEST_ASSERT_TRUE_MESSAGE(stringWidth(kLarge, got) <= room, c.room);
  }
  // The top line the test pass met: "checkout-sear… running…".
  Several other("ww", 0, "checkout-search");
  HeadFacts work;
  work.term = "running the tests";
  const HeadLine l = head(other.s, work);
  const size_t n = std::strlen(l.phrase);
  TEST_ASSERT_TRUE_MESSAGE(n < 8 || std::strcmp(l.phrase + n - 7, "the\xE2\x80\xA6"), l.phrase);
}

// A name is cut where it has to be, at a word when that keeps two thirds of
// the columns, ending "…"; one the board or the Mac cut already ("..") ends
// in the "…" instead.
void test_a_name_uses_its_columns() {
  struct Case {
    const char *name, *room;  // `room`: a text just as wide as the room
    int keep;
    bool cut;
  };
  const Case cases[] = {{"Shipping", "Shipping", 8, false},
                        {"Move the settings pane", "Move the…", 8, true},
                        {"Move the..", "Move the…", 8, true},  // as the board cut it
                        {"Move the..", "Move the more", 8, true},
                        {"Fix Boop's..", "Fix Boop's more", 10, true},
                        {"Fix Boop's..", "Fix Boop…", 8, true},  // "Fix" alone is too little
                        {"abcdefghijkl", "abcdefgh…", 8, true},  // mid-word
                        {"Docs site", "Docs site", 9, false},
                        {"Docs site rework", "Docs sit…", 8, true},  // "Docs" alone is too little
                        {"Docs site review", "Docs site…", 9, true},
                        {"a...", "a...", 4, false},  // three dots aren't a cut
                        {"配送方案配送方案", "配送方案…", 8, true}};
  for (const Case& c : cases) {
    const int room = stringWidth(kLarge, c.room);
    const Fit f = fitName(kLarge, c.name, room);
    TEST_ASSERT_EQUAL_INT_MESSAGE(c.keep, f.keep, c.room);
    TEST_ASSERT_EQUAL_MESSAGE(c.cut, f.cut, c.room);
    TEST_ASSERT_TRUE_MESSAGE(fitWidth(kLarge, c.name, f) <= room, c.room);
  }
}

// What a finger's reader sees of `name` cut to `fit`.
std::string seen(const char* name, Fit fit) {
  return std::string(name, size_t(bytesOf(name, fit.keep))) + (fit.cut ? "\xE2\x80\xA6" : "") + tailOf(name, fit.tail);
}

// Two agents whose names start alike never show the same words: a
// name known to its end keeps its end, "tw…ocs". One the Mac cut already
// has no end to show, and keeps its start.
void test_two_askers_never_read_the_same() {
  struct Case {
    const char *kinds, *who, *other, *front, *second;
  };
  const Case cases[] = {
      {"nnw", "two-askers-docs", "two-askers",
       "two-a\xE2\x80\xA6"
       "docs",
       "two-askers"},
      {"nnw", "two-askers", "two-askers..", "two-askers", "two-asker\xE2\x80\xA6"},
      {"nnw", "two-askers-docs", "landing-page",
       "two-a\xE2\x80\xA6"
       "docs",
       "landing-pa\xE2\x80\xA6"},
  };
  for (const Case& c : cases) {
    Several several(c.kinds, 0, c.who);
    several.s.pipName[1] = c.other, several.s.pipName[2] = "two-askers-infra..";
    const RowLayout l(several.s, kW, kH, kCorner);
    TEST_ASSERT_TRUE(l.count >= 2 && l.items[0].asks && l.items[1].asks);
    TEST_ASSERT_EQUAL_STRING(c.front, seen(c.who, l.items[0].name).c_str());
    TEST_ASSERT_EQUAL_STRING(c.second, seen(c.other, l.items[1].name).c_str());
    for (int i = 0; i < 2; ++i)
      TEST_ASSERT_TRUE(fitWidth(nameFont(), i ? c.other : c.who, l.items[i].name) <= kNameRoom);
  }
  // Named by the Mac, three and four in the row: a name it cut in its middle
  // loses letters before the "…" and never the end that tells it apart, and the
  // front one's, whole on the top line, ends at a word as theirs do.
  struct Crew {
    const char *who, *names[3], *seen[4];
  };
  const Crew crews[] = {{"Search page empty state",
                         {"Sear\xE2\x80\xA6tweak", "Se\xE2\x80\xA6rebuild", nullptr},
                         {"Searc\xE2\x80\xA6state", "Sear\xE2\x80\xA6tweak", "Se\xE2\x80\xA6rebuild", nullptr}},
                        {"Update dashboard charts",
                         {"Upd\xE2\x80\xA6"
                          "filters",
                          "Upd\xE2\x80\xA6"
                          "colors",
                          "Docs"},
                         {"U\xE2\x80\xA6"
                          "charts",
                          "Up\xE2\x80\xA6"
                          "filters",
                          "Up\xE2\x80\xA6"
                          "colors",
                          "Docs"}}};
  for (const Crew& c : crews) {
    const int n = c.names[2] ? 4 : 3;
    Several several(n == 4 ? "wwww" : "www", 0, c.who);
    for (int i = 1; i < n; ++i) several.s.pipName[i] = c.names[i - 1];
    const RowLayout l(several.s, kW, kH, kCorner);
    for (int i = 0; i < n; ++i) {
      const char* name = i ? c.names[i - 1] : c.who;
      TEST_ASSERT_EQUAL_STRING(c.seen[i], seen(name, l.items[i].name).c_str());
      TEST_ASSERT_TRUE(fitWidth(nameFont(), name, l.items[i].name) <= (n == 4 ? kTightNameRoom : kNameRoom));
    }
  }
  // One the Mac cut for the top line (`Core.lineColumns`) is whole beside its
  // words, and one it cut for the list (`cellColumns`) in its cell.
  int miniW, miniH;
  miniSize(Surface{kW, kH, nullptr, kCorner}, miniW, miniH);
  const int cell = DrawerLayout(kW, kH, kCorner).cellW() - miniW - 24;
  const auto whole = [](const char* who, const char* kinds) {
    for (; *kinds; ++kinds) {
      Several several("www", 0, who);
      several.s.pipKind[0] = *kinds;
      TEST_ASSERT_FALSE_MESSAGE(head(several.s).nameFit.cut, who);
    }
  };
  for (const char* who : {"Refac\xE2\x80\xA6webhooks",
                          "Upd\xE2\x80\xA6"
                          "dark mode",
                          "Se\xE2\x80\xA6"
                          "empty state",
                          "Refactor\xE2\x80\xA6tests"}) {
    whole(who, "nqpls");
    TEST_ASSERT_LESS_OR_EQUAL_INT_MESSAGE(cell, stringWidth(nameFont(), who), who);
  }
  for (const char* who : {"Refactor\xE2\x80\xA6webhooks",
                          "Search\xE2\x80\xA6"
                          "empty state"})
    whole(who, "ls");
  // Double-width letters are never halved.
  const Fit wide = fitMiddle(kLarge, "网站网站", stringWidth(kLarge, "网…站") + 2);
  TEST_ASSERT_EQUAL_INT(2, wide.keep);
  TEST_ASSERT_EQUAL_INT(2, wide.tail);
}

// The row, like tabs: each in the order sent, one that needs you and the
// front one, named by `who`, too. Too many: the last plain ones give way, never
// the front one or one that needs you, and "+N" counts all left out.
void test_the_row_keeps_the_order_sent() {
  const RowLayout calm(Several("wwwd").s, kW, kH, kCorner);
  TEST_ASSERT_EQUAL_INT(4, calm.count);
  TEST_ASSERT_EQUAL_INT(0, calm.more);
  for (int i = 0; i < 4; ++i) {
    TEST_ASSERT_EQUAL_INT(i, calm.items[i].pip);
    TEST_ASSERT_EQUAL(i == 0, calm.items[i].front);
  }
  Several named("wwwd");
  TEST_ASSERT_EQUAL_STRING("web", rowName(named.s, 0));
  TEST_ASSERT_EQUAL_STRING("b-agent", rowName(named.s, 1));

  // One asking in the middle stays there.
  const RowLayout middle(Several("wqw", 0).s, kW, kH, kCorner);
  TEST_ASSERT_EQUAL_INT(3, middle.count);
  for (int i = 0; i < 3; ++i) TEST_ASSERT_EQUAL_INT(i, middle.items[i].pip);
  TEST_ASSERT_TRUE(middle.items[1].asks);

  // The front one asking.
  const RowLayout asking(Several("nww", 0).s, kW, kH, kCorner);
  TEST_ASSERT_TRUE(asking.items[0].asks && asking.items[0].front);

  // Twenty agents, six pips sent, the front one last: the plain ones before
  // it give way from the end, the asking one stays, and "+N" counts the rest.
  const RowLayout many(Several("wwqwww", 5, "web", 20).s, kW, kH, kCorner);
  TEST_ASSERT_TRUE(many.count < 6);
  TEST_ASSERT_EQUAL_INT(20, many.count + many.more);
  TEST_ASSERT_EQUAL_INT(5, many.items[many.count - 1].pip);
  TEST_ASSERT_TRUE(many.items[many.count - 1].front);
  bool asks = false;
  for (int i = 0; i < many.count; ++i) {
    asks |= many.items[i].pip == 2;
    if (i) TEST_ASSERT_TRUE(many.items[i].pip > many.items[i - 1].pip);
  }
  TEST_ASSERT_TRUE(asks);

  // Two asking and the front one plain: the askers always show; the front
  // one, named in the top line, gives way to "+N" before one that needs you.
  for (const char* kinds : {"wpq", "wqnwww"}) {
    const RowLayout two(Several(kinds, 0).s, kW, kH, kCorner);
    int shown = 0;
    for (int i = 0; i < two.count; ++i) shown += two.items[i].asks;
    TEST_ASSERT_EQUAL_INT(2, shown);
    TEST_ASSERT_FALSE(two.moreAsks);
    TEST_ASSERT_EQUAL_INT(int(std::strlen(kinds)), two.count + two.more);
  }
  // The same with names as long as the row lets them be (the Mac's cut,
  // "two-askers.."), as the R4-3 run sent them.
  for (const char* kinds : {"nnw", "nqw", "wnn", "nnwww"}) {
    Several several(kinds, 0, "two-askers-docs..");
    const char* longNames[] = {"two-askers..", "two-askers-docs..", "two-askers-infra..", "abcdefghijkl",
                               "mnopqrstuvwx"};
    for (int i = 0; i < several.s.pipCount; ++i) several.s.pipName[i] = longNames[i];
    const RowLayout two(several.s, kW, kH, kCorner);
    int shown = 0;
    for (int i = 0; i < two.count; ++i) shown += two.items[i].asks;
    TEST_ASSERT_EQUAL_INT_MESSAGE(2, shown, kinds);
    TEST_ASSERT_FALSE_MESSAGE(two.moreAsks, kinds);
  }

  // One agent alone: no row; one sent of several: it and "+N".
  const RowLayout one(Several("w").s, kW, kH, kCorner);
  TEST_ASSERT_EQUAL_INT(0, one.count + one.more);
  const RowLayout sent(Several("w", 0, "web", 3).s, kW, kH, kCorner);
  TEST_ASSERT_EQUAL_INT(1, sent.count);
  TEST_ASSERT_EQUAL_INT(2, sent.more);
}

// A request starting or ending moves no agent: the same places, so a finger
// on its way to one never lands on another.
void test_a_request_moves_nothing() {
  const RowLayout calm(Several("www", 1).s, kW, kH, kCorner), asking(Several("wwq", 1).s, kW, kH, kCorner);
  TEST_ASSERT_EQUAL_INT(3, calm.count);
  TEST_ASSERT_EQUAL_INT(3, asking.count);
  for (int i = 0; i < calm.count; ++i) {
    TEST_ASSERT_EQUAL_INT(i, calm.items[i].pip);
    TEST_ASSERT_EQUAL_INT(i, asking.items[i].pip);
    TEST_ASSERT_EQUAL_INT(calm.items[i].miniX, asking.items[i].miniX);
    TEST_ASSERT_EQUAL_INT(calm.items[i].nameX, asking.items[i].nameX);
  }
  TEST_ASSERT_TRUE(asking.items[2].asks);
}

// Picking another agent moves nothing: the same pips with the front
// one first and then third lay out every item, and "+N", in the same boxes.
void test_picking_another_moves_nothing() {
  for (int total : {0, 20}) {
    Several first("wwwwi", 0, "web", total), third("wwwwi", 2, "web", total);
    // The front one's name is `who`, its pip name empty: the same names.
    third.names[0] = "web", third.s.pipName[0] = third.names[0].c_str();
    third.s.who = first.s.pipName[2];
    const RowLayout a(first.s, kW, kH, kCorner), b(third.s, kW, kH, kCorner);
    TEST_ASSERT_EQUAL_INT(a.count, b.count);
    TEST_ASSERT_EQUAL_INT(a.more, b.more);
    for (int i = 0; i < a.count; ++i) {
      const Box &x = a.items[i].box, &y = b.items[i].box;
      TEST_ASSERT_EQUAL_INT(a.items[i].pip, b.items[i].pip);
      TEST_ASSERT_TRUE(x.x0 == y.x0 && x.y0 == y.y0 && x.x1 == y.x1 && x.y1 == y.y1);
      TEST_ASSERT_EQUAL(a.items[i].pip == 0, a.items[i].front);
      TEST_ASSERT_EQUAL(b.items[i].pip == 2, b.items[i].front);
    }
    if (a.more) TEST_ASSERT_TRUE(a.moreBox.x0 == b.moreBox.x0 && a.moreBox.x1 == b.moreBox.x1);
  }
}

// Every box inside the corners, apart from each other, and its hit box a
// finger's 87 × 60 at least as the finger arrives (the touch canvas's 320
// columns on the panel's, x * width / 320), reaching down to the panel's
// bottom; a name with all its columns; "+N" in needs you's colours when one
// it stands for needs you.
void test_the_row_fits_the_panel_and_the_finger() {
  // How wide a hit box is for a finger: the canvas columns that land in it,
  // each 502 / 320 of the panel's.
  auto across = [](const Box& b) {
    int n = 0;
    for (int x = 0; x < 320; ++x) n += x * kW / 320 >= b.x0 && x * kW / 320 < b.x1;
    return n * kW / 320;
  };
  for (const char* kinds : {"ww", "www", "wwwd", "wwqd", "nwqwww", "nnnnnn", "iiiiii", "wqnwww", "wiiiii"})
    for (int total : {0, 20}) {
      Several several(kinds, 0, "web", total);
      for (int i = 1; i < several.s.pipCount; ++i)
        if (i % 2) several.names[i] = "Move the settings pane", several.s.pipName[i] = several.names[i].c_str();
      const RowLayout l(several.s, kW, kH, kCorner);
      bool hiddenAsks = false;
      for (int p = 0; p < several.s.pipCount; ++p) {
        bool shown = false;
        for (int i = 0; i < l.count; ++i) shown |= l.items[i].pip == p;
        hiddenAsks |= !shown && pipAsks(kinds[p]);
      }
      TEST_ASSERT_EQUAL_MESSAGE(hiddenAsks, l.moreAsks, kinds);
      int lastX = -1;
      for (int i = 0; i < l.count; ++i) {
        const RowLayout::Item& it = l.items[i];
        // A small Boop by its body, and its name by the rows its glyphs ink.
        int inkTop, inkBottom;
        inkRows(nameFont(), inkTop, inkBottom);
        const Box body{it.miniX + kMiniSide, it.miniY, it.miniX + l.miniW - kMiniSide, it.miniY + l.miniH};
        const Box words{it.nameX, 0, it.nameX + fitWidth(nameFont(), rowName(several.s, it.pip), it.name), 0};
        TEST_ASSERT_TRUE_MESSAGE(inside(body, body.y0, body.y1), kinds);
        TEST_ASSERT_TRUE_MESSAGE(inside(words, it.nameY + inkTop, it.nameY + inkBottom), kinds);
        TEST_ASSERT_TRUE(it.box.x0 >= lastX);
        lastX = it.box.x1;
        char msg[64];
        snprintf(msg, sizeof msg, "%s, %d: item %d is %d across", kinds, total, i, across(it.hit));
        TEST_ASSERT_TRUE_MESSAGE(across(it.hit) >= 87, msg);
        TEST_ASSERT_TRUE(it.hit.y1 - it.hit.y0 >= 60);
        TEST_ASSERT_EQUAL_INT(kH, it.hit.y1);
        TEST_ASSERT_EQUAL_INT(l.barTop(), it.hit.y0);
        const char* name = rowName(several.s, it.pip);
        const int room = l.count + (l.more ? 1 : 0) > kRoomy ? kTightNameRoom : kNameRoom;
        // Two that would read the same keep their ends too.
        if (!it.name.tail) TEST_ASSERT_EQUAL_INT(fitName(nameFont(), name, room).keep, it.name.keep);
        TEST_ASSERT_TRUE_MESSAGE(fitWidth(nameFont(), name, it.name) <= room, kinds);
      }
      if (l.more) {
        TEST_ASSERT_TRUE(l.moreBox.x0 >= lastX);
        TEST_ASSERT_TRUE(inside(l.moreBox, l.moreBox.y0, l.moreBox.y1, kMoreH / 2));
        TEST_ASSERT_EQUAL_INT(kH, l.moreHit.y1);
        TEST_ASSERT_TRUE(across(l.moreHit) >= 87);
      }
    }
}

// The finger: an item's pip anywhere in its hit box, "+N" in its own, nothing
// above the bar.
void test_the_row_says_what_a_finger_is_on() {
  const RowLayout l(Several("wnwwww", 0, "web", 20).s, kW, kH, kCorner);
  for (int i = 0; i < l.count; ++i) {
    const Box& b = l.items[i].box;
    TEST_ASSERT_EQUAL_INT(l.items[i].pip, l.at((b.x0 + b.x1) / 2, (b.y0 + b.y1) / 2));
    TEST_ASSERT_EQUAL_INT(l.items[i].pip, l.at((b.x0 + b.x1) / 2, kH - 1));
  }
  TEST_ASSERT_EQUAL_INT(RowLayout::kMore, l.at((l.moreBox.x0 + l.moreBox.x1) / 2, (l.moreBox.y0 + l.moreBox.y1) / 2));
  TEST_ASSERT_EQUAL_INT(-1, l.at(kW / 2, l.barTop() - 1));
  TEST_ASSERT_EQUAL_INT(-1, l.at(kW / 2, 100));
}

// The row spread across: every part's middle one pitch from the next's,
// centred, the wide pitch with room for it; the small Boops and the names on
// one line whatever each says; and "+N" on their middle.
void test_the_row_spreads_evenly() {
  struct Case {
    const char* kinds;
    int total, parts;
  } cases[] = {{"ww", 0, 2},   {"www", 0, 3},     {"wwwd", 0, 4},   {"wqw", 0, 3},
               {"wqww", 0, 4}, {"wnwwww", 20, 4}, {"wqnwww", 0, 4}, {"wwww", 20, 4}};
  for (const Case& c : cases) {
    Several several(c.kinds, 0, "web", c.total);
    const RowLayout l(several.s, kW, kH, kCorner);
    char msg[64];
    std::snprintf(msg, sizeof msg, "%s, %d", c.kinds, c.total);
    TEST_ASSERT_EQUAL_INT_MESSAGE(c.parts, l.count + (l.more ? 1 : 0), msg);
    TEST_ASSERT_EQUAL_INT_MESSAGE(c.parts > kRoomy ? kTightPitch : kPitch, l.pitch, msg);
    int middles[kRowParts], n = 0;
    for (int i = 0; i < l.count; ++i) {
      const RowLayout::Item& it = l.items[i];
      middles[n++] = it.miniX + l.miniW / 2;
      TEST_ASSERT_INT_WITHIN_MESSAGE(1, middles[i],
                                     it.nameX + fitWidth(nameFont(), rowName(several.s, it.pip), it.name) / 2, msg);
      TEST_ASSERT_EQUAL_INT_MESSAGE(l.items[0].miniY, it.miniY, msg);
      TEST_ASSERT_EQUAL_INT_MESSAGE(l.items[0].nameY, it.nameY, msg);
    }
    if (l.more) middles[n++] = (l.moreBox.x0 + l.moreBox.x1) / 2;
    for (int i = 1; i < n; ++i) TEST_ASSERT_INT_WITHIN_MESSAGE(1, l.pitch, middles[i] - middles[i - 1], msg);
    TEST_ASSERT_INT_WITHIN_MESSAGE(1, kW - middles[n - 1], middles[0], msg);
    if (l.more) TEST_ASSERT_EQUAL_INT_MESSAGE(l.middle(), (l.moreBox.y0 + l.moreBox.y1) / 2, msg);
  }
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
  TEST_ASSERT_EQUAL_INT(4, s.lanePartCount);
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

// The lane's key changes with what the row shows (a kind, a name, the front
// one's too, how many, which is in front and its lane) and not with the
// small Boops, which are its parts.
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
  // The front one's name and its lane.
  TEST_ASSERT_NOT_EQUAL(key, laneKey(nullptr, Several("wwwd", 0, "api").s));
  Several lane("wwwd");
  lane.s.pipSlot[0] = 3;
  TEST_ASSERT_NOT_EQUAL(key, laneKey(nullptr, lane.s));
  // A bubble or a caption is its own.
  TEST_ASSERT_NOT_EQUAL(key, laneKey("Yay", base.s));
  TEST_ASSERT_NOT_EQUAL(key, laneKey(nullptr, base.s, "poked 3 times"));
  TEST_ASSERT_NOT_EQUAL(key, laneKey(nullptr, base.s, nullptr, 128));
}

// The lane's key hashes what the row draws: a card held is working there
// too, so it doesn't erase and send the row again; the front one's kind is
// drawn now, its small Boop showing it.
void test_the_lane_key_skips_what_the_row_does_not_draw() {
  const uint32_t key = laneKey(nullptr, Several("wwwd").s);
  TEST_ASSERT_NOT_EQUAL(key, laneKey(nullptr, Several("dwwd").s));
  TEST_ASSERT_EQUAL_UINT32(key, laneKey(nullptr, Several("wcwd").s));
  TEST_ASSERT_NOT_EQUAL(key, laneKey(nullptr, Several("wnwd").s));
}

// The row's layout is worked out again whenever what it reads changes,
// a name in the same buffer and one too long to keep included, and is
// the same as one worked out afresh.
void test_the_row_layout_follows_its_inputs() {
  const Surface surface{kW, kH, nullptr, kCorner};
  Several several("wwwww");
  auto same = [&](const Strip& s) {
    const RowLayout& kept = rowLayout(s, surface);
    const RowLayout fresh(s, kW, kH, kCorner);
    TEST_ASSERT_EQUAL_INT(fresh.count, kept.count);
    TEST_ASSERT_EQUAL_INT(fresh.more, kept.more);
    for (int i = 0; i < fresh.count; ++i) {
      TEST_ASSERT_EQUAL_INT(fresh.items[i].pip, kept.items[i].pip);
      TEST_ASSERT_EQUAL_INT(fresh.items[i].name.keep, kept.items[i].name.keep);
      TEST_ASSERT_EQUAL_INT(fresh.items[i].box.x0, kept.items[i].box.x0);
    }
  };
  same(several.s);
  several.names[1] = "a much longer name";
  several.s.pipName[1] = several.names[1].c_str();
  same(several.s);
  several.names[1] = std::string(60, 'x') + "a";
  several.s.pipName[1] = several.names[1].c_str();
  same(several.s);
  several.names[1][60] = 'b';
  same(several.s);
  several.s.pipKind[2] = 'n';
  same(several.s);
}

// Today's line: turns and XP, either alone when the other is 0, nothing
// when both are; the strip shows for it only when there's something.
void test_today_says_turns_and_xp() {
  struct Case {
    int turns, xp;
    const char* words;
  };
  const Case cases[] = {{3, 45, "3 turns today \xC2\xB7 45 XP"},
                        {1, 10, "1 turn today \xC2\xB7 10 XP"},
                        {2, 0, "2 turns today"},
                        {0, 15, "15 XP today"},
                        {0, 0, nullptr},
                        {-1, -1, nullptr}};
  for (const Case& c : cases) {
    Strip s;
    s.todayTurns = c.turns, s.todayXp = c.xp;
    char words[48] = "";
    TEST_ASSERT_EQUAL(c.words != nullptr, todayWords(s, words, sizeof words));
    TEST_ASSERT_EQUAL(c.words != nullptr, s.shows());
    if (c.words) TEST_ASSERT_EQUAL_STRING(c.words, words);
  }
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
  // The one before goes on out from where the finger had it, and the next
  // comes in from the other side.
  TEST_ASSERT_TRUE(switchLeaves(3200));
  TEST_ASSERT_EQUAL_INT(-kSwitchPx, switchDx(3200));
  TEST_ASSERT_EQUAL_INT(-kSwitchPx, switchDx(3200 + kSwitchOutMs - 1));
  TEST_ASSERT_FALSE(switchLeaves(3200 + kSwitchOutMs));
  TEST_ASSERT_EQUAL_INT(kSwitchPx, switchDx(3200 + kSwitchOutMs));
  TEST_ASSERT_EQUAL_INT(0, switchDx(3200 + kSwitchMs));
  // One that needs you comes in at once.
  s.pipKind[2] = 'n', s.watch = 2;
  noteSwitch(s, 3700);
  TEST_ASSERT_FALSE(switchLeaves(3700));
  TEST_ASSERT_EQUAL_INT(kSwitchPx, switchDx(3700));
  noteSwitch(Strip{}, 4000);  // one agent: nothing to switch to
}

namespace {
// A panel-sized surface of its own, black.
struct Panel {
  std::vector<uint16_t> px = std::vector<uint16_t>(size_t(kW) * kH);
  Surface s{kW, kH, px.data(), kCorner};
};
// Rows [from, to) of `a` and `b` hold the same pixels, and `a`'s written
// spans are `b`'s or, with `covering`, hold them (a kept lane's spans keep
// what its parts ever drew, black now or not: the next clear erases it).
bool sameRows(const Surface& a, const Surface& b, int from, int to, bool covering = false) {
  for (int y = from; y < to; ++y) {
    if (std::memcmp(a.pixels + y * kW, b.pixels + y * kW, size_t(kW) * 2)) return false;
    const auto &sa = a.written[y], &sb = b.written[y];
    if (covering ? sb.last > sb.first && (sa.first > sb.first || sa.last < sb.last)
                 : sa.first != sb.first || sa.last != sb.last)
      return false;
  }
  return true;
}
}  // namespace

// The top line, kept as drawn and laid on again by the next
// frame that shows the same: the same pixels and written spans as drawn,
// alone in their rows and with the body lifted into the top line (its
// capsule's middle kept), for a request and for work.
void test_kept_lines_are_the_lines_drawn() {
  auto e = std::make_unique<Engine>();
  for (int t = 0; t <= 960; t += 16) e->step(t);
  const SignShow sign;
  for (const char* kinds : {"nwwd", "wwwd"})
    for (int dy : {0, -150}) {
      Several other("iiw", 0, "elsewhere");
      Several shown(kinds, 0, "Typing anim");
      if (kinds[0] == 'n') shown.s.agent = "claude", shown.s.attnKind = 'n';
      Panel first, drawn, laid;
      paintFrame(first.s, *e, false, dy, nullptr, sign, other.s, {}, rig::kRest, nullptr, 0, nullptr, 500);
      paintFrame(drawn.s, *e, false, dy, nullptr, sign, shown.s, {}, rig::kRest, nullptr, 0, nullptr, 500);
      const uint32_t before = lanePastes();
      paintFrame(laid.s, *e, false, dy, nullptr, sign, shown.s, {}, rig::kRest, nullptr, 0, nullptr, 500);
      char msg[48];
      std::snprintf(msg, sizeof msg, "%s, the body %d px up", kinds, -dy);
      // Work's words over the body have only a dark edge: what's under them
      // moves, so they're drawn.
      if (kinds[0] == 'n' || !dy) TEST_ASSERT_TRUE_MESSAGE(lanePastes() > before, msg);
      TEST_ASSERT_TRUE_MESSAGE(sameRows(drawn.s, laid.s, 0, kH), msg);
    }
}

// A kept row draws again only its small Boops' boxes as they step: on either
// surface of the pair, frame after frame, the lane is the one a fresh surface
// draws whole.
void test_a_kept_row_is_the_row_drawn_whole() {
  auto e = std::make_unique<Engine>();
  for (int t = 0; t <= 960; t += 16) e->step(t);
  const SignShow sign;
  Several several("wnwdw");
  Panel pair[2];
  const int lane0 = kH * kLaneTop / kHeight;
  for (int frame = 0; frame < 90; ++frame) {
    const uint32_t now = 1000 + uint32_t(frame) * 33;
    Surface& s = pair[frame % 2].s;
    paintFrame(s, *e, false, 0, nullptr, sign, several.s, {}, rig::kRest, nullptr, 0, nullptr, now);
    Panel fresh;
    paintFrame(fresh.s, *e, false, 0, nullptr, sign, several.s, {}, rig::kRest, nullptr, 0, nullptr, now);
    char msg[32];
    std::snprintf(msg, sizeof msg, "frame %d", frame);
    TEST_ASSERT_TRUE_MESSAGE(sameRows(s, fresh.s, lane0, kH, true), msg);
  }
}

namespace {
// How bright the brightest pixel of a box is: its green's six bits.
int brightest(const Surface& s, const Box& b) {
  int most = 0;
  for (int y = b.y0; y < b.y1; ++y)
    for (int x = b.x0; x < b.x1; ++x) most = std::max(most, s.pixels[y * kW + x] >> 5 & 63);
  return most;
}
}  // namespace

// What a finger presses is dimmer while it's there, and only that: an agent
// in the row, "+N", the top line.
void test_what_is_pressed_is_dimmer() {
  auto e = std::make_unique<Engine>();
  for (int t = 0; t <= 960; t += 16) e->step(t);
  Several several("wwwwww", 0, "web", 9);
  Panel panel;
  const RowLayout layout = rowLayout(several.s, panel.s);
  TEST_ASSERT_GREATER_THAN(1, layout.count);
  TEST_ASSERT_GREATER_THAN(0, layout.more);
  struct Place {
    int what;
    Box box;
  };
  std::vector<Place> places = {{Face::kRowHead, {0, 0, kW, 44}}, {Face::kRowMore, layout.moreBox}};
  for (int i = 0; i < layout.count; ++i) {
    const auto& it = layout.items[i];
    places.push_back({it.pip, {it.miniX, it.miniY, it.miniX + layout.miniW, kH}});
  }
  const auto draw = [&](int pressed) {
    pressItem(pressed);
    paintFrame(panel.s, *e, false, 0, nullptr, {}, several.s, {}, rig::kRest, nullptr, 0, nullptr, 500);
    std::vector<int> seen;
    for (const Place& p : places) seen.push_back(brightest(panel.s, p.box));
    return seen;
  };
  const std::vector<int> rest = draw(Face::kRowNone);
  for (size_t i = 0; i < places.size(); ++i) {
    const std::vector<int> now = draw(places[i].what);
    for (size_t j = 0; j < places.size(); ++j)
      if (i == j)
        TEST_ASSERT_LESS_THAN_MESSAGE(rest[j] * 5 / 6, now[j], std::to_string(places[i].what).c_str());
      else
        TEST_ASSERT_EQUAL_INT(rest[j], now[j]);
  }
  TEST_ASSERT_TRUE(rest == draw(Face::kRowNone));
}

// A finish of the front agent: its words, then its sign, carry it, and the
// top line hides; once the sign has gone the top line says "done" again.
void test_a_finish_hides_the_top_line() {
  auto e = std::make_unique<Engine>();
  for (int t = 0; t <= 960; t += 16) e->step(t);
  Several several("dw", 0, "Checkout");
  DoneShow done;
  done.agent = "claude", done.thread = "Checkout", done.outcome = Outcome::kSuccess, done.xp = 5;
  for (int signMs : {-1, 600}) {
    done.signMs = signMs;
    Panel p;
    paintFrame(p.s, *e, false, 0, nullptr, {}, several.s, done, rig::kRest, nullptr, 0, nullptr, 500);
    TEST_ASSERT_FALSE(headShown());
  }
  Panel after;
  paintFrame(after.s, *e, false, 0, nullptr, {}, several.s, {}, rig::kRest, nullptr, 0, nullptr, 500);
  TEST_ASSERT_TRUE(headShown());
  TEST_ASSERT_EQUAL_STRING("done", head(several.s).phrase);
}

// Another agent's finish never words the front agent's top line: the
// screen moved on to one that still works, so its line says its work and
// stays up, while the finish's sign names the one that finished.
void test_another_agents_finish_leaves_the_top_line_alone() {
  DoneShow done;
  done.agent = "claude", done.thread = "checkout", done.outcome = Outcome::kSuccess, done.signMs = 600;
  Several working("wd", 0, "checkout-search");
  TEST_ASSERT_FALSE(finishIsFront(working.s, done));
  // The front one's, its name cut by the Mac either way, or with no agents
  // sent.
  Several mine("dw", 0, "checkout");
  TEST_ASSERT_TRUE(finishIsFront(mine.s, done));
  Several cut("dw", 0, "chec..");
  TEST_ASSERT_TRUE(finishIsFront(cut.s, done));
  done.thread = "checkout-the-long-one\xE2\x80\xA6";
  Several long_("dw", 0, "checkout-the-long-one-with-more");
  TEST_ASSERT_TRUE(finishIsFront(long_.s, done));
  TEST_ASSERT_TRUE(finishIsFront(Strip{}, done));
  done.thread = "checkout";
  auto e = std::make_unique<Engine>();
  for (int t = 0; t <= 960; t += 16) e->step(t);
  Panel p;
  paintFrame(p.s, *e, false, 0, nullptr, {}, working.s, done, rig::kRest, nullptr, 0, nullptr, 500);
  TEST_ASSERT_TRUE(headShown());
  HeadFacts facts;
  facts.finish = finishIsFront(working.s, done), facts.outcome = done.outcome;
  TEST_ASSERT_EQUAL_STRING("working", head(working.s, facts).phrase);
  // One that plays whole has the screen, from its words on: no other
  // agent's name is over its cheer.
  done.whole = true;
  for (int signMs : {-1, 600}) {
    done.signMs = signMs;
    paintFrame(p.s, *e, false, 0, nullptr, {}, working.s, done, rig::kRest, nullptr, 0, nullptr, 500);
    TEST_ASSERT_FALSE(headShown());
  }
}

// A finish's trophy has the top of the screen while it's up, whoever's
// finish it is: Little Win's pops up after the reveal and goes, Gold Rush's
// drops at its leap and rides its head.
void test_the_trophy_has_the_top_while_up() {
  FinishShow f;
  f.on = true, f.finish = Finish::kLittle, f.revealMs = 600;
  for (int age : {0, 1500, 3200}) f.ageMs = age, TEST_ASSERT_EQUAL(age == 1500, trophyShows(f));
  f.finish = Finish::kGoldRush;
  for (int age : {0, 2000, 5000}) f.ageMs = age, TEST_ASSERT_EQUAL(age == 2000, trophyShows(f));
  f.on = false;
  TEST_ASSERT_FALSE(trophyShows(f));
}

// A hand on the glass is whole on the screen: put far past the right edge
// by the rig, it comes in until its side is 4 px in from the edge.
void test_a_hand_on_the_glass_stays_on_the_screen() {
  auto e = std::make_unique<Engine>();
  for (int t = 0; t <= 960; t += 16) e->step(t);
  rig::Channels c = rig::kRest;
  c[rig::hand(1, rig::HandPart::kX)] = 30000;
  c[rig::hand(1, rig::HandPart::kSize)] = 1000;
  c[rig::hand(1, rig::HandPart::kGlass)] = 1000;
  Panel p;
  paintFrame(p.s, *e, false, 0, nullptr, {}, Strip{}, {}, c, nullptr, 0, nullptr, 500);
  const Hand& h = handsPlan().moved[1];
  TEST_ASSERT_TRUE(h.glass > 0);
  TEST_ASSERT_TRUE(h.x16 + h.drawn16() <= (kW - 4) * 16);
  handsPlan() = HandsPlan{};
}

// A card's frame (render/gel/card.h): Boop under the title, or small on the
// floor beside a picture, inside the panel; its steps' bars and line in the
// lane, kept as a lane is, and only with no row, which keeps the foot.
void test_a_card_keeps_boop_and_its_steps() {
  auto e = std::make_unique<Engine>();
  for (int t = 0; t <= 960; t += 16) e->step(t);
  CardShow c;
  c.on = true, c.slot = 0, c.agent = "Checkout", c.text = "Fixing the overflow", c.small = "2 of 5", c.a = 2, c.b = 5;
  c.ms = 5000;
  const Surface shape{kW, kH, nullptr, kCorner};
  const ScenePose words = cardPose(shape, c);
  TEST_ASSERT_TRUE(words.on && words.move.scale < 4096 && words.move.scale > 3000);
  TEST_ASSERT_EQUAL_INT(0, words.move.dx16);
  CardShow picture = c;
  picture.pic = 'c', picture.a = picture.b = 0;
  const ScenePose beside = cardPose(shape, picture);
  TEST_ASSERT_TRUE(beside.move.scale < 1500 && beside.move.dx16 > 0);
  TEST_ASSERT_TRUE(cardHasFoot(c));
  TEST_ASSERT_FALSE(cardHasFoot(picture));

  const SignShow sign;
  auto lit = [](const Panel& p, int from, int to) {
    int n = 0;
    for (int y = from; y < to; ++y)
      for (int x = 0; x < kW; ++x) n += p.px[size_t(y) * kW + x] != 0;
    return n;
  };
  const int bars = CardLayout::kBarsY;
  Panel kept, fresh, row;
  const Strip alone = Several("w").s;
  for (int i = 0; i < 2; ++i)
    paintFrame(kept.s, *e, false, 0, nullptr, sign, alone, {}, rig::kRest, nullptr, 0, nullptr, 500, nullptr, nullptr,
               nullptr, &c);
  paintFrame(fresh.s, *e, false, 0, nullptr, sign, alone, {}, rig::kRest, nullptr, 0, nullptr, 500, nullptr, nullptr,
             nullptr, &c);
  TEST_ASSERT_TRUE(sameRows(kept.s, fresh.s, 0, kH));
  TEST_ASSERT_GREATER_THAN_INT(5 * 40 * 6, lit(kept, bars - 3, bars + 4));
  TEST_ASSERT_FALSE(headShown());  // the card says whose it is
  // Another step: the lane is drawn again.
  const uint32_t key = cardFootKey(c);
  c.a = 3;
  TEST_ASSERT_NOT_EQUAL(key, cardFootKey(c));
  const Several several("ww");
  paintFrame(row.s, *e, false, 0, nullptr, sign, several.s, {}, rig::kRest, nullptr, 0, nullptr, 500, nullptr, nullptr,
             nullptr, &c);
  TEST_ASSERT_TRUE(rowShown());
}
