#pragma once

#include <algorithm>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#ifdef ARDUINO_ARCH_ESP32
#include <esp_heap_caps.h>
#endif

#include "render/gel/raster.h"

namespace render::gel {

// Rows a face draws again every frame, kept as drawn under a key (its
// band's), so the next frame with the same key lays them on again instead:
// the same pixels and the same written spans, without the shapes' and the
// glyphs' work. Either a band alone in its rows, drawn on black, or a box
// on a background of one ink (the middle of the top line's capsule, or of the
// sign's board), which goes wherever it is now. Only the
// runs of pixels that aren't the background are kept and copied, since the
// surface is slow to read and write. With no room for them, each is drawn.
struct KeptRows {
  static constexpr int kRows = 72, kPixels = Raster::kMaxWidth * kRows, kRuns = kPixels / 2 + kRows;
  struct Run {
    uint16_t x, n;
  };
  uint32_t key = 0;
  int width = 0, from = 0, to = 0, x0 = 0, x1 = 0;
  uint16_t back = 0;
  uint16_t* px = nullptr;  // kPixels, then kRuns runs, made the first time
  Run* runs = nullptr;
  uint16_t first[kRows] = {}, last[kRows] = {};  // each row's written span
  uint16_t runsTo[kRows] = {};                   // each row's runs end here
  bool made = false;
  // How many times one was laid on again, for the tests.
  inline static uint32_t pastes = 0;
  // Lays them on `s` and records their spans, when they're what `key` names
  // there, in rows [from, to) and columns [x0, x1); whether it did. On
  // `back`, a box of that size, whose rows from `limit` down aren't drawn.
  bool paste(Surface& s, uint32_t key, int from, int to, int x0, int x1, uint16_t back, int limit = 1 << 14) {
    if (!px || key != this->key || s.width != width || to - from != this->to - this->from ||
        x1 - x0 != this->x1 - this->x0 || back != this->back || (!back && (from != this->from || x0 != this->x0)))
      return false;
    ++pastes;
    const int dx = x0 - this->x0;
    const uint16_t* in = px;
    for (int y = from, run = 0; y < std::min(to, limit); ++y) {
      const int i = y - from;
      uint16_t* row = s.pixels + y * s.width;
      if (back) std::fill(row + first[i] + dx, row + last[i] + dx, back);
      for (; run < runsTo[i]; ++run)
        std::memcpy(row + runs[run].x + dx, in, size_t(runs[run].n) * 2), in += runs[run].n;
      if (last[i] > first[i]) s.touch(first[i] + dx, y, last[i] + dx, y + 1);
    }
    return true;
  }
  // Keeps rows [from, to) of `s` as just drawn under `key`: with no `back`,
  // alone in them on black, as far as they were written; else columns
  // [x0, x1), all written, on `back`.
  void keep(const Surface& s, uint32_t key, int from, int to, int x0, int x1, uint16_t back) {
    this->key = 0;
    if (to - from > kRows || s.width > Raster::kMaxWidth || to > Surface::kTrackedRows || from < 0 || x0 < 0 ||
        x1 > s.width)
      return;
    if (!made) {
      made = true;
      const size_t bytes = size_t(kPixels) * 2 + size_t(kRuns) * sizeof(Run);
#ifdef ARDUINO_ARCH_ESP32
      px = static_cast<uint16_t*>(heap_caps_malloc(bytes, MALLOC_CAP_SPIRAM | MALLOC_CAP_8BIT));
#else
      px = static_cast<uint16_t*>(std::malloc(bytes));
#endif
      runs = px ? reinterpret_cast<Run*>(px + kPixels) : nullptr;
    }
    if (!px) return;
    uint16_t* out = px;
    int run = 0;
    for (int y = from; y < to; ++y) {
      const int i = y - from;
      const auto& written = s.written[y];
      first[i] = back ? x0 : written.first, last[i] = back ? x1 : written.last;
      const uint16_t* row = s.pixels + y * s.width;
      for (int x = first[i]; x < last[i];) {
        if (row[x] == back) {
          ++x;
          continue;
        }
        const int start = x;
        while (x < last[i] && row[x] != back) *out++ = row[x++];
        runs[run++] = {uint16_t(start), uint16_t(x - start)};
      }
      runsTo[i] = uint16_t(run);
    }
    this->key = key, width = s.width, this->from = from, this->to = to, this->x0 = x0, this->x1 = x1;
    this->back = back;
  }
};

}  // namespace render::gel
