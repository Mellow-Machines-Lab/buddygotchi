// A show Boop acts out (the Mac's ShowScene; the engine's
// documentation/design/screen-guide.md, "The show"): a short loop of Boop
// and a few props, from a script the Mac sends as a blob. The board knows no
// scene by name. It plays any script, so a new one needs no new firmware.
//
// The script, little endian: 'S', '1', the play's length and the rest after
// it (u16 ms each), how many items (u8), then each item, drawn in order,
// those before Boop behind it:
//   kind u8, ink u16 (RGB565, kSceneLane the agent's lane's), a u8, b u8,
//   bytes u8 and that many of data, tracks u8, then each track:
//     what u8, keys u8, then each key: when u16 (10 ms), value i16, ease u8
// An item's place is its x and y tracks; its points are round it.
//   Boop: data its faces' names, each ended by a 0; y is its foot.
//   Box: data off x, off y; a its corners' radius, b its line (0 filled),
//        kFoot set when y is its foot, not its middle. Its w and h tracks.
//   Path: data its points; a its line (0 filled), b 1 closed.
//   Disk: data off x, off y, radius; b its line (0 filled).
//   Words: data off x, off y, then the text; a 1 for the sign's font, else
//          the large; b 0 from its middle, 1 its start, 2 its end.
//   Rope: data where it's tied, and its sag; a its line. Its loose end is
//         its place.
// Lengths are sixteenths of a pixel of the AMOLED's 502 by 410; scale,
// alpha, squash (more than 0 flatter), lean and gaze thousandths; turn
// tenths of a degree.
#pragma once
#include <cstddef>
#include <cstdint>

#include "render/gel/finish.h"

namespace render {
struct CardShow;  // render/face.h
}
namespace render::gel {

constexpr uint16_t kSceneLane = 0xF81F;
constexpr int kFoot = 0x80;
enum class SceneItem : uint8_t { kBoop, kBox, kPath, kDisk, kWords, kRope, kCount };
enum class SceneTrack : uint8_t {
  kX,
  kY,
  kScale,
  kTurn,
  kAlpha,
  kW,
  kH,
  kSquash,
  kLean,
  kFace,
  kGazeX,
  kGazeY,
  kCount
};

// What a scene has Boop do now: its move (as a finish's), where it looks,
// and its face by name, null for its own.
struct ScenePose {
  bool on = false;
  FinishPose move;
  int gazeX = 0, gazeY = 0;
  const char* face = nullptr;
};
// `ms` into the scene: from wherever Boop stands into its first pose, and
// from its last pose into its first as it plays again.
ScenePose scenePose(const Surface& s, const uint8_t* script, size_t bytes, uint32_t ms);
// `from` on its way to `to`, `part` of 4096.
ScenePose mixPose(const ScenePose& from, const ScenePose& to, int part);
constexpr uint32_t kSceneEaseMs = 300;
// How far on that way it is `ms` into it, of 4096, eased.
int scenePart(uint32_t ms);
// Its props behind Boop, or before it, with whose it is and its headline.
void paintScene(Surface& s, const CardShow& show, uint16_t lane, bool behind);

}  // namespace render::gel
