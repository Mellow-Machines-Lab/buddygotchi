#include "render/font.h"

#include <algorithm>
#include <cstring>

#include "fonts.h"
#include "render/palette.h"

namespace render {

const Font& kSmall = kFontSmall;
const Font& kLarge = kFontLarge;
const Font& kSign = kFontSign;

namespace {

// U+00C0 to U+00FF (UTF-8 C3 80 to C3 BF), each as its nearest plain
// letter, so "café" shows as "cafe" rather than "caf?".
constexpr char kLatin1[] = "AAAAAAACEEEEIIIIDNOOOOOxOUUUUYPsaaaaaaaceeeeiiiidnooooo/ouuuuypy";
static_assert(sizeof(kLatin1) == 64 + 1, "one letter per code point");

constexpr int kDot = 95;  // "·", the first extra after '~'

// Fixed-stride, read-only 16 x 16 bitmaps in flash. See internal/tools/fontgen/cjk.py.
// Each range follows the preceding one in cjk16.bin.
constexpr int kB = 0x1200 - 0x1100, kC = kB + 0xA000 - 0x2E80, kD = kC + 0xD7A4 - 0xAC00, kE = kD + 0xFB00 - 0xF900;
const char kCJK[] =
#include "cjk16.inc"
    ;
static_assert(sizeof(kCJK) == (kE + 0xFFF0 - 0xFF01) * 32 + 1);

int cell(int c) {
  if (c >= 0x1100 && c <= 0x11FF) return c - 0x1100;
  if (c >= 0x2E80 && c <= 0x9FFF) return kB + c - 0x2E80;
  if (c >= 0xAC00 && c <= 0xD7A3) return kC + c - 0xAC00;
  if (c >= 0xF900 && c <= 0xFAFF) return kD + c - 0xF900;
  if (c >= 0xFF01 && c <= 0xFFEF) return kE + c - 0xFF01;
  return -1;
}

}  // namespace

int bytesOf(const char* text, int cols) {
  const char* p = text;
  while (cols > 0 && *p) {
    const char* next = p;
    const int width = columns(nextGlyph(next));
    if (width > cols) break;
    cols -= width;
    p = next;
  }
  return int(p - text);
}

int nextGlyph(const char*& p) {
  const unsigned char c = *p;
  if (!c) return -1;
  ++p;
  if (c >= 0x20 && c <= 0x7E) return c - 0x20;
  constexpr int unknown = '?' - 0x20;
  // Consume only continuation bytes. An incomplete sequence must never swallow the next letter.
  const int n = c < 0xC2 || c > 0xF4 ? 0 : c < 0xE0 ? 1 : c < 0xF0 ? 2 : 3;
  int code = c & (0x3F >> n);
  for (int i = 0; i < n; ++i) {
    const unsigned char part = *p;
    if ((part & 0xC0) != 0x80) return unknown;
    ++p;
    code = (code << 6) | (part & 0x3F);
  }
  if (n == 1) {
    if (code == 0xB7) return kDot;
    if (code >= 0xC0 && code <= 0xFF) return kLatin1[code - 0xC0] - 0x20;
  } else if (n == 2) {
    if (code == 0x2026) return kEllipsis;
    if (cell(code) >= 0) return code;
  }
  return unknown;
}

const uint8_t* glyphRow(const Font& f, int g, int row, GlyphRow& scratch) {
  if (g >= 0 && g < f.count) return f.data + f.starts[g] + row * ((cellOf(f, g) + 1) / 2);
  const int index = cell(g);
  const int width = columns(g) * f.col;
  std::fill_n(scratch, sizeof scratch, 0);
  if (index < 0 || width > int(sizeof scratch) * 2) return scratch;
  // The small fonts are at 1:1 and the sign at 2:1. Never shrink a stroke out of the bitmap.
  const int side = f.col <= 10 ? 16 : f.col == 13 ? 24 : 32;
  const int y = row - (int(f.h) - side) / 2;
  if (y < 0 || y >= side) return scratch;
  const auto* data = reinterpret_cast<const uint8_t*>(kCJK) + index * 32;
  const auto line = [data](int r) { return r < 0 || r > 15 ? 0 : data[2 * r] << 8 | data[2 * r + 1]; };
  const int size = side * columns(g) / 2, left = (width - size) / 2;
  if (side == 16) {
    const int bits = line(y);
    for (int x = 0; x < size; ++x)
      if (bits & (0x8000 >> x)) scratch[(x + left) / 2] |= (x + left) % 2 ? 0x0F : 0xF0;
    return scratch;
  }
  // Larger, the bitmap's steps are smoothed: each pixel mixes the four bits
  // round it, in 256ths, and the mix is steepened so a stroke stays firm.
  const auto at = [side](int v) { return (2 * v + 1) * 2048 / side - 128 + 256; };  // 256 up, never below 0
  const int v = at(y), fy = v & 255, top = line((v >> 8) - 1), bottom = line(v >> 8);
  if (!(top | bottom)) return scratch;
  for (int x = 0; x < size; ++x) {
    const int u = at(x), fx = u & 255, bit = (u >> 8) - 1;
    const auto on = [bit](int bits, int k) { return bit + k >= 0 && bit + k < 16 ? bits >> (15 - bit - k) & 1 : 0; };
    const int mix = (256 - fy) * ((256 - fx) * on(top, 0) + fx * on(top, 1)) +
                    fy * ((256 - fx) * on(bottom, 0) + fx * on(bottom, 1));  // 0 to 65536
    const int level = std::clamp((mix - 16384) * 15 / 32768, 0, 15), col = x + left;
    scratch[col / 2] |= col % 2 ? level : level << 4;
  }
  return scratch;
}

namespace {

// The palette index of each of a font's 16 coverages in an ink, worked out
// once for a string: 0 for none, since no ink's ramp starts at black.
struct Inked {
  uint8_t at[16];
  explicit Inked(int ink) {
    for (int v = 0; v < 16; ++v) {
      const int level = (v * kLevels + 7) / 15;
      at[v] = level > 0 ? textAt(ink, level) : 0;
    }
  }
};
static_assert(textAt(kInkEye, 1) != kBlack && textAt(kInkOnAmber, 1) != kBlack, "an ink's first step isn't black");

void drawGlyph(Canvas& c, const Font& f, int x, int y, int g, const Inked& ink) {
  GlyphRow scratch;
  x -= padOf(f, g);
  const int row0 = std::max(0, -y), row1 = std::min<int>(f.h, kHeight - y);
  const int col0 = std::max(0, -x), col1 = std::min<int>(cellOf(f, g), kWidth - x);
  for (int row = row0; row < row1; ++row) {
    const uint8_t* bits = glyphRow(f, g, row, scratch);
    uint8_t* line = c.pixels() + (y + row) * kWidth;
    for (int col = col0; col < col1; ++col) {
      const uint8_t color = ink.at[(col & 1) ? (bits[col / 2] & 15) : (bits[col / 2] >> 4)];
      if (color) line[x + col] = color;
    }
  }
}

}  // namespace

int drawString(Canvas& c, const Font& f, int x, int y, const char* text, int ink) {
  const Inked inked(ink);
  for (int g; (g = nextGlyph(text)) >= 0;) {
    drawGlyph(c, f, x, y, g, inked);
    x += advanceOf(f, g);
  }
  return x;
}

int stringWidth(const Font& f, const char* text) {
  int w = 0;
  for (int g; (g = nextGlyph(text)) >= 0;) w += advanceOf(f, g);
  return w;
}

int columnsIn(const Font& f, const char* text, int room) {
  int n = 0;
  for (int g; (g = nextGlyph(text)) >= 0 && (room -= advanceOf(f, g)) >= 0;) n += columns(g);
  return n;
}

int glyphCount(const char* text) {
  int n = 0;
  for (int g; (g = nextGlyph(text)) >= 0;) n += columns(g);
  return n;
}

int cutAt(const char* text, int most) {
  int word = 0, solid = 0, prev = 0;
  const char* p = text;
  for (int i = 0; i <= most;) {
    const int g = nextGlyph(p);
    if (g == kDot)
      word = 0;
    else if (g <= 0 && prev > 0 && prev != kDot)
      word = i;
    if (g < 0 || i + columns(g) > most) break;
    i += columns(g);
    if (g > 0 && g != kDot) solid = i;
    prev = g;
  }
  return word > 0 && 2 * word >= most ? word : solid;
}

namespace {
// wrapText in either measure: `f`'s px, or columns with none.
int wrap(const Font* f, const char* text, int room, int maxLines, char* out, int lineBytes) {
  const auto wide = [f](int g) { return f ? advanceOf(*f, g) : columns(g); };
  const int space = wide(0), dots = 2 * wide('.' - ' ');
  if (room < 3 * space || maxLines < 1 || lineBytes < 4) return 0;
  int n = 0, g = 0, b = 0;  // lines started, and the width and bytes of the last
  char* line = out;
  bool cut = false;
  auto next = [&]() {  // starts another line; false when there's no room for one
    if (n == maxLines) return false;
    line = out + n * lineBytes, line[0] = 0, g = b = 0, ++n;
    return true;
  };
  const char* p = text;
  while (*p == ' ') ++p;
  bool spaced = false;  // a space comes before the next piece
  while (*p && !cut) {
    // The next piece: a word, or a word's part up to and with its hyphen,
    // after which a line may break.
    const char* end = p;
    while (*end && *end != ' ' && *end != '-') ++end;
    while (*end == '-') ++end;
    int wg = 0;
    for (const char* q = p; q < end;) wg += wide(nextGlyph(q));
    if (n == 0 || g + spaced * space + wg > room || (spaced && b + 1 >= lineBytes)) {
      if (!next()) cut = true;
    } else if (spaced) {
      line[b++] = ' ', line[b] = 0, g += space;
    }
    // The piece, a glyph at a time, onto more lines when it's longer than one.
    while (!cut && p < end) {
      const char* q = p;
      const int width = wide(nextGlyph(q));
      if (g + width > room && !next()) {
        cut = true;
        break;
      }
      int nb = int(q - p);
      if (b + nb >= lineBytes) {
        cut = true;
        break;
      }
      for (int i = 0; i < nb; ++i) line[b++] = p[i];
      line[b] = 0, g += width, p = q;
    }
    spaced = *p == ' ';
    while (*p == ' ') ++p;
  }
  if (cut && n > 0) {  // the last line ends "..", within its columns and bytes, where cutAt cuts it
    int most = f ? columnsIn(*f, line, room - dots) : room - dots;
    int keep = g <= room - dots ? glyphCount(line) : cutAt(line, most);
    while (keep > 0 && bytesOf(line, keep) + 3 > lineBytes) keep = cutAt(line, --most);
    const int at = bytesOf(line, keep);
    line[at] = '.', line[at + 1] = '.', line[at + 2] = 0;
  }
  return n;
}
}  // namespace

int wrapText(const char* text, int cols, int maxLines, char* out, int lineBytes) {
  return wrap(nullptr, text, cols, maxLines, out, lineBytes);
}

int wrapText(const Font& f, const char* text, int room, int maxLines, char* out, int lineBytes) {
  return wrap(&f, text, room, maxLines, out, lineBytes);
}

int foldText(const char* text, int maxGlyphs, char* out, size_t n) {
  if (!n) return 0;
  out[0] = 0;
  if (!text || maxGlyphs < 3) return 0;
  // A glyph, with a line break or tab as a space (glyph 0).
  auto glyphOf = [](const char*& p) {
    if (*p == '\n' || *p == '\r' || *p == '\t') return ++p, 0;
    return nextGlyph(p);
  };
  // The glyphs after the spaces it starts with, up to the last that isn't one.
  const char* p = text;
  int total = 0, last = 0;
  for (int g; (g = glyphOf(p)) >= 0;) {
    if (g == 0 && total == 0) continue;
    total += columns(g);
    if (g) last = total;
  }
  // Folded: all of them when they fit, else a cut's room and the glyph
  // after it, which says whether a word ends there (cutAt).
  bool cut = last > maxGlyphs;
  size_t b = 0;
  int written = 0;
  p = text;
  while (written < (cut ? maxGlyphs - 1 : last)) {
    const char* begin = p;
    const int g = glyphOf(p);
    if (g < 0) break;
    if (g == 0 && written == 0) continue;
    // Keep the original UTF-8 of the dot, ellipsis and CJK. Latin is folded.
    const size_t len = g >= kDot ? size_t(p - begin) : 1;
    // Out of bytes before columns (CJK takes 3 a glyph): cut, with "..".
    if (b + len >= n) {
      cut = true;
      break;
    }
    if (len > 1)
      std::copy_n(begin, len, out + b);
    else
      out[b] = char(g + 0x20);
    b += len;
    written += columns(g);
  }
  out[b] = 0;
  if (!cut || n < 3) return written;
  int most = std::min(maxGlyphs - 2, written), keep = cutAt(out, most);
  while (keep > 0 && size_t(bytesOf(out, keep)) + 3 > n) keep = cutAt(out, --most);
  b = size_t(bytesOf(out, keep));
  out[b] = '.', out[b + 1] = '.', out[b + 2] = 0;
  return keep + 2;
}

int foldTitle(const char* text, int maxGlyphs, char* out, size_t n) {
  const int columns = foldText(text, maxGlyphs, out, n);
  if (n && out[0] >= 'a' && out[0] <= 'z' && !(out[1] >= 'A' && out[1] <= 'Z')) out[0] = char(out[0] - 'a' + 'A');
  return columns;
}

int foldName(const char* text, int maxGlyphs, char* out, size_t n) {
  const int columns = foldTitle(text, maxGlyphs, out, n);
  if (n && out[0] && !std::strchr(out, ' '))
    for (char* p = out + 1; *p; ++p)
      if ((*p == '-' || *p == '_') && p[1]) *p = ' ';
  return columns;
}

}  // namespace render
