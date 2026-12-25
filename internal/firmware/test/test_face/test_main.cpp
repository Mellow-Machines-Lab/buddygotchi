// The renderer's shared parts, with no face: easing, the palette, the
// names of moods, states and animations, the fonts and how text is cut.
#include <unity.h>

#include <string>
#include <vector>

#include "render/types.h"
#include "render/font.h"
#include "render/palette.h"
#include "render/maths.h"

using namespace render;

void setUp() {}
void tearDown() {}

namespace {
struct Buf {
  std::vector<uint8_t> px = std::vector<uint8_t>(size_t(kWidth) * kHeight, 0);
  Canvas c{px.data()};
  uint8_t at(int x, int y) const { return px[size_t(y) * kWidth + x]; }
  int count(uint8_t v) const {
    int n = 0;
    for (uint8_t p : px) n += p == v;
    return n;
  }
};

}  // namespace

static void test_ease_is_monotonic_from_0_to_1024() {
  TEST_ASSERT_EQUAL_INT(0, ease(0, 150));
  TEST_ASSERT_EQUAL_INT(512, ease(75, 150));
  TEST_ASSERT_EQUAL_INT(1024, ease(150, 150));
  int last = 0;
  for (int t = 0; t <= 150; ++t) {
    TEST_ASSERT_TRUE(ease(t, 150) >= last);
    last = ease(t, 150);
  }
}

static void test_palette_ramps_run_from_black_to_the_ink() {
  TEST_ASSERT_EQUAL_HEX16(rgb565(kEyeRgb), palette().c[inkAt(kInkEye, kLevels)]);
  TEST_ASSERT_EQUAL_HEX16(rgb565(kAmberRgb), palette().c[inkAt(kInkAmber, kLevels)]);
  TEST_ASSERT_EQUAL_INT(kBlack, inkAt(kInkEye, 0));
  TEST_ASSERT_EQUAL_HEX16(rgb565(255, 0, 0), palette().c[kRed]);  // the bring-up pattern's colours stay
}

// The animations, each by its design's state's name: the brain's finish
// (task_complete, reply_ready), wake_up and notice, a tap's (poked,
// tap_spam), the board's own to a gesture (gesture) and listening. Each
// plays its own design. The older names ("cheer", "starting") are gone.
static void test_every_anim_has_a_name() {
  const char* names[] = {"task_complete", "reply_ready", "poked",   "tap_spam",
                         "wake_up",       "listening",   "gesture", "notice"};
  int moments = 0;
  for (int i = 0; i < int(SceneState::kCount); ++i) moments += isMoment(SceneState(i));
  TEST_ASSERT_EQUAL_INT(8, moments);
  for (const char* name : names) {
    TEST_ASSERT_TRUE_MESSAGE(isMoment(stateFromName(name)), name);
    TEST_ASSERT_EQUAL_STRING(name, stateName(stateFromName(name)));  // its own design
  }
  TEST_ASSERT_EQUAL_STRING("none", stateName(SceneState::kNone));
  for (const char* gone : {"cheer", "wiggle", "dance", "starting"})
    TEST_ASSERT_TRUE_MESSAGE(stateFromName(gone) == SceneState::kIdle, gone);
}

// characters/CHARACTER.md §9: the pack's moods, by the
// names the Mac sends; a missing or unknown one is the startup mood, happy.
static void test_every_mood_has_a_name() {
  TEST_ASSERT_EQUAL_INT(kMoodCount, int(Mood::kCount));
  for (int i = 0; i < int(Mood::kCount); ++i) TEST_ASSERT_TRUE(moodFromName(moodName(Mood(i))) == Mood(i));
  TEST_ASSERT_EQUAL_STRING("happy", moodName(render::kStartupMood));
  for (const char* other : {"cheerful", "no_such_mood", "", "Happy", "Calm"}) {
    TEST_ASSERT_TRUE_MESSAGE(moodFromName(other) == Mood::kHappy, other);
    Mood m = Mood::kSad;
    TEST_ASSERT_FALSE_MESSAGE(parseMood(other, m), other);
    TEST_ASSERT_TRUE(m == Mood::kSad);  // untouched
  }
  TEST_ASSERT_TRUE(moodFromName(nullptr) == Mood::kHappy);
}

