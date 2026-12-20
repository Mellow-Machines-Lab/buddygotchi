// The one screen for any number of agents: the top line, the title and the
// row (render/screens.h's Strip). Layout only, pure, so drawing (lane.cpp)
// and the finger (GelFace::rowAt) read the same boxes.
//
//   rows 0 … 58     the top line: the front agent's lane dot, its name and
//                   what it does now; in an amber capsule while it needs you
//   rows 304 … 328  the title, "4 Boops working", with two or more agents
//   rows 328 … 410  the row: the other agents, a small Boop and a name each,
//                   one that needs you first in a capsule, "+N" at the end
//
// Rows are the AMOLED's 410, in proportion on any other panel.
#pragma once
#include <cstdint>

#include "render/font.h"
#include "render/gel/lane.h"
#include "render/gel/mini.h"
#include "render/screens.h"
#include "render/surface.h"
#include "render/types.h"

namespace render::gel {

// The top line's band, its text's middle, and its capsule's rows.
constexpr int kHeadBottom = 58, kHeadMiddle = 35, kHeadCapsuleTop = 13, kHeadCapsuleH = 44;
// The title's cell top, which is also where the bar starts (the touch
// canvas's barTop).
constexpr int kTitleTop = 304;
// The canvas row of the bar's top: the first whose panel row is the title's.
constexpr int kBarTopCanvas = (kTitleTop * kHeight + 409) / 410;
// What the gap between things in the row is, and a plain item's least width:
// with its gap, a finger's 87 px across even as the touch canvas's coarser
// columns land on the panel's (x * width / 320).
constexpr int kRowGap = 12, kItemLeast = 90 - kRowGap;
// A name in the row: at most this many columns, cut by fitName.
constexpr int kNameCols = 9;
// "+N": a disk this wide.
constexpr int kMoreDisk = 62;
// The needs-you capsule: tall, its small Boop's inset, the gap after it and
// the pad at its end.
constexpr int kAskH = 64, kAskPad = 2, kAskTextGap = 4, kAskEnd = 16;
// How far in from the panel's rounded edge anything stands (Surface::inset).
constexpr int kEdgeGap = 4;

// The agents' names, the title and the list's words: the gel's 17 px font,
// 10 × 24 cells (fonts_gel.h, which only lane.cpp holds).
const Font& nameFont();
// The first and the last + 1 of the rows of its cell that any of a font's
// glyphs ink.
void inkRows(const Font& f, int& top, int& bottom);

// What an agent's pip kind asks of you ('n' your OK, 'q' a question, 'p' a
// plan), or null for none.
const char* askWords(char kind);
// What of a pip's kind the row draws: working with a card is working there
// (the same pose, brightness and ink); anything unknown, idle.
inline char drawnKind(char kind) { return kind == 'c' ? 'w' : pipKindOf(kind); }
// A small Boop's pose for a pip kind, and how bright it and its name draw:
// working ones a little dim, idle ones more, one that needs you whole.
MiniPose miniPose(char kind);
int miniAlpha(char kind);

// Where the row's things are on a panel w × h with corners of `corner`,
// for `strip` (its pips other than the front one, needs-you first, then
// the rest while they fit, then "+N" for the agents left out).
struct RowLayout {
  struct Item {
    int pip = -1;       // the strip's pip it is
    bool asks = false;  // in a needs-you capsule
    Box box;            // what it draws: the capsule, or the small Boop and the name
    Box hit;            // where a finger picks it, wider and taller than drawn
    int miniX = 0, miniY = 0;
    int nameX = 0, nameY = 0;  // the name's cell top left
    Fit name;                  // what of the name shows
    int askY = 0;              // a capsule's second line
  };
  int w = 0, h = 0, corner = 0;
  int count = 0;
  Item items[Strip::kPips];
  int more = 0;           // the agents "+N" stands for, 0 for none
  bool moreAsks = false;  // one of them needs you
  Box moreBox, moreHit;
  int miniW = 0, miniH = 0;
  RowLayout(const Strip& strip, int width, int height, int cornerRadius);
  // A length laid out on the AMOLED's 410 rows.
  int u(int v) const { return v * h / 410; }
  int titleTop() const { return u(kTitleTop); }
  int rowTop() const { return h * kLaneTop / kHeight; }
  int middle() const { return rowTop() + u(33); }  // the capsules' and "+N"'s
  // What the panel point (x, y) is on: an item's pip, RowLayout::kMore for
  // "+N", or -1. Rows from the title's top down.
  static constexpr int kMore = -2;
  int at(int x, int y) const;

 private:
  bool place(const Strip& strip, const int* order, int n, int more);
};

// The title over the row, with two or more agents: "4 Boops working", every
// agent working now, the front one too; with none working, "5 Boops
// resting", all of them. Empty with one agent or none.
void titleWords(const Strip& strip, char* out, int size);

// What the top line says, besides the strip: the work's term (lane.cpp's
// termFor) and its ink, a finished turn showing (its outcome; its XP is the
// sign's), and a request whose kind the Mac didn't say.
struct HeadFacts {
  const char* term = nullptr;
  uint16_t termInk = 0;
  int termSlot = -1;  // the lane the term is from, -1 for none
  bool finish = false;
  Outcome outcome = Outcome::kNone;
  bool unknownAsk = false;
};
// The top line laid out: the dot, the name and the phrase centred as one
// group, `dx` off while a swipe moves it; needs you's in its capsule.
struct HeadLine {
  static constexpr int kPhraseBytes = 48;
  bool shows = false, asks = false;
  bool opens = false;  // it names an agent of the pips: a tap opens its thread
  const char* name = "";
  char phrase[kPhraseBytes] = "";
  Fit nameFit, phraseFit;  // what of each shows
  uint16_t dot = 0, phraseInk = 0;
  int dotX = 0, nameX = 0, phraseX = 0, textY = 0, width = 0;
  Box capsule;  // round, kHeadCapsuleH tall: needs you's, or the dark one over a
                // picture
};
// The fit, when both don't: a state's words ("needs your OK", "done") are
// never cut, the name gives way; a work's term leaves the name kNameKeeps
// columns (more when it's short) and is cut with "…" in the rest.
constexpr int kNameKeeps = 14;
HeadLine headLine(const Strip& strip, const HeadFacts& facts, int width, int height, int corner, int dx = 0);

}  // namespace render::gel
