// The agents' list on the gel (render/drawer.h's drawer): a sheet rides up
// from the bar, its header saying how many agents there are and how many
// need you, with a round close button, and under it two columns of cells,
// each an agent's small Boop, its name and what it does now. The body is
// pressed flat against the top of the glass above it, its eyes squeezed
// shut and its cheeks pink, one paw hung over the sheet's edge.
#pragma once
#include <algorithm>

#include "render/drawer.h"
#include "render/gel/mini.h"
#include "render/rig/rig.h"
#include "render/screens.h"
#include "render/surface.h"

namespace render::gel {

// Where things are, on a surface w × h (the AMOLED's 502 × 410, its
// corners rounded by `corner`), in its pixels. Cell i is in row i / 2,
// column i % 2, in the Mac's order; the list scrolls by rows.
struct DrawerLayout {
  // The cells fade into the sheet over the panel's last kFadeRows.
  static constexpr int kFadeRows = 24;
  int w, h, corner;
  DrawerLayout(int width, int height, int cornerRadius);
  // A length laid out for the 410 rows of the AMOLED, on this surface.
  int u(int v) const { return v * h / 410; }
  // The sheet's top edge: the bar's when shut, open low enough that three
  // rows of cells, the six the Mac sends at once, fill the glass under
  // the header.
  int restTop() const;
  int openTop() const { return u(108); }
  int top(int open) const { return restTop() + (openTop() - restTop()) * open / 1000; }
  // The header's middle, and the cells' top, scrolled by none.
  int headerMiddle(int open) const { return top(open) + u(31); }
  int listTop(int open) const { return top(open) + u(62); }
  // A cell: 68 px tall, 12 apart either way as the list is from the
  // panel's sides, two to a row, a finger's size either way.
  int cellH() const { return u(68); }
  int pitch() const { return cellH() + u(12); }
  int gap() const { return 12; }
  int margin() const;
  int cellW() const { return (w - 2 * margin() - gap()) / 2; }
  int cellX(int i) const { return margin() + (i % 2) * (cellW() + gap()); }
  int cellTop(int open, int i) const { return listTop(open) + i / 2 * pitch(); }
  // The rows of cells a list of `total` takes.
  static int rows(int total) { return (std::max(0, total) + 1) / 2; }
  // How many rows the glass shows whole, open, and how far a list of
  // `total` scrolls, canvas px, to bring its last row to the screenful's
  // last place.
  int fits() const { return (h - listTop(1000) + u(8)) / pitch(); }
  int scrollMax(int total) const { return scrolledBy(std::max(0, rows(total) - fits())); }
  // The scroll, canvas px, that brings row r to the top, and the nearest
  // such to `scroll`; a scroll in this surface's px.
  int scrolledBy(int r) const { return r * pitch() * 240 / h; }
  int snap(int scroll) const { return scrolledBy((px(scroll) + pitch() / 2) / pitch()); }
  int px(int scroll) const { return scroll * h / 240; }
  // The first and last cells any of which shows, scrolled as `d` is (none
  // when last < first).
  void shown(const Drawer& d, int& first, int& last) const;
  // The canvas's 320 × 240, as the panel's touch reads it, in this
  // surface's pixels.
  int nativeX(int canvasX) const { return canvasX * w / 320; }
  int nativeY(int canvasY) const { return canvasY * h / 240; }
  // How far a finger moves, canvas px, to pull the sheet from shut to open.
  int travel() const { return (restTop() - openTop()) * 240 / h; }
  // The session under the canvas point x, y with the list open, by its
  // place in the list (whether or not its cell has come), or -1. A gap
  // between cells counts to the nearer.
  int rowAt(const Drawer& d, int canvasX, int canvasY) const;
  // The close button: its middle and radius, and whether the canvas point
  // x, y is on it, open (a finger's 72 × 64 around it).
  static constexpr int kCloseRadius = 22;
  int closeX() const { return w - margin() - kCloseRadius; }
  bool closeAt(int canvasX, int canvasY) const;
};

// How the body is pressed under the sheet: the rows it fills, top to
// bottom (it carries on behind the sheet's edge), how much wider it
// spreads (Q12), and whether it's squashed far enough that its eyes
// squeeze shut (then it wears none of its art, layers or props).
struct DrawerPose {
  int top = 0, bottom = 0, widen = 4096;
  bool squint = false;
};
DrawerPose drawerPose(const Surface& s, const Drawer& d);

// The squeezed face, on the body's front between the pose's top and the
// sheet's edge.
void paintSquint(Surface& s, const rig::Anchors& body, const DrawerPose& pose, int sheetTop);
// The cells' small Boops: the poses of the cells that show, first to last,
// each its sprite slot (render/gel/mini.h), as paintDrawer draws them; how
// many.
int drawerPoses(const Surface& s, const Drawer& d, MiniPose* poses);
// The sheet, its header (the agents, how many need you, from `strip`'s
// pips, and the close button) and cells, and the paw over its edge.
void paintDrawer(Surface& s, const Drawer& d, const Strip& strip, const rig::Anchors& body);

}  // namespace render::gel
