#include "render/gel/gaze.h"

namespace render::gel {

GazePoint Gaze::look(const GazeFacts& f, uint32_t) {
  if (f.eyes == EyesBy::kPointer) {
    if (f.pointerNear) {
      // Right at it, to the Mac's side: where the pointer points from.
      const int side = f.pointerX > 0 ? 1 : f.pointerX < 0 ? -1 : f.mac;
      if (side) return {true, kMidX + side * kNearReach, kEyesY};
      if (f.up) return {true, kMidX, kScreenUpY};
    }
    return {true, kMidX + f.pointerX * kPointerX, kEyesY + f.pointerY * kPointerY};
  }
  // Speaking: to the Mac's side, where the sound comes from.
  if (f.eyes == EyesBy::kSpeaking) return {true, kMidX + f.mac * kMacReach, kEyesY};
  // Chat: to the Mac, on its side, else up at the screen.
  if (f.eyes == EyesBy::kChat) return f.mac ? GazePoint{true, kMidX + f.mac * kMacReach, kEyesY} : GazePoint{true, kMidX, kScreenUpY};
  if (f.eyes != EyesBy::kOwn) return {};
  if (f.needsYou) {
    if (f.lookMs < kNoticeMs) return {true, kMidX, kYouY};
    if (f.mac) return {true, kMidX + f.mac * kMacReach, kEyesY};
    if (f.up) return {true, kMidX, kScreenUpY};
    return {};
  }
  if (f.along) return {true, kMidX, kKeysY};
  if (f.thinking && f.thinkMs < kThinkMs) return {true, kMidX, kYouY};
  return {};
}

}  // namespace render::gel
