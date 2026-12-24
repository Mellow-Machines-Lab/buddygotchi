#include "render/gel/drawer.h"
#include "render/gel/hands.h"

#include <algorithm>
#include <cstdio>

#include "render/font.h"
#include "render/gel/lane.h"
#include "render/gel/painter.h"
#include "render/gel/raster.h"
#include "render/gel/row.h"
#include "render/palette.h"
#include "render/stream.h"

namespace render::gel {

namespace {

// The sheet black, as the lane is; cells a touch lighter, a needs-you one
// dark amber, the picked one lit as the list shuts.
constexpr uint16_t kSheet = rgb565(0, 0, 0), kCell = rgb565(12, 18, 24), kCellAsks = rgb565(42, 35, 8),
                   kCellPicked = rgb565(44, 57, 70), kCloseBack = rgb565(20, 28, 36), kCloseInk = rgb565(198, 212, 226),
                   kEyes = rgb565(8, 36, 72), kCheeks = rgb565(255, 140, 200);
constexpr int kCellRadius = 20, kCornerGap = 4, kMargin = 12;
// How far the sheet's corners round as it opens, at its whole.
constexpr int kSheetRadius = 20;
// A thumb kThumbW × kThumbH beside the cells says how far down the list is.
constexpr int kThumbW = 3, kThumbH = 40;
constexpr int kFadeRows = DrawerLayout::kFadeRows;
// In a cell: the small Boop's body this far in from the cell's round end,
// the words a gap after it, and the room after them.
constexpr int kMiniInset = 10, kMiniGap = 8, kWordsEnd = 12;

// What a cell says under the name, and in what ink: what it asks, in
// amber; done, green; failed, clay; a request put off; what it does now;
// else resting, dim.
const char* doingOf(const Drawer::Row& row, uint16_t& ink) {
  if (const char* asks = askWords(row.kind)) return ink = rgb565(kAmberRgb), asks;
  if (row.kind == 'd') return ink = rgb565(kSageRgb), "done";
  if (row.kind == 'f') return ink = rgb565(kClayRgb), "failed";
  if (row.kind == 'a') return ink = rgb565(kNarrationRgb), "replied";
  if (row.kind == 'l') return ink = rgb565(kNarrationRgb), kStillWaiting;
  if (row.status() == Drawer::Status::kWorking)
    return ink = rgb565(kNarrationRgb), row.doing[0] ? row.doing : "working";
  return ink = rgb565(kGreyRgb), "resting";
}

// One cell, sprite `slot`: its small Boop, the thread's name and under it
// what it does now; the front one's marked as in the row, a short bar
// under its small Boop in `mark`, its lane's colour (0 for none).
void cell(Raster& r, const DrawerLayout& l, const Drawer::Row& row, int x, int y, bool picked, int slot,
          uint16_t mark) {
  const int cw = l.cellW(), ch = l.cellH();
  const bool asks = pipAsks(row.kind);
  r.round(x, y, cw, ch, kCellRadius, picked ? kCellPicked : asks ? kCellAsks : kCell);
  int mw, mh;
  miniSize(r.s, mw, mh);
  if (slot >= 0) {
    // Inside the list's rows only, as the rest of the cell.
    const Box list = r.bounds;
    if (y + (ch - mh) / 2 >= list.y0 && y + (ch + mh) / 2 <= list.y1)
      paintMini(r.s, slot, x + kMiniInset - kMiniSide, y + (ch - mh) / 2, miniAlpha(row.kind), row.slot,
                picked ? kCellPicked
                : asks ? kCellAsks
                       : kCell,
                list);
  }
  if (mark) r.round(x + kMiniInset + mw / 2 - kMiniSide - 12, y + ch - 9, 24, 4, 2, mark);
  const Font& f = nameFont();
  const int tx = x + kMiniInset + mw - 2 * kMiniSide + kMiniGap, room = x + cw - kWordsEnd - tx, mid = y + ch / 2;
  const bool idle = row.status() == Drawer::Status::kIdle && !asks;
  const char* title = row.title[0] ? row.title : "Untitled";
  text(r, f, tx, mid - f.h + l.u(1), title, idle ? rgb565(kNarrationRgb) : rgb565(kEyeRgb), fitName(title, room / f.w));
  uint16_t ink;
  char fitted[Stream::kDoingBytes];
  const char* doing = fitTerm(doingOf(row, ink), f, room, fitted);
  text(r, f, tx, mid + l.u(1), doing, ink, room);
}

}  // namespace

DrawerLayout::DrawerLayout(int width, int height, int cornerRadius) : w(width), h(height), corner(cornerRadius) {}

int DrawerLayout::restTop() const { return lineRow(h); }

int DrawerLayout::margin() const {
  // Clear of the panel's corners down to where the cells start to fade
  // out: the last row's foot, under that, fades into the sheet.
  const int foot = h - kFadeRows - u(12);
  return std::max(kMargin, Surface::insetOf(w, h, corner, foot - 1, foot, kCellRadius) + kCornerGap);
}

void DrawerLayout::shown(const Drawer& d, int& first, int& last) const {
  const int scrolled = px(d.scroll),
            hidden = scrolled - cellH();  // under the header, past the first row's end
  const int firstRow = hidden < 0 ? 0 : hidden / pitch() + 1;
  const int lastRow = (h - 1 - listTop(d.open) + scrolled) / pitch();
  first = firstRow * 2;
  last = std::min(d.total() - 1, lastRow * 2 + 1);
}

int DrawerLayout::rowAt(const Drawer& d, int canvasX, int canvasY) const {
  const int x = nativeX(canvasX), y = nativeY(canvasY);
  if (y < listTop(1000)) return -1;
  // The gap between two cells is the nearer one's: every pixel of the
  // list hits a cell, each a pitch tall and half the panel wide.
  const int top = listTop(1000) - px(d.scroll), gap = pitch() - cellH();
  if (y < top - gap / 2) return -1;
  const int i = (y - top + gap / 2) / pitch() * 2 + (x < w / 2 ? 0 : 1);
  return i < d.total() ? i : -1;
}

bool DrawerLayout::closeAt(int canvasX, int canvasY) const {
  const int x = nativeX(canvasX), y = nativeY(canvasY);
  return std::abs(x - closeX()) <= 36 && std::abs(y - headerMiddle(1000)) <= 32;
}

int drawerPoses(const Surface& s, const Drawer& d, MiniPose* poses) {
  const DrawerLayout l(s.width, s.height, s.corner);
  int first, last, n = 0;
  l.shown(d, first, last);
  for (int i = first; i <= last && n < kMinis; ++i) {
    const Drawer::Row* row = d.at(i);
    poses[n++] = miniPose(row ? row->kind : 'i');
  }
  return n;
}

DrawerPose drawerPose(const Surface& s, const Drawer& d) {
  const DrawerLayout l(s.width, s.height, s.corner);
  const int restTop = restBodyTop(s.height), restBottom = restBodyBottom(s.height), tall = restBottom - restTop;
  DrawerPose p;
  // Pushed up by the sheet's edge until it meets the glass, then flattened.
  p.bottom = std::min(restBottom, l.top(d.open) + l.u(6));
  p.top = std::max(l.u(6), p.bottom - tall);
  const int k = (p.bottom - p.top) * 4096 / tall;  // how tall it still is, Q12
  p.widen = 4096 + (4096 - k) * 300 / 4096;
  p.squint = k < 4096 * 62 / 100;
  return p;
}

void paintSquint(Surface& s, const rig::Anchors& body, const DrawerPose& pose, int sheetTop) {
  Raster r{s};
  r.limit = s.height;
  const int cx = body.crown.x / 16, ey = (pose.top + std::min(pose.bottom, sheetTop)) / 2 + 2;
  // Squeezed shut, > <, and a wobbly mouth between them.
  for (int side : {-1, 1}) {
    const int x = cx + side * 30;
    const Point eye[3] = {
        {(x + side * 6) * 16, (ey - 6) * 16}, {(x - side * 4) * 16, ey * 16}, {(x + side * 6) * 16, (ey + 6) * 16}};
    r.stroke16(eye, 3, 4 * 16, kEyes);
    r.alpha = 80;
    r.round(x + side * 15 - 7, ey + 6, 14, 7, 3, kCheeks);
    r.alpha = 255;
  }
  const Point mouth[5] = {{(cx - 6) * 16, (ey + 7) * 16},
                          {(cx - 3) * 16, (ey + 10) * 16},
                          {cx * 16, (ey + 7) * 16},
                          {(cx + 3) * 16, (ey + 10) * 16},
                          {(cx + 6) * 16, (ey + 7) * 16}};
  r.stroke16(mouth, 5, 40, kEyes);
}

void paintDrawer(Surface& s, const Drawer& d, const Strip& strip, const rig::Anchors& body) {
  const DrawerLayout l(s.width, s.height, s.corner);
  Raster r{s};
  r.limit = s.height;
  const int top = l.top(d.open), open = std::clamp(d.open, 0, 1000);
  // The sheet, black, its corners rounding as it comes.
  r.alpha = std::min(255, open * 255 / 200);
  const int radius = l.u(kSheetRadius) * open / 1000;
  r.round(0, top, s.width, s.height - top + radius + 1, radius, kSheet);
  r.alpha = std::min(255, open * 255 / 600);
  // The header: "20 Boops", "3 need you" in amber when any do, and the
  // close button.
  // Until the Mac's rows come, the strip's count; the asks among the pips
  // or the rows, whichever knows more.
  const int cy = l.headerMiddle(d.open), x0 = l.margin();
  const int total = d.listed ? d.total() : std::max(strip.total, strip.pipCount);
  int x = x0, pips = 0, rows = 0;
  char words[32];
  if (total > 0) {
    std::snprintf(words, sizeof words, "%d %s", total, total == 1 ? "Boop" : "Boops");
    x = text(r, kLarge, x0, cy - kLarge.h / 2, words, rgb565(kEyeRgb));
  }
  for (int i = 0; i < std::min(strip.pipCount, int(Strip::kPips)); ++i) pips += pipAsks(strip.pipKind[i]);
  for (int i = 0; i < d.count; ++i) rows += pipAsks(d.rows[i].kind);
  const int asking = total > 0 ? std::max(pips, rows) : 0;
  if (asking) {
    std::snprintf(words, sizeof words, "%d need%s you", asking, asking == 1 ? "s" : "");
    const Font& f = nameFont();
    text(r, f, x + kLarge.w, cy - f.h / 2 + 2, words, rgb565(kAmberRgb), l.closeX() - DrawerLayout::kCloseRadius - x);
  }
  r.disk(l.closeX(), cy, DrawerLayout::kCloseRadius, kCloseBack);
  constexpr int kArm = 7;
  r.line({l.closeX() - kArm, cy - kArm}, {l.closeX() + kArm, cy + kArm}, 2, kCloseInk);
  r.line({l.closeX() - kArm, cy + kArm}, {l.closeX() + kArm, cy - kArm}, 2, kCloseInk);
  r.alpha = 255;
  // The cells, scrolled under the header; a session whose cell hasn't come
  // yet is an empty one till it does.
  int first, last;
  l.shown(d, first, last);
  r.bounds = {0, l.listTop(d.open), s.width, s.height};
  const int scrolled = l.px(d.scroll);
  const bool watched = strip.watch >= 0 && strip.watch < strip.pipCount && strip.pipId[strip.watch];
  const uint32_t front = watched ? strip.pipId[strip.watch] : 0;
  const uint16_t mark = watched ? laneInkOr(strip.pipSlot[strip.watch], rgb565(kGrabberRgb)) : 0;
  for (int i = first; i <= last; ++i) {
    const int y = l.cellTop(d.open, i) - scrolled, cx = l.cellX(i);
    if (const Drawer::Row* at = d.at(i))
      cell(r, l, *at, cx, y, i == d.picked, i - first < kMinis ? i - first : -1, at->id == front ? mark : 0);
    else
      r.round(cx, y, l.cellW(), l.cellH(), kCellRadius, kCell);
  }
  r.bounds = Raster::kEverywhere;
  // The cells fade into the sheet at the panel's foot, and with more than a
  // screenful, a thumb beside them says where the list is.
  for (int y = std::max(l.listTop(d.open), s.height - kFadeRows); y < s.height; ++y) {
    const int alpha = 255 * (s.height - y) / (kFadeRows + 1);
    uint16_t* line = s.pixels + y * s.width;
    for (int x = 0; x < s.width; ++x)
      if (line[x]) line[x] = mix565(0, line[x], alpha);
  }
  if (DrawerLayout::rows(d.total()) > l.fits() && open > 500) {
    const int most = l.scrollMax(d.total()), span = s.height - kFadeRows - l.listTop(d.open) - kThumbH;
    const int ty = l.listTop(d.open) + (most > 0 ? span * std::clamp(d.scroll, 0, most) / most : 0);
    r.round(s.width - (l.margin() + kThumbW) / 2, ty, kThumbW, kThumbH, 1, rgb565(kGrabberRgb));
  }
  // A hand, hung over the edge once it's open, dropping into place.
  if (d.paw > 0 && handsPlan().has(1, HandsAt::kDrawer)) {
    // Off to the side of its face, hanging down the sheet's edge.
    const int px = body.crown.x / 16 + l.u(104), py = top - 6 - (1000 - d.paw) * 14 / 1000;
    r.alpha = std::min(255, d.paw * 255 / 600);
    paintHand(r, hung(px, py + 10));
    r.alpha = 255;
  }
}

}  // namespace render::gel
