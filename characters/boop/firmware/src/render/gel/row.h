// The one screen for any number of agents: the top line and the row
// (render/screens.h's Strip). Layout only, pure, so drawing (lane.cpp)
// and the finger (GelFace::rowAt) read the same boxes.
//
//   rows 0 … 58     the top line: the front agent's lane dot, its name and
//                   what it does now; in an amber capsule while it needs you
//   rows 328 … 410  the row: the other agents, a small Boop and a name each,
//                   one that needs you first in a capsule, "+N" at the end,
//                   spread across as far as the panel's corners let it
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
// Where the bar starts, under the desk: the row's finger boxes reach up to
// it (the touch canvas's barTop).
constexpr int kBarTop = 304;
// The canvas row of the bar's top: the first whose panel row is kBarTop's.
constexpr int kBarTopCanvas = (kBarTop * kHeight + 409) / 410;
// The row's parts stand an equal gap apart, the widest of kRowGapMost down
// to kRowGapLeast, in steps of 4, that keeps the row centred and clear of
// the corners. A part takes at least kHitLeast with its gap: a finger's 87
// px across even as the touch canvas's coarser columns land on the panel's
// (x * width / 320).
constexpr int kRowGapLeast = 12, kRowGapMost = 40, kHitLeast = 90;
// A name in the row: at most this many columns, cut by fitName.
constexpr int kNameCols = 9;
// A short capsule's name, when two short capsules with whole names are still
// too wide: cut further before an agent that needs you hides in "+N".
constexpr int kTightNameCols = 6;
// "+N": a disk as tall as a capsule.
constexpr int kMoreDisk = 60;
// A small Boop's body in its sprite (mini.h's box, kBoxW × kBoxH): this many
// columns in from either side, and an asking one's a row lower than the
// sprite's middle.
constexpr int kMiniSide = 3, kMiniLow = 1;
// The needs-you capsule: tall; its small Boop's body as far in from the
// round end as from the top and the bottom, near enough; the words a gap
// after the body, and more room after them than before, as text wants to
// look even beside a round end.
constexpr int kAskH = 60, kAskInset = 10, kAskTextGap = 8, kAskEnd = 18;
// How far in from the panel's rounded edge anything stands (Surface::inset).
constexpr int kEdgeGap = 4;

// The agents' names and the list's words: the gel's 17 px font,
// 10 × 24 cells (fonts_gel.h, which only lane.cpp holds).
const Font& nameFont();
// The first and the last + 1 of the rows of its cell that any of a font's
// glyphs ink.
void inkRows(const Font& f, int& top, int& bottom);
// The columns of `text`'s cells that its glyphs leave empty at its start and
// its end, so it can be centred by its ink: "+17"'s plus sits further in
// than its 7 does.
void inkSides(const Font& f, const char* text, int& left, int& right);

// The row's middle on a panel `height` tall: a plain item's, its small Boop
// and its name together, and so the capsules', "+N"'s and today's words'.
inline int rowMiddleOf(int height) { return height * kLaneTop / kHeight + height * 33 / 410; }

// What an agent's pip kind asks of you ('n' your OK, 'q' a question, 'p' a
// plan), or null for none.
const char* askWords(char kind);
// What a request you put off says, on the top line and in the list: your
// hold answered nothing, so its agent waits still.
inline constexpr const char* kStillWaiting = "still waiting";
// The name the row shows for pip `i`: the front one's is the strip's `who`
// (the Mac sends it no pip name).
inline const char* rowName(const Strip& s, int i) {
  const char* name = i == s.watch ? s.who : s.pipName[i];
  return name ? name : "";
}
// What of a pip's kind the row draws: working with a card is working there
// (the same pose, brightness and ink); anything unknown, idle.
inline char drawnKind(char kind) { return kind == 'c' ? 'w' : pipKindOf(kind); }
// A small Boop's pose for a pip kind, and how bright it and its name draw:
// working ones a little dim, idle ones more, one that needs you whole.
MiniPose miniPose(char kind);
int miniAlpha(char kind);

// Where the row's things are on a panel w × h with corners of `corner`,
// for `strip`: its pips that need you first, then the rest, each in the
// order sent, the front one among them; as many as fit, then "+N" for the
// agents left out.
struct RowLayout {
  struct Item {
    int pip = -1;        // the strip's pip it is
    bool asks = false;   // in a needs-you capsule
    bool front = false;  // the front one, which the top line follows: the tab picked
    Box box;             // what it draws: the capsule, or the small Boop and the name
    Box hit;             // where a finger picks it, wider and taller than drawn
    int miniX = 0, miniY = 0;
    int nameX = 0, nameY = 0;  // the name's cell top left
    Fit name;                  // what of the name shows
    int askY = 0;              // a capsule's second line
  };
  int w = 0, h = 0, corner = 0;
  int count = 0;
  Item items[Strip::kPips];
  int more = 0;                 // the agents "+N" stands for, 0 for none
  bool moreAsks = false;        // one of them needs you
  bool terse = false;           // the capsules short: the name alone, no ask
  int askNameCols = kNameCols;  // a short capsule's name's columns at most
  Box moreBox, moreHit;
  int miniW = 0, miniH = 0;
  RowLayout(const Strip& strip, int width, int height, int cornerRadius);
  // A length laid out on the AMOLED's 410 rows.
  int u(int v) const { return v * h / 410; }
  int barTop() const { return u(kBarTop); }
  int rowTop() const { return h * kLaneTop / kHeight; }
  int middle() const { return rowMiddleOf(h); }
  // The top of the front item's mark, under the names.
  int markY() const { return rowTop() + u(66); }
  int gap = 0;  // between the parts
  // What the panel point (x, y) is on: an item's pip, RowLayout::kMore for
  // "+N", or -1. Rows from the bar's top down.
  static constexpr int kMore = -2;
  int at(int x, int y) const;

 private:
  bool place(const Strip& strip, const int* order, int n, int more, int gap, bool centred);
};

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
// Whether a finished turn is the front agent's: its thread (else its agent)
// is the top line's name, either one maybe cut by the Mac ("..", "…"); with
// no agents sent, there is only the one. Another agent's finish never
// words the front agent's top line.
bool finishIsFront(const Strip& s, const DoneShow& done);
// The other agent's pip a finish the row marks is (DoneShow::inRow), if
// this row draws it; else -1, and its card goes up.
int finishInRow(const Strip& s, const RowLayout& row, const DoneShow& done);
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
