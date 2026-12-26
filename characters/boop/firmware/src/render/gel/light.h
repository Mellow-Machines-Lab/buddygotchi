// The light under each Boop: a soft pool in an agent's lane colour, lying
// where it stands, so every body keeps the buddy's own colour. The small
// Boops' (render/gel/mini.h) are their agents'; the big one's, fainter, is
// the front agent's, with several agents, and glides to the next one's
// colour on a switch. It stays on the ground while the body moves. Every
// fall-off is dithered to the panel's steps, so it shows no rings. Integer,
// so the board and the simulator match pixel for pixel.
#pragma once
#include "render/surface.h"
#include <cstdint>
namespace render::gel {
// How long the big one's takes to come, to go and to change colour.
constexpr uint32_t kLightMs = 320;
// How far a small Boop's reaches past its sprite's box, at either side and
// below, px of the AMOLED's 410 rows.
constexpr int kMiniLightSide = 5, kMiniLightLow = 5;

// Once a frame: the lane slot whose light the big Boop has, -1 for none.
void noteLight(int slot, uint32_t now);
// None, at once: the face starts again.
void resetLight();
// The big one's: on the black round its foot, and up on the foot itself. Once
// a frame, whether there's any to draw, and its inks made if there is; then
// its rows [from, to), once the body is drawn in them and in row `to`, and
// before anything is over it. Drawn with the body, a band at a time and on
// both cores (render/gel/painter.cpp): its pixels are still in the cache.
bool readyLight();
void lightRows(Surface& s, int from, int to);
// Along the desk's edge, rows [y0, y1) of [x0, x1), just after it's drawn at
// `alpha`.
void lightDesk(Surface& s, int x0, int y0, int x1, int y1, int alpha);
// A small Boop's in `slot`'s colour, its sprite's box w × h just drawn at
// (x, y) from `sprite`, on a ground of one ink: `ground`. Only inside `clip`.
void lightMini(Surface& s, int x, int y, int w, int h, const uint16_t* sprite, int slot, int alpha, uint16_t ground,
               const Box& clip);
}  // namespace render::gel
