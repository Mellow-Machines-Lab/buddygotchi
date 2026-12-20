// Small Boops: the other agents' Boops in the row, each the real gel body
// and face drawn small by the body's own painter, kept as a sprite and drawn
// again only a few times a second.
#pragma once
#include "render/surface.h"
#include <cstdint>
namespace render::gel {
// What a small Boop does: types, bobbing and looking down at its keys, a
// blink now and then; asks, taller, its eyes wide, bouncing a little; is
// done, content, its eyes shut in a smile; failed, drooping and sad; or
// rests, asleep, breathing slowly.
enum class MiniPose : uint8_t { kWorking, kAsking, kDone, kFailed, kIdle };
// Sprites kept at once.
constexpr int kMinis = 8;
// The sprite's box on a panel of this size, px: 58 × 44 on the AMOLED's
// 502 × 410, and in that proportion to the height on any other.
void miniSize(const Surface& panel, int& w, int& h);
// Once a frame, before the body is drawn: the poses slots 0 … count - 1 show,
// and the sprites drawn again: those never drawn or whose pose changed, up
// to three at once, so a row comes in whole; else, while they're `seen`,
// at most one whose pose has moved on a step, the first due from where the
// last frame's left off (each pose steps a few times a second at most).
// Unseen (the row covered by words or a sign), they hold still. `now` is
// the device's clock, ms. How many it drew.
int tendMinis(const Surface& panel, const MiniPose* poses, int count, uint32_t now, bool seen = true);
// Sprite `slot`, its top left at (x, y), at `alpha` (0 … 255) of its
// brightness, onto a black part of the surface: each row from its first
// pixel that isn't black to its last, which it records (Surface::touch).
void paintMini(Surface& s, int slot, int x, int y, int alpha = 255);
// Changes exactly when sprite `slot`'s pixels or pose change: for the lane's
// key. 0 for a slot never drawn.
uint32_t miniVersion(int slot);
// For tests: the surface the sprites are drawn on before they're cut out,
// and the box they're cut from; null before any is drawn.
const Surface* miniScratch(Box& cut);
}  // namespace render::gel