// The designs' 21 states by name, in the wire's order, the
// first seven keeping their numbers; a missing or unknown one is idle.
static void test_every_state_has_a_name() {
  TEST_ASSERT_EQUAL_INT(21, int(SceneState::kCount));
  const char* names[] = {"idle",     "working",     "needs_you", "task_complete", "asleep",    "no_app",  "listening",
                         "planning", "terminal",    "tool_use",  "searching",     "analyzing", "testing", "delegating",
                         "waiting",  "reply_ready", "poked",     "tap_spam",      "wake_up",   "gesture", "notice"};
  for (int i = 0; i < int(sizeof names / sizeof names[0]); ++i) {
    TEST_ASSERT_EQUAL_STRING(names[i], stateName(SceneState(i)));
    TEST_ASSERT_TRUE(stateFromName(names[i]) == SceneState(i));
  }
  for (const char* other : {"cheer", "busy", "", "Idle"})
    TEST_ASSERT_TRUE_MESSAGE(stateFromName(other) == SceneState::kIdle, other);
  TEST_ASSERT_TRUE(stateFromName(nullptr) == SceneState::kIdle);
}

static void test_text_is_as_wide_as_its_letters_and_utf8_aware() {
  for (const Font* f : {&kSmall, &kLarge, &kSign}) {
    TEST_ASSERT_EQUAL_INT(stringWidth(*f, "a") + stringWidth(*f, "b"), stringWidth(*f, "ab"));
    TEST_ASSERT_EQUAL_INT(stringWidth(*f, "\xC2\xB7") + stringWidth(*f, "ab"), stringWidth(*f,
                                                                                           "a\xC2\xB7"
                                                                                           "b"));
    // The columns that fit a room, to the pixel.
    const int w = stringWidth(*f, "Will");
    TEST_ASSERT_EQUAL_INT(4, columnsIn(*f, "Willow", w));
    TEST_ASSERT_EQUAL_INT(3, columnsIn(*f, "Willow", w - 1));
    TEST_ASSERT_EQUAL_INT(0, columnsIn(*f, "Willow", 0));
    // A wrapped line is never wider than its room, whatever its letters.
    char lines[2][48];
    const int n = wrapText(*f, "WWWW illi mmmm a-very-long-tail", 9 * f->col, 2, lines[0], 48);
    for (int i = 0; i < n; ++i) TEST_ASSERT_TRUE(stringWidth(*f, lines[i]) <= 9 * f->col);
  }
  Buf b;
  int end = drawString(b.c, kSmall, 10, 10, "Hi", kInkAmber);
  TEST_ASSERT_EQUAL_INT(10 + stringWidth(kSmall, "Hi"), end);
  TEST_ASSERT_TRUE(b.count(inkAt(kInkAmber, kLevels)) > 10);
  // Accented letters show plain, anything else outside the font
  // as one "?" per character.
  Buf accented, plain, other, marks;
  TEST_ASSERT_EQUAL_INT(stringWidth(kSmall, "cafe"), stringWidth(kSmall, "caf\xC3\xA9"));
  drawString(accented.c, kSmall, 0, 0,
             "caf\xC3\xA9 \xC3\x9C"
             "ber",
             kInkAmber);
  drawString(plain.c, kSmall, 0, 0, "cafe Uber", kInkAmber);
  TEST_ASSERT_TRUE(accented.px == plain.px);
  // An unsupported emoji and a truncated character each draw one '?', leaving the next letter intact.
  drawString(other.c, kSmall, 0, 0,
             "🚀\xE4\xB8"
             "A",
             kInkAmber);
  drawString(marks.c, kSmall, 0, 0, "??A", kInkAmber);
  TEST_ASSERT_TRUE(other.px == marks.px);
}

