// The canvas pixel under a finger on the panel. Pure C++.
#pragma once
#include <cstdint>

#include "render/canvas.h"
#include "render/maths.h"

namespace app {

// The panel is `panelWidth` × `panelHeight` pixels, portrait, and shows the
// whole surface turned a quarter (render::packBand), its top on the panel's
// left edge or its right. (rx, ry) is a pixel of it, and (x, y) the pixel
// there of the 320 × 240 canvas the face is drawn over.
inline void canvasPixelAt(int rx, int ry, int panelWidth, int panelHeight, bool topOnLeft, int& x, int& y) {
  // In 1/65536 of a canvas pixel for each panel pixel.
  const int64_t across = int64_t(65536) * render::kWidth / panelHeight,
                down = int64_t(65536) * render::kHeight / panelWidth;
  const int fromLeft = topOnLeft ? panelHeight - 1 - ry : ry, fromTop = topOnLeft ? rx : panelWidth - 1 - rx;
  x = render::clamp(int((fromLeft * across + 32768) >> 16), 0, render::kWidth - 1);
  y = render::clamp(int((fromTop * down + 32768) >> 16), 0, render::kHeight - 1);
}

}  // namespace app
