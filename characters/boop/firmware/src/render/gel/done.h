// The finished turn the brain's reaction is about (render::DoneShow), as
// the gel marks it: once its words have ended, its thread's name held up on
// the low sign (render/gel/low_sign.h), in its outcome's colour, and
// nothing else: the screen stays clear. It goes once it has lingered
// (app/behaviour.h), dropping away. A celebration's gold has the sign and
// the panel's rim glowing gold too.
// Integer, and a function of what's shown alone, so the board, the
// simulator and the Mac's mirror draw the same frame.
#pragma once
#include "render/face.h"
#include "render/gel/low_sign.h"
#include "render/surface.h"

namespace render::gel {

// How long the gold glow takes to come, and to fade as its sign goes.
constexpr int kGlowInMs = 300, kGlowOutMs = 1000;
// How far in from the panel's edge the glow reaches, in px, and how strong
// it is at the edge (0–255).
constexpr int kGlowPx = 26, kGlowPeak = 200;
// Fainter than this, a pixel of it is none: its 565 tail only tints.
constexpr int kGlowFaintest = 12;

// The low sign that names it: none until it's up.
LowSign finishSign(const DoneShow& done);
// A celebration's gold (render::SignShow's `gold`): its words on the low
// sign, a star before them, rim and words gold, kGoldAfterMs after the
// reaction starts, so the sign it may come with rises first; and the rim
// glowing gold.
constexpr int kGoldAfterMs = 400;
struct GoldShow {
  LowSign sign;
  int glow = 0;  // its strength at the panel's edge, 0–255
};
GoldShow goldShow(const SignShow& sign);

// A glow of `ink` at `peak` (0–255) at the panel's edge, on rows
// [from, to), over whatever's drawn there: a celebration's gold.
void paintGlow(Surface& surface, int peak, uint16_t ink, int from, int to);

}  // namespace render::gel