static void test_cjk_glyphs_have_distinct_ink_and_advance_by_columns() {
  TEST_ASSERT_EQUAL_INT(4, glyphCount("프로"));
  TEST_ASSERT_EQUAL_INT(3, glyphCount("カｶ"));  // fullwidth and halfwidth katakana
  for (const Font* f : {&kSmall, &kLarge, &kSign}) {
    Buf han, kana, hangul, fallback;
    TEST_ASSERT_EQUAL_INT(2 * f->col, drawString(han.c, *f, 0, 0, "中", kInkAmber));
    TEST_ASSERT_EQUAL_INT(2 * f->col, drawString(kana.c, *f, 0, 0, "あ", kInkAmber));
    TEST_ASSERT_EQUAL_INT(2 * f->col, drawString(hangul.c, *f, 0, 0, "한", kInkAmber));
    drawString(fallback.c, *f, 0, 0, "?", kInkAmber);
    for (const Buf* glyph : {&han, &kana, &hangul}) {
      TEST_ASSERT_TRUE(glyph->count(inkAt(kInkAmber, kLevels)) > 0);
      TEST_ASSERT_TRUE(glyph->px != fallback.px);
    }
    TEST_ASSERT_TRUE(han.px != kana.px && kana.px != hangul.px && hangul.px != han.px);
    TEST_ASSERT_EQUAL_INT(7 * f->col + stringWidth(*f, "A!"), stringWidth(*f, "A中あ한ｶ!"));
  }
}

static void test_cjk_cuts_wraps_and_folds_keep_whole_characters() {
  TEST_ASSERT_EQUAL_INT(0, cutAt("中文", 1));
  TEST_ASSERT_EQUAL_INT(3, cutAt("A中文", 4));
  TEST_ASSERT_EQUAL_INT(4, bytesOf("A中文", 4));
  TEST_ASSERT_EQUAL_INT(7, bytesOf("A中文", 5));
  char lines[2][12];
  TEST_ASSERT_EQUAL_INT(2, wrapText("中文かな한", 5, 2, lines[0], sizeof lines[0]));
  TEST_ASSERT_EQUAL_STRING("中文", lines[0]);
  TEST_ASSERT_EQUAL_STRING("か..", lines[1]);
  // The first line has columns left, but no bytes for a space before the next word.
  char tight[2][4];
  TEST_ASSERT_EQUAL_INT(2, wrapText("中 A", 5, 2, tight[0], sizeof tight[0]));
  TEST_ASSERT_EQUAL_STRING("中", tight[0]);
  TEST_ASSERT_EQUAL_STRING("A", tight[1]);

  char out[32];
  TEST_ASSERT_EQUAL_INT(13, foldText(" é中\tかな·한…ｶ ", 18, out, sizeof out));
  TEST_ASSERT_EQUAL_STRING("e中 かな·한…ｶ", out);
  TEST_ASSERT_EQUAL_INT(4, foldText("中文かな", 5, out, sizeof out));
  TEST_ASSERT_EQUAL_STRING("中..", out);
  out[6] = '!';
  TEST_ASSERT_EQUAL_INT(4, foldText("中文", 10, out, 6));  // one byte short of room for both and the NUL
  TEST_ASSERT_EQUAL_STRING("中..", out);                   // cut, never a whole-looking "中"
  TEST_ASSERT_EQUAL_INT('!', out[6]);
  TEST_ASSERT_EQUAL_INT(4, foldText("中文", 10, out, 7));
  TEST_ASSERT_EQUAL_STRING("中文", out);
  // A name the board keeps in 13 bytes: 12 columns, but 18 bytes. Cut,
  // so the row shows "搜索索…", never "搜索索引" as if whole.
  char name[13];
  TEST_ASSERT_EQUAL_INT(8, foldText("搜索索引重建", 12, name, sizeof name));
  TEST_ASSERT_EQUAL_STRING("搜索索..", name);
}

