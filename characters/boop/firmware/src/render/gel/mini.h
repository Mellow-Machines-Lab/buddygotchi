// Small Boops: the other agents' Boops in the row, each the real gel body
// and face drawn small by the body's own painter. Each pose's loop is short,
// so its pictures are kept once drawn, and a sprite steps through them a few
// times a second.
#pragma once
#include "render/surface.h"
#include <cstdint>
namespace render::gel {
// What a small Boop does: types, bobbing and looking down at its keys, a
// blink now and then, and every so often a fidget (looks round, hops, yawns
// or wiggles) that says nothing of the work; asks, taller, its eyes wide, bouncing a little; is
// done, content, its eyes shut in a smile; failed, drooping and sad;
// rests, asleep, breathing slowly and now and then turning over; or waits,
// put off, awake and still but for a look round.
enum class MiniPose : uint8_t { kWorking, kAsking, kDone, kFailed, kIdle, kWaiting };
// Sprites kept at once.
constexpr int kMinis = 8;
// The sprite's box on a panel of this size, px: 58 × 44 on the AMOLED's
// 502 × 410, and in that proportion to the height on any other.
void miniSize(const Surface& panel, int& w, int& h);
// Once a frame, before the body is drawn: the poses slots 0 … count - 1 show.
// While they're `seen` each slot shows the step its pose is at (each pose
// steps a few times a second at most); unseen (the row covered by words or
// a sign), they hold still, but for a pose that changed. A step not drawn
// yet shows the nearest before it that is, and one picture at most is drawn
// a frame: first for a slot with none of its pose's, then a step a slot is
// at, then one to come. With no room to keep them, a slot draws its own
// again, one a frame. `now` is the device's clock, ms. How many slots' pixels
// changed.
int tendMinis(const Surface& panel, const MiniPose* poses, int count, uint32_t now, bool seen = true);
// Sprite `slot`, its top left at (x, y), at `alpha` (0 … 255) of its
// brightness, onto a part of the surface that's all `ground`: each row from
// its first pixel that isn't black to its last, which it records
// (Surface::touch). It's in the buddy's colour, as the big Boop is; under it,
// inside `clip`, the light of agent colour `lane` (render/stream.h's slots,
// render/gel/light.h; none for -1), which reaches a little past its box.
void paintMini(Surface& s, int slot, int x, int y, int alpha = 255, int lane = -1, uint16_t ground = 0,
               const Box& clip = {0, 0, 1 << 30, 1 << 30});
// Changes exactly when sprite `slot`'s pixels or pose change: for the lane's
// key. 0 for a slot never drawn.
uint32_t miniVersion(int slot);
// For tests: the surface the sprites are drawn on before they're cut out,
// and the box they're cut from; null before any is drawn. And how many
// pictures have been drawn since the board started.
const Surface* miniScratch(Box& cut);
uint32_t miniPicturesDrawn();
}  // namespace render::gel
