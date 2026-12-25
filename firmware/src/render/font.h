// Geist Mono for Latin text and a GNU Unifont bitmap subset for CJK (firmware/assets/CJK-OFL.txt).
// All layout uses Latin columns. A wide glyph occupies two columns.
#pragma once
#include <cstddef>
#include <cstdint>

#include "render/canvas.h"

namespace render {

// The glyph index of "…" (U+2026), the second extra after '~': the gel
// ends a cut in it, one cell where ".." takes two.
constexpr int kEllipsis = 96;

// A Latin glyph is as wide as its letter: its cell is its advance and `pad`
// px more on either side, for ink that hangs over. A wide glyph's cell is
// two columns of `col` px, a halfwidth one's is one.
struct Font {
  uint8_t h, baseline, count, col, pad;
  const uint8_t* advances;
  const uint16_t* starts;  // where each glyph's cell starts in `data`
  const uint8_t* data;     // 4-bit coverage, high nibble first, row by row
};

extern const Font& kSmall;  // 8 × 18 cells: on the gel, art only, never words to read
extern const Font& kLarge;  // 13 × 30 cells: on the gel, a second line, the narration
extern const Font& kSign;   // 17 × 38 cells, for a reaction's sign, the needs-you screen's thread and the gel's lane

// Draws `text` with its cell's top-left at (x, y). Returns the x after it.
int drawString(Canvas& c, const Font& f, int x, int y, const char* text, int ink);
int stringWidth(const Font& f, const char* text);
// Display columns, including the second column of a wide glyph.
int glyphCount(const char* text);
// A Geist index, a supported CJK scalar, or -1 at the end. Advances one UTF-8 character.
int nextGlyph(const char*& p);
inline int columns(int g) { return g > kEllipsis && !(g >= 0xFF61 && g <= 0xFF9F) ? 2 : 1; }
// How far a glyph moves the next, how far its cell starts before it, and
// how wide the cell is, px.
inline int advanceOf(const Font& f, int g) { return g < f.count ? f.advances[g] : columns(g) * f.col; }
inline int padOf(const Font& f, int g) { return g < f.count ? f.pad : 0; }
inline int cellOf(const Font& f, int g) { return advanceOf(f, g) + 2 * padOf(f, g); }
// The columns of the longest whole prefix at most `room` px wide.
int columnsIn(const Font& f, const char* text, int room);
// Bytes of the longest whole prefix that fits this many columns.
int bytesOf(const char* text, int cols);
// Packed 4-bit coverage for one scan line. A wide glyph can be 40 pixels.
using GlyphRow = uint8_t[20];
const uint8_t* glyphRow(const Font& f, int g, int row, GlyphRow& scratch);
// The one rule for text that doesn't fit, on every face: how many of its
// columns to keep before the cut mark. At the end of the last word that ends within them
// after the last "·" (a separator: "claude · a-long-project" is cut in
// the project's name), when that keeps at least half of them; else
// `most`, mid-word. Never ending on a space or a "·".
int cutAt(const char* text, int most);
// Splits `text` into at most `maxLines` lines of at most `cols` columns,
// breaking at spaces and after hyphens where it can and inside a word
// only when the word is longer than a line; the last line ends "..", cut
// as cutAt cuts it, when the text doesn't fit. Each line is written,
// NUL-terminated, into `out` (`lineBytes` per line). Returns how many
// lines.
int wrapText(const char* text, int cols, int maxLines, char* out, int lineBytes);
// The same with lines of at most `room` px in `f`.
int wrapText(const Font& f, const char* text, int room, int maxLines, char* out, int lineBytes);
// `text` as the fonts draw it, into `out` (`n` bytes): accented letters as
// their plain letter, "·" kept, anything else unknown "?", a line break or
// tab a space, and no spaces at either end. More than `maxGlyphs` columns,
// or more bytes than `n` holds, are cut as cutAt cuts them to
// maxGlyphs - 2, and "..", so it's at most maxGlyphs and never looks
// whole when it isn't. Returns its width in columns.
int foldText(const char* text, int maxGlyphs, char* out, size_t n);
// A piece of work's name, folded, as a person would write it: a folder's or
// a branch's dashes and underscores are spaces ("landing-page-copy" is
// "Landing page copy"), and its first letter is a capital. Capitals it has
// are kept, "iPhone fix" too.
int foldName(const char* text, int maxGlyphs, char* out, size_t n);
// A card's title, folded, its first letter a capital as a name's is.
int foldTitle(const char* text, int maxGlyphs, char* out, size_t n);

}  // namespace render
