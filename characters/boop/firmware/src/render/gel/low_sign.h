// The sign: one soft pill in the row's place, always in the same spot, the
// whole of Boop clear above it. It holds what Boop says, a reaction's words,
// a finished turn's name, a line it remembers and a celebration's, in warm
// white; only the mark before them and the XP after them have a colour. It's
// the lane's to draw: it stays inside the lane's rows, so a frame whose sign
// hasn't moved keeps them and pushes nothing there.
// A function of the LowSign alone, so the board, the simulator and the Mac's
// mirror draw the same frame.
#pragma once
#include <cstdint>

#include "render/surface.h"

namespace render::gel {

struct LowSign {
  // kRing: today's ring, full; kGold to kBronze: a league's medal.
  enum class Mark : uint8_t { kNone, kTick, kCross, kDots, kStar, kRing, kGold, kSilver, kBronze };
  const char* text = nullptr;  // none: no sign
  Mark mark = Mark::kNone;     // before the words, in `ink`
  uint16_t ink = 0;            // its mark's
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

// How it's laid out on a surface: the font's size, its lines and the pill, at
// rest. Pure, for the tests.
struct LowSignLayout {
  static constexpr int kLineBytes = 3 * kLowSignMostGlyphs + 1;
  bool large = false;  // the sign's font, for a short name; else the bubble's
  int lines = 0;
  char line[2][kLineBytes] = {};
  char note[kLineBytes] = "", xp[12] = "";
  int first = 0;  // how wide the words are with their mark and XP
  int x = 0, y = 0, w = 0, h = 0;
};
LowSignLayout lowSignLayout(int width, int height, int corner, const LowSign& sign);
// What a turn or a moment earned, as it's written everywhere: "+5 XP".
void xpWords(int xp, char* out, size_t size);

// How far below its place it is now: 0 at rest.
int lowSignDrop(const LowSign& sign, int height);
// How much of the row under it still shows, 255 (none of the sign up) to
// 0: gone by the time it's half way up, before its rim reaches the row's
// names.
int lowSignStripAlpha(const LowSign& sign, int height);
// What it shows, as a key that's the same exactly when its pixels are, never 0.
uint32_t lowSignKey(const LowSign& sign);
// The sign, over whatever the lane drew.
void paintLowSign(Surface& surface, const LowSign& sign);

}  // namespace render::gel
