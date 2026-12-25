// The sign: a cream board Boop holds up in both hands, under its mouth. It
// has what Boop says, a reaction's words, a finished turn's name, a line it
// remembers and a celebration's, in navy; only the mark before them and the
// XP after them have a colour. It comes up from behind the lane's top row
// and goes back down behind it, and never draws in the lane, so the agents'
// row stays under it.
// A function of the LowSign alone, so the board, the simulator and the Mac's
// mirror draw the same frame.
#pragma once
#include <cstdint>

#include "render/gel/raster.h"
#include "render/surface.h"

namespace render::gel {

struct LowSign {
  // kRing: today's ring, full; kGold to kBronze: a league's medal.
  enum class Mark : uint8_t { kNone, kTick, kCross, kDots, kStar, kRing, kGold, kSilver, kBronze };
  const char* text = nullptr;  // none: no sign
  Mark mark = Mark::kNone;     // before the words, in its own colour
  uint32_t ms = 0;             // how long since it began to rise
  int32_t leftMs = -1;         // how long until it has fallen away, -1 for no end yet
  // One line at most, cut.
  bool oneLine = false;
  // The XP its moment earned, after the words, "+5 XP". 0 for none.
  int xp = 0;
  // A second line, small and grey, one line at most: null for none.
  const char* note = nullptr;
  bool shows() const { return text && *text; }
};

// It rises over this long, and falls away over the last of its leftMs.
constexpr int kLowSignRiseMs = 280, kLowSignFallMs = 400;
// The most glyphs it holds, two lines of the small size; a longer text is cut
// as render::cutAt cuts it.
constexpr int kLowSignMostGlyphs = 50;

// How it's laid out on a surface: the font's size, its lines and the board, at
// rest. Pure, for the tests.
struct LowSignLayout {
  static constexpr int kLineBytes = 3 * kLowSignMostGlyphs + 1;
  bool large = false;  // the sign's font, for a short name; else the large one
  int lines = 0;
  char line[2][kLineBytes] = {};
  char note[kLineBytes] = "", xp[12] = "";
  int first = 0;  // how wide the words are with their mark and XP
  int w = 0, h = 0;
};
LowSignLayout lowSignLayout(int width, int height, int corner, const LowSign& sign);
// What a turn or a moment earned, as it's written everywhere: "+5 XP".
void xpWords(int xp, char* out, size_t size);

// How far down it still is, 0 (up) to 1024 (out of sight).
int lowSignDrop(const LowSign& sign);
// Where Boop holds it: the middle of its body, and the row under its mouth,
// px. The sign stands there as far as it's clear of the lane.
struct SignHold {
  int cx = 0, under = 0;
};
// Its board's place on a surface now, held there.
Box lowSignBox(const Surface& surface, const LowSignLayout& layout, const LowSign& sign, SignHold hold);
// The sign, over Boop, with the hands that hold it (HandsAt::kSign): one
// that's elsewhere isn't on it.
void paintLowSign(Surface& surface, const LowSign& sign, SignHold hold);

}  // namespace render::gel