// Text that doesn't fit is cut by one rule on every face (cutAt): at the
// end of its last word within the room, after the last "·", when that
// keeps at least half the room, else mid-word; never ending on a space or
// a "·", and ".." after it.
void test_text_is_cut_at_a_word_where_one_fits() {
  TEST_ASSERT_EQUAL_INT(12, cutAt("still broken after all", 16));               // "still broken.."
  TEST_ASSERT_EQUAL_INT(13, cutAt("what does the turn do", 14));                // no space before ".."
  TEST_ASSERT_EQUAL_INT(16, cutAt("a supercalifragilistic", 16));               // "a" is under half: mid-word
  TEST_ASSERT_EQUAL_INT(16, cutAt("claude \xC2\xB7 a-very-long-project", 16));  // not "claude.."
  TEST_ASSERT_EQUAL_INT(17, cutAt("claude \xC2\xB7 Make the device answer", 17));
  TEST_ASSERT_EQUAL_INT(5, cutAt("hello \xC2\xB7 world", 7));  // not "hello ·.."
  TEST_ASSERT_EQUAL_INT(0, cutAt("anything", 0));
}

// A long thread or project wraps at spaces, and after a hyphen where a
// name has no space ("a-very-long-" then "project-name"), inside a word
// only when there's neither.
void test_text_wraps_at_spaces_and_hyphens() {
  char lines[3][48];
  TEST_ASSERT_EQUAL_INT(2, wrapText("Thread name on \"needs..", 16, 3, &lines[0][0], 48));
  TEST_ASSERT_EQUAL_STRING("Thread name on", lines[0]);
  TEST_ASSERT_EQUAL_STRING("\"needs..", lines[1]);
  TEST_ASSERT_EQUAL_INT(2, wrapText("a-very-long-project-n..", 16, 3, &lines[0][0], 48));
  TEST_ASSERT_EQUAL_STRING("a-very-long-", lines[0]);
  TEST_ASSERT_EQUAL_STRING("project-n..", lines[1]);
  TEST_ASSERT_EQUAL_INT(2, wrapText("fix a-very-long-project-name", 16, 3, &lines[0][0], 48));
  TEST_ASSERT_EQUAL_STRING("fix a-very-long-", lines[0]);
  TEST_ASSERT_EQUAL_STRING("project-name", lines[1]);
  TEST_ASSERT_EQUAL_INT(2, wrapText("one two three four five six", 10, 2, &lines[0][0], 48));
  TEST_ASSERT_EQUAL_STRING("one two", lines[0]);
  TEST_ASSERT_EQUAL_STRING("three..", lines[1]);  // the last line cut as cutAt cuts
  TEST_ASSERT_EQUAL_INT(1, wrapText("supercalifragilistic expialidocious", 10, 1, &lines[0][0], 48));
  TEST_ASSERT_EQUAL_STRING("supercal..", lines[0]);
  TEST_ASSERT_EQUAL_INT(1, wrapText("caf\xC3\xA9 \xC2\xB7 ok", 16, 3, &lines[0][0], 48));
  TEST_ASSERT_EQUAL_INT(9, glyphCount(lines[0]));
  TEST_ASSERT_EQUAL_INT(0, wrapText("   ", 16, 3, &lines[0][0], 48));
}

// A sign's words (foldText): as the fonts draw them, trimmed, and at most
// the glyphs asked for, cut as cutAt cuts them, with "..".
void test_text_folds_and_cuts_to_its_glyphs() {
  char out[40];
  TEST_ASSERT_EQUAL_INT(12, foldText("  bye bye code ", 18, out, sizeof out));
  TEST_ASSERT_EQUAL_STRING("bye bye code", out);
  TEST_ASSERT_EQUAL_INT(18, foldText("exactly eighteen!!", 18, out, sizeof out));
  TEST_ASSERT_EQUAL_STRING("exactly eighteen!!", out);
  TEST_ASSERT_EQUAL_INT(18, foldText("nineteen glyphs, ok", 18, out, sizeof out));
  TEST_ASSERT_EQUAL_STRING("nineteen glyphs,..", out);
  TEST_ASSERT_EQUAL_INT(14, foldText("still broken after", 15, out, sizeof out));  // no space before ".."
  TEST_ASSERT_EQUAL_STRING("still broken..", out);
  TEST_ASSERT_EQUAL_INT(14, foldText("still broken  aft\xC3\xA9r all", 18, out, sizeof out));
  TEST_ASSERT_EQUAL_STRING("still broken..", out);
  TEST_ASSERT_EQUAL_INT(7, foldText("hello \xC2\xB7 world", 9, out, sizeof out));
  TEST_ASSERT_EQUAL_STRING("hello..", out);
  TEST_ASSERT_EQUAL_INT(7, foldText("\xC3\xA9t\xC3\xA9\t\xC2\xB7 \xE2\x9C\x93", 18, out, sizeof out));
  TEST_ASSERT_EQUAL_STRING("ete \xC2\xB7 ?", out);
  std::string dots;  // "·" is two bytes: 18 of them still fit app::kSignBytes
  for (int i = 0; i < 18; ++i) dots += "\xC2\xB7";
  TEST_ASSERT_EQUAL_INT(18, foldText(dots.c_str(), 18, out, 37));
  TEST_ASSERT_EQUAL_STRING(dots.c_str(), out);
  TEST_ASSERT_EQUAL_INT(0, foldText("   ", 18, out, sizeof out));
  TEST_ASSERT_EQUAL_STRING("", out);
  TEST_ASSERT_EQUAL_INT(0, foldText(nullptr, 18, out, sizeof out));
  TEST_ASSERT_EQUAL_INT(4, foldText("abcdefgh", 18, out, 5));  // a short buffer holds what fits, cut
  TEST_ASSERT_EQUAL_STRING("ab..", out);
  TEST_ASSERT_EQUAL_INT(4, foldText("ab cdefghijklmnopqrstu", 18, out, 6));  // and a cut, with its ".."
  TEST_ASSERT_EQUAL_STRING("ab..", out);
}

// A piece of work's name as a person writes it, and a card's title.
static void test_a_name_reads_as_a_name() {
  char out[40];
  const char* const names[][2] = {{"landing-page-copy", "Landing page copy"},
                                  {"api", "Api"},
                                  {"iPhone fix", "iPhone fix"},
                                  {"Fix the re-index", "Fix the re-index"},
                                  {"snake_case", "Snake case"},
                                  {"", ""}};
  for (const auto& n : names) {
    foldName(n[0], 30, out, sizeof out);
    TEST_ASSERT_EQUAL_STRING(n[1], out);
  }
  foldTitle("re-indexing", 30, out, sizeof out);
  TEST_ASSERT_EQUAL_STRING("Re-indexing", out);
}

int main(int, char**) {
  UNITY_BEGIN();
  RUN_TEST(test_a_name_reads_as_a_name);
  RUN_TEST(test_ease_is_monotonic_from_0_to_1024);
  RUN_TEST(test_palette_ramps_run_from_black_to_the_ink);
  RUN_TEST(test_every_anim_has_a_name);
  RUN_TEST(test_every_mood_has_a_name);
  RUN_TEST(test_every_state_has_a_name);
  RUN_TEST(test_text_is_as_wide_as_its_letters_and_utf8_aware);
  RUN_TEST(test_cjk_glyphs_have_distinct_ink_and_advance_by_columns);
  RUN_TEST(test_cjk_cuts_wraps_and_folds_keep_whole_characters);
  RUN_TEST(test_text_is_cut_at_a_word_where_one_fits);
  RUN_TEST(test_text_wraps_at_spaces_and_hyphens);
  RUN_TEST(test_text_folds_and_cuts_to_its_glyphs);
  return UNITY_END();
}
